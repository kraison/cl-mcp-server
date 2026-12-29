# CL-MCP-Server

**Model Context Protocol server for Common Lisp code evaluation**

> **This is a fork.** CL-MCP-Server was written by Abhijit Rao
> ([quasi](https://github.com/quasi), quasiLabs). The original is
> [quasi/cl-mcp-server](https://github.com/quasi/cl-mcp-server), under the
> MIT licence, which this fork keeps ([LICENSE](LICENSE)). The fork began
> at `8a8de10` (2026-07-28), and upstream's commits through `23322aa`
> (2026-10-29) are merged into it. What the fork adds, 37 tools to 63:
>
> - **Live services**: read-only SWANK access to a running Lisp image,
>   a ledger of every form sent, an object inspector, and an arming gate,
>   allowlisted outside the session, for redefining code in a service you
>   own
> - **Live conditions and restarts**: suspend a signalled condition,
>   choose a restart, and resume in place
> - **Runtime inspection**: `inspect-object`, `trace-call`, `macrostep`,
>   `who-specializes`, `disassemble-function`
> - **More tools**: read-only Quicklisp introspection, `write-lisp-file`
>   (validate, write, compile; never leaves a malformed file),
>   `hyperspec-lookup`, `find-definition-source`,
>   `describe-generic-function`
> - **Optional blackboard tools**, registered when the config file names
>   a target
> - **Fixes**: return values bounded by length instead of hidden behind
>   warnings, `test-op` scoped to its own suite and failing when it fails,
>   the telos and swank suites optional, backtraces that report restarts
> - The `lisp-repl` and `remote-lisp` skills, and the whole tree within
>   80 columns
>
> The [changelog](#changelog) has the detail. The install steps clone
> this fork's own `cl-mcp`: its tools report failures through that
> fork's `isError` support.

CL-MCP-Server is the BEEZ KNEEZ. Gives Claude/Codex SUPERPOWERS.

AI agents evaluate Common Lisp code in a persistent, stateful REPL session over the Model Context Protocol (MCP).

Our focus is simple: Empower your AGENT with a REPL.

Agent is already good with file system access. Agent is smart. Agent decides how to use the REPL. Agent gets SuperPowers.  

Lisp Is Super Power

---

## What is This?

CL-MCP-Server is an MCP server implementation that provides Claude with the ability to:

- **Evaluate Common Lisp expressions** in a live REPL environment
- **Maintain persistent state** across evaluations (functions, variables, loaded systems)
- **Capture rich output** (return values, stdout, stderr, warnings, and on-demand backtraces)
- **Handle errors gracefully** using Common Lisp's condition system
- **Support incremental development** with stateful session management
- Optimized for Token efficiency 

Unlike one-shot code execution, CL-MCP-Server provides a full REPL experience where definitions accumulate and state persists, enabling interactive exploratory programming through Claude.

## Value Proposition

### For Claude Users

- **NEW**: Paren matching tools -- the agents struggle with lots of parens
- **Persistent REPL**: Define functions once, use them repeatedly in the same session
- **63 tools**: full-on REPL power for evaluation, introspection, profiling, and more
- **Rich Error Reporting**: Get concise default errors, with detailed backtraces and condition information on demand
- **Stream Separation**: Clearly distinguish between return values, printed output, and warnings
- **Safe Execution**: Errors in evaluated code are caught and reported; guards keep stray threads and output from killing the server or corrupting the protocol stream

### For Developers

- **Standard Protocol**: Uses MCP and JSON-RPC 2.0 for interoperability
- **Well-Tested**: 1,300+ assertions covering protocol, evaluation, remote safety, and error handling
- **Extensible**: Clean architecture supports adding new tools and capabilities

### For AI Agents

- **Tool Catalog**: Every tool's schema in [`tools-reference.md`](.claude/skills/lisp-repl/references/tools-reference.md)
- **Predictable Behavior**: Documented invariants and properties (see the [dev skill](.claude/skills/dev/SKILL.md))
- **JSON Schema**: Structured request/response formats
- **Standard Transport**: stdio-based communication

## Quick Start

### Prerequisites

- [SBCL](http://www.sbcl.org/) (Steel Bank Common Lisp)
- [Quicklisp](https://www.quicklisp.org/) for dependency management
- [Claude Code](https://claude.ai/code) or compatible MCP client

### Installation

1. Clone the following repositories to your quicklisp local-projects:

```bash
git clone https://github.com/kraison/opsis.git
git clone https://github.com/kraison/telos.git
git clone https://github.com/kraison/cl-mcp.git
git clone https://github.com/kraison/cl-mcp-server.git
```

2. Load dependencies (Quicklisp will install them automatically):

```bash
cd cl-mcp-server

sbcl --load cl-mcp-server.asd \
     --eval "(ql:quickload :cl-mcp-server)" \
     --quit
```

3. Configure Claude Code:

```bash
claude mcp add --scope user --transport stdio lisp -- sbcl --script /path/to/cl-mcp-server/run-server.lisp

```

4. Configure Claude Desktop to use the server (optionally):

```json
{
  "mcpServers": {
    "lisp": {
      "command": "sbcl",
      "args": [
        "--load", "/path/to/cl-mcp-server/run-server.lisp"
      ]
    }
  }
}
```

5. Configure Gemini

```json
{
  "mcpServers": {
   "lisp": {
     "command": "/path-to/cl-mcp-server/run-server.lisp",
     "args": [],
     "description": "REPL power"
   }
 }
}
```

6. Configure Opencode

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "cl-mcp-server": {
        "type": "local",
        "enabled": true,
        "command": ["sbcl", "--script", "/path-to/cl-mcp-server/run-server.lisp"]
    }
  }
}
```

### Usage Example

```
User: Please evaluate (+ 1 2 3)
Claude: => 6

User: Define a function to calculate factorial
Claude: (evaluating)
        (defun factorial (n)
          (if (<= n 1) 1 (* n (factorial (- n 1)))))
        => FACTORIAL

User: What is 10 factorial?
Claude: (evaluating) (factorial 10)
        => 3628800
```

See the [Quickstart Guide](docs/quickstart.md) for a complete walkthrough.

## Documentation

### For Users

- **[Quickstart](docs/quickstart.md)** - Get running in 5 minutes
- **[Tutorial: First REPL Session](docs/tutorials/01-first-session.md)** - Learn by building a temperature converter
- **[Full Documentation](docs/README.md)** - Complete user guide

### For Contributors

- **[Dev Skill](.claude/skills/dev/SKILL.md)** - Contributor guidelines, build commands, code conventions
- **[Architecture](docs/explanation/architecture.md)** - System design and rationale

### For External Agents

- **[`lisp-repl` skill](.claude/skills/lisp-repl/SKILL.md)** - Tool mental model, usage patterns, pitfalls
- **[`remote-lisp` skill](.claude/skills/remote-lisp/SKILL.md)** - Attaching to a running Lisp service safely
- **[Tool Reference](.claude/skills/lisp-repl/references/tools-reference.md)** - All 63 tools with full schemas
- **[MCP Protocol](docs/reference/mcp-protocol.md)** - JSON-RPC wire protocol details

## Features

### Core Capabilities

- ✓ **MCP Protocol**: Standards-compliant JSON-RPC 2.0 over stdio
- ✓ **Persistent Session**: State persists across all evaluations
- ✓ **Rich Output**: Separates return values, stdout, stderr, and warnings
- ✓ **Error Handling**: Captures conditions with concise default reports and on-demand backtraces
- ✓ **Multiple Values**: Full support for Common Lisp's multiple return values
- ✓ **Safety**: Server isolation mitigates against user code from crashing the server
- ✓ **Stream Capture**: All output streams are captured during evaluation
- ✓ **Blackboard tools** (optional): one tool per operator of a running
  blackboard service, derived at
  startup when the config file names a target — see
  [How to: Register a blackboard's tools](docs/how-to/blackboard.md)

### Available Tools

CL-MCP-Server provides **63 tools** organized into categories:

#### Workflow & Configuration
- **`get-usage-guide`** - Get the recommended workflow for effective REPL-assisted development
- **`configure-limits`** - Configure evaluation timeout, captured output and return-value limits

#### Code Evaluation & Execution
- **`evaluate-lisp`** - Execute Common Lisp code in persistent REPL session
- **`compile-form`** - Compile code without executing to check for warnings/errors
- **`time-execution`** - Execute code with detailed timing and memory statistics

#### Live Conditions & Restarts
- **`evaluate-with-restarts`** - Evaluate code, suspending a signalled condition *live* instead of unwinding
- **`invoke-restart`** - Choose a restart on a suspended evaluation; `CONTINUE` resumes the computation in place
- **`list-suspensions`** - Show evaluations awaiting a restart decision
- **`abandon-suspension`** - Abort a suspension and release its worker thread

#### Syntax & Validation
- **`validate-syntax`** - Check code syntax without evaluation (use before saving files)
- **`match-paren`** - Find matching parentheses with line/column context
- **`write-lisp-file`** - Validate, write, and compile a source file in one atomic call

#### Code Introspection
- **`describe-symbol`** - Get comprehensive information about symbols (functions, variables, classes)
- **`apropos-search`** - Search for symbols by pattern with type filtering
- **`who-calls`** - Find functions that call a specified function
- **`who-references`** - Find code that references a specified variable
- **`macroexpand-form`** - Expand macros to understand their transformations
- **`find-definition-source`** - Locate the file and line where a symbol is defined
- **`hyperspec-lookup`** - Get the HyperSpec URL for a standard Common Lisp symbol

#### CLOS Intelligence
- **`class-info`** - Inspect classes, slots, superclasses, and inheritance hierarchies
- **`find-methods`** - Find all methods specialized on a given class
- **`describe-generic-function`** - List a generic function's methods, including EQL specializers
- **`who-specializes`** - Every method specialized on a class, across all generic functions

#### Runtime Inspection
- **`inspect-object`** - Inspect a *value*: slots, elements, hash entries, with handles to walk deeper
- **`trace-call`** - Evaluate a form with functions traced, returning the transcript
- **`macrostep`** - Expand a macro one step at a time, showing every stage
- **`disassemble-function`** - Show a function's compiled machine code

#### Remote Services (read-only by default)
- **`remote-connect`** - Register and verify a named SWANK target for a running service
- **`remote-eval`** - Evaluate a form remotely; mutating and lifecycle forms are refused
- **`remote-inspect`** - Inspect a value on the service; optional weak handles for navigation
- **`remote-inspect-clear`** - Drop the remote handle registry
- **`remote-arm`** / **`remote-disarm`** - Permit mutation on a target, then revoke it. Refused unless the target is allowlisted outside the session
- **`remote-targets`** - List registered targets with host, port and mode
- **`remote-ledger`** - Every form sent to a service, refusals included, with timestamps
- **`remote-disconnect`** - Close a connection, optionally sweeping remote state first

> Applying these tools to a **live service** carries risk a dev image does not.
> See [Remote SWANK](docs/reference/remote-swank.md) for the safety model and
> its limits.

#### Error Intelligence
- **`describe-last-error`** - Get detailed information about the most recent error
- **`get-backtrace`** - Retrieve stack trace from the last error

#### ASDF System Management
- **`describe-system`** - Get information about ASDF system structure
- **`system-dependencies`** - View dependency graph for a system
- **`list-local-systems`** - Find all locally available ASDF systems
- **`find-system-file`** - Locate the ASDF definition file for a system
- **`load-system`** - Load an ASDF system by name
- **`load-file`** - Load a single Lisp file into the session

#### Quicklisp Integration
- **`quickload`** - Load systems via Quicklisp with automatic dependency resolution
- **`quicklisp-search`** - Search Quicklisp, ranked and marked `[installed]`/`[available]`
- **`quicklisp-dry-run`** - Show what a `quickload` would download, without downloading it
- **`quicklisp-system-info`** - Dependencies, install state, release, archive size and location
- **`quicklisp-who-depends-on`** - Find systems that depend on a given system
- **`quicklisp-dist-status`** - Client/dist versions, system counts, available updates

#### Performance Profiling
- **`profile-code`** - Statistical profiling for CPU, wall-clock time, or memory allocation
- **`profile-functions`** - Deterministic profiling of specific functions
- **`memory-report`** - Get detailed memory usage and GC statistics
- **`allocation-profile`** - Profile memory allocation patterns

#### Session Management
- **`list-definitions`** - List all definitions (functions, variables, macros) in current session
- **`reset-session`** - Clear session state and start fresh

#### Telos Integration
- **`telos-list-features`** - List all features defined in loaded systems
- **`telos-feature-intent`** - Get full intent definition for a feature
- **`telos-get-intent`** - Get intent attached to functions, classes, or conditions
- **`telos-intent-chain`** - Trace intent hierarchy from code to root feature
- **`telos-feature-members`** - List all functions and classes in a feature
- **`telos-feature-decisions`** - Get recorded design decisions for a feature
- **`telos-list-decisions`** - List recorded decisions across all features

See [Tools Reference](docs/reference/) for detailed documentation.

### Token-Optimized Evaluation Output

`evaluate-lisp` is optimized for MCP token usage. The default response returns the information an agent usually needs immediately, and keeps verbose diagnostic detail available through dedicated follow-up tools.

- Return values are bounded by **length**, not by whether a warning fired. A value over `max-value` characters (default 2000) is cut with a `; [value truncated at N of M characters]` notice; anything shorter prints whole, warning or not. Every successful evaluation says either what came back or `; No values` — the two are never confused.
- Error and timeout responses are concise by default: condition type plus message, without an inline backtrace.
- Full error context is still captured in the session. Use **`describe-last-error`** for restarts and a backtrace overview, or **`get-backtrace`** for stack frames.
- If inline backtraces are needed for a special workflow, the evaluator exposes `cl-mcp-server.evaluator:*include-backtrace-in-evaluate-response*`.

## Architecture

```
┌──────────────────────────────────────┐
│         MCP Client (Claude)          │
└──────────────┬───────────────────────┘
               │ JSON-RPC over stdio
               │
┌──────────────▼───────────────────────┐
│  cl-mcp  (external library)          │
│  • JSON-RPC 2.0 framing              │
│  • stdio transport                   │
│  • MCP handshake + dispatch          │
│  • Per-server tool registry          │
└──────────────┬───────────────────────┘
               │ register-tool / run-server
               │
┌──────────────▼───────────────────────┐
│         CL-MCP-Server                │
│  ┌────────────────────────────────┐  │
│  │  Tool Layer (63 REPL tools)    │  │
│  └──────────────┬─────────────────┘  │
│                 │                    │
│  ┌──────────────▼─────────────────┐  │
│  │  Evaluator (with error capture) │  │
│  └──────────────┬──────────────────┘  │
│                 │                    │
│  ┌──────────────▼─────────────────┐  │
│  │  Session (persistent state)     │  │
│  └─────────────────────────────────┘  │
└───────────────────────────────────────┘
```

See [Architecture Explanation](docs/explanation/architecture.md) for details.

## Testing

Run the full test suite:

```bash
sbcl --load cl-mcp-server.asd \
     --eval "(ql:quickload :cl-mcp-server/tests)" \
     --eval "(asdf:test-system :cl-mcp-server)"
```

## Project Status

**Version**: 0.4.4

**Status**: Alpha (human testing required). The core functionality is working and tested with 63 tools available. The API may change as we gather user feedback.

## Contributing

Contributions are welcome! Please:

Contribute design documents and not code.
A good design document example is the artifact generated by the obra superpowers writing-plans skill.

The real value is in ideas and solutions. If we fix that, claude can write the code.

## License

MIT License

## Authors

- Abhijit Rao -> quasi (quasi@quasilabs.in)

## Changelog

### Unreleased

**The blackboard tools can be loaded on Windows** (#10000).
`BLACKBOARD_ASDF_REGISTRY` was split at colons, which cut `C:/...` in
two. It is now split as the system separates a list of paths: colons, or
semicolons on Windows. See
[docs/how-to/blackboard.md](docs/how-to/blackboard.md).

**The README credits the original author** (#18). A fork notice at the
top names Abhijit Rao, links
[quasi/cl-mcp-server](https://github.com/quasi/cl-mcp-server) and lists
what the fork adds. The install steps clone this fork's `cl-mcp` and
`cl-mcp-server`, since the tools report failures through the `cl-mcp`
fork's `isError` support; `opsis` and `telos` still come from quasi.

**Upstream's August fixes, merged** (#18). Six commits from
[quasi/cl-mcp-server](https://github.com/quasi/cl-mcp-server) that this
fork lacked, written by Abhijit Rao. Where they met the fork's own work,
the fork's behaviour stands: `start` still registers the blackboard tools
and reports version 0.4.4, and the telos suites stay in their own system.

- **Evaluated code can no longer kill the server or corrupt the
  protocol.** New `src/stdio-guard.lisp` installs process-global guards
  from `start`. `sbcl --script` implies `--disable-debugger`, whose hook
  quit the whole process on an unhandled error in any thread;
  `sb-ext:*invoke-debugger-hook*` now logs to stderr and aborts only the
  offending thread, resuming via `CONTINUE`, so `(break)` merely logs.
  Threads read the *global* value of `*standard-output*`, which
  `--script` left pointed at the pipe; the guards set the global cell
  with `sb-ext:symbol-global-value`. `start` takes `:input` and
  `:output`, capturing the real stdio before the redirection. Known gap:
  code writing straight to `sb-sys:*stdout*` still reaches the protocol
  stream.
- **`profile-functions report` returned an empty string**, silently. It
  captured `*standard-output*`, but `sb-profile:report` writes to
  `*trace-output*`.
- **`find-methods` answers the question asked.** With
  `:include-inherited` it skips the language-level superclasses
  (`standard-object`, `t`), whose standard protocol buried a two-slot
  class under 1,205 lines, and says what it skipped. It finalizes a
  class that was never instantiated instead of signalling
  `UNBOUND-SLOT`.
- **`who-calls` collapses duplicate entries** by caller and location,
  with a call-site count, and marks functions defined in the session
  instead of attributing them to the launcher.
- Two defects in that code, found reviewing the merge, are fixed here:
  `who-calls` merged same-named callers from different packages, and
  `find-methods` answered a bare "No methods" without naming the
  protocol it had skipped.
- README fixes (a softened "never crashes" claim) and the author's email
  domain in the `.asd`.

The two transport tests start the real launcher in a subprocess, so on a
host whose config names a `:blackboard` target they connect to it as any
new session does.

**Observe mode is retired; `read` is the lowest mode** (#14). Observe was
meant for metadata queries, but no tool ever sent one, so it permitted
nothing at all, not even `remote-connect`'s reachability check. Asking for
`observe` (or any mode but `read`) through `remote-connect`, or for any
mode outside the table through `register-target`, is now refused with a
message. It is not mapped to `read`, which would widen what the caller
asked for. `register-target` defaults to `:read`, like the tool, and
refuses `:developer`: only `remote-arm` grants it. Before, registering or
reconnecting a target in `:developer` skipped the allowlist, and a
reconnect could make disarm restore `:developer`.

**`memory-report` no longer fails at random after a GC** (#13). SBCL's
`ROOM` walks code space without the allocator lock, and fails an AVER
when the finalizer thread is freeing dead code at the same moment, as it
does after every GC. The walk only reads, so the report now retries it a
few times, then lets a persistent failure through.

**A frame that stops arriving is bounded by `*stall-timeout*`** (#15),
10 s by default. The same bound held before, but only because usocket
defaults the read timeout to the connect timeout.

**Armable names are pinned to a host and port** (#12). `remote-arm`
trusted a target's name, yet the session itself binds names to
endpoints. An allowlist entry is now `("dev" :host "127.0.0.1" :port
4107)`, or `dev@127.0.0.1:4107` in `CL_MCP_ARMABLE_TARGETS`.
`remote-connect` refuses a pinned name at any other endpoint, and **a
bare name can no longer be armed: existing configs must pin their
names.** See [docs/reference/remote-swank.md](docs/reference/remote-swank.md).

**SWANK frames are counted in octets, and dropped connections recover**
(#11). A form or value with non-ASCII text hung the call and killed the
connection: the frame header counted characters, but SWANK counts UTF-8
octets. A connection the service closes, resets or garbles mid-call is
now reported as `connection lost`, and the next call opens a new one.

**Blackboard tools, switched on by the config file.** When
`~/.config/cl-mcp-server/config.sexp` carries a `:blackboard` target
beside `:armable-targets`, `start` loads `blackboard/mcp` and registers
one tool per operator of that service, derived from the service's own
vocabulary. No `:blackboard` key: nothing is loaded, nothing changes.
`remote-config` reads the file's one form once for both keys and
exports `blackboard-target`; the server needs `BLACKBOARD_ASDF_REGISTRY`
in its environment for the load. See
[docs/how-to/blackboard.md](docs/how-to/blackboard.md).

### Version 0.4.4 (2026-08-21)

**Two tests that reported on the image rather than the code** (#4, #5)

`test-op` called `fiveam:run-all-tests`, which is image-global: in a shared
REPL it also ran cl-mcp's and any other loaded system's suites. This
system's `test-op` could fail on someone else's test, and counted their
passes as its own. It now runs `run!` on the named suite — with an explicit
check that the symbol resolved, because `run!` returns T for a suite it
cannot find, which is green CI over zero tests.

`timeout-tests` asserted the live values of `*evaluation-timeout*` and
`*max-output-chars*`, which `configure-limits` mutates — so any session that
had raised the timeout turned the suite red. The shipped defaults are now
named constants (`+default-evaluation-timeout+`, `+default-max-output-chars+`,
`+default-max-value-chars+`), the specials are initialised from them, and
the tests assert the constants.

Note the check total still is not a fixed number: the same 594 tests produce
a few dozen more checks under `asdf:test-system` than under a direct `run!`,
because some tests make a variable number of assertions depending on ambient
image state. A failure is signal; a count that moved is not.

### Version 0.4.3 (2026-08-21)

**The shipped skills now reach every project, and say when to fire**

The MCP server is configured globally, but the skills that teach its use
were project-local — so in any repo other than this one, 63 tools were
available and nothing introduced them. Their descriptions also said what
they *were* rather than when to use them, which is what skill selection
matches on.

- `.claude/skills/integration/` is now `.claude/skills/lisp-repl/`, with a
  description that triggers on writing or debugging Common Lisp.
- The `remote-*` tools moved to a new `remote-lisp` skill. Attaching to a
  running service is a different risk model from evaluating a form, and it
  deserves a trigger of its own rather than a row in someone else's table.
- Both are symlinked into `~/.claude/skills/`, so they apply everywhere.
- Paths inside the skills are skill-relative or absolute URLs; a skill used
  from another project cannot resolve `docs/...`.

Also corrected in `tools-reference.md`: "Neither mode permits mutation.
There is currently no mode that does" predated mutate mode and contradicted
the `remote-arm` section eighty lines below it.

### Version 0.4.2 (2026-08-21)

**The test suite no longer stands or falls with telos** (#1)

`cl-mcp-server/tests` listed `telos` in `:depends-on`, so a machine without
telos could not load the test system at all — `asdf:test-system` failed
before a single check ran. Two of the sixteen files use telos; the other
fourteen were hostage to it.

- `cl-mcp-server/tests` now depends only on `cl-mcp-server` and `fiveam`.
- `cl-mcp-server/tests-telos` holds `telos-fixture` and `telos-tools-tests`.
- `asdf:test-system :cl-mcp-server` runs both when telos is installed, and
  the core suite alone (**1181 checks**) when it is not, saying so on stderr.

The choice is made when the `.asd` is read, so the telos suites are a real
`:in-order-to` dependency rather than a load inside `perform`, which ASDF
deprecates as recursive `OPERATE`.

The fixture still uses the real library rather than a mock, for the reason
recorded in the dev skill: telos keys its registries by symbols interned in
each feature's own defining package, and a mock would drift from that shape —
which is the bug those tests exist to catch.

### Version 0.4.1 (2026-08-21)

**`evaluate-lisp` no longer hides return values behind warnings** (#2)

0.4.0 dropped every return value when any warning was signalled. The intent
was token economy; the trigger was the wrong one. It keyed on *whether a
warning fired* rather than *how big the value is*, so a twelve-character
symbol vanished because of a style warning while a hundred-character list
printed in full because nothing had warned.

Worse, `; No values` sat inside the suppressed branch, so
`(progn (warn "w") 42)` and `(progn (warn "w") (values))` rendered
byte-identically: a caller could not tell a value that was withheld from one
that never existed.

- Values are now bounded by **length**. Over `*max-value-chars*` (default
  2000) a value is cut with `; [value truncated at N of M characters]`;
  under it, the value prints whole whether or not anything warned.
- Every successful evaluation reports either its values or `; No values`.
- `configure-limits` gained `max-value` so the limit is visible and tunable
  next to `timeout` and `max-output`.

The capture is `(handler-bind ((warning ...)))` — the whole `warning` class,
including `style-warning` and SBCL's `redefinition-with-defun`. Redefinition
is the normal event in a persistent REPL, so the old rule fired far more
often than "when warnings are present" suggests.

### Version 0.4.0 (2026-08-20)

**Live Services, Restarts, and Runtime Inspection** — 36 to 63 tools.

**Remote SWANK (9 tools)**: read-only access to a running Lisp service
- `remote-connect` / `remote-eval` / `remote-targets` / `remote-disconnect` — named targets, so a port cannot be typo'd into production
- Forms are classified by textual inspection into read / redefine / state / lifecycle tiers, and refused unless the target's mode permits the tier
- `remote-ledger` records every form sent, refusals included, with timestamps
- `remote-inspect` / `remote-inspect-clear` — inspect a value on the service, as a transcript retaining nothing or via weak, navigable handles
- `remote-arm` / `remote-disarm` — permit mutation on a target, then revoke it. Refused unless the target is allowlisted, and pinned to its host and port, in `~/.config/cl-mcp-server/config.sexp` or `CL_MCP_ARMABLE_TARGETS`, which live outside the session on purpose
- Print limits are bound *in the remote image*, so a large value cannot flood or stall the service
- See [Remote SWANK](docs/reference/remote-swank.md)

**Live conditions and restarts (4 tools)**: `evaluate-with-restarts`, `invoke-restart`, `list-suspensions`, `abandon-suspension` — suspend a signalled condition instead of unwinding, then choose a restart; `CONTINUE` resumes the computation in place

**Runtime inspection (5 tools)**: `inspect-object`, `trace-call`, `macrostep`, `who-specializes`, `disassemble-function`

**Quicklisp introspection (4 tools)**: `quicklisp-dry-run`, `quicklisp-system-info`, `quicklisp-who-depends-on`, `quicklisp-dist-status` — all read-only

**Also new (5 tools)**: `write-lisp-file` (atomic validate → write → compile; never leaves a malformed file on disk), `match-paren`, `describe-generic-function`, `hyperspec-lookup`, `find-definition-source`

**Token usage**
- `evaluate-lisp` suppresses return values when warnings are present, avoiding large value echoes in diagnostic responses
- Immediate error and timeout responses are concise by default; detailed backtraces remain available through `describe-last-error` and `get-backtrace`
- Backtraces drop MCP server frames and report available restarts

**Housekeeping**
- The `canon/` specification directory was removed; the tool catalog in `.claude/skills/lisp-repl/references/tools-reference.md` is now the authority on tool schemas
- The 80-column limit now holds across the whole tree — source, tests,
  the `.asd` and the launcher (`tools/check-line-length.py` reports 0).
  Tool metadata and the embedded usage guide were verified byte-identical
  through the reformat; `src/hyperspec-data.lisp` and its generator emit a
  flat alist, since a 63-character CLHS name cannot fit the old
  one-`setf`-per-line shape at any indentation

### Version 0.3.1 (2026-02-25)

**Protocol Layer Extraction**

- Extracted JSON-RPC, stdio transport, and tool registry into standalone `cl-mcp` library
- `server.lisp` is now thin glue: `cl-mcp:make-server` → `define-builtin-tools` → `cl-mcp:run-server`
- `cl-mcp-server.conditions` re-exports from `cl-mcp.conditions` for backward compatibility
- No functional changes to tools or REPL behavior

### Version 0.3.0 (2026-02-05)

**[Telos](https://github.com/quasi/telos) Intent Introspection**

**New Tool Category:**
- **Telos Integration (5 tools)**: Intent-driven development support
  - `telos-list-features` - List all features defined in loaded systems
  - `telos-feature-intent` - Get full intent definition for a feature
  - `telos-get-intent` - Get intent attached to functions, classes, or conditions
  - `telos-intent-chain` - Trace intent hierarchy from code to root feature
  - `telos-feature-members` - List all functions and classes in a feature

**Total at release: 28 tools** (up from 23 in v0.2.0)

**Features:**
- Graceful degradation when telos is not loaded
- Enhanced formatting for structs, conditions, and methods
- Full integration with telos intent system for purpose-driven code exploration

### Version 0.2.0 (2026-01-27)

**Major Feature Expansion**

**New Tool Categories:**
- Code Evaluation & Execution (3 tools): evaluate-lisp, compile-form, time-execution
- Syntax & Validation (1 tool): validate-syntax for pre-save verification
- Code Introspection (3 tools): describe-symbol, apropos-search, macroexpand-form
- CLOS Intelligence (2 tools): class-info, find-methods for object-oriented code
- Error Intelligence (2 tools): describe-last-error, get-backtrace for debugging
- ASDF System Management (4 tools): describe-system, system-dependencies, list-local-systems, load-file
- Quicklisp Integration (2 tools): quickload, quicklisp-search for library management
- Performance Profiling (4 tools): profile-code, profile-functions, memory-report, allocation-profile
- Session Management (2 tools): list-definitions, reset-session

**Total: 23 tools** (up from 1 in v0.1.0)

**Documentation:**
- Complete reference documentation for all tool categories
- New how-to guides for code exploration and introspection
- Expanded user documentation with examples

**Infrastructure:**
- Comprehensive test coverage for all new tools
- Enhanced error reporting and diagnostics

### Version 0.1.0 (2026-01-22)

**Initial Release**

- MCP protocol implementation (JSON-RPC 2.0 over stdio)
- `evaluate-lisp` tool with persistent session
- Error handling with condition capture and backtraces
- Output stream separation (values, stdout, stderr, warnings)
- Multiple return values support
- Comprehensive test suite (95%+ coverage)
- User documentation and tutorials

---

**Ready to get started?** → [Quickstart Guide](docs/quickstart.md)

**Questions?** → [Documentation](docs/README.md)

**Want to contribute?** → [Dev Skill](.claude/skills/dev/SKILL.md)
