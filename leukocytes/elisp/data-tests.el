;;; data-tests.el --- Synthetic Constellation snapshots  -*- lexical-binding: t; -*-

(require 'ert)
(require 'constellation-data)
(require 'gnosis-nodes)
(require 'gnosis-journal)
(require 'library)

(defmacro constellation-test--fixture (&rest body)
  (declare (indent 0))
  `(let* ((root (make-temp-file "constellation-data-" t))
          (gnosis-dir root) (gnosis-db nil)
          (gnosis-nodes-dir (expand-file-name "notes" root))
          (gnosis-journal-dir (expand-file-name "journal" root))
          (gnosis-journal-file nil)
          (library-database (expand-file-name "library.sqlite" root))
          (library--connection nil))
     (unwind-protect (progn ,@body)
       (delete-directory root t))))

(defun constellation-test--gnosis (version links)
  (let ((db (sqlite-open (expand-file-name "gnosis.db" gnosis-dir))))
    (unwind-protect
        (progn
          (sqlite-execute db (format "PRAGMA user_version=%d" version))
          (sqlite-execute db "CREATE TABLE nodes (id TEXT PRIMARY KEY,title TEXT,file TEXT,hash TEXT)")
          (sqlite-execute db "CREATE TABLE node_links (source TEXT,dest TEXT)")
          (sqlite-execute db "CREATE TABLE journal (id TEXT PRIMARY KEY,file TEXT)")
          (dolist (id '("gone" "b" "0123456789ab"))
            (gnosis-sqlite-execute db "INSERT INTO journal VALUES (?,?)" (list id "old.org")))
          (dolist (row '(("library:b" "Alias" "alias.org") ("a" "Αρχή" "a.org")
                         ("b" "Second" "b.org")))
            (gnosis-sqlite-execute db "INSERT INTO nodes VALUES (?,?,?,NULL)" row))
          (dolist (link links)
            (gnosis-sqlite-execute db "INSERT INTO node_links VALUES (?,?)" link)))
      (sqlite-close db))))

(defun constellation-test--library ()
  (let ((db (sqlite-open library-database)))
    (unwind-protect
        (progn
          (sqlite-execute db "CREATE TABLE items (id TEXT UNIQUE,title TEXT,path TEXT PRIMARY KEY)")
          (sqlite-execute db "INSERT INTO items VALUES ('b','Book','/book.pdf'),('c','Other','/other.pdf'),
                              ('0123456789ab','Collision','/collision.pdf')"))
      (sqlite-close db))))

(ert-deftest constellation-data-typed-destinations ()
  (constellation-test--fixture
    (constellation-test--gnosis
     14 '(("b" "a") ("a" "library:b") ("a" "gnosis-lecture:/book.pdf")
          ("a" "id:library:b") ("a" "mail:b") ("a" "gone") ("a" "c")
          ("a" "a") ("a" "a") ("missing" "library:c")))
    (constellation-test--library)
    (let ((expected '(:nodes [[note "a" "Αρχή"] [note "b" "Second"]
                              [note "library:b" "Alias"] [source "b" "Book"]]
                      :edges [[0 0] [0 0] [0 3] [0 2] [0 3] [1 0]] :demo nil)))
      (should (equal (constellation-snapshot) expected))
      (should (equal (constellation-snapshot) expected))
      (should-not gnosis-db)
      (should-not library--connection))))

(ert-deftest constellation-data-legacy-bare-prefers-note ()
  (constellation-test--fixture
    (constellation-test--gnosis 13 '(("a" "b") ("a" "c") ("b" "library:b")))
    (constellation-test--library)
    (let ((snapshot (constellation-snapshot)))
      (should (equal (plist-get snapshot :edges) [[0 1] [0 3] [1 2]]))
      (should (equal (aref (plist-get snapshot :nodes) 3) [source "c" "Other"])))
    (constellation-data--read-db
     (constellation-data--notes-file)
     (lambda (db)
       (should (= (caar (sqlite-select db "PRAGMA user_version")) 13))
       (should-error (sqlite-execute db "DELETE FROM nodes"))))))

(ert-deftest constellation-data-legacy-journal-before-library ()
  (constellation-test--fixture
    (constellation-test--gnosis 13 '(("a" "0123456789ab") ("a" "b") ("a" "c")))
    (constellation-test--library)
    (let ((snapshot (constellation-snapshot)))
      (should (equal (plist-get snapshot :edges) [[0 1] [0 3]]))
      (should (equal (plist-get snapshot :nodes)
                     [[note "a" "Αρχή"] [note "b" "Second"]
                      [note "library:b" "Alias"] [source "c" "Other"]])))))

(ert-deftest constellation-data-catalog-batch-boundary ()
  (constellation-test--fixture
    (constellation-test--library)
    (let ((refs (cl-loop for i below 500 collect (cons 0 (cons 'id (number-to-string i))))))
      (constellation-data--read-db
       library-database
       (lambda (db)
         (should (equal (constellation-data--read-items
                         db (append refs '((0 id . "b"))) 'id)
                        '(("b" "Book" "/book.pdf")))))))))

(ert-deftest constellation-data-no-creation ()
  (constellation-test--fixture
    (should-error (constellation-snapshot) :type 'user-error)
    (should-error (constellation-visit [note "a" "A"]) :type 'user-error)
    (should-error (constellation-visit [source "b" "B"]) :type 'user-error)
    (should-not (file-exists-p (constellation-data--notes-file)))
    (constellation-test--gnosis 14 '(("a" "library:b") ("b" "a")))
    (should (equal (plist-get (constellation-snapshot) :edges) [[1 0]]))
    (should-not (file-exists-p library-database))))

(ert-deftest constellation-data-bounds ()
  (should (<= (string-bytes (constellation-data--label (make-string 500 ?🌟))) 256))
  (should (equal (constellation-data--label "two\nlines") "two lines"))
  (should (equal (constellation-data--label "") "Untitled"))
  (constellation-test--fixture
    (constellation-test--gnosis 14 '(("a" "library:b") ("b" "a")))
    (constellation-test--library)
    (let ((constellation-data--edge-limit 1))
      (should-error (constellation-snapshot) :type 'user-error))
    (dolist (limit '(2 3))
      (let ((constellation-data--node-limit limit))
        (should-error (constellation-snapshot) :type 'user-error)))))

(ert-deftest constellation-data-note-visits-indexed-file ()
  (constellation-test--fixture
    (constellation-test--gnosis 13 nil)
    (make-directory gnosis-nodes-dir)
    (let ((file (expand-file-name "a.org" gnosis-nodes-dir)))
      (with-temp-file file (insert ":PROPERTIES:\n:ID: a\n:END:\n#+TITLE: Hello\n"))
      (save-window-excursion
        (unwind-protect
            (progn
              (constellation-visit [note "a" "Hello"])
              (should (equal buffer-file-name file))
              (should (looking-at "Hello"))
              (should-not gnosis-db))
          (when-let* ((buffer (get-file-buffer file))) (kill-buffer buffer)))))))

(ert-deftest constellation-data-note-exact-owner ()
  (constellation-test--fixture
    (constellation-test--gnosis 13 nil)
    (make-directory gnosis-nodes-dir)
    (make-directory gnosis-journal-dir)
    (let ((note (expand-file-name "a.org" gnosis-nodes-dir)) visits)
      (write-region "Note" nil note nil 'silent)
      (write-region "Journal" nil (expand-file-name "old.org" gnosis-journal-dir) nil 'silent)
      (cl-letf (((symbol-function 'gnosis-nodes-visit)
                 (lambda (id file) (push (list id file) visits)))
                ((symbol-function 'gnosis-nodes-path) (lambda (_) (ert-fail "Journal fallback"))))
        (constellation-visit [note "a" "Note"])
        (should-error (constellation-visit [note "gone" "Gone"]) :type 'user-error)
        (delete-file note)
        (should-error (constellation-visit [note "a" "Note"]) :type 'user-error)
        (should (equal visits (list (list "a" note))))
        (should-not gnosis-db)))))

(ert-deftest constellation-data-source-guards-and-cancellation ()
  (constellation-test--fixture
    (constellation-test--library)
    (let ((graph (generate-new-buffer " *graph*")) done wanted cancelled)
      (unwind-protect
          (cl-letf (((symbol-function 'library-open)
                     (lambda (id fields then where)
                       (should (equal id "b")) (should-not fields)
                       (setq done then wanted where)))
                    ((symbol-function 'library-open-cancel)
                     (lambda (then) (push then cancelled))))
            (save-window-excursion
              (switch-to-buffer graph)
              (should-error (constellation-visit [source "missing" "Gone"]) :type 'user-error)
              (constellation-visit [source "b" "Book"])
              (should (eq (funcall wanted) (selected-window)))
              (switch-to-buffer (get-buffer-create "*scratch*"))
              (should-not (funcall wanted))
              (switch-to-buffer graph)
              (let ((previous done))
                (constellation-visit [source "b" "Book"])
                (should (eq previous (car cancelled)))
                (funcall previous nil "Cancelled")
                (should (funcall wanted)))
              (kill-buffer graph)
              (should (eq done (car cancelled)))
              (should-not (funcall wanted))))
        (when (buffer-live-p graph) (kill-buffer graph))))))

(provide 'data-tests)
;;; data-tests.el ends here
