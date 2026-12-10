#!/bin/zsh
# Tests for dot_local/bin/executable_wt-message: the delivery rules of a brief or a report to a
# line on another machine, against a fake hc. Run: ./tests/wt-message.test.sh
#
# hc is a fake in each scratch HOME's .local/bin, the only hc the script calls: it logs every call's
# arguments, keeps the bytes of `file write` and answers `get <address> --json` in the three shapes
# the real tool has (an agent terminal, a plain shell, an unknown terminal); t20-t23 and t28 show
# Claude Code's startup dialog for the first $STATE/dialog-gets asks (3 when absent), t21 for good.
# The real hc is never run. A copy of the script whose mono reads $STATE/clock (ms) and whose
# /bin/sleep is a stub that logs its call and advances that clock takes the dialog cases without
# waiting; the fake hc advances it by the n-th line of $STATE/advances (ms) on its n-th get, so each
# deadline transition is exact. t30-t32 hang or leave a child holding stdout, and run in real time
# on a copy with wait=3 under a watchdog (a perl wrapper whose expiry is its own exit, 99) that
# kills the script's group and every pid and group the fake recorded. The other machine is the
# invented otherbox.
# The scratch folder lies under /private/tmp/claude-$UID, the one root the script sends from; copies
# of the script with its allowed= line or its lsof path rewritten reach the cases that need another.
emulate -L zsh
setopt no_unset pipe_fail no_bg_nice
zmodload zsh/datetime

here=${0:A:h}
SRC=${0:A:h:h}
script=$SRC/dot_local/bin/executable_wt-message
[[ -f $script ]] || { print -u2 -- "missing ${script#$SRC/}"; exit 2 }
PATH_BASE=$PATH
mkdir -p -m 700 /private/tmp/claude-$UID
root=$(mktemp -d /private/tmp/claude-$UID/wt-message-tests.XXXXXX)
[[ -n $root && -d $root ]] || { print -u2 -- "INCONCLUSIVE: mktemp -d made no scratch folder"; exit 2 }
root=${root:A}
trap 'rm -rf "$root"' EXIT
[[ $root =~ '^[A-Za-z0-9/.-]+$' ]] || { print -u2 -- "INCONCLUSIVE: the scratch folder $root holds a character the notification does not allow"; exit 2 }
unset ZDOTDIR HC_TERMINAL_SOCKET

typeset -i passed=0 total=0
exec 9>&1  # check reports here, so a check called with its output redirected still counts for run.sh
check() { # <description> <command...>: passes when the command succeeds
  local what=$1; shift
  (( ++total ))
  if "$@"; then (( ++passed )); print -u9 -- "  PASS: $what"; else print -u9 -- "  FAIL: $what"; fi
}
not() { ! "$@" }
same() { [[ $1 == "$2" ]] }
contains() { [[ $1 == *"$2"* ]] }
ends() { [[ $1 == *"$2" ]] }
matches() { [[ $1 =~ $2 ]] }
count() { grep -c -- "$1" $LOG || true }
at() { local n; n=$(grep -n -m1 -- "$1" $LOG | cut -d: -f1); print -r -- ${n:-0} }
before() { local a b; a=$(at "$1"); b=$(at "$2"); (( a > 0 && b > a )) }
one_line_refusal() { [[ $out == "wt-message: "* && $out != *$'\n'* ]] }

# --- one scratch world per case ------------------------------------------------------------
# newworld <name> [home folder]: a HOME holding the fake hc, a message file and an empty one.
newworld() {
  world=$root/$1; mkdir -p $world/${2:-home}/.local/bin $world/state $world/cwd
  export HOME=$world/${2:-home} STATE=$world/state LOG=$world/state/log
  : > $LOG
  print 0 > $STATE/clock
  PATH=$PATH_BASE
  export HC_TERMINAL_ID=t3
  cat > $HOME/.local/bin/hc <<'FAKE'
#!/bin/sh
{ printf 'hc'; for a in "$@"; do printf ' [%s]' "$a"; done; echo; } >> "$STATE/log"
case "$1 $2" in
  "file write")
    cat > "$STATE/captured"
    [ ! -f "$STATE/write-fail" ] || exit 1
    printf '%s' "$4" > "$STATE/machine"; printf '%s' "$5" > "$STATE/path"; : > "$STATE/written"
    exit 0 ;;
esac
case "$1" in
  get)
    case "$2" in
      otherbox/t7)
        if [ -f "$STATE/written" ] && [ -f "$STATE/demote" ]; then
          echo '{"address":"otherbox/t7","status":null}'
        else
          echo '{"address":"otherbox/t7","status":{"app":"claude-code","state":"idle"}}'
        fi ;;
      otherbox/t8) echo '{"address":"otherbox/t8","status":null}' ;;
      otherbox/t10) echo '{"address":"otherbox/t10","status":{"app":"claude-code","kind":"permission","state":"blocked"}}' ;;
      otherbox/t11) echo '{"address":"otherbox/t11","status":{"app":"claude-code","state":"working"}}' ;;
      otherbox/t12) echo '{"address":"otherbox/t12","status":{"app":"claude-code"}}' ;;
      otherbox/t13) echo '{"address":"otherbox/t13","status":{"app":"claude-code","state":"done"}}' ;;
      otherbox/t14) echo '{"error":{"kind":"x"},"status":{"app":"claude-code","state":"idle"}}' ;;
      otherbox/t15) echo '{"address":"otherbox/t15","status":{"app":"some-tool","state":"idle"}}' ;;
      otherbox/t16) echo '{"address":"otherbox/t16","status":{"app":"claude-code","state":"error"}}' ;;
      otherbox/t17) echo '{"address":"otherbox/t17","status":{"app":"some-tool","state":"done"}}' ;;
      otherbox/t20|otherbox/t21|otherbox/t22|otherbox/t23|otherbox/t28)
        t=${2#*/}; n=$(( $(cat "$STATE/gets-$t" 2>/dev/null || echo 0) + 1 )); echo $n > "$STATE/gets-$t"
        adv=$(sed -n "${n}p" "$STATE/advances" 2>/dev/null)
        [ -z "$adv" ] || echo $(( $(cat "$STATE/clock") + adv )) > "$STATE/clock"
        clear=$(cat "$STATE/dialog-gets" 2>/dev/null || echo 3)
        if [ $t = t21 ] || [ $n -le $clear ]; then
          echo "{\"address\":\"$2\",\"status\":{\"app\":\"claude-code\",\"msg\":\"dialog open\",\"state\":\"blocked\"}}"
        else
          case $t in
            t20) echo "{\"address\":\"$2\",\"status\":{\"app\":\"claude-code\",\"state\":\"idle\"}}" ;;
            t22) echo "{\"address\":\"$2\",\"status\":null}" ;;
            t23) echo "{\"address\":\"$2\",\"status\":{\"app\":\"claude-code\",\"kind\":\"permission\",\"state\":\"blocked\"}}" ;;
            t28) echo '{"error":{"kind":"not_found","message":"no terminal \"t28\""}}'; exit 3 ;;
          esac
        fi ;;
      otherbox/t30|otherbox/t31|otherbox/t32)
        t=${2#*/}; n=$(( $(cat "$STATE/gets-$t" 2>/dev/null || echo 0) + 1 )); echo $n > "$STATE/gets-$t"
        echo $$ >> "$STATE/pids"; /usr/bin/perl -e 'print getpgrp(0), "\n"' >> "$STATE/pgids"
        case "$t $n" in
          "t31 1") echo '{"address":"otherbox/t31","status":{"app":"claude-code","msg":"dialog open","state":"blocked"}}' ;;
          "t32 "*)
            /bin/sleep 60 & echo $! >> "$STATE/pids"; /usr/bin/perl -e 'print getpgrp($ARGV[0]), "\n"' $! >> "$STATE/pgids"
            echo '{"address":"otherbox/t32","status":{"app":"claude-code","state":"idle"}}' ;;
          *)
            /usr/bin/perl -e 'print((-c STDIN && (stat STDIN)[6] == (stat "/dev/null")[6]) ? "null\n" : "other\n")' >> "$STATE/stdin"
            /bin/sleep 60 & c=$!; echo $c >> "$STATE/pids"; /usr/bin/perl -e 'print getpgrp($ARGV[0]), "\n"' $c >> "$STATE/pgids"
            wait $c ;;
        esac ;;
      otherbox/t24) echo '{"address":"otherbox/t24","status":{"app":"claude-code","kind":"permission","msg":"dialog open","state":"blocked"}}' ;;
      otherbox/t25) echo '{"address":"otherbox/t25","status":{"app":"claude-code","msg":"waiting for input","state":"blocked"}}' ;;
      otherbox/t26) echo '{"error":{"kind":"x"},"status":{"app":"claude-code","msg":"dialog open","state":"blocked"}}' ;;
      otherbox/t27) echo '{"address":"otherbox/t27","status":{"app":"some-tool","msg":"dialog open","state":"blocked"}}' ;;
      otherbox/t29) echo '{"address":"otherbox/t29","status":{"app":"claude-code","msg":"dialog open","state":"idle"}}' ;;
      *) echo "{\"error\":{\"kind\":\"not_found\",\"message\":\"no terminal \\\"${2#*/}\\\"\"}}"; exit 3 ;;
    esac ;;
  send) printf '%s' "$2" > "$STATE/sent-to"; printf '%s' "$3" > "$STATE/sent" ;;
esac
exit 0
FAKE
  chmod 755 $HOME/.local/bin/hc
  printf 'line one\n$(touch /nonexistent) `x` "q" ; rm\nlast' > $world/msg.md
  : > $world/empty.md
  msg=$world/msg.md empty=$world/empty.md
}
sent() { cat $STATE/sent }
written_path() { cat $STATE/path }
wrote() { [[ -f $STATE/written ]] }
sends() { count '^hc \[send\]' }

print -- "delivery"
newworld brief
out=$($script otherbox/t7 brief $msg 2>&1); rc=$?
check "a brief to an agent terminal exits 0" same $rc 0
check "the file is written on the recipient's machine" same "$(<$STATE/machine)" otherbox
check "the write goes to otherbox" grep -q -- '^hc \[file\] \[write\] \[--on\] \[otherbox\] ' $LOG
check "the file's bytes arrive unchanged" cmp -s $msg $STATE/captured
brief_path=$(written_path)
check "the path is the unique one under the state folder, from this machine's HOME" \
  matches $brief_path "^$HOME/\.local/state/wt-messages/[0-9]{8}-brief-[a-z0-9]{8}\.md$"
check "the send goes to the recipient terminal" same "$(<$STATE/sent-to)" otherbox/t7
check "exactly one send" same "$(sends)" 1
n=$(sent)
check "the brief notification starts with ': ' and names a brief" matches $n '^: driver brief '
check "the brief notification holds the path" contains $n " $brief_path "
check "the brief notification ends on what to do with the file" ends $n " - read it and follow it"
check "the brief notification has no return address" not contains $n "report to"
check "the brief notification is only letters, digits, spaces, / . and -" matches $n '^: [A-Za-z0-9 /.-]+$'
check "the calls happen in the order write, get, send" \
  before '^hc \[file\] \[write\]' '^hc \[get\]'
check "the get comes before the send" before '^hc \[get\]' '^hc \[send\]'
check "the recipient is asked with get <address> --json" grep -q -- '^hc \[get\] \[otherbox/t7\] \[--json\]$' $LOG
cp $STATE/sent $world/brief-notification

rm -f $STATE/written; : > $LOG
out=$($script otherbox/t7 brief $msg 2>&1); rc=$?
check "a second brief gets a different path" not same "$(written_path)" $brief_path

newworld report
out=$($script otherbox/t7 report $msg 2>&1); rc=$?
check "a report exits 0" same $rc 0
report_path=$(written_path)
n=$(sent)
check "the report's path carries the kind" matches $report_path "/[0-9]{8}-report-[a-z0-9]{8}\.md$"
check "the report notification names a report" matches $n '^: line report '
check "the report notification holds the path" contains $n " $report_path "
check "the report notification has no return address" not contains $n "report to"
check "the report notification is only letters, digits, spaces, / . and -" matches $n '^: [A-Za-z0-9 /.-]+$'
cp $STATE/sent $world/report-notification
check "a report needs no HC_TERMINAL_ID" env -u HC_TERMINAL_ID $script otherbox/t7 report $msg
check "a brief needs no HC_TERMINAL_ID" env -u HC_TERMINAL_ID $script otherbox/t7 brief $msg
check "a brief with a malformed HC_TERMINAL_ID is still sent" env HC_TERMINAL_ID='t3;x' $script otherbox/t7 brief $msg
check "a report with a malformed HC_TERMINAL_ID is still sent" env HC_TERMINAL_ID='t3;x' $script otherbox/t7 report $msg

print -- "refusals"
newworld demote
: > $STATE/demote
out=$($script otherbox/t7 brief $msg 2>&1); rc=$?
check "an agent that turns into a shell after the write exits 1" same $rc 1
check "the file was written before it was asked" wrote
check "and nothing is sent" same "$(sends)" 0
check "with one line saying why" one_line_refusal

# refuses_with <description> <wrote: 0|1> <env prefix> <recipient> <kind> <msg|empty|missing>: exit 1,
# no send, one wt-message line, and the write as given
refuses_with() { # <description> <wrote> <env prefix> <recipient> <kind> <file kind>
  local what=$1 w=$2 envp=$3 rcp=$4 kind=$5 f=$6
  newworld r$total
  local file=$msg; [[ $f == empty ]] && file=$empty; [[ $f == missing ]] && file=$world/none.md
  out=$(eval "$envp" '$script' '"$rcp"' '"$kind"' '"$file"' 2>&1); rc=$?
  check "$what: exit 1" same $rc 1
  check "$what: nothing sent" same "$(sends)" 0
  check "$what: one wt-message line" one_line_refusal
  if [[ $w == 1 ]]; then check "$what: written before the check" wrote
  else check "$what: nothing written" not grep -q '^hc \[file\]' $LOG; fi
}
refuses_with "a recipient that is a plain shell" 1 "" otherbox/t8 brief msg
refuses_with "an agent waiting on its user at a permission prompt" 1 "" otherbox/t10 brief msg
refuses_with "an agent whose turn ended on an error" 1 "" otherbox/t16 brief msg
refuses_with "an agent status without a state" 1 "" otherbox/t12 brief msg
refuses_with "a recipient that is not listed" 1 "" otherbox/t9 brief msg
refuses_with "an answer that carries an error and exits 0" 1 "" otherbox/t14 brief msg
refuses_with "a terminal running another tool, at rest" 1 "" otherbox/t15 brief msg
refuses_with "a terminal running another tool, its turn done" 1 "" otherbox/t17 brief msg
refuses_with "a recipient without a machine part" 0 "" t7 brief msg
refuses_with "a recipient with an empty terminal" 0 "" otherbox/ brief msg
refuses_with "a recipient with an empty machine" 0 "" /t7 brief msg
refuses_with "a recipient with a stray character" 0 "" 'otherbox/t7;x' brief msg
refuses_with "a recipient with three parts" 0 "" otherbox/t7/x brief msg
refuses_with "an unknown kind" 0 "" otherbox/t7 other msg
refuses_with "a missing file" 0 "" otherbox/t7 brief missing
refuses_with "an empty file" 0 "" otherbox/t7 brief empty
refuses_with "a missing file for a report" 0 "" otherbox/t7 report missing
refuses_with "an empty file for a report" 0 "" otherbox/t7 report empty
newworld wfail
: > $STATE/write-fail
out=$($script otherbox/t7 brief $msg 2>&1); rc=$?
check "a failing file write: exit 1" same $rc 1
check "a failing file write: nothing sent" same "$(sends)" 0
check "a failing file write: the recipient is not asked" same "$(count '^hc \[get\]')" 0
check "a failing file write: one wt-message line" one_line_refusal
newworld args
out=$($script otherbox/t7 brief 2>&1); rc=$?
check "a missing argument: exit 1" same $rc 1
check "a missing argument: one wt-message line" one_line_refusal
check "a missing argument: nothing called" same "$(wc -l < $LOG | tr -d ' ')" 0

newworld working
out=$($script otherbox/t11 brief $msg 2>&1); rc=$?
check "a working agent is sent to: exit 0" same $rc 0
check "a working agent is sent to: one send" same "$(sends)" 1

newworld done
out=$($script otherbox/t13 report $msg 2>&1); rc=$?
check "an agent whose turn is done is sent to: exit 0" same $rc 0
check "an agent whose turn is done is sent to: one send" same "$(sends)" 1
check "an agent whose turn is done is sent to: the send goes to it" same "$(<$STATE/sent-to)" otherbox/t13

print -- "a startup dialog"
cat > $root/sleep <<'STUB'
#!/bin/sh
{ printf sleep; for a in "$@"; do printf " [%s]" "$a"; done; echo; } >> "$LOG"
/usr/bin/awk -v c="$(/bin/cat "$STATE/clock")" -v a="$1" 'BEGIN { printf "%d\n", c + a * 1000 + 0.5 }' > "$STATE/clock"
STUB
chmod 755 $root/sleep
wm_wait=$root/wm-wait
sed -e "s|/bin/sleep|$root/sleep|" -e 's|^mono() .*|mono() { /bin/cat "$STATE/clock" }|' -e 's|bounded \$left |bounded 20000 |' $script > $wm_wait; chmod 755 $wm_wait
check "the script keeps wait=30 on one line" grep -qx 'wait=30' $script
check "the script keeps mono() on one line" same "$(grep -c '^mono() ' $script)" 1
check "the dialog copy reads the clock file" grep -qxF 'mono() { /bin/cat "$STATE/clock" }' $wm_wait
check "the dialog copy pauses with the stub" grep -qF "$root/sleep" $wm_wait
check "the script bounds each ask by the time left, on one line" same "$(grep -c 'bounded \$left \$HOME/.local/bin/hc get' $script)" 1
check "the dialog copy bounds each ask by a fixed 20 s, not the real time left" same "$(grep -c 'bounded 20000 \$HOME/.local/bin/hc get' $wm_wait)$(grep -c 'bounded \$left' $wm_wait)" 10
check "the script resets the deadline once a dialog shows, on one line" same "$(grep -c '^  deadline=\$(( \$(mono) + wait \* 1000 ))$' $script)" 1
advance_at() { { repeat $(( $1 - 1 )) print; print $2 } > $STATE/advances }
clock() { cat $STATE/clock }
gets() { count '^hc \[get\]' }
sleeps() { count '^sleep' }
only_get_write_send() { not grep -q -v -E '^hc \[(file\] \[write|get|send)\] |^sleep ' $LOG }
last_is_send() { tail -1 $LOG | grep -q '^hc \[send\]' }

newworld dialog
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a dialog that closes after three asks: exit 0" same $rc 0
check "a dialog that closes after three asks: asked four times" same "$(gets)" 4
check "a dialog that closes after three asks: one pause between two asks" same "$(sleeps)" 3
check "a dialog that closes after three asks: each pause is one second" same "$(grep -c '^sleep \[1.000\]$' $LOG)" 3
check "a dialog that closes after three asks: the clock is three seconds on" same "$(clock)" 3000
check "a dialog that closes after three asks: the asks and pauses alternate" \
  same "$(grep -E '^(hc \[get\]|sleep)' $LOG | cut -c1-8 | tr '\n' ,)" "hc [get],sleep [1,hc [get],sleep [1,hc [get],sleep [1,hc [get],"
check "a dialog that closes after three asks: one send, after the last ask" last_is_send
check "a dialog that closes after three asks: exactly one send" same "$(sends)" 1
check "a dialog that closes after three asks: the send goes to the recipient" same "$(<$STATE/sent-to)" otherbox/t20
check "a dialog that closes after three asks: the notification is the brief's" matches "$(sent)" '^: driver brief '
check "a dialog that closes after three asks: no key and no other hc call reaches the dialog" only_get_write_send

newworld dialog30
print 29 > $STATE/dialog-gets
out=$($wm_wait otherbox/t20 report $msg 2>&1); rc=$?
check "a dialog that closes at the thirtieth ask: exit 0" same $rc 0
check "a dialog that closes at the thirtieth ask: twenty-nine pauses" same "$(sleeps)" 29
check "a dialog that closes at the thirtieth ask: thirty asks" same "$(gets)" 30
check "a dialog that closes at the thirtieth ask: one send" same "$(sends)" 1

newworld clearing299
print 29 > $STATE/dialog-gets
advance_at 30 900
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a clearing answer arriving at 29900 ms: the clock reads it" same "$(clock)" 29900
check "a clearing answer arriving at 29900 ms: exit 0" same $rc 0
check "a clearing answer arriving at 29900 ms: one send" same "$(sends)" 1

newworld clearing300
print 29 > $STATE/dialog-gets
advance_at 30 1000
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a clearing answer arriving at 30000 ms: the clock reads it" same "$(clock)" 30000
check "a clearing answer arriving at 30000 ms: exit 1" same $rc 1
check "a clearing answer arriving at 30000 ms: nothing sent" same "$(sends)" 0
check "a clearing answer arriving at 30000 ms: one wt-message line" one_line_refusal
check "a clearing answer arriving at 30000 ms: the line names the dialog" contains "$out" "still shows a dialog after 30 seconds"

newworld dialogstays
out=$($wm_wait otherbox/t21 brief $msg 2>&1); rc=$?
check "a dialog that stays open: exit 1" same $rc 1
check "a dialog that stays open: thirty pauses, then no more" same "$(sleeps)" 30
check "a dialog that stays open: each pause is one second" same "$(grep -c '^sleep \[1.000\]$' $LOG)" 30
check "a dialog that stays open: asked thirty times" same "$(gets)" 30
check "a dialog that stays open: nothing sent" same "$(sends)" 0
check "a dialog that stays open: one wt-message line" one_line_refusal
check "a dialog that stays open: the line names the dialog" contains "$out" "still shows a dialog after 30 seconds"
check "a dialog that stays open: no key and no other hc call reaches the dialog" only_get_write_send

newworld slowanswer
advance_at 4 40000
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a slow answer past the deadline: exit 1" same $rc 1
check "a slow answer past the deadline: nothing sent" same "$(sends)" 0
check "a slow answer past the deadline: asked four times" same "$(gets)" 4
check "a slow answer past the deadline: one wt-message line" one_line_refusal
check "a slow answer past the deadline: the line names the dialog" contains "$out" "still shows a dialog after 30 seconds"

newworld slowfirst
print 0 > $STATE/dialog-gets
advance_at 1 31000
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a slow first answer: exit 1" same $rc 1
check "a slow first answer: nothing sent" same "$(sends)" 0
check "a slow first answer: no pause" same "$(sleeps)" 0
check "a slow first answer: one wt-message line" one_line_refusal
check "a slow first answer: the line says it cannot establish" contains "$out" "cannot establish what runs in otherbox/t20"

newworld dialog299
advance_at 30 900
out=$($wm_wait otherbox/t21 brief $msg 2>&1); rc=$?
check "a dialog still shown at 29900 ms: exit 1" same $rc 1
check "a dialog still shown at 29900 ms: nothing sent" same "$(sends)" 0
check "a dialog still shown at 29900 ms: thirty asks, none after" same "$(gets)" 30
check "a dialog still shown at 29900 ms: one pause of 0.100" same "$(grep -c '^sleep \[0.100\]$' $LOG)" 1
check "a dialog still shown at 29900 ms: thirty pauses" same "$(sleeps)" 30
check "a dialog still shown at 29900 ms: the clock is at the deadline" same "$(clock)" 30000
check "a dialog still shown at 29900 ms: the line names the dialog" contains "$out" "still shows a dialog after 30 seconds"

newworld dialogreset
print 11 > $STATE/dialog-gets
advance_at 1 20000
out=$($wm_wait otherbox/t20 brief $msg 2>&1); rc=$?
check "a first answer taking 20 s that shows a dialog, a clearing answer at 31000 ms: the clock reads it" same "$(clock)" 31000
check "a first answer taking 20 s that shows a dialog, a clearing answer at 31000 ms: exit 0" same $rc 0
check "a first answer taking 20 s that shows a dialog, a clearing answer at 31000 ms: twelve asks" same "$(gets)" 12
check "a first answer taking 20 s that shows a dialog, a clearing answer at 31000 ms: one send" same "$(sends)" 1

# after_dialog <description> <recipient>: the dialog closes on something wt-message refuses
after_dialog() {
  newworld ad$total
  out=$($wm_wait $2 brief $msg 2>&1); rc=$?
  check "$1: exit 1" same $rc 1
  check "$1: waited for the dialog" same "$(sleeps)" 3
  check "$1: nothing sent" same "$(sends)" 0
  check "$1: one wt-message line" one_line_refusal
}
after_dialog "a dialog that closes on a plain shell" otherbox/t22
after_dialog "a dialog that closes on a permission prompt" otherbox/t23
after_dialog "a dialog whose terminal goes away" otherbox/t28

# no_wait <description> <recipient>: refused at the first answer, with no pause
no_wait() {
  newworld nw$total
  out=$($wm_wait $2 brief $msg 2>&1); rc=$?
  check "$1: exit 1" same $rc 1
  check "$1: no pause" same "$(sleeps)" 0
  check "$1: asked once" same "$(gets)" 1
  check "$1: nothing sent" same "$(sends)" 0
  check "$1: one wt-message line" one_line_refusal
}
no_wait "a permission prompt" otherbox/t10
no_wait "a dialog message on a permission prompt" otherbox/t24
no_wait "a block that is not a dialog" otherbox/t25
no_wait "a dialog in an answer that carries an error" otherbox/t26
no_wait "a dialog in another tool" otherbox/t27
no_wait "a plain shell" otherbox/t8
no_wait "an agent whose turn ended on an error" otherbox/t16
newworld nowaitidle
out=$($wm_wait otherbox/t7 brief $msg 2>&1); rc=$?
check "an agent at rest: sent without a pause" same "$rc $(sleeps) $(sends)" "0 0 1"
newworld nowaitdialogidle
out=$($wm_wait otherbox/t29 brief $msg 2>&1); rc=$?
check "an agent at rest whose report says dialog open: sent without a pause" same "$rc $(sleeps) $(sends)" "0 0 1"

print -- "a probe that hangs"
cat > $root/cap.pl <<'CAP'
my ($state, $secs) = splice @ARGV, 0, 2;
my $own = getpgrp(0);
sub reap {
  for my $f ('pgids', 'pids') {
    open my $h, '<', "$state/$f" or next;
    for my $n (map { /^\s*(\d+)\s*$/ ? $1 : () } <$h>) {
      next if $n <= 1 || $n == $own;
      kill 'KILL', ($f eq 'pgids' ? -$n : $n);
    }
  }
}
if (!@ARGV) { reap(); exit 0 }
my $pid = fork;
die "fork: $!" unless defined $pid;
if (!$pid) { setpgrp(0, 0); exec @ARGV; exit 127 }
setpgrp($pid, $pid);
$SIG{ALRM} = sub { kill 'KILL', -$pid; kill 'KILL', $pid; reap(); waitpid $pid, 0; exit 99 };
alarm $secs;
waitpid $pid, 0;
exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
CAP
wm_real=$root/wm-real
sed 's/^wait=30$/wait=3/' $script > $wm_real; chmod 755 $wm_real
check "the real-time copy waits 3 seconds" grep -qx 'wait=3' $wm_real
check "the real-time copy keeps the real clock" not grep -q 'STATE/clock' $wm_real

alive_any() { # success when a process or group the fake recorded is alive
  local n
  for n in ${(f)"$(<$STATE/pids)"}; do [[ -n $n ]] && kill -0 $n 2>/dev/null && return 0; done
  for n in ${(f)"$(<$STATE/pgids)"}; do [[ -n $n ]] && kill -0 -- -$n 2>/dev/null && return 0; done
  return 1
}
settled() { local i; for i in {1..20}; do alive_any || return 0; /bin/sleep 0.1; done; return 1 }

# hangs <description> <recipient> <exit>: under a 20 s cap whose expiry is exit 99, the script ends
# by itself with <exit>, and nothing the fake started is alive, before or after the cleanup
hangs() {
  local what=$1 rcp=$2 want=$3 left after
  newworld hang$total
  : > $STATE/pids; : > $STATE/pgids
  /usr/bin/perl $root/cap.pl $STATE 20 $wm_real $rcp brief $msg > $STATE/out 2>&1 < /dev/null; rc=$?
  settled; left=$?
  /usr/bin/perl $root/cap.pl $STATE 0
  settled; after=$?
  check "$what: not stopped by the 20 s cap" not same $rc 99
  check "$what: exit $want" same $rc $want
  check "$what: the fake was reached" test -s $STATE/pids
  check "$what: nothing it started outlives the script" same $left 0
  check "$what: nothing recorded is alive after the cleanup" same $after 0
  out=$(<$STATE/out)
}
hangs "a probe that hangs on its first call" otherbox/t30 1
check "a probe that hangs on its first call: nothing sent" same "$(sends)" 0
check "a probe that hangs on its first call: one wt-message line" one_line_refusal
check "a probe that hangs on its first call: the line says it cannot establish" contains "$out" "cannot establish what runs in otherbox/t30"
hangs "a probe that hangs on its second call, a child holding its output" otherbox/t31 1
check "a probe that hangs on its second call: nothing sent" same "$(sends)" 0
check "a probe that hangs on its second call: one wt-message line" one_line_refusal
check "a probe that hangs on its second call: the line names the dialog" contains "$out" "still shows a dialog after 3 seconds"
hangs "an answer at once with a child left holding its output" otherbox/t32 0
check "an answer with a child left behind: one send" same "$(sends)" 1
check "an answer with a child left behind: the send goes to the recipient" same "$(<$STATE/sent-to)" otherbox/t32

# the caller's process group is sent TERM while the probe hangs: the script dies of the TERM, its group
# is gone and so is everything the fake started, with a pipe as stdin (the probe's own is /dev/null).
# The copy waits 60 s, so the script's own alarm cannot end the run before the TERM does.
wm_kill=$root/wm-kill
sed 's/^wait=30$/wait=60/' $script > $wm_kill; chmod 755 $wm_kill
check "the group-kill copy waits 60 seconds" grep -qx 'wait=60' $wm_kill
newworld groupkill
: > $STATE/pids; : > $STATE/pgids; : > $STATE/stdin
/usr/bin/perl -e 'setpgrp(0, 0); pipe(my $r, my $w) or die; open(STDIN, "<&", $r) or die; exec @ARGV' \
  $wm_kill otherbox/t30 brief $msg > $STATE/out 2>&1 &
gk=$!
for i in {1..100}; do (( $(wc -l < $STATE/pgids) >= 2 )) && break; /bin/sleep 0.05; done
check "a group kill while the probe hangs: the fake is up" test "$(wc -l < $STATE/pgids)" -ge 2
kill -TERM -- -$gk 2>/dev/null
wait $gk 2>/dev/null; gst=$?
settled; left=$?
group_alive() { kill -0 -- -$gk 2>/dev/null }
/usr/bin/perl $root/cap.pl $STATE 0
check "a group kill while the probe hangs: the script died of the TERM" same $gst 143
check "a group kill while the probe hangs: nothing the fake started outlives it" same $left 0
check "a group kill while the probe hangs: the script's group is gone" not group_alive
check "a group kill while the probe hangs: nothing sent" same "$(sends)" 0
check "a group kill while the probe hangs: the probe's stdin is /dev/null" same "$(head -1 $STATE/stdin)" null

print -- "what is never sent"
# unsent <description> <cause> <script> <file> [not this cause]: exit 1, one wt-message line naming
# the cause (and not the other), no hc call
unsent() {
  local what=$1 cause=$2 s=$3 f=$4 other=${5-}
  out=$($s otherbox/t7 report $f 2>&1); rc=$?
  check "$what: exit 1" same $rc 1
  check "$what: one wt-message line" one_line_refusal
  check "$what: the line names the cause" contains "$out" $cause
  [[ -z $other ]] || check "$what: the line does not name $other" not contains "$out" $other
  check "$what: no hc call" same "$(wc -l < $LOG | tr -d ' ')" 0
}
newworld outside
unsent "a file outside the allowed root" outside $script /etc/hosts bash-edit-diff
newworld names
for nm in x.key X.PEM .env.production.local secrets.prod.yml; do
  print -r -- secret > $world/$nm
  unsent "the file $nm" hides $script $world/$nm
done
print -r -- secret > $world/real.key; ln -s $world/real.key $world/brief.md
unsent "a link brief.md to x.key" hides $script $world/brief.md
newworld givenname
ln -s $msg $world/x.key
unsent "a link x.key to a plain file" hides $script $world/x.key
newworld links
ln -s /etc/hosts $world/link.md
unsent "a symlink to a file outside the root" outside $script $world/link.md bash-edit-diff
ln -s /etc $world/dir
unsent "a file named through a folder link to a folder outside the root" outside $script $world/dir/hosts bash-edit-diff
ln $msg $world/hard.md
unsent "a hard link" "one link" $script $world/hard.md
newworld editdiff
mkdir $world/bash-edit-diff; print -r -- text > $world/bash-edit-diff/x.md
sed "s|^allowed=.*|allowed=$world|" $script > $world/wm; chmod 755 $world/wm
unsent "a file under bash-edit-diff" "inside bash-edit-diff" $world/wm $world/bash-edit-diff/x.md outside
newworld lsof
printf '#!/bin/sh\nprintf "%%s\\n" p1 f9 n/somewhere/else.md\n' > $world/lsof-other
printf '#!/bin/sh\nprintf "%%s\\n" p1 f9\n' > $world/lsof-none
printf '#!/bin/sh\nprintf "%%s\\n" p1 f9 n/a.md n/b.md\n' > $world/lsof-two
for st in other none two; do
  chmod 755 $world/lsof-$st
  sed "s|/usr/sbin/lsof|$world/lsof-$st|" $script > $world/wm-$st; chmod 755 $world/wm-$st
done
unsent "a descriptor naming another path" "descriptor names" $world/wm-other $msg
unsent "a descriptor naming no path" "cannot tell" $world/wm-none $msg
unsent "a descriptor naming two paths" "cannot tell" $world/wm-two $msg
newworld swap
cp $msg $world/original
printf '#!/bin/sh\nprintf "other bytes\\n" > "%s.new"; mv -f "%s.new" "%s"\nprintf "%%s\\n" p1 f9 "n%s"\n' $msg $msg $msg $msg > $world/lsof-swap
chmod 755 $world/lsof-swap
sed "s|/usr/sbin/lsof|$world/lsof-swap|" $script > $world/wm-swap; chmod 755 $world/wm-swap
out=$($world/wm-swap otherbox/t7 report $msg 2>&1); rc=$?
check "a file swapped after the descriptor check: still sent" same $rc 0
check "a file swapped after the descriptor check: the bytes sent are the ones checked" cmp -s $world/original $STATE/captured

print -- "the machine's name"
# a copy of the script that asks a stub instead of /bin/hostname (it no longer asks at all)
for nm in 'Bad Name' ''; do
  newworld name
  printf '#!/bin/sh\nprintf "%%s" "%s"\n' "$nm" > $world/hostname; chmod 755 $world/hostname
  sed "s|/bin/hostname|$world/hostname|" $script > $world/wm; chmod 755 $world/wm
  out=$($world/wm otherbox/t7 brief $msg 2>&1); rc=$?
  check "a brief from a machine named '$nm' goes through: exit 0" same $rc 0
  check "a brief from a machine named '$nm' goes through: one send" same "$(sends)" 1
  out=$($world/wm otherbox/t7 report $msg 2>&1); rc=$?
  check "a report from a machine named '$nm' still goes through" same $rc 0
done

print -- "the notification check"
newworld home+x home+x
out=$($script otherbox/t7 brief $msg 2>&1); rc=$?
check "a HOME holding a character outside the allowlist: exit 1" same $rc 1
check "a HOME holding a character outside the allowlist: nothing sent" same "$(sends)" 0
check "a HOME holding a character outside the allowlist: the recipient is not asked" same "$(count '^hc \[get\]')" 0
check "a HOME holding a character outside the allowlist: one wt-message line" one_line_refusal

print -- "what the notification does when pasted into a shell"
newworld paste
for k in report brief; do
  mkdir -p $world/cwd-$k
  out=$(cd $world/cwd-$k && env HOME=$HOME zsh -ic "$(<$root/$k/$k-notification)" 2>&1); rc=$?
  check "the $k notification run as zsh -ic exits 0" same $rc 0
  check "the $k notification run as zsh -ic prints nothing" same "$out" ""
  check "the $k notification run as zsh -ic creates no file" same "$(ls -A $world/cwd-$k | wc -l | tr -d ' ')" 0
done

print -- "the pinned PATH"
newworld hostile
hostile=$world/hostile; mkdir -p $hostile
for t in hc jq hostname date tr head cat sleep; do
  printf '#!/bin/sh\necho "$0" >> "%s/ran"\nexit 1\n' $world > $hostile/$t; chmod 755 $hostile/$t
done
out=$(PATH=$hostile:$PATH_BASE $script otherbox/t7 brief $msg 2>&1); rc=$?
check "a brief under a hostile PATH still goes through" same $rc 0
check "no tool from the hostile folder runs" not test -e $world/ran
check "the notification was sent" same "$(sends)" 1
newworld hostile-dialog
hostile=$world/hostile; mkdir -p $hostile
printf '#!/bin/sh\necho "$0" >> "%s/ran"\nexit 1\n' $world > $hostile/sleep; chmod 755 $hostile/sleep
print 1 > $STATE/dialog-gets
started=$EPOCHREALTIME
out=$(PATH=$hostile:$PATH_BASE $script otherbox/t20 brief $msg 2>&1); rc=$?
check "a brief waiting out a dialog under a hostile PATH goes through" same $rc 0
check "the wait is a real pause of about a second" \
  eval '(( EPOCHREALTIME - started >= 0.9 ))'
check "no sleep from the hostile folder runs" not test -e $world/ran
check "the notification was sent after the wait" same "$(sends)" 1

# the real sleep under a locale whose decimal mark is a comma: the pause must still be a number it takes
comma_locale=nl_BE.UTF-8
comma_probe=$(LC_ALL=$comma_locale /bin/zsh -f -c 'printf %.3f 1' 2>/dev/null)
if [[ $comma_probe == 1,000 ]]; then
  check "$comma_locale makes zsh's printf %.3f write a decimal comma" same "$comma_probe" 1,000
  newworld comma-dialog
  print 1 > $STATE/dialog-gets
  started=$EPOCHREALTIME
  out=$(LC_ALL=$comma_locale $script otherbox/t20 brief $msg 2>&1); rc=$?
  check "a brief waiting out a dialog under a decimal comma goes through" same $rc 0
  check "a brief waiting out a dialog under a decimal comma: the wait is a real pause of about a second" \
    eval '(( EPOCHREALTIME - started >= 0.9 ))'
  check "a brief waiting out a dialog under a decimal comma: the notification was sent" same "$(sends)" 1
else
  print -- "  SKIP: $comma_locale is not installed or has no decimal comma: the decimal-comma case is not run"
fi

newworld zdotdir
mkdir -p $world/zd; print -r -- ": > $world/zdot-ran" > $world/zd/.zshenv
out=$(ZDOTDIR=$world/zd $script otherbox/t7 brief $msg 2>&1); rc=$?
check "a brief with ZDOTDIR set still goes through" same $rc 0
check "no startup file of ZDOTDIR runs" not test -e $world/zdot-ran
check "the notification was sent" same "$(sends)" 1

check "no call to hc ever carries --force" not grep -q -- --force $root/*/state/log

print -- "$passed/$total passed"
(( passed == total ))
