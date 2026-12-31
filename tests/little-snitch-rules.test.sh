#!/usr/bin/env bash
# Tests for dot_local/bin/executable_little-snitch-rules: it exports Little Snitch's rules and restores
# a reviewed set through the root helper, with an undo timer per restore. The command runs as copies
# whose fixed lines are rewritten: HELPER is a stub bash script that keeps the "live configuration" in
# a file, UNDO_SECONDS is 2, and FULL_REPLACE_HOSTS names this host (fenrir copy) or nothing (hercules
# copy). Each case has its own folder with its own HOME, state folder, live file, knob folder and
# call log, so a timer left from one case never touches another. No case runs sudo or the real
# helper, or writes outside the scratch folder. Fixtures hold invented rules and hosts only.
#
#   ./tests/little-snitch-rules.test.sh   (sandboxed is fine)
# test-slow  # 103 s on 2026-12-31
# test-parts: 3
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
CMD="$SRC/dot_local/bin/executable_little-snitch-rules"
[ -f "$CMD" ] || { echo "missing script under test: $CMD" >&2; exit 2; }
ROOT_HELPER="$SRC/.scripts/little-snitch-root.sh"
[ -f "$ROOT_HELPER" ] || { echo "missing the root helper the command is checked against: $ROOT_HELPER" >&2; exit 2; }
SECTIONS="$SRC/tests/section.sh"
[ -f "$SECTIONS" ] || { echo "missing the section helper: $SECTIONS" >&2; exit 2; }
. "$SECTIONS"
JQ=/usr/bin/jq; [ -x "$JQ" ] || JQ=$(command -v jq) || { echo "no jq" >&2; exit 2; }
PY=/usr/bin/python3; [ -x "$PY" ] || { echo "no $PY" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/little-snitch-rules.XXXXXX")" && [ -d "$T" ] || { echo "little-snitch-rules.test: no temporary directory" >&2; exit 2; }
T="$(cd "$T" && pwd -P)"
START=$SECONDS
cleanup() {
  pkill -9 -f "$T/cmd-" 2>/dev/null; pkill -9 -f "$T/stubhelper" 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT
mkdir "$T/fx" || exit 2
: > "$T/alloutput"
HOST=$(hostname -s | tr '[:upper:]' '[:lower:]')
LIMIT=20971520

# ---- the stub helper: the live configuration is $LS_CASE/live.json ----
cat > "$T/stubhelper" <<'EOF'
#!/bin/bash
C=${LS_CASE:?}; K=$C/knob; JQ=@JQ@
knob() { if [ -e "$K/$1" ]; then rm -f "$K/$1"; return 0; fi; return 1; }
hang() { echo $$ >> "$C/hang.pid"; i=0; while [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done; exit 0; }
echo $$ >> "$C/stub.pids"
case ${1-} in
export)
  if knob export-fail; then exit 70; fi
  if knob export-hang; then hang; fi
  if [ -e "$C/stub.restored" ] && knob export-hang-after; then hang; fi
  if knob export-hang-ignore-first; then trap '' TERM; hang; fi
  if [ -e "$C/stub.restored" ] && knob export-hang-ignore-after; then trap '' TERM; hang; fi
  cat "$C/live.json"
  ;;
restore)
  cat > "$C/in.tmp"
  "$JQ" -c . "$C/in.tmp" >> "$C/inputs" || exit 71
  if knob refuse; then exit 65; fi
  if knob fail; then exit 70; fi
  # as Little Snitch 7: a temporary rule, live or sent, ends in a restore and becomes a suggestion
  "$JQ" --slurpfile r "$C/in.tmp" '(.rules + $r[0] | map(select(has("lifetime")) | del(.lifetime) | .action = "suggestion" | .origin = "expiredTemporary")) as $ended
    | .rules = ($r[0] | map(select(has("lifetime") | not))) + $ended' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  touch "$C/stub.restored"
  if [ -e "$K/drop-system" ]; then   # the bug of 2026-12-20, on every restore while the knob is there
    "$JQ" '.rules |= map(select(.owner != "system"))' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob return-extra; then   # a rule that filters and that nobody sent
    "$JQ" '.rules += [{"process":"/usr/bin/unsent","action":"deny"}]' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob suggestion-change; then
    "$JQ" '.rules |= map(if .action == "suggestion" then .factoryHelpText = "changed" else . end)' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob return-other; then
    "$JQ" '.rules[0]["remote-domains"] = "other.example.com"' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob settings-change; then
    "$JQ" '.globalDefaults.x = "SENTINEL-SETTING-VALUE"' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob settings-type; then
    "$JQ" '.globalDefaults.x = true | .topflag = true' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
  fi
  if knob hang; then hang; fi
  if knob hang-ignore; then trap '' TERM; hang; fi
  ;;
*) exit 64 ;;
esac
EOF
sed -i.bak "s|@JQ@|$JQ|" "$T/stubhelper" && rm -f "$T/stubhelper.bak"
chmod 755 "$T/stubhelper"

# ---- copies of the command with their fixed lines rewritten ----
# mkcopy <name> <line>=<value>...: each fixed line must match exactly once
mkcopy() {
  local name=$1; shift; local sedargs=() spec key val
  # every copy keeps its state in the case's folder; PLAIN_STATE leaves the command's own choice
  local state='STATE_HOME=os.environ["LS_CASE"] + "/state"'; [ -z "${PLAIN_STATE-}" ] || state='STATE_HOME=None'
  for spec in "$@" "$state"; do
    key=${spec%%=*}; val=${spec#*=}
    [ "$(grep -c "^$key = " "$CMD")" = 1 ] || { echo "little-snitch-rules.test: fixed line $key does not match once" >&2; exit 2; }
    sedargs+=(-e "s|^$key = .*\$|$key = $val|")
  done
  sed "${sedargs[@]}" "$CMD" > "$T/cmd-$name" && chmod 755 "$T/cmd-$name" || exit 2
}
mkcopy fen "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=2" "FULL_REPLACE_HOSTS=(\"$HOST\",)"
mkcopy herc "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=2" "FULL_REPLACE_HOSTS=()"
mkcopy hercslow "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=60" "FULL_REPLACE_HOSTS=()" "HELPER_SECONDS=2" "HELPER_GRACE=2"
mkcopy slow "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=2" "FULL_REPLACE_HOSTS=(\"$HOST\",)" "HELPER_SECONDS=2" "HELPER_GRACE=2"
mkcopy notimer "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=2" "FULL_REPLACE_HOSTS=(\"$HOST\",)" "TIMER_ARGV=[\"/usr/bin/false\"]"
mkcopy mid "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=4" "FULL_REPLACE_HOSTS=(\"$HOST\",)"
mkcopy long "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=60" "FULL_REPLACE_HOSTS=(\"$HOST\",)"
# nosig: the slow copy run through a harness in which signalling the helper fails with EPERM, as it
# does for the real one (sudo runs as root, which a user's signal cannot reach); its timer runs
# through the same harness. LS_FAIL_STATE_WRITE names a state: every write of it fails after its
# file was created, as a full disk would make it. LS_FAIL_GATE fails the creation of a helper's gate the same way.
# LS_TIME is the time the command then reads, and LS_PW_HOME the home the account database gives
cat > "$T/harness.py" <<'EOF'
import errno, os, runpy, subprocess, sys
real_signal = subprocess.Popen.send_signal
def deny(self, sig):
    if not self.args[0].endswith("/stubhelper"):
        return real_signal(self, sig)        # the timer is the command's own process
    raise PermissionError(1, "Operation not permitted")
subprocess.Popen.send_signal = deny
subprocess.Popen.kill = lambda self: deny(self, 9)
if os.environ.get("LS_FAIL_STATE_WRITE"):
    real_write = os.write
    def write(fd, data):
        if bytes(data).startswith(b'{"state": "%s"' % os.environ["LS_FAIL_STATE_WRITE"].encode()):
            raise OSError(errno.ENOSPC, "No space left on device")
        return real_write(fd, data)
    os.write = write
if os.environ.get("LS_FAIL_GATE"):
    real_open = os.open
    def gate_open(path, flags, *rest, **kw):
        if str(path).endswith("/helper") and flags & os.O_CREAT:
            raise OSError(errno.ENOSPC, "No space left on device")
        return real_open(path, flags, *rest, **kw)
    os.open = gate_open
if os.environ.get("LS_PW_HOME"):
    import pwd, types
    pwd.getpwuid = lambda uid: types.SimpleNamespace(pw_dir=os.environ["LS_PW_HOME"])
if os.environ.get("LS_TIME"):
    import time
    time.time = lambda: float(os.environ["LS_TIME"])
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
EOF
# mknosig <name> <line>=<value>...: a harness copy. It waits 1 s for a helper's gate, so the checks
# made while the stub helper hangs (20 s) are over well before it ends
mknosig() {
  local name=$1; shift
  mkcopy "${name}body" "HELPER=[\"$T/stubhelper\"]" "UNDO_SECONDS=4" "FULL_REPLACE_HOSTS=(\"$HOST\",)" "HELPER_SECONDS=2" "HELPER_GRACE=2" "GATE_SECONDS=1" "TIMER_ARGV=[\"$PY\", \"-I\", \"$T/harness.py\", \"$T/cmd-${name}body\", \"_timer\"]" "$@"
  printf '#!/bin/bash\nexec "%s" -I "%s" "%s" "$@"\n' "$PY" "$T/harness.py" "$T/cmd-${name}body" > "$T/cmd-$name" && chmod 755 "$T/cmd-$name" || exit 2
}
mknosig nosig
PLAIN_STATE=1 mknosig home
for f in HELPER_SECONDS HELPER_GRACE UNDO_SECONDS FULL_REPLACE_HOSTS RULE_ACTIONS TIMER_ARGV; do
  [ "$(grep -c "^$f = " "$CMD")" = 1 ] || { echo "little-snitch-rules.test: fixed line $f does not match once" >&2; exit 2; }
done

# every copy rewrites these two, so the values a real run uses are pinned here
if grep -qx 'UNDO_SECONDS = 600' "$CMD"; then _pass "the command's undo timer is ten minutes"; else _fail "the command's undo timer is ten minutes" "$(grep '^UNDO_SECONDS = ' "$CMD")"; fi
if grep -qx 'STATE_HOME = None' "$CMD"; then _pass "the command's state folder is the user's own"; else _fail "the command's state folder is the user's own" "$(grep '^STATE_HOME = ' "$CMD")"; fi
if grep -qx 'FULL_REPLACE_HOSTS = ("fenrir",)' "$CMD"; then _pass "only fenrir may replace rules freely"; else _fail "only fenrir may replace rules freely" "$(grep '^FULL_REPLACE_HOSTS = ' "$CMD")"; fi

# ---- the fixture live configuration ----
cat > "$T/fx/live.json" <<'EOF'
{"globalDefaults":{"x":1,"mode":"alert"},"users":[{"uid":501}],"rules":[
{"process":"/usr/bin/example","action":"allow","remote-domains":"example.com","notes":"SENTINEL-RULE-TEXT","lastUsed":1700000000,"useCount":3,"creationDate":1600000000,"modificationDate":1650000000},
{"process":"/usr/bin/example","action":"deny","remote-domains":"blocked.example.com","notes":"SENTINEL-RULE-TEXT"},
{"process":"/usr/bin/example-b","action":"allow","remote-hosts":"198.51.100.7"},
{"process":"/usr/bin/example-c","action":"deny","remote-domains":"timed.example.com"},
{"process":"/usr/bin/example-d","action":"ask","remote-domains":"ask.example.com"},
{"process":"/usr/bin/example-e","action":"allow","remote-domains":"system.example.com","owner":"system","origin":"frontend"},
{"process":"/usr/bin/example-f","action":"allow","remote-domains":"root.example.com","uid":0},
{"process":"/usr/bin/example-g","action":"allow","remote-domains":"user.example.com","uid":501}
]}
EOF

# ---- case plumbing ----
CASEN=0; C=; CST=; rc=0; EXP=
newcase() {
  CASEN=$((CASEN + 1)); C="$T/c$CASEN"; CST="$C/state/little-snitch"
  mkdir -p "$C/home" "$C/state" "$C/knob" "$C/files" "$C/elsewhere" || exit 2
  cp "$T/fx/live.json" "$C/live.json"; : > "$C/inputs"
}
# runb <bound-seconds> <copy> <args...>: $C/out, $C/err and rc (124 past the bound)
runb() {
  local bound=$1 copy=$2 pid i=0; shift 2
  ( [ -z "${CPU_BOUND-}" ] || ulimit -t "$CPU_BOUND"; HOME="$C/home" XDG_STATE_HOME="$C/state" LS_CASE="$C" exec "$T/cmd-$copy" "$@" >"$C/out" 2>"$C/err" </dev/null ) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.1; i=$((i + 1))
    if [ "$i" -ge $((bound * 10)) ]; then kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rc=124; cat "$C/out" "$C/err" >> "$T/alloutput"; return; fi
  done
  wait "$pid"; rc=$?
  cat "$C/out" "$C/err" >> "$T/alloutput"
}
lsr() { runb 30 "$@"; }     # ls <copy> <args...>
# lsr_long: the same 30 s, counted as the command's own processor time, for one that needs a good part of them: by
# the clock, suites running beside it use them up. 90 s by the clock end a hang. A command that waits is caught by
# the cases near the size limit that keep the 30 s by the clock.
lsr_long() { CPU_BOUND=30 runb 90 "$@"; }
# until_true <bound-seconds> <command...>: poll every 0.1 s
until_true() { local bound=$1 i=0; shift; while ! "$@" 2>/dev/null; do sleep 0.1; i=$((i + 1)); [ "$i" -ge $((bound * 10)) ] && return 1; done; return 0; }
check() { local label=$1; shift; if "$@"; then _pass "$label"; else _fail "$label" "rc=$rc out: $(head -c 300 "$C/out" 2>/dev/null) err: $(head -c 300 "$C/err" 2>/dev/null)"; fi; }
eq() { [ "$1" = "$2" ]; }
rc_is() { [ "$rc" = "$1" ]; }
state_is() { [ "$($JQ -r .state "$CST/restores/$1/state.json" 2>/dev/null)" = "$2" ]; }
timer_is() { [ "$(cat "$CST/restores/$1/timer" 2>/dev/null)" = "$2" ]; }
inputs_n() { wc -l < "$C/inputs" | tr -d ' '; }
no_restores() { [ -z "$(ls -A "$CST/restores" 2>/dev/null)" ]; }
STRIP='del(.lastUsed,.useCount,.creationDate,.modificationDate)'
norm_file() { $JQ -cS "map($STRIP) | sort" "$1"; }
live_is_file() { eq "$($JQ -cS ".rules | map($STRIP) | sort" "$C/live.json")" "$(norm_file "$1")"; }
live_is_old() { eq "$($JQ -cS ".rules | map($STRIP) | sort" "$C/live.json")" "$($JQ -cS ".rules | map($STRIP) | sort" "$T/fx/live.json")"; }
last_input_is_old() { eq "$(tail -n 1 "$C/inputs" | $JQ -cS "map($STRIP) | sort")" "$($JQ -cS ".rules | map($STRIP) | sort" "$T/fx/live.json")"; }
# newrules <jq filter over the live file>: $C/files/new.json
newrules() { $JQ -c "$1" "$C/live.json" > "$C/files/new.json"; }
doexport() { lsr fen export; EXP=$(cat "$C/out"); }
# set_deadline <n> <epoch-offset>: rewrite a restore's deadline
set_deadline() {
  $JQ --argjson d "$("$PY" -c "import time;print(time.time()+$2)")" '.deadline = $d' "$CST/restores/$1/state.json" > "$CST/restores/$1/state.tmp" && mv "$CST/restores/$1/state.tmp" "$CST/restores/$1/state.json"
}
ADD='.rules + [{"process":"/usr/bin/added","action":"allow","remote-domains":"added.example.com"}]'
DROP='.rules | map(select(.process != "/usr/bin/example-d"))'
# restore_with <copy> <filter>: export, make the rules, restore
restore_with() { doexport; newrules "$2"; lsr "$1" restore "$C/files/new.json" "$EXP"; }
# a timer ends once its restore is not open; where pgrep cannot list processes (the sandbox), wait for
# every restore of every case to leave `open`, then for the timers' last step
no_open_restore() { ! grep -qsE '"state": *"(open|restoring)"' "$T"/c*/state/little-snitch/restores/*/state.json; }
wait_idle() {
  pgrep -f "$T/" >/dev/null 2>&1; [ $? -le 1 ] || { until_true 40 no_open_restore && sleep 1.5; return; }
  until_true 40 sh -c "! pgrep -f '$T/(cmd-|stubhelper)' >/dev/null"
}

if section; then
# ---- usage ----
newcase
for args in "" "bogus" "export x" "confirm" "confirm x" "confirm 0" "rollback" "restore a" "restore a b c" "_timer 1"; do
  # shellcheck disable=SC2086
  lsr fen $args
  check "usage: '$args' exits 2" rc_is 2
  check "usage: '$args' leaves no state folder" test ! -e "$CST"
done
check "usage: stderr lines start with the command name" grep -q '^little-snitch-rules: ' "$C/err"

# ---- export ----
newcase
lsr fen export
check "export: exit 0" rc_is 0
EXP=$(cat "$C/out")
check "export: one path, inside the state folder" eq "$(dirname "$EXP")" "$CST"
check "export: the path is a new export file" test -f "$EXP"
check "export: content equals the live configuration, byte for byte" cmp -s "$EXP" "$C/live.json"
perm() { stat -f %Lp "$1" 2>/dev/null || stat -c %a "$1"; }
check "export: file mode 600" eq "$(perm "$EXP")" 600
check "export: folder mode 700" eq "$(perm "$CST")" 700
printf '[]' > "$C/live.json"; before=$(ls "$CST" | wc -l)
lsr fen export
check "export: a configuration that is no object is refused" rc_is 1
check "export: no new file for it" eq "$(ls "$CST" | wc -l)" "$before"
cp "$T/fx/live.json" "$C/live.json"; touch "$C/knob/export-fail"
lsr fen export
check "export: the helper failing is refused" rc_is 1

# ---- fenrir copy: confirm, no confirm, rollback ----
newcase
restore_with fen "$DROP"
check "fenrir confirm: restore exits 0" rc_is 0
check "fenrir confirm: the output names the restore, its count and the confirm command" grep -q '^restore 1: 7 rules in place, open until [0-9:]*; confirm with: little-snitch-rules confirm 1$' "$C/out"
check "fenrir confirm: the state is open" state_is 1 open
check "fenrir confirm: the new rules are live" live_is_file "$C/files/new.json"
lsr fen confirm 1
check "fenrir confirm: confirm exits 0" rc_is 0
check "fenrir confirm: the state is confirmed" state_is 1 confirmed
check "fenrir confirm: the timer writes 'not open'" until_true 10 timer_is 1 "not open"
sleep 3
check "fenrir confirm: nothing is rolled back after the deadline" state_is 1 confirmed
check "fenrir confirm: the new rules stay live, with one helper restore" test "$(inputs_n)" = 1
check "fenrir confirm: the new rules are still live" live_is_file "$C/files/new.json"

newcase
restore_with fen "$DROP"
check "fenrir no confirm: restore exits 0" rc_is 0
check "fenrir no confirm: the timer rolls it back" until_true 10 state_is 1 rolled-back
check "fenrir no confirm: the timer file says 'rolled back'" until_true 10 timer_is 1 "rolled back"
check "fenrir no confirm: the old rules are live again" live_is_old
check "fenrir no confirm: two helper restores" eq "$(inputs_n)" 2

newcase
restore_with fen "$DROP"
lsr fen rollback 1
check "fenrir rollback: exit 0" rc_is 0
check "fenrir rollback: the state is rolled-back" state_is 1 rolled-back
check "fenrir rollback: the old rules are live" live_is_old
check "fenrir rollback: the timer writes 'not open'" until_true 10 timer_is 1 "not open"
lsr fen rollback 1
check "fenrir rollback: a second rollback is refused" rc_is 1

# ---- stale export ----
newcase
doexport; OLDEXP=$EXP
$JQ '.rules[0]["remote-domains"] = "changed.example.com"' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
newrules "$DROP"
lsr fen restore "$C/files/new.json" "$OLDEXP"
check "stale export: refused" rc_is 1
check "stale export: no helper restore" eq "$(inputs_n)" 0
check "stale export: no restore folder" no_restores
doexport
lsr fen restore "$C/files/new.json" "$OLDEXP"
check "stale export: still refused after a newer export matches the live list" rc_is 1
check "stale export: no helper restore either" eq "$(inputs_n)" 0

newcase
doexport
$JQ '.rules[0] += {"lastUsed":1800000000,"useCount":99,"creationDate":1,"modificationDate":2}' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
newrules "$DROP"
lsr fen restore "$C/files/new.json" "$EXP"
check "usage-only change since the export: accepted" rc_is 0
lsr fen rollback 1

# ---- bad files ----
newcase
doexport
newrules "$DROP"; cp "$C/files/new.json" "$C/files/good.json"
badfile() { # <label> : the rules file is $C/files/bad; run restore with it
  lsr fen restore "$C/files/bad" "$EXP"
  check "bad rules file ($1): refused" rc_is 1
  check "bad rules file ($1): no helper restore" eq "$(inputs_n)" 0
  lsr fen export
  check "bad rules file ($1): the lock is free afterwards" rc_is 0
}
printf '{}' > "$C/files/bad"; badfile "an object"
printf '[] []' > "$C/files/bad"; badfile "two arrays"
printf '[{"action":"block"}]' > "$C/files/bad"; badfile "action block"
printf '[{"process":"/usr/bin/example"}]' > "$C/files/bad"; badfile "no action"
"$PY" -c "import sys;sys.stdout.write('[]'+' '*($LIMIT-1))" > "$C/files/bad"
check "the oversize fixture is one byte over" eq "$(wc -c < "$C/files/bad" | tr -d ' ')" $((LIMIT + 1))
badfile "over the size limit"
rm -f "$C/files/bad"; mkdir "$C/files/bad"; badfile "a directory"; rmdir "$C/files/bad"
mkfifo "$C/files/bad"
lsr fen restore "$C/files/bad" "$EXP"
check "bad rules file (a FIFO): refused without hanging" rc_is 1
rm -f "$C/files/bad"
ln -s "$C/files/good.json" "$C/files/bad"; badfile "a symlink to a valid file"; rm -f "$C/files/bad"
badfile "missing"
check "bad rules files: nothing was restored" eq "$(inputs_n)" 0
badexport() {
  lsr fen restore "$C/files/good.json" "$C/files/badexp"
  check "bad export ($1): refused" rc_is 1
  check "bad export ($1): no helper restore" eq "$(inputs_n)" 0
  lsr fen export
  check "bad export ($1): the lock is free afterwards" rc_is 0
}
mkdir "$C/files/badexp"; badexport "a directory"; rmdir "$C/files/badexp"
mkfifo "$C/files/badexp"
lsr fen restore "$C/files/good.json" "$C/files/badexp"
check "bad export (a FIFO): refused without hanging" rc_is 1
rm -f "$C/files/badexp"
ln -s "$EXP" "$C/files/badexp"; badexport "a symlink to a valid file"; rm -f "$C/files/badexp"
badexport "missing"
printf '[]' > "$C/files/badexp"; badexport "an array"
printf '{"rules":{}}' > "$C/files/badexp"; badexport "rules that are no list"

# ---- the helper returns other rules ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/return-other"
lsr fen restore "$C/files/new.json" "$EXP"
check "return-other: exit 1" rc_is 1
check "return-other: state rolled-back" state_is 1 rolled-back
check "return-other: the old rules are live" live_is_old
check "return-other: a rollback call was made" eq "$(inputs_n)" 2
check "return-other: the message counts what differs" grep -q 'the rules that came back differ from .*: 1 sent rule(s) missing, 1 that were not sent; rolled back$' "$C/err"

# ---- a rule that filters comes back although nobody sent it ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/return-extra"
lsr fen restore "$C/files/new.json" "$EXP"
check "an unsent rule after a restore: exit 1" rc_is 1
check "an unsent rule after a restore: rolled back" state_is 1 rolled-back
check "an unsent rule after a restore: the message counts it" grep -q 'the rules that came back differ from .*: 0 sent rule(s) missing, 1 that were not sent; rolled back$' "$C/err"
check "an unsent rule after a restore: the old rules are live" live_is_old
newcase
restore_with long "$DROP"; touch "$C/knob/return-extra"
lsr long rollback 1
check "an unsent rule after a rollback: exit 1" rc_is 1
check "an unsent rule after a rollback: rollback-failed" state_is 1 rollback-failed
check "an unsent rule after a rollback: the message counts it" grep -q 'the rollback failed (0 of the old rules missing, 1 that were not sent)' "$C/err"

# ---- temporary rules: none is sent, the live ones end with the restore ----
TEMP_ALLOW='{"process":"/usr/bin/temp-a","action":"allow","remote-domains":"temp-a.example.com","lifetime":"untilQuit"}'
TEMP_DENY='{"process":"/usr/bin/temp-d","action":"deny","remote-domains":"temp-d.example.com","lifetime":"untilQuit"}'
TEMP_ASK='{"process":"/usr/bin/temp-k","action":"ask","remote-domains":"temp-k.example.com","lifetime":"untilQuit"}'
# addlive <rule>...: add rules to the case's live list
addlive() { local r; for r in "$@"; do $JQ --argjson x "$r" '.rules += [$x]' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"; done; }
NOTEMP='.rules | map(select(has("lifetime") | not))'
PERMANENT='.rules | map(del(.lifetime))'
filtering_is_old() { eq "$($JQ -cS ".rules | map(select(.action != \"suggestion\") | $STRIP) | sort" "$C/live.json")" "$($JQ -cS ".rules | map($STRIP) | sort" "$T/fx/live.json")"; }
no_lifetime_sent() { ! grep -q '"lifetime"' "$C/inputs"; }
for copy in fen herc; do
  newcase; addlive "$TEMP_ALLOW"; doexport; newrules '.rules'
  lsr "$copy" restore "$C/files/new.json" "$EXP"
  check "a rules file with a temporary rule ($copy): refused" rc_is 1
  check "a rules file with a temporary rule ($copy): the message has the count" grep -q '1 rule(s) in .* have a lifetime' "$C/err"
  if [ "$copy" = herc ]; then check "a rules file with a temporary rule (herc): the advice is to make it permanent, not to leave it out" sh -c "grep -q 'make each such allow permanent' '$C/err' && ! grep -q 'leave them out' '$C/err'"; fi
  check "a rules file with a temporary rule ($copy): no helper restore" eq "$(inputs_n)" 0
  check "a rules file with a temporary rule ($copy): no restore folder" no_restores
done

newcase; addlive "$TEMP_ALLOW" "$TEMP_DENY"; restore_with long "$NOTEMP"
check "live temporary rules: the restore is open" state_is 1 open
check "live temporary rules: the output counts the system user's rules and the ended ones" grep -qx 'rules of the system user in place: 2; temporary rules ended: 2; temporary allows now permanent: 0' "$C/out"
lsr long rollback 1
check "live temporary rules: rollback exits 0" rc_is 0
check "live temporary rules: the permanent rules are live again" filtering_is_old
check "live temporary rules: the rollback sent no temporary rule" no_lifetime_sent
check "live temporary rules: the rollback counts what it did not give back" grep -qx 'restore 1: rolled back; temporary rules not given back: 2; allows made permanent: 0' "$C/out"

newcase; addlive "$TEMP_ALLOW" "$TEMP_DENY"; restore_with fen "$NOTEMP"
check "live temporary rules, no confirm: the timer rolls it back" until_true 10 state_is 1 rolled-back
check "live temporary rules, no confirm: the timer file has the count" until_true 10 timer_is 1 "rolled back; temporary rules not given back: 2; allows made permanent: 0"
check "live temporary rules, no confirm: the permanent rules are live again" filtering_is_old

newcase
addlive '{"process":"/usr/bin/factory","action":"allow","owner":"system","origin":"factory"}' '{"process":"/usr/bin/sugg","action":"suggestion","owner":"system","origin":"osUpdate"}'
restore_with long "$ADD"
check "no temporary rule: the second line counts none, and neither a factory rule nor a suggestion of the system user" grep -qx 'rules of the system user in place: 2; temporary rules ended: 0; temporary allows now permanent: 0' "$C/out"
lsr long rollback 1
check "no temporary rule: the rollback's message has no counts" grep -qx 'restore 1: rolled back' "$C/out"

newcase; addlive '{"process":"/usr/bin/sugg","action":"suggestion","origin":"osUpdate","factoryHelpText":"text"}'
doexport; newrules '.rules'; touch "$C/knob/suggestion-change"
lsr long restore "$C/files/new.json" "$EXP"
check "a suggestion that changes in the restore: exit 0" rc_is 0
check "a suggestion that changes in the restore: the restore is open" state_is 1 open
lsr long rollback 1

# ---- the system user's rules are dropped (2026-12-20): caught, and both reasons are named ----
newcase; doexport; newrules "$ADD"; touch "$C/knob/drop-system"
lsr fen restore "$C/files/new.json" "$EXP"
check "dropped system rules: exit 1" rc_is 1
check "dropped system rules: state rollback-failed" state_is 1 rollback-failed
check "dropped system rules: the message keeps why the restore was undone, with counts" grep -q 'the rules that came back differ from .*: 1 sent rule(s) missing, 0 that were not sent; the rollback failed' "$C/err"
check "dropped system rules: and the rollback's own counts" grep -q 'the rollback failed (1 of the old rules missing, 0 that were not sent)' "$C/err"
check "dropped system rules: no counts of a rollback that did not hold" sh -c "! grep -q 'made permanent' '$C/err'"

# ---- a rule of a user the mapping lacks ----
for entry in 'a uid outside the user list|.uid = 502' 'a uid that is a string|.uid = "501"' 'an owner that is not the system user|.owner = "other"'; do
  newcase; doexport; newrules ".rules + [{\"process\":\"/usr/bin/added\",\"action\":\"allow\"} | ${entry#*|}]"
  lsr fen restore "$C/files/new.json" "$EXP"
  check "a new rule with ${entry%%|*}: refused" rc_is 1
  check "a new rule with ${entry%%|*}: the message has the count" grep -q "1 new rule(s) and 0 live rule(s) belong to a user" "$C/err"
  check "a new rule with ${entry%%|*}: no helper restore, no restore folder" test "$(inputs_n)" = 0 -a -z "$(ls -A "$CST/restores" 2>/dev/null)"
  newcase; addlive "$($JQ -nc "{\"process\":\"/usr/bin/live\",\"action\":\"allow\"} | ${entry#*|}")"; doexport; newrules "$DROP | map(select(.process != \"/usr/bin/live\"))"
  lsr fen restore "$C/files/new.json" "$EXP"
  check "a live rule with ${entry%%|*}: refused, since a rollback could not send it" rc_is 1
  check "a live rule with ${entry%%|*}: the message counts it once" grep -q "0 new rule(s) and 1 live rule(s) belong to a user" "$C/err"
  check "a live rule with ${entry%%|*}: no helper restore" eq "$(inputs_n)" 0
  check "a live rule with ${entry%%|*}: no restore folder" no_restores
done
OWNER_TEST='((has("owner") | not) or .owner == "system")'
rc=0; C="$T"
check "owners: the helper has the test the command's cases follow" grep -qF "$OWNER_TEST" "$ROOT_HELPER"
check "owners: the helper maps user 0 and the listed users" grep -qF "def mapped: [0] + [.users[].uid] | unique;" "$ROOT_HELPER"

# ---- hercules and temporary rules ----
for entry in "deny|$TEMP_DENY" "ask|$TEMP_ASK"; do
  newcase; addlive "${entry#*|}"; doexport; newrules "$NOTEMP + [{\"process\":\"/usr/bin/added\",\"action\":\"allow\"}]"
  lsr herc restore "$C/files/new.json" "$EXP"
  check "hercules, a live temporary ${entry%%|*}: every restore is refused" rc_is 1
  check "hercules, a live temporary ${entry%%|*}: the message has the count" grep -q '1 temporary rule(s) that are not allow rules are live' "$C/err"
  check "hercules, a live temporary ${entry%%|*}: no helper restore" eq "$(inputs_n)" 0
  check "hercules, a live temporary ${entry%%|*}: no restore folder" no_restores
done
newcase; addlive "$TEMP_ALLOW"; doexport; newrules "$NOTEMP"
lsr herc restore "$C/files/new.json" "$EXP"
check "hercules, a live temporary allow left out: refused (additions only)" rc_is 1
check "hercules, a live temporary allow left out: no helper restore" eq "$(inputs_n)" 0
check "hercules, a live temporary allow left out: no restore folder" no_restores
temp_allow_is_permanent() { [ "$($JQ -c '[.rules[] | select(.process == "/usr/bin/temp-a") | {action, lifetime}]' "$C/live.json")" = '[{"action":"allow","lifetime":null}]' ]; }
newcase; addlive "$TEMP_ALLOW"; doexport; newrules "$PERMANENT"
lsr hercslow restore "$C/files/new.json" "$EXP"
check "hercules, a live temporary allow sent as permanent: accepted" rc_is 0
check "hercules, a live temporary allow sent as permanent: the output counts it" grep -qx 'rules of the system user in place: 2; temporary rules ended: 0; temporary allows now permanent: 1' "$C/out"
lsr hercslow rollback 1
check "hercules rollback: exit 0" rc_is 0
check "hercules rollback: no temporary rule was sent" no_lifetime_sent
check "hercules rollback: the allow is live as a permanent one" temp_allow_is_permanent
check "hercules rollback: the message says one allow was made permanent" grep -qx 'restore 1: rolled back; temporary rules not given back: 0; allows made permanent: 1' "$C/out"
newcase; addlive "$TEMP_ALLOW"; doexport; newrules "$PERMANENT"
lsr hercslow restore "$C/files/new.json" "$EXP"; touch "$C/knob/refuse"
lsr hercslow rollback 1
check "hercules rollback the helper refuses: rollback-failed" state_is 1 rollback-failed
check "hercules rollback the helper refuses: no count of allows made permanent" sh -c "! grep -q 'made permanent' '$C/err' '$C/out'"
newcase; addlive "$TEMP_ALLOW"; doexport; newrules "$PERMANENT"
lsr hercslow restore "$C/files/new.json" "$EXP"; rm -f "$C/stub.restored"; touch "$C/knob/export-hang-after"
runb 30 hercslow rollback 1
check "hercules rollback that cannot be read back: it says so" grep -q 'rolled back, but the rules could not be read back to check' "$C/err"
check "hercules rollback that cannot be read back: no count of allows made permanent" sh -c "! grep -q 'made permanent' '$C/err' '$C/out'"

# ---- a restore saved before temporary rules were kept out of the old rules ----
# legacy <deadline-offset> <old rule>...: restore 1, open, whose old-rules.json is the fixture's rules and these
legacy() {
  local offset=$1 r; shift
  mkdir -p "$CST/restores/1" && chmod 700 "$CST" "$CST/restores" "$CST/restores/1"
  $JQ -c .rules "$T/fx/live.json" > "$CST/restores/1/old-rules.json"
  for r in "$@"; do $JQ -c --argjson x "$r" '. + [$x]' "$CST/restores/1/old-rules.json" > "$C/old.new" && mv "$C/old.new" "$CST/restores/1/old-rules.json"; done
  "$PY" -c "import json,sys,time; json.dump({'state':'open','deadline':time.time()+$offset}, open(sys.argv[1],'w'))" "$CST/restores/1/state.json"
  chmod 600 "$CST/restores/1/"*
  addlive '{"process":"/usr/bin/added","action":"allow"}'
}
newcase; legacy 60 "$TEMP_ALLOW" "$TEMP_DENY"
lsr fen rollback 1
check "saved temporary rules, fenrir: rollback exits 0" rc_is 0
check "saved temporary rules, fenrir: neither was sent" no_lifetime_sent
check "saved temporary rules, fenrir: the permanent rules are live" filtering_is_old
check "saved temporary rules, fenrir: the message counts two" grep -qx 'restore 1: rolled back; temporary rules not given back: 2; allows made permanent: 0' "$C/out"
newcase; legacy 60
lsr fen rollback 1
check "saved rules without a temporary one: rollback exits 0" rc_is 0
check "saved rules without a temporary one: the saved bytes are sent as they are (compact here)" cmp -s "$C/in.tmp" "$CST/restores/1/old-rules.json"
newcase; legacy -1 "$TEMP_ALLOW" "$TEMP_DENY"
runb 30 fen _timer 1 1
check "saved temporary rules, fenrir timer: rolled back" state_is 1 rolled-back
check "saved temporary rules, fenrir timer: the timer file counts two" timer_is 1 "rolled back; temporary rules not given back: 2; allows made permanent: 0"
check "saved temporary rules, fenrir timer: neither was sent" no_lifetime_sent
newcase; legacy 60 "$TEMP_ALLOW"
lsr herc rollback 1
check "a saved temporary allow, hercules: rollback exits 0" rc_is 0
check "a saved temporary allow, hercules: it is live as a permanent one" temp_allow_is_permanent
check "a saved temporary allow, hercules: the message counts it" grep -qx 'restore 1: rolled back; temporary rules not given back: 0; allows made permanent: 1' "$C/out"
newcase; legacy 60 "$TEMP_ALLOW" "$TEMP_DENY"
lsr herc rollback 1
check "a saved temporary deny, hercules: rollback exits 1" rc_is 1
check "a saved temporary deny, hercules: no helper restore" eq "$(inputs_n)" 0
check "a saved temporary deny, hercules: rollback-failed, not rolled-back" state_is 1 rollback-failed
check "a saved temporary deny, hercules: the message has the count" grep -q 'the rollback failed (1 saved temporary rule(s) that are not allow rules' "$C/err"
check "a saved temporary deny, hercules: no count of allows made permanent" sh -c "! grep -q 'made permanent' '$C/err' '$C/out'"
# biglegacy rules|text|numbers [<how many rules>]: restore 1, open, whose compact old-rules.json is 10 bytes under
# the size limit and holds one temporary allow; the rest is small rules, as many as fit (any spacing added would pass
# the limit), one rule with a long text that is not ASCII (escaped, it would pass the limit), or one rule with
# numbers written shorter than Python writes them (sent, they do pass the limit)
biglegacy() {
  legacy 60
  "$PY" - "$CST/restores/1/old-rules.json" "$1" "${2:-0}" <<'PYEOF'
import sys
limit = 20971520 - 10
head = b'[{"process":"/usr/bin/temp-a","action":"allow","lifetime":"untilQuit"}'
if sys.argv[2] == "rules":
    rule = b',{"process":"/usr/bin/p","action":"allow"}'
    body = head + rule * (int(sys.argv[3]) or (limit - len(head) - 60) // len(rule))
    body += b',{"process":"/usr/bin/p","action":"allow","notes":"' + b"x" * (limit - len(body) - 54) + b'"}]'
elif sys.argv[2] == "text":
    body = head + b',{"process":"/usr/bin/big","action":"allow","notes":"'
    body += bytes([0xc3, 0xa9]) * ((limit - len(body) - 3) // 2)
    body += b"x" * (limit - len(body) - 3) + b'"}]'
else:
    body = head + b',{"process":"/usr/bin/big","action":"allow","n":[1e3'
    body += b",1e3" * ((limit - len(body) - 60) // 4)
    body += b'],"notes":"' + b"x" * (limit - len(body) - 14) + b'"}]'
assert len(body) == limit, len(body)
open(sys.argv[1], "wb").write(body)
PYEOF
}
newcase; biglegacy rules 100000
lsr herc rollback 1
check "100,000 saved rules in a list near the size limit: rollback exits 0 within 30 s" rc_is 0
check "100,000 saved rules in a list near the size limit: what is sent is within the limit" test "$(wc -c < "$C/in.tmp" | tr -d ' ')" -le 20971520
newcase; biglegacy rules
lsr_long herc rollback 1 # 487,000 rules take it 12 s
check "saved rules near the size limit, one temporary allow: rollback exits 0" rc_is 0
check "saved rules near the size limit, one temporary allow: what is sent is within the limit" test "$(wc -c < "$C/in.tmp" | tr -d ' ')" -le 20971520
newcase; biglegacy text
lsr herc rollback 1
check "saved rules near the size limit with text that is not ASCII: rollback exits 0" rc_is 0
check "saved rules near the size limit with text that is not ASCII: what is sent is within the limit" test "$(wc -c < "$C/in.tmp" | tr -d ' ')" -le 20971520
newcase; biglegacy numbers
lsr herc rollback 1
check "saved rules that would pass the size limit when sent: rollback-failed" state_is 1 rollback-failed
check "saved rules that would pass the size limit when sent: no helper restore" eq "$(inputs_n)" 0
check "saved rules that would pass the size limit when sent: the message says so" grep -q 'the rollback failed (the rules to send are over the size limit' "$C/err"
newcase; legacy -1 "$TEMP_ALLOW" "$TEMP_DENY"
runb 30 herc _timer 1 1
check "a saved temporary deny, hercules timer: rollback-failed" state_is 1 rollback-failed
check "a saved temporary deny, hercules timer: the timer file has the count" timer_is 1 "rollback failed: 1 saved temporary rule(s) that are not allow rules cannot be given back on this Mac"
check "a saved temporary deny, hercules timer: no helper restore" eq "$(inputs_n)" 0

# ---- a hanging export ----
newcase
touch "$C/knob/export-hang"
runb 30 slow export
check "hanging export: exit 1 within 30 s" rc_is 1
check "hanging export: it says the helper was stopped" grep -q "the helper's export was stopped after 2 seconds" "$C/err"

# ---- the state folder is the account's own, whatever the caller's environment says ----
newcase
( HOME="$C/elsewhere" XDG_STATE_HOME="$C/elsewhere" LS_PW_HOME="$C/home" LS_CASE="$C" "$T/cmd-home" export >"$C/out" 2>"$C/err" </dev/null ); rc=$?
check "the account's home: export exits 0" rc_is 0
check "the account's home: the export is in its .local/state" eq "$(dirname "$(cat "$C/out")")" "$C/home/.local/state/little-snitch"
check "the account's home: nothing was made where HOME and XDG_STATE_HOME point" sh -c "! ls -A '$C/elsewhere' | grep -q ."

# ---- a rollback whose helper is stopped can be run again ----
newcase
restore_with slow "$DROP"
touch "$C/knob/hang"
runb 30 slow rollback 1
check "stopped rollback: exit 1" rc_is 1
check "stopped rollback: it says the helper was stopped" grep -q "the helper's rollback was stopped after 2 seconds" "$C/err"
check "stopped rollback: it names the next step" grep -q 'little-snitch-rules rollback 1' "$C/err"
check "stopped rollback: state rolling-back" state_is 1 rolling-back
lsr slow rollback 1
check "stopped rollback: the second one exits 0" rc_is 0
check "stopped rollback: state rolled-back" state_is 1 rolled-back
check "stopped rollback: the old rules are live" live_is_old

# ---- a rollback the helper took but that could not be read back is never sent again ----
newcase
restore_with slow "$DROP"
rm -f "$C/stub.restored"; touch "$C/knob/export-hang-after"
runb 30 slow rollback 1
check "unchecked rollback: exit 1" rc_is 1
check "unchecked rollback: it says the rules could not be checked" grep -q 'rolled back, but the rules could not be read back to check' "$C/err"
check "unchecked rollback: state rolled-back" state_is 1 rolled-back
before=$(inputs_n)
lsr slow rollback 1
check "unchecked rollback: a second rollback is refused" rc_is 1
check "unchecked rollback: nothing more was sent" eq "$(inputs_n)" "$before"

# ---- the export after a restore is stopped: the reason is named, the restore rolled back ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/export-hang-after"
runb 30 slow restore "$C/files/new.json" "$EXP"
check "stopped check: exit 1" rc_is 1
check "stopped check: it says the export was stopped" grep -q "the helper's export was stopped after 2 seconds" "$C/err"
check "stopped check: state rolled-back" state_is 1 rolled-back
check "stopped check: the old rules are live" live_is_old

# ---- a hanging restore ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/hang"
runb 30 slow restore "$C/files/new.json" "$EXP"
check "hanging restore: exit 1 within 30 s" rc_is 1
check "hanging restore: it says the helper was stopped" grep -q "the helper's restore was stopped after 2 seconds" "$C/err"
check "hanging restore: the stub ran" test -s "$C/hang.pid"
check "hanging restore: the stub process is gone" sh -c "! kill -0 $(tail -n 1 "$C/hang.pid") 2>/dev/null"
check "hanging restore: the rollback ran" last_input_is_old
check "hanging restore: state rolled-back" state_is 1 rolled-back
check "hanging restore: the old rules are live" live_is_old
lsr slow export
check "hanging restore: the lock is free" rc_is 0

# ---- a stuck restore ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/hang-ignore"
runb 30 slow restore "$C/files/new.json" "$EXP"
check "stuck restore: exit 1 within 30 s" rc_is 1
check "stuck restore: the message says rollback" grep -q 'rollback 1' "$C/err"
check "stuck restore: no rollback call" eq "$(inputs_n)" 1
check "stuck restore: state stuck" state_is 1 stuck
check "stuck restore: the stub ran" test -s "$C/hang.pid"
check "stuck restore: the stub process was killed" sh -c "! kill -0 $(tail -n 1 "$C/hang.pid") 2>/dev/null"
lsr slow export
check "stuck restore: the lock is free" rc_is 0
EXP2=$(cat "$C/out")
lsr slow restore "$C/files/new.json" "$EXP2"
check "stuck restore: a second restore is refused" rc_is 1
check "stuck restore: it names the stuck number" grep -q 'restore 1' "$C/err"
check "stuck restore: the timer writes 'not open'" until_true 10 timer_is 1 "not open"
sleep 2.5
check "stuck restore: the timer called nothing" eq "$(inputs_n)" 1
set_deadline 1 60
cp "$CST/restores/1/state.json" "$C/state.before"
lsr slow confirm 1
check "stuck restore: confirm is refused, also before its deadline" rc_is 1
check "stuck restore: still stuck" state_is 1 stuck
check "stuck restore: its state file is unchanged" cmp -s "$C/state.before" "$CST/restores/1/state.json"
lsr slow rollback 1
check "stuck restore: rollback exits 0" rc_is 0
check "stuck restore: state rolled-back" state_is 1 rolled-back
check "stuck restore: the old rules are live" live_is_old
section_end; fi

if section; then
# ---- a helper that cannot be signalled ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/hang"
runb 30 nosig restore "$C/files/new.json" "$EXP"
check "unsignalled restore: exit 1 within 30 s" rc_is 1
check "unsignalled restore: the message says rollback" grep -q 'rollback 1' "$C/err"
check "unsignalled restore: state stuck" state_is 1 stuck
check "unsignalled restore: no rollback call beside the running helper" eq "$(inputs_n)" 1
lsr nosig confirm 1
check "unsignalled restore: confirm is refused" rc_is 1
lsr nosig rollback 1
check "unsignalled restore: rollback is refused while the helper still runs" rc_is 1
check "unsignalled restore: no second helper call beside it" eq "$(inputs_n)" 1
check "unsignalled restore: rollback exits 0 once the helper has ended" until_true 40 sh -c "HOME='$C/home' XDG_STATE_HOME='$C/state' LS_CASE='$C' '$T/cmd-nosig' rollback 1 >/dev/null 2>&1"
check "unsignalled restore: the old rules are live" live_is_old

newcase
restore_with nosig "$DROP"
check "unsignalled timer rollback: restore exits 0" rc_is 0
touch "$C/knob/hang"
check "unsignalled timer rollback: the timer writes 'rollback stuck'" until_true 25 timer_is 1 "rollback stuck"
check "unsignalled timer rollback: state stuck" state_is 1 stuck
lsr nosig confirm 1
check "unsignalled timer rollback: confirm is refused" rc_is 1

newcase
doexport; newrules "$DROP"; touch "$C/knob/hang"
PIPED=$SECONDS
( HOME="$C/home" XDG_STATE_HOME="$C/state" LS_CASE="$C" "$T/cmd-nosig" restore "$C/files/new.json" "$EXP" 2>&1 </dev/null | cat > "$C/piped" )
PIPED=$((SECONDS - PIPED)); rc=0
check "unsignalled restore: the caller's pipe closes while the helper still runs (${PIPED}s)" test "$PIPED" -lt 15
check "unsignalled restore: the piped output says rollback" grep -q 'rollback 1' "$C/piped"

# ---- a state file the timer cannot read for a moment ----
newcase
restore_with mid "$DROP"
check "unreadable state: restore exits 0" rc_is 0
chmod 000 "$CST/restores/1/state.json"; sleep 2.5; chmod 600 "$CST/restores/1/state.json"
check "unreadable state: the timer still rolls back at the deadline" until_true 15 state_is 1 rolled-back
check "unreadable state: the timer writes 'rolled back'" until_true 5 timer_is 1 "rolled back"
check "unreadable state: the old rules are live" live_is_old

# ---- a state file that is missing for a moment ----
newcase
restore_with long "$DROP"
check "missing state: restore 1 exits 0" rc_is 0
mv "$CST/restores/1/state.json" "$C/state.aside"
doexport
lsr long restore "$C/files/new.json" "$EXP"
check "missing state: a second restore is refused" rc_is 1
check "missing state: no second helper restore" eq "$(inputs_n)" 1
check "missing state: no second restore folder" test ! -e "$CST/restores/2"
mv "$C/state.aside" "$CST/restores/1/state.json"
lsr long rollback 1
check "missing state: restore 1 still rolls back once its state is back" rc_is 0

# ---- a state file the timer cannot update while its rollback is stuck ----
newcase
restore_with nosig "$DROP"
check "stuck and unwritable: restore exits 0" rc_is 0
touch "$C/knob/hang"
sleep 6; chmod 000 "$CST/restores/1/state.json"; sleep 10; chmod 600 "$CST/restores/1/state.json"
check "stuck and unwritable: the timer writes 'rollback stuck'" until_true 40 timer_is 1 "rollback stuck"
check "stuck and unwritable: the state did not become rollback-failed" sh -c "! grep -q rollback-failed '$CST/restores/1/state.json'"
doexport
lsr nosig restore "$C/files/new.json" "$EXP"
check "stuck and unwritable: a new restore is refused" rc_is 1
check "stuck and unwritable: rollback exits 0 once the helper has ended" until_true 40 sh -c "HOME='$C/home' XDG_STATE_HOME='$C/state' LS_CASE='$C' '$T/cmd-nosig' rollback 1 >/dev/null 2>&1"
check "stuck and unwritable: the old rules are live" live_is_old

# ---- a state that cannot be written after a helper call stays the cautious one ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/hang"
LS_FAIL_STATE_WRITE=stuck runb 30 nosig restore "$C/files/new.json" "$EXP"
check "unwritten stuck state: restore exits 1 within 30 s" rc_is 1
check "unwritten stuck state: the state is still restoring" state_is 1 restoring
check "unwritten stuck state: no temporary file is left" sh -c "! ls '$CST/restores/1' | grep -q tmp"
LS_FAIL_STATE_WRITE=stuck lsr nosig rollback 1
check "unwritten stuck state: rollback is refused while the helper runs" rc_is 1
doexport
lsr nosig restore "$C/files/new.json" "$EXP"
check "unwritten stuck state: a new restore is refused" rc_is 1
check "unwritten stuck state: the timer starts no helper beside it" until_true 20 timer_is 1 "rollback stuck"
check "unwritten stuck state: still one helper restore" eq "$(inputs_n)" 1
until_true 40 sh -c "! kill -0 $(tail -n 1 "$C/hang.pid") 2>/dev/null"
set_deadline 1 60
lsr nosig confirm 1
check "unwritten stuck state: once the helper has ended, with time left, confirm is still refused" rc_is 1
check "unwritten stuck state: it is not confirmed" sh -c "! grep -q confirmed '$CST/restores/1/state.json'"
lsr nosig rollback 1
check "unwritten stuck state: rollback exits 0 once the helper has ended" rc_is 0
check "unwritten stuck state: state rolled-back" state_is 1 rolled-back
check "unwritten stuck state: the old rules are live" live_is_old
section_end; fi

if section; then
# ---- a restore whose check passed but whose open state cannot be written ----
newcase
doexport; newrules "$DROP"
LS_FAIL_STATE_WRITE=open lsr nosig restore "$C/files/new.json" "$EXP"
check "unverified restore: a restore whose open state cannot be written exits 1" rc_is 1
check "unverified restore: it says it cannot be confirmed" grep -q 'cannot be confirmed' "$C/err"
set_deadline 1 60
lsr nosig confirm 1
check "unverified restore: confirm is refused" rc_is 1
set_deadline 1 0
check "unverified restore: the timer rolls it back" until_true 20 state_is 1 rolled-back
check "unverified restore: the old rules are live" live_is_old

# ---- a rollback whose outcome cannot be written is not repeated by the timer ----
newcase
restore_with nosig "$DROP"
check "unwritten rollback: restore exits 0" rc_is 0
LS_FAIL_STATE_WRITE=rolled-back lsr nosig rollback 1
check "unwritten rollback: rollback exits 1" rc_is 1
check "unwritten rollback: it says to run rollback again" grep -q 'rolled back, but .*rollback 1 again' "$C/err"
check "unwritten rollback: the state is rolling-back" state_is 1 rolling-back
check "unwritten rollback: the old rules are live" live_is_old
$JQ "$ADD | {rules: .}" "$C/live.json" > "$C/added.json" && $JQ --slurpfile a "$C/added.json" '.rules = $a[0].rules' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
check "unwritten rollback: the timer leaves it alone" until_true 20 timer_is 1 "not open"
sleep 5
check "unwritten rollback: no second rollback after the deadline" eq "$(inputs_n)" 2
check "unwritten rollback: a rule made since is still live" $JQ -e '[.rules[] | select(.process == "/usr/bin/added")] | length == 1' "$C/live.json"
lsr nosig rollback 1
check "unwritten rollback: rollback again exits 0" rc_is 0

# ---- a timer that cannot write "rolling-back" sends nothing ----
newcase
doexport; newrules "$DROP"
LS_FAIL_STATE_WRITE=rolling-back lsr nosig restore "$C/files/new.json" "$EXP"
check "unwritten intent: restore exits 0" rc_is 0
check "unwritten intent: the timer gives up after its second period" until_true 30 timer_is 1 "state unwritable"
check "unwritten intent: it sent nothing" eq "$(inputs_n)" 1
check "unwritten intent: the restore is still open" state_is 1 open
lsr nosig rollback 1
check "unwritten intent: rollback exits 0" rc_is 0

# ---- a stuck export ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/export-hang-ignore-first"
runb 30 slow restore "$C/files/new.json" "$EXP"
check "stuck export at the start: exit 1" rc_is 1
check "stuck export at the start: no restore folder" no_restores
check "stuck export at the start: nothing restored" eq "$(inputs_n)" 0
lsr slow restore "$C/files/new.json" "$EXP"
check "stuck export at the start: a following restore is not blocked" rc_is 0
lsr slow rollback 1

newcase
doexport; newrules "$DROP"; touch "$C/knob/export-hang-ignore-after"
runb 30 slow restore "$C/files/new.json" "$EXP"
check "stuck export after the restore: exit 1" rc_is 1
check "stuck export after the restore: the rollback ran" last_input_is_old
check "stuck export after the restore: state rolled-back" state_is 1 rolled-back
check "stuck export after the restore: the old rules are live" live_is_old

# ---- a second restore while one is open ----
newcase
doexport; newrules "$DROP"
lsr long restore "$C/files/new.json" "$EXP"
lsr long restore "$C/files/new.json" "$EXP"
check "second restore: refused while one is open" rc_is 1
check "second restore: names the open number" grep -q 'restore 1' "$C/err"
check "second restore: no second helper restore" eq "$(inputs_n)" 1
lsr long rollback 1

# ---- an old timer and an old confirm ----
newcase
doexport; newrules "$DROP"
lsr long restore "$C/files/new.json" "$EXP"
check "old timer: restore 1 exits 0" rc_is 0
doexport
lsr long restore "$C/files/new.json" "$EXP"
check "old timer: restore 2 is refused while 1 is open" rc_is 1
lsr long rollback 1
check "old timer: rollback 1 exits 0" rc_is 0
doexport; newrules "$DROP"
lsr fen restore "$C/files/new.json" "$EXP"
check "old timer: restore 2 exits 0" rc_is 0
check "old timer: restore 2 is number 2" state_is 2 open
OD=$($JQ .deadline "$CST/restores/2/state.json")
set_deadline 2 60
check "old timer: restore 1's own timer has exited" until_true 10 test -f "$CST/restores/1/timer"
set_deadline 1 -60
rm -f "$CST/restores/1/timer"
before=$(inputs_n)
( HOME="$C/home" XDG_STATE_HOME="$C/state" LS_CASE="$C" "$T/cmd-fen" _timer 1 3 3>/dev/null >/dev/null 2>&1 )
check "old timer: _timer 1 writes 'not open'" timer_is 1 "not open"
check "old timer: _timer 1 called no helper restore" eq "$(inputs_n)" "$before"
check "old timer: restore 2's original deadline has passed" until_true 10 "$PY" -c "import sys,time;sys.exit(0 if time.time()>float(sys.argv[1])+1.5 else 1)" "$OD"
check "old timer: restore 2 is still open, its timer counting the moved deadline" state_is 2 open
check "old timer: restore 2's timer has not finished" test ! -e "$CST/restores/2/timer"
set_deadline 1 60
cp "$CST/restores/1/state.json" "$C/state.before"
lsr fen confirm 1
check "old confirm: confirm 1 is refused, also before its deadline" rc_is 1
check "old confirm: restore 1 stays rolled back, its state file unchanged" cmp -s "$C/state.before" "$CST/restores/1/state.json"
check "old confirm: restore 1 is rolled-back" state_is 1 rolled-back
check "old confirm: restore 2 is still open" state_is 2 open
check "old confirm: its rules are live" live_is_file "$C/files/new.json"
lsr fen rollback 2
check "old timer: rollback 2 exits 0" rc_is 0
check "old timer: restore 2's timer says 'not open'" until_true 10 timer_is 2 "not open"

# ---- a failing automatic rollback ----
newcase
restore_with fen "$DROP"; touch "$C/knob/fail"
check "failing rollback: the state becomes rollback-failed" until_true 10 state_is 1 rollback-failed
check "failing rollback: the timer file says 'rollback failed', and why" until_true 10 timer_is 1 "rollback failed: the helper's rollback failed (exit 70)"
lsr fen rollback 1
check "failing rollback: rollback 1 is refused (not open or stuck)" rc_is 1
restore_with fen "$ADD"
check "failing rollback: it does not block a new restore" rc_is 0
check "failing rollback: the next restore is number 2" state_is 2 open
lsr fen rollback 2

# ---- a stuck automatic rollback ----
newcase
restore_with slow "$DROP"; touch "$C/knob/hang-ignore"
check "stuck rollback: the state becomes stuck" until_true 20 state_is 1 stuck
check "stuck rollback: the timer file says 'rollback stuck'" until_true 10 timer_is 1 "rollback stuck"
lsr slow restore "$C/files/new.json" "$EXP"
check "stuck rollback: a second restore is refused" rc_is 1
check "stuck rollback: it names the number" grep -q 'restore 1' "$C/err"
lsr slow rollback 1
check "stuck rollback: rollback 1 succeeds" rc_is 0
check "stuck rollback: state rolled-back" state_is 1 rolled-back
check "stuck rollback: the old rules are live" live_is_old

# ---- the timer does not start ----
newcase
doexport; newrules "$DROP"
lsr notimer restore "$C/files/new.json" "$EXP"
check "timer not ready: exit 1" rc_is 1
check "timer not ready: the helper's restore was never called" eq "$(inputs_n)" 0
check "timer not ready: state refused" state_is 1 refused
lsr fen restore "$C/files/new.json" "$EXP"
check "timer not ready: a following restore is not blocked" rc_is 0
check "timer not ready: the next restore is number 2" state_is 2 open
lsr fen rollback 2

# ---- the deadline ----
for offset in 0 -5; do
  newcase
  restore_with fen "$DROP"
  set_deadline 1 "$offset"
  lsr fen confirm 1
  check "deadline ($offset s): confirm is refused" rc_is 1
  check "deadline ($offset s): it was not confirmed" sh -c "! $JQ -e '.state == \"confirmed\"' '$CST/restores/1/state.json' >/dev/null"
done

# at the deadline itself, with the clock held there and the real timer a minute away
newcase
restore_with nosig "$DROP"
AT=$(($(date +%s) + 60))
$JQ --argjson d "$AT" '.deadline = $d' "$CST/restores/1/state.json" > "$CST/restores/1/state.tmp" && mv "$CST/restores/1/state.tmp" "$CST/restores/1/state.json"
LS_TIME=$AT lsr nosig confirm 1
check "deadline (exactly): confirm is refused" rc_is 1
check "deadline (exactly): the restore is still open" state_is 1 open
LS_TIME=$((AT - 1)) lsr nosig confirm 1
check "deadline (one second before): confirm exits 0" rc_is 0
check "deadline (one second before): confirmed" state_is 1 confirmed

# ---- a helper refusal whose state cannot be written leaves no timer behind ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/refuse"
LS_FAIL_STATE_WRITE=refused lsr nosig restore "$C/files/new.json" "$EXP"
check "unwritten refusal: restore exits 1" rc_is 1
check "unwritten refusal: it says nothing was restored" grep -q 'nothing was restored' "$C/err"
$JQ "$ADD | {rules: .}" "$C/live.json" > "$C/added.json" && $JQ --slurpfile a "$C/added.json" '.rules = $a[0].rules' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
sleep 7
check "unwritten refusal: no rollback after the deadline" eq "$(inputs_n)" 1
check "unwritten refusal: a rule made since is still live" $JQ -e '[.rules[] | select(.process == "/usr/bin/added")] | length == 1' "$C/live.json"
# the known limit: the restore still blocks the next one, and only a rollback ends it
lsr nosig restore "$C/files/new.json" "$EXP"
check "unwritten refusal: the next restore is refused" rc_is 1
check "unwritten refusal: it names the rollback" grep -q 'restore 1 is restoring; confirm or roll it back first' "$C/err"
lsr nosig rollback 1
check "unwritten refusal: rollback 1 ends it" state_is 1 rolled-back

# ---- a gate that cannot be created: nothing is restored and no timer is left behind ----
newcase
doexport; newrules "$DROP"
LS_FAIL_GATE=1 lsr nosig restore "$C/files/new.json" "$EXP"
check "no gate: restore exits 1" rc_is 1
check "no gate: it says nothing was restored" grep -q 'nothing was restored' "$C/err"
check "no gate: the restore is refused" state_is 1 refused
check "no gate: the helper restored nothing" eq "$(inputs_n)" 0
$JQ "$ADD | {rules: .}" "$C/live.json" > "$C/added.json" && $JQ --slurpfile a "$C/added.json" '.rules = $a[0].rules' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
sleep 7
check "no gate: no rollback after the deadline" eq "$(inputs_n)" 0
check "no gate: a rule made since is still live" $JQ -e '[.rules[] | select(.process == "/usr/bin/added")] | length == 1' "$C/live.json"

# ---- live rules that would not pass as input ----
newcase
$JQ '.rules[0].action = "xyz"' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
doexport
printf '[{"process":"/usr/bin/example","action":"allow"}]' > "$C/files/new.json"
lsr fen restore "$C/files/new.json" "$EXP"
check "unfit live rules: refused" rc_is 1
check "unfit live rules: nothing restored" eq "$(inputs_n)" 0
check "unfit live rules: no restore folder" no_restores

# a live number too large to be saved and restored again: the rollback could not put it back
newcase
sed -i '' 's|"action"|"lastUsed":1e400,"action"|' "$C/live.json"
doexport
printf '[{"process":"/usr/bin/example","action":"allow"}]' > "$C/files/new.json"
lsr fen restore "$C/files/new.json" "$EXP"
check "live number out of range: the export kept it" grep -q '1e400' "$EXP"
check "live number out of range: refused" rc_is 1
check "live number out of range: nothing restored" eq "$(inputs_n)" 0
check "live number out of range: no restore folder" no_restores
newcase
doexport
printf '[{"process":"/usr/bin/example","action":"allow","lastUsed":1e400}]' > "$C/files/new.json"
lsr fen restore "$C/files/new.json" "$EXP"
check "new number out of range: refused" rc_is 1
check "new number out of range: no restore folder" no_restores

# ---- a grown live list ----
newcase
restore_with long "$DROP"
"$PY" - "$C/live.json" "$LIMIT" <<'EOF'
import json, sys
cfg = json.load(open(sys.argv[1]))
rule = {"process": "/usr/bin/example", "action": "allow", "notes": "n" * 100}
cfg["rules"] = [dict(rule, id=i) for i in range(int(sys.argv[2]) // 140 + 1)]
json.dump(cfg, open(sys.argv[1], "w"))
EOF
check "grown live list: the fixture is over the limit" test "$(wc -c < "$C/live.json" | tr -d ' ')" -gt "$LIMIT"
lsr long rollback 1
check "grown live list: rollback exits 0" rc_is 0
check "grown live list: state rolled-back" state_is 1 rolled-back
check "grown live list: the old rules are live" live_is_old

# ---- helper refusal and failure ----
newcase
doexport; newrules "$DROP"; touch "$C/knob/refuse"
lsr fen restore "$C/files/new.json" "$EXP"
check "helper refusal: exit 1" rc_is 1
check "helper refusal: state refused" state_is 1 refused
check "helper refusal: one helper call, no rollback" eq "$(inputs_n)" 1
check "helper refusal: the old rules are live" live_is_old

newcase
doexport; newrules "$DROP"; touch "$C/knob/fail"
lsr fen restore "$C/files/new.json" "$EXP"
check "helper failure: exit 1" rc_is 1
check "helper failure: an immediate rollback, two calls" eq "$(inputs_n)" 2
check "helper failure: the second call holds the old rules" last_input_is_old
check "helper failure: state rolled-back" state_is 1 rolled-back

newcase
doexport; newrules "$DROP"; touch "$C/knob/export-fail"
lsr fen restore "$C/files/new.json" "$EXP"
check "export failure at the start: exit 1" rc_is 1
check "export failure at the start: no restore folder" no_restores
check "export failure at the start: nothing restored" eq "$(inputs_n)" 0

# ---- additions only (hercules copy) ----
herc_case() { # <expect: refuse|accept> <label> <filter>
  local expect=$1 label=$2 filter=$3
  newcase; doexport; newrules "$filter"
  lsr herc restore "$C/files/new.json" "$EXP"
  if [ "$expect" = refuse ]; then
    check "hercules refuses: $label" rc_is 1
    check "hercules refuses: $label: nothing restored" eq "$(inputs_n)" 0
    check "hercules refuses: $label: no restore folder" no_restores
  else
    check "hercules accepts: $label" rc_is 0
    lsr herc rollback 1
  fi
}
REFUSED=(
  "a missing live rule|.rules[1:]"
  "a changed live rule|.rules | (.[0][\"remote-domains\"] = \"x.example.com\")"
  "an allow made deny|.rules | (.[0].action = \"deny\")"
  "a deny made allow|.rules | (.[1].action = \"allow\")"
  "an added deny|.rules + [{\"process\":\"/usr/bin/added\",\"action\":\"deny\"}]"
  "an added ask|.rules + [{\"process\":\"/usr/bin/added\",\"action\":\"ask\"}]"
)
for entry in "${REFUSED[@]}"; do herc_case refuse "${entry%%|*}" "${entry#*|}"; done
herc_case accept "an added allow" "$ADD"
herc_case accept "usage dates changed" '.rules | (.[0] += {"lastUsed":1,"useCount":1})'
newcase; doexport; newrules '.rules[1:]'
lsr herc restore "$C/files/new.json" "$EXP"
check "hercules refusal names counts, not rules" grep -q '1 live rule' "$C/err"
for entry in "${REFUSED[@]}"; do
  newcase; doexport; newrules "${entry#*|}"
  lsr fen restore "$C/files/new.json" "$EXP"
  check "fenrir accepts what hercules refuses: ${entry%%|*}" rc_is 0
  lsr fen rollback 1
done

# ---- planted links ----
newcase
doexport; newrules "$DROP"
rmdir "$CST/restores"; ln -s "$C/elsewhere" "$CST/restores"
lsr fen restore "$C/files/new.json" "$EXP"
check "planted link: restores as a symlink is refused" rc_is 1
check "planted link: nothing written through restores" eq "$(ls -A "$C/elsewhere" | wc -l | tr -d ' ')" 0
check "planted link: nothing restored" eq "$(inputs_n)" 0

newcase
doexport; newrules "$DROP"
ln -s "$C/elsewhere" "$CST/restores/1"
lsr fen restore "$C/files/new.json" "$EXP"
check "planted link: restores/<n> as a symlink is refused" rc_is 1
check "planted link: nothing written through restores/<n>" eq "$(ls -A "$C/elsewhere" | wc -l | tr -d ' ')" 0
check "planted link: restores/<n>: nothing restored" eq "$(inputs_n)" 0

newcase
restore_with long "$DROP"
printf '{"state":"open","deadline":9999999999}' > "$C/target"; cp "$C/target" "$C/target.orig"
mv "$CST/restores/1/state.json" "$CST/restores/1/state.real"; ln -s "$C/target" "$CST/restores/1/state.json"
lsr long confirm 1
check "planted link: confirm with state.json a symlink is refused" rc_is 1
lsr long rollback 1
check "planted link: rollback with state.json a symlink is refused" rc_is 1
check "planted link: state.json: the target is untouched" cmp -s "$C/target" "$C/target.orig"
check "planted link: state.json: no helper call after the restore" eq "$(inputs_n)" 1
rm -f "$CST/restores/1/state.json"; mv "$CST/restores/1/state.real" "$CST/restores/1/state.json"
cp "$CST/restores/1/old-rules.json" "$C/target"; cp "$C/target" "$C/target.orig"
mv "$CST/restores/1/old-rules.json" "$CST/restores/1/old.real"; ln -s "$C/target" "$CST/restores/1/old-rules.json"
lsr long rollback 1
check "planted link: rollback with old-rules.json a symlink is refused" rc_is 1
check "planted link: old-rules.json: the target is untouched" cmp -s "$C/target" "$C/target.orig"
check "planted link: old-rules.json: no helper call after the restore" eq "$(inputs_n)" 1
rm -f "$CST/restores/1/old-rules.json"; mv "$CST/restores/1/old.real" "$CST/restores/1/old-rules.json"
lsr long rollback 1
check "planted link: with the links removed, rollback works" rc_is 0

newcase
doexport; newrules "$DROP"
: > "$C/target"; rm -f "$CST/lock"; ln -s "$C/target" "$CST/lock"
for w in "export" "restore $C/files/new.json $EXP" "confirm 1" "rollback 1"; do
  # shellcheck disable=SC2086
  runb 5 fen $w
  check "planted link: lock a symlink, '${w%% *}' refused" rc_is 1
done
check "planted link: nothing written through the lock" test ! -s "$C/target"
check "planted link: lock: nothing restored" eq "$(inputs_n)" 0
rm -f "$CST/lock"; mkfifo "$CST/lock"
for w in "export" "restore $C/files/new.json $EXP" "confirm 1" "rollback 1"; do
  # shellcheck disable=SC2086
  runb 5 fen $w
  check "planted link: lock a FIFO, '${w%% *}' refused without hanging" rc_is 1
done

# ---- a held lock ----
newcase
restore_with long "$DROP"
"$PY" -c '
import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDWR)
fcntl.flock(fd, fcntl.LOCK_EX)
print("held", flush=True)
time.sleep(2)
' "$CST/lock" > "$C/holder" &
HOLDER=$!
check "held lock: the holder has the lock" until_true 10 grep -q held "$C/holder"
( HOME="$C/home" XDG_STATE_HOME="$C/state" LS_CASE="$C" exec "$T/cmd-long" confirm 1 >"$C/out" 2>"$C/err" </dev/null ) &
CONF=$!
sleep 0.7
check "held lock: confirm waits while the lock is held" kill -0 "$CONF"
check "held lock: it has not confirmed yet" state_is 1 open
check "held lock: confirm finishes once the lock is released" until_true 10 state_is 1 confirmed
wait "$CONF"; rc=$?
check "held lock: confirm exits 0" rc_is 0
wait "$HOLDER" 2>/dev/null

# ---- settings ----
newcase
doexport; newrules "$ADD"; touch "$C/knob/settings-change"
lsr fen restore "$C/files/new.json" "$EXP"
check "settings: restore exits 0" rc_is 0
check "settings: the output names the changed setting" grep -q 'settings changed: .*globalDefaults\.x' "$C/out"
check "settings: no value in the output" sh -c "! grep -q SENTINEL-SETTING-VALUE '$C/out' '$C/err'"
lsr fen rollback 1

# ---- the root helper and the command accept the same rule actions ----
CMD_ACTIONS=$(grep '^RULE_ACTIONS = ' "$CMD" | grep -o '"[a-z]*"' | tr -d '"' | sort | tr '\n' ' ')
HELPER_ACTIONS=$(sed -n 's/.*def rules_ok:.*IN(\([^)]*\)).*/\1/p' "$ROOT_HELPER" | tr ',' '\n' | tr -d '" ' | sort | tr '\n' ' ')
rc=0; C="$T"
check "rule actions: the command names some" test -n "$CMD_ACTIONS"
check "rule actions: the helper names the same ones (command: $CMD_ACTIONS; helper: $HELPER_ACTIONS)" eq "$CMD_ACTIONS" "$HELPER_ACTIONS"

newcase
$JQ '.topflag = 1' "$C/live.json" > "$C/live.new" && mv "$C/live.new" "$C/live.json"
doexport; newrules "$ADD"; touch "$C/knob/settings-type"
lsr long restore "$C/files/new.json" "$EXP"
check "settings: a number that became a boolean is named, nested" grep -q 'settings changed: .*globalDefaults\.x' "$C/out"
check "settings: and at the top level" grep -q 'settings changed: .*topflag' "$C/out"
lsr long rollback 1
section_end; fi
sections_done

# ---- no rule text in any message ----
check "no message quoted a rule's text" sh -c "! grep -q 'SENTINEL-RULE-TEXT\|SENTINEL-SETTING-VALUE' '$T/alloutput'"

# ---- nothing left running ----
check "no timer or stub process is left running" wait_idle
pkill -9 -f "$T/cmd-" 2>/dev/null; pkill -9 -f "$T/stubhelper" 2>/dev/null

printf '\n%s/%s passed (%ss)\n' "$pass" $((pass + fail)) $((SECONDS - START))
[ "$fail" -eq 0 ]
