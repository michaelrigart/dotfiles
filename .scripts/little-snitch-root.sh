#!/bin/bash -p
# The root side of the Little Snitch agent access. install-little-snitch-access.sh copies this
# file to /Library/PrivilegedHelperTools/be.netronix.little-snitch (root-owned, not writable by
# others) and lets one user run it through sudo with exactly the two words below.
#   be.netronix.little-snitch export    the configuration, as `littlesnitch export-model` wrote
#                                       it, on stdout
#   be.netronix.little-snitch restore   stdin is an array of rules, at most 20 MB; they replace
#                                       .rules in the live configuration, which is restored with
#                                       user 0 and every user of its list mapped to itself and
#                                       Terminal access preserved
# It takes no path and reads no variable; it unsets BASH_ENV and ENV, and works from /. On HUP,
# INT, QUIT, TERM, USR1, USR2, ALRM or PIPE it stops its tool and exits 70. Both words copy the
# app's command line tool into a folder only root can open, check the copy's signature and run
# only the copy.
# Exit codes: 0 done; 64 usage; 65 input refused (not one array of rules, or a rule of a user
# outside the mapping); 66 live configuration refused; 67 tool missing or not the vendor's; 71
# internal failure before any change; 70 the tool failed (only this one, during restore, may
# leave the configuration changed). stderr is one line "be.netronix.little-snitch: <reason>" and
# never holds rule text.
# There is no test switch: tests/little-snitch-access.test.sh runs a copy of this file in which
# the four fixed-path lines below are rewritten.
# Runs under macOS's bash 3.2 with -p (no BASH_ENV, no imported functions).
set -u
umask 077
PATH=/usr/bin:/bin:/usr/sbin:/sbin
HOME=/var/empty
LC_ALL=C
export PATH HOME LC_ALL
unset BASH_ENV ENV
IFS=$' \t\n'

TOOL='/Applications/Little Snitch.app/Contents/Components/littlesnitch'
WORK_PARENT=/private/var/root
CODESIGN=/usr/bin/codesign
JQ=/usr/bin/jq
REQUIREMENT='=identifier littlesnitch and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = MLZF7K7B5R'
LIMIT=20971520
MAPPED='def mapped: [0] + [.users[].uid] | unique;'
ACTIONS='def rules_ok: type == "array" and all(.[]; type == "object" and (.action | IN("allow","deny","ask","suggestion")));'

WORK=""
TOOLPID=""
TOOLRC=0

fail() { echo "be.netronix.little-snitch: $2" >&2; exit "$1"; }

# Every signal a caller can relay. Both handlers ignore them first, so a second signal neither
# re-enters on_signal nor cuts the cleanup short.
SIGNALS="HUP INT QUIT TERM USR1 USR2 ALRM PIPE"

# Runs on every exit. No tool is running by now: run_tool and on_signal always reap it.
cleanup() {
  trap '' $SIGNALS
  [ -n "$WORK" ] && /bin/rm -rf -- "$WORK"
}

any_alive() {
  for p in $pids; do kill -0 "$p" 2>/dev/null && return 0; done
  return 1
}

# Stopped by a signal: end every background child (the tool; TERM, then KILL after 5 s), reap
# them, exit 70. Jobs are listed by the shell, so a signal between `&` and `TOOLPID=$!` still
# stops the tool.
on_signal() {
  trap '' $SIGNALS
  pids="$TOOLPID $(jobs -p)"
  if [ -n "${pids// /}" ]; then
    kill -TERM $pids 2>/dev/null
    i=0
    while [ "$i" -lt 50 ] && any_alive; do /bin/sleep 0.1; i=$((i + 1)); done
    for p in $pids; do kill -0 "$p" 2>/dev/null && kill -KILL "$p" 2>/dev/null; done
    wait 2>/dev/null
    TOOLPID=""
  fi
  fail 70 "stopped by a signal"
}

# run_tool <stdout file> <arguments...>: the copy runs in the background so a signal reaches
# the trap at once; its stderr never leaves, since it can hold rule text.
run_tool() {
  local out=$1
  shift
  "$WORK/littlesnitch" "$@" >"$out" 2>/dev/null &
  TOOLPID=$!
  wait "$TOOLPID"
  TOOLRC=$?
  TOOLPID=""
  return "$TOOLRC"
}

# The live configuration into $WORK/live.json: one JSON object, or the format is not known.
export_live() {
  run_tool "$WORK/live.json" export-model || fail 70 "the Little Snitch tool failed to export (exit $TOOLRC)"
  "$JQ" -e -s 'length == 1 and (.[0] | type == "object")' "$WORK/live.json" >/dev/null 2>&1 \
    || fail 66 "the live configuration is not one JSON object"
}

[ $# -eq 1 ] || fail 64 "usage: be.netronix.little-snitch export|restore"
case $1 in
  export | restore) WORD=$1 ;;
  *) fail 64 "usage: be.netronix.little-snitch export|restore" ;;
esac

trap cleanup EXIT
trap on_signal $SIGNALS

cd / 2>/dev/null || fail 71 "cannot enter /"

WORK=$(/usr/bin/mktemp -d "$WORK_PARENT/.be.netronix.little-snitch.XXXXXX" 2>/dev/null) \
  && [ -d "$WORK" ] || { WORK=""; fail 71 "cannot create the work folder"; }

[ -f "$TOOL" ] || fail 67 "the Little Snitch tool is missing"
/bin/cp -- "$TOOL" "$WORK/littlesnitch" 2>/dev/null || fail 67 "the Little Snitch tool cannot be copied"
/bin/chmod 700 "$WORK/littlesnitch" 2>/dev/null || fail 71 "cannot prepare the Little Snitch tool"
"$CODESIGN" --verify --strict -R "$REQUIREMENT" "$WORK/littlesnitch" >/dev/null 2>&1 \
  || fail 67 "the Little Snitch tool is not the vendor's"

if [ "$WORD" = export ]; then
  export_live
  /bin/cat "$WORK/live.json" || fail 71 "cannot print the configuration"
  exit 0
fi

# restore
# The read runs in the background and is waited for, so a signal stops it at once; a background
# job of a non-interactive shell gets /dev/null as stdin unless it is passed on explicitly.
/usr/bin/head -c $((LIMIT + 1)) <&0 >"$WORK/in.json" 2>/dev/null &
TOOLPID=$!
wait "$TOOLPID"
TOOLRC=$?
TOOLPID=""
[ "$TOOLRC" -eq 0 ] || fail 71 "cannot read the input"
SIZE=$(/usr/bin/wc -c <"$WORK/in.json") || fail 71 "cannot measure the input"
[ $((SIZE)) -le "$LIMIT" ] || fail 65 "the input is over $LIMIT bytes"
/usr/bin/tr -d '\000' <"$WORK/in.json" >"$WORK/in.nonul" 2>/dev/null || fail 71 "cannot read the input"
SIZE_NONUL=$(/usr/bin/wc -c <"$WORK/in.nonul") || fail 71 "cannot measure the input"
[ $((SIZE_NONUL)) -eq $((SIZE)) ] || fail 65 "the input is not one array of rules"
"$JQ" -e -s "$ACTIONS"' length == 1 and (.[0] | rules_ok) and ([.. | numbers | select(isnan or isinfinite)] | length == 0)' "$WORK/in.json" >/dev/null 2>&1 \
  || fail 65 "the input is not one array of rules"

export_live
"$JQ" -e -s "$ACTIONS"' .[0] | (.rules | rules_ok) and (.users | type == "array" and length > 0 and all(.[]; type == "object" and (.uid | type == "number" and (tostring | test("^[0-9]{1,10}$")))))' \
  "$WORK/live.json" >/dev/null 2>&1 || fail 66 "the live configuration is not in the known format"

# Little Snitch does not restore the rules of a user outside the mapping. A rule names its user
# as "owner": "system" (user 0, always mapped) or as a numeric uid.
"$JQ" -e --slurpfile r "$WORK/in.json" "$MAPPED"' mapped as $m | all($r[0][];
    ((has("owner") | not) or .owner == "system") and ((has("uid") | not) or (.uid as $u | ($u | type) == "number" and ($m | index($u) != null))))' \
  "$WORK/live.json" >/dev/null 2>&1 || fail 65 "a rule belongs to a user that is not in the user mapping"

"$JQ" --slurpfile r "$WORK/in.json" '.rules = $r[0]' "$WORK/live.json" >"$WORK/new.json" 2>/dev/null \
  || fail 71 "cannot build the new configuration"
MAP=$("$JQ" -r "$MAPPED"' [mapped[] | "\(.) > \(.)"] | join(", ")' "$WORK/live.json" 2>/dev/null) \
  && [ -n "$MAP" ] || fail 71 "cannot build the user map"

run_tool /dev/null restore-model --map-users "$MAP" --preserve-terminal-access "$WORK/new.json" \
  || fail 70 "the Little Snitch tool failed to restore (exit $TOOLRC)"
exit 0
