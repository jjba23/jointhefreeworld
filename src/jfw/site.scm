;;; jfw/site.scm --- the complete static site build

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw site)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix?))
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw blog)
  #:use-module (jfw search)
  #:use-module (jfw cards)
  #:use-module (jfw export)
  #:export (all-org-files copy-tree publish-site! write-rss))

(define (all-org-files)
  "Return every .org file under docs/ as absolute paths, sorted."
  (let ((root (string-append (project-root) "docs")))
    (sort
     (let walk ((dir root))
       (append-map
        (lambda (name)
          (let ((full (string-append dir "/" name)))
            (cond
             ((directory? full)
              (if (string-prefix? "." name) '() (walk full)))
             ((and (string-suffix? ".org" name) (regular-file? full))
              (list full))
             (else '()))))
        (read-directory dir)))
     string<?)))

(define (copy-tree src dest)
  "Copy the file or directory SRC to DEST."
  (cond
   ((regular-file? src)
    (mkdir-p (dirname dest))
    (copy-file src dest))
   ((directory? src)
    (mkdir-p dest)
    (for-each (lambda (name)
                (unless (member name '("." ".."))
                  (copy-tree (string-append src "/" name)
                             (string-append dest "/" name))))
              (read-directory src)))))

(define (rss-escape text)
  (escape-html (or text "")))

(define month-short
  #("Jan" "Feb" "Mar" "Apr" "May" "Jun"
    "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))

(define weekday-short
  #("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"))

(define (weekday-number year month day)
  (let* ((t #(0 3 2 5 0 3 5 1 4 6 2 4))
         (y (if (< month 3) (- year 1) year)))
    (modulo (+ y (quotient y 4) (- (quotient y 100))
               (quotient y 400) (vector-ref t (- month 1)) day)
            7)))

(define (rss-pub-date date)
  "Return DATE as an RFC 1123 timestamp at 23:00 UTC, or the epoch."
  (let ((parts (date-parts date)))
    (if parts
        (let ((year (car parts)) (month (cadr parts)) (day (caddr parts)))
          (format #f "~a, ~2,'0d ~a ~4,'0d 23:00:00 GMT"
                  (vector-ref weekday-short (weekday-number year month day))
                  day
                  (vector-ref month-short (- month 1))
                  year))
        "Thu, 01 Jan 1970 00:00:00 GMT")))

(define (rss-item article)
  (let* ((url (assq-ref-helper article 'url))
         (link (absolute-url url))
         (title (or (assq-ref-helper article 'title) ""))
         (description (or (assq-ref-helper article 'description) ""))
         (date (assq-ref-helper article 'date)))
    (string-append
     "    <item>\n"
     (format #f "      <title>~a</title>\n" (rss-escape title))
     (format #f "      <link>~a</link>\n" (rss-escape link))
     (format #f "      <guid isPermaLink=\"true\">~a</guid>\n" (rss-escape link))
     (format #f "      <pubDate>~a</pubDate>\n" (rss-pub-date date))
     (if (not (string-empty? description))
         (format #f "      <description>~a</description>\n" (rss-escape description))
         "")
     "    </item>\n")))

(define (assq-ref-helper alist key)
  (let ((pair (assq key alist)))
    (and pair (cdr pair))))

(define (write-rss directory)
  "Write rss.xml for every published blog article into DIRECTORY."
  (let* ((articles (filter (lambda (article)
                             (not (string=? (or (assq-ref-helper article 'url) "")
                                            "/blog/articles/personal/jointhefreeworld-code-of-conduct/")))
                           (filter (lambda (article)
                                     (not (string=? (or (assq-ref-helper article 'url) "")
                                                    "/blog/articles/personal/jointhefreeworld-ai-policy/")))
                                   (blog-articles))))
         (xml (string-append
               "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
               "<rss version=\"2.0\">\n"
               "  <channel>\n"
               "    <title>jointhefreeworld news</title>\n"
               (format #f "    <link>~a/</link>\n" (rss-escape (site-url)))
               "    <description>News and Insights from the jointhefreeworld and jjba23 projects!</description>\n"
               "    <language>en</language>\n"
               "    <author>Josep Bigorra</author>\n"
               (apply string-append (map rss-item articles))
               "  </channel>\n"
               "</rss>\n")))
    (write-file (string-append directory "rss.xml") xml)
    (format (current-error-port) "rss feed: ~a articles~%" (length articles))
    (length articles)))

(define (publish-site!)
  "Build the complete site into ./public from ./docs and ./static."
  (let* ((root (project-root))
         (public (string-append root "public/"))
         (files (all-org-files)))
    (mkdir-p public)
    (reset-blog-cache!)
    (format (current-error-port) "pages: exporting ~a Org files~%" (length files))
    (let loop ((remaining files) (count 0))
      (unless (null? remaining)
        (let* ((file (car remaining))
               (page (export-org-page file)))
          (format (current-error-port) "page: ~a -> ~a~%"
                  (basename file) (publish-path file))
          (loop (cdr remaining) (+ count 1)))))
    (copy-tree (string-append root "static") (string-append public "static"))
    (when (file-exists? (string-append root "static/robots.txt"))
      (copy-tree (string-append root "static/robots.txt")
                 (string-append public "robots.txt")))
    (when (file-exists? (string-append root "static/sitemap.xml"))
      (copy-tree (string-append root "static/sitemap.xml")
                 (string-append public "sitemap.xml")))
    (report-listings)
    (report-og-cards)
    (let ((pages (write-search-index public)))
      (catch #t
        (lambda () (write-rss public))
        (lambda (key . args)
          (format (current-error-port) "RSS feed build failed: ~a ~s~%" key args)))
      (format (current-error-port) "site: ~a pages written to ~a~%" pages public)
      pages)))
