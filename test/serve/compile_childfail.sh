#!/bin/sh
# Story 127.593: when a child of `ooke compile` fails, ooke says how.
#
# Under two concurrent `make -j6 test` runs, test-install-compile once failed
# with make's stdout ending at the link line and no reason anywhere in the
# log: main.tk logged make's stderr at info, and its only error line was
# "compilation failed". Now the failed child's stderr is logged at error and
# one error line names the command, its exit status or terminating signal,
# and whether it wrote anything on stderr, with the same facts as fields.
#
# Each case puts a fake on PATH that fails one way. The fake `make` passes
# every call through to the real make except `make -f Makefile.serve`, the
# build `ooke compile` runs (scripts/gen_app_makefile.sh calls make too).
#
#   status    the build exits 3 with a message on stderr: the message is
#             logged at error, and the error line says "exited with status 3"
#   silent    the build exits 2 and writes nothing: the error line says so
#   signal    the build kills itself with SIGKILL: "killed by signal 9 (SIGKILL)"
#   sigterm   the same with SIGTERM: "killed by signal 15 (SIGTERM)"
#   sighup    the same with SIGHUP: "killed by signal 1 (SIGHUP)" (127.599:
#             process.wait answered -1 for SIGHUP and for a failed wait
#             alike, so ooke could only say "one or the other")
#   gen       scripts/gen_app_makefile.sh exits 4 (a fake OOKE_ROOT): "Makefile
#             generation failed: sh <script> exited with status 4"
#   nospawn   no `sh` on PATH: "Makefile generation failed: cannot run sh
#             <script>: not found" (a failed spawn used to be logged at info
#             with its reason dropped)
#   linker    the real build, with a fake `clang` that fails the link and says
#             why: make's status (2) is named and the linker's own stderr is
#             in the log -- the failure the story could not see
#
# A passing compile is test-compile-app's and test-install-compile's.
#
# Usage: test/serve/compile_childfail.sh [path/to/ooke-toke]   (run by `make test`)
set -u

cd "$(dirname "$0")/../.." || exit 2
ROOT=$(pwd)
BIN=${1:-$ROOT/ooke-toke}
case $BIN in /*) ;; *) BIN=$ROOT/$BIN ;; esac
[ -x "$BIN" ] || { echo "error: no ooke binary at $BIN (run make first)" >&2; exit 2; }
. "$ROOT/test/support/compilelog.sh"
REALMAKE=$(command -v make) || { echo "error: no make on PATH" >&2; exit 2; }
REALCLANG=$(command -v clang) || { echo "error: no clang on PATH" >&2; exit 2; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ooke-childfail.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT INT TERM

pass=0; fail=0
ok()  { echo "  PASS $1"; pass=$((pass+1)); }
bad() { echo "  FAIL $1"; fail=$((fail+1)); }

echo "=== ooke compile names a failed child's status or signal (127.593) ==="

# fakemake <dir> <body>: a `make` that runs <body> for `-f Makefile.serve`
# and is the real make for every other call.
fakemake() {
  mkdir -p "$1"
  cat > "$1/make" <<EOF
#!/bin/sh
case " \$* " in
  *" Makefile.serve "*) $2 ;;
  *) exec "$REALMAKE" "\$@" ;;
esac
EOF
  chmod +x "$1/make"
}

# compile <name> <PATH prefix> [OOKE_ROOT]: compile a fresh copy of testproj;
# output in $tmp/<name>.out, exit status in rc.
compile() {
  rm -rf "$tmp/$1"; cp -R "$ROOT/testproj" "$tmp/$1" && rm -rf "$tmp/$1/build"
  (cd "$tmp" && PATH="$2:$PATH" OOKE_ROOT="${3:-$ROOT}" "$BIN" compile "$1") >"$tmp/$1.out" 2>&1
  rc=$?
}

# expect <case> <fixed string>...: rc is 1 and every string is in the output.
expect() {
  c=$1; shift
  if [ "$rc" -ne 1 ]; then bad "$c: ooke compile exited $rc, want 1"; return; fi
  for s in "$@"; do
    if ! grep -qF -- "$s" "$tmp/$c.out"; then
      bad "$c: no '$s' in the output"
      compilefail "$tmp/$c.out"
      return
    fi
  done
  ok "$c: exit 1; $(echo "$1" | cut -c1-90)"
}

fakemake "$tmp/f_status" 'echo "fakemake: the link step failed" >&2; exit 3'
compile status "$tmp/f_status"
expect status \
  'compilation failed: make -f Makefile.serve exited with status 3' \
  '"status":"3"' \
  '{"level":"error","msg":"fakemake: the link step failed\n"'

fakemake "$tmp/f_silent" 'exit 2'
compile silent "$tmp/f_silent"
expect silent \
  'compilation failed: make -f Makefile.serve exited with status 2; it wrote nothing to stderr'

fakemake "$tmp/f_kill" 'kill -KILL $$'
compile signal "$tmp/f_kill"
expect signal \
  'compilation failed: make -f Makefile.serve was killed by signal 9 (SIGKILL); it wrote nothing to stderr' \
  '"signal":"9"'

fakemake "$tmp/f_term" 'echo "fakemake: terminating" >&2; kill -TERM $$'
compile sigterm "$tmp/f_term"
expect sigterm \
  'compilation failed: make -f Makefile.serve was killed by signal 15 (SIGTERM)' \
  'fakemake: terminating'

fakemake "$tmp/f_hup" 'kill -HUP $$'
compile sighup "$tmp/f_hup"
expect sighup \
  'compilation failed: make -f Makefile.serve was killed by signal 1 (SIGHUP); it wrote nothing to stderr' \
  '"signal":"1"'

mkdir -p "$tmp/fakeroot/scripts"
printf '#!/bin/sh\necho "fakegen: cannot read ooke.toml" >&2\nexit 4\n' > "$tmp/fakeroot/scripts/gen_app_makefile.sh"
compile gen "$tmp/nobin" "$tmp/fakeroot"
expect gen \
  "Makefile generation failed: sh $tmp/fakeroot/scripts/gen_app_makefile.sh exited with status 4" \
  'fakegen: cannot read ooke.toml'

# No `sh` on PATH: the generator cannot be spawned at all.
rm -rf "$tmp/nospawn"; cp -R "$ROOT/testproj" "$tmp/nospawn"
(cd "$tmp" && PATH="$tmp/nobin" OOKE_ROOT="$ROOT" "$BIN" compile nospawn) >"$tmp/nospawn.out" 2>&1
rc=$?
expect nospawn \
  "Makefile generation failed: cannot run sh $ROOT/scripts/gen_app_makefile.sh: not found"

# The real build. The fake clang fails only the final link (-o build/<app>).
mkdir -p "$tmp/f_clang"
cat > "$tmp/f_clang/clang" <<EOF
#!/bin/sh
case " \$* " in
  *" -o build/testproj "*) echo "fakeclang: ld: out of resources linking build/testproj" >&2; exit 1 ;;
  *) exec "$REALCLANG" "\$@" ;;
esac
EOF
chmod +x "$tmp/f_clang/clang"
compile linker "$tmp/f_clang"
expect linker \
  'compilation failed: make -f Makefile.serve exited with status 2' \
  'fakeclang: ld: out of resources linking build/testproj'

echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
