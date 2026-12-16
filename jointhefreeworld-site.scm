;;; jointhefreeworld-site.scm --- entry point for the site build

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;
;; Build the whole site into ./public:
;;
;;   guile -L src -s ./jointhefreeworld-site.scm
;;
;; or, through Maak:
;;
;;   maak build

;;; Code:

(use-modules (jfw site))

(publish-site!)
