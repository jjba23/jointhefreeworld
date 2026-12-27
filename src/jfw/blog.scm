;;; jfw/blog.scm --- blog articles, listings and article chrome

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw blog)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 regex)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-index string-index-right))
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw site-config)
  #:export (articles-directory highlight-off listings keyword-slug
            article-files article-metadata blog-articles
            listing-articles listing-entry-html listing-html
            article-by-url articles-share-keyword-p article-related
            article-neighbours article-link-html article-neighbours-html
            article-related-html article-chrome-html
            archive-groups blog-archive-html keyword-index
            blog-keyword-index-html report-listings reset-blog-cache!
            related-articles-limit))

(define (articles-directory)
  (site-ref 'articles-directory))

(define highlight-off '("no" "nil" "false" "0"))
(define listings '("highlighted" "category" "archive" "keywords"))
(define related-articles-limit 3)

(define listing-entries-written 0)
(define listing-pages-written 0)

(define (article-files)
  "Return every published blog article file, sorted by path."
  (let* ((root (string-append (project-root) (articles-directory)))
         (categories (filter (lambda (name)
                               (not (string-prefix? "." name)))
                             (read-directory root))))
    (sort
     (append-map
      (lambda (category)
        (let ((dir (string-append root "/" category)))
          (if (directory? dir)
              (filter-map
               (lambda (name)
                 (let ((full (string-append dir "/" name)))
                   (and (string-suffix? ".org" name)
                        (not (string=? name "index.org"))
                        (regular-file? full)
                        full)))
               (read-directory dir))
              '())))
      categories)
     string<?)))

(define (keyword-slug keyword)
  "Return a stable fragment for KEYWORD."
  (let* ((lower (string-downcase keyword))
         (slug (string-regexp-replace "[^a-z0-9]+" lower "-")))
    (trim-chars slug "-")))

(define (trim-chars s chars)
  "Trim characters in CHARS from both ends of S (CHARS may be a string of chars)."
  (let* ((n (string-length s))
         (test (lambda (c)
                 (if (char? chars)
                     (char=? c chars)
                     (string-index chars c))))
         (start (let loop ((i 0))
                  (if (and (< i n) (test (string-ref s i))) (loop (+ i 1)) i)))
         (end (let loop ((i n))
                (if (and (> i start) (test (string-ref s (1- i)))) (loop (1- i)) i))))
    (substring s start end)))

(define (article-metadata file)
  "Return the metadata alist for the article in FILE, or #f for a stub."
  (if (org-keyword file "redirect")
      #f
      (let* ((title (org-keyword file "title"))
             (date (org-keyword file "date"))
             (highlight (org-keyword file "HIGHLIGHT"))
             (category (basename (dirname file))))
        (list (cons 'file file)
              (cons 'title (and title (plain-text title)))
              (cons 'date date)
              (cons 'date-key (date-sort-key date))
              (cons 'date-display (date-display date))
              (cons 'iso (iso-date date))
              (cons 'description (plain-text (org-keyword file "description")))
              (cons 'category category)
              (cons 'keywords (article-keyword-list file))
              (cons 'url (file-page-path file))
              (cons 'highlight
                    (and highlight
                         (not (member (string-downcase (trim-chars highlight " \t\r\n"))
                                      highlight-off))))))))

(define blog-articles-cache #f)

(define (reset-blog-cache!)
  (set! blog-articles-cache #f))

(define (blog-articles)
  "Return article alists, newest first."
  (unless blog-articles-cache
    (set! blog-articles-cache
          (sort (filter-map article-metadata (article-files))
                (lambda (a b)
                  (let ((ka (assq-ref a 'date-key))
                        (kb (assq-ref b 'date-key)))
                    (cond
                     ((and ka kb (not (= ka kb))) (> ka kb))
                     ((and ka (not kb)) #t)
                     ((and kb (not ka)) #f)
                     (else (string<? (or (assq-ref a 'title) "")
                                     (or (assq-ref b 'title) "")))))))))
  blog-articles-cache)

(define (assq-ref alist key)
  (let ((pair (assq key alist)))
    (and pair (cdr pair))))

(define (listing-articles kind path)
  "Return the articles shown by listing KIND on the page at PATH."
  (cond
   ((string=? (string-downcase (or kind "")) "highlighted")
    (filter (lambda (article) (assq-ref article 'highlight)) (blog-articles)))
   ((string=? (string-downcase (or kind "")) "category")
    (let ((category (section-slug path)))
      (and category
           (filter (lambda (article)
                     (string=? (or (assq-ref article 'category) "") category))
                   (blog-articles)))))
   (else
    (format (current-error-port)
            "listing: ~a asks for a listing this build does not know: ~a or ~a or ~a or ~a~%"
            (or path "a page") "highlighted" "category" "archive" "keywords")
    #f)))

(define (article-iso-date article)
  "Return ARTICLE's date as YYYY-MM-DD, or #f."
  (let ((iso (or (assq-ref article 'iso)
                 (iso-date (assq-ref article 'date)))))
    (and iso (not (string-empty? iso)) iso)))

(define (listing-entry-html article)
  (string-append
   "<p>\n"
   (let ((iso (article-iso-date article)))
     (if iso
         (format #f "<span class=\"timestamp-wrapper\"><time class=\"timestamp\" datetime=\"~a\">~a</time> </span> "
                 (escape-html iso) (escape-html iso))
         ""))
   (format #f "<a href=\"~a\">~a</a>"
           (escape-html (assq-ref article 'url))
           (escape-html (or (assq-ref article 'title) "")))
   (let ((description (assq-ref article 'description)))
     (if (and description (not (string-empty? description)))
         (string-append " - " (escape-html description))
         ""))
   "\n</p>\n"))

(define (listing-html kind path)
  (let* ((k (string-downcase (or kind "")))
         (html (cond
                ((string=? k "archive") (blog-archive-html))
                ((string=? k "keywords") (blog-keyword-index-html))
                (else
                 (let ((articles (listing-articles k path)))
                   (and articles
                        (string-concatenate (map listing-entry-html articles))))))))
    (when html
      (set! listing-pages-written (+ listing-pages-written 1))
      (set! listing-entries-written
            (+ listing-entries-written
               (cond
                ((string=? k "archive") (length (blog-articles)))
                ((string=? k "keywords") (length (keyword-index (blog-articles))))
                (else (length (or (listing-articles k path) '())))))))
    html))

;;; Related articles and neighbours

(define (article-by-url url)
  (find (lambda (article) (string=? (or (assq-ref article 'url) "") url))
        (blog-articles)))

(define (articles-share-keyword-p article other)
  (let ((theirs (map string-downcase (or (assq-ref other 'keywords) '()))))
    (any (lambda (word) (member (string-downcase word) theirs))
         (or (assq-ref article 'keywords) '()))))

(define* (article-related article #:optional (limit related-articles-limit))
  (let* ((category (assq-ref article 'category))
         (scored
          (filter-map
           (lambda (other)
             (if (string=? (or (assq-ref other 'url) "")
                           (or (assq-ref article 'url) ""))
                 #f
                 (let ((score (+ (if (articles-share-keyword-p article other) 3 0)
                                 (if (equal? category (assq-ref other 'category)) 1 0))))
                   (and (> score 0) (cons score other)))))
           (blog-articles)))
         (sorted (sort scored
                       (lambda (a b)
                         (if (= (car a) (car b))
                             (> (or (assq-ref (cdr a) 'date-key) 0)
                                (or (assq-ref (cdr b) 'date-key) 0))
                             (> (car a) (car b)))))))
    (map cdr (take sorted (min limit (length sorted))))))

(define (article-neighbours article)
  (let* ((articles (blog-articles))
         (index (let loop ((ls articles) (i 0))
                  (cond ((null? ls) #f)
                        ((equal? (car ls) article) i)
                        (else (loop (cdr ls) (+ i 1)))))))
    (and index
         (cons (and (> index 0) (list-ref articles (- index 1)))
               (and (< (+ index 1) (length articles))
                    (list-ref articles (+ index 1)))))))

(define (article-link-html article)
  (format #f "<a href=\"~a\">~a</a>"
          (escape-html (assq-ref article 'url))
          (escape-html (or (assq-ref article 'title) ""))))

(define (article-neighbours-html article)
  (let* ((neighbours (article-neighbours article))
         (newer (and neighbours (car neighbours)))
         (older (and neighbours (cdr neighbours))))
    (and (or newer older)
      (string-append
       "<nav class=\"jfw-article-neighbours\" aria-label=\"More articles\">\n"
       (if older
           (format #f "<a class=\"jfw-article-neighbour is-previous\" href=\"~a\" rel=\"prev\"><span class=\"jfw-article-neighbour-label\">previous</span><span class=\"jfw-article-neighbour-title\">~a</span></a>\n"
                   (escape-html (assq-ref older 'url))
                   (escape-html (or (assq-ref older 'title) "")))
           "<span></span>\n")
       (if newer
           (format #f "<a class=\"jfw-article-neighbour is-next\" href=\"~a\" rel=\"next\"><span class=\"jfw-article-neighbour-label\">next</span><span class=\"jfw-article-neighbour-title\">~a</span></a>\n"
                   (escape-html (assq-ref newer 'url))
                   (escape-html (or (assq-ref newer 'title) "")))
           "<span></span>\n")
       "</nav>\n"))))

(define (article-related-html article)
  (let ((related (article-related article)))
    (and (pair? related)
      (string-append
       "<section class=\"jfw-related\" aria-label=\"Related reading\">\n"
       "<h2 class=\"jfw-related-title\">related reading</h2>\n"
       "<ul class=\"jfw-related-list\">\n"
       (string-concatenate
        (map (lambda (other)
               (format #f "<li>~a</li>\n" (article-link-html other)))
             related))
       "</ul>\n"
       "</section>\n"))))

(define (article-chrome-html path)
  (let ((article (and (article-path-p path) (article-by-url path))))
    (and article
         (let ((chrome (string-append
                        (or (article-neighbours-html article) "")
                        (or (article-related-html article) ""))))
           (and (not (string-empty? chrome)) chrome)))))

;;; Archive and keywords

(define (archive-groups articles)
  "Group ARTICLES by year, newest year first, undated last."
  (let ((years '())
        (undated '()))
    (for-each
     (lambda (article)
       (let ((key (assq-ref article 'date-key)))
         (if key
             (let* ((year (number->string (quotient key 10000)))
                    (entry (assoc year years)))
               (if entry
                   (set-cdr! entry (append (cdr entry) (list article)))
                   (set! years (append years (list (cons year (list article)))))))
             (set! undated (append undated (list article))))))
     articles)
    (let ((sorted (sort years
                        (lambda (a b) (string>? (car a) (car b))))))
      (if (null? undated) sorted (append sorted (list (cons "Undated" undated)))))))

(define (archive-entry-html article)
  (let ((iso (or (article-iso-date article) ""))
        (label (or (section-label (assq-ref article 'url)) "")))
    (format #f "<li><time datetime=\"~a\">~a</time> ~a <span class=\"jfw-archive-category\">~a</span></li>\n"
            (escape-html iso)
            (escape-html iso)
            (article-link-html article)
            (escape-html label))))

(define (archive-group-html group)
  (let ((label (car group)))
    (string-append
     (format #f "<section class=\"jfw-archive-year\">\n<h2 id=\"~a\">~a</h2>\n<ul>\n"
             (keyword-slug label) (escape-html label))
     (string-concatenate (map archive-entry-html (cdr group)))
     "</ul>\n</section>\n")))

(define (blog-archive-html)
  (let ((articles (blog-articles)))
    (and (pair? articles)
         (string-append
          "<div class=\"jfw-archive\">\n"
          (string-concatenate (map archive-group-html (archive-groups articles)))
          "</div>\n"))))

(define (keyword-index articles)
  "Return ((KEYWORD . ARTICLES) ...), most used first, ties alphabetical."
  (let ((by-key (make-hash-table))
        (spelling (make-hash-table)))
    (for-each
     (lambda (article)
       (for-each
        (lambda (word)
          (let ((key (string-downcase word)))
            (unless (hash-ref spelling key)
              (hash-set! spelling key word))
            (hash-set! by-key key
                       (append (or (hash-ref by-key key) '()) (list article)))))
        (or (assq-ref article 'keywords) '())))
     articles)
    (sort (map (lambda (key)
                 (cons (hash-ref spelling key) (hash-ref by-key key)))
               (hash-map->list (lambda (k v) k) by-key))
          (lambda (a b)
            (if (= (length (cdr a)) (length (cdr b)))
                (string<? (string-downcase (car a)) (string-downcase (car b)))
                (> (length (cdr a)) (length (cdr b))))))))

(define (blog-keyword-index-html)
  (let ((index (keyword-index (blog-articles))))
    (and (pair? index)
         (string-append
          "<div class=\"jfw-keywords\">\n"
          "<ul class=\"jfw-keyword-cloud\">\n"
          (string-concatenate
           (map (lambda (entry)
                  (format #f "<li><a href=\"#~a\">~a <span class=\"jfw-keyword-count\">~a</span></a></li>\n"
                          (keyword-slug (car entry))
                          (escape-html (car entry))
                          (length (cdr entry))))
                (sort (append index '())
                      (lambda (a b)
                        (string<? (string-downcase (car a))
                                  (string-downcase (car b)))))))
          "</ul>\n"
          (string-concatenate
           (map (lambda (entry)
                  (string-append
                   (format #f "<section class=\"jfw-keyword-group\">\n<h2 id=\"~a\">~a</h2>\n<ul>\n"
                           (keyword-slug (car entry)) (escape-html (car entry)))
                   (string-concatenate
                    (map (lambda (article)
                           (format #f "<li>~a</li>\n" (article-link-html article)))
                         (cdr entry)))
                   "</ul>\n</section>\n"))
                index))
          "</div>\n"))))

(define (report-listings)
  (let ((articles (blog-articles)))
    (format (current-error-port) "blog keywords: ~a in use~%" (length (keyword-index articles)))
    (format (current-error-port)
            "blog listings: ~a articles, ~a highlighted, ~a entries on ~a pages~%"
            (length articles)
            (length (filter (lambda (a) (assq-ref a 'highlight)) articles))
            listing-entries-written listing-pages-written)
    (for-each
     (lambda (article)
       (unless (assq-ref article 'date-key)
         (format (current-error-port)
                 "blog listing: ~a has no readable #+DATE:, so it is listed last~%"
                 (basename (assq-ref article 'file)))))
     articles)))
