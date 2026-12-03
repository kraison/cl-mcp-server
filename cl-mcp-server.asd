;;; cl-mcp-server.asd
;;; ABOUTME: ASDF system definition for CL-MCP-Server

(asdf:defsystem #:cl-mcp-server
  :description "Model Context Protocol server for Common Lisp evaluation"
  :author "Abhijit Rao <quasi@quasilabs.in>"
  :license "MIT"
  :version "0.4.4"
  :serial t
  :depends-on (#:cl-mcp            ; MCP protocol framework
               #:alexandria        ; Utilities
               #:bordeaux-threads  ; Threading
               #:usocket           ; SWANK client transport
               #:trivial-backtrace) ; Portable backtraces
  :components ((:module "src"
                :components
                ((:file "packages")
                 (:file "conditions")
                 (:file "error-format")
                 (:file "session")
                 (:file "evaluator")
                 (:file "introspection")
                 (:file "asdf-tools")
                 (:file "profiling-tools")
                 (:file "telos-tools")
                 (:file "paren-tools")
                 (:file "file-tools")
                 (:file "hyperspec-data")
                 (:file "hyperspec")
                 (:file "quicklisp-tools")
                 (:file "restarts")
                 (:file "inspector")
                 (:file "trace-tools")
                 (:file "swank-protocol")
                 (:file "remote-config")
                 (:file "remote")
                 (:file "remote-inspect")
                 (:file "tools")
                 (:file "stdio-guard")
                 (:file "server"))))
  :in-order-to ((asdf:test-op (asdf:test-op #:cl-mcp-server/tests))))

(asdf:defsystem #:cl-mcp-server/tests
  :description "Tests for CL-MCP-Server that need nothing beyond fiveam"
  :depends-on (#:cl-mcp-server
               #:fiveam)
  :components ((:module "tests"
                :components
                ((:file "packages")
                 (:file "error-format-tests")
                 (:file "session-tests")
                 (:file "evaluator-tests")
                 (:file "tools-tests")
                 (:file "introspection-tests")
                 (:file "asdf-tools-tests")
                 (:file "profiling-tools-tests")
                 (:file "paren-tools-tests")
                 (:file "file-tools-tests")
                 (:file "hyperspec-tests")
                 (:file "quicklisp-tools-tests")
                 (:file "remote-config-tests")
                 (:file "remote-tests")
                 (:file "remote-inspect-tests")
                 (:file "integration-tests")
                 (:file "transport-isolation-tests"))))
  ;; Run the named suite, NOT fiveam:run-all-tests. run-all-tests is
  ;; image-global: in a shared REPL it also runs cl-mcp's and any other
  ;; loaded system's suites, so this system's test-op could fail on someone
  ;; else's test and reported their passes as ours. See issue #4.
  ;;
  ;; The suite must be named by the symbol interned in the test package, not
  ;; the keyword :cl-mcp-server-tests. FiveAM looks suites up by symbol
  ;; identity, so a name that matches nothing runs nothing -- and run!
  ;; returns T for a suite it cannot find, which is green CI over 0 tests.
  ;; Hence the explicit NULL check below rather than trusting the result.
  ;;
  ;; The telos and swank suites live in separate systems, pulled in as
  ;; real dependencies of THIS system's test-op -- but only when telos or
  ;; swank is actually installed. Deciding at read time keeps it a
  ;; dependency rather than a load inside PERFORM, which ASDF deprecates as
  ;; recursive OPERATE.
  ;;
  ;; They used to sit in this system behind a plain :depends-on, which meant
  ;; a machine without telos could not load it at all: 0 checks ran rather
  ;; than 1181. See issue #1.
  :in-order-to
  #.(let ((extras
            (loop for (library system)
                    in '(("telos" #:cl-mcp-server/tests-telos)
                         ("swank" #:cl-mcp-server/tests-swank))
                  if (asdf:find-system library nil)
                    collect system
                  else
                    do (format *error-output*
                               "~&; cl-mcp-server: ~A is not installed, so ~
                                its test suites are skipped.~%; Every other ~
                                suite still runs.~%" library))))
      (when extras
        `((asdf:test-op (asdf:load-op ,@extras)))))
  :perform (asdf:test-op (o c)
             (let ((suite (find-symbol "CL-MCP-SERVER-TESTS"
                                       "CL-MCP-SERVER-TESTS")))
               (unless suite
                 (error "cl-mcp-server: test suite symbol not found; the ~
                         tests did not load"))
               (unless (uiop:symbol-call :fiveam :run! suite)
                 (error "cl-mcp-server test suite failed")))))

(asdf:defsystem #:cl-mcp-server/tests-telos
  :description "Telos-dependent tests, separated so a missing telos cannot
take the rest of the suite down"
  :depends-on (#:cl-mcp-server/tests
               ;; Test-only, and deliberately the real library rather than a
               ;; mock: telos keys its registries by symbols interned in each
               ;; feature's own defining package, and a mock would drift from
               ;; that shape exactly as the wrapper once did -- which is the
               ;; bug these tests exist to catch.
               #:telos)
  :components ((:module "tests"
                :components
                ((:file "telos-fixture")
                 (:file "telos-tools-tests")))))

(asdf:defsystem #:cl-mcp-server/tests-swank
  :description "Round trips against a real SWANK server, separated so a
missing swank cannot take the rest of the suite down"
  :depends-on (#:cl-mcp-server/tests
               ;; The real server, not a fixture: a model of the protocol
               ;; written from our reading of it shares our misreading
               ;; (GH #11).
               #:swank)
  :components ((:module "tests"
                :components
                ((:file "swank-wire-tests")))))
