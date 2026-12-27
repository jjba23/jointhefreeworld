;;; jfw/site-config.scm --- the data that describes one publication

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;
;; Everything a site says about itself lives here as a plain alist, so the
;; rest of the build reads the settings through `site-ref' rather than
;; naming one publication.  A second site is a different alist: run the
;; build inside `with-site-config' and the page, the feed, the structured
;; data and the social cards follow it.
;;
;; The default is this repository's own site.  A setting this file does not
;; list is a bug rather than a silent default, because a build that falls
;; back to somebody else's name is worse than one that stops.

;;; Code:

(define-module (jfw site-config)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:export (current-site-config default-site-config
            site-ref with-site-config))

(define default-site-config
  '((name . "jointhefreeworld")
    (domain . "jointhefreeworld.org")
    (url . "https://jointhefreeworld.org")
    (local-url . "http://localhost:50011")
    (title . "jointhefreeworld — free software you own")
    (line . "free software you own, and the writing around it")
    (description . "jointhefreeworld — free software you own, and the writing around it: the FREE stack and the projects built on it, by Josep Bigorra.")
    (author . "Josep Bigorra")
    (handle . "jjba23")
    (email . "jjbigorra@gmail.com")
    (license . "MIT License")
    (same-as . ("https://github.com/jjba23"
                "https://www.linkedin.com/in/josepjba/"
                "https://www.youtube.com/channel/UCdIkk-5jPA2HaAEB5a5X6XA"))

    ;; Content and output layout.
    (docs-directory . "docs")
    (static-directory . "static")
    (output-directory . "public")
    (articles-directory . "docs/blog/articles")
    (articles-url-prefix . "/blog/articles/")
    (radar-article . "docs/blog/articles/development/tech-radar.org")
    (publish-projects . (("main"          "docs/home/"          "public/"              "")
                         ("blog"          "docs/blog/"          "public/blog/"         "blog")
                         ("documentation" "docs/documentation/" "public/documentation/" "documentation")
                         ("platform"      "docs/platform/"      "public/platform/"     "platform")
                         ("portfolio"     "docs/portfolio/"     "public/portfolio/"    "portfolio")
                         ("policies"      "docs/policies/"      "public/"              "")))
    (section-labels . (("ci" . "CI/CD")
                       ("development" . "Dev")
                       ("gnu-linux" . "GNU/Linux")
                       ("freebsd" . "FreeBSD")
                       ("lisps" . "Lisps")
                       ("emacs" . "Emacs")
                       ("haskell" . "Haskell")
                       ("rust" . "Rust")
                       ("go" . "Go")
                       ("personal" . "Personal")))
    (page-kickers . (("blog" . "Blog")
                     ("documentation" . "Docs")
                     ("portfolio" . "Portfolio")
                     ("platform" . "Platform")
                     ("joe-cv" . "CV")
                     ("code-of-conduct" . "Code of Conduct")
                     ("ai-policy" . "AI Policy")
                     ("404" . "Nothing here")))
    (reading-time-excluded-titles . ("Joe's web-site 🌍 Join the Free World"
                                     "Joe's Blog 📰"
                                     "Docs 📑 - jointhefreeworld.org"
                                     "Joe's Portfolio"
                                     "Lisps" "Emacs" "Haskell" "GNU/Linux"
                                     "Dev" "CI/CD" "Go" "FreeBSD" "Personal"))

    ;; Chrome.
    (mark-glyph . "λ")
    (search-label . "Search every page of jointhefreeworld")
    (nav-links . (("/" . "Home")
                  ("/blog/" . "Blog")
                  ("/blog/articles/development/tech-radar/" . "Tech Radar")
                  ("/joe-cv/" . "Joe's CV")
                  ("/documentation/" . "Docs")
                  ("/code-of-conduct/" . "Code of Conduct")
                  ("/ai-policy/" . "AI Policy")
                  ("https://github.com/jjba23" . "GitHub")
                  ("https://www.linkedin.com/in/josepjba/" . "LinkedIn")))
    (nav-primary-paths . ("/" "/blog/" "/blog/articles/development/tech-radar/"
                          "/joe-cv/" "/documentation/"))
    (footer-links . (("https://github.com/jjba23/jointhefreeworld"
                      . "source code on GitHub")
                     ("/rss.xml" . "RSS feed")
                     ("/blog/articles/development/tech-radar/"
                      . "the FREE stack tech radar")
                     ("/code-of-conduct/" . "code of conduct")
                     ("/ai-policy/" . "AI policy")))
    (scripts . (("repl" . "<script src=\"/static/js/repl.js\" type=\"module\"></script>")))

    ;; Fonts and theme.
    (css-path . "/static/css/jointhefreeworld.css")
    (fonts-url . "https://jointhefreeworld.org/static-assets/fonts")
    (critical-fonts . ("work-sans-normal-latin.woff2"
                       "work-sans-italic-latin.woff2"
                       "juliamono-normal-latin.woff2"))
    (theme-storage-key . "jfw-theme")
    (theme-colors . (("light" . "#f6f4ef")
                     ("dark" . "#17191c")))
    ;; Every theme the chooser offers, as (ID LABEL GROUP).  `system` follows
    ;; the reader's operating system with the gold pair; `light` and `dark`
    ;; pin those two; the rest are the Modus family whose palettes live in the
    ;; stylesheet under their own data-theme.
    (themes . (("system" "System" "Automatic")
               ("light" "Gold light" "Gold")
               ("dark" "Gold dark" "Gold")
               ("modus-operandi" "Operandi" "Modus Operandi")
               ("modus-operandi-tinted" "Operandi tinted" "Modus Operandi")
               ("modus-operandi-deuteranopia" "Operandi deuteranopia" "Modus Operandi")
               ("modus-operandi-tritanopia" "Operandi tritanopia" "Modus Operandi")
               ("modus-vivendi" "Vivendi" "Modus Vivendi")
               ("modus-vivendi-tinted" "Vivendi tinted" "Modus Vivendi")
               ("modus-vivendi-deuteranopia" "Vivendi deuteranopia" "Modus Vivendi")
               ("modus-vivendi-tritanopia" "Vivendi tritanopia" "Modus Vivendi")))

    ;; Social metadata and drawn cards.
    (favicon . "/static/img/favicon.png")
    (share-image . "/static/img/share-default.png")
    (og-image-width . "1200")
    (og-image-height . "630")
    (card-colours . (("background" . "#14171a")
                     ("tile" . "#1c2024")
                     ("glow" . "#8a6d3d")
                     ("frame" . "#2b3036")
                     ("ink" . "#ece9e2")
                     ("accent" . "#c2a26a")
                     ("faded" . "#8d98a3")))
    (card-font-family . "'DejaVu Sans', 'Bitstream Vera Sans', 'Liberation Sans', sans-serif")))

(define current-site-config
  (make-parameter default-site-config))

(define* (site-ref key #:optional (config (current-site-config)))
  "Return setting KEY from CONFIG, or raise an error when it is absent."
  (let ((pair (assq key config)))
    (if pair
        (cdr pair)
        (error (format #f "site-config: no setting named ~a" key)))))

(define (with-site-config overrides thunk)
  "Call THUNK with OVERRIDES taking precedence over the current settings."
  (parameterize ((current-site-config (append overrides (current-site-config))))
    (thunk)))
