#!/usr/bin/env bash
# Stop and PreToolUse (AskUserQuestion) hook: holds a line with an active mandate to its run
# (spec 2026-12-01-autonomous-runs-design, "The stop-guard"). It reads the marker
# .superpowers/mandate.json that `mandate start` writes at the checkout root and, only for the
# session the marker names, blocks a Stop (decision: block) or denies AskUserQuestion with the
# reason to act on. A Stop passes while background_tasks and session_crons are not both empty
# arrays: the harness wakes the line by itself.
#
# It NEVER writes, creates or deletes a file, and never runs git. It grants nothing and never
# asks, and it is no safety control: it exits 0 and prints nothing on stdout on every error (no jq,
# input or marker it cannot read, no checkout, another session), and one line on stderr for a
# corrupt marker, so it fails open.
# Bash 3.2 compatible. Runs outside the sandbox, so it only reads where a sandboxed command can
# write (the marker, and `.git` entries to find the checkout root), runs only `cat` and `jq` from
# the pinned PATH, and writes nothing (spec 2026-10-16, sandbox write boundary). PINNED_PATH is for
# the suites only.
PATH=${PINNED_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin}; export PATH
set -uo pipefail

payload=$(cat) || exit 0
command -v jq >/dev/null 2>&1 || exit 0
field() { printf '%s' "$payload" | jq -r "$1" 2>/dev/null; }

printf '%s' "$payload" | jq -es 'length == 1 and (.[0] | type == "object")' >/dev/null 2>&1 || exit 0
kind=$(field 'if .hook_event_name == "Stop" then "stop"
  elif .hook_event_name == "PreToolUse" and .tool_name == "AskUserQuestion" then "ask"
  else "" end')
[ -n "$kind" ] || exit 0

dir=${CLAUDE_PROJECT_DIR:-}
[ -n "$dir" ] || dir=$(field '.cwd | strings')
case $dir in /*) ;; *) exit 0 ;; esac
while [ ! -e "$dir/.git" ]; do
  [ "$dir" != / ] || exit 0
  dir=${dir%/*}
  [ -n "$dir" ] || dir=/
done
marker=${dir%/}/.superpowers/mandate.json
[ -f "$marker" ] || exit 0

VALID='type == "object" and .version == 1 and (.state | IN("active", "ended"))
  and ([.spec, .commit, .started, .session_id] | all(type == "string"))
  and (if .state == "ended" then (.ended | type == "string")
         and (.outcome | type == "object" and (.kind | IN("pr", "no-pr", "blocked", "paused"))
              and (.detail | type == "string"))
       else true end)'
snap=$(cat "$marker" 2>/dev/null) || exit 0
printf '%s' "$snap" | jq -es "length == 1 and (.[0] | $VALID)" >/dev/null 2>&1 \
  || { echo "mandate-stop-guard: corrupt marker $marker; not holding" >&2; exit 0; }
printf '%s' "$snap" | jq -e '.state == "active"' >/dev/null 2>&1 || exit 0

if [ "$kind" = stop ]; then
  printf '%s' "$payload" | jq -e '.background_tasks == [] and .session_crons == []' >/dev/null 2>&1 || exit 0
fi

out=$(printf '%s' "$payload" | jq -c --argjson m "$snap" --arg kind "$kind" '
  select($m.session_id != "" and .session_id == $m.session_id)
  | "A mandate is active (`\($m.spec)`). Do not end the turn on a question or a stop. Decide for the goal and record it under \"Decisions made without you\"; park a stop in the queue and go on. Waiting: start the background timer or poll first. The run is over: `mandate end pr <url> | no-pr <reason> | blocked <reason> | paused`." as $reason
  | if $kind == "stop" then {decision: "block", reason: $reason}
    else {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
                               permissionDecisionReason: $reason}} end' 2>/dev/null) || exit 0
[ -z "$out" ] || printf '%s\n' "$out"
exit 0
