;;; jfw-search.el --- jointhefreeworld build  -*- lexical-binding: t -*-

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:

;; Part of the site build.  The entry point is ./jointhefreeworld-site.el,
;; which installs the packages and requires this file after them; nothing
;; here is meant to be loaded on its own.
;;
;; The site is a set of pages and nothing else, so search has no server to
;; ask: there is no index to query at request time and no directory to walk.
;; The build reads ./docs once, while it already has every page in hand, and
;; leaves a JSON file beside the pages.  A reader's browser fetches that file
;; and filters it, so a search costs the server one static file.
;;
;; Only ./docs is read.  The build's own sources, the packages it installs and
;; the output it writes are not content, and a server directory is never
;; touched: the index describes the pages the site publishes, not whatever
;; happens to sit next to them.

;;; Code:

(require 'subr-x)
(require 'json)
(require 'jfw-core)
(require 'jfw-pages)
(require 'jfw-blog)

(defconst jfw/search-index-name "search.json"
  "File, at the site root, that the search box fetches.")

(defun jfw/search-files ()
  "Return the absolute name of every Org file under ./docs, sorted.
The site's content is these files.  Indexing them and nothing else is what
makes the index complete on one hand and free of the build's own sources on
the other."
  (sort (directory-files-recursively
         (file-name-as-directory (expand-file-name "docs/" jfw/project-root))
         "\\.org\\'")
        #'string<))

(defconst jfw/search-cleanup-rules
  '(("^#\\+.*$" . "")                     ; keywords, block fences and attrs
    ("^# .*$" . "")                       ; an Org comment is not content
    ("^\\*+[ \t]+" . "")                  ; a heading is its words, not its stars
    ("\\[\\[\\(?:[^]]*\\)\\]\\[\\([^]]*\\)\\]\\]" . "\\1") ; [[target][text]]
    ("\\[\\[\\([^]]*\\)\\]\\]" . "\\1"))                   ; [[target]]
  "What is removed from an Org source before it is indexed.
The two link rules are told apart by the text between the brackets, so a
link with no description keeps its target, which is all it has to say.")

(defun jfw/search-text (file)
  "Return the searchable text of the Org source FILE, or nil without one.
Metadata, comments and the markers that arrange the prose are dropped while
the prose itself and the code inside blocks are kept: a reader searches for
the words of an article, not for the punctuation that laid it out."
  (when (file-exists-p file)
    (let ((text (with-temp-buffer
                  (insert-file-contents file)
                  (buffer-string))))
      (dolist (rule jfw/search-cleanup-rules)
        (setq text (replace-regexp-in-string (car rule) (cdr rule) text)))
      ;; shortcut: emphasis markers inside a word (a=code=span) stay in the
      ;; indexed text; upgrade if readers start searching for punctuation.
      ;;
      ;; The whitespace class is spelled out rather than written `[:space:]',
      ;; because that one is answered by the current buffer's syntax table and
      ;; a newline is not whitespace there.
      (substring-no-properties
       (string-trim (replace-regexp-in-string "[ \t\n\r\f\v]+" " " text))))))

(defun jfw/search-date (file)
  "Return the date FILE carries as an ISO day, or nil when it has none."
  (when-let* ((parts (jfw/date-parts (jfw/org-keyword file "date"))))
    (format "%04d-%02d-%02d" (nth 0 parts) (nth 1 parts) (nth 2 parts))))

(defun jfw/search-document (file)
  "Return what the search box knows about FILE, or nil when it is no page.
A forwarding stub is not a destination, so it is left out; every other Org
file under ./docs answers at the address the rest of the build already
computes for it, which is what keeps a result from pointing at a 404."
  (unless (jfw/org-keyword file "redirect")
    (let ((url (jfw/file-page-path file)))
      (list :url url
            :title (jfw/plain-text (or (jfw/org-keyword file "title")
                                       (file-name-base file)))
            :section (jfw/page-kicker url)
            :date (jfw/search-date file)
            :keywords (jfw/article-keyword-list file)
            :text (jfw/search-text file)))))

(defun jfw/search-documents ()
  "Return a document for every published page under ./docs, by URL."
  (sort (delq nil (mapcar #'jfw/search-document (jfw/search-files)))
        (lambda (a b) (string-lessp (plist-get a :url) (plist-get b :url)))))

(defun jfw/search-json-record (document)
  "Return DOCUMENT as the record the browser reads.
A page with no date carries no date field rather than a null, so the
script's absence check means what it says."
  (append
   `((url . ,(plist-get document :url))
     (title . ,(plist-get document :title))
     (section . ,(plist-get document :section)))
   (when-let* ((date (plist-get document :date)))
     `((date . ,date)))
   `((keywords . ,(vconcat (plist-get document :keywords)))
     (text . ,(plist-get document :text)))))

(defun jfw/search-index-json (documents)
  "Return DOCUMENTS as the JSON array the search box fetches.
`json-serialize' answers with unibyte UTF-8 bytes; they are decoded here so
the result is a string of characters, which is what a buffer — and the test
that parses this — expects to be handed."
  (decode-coding-string
   (json-serialize (vconcat (mapcar #'jfw/search-json-record documents)))
   'utf-8))

(defun jfw/write-search-index (&optional directory)
  "Write the search index into DIRECTORY, ./public/ by default.
Return the number of pages indexed.  A directory that is not there is an
error rather than a site that quietly has no search."
  (let* ((directory (file-name-as-directory
                     (expand-file-name (or directory "public/") jfw/project-root)))
         (documents (jfw/search-documents)))
    (unless (file-directory-p directory)
      (error "Search index: %s is not a directory" directory))
    (with-temp-file (expand-file-name jfw/search-index-name directory)
      (insert (jfw/search-index-json documents)))
    (message "search index: %d pages in %s"
             (length documents) jfw/search-index-name)
    (length documents)))

(provide 'jfw-search)

;;; lisp/jfw-search.el ends here
