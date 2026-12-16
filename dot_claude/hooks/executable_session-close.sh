#!/usr/bin/env bash
# SessionEnd hook: what a closed session finished is done. It records which session ended and starts
# `queue-merge close`, the pass that closes finished queue notes and moves their cards to Done (spec
# 2026-12-16-close-finished-work). The settings start it on /exit, logout and other ends, not on
# /clear or a resume.
#
#   - ~/.local/state/queue-merge/ended/<file>: `<machine>/<terminal> <time>`, or the session id
#     outside the Herdr app. `queue-merge finish` writes the same id in a note.
#   - the pass runs in the background, from /, and outlives the session; it logs to close.log in
#     that folder, kept to its last 500 lines.
#
# Fails open and silent: no output, and it exits 0 whatever happens.
# Runs outside the sandbox, so it resolves nothing a sandboxed command can write (spec
# 2026-10-16, sandbox write boundary). PINNED_PATH is for the suites only.
PATH=${PINNED_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin}; export PATH
set -uo pipefail
umask 077
exec 2>/dev/null

payload=$(cat)
at=${EPOCHREALTIME-}
dir="$HOME/.local/state/queue-merge"
mkdir -p "$dir/ended" || exit 0
if [ -n "${HC_TERMINAL_ID:-}" ]; then
  pane="$(hostname -s)/$HC_TERMINAL_ID"
else
  pane=$(printf '%s' "$payload" | jq -r '.session_id // empty')
fi
case $pane in
  ''|*[!A-Za-z0-9._/-]*) ;;
  *) printf '%s %s\n' "$pane" "${at/,/.}" > "$dir/ended/${at//[.,]/}-$$" ;;
esac

log="$dir/close.log"
(
  trap '' HUP
  cd / || exit 0
  "$HOME/.local/bin/queue-merge" close
  tail -n 500 "$log" > "$log.$$" && cat "$log.$$" > "$log"
  rm -f "$log.$$"
) </dev/null >>"$log" 2>&1 &
exit 0
