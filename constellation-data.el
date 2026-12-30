;;; constellation-data.el --- Read the note graph and visit its entries  -*- lexical-binding: t; -*-

(require 'gnosis-db)
(require 'gnosis-sqlite)
(require 'library-store)
(require 'romacs-link)
(require 'seq)

(declare-function library-open "library" (id-or-path &optional fields then wanted))
(declare-function library-open-cancel "library" (&optional then))
(declare-function gnosis-nodes-visit "gnosis-nodes" (id file))
(declare-function gnosis-nodes--journal-file-p "gnosis-nodes-index" (file))
(defvar gnosis-nodes-dir)

(defconst constellation-data--node-limit 50000)
(defconst constellation-data--edge-limit 100000)
(defvar-local constellation-data--pending-visit nil)

(defun constellation-data--label (title)
  "Keep even a full catalog within the control line's UTF-8 byte budget."
  (let ((text (and (stringp title)
                   (substring-no-properties title 0 (min 128 (length title))))))
    (if (or (null text) (string-blank-p text))
        "Untitled"
      (replace-regexp-in-string
       "[[:cntrl:]]" " "
       (if (> (+ (string-bytes text) (length text)) 256)
           (substring text 0 (min 64 (length text)))
         text)))))

(defun constellation-data--target (version notes key journal-p)
  "Resolve KEY to a note index or (COLUMN . VALUE) for the catalog."
  (when (stringp key)
    (if (= version 13)
        (or (gethash key notes) (unless journal-p (cons 'id key)))
      (pcase (romacs-link-decode key)
        (`("id" . ,_) (gethash (romacs-link-node-id key) notes))
        (`("library" . ,id) (cons 'id id))
        (`("gnosis-lecture" . ,path) (cons 'path path))))))

(defun constellation-data--references (version rows links)
  "Index directed LINKS by the order of note ROWS, retaining source references."
  (let ((notes (make-hash-table :test #'equal)) (i 0) edges)
    (dolist (row rows)
      (puthash (car row) i notes)
      (setq i (1+ i)))
    (dolist (link links (nreverse edges))
      (when-let* ((from (gethash (car link) notes))
                  (to (constellation-data--target version notes (cadr link) (eq (nth 2 link) 1))))
        (push (cons from to) edges)))))

(defun constellation-data--assemble (rows references items)
  "Append cited sources in first-reference order, sharing ID and path aliases."
  (let ((catalog (make-hash-table :test #'equal))
        (indices (make-hash-table :test #'equal))
        (count (length rows)) nodes edges)
    (dolist (row rows)
      (push (vector 'note (car row) (constellation-data--label (cadr row))) nodes))
    (dolist (item items)
      (puthash (cons 'id (car item)) item catalog)
      (puthash (cons 'path (nth 2 item)) item catalog))
    (dolist (ref references)
      (let* ((key (cdr ref))
             (item (gethash key catalog))
             (id (car item)))
        (when (and item (not (gethash id indices)))
          (puthash id count indices)
          (setq count (1+ count))
          (push (vector 'source id (constellation-data--label (cadr item))) nodes))
        (when-let* ((to (if (integerp key) key (gethash id indices))))
          (push (vector (car ref) to) edges))))
    (list :nodes (vconcat (nreverse nodes)) :edges (vconcat (nreverse edges)) :demo nil)))

(defun constellation-data--read-db (file reader)
  (when (and (not (file-remote-p file)) (file-regular-p file))
    (let ((db (or (sqlite-open file t t) (user-error "Cannot read graph index"))))
      (unwind-protect
          (progn (sqlite-execute db "BEGIN") (funcall reader db))
        (sqlite-close db)))))

(defun constellation-data--notes-file ()
  (expand-file-name "gnosis.db" gnosis-dir))

(defun constellation-data--read-index (db)
  (let ((version (caar (sqlite-select db "PRAGMA user_version"))))
    (unless (memq version '(13 14)) (user-error "Unsupported Gnosis index version"))
    (let ((rows (gnosis-sqlite-select
                 db "SELECT id,title FROM nodes ORDER BY id LIMIT ?"
                 (list (1+ constellation-data--node-limit))))
          (links (gnosis-sqlite-select
                  db (if (= version 13)
                         "SELECT source,dest,dest IN (SELECT id FROM journal)
                            FROM node_links ORDER BY source,dest LIMIT ?"
                       "SELECT source,dest FROM node_links ORDER BY source,dest LIMIT ?")
                  (list (1+ constellation-data--edge-limit)))))
      (when (or (> (length rows) constellation-data--node-limit)
                (> (length links) constellation-data--edge-limit))
        (user-error "Gnosis index exceeds Constellation limits"))
      (cons rows (constellation-data--references version rows links)))))

(defun constellation-data--read-items (db references column)
  (let ((values (cl-loop for (_ . key) in references
                         when (eq (car-safe key) column) collect (cdr key))))
    (cl-loop for batch in (seq-partition (delete-dups values) 500)
             append (sqlite-select
                     db (format "SELECT id,title,path FROM items WHERE %s IN (%s)"
                                column (mapconcat (lambda (_) "?") batch ","))
                     batch))))

(defun constellation-snapshot ()
  "Read indexed Gnosis notes and their links, including cited Library items."
  (pcase-let* ((`(,rows . ,refs) (constellation-data--read-db (constellation-data--notes-file)
                                                        #'constellation-data--read-index)))
    (unless rows (user-error "No indexed Gnosis notes"))
    (unless (seq-every-p (lambda (row) (and (stringp (car row))
                                            (not (string-empty-p (car row))))) rows)
      (user-error "Invalid Gnosis note identifier"))
    (let* ((items (when (seq-some (lambda (ref) (consp (cdr ref))) refs)
                    (constellation-data--read-db
                     library-database
                     (lambda (db)
                       (append (constellation-data--read-items db refs 'id)
                               (constellation-data--read-items db refs 'path))))))
           (snapshot (constellation-data--assemble rows refs items)))
      (when (> (length (plist-get snapshot :nodes)) constellation-data--node-limit)
        (user-error "Graph exceeds Constellation node limit"))
      snapshot)))

(defun constellation-data--visit-note (id)
  (require 'gnosis-nodes)
  (unless
      (constellation-data--read-db
       (constellation-data--notes-file)
       (lambda (db)
         (let* ((gnosis-db db)
                (key (caar (gnosis-sqlite-select db "SELECT file FROM nodes WHERE id=?" (list id))))
                (file (and (stringp key) (expand-file-name key gnosis-nodes-dir))))
           (when (and file (not (file-remote-p file))
                      (file-in-directory-p file gnosis-nodes-dir)
                      (file-regular-p file) (not (gnosis-nodes--journal-file-p file)))
             (gnosis-nodes-visit id file)
             t))))
    (user-error "Note no longer available")))

(defun constellation-data--cancel-visit ()
  (when constellation-data--pending-visit
    (library-open-cancel constellation-data--pending-visit)
    (setq constellation-data--pending-visit nil)))

(defun constellation-data--visit-source (id)
  (require 'library)
  (let ((graph (current-buffer)) (window (selected-window)) done)
    (unless (and (eq (window-buffer window) graph)
                 (constellation-data--read-db
                  library-database
                  (lambda (db)
                    (equal (sqlite-select db "SELECT id FROM items WHERE id=? OR path=? LIMIT 2"
                                          (list id id))
                           (list (list id))))))
      (user-error "Source no longer available"))
    (setq done (lambda (_buffer _error)
                 (when (buffer-live-p graph)
                   (with-current-buffer graph
                     (when (eq done constellation-data--pending-visit)
                       (setq constellation-data--pending-visit nil))))))
    (setq constellation-data--pending-visit done)
    (add-hook 'kill-buffer-hook #'constellation-data--cancel-visit nil t)
    (library-open id nil done
                  (lambda ()
                    (and (buffer-live-p graph) (window-live-p window) (eq window (selected-window))
                         (eq (window-buffer window) graph)
                         (eq (buffer-local-value 'constellation-data--pending-visit graph) done)
                         window)))))

(defun constellation-visit (node)
  "Visit NODE from the selected graph buffer through its owning application."
  (constellation-data--cancel-visit)
  (pcase node
    (`[note ,(and id (pred stringp)) ,_] (constellation-data--visit-note id))
    (`[source ,(and id (pred stringp)) ,_] (constellation-data--visit-source id))
    (_ (user-error "Invalid graph node"))))

(provide 'constellation-data)
;;; constellation-data.el ends here
