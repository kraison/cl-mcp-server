# How to: Register a blackboard's tools

Give every session on this server one MCP tool per operator of a
running blackboard service.
The tool set is derived from the service's own vocabulary at startup,
so a new operator on the service needs no change here.

## When to Use This

- A blackboard service is listening on your network and its principals
  file admits this host.
- You want its operators (`recall`, `conclude`, …) beside the REPL
  tools in one session, as `blackboard-recall`, `blackboard-conclude`,
  plus `blackboard-form` (a raw request) and `blackboard-status`.

## Prerequisites

- The `blackboard` repository and the checkouts it pins (its README,
  "Building and testing", names them), reachable by this server's user.
- This server started with `BLACKBOARD_ASDF_REGISTRY` in its
  environment: a list of those checkouts, the blackboard's first,
  separated by colons, or by semicolons on Windows. Without it the load resolves an older engine from
  quicklisp's `local-projects` and fails; the failure is logged and the
  server starts without the tools.

## Steps

1. Name the target in `~/.config/cl-mcp-server/config.sexp`, beside
   the allowlist. The file holds one plist:

   ```lisp
   (:armable-targets ("scratch")
    :blackboard (:host "100.64.0.9" :port 4020 :role "claude-code"
                 :instance "main"))
   ```

   `:host`, `:port` and `:role` are required; `:instance`,
   `:connect-timeout` and `:request-timeout` are optional. Omit the key
   and nothing is loaded and nothing is registered.

### Per-session overrides

A client's environment reaches this server, so these variables give one
session a different target than the rest of the host's sessions:

| Variable | Replaces |
|----------|----------|
| `CL_MCP_BLACKBOARD_HOST` | `:host` |
| `CL_MCP_BLACKBOARD_PORT` | `:port` |
| `CL_MCP_BLACKBOARD_ROLE` | `:role` |

An empty value means "not set", so overriding one key leaves the other
two as the file has them. A value that will not parse — a port that is
not decimal digits from 1 to 65535, a host or role holding whitespace
or a control character — is not ignored and does not fall back to the
file: it fails at startup, so the server logs one line and registers no
blackboard tools rather than connect to the wrong service.

The file's `:blackboard` key is still the switch: with no key there is
no target, whatever the environment says. Every other key of the plist
is kept as written.

```bash
CL_MCP_BLACKBOARD_HOST=100.64.0.10 claude
```

2. Put the registry in the server's environment in your client's MCP
   configuration. For Claude Code:

   ```bash
   claude mcp add cl-mcp -s user \
     -e BLACKBOARD_ASDF_REGISTRY=$HOME/work/blackboard:$HOME/work/vivace-graph:$HOME/work/cl-llm:$HOME/work/cl-mcp \
     -- sbcl --script /path/to/cl-mcp-server/run-server.lisp
   ```

   On Windows, in PowerShell, with semicolons and the list in quotes:

   ```powershell
   claude mcp add cl-mcp -s user `
     -e "BLACKBOARD_ASDF_REGISTRY=$HOME/work/blackboard;$HOME/work/vivace-graph;$HOME/work/cl-llm;$HOME/work/cl-mcp" `
     -- sbcl --script C:/path/to/cl-mcp-server/run-server.lisp
   ```

3. Start a new session and call `blackboard-status`, then
   `blackboard-recall` for a subject the service holds. Both answer in
   the blackboard's own printed s-expressions; a refusal is text, not a
   tool error.

## What it costs

`blackboard/mcp` depends on the whole blackboard, which depends on
`cl-llm` and `graph-db`, so the first start with the key present
compiles and loads both into this server's image. That is why the key
is the switch: a server with no `:blackboard` key pays nothing. The
server's exit closes the blackboard connection.

## Reference

The tool set, the argument types, the local refusals and the one
connection's rules are the blackboard's:
`docs/protocol.md`, "Derived tools", in that repository.
