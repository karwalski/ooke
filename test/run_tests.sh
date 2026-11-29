#!/usr/bin/env bash
#
# ooke test runner — compiles and executes every test/*/test_*.tk (story 134.5).
#
# Before 134.5 this script existed but had never been run: its hand-copied list
# of stdlib C sources had drifted from the Makefile's (capabilities.c and
# image.c were missing), so every one of the 12 tests failed to link and was
# reported as "SKIP", and `make test-run` was a TODO that printed nothing.
#
# Two rules follow from that, and they are the point of this file:
#
#   1. NOTHING about the build is restated here. The compiler, the stdlib and
#      vendor source lists, the flags and the ooke module IR all come from
#      `make print-build-vars`, so the suite cannot silently drift from the
#      binary it is meant to test (defect D24). The source lists are toke's
#      own, from `tkc --emit-deps` (story 121.76).
#   2. A test that will not compile or will not link is a FAILURE, not a skip.
#      The exit status is the number of tests that did not pass.
#
# Usage:  test/run_tests.sh [name ...]      # no names = every test
#
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
ROOT=$(pwd)

OBJ_DIR="$ROOT/build/testobj"
LIB="$ROOT/build/libookestd.a"
# 127.590: a harness that runs a test binary of its own (test/template/*.sh)
# names its own OOKE_TEST_BIN_DIR, so under make -j it never compiles, links or
# runs over another run's copy.  Default: build/testbin.
BIN_DIR="${OOKE_TEST_BIN_DIR:-$ROOT/build/testbin}"

# ── Build configuration, taken from the Makefile ────────────────────────────
vars=$(make -s --no-print-directory print-build-vars) || {
  echo "error: 'make print-build-vars' failed — cannot determine the build configuration" >&2
  exit 2
}
eval "$vars"

: "${TKC:?}" "${CFLAGS:?}" "${OOKE_LL:?}"

# ── 1. ooke module IR ───────────────────────────────────────────────────────
# The tests import ooke.* and link against the same IR the binary links.
if ! make -s --no-print-directory $OOKE_LL; then
  echo "error: could not build the ooke module IR (make $OOKE_LL)" >&2
  exit 2
fi

# ── 1b. the assertion helper the tests assert through (story 134.17) ────────
# ookeassert is test-only, so like std.test it is named here and not in the
# Makefile's product lists — but it is built by the Makefile so `make check`
# and `make test-check` can resolve `i=chk:ookeassert;` too.
ASSERT_LL="$ROOT/build/ookeassert"
ASSERT_INC="$ROOT/test/support"
if ! make -s --no-print-directory build/ookeassert; then
  echo "error: could not build the assertion helper (make build/ookeassert)" >&2
  exit 2
fi

# ── 1c. the C the tests link, asked of tkc (story 121.76) ───────────────────
# The tests import std.test and others ooke does not, so the stdlib set is
# derived again with every test program added (DEPS_EXTRA_TK), now that the
# interfaces they import (ooke.*, ookeassert) exist. This replaces a hand-named
# list of std.test's C files -- the same hand-list a toke file split breaks.
test_srcs=""
for f in "$ROOT"/test/*/test_*.tk; do test_srcs="$test_srcs $f"; done
vars=$(make -s --no-print-directory print-build-vars \
         DEPS_EXTRA_TK="$test_srcs" DEPS_EXTRA_INC="-I $ASSERT_INC") || {
  echo "error: 'make print-build-vars' could not derive the tests' stdlib sources" >&2
  exit 2
}
eval "$vars"
: "${STDLIB_SRCS:?}" "${LIBS:?}"

# ── 2. stdlib + vendor archive, built once and reused by every test ─────────
# Linking ~80 C files per test made the suite too slow to run, which is part of
# why it never was. Compile each translation unit once, cache it in build/,
# and archive.
mkdir -p "$OBJ_DIR" "$BIN_DIR"
objs=()
stale=()
for src in $STDLIB_SRCS $VENDOR_SRCS; do
  obj="$OBJ_DIR/$(echo "${src#$ROOT/}" | tr '/' '_' | sed 's/\.c$/.o/')"
  objs+=("$obj")
  if [ ! -f "$obj" ] || [ "$src" -nt "$obj" ]; then
    stale+=("$src|$obj")
  fi
done

if [ ${#stale[@]} -gt 0 ]; then
  echo "=== Compiling ${#stale[@]} C translation unit(s) for the test archive ==="
  # The pair is passed as an argument ($1), not spliced in with `xargs -I{}`:
  # BSD xargs caps an -I replacement at 255 bytes (its -S default), and a toke
  # checkout at a longer path than ../toke pushed the command past it, so the
  # suite died with "command line cannot be assembled, too long" before a
  # single test ran. -0 and -n 1 work the same on BSD and GNU xargs.
  printf '%s\0' "${stale[@]}" |
    CFLAGS="$CFLAGS" xargs -0 -n 1 -P "$(sysctl -n hw.ncpu 2>/dev/null || echo 4)" \
      bash -c 'IFS="|" read -r s o <<< "$1"; clang $CFLAGS -c "$s" -o "$o"' _ || {
        echo "error: stdlib/vendor compile failed" >&2; exit 2; }
fi
# Built under a private name and renamed into place (127.590): rm-then-ar left
# a window with no archive, or half of one, for any run linking at that moment.
libtmp="$LIB.$$"
rm -f "$libtmp"
ar rcs "$libtmp" "${objs[@]}" || { rm -f "$libtmp"; exit 2; }
mv -f "$libtmp" "$LIB" || exit 2

# ── 3. Compile, link and run each test ──────────────────────────────────────
if [ $# -gt 0 ]; then
  tests=()
  for n in "$@"; do tests+=("test/$n/test_$n.tk"); done
else
  tests=(test/*/test_*.tk)
fi

pass=0; fail=0
failed_names=()

for f in "${tests[@]}"; do
  bn=$(basename "$f" .tk)
  ll="$BIN_DIR/$bn.ll"
  exe="$BIN_DIR/$bn"
  log="$BIN_DIR/$bn.log"

  # Compile from src/ so `i=…:ooke.*` imports resolve against the .tki files.
  if ! (cd "$ROOT/src" && "$TKC" --emit-llvm -I "$ASSERT_INC" "../$f" --out "$ll") >"$log" 2>&1; then
    printf "  FAIL %-24s (codegen)\n" "$bn"; sed 's/^/       /' "$log" | head -5
    fail=$((fail+1)); failed_names+=("$bn:codegen"); continue
  fi

  if ! clang -x ir "$ll" $OOKE_LL "$ASSERT_LL" -x none "$LIB" \
        $LDFLAGS $LIBS -o "$exe" >"$log" 2>&1; then
    printf "  FAIL %-24s (link)\n" "$bn"
    grep -v '\-Woverride-module\|warning generated' "$log" | sed 's/^/       /' | head -8
    fail=$((fail+1)); failed_names+=("$bn:link"); continue
  fi

  # Each run gets a fresh fixture directory (127.590): a test that writes files
  # writes them under OOKE_TEST_TMP, never at a fixed /tmp name another run of
  # the same binary could rewrite. A caller's own OOKE_TEST_TMP is not used:
  # it would be shared by every test in this run.
  work=$(mktemp -d "${TMPDIR:-/tmp}/ooke-$bn.XXXXXX") || exit 2
  output=$(OOKE_TEST_TMP="$work" "$exe" 2>&1); rc=$?
  rm -rf "$work"

  # A test fails on a printed assertion failure as well as on a non-zero exit.
  # Both paths are load-bearing. Assertions report through ookeassert (story
  # 134.17), which prints `FAIL: <what>: got <x>, want <y>` AND returns the
  # result, and every test now folds those results into its own return value —
  # so a failure reaches the exit status. The printed-failure check stays as
  # the backstop for std.test's own `test.assert`/`test.fail`, whose results
  # are still discarded at their call sites, and for any assertion a future
  # test forgets to fold in.
  asserts=$(printf '%s' "$output" | grep -cE 'kind=assertion_failed|^ASSERT(_[A-Z]+)? FAILED|^FAIL: ')

  if [ "$rc" -eq 0 ] && [ "$asserts" -eq 0 ]; then
    printf "  PASS %-24s\n" "$bn"; pass=$((pass+1))
  else
    if [ "$rc" -ne 0 ]; then
      printf "  FAIL %-24s (exit=%d, %s failed assertion(s))\n" "$bn" "$rc" "$asserts"
      failed_names+=("$bn:run($rc)")
    else
      printf "  FAIL %-24s (%s failed assertion(s), exit 0)\n" "$bn" "$asserts"
      failed_names+=("$bn:assert($asserts)")
    fi
    printf '%s\n' "$output" | grep -E 'kind=assertion_failed|^ASSERT(_[A-Z]+)? FAILED|^FAIL: ' | head -6 | sed 's/^/       /'
    fail=$((fail+1))
  fi
done

echo "---"
echo "$pass passed, $fail failed, of $((pass+fail))"
if [ $fail -gt 0 ]; then
  printf '%s\n' "failed: ${failed_names[*]}"
fi
exit $(( fail > 0 ? 1 : 0 ))
