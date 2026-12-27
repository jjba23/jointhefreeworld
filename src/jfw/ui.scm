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
  #:use-module (jfw site-config)
  #:export (nav-links nav-primary-paths nav-groups nav-current
            nav-items-html site-header-html site-footer-html))

(define (nav-links)
  (site-ref 'nav-links))

(define (nav-primary-paths)
  (site-ref 'nav-primary-paths))

(define (nav-groups)
  (let ((primary (filter (lambda (link) (member (car link) (nav-primary-paths)))
                         (nav-links)))
        (secondary (filter (lambda (link) (not (member (car link) (nav-primary-paths))))
                           (nav-links))))
    (cons primary secondary)))

(define (nav-current current)
  (and current
       (let loop ((links (nav-links)) (best #f))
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
        (or links (nav-links)))))

(define (site-header-html current)
  (let* ((groups (nav-groups))
         (primary (car groups))
         (secondary (cdr groups))
         (current-link (nav-current current)))
    (string-append
     "<header class=\"site-header\">"
     "<div class=\"toolbelt\">"
     (format #f "<a class=\"site-mark\" href=\"/\"><span class=\"site-mark-glyph\" aria-hidden=\"true\">~a</span><span class=\"site-mark-name\">~a</span></a>"
             (escape-html (site-ref 'mark-glyph))
             (escape-html (site-ref 'name)))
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

(define (icon-svg name)
  "Return the inline SVG for the named footer icon."
  (let ((open "<svg viewBox=\"0 0 24 24\" width=\"14\" height=\"14\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\">"))
    (string-append
     open
     (cond
      ((string=? name "code")
       "<path d=\"m9 8-4 4 4 4\"/><path d=\"m15 8 4 4-4 4\"/>")
      ((string=? name "rss")
       "<path d=\"M5 11a8 8 0 0 1 8 8\"/><path d=\"M5 5a14 14 0 0 1 14 14\"/><circle cx=\"6\" cy=\"18\" r=\"1.4\" fill=\"currentColor\" stroke=\"none\"/>")
      ((string=? name "radar")
       "<circle cx=\"12\" cy=\"12\" r=\"8\"/><circle cx=\"12\" cy=\"12\" r=\"4\"/><circle cx=\"12\" cy=\"12\" r=\"1\" fill=\"currentColor\" stroke=\"none\"/>")
      ((string=? name "heart")
       "<path d=\"M12 20s-7-4.5-7-10a4 4 0 0 1 7-2.5A4 4 0 0 1 19 10c0 5.5-7 10-7 10z\"/>")
      ((string=? name "chip")
       "<rect x=\"7\" y=\"7\" width=\"10\" height=\"10\" rx=\"2\"/><path d=\"M10 3v4M14 3v4M10 17v4M14 17v4M3 10h4M3 14h4M17 10h4M17 14h4\"/>")
      (else
       "<path d=\"M12 19V5\"/><path d=\"m6 11 6-6 6 6\"/>"))
     "</svg>")))

(define (footer-link-icon-name href)
  (cond
   ((string-contains href "github") "code")
   ((string-suffix? "rss.xml" href) "rss")
   ((string-contains href "tech-radar") "radar")
   ((string-contains href "code-of-conduct") "heart")
   ((string-contains href "ai-policy") "chip")
   ((string-prefix? "#" href) "up")
   (else #f)))

(define (footer-link-html href label)
  (let ((icon (footer-link-icon-name href)))
    (format #f "<a class=\"footer-link\" href=\"~a\">~a<span>~a</span></a>"
            (escape-html href)
            (if icon
                (format #f "<span class=\"footer-link-icon\" aria-hidden=\"true\">~a</span>"
                        (icon-svg icon))
                "")
            (escape-html label))))

(define (site-footer-html)
  (string-append
   "<footer class=\"site-footer\">"
   "<div class=\"footer-inner\">"
   "<div class=\"footer-identity\">"
   (format #f "<p class=\"footer-mark\">~a</p>" (escape-html (site-ref 'name)))
   (format #f "<p class=\"footer-tagline\">~a</p>" (escape-html (brand-line)))
   (format #f "<em>Copyright © ~a (~a - ~a)</em>"
           (escape-html (site-ref 'author))
           (escape-html (site-ref 'handle))
           (escape-html (site-ref 'email)))
   (format #f "<em>Licensed under the ~a</em>" (escape-html (site-ref 'license)))
   (format #f "<em>Site build: ~a</em>" (escape-html (commit-hash)))
   "</div>"
   "<div class=\"footer-links\">"
   (apply string-append
          (map (lambda (link)
                 (footer-link-html (car link) (cdr link)))
               (site-ref 'footer-links)))
   (footer-link-html "#top" "back to the top")
   "</div></div></footer>"))
