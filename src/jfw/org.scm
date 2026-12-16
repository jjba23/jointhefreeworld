;;; jfw/org.scm --- Org to HTML for the site, using orgwebalchemy's parser

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw org)
  #:declarative? #t
  #:use-module (ice-9 match)
  #:use-module (ice-9 regex)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-concatenate string-index string-prefix? string-suffix? string-trim))
  #:use-module (orgwebalchemy peg)
  #:use-module (jfw core)
  #:export (org->body-html org-file->body-html
            render-org-fragment preprocess-org))

;;; Preprocessing
;; orgwebalchemy is a strict subset of Org: it does not know property
;; drawers, #+ keywords or special blocks, and its paragraph rule is one
;; line.  The preprocessor turns those into shapes it does understand while
;; keeping the raw content of code, example and export blocks untouched.

(define supported-blocks
  '("src" "example" "export" "quote" "center" "verse" "comment"))

(define (line-trim line)
  (trim-string line))

(define (parse-begin-line line)
  "Return (TYPE . REST) when LINE opens a block, else #f."
  (let* ((s (string-downcase (line-trim line))))
    (and (string-prefix? "#+begin_" s)
         (let* ((rest (substring s 8 (string-length s)))
                (parts (string-tokenize rest (char-set-complement char-set:whitespace))))
           (and (pair? parts)
                (cons (car parts) (trim-string (string-join (cdr parts) " "))))))))

(define (parse-end-line line)
  "Return the TYPE when LINE closes a block, else #f."
  (let* ((s (string-downcase (line-trim line))))
    (and (string-prefix? "#+end_" s)
         (let* ((rest (trim-string (substring s 6 (string-length s))))
                (parts (string-tokenize rest (char-set-complement char-set:whitespace))))
           (and (= (length parts) 1) (car parts))))))

(define (parse-property-line line)
  "Return (KEY . VALUE) for a drawer property line, else #f."
  (let ((m (string-match "^[[:space:]]*:([A-Za-z0-9_-]+):[[:space:]]*(.*)$" line)))
    (and m
         (cons (string-upcase (match:substring m 1))
               (trim-string (match:substring m 2))))))

(define (keyword-line? line)
  (let ((m (string-match "^#\\+([A-Za-z0-9_-]+):" line)))
    (and m (string-downcase (match:substring m 1)))))

(define (heading-line? line)
  (string-match "^\\*+[[:space:]]" line))

(define (join-paragraph-lines lines)
  "Join consecutive plain text lines into single Org paragraphs."
  (define (plain-line? line)
    (let ((trimmed (trim-string line)))
      (and (not (string-empty? trimmed))
           (not (string-prefix? "#+" trimmed))
           (not (heading-line? line))
           (not (string-match "^[[:space:]]*([-+]|[0-9]+[.)])[[:space:]]" line))
           (not (string-match "^[[:space:]]*\\|" line))
           (not (string-match "^[[:space:]]*:" line))
           (not (string-match "^[[:space:]]*-{5,}[[:space:]]*$" line))
           (not (string-prefix? "# " line)))))
  (define (flush-para p out)
    (if (null? p)
        out
        (cons (string-join (reverse (map (lambda (l)
                                           (trim-string l))
                                         p))
                           " ")
              out)))
  (let loop ((ls lines) (in-block #f) (para '()) (out '()))
    (if (null? ls)
        (reverse (flush-para para out))
        (let* ((line (car ls))
               (block-open (parse-begin-line line))
               (end (parse-end-line line)))
          (cond
           (in-block
            (loop (cdr ls)
                  (if (and end (string=? end in-block)) #f in-block)
                  para
                  (cons line out)))
           (block-open
             (loop (cdr ls) (car block-open) '()
                  (cons line (flush-para para out))))
           ((and (plain-line? line) (not end))
            (loop (cdr ls) in-block (cons line para) out))
           (else
            (loop (cdr ls) in-block '()
                  (cons line (flush-para para out)))))))))

(define* (preprocess-org source)
  "Preprocess Org SOURCE for orgwebalchemy.
Return (VALUES SANITIZED PROPERTIES SPECIALS), where PROPERTIES maps a
heading index to its drawer alist and SPECIALS maps a marker to
(TYPE ARG INNER)."
  (let* ((lines (map (lambda (l)
                       (if (and (> (string-length l) 0)
                                (char=? (string-ref l (1- (string-length l))) #\return))
                           (substring l 0 (1- (string-length l)))
                           l))
                     (string-split source #\newline)))
         (out '())
         (props '())
         (specials '())
         (special-counter 0)
         (heading-index -1))
    (define (emit line)
      (set! out (cons line out)))
    (define (record-special marker type arg inner)
      (set! specials
            (cons (cons marker (list type arg (string-join (reverse inner) "\n")))
                  specials)))
    (let loop ((ls lines))
      (if (null? ls)
          #t
          (let* ((line (car ls))
                 (trimmed (line-trim line))
                 (block-open (parse-begin-line line))
                 (kw (keyword-line? line)))
            (cond
             ((string-prefix? ":PROPERTIES:" trimmed)
              ;; Collect the drawer and attach it to the current heading.
              (let collect ((rest (cdr ls)) (alist '()))
                (if (null? rest)
                    (begin
                      (set! props (cons (cons heading-index (reverse alist)) props))
                      (loop '()))
                    (if (string=? (line-trim (car rest)) ":END:")
                        (begin
                          (set! props (cons (cons heading-index (reverse alist)) props))
                          (loop (cdr rest)))
                        (let ((prop (parse-property-line (car rest))))
                          (collect (cdr rest)
                                   (if prop (cons prop alist) alist)))))))
             ((heading-line? line)
              (set! heading-index (+ heading-index 1))
              (emit line)
              (loop (cdr ls)))
             ((and block-open (member (car block-open) supported-blocks))
              ;; Raw supported block: copy lines through its matching end.
              (let ((type (car block-open)))
                (emit line)
                (let skip ((rest (cdr ls)))
                  (if (null? rest)
                      (loop '())
                      (let ((r (car rest)))
                        (emit r)
                        (if (equal? (parse-end-line r) type)
                            (loop (cdr rest))
                            (skip (cdr rest))))))))
             (block-open
              ;; A special block: replace it with a raw-html marker.
              (let* ((type (car block-open))
                     (arg (cdr block-open))
                     (marker (format #f "JFWSPECIAL:~a" special-counter)))
                (set! special-counter (+ special-counter 1))
                (emit "#+begin_export html")
                (emit marker)
                (emit "#+end_export")
                (let collect ((rest (cdr ls)) (inner '()))
                  (if (null? rest)
                      (begin
                        (record-special marker type arg inner)
                        (loop '()))
                      (if (equal? (parse-end-line (car rest)) type)
                          (begin
                            (record-special marker type arg inner)
                            (loop (cdr rest)))
                          (collect (cdr rest) (cons (car rest) inner)))))))
             ((and kw (not (member kw '("caption" "name"))))
              ;; Metadata keywords are consumed by the page builder.
              (loop (cdr ls)))
             (else
              (emit line)
              (loop (cdr ls)))))))
    ;; Paragraph lines in Org break for the author, not the reader.
    (let ((joined (join-paragraph-lines (reverse out))))
      (values (string-append (string-join joined "\n") "\n")
              (reverse props)
              (reverse specials)))))

;;; Inline rendering

(define (rewrite-org-link-target target)
  "Turn a file:...org link into the lowercase extensionless path."
  (if (and (string-prefix? "file:" target)
           (string-suffix? ".org" target))
      (string-downcase (substring target 5 (- (string-length target) 4)))
      target))

(define (image-target? target)
  (let ((lower (string-downcase target)))
    (or (string-suffix? ".jpg" lower)
        (string-suffix? ".jpeg" lower)
        (string-suffix? ".png" lower)
        (string-suffix? ".webp" lower)
        (string-suffix? ".gif" lower)
        (string-suffix? ".svg" lower))))

(define (inline-nodes-list ast)
  (inline-nodes ast))

(define (render-inline-ast text)
  "Render a string of inline Org markup to HTML."
  (and text
       (string-concatenate
        (map render-inline
             (inline-nodes-list (inline-org->ast text))))))

(define (render-inline node)
  (match node
    (('inline-escape text) (escape-html text))
    (('inline-escape-char text) (escape-html text))
    (('inline-code-content text)
     (format #f "<code>~a</code>" (escape-html text)))
    (('inline-verbatim-content text)
     (format #f "<code>~a</code>" (escape-html text)))
    (('inline-italic-content text)
     (format #f "<em>~a</em>" (render-inline-ast text)))
    (('inline-bold-content text)
     (format #f "<strong>~a</strong>" (render-inline-ast text)))
    (('inline-underline-content text)
     (format #f "<u>~a</u>" (render-inline-ast text)))
    (('inline-strike-content text)
     (format #f "<del>~a</del>" (render-inline-ast text)))
    (('inline-superscript-content text)
     (format #f "<sup>~a</sup>" (render-inline-ast text)))
    (('inline-subscript-content text)
     (format #f "<sub>~a</sub>" (render-inline-ast text)))
    (('inline-line-break _) "<br>")
    (('inline-footnote-ref ('footnote-label label))
     (format #f "<sup class=\"footnote-ref\"><a href=\"#fn-~a\" id=\"fnref-~a\">~a</a></sup>"
             (escape-html label) (escape-html label) (escape-html label)))
    (('inline-footnote-def ('footnote-label label)
      ('footnote-content definition))
     (format #f "<span class=\"footnote-def\" id=\"fn-~a\"><sup class=\"footnote-label\">~a</sup>~a</span>"
             (escape-html label) (escape-html label) (escape-html definition)))
    (('inline-footnote-inline ('footnote-content definition))
     (format #f "<sup class=\"footnote-inline\">~a</sup>" (escape-html definition)))
    (('inline-link-with-desc
      ('link-target-content url)
      ('link-description-content description))
     (let ((target (rewrite-org-link-target url)))
       (if (image-target? target)
           (format #f "<img loading=\"lazy\" alt=\"~a\" style=\"\" src=\"~a\">"
                   (escape-html (plain-text (render-inline-ast description)))
                   (escape-html (org-link-href url)))
           (format #f "<a href=\"~a\">~a</a>"
                   (escape-html (org-link-href target))
                   (render-inline-ast description)))))
    (('inline-link-no-desc ('link-target-content url))
     (let ((target (rewrite-org-link-target url)))
       (if (image-target? target)
           (format #f "<img loading=\"lazy\" alt=\"\" style=\"\" src=\"~a\">"
                   (escape-html (org-link-href url)))
           (format #f "<a href=\"~a\">~a</a>"
                   (escape-html (org-link-href target))
                   (escape-html (org-link-display target))))))
    (('inline-raw-url ('url-scheme scheme) url)
     (let ((href (format #f "~a~a" scheme url)))
       (format #f "<a href=\"~a\">~a</a>" (escape-html href) (escape-html href))))
    (('inline-text text) (escape-html text))
    ((? string? text) (escape-html text))
    (_ "")))

;;; Block rendering

(define (property-ref props key)
  (let ((pair (assoc (string-upcase key) (or props '()))))
    (and pair (cdr pair))))

(define (split-heading-parts children)
  (let ((parts (heading-parts children)))
    (list (list-ref parts 0) (list-ref parts 1)
          (list-ref parts 2) (or (list-ref parts 3) ""))))

(define (render-heading-html stars children props)
  (let* ((parts (split-heading-parts children))
         (todo (car parts))
         (priority (cadr parts))
         (tags (caddr parts))
         (text (cadddr parts))
         (level (min 7 (+ 1 (string-length stars))))
         (anchor (or (property-ref props "CUSTOM_ID")
                     (make-heading-anchor-name text)))
         (container (property-ref props "HTML_CONTAINER"))
         (container-class (and container (property-ref props "HTML_CONTAINER_CLASS")))
         (attrs (property-ref props "ATTR_HTML")))
    (let* ((attr-string
            (if attrs
                (let ((trimmed (trim-string attrs)))
                  (string-append " " (if (string-prefix? ":" trimmed)
                                         trimmed "")))
                ""))
           (open-tag
            (and container
                 (not (string-empty? container))
                 (format #f "<~a~a>"
                         container
                         (if (or (not container-class) (string-empty? container-class))
                             ""
                             (format #f " class=\"~a\"" (escape-html container-class))))))
           (close-tag
            (and container
                 (not (string-empty? container))
                 (let* ((space (string-index container #\space))
                        (tag (if space (substring container 0 space) container)))
                   (format #f "</~a>" tag)))))
      (values
       (string-append
        (or open-tag "")
        (format #f "<h~a~a>~a" level attr-string (render-inline-ast text))
        (if todo (format #f "<span class=\"org-todo\">~a</span> " (escape-html todo)) "")
        (if priority (format #f "<span class=\"org-priority\">[#~a]</span> " (escape-html priority)) "")
        (format #f "&nbsp;<a id=\"~a\" class=\"anchor\" href=\"#~a\" aria-label=\"Link to this section\">#</a>"
                (escape-html anchor) (escape-html anchor))
        (if (null? tags)
            ""
            (string-append
             "<span class=\"org-tags\">"
             (string-concatenate
              (map (lambda (tag)
                     (format #f "<span class=\"org-tag\">~a</span>" (escape-html tag)))
                   tags))
             "</span>"))
        (format #f "</h~a>" level))
       (or close-tag "")))))

(define (render-checkbox checkbox)
  (if (not checkbox)
      ""
      (format #f "<input type=\"checkbox\" disabled=\"disabled\"~a>"
              (if (car checkbox) " checked=\"checked\"" ""))))

(define (render-nested-lists sub-nodes render-block)
  (string-concatenate
   (map (lambda (node)
          (match node
            (('nested-list items ...) (render-list items render-block))
            (_ (render-block node))))
        sub-nodes)))

(define (render-list-item item render-block)
  (match item
    (((or 'unordered-item 'ordered-item)
      ('line-content text) sub ...)
     (let* ((checkbox (split-checkbox text))
            (body (if checkbox (cdr checkbox) text)))
       (string-append
        "<li>"
        (render-checkbox checkbox)
        (render-inline-ast body)
        (render-nested-lists sub render-block)
        "</li>")))
    (_ "")))

(define (render-desc-item item render-block)
  (match item
    (('desc-item ('desc-key key)
      ('line-content text) sub ...)
     (string-append
      "<dt>" (render-inline-ast key) "</dt>"
      "<dd>" (render-inline-ast text)
      (render-nested-lists sub render-block)
      "</dd>"))
    (_ "")))

(define (render-list-group kind items render-block)
  (cond
   ((eq? kind 'unordered)
    (string-append "<ul>"
                   (string-concatenate
                    (filter-map (lambda (item)
                                  (if (eq? (car item) 'unordered-item)
                                      (render-list-item item render-block) #f))
                                items))
                   "</ul>"))
   ((eq? kind 'ordered)
    (string-append "<ol>"
                   (string-concatenate
                    (filter-map (lambda (item)
                                  (if (eq? (car item) 'ordered-item)
                                      (render-list-item item render-block) #f))
                                items))
                   "</ol>"))
   ((eq? kind 'description)
    (string-append "<dl>"
                   (string-concatenate
                    (map (lambda (item) (render-desc-item item render-block)) items))
                   "</dl>"))
   (else "")))

(define (render-list items render-block)
  (string-concatenate
   (map (lambda (group)
          (render-list-group (car group) (cdr group) render-block))
        (group-list-items items))))

(define (render-table items render-block)
  (let* ((header (filter (lambda (n) (and (pair? n) (eq? (car n) 'table-header-row))) items))
         (rows (filter (lambda (n) (and (pair? n) (eq? (car n) 'table-row))) items)))
    (string-append
     "<table>"
     (if (null? header)
         ""
         (string-append
          "<thead>"
          (string-concatenate
           (map (lambda (row)
                  (string-append
                   "<tr>"
                   (string-concatenate
                    (map (lambda (cell)
                           (match cell
                             (('table-cell text)
                              (format #f "<th>~a</th>" (render-inline-ast (trim-string text))))
                             (_ "")))
                         (cdr row)))
                   "</tr>"))
                header))
          "</thead>"))
     (if (null? rows)
         ""
         (string-append
          "<tbody>"
          (string-concatenate
           (map (lambda (row)
                  (string-append
                   "<tr>"
                   (string-concatenate
                    (map (lambda (cell)
                           (match cell
                             (('table-cell text)
                              (format #f "<td>~a</td>" (render-inline-ast (trim-string text))))
                             (_ "")))
                         (cdr row)))
                   "</tr>"))
                rows))
          "</tbody>"))
     "</table>")))

(define (render-image-link text)
  "Return (TARGET . ALT) when TEXT is a single image link, else #f."
  (let* ((trimmed (trim-string text))
         (m (string-match "^\\[\\[([^\\]]+)\\](\\[([^\\]]*)\\])?\\]$" trimmed)))
    (and m
         (let* ((target (match:substring m 1))
                (desc (and (match:substring m 2) (match:substring m 3))))
           (and target
                (image-target? (rewrite-org-link-target target))
                (cons target (or desc "")))))))

(define (render-paragraph-html node render-block pending-caption)
  (match node
    (('paragraph ('line-content text))
     (let ((img (render-image-link text)))
       (if img
           (let ((html (format #f "<img loading=\"lazy\" alt=\"~a\" style=\"\" src=\"~a\">"
                               (escape-html (plain-text (render-inline-ast (cdr img))))
                               (escape-html (org-link-href (car img))))))
             (if (and pending-caption (not (string-empty? pending-caption)))
                 (string-append "<figure>" html "<figcaption>"
                                (render-inline-ast pending-caption)
                                "</figcaption></figure>")
                 (string-append "<p>" html "</p>")))
           (string-append "<p>" (render-inline-ast text) "</p>"))))
    (_ "")))

(define (render-figure node)
  (match node
    (('figure _ ...)
     (match (figure-parts node)
       ((name caption target description)
        (string-append
         "<figure"
         (if name (format #f " id=\"~a\"" (escape-html name)) "")
         ">"
         (format #f "<img loading=\"lazy\" alt=\"~a\" style=\"\" src=\"~a\">"
                 (escape-html (or description caption (org-link-display target)))
                 (escape-html (org-link-href target)))
         (if caption
             (string-append "<figcaption>" (render-inline-ast caption) "</figcaption>")
             "")
         "</figure>"))))
    (_ "")))

(define* (render-ast ast properties specials resolve-special)
  "Render AST to HTML, maintaining open container elements by heading level."
  (let ((flat (if (and (pair? ast) (pair? (car ast))) ast (list ast))))
    (let loop ((nodes flat) (open '()) (out '()) (heading-index 0) (caption #f))
      (define (close-until level)
        (let close ((stack open) (acc out))
          (if (and (pair? stack) (>= (car (car stack)) level))
              (close (cdr stack) (cons (caddr (car stack)) acc))
              (cons stack acc))))
      (if (null? nodes)
          (let close-all ((stack open) (acc out))
            (if (null? stack)
                (apply string-append (reverse acc))
                (close-all (cdr stack) (cons (caddr (car stack)) acc))))
          (let* ((node (car nodes)))
            (match node
              (('heading stars . children)
               (let* ((vals (close-until (string-length stars)))
                      (new-open (car vals))
                      (new-out (cdr vals))
                      (pair (assoc heading-index (or properties '())))
                      (props (if pair (cdr pair) '())))
                 (call-with-values
                     (lambda () (render-heading-html stars children props))
                   (lambda (html close-tag)
                     (let* ((container (property-ref props "HTML_CONTAINER"))
                            (stack (if (and container (not (string-empty? container)))
                                       (cons (list (string-length stars) container close-tag) new-open)
                                       new-open)))
                       (loop (cdr nodes) stack (cons html new-out)
                             (+ heading-index 1) #f))))))
              (('separator _)
               (loop (cdr nodes) open (cons "<hr>" out) heading-index #f))
              (('org-list items ...)
               (loop (cdr nodes) open
                     (cons (render-list items
                                        (lambda (n) (render-block-node n properties specials resolve-special)))
                           out)
                     heading-index #f))
              (('nested-list items ...)
               (loop (cdr nodes) open
                     (cons (render-list items
                                        (lambda (n) (render-block-node n properties specials resolve-special)))
                           out)
                     heading-index #f))
              (('paragraph ('line-content text))
               (let* ((img (render-image-link text)))
                 (if img
                     (let ((html (format #f "<img loading=\"lazy\" alt=\"~a\" style=\"\" src=\"~a\">"
                                         (escape-html (plain-text (render-inline-ast (cdr img))))
                                         (escape-html (org-link-href (car img))))))
                       (loop (cdr nodes) open
                             (cons (if (and caption (not (string-empty? caption)))
                                       (string-append "<figure>" html "<figcaption>"
                                                      (render-inline-ast caption)
                                                      "</figcaption></figure>")
                                       (string-append "<p>" html "</p>"))
                                   out)
                             heading-index #f))
                     (loop (cdr nodes) open
                           (cons (string-append "<p>" (render-inline-ast text) "</p>") out)
                           heading-index #f))))
              (('figure _ ...)
               (loop (cdr nodes) open (cons (render-figure node) out) heading-index #f))
              (('named _ ...)
               (match (named-parts node)
                 ((name inner)
                  (loop (cdr nodes) open
                        (cons (format #f "<div id=\"~a\">~a</div>"
                                      (escape-html name)
                                      (render-block-node inner properties specials resolve-special))
                              out)
                        heading-index #f))))
              (('keyword ('keyword-key key) ('keyword-value value))
               (let ((k (string-downcase key)))
                 (cond
                  ((string=? k "caption")
                   (loop (cdr nodes) open out heading-index value))
                  ((string=? k "name")
                   (loop (cdr nodes) open out heading-index caption))
                  (else
                   (loop (cdr nodes) open
                         (cons (format #f "<div>~a: ~a</div>" (escape-html key) (escape-html value)) out)
                         heading-index #f)))))
              (('comment-line _)
               (loop (cdr nodes) open out heading-index #f))
              (('comment-block _)
               (loop (cdr nodes) open out heading-index #f))
              (('fixed-width ('fixed-width-content text))
               (loop (cdr nodes) open
                     (cons (format #f "<pre>~a\n</pre>" (escape-html text)) out)
                     heading-index #f))
              (('verse-block ('verse-content text))
               (let* ((lines (string-split (trim-string text) #\newline))
                      (html (string-join (map escape-html lines) "<br>")))
                 (loop (cdr nodes) open
                       (cons (format #f "<p class=\"verse\">~a</p>" html) out)
                       heading-index #f)))
              (('center-block ('center-content text))
               (loop (cdr nodes) open
                     (cons (format #f "<div class=\"org-center\">~a</div>"
                                   (render-inline-ast (trim-string text)))
                           out)
                     heading-index #f))
              (('src-block ('lang lang) ('src-content code))
               (let* ((lang (if (string? lang) lang ""))
                      (trimmed (trim-string code))
                      (html (if (string-empty? trimmed)
                                "<pre></pre>"
                                (string-append
                                 "<div class=\"jfw-code\">"
                                 (format #f "<pre class=\"src src-~a\">~a</pre>"
                                         (escape-html lang) (escape-html trimmed))
                                 "<button type=\"button\" class=\"jfw-copy\""
                                 " aria-label=\"Copy this code block to the clipboard\""
                                 " title=\"Copy this code block to the clipboard\">copy</button>"
                                 "</div>"))))
                 (loop (cdr nodes) open (cons html out) heading-index #f)))
              (('quote-block ('quote-content text))
               (loop (cdr nodes) open
                     (cons (string-append "<blockquote>"
                                          (render-org-fragment text #:resolve-special resolve-special)
                                          "</blockquote>")
                           out)
                     heading-index #f))
              (('example-block ('example-content text))
               (loop (cdr nodes) open
                     (cons (format #f "<pre>~a</pre>" (escape-html text)) out)
                     heading-index #f))
              (('export-html-block ('export-html-content html))
               (let ((trimmed (trim-string html)))
                 (loop (cdr nodes) open
                       (cons (if (string-prefix? "JFWSPECIAL:" trimmed)
                                 (or (resolve-special trimmed) "")
                                 html)
                             out)
                       heading-index #f)))
              (('table items ...)
               (loop (cdr nodes) open
                     (cons (render-table items
                                         (lambda (n) (render-block-node n properties specials resolve-special)))
                           out)
                     heading-index #f))
              (_
               (let ((html (render-block-node node properties specials resolve-special)))
                 (loop (cdr nodes) open (cons html out) heading-index #f)))))))))

(define (render-block-node node properties specials resolve-special)
  (match node
    (('paragraph ('line-content text))
     (let ((img (render-image-link text)))
       (if img
           (format #f "<img loading=\"lazy\" alt=\"~a\" style=\"\" src=\"~a\">"
                   (escape-html (plain-text (render-inline-ast (cdr img))))
                   (escape-html (org-link-href (car img))))
           (string-append "<p>" (render-inline-ast text) "</p>"))))
    (('org-list items ...)
     (render-list items (lambda (n) (render-block-node n properties specials resolve-special))))
    (('table items ...)
     (render-table items (lambda (n) (render-block-node n properties specials resolve-special))))
    (_
     (call-with-values
         (lambda ()
           (render-ast (list node) properties specials resolve-special))
       (lambda (html _) html)))))

(define* (render-org-fragment source #:key (resolve-special (lambda (marker) "")))
  (call-with-values
      (lambda () (preprocess-org source))
    (lambda (sanitized properties specials)
      (let ((ast (org->ast sanitized)))
        (render-ast ast properties specials resolve-special)))))

(define* (org->body-html source
                         #:key
                         (file #f)
                         (resolve-special #f)
                         (special-callback
                          (lambda (type arg inner)
                            (if (member type '("listing" "radar"))
                                ""
                                (format #f "<div class=\"~a\">~a</div>"
                                        (escape-html type)
                                        (render-org-fragment inner))))))
  "Convert Org SOURCE to the HTML body of a page.
SPECIAL-CALLBACK receives (TYPE ARG INNER) for #+begin_listing, radar and
other special blocks.  File is the source path, available to callers
through the callback they close over."
  (call-with-values
      (lambda () (preprocess-org source))
    (lambda (sanitized properties specials)
      (let ((resolver
             (or resolve-special
                 (lambda (marker)
                   (let ((entry (assoc marker specials)))
                     (if entry
                         (let ((type (cadr entry))
                               (arg (caddr entry))
                               (inner (cadddr entry)))
                           (or (special-callback type arg inner) ""))
                         ""))))))
        (let ((ast (org->ast sanitized)))
          (render-ast ast properties specials resolver))))))

(define* (org-file->body-html path #:key (special-callback
                                          (lambda (type arg inner)
                                            (if (member type '("listing" "radar"))
                                                ""
                                                (format #f "<div class=\"~a\">~a</div>"
                                                        (escape-html type)
                                                        (render-org-fragment inner))))))
  (org->body-html (read-file path)
                  #:file path
                  #:special-callback special-callback))
