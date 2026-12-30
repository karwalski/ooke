---
source_file: "run.tk"
source_hash: "198e3589ce7aa3ded284b67a26b5e97051eb3b34f04662c4b1004ddb57136729"
compiler_version: "3.0.0"
generated_at: "2026-10-01T00:00:00Z"
format_version: "1.0"
---

## Module

**Name:** `ooke.run`

The ooke CLI compile-and-run driver. Reads a project's `ooke.toml` `[package]`
section to discover the entry point and binary name, spawns `tkc` to compile
the entry point into `build/<name>`, then executes the produced binary
(forwarding caller arguments) or, in build mode, stops after a successful
compile. Used by the ooke CLI for `ooke run` and `ooke build --cli`.

**Imports:**
- `std.str` (alias `str`) — string concatenation and length.
- `std.log` (alias `log`) — structured progress/error logging.
- `std.file` (alias `file`) — read config, test for entry/output existence, make the build dir.
- `std.path` (alias `path`) — join project dir with relative paths.
- `std.toml` (alias `toml`) — parse `ooke.toml` and read typed `[package]` keys.
- `std.process` (alias `process`) — spawn `tkc` / the built binary and capture exit code + stdout/stderr.
- `std.io` (alias `io`) — write the program's stdout to ooke's stdout (121.67).
- `std.os` (alias `os`) — write the program's stderr raw to ooke's stderr descriptor (121.69).
- `ooke.config` (alias `config`) — `configsection`, so a missing `[package]` is an empty table (121.69).

## Types

### `$runerr`

Error type for the fallible functions (`loadclicfg`, `runcompile`). In the
current source only `loadclicfg` produces one (a failed read or parse);
`runcompile` reports every failure by returning `""`.

| Field | Type | Description |
|-------|------|-------------|
| `msg` | `$str` | Human-readable failure description. |

### `$clicfg`

The resolved per-project CLI configuration drawn from `[package]`.

| Field | Type | Description |
|-------|------|-------------|
| `name` | `$str` | Output binary name (`[package].name`). Default `"app"`. |
| `entry` | `$str` | Entry-point source path, relative to the project dir (`[package].entry`). Default `"src/main.tk"`. |

## Functions

### `signame(sig: i64): $str`

**Purpose:** The name of a POSIX signal whose number is the same on Linux and
macOS (1 HUP, 2 INT, 3 QUIT, 4 ILL, 6 ABRT, 8 FPE, 9 KILL, 11 SEGV, 13 PIPE,
14 ALRM, 15 TERM), e.g. `"SIGKILL"`; `""` for any other number. Moved from
`ooke.main` (127.593) in 127.599 so every caller of `process.wait` shares it.

### `killedby(sig: i64): $str`

**Purpose:** `was killed by signal <n> (<SIGNAME>)`, the name omitted when
`signame` has none.

### `waitwhy(e: $waiterr): $str`

**Purpose:** Why a child has no exit status, worded to follow its name
(127.599; `process.wait` is `i32!$waiterr` since toke 127.596):
`$signaled:n` → `killedby(n)`; `$badhandle:m` → `could not be waited for,
not a process handle: <m>`; `$io:m` → `could not be waited for: <m>`. Used by
`runcompile`, `runexec`, `ooke.repair` and `ooke.main`'s `compile`.

### `waitstatus(e: $waiterr): i64`

**Purpose:** The exit status ooke passes on for a child with no exit status:
`128 + n` for `$signaled:n` (as a POSIX shell reports it), `1` otherwise.

### `loadclicfg(projectdir: $str): $clicfg!$runerr`

**Purpose:** Load `<projectdir>/ooke.toml` and extract the `[package]` `name`
and `entry`, applying defaults for absent keys.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `projectdir` | `$str` | Project root directory. |

**Returns:** `$clicfg!$runerr` — the resolved config, or `$runerr` if the TOML
file cannot be read or parsed.

**Logic:**

1. `tomlpath = path.join(projectdir; "ooke.toml")`.
2. Read the file with `file.read`; a failure is
   `$runerr{msg:"cannot read <tomlpath>"}`.
3. Parse the source with `toml.load`; propagate parse failure as `$runerr`.
4. Look up the `package` section with `config.configsection(tab;"package")`
   — a missing section is an empty table, so both keys take their defaults
   (121.69 (1): it fell back to the root table, so without `[package]` a
   top-level `name` or `entry` named the binary and the entry point).
5. Read `name` with `toml.str(pkg;"name")`, matched `{$ok:v v; $err:e "app"}`.
6. Read `entry` with `toml.str(pkg;"entry")`, matched
   `{$ok:v v; $err:e "src/main.tk"}`.
7. Return `$clicfg{name; entry}`.

**Error handling:** Only `file.read` and `toml.load` raise `$runerr`. Section and
key lookups are total — they fall back to the documented default.

### `runcompile(projectdir: $str; cfg: $clicfg): $str!$runerr`

**Purpose:** Compile the project's entry point with `tkc` and return the path of
the produced binary, or an empty string when there is no binary.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `projectdir` | `$str` | Project root directory. |
| `cfg` | `$clicfg` | Resolved CLI config (entry + binary name). |

**Returns:** `$str!$runerr` — the output binary path on success; an empty `$str`
on any failure. No path in the current source returns `$runerr`.

**Logic:**

1. `entrypath = path.join(projectdir; cfg.entry)`.
2. If `!file.exists(entrypath)`, log `"entry point not found: <entrypath>"`
   and return `""`.
3. `outbin = path.join(projectdir; str.concat("build/"; cfg.name))`.
4. `builddir = path.join(projectdir; "build")`; create it with `file.mkdir`,
   matched `{$ok:v v; $err:e false}` (result discarded).
5. Log `"compiling <entrypath> -> <outbin>"`.
6. Spawn `tkc <entrypath> --out <outbin>` via
   `process.spawn(@("tkc";entrypath;"--out";outbin))`, matched
   `{$ok:v v; $err:e 0}` to a handle `h`. If `h==0`, log
   `"failed to spawn tkc"` and return `""`.
7. `waited = process.wait(h)`, an `i32!$waiterr` (story 127.599; toke
   127.596).
8. `errout = process.stderr(h)` matched `{$ok:v v; $err:e ""}`. `ecode` is
   `waited`'s exit status; on `$err` return `runcompilewait(e; errout)`.
9. If `!(ecode==0)`, log `"tkc error: <errout>"` and return `""`.
10. If `str.len(errout) > 0`, log `"tkc: <errout>"`.
11. If `!file.exists(outbin)`, log `"compilation produced no output binary"` and
    return `""`.
12. Return `outbin`.

**Error handling:** Every failure (missing entry, spawn failure, non-zero `tkc`
exit, no output binary) is logged at error level (121.66; it was info) and
returned as `""`; callers
treat empty as failure. A `process.stderr` failure reads as `""`.

**Story 134.45:** `process.wait` was matched with `$ok`/`$err` arms; it
compiled and always took the `$err` arm (toke 127.202), so every compile,
successful or not, reported "tkc error" and `ooke run` / `build --cli` never
ran anything. From 134.45 to 127.599 the bare `i32` status was compared;
since toke 127.596 it is a result again, a real one, and is matched.

### `runcompilewait(e: $waiterr; errout: $str): $str`

**Purpose:** tkc ended with no exit status (a signal, or a failed wait): log
at error `tkc <waitwhy(e)>`, then `tkc error: <errout>` if tkc wrote any
stderr, and return `""` (127.599).

### `runexec(binpath: $str; passargs: @$str): i64`

**Purpose:** Execute a compiled binary, forwarding extra arguments, and return
its exit code.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `binpath` | `$str` | Path to the binary to run. |
| `passargs` | `@$str` | Arguments to forward to the binary. |

**Returns:** `i64` — the binary's exit code; `128 + N` if it was ended by
signal `N`, as a POSIX shell reports it; `1` if it could not be spawned or
waited for.

**Logic:**

1. Initialise a mutable command array `cmdparts = mut.@(binpath)` (binary path as argv[0]).
2. Loop `i` from `0` (inclusive) to `passargs.len` (exclusive), appending each
   `passargs.get(i)` to `cmdparts` (reassigning `cmdparts` to the appended array).
3. Log `"running <binpath>"`.
4. Spawn `cmdparts` via `process.spawn`, matched `{$ok:v v; $err:e 0}` to handle
   `h`. If `h = 0`, log `"failed to spawn binary"` and return `1`.
5. `waited = process.wait(h)`, an `i32!$waiterr` (story 127.599; toke
   127.596). Before 134.45 it read `-1` for every child, so `ooke run`
   exited 255 even when the program exited 0; from 134.45 to 127.599 a
   program killed by signal `N` gave `-N`, so `ooke run` exited `256 - N`.
6. `sout = process.stdout(h)` matched `{$ok:v v; $err:e ""}`; if non-empty,
   write it unchanged to ooke's stdout with `io.print` (121.67: it was logged
   as a JSON info record on stderr, so the program's output could not be piped
   or redirected).
7. `serr = process.stderr(h)` matched `{$ok:v v; $err:e ""}`; write it
   unchanged to ooke's stderr with `runwriteraw(os.stderrfd(); serr)`
   (121.69 (2): it was logged as one JSON info record, so the program's own
   JSON log lines came back escaped inside ooke's `msg`).
8. `$ok:c` → return `c`; `$err:e` → return `runexecwait(binpath; e)`. The
   program's output is written first in both cases.

**Error handling:** A spawn failure logs `"failed to spawn binary"` and
returns `1`. stdout/stderr failures read as `""`. The child's output is
captured after it exits, not streamed (std.process cannot hand the child
ooke's descriptors): its stdout is then written to stdout verbatim, then
its stderr to stderr verbatim. `os.write` is used because std.io has no
stderr write without an added newline (`io.eprintln` appends one).

### `runexecwait(binpath: $str; e: $waiterr): i64`

**Purpose:** Log at error `<binpath> <waitwhy(e)>` (e.g. `build/app was
killed by signal 15 (SIGTERM)`) and return `waitstatus(e)` (127.599).

### `runwriteraw(fd: i64; s: $str): bool`

**Purpose:** Write all of `s` to descriptor `fd`, adding nothing.

**Logic:** While `s` has bytes left, `n` is `os.write(fd; rest)` (one
`write(2)`), matched -- `os.write` returns `i64!oserr` -- to the bytes written,
or 0 on an error. `n <= 0` returns `false`;
otherwise `rest` becomes `str.slice(rest; n; str.len(rest))`, so a short
write is continued where it stopped. Returns `true` once everything is
written (at once for an empty `s`).

### `run(projectdir: $str; passargs: @$str): i64`

**Purpose:** Compile then run a project. Entry point for `ooke run`.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `projectdir` | `$str` | Project root directory. |
| `passargs` | `@$str` | Arguments forwarded to the built binary. |

**Returns:** `i64` — the built binary's exit code, or `1` if config load or
compilation fails.

**Logic:**

1. `cfg = loadclicfg(projectdir)` matched
   `{$ok:v v; $err:e $clicfg{name:"app";entry:"src/main.tk"}}` (a load failure
   falls back to the default config).
2. `binpath = runcompile(projectdir; cfg)` matched `{$ok:v v; $err:e ""}`.
3. If `str.len(binpath) = 0`, log `"compilation failed, aborting run"` and return `1`.
4. Otherwise return `runexec(binpath; passargs)`.

**Error handling:** Config-load failure degrades to the default config; a compile
that yields no binary returns `1`.

### `build(projectdir: $str): i64`

**Purpose:** Compile a project without running it. Entry point for `ooke build`.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `projectdir` | `$str` | Project root directory. |

**Returns:** `i64` — `0` on a successful build, `1` if compilation fails.

**Logic:**

1. `cfg = loadclicfg(projectdir)` matched
   `{$ok:v v; $err:e $clicfg{name:"app";entry:"src/main.tk"}}`.
2. `binpath = runcompile(projectdir; cfg)` matched `{$ok:v v; $err:e ""}`.
3. If `str.len(binpath) = 0`, log `"compilation failed"` and return `1`.
4. Log `"built: <binpath>"` and return `0`.

**Error handling:** A compile that yields no binary returns `1`.

## Control Flow

`run` and `build` are the two entry points. Both first call `loadclicfg`
(read + parse `ooke.toml`, default-fill `[package]`), then `runcompile` (spawn
`tkc`). `run` continues into `runexec` to spawn the built binary and propagate
its exit code; `build` stops after reporting the built path. `runcompile` and
`runexec` are the two process-spawning leaves; `loadclicfg` is the only
TOML-reading leaf. Data flows `loadclicfg → $clicfg → runcompile → binpath →
runexec`.

## Notes

- **Canonical result form.** Match arms use `$ok`/`$err`.
- **`process.wait` is matched** (story 127.599): `$ok` is the exit status,
  `$err` a `$waiterr`, worded by `waitwhy`. From 134.45 until toke 127.596 it
  was a bare `i32` and was compared.
- **`tkc` from `PATH`.** `runcompile` spawns `"tkc"` by name; the compiler
  must be on `PATH`. Its output is `build/<name>` under the project.
- **Failures are logged at error level** (story 121.66; they were `log.info`).
  A missing entry point, a failed spawn, a `tkc` error, a missing output
  binary and the "compilation failed" lines are `log.error`; progress lines
  (`compiling`, `running`, `built`) and a successful compile's `tkc:` output
  stay info. The non-zero exit status of `run`/`build` still marks the
  failure.
