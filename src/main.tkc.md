---
source_file: "main.tk"
source_hash: "d27f1a95182ac172930b04c1a8b6b45950357b2206858d80636052b1c40ebbfb"
compiler_version: "3.0.0"
generated_at: "2026-10-01T00:00:00Z"
format_version: "1.0"
---

## Module

**Name:** `ooke.main`

The ooke binary **entry point**: the only module that defines `f=main`. It owns
argv parsing and command dispatch, delegating command logic to the `ooke.cli`,
`ooke.run` and `ooke.repair` library modules; only `compile` runs its steps
here. Keeping the entry point in its own module (rather than making `main.tk`
also be `ooke.cli`) is what lets the cli test import `ooke.cli` and define its
own `f=main` without a link-time symbol collision.

**Imports:**
- `std.args` (alias `args`) — argv access (`count`, `get`).
- `std.str` (alias `str`) — `eq`/`concat`/`len`/`contains`/`split` for command
  matching, messages and `$PATH` parsing.
- `std.log` (alias `log`) — usage and error output.
- `std.process` (alias `process`) — `spawn`/`wait`/`stdout`/`stderr` for the
  `compile` command (runs the app Makefile generator, then `make`).
- `std.env` (alias `env`) — `env.getor` for `$OOKE_ROOT` and `$PATH`.
- `std.file` (alias `file`) — `file.exists` probes when locating the generator
  script.
- `std.path` (alias `path`) — `path.dir` / `path.join`.
- `ooke.cli` (alias `cli`) — command logic (`clinew`, `cligen`, `cligenspec`,
  `runserve`, `runbuild`), usage/version (`cliprintusage`, `cliprintversion`,
  `cliprintcmdusage`) and `cliishelp`.
- `ooke.repair` (alias `repair`) — `repairfile` for the `repair` command.
- `ooke.run` (alias `run`) — `run`/`build` for the CLI-package commands.

## Types

None.

## Functions

### `bindir(argv0: $str): $str`

**Purpose:** The directory the running ooke binary lives in (story 134.45).

**Parameters:** `argv0: $str` — the program name as invoked (argv[0]).

**Returns:** `$str` — the directory, or `""` if none is found.

**Logic:**

1. If `argv0` contains a `/`, return `path.dir(argv0)`.
2. Otherwise split `$PATH` (`env.getor("PATH"; "")`) on `:`; for each
   non-empty entry `d`, return `d` if `path.join(d; argv0)` exists.
3. Return `""`.

**Error handling:** None. A symlinked binary is not followed; the source says
to set `OOKE_ROOT` for that layout.

### `genscript(): $str`

**Purpose:** Locate `scripts/gen_app_makefile.sh` from the ooke installation
rather than the current directory (story 134.45: `ooke compile` used to work
only when run from the ooke checkout).

**Returns:** `$str` — the script path, or `""` if none is found.

**Logic:**

1. If `$OOKE_ROOT` is set and non-empty, return
   `path.join(OOKE_ROOT; "scripts/gen_app_makefile.sh")` (not probed).
2. Otherwise take argv[0] (`""` on error), find its directory with `bindir`,
   and return `path.join(dir; rel)` if that file exists.
3. Return `""`.

**Error handling:** None.

### `signame(sig: i64): $str`

**Purpose:** The name of a POSIX signal whose number is the same on Linux and
macOS (1 HUP, 2 INT, 3 QUIT, 4 ILL, 6 ABRT, 8 FPE, 9 KILL, 11 SEGV, 13 PIPE,
14 ALRM, 15 TERM), e.g. `"SIGKILL"`; `""` for any other number.

### `childstatus(code: i64): $str`

**Purpose:** Say how a child ended, from `process.wait`'s value (the exit
status, or minus the signal number for a child killed by a signal; story
127.593).

**Returns:** `code > 0` → `exited with status <code>`; `code == -1` → `ended
with process.wait -1: killed by signal 1 (SIGHUP), or the wait itself failed`
(std.process answers -1 for both); `code < -1` → `was killed by signal <n>
(<SIGNAME>)`, the name omitted when `signame` has none.

### `quietnote(base: $str; quiet: bool): $str`

**Purpose:** `base` with `; it wrote nothing to stderr` appended when `quiet`.

### `childfailed(what: $str; cmd: $str; code: i64; errtext: $str): i64`

**Purpose:** Report a failed child of `compile` (story 127.593: a failed link
under load was reported as `compilation failed` alone, make's stderr logged at
info).

**Logic:**

1. If `errtext` (the child's stderr) is non-empty, log it at **error** with
   fields `command=<cmd>`, `stream=stderr`.
2. Log at error `<what>: <cmd> <childstatus(code)>`, plus `; it wrote nothing
   to stderr` when `errtext` is empty, with fields `command=<cmd>` and
   `signal=<n>` (killed, `code < -1`) or `status=<code>`.
3. Return 1.

### `spawnwhy(e: $processerr): $str`

**Purpose:** Why `process.spawn` failed, from its error: `not found: <m>`,
`permission denied: <m>` or `i/o error: <m>` (127.593; a failed spawn used to
be logged at info with the reason dropped).

### `main(): i64`

**Purpose:** Parse argv and dispatch to the matching command, returning that
command's exit code (0 success, non-zero failure).

**Dispatch:**

| argv[1] | Behaviour |
|---------|-----------|
| (none) / `--help` | `cli.cliprintusage()`, exit 0 |
| `--version` | `cli.cliprintversion()`, exit 0 |
| `<cmd> <help-arg>` | if `cli.cliishelp(argv[2])`, return `cli.cliprintcmdusage(cmd)` — checked **before** dispatch, so no command acts on a help request (story 134.19; `ooke serve --help` used to bind a port) |
| `new <name>` | `cli.clinew(name)`; with no name, log `usage: ooke new <name>`, exit 1 |
| `serve [path]` | `cli.runserve(path)`, default `"."` (story 134.37) |
| `build --cli [path]` | `run.build(path)`, default `"."` |
| `build [path]` | `cli.runbuild(path)`, default `"."` (story 134.25: the argument used to be read and ignored) |
| `run [path] [args…]` | `run.run(path; argv[3..])`, path default `"."` |
| `compile [path]` | see below; path default `"."` |
| `gen spec <container> <type>` | `cli.cligenspec(container; type)`; fewer than 5 args → usage (containers: stack, queue, set), exit 1 |
| `gen <type> <name>` | `cli.cligen(type; name)`; fewer than 4 args → usage, exit 1 |
| `repair <file>` | `repair.repairfile(file; 10)`; exit 1 if it returns > 0 (not clean), else 0 (121.66); no file → usage, exit 1 |
| anything else | log `unknown command: <cmd>`, usage, exit 1 |

**`compile`:**

1. Log `generating app build for <path>`; `gen = genscript()`. If empty, log
   an error naming the script and `OOKE_ROOT`, exit 1.
2. `process.spawn(@("sh"; gen; path))`; a spawn failure logs at error
   `Makefile generation failed: cannot run sh <gen>: <spawnwhy>`, exit 1.
3. `process.wait` (a plain `i32`, story 134.44 — it used to be matched with
   `$ok`/`$err` arms, which always took `$err`). Non-zero: return
   `childfailed("Makefile generation failed"; "sh <gen>"; code; stderr)`.
4. `process.spawn(@("make"; "-f"; "Makefile.serve"; "-C"; path))`; a spawn
   failure logs at error `compilation failed: cannot run make -f
   Makefile.serve: <spawnwhy>`, exit 1.
5. Wait; log make's stdout at info. Non-zero exit: return
   `childfailed("compilation failed"; "make -f Makefile.serve"; code; stderr)`
   (127.593), so the error names make's status or signal and carries its
   stderr, which holds the failing command's (clang's) stderr. Exit 0: log
   make's stderr (the toolchain's warnings) at info.
6. Log `compile complete`, exit 0.

## Constants

None.

## Control Flow

A single nested `if/el` ladder over the first argument, each leaf returning an
exit code via short-return `<`. The `run` command loops argv[3..] into a
mutable `@$str` to forward to `run.run`. The `compile` command is a linear
sequence of `process.spawn`/`process.wait` steps, each guarded for failure.
No recursion.

## Notes

- **Thin entry.** Apart from `compile` and the script lookup, every branch
  forwards to a library function, keeping `f=main` isolated to one module.
- **Canonical `$ok`/`$err`** in every argv `mt` match; `str.eq` for command
  comparisons.
