#!/usr/bin/env bash
# Tests for dot_claude/hooks/executable_mandate-stop-guard.sh, the Stop and PreToolUse
# (AskUserQuestion) hook that holds a line with an active mandate to its run (spec
# 2026-12-01-autonomous-runs-design, "The stop-guard"; plan increment 2, Task 2).
#
# Pins what the hook promises: it blocks or denies only the session the marker holds, only
# while background work and wake-ups are both empty, passes on everything it cannot judge, and
# never writes. Row B17 runs the real mandate command, so the marker is the one it writes.
#
#   ./tests/mandate-stop-guard.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$SRC/dot_claude/hooks/executable_mandate-stop-guard.sh"
MANDATE="$SRC/dot_local/bin/executable_mandate"
[ -f "$HOOK" ] || { echo "missing script under test: $HOOK" >&2; exit 2; }
HOOK_BASH=/opt/homebrew/bin/bash
[ -x "$HOOK_BASH" ] || { echo "no $HOOK_BASH" >&2; exit 2; }
[ -f "$MANDATE" ] || { echo "missing script under test: $MANDATE" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "missing jq" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }

die() { echo "mandate-stop-guard.test.sh: $1" >&2; exit 2; }
need_dir() { { [ -n "${1:-}" ] && [ -d "$1" ]; } || die "$2: empty or missing directory"; }
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/mandateguard.XXXXXX") || die "mktemp -d failed"
need_dir "$ROOT" "scratch root"
trap 'rm -rf "$ROOT"' EXIT

FIRE_ENV=()
OUT=""; ERR=""; RC=0
# fire <input>: the hook's stdout, stderr and status in OUT, ERR and RC. The suite runs inside
# Claude sessions that export both variables, so they are unset first, and PINNED_PATH too, so
# the script's own pin applies as in production; FIRE_ENV holds a row's own assignments, applied
# after the defaults.
fire() {
  printf '%s' "$1" | env -u CLAUDE_PROJECT_DIR -u CLAUDE_CODE_SESSION_ID -u PINNED_PATH \
    ${FIRE_ENV[@]+"${FIRE_ENV[@]}"} "$HOOK_BASH" "$HOOK" >"$ROOT/out" 2>"$ROOT/err"
  RC=$?
  OUT=$(cat "$ROOT/out"); ERR=$(cat "$ROOT/err")
  FIRE_ENV=()
}

# fire_file <file>: the same, with the hook's input read from the file byte for byte.
fire_file() {
  env -u CLAUDE_PROJECT_DIR -u CLAUDE_CODE_SESSION_ID -u PINNED_PATH \
    ${FIRE_ENV[@]+"${FIRE_ENV[@]}"} "$HOOK_BASH" "$HOOK" <"$1" >"$ROOT/out" 2>"$ROOT/err"
  RC=$?
  OUT=$(cat "$ROOT/out"); ERR=$(cat "$ROOT/err")
  FIRE_ENV=()
}

# stop|ask <cwd> [jq filter]: the two hook inputs, session s-line unless the filter changes it.
stop() {
  jq -cn --arg cwd "$1" '{hook_event_name:"Stop",session_id:"s-line",cwd:$cwd,
    transcript_path:"/nonexistent/t.jsonl",stop_hook_active:false,background_tasks:[],session_crons:[]}' \
    | jq -c "${2:-.}"
}
ask() {
  jq -cn --arg cwd "$1" '{hook_event_name:"PreToolUse",session_id:"s-line",cwd:$cwd,
    transcript_path:"/nonexistent/t.jsonl",tool_name:"AskUserQuestion",tool_input:{questions:[]}}' \
    | jq -c "${2:-.}"
}

# mkco <name>: a scratch checkout, echoed. put_marker <dir> <spec> <session>: an active marker.
mkco() { [ -n "${1:-}" ] || die "mkco: empty name"; mkdir -p "$ROOT/$1/.git" "$ROOT/$1/.superpowers" && printf '%s' "$ROOT/$1"; }
put_marker() {
  jq -n --arg spec "$2" --arg sid "$3" '{version:1,state:"active",spec:$spec,commit:"c0ffee",
    started:"2026-12-01T09:00:00Z",session_id:$sid}' > "$1/.superpowers/mandate.json"
}
put_ended() {
  jq -n --arg kind "$2" --arg detail "$3" '{version:1,state:"ended",spec:"docs/s.md",commit:"c0ffee",
    started:"2026-12-01T09:00:00Z",session_id:"s-line",ended:"2026-12-01T10:00:00Z",
    outcome:{kind:$kind,detail:$detail}}' > "$1/.superpowers/mandate.json"
}

R_for() {
  printf 'A mandate is active (`%s`). Do not end the turn on a question or a stop. Decide for the goal and record it under "Decisions made without you"; park a stop in the queue and go on. Waiting: start the background timer or poll first. The run is over: `mandate end pr <url> | no-pr <reason> | blocked <reason> | paused`.' "$1"
}
passes() {
  if [ -z "$OUT" ] && [ "$RC" = 0 ]; then _pass "$1"; else _fail "$1" "rc=$RC out=$OUT"; fi
}
blocked() { # <label> <spec>
  local got
  got=$(printf '%s' "$OUT" | jq -es 'if length == 1 and (.[0] | keys) == ["decision", "reason"] and .[0].decision == "block" then .[0].reason else "NOT A BLOCK" end' 2>&1 | jq -r . 2>/dev/null)
  if [ "$RC" = 0 ] && [ "$got" = "$(R_for "$2")" ]; then _pass "$1"; else _fail "$1" "rc=$RC out=$OUT"; fi
}
denied() { # <label> <spec>
  local got
  got=$(printf '%s' "$OUT" | jq -es 'if length == 1 and (.[0] | keys) == ["hookSpecificOutput"]
      and (.[0].hookSpecificOutput | keys) == ["hookEventName", "permissionDecision", "permissionDecisionReason"]
      and .[0].hookSpecificOutput.hookEventName == "PreToolUse"
      and .[0].hookSpecificOutput.permissionDecision == "deny"
    then .[0].hookSpecificOutput.permissionDecisionReason else "NOT A DENY" end' 2>/dev/null | jq -r . 2>/dev/null)
  if [ "$RC" = 0 ] && [ "$got" = "$(R_for "$2")" ]; then _pass "$1"; else _fail "$1" "rc=$RC out=$OUT"; fi
}

SPEC=docs/superpowers/specs/2026-12-01-x-design.md

C=$(mkco b1); fire "$(stop "$C")"; passes "B1  Stop with no marker passes"

C=$(mkco b2); put_marker "$C" "$SPEC" s-line
fire "$(stop "$C")"; blocked "B2  Stop on an active marker, the marker's session: blocked with the reason" "$SPEC"

fire "$(stop "$C" '.stop_hook_active = true')"; blocked "B2  stop_hook_active true: still blocked, the guard keeps no counter" "$SPEC"

QSPEC='docs/a "q" \ it'"'"'s.md'
C=$(mkco b3); put_marker "$C" "$QSPEC" s-line
fire "$(stop "$C")"; blocked "B3  a spec with quotes, a backslash and an apostrophe reaches the reason byte for byte" "$QSPEC"

C=$(mkco b4); put_marker "$C" "$SPEC" s-line
fire "$(stop "$C" '.background_tasks = [{"id":"b1","type":"shell","status":"running","command":"sleep 100"}]')"
passes "B4  a running background command lets the turn end"

fire "$(stop "$C" '.background_tasks = [{"id":"a1","type":"subagent","status":"running","description":"d","agent_type":"general-purpose"}]')"
passes "B5  a running subagent lets the turn end"
fire "$(stop "$C" '.background_tasks = [{"type":"something-new"}]')"
passes "B5  an unknown background entry lets the turn end"

fire "$(stop "$C" '.session_crons = [{"id":"c1","schedule":"9 9 1 12 *","recurring":false,"prompt":"p"}]')"
passes "B6  a scheduled wake-up lets the turn end"

for f in background_tasks session_crons; do
  for v in '{"a":1}' '"x"' null; do
    fire "$(stop "$C" ".$f = $v")"; passes "B6a $f = $v passes"
  done
  fire "$(stop "$C" "del(.$f)")"; passes "B6a $f absent passes"
done

for ev in stop ask; do
  for filt in '.session_id = "s-other"' 'del(.session_id)' '.session_id = 7'; do
    fire "$($ev "$C" "$filt")"; passes "B7  $ev with $filt passes"
  done
done

C=$(mkco b8); put_marker "$C" "$SPEC" s-line
fire "$(stop "$C" '.session_id = "s-other"')"; passes "B8  s-other first: passes"
fire "$(stop "$C")"; blocked "B8  then s-line: blocked" "$SPEC"
fire "$(stop "$C" '.session_id = "s-other"')"; passes "B8  then s-other again: passes"

C=$(mkco b8a); put_marker "$C" "$SPEC" ""
fire "$(stop "$C" '.session_id = ""')"; passes "B8a a marker without an id and an empty input id: passes"
fire "$(stop "$C")"; passes "B8a a marker without an id and s-line: passes"
fire "$(ask "$C" '.session_id = ""')"; passes "B8a the same for AskUserQuestion, empty input id"

C=$(mkco b9)
for kind in pr no-pr blocked paused; do
  put_ended "$C" "$kind" "x"
  fire "$(stop "$C")"; passes "B9  an ended marker ($kind) passes on Stop"
  is "B9  and says nothing on stderr ($kind, Stop)" "$ERR" ""
  fire "$(ask "$C")"; passes "B9  an ended marker ($kind) passes on AskUserQuestion"
  is "B9  and says nothing on stderr ($kind, ask)" "$ERR" ""
done

C=$(mkco b10); put_marker "$C" "$SPEC" s-line
fire "$(ask "$C")"; denied "B10 AskUserQuestion on an active marker: denied with the reason" "$SPEC"
fire "$(ask "$C" '.background_tasks = [{"type":"shell"}]')"
denied "B10 a non-empty background_tasks plays no part" "$SPEC"

fire "$(ask "$C" '.tool_name = "Bash"')"; passes "B11 PreToolUse of Bash passes"
fire "$(ask "$C" '.tool_name = "Read"')"; passes "B11 PreToolUse of Read passes"
fire "$(stop "$C" '.hook_event_name = "SessionStart"')"; passes "B11 SessionStart passes"
fire "$(stop "$C" 'del(.hook_event_name)')"; passes "B11 no event name passes"

C=$(mkco b12); M="$C/.superpowers/mandate.json"
BASE='{"version":1,"state":"active","spec":"s","commit":"c","started":"t","session_id":"s-line"}'
corrupt_row() { # <label> <marker content>
  printf '%s' "$2" > "$M"
  fire "$(stop "$C")"
  if [ -z "$OUT" ] && [ "$RC" = 0 ] && [[ $ERR == *"corrupt marker"* ]] && [[ $ERR == *"$M"* ]]
  then _pass "B12 $1: passes, stderr names the marker"; else _fail "B12 $1" "rc=$RC out=$OUT err=$ERR"; fi
}
corrupt_row "not json" "not json"
corrupt_row "an array" "[]"
corrupt_row "empty file" ""
corrupt_row "two documents" "$BASE $BASE"
for filt in '.state = "running"' '.session_id = 7' 'del(.session_id)' '.spec = 7' '.version = 2' 'del(.version)' 'del(.commit)' 'del(.started)' \
            '.state = "ended"' '.state = "ended" | .ended = "t"' \
            '.state = "ended" | .ended = "t" | .outcome = {kind:"bogus",detail:""}' \
            '.state = "ended" | .ended = "t" | .outcome = {kind:"pr"}'; do
  corrupt_row "$filt" "$(printf '%s' "$BASE" | jq -c "$filt")"
done
printf '%s' 'not json' > "$M"
fire "$(ask "$C")"
if [ -z "$OUT" ] && [ "$RC" = 0 ] && [[ $ERR == *"corrupt marker"* ]]; then _pass "B12 a corrupt marker passes AskUserQuestion too"
else _fail "B12 a corrupt marker passes AskUserQuestion too" "rc=$RC out=$OUT err=$ERR"; fi

C=$(mkco b13); put_marker "$C" "$SPEC" s-line
for inp in 'not json' '' '[]' '"x"' '{}'; do
  fire "$inp"
  if [ -z "$OUT" ] && [ -z "$ERR" ] && [ "$RC" = 0 ]; then _pass "B13 input '$inp' passes, silent"
  else _fail "B13 input '$inp' passes, silent" "rc=$RC out=$OUT err=$ERR"; fi
done

for ev in stop ask; do
  two="$($ev "$C")$($ev "$C")"
  fire "$two"; passes "B13 two concatenated blocking $ev inputs pass"
  FIRE_ENV=(CLAUDE_PROJECT_DIR="$C"); fire "$two"; passes "B13 the same through CLAUDE_PROJECT_DIR ($ev)"
done

NOJQ="$ROOT/nojq"; mkdir -p "$NOJQ"
for t in cat dirname basename sed tr head grep awk; do
  p=$(command -v "$t") && ln -s "$p" "$NOJQ/$t"
done
C=$(mkco b14); put_marker "$C" "$SPEC" s-line
FIRE_ENV=(PINNED_PATH="$NOJQ"); fire "$(stop "$C")"; passes "B14 no jq on the pinned PATH passes"

C=$(mkco b15); put_marker "$C" "$SPEC" s-line
fire "$(stop "$C" 'del(.transcript_path)')"; blocked "B15 no transcript_path: blocked" "$SPEC"
fire "$(stop "$C" '.transcript_path = "/nonexistent/none.jsonl"')"; blocked "B15 a transcript_path naming no file: blocked" "$SPEC"

fire "$(stop "$C" '.cwd = "rel/dir"')"; passes "B16 a relative cwd passes"
fire "$(stop "$C" 'del(.cwd)')"; passes "B16 no cwd passes"
mkdir -p "$ROOT/plain/sub"
fire "$(stop "$ROOT/plain/sub")"; passes "B16 a cwd with no .git above it passes"
fire "$(stop /nonexistent-mandate-guard/x/y)"; passes "B16 a cwd that does not exist passes"

pad() { printf '%*s' "$1" '' | tr ' ' x; }
REPO="$ROOT/real"; mkdir -p "$REPO"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
G() { need_dir "$REPO" "G"; git -C "$REPO" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com "$@"; }
G init -q
LSPEC="d \"q\" $(pad 105)/$(pad 105)/$(pad 105).md"
mkdir -p "$REPO/$(dirname "$LSPEC")"
printf '# x\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n' > "$REPO/$LSPEC"
G add -A && G commit -qm spec
A=11111111-1111-4111-8111-111111111111; B=22222222-2222-4222-8222-222222222222
[ "${#LSPEC}" -ge 320 ] && _pass "B17 the spec path is ${#LSPEC} characters" || _fail "B17 the spec path is long" "${#LSPEC}"
mandate() { need_dir "$REPO" "mandate"; ( cd "$REPO" && "$BASH" "$MANDATE" "$@" >/dev/null 2>&1 ); }
sid_in() { stop "$REPO" ".session_id = \"$1\""; }
CLAUDE_CODE_SESSION_ID=$A mandate start "$LSPEC"
fire "$(sid_in $A)"; blocked "B17 session A, started by the real command: blocked" "$LSPEC"
mandate end paused
fire "$(sid_in $A)"; passes "B17 after mandate end paused: passes"
CLAUDE_CODE_SESSION_ID=$B mandate start "$LSPEC"
fire "$(sid_in $A)"; passes "B17 restarted as B: A passes"
fire "$(sid_in $B)"; blocked "B17 restarted as B: B blocked" "$LSPEC"
( cd "$REPO" && env -u CLAUDE_CODE_SESSION_ID "$BASH" "$MANDATE" start "$LSPEC" >/dev/null 2>&1 )
fire "$(sid_in $A)"; passes "B17 started with no session id: A passes"
fire "$(sid_in $B)"; passes "B17 started with no session id: B passes"
unset GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM

C=$(mkco b18); put_marker "$C" "$SPEC" s-line; mkdir -p "$C/app/lib"
fire "$(stop "$C/app/lib")"; blocked "B18 a cwd below the checkout: blocked" "$SPEC"

W="$C/.claude/worktrees/x"; mkdir -p "$W"; printf 'gitdir: /nonexistent/wt\n' > "$W/.git"
fire "$(stop "$W")"; passes "B19 a cwd in a nested worktree with its own .git and no marker passes"

FIRE_ENV=(CLAUDE_PROJECT_DIR="$C"); fire "$(stop /elsewhere)"
blocked "B20 CLAUDE_PROJECT_DIR the checkout, cwd elsewhere: blocked" "$SPEC"
OTHER=$(mkco b20other)
FIRE_ENV=(CLAUDE_PROJECT_DIR="$OTHER"); fire "$(stop "$C")"
passes "B20 CLAUDE_PROJECT_DIR wins over cwd"

snapshot() { find "$1" | LC_ALL=C sort; cat "$1/.superpowers/mandate.json" 2>/dev/null; }
C=$(mkco b21); put_marker "$C" "$SPEC" s-line
before=$(snapshot "$C"); fire "$(stop "$C")"; fire "$(ask "$C")"; after=$(snapshot "$C")
is "B21 Stop and AskUserQuestion on an active marker write nothing" "$after" "$before"
printf 'not json' > "$C/.superpowers/mandate.json"
before=$(snapshot "$C"); fire "$(stop "$C")"; after=$(snapshot "$C")
is "B21 a corrupt marker is left as it is" "$after" "$before"
C2="$ROOT/b21link"; mkdir -p "$C2/.git" "$ROOT/b21other"
ln -s "$ROOT/b21other" "$C2/.superpowers"; put_marker "$C2" "$SPEC" s-line
before=$(snapshot "$C2"; snapshot "$ROOT/b21other")
fire "$(stop "$C2")"; blocked "B21 with .superpowers a symbolic link the marker is read through it" "$SPEC"
fire "$(ask "$C2")"
after=$(snapshot "$C2"; snapshot "$ROOT/b21other")
is "B21 and neither directory changes" "$after" "$before"

code=$(grep -v '^[[:space:]]*#' "$HOOK")
if printf '%s\n' "$code" | grep -Eq '(^|[;&|(`[:space:]])git[[:space:]]'; then _fail "B22 the hook runs no git command" "$(printf '%s\n' "$code" | grep -En '(^|[;&|(`[:space:]])git[[:space:]]')"
else _pass "B22 the hook runs no git command"; fi
redir=$(printf '%s\n' "$code" | sed -E 's#[0-9]*>&[0-9]##g; s#[0-9]*>[[:space:]]*/dev/null##g' | grep -E '>>?[[:space:]]*[^[:space:]&|>]')
is "B22 and writes to no file (only >&2 and /dev/null)" "$redir" ""

valid_of() { awk '/^VALID=/ { p = 1 } p { print } p && /^[[:space:]]*else true end\)'"'"'$/ { exit }' "$1"; }
v_hook=$(valid_of "$HOOK"); v_mandate=$(valid_of "$MANDATE")
if [ -n "$v_hook" ] && [ "$v_hook" = "$v_mandate" ]; then _pass "B23 the valid-marker predicate is the mandate command's, text for text"
else _fail "B23 the valid-marker predicate is the mandate command's, text for text" "hook: $v_hook"; fi

C=$(mkco b24)
printf '{"version":1,"state":"act\000ive","spec":"s","commit":"c","started":"t","session_id":"s-line"}\n' >"$C/.superpowers/mandate.json"
for ev in stop ask; do
  fire "$($ev "$C")"
  if [ -z "$OUT" ] && [ "$RC" = 0 ] && [ "$ERR" = "mandate-stop-guard: corrupt marker $C/.superpowers/mandate.json; not holding" ]; then
    _pass "B24 a NUL byte inside the marker's state passes with the corrupt line ($ev)"
  else _fail "B24 a NUL byte inside the marker's state passes with the corrupt line ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
done
C=$(mkco b25); put_marker "$C" "$SPEC" s-line
printf '{"hook_event_name":"Stop","session_id":"s-li\000ne","cwd":"%s","stop_hook_active":false,"background_tasks":[],"session_crons":[]}' "$C" >"$ROOT/nul-stop.json"
fire_file "$ROOT/nul-stop.json"; passes "B25 a NUL byte inside the hook input's session_id passes (Stop)"
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","session_id":"s-li\000ne","cwd":"%s"}' "$C" >"$ROOT/nul-ask.json"
fire_file "$ROOT/nul-ask.json"; passes "B25 a NUL byte inside the hook input's session_id passes (AskUserQuestion)"
fire "$(stop "$C")"; blocked "B25 control: the same input without the NUL byte is blocked" "$SPEC"

echo
echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
