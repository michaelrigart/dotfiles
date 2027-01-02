#!/usr/bin/env bash
# test-slow  # 18 s on 2027-01-02
# Tests for dot_claude/hooks/executable_mandate-stop-guard.sh, the Stop and PreToolUse
# (AskUserQuestion) hook that holds a line with an active mandate to its run (spec
# 2026-12-01-autonomous-runs-design, "The stop-guard"; plan increment 2, Task 2).
#
# Pins what the hook promises: it blocks or denies only the session the marker holds, only
# while background work and wake-ups are both empty, passes on everything it cannot judge, and
# never writes. The marker lies in the checkout's git directory, which the hook finds by reading
# the checkout's .git entry (a directory, or a file with a gitdir: line); the G rows pin that
# rule, B26 pins that it is the mandate command's text for text, and row B17 runs the real
# mandate command, in a real repository and a real linked worktree, so the marker is the one it
# writes.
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
command -v git >/dev/null 2>&1 || { echo "missing git" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }

die() { echo "mandate-stop-guard.test.sh: $1" >&2; exit 2; }
need_dir() { { [ -n "${1:-}" ] && [ -d "$1" ]; } || die "$2: empty or missing directory"; }
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/mandateguard.XXXXXX") || die "mktemp -d failed"
need_dir "$ROOT" "scratch root"
ROOT=$(cd -P "$ROOT" && pwd -P) || die "cannot resolve the scratch root"
need_dir "$ROOT" "scratch root"
trap 'chmod -R u+w "$ROOT" 2>/dev/null; rm -rf "$ROOT"' EXIT
unset $(git rev-parse --local-env-vars) GIT_CEILING_DIRECTORIES GIT_DEFAULT_HASH
d=$ROOT
while [ "$d" != / ]; do
  [ ! -e "$d/.git" ] || die "the scratch root lies inside a checkout: $d"
  d=$(dirname "$d")
done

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

# fire_bounded <input>: fire, killed after 5 s (RC 124).
fire_bounded() {
  local pid i=0
  printf '%s' "$1" >"$ROOT/in-bounded"
  env -u CLAUDE_PROJECT_DIR -u CLAUDE_CODE_SESSION_ID -u PINNED_PATH \
    ${FIRE_ENV[@]+"${FIRE_ENV[@]}"} "$HOOK_BASH" "$HOOK" <"$ROOT/in-bounded" >"$ROOT/out" 2>"$ROOT/err" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  if kill -0 "$pid" 2>/dev/null; then kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; RC=124
  else wait "$pid"; RC=$?; fi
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

# mkco <name>: a scratch checkout whose .git is a directory, echoed. mkco_file <name> <content>: one
# whose .git is a file holding the content. put_marker <checkout> <spec> <session>: an active
# marker in the checkout's .git directory; put_marker_in <git directory> ... the same anywhere. A git
# directory made by hand holds a HEAD file, as the hook's rule requires of one.
mkco() { [ -n "${1:-}" ] || die "mkco: empty name"; mkdir -p "$ROOT/$1/.git" && printf 'ref: refs/heads/main\n' >"$ROOT/$1/.git/HEAD" && printf '%s' "$ROOT/$1"; }
mkco_file() { [ -n "${1:-}" ] || die "mkco_file: empty name"; mkdir -p "$ROOT/$1" && printf '%s' "$2" >"$ROOT/$1/.git" && printf '%s' "$ROOT/$1"; }
put_marker_in() {
  need_dir "$1" "put_marker_in"
  [ -e "$1/HEAD" ] || printf 'ref: refs/heads/main\n' >"$1/HEAD"
  jq -n --arg spec "$2" --arg sid "$3" '{version:1,state:"active",spec:$spec,commit:"c0ffee",
    started:"2026-12-01T09:00:00Z",session_id:$sid}' > "$1/mandate.json"
}
put_marker() { put_marker_in "$1/.git" "$2" "$3"; }
put_ended() {
  jq -n --arg kind "$2" --arg detail "$3" '{version:1,state:"ended",spec:"docs/s.md",commit:"c0ffee",
    started:"2026-12-01T09:00:00Z",session_id:"s-line",ended:"2026-12-01T10:00:00Z",
    outcome:{kind:$kind,detail:$detail}}' > "$1/.git/mandate.json"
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
is "B1  and is silent on stderr" "$ERR" ""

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

C=$(mkco b12); M="$C/.git/mandate.json"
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
G init -q || die "git init failed in $REPO"
LSPEC="d \"q\" $(pad 105)/$(pad 105)/$(pad 105).md"
mkdir -p "$REPO/$(dirname "$LSPEC")"
printf '# x\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n' > "$REPO/$LSPEC"
G add -A && G commit -qm spec || die "the fixture commit failed in $REPO"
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

REPO2="$ROOT/real2"; WT2="$ROOT/real2-wt"; mkdir -p "$REPO2"
G2() { git -C "$REPO2" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com "$@"; }
G2 init -q || die "git init failed in $REPO2"
mkdir -p "$REPO2/docs"; printf '# x\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n' > "$REPO2/docs/s.md"
G2 add -A && G2 commit -qm spec || die "the fixture commit failed in $REPO2"
if G2 worktree add -q "$WT2" -b wt1 >/dev/null 2>&1; then
  mandate_in() { local d=$1; shift; need_dir "$d" "mandate_in"; ( cd "$d" && "$BASH" "$MANDATE" "$@" >/dev/null 2>&1 ); }
  sid_at() { stop "$1" ".session_id = \"$2\""; }
  CLAUDE_CODE_SESSION_ID=$A mandate_in "$WT2" start docs/s.md
  fire "$(sid_at "$WT2" $A)"; blocked "B17 a real linked worktree, started there: the session in the worktree is blocked" docs/s.md
  mkdir -p "$WT2/docs/sub"
  fire "$(sid_at "$WT2/docs/sub" $A)"; blocked "B17 the same from a subdirectory of the worktree" docs/s.md
  fire "$(sid_at "$REPO2" $A)"; passes "B17 the same session with cwd in the main checkout passes"
  fire "$(sid_at "$WT2" $B)"; passes "B17 another session in the worktree passes"
  CLAUDE_CODE_SESSION_ID=$B mandate_in "$REPO2" start docs/s.md
  fire "$(sid_at "$REPO2" $B)"; blocked "B17 a start in the main checkout holds its own session" docs/s.md
  fire "$(sid_at "$WT2" $A)"; blocked "B17 and the worktree's marker is still its own" docs/s.md
else
  _fail "B17 a real linked worktree" "git worktree add failed"
fi

REPO3="$ROOT/real3"; mkdir -p "$REPO3/docs/sub"
G3() { git -C "$REPO3" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com "$@"; }
G3 init -q || die "git init failed in $REPO3"
printf '# x\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n' > "$REPO3/docs/sub/s.md"
G3 add -A && G3 commit -qm spec || die "the fixture commit failed in $REPO3"
LINK="$ROOT/link-into-real3"; ln -s "$REPO3/docs/sub" "$LINK"
( cd "$LINK" && CLAUDE_CODE_SESSION_ID=$A "$BASH" "$MANDATE" start s.md >/dev/null 2>&1 )
fire "$(stop "$LINK" ".session_id = \"$A\"")"
blocked "B17 a symbolic link outside the checkout to a subdirectory of it, as cwd: blocked" docs/sub/s.md
FIRE_ENV=(CLAUDE_PROJECT_DIR="$LINK"); fire "$(stop /elsewhere ".session_id = \"$A\"")"
blocked "B17 the same through CLAUDE_PROJECT_DIR" docs/sub/s.md
fire "$(ask "$LINK" ".session_id = \"$A\"")"; denied "B17 AskUserQuestion through the link too" docs/sub/s.md
unset GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM

C=$(mkco b18); put_marker "$C" "$SPEC" s-line; mkdir -p "$C/app/lib"
fire "$(stop "$C/app/lib")"; blocked "B18 a cwd below the checkout: blocked" "$SPEC"

W="$C/.claude/worktrees/x"; mkdir -p "$W" "$ROOT/b19-wtgit"; printf 'gitdir: %s\n' "$ROOT/b19-wtgit" > "$W/.git"
printf 'ref: refs/heads/main\n' >"$ROOT/b19-wtgit/HEAD"
fire "$(stop "$W")"; passes "B19 a cwd in a nested checkout with its own .git file and no marker passes"
is "B19 and is silent on stderr" "$ERR" ""
mkdir -p "$W/app"; fire "$(stop "$W/app")"; passes "B19 and from a subdirectory of the nested checkout"
is "B19 and is silent on stderr (subdirectory)" "$ERR" ""
printf 'gitdir: /nonexistent/wt\n' > "$W/.git"
fire "$(stop "$W")"; passes "B19 a nested .git file naming no directory passes, and does not fall through to the outer marker"
is "B19 and is silent on stderr (no directory)" "$ERR" ""

FIRE_ENV=(CLAUDE_PROJECT_DIR="$C"); fire "$(stop /elsewhere)"
blocked "B20 CLAUDE_PROJECT_DIR the checkout, cwd elsewhere: blocked" "$SPEC"
OTHER=$(mkco b20other)
FIRE_ENV=(CLAUDE_PROJECT_DIR="$OTHER"); fire "$(stop "$C")"
passes "B20 CLAUDE_PROJECT_DIR wins over cwd"

snapshot() { # <checkout> [git directory]: the file lists of both and the marker's bytes
  local gd=${2:-$1/.git}
  find "$1" | LC_ALL=C sort; find "$gd" | LC_ALL=C sort; cat "$gd/mandate.json" 2>/dev/null
}
C=$(mkco b21); put_marker "$C" "$SPEC" s-line
before=$(snapshot "$C"); fire "$(stop "$C")"; fire "$(ask "$C")"; after=$(snapshot "$C")
is "B21 Stop and AskUserQuestion on an active marker write nothing" "$after" "$before"
printf 'not json' > "$C/.git/mandate.json"
before=$(snapshot "$C"); fire "$(stop "$C")"; after=$(snapshot "$C")
is "B21 a corrupt marker is left as it is" "$after" "$before"
mkdir -p "$ROOT/b21other"; put_marker_in "$ROOT/b21other" "$SPEC" s-line
C2=$(mkco_file b21link "gitdir: $ROOT/b21other")
before=$(snapshot "$C2" "$ROOT/b21other")
fire "$(stop "$C2")"; blocked "B21 with .git a file naming another directory the marker is read there" "$SPEC"
fire "$(ask "$C2")"; denied "B21 and AskUserQuestion is denied there" "$SPEC"
after=$(snapshot "$C2" "$ROOT/b21other")
is "B21 and neither directory's files nor the marker's bytes change" "$after" "$before"

code=$(grep -v '^[[:space:]]*#' "$HOOK")
if grep -Eq '(^|[;&|(`[:space:]])git[[:space:]]' <<<"$code"; then _fail "B22 the hook runs no git command" "$(printf '%s\n' "$code" | grep -En '(^|[;&|(`[:space:]])git[[:space:]]')"
else _pass "B22 the hook runs no git command"; fi
redir=$(printf '%s\n' "$code" | sed -E 's#[0-9]*>&[0-9]##g; s#[0-9]*>[[:space:]]*/dev/null##g' | grep -E '>>?[[:space:]]*[^[:space:]&|>]')
is "B22 and writes to no file (only >&2 and /dev/null)" "$redir" ""

valid_of() { awk '/^VALID=/ { p = 1 } p { print } p && /^[[:space:]]*else true end\)'"'"'$/ { exit }' "$1"; }
v_hook=$(valid_of "$HOOK"); v_mandate=$(valid_of "$MANDATE")
if [ -n "$v_hook" ] && [ "$v_hook" = "$v_mandate" ]; then _pass "B23 the valid-marker predicate is the mandate command's, text for text"
else _fail "B23 the valid-marker predicate is the mandate command's, text for text" "hook: $v_hook"; fi

C=$(mkco b24)
printf '{"version":1,"state":"act\000ive","spec":"s","commit":"c","started":"t","session_id":"s-line"}\n' >"$C/.git/mandate.json"
for ev in stop ask; do
  fire "$($ev "$C")"
  if [ -z "$OUT" ] && [ "$RC" = 0 ] && [ "$ERR" = "mandate-stop-guard: corrupt marker $C/.git/mandate.json; not holding" ]; then
    _pass "B24 a NUL byte inside the marker's state passes with the corrupt line ($ev)"
  else _fail "B24 a NUL byte inside the marker's state passes with the corrupt line ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
done
C=$(mkco b25); put_marker "$C" "$SPEC" s-line
printf '{"hook_event_name":"Stop","session_id":"s-li\000ne","cwd":"%s","stop_hook_active":false,"background_tasks":[],"session_crons":[]}' "$C" >"$ROOT/nul-stop.json"
fire_file "$ROOT/nul-stop.json"; passes "B25 a NUL byte inside the hook input's session_id passes (Stop)"
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","session_id":"s-li\000ne","cwd":"%s"}' "$C" >"$ROOT/nul-ask.json"
fire_file "$ROOT/nul-ask.json"; passes "B25 a NUL byte inside the hook input's session_id passes (AskUserQuestion)"
fire "$(stop "$C")"; blocked "B25 control: the same input without the NUL byte is blocked" "$SPEC"

rule_of() { awk '/^# BEGIN checkout rule$/ { p = 1; next } /^# END checkout rule$/ { p = 0 } p { print }' "$1"; }
r_hook=$(rule_of "$HOOK"); r_mandate=$(rule_of "$MANDATE")
if [ -n "$r_hook" ] && [ "$r_hook" = "$r_mandate" ] \
   && [ "$(grep -c '^# BEGIN checkout rule$' "$HOOK")" = 1 ] && [ "$(grep -c '^# END checkout rule$' "$HOOK")" = 1 ] \
   && [ "$(grep -c '^# BEGIN checkout rule$' "$MANDATE")" = 1 ] && [ "$(grep -c '^# END checkout rule$' "$MANDATE")" = 1 ]; then
  _pass "B26 the lines that find the checkout and its git directory are the mandate command's, line for line"
else _fail "B26 the lines that find the checkout and its git directory are the mandate command's, line for line" "hook: $r_hook"; fi

echo "== the .git entry"
GD1="$ROOT/g1-gd"; mkdir -p "$GD1"; put_marker_in "$GD1" "$SPEC" s-line
C=$(mkco_file g1 "gitdir: $GD1")
fire "$(stop "$C")"; blocked "G1  a .git file with an absolute gitdir line: Stop blocked" "$SPEC"
fire "$(ask "$C")"; denied "G1  AskUserQuestion denied" "$SPEC"
mkdir -p "$C/x/y"; fire "$(stop "$C/x/y")"; blocked "G1  from a subdirectory" "$SPEC"

GD2="$ROOT/g2-rel.git"; mkdir -p "$GD2"; put_marker_in "$GD2" "$SPEC" s-line
C=$(mkco_file g2 "gitdir: ../g2-rel.git")
fire "$(stop "$C")"; blocked "G2  a relative gitdir line is taken against the checkout root: Stop blocked" "$SPEC"
fire "$(ask "$C")"; denied "G2  AskUserQuestion denied" "$SPEC"
C=$(mkco_file g2b "gitdir: ."); put_marker_in "$C" "$SPEC" s-line
for ev in stop ask; do
  fire "$($ev "$C")"
  if [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; then _pass "G2  a gitdir line naming the root itself is no checkout, so a marker at the root passes, silent ($ev)"
  else _fail "G2  a gitdir line naming the root itself is no checkout, so a marker at the root passes, silent ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
done

C=$(mkco_file g5 "gitdir: gd"); mkdir -p "$C/gd"; put_marker_in "$C/gd" "$SPEC" s-line
for ev in stop ask; do
  fire "$($ev "$C")"
  if [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; then _pass "G5  a git directory inside its own working tree is no checkout, so a marker there passes, silent ($ev)"
  else _fail "G5  a git directory inside its own working tree is no checkout, so a marker there passes, silent ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
done
C=$(mkco_file g5abs "gitdir: $ROOT/g5abs/gd"); mkdir -p "$C/gd"; put_marker_in "$C/gd" "$SPEC" s-line
fire "$(stop "$C")"; passes "G5  the same with an absolute gitdir line"

silent_both() { # <label> <checkout>: Stop and AskUserQuestion both pass, silent
  local ev
  for ev in stop ask; do
    fire "$($ev "$2")"
    if [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; then _pass "$1 ($ev)"
    else _fail "$1 ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
  done
}
GD6="$ROOT/g6-stale"; mkdir -p "$GD6"; put_marker_in "$GD6" "$SPEC" s-line; rm -f "$GD6/HEAD"
C=$(mkco_file g6 "gitdir: $GD6")
silent_both "G6  a gitdir line naming a directory with no HEAD (a stale link) is no checkout, so its mandate.json passes" "$C"
mkdir "$GD6/HEAD"
silent_both "G6  a HEAD that is a directory is no HEAD" "$C"
rmdir "$GD6/HEAD"; printf 'ref: refs/heads/main\n' >"$GD6/HEAD"
fire "$(stop "$C")"; blocked "G6  control: the same directory with a HEAD file blocks" "$SPEC"
C=$(mkco g6b); put_marker "$C" "$SPEC" s-line; rm -f "$C/.git/HEAD"
silent_both "G6  an ordinary .git directory with no HEAD is no checkout" "$C"

C=$(mkco g7outer); put_marker "$C" "$SPEC" s-line
mkdir -p "$C/nest"; ln -s "$ROOT/g7-nonexistent" "$C/nest/.git"
silent_both "G7  a dangling .git link in a nested directory is the first .git entry, so it ends the walk and passes" "$C/nest"
fire "$(stop "$C")"; blocked "G7  control: the outer checkout itself still blocks" "$SPEC"

GD8="$ROOT/g8-gd"; mkdir -p "$GD8"; put_marker_in "$GD8" "$SPEC" s-line
C=$(mkco_file g8 $'gitdir: '"$GD8"$'\r\n')
fire "$(stop "$C")"; blocked "G8  a gitdir line ending in CR LF: Stop blocked" "$SPEC"
fire "$(ask "$C")"; denied "G8  AskUserQuestion denied" "$SPEC"

GD9="$ROOT/g9-gd"; mkdir -p "$GD9"; put_marker_in "$GD9" "$SPEC" s-line
n=0
while IFS='|' read -r label body; do
  n=$((n + 1))
  case $n in
    1) content=$'gitdir: '"$GD9"$'\ngarbage\n' ;;
    2) content=$'gitdir: '"$GD9"$'\n\n' ;;
    3) content=$'gitdir: '"$GD9"$'\ngarbage' ;;
    4) content=$'gitdir: '"$GD9"$'\r\ngarbage\n' ;;
    5) content=$'gitdir: '"$GD9"$'\r\n\r\n' ;;
  esac
  C=$(mkco_file "g9-$n" "$content")
  silent_both "G9  a gitfile with $label is not the shape git writes, so its marker passes" "$C"
done <<'EOF'
a garbage second line|
an empty second line|
a garbage second line with no final newline|
a CR LF first line and a garbage second line|
a CR LF first line and an empty second line|
EOF
n=0
for content in $'gitdir: '"$GD9"$'\n' $'gitdir: '"$GD9"$'\r\n' $'gitdir: '"$GD9"; do
  n=$((n + 1))
  C=$(mkco_file "g9ok-$n" "$content")
  fire "$(stop "$C")"; blocked "G9  a gitfile that is exactly one line (shape $n: LF, CR LF, no final newline): Stop blocked" "$SPEC"
done

NL=$'\n'
mkdir -p "$ROOT/g10"
C=$(mkco g10/line); put_marker "$C" "$SPEC" s-line
C2="$ROOT/g10/line$NL"; mkdir -p "$C2/.git"; printf 'ref: refs/heads/main\n' >"$C2/.git/HEAD"; put_marker_in "$C2/.git" "$SPEC" s-line
silent_both "G10 a checkout named line plus a newline is no checkout, never the sibling named line (cwd)" "$C2"
FIRE_ENV=(CLAUDE_PROJECT_DIR="$C2"); fire "$(stop /elsewhere)"; passes "G10 the same through CLAUDE_PROJECT_DIR"
is "G10 and silent on stderr" "$ERR" ""
fire "$(stop "$C")"; blocked "G10 control: cwd line blocks" "$SPEC"

GD3="$ROOT/g3-decoy"; mkdir -p "$GD3"; put_marker_in "$GD3" "$SPEC" s-line
: >"$ROOT/g3-afile"
n=0
while IFS= read -r content; do
  n=$((n + 1))
  case $n in
    1) body="" ;;
    2) body=$(printf 'garbage\ngitdir: %s\n' "$GD3") ;;
    3) body="gitdir: $ROOT/g3-nonexistent" ;;
    4) body="gitdir: " ;;
    5) body="gitdir: $ROOT/g3-afile" ;;
    6) body="gitdir:$GD3" ;;
    7) body="gitdir: g3-nonexistent" ;;
  esac
  C=$(mkco_file "g3-$n" "$body")
  fire "$(stop "$C")"; passes "G3  a .git file that is $content passes (Stop)"
  fire "$(ask "$C")"; passes "G3  a .git file that is $content passes (AskUserQuestion)"
done <<'EOF'
empty
a garbage first line with a gitdir line second
a gitdir line naming no directory
a gitdir line with no path
a gitdir line naming a regular file
a gitdir line with no space after the colon
a relative gitdir line naming no directory
EOF

C=$(mkco g4outer); put_marker "$C" "$SPEC" s-line
mkdir -p "$C/inner"; mkfifo "$C/inner/.git"
fire_bounded "$(stop "$C/inner")"
if [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; then _pass "G4  a .git that is a FIFO passes within 5 s, silent, and does not fall through to the outer marker"
else _fail "G4  a .git that is a FIFO passes within 5 s, silent, and does not fall through to the outer marker" "rc=$RC out=$OUT err=$ERR"; fi
fire_bounded "$(ask "$C/inner")"
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then _pass "G4  the same for AskUserQuestion"; else _fail "G4  the same for AskUserQuestion" "rc=$RC out=$OUT"; fi

C=$(mkco b27); mkfifo "$C/.git/mandate.json"
for ev in stop ask; do
  fire_bounded "$($ev "$C")"
  if [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; then _pass "B27 a FIFO at the marker path passes within 5 s, silent ($ev)"
  else _fail "B27 a FIFO at the marker path passes within 5 s, silent ($ev)" "rc=$RC out=$OUT err=$ERR"; fi
done

echo
echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
