;;; jfw/search.scm --- the static JSON search index

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw search)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 regex)
  #:use-module (json)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-index string-index-right))
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw blog)
  #:use-module (jfw site-config)
  #:export (search-index-name search-files search-text search-date
            search-document search-documents search-json-record
            search-index-json write-search-index))

(define search-index-name "search.json")

(define (search-files)
  "Return every Org file under the docs directory, sorted."
  (let ((root (string-append (project-root) (site-ref 'docs-directory))))
    (sort
     (let walk ((dir root))
       (append-map
        (lambda (name)
          (let ((full (string-append dir "/" name)))
            (cond
             ((directory? full)
              (if (string-prefix? "." name) '() (walk full)))
             ((string-suffix? ".org" name) (list full))
             (else '()))))
        (read-directory dir)))
     string<?)))

(define (cleanup-org-for-search source)
  (let* ((lines (string-split source #\newline))
         (kept (filter-map
                (lambda (line)
                  (cond
                   ((string-prefix? "#+" line) #f)
                   ((string-prefix? "# " line) #f)
                   (else
                    (let ((m (string-match "^\\*+[[:space:]]+(.*)$" line)))
                      (if m (match:substring m 1) line)))))
                lines))
         (text (string-join kept "\n"))
         (text (string-regexp-replace
                "\\[\\[[^]]*\\]\\[([^]]*)\\]\\]" text
                (lambda (m) (match:substring m 1))))
         (text (string-regexp-replace
                "\\[\\[([^]]*)\\]\\]" text
                (lambda (m) (match:substring m 1))))
         (text (string-regexp-replace "[[:space:]]+" text " ")))
    (trim-string text)))

(define (search-text file)
  (and file (file-exists? file)
       (cleanup-org-for-search (read-file file))))

(define (search-date file)
  (let ((parts (date-parts (org-keyword file "date"))))
    (and parts
         (format #f "~4,'0d-~2,'0d-~2,'0d" (car parts) (cadr parts) (caddr parts)))))

(define (search-document file)
  "Return the search document alist for FILE, or #f for a stub."
  (if (org-keyword file "redirect")
      #f
      (let ((url (file-page-path file)))
        (list (cons 'url url)
              (cons 'title (plain-text (or (org-keyword file "title")
                                           (let* ((base (basename file))
                                                  (dot (string-index-right base #\.)))
                                             (if dot (substring base 0 dot) base)))))
              (cons 'section (page-kicker url))
              (cons 'date (search-date file))
              (cons 'keywords (article-keyword-list file))
              (cons 'text (search-text file))))))

(define (search-documents)
  (sort (filter-map search-document (search-files))
        (lambda (a b)
          (string<? (or (assq-ref a 'url) "") (or (assq-ref b 'url) "")))))

(define (assq-ref alist key)
  (let ((pair (assq key alist)))
    (and pair (cdr pair))))

(define (search-json-record document)
  (append
   (list (cons "url" (or (assq-ref document 'url) ""))
         (cons "title" (or (assq-ref document 'title) ""))
         (cons "section" (or (assq-ref document 'section) "")))
   (let ((date (assq-ref document 'date)))
     (if date (list (cons "date" date)) '()))
   (list (cons "keywords" (list->vector (or (assq-ref document 'keywords) '())))
         (cons "text" (or (assq-ref document 'text) "")))))

(define (search-index-json documents)
  (scm->json-string (list->vector (map search-json-record documents))))

(define* (write-search-index #:optional directory)
  "Write search.json into DIRECTORY (default the output directory), return page count."
  (let* ((dir (or directory
                  (string-append (project-root) (site-ref 'output-directory) "/")))
         (dir (if (string-suffix? "/" dir) dir (string-append dir "/")))
         (documents (search-documents)))
    (unless (and (file-exists? dir) (directory? dir))
      (error "Search index: ~a is not a directory" dir))
    (write-file (string-append dir search-index-name)
                (search-index-json documents))
    (format (current-error-port) "search index: ~a pages in ~a~%"
            (length documents) dir)
    (length documents)))
