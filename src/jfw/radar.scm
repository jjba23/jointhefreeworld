;;; jfw/radar.scm --- draw the tech radar from its article

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw radar)
  #:declarative? #t
  #:use-module (ice-9 match)
  #:use-module (ice-9 format)
  #:use-module (ice-9 regex)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-index string-index-right))
  #:use-module (orgwebalchemy peg)
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw site-config)
  #:export (radar-size radar-center radar-outer-radius radar-ring-order
            radar-min-blip-gap radar-ring-class
            radar-data radar-html radar--bands radar--svg
            radar--shorten radar--slug radar--number radar--point))

(define radar-size 1000)
(define pi 3.141592653589793)

(define radar-center 500)
(define radar-outer-radius 450)
(define radar-sector-gap-share 0.06)
(define radar-sector-gap-max 5)
(define radar-ring-order '("adopt" "trial" "assess" "deprecate"))
(define radar-ring-weights
  '(("adopt" . 0.34) ("trial" . 0.26) ("assess" . 0.22) ("deprecate" . 0.18)))
(define radar-min-blip-gap 30)
(define radar-movements
  '(("new" . "new since the last revision")
    ("moved in" . "closer to the middle than before")
    ("moved out" . "further from the middle than before")
    ("no change" . "unchanged since the last revision")))
(define radar-ring-class "jfw-radar-ring")

(define (assq-ref alist key)
  (let ((pair (assq key alist)))
    (and pair (cdr pair))))

(define (alist-set! alist key value)
  (let ((pair (assq key alist)))
    (if pair
        (set-cdr! pair value)
        (set! alist (append alist (list (cons key value)))))
    alist))

(define (string-trim-chars s chars)
  (let* ((n (string-length s))
         (test (lambda (c) (string-index chars c)))
         (start (let loop ((i 0))
                  (if (and (< i n) (test (string-ref s i))) (loop (+ i 1)) i)))
         (end (let loop ((i n))
                (if (and (> i start) (test (string-ref s (1- i)))) (loop (- i 1)) i))))
    (substring s start end)))

(define (radar--slug label)
  (trim-chars
   (string-regexp-replace "[^a-z0-9]+" (string-downcase label) "-")
   "-"))

(define (trim-chars s chars)
  (let* ((n (string-length s))
         (test (lambda (c) (string-index chars c)))
         (start (let loop ((i 0))
                  (if (and (< i n) (test (string-ref s i))) (loop (+ i 1)) i)))
         (end (let loop ((i n))
                (if (and (> i start) (test (string-ref s (1- i)))) (loop (- i 1)) i))))
    (substring s start end)))

(define (radar--strip-leading-decor title)
  (let loop ((i 0))
    (if (and (< i (string-length title))
             (let ((c (string-ref title i)))
               (not (or (char-alphabetic? c) (char-numeric? c)
                        (and (>= (char->integer c) 65) (<= (char->integer c) 90))
                        (and (>= (char->integer c) 97) (<= (char->integer c) 122))))))
        (loop (+ i 1))
        (trim-string (substring title i (string-length title))))))

(define (radar--join pieces)
  (let loop ((ps pieces) (line ""))
    (cond
     ((null? ps) line)
     (else
      (let ((piece (car ps)))
        (cond
         ((string-empty? piece) (loop (cdr ps) line))
         ((string-empty? line) (loop (cdr ps) piece))
         ((or (string-suffix? " " line)
              (string-prefix? " " piece)
              (and (> (string-length piece) 0)
                   (member (string-ref piece 0) '(#\] #\, #\. #\; #\: #\! #\? #\) #\]))))
          (loop (cdr ps) (string-append line piece)))
         (else (loop (cdr ps) (string-append line " " piece)))))))))

(define (inline-nodes-list ast)
  (inline-nodes ast))

(define (radar-inline-text ast)
  (string-concatenate
   (map (lambda (node)
          (match node
            (('inline-link-with-desc ('link-target-content url)
              ('link-description-content desc))
             (radar-inline-text (inline-org->ast desc)))
            (('inline-link-with-desc _ ('link-description-content desc))
             desc)
            (('inline-link-no-desc ('link-target-content url))
             url)
            (('inline-link-no-desc _) "")
            (('inline-text text) (escape-html-free text))
            (('inline-code-content text) text)
            (('inline-verbatim-content text) text)
            (('inline-italic-content text)
             (radar-inline-text (inline-org->ast text)))
            (('inline-bold-content text)
             (radar-inline-text (inline-org->ast text)))
            (('inline-underline-content text)
             (radar-inline-text (inline-org->ast text)))
            (('inline-strike-content text)
             (radar-inline-text (inline-org->ast text)))
            ((? string? text) (escape-html-free text))
            (_ "")))
        (inline-nodes-list ast))))

;; The radar text is later escaped once as HTML/SVG, so inline parsing must
;; not escape it here.  The name is deliberately explicit about that.
(define (escape-html-free text) (or text ""))

(define (radar-inline-href ast)
  (any (lambda (node)
         (match node
           (('inline-link-with-desc ('link-target-content url) _) url)
           (('inline-link-no-desc ('link-target-content url)) url)
           (_ #f)))
       (inline-nodes-list ast)))

(define (radar--first-href text)
  (or (radar-inline-href (inline-org->ast text)) #f))

(define (parse-property-line line)
  (let ((m (string-match "^[[:space:]]*:([A-Za-z0-9_-]+):[[:space:]]*(.*)$" line)))
    (and m
         (cons (string-upcase (match:substring m 1))
               (trim-string (match:substring m 2))))))

(define (heading-line line)
  (let ((m (string-match "^(\\*+)[[:space:]]+(.*)$" line)))
    (and m (cons (string-length (match:substring m 1))
                 (match:substring m 2)))))

(define (parse-radar-headings lines)
  "Return heading alists (level text props items) in document order."
  (let loop ((ls lines) (out '()) (current #f) (in-props #f) (props '()) (items '()))
    (define (flush)
      (if current
          (cons (list (cons 'level (car current))
                      (cons 'text (cdr current))
                      (cons 'props (reverse props))
                      (cons 'items (reverse items)))
                out)
          out))
    (if (null? ls)
        (reverse (flush))
        (let ((line (car ls)))
          (cond
           ((and (string-prefix? ":PROPERTIES:" (trim-string line)))
            (loop (cdr ls) out current #t '() items))
           ((and in-props (string=? (trim-string line) ":END:"))
            (loop (cdr ls) out current #f props items))
           (in-props
            (let ((p (parse-property-line line)))
              (loop (cdr ls) out current #t (if p (cons p props) props) items)))
           (else
            (let ((h (heading-line line)))
              (cond
               (h
                (loop (cdr ls) (flush) (cons (car h) (cdr h)) #f '() '()))
               (else
                (let ((m (and current (string-match "^[[:space:]]*[-+][[:space:]]+(.*)$" line))))
                  (loop (cdr ls) out current #f props
                        (if m (cons (match:substring m 1) items) items))))))))))))

(define (radar--blip item layer ring anchor index)
  (let* ((ast (inline-org->ast item))
         (raw (trim-string
               (string-regexp-replace "[[:space:]]+" (radar-inline-text ast) " ")))
         (dash (let ((m (string-match "—" raw))) (and m (match:start m))))
         (label (trim-string (if dash (substring raw 0 dash) raw)))
         (note (and dash (trim-string (substring raw (+ dash 1) (string-length raw)))))
         (note (and note (not (string-empty? note)) note))
         (movement-name
          (let ((m (string-match "[(][[:space:]]*(new|moved in|moved out|no change)[[:space:]]*[)][[:space:]]*$"
                                 label)))
            (and m (match:substring m 1))))
         (movement (and movement-name
                        (cdr (assoc (string-downcase movement-name) radar-movements))))
         (label (if movement-name
                    (trim-string (substring label 0
                                                 (match:start
                                                  (string-match "[(][[:space:]]*(new|moved in|moved out|no change)[[:space:]]*[)][[:space:]]*$"
                                                                label))))
                    label)))
    (list (cons 'label label)
          (cons 'note note)
          (cons 'movement movement)
          (cons 'movement-label movement-name)
          (cons 'href (radar--first-href item))
          (cons 'layer layer)
          (cons 'ring ring)
          (cons 'anchor anchor)
          (cons 'index index)
          (cons 'x 0.0) (cons 'y 0.0)
          (cons 'label-p #f))))

(define (radar--read-rings records)
  (let ((rings '()) (layers '()) (blips '()) (index 0) (current-ring #f))
    (for-each
     (lambda (record)
       (let* ((level (assq-ref record 'level))
              (raw-text (assq-ref record 'text))
              (props (assq-ref record 'props))
              (container-class (let ((p (assoc "HTML_CONTAINER_CLASS" props)))
                                (and p (cdr p))))
              (custom-id (let ((p (assoc "CUSTOM_ID" props)))
                           (and p (cdr p))))
              (label (radar--strip-leading-decor raw-text)))
         (cond
          ((and (= level 1) (string=? (or container-class "") radar-ring-class))
           (set! current-ring
                 (list (cons 'label label)
                       (cons 'slug (radar--slug label))
                       (cons 'anchor (or custom-id (radar--slug label)))
                       (cons 'count 0)
                       (cons 'index 0)))
           (set! rings (append rings (list current-ring))))
          ((= level 1)
           (set! current-ring #f))
          ((and current-ring (> level 1) (not (string-empty? label)))
           (let* ((layer-slug (radar--slug label))
                  (anchor (or custom-id layer-slug))
                  (layer-entry
                   (or (find (lambda (entry)
                               (string=? (assq-ref entry 'slug) layer-slug))
                             layers)
                       (let ((new (list (cons 'label label)
                                        (cons 'slug layer-slug)
                                        (cons 'index (length layers))
                                        (cons 'anchor anchor)
                                        (cons 'count 0))))
                         (set! layers (append layers (list new)))
                         new))))
             (for-each
              (lambda (item)
                (let ((blip (radar--blip item layer-entry current-ring anchor index)))
                  (unless (string-empty? (assq-ref blip 'label))
                    (set! index (+ index 1))
                    (set! blips (append blips (list blip)))
                    (alist-set! layer-entry 'count
                                (+ 1 (assq-ref layer-entry 'count)))
                    (alist-set! current-ring 'count
                                (+ 1 (assq-ref current-ring 'count))))))
              (assq-ref record 'items)))))))
     records)
    (list (cons 'rings rings) (cons 'layers layers) (cons 'blips blips))))

(define (radar-rank ring)
  (let ((pos (list-index (lambda (slug)
                           (string=? slug (or (assq-ref ring 'slug) "")))
                         radar-ring-order)))
    (or pos (length radar-ring-order))))

(define (radar-order-rings data)
  (let* ((rings (stable-sort (map (lambda (ring)
                                    (alist-set! (append ring '()) 'x 0)
                                    ring)
                                  (assq-ref data 'rings))
                             (lambda (a b) (< (radar-rank a) (radar-rank b)))))
         (rings (let loop ((ls rings) (i 0))
                  (if (null? ls) '()
                      (let ((r (alist-set! (car ls) 'index i)))
                        (cons r (loop (cdr ls) (+ i 1))))))))
    (list (cons 'rings rings)
          (cons 'layers (assq-ref data 'layers))
          (cons 'blips (assq-ref data 'blips)))))

(define* (radar-data #:optional file)
  (let* ((file (or file
                   (string-append (project-root)
                                  (site-ref 'radar-article))))
         (records (and file (file-exists? file) (parse-radar-headings
                                                 (string-split (read-file file) #\newline))))
         (data (and records (radar--read-rings records))))
    (and data
         (pair? (assq-ref data 'rings))
         (pair? (assq-ref data 'layers))
         (pair? (assq-ref data 'blips))
         (radar-order-rings data))))

;;; Geometry

(define (radar--bands rings)
  (let* ((total (max 1 (fold + 0 (map (lambda (r) (assq-ref r 'count)) rings))))
         (weights
          (map (lambda (ring)
                 (/ (+ (or (cdr (assoc (assq-ref ring 'slug) radar-ring-weights))
                           (/ 1.0 (length rings)))
                       (/ (exact->inexact (assq-ref ring 'count)) total))
                    2.0))
               rings))
         (sum (fold + 0 weights)))
    (let loop ((ws weights) (inner 0.0) (out '()))
      (if (null? ws)
          (reverse out)
          (let ((outer (+ inner (* radar-outer-radius (/ (car ws) sum)))))
            (loop (cdr ws) outer (cons (cons inner outer) out)))))))

(define (radar--point degrees radius)
  (let* ((radians (* degrees (/ pi 180.0))))
    (cons (+ radar-center (* radius (sin radians)))
          (- radar-center (* radius (cos radians))))))

(define (radar--number value)
  (format #f "~,2f" (exact->inexact value)))

(define (radar--sector start end inner outer)
  (let* ((start-outer (radar--point start outer))
         (end-outer (radar--point end outer))
         (large (if (> (- end start) 180) 1 0)))
    (if (<= inner 0)
        (format #f "M ~a ~a A ~a ~a 0 ~a 1 ~a ~a L ~a ~a Z"
                (radar--number (car start-outer))
                (radar--number (cdr start-outer))
                (radar--number outer) (radar--number outer)
                large
                (radar--number (car end-outer))
                (radar--number (cdr end-outer))
                (radar--number radar-center) (radar--number radar-center))
        (let ((start-inner (radar--point start inner))
              (end-inner (radar--point end inner)))
          (format #f "M ~a ~a A ~a ~a 0 ~a 1 ~a ~a L ~a ~a A ~a ~a 0 ~a 0 ~a ~a Z"
                  (radar--number (car start-outer))
                  (radar--number (cdr start-outer))
                  (radar--number outer) (radar--number outer) large
                  (radar--number (car end-outer))
                  (radar--number (cdr end-outer))
                  (radar--number (car end-inner))
                  (radar--number (cdr end-inner))
                  (radar--number inner) (radar--number inner) large
                  (radar--number (car start-inner))
                  (radar--number (cdr start-inner)))))))

(define (radar--step layers)
  (/ 360.0 (max 1 (length layers))))

(define (radar--gap layers)
  (min radar-sector-gap-max (* (radar--step layers) radar-sector-gap-share)))

(define (radar--raw-dots rings bands layers blips)
  (let* ((step (radar--step layers))
         (gap (radar--gap layers))
         (usable (- step (* gap 2))))
    (append-map
     (lambda (layer)
       (let ((start (+ (* (assq-ref layer 'index) step) gap)))
         (append-map
          (lambda (ring)
            (let* ((band (assq (assq-ref ring 'slug)
                               (map (lambda (r b) (cons (assq-ref r 'slug) b))
                                    rings bands)))
                   (band (if (pair? band) (cdr band) (cons 0.0 1.0)))
                   (width (- (cdr band) (car band)))
                   (siblings
                    (filter (lambda (blip)
                              (and (string=? (assq-ref (assq-ref blip 'ring) 'slug)
                                             (assq-ref ring 'slug))
                                   (string=? (assq-ref (assq-ref blip 'layer) 'slug)
                                             (assq-ref layer 'slug))))
                            blips)))
              (let loop ((sibs siblings) (index 0) (out '()))
                (if (null? sibs)
                    (reverse out)
                    (let* ((blip (car sibs))
                           (angle (+ start
                                     (/ (* usable (+ index 0.5))
                                        (length siblings))))
                           (radius (+ (car band)
                                      (* width
                                         (+ 0.3 (* 0.45 (/ (modulo index 3) 2.0))))))
                           (dot (vector blip angle radius start (+ start usable)
                                        (+ (car band) (* width 0.12))
                                        (- (cdr band) (* width 0.10))
                                        0.0 0.0)))
                      (loop (cdr sibs) (+ index 1) (cons dot out)))))))
          rings)))
     layers)))

(define (radar--settle dots)
  (let* ((vec (list->vector dots))
         (gap (exact->inexact radar-min-blip-gap))
         (n (vector-length vec)))
    (let pass ((iteration 0))
      (when (< iteration 60)
        (let ((close 0))
          (do ((i 0 (+ i 1))) ((>= i n))
            (let* ((dot (vector-ref vec i))
                   (pt (radar--point (vector-ref dot 1) (vector-ref dot 2))))
              (vector-set! dot 7 (car pt))
              (vector-set! dot 8 (cdr pt))))
          (do ((i 0 (+ i 1))) ((>= i n))
            (do ((j (+ i 1) (+ j 1))) ((>= j n))
              (let* ((a (vector-ref vec i))
                     (b (vector-ref vec j))
                     (dx (- (vector-ref b 7) (vector-ref a 7)))
                     (dy (- (vector-ref b 8) (vector-ref a 8)))
                     (distance (sqrt (+ (* dx dx) (* dy dy)))))
                (when (< distance gap)
                  (when (= distance 0)
                    (set! dx 0.0) (set! dy 0.01) (set! distance 0.01))
                  (let* ((push (/ (- gap distance) 2.0))
                         (ux (/ dx distance))
                         (uy (/ dy distance)))
                    (vector-set! a 7 (- (vector-ref a 7) (* ux push)))
                    (vector-set! a 8 (- (vector-ref a 8) (* uy push)))
                    (vector-set! b 7 (+ (vector-ref b 7) (* ux push)))
                    (vector-set! b 8 (+ (vector-ref b 8) (* uy push)))
                    (set! close (+ close 1)))))))
          (do ((i 0 (+ i 1))) ((>= i n))
            (let* ((dot (vector-ref vec i))
                   (dx (- (vector-ref dot 7) radar-center))
                   (dy (- radar-center (vector-ref dot 8)))
                   (radius (sqrt (+ (* dx dx) (* dy dy))))
                   (angle (* (/ (atan dx dy) pi) 180.0)))
              (when (< angle 0) (set! angle (+ angle 360.0)))
              (vector-set! dot 2 (min (vector-ref dot 6)
                                      (max (vector-ref dot 5) radius)))
              (vector-set! dot 1 (min (vector-ref dot 4)
                                      (max (vector-ref dot 3) angle)))))
          (if (> close 0) (pass (+ iteration 1)) #t)))
      (do ((i 0 (+ i 1))) ((>= i n))
        (let* ((dot (vector-ref vec i))
               (pt (radar--point (vector-ref dot 1) (vector-ref dot 2)))
               (blip (vector-ref dot 0)))
          (alist-set! blip 'x (car pt))
          (alist-set! blip 'y (cdr pt))
          (alist-set! blip 'radius (vector-ref dot 2))
          (alist-set! blip 'angle (vector-ref dot 1)))))
    dots))

(define (radar--place data)
  (let ((rings (assq-ref data 'rings))
        (layers (assq-ref data 'layers)))
    (radar--settle (radar--raw-dots rings (radar--bands rings)
                                     layers (assq-ref data 'blips)))
    (assq-ref data 'blips)))

(define (radar--shorten text limit)
  (if (<= (string-length text) limit)
      text
      (let* ((cut (substring text 0 limit))
             (space (let loop ((i (1- (string-length cut))))
                      (if (< i 0) #f
                          (if (char=? (string-ref cut i) #\space) i
                              (loop (- i 1)))))))
        (string-append
         (trim-string (if (and space (> space (/ limit 2.0)))
                               (substring cut 0 space)
                               cut))
         "…"))))

(define (radar--boxes-overlap? a b)
  (and (< (list-ref a 0) (+ (list-ref b 0) (list-ref b 2)))
       (< (list-ref b 0) (+ (list-ref a 0) (list-ref a 2)))
       (< (list-ref a 1) (+ (list-ref b 1) (list-ref b 3)))
       (< (list-ref b 1) (+ (list-ref a 1) (list-ref a 3)))))

(define (radar--text-box x y width height anchor-left clear)
  (list (- (if anchor-left x (- x width)) clear)
        (- y (* height 0.8) clear)
        (+ width (* 2 clear))
        (+ height (* 1.6 clear))))

(define (radar--ring-label-positions rings bands layers)
  (let ((step (radar--step layers))
        (gap (radar--gap layers)))
    (append-map
     (lambda (ring band)
       (map (lambda (layer)
              (let* ((angle (+ (* (assq-ref layer 'index) step) gap 12))
                     (mid (/ (+ (car band) (cdr band)) 2.0))
                     (pt (radar--point angle mid)))
                (list ring layer angle (car pt) (cdr pt)
                      (and (> angle 90) (< angle 270)))))
            layers))
     rings bands)))

(define (radar--label-right? x width)
  (let* ((inset 6)
         (outwards-right (>= x radar-center))
         (fits-right (<= (+ x 14 width inset) radar-size))
         (fits-left (>= (- x 14 width inset) 0)))
    (cond ((and outwards-right fits-right) #t)
          ((and (not outwards-right) fits-left) #f)
          (fits-right #t)
          (fits-left #f)
          (else #t))))

(define (radar--declutter rings bands layers blips)
  (let ((taken '()))
    (for-each
     (lambda (position)
       (let* ((ring (list-ref position 0))
              (x (list-ref position 3))
              (y (list-ref position 4))
              (flip (list-ref position 5))
              (width (* (string-length (assq-ref ring 'label)) 12.0)))
         (set! taken (cons (radar--text-box x y width 20 (not flip) 7) taken))))
     (radar--ring-label-positions rings bands layers))
    (for-each
     (lambda (blip)
       (let* ((x (assq-ref blip 'x))
              (y (assq-ref blip 'y))
              (text (radar--shorten (assq-ref blip 'label) 30))
              (width (* (string-length text) 7.6))
              (right (radar--label-right? x width))
              (box (radar--text-box (+ x (if right 14 -14)) (+ y 4)
                                    width 15 right 2)))
         (unless (any (lambda (other) (radar--boxes-overlap? box other)) taken)
           (alist-set! blip 'label-p #t)
           (set! taken (cons box taken)))))
     (stable-sort (append blips '())
                  (lambda (a b)
                    (let ((ra (assq-ref a 'ring)) (rb (assq-ref b 'ring)))
                      (if (= (assq-ref ra 'index) (assq-ref rb 'index))
                          (< (assq-ref a 'index) (assq-ref b 'index))
                          (< (assq-ref ra 'index) (assq-ref rb 'index)))))))
    blips))

;;; SVG

(define (radar--title blip)
  (format #f "<title>~a</title>"
          (escape-html
           (string-append
            (assq-ref blip 'label)
            " — " (assq-ref (assq-ref blip 'ring) 'label) " ring, "
            (assq-ref (assq-ref blip 'layer) 'label)
            (if (assq-ref blip 'movement)
                (string-append ", " (assq-ref blip 'movement)) "")
            (if (assq-ref blip 'note)
                (string-append ". " (assq-ref blip 'note)) "")))))

(define (radar--blip-svg blip)
  (let* ((x (assq-ref blip 'x))
         (y (assq-ref blip 'y))
         (text (radar--shorten (assq-ref blip 'label) 30))
         (right (radar--label-right? x (* (string-length text) 7.6)))
         (dot-x (radar--number x))
         (dot-y (radar--number y))
         (ring-slug (assq-ref (assq-ref blip 'ring) 'slug))
         (layer-index (assq-ref (assq-ref blip 'layer) 'index))
         (movement (assq-ref blip 'movement-label))
         (classes
          (string-append
           "jfw-radar-blip jfw-radar-blip-" ring-slug
           " jfw-radar-blip-quadrant-" (number->string (modulo layer-index 4))
           (if movement
               (string-append " jfw-radar-moved-"
                              (cdr (assoc (string-downcase movement)
                                          '(("new" . "new")
                                            ("moved in" . "in")
                                            ("moved out" . "out")
                                            ("no change" . "same")))))
               ""))))
    (string-append
     (format #f "<a href=\"#~a\" class=\"~a\" aria-label=\"~a\">"
             (escape-html (assq-ref blip 'anchor))
             classes
             (escape-html (string-append
                           (assq-ref blip 'label) " — "
                           (assq-ref (assq-ref blip 'ring) 'label) " ring, "
                           (assq-ref (assq-ref blip 'layer) 'label))))
     (radar--title blip)
     (format #f "<circle cx=\"~a\" cy=\"~a\" r=\"~a\" class=\"jfw-radar-hit\"/>"
             dot-x dot-y (radar--number (/ radar-min-blip-gap 2.0)))
     (format #f "<circle cx=\"~a\" cy=\"~a\" r=\"9\" class=\"jfw-radar-dot\"/>"
             dot-x dot-y)
     (format #f "<text x=\"~a\" y=\"~a\" class=\"jfw-radar-blip-label~a\" text-anchor=\"~a\" dx=\"~a\" dy=\"4\">~a</text>"
             dot-x dot-y (if (assq-ref blip 'label-p) "" " is-cramped")
             (if right "start" "end")
             (if right "14" "-14")
             (escape-html text))
     "</a>")))

(define (radar--svg rings bands layers blips)
  (let* ((step (radar--step layers))
         (gap (radar--gap layers))
         (total (length blips)))
    (string-append
     (format #f "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 ~a ~a\" class=\"jfw-radar-svg\" role=\"img\" aria-label=\"~a\">"
             radar-size radar-size
             (escape-html
              (format #f "Tech radar: ~a technologies across ~a layers and ~a rings. Every blip is a link to its entry; every layer and ring is listed in full below."
                      total (length layers) (length rings))))
     "<g class=\"jfw-radar-art\">"
     "<g class=\"jfw-radar-quadrants\">"
     (string-concatenate
      (map (lambda (layer)
             (format #f "<path d=\"~a\" class=\"jfw-radar-wedge jfw-radar-wedge-~a\"/>"
                     (radar--sector (+ (* (assq-ref layer 'index) step) gap)
                                    (- (* (+ (assq-ref layer 'index) 1) step) gap)
                                    0 radar-outer-radius)
                     (modulo (assq-ref layer 'index) 4)))
           layers))
     "</g>"
     "<g class=\"jfw-radar-rings\">"
     (string-concatenate
      (map (lambda (band)
             (format #f "<circle cx=\"~a\" cy=\"~a\" r=\"~a\" class=\"jfw-radar-ring-edge\"/>"
                     (radar--number radar-center) (radar--number radar-center)
                     (radar--number (cdr band))))
           bands))
     (string-concatenate
      (map (lambda (position)
             (let* ((ring (list-ref position 0))
                    (layer (list-ref position 1))
                    (angle (list-ref position 2))
                    (x (list-ref position 3))
                    (y (list-ref position 4))
                    (flip (list-ref position 5)))
               (format #f "<text x=\"~a\" y=\"~a\" class=\"jfw-radar-ring-label\" text-anchor=\"~a\" data-jfw-radar-ring-name=\"~a\" transform=\"rotate(~a ~a ~a)\">~a</text>"
                       (radar--number x) (radar--number y)
                       (if flip "end" "start")
                       (if (= 0 (assq-ref layer 'index)) "first" "repeat")
                       (radar--number (if flip (+ angle 180) angle))
                       (radar--number x) (radar--number y)
                       (escape-html (assq-ref ring 'label)))))
           (radar--ring-label-positions rings bands layers)))
     "</g>"
     "<g class=\"jfw-radar-blips\">"
     (string-concatenate (map radar--blip-svg blips))
     "</g></g></svg>")))

;;; Page fragment

(define (radar--legend kind entries)
  (format #f "<ul class=\"jfw-radar-legend jfw-radar-legend-~as\">~a</ul>"
          kind
          (string-concatenate
           (map (lambda (entry)
                  (format #f "<li><a class=\"jfw-radar-legend-button jfw-radar-~a-~a\" href=\"#~a\"><span>~a</span><span class=\"jfw-radar-legend-count\">~a</span></a></li>"
                          kind (assq-ref entry 'slug)
                          (escape-html (or (assq-ref entry 'anchor)
                                           (assq-ref entry 'slug)))
                          (escape-html (assq-ref entry 'label))
                          (assq-ref entry 'count)))
                entries))))

(define* (radar-html #:key file)
  (let* ((data (radar-data file)))
    (if (not data)
        ""
        (let* ((rings (assq-ref data 'rings))
               (layers (assq-ref data 'layers))
               (placed (radar--place data))
               (blips (radar--declutter rings (radar--bands rings) layers placed)))
          (string-append
           "<div class=\"jfw-radar\">"
           "<div class=\"jfw-radar-canvas\">"
           (radar--svg rings (radar--bands rings) layers blips)
           "</div>"
           "<div class=\"jfw-radar-panel\">"
           "<p class=\"jfw-radar-panel-title\">Rings</p>"
           (radar--legend "ring" rings)
           "<p class=\"jfw-radar-panel-title\">Layers</p>"
           (radar--legend "layer" layers)
           "<p class=\"jfw-radar-hint\">Each blip links to the entry it stands for;"
           " the full catalogue is below, under the rings it belongs to."
           " On a narrow screen the drawing is wider than the page, so it pans.</p>"
           "</div></div>")))))
