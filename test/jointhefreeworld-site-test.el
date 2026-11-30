;;; jointhefreeworld-site-test.el --- ERT tests for the build  -*- lexical-binding: t -*-

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:

;; Tests for jointhefreeworld-site.el, the program that publishes this site.
;;
;; They test the build script itself rather than a copy of its rules: the
;; file under test is loaded, and every expectation below is stated against
;; the very functions that write the site.  A rule that changes shape in the
;; build therefore fails here rather than in a browser.
;;
;; What is covered:
;;
;; - The URL layout, which is the one thing every canonical link, social
;;   card and feed entry depends on.
;; - The navigation marker, the text helpers and the date readers.
;; - The blog listings, including that they escape what they are given.
;; - The social cards' layout arithmetic and the well-formedness of their
;;   SVG.
;; - The structured data, the theme colours and the per-page script list.
;; - The tech radar article's outline, which is the radar's own data.
;; - The search index: what it keeps from an Org source, that it covers every
;;   published page under ./docs, and that it is JSON a browser can read.
;; - A smoke test of the page template, so that a broken s-expression in the
;;   document chrome is a failing test instead of a blank page.
;;
;; Run them with `maak test', or directly:
;;
;;   emacs -Q --batch -l test/jointhefreeworld-site-test.el \
;;         -f ert-run-tests-batch-and-exit
;;
;; The build script installs its own Emacs packages into ./.packages on
;; first load, so a machine that has never built the site needs a network
;; connection once, exactly as it would to publish.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'org-element)
(require 'ox-html)

(defconst jfw-test/root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name))))
  "The repository root, resolved from this file's own location.
Nothing else in these tests assumes a working directory, so the suite can
be run from anywhere.")

;; The file under test is loaded, not copied: what follows is stated against
;; the very functions that publish the site.
(require 'jointhefreeworld-site (expand-file-name "jointhefreeworld-site.el" jfw-test/root))

(defun jfw-test/any-article-path ()
  "Return the site path of some blog article, whichever the build finds.
Tests that need an article's address ask the build for one rather than
naming an article, so deleting or renaming a post cannot break them."
  (or (plist-get (car (jfw/blog-articles)) :url)
      (error "the build found no blog articles at all")))

(defmacro jfw-test/with-temp-org (contents &rest body)
  "Write CONTENTS to a temporary Org file, then evaluate BODY with it.
The file name is bound to `file' for BODY to use, and the file is removed
afterwards whether BODY succeeded or not."
  (declare (indent 1) (debug t))
  `(let ((file (make-temp-file "jfw-test" nil ".org")))
     (unwind-protect
         (progn (with-temp-file file (insert ,contents))
                (let ((file file))
                  ,@body))
       (delete-file file))))

(defun jfw-test/info (&optional file date)
  "Return an export communication plist for FILE, with an optional DATE.
This is the part of the exporter's own plist that the page template reads:
the source file a page came from, which is what decides its address, the
date, which the exporter hands over as a secondary string holding a
timestamp, and the cache the exporter itself would have built."
  (let ((info (list :input-file (expand-file-name (or file "docs/home/index.org")
                                                  jfw-test/root)
                    ;; `org-export-data' reads this cache, so a plist without
                    ;; it is not a plist the exporter could have produced.
                    :exported-data (make-hash-table :test #'equal))))
    (if date
        (append info
                (list :date (list (org-element-create
                                   'timestamp
                                   (list :year-start (string-to-number (substring date 0 4))
                                         :month-start (string-to-number (substring date 5 7))
                                         :day-start (string-to-number (substring date 8 10))
                                         :type 'active)))))
      info)))

(defun jfw-test/heading-html (level text id)
  "Return an exported heading, as the build writes it, with its anchor.
The identifier lives on the anchor link beside the heading text, which is
the shape the rail has to read."
  (format (concat "<h%d>%s&nbsp;<a id=\"%s\" class=\"anchor\""
                  " href=\"#%s\" aria-label=\"Link to this section\">#</a></h%d>")
          level text id id level))

;;; ---------------------------------------------------------------------
;;; The URL layout
;;; ---------------------------------------------------------------------
;; Every canonical link, every social card and every feed entry is built
;; from these answers, so they are the tests worth having first.

(ert-deftest jfw-test/file-page-path-follows-the-publish-table ()
  "A project's published address matches where its directory is written."
  (let ((cases '(("docs/home/index.org" . "/")
                 ("docs/home/404.org" . "/404.html")
                 ("docs/blog/index.org" . "/blog/")
                 ("docs/blog/articles/emacs/index.org" . "/blog/articles/emacs/")
                 ("docs/blog/articles/emacs/emacs-registers.org"
                  . "/blog/articles/emacs/emacs-registers/")
                 ("docs/documentation/index.org" . "/documentation/")
                 ("docs/portfolio/index.org" . "/portfolio/")
                 ;; The policies publish at the top level on purpose.
                 ("docs/policies/code-of-conduct.org" . "/code-of-conduct/")
                 ("docs/policies/ai-policy.org" . "/ai-policy/"))))
    (dolist (case cases)
      (should (equal (jfw/file-page-path (expand-file-name (car case) jfw-test/root))
                     (cdr case))))))

(ert-deftest jfw-test/file-page-path-lowercases-the-file-name ()
  "The case chosen for a file name never reaches the address bar."
  (should (equal (jfw/file-page-path
                  (expand-file-name "docs/blog/articles/emacs/Emacs-Registers.org"
                                    jfw-test/root))
                 "/blog/articles/emacs/emacs-registers/")))

(ert-deftest jfw-test/article-path-p-distinguishes-articles-from-indexes ()
  "Only a single article's address counts as an article."
  (should (jfw/article-path-p "/blog/articles/emacs/emacs-registers/"))
  (should-not (jfw/article-path-p "/blog/"))
  (should-not (jfw/article-path-p "/blog/articles/emacs/"))
  (should-not (jfw/article-path-p "/code-of-conduct/")))

(ert-deftest jfw-test/section-slug-and-label ()
  "A blog category is spelled the way its directory is, and labelled the way
the site labels it."
  (should (equal (jfw/section-slug "/blog/articles/gnu-linux/some-post/") "gnu-linux"))
  (should (equal (jfw/section-label "/blog/articles/gnu-linux/some-post/") "GNU/Linux"))
  (should (equal (jfw/section-label "/blog/articles/ci/some-post/") "CI/CD"))
  ;; A category nobody has named falls back to its own words.
  (should (equal (jfw/section-label "/blog/articles/some-new-thing/post/")
                 "Some New Thing"))
  (should-not (jfw/section-slug "/blog/")))

;;; ---------------------------------------------------------------------
;;; The navigation
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/nav-current-picks-the-deepest-entry ()
  "An article marks its own section, not the whole of /blog/."
  (should (equal (jfw/nav-current "/") "/"))
  (should (equal (jfw/nav-current "/blog/") "/blog/"))
  (should (equal (jfw/nav-current "/blog/articles/emacs/emacs-registers/") "/blog/"))
  (should (equal (jfw/nav-current "/blog/articles/development/tech-radar/")
                 "/blog/articles/development/tech-radar/"))
  ;; A page no entry covers leaves the bar unmarked.
  (should-not (jfw/nav-current "/portfolio/"))
  (should-not (jfw/nav-current nil)))

(ert-deftest jfw-test/nav-items-marks-the-current-page ()
  "The current entry is announced with aria-current rather than by colour."
  (let* ((items (jfw/nav-items "/blog/"))
         (attribute (lambda (item name) (cadr (assq name (cadr item)))))
         (marked (cl-remove-if-not
                  (lambda (item) (equal (funcall attribute item 'aria-current) "page"))
                  items)))
    (should (= (length items) (length jfw/nav-links)))
    (should (= (length marked) 1))
    (should (equal (funcall attribute (car marked) 'href) "/blog/"))))

(ert-deftest jfw-test/nav-groups-put-every-link-in-exactly-one-place ()
  "A link is on the bar or behind `more', never in both and never lost."
  (let* ((groups (jfw/nav-groups))
         (primary (car groups))
         (secondary (cdr groups))
         (all (append primary secondary)))
    (should (= (length all) (length jfw/nav-links)))
    (should (= (length (delete-dups (copy-sequence all))) (length jfw/nav-links)))
    ;; The bar keeps the places a reader goes next, and the menu keeps the
    ;; ones they go once.
    (dolist (link primary)
      (should (member (car link) jfw/nav-primary-paths)))
    (dolist (link secondary)
      (should-not (member (car link) jfw/nav-primary-paths)))
    ;; Both groups are still in the order the table gives them.
    (should (equal primary
                   (cl-remove-if-not (lambda (link)
                                       (member (car link) jfw/nav-primary-paths))
                                     jfw/nav-links)))))

(ert-deftest jfw-test/page-kicker-names-the-part-of-the-site ()
  "The line above a title is the site's word for the section, not the
directory's."
  (should (equal (jfw/page-kicker "/") "jointhefreeworld"))
  (should (equal (jfw/page-kicker "/blog/") "Blog"))
  (should (equal (jfw/page-kicker "/blog/articles/emacs/") "Emacs"))
  (should (equal (jfw/page-kicker "/blog/articles/emacs/emacs-registers/") "Emacs"))
  (should (equal (jfw/page-kicker "/documentation/") "Docs"))
  (should (equal (jfw/page-kicker "/joe-cv/") "CV"))
  (should (equal (jfw/page-kicker "/code-of-conduct/") "Code of Conduct"))
  ;; The not-found page publishes as a file rather than a directory, and is
  ;; named for what it is rather than for its name.
  (should (equal (jfw/page-kicker "/404.html") "Nothing here")))

(ert-deftest jfw-test/page-meta-drops-what-a-page-does-not-have ()
  "A page with neither a date nor a reading time gets no line at all."
  (should-not (jfw/page-meta))
  (should-not (jfw/page-meta "" nil ""))
  (let ((one (jfw/page-meta "30/06/2026" "2026-06-30" nil)))
    (should (= (length one) 1))
    (should (string-match-p "30/06/2026" (pp-to-string one)))
    (should (string-match-p "datetime" (pp-to-string one))))
  (let ((both (jfw/page-meta "30/06/2026" "2026-06-30" 6)))
    (should (string-match-p " · " (pp-to-string both)))
    (should (string-match-p "6 minutes" (pp-to-string both))))
  ;; A one-minute page is a minute, not minutes.
  (should (string-match-p "1 minute" (pp-to-string (jfw/page-meta nil nil 1)))))

;;; ---------------------------------------------------------------------
;;; Text and dates
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/plain-text-strips-tags-and-decodes-entities ()
  "Text headed for a meta tag must already be plain, or it is escaped twice."
  (should (equal (jfw/plain-text "<p>Hello &amp; welcome</p>") "Hello & welcome"))
  (should (equal (jfw/plain-text "a  <b>b</b>\n   c") "a b c"))
  (should (equal (jfw/plain-text "caf&#233;") "café"))
  (should (equal (jfw/plain-text "  ") "")))

(ert-deftest jfw-test/escape-html-escapes-what-html-reserves ()
  "An ampersand in a title cannot become an entity in the page."
  (should (equal (jfw/escape-html "<a & 'b'>") "&lt;a &amp; &#39;b&#39;&gt;"))
  (should (equal (jfw/escape-html "plain") "plain")))

(ert-deftest jfw-test/bound-words-cuts-at-a-word-and-marks-the-cut ()
  "A shortened description ends at a space and says that it was cut."
  (let* ((text "one two three four five six seven eight")
         (short (jfw/bound-words text 20)))
    (should (<= (length short) 21))
    (should (string-suffix-p "…" short))
    (should (string-prefix-p "one two" short)))
  (should (equal (jfw/bound-words "short" 20) "short")))

(ert-deftest jfw-test/date-sort-key-reads-both-shapes-of-date ()
  "A bare date and a timestamp sort the same way, and a bad one sorts last."
  (should (= (jfw/date-sort-key "2025-04-11") 20250411))
  (should (= (jfw/date-sort-key "<2025-04-11 Fri>") 20250411))
  (should (= (jfw/date-sort-key "[2025-04-11 Fri 10:00]") 20250411))
  (should-not (jfw/date-sort-key ""))
  (should-not (jfw/date-sort-key nil)))

(ert-deftest jfw-test/date-display-shows-the-day-it-was-written ()
  "An index entry shows the same shape of date the exporter writes."
  ;; The day name follows the build machine's locale, exactly as a timestamp
  ;; written in a paragraph does, so the test names the locale it means.
  (let ((system-time-locale "C"))
    (should (equal (jfw/date-display "2025-04-11") "2025-04-11 Fri")))
  ;; A date the build cannot read is passed through rather than dropped.
  (should (equal (jfw/date-display "someday") "someday"))
  (should-not (jfw/date-display nil)))

(ert-deftest jfw-test/reading-time-is-never-zero ()
  "A short page takes a minute, not no time at all."
  (should (= (estimate-reading-time "one two three") 1))
  (should (= (estimate-reading-time "") 1))
  ;; 130 words a minute is the declared speed, so 260 words read as two.
  (should (= (estimate-reading-time (mapconcat #'identity (make-list 260 "word") " ")) 2)))

;;; ---------------------------------------------------------------------
;;; Reading a page's own keywords
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/org-keyword-reads-a-value-and-reports-an-absence ()
  "Present-but-empty and absent are different answers, and both are useful."
  (jfw-test/with-temp-org "#+title: A title\n#+highlight: yes\n#+description:\nbody\n"
    (should (equal (jfw/org-keyword file "title") "A title"))
    (should (equal (jfw/org-keyword file "highlight") "yes"))
    (should (equal (jfw/org-keyword file "description") ""))
    (should-not (jfw/org-keyword file "keywords"))))

(ert-deftest jfw-test/article-metadata-describes-an-article ()
  "A listing entry is made of what the article says about itself."
  (jfw-test/with-temp-org
      (concat "#+title: A & B\n"
              "#+date: 2025-04-11\n"
              "#+description: About things\n"
              "#+highlight: yes\n"
              "\nbody\n")
    ;; The day name follows the machine's locale, so the test names the one
    ;; it means while the entry is composed.
    (let ((article (let ((system-time-locale "C")) (jfw/article-metadata file))))
      (should (equal (plist-get article :title) "A & B"))
      (should (= (plist-get article :date-key) 20250411))
      (should (equal (plist-get article :date-display) "2025-04-11 Fri"))
      (should (equal (plist-get article :description) "About things"))
      (should (plist-get article :highlight))
      ;; The category is the directory the file lives in.
      (should (equal (plist-get article :category)
                     (file-name-nondirectory (directory-file-name (file-name-directory file))))))))

(ert-deftest jfw-test/article-metadata-skips-a-forwarding-page ()
  "A stub forwards readers and is not an article, so it is not listed."
  (jfw-test/with-temp-org "#+title: Moved\n#+redirect: /elsewhere/\n"
    (should-not (jfw/article-metadata file))))

(ert-deftest jfw-test/highlight-reads-any-value-but-no ()
  "An article can say why it is highlighted instead of only that it is."
  (dolist (value jfw/highlight-off)
    (jfw-test/with-temp-org (format "#+title: T\n#+highlight: %s\n" value)
      (should-not (plist-get (jfw/article-metadata file) :highlight))))
  (jfw-test/with-temp-org "#+title: T\n#+highlight: because it is good\n"
    (should (plist-get (jfw/article-metadata file) :highlight))))

;;; ---------------------------------------------------------------------
;;; Blog listings
;;; ---------------------------------------------------------------------

(defmacro jfw-test/with-articles (articles &rest body)
  "Evaluate BODY with the blog's article list replaced by ARTICLES.
The listings are pure functions of that list, so a fixture is all a test of
them needs; no file has to be written to disk."
  (declare (indent 1) (debug t))
  `(let ((jfw/blog-articles-cache (list ,@articles))
         (jfw/listing-entries-written 0)
         (jfw/listing-pages-written 0))
     ,@body))

(ert-deftest jfw-test/listing-highlighted-shows-only-the-highlights ()
  "The front page's selection is the articles that asked to be on it."
  (jfw-test/with-articles ((list :title "On the front" :highlight t :category "emacs")
                           (list :title "Only in its category" :highlight nil :category "emacs"))
    (should (equal (mapcar (lambda (article) (plist-get article :title))
                           (jfw/listing-articles "highlighted" "/blog/"))
                   '("On the front")))))

(ert-deftest jfw-test/listing-category-shows-its-own-category ()
  "A category page lists every article of its own category and no other."
  (jfw-test/with-articles ((list :title "An Emacs post" :category "emacs")
                           (list :title "A Lisp post" :category "lisps"))
    (should (equal (mapcar (lambda (article) (plist-get article :title))
                           (jfw/listing-articles "category" "/blog/articles/emacs/"))
                   '("An Emacs post")))))

(ert-deftest jfw-test/listing-unknown-kind-is-empty-not-guessed ()
  "A typo in an index page leaves the page blank rather than wrong."
  (jfw-test/with-articles ((list :title "A post" :highlight t :category "emacs"))
    (should-not (jfw/listing-articles "highlight" "/blog/"))))

(ert-deftest jfw-test/listing-entry-escapes-what-it-is-given ()
  "A title holding markup cannot break the page it is listed on."
  (let ((html (jfw/listing-entry-html
               (list :title "R&D <live>" :url "/blog/articles/emacs/x/"
                     :date-display "2025-04-11 Fri" :description "a & b"))))
    (should (string-match-p "R&amp;D &lt;live&gt;" html))
    (should (string-match-p "a &amp; b" html))
    (should (string-match-p "href=\"/blog/articles/emacs/x/\"" html))
    (should (string-match-p "2025-04-11 Fri" html))
    ;; The summary is optional: an article without a description is still an
    ;; entry, and gains no dangling dash.
    (let ((bare (jfw/listing-entry-html (list :title "Bare" :url "/x/"))))
      (should (string-match-p ">Bare</a>" bare))
      (should-not (string-match-p " - " bare)))))

(ert-deftest jfw-test/listing-html-counts-what-it-wrote ()
  "The build reports what the listings found, so the count has to be right."
  (jfw-test/with-articles ((list :title "One" :highlight t :category "emacs" :url "/1/")
                           (list :title "Two" :highlight t :category "emacs" :url "/2/"))
    (let ((html (jfw/listing-html "highlighted" "/blog/")))
      (should (string-match-p "/1/" html))
      (should (string-match-p "/2/" html))
      (should (= jfw/listing-entries-written 2))
      (should (= jfw/listing-pages-written 1)))))

(ert-deftest jfw-test/special-block-fills-a-listing ()
  "A page asks for a listing, and the build writes it out of the articles."
  (jfw-test/with-articles ((list :title "Highlighted" :highlight t :category "emacs"
                                 :url "/blog/articles/emacs/x/"
                                 :date-display "2025-04-11 Fri"
                                 :description "About things."))
    (let* ((info (list :input-file (expand-file-name "docs/blog/index.org" jfw-test/root)))
           (block (org-element-create 'special-block
                                      (list :type "listing" :parameters "highlighted")))
           (html (jfw/org-html-special-block block nil info)))
      (should (string-match-p "Highlighted" html))
      (should (string-match-p "/blog/articles/emacs/x/" html)))))

(ert-deftest jfw-test/blog-articles-are-newest-first ()
  "The listings are the same on every build: newest first, then by title."
  (let ((articles (jfw/blog-articles)))
    (should (> (length articles) 0))
    (should (cl-every (lambda (article) (plist-get article :title)) articles))
    (let ((keys (delq nil (mapcar (lambda (article) (plist-get article :date-key)) articles))))
      (should (equal keys (sort (copy-sequence keys) #'>))))))

(ert-deftest jfw-test/every-article-has-a-title-and-a-readable-date ()
  "The content the site ships can be listed, cited and sorted."
  (dolist (file (jfw/article-files))
    (should (jfw/org-keyword file "title"))
    (should (jfw/date-sort-key (jfw/org-keyword file "date")))))

;;; ---------------------------------------------------------------------
;;; Social cards
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/og-card-escape-protects-the-svg ()
  "A title with an ampersand cannot break the card that carries it."
  (should (equal (jfw/og-card-escape "R&D <x>") "R&amp;D &lt;x&gt;"))
  (should (equal (jfw/og-card-escape "it's") "it&apos;s")))

(ert-deftest jfw-test/og-card-estimate-measures-with-the-declared-advances ()
  "A card is measured with the font's own advances, not with a guess."
  (let ((narrow (jfw/og-card-estimate "iii" 100))
        (wide (jfw/og-card-estimate "WWW" 100)))
    (should (> narrow 0))
    (should (> wide narrow)))
  ;; Size and width are proportional: twice the size is twice the measure.
  (should (< (abs (- (* 2 (jfw/og-card-estimate "hello" 50))
                     (jfw/og-card-estimate "hello" 100)))
             0.001)))

(ert-deftest jfw-test/og-card-wrap-keeps-every-line-inside-the-card ()
  "A wrapped title never reaches past the card's text column."
  (let* ((title (mapconcat #'identity (make-list 24 "engineering") " "))
         (lines (jfw/og-card-wrap title 62 jfw/og-card-text-width)))
    (should (> (length lines) 1))
    (dolist (line lines)
      (should (<= (jfw/og-card-estimate line 62) jfw/og-card-text-width)))))

(ert-deftest jfw-test/og-card-title-layout-fits-a-short-title-on-one-line ()
  "A short title is set at the largest size, on one line."
  (let ((layout (jfw/og-card-title-layout "A short title")))
    (should (= (car layout) (car jfw/og-card-title-sizes)))
    (should (= (length (cdr layout)) 1))))

(ert-deftest jfw-test/og-card-title-layout-steps-down-for-a-long-title ()
  "A long title takes more lines rather than overflowing the card."
  (let* ((title (mapconcat #'identity
                           (make-list 18 "extraordinarily" )
                           " "))
         (layout (jfw/og-card-title-layout title))
         (size (car layout))
         (lines (cdr layout)))
    (should (member size jfw/og-card-title-sizes))
    (should (> (length lines) 1))
    (dolist (line lines)
      (should (<= (jfw/og-card-estimate line size) jfw/og-card-text-width)))))

(ert-deftest jfw-test/og-card-svg-is-well-formed ()
  "The card is XML, and a rasteriser is entitled to refuse anything else."
  (skip-unless (fboundp 'libxml-parse-xml-region))
  (let ((svg (jfw/og-card-svg "R&D: a title" "emacs")))
    (should (string-prefix-p "<svg" svg))
    (should (string-match-p "R&amp;D: a title" svg))
    (with-temp-buffer
      (insert svg)
      (should (libxml-parse-xml-region (point-min) (point-max))))))

(ert-deftest jfw-test/og-card-address-mirrors-the-article ()
  "A card lives where a reader would look for its article's card."
  (let ((path (jfw-test/any-article-path)))
    (should (equal (jfw/og-card-url path)
                    (concat "/" jfw/og-cards-directory "/"
                            (car (jfw/og-card-parts path)) "/"
                            (cdr (jfw/og-card-parts path)) ".png")))
    (should (string-suffix-p ".png" (jfw/og-card-file path "png"))))
  ;; Pages that are not articles keep the site-wide card.
  (should-not (jfw/og-card-parts "/blog/"))
  (should-not (jfw/og-card-url "/blog/")))

;;; ---------------------------------------------------------------------
;;; Structured data and page metadata
;;; ---------------------------------------------------------------------

(defun jfw-test/json-ld-graph (&rest args)
  "Return the @graph of the JSON-LD document built from ARGS, parsed.
Parsing it rather than matching the string is the point: what a crawler
does with this page is parse it, so the test does the same.  Keys come back
as symbols, which is how an alist is parsed."
  (let* ((json (apply #'jfw/json-ld args))
         (document (json-parse-string json :object-type 'alist)))
    ;; A JSON array parses into a vector; the tests read it as a list.
    (append (alist-get '@graph document) nil)))

(defun jfw-test/type-of-node (nodes wanted)
  "Return the nodes in NODES whose @type is WANTED."
  (cl-remove-if-not (lambda (node) (equal (alist-get '@type node) wanted)) nodes))

(ert-deftest jfw-test/json-ld-describes-an-article ()
  "An article is a BlogPosting, with its dates and its section."
  (let* ((nodes (jfw-test/json-ld-graph
                 :title "A title" :description "A description"
                 :url "https://example.org/blog/articles/emacs/x/"
                 :path "/blog/articles/emacs/x/" :index-p nil
                 :image "https://example.org/card.png" :published "2025-04-11"
                 :modified "2025-05-01" :keywords '("emacs" "lisp")
                 :section "Emacs"))
         (posting (car (jfw-test/type-of-node nodes "BlogPosting"))))
    (should posting)
    (should (equal (alist-get 'headline posting) "A title"))
    (should (equal (alist-get 'datePublished posting) "2025-04-11"))
    (should (equal (alist-get 'dateModified posting) "2025-05-01"))
    (should (equal (alist-get 'articleSection posting) "Emacs"))
    (should (equal (alist-get 'keywords posting) ["emacs" "lisp"]))
    (should (jfw-test/type-of-node nodes "Person"))
    (should (jfw-test/type-of-node nodes "WebSite"))
    (should (jfw-test/type-of-node nodes "BreadcrumbList"))))

(ert-deftest jfw-test/json-ld-describes-a-page ()
  "Anything that is not an article is a WebPage, and still carries a trail."
  (let* ((nodes (jfw-test/json-ld-graph
                 :title "Docs" :description "D" :url "https://example.org/docs/"
                 :path "/documentation/" :index-p t
                 :image "https://example.org/card.png"))
         (page (car (jfw-test/type-of-node nodes "WebPage"))))
    (should page)
    (should (equal (alist-get 'name page) "Docs"))
    (should-not (jfw-test/type-of-node nodes "BlogPosting"))))

(ert-deftest jfw-test/json-ld-script-cannot-close-its-own-element ()
  "A title holding a closing script tag must not end the script element."
  (let ((script (jfw/json-ld-script "{\"headline\": \"</script>\", \"a\": \"<b>\"}")))
    (should-not (string-match-p "<" script))
    (should (string-match-p "\\\\u003c" script))))

(ert-deftest jfw-test/theme-colors-cover-both-schemes ()
  "The browser's chrome is tinted for each scheme it might be asked about."
  (let ((metas (jfw/theme-color-metas)))
    (should (= (length metas) 2))
    (dolist (scheme '("light" "dark"))
      (let ((meta (cl-find-if (lambda (node)
                                (let ((attributes (cadr node)))
                                  (equal (cadr (assq 'media attributes))
                                         (format "(prefers-color-scheme: %s)" scheme))))
                              metas)))
        (should meta)
        (should (string-prefix-p "#" (cadr (assq 'content (cadr meta)))))))))

(ert-deftest jfw-test/theme-init-script-restores-the-choice ()
  "The inline script touches the same storage key the chooser does."
  (should (string-match-p (regexp-quote jfw/theme-storage-key) jfw/theme-init-script))
  (should (string-match-p "\"light\"" jfw/theme-init-script))
  (should (string-match-p "\"dark\"" jfw/theme-init-script))
  ;; It also marks the document as JS-capable, which is what reveals the
  ;; controls that would be dead without scripting.
  (should (string-match-p "data-js" jfw/theme-init-script)))

(ert-deftest jfw-test/page-scripts-loads-what-the-page-asked-for ()
  "A page downloads the scripts it names, and nothing it does not."
  (should (= (length (jfw/page-scripts (list :scripts "repl"))) 1))
  (should (= (length (jfw/page-scripts (list :scripts "repl repl"))) 2))
  (should (= (length (jfw/page-scripts (list :scripts "repl, repl"))) 2))
  ;; The radar is drawn by the build, so asking for it as a script names a
  ;; script that does not exist and is dropped like any other typo.
  (should-not (jfw/page-scripts (list :scripts "radar")))
  (should-not (jfw/page-scripts (list :scripts "")))
  (should-not (jfw/page-scripts nil))
  ;; An unknown name is dropped rather than guessed at.
  (should-not (jfw/page-scripts (list :scripts "replx"))))

;;; ---------------------------------------------------------------------
;;; The rail
;;; ---------------------------------------------------------------------
;; The rail is written by the build rather than by a script, so that it is
;; part of the page a reader receives rather than something a reader has to
;; be able to run.

(defun jfw-test/rail-html (content)
  "Return the rail built for CONTENT as HTML, or nil when there is none."
  (when-let* ((rail (jfw/page-rail content)))
    (sxml-to-xml (car rail))))

(ert-deftest jfw-test/page-rail-is-built-from-the-headings ()
  "The rail names the page's own headings and links to their own anchors."
  (let ((html (jfw-test/rail-html
               (concat (jfw-test/heading-html 2 "The rings" "the-rings")
                       "<p>Prose between two headings.</p>"
                       (jfw-test/heading-html 2 "What FREE means" "what-free-means")
                       (jfw-test/heading-html 3 "A detail" "a-detail")))))
    (should html)
    (should (string-match-p "on this page" html))
    (should (string-match-p "href=\"#the-rings\"" html))
    (should (string-match-p "What FREE means" html))
    ;; The "#" the heading carries beside its text is not part of its name.
    (should-not (string-match-p "The rings #" html))
    ;; A third-level heading is drawn as a sub-entry.
    (should (string-match-p "article-rail-item is-sub" html))))

(ert-deftest jfw-test/page-rail-needs-three-headings ()
  "Two headings are furniture, and a page with two gets no rail."
  (should-not (jfw/page-rail (concat (jfw-test/heading-html 2 "One" "one")
                                     (jfw-test/heading-html 2 "Two" "two"))))
  (should-not (jfw/page-rail "<p>A page with no headings at all.</p>"))
  (should-not (jfw/page-rail nil)))

(ert-deftest jfw-test/page-rail-leaves-out-what-is-folded-away ()
  "A heading inside a closed disclosure is not in the rail, and one inside
an open disclosure is."
  (let ((closed (format "<details><summary>Folded</summary>%s</details>"
                        (jfw-test/heading-html 2 "Hidden" "hidden")))
        (opened (format "<details open=\"true\"><summary>Open</summary>%s</details>"
                        (jfw-test/heading-html 2 "Shown" "shown"))))
    ;; Two headings the reader can see, one they cannot: still no rail.
    (should-not (jfw-test/rail-html (concat (jfw-test/heading-html 2 "One" "one")
                                            (jfw-test/heading-html 2 "Two" "two")
                                            closed)))
    (let ((html (jfw-test/rail-html (concat (jfw-test/heading-html 2 "One" "one")
                                            (jfw-test/heading-html 2 "Two" "two")
                                            opened))))
      (should html)
      (should (string-match-p "Shown" html))
      (should-not (string-match-p "Hidden" html)))))

;;; ---------------------------------------------------------------------
;;; The page template
;;; ---------------------------------------------------------------------
;; The chrome is written with s-expressions, and a mistake there is a blank
;; page rather than a compiler error, so the template is exercised here.

(ert-deftest jfw-test/every-page-script-is-a-module ()
  "The page's scripts are ES modules, and they are asked for by the page's
own address rather than by the site's absolute one.

The browser defers a module and runs it after the document is parsed, which
is what every sprinkle here wants; and a module is fetched in CORS mode, so a
script tag naming a different host than the page is served from is a script
that never runs. A page still downloads only what it needs: the two site-wide
scripts and whatever #+SCRIPTS: asked for."
  (let* ((info (jfw-test/info "docs/home/index.org" "2025-04-11"))
         (html (jfw/generate-page "A title" "<p>Hello</p>" info)))
    (dolist (script '("site.js" "symbanta.js"))
      (should (string-match-p
               (regexp-quote (format "<script src=\"/static/js/%s\" type=\"module\">" script))
               html))
      (should-not (string-match-p
                   (regexp-quote (format "src=\"%s/static/js/%s\"" jfw/site-url script))
                   html))))
  (let ((repl (sxml-to-xml (car (jfw/page-scripts (list :scripts "repl"))))))
    (should (string-match-p "src=\"/static/js/repl.js\"" repl))
    (should (string-match-p "type=\"module\"" repl))))

(ert-deftest jfw-test/generate-page-writes-the-chrome ()
  "A generated page carries the document head, the chrome and the footer."
  (let* ((info (jfw-test/info "docs/home/index.org" "2025-04-11"))
         (content (concat "<p>Hello</p>"
                          (jfw-test/heading-html 2 "One" "one")
                          (jfw-test/heading-html 2 "Two" "two")
                          (jfw-test/heading-html 2 "Three" "three")))
         (html (jfw/generate-page "A title" content info :content-reading-time 1)))
    ;; The head.
    (should (string-match-p "<!DOCTYPE html>" html))
    ;; This page is the front page, so its title is the brand's; the suffix
    ;; rule is stated in the brand section.
    (should (string-match-p "<title>[^<]*jointhefreeworld[^<]*</title>" html))
    (should (string-match-p "name=\"theme-color\"" html))
    (should (string-match-p "application/ld\\+json" html))
    (should (string-match-p "rel=\"canonical\"" html))
    ;; The bar: a wordmark, the places, the menu and the theme chooser.
    (should (string-match-p "class=\"site-header\"" html))
    (should (string-match-p "class=\"toolbelt\"" html))
    (should (string-match-p "class=\"site-mark\"" html))
    (should (string-match-p "class=\"nav-more\"" html))
    (should (string-match-p "data-jfw-theme-toggle=\"true\"" html))
    ;; The hero: the section, the title, and the stamp beneath them.
    (should (string-match-p "class=\"page-kicker\"" html))
    (should (string-match-p "jointhefreeworld</p>" html))
    (should (string-match-p "class=\"site-post-title\"" html))
    (should (string-match-p "class=\"page-meta\"" html))
    (should (string-match-p "1 minute" html))
    ;; The body: the sheet, and the rail the build wrote beside it.
    (should (string-match-p "class=\"page-body has-rail\"" html))
    (should (string-match-p "class=\"article-rail\"" html))
    (should (string-match-p "on this page" html))
    (should (string-match-p "href=\"#three\"" html))
    (should (string-match-p "id=\"content\"" html))
    (should (string-match-p "class=\"site-footer\"" html))
    (should (string-match-p "class=\"jfw-skip-link\"" html))
    (should (string-match-p "data-jfw-progress=\"true\"" html))
    ;; The content itself, and no placeholder left behind.
    (should (string-match-p "<p>Hello</p>" html))
    (should-not (string-match-p "__RAW_TITLE_PLACEHOLDER__" html))
    (should-not (string-match-p "__RAW_CONTENT_PLACEHOLDER__" html))
    (should-not (string-match-p "__JSON_LD_PLACEHOLDER__" html))
    (should-not (string-match-p "__THEME_INIT_PLACEHOLDER__" html))))

(ert-deftest jfw-test/generate-page-gives-a-short-page-one-column ()
  "A page with too few headings gets no rail and no empty gutter."
  (let* ((info (jfw-test/info "docs/home/index.org" "2025-04-11"))
         (html (jfw/generate-page "A title" "<p>Hello</p>" info)))
    (should (string-match-p "class=\"page-body\"" html))
    (should-not (string-match-p "page-body has-rail" html))
    (should-not (string-match-p "class=\"article-rail\"" html))))

(ert-deftest jfw-test/generate-page-closes-every-element-it-opens ()
  "The progress line is empty, and must still be closed.
An unclosed element there once nested the whole page inside a line two
pixels tall, so the shape of this one element is worth a test of its own."
  (let* ((info (jfw-test/info "docs/home/index.org" "2025-04-11"))
         (html (jfw/generate-page "A title" "<p>Hello</p>" info)))
    ;; The line is empty and explicitly closed, rather than self-closing:
    ;; the serialiser writes an opening tag for an element with no content,
    ;; and everything after it would then be its child.
    (should (string-match-p "class=\"jfw-progress\"[^>]*></div>" html))))

(ert-deftest jfw-test/generate-page-omits-what-it-was-asked-to-omit ()
  "A page of an embed or a fragment can drop the shared furniture."
  (let* ((info (jfw-test/info "docs/home/index.org" "2025-04-11"))
         (html (jfw/generate-page "A title" "<p>Hello</p>" info
                                  :exclude-header t :exclude-footer t)))
    (should-not (string-match-p "class=\"site-header" html))
    (should-not (string-match-p "class=\"site-footer\"" html))
    (should (string-match-p "id=\"content\"" html))))

;;; ---------------------------------------------------------------------
;;; Breadcrumbs
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/breadcrumb-steps-leave-out-the-url-of-the-last-step ()
  "The trail ends on the page the reader is already standing on."
  (let ((steps (jfw/breadcrumb-steps "/blog/articles/emacs/emacs-registers/"
                                     "Emacs registers" nil)))
    (should (equal (car (car steps)) "Home"))
    (should (equal (cdr (car steps)) "/"))
    ;; The bare "articles" level is an implementation detail, not a place.
    (should-not (assoc "articles" (mapcar (lambda (step) (cons (car step) nil)) steps)))
    (should (equal (car (car (last steps))) "Emacs registers"))
    (should-not (cdr (car (last steps)))))
  ;; An index page stops at its own directory, with a URL on every step.
  (dolist (step (jfw/breadcrumb-steps "/blog/articles/emacs/" "Emacs" t))
    (should (cdr step))))

;;; ---------------------------------------------------------------------
;;; The tech radar's source of truth
;;; ---------------------------------------------------------------------

;; The build draws the radar from the article rather than from a list of its
;; own, so the article's outline *is* the radar's data. These tests state the
;; contract the drawing reads it by: the rings are the sections, in the order
;; they are written, and the layers are the sub-headings inside them.
;; Nothing below repeats a count or a technology list — those are the
;; article's to change — only the shape the drawing depends on.

(defconst jfw-test/radar-file
  (expand-file-name "docs/blog/articles/development/tech-radar.org" jfw-test/root)
  "The tech radar article, the only source of the radar's content.")

(defun jfw-test/radar-headlines ()
  "Return every headline of the radar article, in document order."
  (with-temp-buffer
    (insert-file-contents jfw-test/radar-file)
    (org-mode)
    (org-element-map (org-element-parse-buffer) 'headline #'identity)))

(defun jfw-test/heading-name (headline)
  "Return HEADLINE's text without the emoji it opens with: \"✅ Adopt\" -> \"Adopt\".
The class is spelled out in ASCII on purpose: `[:alnum:]' is answered by
the buffer's syntax table, which gives the variation selector in \"🗑️\" word
syntax, so it would survive the strip."
  (let ((title (org-element-interpret-data (org-element-property :title headline))))
    (substring-no-properties
     (string-trim (replace-regexp-in-string "\\`[^A-Za-z0-9]+" "" title)))))

(defun jfw-test/radar-rings ()
  "Return the radar article's ring headlines, in the order they are written.
A ring is the section that asks for `section' containers carrying the
`jfw-radar-ring' class, which is exactly what the drawing script looks for
on the published page."
  (cl-remove-if-not
   (lambda (headline)
     (equal "jfw-radar-ring" (org-element-property :HTML_CONTAINER_CLASS headline)))
   (jfw-test/radar-headlines)))

(defun jfw-test/radar-layers (ring)
  "Return the layer headlines inside RING, in the order they are written."
  (org-element-map (org-element-contents ring) 'headline #'identity))

(ert-deftest jfw-test/radar-leads-with-the-rings ()
  "The radar is organised ring first: Adopt, Trial, Assess, Deprecate.
The drawing puts these bands from the middle outwards in the order the
article gives them, so this order is the radar's rather than a detail of a
heading."
  (should (equal (mapcar #'jfw-test/heading-name (jfw-test/radar-rings))
                 '("Adopt" "Trial" "Assess" "Deprecate"))))

(ert-deftest jfw-test/radar-layers-sit-inside-every-ring ()
  "Every ring names the layers it lands in, and only the known layer names.
A layer becomes a wedge of the picture, so a ring that invented a seventh
layer name would widen the radar without anything saying so; a ring with no
layers at all would be a band with nothing to say."
  (let ((known '("Languages" "Frameworks & UI" "Data & Storage"
                 "Tools & Environment" "Platforms & Delivery" "Practice & Craft")))
    (should (jfw-test/radar-rings))
    (dolist (ring (jfw-test/radar-rings))
      (let ((layers (mapcar #'jfw-test/heading-name (jfw-test/radar-layers ring))))
        (should (equal (length (cl-delete-if-not
                                (lambda (layer) (member layer known))
                                layers))
                       (length layers)))
        (should layers)))))

(ert-deftest jfw-test/radar-trials-deepseek-as-a-tool ()
  "DeepSeek is trialled as a tool, and described as one on a short leash.
The entry earns its place by where it sits: an assistant that drafts and
reviews while a human decides belongs in Trial, not in Adopt."
  (let* ((rings (jfw-test/radar-rings))
         (trial (cl-find "Trial" rings
                         :test #'equal :key #'jfw-test/heading-name))
         (tools (and trial (cl-find "Tools & Environment" (jfw-test/radar-layers trial)
                                    :test #'equal :key #'jfw-test/heading-name)))
         (text (and tools (org-element-interpret-data (org-element-contents tools)))))
    (should trial)
    (should tools)
    (when (stringp text)
      (should (string-match-p "DeepSeek" text))
      (should (string-match-p "deepseek\\.com" text))
      ;; Marked as what it is in this revision, not quietly folded in.
      (should (string-match-p "(new)" text)))))


;;; ---------------------------------------------------------------------
;;; The tech radar, now drawn at build time
;;; ---------------------------------------------------------------------
;; The radar used to be a browser script reading the finished page.  It is
;; drawn by the build now, from the same Org source, so what used to need a
;; browser is stated here as ordinary answers from ordinary functions.

(defconst jfw-test/radar-source
  (expand-file-name "docs/blog/articles/development/tech-radar.org" jfw-test/root)
  "The article that describes the radar.")

(defun jfw-test/radar ()
  "Return the radar described by the article under test."
  (or (jfw/radar-data jfw-test/radar-source)
      (error "the radar article describes no radar")))

(defun jfw-test/drawn-radar ()
  "Return the radar article's blips after the drawing has placed them."
  (let* ((data (jfw-test/radar))
         (rings (plist-get data :rings))
         (placed (jfw/radar--place data)))
    (jfw/radar--declutter rings (jfw/radar--bands rings)
                          (plist-get data :layers) placed)))

(ert-deftest jfw-test/radar-reads-its-rings-in-drawing-order ()
  "The article writes the rings in the order the picture draws them."
  (should (equal (mapcar (lambda (ring) (plist-get ring :slug))
                         (plist-get (jfw-test/radar) :rings))
                 jfw/radar-ring-order))
  (dolist (ring (plist-get (jfw-test/radar) :rings))
    (should (plist-get ring :label))
    (should (plist-get ring :anchor))
    (should (>= (plist-get ring :count) 0))))

(ert-deftest jfw-test/radar-reads-every-layer-once ()
  "A layer is one wedge however many rings mention it."
  (let* ((data (jfw-test/radar))
         (layers (plist-get data :layers))
         (slugs (mapcar (lambda (layer) (plist-get layer :slug)) layers)))
    (should layers)
    (should (= (length slugs) (length (delete-dups (copy-sequence slugs)))))
    (cl-loop for layer in layers for index from 0
             do (should (= (plist-get layer :index) index)))))

(ert-deftest jfw-test/radar-reads-blips-and-their-movements ()
  "A blip is a name, a home and a link; its movement is metadata."
  (let ((blips (plist-get (jfw-test/radar) :blips)))
    (should (> (length blips) 20))
    (dolist (blip blips)
      (should (plist-get blip :label))
      (should (plist-get blip :ring))
      (should (plist-get blip :layer))
      (should (plist-get blip :anchor))
      ;; The movement marker is stripped from the name, not left in it.
      (should-not (string-match-p "[(]new" (plist-get blip :label))))
    ;; The article marks DeepSeek as new; the picture knows that too.
    (let ((deepseek (cl-find-if (lambda (blip)
                                  (string-match-p "DeepSeek" (plist-get blip :label)))
                                blips)))
      (should deepseek)
      (should (equal (plist-get deepseek :movement) "new since the last revision")))))

(ert-deftest jfw-test/radar-bands-tile-the-radius-without-gaps ()
  "The bands start at the middle and end exactly on the outer radius."
  (let* ((rings (plist-get (jfw-test/radar) :rings))
         (bands (jfw/radar--bands rings)))
    (should (= (length bands) (length rings)))
    (should (< (abs (car (car bands))) 0.001))
    (should (< (abs (- (cdr (car (last bands))) jfw/radar-outer-radius)) 0.001))
    (cl-loop for (inner . outer) in bands
             do (should (< inner outer)))
    (cl-loop for (a . b) in bands
             for (c . d) in (cdr bands)
             do (should (< (abs (- b c)) 0.001)))))

(ert-deftest jfw-test/radar-settles-every-blip-inside-its-own-ring ()
  "A dot never wanders out of the band that says how much it is trusted."
  (let* ((data (jfw-test/radar))
         (rings (plist-get data :rings))
         (bands (jfw/radar--bands rings))
         (blips (jfw-test/drawn-radar)))
    (dolist (blip blips)
      (let* ((band (nth (plist-get (plist-get blip :ring) :index) bands))
             (dx (- (plist-get blip :x) jfw/radar-center))
             (dy (- jfw/radar-center (plist-get blip :y)))
             (radius (sqrt (+ (* dx dx) (* dy dy)))))
        (should (>= radius (- (car band) 0.5)))
        (should (<= radius (+ (cdr band) 0.5)))))))

(ert-deftest jfw-test/radar-is-well-formed-svg ()
  "The drawing is XML, and a browser is entitled to refuse anything else."
  (skip-unless (fboundp 'libxml-parse-xml-region))
  (let* ((data (jfw-test/radar))
         (rings (plist-get data :rings))
         (svg (jfw/radar--svg rings (jfw/radar--bands rings)
                              (plist-get data :layers) (jfw-test/drawn-radar))))
    (should (string-prefix-p "<svg" svg))
    (should (string-match-p "viewBox=\"0 0 1000 1000\"" svg))
    (should (string-match-p "jfw-radar-wedge" svg))
    (should (string-match-p "jfw-radar-blip" svg))
    ;; Every blip is a link to an entry, not a dead dot.
    (should (string-match-p "href=\"#adopt-languages\"" svg))
    (with-temp-buffer
      (insert svg)
      (should (libxml-parse-xml-region (point-min) (point-max))))))

(ert-deftest jfw-test/radar-html-carries-a-legend-that-links ()
  "The picture comes with the counts, each a link to the entries."
  (let ((html (jfw/radar-html (list :input-file jfw-test/radar-source))))
    (should (string-match-p "class=\"jfw-radar\"" html))
    (should (string-match-p "jfw-radar-svg" html))
    (should (string-match-p "jfw-radar-legend-ring" html))
    (should (string-match-p "jfw-radar-legend-layer" html))
    (should (string-match-p ">Adopt<" html))
    (should (string-match-p "href=\"#adopt\"" html))))

(ert-deftest jfw-test/radar-special-block-draws-the-drawing ()
  "A page asks for the radar with a block, and the build writes it there."
  (let* ((block (org-element-create 'special-block (list :type "radar")))
         (html (jfw/org-html-special-block
                block nil (list :input-file jfw-test/radar-source))))
    (should (string-match-p "jfw-radar-svg" html)))
  ;; A page that describes no radar gets nothing rather than an error.
  (let ((block (org-element-create 'special-block (list :type "radar"))))
    (should (equal (jfw/org-html-special-block
                    block nil (list :input-file (expand-file-name "docs/home/index.org"
                                                                  jfw-test/root)))
                   ""))))

(ert-deftest jfw-test/radar-draws-every-name-and-hides-only-the-crowded ()
  "A name the picture had no room for is marked rather than dropped, so a
reader can still ask for it by pointing at its blip."
  (let* ((data (jfw-test/radar))
         (rings (plist-get data :rings))
         (svg (jfw/radar--svg rings (jfw/radar--bands rings)
                              (plist-get data :layers) (jfw-test/drawn-radar))))
    ;; Every entry's name is in the drawing, whether or not it had room.
    (dolist (blip (plist-get data :blips))
      (should (string-match-p
               (regexp-quote (jfw/escape-html
                              (jfw/radar--shorten (plist-get blip :label) 30)))
               svg)))
    ;; Some had room at rest, and some are marked as held back.
    (should (string-match-p "class=\"jfw-radar-blip-label\"" svg))
    (should (string-match-p "jfw-radar-blip-label is-cramped" svg))))

(ert-deftest jfw-test/radar-needs-no-script ()
  "The radar is part of the page now, so no page downloads a script for it."
  (should-not (assoc "radar" jfw/page-script-alist))
  (should-not (jfw/page-scripts (list :scripts "radar"))))

;;; ---------------------------------------------------------------------
;;; Reading the articles together
;;; ---------------------------------------------------------------------

(defun jfw-test/article (slug category keywords date title)
  "Return a catalogue entry shaped like the ones the build collects."
  (list :url (format "/blog/articles/%s/%s/" category slug)
        :title title :category category :keywords keywords
        :date-key (string-to-number date)))

(ert-deftest jfw-test/article-keywords-are-read-from-the-source ()
  "The keywords an article declares are the ones the index shows."
  (let ((file (make-temp-file "jfw-keywords" nil ".org")))
    (unwind-protect
        (progn
          (with-temp-file file
            (insert "#+title: A post\n#+keywords: Emacs, GNU Guix , Lisp\n"))
          (should (equal (jfw/article-keyword-list file)
                         '("Emacs" "GNU Guix" "Lisp")))
          ;; A post that declares none answers with none, not with ("").
          (with-temp-file file (insert "#+title: Another post\n"))
          (should-not (jfw/article-keyword-list file)))
      (delete-file file))))

(ert-deftest jfw-test/related-articles-share-keywords-before-category ()
  "A shared keyword weighs more than a shared category, and an article
with neither in common is not offered."
  (let* ((jfw/blog-articles-cache
          (list (jfw-test/article "dev" "dev" '("Emacs" "Lisp") "20250101" "A")
                (jfw-test/article "b" "dev" '("Lisp") "20240101" "B")
                (jfw-test/article "c" "go" '("Emacs" "Guix") "20240201" "C")
                (jfw-test/article "d" "go" '("Haskell") "20240301" "D")))
         (related (jfw/article-related (car jfw/blog-articles-cache))))
    (should (equal (mapcar (lambda (article) (plist-get article :title)) related)
                   '("B" "C")))
    ;; D shares nothing but its category with C, and nothing at all with A.
    (should (equal (mapcar (lambda (article) (plist-get article :title))
                           (jfw/article-related (nth 3 jfw/blog-articles-cache)))
                   '("C")))
    (should-not (member "D" (mapcar (lambda (article) (plist-get article :title))
                                    related)))))

(ert-deftest jfw-test/article-neighbours-are-the-articles-around-it ()
  "The catalogue runs newest first, and the links say which is which."
  (let* ((jfw/blog-articles-cache
          (list (jfw-test/article "a" "dev" nil "20250301" "A")
                (jfw-test/article "b" "dev" nil "20250201" "B")
                (jfw-test/article "c" "dev" nil "20250101" "C")))
         (middle (nth 1 jfw/blog-articles-cache))
         (neighbours (jfw/article-neighbours middle)))
    (should (equal (plist-get (car neighbours) :title) "A"))
    (should (equal (plist-get (cdr neighbours) :title) "C"))
    ;; The ends of the list have only one neighbour each.
    (should-not (car (jfw/article-neighbours (car jfw/blog-articles-cache))))
    (should-not (cdr (jfw/article-neighbours (nth 2 jfw/blog-articles-cache))))))

(ert-deftest jfw-test/article-chrome-is-only-for-articles ()
  "A page that is not an article gets no neighbours and no related reading."
  (let ((jfw/blog-articles-cache
         (list (jfw-test/article "a" "dev" '("Emacs") "20250301" "A")
               (jfw-test/article "b" "dev" '("Emacs") "20250201" "B"))))
    (should-not (jfw/article-chrome-html "/blog/"))
    (should-not (jfw/article-chrome-html "/blog/articles/dev/missing/"))
    ;; An article with neighbours or related reading carries them; one with
    ;; neither answers with nothing rather than an empty string.
    (should (string-match-p "jfw-article-neighbours"
                            (jfw/article-chrome-html "/blog/articles/dev/a/")))
    (let ((jfw/blog-articles-cache
           (list (jfw-test/article "a" "dev" '("Emacs") "20250301" "A"))))
      (should-not (jfw/article-chrome-html "/blog/articles/dev/a/")))))

(ert-deftest jfw-test/archive-groups-articles-by-year ()
  "Years run newest first and an undated article is still listed."
  (let ((groups (jfw/archive-groups
                 (list (jfw-test/article "a" "dev" nil "20250301" "A")
                       (jfw-test/article "b" "dev" nil "20240101" "B")
                       (list :url "/blog/articles/dev/c/" :title "C"
                             :category "dev" :date-key nil)))))
    (should (equal (mapcar #'car groups) '("2025" "2024" "Undated")))
    (should (= (length (cdr (nth 2 groups))) 1))))

(ert-deftest jfw-test/archive-html-links-every-article ()
  "The archive is built from the catalogue, so it cannot forget an article."
  (let ((jfw/blog-articles-cache
         (list (jfw-test/article "a" "dev" nil "20250301" "A")
               (jfw-test/article "b" "lisps" nil "20240101" "B"))))
    (let ((html (jfw/blog-archive-html)))
      (should (string-match-p "<h2 id=\"2025\">2025</h2>" html))
      (should (string-match-p "href=\"/blog/articles/dev/a/\"" html))
      (should (string-match-p "href=\"/blog/articles/lisps/b/\"" html))
      (should (string-match-p ">Lisps<" html)))))

(ert-deftest jfw-test/keyword-index-counts-and-orders-the-words ()
  "The most used keyword comes first, and each one knows its articles."
  (let ((index (jfw/keyword-index
                (list (jfw-test/article "a" "dev" '("Emacs" "Lisp") "20250301" "A")
                      (jfw-test/article "b" "dev" '("emacs") "20250201" "B")))))
    (should (equal (car (car index)) "Emacs"))
    (should (= (length (cdr (car index))) 2))
    (should (equal (mapcar (lambda (entry) (downcase (car entry))) index)
                   '("emacs" "lisp")))))

(ert-deftest jfw-test/keyword-index-page-links-its-sections ()
  "Every chip in the cloud lands on the section that lists the articles."
  (let ((jfw/blog-articles-cache
         (list (jfw-test/article "a" "dev" '("GNU Guix") "20250301" "A"))))
    (let ((html (jfw/blog-keyword-index-html)))
      (should (string-match-p "href=\"#gnu-guix\"" html))
      (should (string-match-p "<h2 id=\"gnu-guix\">GNU Guix</h2>" html))
      (should (string-match-p "jfw-keyword-count" html))
      (should (string-match-p "href=\"/blog/articles/dev/a/\"" html)))))

(ert-deftest jfw-test/listing-archive-and-keywords-are-listings-the-build-knows ()
  "A page asks for the archive or the index the same way it asks for a
category, and the build answers with the listing rather than with nothing."
  (let ((jfw/blog-articles-cache
         (list (jfw-test/article "a" "dev" '("Emacs") "20250301" "A"))))
    (should (string-match-p "jfw-archive" (jfw/listing-html "archive" "/blog/archive/")))
    (should (string-match-p "jfw-keyword-cloud" (jfw/listing-html "keywords" "/blog/keywords/")))
    ;; An unknown listing is still reported rather than guessed at.
    (should-not (jfw/listing-html "nonsense" "/blog/"))))

;;; ---------------------------------------------------------------------
;;; Code blocks carry their own button
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/src-block-carries-its-copy-button ()
  "The button is written by the build, so the page has it before any script
runs, and a block with nothing in it gets no button at all."
  (cl-letf (((symbol-function 'org-html-format-code)
             (lambda (_block _info) "  (+ 1 2)\n")))
    (let ((html (jfw/org-html-src-block nil nil nil)))
      (should (string-prefix-p "<div class=\"jfw-code\"><pre>(+ 1 2)</pre>" html))
      (should (string-match-p "class=\"jfw-copy\"" html))
      (should (string-match-p "aria-label=\"Copy this code block" html))))
  (cl-letf (((symbol-function 'org-html-format-code)
             (lambda (_block _info) "\n")))
    (should-not (string-match-p "jfw-copy" (jfw/org-html-src-block nil nil nil)))))

;;; ---------------------------------------------------------------------
;;; Text read out of an Org item
;;; ---------------------------------------------------------------------

(ert-deftest jfw-test/radar-keeps-the-space-around-a-link ()
  "Org hands the text around a link back in pieces, and the pieces have to
be joined the way the source read."
  (should (equal (jfw/radar--join '("Guile Scheme" "and Lisps in general"))
                 "Guile Scheme and Lisps in general"))
  (should (equal (jfw/radar--join '("Scheme" "," "and Lisps")) "Scheme, and Lisps"))
  (should (equal (jfw/radar--join '("a" " b")) "a b")))

(ert-deftest jfw-test/radar-reads-a-link-and-the-words-after-it ()
  "The blip label is the sentence, not the words run together."
  (let ((blips (plist-get (jfw-test/radar) :blips)))
    (should (string-match-p "\\`Guile Scheme and Lisps in general\\'"
                            (plist-get (car blips) :label)))))

;;; ---------------------------------------------------------------------
;;; Site search
;;; ---------------------------------------------------------------------
;; The index is written by the build out of ./docs, so a reader's browser
;; never asks the server to walk a directory. These tests state what goes
;; into it: the prose of every published page, at the address the page
;; answers at, and nothing that is metadata rather than content.

(ert-deftest jfw-test/search-text-keeps-what-a-reader-would-search-for ()
  "The index carries a page's prose and code, not its Org bookkeeping."
  (jfw-test/with-temp-org
      (concat "#+title: A page about files\n"
              "#+keywords: descriptors, go\n"
              "#+attr_html: :class example\n"
              "\n"
              "* Opening\n"
              "The [[file:other.org][other page]] explains =os.Open=.\n"
              "A bare [[https://example.org/manual]] link.\n"
              "#+begin_src go\n"
              "fd, err := os.Open(\"x\")\n"
              "#+end_src\n"
              "# a comment nobody searches for\n")
    (let ((text (jfw/search-text file)))
      ;; Keywords, block fences and comments are not content.
      (should-not (string-match-p "#\\+" text))
      (should-not (string-match-p "attr_html" text))
      (should-not (string-match-p "comment nobody" text))
      ;; The words of a heading survive; the stars that made it one do not.
      (should (string-match-p "Opening" text))
      (should-not (string-match-p "\\*" text))
      ;; A link is indexed as the text a reader sees, plus its target when
      ;; it has none.
      (should (string-match-p "other page explains" text))
      (should-not (string-match-p "file:other.org" text))
      (should (string-match-p "https://example.org/manual" text))
      ;; Code inside a block is content: it is what a reader searches for.
      (should (string-match-p "os.Open" text))
      ;; The text is one line, so a browser does not carry the source's
      ;; line breaks into a result.
      (should-not (string-match-p "\n" text)))))

(ert-deftest jfw-test/search-documents-cover-every-published-page-in-docs ()
  "Every Org file under ./docs that publishes is in the index, at the address
it answers at, and a page that only forwards readers elsewhere is not."
  (let* ((files (jfw/search-files))
         (documents (jfw/search-documents))
         (redirects (cl-remove-if-not (lambda (file) (jfw/org-keyword file "redirect"))
                                      files))
         (urls (mapcar (lambda (document) (plist-get document :url)) documents)))
    (should files)
    (should (= (length documents) (- (length files) (length redirects))))
    (should (cl-every (lambda (url) (string-prefix-p "/" url)) urls))
    ;; A URL answers with one page, not two: the catalogue is keyed by where
    ;; a page lives, and two files that publish to the same place would make
    ;; one of them unreachable.
    (should (= (length urls) (length (delete-dups (copy-sequence urls)))))
    ;; The pages a reader looks for are there, spelled as the site spells
    ;; them rather than as their files are named.
    (dolist (path (list "/" "/documentation/" (jfw-test/any-article-path)))
      (let ((document (cl-find path documents
                               :key (lambda (document) (plist-get document :url))
                               :test #'equal)))
        (should document)
        (should (plist-get document :title))
        (should (plist-get document :section))
        (should (plist-get document :text))))
    ;; An article carries the date a result shows beside it.
    (let ((article (cl-find (jfw-test/any-article-path) documents
                            :key (lambda (document) (plist-get document :url))
                            :test #'equal)))
      (should (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\'"
                              (plist-get article :date))))))

(ert-deftest jfw-test/search-index-is-json-a-browser-can-read ()
  "The index is one JSON array of records, and a record carries what a
result shows and what the search is matched against."
  (let* ((documents (list (list :url "/a/" :title "A & B" :section "Dev"
                                :date "2025-04-11" :keywords '("Emacs" "Lisp")
                                :text "Prose about Emacs.")
                          (list :url "/b/" :title "No date" :section "Docs"
                                :keywords nil :text "More prose.")))
         (parsed (json-parse-string (jfw/search-index-json documents)
                                    :object-type 'alist)))
    (should (vectorp parsed))
    (should (= (length parsed) 2))
    (let ((first (aref parsed 0)))
      (should (equal (alist-get 'url first) "/a/"))
      (should (equal (alist-get 'title first) "A & B"))
      (should (equal (alist-get 'section first) "Dev"))
      (should (equal (alist-get 'date first) "2025-04-11"))
      (should (equal (alist-get 'keywords first) ["Emacs" "Lisp"]))
      (should (equal (alist-get 'text first) "Prose about Emacs.")))
    ;; A page with no date carries no date rather than a null or an empty
    ;; string, and a page with no keywords carries an empty list.
    (let ((second (aref parsed 1)))
      (should-not (assq 'date second))
      (should (equal (alist-get 'keywords second) [])))))

(ert-deftest jfw-test/write-search-index-writes-the-file-the-site-fetches ()
  "Publishing leaves an index behind where the search box looks for it."
  (let ((directory (make-temp-file "jfw-search" t)))
    (unwind-protect
        (progn
          (should (= (jfw/write-search-index directory)
                     (length (jfw/search-documents))))
          (let ((file (expand-file-name "search.json" directory)))
            (should (file-exists-p file))
            (with-temp-buffer
              ;; The index is UTF-8 whatever the machine's locale is; say so
              ;; rather than let Emacs ask.
              (let ((coding-system-for-read 'utf-8))
                (insert-file-contents file))
              (let ((parsed (json-parse-string (buffer-string) :object-type 'alist)))
                (should (vectorp parsed))
                (should (> (length parsed) 0))))))
      (delete-directory directory t))))

(ert-deftest jfw-test/site-header-carries-the-search-box ()
  "The bar has a search field on every page, with the results panel it
fills and the address it fetches the index from."
  (let ((html (sxml-to-xml (car (jfw/site-header "/")))))
    (should (string-match-p "data-jfw-search=\"true\"" html))
    (should (string-match-p "type=\"search\"" html))
    (should (string-match-p "name=\"q\"" html))
    (should (string-match-p "aria-label=\"Search" html))
    ;; The results panel is closed until there is something to put in it.
    (should (string-match-p "data-jfw-search-results=\"true\"" html))
    (should (string-match-p "hidden" html))
    ;; The index is fetched from the page's own address: a development build
    ;; and a deployed one read the file they were built beside.
    (should (string-match-p "data-jfw-index=\"/search.json\"" html))))

;;; ---------------------------------------------------------------------
;;; Brand
;;; ---------------------------------------------------------------------
;; The brand is one name, one line and one mark, and the build is where the
;; line has to stay true: the title of the front page, the description a
;; search result shows, the footer on every page and the mark beside the
;; README. These tests state those four, so a change of words cannot leave
;; the site saying something else.

(ert-deftest jfw-test/home-page-title-leads-with-the-brand ()
  "The front page's title is the brand's own, and every other page keeps the
site's name behind its own."
  (let ((home (jfw/generate-page "A title" "<p>Hello</p>"
                                 (jfw-test/info "docs/home/index.org" "2025-04-11")))
        (inner (jfw/generate-page "A title" "<p>Hello</p>"
                                  (jfw-test/info "docs/documentation/index.org" "2025-04-11"))))
    (should (string-match-p (regexp-quote (format "<title>%s</title>" jfw/site-title)) home))
    (should (string-match-p "<title>A title - jointhefreeworld</title>" inner))
    ;; The headline a reader meets is still the page's own title.
    (should (string-match-p "class=\"site-post-title\">A title" home))))

(ert-deftest jfw-test/footer-carries-the-line-the-site-is-about ()
  "A reader who scrolls to the foot of any page is told what this is."
  (let ((html (sxml-to-xml (car (jfw/site-footer)))))
    (should (string-match-p (regexp-quote jfw/brand-line) html))))

(ert-deftest jfw-test/default-description-is-the-brand-line ()
  "A page that does not describe itself is described by the brand, in a
sentence short enough for a search result, and the site-wide card agrees."
  (should (string-match-p (regexp-quote jfw/brand-line) jfw/default-description))
  (should (<= (length jfw/default-description) 160))
  (should (string-match-p (regexp-quote jfw/brand-line) jfw/og-image-alt)))

(ert-deftest jfw-test/logo-is-well-formed-and-wears-the-site-palette ()
  "The mark beside the README is the site's own mark: a well-formed SVG in
the warm palette the cards and the page already share, not a second brand
in indigo."
  (skip-unless (fboundp 'libxml-parse-xml-region))
  (let ((svg (with-temp-buffer
               (insert-file-contents (expand-file-name "logo.svg" jfw-test/root))
               (buffer-string))))
    (should (string-prefix-p "<?xml" svg))
    (should (string-match-p "viewBox=\"0 0 64 64\"" svg))
    (should (string-match-p "#0e0a09" svg))
    (should (string-match-p "#e8c07a" svg))
    (should-not (string-match-p "#645fc1" svg))
    (with-temp-buffer
      (insert svg)
      (should (libxml-parse-xml-region (point-min) (point-max))))))

(provide 'jointhefreeworld-site-test)

;;; jointhefreeworld-site-test.el ends here
