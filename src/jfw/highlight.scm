;;; jfw/highlight.scm --- tree-sitter syntax highlighting for code blocks

;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;; Each language a code block can name resolves to a tree-sitter grammar
;; (loaded from TREE_SITTER_GRAMMAR_PATH, installed by the grammar packages)
;; and a highlight query.  Captures are painted as `org-*' spans inside the
;; block's `<pre>', which is what the stylesheet colours.  A language with no
;; grammar or a block the parser cannot make sense of falls back to escaped
;; text, so highlighting can never fail a build.

(define-module (jfw highlight)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module ((ice-9 regex) #:select (string-match))
  #:use-module (oop goops)
  #:use-module (rnrs bytevectors)
  #:use-module (srfi srfi-1)
  #:use-module ((srfi srfi-13)
                #:select (string-concatenate string-downcase
                           string-prefix? string-suffix?))
  #:use-module (ts)
  #:use-module (jfw core)
  #:export (highlight-code))

;;; Capture classes and priorities

(define (capture-class name)
  "Return the CSS class for capture NAME, or #f when it stays plain."
  (let* ((parts (string-split name #\.))
         (head (car parts))
         (tail (and (pair? (cdr parts)) (cadr parts))))
    (cond
     ((string=? head "comment") "org-comment")
     ((or (string=? head "string")
          (string=? head "character")
          (string=? head "escape")) "org-string")
     ((string=? head "keyword") "org-keyword")
     ((or (string=? head "constant")
          (string=? head "number")) "org-constant")
     ((string=? head "builtin") "org-builtin")
     ((string=? head "function")
      (if (equal? tail "builtin") "org-builtin" "org-function"))
     ((string=? head "constructor") "org-function")
     ((string=? head "type")
      (if (equal? tail "builtin") "org-builtin" "org-type"))
     (else #f))))

(define (capture-priority name)
  "Earlier (smaller) priorities are painted first and lose overlaps."
  (let* ((parts (string-split name #\.))
         (head (car parts))
         (tail (and (pair? (cdr parts)) (cadr parts))))
    (cond
     ((string=? head "comment") 50)
     ((string=? head "escape") 45)
     ((string=? head "string") 40)
     ((string=? head "keyword") 30)
     ((or (string=? head "builtin") (equal? tail "builtin")) 25)
     (else 20))))

;;; Highlight queries
;;
;; Patterns are written as quoted s-expressions rather than query text so the
;; regexes read as Scheme strings.  Only node and token names the pinned
;; grammars have appear here; a query that names anything else is a syntax
;; error and disables that language, which the tests catch.

(define bash-query
  '(((comment) @comment)
    ((string) @string)
    ((raw_string) @string)
    ((number) @number)
    ((command_name) @function)
    (#("if" "then" "elif" "else" "fi" "for" "in" "do" "done" "while" "until"
       "case" "esac" "select" "function" "export" "unset") @keyword)
    ((word) @function.builtin
     (#:match? @function.builtin
              "^(echo|printf|cd|read|source|test|true|false|set|shift|exit|return|eval|exec|trap|wait|kill|jobs|command|type|grep|sed|awk|find|ls|cat|cp|mv|rm|mkdir|make|git|curl|chmod|ln|tar|cut|sort|uniq|head|tail|wc|tr|xargs|nix|guix|maak|guile|npm|node|sh|bash)$"))))

(define c-query
  '(((comment) @comment)
    ((string_literal) @string)
    ((system_lib_string) @string)
    ((char_literal) @string)
    ((number_literal) @number)
    ((null) @constant.builtin)
    ((true) @constant.builtin)
    ((false) @constant.builtin)
    ((primitive_type) @type)
    ((type_identifier) @type)
    ((sized_type_specifier) @type)
    (#("break" "case" "const" "continue" "default" "do" "else" "enum" "extern"
       "for" "if" "inline" "return" "sizeof" "static" "struct" "switch"
       "typedef" "union" "volatile" "while" "#define" "#elif" "#else"
       "#endif" "#if" "#ifdef" "#ifndef" "#include") @keyword)
    ((preproc_directive) @keyword)
    ((call_expression function: (identifier) @function))
    ((call_expression function: (field_expression field: (field_identifier) @function)))
    ((function_declarator declarator: (identifier) @function))
    ((identifier) @constant.builtin (#:match? @constant.builtin "^[A-Z][A-Z0-9_]+$"))))

(define css-query
  '(((comment) @comment)
    ((string_value) @string)
    ((color_value) @string)
    ((integer_value) @number)
    ((float_value) @number)
    ((property_name) @function)
    ((class_name) @function)
    ((id_name) @function)
    ((tag_name) @function)
    ((function_name) @function)
    ((unit) @type)
    ((at_keyword) @keyword)
    (#("@media" "@import" "@charset" "@namespace" "@supports" "@keyframes") @keyword)
    ((plain_value) @constant.builtin
     (#:match? @constant.builtin "^(inherit|initial|unset|none|auto|block|inline|flex|grid|solid|dashed|bold|italic|normal|absolute|relative|fixed|sticky|hidden|visible|center|left|right|top|bottom|pointer|transparent)$"))))

(define elisp-query
  '(((comment) @comment)
    ((string) @string)
    ((integer) @number)
    ((float) @number)
    ((char) @number)
    (#("nil" "t") @constant.builtin)
    (#("and" "catch" "cond" "condition-case" "defconst" "defvar" "function"
       "if" "interactive" "lambda" "let" "let*" "or" "prog1" "prog2" "progn"
       "quote" "save-current-buffer" "save-excursion" "save-restriction" "setq"
       "setq-default" "unwind-protect" "while" "defun" "defsubst" "defmacro")
     @keyword)
    ((function_definition name: (symbol) @function))
    ((macro_definition name: (symbol) @function))
    ((list #:anchor (symbol) @function))
    ((list #:anchor (symbol) @function.builtin
      (#:match? @function.builtin
               "^([-+*/<>=]|<=|>=|[0-9][+]|[0-9][-]|message|format|concat|mapcar|mapc|filter|seq-filter|append|reverse|length|car|cdr|cons|list|assoc|member|apply|funcall|error|signal|boundp|fboundp|symbol-name|intern|make-symbol|vector|make-vector|aref|aset|string-match|string=|eq|equal|not|null|current-buffer|point|goto-char|insert|buffer-substring|read|print|princ|prin1|add-hook|remove-hook|run-hooks|buffer-local-value|point-min|point-max|forward-line|re-search-forward|search-forward|replace-match|looking-at)$")))))

(define go-query
  '(((comment) @comment)
    ((interpreted_string_literal) @string)
    ((raw_string_literal) @string)
    ((rune_literal) @string)
    ((escape_sequence) @string)
    ((int_literal) @number)
    ((float_literal) @number)
    ((imaginary_literal) @number)
    ((true) @constant.builtin)
    ((false) @constant.builtin)
    ((nil) @constant.builtin)
    ((iota) @constant.builtin)
    (#("break" "case" "chan" "const" "continue" "default" "defer" "else"
       "fallthrough" "for" "func" "go" "goto" "if" "import" "interface" "map"
       "package" "range" "return" "select" "struct" "switch" "type" "var")
     @keyword)
    ((type_identifier) @type)
    ((function_declaration name: (identifier) @function))
    ((method_declaration name: (field_identifier) @function))
    ((call_expression function: (identifier) @function))
    ((call_expression
      function: (selector_expression field: (field_identifier) @function)))
    ((call_expression
      function: (identifier) @function.builtin
      (#:match? @function.builtin
               "^(append|cap|close|complex|copy|delete|imag|len|make|new|panic|print|println|real|recover)$")))))

(define groovy-query
  '(((comment) @comment)
    ((string) @string)
    ((number_literal) @number)
    ((boolean_literal) @constant.builtin)
    ((null) @constant.builtin)
    ((builtintype) @type)
    (#( (break) (continue)) @keyword)
    (#("as" "assert" "case" "catch" "class" "def" "default"
       "else" "extends" "finally" "for" "if" "import" "in" "instanceof"
       "new" "package" "return" "switch" "try" "while" "final" "private"
       "protected" "public" "static" "synchronized" "true" "false") @keyword)
    ((class_definition #:anchor (identifier) @type))
    ((function_definition #:anchor (identifier) @function))
    ((function_call function: (identifier) @function))
    ((function_call function: (dotted_identifier (identifier) @function)))))

(define haskell-query
  '(((comment) @comment)
    ((string) @string)
    ((char) @string)
    ((integer) @number)
    ((float) @number)
    ((con_unit) @constant.builtin)
    (#("if" "then" "else" "case" "of" "import" "qualified" "module" "let"
       "in" "class" "instance" "data" "newtype" "family" "type" "as"
       "hiding" "deriving" "via" "stock" "anyclass" "do" "mdo" "rec" "infix"
       "infixl" "infixr") @keyword)
    ((where) @keyword)
    ((pragma) @keyword)
    ((type) @type)
    ((type_variable) @type)
    ((constructor) @type)
    ((signature name: (variable) @type))
    ((function name: (variable) @function))
    ((exp_apply #:anchor (exp_name (variable) @function)))
    ((exp_infix (variable) @operator))
    ((operator) @operator)))

(define html-query
  '(((comment) @comment)
    ((tag_name) @keyword)
    ((attribute_name) @builtin)
    ((attribute_value) @string)
    ((quoted_attribute_value) @string)
    ((doctype) @keyword)))

(define kotlin-query
  '(((line_comment) @comment)
    ((multiline_comment) @comment)
    ((string_literal) @string)
    ((character_literal) @string)
    ((character_escape_seq) @string)
    ((real_literal) @number)
    ((integer_literal) @number)
    ((long_literal) @number)
    ((hex_literal) @number)
    ((bin_literal) @number)
    ((unsigned_literal) @number)
    ((boolean_literal) @constant.builtin)
    (#("val" "var" "enum" "class" "object" "interface" "fun" "if" "else"
       "when" "for" "do" "while" "try" "catch" "throw" "finally" "typealias"
       "return" "break" "continue" "package" "import" "is" "in" "as" "out"
       "private" "public" "protected" "internal" "override" "open" "abstract"
       "final" "lateinit" "suspend" "inline" "operator" "infix"
       "companion" "data" "sealed" "inner" "annotation") @keyword)
    ((type_identifier) @type)
    ((function_declaration #:anchor (simple_identifier) @function))
    ((call_expression #:anchor (simple_identifier) @function))
    ((call_expression
      (navigation_expression (navigation_suffix (simple_identifier) @function) #:anchor )))))

(define make-query
  '(((comment) @comment)
    ((string) @string)
    ((shell_text) @string)
    ((variable_assignment name: (word) @function))
    ((targets (word) @function))
    ((automatic_variable) @constant.builtin)
    ((variable_reference (word) @constant))
    (#("ifeq" "ifneq" "ifdef" "ifndef" "else" "endif" "if" "or" "and"
       "foreach" "define" "endef" "vpath" "undefine" "export" "unexport"
       "override" "private") @keyword)
    (#("include" "sinclude" "-include") @keyword)
    (#("subst" "patsubst" "strip" "findstring" "filter" "filter-out" "sort"
       "word" "words" "wordlist" "firstword" "lastword" "dir" "notdir"
       "suffix" "basename" "addsuffix" "addprefix" "join" "wildcard"
       "realpath" "abspath" "call" "eval" "file" "value" "shell") @function.builtin)
    (#("error" "warning" "info") @function.builtin)))

(define nix-query
  '(((comment) @comment)
    ((string_expression) @string)
    ((indented_string_expression) @string)
    ((escape_sequence) @string)
    ((dollar_escape) @string)
    ((integer_expression) @number)
    ((float_expression) @number)
    (#("if" "then" "else" "let" "inherit" "in" "rec" "with" "assert" "or")
     @keyword)
    ((identifier) @constant.builtin
     (#:match? @constant.builtin "^(builtins|false|null|true)$"))
    ((identifier) @function.builtin
     (#:match? @function.builtin
              "^(abort|baseNameOf|derivation|derivationStrict|dirOf|fetchGit|fetchMercurial|fetchTarball|fromTOML|import|isNull|map|placeholder|removeAttrs|scopedImport|throw|toString|__add|__sub|__mul|__div|__length|__head|__tail|__mapAttrs|__attrNames|__attrValues|__getAttr|__hasAttr|__concatLists|__concatMap|__concatStringsSep|__filter|__foldl|__sort|__readFile|__pathExists|__toJSON|__fromJSON|__typeOf|__isAttrs|__isBool|__isFloat|__isFunction|__isInt|__isList|__isPath|__isString|__split|__replaceStrings|__substring|__stringLength|__tryEval|__trace|__storeDir|__currentSystem|__nixVersion|__nixPath)$"))
    ((function_expression universal: (identifier) @function))
    ((formal name: (identifier) @function))
    ((select_expression attrpath: (attrpath (identifier) @function)))
    ((binary_expression operator: _ @operator))
    ((unary_expression operator: _ @operator))))

(define org-query
  '(((comment) @comment)
    ((headline (stars) @keyword (item) @function))
    ((directive (expr) @keyword))
    ((block (expr) @keyword))))

(define ruby-query
  '(((comment) @comment)
    ((string) @string)
    ((bare_string) @string)
    ((subshell) @string)
    ((heredoc_body) @string)
    ((integer) @number)
    ((float) @number)
    (#((nil) (true) (false)) @constant.builtin)
    (#("alias" "and" "begin" "break" "case" "class" "def" "do" "else"
       "elsif" "end" "ensure" "for" "if" "in" "module" "next" "or" "rescue"
       "retry" "return" "then" "unless" "until" "when" "while" "yield"
       "defined?") @keyword)
    ((constant) @type)
    ((method name: (identifier) @function))
    ((singleton_method name: (identifier) @function))
    ((call method: (identifier) @function))
    ((identifier) @constant.builtin (#:match? @constant.builtin "^__(FILE|LINE|ENCODING)__$"))))

(define scala-query
  '(((comment) @comment)
    ((string) @string)
    ((character_literal) @string)
    ((integer_literal) @number)
    ((floating_point_literal) @number)
    (#("abstract" "case" "catch" "class" "def" "do" "else" "extends" "final"
       "finally" "for" "if" "implicit" "import" "lazy" "match"
       "new" "object" "override" "package" "private" "protected" "return"
       "sealed" "this" "throw" "trait" "try" "type" "val" "var"
       "while" "with" "yield" "true" "false" "given" "using" "then"
       "enum" "export" "extension" "opaque" "inline" "transparent" "derives")
     @keyword)
    ((type_identifier) @type)
    ((class_definition name: (type_identifier) @type))
    ((object_definition name: (identifier) @type))
    ((function_definition name: (identifier) @function))
    ((call_expression function: (identifier) @function))
    ((call_expression function: (field_expression field: (identifier) @function)))))

(define scheme-query
  '(((comment) @comment)
    ((string) @string)
    ((character) @string)
    ((boolean) @constant.builtin)
    ((number) @number)
    ((list #:anchor (symbol) @function))
    ((list #:anchor (symbol) @keyword
      (#:match? @keyword
               "^(define|define-syntax|define-record-type|define-module|define-public|lambda|let|let[*]|letrec|letrec[*]|let-values|let[*]-values|let-syntax|letrec-syntax|syntax-rules|if|cond|else|case|=>|begin|do|set!|quote|quasiquote|unquote|unquote-splicing|and|or|when|unless|delay|guard|library|export|import|rename|only|except|prefix|assert|identifier-syntax|parameterize|dynamic-wind|with-exception-handler|call/cc|call-with-current-continuation)$")))
    ((list #:anchor (symbol) @function.builtin
      (#:match? @function.builtin
               "^(car|cdr|cons|list|list[*]|map|for-each|filter|filter-map|fold|fold-left|fold-right|apply|append|reverse|length|list-ref|list-tail|assoc|assq|assv|memq|memv|member|null[?]|pair[?]|list[?]|symbol[?]|string[?]|number[?]|integer[?]|boolean[?]|procedure[?]|vector[?]|char[?]|eq[?]|eqv[?]|equal[?]|not|zero[?]|even[?]|odd[?]|display|write|newline|read|format|error|raise|string-append|string-length|string-ref|substring|string->list|list->string|string->number|number->string|string-split|string-join|string-prefix[?]|string-suffix[?]|string-contains|string-downcase|string-upcase|vector|make-vector|vector-ref|vector-set!|vector->list|list->vector|values|call-with-values|call-with-input-file|call-with-output-file|caar|cadr|cdar|cddr|caddr|open-input-file|open-output-file|close-port|make-string|string-map|string-for-each|symbol->string|string->symbol|char->integer|integer->char|quotient|remainder|modulo|expt|sqrt|abs|min|max|delete|remove|any|every|find|sort|iota|make-hash-table|hash-ref|hash-set!|assoc-ref|cons[*]|void|[-+*/<>=]|<=|>=)$")))))

(define sql-query
  '(((comment) @comment)
    ((literal) @string)
    ((literal) @number (#:match? @number "^[-+]?[0-9]+$"))
    ((object_reference name: (identifier) @function))
    ((field name: (identifier) @function))
    (#((keyword_select) (keyword_from) (keyword_where) (keyword_insert)
       (keyword_into) (keyword_values) (keyword_update) (keyword_set)
       (keyword_delete) (keyword_create) (keyword_table) (keyword_database)
       (keyword_user) (keyword_role)
       (keyword_with) (keyword_encrypted) (keyword_password) (keyword_to)
       (keyword_on) (keyword_join) (keyword_left) (keyword_right)
       (keyword_inner) (keyword_outer) (keyword_group) (keyword_by)
       (keyword_order) (keyword_limit) (keyword_offset) (keyword_as)
       (keyword_and) (keyword_or) (keyword_not) (keyword_null)
       (keyword_true) (keyword_false) (keyword_distinct) (keyword_having)
       (keyword_union) (keyword_all) (keyword_index) (keyword_view)
       (keyword_primary) (keyword_key) (keyword_default) (keyword_constraint)
       (keyword_unique) (keyword_check) (keyword_references)
       (keyword_foreign) (keyword_if) (keyword_exists) (keyword_begin)
       (keyword_commit) (keyword_rollback) (keyword_transaction)
       (keyword_alter) (keyword_add) (keyword_column) (keyword_text)
       (keyword_int) (keyword_boolean) (keyword_varchar) (keyword_char)
       (keyword_date) (keyword_time) (keyword_timestamp) (keyword_numeric)
       (keyword_real) (keyword_float) (keyword_double) (keyword_decimal)
       (keyword_drop) (keyword_truncate) (keyword_replace) (keyword_using)
       (keyword_returning) (keyword_case) (keyword_when) (keyword_then)
       (keyword_else) (keyword_end) (keyword_asc) (keyword_desc)
       (keyword_in) (keyword_is) (keyword_like) (keyword_between)
       (keyword_any) (keyword_some) (keyword_except) (keyword_intersect))
     @keyword)))

(define yaml-query
  '(((comment) @comment)
    ((double_quote_scalar) @string)
    ((single_quote_scalar) @string)
    ((block_scalar) @string)
    ((integer_scalar) @number)
    ((float_scalar) @number)
    ((boolean_scalar) @constant.builtin)
    ((null_scalar) @constant.builtin)
    ((anchor_name) @type)
    ((alias_name) @type)
    ((tag) @type)
    ((block_mapping_pair
      key: (flow_node (plain_scalar (string_scalar) @function))))
    ((block_mapping_pair key: (flow_node (double_quote_scalar) @string)))
    ((block_mapping_pair key: (flow_node (single_quote_scalar) @string)))
    ((yaml_directive) @keyword)
    ((tag_directive) @keyword)
    ((reserved_directive) @keyword)))

;;; Grammar lookup

(define language-aliases
  '(("sh" . "bash") ("shell" . "bash") ("bash" . "bash")
    ("scheme" . "scheme") ("guile" . "scheme")
    ("c" . "c")
    ("css" . "css")
    ("emacs-lisp" . "elisp") ("elisp" . "elisp")
    ("go" . "go")
    ("groovy" . "groovy") ("gradle" . "groovy")
    ("haskell" . "haskell")
    ("html" . "html")
    ("kotlin" . "kotlin")
    ("make" . "make") ("makefile" . "make")
    ("nix" . "nix")
    ("org" . "org")
    ("ruby" . "ruby")
    ("scala" . "scala") ("scala-ts" . "scala")
    ("sql" . "sql")
    ("yaml" . "yaml")))

(define grammar-queries
  (list (cons "bash" bash-query)
        (cons "c" c-query)
        (cons "css" css-query)
        (cons "elisp" elisp-query)
        (cons "go" go-query)
        (cons "groovy" groovy-query)
        (cons "haskell" haskell-query)
        (cons "html" html-query)
        (cons "kotlin" kotlin-query)
        (cons "make" make-query)
        (cons "nix" nix-query)
        (cons "org" org-query)
        (cons "ruby" ruby-query)
        (cons "scala" scala-query)
        (cons "scheme" scheme-query)
        (cons "sql" sql-query)
        (cons "yaml" yaml-query)))

;; Parsers and compiled queries are kept per language: a page of code blocks
;; in one language parses dozens of snippets through the same objects.
(define language-cache (make-hash-table))

(define (language-symbol name)
  (string-append "tree_sitter_"
                 (string-map (lambda (c) (if (char=? c #\-) #\_ c))
                             name)))

(define (load-language name)
  "Return (PARSER . QUERY) for grammar NAME, or #f when it cannot load."
  (let ((query-source (let ((pair (assoc name grammar-queries)))
                        (and pair (cdr pair)))))
    (and query-source
         (catch #t
           (lambda ()
             (let* ((language (get-ts-language-from-file
                               (string-append "libtree-sitter-" name)
                               (language-symbol name)))
                    (query (apply ts-query-new language query-source))
                    (parser (make <ts-parser> #:language language)))
               (cons parser query)))
           (lambda args #f)))))

(define (cached-language name)
  (let ((hit (hash-ref language-cache name)))
    (cond
     ((eq? hit 'missing) #f)
     (hit hit)
     (else
      (let ((loaded (load-language name)))
        (hash-set! language-cache name (or loaded 'missing))
        loaded)))))

;;; Query predicates

(define (normalize-captures query captures)
  "Replace capture indexes with their names, keeping the node."
  (map (lambda (capture)
         (cons (car capture)
               (ts-query-capture-name-for-id query (cdr capture))))
       captures))

(define (predicate-value source named-captures step)
  (if (eq? (car step) 'capture)
      (let* ((name (cdr step))
             (hit (find (lambda (capture) (string=? (cdr capture) name))
                        named-captures)))
        (and hit
             (let ((node (car hit)))
               (substring-utf8 source
                               (ts-node-start-byte node)
                               (ts-node-end-byte node)))))
      (cdr step)))

(define (predicate-holds? source named-captures steps)
  "Evaluate one tree-sitter predicate; an unknown one passes."
  (let* ((head (car steps))
         (name (if (eq? (car head) 'string) (cdr head) ""))
         (args (cdr steps))
         (op (if (string-suffix? "?" name)
                 (substring name 0 (- (string-length name) 1))
                 name))
         (first (and (pair? args) (predicate-value source named-captures (car args))))
         (second (and (pair? args) (pair? (cdr args))
                      (predicate-value source named-captures (cadr args)))))
    (define (regex-match? pattern text)
      (and text
           (catch #t
             (lambda () (and (string-match pattern text) #t))
             (lambda args #f))))
    (cond
     ((string=? op "match") (and first second (regex-match? second first)))
     ((string=? op "not-match") (not (and first second (regex-match? second first))))
     ((string=? op "eq") (and first second (string=? first second)))
     ((string=? op "not-eq") (not (and first second (string=? first second))))
     ((string=? op "any-of")
      (let ((values (map (lambda (step) (predicate-value source named-captures step))
                         args)))
        (and (pair? values)
             (member (car values) (cdr values))
             #t)))
     ((string=? op "not-any-of")
      (let ((values (map (lambda (step) (predicate-value source named-captures step))
                         args)))
        (not (and (pair? values) (member (car values) (cdr values))))))
     (else #t))))

(define (match-allowed? query source captures pattern)
  "Return #t when every predicate of PATTERN holds for this match."
  (let ((predicates (ts-query-predicates-for-pattern query pattern)))
    (if (null? predicates)
        #t
        (let ((named (normalize-captures query captures)))
          (every (lambda (steps) (predicate-holds? source named steps))
                 predicates)))))

;;; Spans: byte offsets in, character ranges out

(define (utf8-char-length c)
  (let ((n (char->integer c)))
    (cond ((< n 128) 1)
          ((< n 2048) 2)
          ((< n 65536) 3)
          (else 4))))

(define (byte->char-table source)
  "Return a vector mapping each byte offset in SOURCE to a character index."
  (let* ((total (string-length source))
         (nbytes (bytevector-length (string->utf8 source)))
         (table (make-vector (+ nbytes 1) 0)))
    (let loop ((i 0) (byte 0))
      (if (>= i total)
          (vector-set! table byte i)
          (let* ((c (string-ref source i))
                 (width (utf8-char-length c)))
            (do ((k 0 (+ k 1))) ((>= k width))
              (vector-set! table (+ byte k) i))
            (loop (+ i 1) (+ byte width)))))
    table))

(define (capture-span source table query capture)
  (let* ((node (car capture))
         (name (ts-query-capture-name-for-id query (cdr capture)))
         (class (capture-class name)))
    (and class
         (let ((start (vector-ref table (ts-node-start-byte node)))
               (end (vector-ref table (ts-node-end-byte node))))
           (and (< start end)
                (list start end class (capture-priority name)))))))

(define (collect-spans query root source table)
  (let ((cursor (ts-query-cursor-new)))
    (ts-query-cursor-exec cursor query root)
    (let loop ((spans '()))
      (let ((match (ts-query-cursor-next-match cursor)))
        (if (not match)
            spans
            (let ((captures (ts-query-match-captures match))
                  (pattern (ts-query-match-pattern-index match)))
              (if (match-allowed? query source captures pattern)
                  (loop (append (filter-map
                                 (lambda (capture)
                                   (capture-span source table query capture))
                                 captures)
                                spans))
                  (loop spans))))))))

;;; Rendering

(define (render-spans source spans)
  "Return SOURCE as HTML with each span painted in its capture's class."
  (let* ((length (string-length source))
         (classes (make-vector length #f))
         (ordered (sort spans
                        (lambda (a b)
                          (let ((pa (cadddr a)) (pb (cadddr b)))
                            (or (< pa pb)
                                (and (= pa pb)
                                     (> (- (cadr a) (car a))
                                        (- (cadr b) (car b))))))))))
    (for-each
     (lambda (span)
       (let ((start (car span)) (end (cadr span)) (class (caddr span)))
         (do ((i start (+ i 1))) ((>= i end))
           (vector-set! classes i class))))
     ordered)
    (let loop ((i 0) (pieces '()))
      (if (>= i length)
          (string-concatenate (reverse pieces))
          (let* ((class (vector-ref classes i))
                 (end (let scan ((k (+ i 1)))
                        (if (and (< k length)
                                 (eq? (vector-ref classes k) class))
                            (scan (+ k 1))
                            k)))
                 (chunk (escape-html (substring source i end))))
            (loop end
                  (cons (if class
                            (format #f "<span class=\"~a\">~a</span>" class chunk)
                            chunk)
                        pieces)))))))

(define (highlight-body language code)
  "Return CODE highlighted with LANGUAGE's grammar, or #f."
  (let* ((entry (assoc (string-downcase (or language "")) language-aliases))
         (spec (and entry (cached-language (cdr entry)))))
    (and spec
         (catch #t
           (lambda ()
             (let* ((parser (car spec))
                    (query (cdr spec))
                    (tree (ts-parser-parse-string parser #f code))
                    (root (ts-tree-root-node tree))
                    (table (byte->char-table code))
                    (spans (collect-spans query root code table)))
               (render-spans code spans)))
           (lambda args #f)))))

(define (highlight-code language code)
  "Return CODE as HTML with tree-sitter spans for LANGUAGE, or escaped text."
  (let ((code (or code "")))
    (or (and (not (string-empty? code))
             (highlight-body language code))
        (escape-html code))))
