;;; jfw/pages.scm --- URL layout, page helpers and the article rail

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw pages)
  #:declarative? #t
  #:use-module (ice-9 regex)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-contains string-index string-index-right))
  #:use-module (jfw core)
  #:export (projects project-url-prefix file-page-path publish-path
            page-index-p absolute-url article-path-p
            section-slug section-label page-kicker page-description
            page-meta-html iso-date-from-keyword
            breadcrumb-steps
            page-rail page-rail-html))

;;; Publish table

(define projects
  '(("main"          "docs/home/"          "public/"              "")
    ("blog"          "docs/blog/"          "public/blog/"         "blog")
    ("documentation" "docs/documentation/" "public/documentation/" "documentation")
    ("platform"      "docs/platform/"      "public/platform/"     "platform")
    ("portfolio"     "docs/portfolio/"     "public/portfolio/"    "portfolio")
    ("policies"      "docs/policies/"      "public/"              "")))

(define (absolute-path path)
  (if (string-prefix? "/" path)
      path
      (string-append (project-root) path)))

(define (strip-slashes path)
  (let* ((n (string-length path))
         (start (let loop ((i 0))
                  (if (and (< i n) (char=? (string-ref path i) #\/))
                      (loop (+ i 1)) i)))
         (end (let loop ((i n))
                (if (and (> i start) (char=? (string-ref path (1- i)) #\/))
                    (loop (1- i)) i))))
    (substring path start end)))

(define (project-url-prefix project-dir)
  "Return the URL prefix for PROJECT-DIR (for example \"blog/\")."
  (let* ((wanted (string-append (project-root) "docs/"
                                (if (string-suffix? "/" project-dir)
                                    project-dir
                                    (string-append project-dir "/")))))
    (let ((project (find (lambda (p)
                           (let ((base (string-append (project-root) (cadr p))))
                             (or (string=? base wanted)
                                 (string=? (strip-slashes base)
                                           (strip-slashes wanted)))))
                         projects)))
      (if project (cadddr project) ""))))

(define (relative-to-docs file)
  (let* ((file (absolute-path file))
         (docs (string-append (project-root) "docs/")))
    (if (string-prefix? docs file)
        (substring file (string-length docs) (string-length file))
        file)))

(define (file-name-base path)
  "Return the last component of PATH without its extension."
  (let* ((base (basename path))
         (dot (string-index-right base #\.)))
    (if dot (substring base 0 dot) base)))

(define (file-page-path file)
  "Return the site-relative URL for the Org source FILE."
  (let* ((rel (if file (relative-to-docs file) "index.org"))
         (parts (string-split rel #\/))
         (project (if (pair? parts) (car parts) "home"))
         (prefix (project-url-prefix (string-append project "/")))
         (rest (if (and (pair? parts)
                        (string-prefix? (string-append project "/") rel))
                   (substring rel (+ 1 (string-length project)) (string-length rel))
                   rel))
         (base (file-name-base rest))
         (dir (let ((slash (string-index-right rest #\/)))
                (if slash (substring rest 0 (+ slash 1)) "")))
         (root (if (string-empty? prefix) "/" (string-append "/" prefix "/"))))
    (cond
     ((string=? base "404") "/404.html")
     ((string=? base "index") (string-append root dir))
     (else (string-append root dir (string-downcase base) "/")))))

(define (publish-path file)
  "Return the file path below public/ where FILE is written."
  (let* ((rel (relative-to-docs file))
         (parts (string-split rel #\/))
         (project-name (if (pair? parts) (car parts) "home"))
         (project (or (assoc project-name projects)
                      (list "main" "docs/home/" "public/" "")))
         (publish-dir (caddr project))
         (rest (if (and (pair? parts) (string-prefix? (string-append project-name "/") rel))
                   (substring rel (+ 1 (string-length project-name)) (string-length rel))
                   rel))
         (base (file-name-base rest))
         (dir (let ((slash (string-index-right rest #\/)))
                (if slash (substring rest 0 (+ slash 1)) ""))))
    (string-append (project-root) publish-dir dir
                   (cond ((string=? base "404") "404.html")
                         ((string=? base "index") "index.html")
                         (else (string-append (string-downcase base) "/index.html"))))))

(define (page-index-p file)
  (let ((base (file-name-base (or file "index.org"))))
    (or (string=? base "index") (string=? base "404"))))

(define (page-description description content path)
  "Return the meta description for a page as plain text.
An explicit DESCRIPTION wins; an article without one uses its own opening
prose; every other page keeps the site-wide default."
  (let ((explicit (and description (trim-string description))))
    (cond
     ((and explicit (not (string-empty? explicit))) explicit)
     ((and content path (article-path-p path)
           (> (string-length (plain-text content)) 60))
      (bound-words (plain-text content) 158))
     (else default-description))))

(define (absolute-url path)
  (if (or (string-prefix? "http://" path) (string-prefix? "https://" path))
      path
      (string-append (site-url) path)))

(define (article-path-p path)
  (and path
       (let ((m (string-match "^/blog/articles/([^/]+)/([^/]+)/$" path)))
         (and m #t))))

(define (section-slug path)
  (let* ((parts (filter (lambda (s) (not (string-empty? s)))
                        (string-split path #\/))))
    (and (>= (length parts) 3)
         (string=? (car parts) "blog")
         (string=? (cadr parts) "articles")
         (caddr parts))))

(define (section-label path)
  (and=> (section-slug path) humanize))

(define page-kickers
  '(("blog" . "Blog")
    ("documentation" . "Docs")
    ("portfolio" . "Portfolio")
    ("platform" . "Platform")
    ("joe-cv" . "CV")
    ("code-of-conduct" . "Code of Conduct")
    ("ai-policy" . "AI Policy")
    ("404" . "Nothing here")))

(define (page-kicker path)
  (or (section-label path)
      (let* ((parts (filter (lambda (s) (not (string-empty? s)))
                            (string-split path #\/)))
             (head (and (pair? parts) (car parts))))
        (cond
         ((not head) "jointhefreeworld")
         ((assoc (file-name-base head) page-kickers)
          => cdr)
         (else (humanize head))))))

;;; Breadcrumbs

(define (breadcrumb-steps path title index-p)
  "Return ((LABEL . URL) ...) from home to PATH; the last URL is #f."
  (let* ((parts (filter (lambda (s) (not (string-empty? s)))
                        (string-split path #\/)))
         (dirs (if index-p parts (drop-right parts 1)))
         (steps (list (cons "Home" "/"))))
    (let loop ((rest dirs) (accum "") (out steps))
      (if (null? rest)
          (if (or index-p (null? parts))
              out
              (append out (list (cons (plain-text title) #f))))
          (let* ((dir (car rest))
                 (accum (string-append accum "/" dir)))
            (if (member dir '("articles" "index"))
                (loop (cdr rest) accum out)
                (loop (cdr rest) accum
                      (append out (list (cons (humanize dir)
                                              (string-append accum "/")))))))))))

;;; Page meta

(define (page-meta-html publish-date iso reading-time)
  "Return the page meta paragraph HTML, or \"\" when there is nothing to show."
  (let* ((bits (append
                (if (and publish-date (not (string-empty? publish-date)))
                    (list (format #f "<time datetime=\"~a\">~a</time>"
                                  (or iso "") (escape-html publish-date)))
                    '())
                (if (and reading-time (not (string-empty? (format #f "~a" reading-time))))
                    (list (format #f "~a ~a" reading-time
                                  (if (string=? (format #f "~a" reading-time) "1")
                                      "minute" "minutes")))
                    '()))))
    (if (null? bits)
        ""
        (string-append "<p class=\"page-meta\">"
                       (string-join bits " · ")
                       "</p>"))))

(define (iso-date-from-keyword value)
  (iso-date value))

;;; Rail from rendered content

(define rail-minimum-headings 3)

(define (tag-tokenize html)
  "Return a list of (TAG ATTRS START END) for every HTML tag in HTML."
  (let loop ((pos 0) (out '()))
    (let ((m (string-match "<(/?)([a-zA-Z0-9]+)([^>]*)>" html pos)))
      (if m
          (loop (match:end m)
                (cons (list (match:substring m 2)
                            (match:substring m 3)
                            (string-downcase (match:substring m 1))
                            (match:start m)
                            (match:end m))
                      out))
          (reverse out)))))

(define (attr-value attrs name)
  (let* ((pat (string-append name "=\"([^\"]*)\""))
         (m (string-match pat attrs)))
    (and m (match:substring m 1))))

(define (extract-headings html)
  "Extract (LEVEL ID TEXT) from h2/h3 headings outside closed details."
  (define (details-token? tok)
    (string=? (car tok) "details"))
  (define (closing-token? tok)
    (not (string-empty? (caddr tok))))
  (let ((tokens (tag-tokenize html)))
    (let loop ((tokens tokens) (hidden 0) (out '()))
      (if (null? tokens)
          (reverse out)
          (let* ((tok (car tokens))
                 (tag (car tok))
                 (attrs (cadr tok))
                 (closing (caddr tok))
                 (end (car (cddddr tok))))
            (cond
             ((and (details-token? tok) (not (closing-token? tok)))
              (let ((is-open (string-contains attrs "open")))
                (loop (cdr tokens)
                      (if is-open hidden (+ hidden 1))
                      out)))
             ((and (details-token? tok) (closing-token? tok))
              (loop (cdr tokens) (max 0 (- hidden 1)) out))
             ((and (= hidden 0)
                   (or (string=? tag "h2") (string=? tag "h3"))
                   (string-empty? closing))
              (let* ((close-pat (string-append "</" tag ">"))
                     (close-pos (string-contains html close-pat end)))
                (if close-pos
                    (let* ((inner (substring html end close-pos))
                           (id (or (attr-value attrs "id")
                                   (let ((am (string-match "<a[^>]*id=\"([^\"]*)\"" inner)))
                                     (and am (match:substring am 1)))))
                           (text (let* ((t (plain-text inner))
                                        (t (replace-all t "#" "")))
                                   (trim-string t))))
                      (if (and id (not (string-empty? text)))
                          (loop (cdr tokens) hidden
                                (cons (list (if (string=? tag "h2") 2 3)
                                            id text)
                                      out))
                          (loop (cdr tokens) hidden out)))
                    (loop (cdr tokens) hidden out))))
             (else (loop (cdr tokens) hidden out))))))))

(define (page-rail html)
  "Return the rail HTML for CONTENT, or #f when fewer than three headings."
  (let ((headings (if (and html (not (string-empty? html)))
                      (extract-headings html)
                      '())))
    (if (< (length headings) rail-minimum-headings)
        #f
        (string-append
         "<aside class=\"article-rail\">"
         "<p class=\"article-rail-title\">on this page</p>"
         "<ol class=\"article-rail-list\">"
         (apply string-append
                (map (lambda (h)
                       (let ((level (car h)) (id (cadr h)) (text (caddr h)))
                         (format #f "<li class=\"~a\"><a class=\"article-rail-link\" href=\"#~a\">~a</a></li>"
                                 (if (= level 3)
                                     "article-rail-item is-sub"
                                     "article-rail-item")
                                 (escape-html id) (escape-html text))))
                     headings))
         "</ol></aside>"))))

(define (page-rail-html html)
  (or (page-rail html) ""))
