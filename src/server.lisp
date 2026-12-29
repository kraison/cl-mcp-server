;;; src/server.lisp
;;; ABOUTME: CL-MCP-Server entry point — REPL tools over MCP

(in-package #:cl-mcp-server)

;;; The blackboard's tools, registered only when the config file names
;;; a target. FIND-SYMBOL rather than a direct call: this system's
;;; :DEPENDS-ON must not grow a blackboard entry -- the blackboard
;;; brings cl-llm and graph-db with it -- so the names are resolved at
;;; run time, after the conditional load. See docs/how-to/blackboard.md.

(defvar *blackboard-pool* nil
  "The connection pool the registered blackboard tools share, or NIL.")

(defun %blackboard-registry
    (&optional (registry (uiop:getenv "BLACKBOARD_ASDF_REGISTRY")))
  "Push the trees REGISTRY names onto ASDF's central registry, ahead of
everything else. Without it the load resolves an older engine from
quicklisp's local-projects and fails. The trees are separated as the
system separates a list of paths: colons, or semicolons on Windows."
  (when (and registry (plusp (length registry)))
    (dolist (dir (reverse (uiop:split-string
                           registry
                           :separator (string
                                       (uiop:inter-directory-separator)))))
      (when (plusp (length dir))
        (pushnew (uiop:ensure-directory-pathname dir)
                 asdf:*central-registry* :test #'equal)))))

(defun %blackboard-symbol (name)
  (or (find-symbol name "BLACKBOARD.MCP")
      (error "blackboard/mcp loaded but ~A is missing" name)))

(defun %close-blackboard ()
  "Say goodbye on the pool at exit. Never signals."
  (let ((pool *blackboard-pool*))
    (when pool
      (setf *blackboard-pool* nil)
      (ignore-errors
       (funcall (%blackboard-symbol "CLOSE-BLACKBOARD-TOOLS") pool)))))

(defun %register-blackboard (server)
  "Register the blackboard's tools on SERVER when the config file names
a :blackboard target; log one line to stderr and carry on when the
target is malformed, the system will not load, or the registrar
signals. Returns the tool names, or NIL."
  (handler-case
      (let ((target (cl-mcp-server.remote-config:blackboard-target)))
        (when target
          (%blackboard-registry)
          (let ((*standard-output* *error-output*)
                (*trace-output* *error-output*))
            (asdf:load-system "blackboard/mcp"))
          (multiple-value-bind (pool names)
              (funcall (%blackboard-symbol "REGISTER-BLACKBOARD-TOOLS")
                       server target)
            (setf *blackboard-pool* pool)
            (pushnew '%close-blackboard sb-ext:*exit-hooks*)
            names)))
    (error (c)
      (format *error-output*
              "~&cl-mcp-server: blackboard tools not registered: ~A~%"
              c)
      (finish-output *error-output*)
      nil)))

(defun start (&key (input *standard-input*) (output *standard-output*))
  "Start the CL REPL MCP server. Reads from stdin, writes to stdout.

INPUT and OUTPUT default to the real stdio. Keyword defaults are
evaluated before the body, so they capture the true pipe before
INSTALL-PROCESS-GUARDS points the global streams at stderr: the
transport keeps the client, and stray output goes to stderr."
  (install-process-guards)
  ;; SBCL attributes anything EVAL'd here to the file being loaded, this
  ;; launcher, so who-calls can say "defined in this session" instead.
  (setf cl-mcp-server.introspection:*session-source-pathname*
        *load-truename*)
  (let ((server (cl-mcp:make-server :name "cl-mcp-server" :version "0.4.4"))
        (session (make-session)))
    (with-session (session)
      (cl-mcp-server.tools:define-builtin-tools server session)
      (%register-blackboard server)
      (cl-mcp:run-server server :input input :output output))))
