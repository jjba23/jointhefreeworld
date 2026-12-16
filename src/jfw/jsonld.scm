;;; jfw/jsonld.scm --- structured data for each page

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (jfw jsonld)
  #:declarative? #t
  #:use-module (json)
  #:use-module (srfi srfi-1)
  #:use-module (jfw core)
  #:use-module (jfw pages)
  #:export (json-ld-script json-ld))

(define (json-ld-script json)
  "Escape < so a title cannot close the inline script element."
  (and json (string-regexp-replace "<" json "\\u003c")))

(define (positioned-items steps)
  (list->vector
   (let loop ((ls steps) (pos 1) (out '()))
     (if (null? ls)
         (reverse out)
         (let* ((step (car ls)) (label (car step)) (url (cdr step)))
           (loop (cdr ls) (+ pos 1)
                 (cons (if url
                           (list (cons "@type" "ListItem")
                                 (cons "position" pos)
                                 (cons "name" label)
                                 (cons "item" (absolute-url url)))
                           (list (cons "@type" "ListItem")
                                 (cons "position" pos)
                                 (cons "name" label)))
                       out)))))))

(define* (json-ld #:key title description url path index-p image
                       published modified keywords section)
  "Return a JSON-LD document describing the page."
  (let* ((site (string-append (site-url) "/"))
         (person
          (list (cons "@type" "Person")
                (cons "@id" (string-append site "#person"))
                (cons "name" "Josep Bigorra")
                (cons "alternateName" "jjba23")
                (cons "email" "mailto:jjbigorra@gmail.com")
                (cons "url" site)
                (cons "sameAs"
                      (list->vector
                       '("https://github.com/jjba23"
                         "https://www.linkedin.com/in/josepjba/"
                         "https://www.youtube.com/channel/UCdIkk-5jPA2HaAEB5a5X6XA")))))
         (website
          (list (cons "@type" "WebSite")
                (cons "@id" (string-append site "#website"))
                (cons "url" site)
                (cons "name" "jointhefreeworld")
                (cons "description" default-description)
                (cons "inLanguage" "en")
                (cons "publisher" (list (cons "@id" (string-append site "#person"))))))
         (image-node
          (list (cons "@type" "ImageObject")
                (cons "url" image)
                (cons "width" (string->number og-image-width))
                (cons "height" (string->number og-image-height))))
         (author-ref (list (cons "@id" (string-append site "#person"))))
         (site-ref (list (cons "@id" (string-append site "#website"))))
         (page-node
          (if (article-path-p path)
              (append
               (list (cons "@type" "BlogPosting")
                     (cons "@id" (string-append url "#article"))
                     (cons "headline" title)
                     (cons "description" description)
                     (cons "url" url)
                     (cons "mainEntityOfPage"
                           (list (cons "@type" "WebPage")
                                 (cons "@id" url)))
                     (cons "image" image-node)
                     (cons "inLanguage" "en")
                     (cons "author" author-ref)
                     (cons "publisher" author-ref)
                     (cons "isPartOf" site-ref))
                (if section (list (cons "articleSection" section)) '())
                (if published (list (cons "datePublished" published)) '())
                (if modified (list (cons "dateModified" modified)) '())
                (if keywords (list (cons "keywords" (if (vector? keywords) keywords (list->vector keywords)))) '()))
              (list (cons "@type" "WebPage")
                    (cons "@id" (string-append url "#webpage"))
                    (cons "url" url)
                    (cons "name" title)
                    (cons "description" description)
                    (cons "inLanguage" "en")
                    (cons "primaryImageOfPage" image-node)
                    (cons "isPartOf" site-ref))))
         (breadcrumb
          (list (cons "@type" "BreadcrumbList")
                (cons "itemListElement"
                      (positioned-items (breadcrumb-steps path title index-p))))))
    (scm->json-string
     (list (cons "@context" "https://schema.org")
           (cons "@graph"
                 (list->vector (list website person page-node breadcrumb)))))))
