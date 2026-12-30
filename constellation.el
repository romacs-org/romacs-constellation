;;; constellation.el --- Explore the Gnosis knowledge graph  -*- lexical-binding: t; -*-

(require 'constellation-buffer)
(autoload 'constellation-snapshot "constellation-data")
(autoload 'constellation-visit "constellation-data")
(autoload 'constellation-demo-data "constellation-demo")

;;;###autoload
(defun constellation ()
  "Explore the indexed Gnosis notes and their Library citations."
  (interactive)
  (constellation-show (constellation-snapshot)))

;;;###autoload
(defun constellation-demo ()
  "Explore a sample sky without opening either database."
  (interactive)
  (constellation-show (constellation-demo-data)))

(provide 'constellation)
;;; constellation.el ends here
