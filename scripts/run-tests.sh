#!/bin/sh
# Run cl-mcp-server's FiveAM suite from this checkout in a fresh SBCL and
# exit non-zero when any check fails (asdf:test-system always exits 0).
# The .asd is loaded first so this checkout wins over local-projects.
cd "$(dirname "$0")/.." || exit 2
exec sbcl --non-interactive --load cl-mcp-server.asd \
  --eval '(ql:quickload :cl-mcp-server/tests :silent t)' \
  --eval '(uiop:quit (if (fiveam:run! (quote cl-mcp-server-tests::cl-mcp-server-tests)) 0 1))'
