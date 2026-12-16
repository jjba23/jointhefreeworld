;;; jfw/export.scm --- page template and Org page export

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw export)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 regex)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13) #:select (string-join string-prefix? string-suffix? string-contains))
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:use-module (jfw ui)
  #:use-module (jfw blog)
  #:use-module (jfw jsonld)
  #:use-module (jfw cards)
  #:use-module (jfw radar)
  #:use-module (jfw org)
  #:export (generate-page export-org-page reading-time-excluded-titles
            reading-time-excluded?))

(define default-og-image og-image)

(define reading-time-excluded-titles
  '("Joe's web-site 🌍 Join the Free World"
    "Joe's Blog 📰"
    "Docs 📑 - jointhefreeworld.org"
    "Joe's Portfolio"
    "Lisps" "Emacs" "Haskell" "GNU/Linux"
    "Dev" "CI/CD" "Go" "FreeBSD" "Personal"))

(define (reading-time-excluded? title)
  (and title (member title reading-time-excluded-titles) #t))

(define (nonempty value)
  (and value (not (string-empty? value)) value))

(define (attr-text text)
  (escape-html (or text "")))

(define (meta-name name content)
  (format #f "<meta name=\"~a\" content=\"~a\">" (attr-text name) (attr-text content)))

(define (meta-property property content)
  (format #f "<meta property=\"~a\" content=\"~a\">" (attr-text property) (attr-text content)))

(define (link-tag rel href)
  (format #f "<link rel=\"~a\" href=\"~a\">" (attr-text rel) (attr-text href)))

(define (alist-keyword alist key)
  (let ((pair (assq key alist)))
    (and pair (cdr pair))))

(define (page-head html-head-parts)
  (apply string-append html-head-parts))

(define* (generate-page title content
                        #:key
                        (file #f)
                        (path #f)
                        (date #f)
                        (publish-date #f)
                        (description #f)
                        (content-reading-time #f)
                        (exclude-content-reading-time #f)
                        (share-image #f)
                        (share-image-alt #f)
                        (exclude-header #f)
                        (exclude-footer #f)
                        (head-extra "")
                        (pre-content "")
                        (redirect #f)
                        (canonical #f)
                        (robots #f)
                        (og-image #f)
                        (keywords #f)
                        (video #f)
                        (scripts #f)
                        (modified #f))
  "Return the complete HTML document for a page."
  (let* ((path (or path (if file (file-page-path file) "/")))
         (index-p (if file (page-index-p file) (string=? path "/")))
         (redirect (nonempty (or redirect (and file (org-keyword file "redirect")))))
         (canonical (absolute-url
                     (or (nonempty canonical)
                         (and file (nonempty (org-keyword file "canonical")))
                         redirect path)))
         (description-input (or description
                                (and file (org-keyword file "description"))))
         (description-text (page-description description-input content path))
         (plain-title (plain-text (or title "")))
         (date (or date (and file (org-keyword file "date"))))
         (iso (and date (iso-date date)))
         (publish-date (or publish-date (and date (display-date date))))
         (modified (or modified (and file (git-file-date file))))
         (keywords (or keywords
                       (and file (article-keyword-list file))
                       '()))
         (section (section-label path))
         (og-type (if (article-path-p path) "article" "website"))
         (og-image-keyword (and file (nonempty (org-keyword file "og_image"))))
         (share-card (absolute-url
                      (or og-image-keyword share-image default-og-image)))
         (share-alt (or share-image-alt og-image-alt))
         (robots (or (nonempty robots)
                     (and file (nonempty (org-keyword file "robots")))
                     (if redirect robots-stub robots-indexable)))
         (video (nonempty (or video (and file (org-keyword file "video")))))
         (scripts (or scripts (and file (org-keyword file "scripts"))))
         (json (json-ld #:title plain-title
                        #:description description-text
                        #:url canonical
                        #:path path
                        #:index-p index-p
                        #:image share-card
                        #:published iso
                        #:modified modified
                        #:keywords (and (pair? keywords) keywords)
                        #:section section))
         (rail (page-rail content))
         (title-tag (if (string=? path "/")
                        site-title
                        (string-append (or title "") " - jointhefreeworld")))
         (meta-reading (and (not exclude-content-reading-time)
                            content-reading-time))
         (header (if exclude-header "" (site-header-html path)))
         (footer (if exclude-footer "" (site-footer-html)))
         (article-meta
          (if (string=? og-type "article")
              (string-append
               (if iso
                   (meta-property "article:published_time" iso)
                   "")
               (if modified
                   (meta-property "article:modified_time" modified)
                   "")
               (meta-property "article:author" "Josep Bigorra")
               (if section
                   (meta-property "article:section" section)
                   "")
               (apply string-append
                      (map (lambda (tag)
                             (meta-property "article:tag" tag))
                           keywords)))
              ""))
         (keywords-meta
          (if (and keywords (pair? keywords))
              (meta-name "keywords" (string-join keywords ", "))
              ""))
         (redirect-meta
          (if redirect
              (format #f "<meta http-equiv=\"refresh\" content=\"0; url=~a\">"
                      (attr-text redirect))
              "")))
    (string-append
     "\n<!DOCTYPE html>\n"
     "<html lang=\"en\">\n<head>\n"
     "<meta charset=\"utf-8\">\n"
     (format #f "<script>~a</script>\n" theme-init-script)
     (meta-name "author" "Josep Bigorra - jointhefreeworld")
     (meta-name "viewport" "width=device-width, initial-scale=1, shrink-to-fit=no")
     (meta-name "description" description-text)
     (meta-name "robots" robots)
     (theme-color-metas)
     keywords-meta
     (link-tag "canonical" canonical)
     redirect-meta
     (meta-property "og:site_name" "jointhefreeworld")
     (meta-property "og:type" og-type)
     (meta-property "og:title" plain-title)
     (meta-property "og:description" description-text)
     (meta-property "og:url" canonical)
     (meta-property "og:locale" "en")
     (meta-property "og:image" share-card)
     (meta-property "og:image:secure_url" share-card)
     (meta-property "og:image:type" "image/png")
     (meta-property "og:image:width" og-image-width)
     (meta-property "og:image:height" og-image-height)
     (meta-property "og:image:alt" share-alt)
     article-meta
     (meta-name "twitter:card" "summary_large_image")
     (meta-name "twitter:title" plain-title)
     (meta-name "twitter:description" description-text)
     (meta-name "twitter:image" share-card)
     (meta-name "twitter:image:alt" share-alt)
     (font-preloads)
     "<link rel=\"icon\" type=\"image/png\" href=\"/static/img/favicon.png\">"
     "<link rel=\"alternate\" type=\"application/rss+xml\" title=\"Jointhefreeworld News Feed\" href=\"/rss.xml\">"
     (format #f "<script type=\"speculationrules\">~a</script>\n" speculation-rules)
     "<script src=\"/static/js/symbanta.js\" type=\"module\"></script>"
     "<script src=\"/static/js/site.js\" type=\"module\"></script>"
     (format #f "<link rel=\"stylesheet\" href=\"~a/static/css/jointhefreeworld.css\">\n"
             (attr-text (site-url)))
     (if (and head-extra (not (string-empty? head-extra)))
         (string-append head-extra "\n")
         "")
     (if (and scripts (not (string-empty? scripts)))
         (string-append (page-scripts scripts) "\n")
         "")
     (format #f "<title>~a</title>\n" (attr-text title-tag))
     (format #f "<script type=\"application/ld+json\">~a</script>\n"
             (json-ld-script json))
     "</head>\n<body>\n"
     "<div class=\"jfw-top-anchor\" id=\"top\" aria-hidden=\"true\"></div>\n"
     "<a class=\"jfw-skip-link\" href=\"#content\">skip to the content</a>\n"
     "<div class=\"jfw-progress\" data-jfw-progress=\"true\" aria-hidden=\"true\"></div>\n"
     header
     "\n<main class=\"page\">\n"
     "<div class=\"page-hero\">\n"
     (format #f "<p class=\"page-kicker\">~a</p>\n" (attr-text (page-kicker path)))
     (format #f "<h1 class=\"site-post-title\">~a</h1>\n" (attr-text title))
     (page-meta-html publish-date iso meta-reading)
     "\n</div>\n"
     (if video (embed-video video) "")
     (or pre-content "")
     (format #f "<div class=\"~a\">\n"
             (if rail "page-body has-rail" "page-body"))
     "<div id=\"content\" class=\"content\" tabindex=\"-1\">"
     (or content "")
     "</div>\n"
     (or rail "")
     "\n</div>\n</main>\n"
     footer
     "\n</body>\n</html>\n")))

(define (special-callback-for file path)
  (lambda (type arg inner)
    (cond
     ((string=? type "listing") (or (listing-html arg path) ""))
     ((string=? type "radar") (radar-html #:file file))
     (else
      (format #f "<div class=\"~a\">~a</div>"
              (escape-html type)
              (render-org-fragment inner))))))

(define* (export-org-page file #:key (write? #t))
  "Build the complete HTML for FILE and write it to its public path.
Return an alist with file, path, output, html and title."
  (let* ((path (file-page-path file))
         (title-raw (or (org-keyword file "title")
                        (humanize (basename (file-page-path file)))))
         (title (plain-text title-raw))
         (body (org-file->body-html
                file #:special-callback (special-callback-for file path)))
         (chrome (or (article-chrome-html path) ""))
         (content (string-append body chrome))
         (plain-title (plain-text title-raw))
         (date (org-keyword file "date"))
         (reading-time (estimate-reading-time body))
         (label (or (nonempty (org-keyword file "og_label"))
                    (section-label path)))
         (card (og-card path plain-title label))
         (alt (and card (format #f "Sharing card: ~a — ~a on jointhefreeworld.org"
                                plain-title (or label "jointhefreeworld"))))
         (html (generate-page title content
                              #:file file
                              #:path path
                              #:date date
                              #:content-reading-time reading-time
                              #:exclude-content-reading-time
                              (reading-time-excluded? title-raw)
                              #:share-image card
                              #:share-image-alt alt))
         (out (publish-path file)))
    (when write?
      (write-file-if-changed out html))
    (list (cons 'file file)
          (cons 'url path)
          (cons 'output out)
          (cons 'html html)
          (cons 'title title-raw))))
