;;; tests/remote-config-tests.lisp
;;; ABOUTME: Tests for the armable-target allowlist

(in-package #:cl-mcp-server-tests)

;; SB-POSIX is not loaded by the test system on its own; SETENV is used
;; below, so the package must exist when the reader reaches that form.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(def-suite remote-config-tests
  :description "Allowlist file and environment precedence"
  :in cl-mcp-server-tests)

(in-suite remote-config-tests)

(defmacro with-config ((&key file env (bb-env nil)) &body body)
  "Run BODY with a temporary config FILE and environment override ENV.
FILE is written verbatim; NIL means no file exists. ENV is the value of
CL_MCP_ARMABLE_TARGETS; :unset means the variable is absent. BB-ENV is
the plist standing in for the blackboard variables
(CL_MCP_BLACKBOARD_HOST, ...); :unset means consult the real
environment, and the default NIL means none of them is set."
  `(let* ((dir (merge-pathnames
                (format nil "cl-mcp-test-~D/" (random 100000))
                #p"/tmp/"))
          (path (merge-pathnames "config.sexp" dir)))
     (unwind-protect
          (progn
            (ensure-directories-exist dir)
            (when ,file
              (with-open-file (s path :direction :output
                                      :if-exists :supersede)
                (write-string ,file s)))
            (let ((cl-mcp-server.remote-config::*config-path* path)
                  (cl-mcp-server.remote-config::*env-override*
                    ,(if (eq env :unset) nil env))
                  (cl-mcp-server.remote-config::*blackboard-env* ,bb-env))
              (cl-mcp-server.remote-config:reload-config)
              ,@body))
       (ignore-errors (uiop:delete-directory-tree
                       dir :validate t :if-does-not-exist :ignore)))))

(test no-config-means-nothing-is-armable
  "A missing file is not an error; it means nothing may be armed"
  (with-config (:file nil :env :unset)
    (is (null (cl-mcp-server.remote-config:armable-targets)))
    (is-false (cl-mcp-server.remote-config:armable-target-p "anything"))))

(test file-names-armable-targets
  (with-config (:file "(:armable-targets (\"scratch\" \"dev\"))" :env :unset)
    (is-true (cl-mcp-server.remote-config:armable-target-p "scratch"))
    (is-true (cl-mcp-server.remote-config:armable-target-p "dev"))
    (is-false (cl-mcp-server.remote-config:armable-target-p "prod"))))

(test env-replaces-file-entirely
  "Override REPLACES rather than merges: merge cannot express removal"
  (with-config (:file "(:armable-targets (\"scratch\"))" :env "other")
    (is-true (cl-mcp-server.remote-config:armable-target-p "other"))
    (is-false (cl-mcp-server.remote-config:armable-target-p "scratch"))))

(test empty-env-means-nothing-armable
  "The escape hatch: an empty override disables arming entirely"
  (with-config (:file "(:armable-targets (\"scratch\"))" :env "")
    (is (null (cl-mcp-server.remote-config:armable-targets)))))

(test env-list-is-comma-separated-and-trimmed
  (with-config (:file nil :env " a , b ,c ")
    (is (equal '("a" "b" "c")
               (cl-mcp-server.remote-config:armable-targets)))))

(test malformed-config-is-reported-not-swallowed
  "A config that fails to parse must not silently become one that permits
nothing: the two are indistinguishable to the user at the moment it matters"
  (signals cl-mcp-server.remote-config:config-error
    (with-config (:file "(:armable-targets (\"unclosed" :env :unset)
      nil)))

(test read-eval-is-disabled
  "#. in a config file would be arbitrary code execution at startup.

The payload must SUCCEED if evaluated, not throw. With (error \"pwned\") the
test passed either way: *read-eval* nil makes the reader signal, and
*read-eval* t makes the payload itself signal, and both become a
config-error. A payload that quietly returns a value is the only version
that can tell the two worlds apart."
  (handler-case
      (with-config (:file "(:armable-targets (#.(cl:string 'cl-user::pwned)))"
                    :env :unset)
        ;; Reached only if #. was evaluated and produced a usable string,
        ;; i.e. read-eval executed code from the config file.
        (is-false (cl-mcp-server.remote-config:armable-target-p "PWNED")
                  "read-eval executed the payload in the config file"))
    (cl-mcp-server.remote-config:config-error ()
      ;; The expected path: the reader refused #. outright.
      (is-true t))))

(test blackboard-target-is-the-config-file-s-plist
  "The :blackboard key beside :armable-targets; both are read from the
one form, and the allowlist is unchanged by the second key"
  (with-config (:file "(:armable-targets (\"scratch\")
 :blackboard (:host \"127.0.0.1\" :port 1 :role \"claude-code\"))"
                :env :unset)
    (is-true (cl-mcp-server.remote-config:armable-target-p "scratch"))
    (is (equal '(:host "127.0.0.1" :port 1 :role "claude-code")
               (cl-mcp-server.remote-config:blackboard-target)))))

(test no-blackboard-key-means-no-blackboard-tools
  "Absent key, absent file: NIL, so nothing is loaded and nothing is
registered. The environment override does not reach this key."
  (with-config (:file "(:armable-targets (\"scratch\"))" :env "other")
    (is (null (cl-mcp-server.remote-config:blackboard-target))))
  (with-config (:file nil :env :unset)
    (is (null (cl-mcp-server.remote-config:blackboard-target)))))

(test blackboard-registry-splits-paths-as-the-system-does
  "In order and ahead of what was there; a drive letter's colon is part
of its path (#10000)"
  (let ((asdf:*central-registry* '(#p"/there/")))
    (cl-mcp-server::%blackboard-registry
     #-win32 "/a/one:/a/two/::"
     #+win32 "C:/a/one;C:/a/two/;;")
    (is (equal #-win32 '(#p"/a/one/" #p"/a/two/" #p"/there/")
               #+win32 '(#p"C:/a/one/" #p"C:/a/two/" #p"/there/")
               asdf:*central-registry*))
    (cl-mcp-server::%blackboard-registry "")
    (cl-mcp-server::%blackboard-registry nil)
    (is (= 3 (length asdf:*central-registry*)))))

;;; ==========================================================================
;;; Pins (GH #12)
;;; ==========================================================================

(test file-pins-a-name-to-an-endpoint
  "A pinned entry and a bare one, side by side: both are listed, only the
pinned one has an endpoint"
  (with-config (:file "(:armable-targets
                         ((\"dev\" :host \"10.0.0.2\" :port 4107) \"bare\"))"
                :env :unset)
    (is (equal '("10.0.0.2" 4107)
               (multiple-value-list
                (cl-mcp-server.remote-config:armable-pin "dev"))))
    (is (null (cl-mcp-server.remote-config:armable-pin "bare")))
    (is-true (cl-mcp-server.remote-config:armable-target-p "bare"))
    (is (equal '("dev" "bare")
               (cl-mcp-server.remote-config:armable-targets)))))

(test a-pin-without-a-host-means-loopback
  "The same default as remote-connect's"
  (with-config (:file "(:armable-targets ((\"dev\" :port 4107)))"
                :env :unset)
    (is (equal '("127.0.0.1" 4107)
               (multiple-value-list
                (cl-mcp-server.remote-config:armable-pin "dev"))))))

(test malformed-pins-are-reported-not-swallowed
  "Each would otherwise pin the wrong endpoint or none: :hots is a typo
that would silently mean 127.0.0.1"
  (dolist (entry '("(\"dev\" :host \"h\")"
                   "(\"dev\" :port \"4107\")"
                   "(\"dev\" :hots \"h\" :port 4107)"
                   "(\"dev\" :port)"
                   "(\"dev\" :port 0)"))
    (signals cl-mcp-server.remote-config:config-error
      (with-config (:file (format nil "(:armable-targets (~A))" entry)
                    :env :unset)
        nil))))

(test a-name-listed-twice-is-an-error
  "Two pins for one name: which endpoint it means is unknowable"
  (signals cl-mcp-server.remote-config:config-error
    (with-config (:file "(:armable-targets (\"dev\"
                                            (\"dev\" :port 4107)))"
                  :env :unset)
      nil)))

(test env-pins-with-name-at-host-colon-port
  (with-config (:file nil :env "dev@10.0.0.2:4107, bare")
    (is (equal '("10.0.0.2" 4107)
               (multiple-value-list
                (cl-mcp-server.remote-config:armable-pin "dev"))))
    (is (null (cl-mcp-server.remote-config:armable-pin "bare")))
    (is (equal '("dev" "bare")
               (cl-mcp-server.remote-config:armable-targets)))))

(test malformed-env-pins-are-reported
  (dolist (env '("dev@10.0.0.2" "dev@10.0.0.2:" "dev@:4107" "@h:4107"
                 "dev@h:port" "dev@h:-1"))
    (signals cl-mcp-server.remote-config:config-error
      (with-config (:file nil :env env) nil))))

;;; ==========================================================================
;;; Per-session blackboard overrides (GH #17, #10)
;;; ==========================================================================

(defparameter +blackboard-file+
  "(:blackboard (:host \"127.0.0.1\" :port 1 :role \"claude-code\"
                 :instance \"main\"))")

(defun blackboard-config-error-naming-p (variable thunk)
  "Did THUNK signal CONFIG-ERROR whose report names VARIABLE?"
  (handler-case
      (progn (funcall thunk) nil)
    (cl-mcp-server.remote-config:config-error (c)
      (and (search variable (princ-to-string c)) t))))

(test blackboard-env-unset-keeps-the-file-s-target
  (with-config (:file +blackboard-file+ :bb-env nil)
    (is (equal '(:host "127.0.0.1" :port 1 :role "claude-code"
                 :instance "main")
               (cl-mcp-server.remote-config:blackboard-target)))))

(test blackboard-env-host-replaces-host
  (with-config (:file +blackboard-file+ :bb-env '(:host "100.64.0.10"))
    (let ((target (cl-mcp-server.remote-config:blackboard-target)))
      (is (equal "100.64.0.10" (getf target :host)))
      (is (= 1 (getf target :port)))
      (is (equal "claude-code" (getf target :role)))
      (is (equal "main" (getf target :instance))))))

(test blackboard-env-port-replaces-port
  (with-config (:file +blackboard-file+ :bb-env '(:port "4021"))
    (let ((target (cl-mcp-server.remote-config:blackboard-target)))
      (is (= 4021 (getf target :port)))
      (is (equal "127.0.0.1" (getf target :host))))))

(test blackboard-env-role-replaces-role
  (with-config (:file +blackboard-file+ :bb-env '(:role "reviewer"))
    (is (equal "reviewer"
               (getf (cl-mcp-server.remote-config:blackboard-target)
                     :role)))))

(test blackboard-env-empty-strings-are-unset
  (with-config (:file +blackboard-file+
                :bb-env '(:host "" :port "" :role ""))
    (is (equal '(:host "127.0.0.1" :port 1 :role "claude-code"
                 :instance "main")
               (cl-mcp-server.remote-config:blackboard-target)))))

(test blackboard-env-without-a-file-key-registers-nothing
  "The file's key is the switch: no key, no target, whatever the
environment says."
  (with-config (:file "(:armable-targets ())"
                :bb-env '(:host "100.64.0.10" :port "4020"))
    (is (null (cl-mcp-server.remote-config:blackboard-target)))))

(test blackboard-env-bad-port-is-a-config-error
  (dolist (port '("abc" "0" "65536" "-1" " 4020" "4020x"))
    (is-true (blackboard-config-error-naming-p
              "CL_MCP_BLACKBOARD_PORT"
              (lambda ()
                (with-config (:file +blackboard-file+
                              :bb-env (list :port port))
                  (cl-mcp-server.remote-config:blackboard-target))))
             "~S was accepted as a port" port)))

(test blackboard-env-bad-host-is-a-config-error
  (dolist (host (list "a b" (format nil "a~%b")))
    (is-true (blackboard-config-error-naming-p
              "CL_MCP_BLACKBOARD_HOST"
              (lambda ()
                (with-config (:file +blackboard-file+
                              :bb-env (list :host host))
                  (cl-mcp-server.remote-config:blackboard-target))))
             "~S was accepted as a host" host)))

(test blackboard-env-bad-role-is-a-config-error
  (is-true (blackboard-config-error-naming-p
            "CL_MCP_BLACKBOARD_ROLE"
            (lambda ()
              (with-config (:file +blackboard-file+
                            :bb-env '(:role "a b"))
                (cl-mcp-server.remote-config:blackboard-target))))))

(test blackboard-env-does-not-mutate-the-file-form
  (with-config (:file +blackboard-file+ :bb-env '(:host "100.64.0.10"))
    (is (equal "100.64.0.10"
               (getf (cl-mcp-server.remote-config:blackboard-target)
                     :host)))
    (let ((cl-mcp-server.remote-config::*blackboard-env* nil))
      (cl-mcp-server.remote-config:reload-config)
      (is (equal "127.0.0.1"
                 (getf (cl-mcp-server.remote-config:blackboard-target)
                       :host))))))

(test blackboard-env-reads-the-real-environment-when-unset
  (sb-posix:setenv "CL_MCP_BLACKBOARD_HOST" "100.64.0.11" 1)
  (unwind-protect
       (with-config (:file +blackboard-file+ :bb-env :unset)
         (is (equal "100.64.0.11"
                    (getf (cl-mcp-server.remote-config:blackboard-target)
                          :host))))
    (sb-posix:unsetenv "CL_MCP_BLACKBOARD_HOST")))

(test register-blackboard-with-a-bad-override-registers-nothing
  (with-config (:file +blackboard-file+ :bb-env '(:port "abc"))
    (let ((loaded-before (asdf:component-loaded-p "blackboard/mcp")))
      (is (null (cl-mcp-server::%register-blackboard (make-test-server))))
      (is (eq loaded-before
              (asdf:component-loaded-p "blackboard/mcp"))))))
