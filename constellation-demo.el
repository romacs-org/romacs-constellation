;;; constellation-demo.el --- A small sky for Constellation  -*- lexical-binding: t; -*-

(defun constellation-demo-data ()
  "Return a synthetic graph of astronomy notes and sources."
  (let ((titles ["Οὐρανός" "Orion" "Betelgeuse" "Rigel" "Orion Nebula"
                 "Messier 42" "Stellar nurseries" "Red supergiants" "ζ Orionis"
                 "Navigation" "Polaris" "Ursa Minor" "Latitude" "Astrolabe"
                 "Almagest" "Ptolemy" "Precession" "Hipparchus"
                 "Milky Way" "Andromeda" "Local Group" "Spiral galaxies"
                 "M31" "Triangulum" "Cepheids" "Henrietta Leavitt"
                 "Magellanic Clouds" "Distance ladder" "Parallax" "Gaia"
                 "Solar System" "Kepler" "Ellipses" "Astronomia nova"
                 "Mars" "Tycho Brahe" "Jupiter" "Galilean moons"
                 "Sidereus Nuncius" "Galileo" "Callisto" "Io" "Europa"
                 "Ganymede" "Pleiades" "Atlas" "Taurus" "Aldebaran"]))
    (list :demo t :nodes
          (vconcat (seq-map-indexed
                    (lambda (title i)
                      (vector (if (memq i '(5 14 22 29 33 38 45)) 'source 'note)
                              (number-to-string i) title)) titles))
          :edges [[0 1] [1 2] [1 3] [1 4] [4 5] [4 6] [2 7] [1 8] [8 4]
                  [0 9] [9 10] [10 11] [9 12] [12 13] [13 14] [15 14]
                  [10 16] [17 16] [17 14] [9 13] [16 0] [0 18] [18 20]
                  [19 20] [19 21] [18 21] [19 22] [23 20] [23 21] [19 24]
                  [25 24] [25 26] [26 18] [27 24] [27 28] [28 29] [29 18]
                  [28 10] [0 30] [31 32] [31 33] [30 32] [33 34] [35 34]
                  [31 35] [30 34] [30 36] [36 37] [37 38] [39 38] [37 40]
                  [37 41] [37 42] [37 43] [38 18] [44 45] [46 44] [46 47]
                  [46 1] [44 6] [0 46] [44 39]])))

(provide 'constellation-demo)
;;; constellation-demo.el ends here
