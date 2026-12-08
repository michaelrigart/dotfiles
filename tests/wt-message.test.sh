#!/bin/zsh
# Tests for dot_local/bin/executable_wt-message: the delivery rules of a brief or a report to a
# line on another machine, against a fake hc. Run: ./tests/wt-message.test.sh
#
# hc is a fake in each scratch HOME's .local/bin, the only hc the script calls: it logs every call's
# arguments, keeps the bytes of `file write` and answers `get <address> --json` in the three shapes
# the real tool has (an agent terminal, a plain shell, an unknown terminal). The real hc is never
# run. This machine's name is what /bin/hostname -s prints; the other machine is the invented otherbox.
# The scratch folder lies under /private/tmp/claude-$UID, the one root the script sends from; copies
# of the script with its allowed= line or its lsof path rewritten reach the cases that need another.
emulate -L zsh
setopt no_unset pipe_fail

here=${0:A:h}
SRC=${0:A:h:h}
script=$SRC/dot_local/bin/executable_wt-message
[[ -f $script ]] || { print -u2 -- "missing ${script#$SRC/}"; exit 2 }
this=$(/bin/hostname -s 2>/dev/null) || this=
[[ $this =~ '^[a-z0-9][a-z0-9-]*$' ]] || { print -u2 -- "INCONCLUSIVE: this machine's name is not of the form [a-z0-9][a-z0-9-]*"; exit 2 }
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
check "the brief notification holds the return address" ends $n "report to $this/t3"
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
refuses_with "a brief without HC_TERMINAL_ID" 0 "env -u HC_TERMINAL_ID" otherbox/t7 brief msg
refuses_with "a brief with a malformed HC_TERMINAL_ID" 0 "env HC_TERMINAL_ID='t3;x'" otherbox/t7 brief msg
refuses_with "a brief with an uppercase HC_TERMINAL_ID" 0 "env HC_TERMINAL_ID=T3" otherbox/t7 brief msg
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
# a copy of the script that asks a stub instead of /bin/hostname
for nm in 'Bad Name' ''; do
  newworld name
  printf '#!/bin/sh\nprintf "%%s" "%s"\n' "$nm" > $world/hostname; chmod 755 $world/hostname
  sed "s|/bin/hostname|$world/hostname|" $script > $world/wm; chmod 755 $world/wm
  out=$($world/wm otherbox/t7 brief $msg 2>&1); rc=$?
  check "a brief from a machine named '$nm': exit 1" same $rc 1
  check "a brief from a machine named '$nm': one wt-message line" one_line_refusal
  check "a brief from a machine named '$nm': nothing written, nothing sent" not grep -q '^hc' $LOG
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
for t in hc jq hostname date tr head cat; do
  printf '#!/bin/sh\necho "$0" >> "%s/ran"\nexit 1\n' $world > $hostile/$t; chmod 755 $hostile/$t
done
out=$(PATH=$hostile:$PATH_BASE $script otherbox/t7 brief $msg 2>&1); rc=$?
check "a brief under a hostile PATH still goes through" same $rc 0
check "no tool from the hostile folder runs" not test -e $world/ran
check "the notification was sent" same "$(sends)" 1

newworld zdotdir
mkdir -p $world/zd; print -r -- ": > $world/zdot-ran" > $world/zd/.zshenv
out=$(ZDOTDIR=$world/zd $script otherbox/t7 brief $msg 2>&1); rc=$?
check "a brief with ZDOTDIR set still goes through" same $rc 0
check "no startup file of ZDOTDIR runs" not test -e $world/zdot-ran
check "the notification was sent" same "$(sends)" 1

check "no call to hc ever carries --force" not grep -q -- --force $root/*/state/log

print -- "$passed/$total passed"
(( passed == total ))
