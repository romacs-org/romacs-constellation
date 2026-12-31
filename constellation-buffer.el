;;; constellation-buffer.el --- Constellation surface and controls  -*- lexical-binding: t; -*-

(require 'romacs-service)
(require 'romacs-service-socket)
(require 'romacs-surface)
(require 'seq)

(declare-function constellation-visit "constellation-data" (node))

(defconst constellation--program
  (expand-file-name "bin/constellation"
                    (file-name-directory (or load-file-name buffer-file-name
                                             (locate-library "constellation-buffer")))))
(defconst constellation--limit 16777216)
(defvar constellation--buffer nil)
(defvar-local constellation--snapshot nil)
(defvar-local constellation--service nil)
(defvar-local constellation--socket nil)
(defvar-local constellation--retry nil)
(defvar-local constellation--attempts 0)
(defvar-local constellation--stream nil)
(defvar-local constellation--surface nil)
(defvar-local constellation--size nil)
(defvar-local constellation--press-window nil)
(defvar-local constellation--selected nil)
(defvar-local constellation--phase 'starting)
(defvar-local constellation--paths nil)
(defvar-local constellation--background nil
  "Last background RGB known to the service, nil without theme support.")

(defun constellation--hello-p (hello)
  (and (hash-table-p hello)
       (equal (gethash "hello" hello) "constellation")
       (eql (gethash "protocol_min" hello) 1)
       (eql (gethash "protocol_max" hello) 1)
       (eql (gethash "max_line" hello) constellation--limit)
       (let ((caps (gethash "capabilities" hello)))
         (or (equal caps '("show" "input")) (equal caps '("input" "show"))))))

(defun constellation--params (snapshot size)
  (let ((nodes (plist-get snapshot :nodes)))
    (romacs-service-object
     "names" (vconcat (mapcar (lambda (node) (aref node 2)) nodes))
     "books" (vconcat (mapcar (lambda (node) (if (eq (aref node 0) 'source) 1 0)) nodes))
     "edges" (plist-get snapshot :edges) "w" (car size) "h" (cdr size))))

(defun constellation--pointer-input (kind x y data)
  (cond
   ((eq kind 'reset) '("cancel"))
   ((eq kind 'leave) '("leave"))
   ((and (eq kind 'up) (eql data 1) (not (and x y))) '("cancel"))
   ((and x y (or (eq kind 'move) (and (memq kind '(down up)) (eql data 1))))
    (list (symbol-name kind) "x" x "y" y))
   ((and x y (eq kind 'wheel) (not (zerop (cdr data))))
    (list "wheel" "x" x "y" y "delta" (cdr data)))))

(defun constellation--input (kind &rest fields)
  (when (eq constellation--phase 'ready)
    (pcase kind
      ("down" (setq constellation--press-window (selected-window)))
      ((or "up" "cancel") (setq constellation--press-window nil)))
    (romacs-service-notify constellation--service "input"
                           (apply #'romacs-service-object "kind" kind fields))))

(defun constellation--frame-background (frame)
  (pcase (ignore-errors (color-values (face-background 'default frame t) frame))
    (`(,r ,g ,b) (logior (ash (ash r -8) 16) (ash (ash g -8) 8) (ash b -8)))
    (_ 0)))

(defun constellation--sync-theme ()
  (when (buffer-live-p constellation--buffer)
    (with-current-buffer constellation--buffer
      (when (and (eq constellation--phase 'ready) constellation--background)
        (let* ((window (get-buffer-window (current-buffer) t))
               (rgb (constellation--frame-background (window-frame window))))
          (when (and (/= rgb constellation--background)
                     (constellation--input "theme" "background" rgb))
            (setq constellation--background rgb)))))))

(defun constellation--theme-changed (_theme)
  (if (fboundp 'romacs-custom-when-settled)
      (romacs-custom-when-settled #'constellation--sync-theme)
    (constellation--sync-theme)))

(defun constellation--pointer (surface kind x y data _modifiers)
  (when (and constellation--surface (eql surface constellation--surface))
    (when-let* ((input (constellation--pointer-input kind x y data)))
      (apply #'constellation--input input))))

(defun constellation--window-size ()
  (when-let* ((windows (get-buffer-window-list (current-buffer) nil t)))
    (cons (max 1 (apply #'min 3840 (mapcar (lambda (w) (window-body-width w t)) windows)))
          (max 1 (apply #'min 2160 (mapcar (lambda (w) (window-body-height w t)) windows))))))

(defun constellation--draw ()
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert (pcase constellation--phase
              ('failed "  Graph unavailable.  Press q to close.")
              ('ready
               (propertize " " 'display
                           (list 'surface :id constellation--surface :fit 'contain
                                 :width (car constellation--size)
                                 :height (cdr constellation--size))))
              (_ "  Preparing graph…")))
    (goto-char (point-min))
    (set-buffer-modified-p nil)
    (force-mode-line-update)))

(defun constellation--windows (&rest _)
  (when (buffer-live-p constellation--buffer)
    (with-current-buffer constellation--buffer
      (when (eq constellation--phase 'ready)
        (let ((old constellation--size)
              (size (constellation--window-size)))
          (when (and size constellation--press-window
                     (or (not (eq constellation--press-window (selected-window)))
                         (not (eq (window-buffer) (current-buffer)))))
            (constellation--input "cancel"))
          (unless (equal old size)
            (setq constellation--size size)
            (if size
                (progn
                  (constellation--draw)
                  (constellation--input "resize" "w" (car size) "h" (cdr size))
                  (unless old (constellation--input "resume")))
              (constellation--input "cancel")
              (constellation--input "hide"))))))))

(defun constellation--ended (stream _reason)
  (when (buffer-live-p constellation--buffer)
    (with-current-buffer constellation--buffer
      (when (eql stream constellation--stream) (constellation--fail)))))

(defun constellation--hooks (change)
  (funcall change 'window-state-change-functions #'constellation--windows)
  (funcall change 'romacs-surface-stream-ended-functions #'constellation--ended)
  (funcall change 'kill-emacs-hook #'constellation--shutdown))

(defun constellation--detach (stream &optional delay)
  (condition-case nil
      (romacs-surface-detach-stream stream)
    (error
     (if (and delay (>= delay 2))
         (message "Constellation could not detach the stream")
       (let ((next (if delay (* 2 delay) 0.05)))
         (run-at-time next nil #'constellation--detach stream next))))))

(defun constellation--release ()
  (let ((svc constellation--service)
        (inhibit-quit t))
    (setq constellation--service nil constellation--phase 'stopped
          constellation--background nil)
    (remove-hook 'enable-theme-functions #'constellation--theme-changed)
    (remove-hook 'disable-theme-functions #'constellation--theme-changed)
    (constellation--hooks #'remove-hook)
    (when constellation--retry (cancel-timer constellation--retry))
    (when constellation--surface (ignore-errors (romacs-surface-destroy constellation--surface)))
    (when constellation--stream (constellation--detach constellation--stream))
    (setq constellation--surface nil constellation--stream nil constellation--retry nil)
    (when svc
      (romacs-service-close svc t)
      (when (eq svc (romacs-service-get 'constellation))
        (romacs-service-unregister 'constellation)))
    (when constellation--socket
      (dolist (path (list constellation--socket (concat constellation--socket ".frames")))
        (ignore-errors (delete-file path)))
      (ignore-errors (delete-directory (file-name-directory constellation--socket)))
      (setq constellation--socket nil))))

(defun constellation--shutdown ()
  (when (buffer-live-p constellation--buffer)
    (with-current-buffer constellation--buffer (constellation--release))))

(defun constellation--close ()
  (when (eq (current-buffer) constellation--buffer)
    (setq constellation--buffer nil)
    (constellation--release)))

(defun constellation--fail ()
  (constellation--release)
  (setq constellation--phase 'failed)
  (constellation--draw))

(defun constellation--owned (svc action &rest args)
  (when (buffer-live-p constellation--buffer)
    (with-current-buffer constellation--buffer
      (when (and svc (eq svc constellation--service))
        (condition-case nil
            (apply action args)
          (error (constellation--fail))
          (quit (constellation--fail) (signal 'quit nil)))))))

(defun constellation--shown (result)
  (if (and (hash-table-p result)
           (eql (gethash "count" result) (length (plist-get constellation--snapshot :nodes))))
      (progn
        (setq constellation--phase 'ready
              constellation--paths (eql (gethash "paths" result) 1))
        (when (eql (gethash "theme" result) 1)
          (setq constellation--background 0)
          (add-hook 'enable-theme-functions #'constellation--theme-changed)
          (add-hook 'disable-theme-functions #'constellation--theme-changed)
          (constellation--sync-theme))
        (constellation--draw)
        (constellation--windows))
    (constellation--fail)))

(defun constellation--attach ()
  (let ((svc constellation--service))
    (setq constellation--stream (romacs-surface-connect-stream (concat constellation--socket ".frames"))
          constellation--surface (or (romacs-surface-bind constellation--stream 1)
                                     (error "Cannot bind graph"))
          constellation--size (or (constellation--window-size) '(1024 . 680)))
    (romacs-service-request
     svc "show" (constellation--params constellation--snapshot constellation--size)
     (lambda (result) (constellation--owned svc #'constellation--shown result))
     (lambda (_error) (constellation--owned svc #'constellation--fail)))))

(defun constellation--retry-connect (child)
  (setq constellation--retry nil)
  (when (eq (plist-get (romacs-service-status constellation--service) :phase) 'failed)
    (if (and (eq child (romacs-service-child-process constellation--service))
             (process-live-p child))
        (romacs-service-connect constellation--service)
      (constellation--fail))))

(defun constellation--unavailable-p (svc)
  (let ((error-info (plist-get (romacs-service-status svc) :last-error))
        (child (romacs-service-child-process svc)))
    (and (eq (plist-get error-info :kind) 'disconnected)
         child (process-live-p child))))

(defun constellation--transition (old new)
  (cond
   ((eq new 'ready) (constellation--attach))
   ((and (eq new 'failed) (eq old 'connecting)
         (eq constellation--phase 'starting) (< constellation--attempts 40)
         (constellation--unavailable-p constellation--service))
    (setq constellation--attempts (1+ constellation--attempts)
          constellation--retry
          (run-at-time 0.125 nil #'constellation--owned constellation--service
                       #'constellation--retry-connect
                       (romacs-service-child-process constellation--service))))
   ((memq new '(failed stopped)) (constellation--fail))))

(defun constellation--start ()
  (let* ((owner (current-buffer))
         (dir (make-temp-file (expand-file-name "c-" (romacs-service-ensure-socket-dir)) t))
         (path (expand-file-name "s" dir)))
    (setq constellation--socket path
          constellation--service
          (romacs-service-register
           'constellation :supervise 'child :reconnect nil
           ;; Registry restart can try the old handle after close unregisters it.
           :program-option (lambda ()
                             (when (and (buffer-live-p owner)
                                        (eq path (buffer-local-value 'constellation--socket owner)))
                               constellation--program))
           :socket-option (lambda () path)
           :message-limit constellation--limit :queue-limit constellation--limit
           :on-hello (lambda (_svc hello done)
                       (funcall done (constellation--hello-p hello) "Invalid Constellation hello"))
           :on-state (lambda (svc old new)
                       (constellation--owned svc #'constellation--transition old new))
           :on-event (lambda (svc method params)
                       (constellation--owned svc #'constellation--event method params))))
    (constellation--hooks #'add-hook)
    (romacs-service-connect constellation--service)))

(defun constellation--event (method params)
  (when (and (eq constellation--phase 'ready) (hash-table-p params))
    (let* ((index (gethash "index" params))
           (valid (and (natnump index)
                       (< index (length (plist-get constellation--snapshot :nodes))))))
      (cond
       ((and (equal method "select") (or valid (eq index :null)))
        (setq constellation--selected (and valid index))
        (force-mode-line-update))
       ((and valid (equal method "open") (not (plist-get constellation--snapshot :demo))
             (eq (window-buffer) (current-buffer)))
        (push (list 'no-record 'constellation-visit constellation--service index)
              unread-command-events))))))

(defun constellation--visit ()
  "Visit the selected node at the next command boundary."
  (interactive)
  (let ((event last-command-event))
    (when (and (consp event) (eq (car event) 'constellation-visit)
               (eq constellation--phase 'ready) (eq (nth 1 event) constellation--service)
               (not (plist-get constellation--snapshot :demo)))
      (constellation-visit (aref (plist-get constellation--snapshot :nodes) (nth 2 event))))))

(defun constellation--choices (nodes)
  (let ((index -1))
    (mapcar (lambda (node)
              (setq index (1+ index))
              (cons (format "%s  ·  %d" (aref node 2) (1+ index)) index))
            nodes)))

(defun constellation-search ()
  "Find a note or source by title."
  (interactive)
  (unless (eq constellation--phase 'ready) (user-error "Graph unavailable"))
  (let* ((svc constellation--service)
         (choices (constellation--choices (plist-get constellation--snapshot :nodes)))
         (choice (completing-read "Focus on: " choices nil t)))
    (when-let* (((eq svc constellation--service))
                (entry (assoc choice choices)))
      (constellation--input "focus" "index" (cdr entry)))))

(defun constellation-open ()
  "Open the inspected path step or the current selection."
  (interactive)
  (if (plist-get constellation--snapshot :demo)
      (user-error "Visits are disabled in the demo")
    (constellation--input "open")))

(defun constellation-fit ()
  "Fit the graph in the window."
  (interactive)
  (constellation--input "fit"))

(defun constellation-pause ()
  "Toggle motion."
  (interactive)
  (constellation--input "pause"))

(defun constellation-trace ()
  "Trace a path from the selection to the next node."
  (interactive)
  (constellation--input "trace"))

(defun constellation--path-input (kind &rest fields)
  (unless (eq constellation--phase 'ready) (user-error "Graph unavailable"))
  (unless constellation--paths (user-error "Rebuild Constellation to explore paths"))
  (apply #'constellation--input kind fields))

(defun constellation-wander ()
  "Follow a random reachable note from the trace origin or selection.
With no selection, find a connected pair of notes."
  (interactive)
  (constellation--path-input "wander" "roll" (random 1000000000000000)))

(defun constellation-missing ()
  "Suggest two unlinked notes that share an intermediary.
Use the trace origin or the selection.  Leave all notes unchanged."
  (interactive)
  (constellation--path-input "missing" "roll" (random 1000000000000000)))

(defun constellation-previous-step ()
  "Inspect the preceding node of the current path."
  (interactive)
  (constellation--path-input "previous"))

(defun constellation-next-step ()
  "Inspect the next node of the current path."
  (interactive)
  (constellation--path-input "next"))

(defun constellation-global ()
  "Clear selection and trace, then fit the entire graph."
  (interactive)
  (constellation--input "global"))

(defun constellation-one ()
  "Show immediate neighbours."
  (interactive)
  (constellation--input "one"))

(defun constellation-two ()
  "Show neighbours within two steps."
  (interactive)
  (constellation--input "two"))

(defun constellation-cancel ()
  "Cancel a gesture or stop startup, then quit normally."
  (interactive)
  (if (eq constellation--phase 'starting)
      (constellation-stop)
    (constellation--input "cancel"))
  (keyboard-quit))

(defun constellation-stop ()
  "Close the Constellation buffer and its child."
  (interactive)
  (when (buffer-live-p constellation--buffer)
    (kill-buffer constellation--buffer)))

(defvar-keymap constellation-mode-map
  :parent romacs-surface-view-mode-map
  "/" #'constellation-search
  "RET" #'constellation-open
  "g" #'constellation-fit
  "SPC" #'constellation-pause
  "0" #'constellation-global
  "1" #'constellation-one
  "2" #'constellation-two
  "t" #'constellation-trace
  "r" #'constellation-wander
  "m" #'constellation-missing
  "[" #'constellation-previous-step
  "]" #'constellation-next-step
  "q" #'constellation-stop
  "?" #'describe-mode
  "<constellation-visit>" #'constellation--visit
  "<remap> <keyboard-quit>" #'constellation-cancel)

(defun constellation--summary (snapshot selected phase)
  (concat (if (plist-get snapshot :demo) "  Demo" "  Constellation")
          (format "   %d nodes   %d links" (length (plist-get snapshot :nodes))
                  (length (plist-get snapshot :edges)))
          (pcase phase
            ('ready (if selected (format "   Selected #%d" (1+ selected)) ""))
            ('failed (propertize "   Offline" 'face 'error))
            (_ "   Starting…"))))

(define-derived-mode constellation-mode romacs-surface-view-mode "Constellation"
  "Explore notes and sources.  Drag to move, scroll to zoom.
\\{constellation-mode-map}"
  (setq-local romacs-surface-pointer-function #'constellation--pointer
              header-line-format
              (substitute-command-keys
               (concat "  \\[constellation-search] Search    \\[constellation-wander] Random path    \\[constellation-missing] Possible link"
                       "    \\[constellation-pause] Pause    \\[constellation-trace] Trace"
                       "    \\[describe-mode] Keys    \\[constellation-stop] Close"))
              mode-line-format
              '((:eval (constellation--summary constellation--snapshot
                                               constellation--selected constellation--phase))))
  (add-hook 'kill-buffer-hook #'constellation--close nil t)
  (add-hook 'romacs-window-left-hook #'constellation--windows nil t)
  (add-hook 'change-major-mode-hook #'constellation--close nil t))

(defun constellation-show (snapshot)
  "Display SNAPSHOT in a fresh Constellation graph buffer."
  (unless (file-executable-p constellation--program)
    (user-error "Build bin/constellation first"))
  (constellation-stop)
  (let ((buffer (generate-new-buffer "*Constellation*")) started)
    (unwind-protect
        (progn
          (switch-to-buffer buffer)
          (constellation-mode)
          (setq constellation--buffer buffer constellation--snapshot snapshot)
          (constellation--draw)
          (constellation--start)
          (setq started buffer))
      (unless started (kill-buffer buffer)))))

(provide 'constellation-buffer)
;;; constellation-buffer.el ends here
