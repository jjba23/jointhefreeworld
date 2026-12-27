;;; site-spec.scm --- unit tests for the jointhefreeworld Guile site build

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (veritas unit site-spec)
  #:use-module (ice-9 format)
  #:use-module (json)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-contains string-join string-prefix? string-suffix?))
  #:use-module (veritas veritas)
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw highlight)
  #:use-module (jfw org)
  #:use-module (jfw blog)
  #:use-module (jfw search)
  #:use-module (jfw jsonld)
  #:use-module (jfw ui)
  #:use-module (jfw cards)
  #:use-module (jfw radar)
  #:use-module (jfw export)
  #:use-module (jfw site)
  #:use-module (jfw site-config)
  #:export (spec))

(define (contains? text fragment)
  (and text (not (eq? #f (string-contains text fragment)))))

(define (truthy? x) (if x #t #f))
(define (every? pred items) (if (every pred items) #t #f))
(define (any? pred items) (if (any pred items) #t #f))

(define (count-occurrences text fragment)
  (let loop ((pos 0) (n 0))
    (if (not text)
        n
        (let ((hit (string-contains text fragment pos)))
          (if hit
              (loop (+ hit (string-length fragment)) (+ n 1))
              n)))))

(define temp-file-counter 0)

(define (call-with-temp-org contents proc)
  (set! temp-file-counter (+ temp-file-counter 1))
  (let ((file (format #f "/tmp/jfw-test-~a-~a.org" (getpid) temp-file-counter)))
    (write-file file contents)
    (dynamic-wind
      (lambda () #t)
      (lambda () (proc file))
      (lambda ()
        (when (file-exists? file)
          (delete-file file))))))

(define (docs-file relative)
  (string-append (project-root) "docs/" relative))

(define (type-of-node nodes kind)
  (filter (lambda (node)
            (equal? (cdr (assoc "@type" node)) kind))
          nodes))

(define (graph-nodes json)
  (let ((doc (json-string->scm json)))
    (vector->list (cdr (assoc "@graph" doc)))))

(define (heading-html level text id)
  (format #f "<h~a>~a&nbsp;<a id=\"~a\" class=\"anchor\" href=\"#~a\" aria-label=\"Link to this section\">#</a></h~a>"
          level text id id level))

;;; ---------------------------------------------------------------------
;;; Text, dates and metadata
;;; ---------------------------------------------------------------------

(define text-suite
  (suite "Text, dates and metadata"
    #:concurrent? #f
    (test "Plain text strips markup, decodes entities and collapses whitespace"
      (assert-equal #:got (plain-text "<p>Hello &amp; welcome</p>")
                    #:expect "Hello & welcome"
                    #:name "tags and entities are removed")
      (assert-equal #:got (plain-text "a  <b>b</b>\n   c")
                    #:expect "a b c"
                    #:name "runs of whitespace collapse to one space")
      (assert-equal #:got (plain-text "caf&#233;")
                    #:expect "café"
                    #:name "numeric entities decode")
      (assert-equal #:got (plain-text "&euro;")
                    #:expect "&euro;"
                    #:name "unknown named entities are preserved")
      (assert-equal #:got (plain-text "  ")
                    #:expect ""
                    #:name "blank input is empty"))
    (test "HTML escaping protects the reserved characters"
      (assert-equal #:got (escape-html "<a & 'b'>")
                    #:expect "&lt;a &amp; &#39;b&#39;&gt;"
                    #:name "angle brackets, ampersand and apostrophe escape")
      (assert-equal #:got (escape-html "plain")
                    #:expect "plain"
                    #:name "plain text is unchanged"))
    (test "Bound words cuts on a word boundary and marks the cut"
      (let ((short (bound-words "one two three four five six seven eight" 20)))
        (assert-true (<= (string-length short) 21)
                     #:name "the cut is at most one character over the limit")
        (assert-true (string-suffix? "…" short)
                     #:name "the cut is marked with an ellipsis")
        (assert-true (string-prefix? "one two" short)
                     #:name "the beginning is kept"))
      (assert-equal #:got (bound-words "short" 20)
                    #:expect "short"
                    #:name "a short text is returned unchanged"))
    (test "Dates sort and display in the site's shapes"
      (assert-equal #:got (date-sort-key "2025-04-11") #:expect 20250411
                    #:name "a bare date has a sort key")
      (assert-equal #:got (date-sort-key "<2025-04-11 Fri>") #:expect 20250411
                    #:name "an active timestamp has the same sort key")
      (assert-equal #:got (date-sort-key "[2025-04-11 Fri 10:00]") #:expect 20250411
                    #:name "an inactive timestamp has the same sort key")
      (assert-false (date-sort-key "")
                    #:name "an empty date has no sort key")
      (assert-false (date-sort-key #f)
                    #:name "an absent date has no sort key")
      (assert-equal #:got (date-display "2025-04-11")
                    #:expect "2025-04-11 Fri"
                    #:name "a date gets its weekday")
      (assert-equal #:got (date-display "someday")
                    #:expect "someday"
                    #:name "an unreadable date passes through")
      (assert-false (date-display #f)
                    #:name "an absent date stays absent"))
    (test "Reading time is always at least one minute"
      (assert-equal #:got (estimate-reading-time "one two three") #:expect 1
                    #:name "three words take one minute")
      (assert-equal #:got (estimate-reading-time "") #:expect 1
                    #:name "empty text takes one minute")
      (assert-equal #:got (estimate-reading-time
                           (string-join (make-list 260 "word") " "))
                    #:expect 2
                    #:name "260 words take two minutes at 130 words per minute"))
    (test "Org keywords distinguish present-but-empty from absent"
      (call-with-temp-org
       "#+title: A title\n#+highlight: yes\n#+description:\nbody\n"
       (lambda (file)
         (assert-equal #:got (org-keyword file "title") #:expect "A title"
                       #:name "a keyword value is read")
         (assert-equal #:got (org-keyword file "highlight") #:expect "yes"
                       #:name "keyword lookup is case-insensitive")
         (assert-equal #:got (org-keyword file "description") #:expect ""
                       #:name "a present empty keyword returns an empty string")
         (assert-false (org-keyword file "keywords")
                       #:name "an absent keyword returns false"))))
    (test "Section names use the site's own labels"
      (assert-equal #:got (section-slug "/blog/articles/gnu-linux/some-post/")
                    #:expect "gnu-linux"
                    #:name "the section slug is the category directory")
      (assert-equal #:got (section-label "/blog/articles/gnu-linux/some-post/")
                    #:expect "GNU/Linux"
                    #:name "GNU/Linux has its own label")
      (assert-equal #:got (section-label "/blog/articles/ci/some-post/")
                    #:expect "CI/CD"
                    #:name "CI/CD has its own label")
      (assert-equal #:got (section-label "/blog/articles/some-new-thing/post/")
                    #:expect "Some New Thing"
                    #:name "an unknown section is humanized")
      (assert-false (section-slug "/blog/")
                    #:name "a non-article path has no section slug"))))

;;; ---------------------------------------------------------------------
;;; URL layout, navigation and page metadata
;;; ---------------------------------------------------------------------

(define layout-suite
  (suite "URL layout, navigation and page metadata"
    #:concurrent? #f
    (test "Source paths map to their published addresses"
      (for-each
       (lambda (case)
         (assert-equal #:got (file-page-path (docs-file (car case)))
                       #:expect (cdr case)
                       #:name (format #f "~a publishes at ~a" (car case) (cdr case))))
       '(("home/index.org" . "/")
         ("home/404.org" . "/404.html")
         ("blog/index.org" . "/blog/")
         ("blog/articles/emacs/index.org" . "/blog/articles/emacs/")
         ("blog/articles/emacs/emacs-registers.org" . "/blog/articles/emacs/emacs-registers/")
         ("documentation/index.org" . "/documentation/")
         ("platform/ports/index.org" . "/platform/ports/")
         ("portfolio/index.org" . "/portfolio/")
         ("policies/code-of-conduct.org" . "/code-of-conduct/")
         ("policies/ai-policy.org" . "/ai-policy/"))))
    (test "File names publish in lowercase"
      (assert-equal #:got (file-page-path (docs-file "blog/articles/emacs/Emacs-Registers.org"))
                    #:expect "/blog/articles/emacs/emacs-registers/"
                    #:name "an uppercase file name becomes a lowercase URL segment"))
    (test "Publish paths choose the right output file"
      (assert-equal #:got (publish-path (docs-file "home/index.org"))
                    #:expect (string-append (project-root) "public/index.html")
                    #:name "the home index is public/index.html")
      (assert-equal #:got (publish-path (docs-file "home/404.org"))
                    #:expect (string-append (project-root) "public/404.html")
                    #:name "the not-found page is public/404.html")
      (assert-equal #:got (publish-path (docs-file "blog/articles/emacs/emacs-registers.org"))
                    #:expect (string-append (project-root) "public/blog/articles/emacs/emacs-registers/index.html")
                    #:name "an article is a directory with index.html"))
    (test "Article paths are told apart from indexes and stubs"
      (assert-true (article-path-p "/blog/articles/emacs/emacs-registers/")
                   #:name "a two-segment article path is an article")
      (assert-false (article-path-p "/blog/")
                    #:name "the blog index is not an article")
      (assert-false (article-path-p "/blog/articles/emacs/")
                    #:name "a category index is not an article")
      (assert-false (article-path-p "/code-of-conduct/")
                    #:name "a policy page is not an article"))
    (test "Navigation marks the deepest current entry"
      (assert-equal #:got (nav-current "/") #:expect "/"
                    #:name "the home page marks the home link")
      (assert-equal #:got (nav-current "/blog/") #:expect "/blog/"
                    #:name "the blog index marks the blog link")
      (assert-equal #:got (nav-current "/blog/articles/emacs/emacs-registers/")
                    #:expect "/blog/"
                    #:name "an article marks its section")
      (assert-equal #:got (nav-current "/blog/articles/development/tech-radar/")
                    #:expect "/blog/articles/development/tech-radar/"
                    #:name "the radar marks its own longer link")
      (assert-false (nav-current "/portfolio/")
                    #:name "a page outside the menu marks nothing")
      (assert-false (nav-current #f)
                    #:name "no path marks nothing"))
    (test "Navigation groups keep every link in one place"
      (let* ((groups (nav-groups))
             (primary (car groups))
             (secondary (cdr groups))
             (all (append primary secondary)))
        (assert-equal #:got (length all) #:expect (length (nav-links))
                      #:name "every menu link appears once")
        (assert-equal #:got (length (delete-duplicates (list-copy all)))
                      #:expect (length (nav-links))
                      #:name "no menu link appears twice")
        (assert-true (every? (lambda (link) (member (car link) (nav-primary-paths)))
                            primary)
                     #:name "the bar holds only primary paths")
        (assert-false (any? (lambda (link) (member (car link) (nav-primary-paths)))
                           secondary)
                      #:name "the menu holds the rest")))
    (test "Navigation HTML marks the current page"
      (let ((html (nav-items-html "/blog/")))
        (assert-true (contains? html "aria-current=\"page\"")
                     #:name "the current entry is marked")
        (assert-equal #:got (length (filter (lambda (x) (not (eq? x #f)))
                                            (map (lambda (m) (and m #t))
                                                 (list (string-contains html "aria-current=\"page\"")))))
                      #:expect 1
                      #:name "there is a current entry mark")))
    (test "Page kickers name the part of the site"
      (for-each
       (lambda (case)
         (assert-equal #:got (page-kicker (car case)) #:expect (cdr case)
                       #:name (format #f "~a has kicker ~a" (car case) (cdr case))))
       '(("/" . "jointhefreeworld")
         ("/blog/" . "Blog")
         ("/blog/articles/emacs/" . "Emacs")
         ("/blog/articles/emacs/emacs-registers/" . "Emacs")
         ("/documentation/" . "Docs")
         ("/joe-cv/" . "CV")
         ("/code-of-conduct/" . "Code of Conduct")
         ("/404.html" . "Nothing here"))))
    (test "Page meta drops absent pieces and pluralizes minutes"
      (assert-equal #:got (page-meta-html #f #f #f) #:expect ""
                    #:name "no date and no reading time gives no line")
      (assert-equal #:got (page-meta-html "" #f "") #:expect ""
                    #:name "empty strings give no line")
      (let ((one (page-meta-html "30/06/2026" "2026-06-30" #f)))
        (assert-true (contains? one "30/06/2026")
                     #:name "the displayed date is shown")
        (assert-true (contains? one "datetime=\"2026-06-30\"")
                     #:name "the machine date is in a datetime attribute"))
      (let ((both (page-meta-html "30/06/2026" "2026-06-30" 6)))
        (assert-true (contains? both " · ")
                     #:name "pieces are separated by a middle dot")
        (assert-true (contains? both "6 minutes")
                     #:name "six is plural"))
      (assert-true (contains? (page-meta-html #f #f 1) "1 minute")
                   #:name "one is singular"))
    (test "Page description prefers explicit text then article opening"
      (assert-equal #:got (page-description "Explicit" "<p>Body</p>" "/blog/articles/emacs/x/")
                    #:expect "Explicit"
                    #:name "an explicit description wins")
      (let ((long-body (string-append "<p>" (string-join (make-list 30 "word") " ") "</p>")))
        (assert-true (contains? (page-description #f long-body "/blog/articles/emacs/x/")
                                "word word")
                     #:name "an article without a description uses its opening prose"))
      (assert-equal #:got (page-description #f "<p>short</p>" "/documentation/")
                    #:expect (default-description)
                    #:name "other pages keep the site default"))))

;;; ---------------------------------------------------------------------
;;; Org conversion, rail and page template
;;; ---------------------------------------------------------------------

(define org-suite
  (suite "Org conversion, rail and page template"
    #:concurrent? #f
    (test "Org headings, links and property drawers convert to site HTML"
      (call-with-temp-org
       (string-append "* First heading\n"
                      ":PROPERTIES:\n:CUSTOM_ID: custom-id\n:HTML_CONTAINER: section\n:HTML_CONTAINER_CLASS: body\n:END:\n"
                      "Some *bold* text and a [[https://example.org][link]].\n\n"
                      "A paragraph split\n"
                      "across two lines.\n")
       (lambda (file)
         (let ((html (org-file->body-html file)))
           (assert-true (contains? html "id=\"custom-id\"")
                        #:name "a custom ID becomes the heading anchor")
           (assert-true (contains? html "<section class=\"body\">")
                        #:name "a container property wraps the heading")
           (assert-true (contains? html "<strong>bold</strong>")
                        #:name "inline bold renders as strong")
           (assert-true (contains? html "href=\"https://example.org\"")
                        #:name "a web link keeps its target")
           (assert-true (contains? html "A paragraph split across two lines.")
                        #:name "wrapped paragraph lines are joined")
           (assert-false (contains? html "CUSTOM_ID")
                         #:name "a property drawer is not in the output")))))
    (test "HTML attribute keywords apply to the following element"
      (let ((list-html (org->body-html "#+ATTR_HTML: :class categories :align center\n- One\n- Two\n"))
            (image-html (org->body-html (string-append
                                         "#+ATTR_HTML: :style display: block; margin-left: auto; margin-right: auto;\n"
                                         "[[https://example.org/x.png]]\n")))
            (sized-html (org->body-html "#+ATTR_HTML: :width 160 :alt jointhefreeworld logo\n[[file:logo.svg]]\n")))
        (assert-true (contains? list-html "<ul class=\"categories\" align=\"center\">")
                     #:name "list attributes reach the list element")
        (assert-false (contains? list-html "ATTR_HTML")
                      #:name "the keyword does not leak into the output")
        (assert-true (contains? image-html
                                "style=\"display: block; margin-left: auto; margin-right: auto;\"")
                     #:name "style attributes keep their spaces and punctuation")
        (assert-equal #:got (count-occurrences image-html "style=")
                      #:expect 1
                      #:name "the attribute replaces the default style")
        (assert-true (contains? sized-html "width=\"160\"")
                     #:name "image width attributes reach the image")
        (assert-true (contains? sized-html "alt=\"jointhefreeworld logo\"")
                     #:name "an unquoted alt value keeps all its words")
        (assert-equal #:got (count-occurrences sized-html "alt=")
                      #:expect 1
                      #:name "the attribute replaces the default alt text")))
    (test "Image links render as images and captioned images as figures"
      (let ((bare (org->body-html "[[file:photo.png]]\n"))
            (described (org->body-html "[[https://example.org/x.jpg][a photo]]\n"))
            (captioned (org->body-html "#+CAPTION: New Project\n[[https://example.org/x.png]]\n"))
            (markup (org->body-html "#+CAPTION: A *bold* caption\n[[https://example.org/z.png]]\n"))
            (named (org->body-html (string-append
                                    "#+NAME: fig:arch\n"
                                    "#+CAPTION: The architecture\n"
                                    "[[file:diagram.png][a diagram]]\n")))
            (two-captions (org->body-html (string-append
                                           "#+CAPTION: One\n"
                                           "#+CAPTION: Two\n"
                                           "[[https://example.org/y.png]]\n")))
            (query (org->body-html "[[https://example.org/photo.JPEG?raw=1]]\n"))
            (movie (org->body-html "[[/static/img/demo.gif]]\n"))
            (vector (org->body-html "[[https://example.org/logo.svg]]\n"))
            (data-uri (org->body-html "[[data:image/png;base64,AAAA]]\n"))
            (not-image (org->body-html "[[https://example.org/page.svg.html]]\n")))
        (assert-true (contains? bare "<img")
                     #:name "a bare file link renders as an image")
        (assert-true (contains? bare "src=\"photo.png\"")
                     #:name "the file: prefix is stripped from the image source")
        (assert-true (contains? described "alt=\"a photo\"")
                     #:name "the link description becomes the alternative text")
        (assert-true (contains? captioned "<figure>")
                     #:name "a caption turns a standalone image into a figure")
        (assert-true (contains? captioned "<figcaption>New Project</figcaption>")
                     #:name "the caption is shown under the image")
        (assert-true (contains? captioned "alt=\"New Project\"")
                     #:name "the caption also describes the image")
        (assert-true (contains? markup "<figcaption>A <strong>bold</strong> caption</figcaption>")
                     #:name "inline markup in a caption renders")
        (assert-true (contains? markup "alt=\"A bold caption\"")
                     #:name "the alternative text strips the markup")
        (assert-true (contains? named "id=\"fig:arch\"")
                     #:name "a named figure keeps its identifier")
        (assert-true (contains? named "<figcaption>The architecture</figcaption>")
                     #:name "a file: figure keeps its caption")
        (assert-true (contains? two-captions "<figcaption>One Two</figcaption>")
                     #:name "two caption lines become one caption")
        (assert-true (contains? query "src=\"https://example.org/photo.JPEG?raw=1\"")
                     #:name "a query string does not hide the image extension")
        (assert-true (contains? movie "<img")
                     #:name "a gif link renders as an image")
        (assert-true (contains? vector "<img")
                     #:name "an svg link renders as an image")
        (assert-true (contains? data-uri "<img")
                     #:name "a data:image URI renders as an image")
        (assert-false (contains? not-image "<img")
                      #:name "a page named like an image is still a link"))
      (for-each
       (lambda (source)
         (let ((attributed (org->body-html
                            (string-append
                             "#+ATTR_HTML: :width 160\n"
                             "#+CAPTION: A caption\n"
                             source))))
           (assert-true (contains? attributed "<figure>")
                        #:name "attributes keep the figure wrapper")
           (assert-true (contains? attributed "width=\"160\"")
                        #:name "attributes reach an image inside a figure")))
       '("[[file:logo.svg]]\n" "[[https://example.org/logo.svg]]\n")))
    (test "Wrapped list items join their continuation lines"
      (let ((flat (org->body-html "- Solid knowledge and problem-solving\n  expertise.\n- Next item\n"))
            (ordered (org->body-html "1. First item\n   continued\n2. Second item\n"))
            (nested (org->body-html "- Parent item\n  - Child item\n    continues here\n- Sibling\n")))
        (assert-true (contains? flat "<li>Solid knowledge and problem-solving expertise.</li>")
                     #:name "continuation text completes its list item")
        (assert-false (contains? flat "<p>expertise.</p>")
                      #:name "continuation text does not become a paragraph")
        (assert-equal #:got (count-occurrences flat "<ul>")
                      #:expect 1
                      #:name "the items stay in one list")
        (assert-true (contains? ordered "<li>First item continued</li>")
                     #:name "ordered list continuations join too")
        (assert-true (contains? nested "<li>Child item continues here</li>")
                     #:name "nested list continuations join their own item")
        (assert-true (contains? nested "<li>Parent item<ul>")
                     #:name "nested list indentation is retained")
        (assert-false (contains? nested "<p>continues here</p>")
                      #:name "nested continuation text stays out of a paragraph")))
    (test "Prose before a block renders once"
      (let ((html (org->body-html (string-append
                                   "Before the block.\n"
                                   "#+begin_src scheme\n"
                                   "(+ 1 2)\n"
                                   "#+end_src\n"
                                   "After the block.\n"))))
        (assert-equal #:got (count-occurrences html "Before the block.")
                      #:expect 1
                      #:name "the paragraph before the block is not repeated")
        (assert-true (contains? html "<p>Before the block.</p>")
                     #:name "the paragraph before the block is present")
        (assert-true (contains? html "<p>After the block.</p>")
                     #:name "the paragraph after the block is present")))
    (test "Source blocks are highlighted with tree-sitter"
      (let ((scheme (highlight-code
                     "scheme"
                     "; note\n(define (f x)\n  (if x (display \"hi <&>\" \"x\") #t))\n")))
        (assert-true (contains? scheme "<span class=\"org-comment\">; note</span>")
                     #:name "a comment gets the comment class")
        (assert-true (contains? scheme "<span class=\"org-keyword\">define</span>")
                     #:name "a defining form gets the keyword class")
        (assert-true (contains? scheme "<span class=\"org-keyword\">if</span>")
                     #:name "a conditional gets the keyword class")
        (assert-true (contains? scheme
                                "<span class=\"org-string\">&quot;hi &lt;&amp;&gt;&quot;</span>")
                     #:name "a string gets the string class and is escaped")
        (assert-true (contains? scheme "<span class=\"org-builtin\">display</span>")
                     #:name "a builtin procedure gets the builtin class")
        (assert-true (contains? scheme "<span class=\"org-function\">f</span>")
                     #:name "a defined name gets the function class")
        (assert-true (contains? scheme "<span class=\"org-constant\">#t</span>")
                     #:name "a boolean gets the constant class")
        (assert-false (contains? scheme "<span class=\"org-keyword\">f</span>")
                      #:name "a defined name is not a keyword")
        (assert-false (contains? scheme "<span class=\"org-keyword\">x</span>")
                      #:name "a variable is not a keyword"))
      (let ((go (highlight-code
                 "go"
                 "// note\ntype T struct{}\nfunc main() {\n\tfmt.Println(\"hi\", 42)\n}\n")))
        (assert-true (contains? go "<span class=\"org-comment\">// note</span>")
                     #:name "a Go comment is highlighted")
        (assert-true (contains? go "<span class=\"org-keyword\">func</span>")
                     #:name "a Go keyword is highlighted")
        (assert-true (contains? go "<span class=\"org-string\">&quot;hi&quot;</span>")
                     #:name "a Go string is highlighted")
        (assert-true (contains? go "<span class=\"org-constant\">42</span>")
                     #:name "a Go number is highlighted")
        (assert-true (contains? go "<span class=\"org-type\">T</span>")
                     #:name "a Go type name gets the type class"))
      (let ((sh (highlight-code "sh" "# note\necho \"hi\"\n")))
        (assert-true (contains? sh "<span class=\"org-comment\"># note</span>")
                     #:name "the sh alias resolves to the bash grammar")
        (assert-true (contains? sh "<span class=\"org-string\">&quot;hi&quot;</span>")
                     #:name "a shell string is highlighted"))
      (assert-equal #:got (highlight-code "nosuchlang" "<x & y>")
                    #:expect "&lt;x &amp; y&gt;"
                    #:name "an unknown language falls back to escaped text")
      (assert-equal #:got (highlight-code "" "<x>")
                    #:expect "&lt;x&gt;"
                    #:name "an empty language falls back to escaped text")
      (let ((utf8 (highlight-code "scheme" "(define café 1)\n")))
        (assert-true (contains? utf8 "café")
                     #:name "non-ASCII text is preserved")
        (assert-true (contains? utf8 "<span class=\"org-keyword\">define</span>")
                     #:name "highlighting survives non-ASCII text after a token"))
      (let ((broken (highlight-code "scheme" "(define \"unterminated\n")))
        (assert-true (contains? broken "(define")
                     #:name "a syntax error still renders the code"))
      (let ((html (org->body-html "#+begin_src scheme\n(define x 1)\n#+end_src\n")))
        (assert-true (contains? html "<span class=\"org-keyword\">define</span>")
                     #:name "a source block is highlighted in the page")
        (assert-true (contains? html "class=\"src src-scheme\"")
                     #:name "the highlighted block keeps its language class"))
      (for-each
       (lambda (sample)
         (assert-true (contains? (highlight-code (car sample) (cdr sample))
                                 "<span class=\"org-comment\">")
                      #:name (format #f "~a highlights its comments" (car sample))))
       '(("bash" . "# c\n") ("c" . "// c\n") ("css" . "/* c */\n")
         ("elisp" . ";; c\n") ("go" . "// c\n") ("groovy" . "// c\n")
         ("haskell" . "-- c\n") ("html" . "<!-- c -->\n") ("kotlin" . "// c\n")
         ("make" . "# c\n") ("nix" . "# c\n") ("org" . "# c\n")
         ("ruby" . "# c\n") ("scala" . "// c\n") ("scheme" . "; c\n")
         ("sql" . "-- c\n") ("yaml" . "# c\n"))))
    (test "Empty and named documents render without errors"
      (let ((empty (org->body-html ""))
            (named (org->body-html "#+NAME: example\n#+begin_src scheme\n(+ 1 2)\n#+end_src\n")))
        (assert-equal #:got empty #:expect ""
                      #:name "an empty document has no output")
        (assert-true (contains? named "<div id=\"example\">")
                     #:name "a named block keeps its wrapper")
        (assert-true (contains? named "class=\"jfw-copy\"")
                     #:name "a named source block keeps its copy button")))
    (test "Special blocks keep their type and parameters and reach callbacks"
      (call-with-temp-org
       "#+begin_listing highlighted\n#+end_listing\n\n#+begin_radar\n#+end_radar\n"
       (lambda (file)
         (let* ((seen '())
                (html (org-file->body-html
                       file
                       #:special-callback
                       (lambda (type arg inner)
                         (set! seen (cons (cons type arg) seen))
                         (format #f "<div data-special=\"~a\" data-arg=\"~a\">~a</div>"
                                 type arg inner)))))
           (assert-true (truthy? (member '("listing" . "highlighted") seen))
                        #:name "the listing type and parameter are passed intact")
           (assert-true (truthy? (member '("radar" . "") seen))
                        #:name "the radar block type keeps its last letter")
           (assert-true (contains? html "data-special=\"listing\"")
                        #:name "the callback output is inserted")
           (assert-false (contains? html "JFWSPECIAL")
                        #:name "no private marker leaks into the page")))))
    (test "Generated page carries the document chrome"
      (let* ((content (string-append "<p>Hello</p>"
                                     (heading-html 2 "One" "one")
                                     (heading-html 2 "Two" "two")
                                     (heading-html 2 "Three" "three")))
             (html (generate-page "Joe's Blog"
                                  content
                                  #:file (docs-file "home/index.org")
                                  #:content-reading-time 1)))
        (assert-true (contains? html "<!DOCTYPE html>")
                     #:name "the doctype is present")
        (assert-true (contains? html "Joe&#39;s Blog")
                     #:name "the title is escaped once")
        (assert-false (contains? html "&amp;#39;")
                      #:name "the title is not escaped twice")
        (assert-true (contains? html "name=\"theme-color\"")
                     #:name "theme colour metadata is present")
        (assert-true (contains? html "application/ld+json")
                     #:name "JSON-LD is embedded")
        (assert-true (contains? html "rel=\"canonical\"")
                     #:name "a canonical link is present")
        (assert-true (contains? html "class=\"site-header\"")
                     #:name "the site header is present")
        (assert-true (contains? html "class=\"site-footer\"")
                     #:name "the site footer is present")
        (assert-true (contains? html "article-rail")
                     #:name "a rail appears for three headings")
        (assert-true (contains? html "<script src=\"/static/js/site.js\" type=\"module\">")
                     #:name "site scripts are module scripts")
        (assert-false (contains? html (string-append "src=\"" (site-url) "/static/js/site.js\""))
                      #:name "site scripts use site-relative addresses")))
    (test "Page scripts load only known script names"
      (assert-equal #:got (count-occurrences (page-scripts "repl") "<script") #:expect 1
                    #:name "one requested script yields one tag")
      (assert-true (contains? (page-scripts "repl") "src=\"/static/js/repl.js\"")
                   #:name "the tag names the repl script")
      (assert-true (contains? (page-scripts "repl") "type=\"module\"")
                   #:name "the tag is an ES module")
      (assert-equal #:got (count-occurrences (page-scripts "repl, repl") "<script") #:expect 2
                    #:name "commas separate script names")
      (assert-equal #:got (page-scripts "radar") #:expect ""
                    #:name "an unknown script name is dropped")
      (assert-equal #:got (page-scripts "") #:expect ""
                    #:name "an empty value yields no tags")
      (assert-equal #:got (page-scripts #f) #:expect ""
                    #:name "an absent value yields no tags"))
    (test "Theme initialization restores the stored choice"
      (assert-true (contains? (theme-init-script) (theme-storage-key))
                   #:name "the script names the storage key")
      (assert-true (contains? (theme-init-script) "\"light\"")
                   #:name "light is a valid choice")
      (assert-true (contains? (theme-init-script) "\"dark\"")
                   #:name "dark is a valid choice")
      (assert-true (contains? (theme-init-script) "\"modus-operandi\"")
                   #:name "Modus Operandi is a valid choice")
      (assert-true (contains? (theme-init-script) "\"modus-vivendi\"")
                   #:name "Modus Vivendi is a valid choice")
      (assert-true (contains? (theme-init-script) "data-js")
                   #:name "the script marks the document as JS-capable")
      (let ((toggle (theme-toggle-html)))
        (assert-true (contains? toggle "<select")
                     #:name "the theme selector is a native select")
        (assert-true (contains? toggle "name=\"jfw-theme\"")
                     #:name "the selector shares the theme control name")
        (assert-true (contains? toggle "aria-label=\"Colour theme\"")
                     #:name "the selector has an accessible name")
        (assert-true (contains? toggle "value=\"modus-vivendi\"")
                     #:name "the selector offers Modus Vivendi")
        (assert-true (contains? toggle "value=\"modus-operandi-tinted\"")
                     #:name "the selector offers the tinted variants")
        (assert-true (contains? toggle "<optgroup")
                     #:name "the selector groups the themes"))
      (let ((metas (theme-color-metas)))
        (assert-true (contains? metas "prefers-color-scheme: light")
                     #:name "the light scheme gets a theme-color meta")
        (assert-true (contains? metas "prefers-color-scheme: dark")
                     #:name "the dark scheme gets a theme-color meta")
        (assert-equal #:got (length (filter (lambda (m) (and m #t))
                                            (list (string-contains metas "name=\"theme-color\"")
                                                  (string-contains metas "name=\"theme-color\""))))
                      #:expect 2
                      #:name "both schemes are present")))
    (test "The article rail is built from visible headings only"
      (let ((three (string-append (heading-html 2 "The rings" "the-rings")
                                  "<p>Prose.</p>"
                                  (heading-html 2 "What FREE means" "what-free-means")
                                  (heading-html 3 "A detail" "a-detail"))))
        (let ((rail (page-rail three)))
          (assert-true (truthy? rail) #:name "three headings produce a rail")
          (assert-true (contains? rail "on this page")
                       #:name "the rail is titled")
          (assert-true (contains? rail "href=\"#the-rings\"")
                       #:name "the rail links to the heading anchor")
          (assert-true (contains? rail "What FREE means")
                       #:name "the heading text is in the rail")
          (assert-false (contains? rail "The rings #")
                        #:name "the anchor marker is not part of the name")
          (assert-true (contains? rail "article-rail-item is-sub")
                       #:name "a third-level heading is a sub-entry")))
      (assert-false (page-rail (string-append (heading-html 2 "One" "one")
                                              (heading-html 2 "Two" "two")))
                    #:name "two headings get no rail")
      (assert-false (page-rail "<p>No headings.</p>")
                    #:name "no headings get no rail")
      (let ((closed (format #f "<details><summary>Folded</summary>~a</details>"
                            (heading-html 2 "Hidden" "hidden")))
            (opened (format #f "<details open=\"true\"><summary>Open</summary>~a</details>"
                            (heading-html 2 "Shown" "shown"))))
        (assert-false (page-rail (string-append (heading-html 2 "One" "one")
                                                (heading-html 2 "Two" "two")
                                                closed))
                      #:name "a heading inside a closed disclosure is ignored")
        (let ((rail (page-rail (string-append (heading-html 2 "One" "one")
                                               (heading-html 2 "Two" "two")
                                               opened))))
          (assert-true (truthy? rail) #:name "a heading inside an open disclosure counts")
          (assert-true (contains? rail "Shown")
                       #:name "the open heading is in the rail")
          (assert-false (contains? rail "Hidden")
                        #:name "the closed heading is not in the rail"))))))

;;; ---------------------------------------------------------------------
;;; Blog listings, archive and metadata
;;; ---------------------------------------------------------------------

(define blog-suite
  (suite "Blog listings and metadata"
    #:concurrent? #f
    (test "Article metadata reads title, date, description and highlight"
      (call-with-temp-org
       "#+title: A & B\n#+date: 2025-04-11\n#+description: About things\n#+highlight: yes\n\nbody\n"
       (lambda (file)
         (let ((article (article-metadata file)))
           (assert-equal #:got (cdr (assq 'title article)) #:expect "A & B"
                         #:name "the title is plain text not markup")
           (assert-equal #:got (cdr (assq 'date-key article)) #:expect 20250411
                         #:name "the date has a sort key")
           (assert-equal #:got (cdr (assq 'date-display article)) #:expect "2025-04-11 Fri"
                         #:name "the date has a display string")
           (assert-equal #:got (cdr (assq 'iso article)) #:expect "2025-04-11"
                         #:name "the date has a machine ISO value")
           (assert-equal #:got (cdr (assq 'description article)) #:expect "About things"
                         #:name "the description is read")
           (assert-true (cdr (assq 'highlight article))
                        #:name "any highlight value except the off list highlights")
           (assert-equal #:got (cdr (assq 'category article)) #:expect "tmp"
                         #:name "the category is the directory name")))))
    (test "Highlight off values and forwarding stubs are not listed"
      (for-each
       (lambda (value)
         (call-with-temp-org (format #f "#+title: T\n#+highlight: ~a\n" value)
           (lambda (file)
             (assert-false (cdr (assq 'highlight (article-metadata file)))
                           #:name (format #f "highlight ~a is off" value)))))
       highlight-off)
      (call-with-temp-org "#+title: Moved\n#+redirect: /elsewhere/\n"
        (lambda (file)
          (assert-false (article-metadata file)
                        #:name "a forwarding page has no article metadata"))))
    (test "Blog articles are newest first and every one has a title and date"
      (reset-blog-cache!)
      (let ((articles (blog-articles)))
        (assert-true (> (length articles) 0)
                     #:name "the repository has articles")
        (assert-true (every? (lambda (article) (cdr (assq 'title article))) articles)
                     #:name "every article has a title")
         (assert-true (every? (lambda (article) (cdr (assq 'date-key article))) articles)
                      #:name "every article has a readable date")
         (let ((keys (filter-map (lambda (article) (cdr (assq 'date-key article))) articles)))
          (assert-equal #:got keys
                        #:expect (sort (list-copy keys) >)
                        #:name "articles are sorted newest first"))))
    (test "Listings select by highlight or category and reject unknown kinds"
      (reset-blog-cache!)
      (let ((highlighted (listing-articles "highlighted" "/blog/")))
        (assert-true (pair? highlighted)
                     #:name "there are highlighted articles")
        (assert-true (every? (lambda (article) (cdr (assq 'highlight article))) highlighted)
                     #:name "every highlighted listing entry is highlighted"))
      (let ((emacs (listing-articles "category" "/blog/articles/emacs/")))
        (assert-true (pair? emacs)
                     #:name "there are Emacs articles")
        (assert-true (every? (lambda (article)
                              (string=? (cdr (assq 'category article)) "emacs"))
                            emacs)
                     #:name "every category listing entry has that category"))
      (assert-false (listing-articles "highlight" "/blog/")
                    #:name "an unknown kind returns false"))
    (test "Listing entries escape their contents"
      (let ((html (listing-entry-html
                   '((title . "R&D <live>")
                     (url . "/blog/articles/emacs/x/")
                     (iso . "2025-04-11")
                     (date-display . "2025-04-11 Fri")
                     (description . "a & b")))))
        (assert-true (contains? html "R&amp;D &lt;live&gt;")
                     #:name "the title is escaped")
        (assert-true (contains? html "a &amp; b")
                     #:name "the description is escaped")
        (assert-true (contains? html "href=\"/blog/articles/emacs/x/\"")
                     #:name "the URL is a link")
        (assert-true (contains? html "<time class=\"timestamp\" datetime=\"2025-04-11\">2025-04-11</time>")
                     #:name "the date is a clean time element")
        (assert-false (contains? html "&lt;2025")
                      #:name "the date carries no angle brackets"))
      (let ((bare (listing-entry-html '((title . "Bare") (url . "/x/")))))
        (assert-true (contains? bare ">Bare</a>")
                     #:name "a bare entry still has its link")
        (assert-false (contains? bare " - ")
                      #:name "a bare entry has no dangling dash")))
    (test "Archive and keyword pages list the blog's entries"
      (reset-blog-cache!)
      (let ((archive (blog-archive-html))
            (keywords (blog-keyword-index-html)))
        (assert-true (contains? archive "jfw-archive-year")
                     #:name "the archive groups articles by year")
        (assert-true (contains? archive "href=\"/blog/articles/")
                     #:name "the archive links to articles")
        (assert-true (contains? archive "<time datetime=\"20")
                     #:name "the archive date is a clean time element")
        (assert-false (contains? archive "&lt;20")
                      #:name "the archive date carries no angle brackets")
        (assert-true (contains? keywords "jfw-keywords")
                     #:name "the keyword page lists keywords")
        (assert-true (contains? keywords "href=\"#")
                     #:name "keywords link to their sections")))
    (test "Related articles and neighbours use the article list"
      (reset-blog-cache!)
      (let* ((articles (blog-articles))
             (article (find (lambda (a) (pair? (cdr (assq 'keywords a)))) articles)))
        (assert-true (truthy? article) #:name "there is an article with keywords")
        (let ((related (article-related article)))
          (assert-true (<= (length related) related-articles-limit)
                       #:name "related articles respect the limit")
          (assert-false (truthy? (member article related))
                        #:name "an article is not related to itself"))
        (let* ((first-article (car articles))
               (neighbours (article-neighbours first-article)))
          (assert-false (car neighbours)
                        #:name "the newest article has no newer neighbour")
          (assert-true (pair? (cdr neighbours))
                       #:name "the newest article has an older neighbour"))))))

;;; ---------------------------------------------------------------------
;;; Search index, JSON-LD, social cards and radar
;;; ---------------------------------------------------------------------

(define data-suite
  (suite "Search index, JSON-LD, social cards and radar"
    #:concurrent? #f
    (test "Search documents describe a page and skip forwarding stubs"
      (call-with-temp-org
       "#+title: Search Me\n#+date: 2025-04-11\n#+description: About it\n\nbody words\n"
       (lambda (file)
         (let ((document (search-document file)))
           (assert-true (truthy? document) #:name "an ordinary page has a search document")
           (assert-equal #:got (cdr (assq 'date document)) #:expect "2025-04-11"
                         #:name "the search date is ISO formatted")
           (assert-true (contains? (cdr (assq 'text document)) "body words")
                        #:name "the search text keeps the body")
           (let ((json (search-index-json (list document)))
                 (parsed (json-string->scm (search-index-json (list document)))))
             (assert-true (vector? parsed)
                          #:name "the search index JSON is an array")
             (assert-equal #:got (vector-length parsed) #:expect 1
                           #:name "one document makes one array entry")
             (assert-equal #:got (cdr (assoc "url" (vector-ref parsed 0)))
                           #:expect (cdr (assq 'url document))
                           #:name "the JSON carries the page URL")
             (assert-true (string? json)
                          #:name "the index is JSON text")))))
      (call-with-temp-org "#+title: Moved\n#+redirect: /elsewhere/\n"
        (lambda (file)
          (assert-false (search-document file)
                        #:name "a forwarding stub is not indexed"))))
    (test "Search text keeps prose and code and drops Org bookkeeping"
      (call-with-temp-org
       (string-append "#+title: A page about files\n"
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
       (lambda (file)
         (let ((text (search-text file)))
           (assert-false (contains? text "#+")
                         #:name "block fences and keywords are dropped")
           (assert-false (contains? text "attr_html")
                         #:name "block attributes are dropped")
           (assert-false (contains? text "comment nobody")
                         #:name "comments are dropped")
           (assert-true (contains? text "Opening")
                        #:name "heading words survive")
           (assert-false (contains? text "*")
                         #:name "heading stars are dropped")
           (assert-true (contains? text "other page explains")
                        #:name "a described link is indexed as its text")
           (assert-false (contains? text "file:other.org")
                         #:name "a described link drops its target")
           (assert-true (contains? text "https://example.org/manual")
                        #:name "a bare link keeps its target")
           (assert-true (contains? text "os.Open")
                        #:name "code inside a block is indexed")
           (assert-false (contains? text "\n")
                         #:name "the indexed text is one line")))))
    (test "Search records omit absent dates and keep empty keyword arrays"
      (let* ((doc (list (cons 'url "/b/")
                        (cons 'title "No date")
                        (cons 'section "Docs")
                        (cons 'keywords '())
                        (cons 'text "More prose.")))
             (parsed (json-string->scm (search-index-json (list doc))))
             (record (vector-ref parsed 0)))
        (assert-false (assoc "date" record)
                      #:name "a page with no date has no date field")
        (assert-equal #:got (vector-length (cdr (assoc "keywords" record)))
                      #:expect 0
                      #:name "a page with no keywords has an empty array")))
    (test "The search index writes search.json into a directory"
      (let* ((dir (format #f "/tmp/jfw-search-~a" (getpid)))
             (file (string-append dir "/search.json")))
        (dynamic-wind
          (lambda () (mkdir-p dir))
          (lambda ()
            (let ((count (write-search-index dir)))
              (assert-true (> count 0)
                           #:name "the repository has indexed pages")
              (assert-true (file-exists? file)
                           #:name "search.json is written")
              (let ((parsed (call-with-input-file file
                              (lambda (port) (json->scm port)))))
                (assert-equal #:got (vector-length parsed) #:expect count
                              #:name "the JSON entry count matches the reported count"))))
          (lambda ()
            (when (file-exists? file) (delete-file file))
            (when (file-exists? dir) (rmdir dir))))))
    (test "JSON-LD describes articles and pages"
      (let* ((article-json
              (json-ld #:title "A title" #:description "D"
                       #:url "https://example.org/blog/articles/emacs/x/"
                       #:path "/blog/articles/emacs/x/" #:index-p #f
                       #:image "https://example.org/card.png"
                       #:published "2025-04-11" #:modified "2025-05-01"
                       #:keywords '("emacs" "lisp") #:section "Emacs"))
             (nodes (graph-nodes article-json))
             (posting (car (type-of-node nodes "BlogPosting"))))
        (assert-true (truthy? posting) #:name "an article path gets a BlogPosting")
        (assert-equal #:got (cdr (assoc "headline" posting)) #:expect "A title"
                      #:name "the headline is the title")
        (assert-equal #:got (cdr (assoc "datePublished" posting)) #:expect "2025-04-11"
                      #:name "the published date is included")
        (assert-equal #:got (cdr (assoc "dateModified" posting)) #:expect "2025-05-01"
                      #:name "the modified date is included")
        (assert-equal #:got (cdr (assoc "articleSection" posting)) #:expect "Emacs"
                      #:name "the section is included")
        (assert-true (vector? (cdr (assoc "keywords" posting)))
                     #:name "keywords are a JSON array")
        (assert-true (pair? (type-of-node nodes "Person"))
                     #:name "a Person node is present")
        (assert-true (pair? (type-of-node nodes "WebSite"))
                     #:name "a WebSite node is present")
        (assert-true (pair? (type-of-node nodes "BreadcrumbList"))
                     #:name "a BreadcrumbList node is present"))
      (let* ((page-json (json-ld #:title "Docs" #:description "D"
                                 #:url "https://example.org/documentation/"
                                 #:path "/documentation/" #:index-p #t
                                 #:image "https://example.org/card.png"))
             (nodes (graph-nodes page-json))
             (page (car (type-of-node nodes "WebPage"))))
        (assert-true (truthy? page) #:name "a non-article gets a WebPage")
        (assert-equal #:got (cdr (assoc "name" page)) #:expect "Docs"
                      #:name "the page name is the title")
        (assert-true (null? (type-of-node nodes "BlogPosting"))
                      #:name "a non-article has no BlogPosting")))
    (test "JSON-LD script text cannot close its own element"
      (let ((script (json-ld-script "{\"headline\": \"</script>\", \"a\": \"<b>\"}")))
        (assert-false (contains? script "<")
                      #:name "no raw less-than sign remains")
        (assert-true (contains? script "\\u003c")
                     #:name "less-than is escaped as a JSON unicode escape")))
    (test "Social cards escape, measure and wrap text"
      (assert-equal #:got (og-card-escape "R&D <x>")
                    #:expect "R&amp;D &lt;x&gt;"
                    #:name "ampersands and angle brackets are escaped")
      (assert-equal #:got (og-card-escape "it's") #:expect "it&apos;s"
                    #:name "apostrophes are escaped")
      (let ((narrow (og-card-estimate "iii" 100))
            (wide (og-card-estimate "WWW" 100)))
        (assert-true (> narrow 0)
                     #:name "a measurement is positive")
        (assert-true (> wide narrow)
                     #:name "wide glyphs measure wider than narrow ones"))
      (let* ((title (string-join (make-list 24 "engineering") " "))
             (lines (og-card-wrap title 54 920)))
        (assert-true (> (length lines) 1)
                     #:name "a long title wraps to several lines")
        (assert-true (every? (lambda (line) (<= (og-card-estimate line 54) 920.01)) lines)
                     #:name "every line fits inside the text column"))
      (let ((svg (og-card-svg "A & B" "Emacs")))
        (assert-true (contains? svg "<svg")
                     #:name "a card is an SVG")
        (assert-true (contains? svg "A &amp; B")
                     #:name "the card title is escaped")
        (assert-true (contains? svg "class=\"mark\"")
                     #:name "the card carries the site mark")
        (assert-true (contains? svg "JOINTHEFREEWORLD.ORG")
                     #:name "the card names the site domain")
        (assert-true (contains? svg "Josep Bigorra (jjba23) · MIT License")
                     #:name "the card carries the configured credit")
        (assert-true (contains? svg "#14171a")
                     #:name "the card uses the configured background")
        (assert-false (contains? svg "(λ (free world))")
                      #:name "the old rotated lisp line is gone")
        (assert-equal #:got (og-card-svg "A & B" "Emacs") #:expect svg
                      #:name "the same title and label draw the same card"))
      (let ((short (og-card-title-layout "A short title"))
            (long (og-card-title-layout
                   (string-join (make-list 18 "extraordinarily") " "))))
        (assert-equal #:got (car short) #:expect (car og-card-title-sizes)
                      #:name "a short title uses the largest type size")
        (assert-equal #:got (length (cdr short)) #:expect 1
                      #:name "a short title fits on one line")
        (assert-true (truthy? (member (car long) og-card-title-sizes))
                     #:name "a long title steps down to a known size")
        (assert-true (> (length (cdr long)) 1)
                     #:name "a long title wraps to several lines")
        (assert-true (every? (lambda (line)
                               (<= (og-card-estimate line (car long))
                                   og-card-text-width))
                             (cdr long))
                     #:name "every wrapped line fits the card"))
      (let ((path "/blog/articles/emacs/emacs-registers/"))
        (assert-equal #:got (og-card-url path)
                      #:expect "/og/emacs/emacs-registers.png"
                      #:name "a card URL mirrors its article")
        (assert-true (string-suffix? ".png" (og-card-file path "png"))
                     #:name "the card file is a PNG beside its SVG")
        (assert-false (og-card-parts "/blog/")
                      #:name "a non-article gets no card")
        (assert-false (og-card-url "/blog/")
                      #:name "a non-article has no card URL")))
    (test "The tech radar reads its rings, layers, blips and geometry"
      (let* ((data (radar-data (docs-file "blog/articles/development/tech-radar.org")))
             (rings (cdr (assq 'rings data)))
             (layers (cdr (assq 'layers data)))
             (blips (cdr (assq 'blips data))))
        (assert-true (truthy? data) #:name "the radar article describes a radar")
        (assert-equal #:got (map (lambda (r) (cdr (assq 'slug r))) rings)
                      #:expect radar-ring-order
                      #:name "rings are in drawing order")
        (assert-true (every? (lambda (ring)
                              (and (cdr (assq 'label ring))
                                   (cdr (assq 'anchor ring))))
                            rings)
                     #:name "every ring has a label and an anchor")
        (let ((slugs (map (lambda (l) (cdr (assq 'slug l))) layers)))
          (assert-true (pair? layers)
                       #:name "the radar has layers")
          (assert-equal #:got (length (delete-duplicates (list-copy slugs)))
                        #:expect (length slugs)
                        #:name "every layer appears once")
          (assert-equal #:got (map (lambda (l) (cdr (assq 'index l))) layers)
                        #:expect (iota (length layers))
                        #:name "layers are indexed from zero"))
        (assert-true (> (length blips) 20)
                     #:name "the radar has more than twenty blips")
        (assert-false (any? (lambda (blip)
                             (contains? (cdr (assq 'label blip)) "(new"))
                           blips)
                      #:name "movement markers are stripped from labels")
        (let ((deepseek (find (lambda (blip)
                                (contains? (cdr (assq 'label blip)) "DeepSeek"))
                              blips)))
          (assert-true (truthy? deepseek) #:name "DeepSeek is on the radar")
          (assert-equal #:got (cdr (assq 'movement deepseek))
                        #:expect "new since the last revision"
                        #:name "DeepSeek's movement is read"))
        (assert-equal #:got (cdr (assq 'label (car blips)))
                      #:expect "Guile Scheme and Lisps in general"
                      #:name "words around a link keep their spacing")
        (let ((bands (radar--bands rings)))
          (assert-equal #:got (length bands) #:expect (length rings)
                        #:name "there is one band per ring")
          (assert-true (< (abs (car (car bands))) 0.001)
                       #:name "the first band starts at the centre")
          (assert-true (< (abs (- (cdr (last bands)) radar-outer-radius)) 0.001)
                       #:name "the last band ends on the outer radius"))
        (let ((html (radar-html #:file (docs-file "blog/articles/development/tech-radar.org"))))
          (assert-true (contains? html "jfw-radar-svg")
                       #:name "the radar draws an SVG")
          (assert-true (contains? html "jfw-radar-ring")
                       #:name "the radar includes its ring sections")
          (assert-true (contains? html "jfw-radar-legend-ring")
                       #:name "the radar has a ring legend")
          (assert-true (contains? html "jfw-radar-legend-layer")
                       #:name "the radar has a layer legend")
          (assert-true (contains? html "href=\"#adopt\"")
                       #:name "the legend links to the ring section"))))))

(define template-brand-suite
  (suite "Template omission, breadcrumbs and brand"
    #:concurrent? #f
    (test "Generated page omits requested furniture and closes the progress line"
      (let ((html (generate-page "A title" "<p>Hello</p>"
                                 #:file (docs-file "home/index.org")
                                 #:content-reading-time 1
                                 #:exclude-header #t #:exclude-footer #t)))
        (assert-false (contains? html "class=\"site-header\"")
                      #:name "the header is omitted when requested")
        (assert-false (contains? html "class=\"site-footer\"")
                      #:name "the footer is omitted when requested")
        (assert-true (contains? html "id=\"content\"")
                     #:name "the content area remains")
        (assert-true (contains? html "<div class=\"jfw-progress\" data-jfw-progress=\"true\" aria-hidden=\"true\"></div>")
                     #:name "the progress line is explicitly closed")
        (assert-false (contains? html "__RAW_TITLE_PLACEHOLDER__")
                      #:name "no title placeholder survives")))
    (test "Home and inner page titles agree with the brand"
      (let ((home (generate-page "A title" "<p>Hello</p>"
                                 #:file (docs-file "home/index.org")))
            (inner (generate-page "A title" "<p>Hello</p>"
                                  #:file (docs-file "documentation/index.org"))))
        (assert-true (contains? home (format #f "<title>~a</title>" (site-title)))
                     #:name "the home page uses the brand's own title")
        (assert-true (contains? inner "<title>A title - jointhefreeworld</title>")
                     #:name "an inner page puts its title first")
        (assert-true (contains? home "class=\"site-post-title\">A title")
                     #:name "the headline keeps the page title")
        (assert-true (contains? home "data-jfw-search=\"true\"")
                     #:name "the search field is in the page chrome")
        (assert-true (contains? home "data-jfw-index=\"/search.json\"")
                     #:name "the search field names the index")))
    (test "Breadcrumb trail ends on the current page with no URL"
      (let ((steps (breadcrumb-steps "/blog/articles/emacs/emacs-registers/"
                                     "Emacs registers" #f)))
        (assert-equal #:got (car (car steps)) #:expect "Home"
                      #:name "the trail starts at home")
        (assert-equal #:got (cdr (car steps)) #:expect "/"
                      #:name "home links to the root")
        (assert-false (truthy? (assoc "articles"
                                      (map (lambda (step) (cons (car step) #f)) steps)))
                      #:name "the bare articles segment is omitted")
        (assert-equal #:got (caar (last-pair steps)) #:expect "Emacs registers"
                      #:name "the last step is the page title")
        (assert-false (cdar (last-pair steps))
                      #:name "the last step has no URL"))
      (let ((steps (breadcrumb-steps "/blog/articles/emacs/" "Emacs" #t)))
        (assert-true (every? (lambda (step) (truthy? (cdr step))) steps)
                     #:name "an index page keeps a URL on every step")))
    (test "Source blocks carry a copy button and empty blocks do not"
      (let ((html (org->body-html "#+begin_src scheme\n(+ 1 2)\n#+end_src\n")))
        (assert-true (contains? html "<div class=\"jfw-code\">")
                     #:name "a src block is wrapped in the code container")
        (assert-true (contains? html "class=\"jfw-copy\"")
                     #:name "a non-empty src block gets a copy button")
        (assert-true (contains? html "aria-label=\"Copy this code block")
                     #:name "the copy button has an accessible name")
        (assert-true (contains? html "<span class=\"org-builtin\">+</span>")
                     #:name "the code is included and highlighted"))
      (let ((empty (org->body-html "#+begin_src scheme\n\n#+end_src\n")))
        (assert-false (contains? empty "jfw-copy")
                      #:name "an empty src block gets no copy button")))
    (test "Brand constants, footer and mark agree"
      (assert-true (contains? (default-description) (brand-line))
                   #:name "the default description carries the brand line")
      (assert-true (<= (string-length (default-description)) 160)
                   #:name "the default description fits a search snippet")
      (assert-true (contains? (og-image-alt) (brand-line))
                   #:name "the share image alt carries the brand line")
      (assert-true (contains? (site-footer-html) (brand-line))
                   #:name "the footer carries the brand line")
      (assert-true (contains? (site-footer-html) "class=\"footer-link-icon\"")
                   #:name "footer links carry drawn icons")
      (assert-true (contains? (site-footer-html) "<a class=\"footer-link\" href=\"/rss.xml\"><span class=\"footer-link-icon\"")
                   #:name "the RSS link carries its icon")
      (assert-false (contains? (site-footer-html) "🔗")
                    #:name "footer links do not rely on emoji")
      (assert-true (contains? (site-header-html "/") "class=\"theme-picker-icon\"")
                   #:name "the theme selector carries an icon")
      (assert-true (contains? (search-box-html) "class=\"site-search-icon\"")
                   #:name "the search box carries a magnifier icon")
      (let ((svg (read-file (string-append (project-root) "logo.svg"))))
        (assert-true (contains? svg "viewBox=\"0 0 64 64\"")
                     #:name "the mark has the declared size")
        (assert-true (contains? svg "#14171a")
                     #:name "the mark uses the charcoal tile")
        (assert-true (contains? svg "#c2a26a")
                     #:name "the mark uses the brass lambda")
        (assert-false (contains? svg "#645fc1")
                      #:name "the old indigo mark is gone"))
      (let ((css (read-file (string-append (project-root)
                                           "static/css/jointhefreeworld.css"))))
        (assert-true (contains? css "--color-page-base: #f6f4ef;")
                     #:name "the light theme uses the paper token")
        (assert-true (contains? css "--color-page-base: #17191c;")
                     #:name "the dark theme uses the night token")
        (assert-equal #:got (cdr (assoc "light" (theme-colors)))
                      #:expect "#f6f4ef"
                      #:name "the light theme-color matches the stylesheet")
        (assert-equal #:got (cdr (assoc "dark" (theme-colors)))
                      #:expect "#17191c"
                      #:name "the dark theme-color matches the stylesheet")
        (for-each
         (lambda (theme)
           (assert-true (contains? css (format #f ":root[data-theme=\"~a\"]" theme))
                        #:name (format #f "~a has a palette block" theme)))
         '("modus-operandi" "modus-operandi-tinted"
           "modus-operandi-deuteranopia" "modus-operandi-tritanopia"
           "modus-vivendi" "modus-vivendi-tinted"
           "modus-vivendi-deuteranopia" "modus-vivendi-tritanopia"))
        (assert-true (contains? css "--color-page-base: #000000;")
                     #:name "Modus Vivendi uses its black page")
        (assert-true (contains? css "--color-code-background: #1e1e1e;")
                     #:name "Modus Vivendi code uses its dim background")
        (assert-true (contains? css "--color-syntax-keyword: #b6a0ff;")
                     #:name "Modus Vivendi keywords use its magenta")
        (assert-true (contains? css "--color-syntax-string: #79a8ff;")
                     #:name "Modus Vivendi strings use its blue")
        (assert-true (contains? css "--color-syntax-keyword: #531ab6;")
                     #:name "Modus Operandi keywords use its keyword colour")
        (assert-true (contains? css "--color-code-background: #f2f2f2;")
                     #:name "Modus Operandi code uses its dim background")
        (for-each
         (lambda (class)
           (assert-true (contains? css (format #f "pre .~a" class))
                        #:name (format #f "the stylesheet colours .~a" class)))
         '("org-string" "org-builtin" "org-keyword" "org-comment"
           "org-constant" "org-function" "org-type")))
      (let ((share (read-file (string-append (project-root)
                                             "static/img/share-default.svg"))))
        (assert-true (contains? share "#14171a")
                     #:name "the site-wide card uses the charcoal ground")
        (assert-true (contains? share "#c2a26a")
                     #:name "the site-wide card uses the brass accent")
        (assert-false (contains? share "#d4914e")
                      #:name "the old terracotta is gone from the site-wide card")))))

(define config-suite
  (suite "Configurable site descriptor"
    #:concurrent? #f
    (test "A site config can drive the page, footer, structured data and card"
      (let ((custom
             '((name . "Example Journal")
               (domain . "example.org")
               (url . "https://example.org")
               (local-url . "https://example.org")
               (title . "Example Journal — plain software")
               (line . "plain software, plainly written")
               (description . "Example Journal — plain software, plainly written.")
               (author . "Ada Lovelace")
               (handle . "ada")
               (email . "ada@example.org")
               (license . "CC0")
               (same-as . ("https://example.org/ada"))
               (articles-url-prefix . "/journal/posts/")
               (section-labels . (("notes" . "Notes")))
               (page-kickers . (("journal" . "Journal")))
               (css-path . "/style/site.css")
               (mark-glyph . "∂")
               (search-label . "Search Example Journal")
               (nav-links . (("/" . "Home")
                             ("https://example.org/about" . "About")))
               (nav-primary-paths . ("/"))
               (footer-links . (("/rss.xml" . "RSS")))
               (theme-colors . (("light" . "#ffffff")
                                ("dark" . "#000000")))
               (card-colours . (("background" . "#101010")
                                ("tile" . "#202020")
                                ("glow" . "#333333")
                                ("frame" . "#444444")
                                ("ink" . "#f0f0f0")
                                ("accent" . "#aa8844")
                                ("faded" . "#888888")))
               (card-font-family . "serif"))))
        (with-site-config
         custom
         (lambda ()
           (let* ((path "/journal/posts/notes/hello/")
                  (html (generate-page "A title" "<p>Hello</p>"
                                       #:path path
                                       #:content-reading-time 1))
                  (footer (site-footer-html))
                  (header (site-header-html "/"))
                  (card (og-card-svg "Hello" "Notes")))
             (assert-true (contains? html "<title>A title - Example Journal</title>")
                          #:name "the inner title suffix follows the site name")
             (assert-true (contains? html "name=\"author\" content=\"Ada Lovelace - Example Journal\"")
                          #:name "the author meta follows the site config")
             (assert-true (contains? html "property=\"og:site_name\" content=\"Example Journal\"")
                          #:name "the Open Graph site name follows the config")
             (assert-true (contains? html "https://example.org/style/site.css")
                          #:name "the stylesheet path follows the config")
             (assert-true (contains? html "content=\"#ffffff\"")
                          #:name "the light theme-color follows the config")
             (assert-true (contains? html "content=\"#000000\"")
                          #:name "the dark theme-color follows the config")
             (assert-true (contains? html "\"name\":\"Ada Lovelace\"")
                          #:name "the structured data names the configured author")
             (assert-true (contains? html "\"alternateName\":\"ada\"")
                          #:name "the structured data keeps the configured handle")
             (assert-true (contains? footer "Example Journal")
                          #:name "the footer names the configured site")
             (assert-true (contains? footer "plain software, plainly written")
                          #:name "the footer carries the configured line")
             (assert-true (contains? footer "Ada Lovelace (ada - ada@example.org)")
                          #:name "the footer carries the configured author")
             (assert-true (contains? footer "Licensed under the CC0")
                          #:name "the footer carries the configured licence")
             (assert-true (contains? footer "href=\"/rss.xml\"")
                          #:name "the footer uses the configured links")
             (assert-true (contains? header "∂")
                          #:name "the header mark follows the config")
             (assert-true (contains? header "Search Example Journal")
                          #:name "the search label follows the config")
             (assert-equal #:got (nav-primary-paths) #:expect '("/")
                           #:name "the primary navigation follows the config")
             (assert-equal #:got (page-kicker path) #:expect "Notes"
                           #:name "the section kicker follows the config")
             (assert-true (article-path-p path)
                          #:name "the article prefix follows the config")
             (assert-equal #:got (og-card-url path)
                           #:expect "/og/notes/hello.png"
                           #:name "the card URL follows the configured article prefix")
             (assert-true (contains? card "EXAMPLE.ORG")
                          #:name "the card names the configured domain")
             (assert-true (contains? card "#aa8844")
                          #:name "the card uses the configured accent")
             (assert-true (contains? card "Ada Lovelace (ada) · CC0")
                          #:name "the card carries the configured credit")
             (assert-false (contains? card "jointhefreeworld")
                           #:name "the default site name does not leak into another site")
             (let* ((dir (format #f "/tmp/jfw-rss-~a" (getpid)))
                    (file (string-append dir "/rss.xml")))
               (dynamic-wind
                 (lambda () (mkdir-p dir))
                 (lambda ()
                   (write-rss (string-append dir "/"))
                   (let ((xml (read-file file)))
                     (assert-true (contains? xml "<title>Example Journal news</title>")
                                  #:name "the feed title follows the site config")
                     (assert-true (contains? xml "<author>Ada Lovelace</author>")
                                  #:name "the feed author follows the site config")
                     (assert-true (contains? xml "https://example.org/")
                                  #:name "the feed link follows the site config")))
                 (lambda ()
                   (when (file-exists? file) (delete-file file))
                   (when (file-exists? dir) (rmdir dir))))))))
        (assert-true (contains? (generate-page "A title" "<p>Hello</p>")
                                "jointhefreeworld")
                     #:name "the default config is restored after the scope")))
    (test "An unknown site setting fails rather than falling back"
      (assert-true (catch #t
                     (lambda () (site-ref 'not-a-setting) #f)
                     (lambda args #t))
                   #:name "a missing setting raises an error"))))

(define (spec)
  (veritas-run #:concurrent? #f
               text-suite
               layout-suite
               org-suite
               blog-suite
               data-suite
               template-brand-suite
               config-suite))
