;;; jfw/core.scm --- constants and text helpers for the site build

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw core)
  #:declarative? #t
  #:use-module (ice-9 regex)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (jfw site-config)
  #:export (project-root site-url brand-line site-title default-description
            og-image og-image-width og-image-height og-image-alt
            robots-indexable robots-stub
            font-assets-url critical-fonts font-preloads
            theme-storage-key theme-init-script theme-colors theme-color-metas
            theme-toggle-html search-box-html
            video-iframe-format embed-video
            page-script-alist page-scripts
            speculation-rules
            html-entities decode-html-entity plain-text bound-words
            escape-html html-escape-svg
            section-labels humanize
            org-keyword keyword-list article-keyword-list
            date-parts date-sort-key date-display iso-date display-date
            make-heading-anchor-name
            estimate-reading-time
            commit-hash git-file-date
            html->text strip-tags decode-entities
            string-regexp-replace run-command
            replace-all trim-string string-empty?
            read-file write-file write-file-if-changed
            ensure-directory mkdir-p directory? regular-file? read-directory))

;;; Locale
;; The regexp engine indexes matches by characters only when the process
;; locale is a real UTF-8 locale.  Under the C locale Guile returns byte
;; offsets, which breaks every match:substring on text with em dashes or
;; emoji.  Pick a UTF-8 locale that this machine actually has.

(define (install-utf8-locale!)
  (let loop ((names '("C.UTF-8" "en_US.UTF-8" "en_US.utf8" "C.utf8")))
    (unless (null? names)
      (if (catch #t
            (lambda () (setlocale LC_ALL (car names)))
            (lambda args #f))
          (car names)
          (loop (cdr names))))))

(install-utf8-locale!)

;;; Basic paths and identity

(define (project-root)
  (let ((cwd (getcwd)))
    (if (string-suffix? "/" cwd) cwd (string-append cwd "/"))))

(define (string-empty? s)
  (or (not s) (= (string-length s) 0)))

(define (trim-string s)
  (if (not s)
      ""
      (let* ((n (string-length s))
             (start (let loop ((i 0))
                      (if (and (< i n)
                               (char-set-contains? char-set:whitespace (string-ref s i)))
                          (loop (+ i 1))
                          i)))
             (end (let loop ((i n))
                    (if (and (> i start)
                             (char-set-contains? char-set:whitespace (string-ref s (1- i))))
                        (loop (1- i))
                        i))))
        (substring s start end))))

(define (replace-all text from to)
  "Replace every occurrence of FROM in TEXT with TO."
  (if (or (string-empty? from) (not (string-contains text from)))
      text
      (let loop ((start 0) (pieces '()))
        (let ((at (string-contains text from start)))
          (if at
              (loop (+ at (string-length from))
                    (cons to (cons (substring text start at) pieces)))
              (string-concatenate
               (reverse (cons (substring text start (string-length text))
                              pieces))))))))

(define (read-file path)
  "Read PATH as UTF-8 text, independent of the process locale."
  (let ((port (open-input-file path #:encoding "UTF-8")))
    (dynamic-wind
      (lambda () #t)
      (lambda () (get-string-all port))
      (lambda () (close-input-port port)))))

(define (write-file path content)
  "Write CONTENT to PATH as UTF-8 text, independent of the process locale."
  (let ((port (open-output-file path #:encoding "UTF-8")))
    (dynamic-wind
      (lambda () #t)
      (lambda () (display content port))
      (lambda () (close-output-port port)))))

(define (write-file-if-changed path content)
  "Write CONTENT to PATH only when it differs.  Return #t when written."
  (let ((existing (and (file-exists? path) (read-file path))))
    (if (equal? existing content)
        #f
        (begin
          (mkdir-p (dirname path))
          (write-file path content)
          #t))))

(define (ensure-directory path)
  (unless (file-exists? path)
    (mkdir path)))

(define (directory? path)
  "Return #t when PATH is an existing directory."
  (catch #t
    (lambda () (eq? (stat:type (stat path)) 'directory))
    (lambda args #f)))

(define (regular-file? path)
  "Return #t when PATH is an existing regular file."
  (catch #t
    (lambda () (eq? (stat:type (stat path)) 'regular))
    (lambda args #f)))

(define (read-directory dir)
  "Return the names in DIR, excluding . and .. ."
  (let ((port (opendir dir)))
    (let loop ((names '()))
      (let ((name (readdir port)))
        (if (eof-object? name)
            (begin (closedir port) (reverse names))
            (if (member name '("." ".."))
                (loop names)
                (loop (cons name names))))))))

(define (mkdir-p path)
  "Create PATH and its parents."
  (unless (or (string-empty? path) (string=? path "/") (file-exists? path))
    (mkdir-p (dirname path))
    (catch 'system-error
      (lambda () (mkdir path))
      (lambda args #f))))

(define (site-url)
  "Return the absolute root this build should point its metadata at.
The CI environment variable chooses the published host; a local build
answers at the development address instead."
  (if (string=? (or (getenv "CI") "") "true")
      (site-ref 'url)
      (site-ref 'local-url)))

(define (brand-line)
  (site-ref 'line))

(define (site-title)
  (site-ref 'title))

(define (default-description)
  (site-ref 'description))

(define (og-image)
  (site-ref 'share-image))

(define (og-image-width)
  (site-ref 'og-image-width))

(define (og-image-height)
  (site-ref 'og-image-height))

(define (og-image-alt)
  (format #f "~a — ~a" (site-ref 'name) (brand-line)))

(define robots-indexable
  "index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1")
(define robots-stub "noindex, follow")

(define (font-assets-url)
  (site-ref 'fonts-url))

(define (critical-fonts)
  (site-ref 'critical-fonts))

(define (font-preloads)
  (apply string-append
         (map (lambda (file)
                (format #f "<link rel=\"preload\" as=\"font\" type=\"font/woff2\" crossorigin=\"anonymous\" href=\"~a/~a\">"
                        (font-assets-url) file))
              (critical-fonts))))

(define (theme-storage-key)
  (site-ref 'theme-storage-key))

(define (theme-ids)
  (map car (site-ref 'themes)))

(define (theme-init-script)
  (string-append
   "(function(){try{var t=localStorage.getItem(\"" (theme-storage-key) "\");"
   "if(t&&[" (string-join (map (lambda (id) (format #f "\"~a\"" id)) (theme-ids)) ",")
   "].indexOf(t)>-1&&t!==\"system\"){document.documentElement.setAttribute(\"data-theme\",t);}}"
   "catch(e){}document.documentElement.setAttribute(\"data-js\",\"on\");})();"))

(define (theme-colors)
  (site-ref 'theme-colors))

(define (theme-color-metas)
  (apply string-append
         (map (lambda (pair)
                (format #f "<meta name=\"theme-color\" content=\"~a\" media=\"(prefers-color-scheme: ~a)\">"
                        (cdr pair) (car pair)))
              (theme-colors))))

(define speculation-rules
  "\n{\n  \"prerender\": [\n    {\n      \"where\": {\n        \"selector_matches\": \"a\"\n      }\n    }\n  ]\n}\n")

(define video-iframe-format
  (string-append "<div class=\"video\">"
                 "  <iframe src=\"https://www.youtube.com/embed/~a\" allowfullscreen></iframe>"
                 "</div>"))

(define (embed-video video-id)
  (replace-all video-iframe-format "~a" video-id))

;;; HTML text helpers

(define html-entities
  '(("amp" . "&") ("lt" . "<") ("gt" . ">") ("quot" . "\"")
    ("apos" . "'") ("nbsp" . " ") ("hellip" . "…") ("mdash" . "—")
    ("ndash" . "–") ("lsquo" . "‘") ("rsquo" . "’") ("ldquo" . "“")
    ("rdquo" . "”") ("times" . "×") ("copy" . "©")))

(define (decode-html-entity match)
  (let ((entity (assoc (match:substring match 1) html-entities)))
    (if entity (cdr entity) (match:substring match 0))))

(define (string-regexp-replace pattern text replacement)
  "Replace all matches of PATTERN in TEXT.  REPLACEMENT is a string or
a procedure taking the match."
  (regexp-substitute/global
   #f pattern text 'pre
   (if (procedure? replacement)
       replacement
       (lambda (m) replacement))
   'post))

(define (strip-tags html)
  "Remove HTML tags, replacing each with a single space."
  (let ((n (string-length html)))
    (string-concatenate
     (let loop ((i 0) (start 0) (pieces '()))
       (let ((lt (string-index html #\< i)))
         (if lt
             (let ((gt (string-index html #\> (+ lt 1))))
               (if gt
                   (loop (+ gt 1) (+ gt 1)
                         (cons " " (cons (substring html start lt) pieces)))
                   (reverse (cons (substring html start n) pieces))))
             (reverse (cons (substring html start n) pieces))))))))

(define (decode-entities text)
  (if (not (string-contains text "&"))
      text
      (let* ((text (string-regexp-replace "&([a-zA-Z]+);" text decode-html-entity))
             (text (string-regexp-replace
                    "&#([0-9]+);" text
                    (lambda (m)
                      (let ((n (string->number (match:substring m 1))))
                        (if (and n (> n 0) (<= n #x10ffff))
                            (string (integer->char n))
                            (match:substring m 0)))))))
        text)))

(define (collapse-whitespace text)
  "Collapse runs of whitespace to one space and trim the ends."
  (let ((n (string-length text)))
    (let loop ((i 0) (out '()) (space #f) (started #f))
      (if (= i n)
          (list->string (reverse out))
          (let ((c (string-ref text i)))
            (if (char-set-contains? char-set:whitespace c)
                (loop (+ i 1) out (if started #t #f) started)
                (loop (+ i 1)
                      (if (and space started)
                          (cons c (cons #\space out))
                          (cons c out))
                      #f #t)))))))

(define (plain-text html)
  "Return HTML with tags stripped, entities decoded and space collapsed."
  (and html
       (collapse-whitespace (decode-entities (strip-tags html)))))

(define (html->text html)
  (plain-text html))

(define (escape-html text)
  (if (not text)
      ""
      (call-with-output-string
        (lambda (port)
          (string-for-each
           (lambda (c)
             (case c
               ((#\&) (display "&amp;" port))
               ((#\<) (display "&lt;" port))
               ((#\>) (display "&gt;" port))
               ((#\") (display "&quot;" port))
               ((#\') (display "&#39;" port))
               (else (write-char c port))))
           text)))))

(define (html-escape-svg text)
  "Escape TEXT for XML/SVG, using &apos; for apostrophes."
  (if (not text)
      ""
      (call-with-output-string
        (lambda (port)
          (string-for-each
           (lambda (c)
             (case c
               ((#\&) (display "&amp;" port))
               ((#\<) (display "&lt;" port))
               ((#\>) (display "&gt;" port))
               ((#\") (display "&quot;" port))
               ((#\') (display "&apos;" port))
               (else (write-char c port))))
           text)))))

(define (bound-words text limit)
  "Return TEXT shortened to at most LIMIT characters, at a word boundary."
  (if (<= (string-length text) limit)
      text
      (let* ((cut (substring text 0 limit))
             (last (let loop ((i (1- (string-length cut))))
                     (cond ((< i 0) #f)
                           ((char=? (string-ref cut i) #\space) i)
                           (else (loop (1- i)))))))
        (string-append (trim-string (substring cut 0 (or last limit)))
                       "…"))))

;;; Site sections and articles

(define (section-labels)
  (site-ref 'section-labels))

(define (humanize slug)
  (let ((known (assoc slug (section-labels))))
    (if known
        (cdr known)
        (let ((s (replace-all slug "-" " ")))
          (string-join
           (map (lambda (word)
                  (if (string-empty? word)
                      ""
                      (string-append (string-upcase (substring word 0 1))
                                     (string-downcase (substring word 1 (string-length word))))))
                (string-split s #\space))
           " ")))))

;;; Metadata from Org sources

(define (org-keyword file name)
  "Return the value of #+NAME: in FILE, or #f when absent.
An empty value returns \"\"."
  (if (not (and file (string? file) (file-exists? file)))
      #f
      (let* ((lines (string-split (read-file file) #\newline))
             (want (string-downcase name)))
        (let loop ((ls lines))
          (cond
           ((null? ls) #f)
           ((not (and (>= (string-length (car ls)) 2)
                      (string=? (substring (car ls) 0 2) "#+")))
            (loop (cdr ls)))
           (else
            (let* ((line (car ls))
                   (colon (string-index line #\: 2)))
              (if (and colon
                                                      (string=? (string-downcase
                                          (trim-string (substring line 2 colon)))
                                         want))
                          (trim-string (substring line (+ colon 1) (string-length line)))
                  (loop (cdr ls))))))))))

(define (keyword-list keywords)
  "Return KEYWORDS (a comma-separated string) as trimmed strings."
  (and keywords
       (let* ((trimmed (trim-string keywords)))
         (and (not (string-empty? trimmed))
              (let ((words (filter (lambda (w) (not (string-empty? w)))
                                   (map trim-string (string-split trimmed #\,)))))
                (and (pair? words) words))))))

(define (article-keyword-list file)
  (keyword-list (org-keyword file "keywords")))

;;; Dates

(define (date-parts date)
  "Return (YEAR MONTH DAY) from an Org DATE value, or #f."
  (and date
       (let ((m (string-match "([0-9]{4})-([0-9]{2})-([0-9]{2})" date)))
         (and m
              (list (string->number (match:substring m 1))
                    (string->number (match:substring m 2))
                    (string->number (match:substring m 3)))))))

(define (date-sort-key date)
  (and=> (date-parts date)
         (lambda (parts)
           (+ (* (car parts) 10000)
              (* (cadr parts) 100)
              (caddr parts)))))

(define weekday-names #("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"))

(define (weekday-index year month day)
  ;; Sakamoto's method; 0 is Sunday.
  (let* ((t #(0 3 2 5 0 3 5 1 4 6 2 4))
         (y (if (< month 3) (- year 1) year)))
    (modulo (+ y (quotient y 4) (- (quotient y 100))
               (quotient y 400) (vector-ref t (- month 1)) day)
            7)))

(define (date-display date)
  "Return an article's DATE the way an index page shows it."
  (and date
       (let ((parts (date-parts date)))
         (if parts
             (format #f "~4,'0d-~2,'0d-~2,'0d ~a"
                     (car parts) (cadr parts) (caddr parts)
                     (vector-ref weekday-names
                                 (weekday-index (car parts) (cadr parts) (caddr parts))))
             date))))

(define (iso-date date)
  "Return DATE as YYYY-MM-DD, or #f."
  (and=> (date-parts date)
         (lambda (parts)
           (format #f "~4,'0d-~2,'0d-~2,'0d" (car parts) (cadr parts) (caddr parts)))))

(define (display-date date)
  "Return DATE as DD/MM/YYYY for the page hero, or #f."
  (and=> (date-parts date)
         (lambda (parts)
           (format #f "~2,'0d/~2,'0d/~4,'0d" (caddr parts) (cadr parts) (car parts)))))

;;; Heading anchors

(define (make-heading-anchor-name text)
  "Return the anchor name Org's site build gives TEXT."
  (let* ((s (string-downcase (or text "")))
         (s (replace-all s " " "-"))
         (chars (string->list s))
         (kept (filter (lambda (c)
                         (or (char-alphabetic? c) (char-numeric? c)
                             (char=? c #\-) (char=? c #\_)))
                       chars)))
    (list->string kept)))

;;; Reading time

(define (estimate-reading-time content)
  "Estimate reading time in whole minutes; at least 1."
  (let* ((words (string-tokenize (or content "") (char-set-complement char-set:whitespace)))
         (count (length words))
         (minutes (floor (/ count 130.0))))
    (max 1 (inexact->exact minutes))))

;;; Git

(define (run-command args)
  "Run a command with argument list ARGS and return its stdout, or #f."
  (catch #t
    (lambda ()
      (let* ((port (apply open-pipe* OPEN_READ args))
             (out (get-string-all port)))
        (close-pipe port)
        out))
    (lambda args #f)))

(define commit-hash-cache #f)

(define (commit-hash)
  "Return the short hash of HEAD, or \"unknown\"."
  (unless commit-hash-cache
    (let ((out (run-command '("git" "rev-parse" "--short" "HEAD"))))
      (let ((s (trim-string (or out ""))))
        (set! commit-hash-cache (if (string-empty? s) "unknown" s)))))
  commit-hash-cache)

(define git-date-cache (make-hash-table))

(define (git-file-date file)
  "Return the ISO author date of the last commit touching FILE, or #f."
  (and file (file-exists? file)
       (or (hash-ref git-date-cache file)
           (let* ((out (run-command (list "git" "log" "-1" "--format=%aI" "--" file)))
                  (s (trim-string (or out "")))
                  (answer (and (string-match "^[0-9]{4}-[0-9]{2}-[0-9]{2}" s)
                               s)))
             (hash-set! git-date-cache file answer)
             answer))))

;;; Page scripts

(define (page-script-alist)
  (site-ref 'scripts))

(define (page-scripts keyword-value)
  "Return the script tags requested by a #+SCRIPTS: value."
  (if (or (not keyword-value)
          (string-empty? (trim-string keyword-value)))
      ""
      (let* ((names (string-tokenize (replace-all (trim-string keyword-value) "," " ")
                                     (char-set-complement char-set:whitespace)))
             (tags (filter-map
                    (lambda (name)
                      (let ((tag (assoc (string-downcase name) (page-script-alist))))
                        (if tag
                            (cdr tag)
                            (begin
                              (format (current-error-port) "#+SCRIPTS: unknown script ~a~%" name)
                              #f))))
                    names)))
        (apply string-append tags))))

;;; Shared UI pieces used in the page template

(define (theme-groups)
  "Return the themes grouped by their group name, keeping the list's order."
  (let loop ((themes (site-ref 'themes)) (groups '()))
    (if (null? themes)
        groups
        (let* ((entry (car themes))
               (group (caddr entry))
               (existing (assoc group groups)))
          (loop (cdr themes)
                (if existing
                    (map (lambda (each)
                           (if (eq? each existing)
                               (cons group (append (cdr existing) (list entry)))
                               each))
                         groups)
                    (append groups (list (cons group (list entry))))))))))

(define (theme-option-html entry)
  (format #f "<option value=\"~a\">~a</option>"
          (escape-html (car entry)) (escape-html (cadr entry))))

(define (theme-toggle-html)
  "Return the navbar's theme selector: a quiet select with a palette mark.
It is hidden until the inline script marks the page as JS-capable, because a
theme only changes with a script and a dead control is worse than none."
  (string-append
   "<div class=\"theme-picker\" data-jfw-theme-toggle=\"true\">"
   "<span class=\"theme-picker-icon\" aria-hidden=\"true\">"
   "<svg viewBox=\"0 0 24 24\" width=\"16\" height=\"16\" fill=\"none\" stroke=\"currentColor\""
   " stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
   "<circle cx=\"12\" cy=\"12\" r=\"9\"/>"
   "<path d=\"M12 3a9 9 0 0 0 0 18z\" fill=\"currentColor\" stroke=\"none\"/>"
   "</svg></span>"
   "<select class=\"theme-picker-select\" name=\"jfw-theme\" aria-label=\"Colour theme\""
   " data-jfw-theme-select=\"true\">"
   (apply string-append
          (map (lambda (group)
                 (string-append
                  (format #f "<optgroup label=\"~a\">" (escape-html (car group)))
                  (apply string-append (map theme-option-html (cdr group)))
                  "</optgroup>"))
               (theme-groups)))
   "</select>"
   "<span class=\"theme-picker-chevron\" aria-hidden=\"true\">"
   "<svg viewBox=\"0 0 24 24\" width=\"12\" height=\"12\" fill=\"none\" stroke=\"currentColor\""
   " stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
   "<path d=\"m6 9 6 6 6-6\"/>"
   "</svg></span>"
   "</div>"))

(define (search-box-html)
  (string-append
   "<div class=\"site-search\" data-jfw-search=\"true\" data-jfw-index=\"/search.json\">"
   "<form class=\"site-search-form\" role=\"search\">"
   "<span class=\"site-search-icon\" aria-hidden=\"true\">"
   "<svg viewBox=\"0 0 24 24\" width=\"14\" height=\"14\" fill=\"none\" stroke=\"currentColor\""
   " stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
   "<circle cx=\"11\" cy=\"11\" r=\"7\"/>"
   "<path d=\"m20 20-3.6-3.6\"/>"
   "</svg></span>"
   (format #f "<input class=\"site-search-input\" type=\"search\" name=\"q\" placeholder=\"search the site\" autocomplete=\"off\" aria-label=\"~a\" data-jfw-search-input=\"true\">"
           (escape-html (site-ref 'search-label)))
   "</form>"
   "<div class=\"site-search-results\" id=\"jfw-search-results\" role=\"region\" aria-label=\"Search results\" data-jfw-search-results=\"true\" hidden=\"hidden\">"
   "<p class=\"site-search-status\" aria-live=\"polite\" data-jfw-search-status=\"true\"></p>"
   "<ul class=\"site-search-list\" data-jfw-search-list=\"true\"></ul>"
   "</div></div>"))
