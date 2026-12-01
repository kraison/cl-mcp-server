#!/bin/sh
# Run cl-mcp-server's FiveAM suite from this checkout in a fresh SBCL and
# exit non-zero when any check fails (asdf:test-system always exits 0).
# This checkout goes first on ASDF's central registry, and the run stops
# (exit 3) if the system still loads from elsewhere: a worktree's .asd
# otherwise loses to the one quicklisp's local-projects links.
cd "$(dirname "$0")/.." || exit 2
exec sbcl --non-interactive \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :cl-mcp-server/tests :silent t)' \
  --eval '(let ((d (asdf:system-source-directory :cl-mcp-server)))
            (unless (equal d (uiop:getcwd))
              (format t "~&run-tests.sh: loaded from ~A~%" d)
              (uiop:quit 3)))' \
  --eval '(uiop:quit (if (fiveam:run! (quote cl-mcp-server-tests::cl-mcp-server-tests)) 0 1))'
