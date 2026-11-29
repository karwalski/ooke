# test/support/compilelog.sh — sourced by the shell tests that run
# `ooke compile`. Story 127.593.
#
# `ooke compile` logs make's stdout and stderr as one log line each, with the
# newlines escaped as \n. make's stderr always carries clang's
# -Woverride-module warnings, so a test that dropped lines matching
# 'override-module\|warning generated' dropped make's whole stderr, and with
# it the reason a build failed: test-install-compile once reported a failed
# link with nothing after the link line (127.593).
#
#   compilefail FILE   print the tail of an `ooke compile` log for a FAIL
#                      message: every logged message split at its \n, the
#                      clang warning noise dropped line by line, the last 20
#                      lines kept, each cut to 300 characters, indented.
compilefail() {
  awk '{ gsub(/\\n/, "\n"); print }' "$1" |
    grep -v -e '-Woverride-module' -e '^[0-9]* warnings* generated\.' -e '^"*,"ts":"' |
    tail -20 | cut -c1-300 | sed 's/^/       /'
}
