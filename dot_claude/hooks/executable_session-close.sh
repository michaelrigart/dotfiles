#!/usr/bin/env bash
# SessionEnd hook: what a closed session finished is done (spec 2026-12-16-close-finished-work). It
# records which session ended, as `<machine>/<terminal> <time>` or the session id outside the Herdr
# app, and starts `queue-merge close` in the background, which outlives the session. After it comes
# `time-budget weekly`, which does nothing until three days after its last good pass (spec
# 2026-12-27-suite-time-budget).
#
# A headless session (`claude -p`, as `review` runs it) inherits the terminal id of the session that
# started it, which is still open: it is nobody's close, so the hook leaves it alone.
#
# Fails open and silent: no output, and it exits 0 whatever happens.
# Runs outside the sandbox, so it resolves nothing a sandboxed command can write (spec
# 2026-10-16, sandbox write boundary).
PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin; export PATH
set -uo pipefail
umask 077
exec 2>/dev/null

case ${CLAUDE_CODE_ENTRYPOINT-} in sdk-*) exit 0 ;; esac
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
trap '' HUP  # before the fork: a terminal that closes at once must not stop the pass
(
  cd / || exit 0
  "$HOME/.local/bin/queue-merge" close
  # Under the lock of the passes, so that no other one is writing to the log while it is cut.
  /usr/bin/lockf -k "$dir/lock" /bin/sh -c 'tail -n 500 "$1" > "$1.new" && cat "$1.new" > "$1"; rm -f "$1.new"' sh "$log"
  "$HOME/.local/bin/time-budget" weekly
) </dev/null >>"$log" 2>&1 &
exit 0
