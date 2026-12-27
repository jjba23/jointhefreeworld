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
             ;; Guix's package modules have a cycle here: tree-sitter pulls in
             ;; emacs, which imports tree-sitter back.  Loading emacs first
             ;; resolves the cycle.
             (gnu packages emacs)
             (gnu packages tree-sitter)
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
;;
;; Syntax highlighting in code blocks is parsed by tree-sitter: guile-ts is
;; the Guile binding (GPL-3.0-or-later, used only as a build tool and never
;; linked into the pages), and one grammar package per language the site
;; shows.  The grammars install their language into lib/tree-sitter, which
;; guile-ts's TREE_SITTER_GRAMMAR_PATH search path finds; adding a language
;; is adding its grammar here and its query in src/jfw/highlight.scm.
(packages->manifest (list texinfo
                          guile-3.0
                          guile-json-4
                          (specification->package "guile-veritas")
                          (specification->package "guile-orgwebalchemy")
                          guile-ts
                          tree-sitter-bash
                          tree-sitter-c
                          tree-sitter-css
                          tree-sitter-elisp
                          tree-sitter-go
                          tree-sitter-groovy
                          tree-sitter-haskell
                          tree-sitter-html
                          tree-sitter-kotlin
                          tree-sitter-make
                          tree-sitter-nix
                          tree-sitter-org
                          tree-sitter-ruby
                          tree-sitter-scala
                          tree-sitter-scheme
                          tree-sitter-sql
                          tree-sitter-yaml
                          git
                          darkhttpd
                          watchexec
                          librsvg
                          font-dejavu
                          node))
