;;; jointhefreeworld

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(use-modules (guix packages)
             (gnu)
             (guix utils)
             (guix git-download)
             (guix download)
             (gnu packages admin)
             (gnu packages nss)
             (gnu packages gnupg)
             (gnu packages pkg-config)
             (gnu packages linux)
             (gnu packages compression)
             (gnu packages node)
             (gnu packages rust-apps)
             (gnu packages texinfo)
             (gnu packages autotools)
             (gnu packages web)
             (gnu packages fonts)
             (gnu packages gnome)
             (gnu packages guile)
             (gnu packages guile-xyz)
             (gnu packages version-control)
             ((guix licenses)
              #:prefix license:))

;; guile-orgwebalchemy and guile-veritas come from the jointhefreeworld
;; channel that channels.scm pins.  Guile 3 runs the site build; guile-json
;; writes the search index and JSON-LD; git supplies the commit hash and
;; file dates the pages carry.
;;
;; librsvg provides rsvg-convert, which draws the per-article social cards
;; from the SVG the export writes, and font-dejavu is what it draws the
;; text with: cards are generated inside this environment, so both fonts
;; and rasteriser have to be declared here rather than hoped for.
;;
;; Node runs the client-side toolchain: esbuild and tsc are the pinned
;; devDependencies of package.json, and this is the runtime that executes
;; them, so `maak test' and `maak build' need no Node of their own.
(packages->manifest (list texinfo
                          guile-3.0
                          guile-json-4
                          (specification->package "guile-veritas")
                          (specification->package "guile-orgwebalchemy")
                          git
                          darkhttpd
                          watchexec
                          librsvg
                          font-dejavu
                          node))
