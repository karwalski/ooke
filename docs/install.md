# Installing ooke, and depending on it from another project

Story 134.10. Every command here was run from a **fresh clone outside the
development tree**, not from a working copy, because two defects this week
(ooke's `test/support`, story 134.21; toke's `stdlib/vendor`, story 127.85)
were invisible in a working tree and fatal in a clone.

## 0. What you are depending on

| | |
|---|---|
| ooke | **3.0.0** — see `docs/release-notes-3.0.0.md` |
| toke | **3.2.0 or later** — the first toke release containing `db47d591` (2026-10-01) — declared in `ooke.toml [requires]` |

**rc.2 (stories 138.7, 138.17):** toke `3.0.0` fails ooke's suite (the
template cache never stores, toke 127.226) and lacks the host-binding serve
functions `[server] host` uses (toke 138.1). toke `3.1.0` is the first toke
release that contains both, so the floor was that version.

**Since rc.2 (story 121.59 (3), 2026-10-01):** ooke confines template reads with
toke's `file.realpath` (toke 121.60) and links `os.write` from `os_glue.c`
(toke 121.70). Both arrived in toke merge `db47d591`, which is in **no released
toke** before 3.2.0.

**3.0.0 (2026-11-14):** toke 3.2.0 is the first release containing `db47d591`,
so `mintoke = "3.2.0"` and a release is enough again. The paragraph below is
the rc.1 record.

toke has **no released version that works**, and the pin is a commit you can
clone, not merely one whose compiler is correct — see step 2. `toke/VERSION`
has read `2.8.0`
since 2026-06-21 and has not moved across the entire v0.4 language break, so a
semver cannot express the requirement and the floor is a **commit**. Story
134.15 is the owner decision to cut that version; until it lands, pin the
commit. `docs/versioning.md` carries the evidence for all three floors — compile
(`b66bd8e`), behaviour (`c2aa278`) and installable (`6cc9061`) — and why the
highest is the one declared.

## 1. System dependencies

    macOS      brew install openssl@3 sqlite        (clang and make ship with Xcode CLT)
    Debian     sudo apt-get install -y clang make zlib1g-dev libssl-dev libsqlite3-dev

## 2. Build toke

    git clone https://github.com/karwalski/toke.git
    cd toke
    git checkout v3.2.0           # or later; toke 3.2.0 is ooke 3.0.0's floor (ooke.toml [requires])
    make

**A plain clone is sufficient at `6cc9061` or later, and only there.** toke's
third-party sources (under `stdlib/vendor/`) are
*tracked in the repository* as of toke's story 127.85 — no submodule to
initialise, no fetch step. Before that commit they were ignored, so a fresh
clone has **zero** vendored files and the build dies in clang with an opaque
`E9003` naming neither the dependency nor the cure.

That is why the pin is `6cc9061` and not `c2aa278`, even though `c2aa278` is
where ooke's behaviour becomes correct (`docs/versioning.md` §1). Story 134.10
found it by verifying this page from a clone instead of a working tree: a
clone at `c2aa278` cannot be built at all.

**Always build toke from clean when you change commit.** `git checkout` followed
by an incremental `make` produces a compiler that behaves like neither commit —
this cost story 134.16 a whole bisect. `make clean && make`.

This leaves the compiler at `toke/toke` (with a `toke/tkc` symlink).

## 3. Build ooke

    git clone https://github.com/karwalski/ooke.git
    cd ooke
    make                          # assumes toke is checked out beside ooke

`make` runs the floor gate first and refuses to build against a toke below
`[requires]`, by name. If toke is somewhere else:

    make TOKE_ROOT=/path/to/toke

`TOKE_ROOT` and `TKC` are both overridable from the environment or the command
line (they were hardcoded absolute paths until 134.16). `TKC` defaults to
`$TOKE_ROOT/toke`; override it alone to run a compiler built elsewhere against
that same tree.

The product is `./ooke-toke`. Rename it to `ooke` on your PATH.

## 4. Check the install

    make test                     # 12/12, 187 live assertions
    ./ooke-toke --version         # ooke 3.0.0
    ./ooke-toke new demosite      # scaffolds ooke.toml, pages/index.tk, templates/base.tkt

`make test` is not decoration: until story 134.5 (2026-09-19) the suite had
never executed, and until 134.17 its assertions could not fail. Both are fixed;
running it tells you something now.

    cd demosite && ../ooke-toke build      # exit 0, writes build/index.html

That last line failed until 2026-09-19 (story 134.24, fixed): `ooke build`
aborted on any project with an API route, and the scaffold was missing a
template. Both are repaired; the check is here because it is the shortest
end-to-end proof that your install works.

## 5. From a release tarball instead

    tar xzf ooke-v3.0.0-macos-arm64.tar.gz
    cd ooke-v3.0.0-macos-arm64
    ./ooke --version

(That is the GitHub release name, from `.github/workflows/release.yml`:
`ooke-<tag>-<macos|linux>-<arm64|x86_64>.tar.gz`. A tarball made locally by
`scripts/package_release.sh` is named `ooke-3.0.0-<uname -s>-<uname -m>`,
e.g. `ooke-3.0.0-darwin-arm64.tar.gz`.)

The binary is self-contained: no runtime, and it does not read anything out of
ooke's own source tree. Verify it against `checksums.txt` on the GitHub
release (`SHA256SUMS` for a local `package_release.sh` build). The
`MANIFEST.txt` inside the tarball records the ooke commit and the toke commit
and `VERSION` it was built with; a local build's `*.manifest.txt` also records
the **sha256 of the exact compiler** — check that against your own toke if you
need to reproduce the build.

`licenses/toke/` holds the notices of toke's standard library and of the C
libraries it vendors (cmark, a TOML parser, miniz). The `ooke` binary contains
their code, and so can an app that `ooke compile` builds: pass the notices on
with it.

The source tarball (`-src.tar.gz`) is a `git archive` of the tagged commit: it
contains the tracked files and nothing else, which is deliberately the same set
a `git clone` gives you.

## 6. Depending on ooke from another toke project

There are two different things people mean by this.

**(a) Using the ooke CLI** — you scaffold with `ooke new`, write `pages/`,
`templates/` and `content/`, and run `ooke serve` / `ooke build`. Your project
depends on the ooke binary and on the conventions in `docs/public-api.md`.
Your own `pages/*.tk` must be **v0.4 toke** (`==` for equality,
expression-`if`); 2.0.0-era sources do not compile.

**(b) Importing ooke's modules** — `i=router:ooke.router;` and friends, which is
what loke does at about 30 sites (story 134.11). Those modules are **not a
supported API surface**; see `docs/public-api.md` §2. If you do it anyway, you
need ooke's source tree, not just the binary: build ooke first, then compile
against its emitted interfaces with `-I <ooke>/src`, and link `<ooke>/src/ooke/*`
alongside the toke stdlib objects. `make print-build-vars` prints the exact
compiler, source lists and flags the ooke binary itself is built with — consume
that rather than copying the lists, which is precisely how ooke's own test
runner drifted out of linkability and reported twelve failures as skips
(story 134.5). The source lists and link flags are toke's own,
from `tkc --emit-deps` (story 121.76); add your program with
`make print-build-vars DEPS_EXTRA_TK=/abs/your.tk DEPS_EXTRA_INC="-I /abs/dir"`
so the std modules it imports are in the list too.
