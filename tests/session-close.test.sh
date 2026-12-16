#!/usr/bin/env bash
# Tests for dot_claude/hooks/executable_session-close.sh, the SessionEnd hook that records the ended
# session and starts `queue-merge close` in the background.
#
# HOME is a temporary directory whose ~/.local/bin/queue-merge is a slow stub, so no case reaches the
# real queue folder. One case runs the source's queue-merge on what the hook wrote, with an empty
# queue folder.
#
#   ./tests/session-close.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$SRC/dot_claude/hooks/executable_session-close.sh"
QM="$SRC/dot_local/bin/executable_queue-merge"
for f in "$HOOK" "$QM"; do [ -f "$f" ] || { echo "missing script under test: $f" >&2; exit 2; }; done
[ -x /opt/homebrew/bin/bash ] || { echo "no /opt/homebrew/bin/bash" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }
T="$(mktemp -d "${TMPDIR:-/tmp}/session-close.XXXXXX")" && [ -d "$T" ] || exit 2
trap 'rm -rf "$T"' EXIT
H="$T/home"; ST="$H/.local/state/queue-merge"; mkdir -p "$H/.local/bin"
now() { /usr/bin/python3 -I -c 'import time; print(int(time.time() * 1000))'; }

stub() { # <seconds>: the stand-in for the pass
  printf '#!/bin/sh\nsleep %s\necho "$* in $(pwd)" >> "%s/ran"\necho "the pass spoke"\n' "$1" "$T" > "$H/.local/bin/queue-merge"
  chmod 755 "$H/.local/bin/queue-merge"
}
# fire <payload> [VAR=value...]: run the hook as the settings do; OUT, RC and MS
fire() {
  local payload=$1 from; shift
  rm -f "$T/ran"; rm -rf "${ST:?}/ended"; from=$(now)
  OUT=$(printf '%s' "$payload" | env -u HC_TERMINAL_ID HOME="$H" "$@" /opt/homebrew/bin/bash "$HOOK" 2>&1); RC=$?
  MS=$(($(now) - from))
}
ran() { for _ in $(seq 100); do [ -s "$T/ran" ] && break; sleep 0.1; done; cat "$T/ran" 2>/dev/null; }
recorded() { cat "$ST"/ended/* 2>/dev/null; }
shape() { recorded | grep -cE "^$1 [0-9]{10}\.[0-9]{6}$"; }
SID=11111111-2222-3333-4444-555555555555
PAYLOAD="{\"session_id\":\"$SID\",\"cwd\":\"/x\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"prompt_input_exit\"}"

echo "A. it returns at once, and the pass finishes after it"
stub 2; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "silent, exit 0" "$RC|$OUT" "0|"
if [ "$MS" -lt 1000 ]; then _pass "under a second with a pass that takes two"; else _fail "under a second with a pass that takes two" "$MS ms"; fi
is "the pass has not finished yet" "$([ -e "$T/ran" ] && echo finished)" ""
is "the pass then ran, from /" "$(ran)" "close in /"
is "its output is in the log" "$(sleep 0.3; tail -1 "$ST/close.log")" "the pass spoke"

echo "B. it records the ended session"
stub 0; fire "$PAYLOAD" HC_TERMINAL_ID=t1; ran >/dev/null
is "the terminal of the app and the time" "$(shape "$(hostname -s)/t1")" 1
fire "$PAYLOAD" HC_TERMINAL_ID=t1 LC_ALL=nl_BE.UTF-8; ran >/dev/null
is "the same in a locale that writes a decimal comma" "$(shape "$(hostname -s)/t1")" 1
fire "$PAYLOAD"; ran >/dev/null
is "the session id outside the app" "$(shape "$SID")" 1
mkdir "$T/queue"; HOME="$H" QUEUE_DIR="$T/queue" "$QM" close 2>/dev/null
is "queue-merge close reads that file, and forgets it when no note waits for it" "$?|$(recorded)" "0|"

echo "C. whatever it is given, it is silent and the pass starts"
for bad in 'not json' '' '{}' '{"session_id":"a b"}' '{"session_id":"a\nb/../c d"}'; do
  fire "$bad"
  is "payload '$bad': silent, no session recorded, the pass ran" "$RC|$OUT|$(recorded)|$(ran)" "0|||close in /"
done
fire "$PAYLOAD" HC_TERMINAL_ID='t1; id'
is "a terminal id with other characters is not recorded" "$RC|$OUT|$(recorded)|$(ran)" "0|||close in /"
rm -f "$H/.local/bin/queue-merge"; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "no queue-merge: silent, exit 0" "$RC|$OUT" "0|"

echo "D. the log keeps its last 500 lines"
stub 0; mkdir -p "$ST"; seq 600 > "$ST/close.log"; fire "$PAYLOAD" HC_TERMINAL_ID=t1; ran >/dev/null; sleep 0.5
is "600 lines and one pass leave 500, the newest last" "$(wc -l < "$ST/close.log" | tr -d ' ')|$(tail -1 "$ST/close.log")" "500|the pass spoke"
is "no file is left beside it" "$(find "$ST" -name 'close.log.*')" ""

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
