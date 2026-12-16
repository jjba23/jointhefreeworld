;;; jfw/cards.scm --- social sharing card SVG and PNG build

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw cards)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 regex)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-index string-index-right))
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:export (og-cards-directory og-rasterizer
            og-card-colour og-card-escape og-card-text
            og-card-text-width og-card-title-sizes
            og-card-char-width og-card-estimate og-card-wrap
            og-card-break-sets og-card-ranges og-card-balance
            og-card-title-layout og-card-title-svg og-card-svg
            og-card-file og-card-parts og-card-url
            og-card-rasterizer-program og-card-rasterize og-card
            report-og-cards))

(define og-cards-directory "og")
(define og-rasterizer "rsvg-convert")
(define og-card-font-family
  "'DejaVu Sans', 'Bitstream Vera Sans', 'Liberation Sans', sans-serif")
(define og-card-mono-family
  "'DejaVu Sans Mono', 'Bitstream Vera Sans Mono', monospace")

(define og-card-colours
  '(("background" . "#0e0a09")
    ("glow" . "#d4914e")
    ("frame" . "#3a2a20")
    ("ink" . "#f2e8de")
    ("accent" . "#d4914e")
    ("faded" . "#b39c86")))

(define og-card-text-width 880)
(define og-card-title-sizes '(62 54 46 40 34))
(define og-card-title-band '(240 . 520))
(define og-card-footer-rule-y 520)
(define og-card-footer-baseline 568)
(define og-card-title-lines '(3 4 5 6 6))

(define (og-card-colour name)
  (or (cdr (assoc name og-card-colours))
      (error "no such card colour: ~a" name)))

(define (og-card-escape text)
  (html-escape-svg text))

(define (strip-pictographs text)
  (list->string
   (filter (lambda (c)
             (let ((n (char->integer c)))
               (not (or (and (>= n #x2190) (<= n #x2BFF))
                        (and (>= n #x1F000) (<= n #x1FAFF))
                        (and (>= n #xFE00) (<= n #xFE0F))))))
           (string->list text))))

(define (og-card-text text)
  (let* ((plain (plain-text (or text "")))
         (stripped (strip-pictographs plain))
         (collapsed (string-regexp-replace "[[:space:]]+" stripped " ")))
    (trim-string collapsed)))

(define og-card-glyph-widths
  #(348 456 521 838 696 1002 872 306 457 457 523 838 380 415 380 365
    696 696 696 696 696 696 696 696 696 696 400 400 838 838 838 580
    1000 774 762 734 830 683 683 821 837 372 372 775 637 995 837 850
    733 850 770 720 682 812 774 1103 771 724 725 457 365 457 838 500
    500 675 716 593 716 678 435 716 712 343 343 665 343 1042 712 687
    716 716 493 595 478 712 652 924 645 652 582 712 365 712 838 348
    456 696 696 636 696 365 500 500 1000 564 646 838 415 1000 500 500
    838 438 438 500 736 636 380 500 438 564 646 1035 1035 1035 580 774
    774 774 774 774 774 1085 734 683 683 683 683 372 372 372 372 838
    837 850 850 850 850 850 838 850 812 812 812 812 724 738 719 675
    675 675 675 675 675 1048 593 678 678 678 678 343 343 343 343 687
    712 687 687 687 687 687 838 687 712 712 712 712 652 716 652))

(define og-card-fallback-width 620)

(define (og-card-char-width c)
  (let ((code (char->integer c)))
    (cond
     ((and (>= code 32) (<= code 126))
      (vector-ref og-card-glyph-widths (- code 32)))
     ((and (>= code 160) (<= code 255))
      (vector-ref og-card-glyph-widths (+ 95 (- code 160))))
     (else og-card-fallback-width))))

(define (og-card-estimate text size)
  (let ((units (fold (lambda (c acc) (+ acc (og-card-char-width c))) 0
                     (string->list text))))
    (/ (* (exact->inexact units) size) 1000.0)))

(define (split-words text)
  (filter (lambda (s) (not (string-empty? s)))
          (string-split (string-regexp-replace "[[:space:]]+" (or text "") " ") #\space)))

(define (og-card-wrap text size width)
  (let loop ((words (split-words text)) (line "") (lines '()))
    (if (null? words)
        (reverse (if (string-empty? line) lines (cons line lines)))
        (let* ((word (car words))
               (candidate (if (string-empty? line) word (string-append line " " word))))
          (if (or (string-empty? line) (<= (og-card-estimate candidate size) width))
              (loop (cdr words) candidate lines)
              (loop (cdr words) word (cons line lines)))))))

(define (og-card-break-sets from up-to count)
  (cond
   ((zero? count) (list '()))
   ((> count (- up-to from)) '())
   (else
    (append-map
     (lambda (position)
       (map (lambda (rest) (cons position rest))
            (og-card-break-sets (+ position 1) up-to (- count 1))))
     (iota (+ 1 (- up-to count from)) from)))))

(define (og-card-ranges breaks word-count)
  (let loop ((bs breaks) (start 0) (ranges '()))
    (if (null? bs)
        (reverse (cons (cons start word-count) ranges))
        (loop (cdr bs) (+ (car bs) 1)
              (cons (cons start (+ (car bs) 1)) ranges)))))

(define (og-card-balance text size limit)
  (let* ((words (split-words text))
         (n (length words))
         (space (og-card-estimate " " size))
         (widths (map (lambda (word) (og-card-estimate word size)) words)))
    (let count-loop ((count 0))
      (if (>= count (min limit n))
          #f
          (let* ((candidates
                  (filter-map
                   (lambda (breaks)
                     (let* ((ranges (og-card-ranges breaks n))
                            (widths-of-lines
                             (map (lambda (range)
                                    (+ (fold + 0 (map (lambda (i) (list-ref widths i))
                                                      (iota (- (cdr range) (car range))
                                                            (car range))))
                                       (* space (- (cdr range) (car range) 1))))
                                  ranges)))
                       (and (every (lambda (w) (<= w og-card-text-width)) widths-of-lines)
                            (let* ((mean (/ (fold + 0 widths-of-lines)
                                            (exact->inexact (length widths-of-lines))))
                                   (variance (fold + 0 (map (lambda (w)
                                                              (expt (- w mean) 2))
                                                            widths-of-lines)))
                                   (lines (map (lambda (range)
                                                 (string-join
                                                  (map (lambda (i) (list-ref words i))
                                                       (iota (- (cdr range) (car range))
                                                             (car range)))
                                                  " "))
                                               ranges)))
                              (cons variance lines)))))
                   (og-card-break-sets 0 (- n 1) count))))
            (if (null? candidates)
                (count-loop (+ count 1))
                (cdr (car (sort candidates
                                (lambda (a b) (< (car a) (car b))))))))))))

(define (trim-right-chars s chars)
  (let* ((n (string-length s))
         (test (lambda (c) (string-index chars c)))
         (end (let loop ((i n))
                (if (and (> i 0) (test (string-ref s (1- i))))
                    (loop (- i 1))
                    i))))
    (substring s 0 end)))

(define (og-card-title-layout title)
  (let loop ((sizes og-card-title-sizes) (limits og-card-title-lines))
    (if (or (null? sizes) (null? limits))
        (let* ((size (last og-card-title-sizes))
               (lines (og-card-wrap title size og-card-text-width))
               (kept (take lines (min (length lines) (last og-card-title-lines))))
               (rev (reverse kept))
               (last-line (string-append
                           (trim-right-chars (car rev) ".,;: ")
                           "…")))
          (cons size (reverse (cons last-line (cdr rev)))))
        (let* ((size (car sizes))
               (strict (og-card-wrap title size og-card-text-width)))
          (if (<= (length strict) (car limits))
              (let ((lines (or (og-card-balance title size (car limits)) strict)))
                (if lines
                    (cons size lines)
                    (loop (cdr sizes) (cdr limits))))
              (loop (cdr sizes) (cdr limits)))))))

(define (og-card-title-svg layout)
  (let* ((size (car layout))
         (lines (cdr layout))
         (line-height (round (* size 1.14)))
         (centre (/ (+ (car og-card-title-band) (cdr og-card-title-band)) 2.0))
         (first-baseline
          (round (- centre (/ (- (* (- (length lines) 1) line-height)
                                  (* 0.53 size))
                              2.0)))))
    (string-concatenate
     (let loop ((ls lines) (index 0) (out '()))
       (if (null? ls)
           (reverse out)
           (let* ((line (car ls))
                  (width (og-card-estimate line size))
                  (y (+ first-baseline (* index line-height)))
                  (text-length
                   (if (> width og-card-text-width)
                       (format #f " textLength=\"~a\" lengthAdjust=\"spacingAndGlyphs\""
                               og-card-text-width)
                       "")))
             (loop (cdr ls) (+ index 1)
                   (cons (format #f "  <text class=\"title\" x=\"90\" y=\"~a\"~a>~a</text>\n"
                                 y text-length (og-card-escape line))
                         out))))))))

(define (og-card-svg title label)
  (let* ((title (og-card-text title))
         (raw-label (og-card-text label))
         (label (string-upcase raw-label))
         (layout (og-card-title-layout title))
         (title-svg (og-card-title-svg layout))
         (aria (format #f "jointhefreeworld.org — ~a, in ~a" title raw-label))
         (bg (og-card-colour "background"))
         (glow (og-card-colour "glow"))
         (frame (og-card-colour "frame"))
         (ink (og-card-colour "ink"))
         (accent (og-card-colour "accent"))
         (faded (og-card-colour "faded")))
    (string-append
     "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1200\" height=\"630\" "
     "viewBox=\"0 0 1200 630\" role=\"img\" aria-label=\"" (og-card-escape aria) "\">\n"
     "  <title>" (og-card-escape title) "</title>\n"
     "  <desc>" (og-card-escape (format #f "~a, in the ~a section of jointhefreeworld.org" title label)) "</desc>\n"
     "  <defs>\n"
     "    <radialGradient id=\"glow\" cx=\"0.84\" cy=\"0.16\" r=\"0.75\">\n"
     "      <stop offset=\"0\" stop-color=\"" glow "\" stop-opacity=\"0.34\"/>\n"
     "      <stop offset=\"0.5\" stop-color=\"#8a5a3c\" stop-opacity=\"0.12\"/>\n"
     "      <stop offset=\"1\" stop-color=\"" bg "\" stop-opacity=\"0\"/>\n"
     "    </radialGradient>\n"
     "    <linearGradient id=\"rule\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"0\">\n"
     "      <stop offset=\"0\" stop-color=\"" accent "\"/>\n"
     "      <stop offset=\"1\" stop-color=\"" accent "\" stop-opacity=\"0\"/>\n"
     "    </linearGradient>\n"
     "    <style>\n"
     "      .eyebrow { font: 700 24px " og-card-font-family "; letter-spacing: 5px; fill: " faded "; }\n"
     "      .label { font: 700 30px " og-card-font-family "; letter-spacing: 6px; fill: " accent "; }\n"
     "      .title { font: 700 " (number->string (car layout)) "px " og-card-font-family "; fill: " ink "; }\n"
     "      .foot { font: 400 25px " og-card-font-family "; fill: " faded "; }\n"
     "      .lisp { font: 400 30px " og-card-mono-family "; fill: \"#c9a884\"; }\n"
     "    </style>\n"
     "  </defs>\n"
     "\n"
     "  <rect width=\"1200\" height=\"630\" fill=\"" bg "\"/>\n"
     "  <rect width=\"1200\" height=\"630\" fill=\"url(#glow)\"/>\n"
     "  <rect x=\"24\" y=\"24\" width=\"1152\" height=\"582\" rx=\"20\" fill=\"none\" stroke=\""
     frame "\" stroke-width=\"2\"/>\n"
     "\n"
     "  <g fill=\"none\" stroke=\"" accent
     "\" stroke-opacity=\"0.5\" stroke-width=\"8\" stroke-linecap=\"round\">\n"
     "    <path d=\"M 1046 178 C 984 246 984 384 1046 452\"/>\n"
     "    <path d=\"M 1120 178 C 1182 246 1182 384 1120 452\"/>\n"
     "  </g>\n"
     "  <text class=\"lisp\" x=\"1083\" y=\"330\" text-anchor=\"middle\" transform=\"rotate(90 1083 330)\" opacity=\"0.8\">(λ (free world))</text>\n"
     "\n"
     "  <text class=\"eyebrow\" x=\"90\" y=\"134\">JOINTHEFREEWORLD.ORG</text>\n"
     "  <text class=\"label\" x=\"90\" y=\"196\">" (og-card-escape label) "</text>\n"
     "  <rect x=\"90\" y=\"222\" width=\"240\" height=\"5\" rx=\"2.5\" fill=\"url(#rule)\"/>\n"
     "\n"
     title-svg
     "\n"
     "  <rect x=\"90\" y=\"" (number->string og-card-footer-rule-y)
     "\" width=\"420\" height=\"5\" rx=\"2.5\" fill=\"url(#rule)\"/>\n"
     "  <text class=\"foot\" x=\"90\" y=\"" (number->string og-card-footer-baseline)
     "\">Josep Bigorra (jjba23) · MIT License</text>\n"
     "</svg>\n")))

(define (og-card-parts path)
  (and (article-path-p path)
       (let* ((parts (filter (lambda (s) (not (string-empty? s)))
                             (string-split path #\/))))
         (and (>= (length parts) 4)
              (cons (list-ref parts 2) (list-ref parts 3))))))

(define (og-card-url path)
  (let ((parts (og-card-parts path)))
    (and parts
         (format #f "/~a/~a/~a.png" og-cards-directory (car parts) (cdr parts)))))

(define (og-card-file path extension)
  (let ((parts (og-card-parts path)))
    (and parts
         (string-append (project-root) "public/" og-cards-directory "/"
                        (car parts) "/" (cdr parts) "." extension))))

(define og-card-rasterizer-cache 'unknown)
(define og-cards-rasterised 0)
(define og-cards-up-to-date 0)
(define og-cards-without-rasterizer 0)

(define (og-card-rasterizer-program)
  (when (eq? og-card-rasterizer-cache 'unknown)
    (let ((path (getenv "PATH")))
      (set! og-card-rasterizer-cache
            (or (let loop ((dirs (if path (string-split path #\:) '())))
                  (if (null? dirs)
                      #f
                      (let ((candidate (string-append (car dirs) "/" og-rasterizer)))
                        (if (and (file-exists? candidate)
                                 (catch #t
                                   (lambda () (eq? (stat:type (stat candidate)) 'regular))
                                   (lambda args #f)))
                            candidate
                            (loop (cdr dirs))))))
                'missing))))
  (if (eq? og-card-rasterizer-cache 'missing)
      #f
      og-card-rasterizer-cache))

(define (og-card-rasterize svg png)
  (let ((program (og-card-rasterizer-program)))
    (and program
         (let ((status (system* program "--format" "png"
                                "--width" "1200" "--height" "630"
                                "--output" png svg)))
           (if (and (integer? status) (zero? status) (file-exists? png))
               (begin (set! og-cards-rasterised (+ og-cards-rasterised 1)) #t)
               (begin
                 (format (current-error-port)
                         "social card: ~a could not rasterise ~a~%"
                         program (basename svg))
                 #f))))))

(define (file-mtime path)
  (stat:mtime (stat path)))

(define* (og-card path title #:optional label)
  (let* ((parts (og-card-parts path))
         (svg (and parts (og-card-file path "svg")))
         (png (and parts (og-card-file path "png")))
         (url (and parts (og-card-url path))))
    (and parts
         (let* ((label (or label (section-label path) "journal"))
                (changed (write-file-if-changed svg (og-card-svg title label))))
           (cond
            ((and (not changed) (file-exists? png)
                  (>= (file-mtime png) (file-mtime svg)))
             (set! og-cards-up-to-date (+ og-cards-up-to-date 1))
             url)
            ((og-card-rasterize svg png) url)
            (else
             (set! og-cards-without-rasterizer (+ og-cards-without-rasterizer 1))
             #f))))))

(define (report-og-cards)
  (format (current-error-port)
          "social cards: ~a rasterised, ~a already current~a~%"
          og-cards-rasterised og-cards-up-to-date
          (if (> og-cards-without-rasterizer 0)
              (format #f ", ~a left to the site-wide card because ~a is not installed"
                      og-cards-without-rasterizer og-rasterizer)
              ".")))
