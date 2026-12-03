;;; src/tools.lisp
;;; ABOUTME: MCP tool definitions for CL REPL (registers on cl-mcp server)

(in-package #:cl-mcp-server.tools)

;;; Bound rather than inlined: as literals these exceed 80 columns, and the
;;; ~ line-continuation that would fix that is not interpreted inside a
;;; string passed as a ~A argument -- it printed a literal tilde once.
;;; defparameter, not defconstant: string constants are not EQL on reload.
(defparameter *armed-note*
  "This target is ARMED: mutation is permitted.")
(defparameter *read-only-note*
  "Mutating and lifecycle forms will be refused.")

(defun %connect-mode-refusal (mode)
  "Why remote-connect will not register a target in MODE."
  (format nil "Refused: mode ~S. Targets connect in read mode; remote-arm ~
permits more on an allowlisted, pinned target.~:[~; Observe mode was ~
retired: it permitted nothing, not even this tool's reachability check ~
(GH #14).~]"
          mode (equal mode "observe")))

(defun %probe-new-target (name host port mode)
  "remote-connect's answer once NAME is registered: is it reachable?"
  (let ((probe (cl-mcp-server.remote:remote-eval
                name "(lisp-implementation-version)")))
    (if (getf probe :ok)
        (values
         (format nil "Target ~A registered: ~A:~D, ~(~A~) mode.~%~
Reachable; remote SBCL ~A.~%~%~A"
                 name host port mode (getf probe :result)
                 (if (cl-mcp-server.remote:target-armed-p
                      (cl-mcp-server.remote::find-target name))
                     *armed-note*
                     *read-only-note*))
         nil)
        (values (format nil "Target ~A registered but NOT reachable:~%  ~A"
                        name (getf probe :error))
                t))))

;;; ==========================================================================
;;; Tool Definitions
;;; ==========================================================================

(defun string-to-keyword (string valid-keywords)
  "Convert STRING to a keyword if it matches one of VALID-KEYWORDS.
Returns the matching keyword or nil. Comparison is case-insensitive."
  (find string valid-keywords
        :test #'string-equal
        :key #'symbol-name))

(defun define-builtin-tools (server session)
  "Register the built-in REPL tools on SERVER, closing over SESSION."

  ;; ========================================================================
  ;; Usage Guide - Call first to understand best practices
  ;; ========================================================================

  (cl-mcp:register-tool server "get-usage-guide"
   :description (format nil "Get the recommended workflow guide for using ~
                            this Lisp MCP server effectively. RECOMMENDED: ~
                            Call this when starting a new session to learn ~
                            best practices for incremental development, ~
                            syntax validation, and effective tool usage.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (get-usage-guide-content)))

  ;; evaluate-lisp: Evaluate Common Lisp code with enhanced feedback
  (cl-mcp:register-tool server "evaluate-lisp"
   :description (format nil "Evaluate Common Lisp code in the current ~
                            session. The code is evaluated in sequence and ~
                            the result of the last form is returned. Output ~
                            to *standard-output* is captured.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to evaluate")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . "Package context for evaluation (default: CL-USER)")))
                 ("capture-time"
                  . (("type" . "boolean")
                     ("description" .
                      "Include timing information in result"))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (pkg (cdr (assoc "package" args :test #'string=)))
                     (capture-time (cdr (assoc "capture-time" args :test
                                         #'string=)))
                     (result (evaluate-code code :package pkg :capture-time
                              capture-time)))
                ;; Track definitions in the session
                (when (and session (result-definitions result))
                  (setf (session-definitions session)
                        (append (result-definitions result)
                                (session-definitions session))))
                ;; Store the structured error for later inspection.
                (when (and session (result-structured-error result))
                  (setf (session-last-error session) (result-structured-error
                                                      result)))
                ;; Report tool-domain failure via MCP isError so clients can
                ;; distinguish a signalled condition from a successful eval.
                (values (format-result result)
                        (not (result-success-p result))))))

  ;; list-definitions: List definitions in the current session
  (cl-mcp:register-tool server "list-definitions"
   :description (format nil "List all definitions (functions, variables, ~
                            macros) in the current session.")
   :schema `(("type" . "object")
             ("properties"
              . (("type"
                  . (("type" . "string")
                     ("description"
                      . "Optional filter: function, variable, or macro")
                     ("enum" . ("function" "variable" "macro")))))))
   :handler (lambda (args)
              (let ((type-filter (cdr (assoc "type" args :test #'string=))))
                (format-definitions session
                                    :type (when type-filter
                                            (string-to-keyword type-filter
                                             '(:function :variable :macro)))))))

  ;; reset-session: Reset the session to a fresh state
  (cl-mcp:register-tool server "reset-session"
   :description (format nil "Reset the session to a fresh state, clearing all ~
                            definitions and loaded systems.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (cl-mcp-server.session:reset-session session)
              "Session reset successfully."))

  ;; load-system: Load an ASDF system
  (cl-mcp:register-tool server "load-system"
   :description (format nil "Load an ASDF system by name. The system must be ~
                            findable by ASDF.")
   :schema `(("type" . "object")
             ("required" . ("system-name"))
             ("properties"
              . (("system-name"
                  . (("type" . "string")
                     ("description" . "Name of the ASDF system to load"))))))
   :handler (lambda (args)
              (let ((system-name (cdr (assoc "system-name" args :test
                                       #'string=))))
                (handler-case
                    (progn
                      (asdf:load-system system-name)
                      (push system-name (session-loaded-systems session))
                      (format nil "System ~a loaded successfully." system-name))
                  (error (c)
                    (format nil "Error loading system ~a: ~a" system-name
                     c))))))

  ;; configure-limits: Configure evaluation safety limits
  (cl-mcp:register-tool server "configure-limits"
   :description (format nil "Configure evaluation safety limits. Returns ~
                            current configuration after any changes.")
   :schema `(("type" . "object")
             ("properties"
              . (("timeout"
                  . (("type" . "integer")
                     ("description"
                      . ,(format nil "Evaluation timeout in seconds (default: ~
                                     30). Set to 0 to disable (not ~
                                     recommended)."))))
                 ("max-output"
                  . (("type" . "integer")
                     ("description"
                      . ,(format nil "Maximum output characters to capture ~
                                     (default: 100000)"))))
                 ("max-value"
                  . (("type" . "integer")
                     ("description"
                      . ,(format nil "Maximum characters of a single printed ~
                                     return value before it is truncated ~
                                     (default: 2000)")))))))
   :handler (lambda (args)
              (let ((timeout (cdr (assoc "timeout" args :test #'string=)))
                    (max-output (cdr (assoc "max-output" args :test
                                      #'string=)))
                    (max-value (cdr (assoc "max-value" args :test
                                     #'string=))))
                ;; Apply changes if provided
                (when timeout
                  (setf cl-mcp-server.evaluator:*evaluation-timeout*
                        (if (zerop timeout) nil timeout)))
                (when max-output
                  (setf cl-mcp-server.evaluator:*max-output-chars* max-output))
                (when max-value
                  (setf cl-mcp-server.evaluator:*max-value-chars* max-value))
                ;; Return current configuration
                (format nil
                 "Current limits:~%  timeout: ~A seconds~A~%  ~
                  max-output: ~A characters~%  max-value: ~A characters"
                        (or cl-mcp-server.evaluator:*evaluation-timeout*
                         "disabled")
                        (if cl-mcp-server.evaluator:*evaluation-timeout* ""
                         " (WARNING: no timeout)")
                        cl-mcp-server.evaluator:*max-output-chars*
                        cl-mcp-server.evaluator:*max-value-chars*))))

  ;; ========================================================================
  ;; Phase A: Introspection Tools
  ;; ========================================================================

  ;; describe-symbol: Get comprehensive symbol information
  (cl-mcp:register-tool server "describe-symbol"
   :description (format nil "Get comprehensive information about a Lisp ~
                            symbol including its type, value, documentation, ~
                            arglist, and source location. Uses SBCL ~
                            introspection for detailed information.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Symbol name to describe")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (defaults to CL-USER)"))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "name" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (multiple-value-bind (sym status)
                        (find-symbol (string-upcase name) pkg)
                      (if sym
                          (format-symbol-info (introspect-symbol sym))
                          (format nil
                           "Symbol ~A not found in package ~A (status: ~A)"
                                  name (package-name pkg) status)))))))

  ;; apropos-search: Search for symbols matching a pattern
  (cl-mcp:register-tool server "apropos-search"
   :description (format nil "Search for symbols matching a pattern. Returns ~
                            symbol names, types, and packages. Useful for ~
                            discovering available functions, variables, and ~
                            classes.")
   :schema `(("type" . "object")
             ("required" . ("pattern"))
             ("properties"
              . (("pattern"
                  . (("type" . "string")
                     ("description"
                      . "Search pattern (case-insensitive substring)")))
                 ("package"
                  . (("type" . "string")
                     ("description" .
                      "Limit search to this package (optional)")))
                 ("type"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Filter by type: function, macro, ~
                                     variable, class, generic-function"))
                     ("enum"
                      . ("function"
                         "macro"
                         "variable"
                         "class"
                         "generic-function")))))))
   :handler (lambda (args)
              (let* ((pattern (cdr (assoc "pattern" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (type-str (cdr (assoc "type" args :test #'string=)))
                     (type-kw (when type-str
                                (string-to-keyword
                                 type-str
                                 '(:function :macro :variable :class
                                   :generic-function)))))
                (if (and pkg-name (not (find-package (string-upcase pkg-name))))
                    (format nil "Package ~A not found" pkg-name)
                    (let ((results (introspect-apropos pattern
                                                       :package pkg-name
                                                       :type type-kw)))
                      (format-apropos-results results pattern))))))

  ;; who-calls: Find all functions that call a specified function
  (cl-mcp:register-tool server "who-calls"
   :description (format nil "Find all functions that call the specified ~
                            function. Uses SBCL's cross-reference database to ~
                            track callers.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Function name to find callers of")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (defaults to CL-USER)"))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "name" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (let ((sym (find-symbol (string-upcase name) pkg)))
                      (if sym
                          (let ((results (introspect-who-calls sym)))
                            (format-who-calls-results results sym))
                          (format nil "Symbol ~A not found in package ~A" name
                           (package-name pkg))))))))

  ;; who-references: Find all code that references a variable
  (cl-mcp:register-tool server "who-references"
   :description (format nil "Find all code that references (reads) the ~
                            specified variable or constant. Uses SBCL's ~
                            cross-reference database.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Variable name to find references to")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (defaults to CL-USER)"))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "name" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (let ((sym (find-symbol (string-upcase name) pkg)))
                      (if sym
                          (let ((results (introspect-who-references sym)))
                            (format-who-references-results results sym))
                          (format nil "Symbol ~A not found in package ~A" name
                           (package-name pkg))))))))

  ;; macroexpand-form: Expand macros in a form
  (cl-mcp:register-tool server "macroexpand-form"
   :description (format nil "Expand macros in a Lisp form. Useful for ~
                            understanding macro transformations and debugging ~
                            macro usage.")
   :schema `(("type" . "object")
             ("required" . ("form"))
             ("properties"
              . (("form"
                  . (("type" . "string")
                     ("description" . "Lisp form to expand (as a string)")))
                 ("full"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "If true, fully expand all macros ~
                                     recursively. Default: false (one step ~
                                     only)"))))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Package context for reading the form ~
                                     (defaults to CL-USER)")))))))
   :handler (lambda (args)
              (let* ((form-str (cdr (assoc "form" args :test #'string=)))
                     (full (cdr (assoc "full" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (handler-case
                        (let ((result (introspect-macroexpand form-str :full
                                       full :package pkg)))
                          (format-macroexpand-result result))
                      (error (e)
                        (format nil "Error expanding form: ~A" e)))))))

  ;; validate-syntax: Validate code syntax without evaluation
  (cl-mcp:register-tool server "validate-syntax"
   :description (format nil "Check if Common Lisp code is syntactically valid ~
                            without evaluating it. Detects unbalanced ~
                            parentheses, reader errors, and other syntax ~
                            issues. Use this to verify code before saving or ~
                            executing.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to validate"))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (result (introspect-validate-syntax code)))
                (format-validate-result result))))

  ;; ========================================================================
  ;; Phase B: Enhanced Evaluation Tools
  ;; ========================================================================

  ;; ========================================================================
  ;; Quicklisp: read-only, offline dist introspection
  ;; ========================================================================

  ;; ========================================================================
  ;; Live conditions: suspend on error so restarts can be invoked
  ;; ========================================================================

  ;; ========================================================================
  ;; Inspector and the remaining SLIME primitives
  ;; ========================================================================

  ;; ========================================================================
  ;; Remote SWANK: read-only access to live services
  ;;
  ;; A live service is not a dev image. Targets connect in read mode;
  ;; nothing that mutates runs unless the target is armed.
  ;; ========================================================================

  (cl-mcp:register-tool server "remote-connect"
   :description (format nil "Register a named SWANK target for a running Lisp ~
                            service, and verify it is reachable. Targets are ~
                            addressed BY NAME everywhere else, so a port ~
                            cannot be typo'd into production. Targets ~
                            connect in read mode: forms that read state run, ~
                            while mutating and lifecycle forms are refused ~
                            -- deliberately, since a mistake against a live ~
                            service is not undoable. remote-arm permits them ~
                            on an allowlisted, pinned target.")
   :schema `(("type" . "object")
             ("required" . ("name" "port"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description"
                      . "Short name for this target, e.g. \"mine-action\"")))
                 ("host"
                  . (("type" . "string") ("description" . "Default 127.0.0.1")))
                 ("port"
                  . (("type" . "integer") ("description" . "SWANK port")))
                 ("mode"
                  . (("type" . "string")
                     ("description"
                      . "Only \"read\"; remote-arm permits more"))))))
   :handler (lambda (args)
              (flet ((arg (k) (cdr (assoc k args :test #'string=))))
                (let* ((name (arg "name"))
                       (host (or (arg "host") "127.0.0.1"))
                       (port (arg "port"))
                       (mode (arg "mode"))
                       (refusal
                         (if (member mode '(nil "read") :test #'equal)
                             (handler-case
                                 (progn (cl-mcp-server.remote:register-target
                                         name host port :mode :read)
                                        nil)
                               (cl-mcp-server.remote:pin-mismatch (e)
                                 (princ-to-string e)))
                             (%connect-mode-refusal mode))))
                  (if refusal
                      (values refusal t)
                      (%probe-new-target name host port :read))))))

  (cl-mcp:register-tool server "remote-eval"
   :description (format nil "Evaluate a form on a named remote target. The ~
                            form is CLASSIFIED before it is sent: forms that ~
                            read state run, while forms that mutate (setf, ~
                            defun, load) or affect lifecycle (quit, ~
                            kill-thread, delete-package) are REFUSED and ~
                            printed for you to run yourself -- unless the ~
                            target has been armed with remote-arm, which ~
                            permits them. Print limits are bound in the ~
                            remote image, so a large structure cannot flood ~
                            or stall the service. Every call -- including ~
                            refusals -- is recorded in the ledger.")
   :schema `(("type" . "object")
             ("required" . ("target" "code"))
             ("properties"
              . (("target"
                  . (("type" . "string")
                     ("description" . "Registered target name")))
                 ("code"
                  . (("type" . "string")
                     ("description" . "Form to evaluate remotely")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . "Remote package context (default: CL-USER)"))))))
   :handler (lambda (args)
              (flet ((arg (k) (cdr (assoc k args :test #'string=))))
                (let ((r (cl-mcp-server.remote:remote-eval
                          (arg "target") (arg "code")
                          :package (or (arg "package") "COMMON-LISP-USER"))))
                  (if (getf r :ok)
                      (values (format nil "~:[~;[The service had closed the ~
previous connection, as a restart does; this call opened a new one.]~%~]~
~@[[stdout]~%~A~%~]=> ~A~%"
                                      (getf r :reconnected)
                                      (let ((o (getf r :output)))
                                        (and o (plusp (length o)) o))
                                      (getf r :result))
                              nil)
                      (values (format nil "~A~@[~%~%Remote restarts offered: ~
~{~A~^, ~}~]"
                                      (getf r :error) (getf r :restarts))
                              t))))))

  (cl-mcp:register-tool server "remote-targets"
   :description (format nil "List registered SWANK targets with their host, ~
                            port and mode. Use this to see what the agent can ~
                            currently reach. [pinned] marks a name the ~
                            armable-targets config ties to that endpoint; ~
                            only those can be armed.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (let ((targets (cl-mcp-server.remote:list-targets)))
                (if (null targets)
                    "No remote targets registered."
                    (with-output-to-string (s)
                      (format s "~D target~:P:~%~%" (length targets))
                      (dolist (tg targets)
                        (format s "  ~A~30T~A:~D  ~(~A~)~:[~; [pinned]~]~
~:[~; [ARMED]~]~%"
                                (cl-mcp-server.remote:target-name tg)
                                (cl-mcp-server.remote:target-host tg)
                                (cl-mcp-server.remote:target-port tg)
                                (cl-mcp-server.remote:target-mode tg)
                                ;; Registration refuses a pin mismatch, so a
                                ;; pin here is this endpoint's (GH #12).
                                (cl-mcp-server.remote-config:armable-pin
                                 (cl-mcp-server.remote:target-name tg))
                                (cl-mcp-server.remote:target-armed-p tg))))))))

  (cl-mcp:register-tool server "remote-ledger"
   :description (format nil "Show every form this session has sent to remote ~
                            targets, including refused ones, with outcome and ~
                            tier. This is the answer to 'what has the agent ~
                            done to my live service?' -- check it before ~
                            trusting anything, and after any incident.")
   :schema `(("type" . "object")
             ("properties"
              . (("target"
                  . (("type" . "string")
                     ("description" . "Limit to one target (default: all)"))))))
   :handler (lambda (args)
              (let* ((tg (cdr (assoc "target" args :test #'string=)))
                     (entries (reverse (cl-mcp-server.remote:ledger-for tg))))
                (if (null entries)
                    "Nothing has been sent to any remote target."
                    (with-output-to-string (s)
                      (format s "~D remote call~:P~@[ to ~A~]:~%~%"
                              (length entries) tg)
                      (dolist (e entries)
                        (format s "  ~A  ~12A ~10A ~A~%    ~A~@[~%    ~A~]~%"
                                (cl-mcp-server.remote:entry-time-string e)
                                (string-downcase
                                 (cl-mcp-server.remote:entry-outcome e))
                                (string-downcase
                                 (cl-mcp-server.remote:entry-tier e))
                                (cl-mcp-server.remote:entry-target e)
                                (substitute
                                 #\Space #\Newline
                                 (cl-mcp-server.remote:entry-form e))
                                (cl-mcp-server.remote:entry-detail e))))))))

  (cl-mcp:register-tool server "remote-disconnect"
   :description (format nil "Close the connection to a remote target. Pass ~
                            cleanup=true to first sweep anything this session ~
                            left on the service -- currently the inspector's ~
                            handle registry -- before disconnecting. Prefer ~
                            cleanup=true when finishing with a live service: ~
                            an abrupt disconnect leaves residue behind, and ~
                            residue on someone else's production image is our ~
                            fault.")
   :schema `(("type" . "object")
             ("required" . ("target"))
             ("properties"
              . (("target"
                  . (("type" . "string") ("description" . "Target name")))
                 ("cleanup"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Sweep remote state before disconnecting ~
                                     (default: false)")))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "target" args :test #'string=)))
                     (cleanup (eq (cdr (assoc "cleanup" args :test #'string=))
                                  t))
                     (swept (when cleanup
                              (cl-mcp-server.remote:run-cleanup name)))
                     (closed (cl-mcp-server.remote:close-connection name)))
                (with-output-to-string (s)
                  (when cleanup
                    (format s "Cleanup on ~A:~%" name)
                    (if swept
                        (loop for (label . outcome) in swept
                              do (format s "  ~A: ~A~%" label outcome))
                        (format s "  (nothing registered to sweep)~%"))
                    (terpri s))
                  (if closed
                      (format s "Disconnected from ~A." name)
                      (format s "No open connection to ~A." name))))))

  (cl-mcp:register-tool server "remote-arm"
   :description (format nil "Arm a target for development: permits ~
                            redefinition, state changes and lifecycle forms ~
                            on a RUNNING service. Refused unless the target ~
                            is allowlisted, and pinned to its host and port, ~
                            in ~~/.config/cl-mcp-server/config.sexp or ~
                            CL_MCP_ARMABLE_TARGETS -- the allowlist lives ~
                            outside the session, so this tool cannot be ~
                            talked into arming a target you never named (it ~
                            is a guardrail, not a sandbox). There is NO ~
                            expiry: the target stays armed until ~
                            remote-disarm. Use only on a service you own and ~
                            are actively developing.")
   :schema `(("type" . "object")
             ("required" . ("target"))
             ("properties"
              . (("target"
                  . (("type" . "string")
                     ("description" . "Registered target name")))
                 ("reason"
                  . (("type" . "string")
                     ("description" .
                      "Why, recorded verbatim in the ledger"))))))
   :handler (lambda (args)
              (flet ((arg (k) (cdr (assoc k args :test #'string=))))
                (multiple-value-bind (target message)
                    (cl-mcp-server.remote:arm-target (arg "target")
                                                     (arg "reason"))
                  (values message (null target))))))

  (cl-mcp:register-tool server "remote-disarm"
   :description (format nil "Disarm a target, restoring the mode it had ~
                            before arming. Call this when finished developing ~
                            against a live service.")
   :schema `(("type" . "object")
             ("required" . ("target"))
             ("properties"
              . (("target"
                  . (("type" . "string") ("description" . "Target name"))))))
   :handler (lambda (args)
              ;; NIL target means no such target -- an error, as in
              ;; remote-arm. "Not armed" is a success: disarm is idempotent.
              (multiple-value-bind (target message)
                  (cl-mcp-server.remote:disarm-target
                   (cdr (assoc "target" args :test #'string=)))
                (values message (null target)))))

  (cl-mcp:register-tool server "remote-inspect"
   :description (format nil "Inspect a VALUE on a running service -- slots, ~
                            elements, hash entries -- the way inspect-object ~
                            does locally. Two modes. By DEFAULT (transcript) ~
                            one level is rendered and NOTHING is retained on ~
                            the target; this cannot navigate. Pass ~
                            registry=true to retain handles so parts can be ~
                            walked with the `handle` argument: handles are ~
                            WEAK pointers, so the registry never prevents the ~
                            service from collecting its own data, and a ~
                            collected handle says so rather than resurrecting ~
                            the object. Use transcript unless you actually ~
                            need to walk into something.")
   :schema `(("type" . "object")
             ("required" . ("target"))
             ("properties"
              . (("target"
                  . (("type" . "string")
                     ("description" . "Registered target name")))
                 ("code"
                  . (("type" . "string")
                     ("description"
                      . "Expression to evaluate and inspect on the target")))
                 ("handle"
                  . (("type" . "integer")
                     ("description"
                      . ,(format nil "Walk into a handle from an earlier ~
                                     registry-mode inspection"))))
                 ("registry"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Retain weak handles on the target ~
                                     so parts can be navigated ~
                                     (default: false)"))))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . "Remote package context (default: CL-USER)"))))))
   :handler (lambda (args)
              (flet ((arg (k) (cdr (assoc k args :test #'string=))))
                (let* ((target (arg "target"))
                       (handle (arg "handle"))
                       (code (arg "code"))
                       (registry (eq (arg "registry") t))
                       (pkg (or (arg "package") "COMMON-LISP-USER")))
                  (cond
                    (handle
                     (cl-mcp-server.remote-inspect:format-remote-inspection
                      (cl-mcp-server.remote-inspect:inspect-remote-part
                       target handle :package pkg)
                      :registry t))
                    (code
                     (cl-mcp-server.remote-inspect:format-remote-inspection
                      (cl-mcp-server.remote-inspect:inspect-remote
                       target code :registry registry :package pkg)
                      :registry registry))
                    (t (values "Supply either `code` or `handle`." t)))))))

  (cl-mcp:register-tool server "remote-inspect-clear"
   :description (format nil "Drop the remote inspector's handle registry from ~
                            a target. The entries are weak and cannot keep ~
                            data alive, so this is housekeeping rather than a ~
                            leak fix -- but it is the polite thing to do when ~
                            finished with a service.")
   :schema `(("type" . "object")
             ("required" . ("target"))
             ("properties"
              . (("target"
                  . (("type" . "string") ("description" . "Target name"))))))
   :handler (lambda (args)
              (cl-mcp-server.remote-inspect:format-remote-inspection
               (cl-mcp-server.remote-inspect:clear-remote-registry
                (cdr (assoc "target" args :test #'string=))))))

  (cl-mcp:register-tool server "inspect-object"
   :description (format nil "Inspect a Lisp VALUE: its type, printed form, ~
                            and parts (CLOS slots, structure slots, ~
                            list/array elements, hash-table entries, symbol ~
                            cells). Each part comes back with a [handle] you ~
                            can pass to this tool again to walk deeper -- ~
                            this is SLIME's inspector, and the navigation is ~
                            the point. Supply `code` to evaluate an ~
                            expression and inspect its result, or `handle` to ~
                            descend into a part from a previous inspection. ~
                            Use this when describe-symbol is the wrong ~
                            question: describe-symbol is about a NAME, ~
                            inspect-object is about a VALUE.")
   :schema `(("type" . "object")
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Expression to evaluate and inspect")))
                 ("handle"
                  . (("type" . "integer")
                     ("description"
                      . "Handle of a part from an earlier inspection")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package context (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((code (cdr (assoc "code" args :test #'string=)))
                    (handle (cdr (assoc "handle" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=))))
                (cl-mcp-server.inspector:format-inspection
                 (cond (handle (cl-mcp-server.inspector:inspect-part handle))
                       (code (cl-mcp-server.inspector:inspect-expression
                              code :package pkg))
                       (t (cl-mcp-server.inspector::make-inspection
                           :error-text
                           "Supply either `code` or `handle`.")))))))

  (cl-mcp:register-tool server "trace-call"
   :description (format nil "Evaluate a form with the named functions traced, ~
                            and return the trace transcript alongside the ~
                            result. Tracing is scoped to this one evaluation ~
                            and removed afterwards, so it cannot leak output ~
                            into later calls. Use this to answer 'what did ~
                            this actually call, with what arguments, ~
                            returning what?' without reasoning about it.")
   :schema `(("type" . "object")
             ("required" . ("code" "functions"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Form to evaluate while tracing")))
                 ("functions"
                  . (("type" . "array")
                     ("items" . (("type" . "string")))
                     ("description" . "Function names to trace")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package context (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((code (cdr (assoc "code" args :test #'string=)))
                    (fns (cdr (assoc "functions" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=))))
                (cl-mcp-server.trace-tools:format-trace-result
                 (cl-mcp-server.trace-tools:call-with-trace
                  code (if (listp fns) fns (list fns)) :package pkg)))))

  (cl-mcp:register-tool server "macrostep"
   :description (format nil "Expand a macro form ONE STEP AT A TIME, showing ~
                            every intermediate stage. Unlike ~
                            macroexpand-form, which gives either a single ~
                            step or the fully-expanded result, this shows the ~
                            chain -- which is what you need when a macro ~
                            expands into other macros and the final expansion ~
                            is unreadable.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Macro form to step through")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package context (default: CL-USER)")))
                 ("max-steps"
                  . (("type" . "integer")
                     ("description"
                      . "Stop after this many expansions (default: 10)"))))))
   :handler (lambda (args)
              (let ((code (cdr (assoc "code" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=)))
                    (max (cdr (assoc "max-steps" args :test #'string=))))
                (cl-mcp-server.trace-tools:format-macrostep
                 (cl-mcp-server.trace-tools:macrostep
                  code :package pkg :max-steps (or max 10))))))

  (cl-mcp:register-tool server "who-specializes"
   :description (format nil "List every method specialized on a class, across ~
                            all generic functions -- the inverse of ~
                            find-methods. Use this to see the full protocol a ~
                            class participates in, including writer methods ~
                            like (SETF FOO).")
   :schema `(("type" . "object")
             ("required" . ("class"))
             ("properties"
              . (("class"
                  . (("type" . "string") ("description" . "Class name")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((cls (cdr (assoc "class" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=))))
                (cl-mcp-server.trace-tools:format-who-specializes
                 (cl-mcp-server.trace-tools:who-specializes cls :package
                  pkg)))))

  (cl-mcp:register-tool server "disassemble-function"
   :description (format nil "Show the compiled machine code for a function. ~
                            Use when reasoning about what the compiler ~
                            actually did -- whether a call was inlined, ~
                            whether a generic arithmetic path was taken, ~
                            whether a type declaration had the intended ~
                            effect.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string") ("description" . "Function name")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "name" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=))))
                (cl-mcp-server.trace-tools:format-disassembly
                 (cl-mcp-server.trace-tools:disassemble-function
                  name :package pkg)))))

  (cl-mcp:register-tool server "evaluate-with-restarts"
   :description (format nil "Evaluate Common Lisp code; if it signals, ~
                            SUSPEND the condition live instead of unwinding, ~
                            and report the available restarts. Unlike ~
                            evaluate-lisp -- which reports restarts only ~
                            after the stack is gone -- the condition stays ~
                            alive and its restarts can actually be invoked ~
                            with invoke-restart. Use this when you want ~
                            SLIME-style recovery: CONTINUE past a cerror and ~
                            the computation RESUMES in place rather than ~
                            restarting. Suspensions expire automatically.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to evaluate")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package context (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((code (cdr (assoc "code" args :test #'string=)))
                    (pkg (cdr (assoc "package" args :test #'string=))))
                (cl-mcp-server.restarts:format-eval-outcome
                 (cl-mcp-server.restarts:evaluate-suspendable
                  code :package pkg)))))

  (cl-mcp:register-tool server "invoke-restart"
   :description (format nil "Choose a restart on a suspended evaluation (see ~
                            evaluate-with-restarts). Identify the restart by ~
                            index or name. Restarts that prompt for a value ~
                            (USE-VALUE, STORE-VALUE and friends) REQUIRE the ~
                            `value` argument -- invoking one without a value ~
                            would re-enter the debugger and wedge the worker, ~
                            so it is refused. Returns whatever the resumed ~
                            evaluation goes on to produce.")
   :schema `(("type" . "object")
             ("required" . ("suspension-id"))
             ("properties"
              . (("suspension-id"
                  . (("type" . "integer")
                     ("description" . "Id from evaluate-with-restarts")))
                 ("restart-index"
                  . (("type" . "integer")
                     ("description" . "Restart to invoke, by index")))
                 ("restart-name"
                  . (("type" . "string")
                     ("description"
                      . "Restart to invoke, by name (e.g. \"CONTINUE\")")))
                 ("value"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Lisp form supplying the value for an ~
                                     interactive restart, e.g. \"42\""))))
                 ("abort"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Abort the suspended evaluation instead ~
                                     of choosing a restart")))))))
   :handler (lambda (args)
              (flet ((arg (k) (cdr (assoc k args :test #'string=))))
                (cl-mcp-server.restarts:format-eval-outcome
                 (cl-mcp-server.restarts:resume-suspension
                  (arg "suspension-id")
                  :restart-index (arg "restart-index")
                  :restart-name (arg "restart-name")
                  :value (arg "value")
                  :abort (eq (arg "abort") t))))))

  (cl-mcp:register-tool server "list-suspensions"
   :description (format nil "List evaluations currently suspended awaiting a ~
                            restart decision, with their conditions and ages. ~
                            Use this to find a suspension id you have lost ~
                            track of, or to check whether something is still ~
                            holding a worker thread.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (cl-mcp-server.restarts:format-suspension-list)))

  (cl-mcp:register-tool server "abandon-suspension"
   :description (format nil "Abort a suspended evaluation and release its ~
                            worker thread. Use when you do not want any of ~
                            the offered restarts, or to clean up a suspension ~
                            you no longer care about.")
   :schema `(("type" . "object")
             ("required" . ("suspension-id"))
             ("properties"
              . (("suspension-id"
                  . (("type" . "integer") ("description" . "Id to abandon"))))))
   :handler (lambda (args)
              (cl-mcp-server.restarts:abandon-suspension
               (cdr (assoc "suspension-id" args :test #'string=)))))

  ;; quicklisp-dry-run: what would quickload actually do?
  (cl-mcp:register-tool server "quicklisp-dry-run"
   :description (format nil "Show exactly what (ql:quickload SYSTEM) would ~
                            download, WITHOUT downloading anything. Reports ~
                            the full transitive dependency tree, which ~
                            systems are already installed, which would be ~
                            fetched, and the total archive size. CALL THIS ~
                            BEFORE quickload for any system you have not ~
                            loaded before: quickload is an irreversible ~
                            network action whose blast radius is otherwise ~
                            invisible. Read-only and offline - it queries the ~
                            local dist index.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Quicklisp system name")))))) 
   :handler (lambda (args)
              (let ((name (cdr (assoc "system" args :test #'string=))))
                (format-ql-dry-run (ql-dry-run name)))))

  ;; quicklisp-system-info: everything the dist knows about one system
  (cl-mcp:register-tool server "quicklisp-system-info"
   :description (format nil "Get full Quicklisp metadata for a system: ~
                            whether it is already installed, its direct ~
                            dependencies (each marked installed or not), the ~
                            release and project it comes from, archive size ~
                            and URL, on-disk location, and sibling systems ~
                            from the same release. Use this to evaluate a ~
                            library before committing to it. Read-only and ~
                            offline.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Quicklisp system name"))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "system" args :test #'string=))))
                (format-ql-system-info (ql-system-info name)))))

  ;; quicklisp-search: ranked search with install state
  (cl-mcp:register-tool server "quicklisp-search"
   :description (format nil "Search Quicklisp for systems matching a term. ~
                            Unlike a bare name list, this marks each result ~
                            [installed] or [available], shows its release, ~
                            and ranks real entry points above ~
                            -test/-doc/subsystem noise. Use this to find the ~
                            right system name before quicklisp-system-info or ~
                            quickload.")
   :schema `(("type" . "object")
             ("required" . ("term"))
             ("properties"
              . (("term"
                  . (("type" . "string")
                     ("description"
                      . "Search term (matches system names and descriptions)")))
                 ("limit"
                  . (("type" . "integer")
                     ("description" .
                      "Maximum results to show (default: 40)"))))))
   :handler (lambda (args)
              (let ((term (cdr (assoc "term" args :test #'string=)))
                    (limit (cdr (assoc "limit" args :test #'string=))))
                (format-ql-search-results
                 (ql-search-systems term :limit (or limit 40))))))

  ;; quicklisp-who-depends-on: reverse dependencies
  (cl-mcp:register-tool server "quicklisp-who-depends-on"
   :description (format nil "List the Quicklisp systems that directly depend ~
                            on a given system. Answers 'what would break if ~
                            this changed?' and, when judging an unfamiliar ~
                            library, 'is anything actually using this?' - a ~
                            reasonable proxy for maturity. Read-only and ~
                            offline.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Quicklisp system name")))
                 ("limit"
                  . (("type" . "integer")
                     ("description" .
                      "Maximum results to show (default: 60)"))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "system" args :test #'string=)))
                    (limit (cdr (assoc "limit" args :test #'string=))))
                (format-ql-who-depends-on
                 (ql-who-depends-on name :limit (or limit 60))))))

  ;; quicklisp-dist-status: environment health
  (cl-mcp:register-tool server "quicklisp-dist-status"
   :description (format nil "Report the health of the local Quicklisp ~
                            installation: client version, dist version, how ~
                            many systems are available, how many releases are ~
                            installed, and whether a newer dist exists. A ~
                            stale dist explains many otherwise-confusing ~
                            'system not found' failures. Reports only - it ~
                            never updates anything.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (format-ql-dist-status (ql-dist-status))))

  (cl-mcp:register-tool server "describe-generic-function"
   :description (format nil "List every method of a generic function with its ~
                            specializers and qualifiers, including EQL ~
                            specializers. USE THIS BEFORE CALLING ANY GENERIC ~
                            FUNCTION whose arguments select behaviour (an ~
                            ALGORITHM, MODE, KIND or TYPE parameter): the ~
                            lambda list alone cannot tell you which values ~
                            are accepted, but the EQL specializers enumerate ~
                            them exactly. Complements find-methods, which ~
                            answers the dual question (what specializes on a ~
                            CLASS).")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Generic function name")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (default: CL-USER)"))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "name" args :test #'string=)))
                     (pkg (cdr (assoc "package" args :test #'string=)))
                     (info (generic-function-info name
                                                  :package (or pkg "CL-USER"))))
                (format-generic-function-info info))))

  ;; hyperspec-lookup: symbol -> CLHS URL, resolved from a local table
  (cl-mcp:register-tool server "hyperspec-lookup"
   :description (format nil "Get the Common Lisp HyperSpec URL for a standard ~
                            CL symbol. The symbol->page index is shipped ~
                            locally so lookup needs no network. Use this for ~
                            authoritative semantics of standard operators ~
                            (edge cases, argument conventions, return values) ~
                            instead of recalling them from memory.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Standard CL symbol name, e.g. ~
                                     \"mapcar\" or \"with-open-file\"")))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "name" args :test #'string=))))
                (format-hyperspec-result (lookup-hyperspec name)))))

  ;; find-definition-source: jump to definition
  (cl-mcp:register-tool server "find-definition-source"
   :description (format nil "Find the file and line where a symbol is ~
                            defined, for functions, macros, generic ~
                            functions, individual methods, classes, ~
                            structures, types, conditions and variables. Use ~
                            this INSTEAD OF grepping the source tree: it asks ~
                            the running image where a definition actually ~
                            came from, so it is exact even for code loaded ~
                            from elsewhere.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Symbol name to locate")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (default: CL-USER)"))))))
   :handler (lambda (args)
              (let* ((name (cdr (assoc "name" args :test #'string=)))
                     (pkg (cdr (assoc "package" args :test #'string=))))
                (format-definition-source
                 (find-definition-source name :package (or pkg "CL-USER"))))))

  (cl-mcp:register-tool server "write-lisp-file"
   :description (format nil "Write Common Lisp source to a file ATOMICALLY ~
                            AND SAFELY: the content is parsed first and the ~
                            file is written ONLY if it is syntactically ~
                            valid, then compiled to report warnings and type ~
                            errors. PREFER THIS over any shell/editor tool ~
                            for creating or overwriting .lisp files -- it ~
                            cannot leave a malformed file on disk, it keeps a ~
                            .bak of the previous version, and it returns ~
                            compiler diagnostics in the same call. Returns ~
                            isError:true if the content is invalid (nothing ~
                            written) or if compilation fails.")
   :schema `(("type" . "object")
             ("required" . ("path" "content"))
             ("properties"
              . (("path"
                  . (("type" . "string")
                     ("description" . "Absolute path of the file to write")))
                 ("content"
                  . (("type" . "string")
                     ("description"
                      . "Full Common Lisp source text for the file")))
                 ("compile-check"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Compile after writing to surface ~
                                     warnings and type errors ~
                                     (default: true)"))))
                 ("backup"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Keep a .bak copy of the previous ~
                                     version (default: true)")))))))
   :handler (lambda (args)
              (flet ((arg (k default)
                       (let ((cell (assoc k args :test #'string=)))
                         (if cell (cdr cell) default))))
                (let ((result (write-lisp-file
                               (arg "path" nil)
                               (arg "content" "")
                               :compile-check (not (eq (arg "compile-check" t)
                                                    :false))
                               :backup (not (eq (arg "backup" t) :false)))))
                  (format-write-result result)))))

  ;; compile-form: Compile code without evaluating it
  (cl-mcp:register-tool server "compile-form"
   :description (format nil "Compile Common Lisp code without executing it. ~
                            Catches compilation warnings, type errors, and ~
                            other issues that only appear at compile time. ~
                            Useful for checking code correctness before ~
                            evaluation.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to compile")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Package context for compilation ~
                                     (default: CL-USER)")))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (result (introspect-compile-form
                              code :package (or pkg-name "CL-USER"))))
                (format-compile-result result))))

  ;; time-execution: Execute code with detailed timing
  (cl-mcp:register-tool server "time-execution"
   :description (format nil "Execute code with detailed timing and memory ~
                            allocation information. Returns real time, run ~
                            time, GC time, and bytes allocated. Useful for ~
                            profiling and performance analysis.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to execute and time")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . "Package context for execution (default: CL-USER)"))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (result (evaluate-code code :package pkg-name :capture-time
                              t)))
                (format-timing-result result))))

  ;; ========================================================================
  ;; Phase C: Error Intelligence Tools
  ;; ========================================================================

  ;; describe-last-error: Get detailed info about the most recent error
  (cl-mcp:register-tool server "describe-last-error"
   :description (format nil "Get detailed information about the most recent ~
                            error. Returns the error type, message, available ~
                            restarts, and backtrace from the last failed ~
                            evaluation. Useful for diagnosing why code failed.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (if (and session (session-last-error session))
                  (cl-mcp-server.error-format:format-structured-error
                   (session-last-error session))
                  (format nil "No error recorded in this session. Run ~
                               some code that causes an error first."))))

  ;; get-backtrace: Get stack trace from the last error
  (cl-mcp:register-tool server "get-backtrace"
   :description (format nil "Get the stack trace from the most recent error. ~
                            Shows the call stack at the point where the error ~
                            occurred, with frame numbers and function calls. ~
                            Use max-frames to limit output.")
   :schema `(("type" . "object")
             ("properties"
              . (("max-frames"
                  . (("type" . "integer")
                     ("description"
                      . "Maximum number of frames to return (default: 20)"))))))
   :handler (lambda (args)
              (let ((max-frames (or (cdr (assoc "max-frames" args :test
                                          #'string=)) 20)))
                (if (and session (session-last-error session))
                    (cl-mcp-server.error-format:format-backtrace-detail
                     (session-last-error session) :max-frames max-frames)
                    (format nil "No error recorded in this session. Run ~
                                 some code that causes an error first.")))))

  ;; ========================================================================
  ;; Phase D: CLOS Intelligence Tools
  ;; ========================================================================

  ;; class-info: Get complete class information
  (cl-mcp:register-tool server "class-info"
   :description (format nil "Get complete information about a CLOS class ~
                            including its slots, superclasses, subclasses, ~
                            and metaclass. Works with any class in the ~
                            running image.")
   :schema `(("type" . "object")
             ("required" . ("class"))
             ("properties"
              . (("class"
                  . (("type" . "string")
                     ("description" . "Class name to inspect")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (defaults to CL-USER)"))))))
   :handler (lambda (args)
              (let* ((class-name (cdr (assoc "class" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (let ((sym (find-symbol (string-upcase class-name) pkg)))
                      (if (and sym (find-class sym nil))
                          (handler-case
                              (format-class-info (introspect-class sym))
                            (error (e)
                              (format nil "Error inspecting class: ~A" e)))
                          (format nil "Class ~A not found in package ~A"
                                  class-name (package-name pkg))))))))

  ;; find-methods: Find all methods specialized on a class
  (cl-mcp:register-tool server "find-methods"
   :description (format nil "Find all methods that are specialized on a given ~
                            class. Shows the generic function name, ~
                            qualifiers, and specializers for each method. ~
                            Useful for understanding what operations are ~
                            available on a class.")
   :schema `(("type" . "object")
             ("required" . ("class"))
             ("properties"
              . (("class"
                  . (("type" . "string")
                     ("description" . "Class name to find methods for")))
                 ("package"
                  . (("type" . "string")
                     ("description" . "Package name (defaults to CL-USER)")))
                 ("include-inherited"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Include methods from superclasses ~
                                     (default: false)")))))))
   :handler (lambda (args)
              (let* ((class-name (cdr (assoc "class" args :test #'string=)))
                     (pkg-name (cdr (assoc "package" args :test #'string=)))
                     (include-inherited (cdr (assoc "include-inherited" args
                                              :test #'string=)))
                     (pkg (if pkg-name
                              (find-package (string-upcase pkg-name))
                              (find-package "CL-USER"))))
                (if (not pkg)
                    (format nil "Package ~A not found" pkg-name)
                    (let ((sym (find-symbol (string-upcase class-name) pkg)))
                      (if (and sym (find-class sym nil))
                          (handler-case
                              (multiple-value-bind (results omitted)
                                  (introspect-find-methods
                                   sym :include-inherited include-inherited)
                                (format-find-methods-results
                                 results sym :omitted-classes omitted))
                            (error (e)
                              (format nil "Error finding methods: ~A" e)))
                          (format nil "Class ~A not found in package ~A"
                                  class-name (package-name pkg))))))))

  ;; ========================================================================
  ;; Phase E: ASDF & Quicklisp Integration Tools
  ;; ========================================================================

  ;; describe-system: Get ASDF system information
  (cl-mcp:register-tool server "describe-system"
   :description (format nil "Get comprehensive information about an ASDF ~
                            system including its version, description, ~
                            author, license, components, and dependencies. ~
                            Use this to understand a system's structure ~
                            before loading.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Name of the ASDF system"))))))
   :handler (lambda (args)
              (let ((system-name (cdr (assoc "system" args :test #'string=))))
                (handler-case
                    (format-system-info (introspect-system system-name))
                  (error (e)
                    (format nil "Error: ~A" e))))))

  ;; system-dependencies: Get dependency graph
  (cl-mcp:register-tool server "system-dependencies"
   :description (format nil "Get the dependency graph for an ASDF system. Can ~
                            show just direct dependencies or include all ~
                            transitive dependencies.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Name of the ASDF system")))
                 ("transitive"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Include all transitive dependencies ~
                                     (default: false)")))))))
   :handler (lambda (args)
              (let ((system-name (cdr (assoc "system" args :test #'string=)))
                    (transitive (cdr (assoc "transitive" args :test
                                      #'string=))))
                (handler-case
                    (format-system-dependencies
                     (introspect-system-dependencies system-name :transitive
                      transitive))
                  (error (e)
                    (format nil "Error: ~A" e))))))

  ;; list-local-systems: Find systems in local projects
  (cl-mcp:register-tool server "list-local-systems"
   :description (format nil "List all ASDF systems available locally (from ~
                            Quicklisp local-projects and ASDF source ~
                            registry). Shows system names and their .asd file ~
                            locations.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (handler-case
                  (format-local-systems (introspect-local-systems))
                (error (e)
                  (format nil "Error: ~A" e)))))

  ;; find-system-file: Locate a system's .asd file
  (cl-mcp:register-tool server "find-system-file"
   :description (format nil "Find the .asd file for an ASDF system. Returns ~
                            the full path to the system definition file.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Name of the ASDF system to locate"))))))
   :handler (lambda (args)
              (let* ((system-name (cdr (assoc "system" args :test #'string=)))
                     (result (introspect-find-system-file system-name)))
                (if (getf result :found)
                    (format nil "System: ~A~%Location: ~A"
                            (getf result :name)
                            (getf result :pathname))
                    (format nil "System ~A not found" system-name)))))

  ;; quickload: Load via Quicklisp
  (cl-mcp:register-tool server "quickload"
   :description (format nil "Load an ASDF system via Quicklisp. Will ~
                            automatically download the system and its ~
                            dependencies if not already installed. Safer than ~
                            load-system for external dependencies.")
   :schema `(("type" . "object")
             ("required" . ("system"))
             ("properties"
              . (("system"
                  . (("type" . "string")
                     ("description" . "Name of the system to load")))
                 ("verbose"
                  . (("type" . "boolean")
                     ("description"
                      . "Show detailed loading output (default: false)"))))))
   :handler (lambda (args)
              (let ((system-name (cdr (assoc "system" args :test #'string=)))
                    (verbose (cdr (assoc "verbose" args :test #'string=))))
                (handler-case
                    (progn
                      (let ((result (introspect-quickload system-name :verbose
                                     verbose)))
                        (when session
                          (push (getf result :system) (session-loaded-systems
                                                       session)))
                        (format-quickload-result result)))
                  (error (e)
                    (format nil "Error loading ~A: ~A" system-name e))))))

  ;; NB: quicklisp-search was registered here. It returned bare system names
  ;; with no install state and no ranking; it is now provided by
  ;; cl-mcp-server.quicklisp-tools, registered above, and takes "term"
  ;; instead of "pattern".

  ;; load-file: Load a single Lisp file
  (cl-mcp:register-tool server "load-file"
   :description (format nil "Load a single Lisp file into the running image. ~
                            Can optionally compile the file first. Use this ~
                            for loading individual files that aren't part of ~
                            an ASDF system.")
   :schema `(("type" . "object")
             ("required" . ("path"))
             ("properties"
              . (("path"
                  . (("type" . "string")
                     ("description" . "Path to the Lisp file to load")))
                 ("compile"
                  . (("type" . "boolean")
                     ("description"
                      . "Compile the file before loading (default: false)")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . "Package context for loading (default: CL-USER)"))))))
   :handler (lambda (args)
              (let ((path (cdr (assoc "path" args :test #'string=)))
                    (compile (cdr (assoc "compile" args :test #'string=)))
                    (package (or (cdr (assoc "package" args :test #'string=))
                              "CL-USER")))
                (handler-case
                    (format-load-file-result
                     (introspect-load-file path :compile compile :package
                      package))
                  (error (e)
                    (format nil "Error loading file: ~A" e))))))

  ;; ========================================================================
  ;; Phase F: Profiling Tools
  ;; ========================================================================

  ;; profile-code: Statistical profiling with sb-sprof
  (cl-mcp:register-tool server "profile-code"
   :description (format nil "Profile code using statistical sampling. Runs ~
                            the code while collecting stack samples to ~
                            identify hot spots. Supports CPU time, wall-clock ~
                            time, or allocation profiling modes.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description" . "Common Lisp code to profile")))
                 ("mode"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Profiling mode: cpu (default), time ~
                                     (wall-clock), or alloc (memory)"))
                     ("enum" . ("cpu" "time" "alloc"))))
                 ("max-samples"
                  . (("type" . "integer")
                     ("description"
                      . "Maximum samples to collect (default: 1000)")))
                 ("sample-interval"
                  . (("type" . "number")
                     ("description" .
                      "Seconds between samples (default: 0.01)")))
                 ("report-type"
                  . (("type" . "string")
                     ("description" . "Report format: flat (default) or graph")
                     ("enum" . ("flat" "graph"))))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Package context for evaluation ~
                                     (default: CL-USER)")))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (mode-str (cdr (assoc "mode" args :test #'string=)))
                     (mode (if mode-str
                               (or (string-to-keyword mode-str '(:cpu :time
                                                                 :alloc))
                                   :cpu)
                               :cpu))
                     (max-samples (or (cdr (assoc "max-samples" args :test
                                            #'string=)) 1000))
                     (sample-interval (or (cdr (assoc "sample-interval" args
                                                :test #'string=)) 0.01))
                     (report-type-str (cdr (assoc "report-type" args :test
                                            #'string=)))
                     (report-type (if report-type-str
                                      (or (string-to-keyword report-type-str
                                           '(:flat :graph))
                                          :flat)
                                      :flat))
                     (package (or (cdr (assoc "package" args :test #'string=))
                               "CL-USER")))
                (handler-case
                    (format-profile-code-result
                     (introspect-profile-code code
                                              :mode mode
                                              :max-samples max-samples
                                              :sample-interval sample-interval
                                              :report-type report-type
                                              :package package))
                  (error (e)
                    (format nil "Profiling error: ~A" e))))))

  ;; profile-functions: Deterministic profiling of specific functions
  (cl-mcp:register-tool server "profile-functions"
   :description (format nil "Manage deterministic profiling of specific ~
                            functions. Tracks exact call counts and time ~
                            spent. Use 'start' to begin profiling functions, ~
                            'report' to see results, 'stop' to end profiling.")
   :schema `(("type" . "object")
             ("required" . ("action"))
             ("properties"
              . (("action"
                  . (("type" . "string")
                     ("description"
                      . "Action: start, stop, report, reset, or status")
                     ("enum" . ("start" "stop" "report" "reset" "status"))))
                 ("functions"
                  . (("type" . "array")
                     ("items" . (("type" . "string")))
                     ("description"
                      . "Function names to profile (for 'start' action)")))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Package name - profile all functions in ~
                                     this package (for 'start' action)")))))))
   :handler (lambda (args)
              (let* ((action-str (cdr (assoc "action" args :test #'string=)))
                     (action (string-to-keyword
                              action-str
                              '(:start :stop :report :reset :status)))
                     (functions (cdr (assoc "functions" args :test #'string=)))
                     (package (cdr (assoc "package" args :test #'string=))))
                (handler-case
                    (format-profile-functions-result
                     (introspect-profile-functions action
                                                   :functions functions
                                                   :package package))
                  (error (e)
                    (format nil "Profiling error: ~A" e))))))

  ;; memory-report: Get memory usage and GC statistics
  (cl-mcp:register-tool server "memory-report"
   :description (format nil "Get detailed memory usage report including heap ~
                            statistics and garbage collection information. ~
                            Useful for understanding memory consumption and ~
                            GC behavior.")
   :schema `(("type" . "object")
             ("properties"
              . (("verbosity"
                  . (("type" . "string")
                     ("description"
                      . "Detail level: default, detailed (t), or minimal (nil)")
                     ("enum" . ("default" "detailed" "minimal"))))
                 ("gc-first"
                  . (("type" . "boolean")
                     ("description"
                      . ,(format nil "Run garbage collection before reporting ~
                                     (default: false)")))))))
   :handler (lambda (args)
              (let* ((verbosity-str (cdr (assoc "verbosity" args :test
                                          #'string=)))
                     (verbosity (cond ((string-equal verbosity-str "detailed")
                                       t)
                                      ((string-equal verbosity-str "minimal")
                                       nil)
                                      (t :default)))
                     (gc-first (cdr (assoc "gc-first" args :test #'string=))))
                (handler-case
                    (format-memory-report
                     (introspect-memory-report :verbosity verbosity :gc-first
                      gc-first))
                  (error (e)
                    (format nil "Memory report error: ~A" e))))))

  ;; allocation-profile: Profile memory allocations
  (cl-mcp:register-tool server "allocation-profile"
   :description (format nil "Profile memory allocation in code. Shows where ~
                            memory is being allocated, helping identify ~
                            allocation hot spots and potential memory ~
                            optimization opportunities.")
   :schema `(("type" . "object")
             ("required" . ("code"))
             ("properties"
              . (("code"
                  . (("type" . "string")
                     ("description"
                      . "Common Lisp code to profile for allocations")))
                 ("max-samples"
                  . (("type" . "integer")
                     ("description"
                      . ,(format nil "Maximum allocation samples to collect ~
                                     (default: 1000)"))))
                 ("package"
                  . (("type" . "string")
                     ("description"
                      . ,(format nil "Package context for evaluation ~
                                     (default: CL-USER)")))))))
   :handler (lambda (args)
              (let* ((code (cdr (assoc "code" args :test #'string=)))
                     (max-samples (or (cdr (assoc "max-samples" args :test
                                            #'string=)) 1000))
                     (package (or (cdr (assoc "package" args :test #'string=))
                               "CL-USER")))
                (handler-case
                    (format-allocation-profile-result
                     (introspect-allocation-profile code
                                                    :max-samples max-samples
                                                    :package package))
                  (error (e)
                    (format nil "Allocation profiling error: ~A" e))))))

  ;; ========================================================================
  ;; Parenthesis Matching Tool
  ;; ========================================================================

  (cl-mcp:register-tool server "match-paren"
   :description (format nil "Find the matching parenthesis in Lisp source ~
                            code. Given a cursor position on a paren, returns ~
                            the position of its match with surrounding ~
                            context. Essential for navigating nested Lisp ~
                            expressions.")
   :schema `(("type" . "object")
             ("required" . ("code" "line" "column"))
             ("properties"
              . (("code"
                  . (("type" . "string") ("description" . "Lisp source code")))
                 ("line"
                  . (("type" . "integer")
                     ("description" .
                      "1-based line number of the parenthesis")))
                 ("column"
                  . (("type" . "integer")
                     ("description"
                      . "0-based column number of the parenthesis"))))))
   :handler (lambda (args)
              (let ((code (cdr (assoc "code" args :test #'string=)))
                    (line (cdr (assoc "line" args :test #'string=)))
                    (column (cdr (assoc "column" args :test #'string=))))
                (cond
                  ((not (stringp code))
                   "Error: 'code' parameter must be a string")
                  ((not (integerp line))
                   "Error: 'line' parameter must be an integer")
                  ((not (integerp column))
                   "Error: 'column' parameter must be an integer")
                  (t (format-match-result
                      (find-matching-paren code line column)))))))

  ;; ========================================================================
  ;; Telos Intent Introspection Tools (only when telos is loaded)
  ;; ========================================================================

  ;; telos-list-features: List all defined features
  (cl-mcp:register-tool server "telos-list-features"
   :description (format nil "List all telos features defined in loaded ~
                            systems. Features organize code by purpose and ~
                            provide queryable intent. Returns nothing if ~
                            telos is not loaded.")
   :schema `(("type" . "object")
             ("properties"
              . (("filter"
                  . (("type" . "string")
                     ("description"
                      . "Optional substring to filter feature names"))))))
   :handler (lambda (args)
              (let ((filter (cdr (assoc "filter" args :test #'string=))))
                (format-list-features (introspect-list-features filter)))))

  ;; telos-feature-intent: Get full intent for a feature
  (cl-mcp:register-tool server "telos-feature-intent"
   :description (format nil "Get the full intent definition for a telos ~
                            feature, including purpose, goals, constraints, ~
                            assumptions, and failure modes.")
   :schema `(("type" . "object")
             ("required" . ("feature"))
             ("properties"
              . (("feature"
                  . (("type" . "string")
                     ("description"
                      . "Feature name (e.g., 'rrd-memory-backend')"))))))
   :handler (lambda (args)
              (let ((feature-name (cdr (assoc "feature" args :test #'string=))))
                (format-feature-intent
                 (introspect-feature-intent feature-name)
                 feature-name))))

  ;; telos-get-intent: Get intent for any symbol
  (cl-mcp:register-tool server "telos-get-intent"
   :description (format nil "Get the intent attached to a function, class, or ~
                            condition. Shows purpose, role, assumptions, and ~
                            failure modes.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Symbol name to query")))
                 ("package"
                  . (("type" . "string")
                     ("description" .
                      "Package name (default: current package)"))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "name" args :test #'string=)))
                    (package (cdr (assoc "package" args :test #'string=))))
                (format-get-intent (introspect-get-intent name package)))))

  ;; telos-intent-chain: Trace intent from symbol to root feature
  (cl-mcp:register-tool server "telos-intent-chain"
   :description (format nil "Trace the intent hierarchy from a function or ~
                            class up to its root feature. Shows how code fits ~
                            into the larger design.")
   :schema `(("type" . "object")
             ("required" . ("name"))
             ("properties"
              . (("name"
                  . (("type" . "string")
                     ("description" . "Symbol name to trace")))
                 ("package"
                  . (("type" . "string")
                     ("description" .
                      "Package name (default: current package)"))))))
   :handler (lambda (args)
              (let ((name (cdr (assoc "name" args :test #'string=)))
                    (package (cdr (assoc "package" args :test #'string=))))
                (format-intent-chain (introspect-intent-chain name package)))))

  ;; telos-feature-members: List members of a feature
  (cl-mcp:register-tool server "telos-feature-members"
   :description "List all functions and classes that belong to a telos feature."
   :schema `(("type" . "object")
             ("required" . ("feature"))
             ("properties"
              . (("feature"
                  . (("type" . "string")
                     ("description" . "Feature name to query"))))))
   :handler (lambda (args)
              (let ((feature-name (cdr (assoc "feature" args :test #'string=))))
                (format-feature-members
                 (introspect-feature-members feature-name)
                 feature-name))))

  ;; telos-feature-decisions: Get decisions for a feature
  (cl-mcp:register-tool server "telos-feature-decisions"
   :description (format nil "Get the decisions recorded for a telos feature. ~
                            Shows what was chosen, what was rejected, and ~
                            why. Decisions capture the rationale behind ~
                            design choices.")
   :schema `(("type" . "object")
             ("required" . ("feature"))
             ("properties"
              . (("feature"
                  . (("type" . "string")
                     ("description" .
                      "Feature name to query decisions for"))))))
   :handler (lambda (args)
              (let ((feature-name (cdr (assoc "feature" args :test #'string=))))
                (format-feature-decisions
                 (introspect-feature-decisions feature-name)
                 feature-name))))

  ;; telos-list-decisions: List all decisions across features
  (cl-mcp:register-tool server "telos-list-decisions"
   :description (format nil "List all recorded decisions across all telos ~
                            features. Shows a summary of what was chosen and ~
                            rejected for each feature.")
   :schema `(("type" . "object")
             ("properties" . ,(make-hash-table :test #'equal)))
   :handler (lambda (args)
              (declare (ignore args))
              (format-list-decisions (introspect-list-decisions)))))

;;; ==========================================================================
;;; Usage Guide Content
;;; ==========================================================================

(defun get-usage-guide-content ()
  "Return the usage guide for effective MCP server usage."
  (format nil "# CL-MCP-Server Usage Guide

## Rule 0: Don't guess — ask the image

Before calling ANY function you have not called before in this session,
retrieve its signature. Guessing feels cheaper than a tool call. It is not:
a wrong guess costs an error, a re-read, and a retry, and silently wrong
guesses cost far more. One lookup is cheaper than one wrong guess.

| Before you... | Call | Why |
|---------------|------|-----|
| call an unfamiliar function | `describe-symbol` | real lambda list, not a ~
   remembered one |
| call a generic function with a mode/algorithm/kind argument | ~
   `describe-generic-function` | EQL specializers enumerate the accepted ~
   values; the lambda list cannot |
| rely on a standard CL operator's edge-case behaviour | `hyperspec-lookup` | ~
   authoritative semantics |
| grep for where something is defined | `find-definition-source` | asks the ~
   image, exact |
| write a .lisp file | `write-lisp-file` | fail-closed: invalid content is ~
   never written |
| guess whether a name exists | `apropos-search` | cheap discovery |
| wonder what a value contains | `inspect-object` | slots and elements, ~
   navigable |
| wonder what a call did | `trace-call` | the actual arguments and returns |
| want to recover from an error | `evaluate-with-restarts` | the condition ~
   stays live |
| touch a RUNNING service | `remote-connect` then `remote-eval` | read-only; ~
   mutations refused |
| wonder what you did to a service | `remote-ledger` | every call, refusals ~
   included |
| inspect a value on a service | `remote-inspect` | one level; retains nothing |
| redefine on a live service | `remote-arm` first | needs a pinned ~
   allowlist entry |
| finish with a service | `remote-disconnect` cleanup=true | sweeps residue |

The image knows. Ask it.

## Quick Start

This server provides a persistent Common Lisp REPL accessible via MCP tools.
Definitions persist across calls within a session.

## Available Tools

| Tool | Purpose | When to Use |
|------|---------|-------------|
| evaluate-lisp | Execute code, persist definitions | Main development tool |
| describe-generic-function | Methods + EQL specializers of a GF | BEFORE ~
   calling a GF with a mode/algorithm arg |
| hyperspec-lookup | CLHS URL for a standard symbol | Authoritative semantics ~
   of CL operators |
| find-definition-source | File and line of a definition | Instead of grepping ~
   the tree |
| write-lisp-file | Validate, write, compile in one call | ~
   Creating/overwriting .lisp files |
| evaluate-with-restarts | Suspend a live condition | Recovering from an ~
   error, not just reading it |
| invoke-restart | Choose a restart on a suspension | CONTINUE resumes the ~
   computation in place |
| inspect-object | Inspect a value, navigably | Understanding what data ~
   actually holds |
| trace-call | Trace a form, scoped to one call | What did this call, with ~
   what, returning what |
| macrostep | One expansion at a time | Macros that expand into other macros |
| who-specializes | Methods on a class, all GFs | The full protocol a class ~
   participates in |
| validate-syntax | Check paren balance, syntax | BEFORE saving files |
| remote-connect | Register a live SWANK target | Working against a running ~
   service |
| remote-eval | Evaluate on a running service | Reading live state; mutations ~
   are refused |
| remote-inspect | Inspect a value on a service | Slots and elements, ~
   optionally navigable |
| remote-ledger | Audit of every remote call | Before trusting, and after an ~
   incident |
| compile-form | Type check without execution | Pre-commit verification |
| describe-symbol | Inspect symbols | Understanding APIs |
| apropos-search | Find symbols by pattern | Discovering functions |
| macroexpand-form | Expand macros | Debug macro usage |
| time-execution | Profile with timing | Performance analysis |
| describe-last-error | Get last error details | After an error occurs |
| get-backtrace | Get error stack trace | Diagnosing errors |
| class-info | Inspect CLOS classes | Understanding class structure |
| find-methods | Find methods on a class | Discovering class operations |
| describe-system | Get ASDF system info | Before loading systems |
| system-dependencies | Get dependency graph | Understanding dependencies |
| list-local-systems | Find local systems | Discovering available systems |
| quickload | Load via Quicklisp | Loading external libraries |
| quicklisp-search | Search Quicklisp | Finding libraries |
| load-file | Load a Lisp file | Loading individual files |
| profile-code | Statistical profiling | Finding performance hot spots |
| profile-functions | Deterministic profiling | Exact timing of specific ~
   functions |
| memory-report | Memory usage stats | Understanding memory consumption |
| allocation-profile | Allocation profiling | Finding allocation hot spots |
| telos-list-features | List intent features | Understanding code organization |
| telos-feature-intent | Get feature intent | Understanding WHY code exists |
| telos-get-intent | Get symbol intent | Purpose of function/class |
| telos-intent-chain | Trace intent hierarchy | Code to feature relationship |
| telos-feature-members | List feature members | What belongs to a feature |
| telos-feature-decisions | Get feature decisions | Why design choices were ~
   made |
| telos-list-decisions | List all decisions | Overview of all design decisions |
| list-definitions | Show session state | Review what's defined |
| reset-session | Clear all state | Start fresh |

## Recommended Workflow

### 1. Incremental Development
Build up code piece by piece, testing as you go:

```
evaluate-lisp: (defun helper (x) (1+ x))     ; Define
evaluate-lisp: (helper 5)                     ; Test -> 6
evaluate-lisp: (defun main (lst) (mapcar #'helper lst))
evaluate-lisp: (main '(1 2 3))                ; Test -> (2 3 4)
```

### 2. Validate Before Save (CRITICAL)
ALWAYS validate syntax before writing Lisp files:

```
1. Prepare new file content
2. Call validate-syntax with full content
3. If valid: save file
4. If invalid: fix errors, repeat step 2
```

This prevents parenthesis mismatches that are hard to debug.

### 3. Explore Before Implementing
Use introspection to understand existing code:

```
apropos-search: pattern=\"hash\"       ; Find hash-related functions
describe-symbol: name=\"gethash\"      ; Understand the API
```

### 4. Type Check Before Commit
Use compile-form for thorough checking:

```
compile-form catches type errors that evaluate-lisp misses
```

## Common Patterns

### Define and Test
```lisp
evaluate-lisp: (defun factorial (n)
                 (if (<= n 1) 1 (* n (factorial (1- n)))))
evaluate-lisp: (mapcar #'factorial '(1 2 3 4 5))
```

### Capture Timing
```lisp
evaluate-lisp with capture-time=true for timing info
```

### Package Context
```lisp
evaluate-lisp with package=\"MY-PACKAGE\" for specific package context
```

## Anti-Patterns to Avoid

1. **Don't save without validation** - Always call validate-syntax first
2. **Don't write large untested code** - Build incrementally
3. **Don't guess APIs** - Use apropos-search and describe-symbol
4. **Don't ignore compile warnings** - Use compile-form

## Error Recovery

- Syntax errors: Use validate-syntax to find the issue
- Runtime errors: Server catches all errors, won't crash
- Lost state: Use list-definitions to see what's defined
- Fresh start: Use reset-session

## Session Persistence

- Functions, variables, macros persist across calls
- Loaded systems (via load-system) persist
- Package context can be set per-call

Call list-definitions to see current session state."))
