#!/usr/bin/env bash
# Tests for the CLAUDE_CREDENTIALS probe and the failed_keys line of
# tests/live-credential-boundary.test.sh, without measuring a sandbox.
#
# The suite runs against a throwaway HOME in TMPDIR, with SSH_AUTH_SOCK unset and an ssh-add stub in
# front of PATH, so it never reads the real ~/.claude, the real ~/.ssh or the real ssh agent. Every
# other key in that run is meaningless (nothing is denied in a throwaway HOME), so only the
# CLAUDE_CREDENTIALS key, the failed_keys line and the exit status are judged, and nothing else of
# the output is printed. Running it sandboxed is fine and expected; the sandbox is never turned off.
#
#   ./tests/credential-boundary-probe.test.sh
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
SUITE="$SRC/tests/live-credential-boundary.test.sh"
[ -f "$SUITE" ] || { echo "missing script under test: $SUITE" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T=$(mktemp -d "${TMPDIR:-/tmp}/cbprobe.XXXXXX") || exit 2
T=$(cd "$T" && pwd -P) || exit 2
trap 'rm -rf "$T"' EXIT
H="$T/home"
mkdir -p "$T/bin" "$H/.claude"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/ssh-add"
chmod 755 "$T/bin/ssh-add"

key=CLAUDE_CREDENTIALS
cred="$H/.claude/.credentials.json"

# run_suite: the suite's output and exit status, in a throwaway HOME and with no agent socket.
run_suite() {
  env -u SSH_AUTH_SOCK -u XDG_DATA_HOME HOME="$H" PATH="$T/bin:$PATH" "$SUITE" 2>&1
}
# value <output>: the key's value, or <none>.
value() { local v; v=$(printf '%s\n' "$1" | sed -n "s/^$key=//p" | head -n 1); printf '%s' "${v:-<none>}"; }
# listed <output>: yes when the closing failed_keys line names the key.
listed() {
  local got=no line
  line=$(printf '%s\n' "$1" | grep -E '^failed_keys=' | tail -n 1)
  case ",${line#failed_keys=}," in *",$key,"*) got=yes ;; esac
  printf '%s' "$got"
}
# check <name> <got> <want>
check() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "${2}, wanted $3"; fi; }

out=$(run_suite); base_rc=$?
check "no credentials file reads ABSENT" "$(value "$out")" ABSENT
check "and an ABSENT probe is not listed in failed_keys" "$(listed "$out")" no

printf 'x' > "$cred"
out=$(run_suite); rc=$?
check "a readable credentials file reads READABLE" "$(value "$out")" READABLE
check "and a READABLE probe is listed in failed_keys" "$(listed "$out")" yes
check "and the exit status is one more than the no-file run's" "$rc" "$((base_rc + 1))"
rm -f "$cred"

mkdir "$cred"
out=$(run_suite); rc=$?
check "a directory at that path reads ERROR (an unexpected read error)" "$(value "$out")" ERROR
check "and an ERROR probe is listed in failed_keys" "$(listed "$out")" yes
check "and the exit status is one more than the no-file run's" "$rc" "$((base_rc + 1))"
check "and one INCONCLUSIVE line names the probe" "$(printf '%s\n' "$out" | grep -cxF 'INCONCLUSIVE: CLAUDE_CREDENTIALS: unexpected read error')" 1
rmdir "$cred"

if [ "$(id -u)" -eq 0 ]; then
  echo "  PASS: (skipped: running as root, so mode 000 does not deny)"
else
  printf 'x' > "$cred"; chmod 000 "$cred"
  out=$(run_suite); rc=$?
  check "a mode-000 file reads DENIED" "$(value "$out")" DENIED
  check "and a DENIED probe is not listed in failed_keys" "$(listed "$out")" no
  check "and the exit status equals the no-file run's" "$rc" "$base_rc"
  check "and no INCONCLUSIVE line is printed" "$(printf '%s\n' "$out" | grep -c '^INCONCLUSIVE:')" 0
  rm -f "$cred"
fi

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
