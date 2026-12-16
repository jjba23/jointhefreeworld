;;; jfw/ui.scm --- site header, footer and navigation

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw ui)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-contains))
  #:use-module (jfw core)
  #:use-module (jfw search)
  #:export (nav-links nav-primary-paths nav-groups nav-current
            nav-items-html site-header-html site-footer-html))

(define nav-links
  '(("/" . "Home")
    ("/blog/" . "Blog")
    ("/blog/articles/development/tech-radar/" . "Tech Radar")
    ("/joe-cv/" . "Joe's CV")
    ("/documentation/" . "Docs")
    ("/code-of-conduct/" . "Code of Conduct")
    ("/ai-policy/" . "AI Policy")
    ("https://github.com/jjba23" . "GitHub")
    ("https://www.linkedin.com/in/josepjba/" . "LinkedIn")))

(define nav-primary-paths
  '("/" "/blog/" "/blog/articles/development/tech-radar/"
    "/joe-cv/" "/documentation/"))

(define (nav-groups)
  (let ((primary (filter (lambda (link) (member (car link) nav-primary-paths)) nav-links))
        (secondary (filter (lambda (link) (not (member (car link) nav-primary-paths))) nav-links)))
    (cons primary secondary)))

(define (nav-current current)
  (and current
       (let loop ((links nav-links) (best #f))
         (if (null? links)
             best
             (let* ((href (caar links))
                    (matches (and (string-prefix? "/" href)
                                  (or (string=? href current)
                                      (and (not (string=? href "/"))
                                           (string-prefix? href current))))))
               (loop (cdr links)
                     (if (and matches (or (not best) (> (string-length href) (string-length best))))
                         href best)))))))

(define* (nav-items-html current #:optional links)
  (string-concatenate
   (map (lambda (link)
          (let ((href (car link)) (label (cdr link)))
            (if (equal? href current)
                (format #f "<a class=\"nav-link\" href=\"~a\" aria-current=\"page\">~a</a>"
                        (escape-html href) (escape-html label))
                (format #f "<a class=\"nav-link\" href=\"~a\">~a</a>"
                        (escape-html href) (escape-html label)))))
        (or links nav-links))))

(define (site-header-html current)
  (let* ((groups (nav-groups))
         (primary (car groups))
         (secondary (cdr groups))
         (current-link (nav-current current)))
    (string-append
     "<header class=\"site-header\">"
     "<div class=\"toolbelt\">"
     "<a class=\"site-mark\" href=\"/\"><span class=\"site-mark-glyph\" aria-hidden=\"true\">λ</span><span class=\"site-mark-name\">jointhefreeworld</span></a>"
     "<nav class=\"nav nav-primary\" aria-label=\"Site\">"
     (nav-items-html current-link primary)
     "</nav>"
     (search-box-html)
     (if (null? secondary)
         ""
         (string-append
          "<details class=\"nav-more\" data-jfw-nav-more=\"true\">"
          "<summary class=\"nav-more-summary\">more</summary>"
          "<div class=\"nav-more-panel\"><nav class=\"nav nav-secondary\" aria-label=\"More of the site\">"
          (nav-items-html current-link secondary)
          "</nav></div></details>"))
     (theme-toggle-html)
     "</div></header>")))

(define (site-footer-html)
  (string-append
   "<footer class=\"site-footer\">"
   "<div class=\"footer-inner\">"
   "<div class=\"footer-identity\">"
   "<p class=\"footer-mark\">jointhefreeworld</p>"
   (format #f "<p class=\"footer-tagline\">~a</p>" (escape-html brand-line))
   "<em>Copyright © Josep Bigorra (jjba23 - jjbigorra@gmail.com)</em>"
   "<em>Licensed under the MIT License</em>"
   (format #f "<em>Site build: ~a</em>" (escape-html (commit-hash)))
   "</div>"
   "<div class=\"footer-links\">"
   "<a href=\"https://github.com/jjba23/jointhefreeworld\">🔗 source code on GitHub</a>"
   (format #f "<a href=\"~a/rss.xml\">🗞️ RSS feed</a>" (escape-html (site-url)))
   "<a href=\"/blog/articles/development/tech-radar/\">🧭 the FREE stack tech radar</a>"
   "<a href=\"/code-of-conduct/\">🤝 code of conduct</a>"
   "<a href=\"/ai-policy/\">🤖 AI policy</a>"
   "<a href=\"#top\">⬆️ back to the top</a>"
   "</div></div></footer>"))
