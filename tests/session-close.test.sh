#!/usr/bin/env bash
# test-slow  # 13 s on 2027-01-02
# Tests for dot_claude/hooks/executable_session-close.sh, the SessionEnd hook that records the ended
# session and starts `queue-merge close` and then `time-budget weekly` in the background.
#
# HOME is a temporary directory whose ~/.local/bin holds slow stubs of both, so no case reaches the
# real queue folder or a forge. One case runs the source's queue-merge on what the hook wrote, with an empty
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
  printf '#!/bin/sh\nsleep %s\necho "$* in $(pwd)" >> "$RUN/ran"\necho "the pass spoke"\n' "$1" > "$H/.local/bin/queue-merge"
  chmod 755 "$H/.local/bin/queue-merge"
}
budget() { # <seconds>: the stand-in for the check of the time limits; it notes what the pass had done by then
  printf '#!/bin/sh\nhad=$(cat "$RUN/ran")\nsleep %s\necho "$* in $(pwd) after: $had" > "$RUN/checked"\n' "$1" > "$H/.local/bin/time-budget"
  chmod 755 "$H/.local/bin/time-budget"
}
budget 0
# Each run of the hook has a folder of its own for what its stubs write, since they outlive it.
new_run() { RUN="$(mktemp -d "$T/run.XXXXXX")"; export RUN; }
# fire <payload> [VAR=value...]: run the hook as the settings do; OUT, RC and MS
fire() {
  local payload=$1 from; shift
  new_run; rm -rf "${ST:?}/ended"; from=$(now)
  OUT=$(printf '%s' "$payload" | env -u HC_TERMINAL_ID -u CLAUDE_CODE_ENTRYPOINT HOME="$H" "$@" /opt/homebrew/bin/bash "$HOOK" 2>&1); RC=$?
  MS=$(($(now) - from))
}
ran() { for _ in $(seq 100); do [ -s "$RUN/ran" ] && break; sleep 0.1; done; cat "$RUN/ran" 2>/dev/null; }
checked() { for _ in $(seq 100); do [ -s "$RUN/checked" ] && break; sleep 0.1; done; cat "$RUN/checked" 2>/dev/null; }
# log_is <want>: wait until the log's line count and last line are that, and its side file is gone
log_now() { printf '%s|%s|%s' "$(wc -l < "$ST/close.log" | tr -d ' ')" "$(tail -1 "$ST/close.log")" "$(find "$ST" -name 'close.log.*')"; }
log_is() { for _ in $(seq 100); do [ "$(log_now)" = "$1" ] && break; sleep 0.1; done; log_now; }
recorded() { cat "$ST"/ended/* 2>/dev/null; }
shape() { recorded | grep -cE "^$1 [0-9]{10}\.[0-9]{6}$"; }
SID=11111111-2222-3333-4444-555555555555
PAYLOAD="{\"session_id\":\"$SID\",\"cwd\":\"/x\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"prompt_input_exit\"}"

echo "A. it returns at once, and the pass finishes after it"
stub 2; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "silent, exit 0" "$RC|$OUT" "0|"
if [ "$MS" -lt 1000 ]; then _pass "under a second with a pass that takes two"; else _fail "under a second with a pass that takes two" "$MS ms"; fi
is "the pass has not finished yet" "$([ -e "$RUN/ran" ] && echo finished)" ""
is "the pass then ran, from /" "$(ran)" "close in /"
is "its output is in the log" "$(log_is "1|the pass spoke|")" "1|the pass spoke|"
new_run; printf '%s' "$PAYLOAD" > "$T/payload"
env -u CLAUDE_CODE_ENTRYPOINT HOME="$H" /usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV' /opt/homebrew/bin/bash "$HOOK" < "$T/payload" & group=$!
wait $group; kill -HUP -- "-$group"
is "the pass outlives the hangup of a closed terminal" "$(ran)" "close in /"

echo "B. it records the ended session"
stub 0; fire "$PAYLOAD" HC_TERMINAL_ID=t1; ran >/dev/null
is "the terminal of the app and the time" "$(shape "$(hostname -s)/t1")" 1
fire "$PAYLOAD" HC_TERMINAL_ID=t1 LC_ALL=nl_BE.UTF-8; ran >/dev/null
is "the same in a locale that writes a decimal comma" "$(shape "$(hostname -s)/t1")" 1
fire "$PAYLOAD"; ran >/dev/null
is "the session id outside the app" "$(shape "$SID")" 1
mkdir "$T/queue"; HOME="$H" QUEUE_DIR="$T/queue" "$QM" close 2>/dev/null
is "queue-merge close reads that file, and forgets it when no note waits for it" "$?|$(recorded)" "0|"

fire "$PAYLOAD" HC_TERMINAL_ID=t1 CLAUDE_CODE_ENTRYPOINT=cli; ran >/dev/null
is "an interactive session is recorded" "$(shape "$(hostname -s)/t1")" 1
fire "$PAYLOAD" HC_TERMINAL_ID=t1 CLAUDE_CODE_ENTRYPOINT=sdk-cli; sleep 0.5
is "a headless session started from that terminal is not its end: nothing recorded, no pass, no check" "$RC|$(recorded)|$(cat "$RUN/ran" "$RUN/checked" 2>/dev/null)" "0||"

echo "C. whatever it is given, it is silent and the pass starts"
for bad in 'not json' '' '{}' '{"session_id":"a b"}' '{"session_id":"a\nb/../c d"}'; do
  fire "$bad"
  is "payload '$bad': silent, no session recorded, the pass ran" "$RC|$OUT|$(recorded)|$(ran)" "0|||close in /"
done
fire "$PAYLOAD" HC_TERMINAL_ID='t1; id'
is "a terminal id with other characters is not recorded" "$RC|$OUT|$(recorded)|$(ran)" "0|||close in /"
checked >/dev/null; rm -f "$H/.local/bin/queue-merge"; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "no queue-merge: silent, exit 0" "$RC|$OUT" "0|"
checked >/dev/null  # the last line this writes to the log is there

echo "D. the log keeps its last 500 lines"
stub 0; mkdir -p "$ST"; seq 600 > "$ST/close.log"; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "600 lines and one pass leave 500, the newest last, and no file beside it" "$(log_is "500|the pass spoke|")" "500|the pass spoke|"

seq 600 > "$ST/close.log"; rm -f "$T/held"
/usr/bin/python3 -I -c 'import fcntl, sys, time
held = open(sys.argv[1], "a"); fcntl.flock(held, fcntl.LOCK_EX); open(sys.argv[2], "w").close(); time.sleep(60)' "$ST/lock" "$T/held" & HOLDER=$!
for _ in $(seq 100); do [ -f "$T/held" ] && break; sleep 0.1; done
fire "$PAYLOAD" HC_TERMINAL_ID=t1; ran >/dev/null; sleep 0.5; echo "the other pass spoke" >> "$ST/close.log"
is "while another pass runs, its log is not cut" "$(log_now)" "602|the other pass spoke|"
kill $HOLDER; wait $HOLDER 2>/dev/null
is "it is cut once that pass is over" "$(log_is "500|the other pass spoke|")" "500|the other pass spoke|"

echo "E. the time limits are checked after the pass"
stub 1; budget 2; fire "$PAYLOAD" HC_TERMINAL_ID=t1
if [ "$MS" -lt 1000 ]; then _pass "under a second with a check that takes two"; else _fail "under a second with a check that takes two" "$MS ms"; fi
is "it runs as weekly, from /, once the pass has ended" "$(checked)" "weekly in / after: close in /"
printf '#!/bin/sh\nexit 3\n' > "$H/.local/bin/queue-merge"; budget 0; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "it runs when the pass fails" "$(checked)" "weekly in / after: "
stub 0; rm -f "$H/.local/bin/time-budget"; fire "$PAYLOAD" HC_TERMINAL_ID=t1
is "no time-budget: silent, exit 0, and the pass ran" "$RC|$OUT|$(ran)" "0||close in /"

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
