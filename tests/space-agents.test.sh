#!/bin/zsh
# Tests for bin/space-agents (`up` and `park`): the labels of a space's terminals, answered from the hc
# stub (tests/fixtures/herdr-app/stubs). Run: ./tests/space-agents.test.sh
#
# hc is a stub linked into the scratch HOME's .local/bin, the first folder of the PATH
# the subject pins; every call lands in one log, so what is asserted is what was typed and labeled.
# The real hc is never run, and neither is anything under the real HOME or state. The subject runs as a
# copy beside copies of the two helpers it finds next to itself, under their deployed names.
# test-slow  # 122 s on 2026-12-31
# test-parts: 4
emulate -L zsh
setopt no_unset pipe_fail no_bg_nice
PATH=/usr/bin:$PATH  # the system jq: a mise shim reads the real home's config, which this suite never touches

here=${0:A:h}
SRC=${0:A:h:h}
bins=$SRC/dot_config/herdr-app/bin
stubs=$here/fixtures/herdr-app/stubs
for f in $bins/executable_{space-agents,session-running,session-written} $stubs/{hc,ps,mandate,xreview-rpc} $here/section.sh; do
  [[ -f $f ]] || { print -u2 -- "missing ${f#$SRC/}"; exit 2 }
done
source $here/section.sh
root=$(mktemp -d "${TMPDIR:-/tmp}/space-agents-tests.XXXXXX") || exit 1
root=${root:A}
trap 'rm -f $root/*/state/hold-send(N); rm -rf "$root"' EXIT
unset HC_TERMINAL_SOCKET

typeset -i passed=0 total=0
exec 9>&1  # check reports here, so a check called with its output redirected still counts for run.sh
check() { # <description> <command...>: passes when the command succeeds
  local what=$1; shift
  (( ++total ))
  if "$@"; then (( ++passed )); print -u9 -- "  PASS: $what"; else print -u9 -- "  FAIL: $what"; fi
}
did() { grep -qxF -- "$1" "$STUB_LOG" }
not_did() { ! did "$1" }
count() { grep -c -- "$1" "$STUB_LOG" || true }  # lines matching a pattern
counts() { test "$(count "$1")" = "$2" }
out_is() { test "$(<$world/out)" = "$1" }
err_is() { test "$(<$world/err)" = "$1" }
rc_is() { test "$rc" = "$1" }

# The script's own two pauses, 0.5 s between two keys and 1 s between two looks, are cut short: what changes
# between two looks does so at the stub hc's Nth call, never with time, and the cases count looks and keys.
print -r -- $'#!/bin/sh\ncase $1 in 0.5|1) set -- 0.02 ;; esac\nexec /bin/sleep "$@"' > $root/sleep; chmod 755 $root/sleep

# newworld <name> — a scratch HOME, state and config; the space sp1 lists terminals t1 and t2.
newworld() {
  world=$root/$1; mkdir -p $world/home/.local/bin $world/state $world/config/herdr-app
  export HOME=$world/home XDG_STATE_HOME=$world/home/.local/state XDG_CONFIG_HOME=$world/config
  export STUB_DIR=$world/state STUB_LOG=$world/state/log
  export HC_TERMINAL_ID=t9 HC_SCOPE=space SPACE_AGENTS_WAIT=1 SPACE_AGENTS_RUNG_WAIT=1 HERDR_APP_HOME=$world/happ
  unset SPACE_AGENTS_LOCK_WAIT STUB_HOLD_SEND STUB_HOLD_KEYS
  local s; for s in hc ps mandate xreview-rpc; do ln -s $stubs/$s $HOME/.local/bin/$s; done
  ln -s $root/sleep $HOME/.local/bin/sleep
  mkdir -p $HOME/.config/herdr-app/bin
  for s in space-agents session-running session-written; do cp $bins/executable_$s $HOME/.config/herdr-app/bin/$s; done
  subject=$HOME/.config/herdr-app/bin/space-agents
  # the agents' programs, first on the PATH the subject pins: what it types is their absolute path
  local p; for p in claude codex; do print -r -- $'#!/bin/sh\nexit 0' > $HOME/.local/bin/$p; chmod 755 $HOME/.local/bin/$p; done
  print -r -- $'# the Codex pane command\n\ncodex --test-flag one' > $XDG_CONFIG_HOME/herdr-app/codex-pane-command
  lockfile=$XDG_STATE_HOME/herdr-app/space-agents.lock
  : > $STUB_LOG
  terminals t1 t2
}
# terminals <t>… — what `hc ls` answers: the stub does not filter, the subject must ask for the space.
terminals() {
  local t; for t; do print -r -- $t; done |
    jq -Rn '{terminals: [inputs | {address: ., agent: null, cwd: "/r", state: "idle", status: null, turn: null, where: "local"}]}' \
      > $STUB_DIR/hc-ls.json
}
# get_json <t> <label|""> <pid> <fg pid> <fg name> <status app|""> — what `hc get <t> --json` answers.
get_json() {
  jq -n --arg l "$2" --argjson pid $3 --argjson fpid $4 --arg fname "$5" --arg app "$6" '{
    pid: $pid, labels: (if $l == "" then {} else {"michael.agent": $l} end),
    foreground: {argv: [$fname], cwd: "/", name: $fname, pid: $fpid},
    status: (if $app == "" then null else {app: $app, state: "idle"} end)}' > $STUB_DIR/$1
}
label_of() { jq -nc --arg s "$1" --arg c "$2" '{start: $s, cwd: $c}' }
app_of() { [[ $1 == claude ]] && print -r -- claude-code || print -r -- codex }
# slot <t> <claude|codex> <cwd> [shell] — a bare slot with a shell in front; its send brings the agent.
slot() {
  local lab; lab=$(label_of $2 $3)
  get_json get-$1.json "$lab" 100 100 ${4:-zsh} ""
  get_json sent-$1.json "$lab" 100 200 $2 "$(app_of $2)"
}
run_up() { "$subject" "$@" >$world/out 2>$world/err; rc=$? }
no_send_in() { ! grep -q '^hc-args \[send\]' $1 2>/dev/null }
# sent_after_keys <t> — the Ctrl+C for <t> is logged, and the send for it comes after it
sent_after_keys() {
  local k s
  k=$(grep -n "^hc-args \[keys\] \[$1\] \[ctrl+c\]\$" $STUB_LOG | head -1 | cut -d: -f1)
  s=$(grep -n "^hc-args \[send\] \[$1\] " $STUB_LOG | head -1 | cut -d: -f1)
  [[ -n $k && -n $s ]] && (( k < s ))
}
sends() { count '^hc-args \[send\]' }
labelings() { count '^hc-args \[label\]' }
# waitfor <file> — a marker, for 10 seconds at most.
waitfor() { local i; for i in {1..100}; do [[ -e $1 ]] && return 0; sleep 0.1; done; return 1 }

cid1=11111111-1111-4111-8111-111111111111
cid2=22222222-2222-4222-8222-222222222222
cid3=33333333-3333-4333-8333-333333333333
# agent <t> <claude|codex> <pid> <fg pid> <cwd> <title> — an idle agent in front of its shell. keyed-<t>.json is what the
# second Ctrl+C leaves: the shell back in front.
agent() {
  jq -n --argjson pid $3 --argjson fpid $4 --arg name $2 --arg cwd $5 --arg title "$6" --arg sapp $(app_of $2) '{
    pid: $pid, labels: {}, title: $title,
    foreground: {argv: [$name], cwd: $cwd, name: $name, pid: $fpid}, status: {app: $sapp, state: "idle"}}' > $STUB_DIR/get-$1.json
  jq -n --argjson pid $3 --arg cwd $5 '{foreground: {argv: ["zsh"], cwd: $cwd, name: "zsh", pid: $pid}, status: null, title: ""}' \
    > $STUB_DIR/keyed-$1.json
}
# record <t> <claude|codex> <id> — the resume mod's record of a terminal, with the fields it adds to a park record
record() {
  local f=$HERDR_APP_HOME/shared.json cmd
  [[ $2 == claude ]] && cmd="'claude' '--resume' '$3'" || cmd="'codex' 'resume' '$3'"
  [[ -f $f ]] || print -r -- '{"resume.sessions":{}}' > $f
  jq --arg t $1 --arg app $2 --arg id $3 --arg cmd $cmd --arg fresh "'$2'" \
    '.["resume.sessions"][$t] = {app: $app, id: $id, cwd: "/r", cmd: $cmd, fresh: $fresh, pid: 1, quit: false, sent: 0}' $f > $f.new &&
    mv $f.new $f
}
# child <t> <parent> — a sub-agent terminal, as its own hc get answers (the listing carries no parent)
child() { jq -n --arg p $2 '{pid: 700, labels: {}, parent: $p, foreground: {name: "claude", pid: 701, cwd: "/"}, status: null}' > $STUB_DIR/get-$1.json }
edit() { jq "$2" $STUB_DIR/$1 > $STUB_DIR/$1.new && mv $STUB_DIR/$1.new $STUB_DIR/$1 }
# parkworld <name> — an idle Claude t1 and an idle Codex t2, each with a session and a record
parkworld() {
  newworld $1
  mkdir -p $HERDR_APP_HOME $world/r1 $world/r2 $HOME/.claude/sessions
  print -r -- "{\"sessionId\":\"$cid1\"}" > $HOME/.claude/sessions/101.json
  agent t1 claude 100 101 $world/r1 ""
  agent t2 codex 200 201 $world/r2 "${cid2[1,29]}... | task | $world/r2"
  record t1 claude $cid1
  record t2 codex $cid2
}
parkcase() { parkworld pk-${1// /-}; casename=$1 }
run_park() { run_up park sp1 }
label_gone() { jq -e '.labels["michael.agent"] == null' $STUB_DIR/get-$1.json >/dev/null }
label_is_park() { jq -e '.labels["michael.agent"] | fromjson | .park | keys == ["app", "cmd", "cwd", "fresh", "id"]' $STUB_DIR/get-$1.json >/dev/null }
keys_of() { count "^hc-args \[keys\] \[$1\] \[ctrl+c\]\$" }
# first_before <a> <b> — the first log line matching a comes before the first matching b
first_before() {
  local a b
  a=$(grep -n -- "$1" $STUB_LOG | head -1 | cut -d: -f1); b=$(grep -n -- "$2" $STUB_LOG | head -1 | cut -d: -f1)
  [[ -n $a && -n $b ]] && (( a < b ))
}
# kept <t> <line> — <t> was kept with <line>, nothing labeled or keyed for it, the other terminal parked
kept() {
  local want
  [[ $1 == t1 ]] && want="$2"$'\n'"t2: parked codex" || want="t1: parked claude"$'\n'"$2"
  check "$casename: $2" out_is $want
  check "$casename: exit 0" rc_is 0
  check "$casename: no label and no key for $1" test "$(count "^hc-args \[label\] \[$1\]")$(count "^hc-args \[keys\] \[$1\]")" = 00
}
parked_both() {
  check "$casename: both parked" out_is $'t1: parked claude\nt2: parked codex'
  check "$casename: exit 0" rc_is 0
}

if section; then
# --- no label anywhere --------------------------------------------------------------------------
newworld nolabel
get_json get-t1.json "" 100 100 zsh ""
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "no label: no output, exit 0" out_is ""
check "no label: exit 0" rc_is 0
check "no label: nothing typed or labeled" test "$(sends)$(labelings)" = 00
check "no label: the terminals are listed for the space, once" counts '^hc ls ' 1
check "no label: the listing asks for the space's label" did "hc ls --json --label herdr.space=sp1 id=unset scope=unset"
check "no label: the lock is never taken (no lock file)" test ! -e $lockfile

# --- a claude and a codex slot ------------------------------------------------------------------
newworld both
slot t1 claude /r
slot t2 codex /r -zsh
run_up up sp1
check "both: exit 0" rc_is 0
check "both: the lock file is created" test -f $lockfile
check "both: one line per slot" out_is $'t1: started claude\nt2: started codex'
check "both: claude typed after a cd" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude']"
check "both: the Codex pane command typed after a cd" did "hc-args [send] [t2] [cd '/r' && '$HOME/.local/bin/codex' --test-flag one]"
check "both: exactly two sends" counts '^hc-args \[send\]' 2
check "both: both listings, the one before the lock and the one under it, ask for the space" counts '^hc ls --json --label herdr.space=sp1 ' 2
check "both: no other listing" counts '^hc ls ' 2
check "both: Ctrl+C before each send, to clear what a person left on the line" test "$(grep -c '^hc-args \[keys\] \[t[12]\] \[ctrl+c\]$' $STUB_LOG)" = 2
check "both: t1 gets Ctrl+C, then its command" sent_after_keys t1
check "both: t2 gets Ctrl+C, then its command" sent_after_keys t2
check "both: t1's label removed" did "hc-args [label] [t1] [michael.agent=]"
check "both: t2's label removed" did "hc-args [label] [t2] [michael.agent=]"
check "both: every hc call drops the caller's identity" test "$(grep '^hc ' $STUB_LOG | grep -vc 'id=unset scope=unset')" = 0
check "both: the caller's identity was set" test "$HC_TERMINAL_ID/$HC_SCOPE" = t9/space
sends_before=$(sends)
run_up up sp1
check "both, run again: nothing left to do" out_is ""
check "both, run again: nothing more typed" test "$(sends)" = $sends_before

# --- a folder with a space and a quote ----------------------------------------------------------
newworld quoted
slot t1 claude "/r/a b'c"
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "quoted cwd: typed in single quotes, a quote as '\\'' " did "hc-args [send] [t1] [cd '/r/a b'\\''c' && '$HOME/.local/bin/claude']"
check "quoted cwd: started" out_is "t1: started claude"

# a `!` is history expansion in the interactive zsh that receives the text, a quote and a space are not safe bare
newworld bang
bangdir="$world/r/f!m a b'c"; mkdir -p $bangdir
slot t1 claude $bangdir
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "bang cwd: started" out_is "t1: started claude"
sent_cmd() { sed -n 's/^hc-args \[send\] \[t1\] \[\(.*\)\]$/\1/p' $STUB_LOG }
check "bang cwd: typed in single quotes" test "$(sent_cmd)" = "cd '$world/r/f!m a b'\\''c' && '$HOME/.local/bin/claude'"
typed=$(sent_cmd)
here_out=$(print -r -- "${typed%\'$HOME/.local/bin/claude\'}"'print -r -- "landed:$PWD"' | zsh -fis 2>$world/ishell-err)
check "bang cwd: an interactive zsh lands in the folder" test "$here_out" = "landed:$bangdir"
check "bang cwd: ...with no event not found" test "$(grep -c 'event not found' $world/ishell-err)" = 0

# --- the programs are resolved on the pinned PATH, not by the receiving shell --------------------
newworld hostile
slot t1 claude /r
slot t2 codex /r
mkdir -p $world/evil; for p in claude codex; do print -r -- $'#!/bin/sh\nexit 0' > $world/evil/$p; chmod 755 $world/evil/$p; done
PATH=$world/evil:$PATH run_up up sp1
check "hostile PATH: started" out_is $'t1: started claude\nt2: started codex'
check "hostile PATH: Claude typed as the trusted absolute path" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude']"
check "hostile PATH: Codex typed as the trusted absolute path, the rest of the line kept" did "hc-args [send] [t2] [cd '/r' && '$HOME/.local/bin/codex' --test-flag one]"
check "hostile PATH: nothing typed names the hostile folder" test "$(grep -c "$world/evil" $STUB_LOG)" = 0

newworld noprog
slot t1 codex /r
slot t2 codex /r
print -r -- 'nosuchagent --flag one' > $XDG_CONFIG_HOME/herdr-app/codex-pane-command
run_up up sp1
check "no such program: each terminal named, label kept" out_is $'t1: cannot read it (no nosuchagent on the trusted PATH)\nt2: cannot read it (no nosuchagent on the trusted PATH)'
check "no such program: exit 1, nothing typed, no label call" test "$rc$(sends)$(labelings)" = 100

newworld slashprog
slot t1 codex /r
print -r -- '/opt/elsewhere/codex --flag one' > $XDG_CONFIG_HOME/herdr-app/codex-pane-command
run_up up sp1
check "a first word with a slash: typed as is" did "hc-args [send] [t1] [cd '/r' && /opt/elsewhere/codex --flag one]"

# --- the agent never reports --------------------------------------------------------------------
newworld silent
slot t1 claude /r
rm $STUB_DIR/sent-t1.json
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "silent: named, label kept" out_is "t1: not started in 1 s; its label is kept"
check "silent: exit 1" rc_is 1
check "silent: command typed once" counts '^hc-args \[send\]' 1
check "silent: no label call" counts '^hc-args \[label\]' 0

# --- the agent reports on a later poll ----------------------------------------------------------
newworld later
slot t1 claude /r
get_json get-t2.json "" 101 101 zsh ""
print 3 > $STUB_DIR/sent-t1.after
export SPACE_AGENTS_WAIT=5
run_up up sp1
check "later poll: started once it reports" out_is "t1: started claude"
check "later poll: exit 0" rc_is 0
check "later poll: a look before the lock, one under it, one before the keys, then polled until the third answer" counts '^hc get t1 ' 6
check "later poll: label removed once" counts '^hc-args \[label\]' 1

newworld later2
slot t1 claude /r
get_json get-t2.json "" 101 101 zsh ""
print 2 > $STUB_DIR/sent-t1.after
run_up up sp1
check "second poll, wait 1: started" out_is "t1: started claude"
check "second poll, wait 1: exit 0" rc_is 0

newworld wait0
slot t1 claude /r
get_json get-t2.json "" 101 101 zsh ""
print 2 > $STUB_DIR/sent-t1.after
export SPACE_AGENTS_WAIT=0
run_up up sp1
check "wait 0: one poll, then named" out_is "t1: not started in 0 s; its label is kept"
check "wait 0: exit 1" rc_is 1
check "wait 0: label kept" counts '^hc-args \[label\]' 0

# --- an agent started by hand -------------------------------------------------------------------
newworld byhand
lab=$(label_of claude /r)
get_json get-t1.json "$lab" 100 200 claude claude-code
lab=$(label_of codex /r)
get_json get-t2.json "$lab" 101 300 node codex
run_up up sp1
check "by hand: labels go, apps named" out_is $'t1: label removed, claude already runs\nt2: label removed, codex already runs'
check "by hand: exit 0" rc_is 0
check "by hand: nothing typed" counts '^hc-args \[send\]' 0
check "by hand: both labels removed" test "$(labelings)" = 2
check "by hand: no Ctrl+C sent to a running agent" counts '^hc-args \[keys\]' 0

newworld byhand2
lab=$(label_of codex /r)
get_json get-t1.json "$lab" 100 200 claude ""
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "by hand, no status yet: the foreground name tells" out_is "t1: label removed, claude already runs"
check "by hand, no status yet: nothing typed" counts '^hc-args \[send\]' 0
check "by hand, no status yet: no Ctrl+C sent to a running agent" counts '^hc-args \[keys\]' 0

# --- another program in front -------------------------------------------------------------------
newworld vim
lab=$(label_of claude /r)
get_json get-t1.json "$lab" 100 300 vim ""
get_json get-t2.json "$lab" 101 101 vim ""
run_up up sp1
check "vim: named, label kept (a child of the shell; and exec'd over it)" out_is $'t1: kept, vim is running there\nt2: kept, vim is running there'
check "vim: exit 1" rc_is 1
check "vim: nothing typed, no label call" test "$(sends)$(labelings)" = 00
check "vim: no Ctrl+C sent to the program in front" counts '^hc-args \[keys\]' 0

newworld nested
lab=$(label_of claude /r)
get_json get-t1.json "$lab" 100 300 zsh ""
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "nested shell: another process is in front, named" out_is "t1: kept, zsh is running there"
check "nested shell: exit 1, nothing typed" test "$rc$(sends)" = 10
check "nested shell: no Ctrl+C sent to the program in front" counts '^hc-args \[keys\]' 0

# --- no process ---------------------------------------------------------------------------------
newworld noproc
lab=$(label_of claude /r)
jq -n --arg l "$lab" '{pid: 100, labels: {"michael.agent": $l}, status: null}' > $STUB_DIR/get-t1.json
jq -n --arg l "$lab" '{labels: {"michael.agent": $l}, foreground: {name: "zsh", pid: 100}, status: null}' > $STUB_DIR/get-t2.json
run_up up sp1
check "no process: named when the answer has no foreground or no pid" out_is $'t1: cannot read it (no process)\nt2: cannot read it (no process)'
check "no process: exit 1, nothing typed" test "$rc$(sends)" = 10
check "no process: no Ctrl+C sent" counts '^hc-args \[keys\]' 0

# --- the listing fails --------------------------------------------------------------------------
newworld lsfail
slot t1 claude /r
: > $STUB_DIR/hc-ls-fail
run_up up sp1
check "ls fails: exit 1" rc_is 1
check "ls fails: named on stderr" err_is "space-agents: cannot list the terminals of sp1"
check "ls fails: no stdout, nothing typed" test "$(<$world/out)$(sends)" = 0

# --- labels of the wrong shape ------------------------------------------------------------------
newworld refused
get_json get-t1.json "not json" 100 100 zsh ""
get_json get-t2.json '{"start":"bash","cwd":"/r"}' 101 101 zsh ""
get_json get-t3.json '{"start":"claude","cwd":"r"}' 102 102 zsh ""
get_json get-t4.json '{"start":"claude","cwd":"/r","extra":1}' 103 103 zsh ""
get_json get-t5.json '{"park":{"app":"claude","id":"x","cwd":"/r","cmd":"claude","fresh":false}}' 104 104 zsh ""
terminals t1 t2 t3 t4 t5
run_up up sp1
check "refused: each named with its reason" out_is "t1: label refused (not JSON)
t2: label refused (start is not claude or codex)
t3: label refused (cwd is not an absolute path without control characters)
t4: label refused (not exactly start and cwd)
t5: label refused (not a valid park record)"
check "refused: exit 1, nothing typed, no label call" test "$rc$(sends)$(labelings)" = 100
check "refused: no Ctrl+C sent" counts '^hc-args \[keys\]' 0

# --- values that command substitution would trim, or a terminal would read as keys ---------------
newworld trailing
get_json get-t1.json "$(label_of claude $'/r/project\n')" 100 100 zsh ""
get_json get-t2.json "$(label_of $'claude\n' /r)" 101 101 zsh ""
get_json get-t3.json "$(label_of claude $'/r/a\tb')" 102 102 zsh ""
get_json get-t4.json "$(label_of claude $'/r/a\x7fb')" 103 103 zsh ""
get_json get-t5.json '{"start":"claude","cwd":5}' 104 104 zsh ""
get_json get-t6.json '{"start":["claude"],"cwd":"/r"}' 105 105 zsh ""
get_json get-t7.json '{"start":"other","cwd":"/r/a\tb"}{"start":"codex","cwd":"/r"}' 106 106 zsh ""
get_json get-t8.json '{"start":"codex","cwd":"/r"} {"start":"claude","cwd":"/r"}' 107 107 zsh ""
get_json get-t9.json '[{"start":"claude","cwd":"/r"}]' 108 108 zsh ""
terminals t1 t2 t3 t4 t5 t6 t7 t8 t9
run_up up sp1
check "trailing newline, control characters, other types: each refused with its reason" out_is "t1: label refused (cwd is not an absolute path without control characters)
t2: label refused (start is not claude or codex)
t3: label refused (cwd is not an absolute path without control characters)
t4: label refused (cwd is not an absolute path without control characters)
t5: label refused (cwd is not an absolute path without control characters)
t6: label refused (start is not claude or codex)
t7: label refused (not one JSON object)
t8: label refused (not one JSON object)
t9: label refused (not one JSON object)"
check "trailing newline, control characters, other types: exit 1, nothing typed, no label call" test "$rc$(sends)$(labelings)" = 100

# --- hc get fails for one terminal --------------------------------------------------------------
newworld getfail
slot t2 codex /r
: > $STUB_DIR/fail-t1
run_up up sp1
check "get fails: the terminal is named, the other started" out_is $'t1: cannot read it (hc get failed)\nt2: started codex'
check "get fails: exit 1" rc_is 1
check "get fails: t2 typed and unlabeled" test "$(sends)$(labelings)" = 11

# --- Ctrl+C fails for one terminal --------------------------------------------------------------
newworld keysfail
slot t1 claude /r
slot t2 codex /r
: > $STUB_DIR/keysfail-t1
run_up up sp1
check "keys fails: the terminal is named, the other started" out_is $'t1: cannot read it (hc keys failed)\nt2: started codex'
check "keys fails: exit 1" rc_is 1
check "keys fails: nothing sent to t1, label kept" test "$(count '^hc-args \[send\] \[t1\]')$(count '^hc-args \[label\] \[t1\]')" = 00
check "keys fails: t2 typed and unlabeled" test "$(count '^hc-args \[send\] \[t2\]')$(count '^hc-args \[label\] \[t2\]')" = 11

# --- tcsh does not keep single-quoted text literal (history expansion) ---------------------------
newworld tcsh
slot t1 claude /r tcsh
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "tcsh: kept like any other program in front" out_is "t1: kept, tcsh is running there"
check "tcsh: exit 1, nothing typed, no keys, no label call" test "$rc$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 1000

# --- fish reads a backslash in single quotes as an escape ---------------------------------------
newworld fish
slot t1 claude /r fish
get_json get-t2.json "" 101 101 zsh ""
run_up up sp1
check "fish: kept like any other program in front" out_is "t1: kept, fish is running there"
check "fish: exit 1, nothing typed, no keys, no label call" test "$rc$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 1000

# --- a terminal that closed since the listing ---------------------------------------------------
newworld gone
slot t2 codex /r
: > $STUB_DIR/gone-t1
run_up up sp1
check "gone: no line for it, the other started" out_is "t2: started codex"
check "gone: exit 0" rc_is 0

# --- no label while another run holds the lock ---------------------------------------------------
newworld nolabel-locked
get_json get-t1.json "" 100 100 zsh ""
get_json get-t2.json "" 101 101 zsh ""
: > $STUB_DIR/gone-t2
mkdir -p ${lockfile:h}; : > $lockfile
zsh -c 'zmodload zsh/system; zsystem flock -f fd "$1" && touch "$2" && sleep 4' _ $lockfile $world/ready &
holder=$!
waitfor $world/ready
export SPACE_AGENTS_LOCK_WAIT=1
run_up up sp1
unset SPACE_AGENTS_LOCK_WAIT
check "no label, lock held: exit 0 at once, without the lock" rc_is 0
check "no label, lock held: nothing printed" test "$(<$world/out)$(<$world/err)" = ""
check "no label, lock held: nothing typed, no label call" test "$(sends)$(labelings)" = 00
check "no label, lock held: a terminal that closed counts as unlabeled" counts '^hc get t2 ' 1
kill $holder 2>/dev/null; wait $holder 2>/dev/null

newworld unreadable-locked
get_json get-t1.json "" 100 100 zsh ""
: > $STUB_DIR/fail-t2
mkdir -p ${lockfile:h}; : > $lockfile
zsh -c 'zmodload zsh/system; zsystem flock -f fd "$1" && touch "$2" && sleep 4' _ $lockfile $world/ready &
holder=$!
waitfor $world/ready
export SPACE_AGENTS_LOCK_WAIT=1
run_up up sp1
unset SPACE_AGENTS_LOCK_WAIT
check "unreadable terminal, lock held: not trusted, waits for the lock" err_is "space-agents: another run holds the lock"
check "unreadable terminal, lock held: exit 1" rc_is 1
kill $holder 2>/dev/null; wait $holder 2>/dev/null

# --- the lock -----------------------------------------------------------------------------------
newworld locked
slot t1 claude /r
slot t2 codex /r
mkdir -p ${lockfile:h}; : > $lockfile
zsh -c 'zmodload zsh/system; zsystem flock -f fd "$1" && touch "$2" && sleep 3' _ $lockfile $world/ready &
holder=$!
waitfor $world/ready
export SPACE_AGENTS_LOCK_WAIT=1
run_up up sp1
unset SPACE_AGENTS_LOCK_WAIT
check "lock held: exit 1" rc_is 1
check "lock held: named on stderr" err_is "space-agents: another run holds the lock"
check "lock held: nothing typed" counts '^hc-args \[send\]' 0
kill $holder 2>/dev/null; wait $holder 2>/dev/null

# --- a lock that is let go in time ----------------------------------------------------------------
newworld lockwait
slot t1 claude /r
slot t2 codex /r
mkdir -p ${lockfile:h}; : > $lockfile
zsh -c 'zmodload zsh/system; zsystem flock -f fd "$1" && touch "$2" && sleep 1' _ $lockfile $world/ready &
holder=$!
waitfor $world/ready
export SPACE_AGENTS_LOCK_WAIT=5
run_up up sp1
unset SPACE_AGENTS_LOCK_WAIT
wait $holder 2>/dev/null
check "lock wait: the run waits and starts both" out_is $'t1: started claude\nt2: started codex'
check "lock wait: exit 0" rc_is 0
check "lock wait: one send per slot" counts '^hc-args \[send\]' 2

# --- two runs that overlap ----------------------------------------------------------------------
newworld overlap
slot t1 claude /r
slot t2 codex /r
: > $STUB_DIR/hold-send
( STUB_HOLD_SEND=1 "$subject" up sp1 >$world/outA 2>$world/errA; print -r -- $? > $world/rcA ) &
runner=$!
waitfor $STUB_DIR/sending-t1
export STUB_LOG=$world/log-b SPACE_AGENTS_LOCK_WAIT=1
run_up up sp1
export STUB_LOG=$world/state/log; unset SPACE_AGENTS_LOCK_WAIT
check "overlap, while A sends: B is refused" err_is "space-agents: another run holds the lock"
check "overlap, while A sends: B exits 1" rc_is 1
check "overlap, while A sends: B sends nothing" no_send_in $world/log-b
rm -f $STUB_DIR/hold-send
wait $runner
check "overlap: A started both" test "$(<$world/outA)" = $'t1: started claude\nt2: started codex'
check "overlap: A exits 0" test "$(<$world/rcA)" = 0
run_up up sp1
check "overlap, B again: no output, exit 0" test "$(<$world/out)$rc" = 0
check "overlap: one send per slot in all" counts '^hc-args \[send\]' 2

# --- park ---------------------------------------------------------------------------------------
parkcase "both idle"
run_park
parked_both
check "both idle: t1's label is written before its first key" first_before '^hc-args \[label\] \[t1\] ' '^hc-args \[keys\] \[t1\] '
check "both idle: t2's label is written before its first key" first_before '^hc-args \[label\] \[t2\] ' '^hc-args \[keys\] \[t2\] '
want1=$(jq -c '{park: (.["resume.sessions"].t1 | {app, id, cwd, cmd, fresh})}' $HERDR_APP_HOME/shared.json)
want2=$(jq -c '{park: (.["resume.sessions"].t2 | {app, id, cwd, cmd, fresh})}' $HERDR_APP_HOME/shared.json)
check "both idle: t1's label is exactly the record's five keys" did "hc-args [label] [t1] [michael.agent=$want1]"
check "both idle: t2's label is exactly the record's five keys" did "hc-args [label] [t2] [michael.agent=$want2]"
check "both idle: two Ctrl+C for each terminal" test "$(keys_of t1)$(keys_of t2)" = 22
check "both idle: the labels stay" test "$(label_is_park t1 && label_is_park t2 && print yes)" = yes
check "both idle: mandate asked in the agent's own folder" did "mandate status cwd=$world/r1"
check "both idle: mandate asked in the Codex agent's folder" did "mandate status cwd=$world/r2"
check "both idle: the Codex thread asked by the record's full id, its title holding a prefix" did "xreview-rpc thread-status --thread $cid2"
check "both idle: every hc call drops the caller's identity" test "$(grep '^hc ' $STUB_LOG | grep -vc 'id=unset scope=unset')" = 0
check "both idle: the lock file is created" test -f $lockfile

# a root process whose name cannot be read is no shell: the run goes on to the next terminal
parkcase "root name unreadable"; : > $STUB_DIR/commfail-100; run_park
kept t1 "t1: kept, no shell under it"
parkcase "root name unreadable at the rung"; print -r -- ": > $STUB_DIR/commfail-100" > $STUB_DIR/labeled-t1.sh; run_park
check "root name unreadable at the rung: named, the run goes on" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "root name unreadable at the rung: no key, label removed" test "$(keys_of t1)$(label_gone t1 && print gone)" = 0gone
parkcase "no process after the label"; print '{"pid":null,"foreground":null}' > $STUB_DIR/labeled-t1.json; run_park
check "no process after the label: the run goes on to t2" grep -qx 't2: parked codex' $world/out
check "no process after the label: no key, label removed" test "$(keys_of t1)$(label_gone t1 && print gone)" = 0gone
parkcase "working"; edit get-t1.json '.status.state = "working"'; run_park
kept t1 "t1: kept, it is working"
parkcase "blocked"; edit get-t1.json '.status.state = "blocked"'; run_park
kept t1 "t1: kept, it is blocked"
parkcase "done"; edit get-t1.json '.status.state = "done"'; run_park
parked_both
parkcase "no status"; edit get-t1.json '.status = null'; run_park
kept t1 "t1: kept, it is unknown"
parkcase "status of another app"; edit get-t1.json '.status.app = "codex"'; run_park
kept t1 "t1: kept, it is unknown"
parkcase "status without an app"; edit get-t1.json 'del(.status.app)'; run_park
kept t1 "t1: kept, it is unknown"
parkcase "root is the agent"; print claude > $STUB_DIR/comm-100; run_park
kept t1 "t1: kept, no shell under it"
parkcase "login shell root"; print -- -zsh > $STUB_DIR/comm-100; run_park
parked_both
parkcase "mandate active"; print 'active docs/spec.md since 2026-12-18' > $STUB_DIR/mandate-out.r1; run_park
kept t1 "t1: kept, its checkout's mandate is active"
parkcase "mandate ended"; print 'ended pr https://x at 2026-12-18' > $STUB_DIR/mandate-out.r1; run_park
parked_both
parkcase "mandate fails"; print 1 > $STUB_DIR/mandate-rc.r1; run_park
kept t1 "t1: kept, its checkout's mandate cannot be read"
parkcase "mandate in a folder that is gone"; edit get-t1.json '.foreground.cwd = "/nonexistent-dir"'; run_park
kept t1 "t1: kept, its checkout's mandate cannot be read"
parkcase "no folder of its own"; edit get-t1.json '.foreground.cwd = ""'; run_park
kept t1 "t1: kept, its checkout's mandate cannot be read"
check "no folder: mandate was not run for it (t2's two runs only)" counts '^mandate ' 2
parkcase "a folder missing from the answer"; edit get-t1.json 'del(.foreground.cwd)'; run_park
kept t1 "t1: kept, its checkout's mandate cannot be read"
check "missing folder: mandate was not run for it (t2's two runs only)" counts '^mandate ' 2
parkcase "the checks run in order"
edit get-t1.json '.status.state = "working"'; print 'active docs/spec.md since now' > $STUB_DIR/mandate-out.r1; print '300 101 zsh' > $STUB_DIR/ps-all
run_park
kept t1 "t1: kept, it is working"
check "order: the mandate of a working agent is never asked" counts "^mandate status cwd=$world/r1\$" 0
check "order: its processes are never listed" counts '^ps -axo' 0
parkcase "mandate says something else"; print 'corrupt /x' > $STUB_DIR/mandate-out.r1; run_park
kept t1 "t1: kept, its checkout's mandate cannot be read"
parkcase "a shell child"; print '300 101 zsh' > $STUB_DIR/ps-all; run_park
kept t1 "t1: kept, a command is running in it"
parkcase "a login shell child"; print '300 101 -bash' > $STUB_DIR/ps-all; run_park
kept t1 "t1: kept, a command is running in it"
parkcase "a sandbox-exec child"; print '300 101 /usr/bin/sandbox-exec' > $STUB_DIR/ps-all; run_park
kept t1 "t1: kept, a command is running in it"
parkcase "a node child alone"; print '300 101 node' > $STUB_DIR/ps-all; run_park
parked_both
parkcase "a shell child of another process"; print '300 555 zsh' > $STUB_DIR/ps-all; run_park
parked_both
parkcase "a live sub-agent terminal"
child t7 t1; print '{"terminals":[{"address":"t1"},{"address":"t7"}]}' > $STUB_DIR/hc-ls-all.json
run_park
kept t1 "t1: kept, a sub-agent terminal is open"
section_end; fi
if section; then
parkcase "a listed terminal of nobody"
child t7 t5; print '{"terminals":[{"address":"t1"},{"address":"t7"}]}' > $STUB_DIR/hc-ls-all.json
run_park
parked_both
parkcase "a listed terminal of another machine"
child t7 t5; print '{"terminals":[{"address":"t1"},{"address":"otherbox/t7"},{"address":"t7"}]}' > $STUB_DIR/hc-ls-all.json
run_park
parked_both
check "other machine: its terminals are never read" counts '^hc get otherbox/' 0
check "other machine: this machine's are, at the first look and before the rung" counts '^hc get t7 ' 2
parkcase "a listed terminal that closed since the listing"
: > $STUB_DIR/gone-t7; print '{"terminals":[{"address":"t1"},{"address":"t7"}]}' > $STUB_DIR/hc-ls-all.json
run_park
parked_both
parkcase "a listed terminal that cannot be read"
: > $STUB_DIR/fail-t7; print '{"terminals":[{"address":"t1"},{"address":"t7"}]}' > $STUB_DIR/hc-ls-all.json
run_park
kept t1 "t1: kept, its processes cannot be read"
parkcase "ps fails"; : > $STUB_DIR/ps-fail; run_park
kept t1 "t1: kept, its processes cannot be read"
parkcase "no id in the title"; edit get-t2.json '.title = "no id here"'; run_park
kept t2 "t2: kept, its session cannot be read"
parkcase "a full id title"; edit get-t2.json ".title = \"$cid2\""; run_park
parked_both
check "full id title: the thread asked by that id" did "xreview-rpc thread-status --thread $cid2"
parkcase "a full id then a name"; edit get-t2.json ".title = \"$cid2 | task | /r\""; run_park
parked_both
parkcase "a prefix of a record's id"; edit get-t2.json ".title = \"${cid2[1,29]}... | task | /r\""; run_park
parked_both
check "prefix title: thread-status never got the prefix" counts "xreview-rpc thread-status --thread ${cid2[1,29]}\$" 0
parkcase "a 35 character prefix"; edit get-t2.json ".title = \"${cid2[1,35]}...\""; run_park
parked_both
parkcase "a title prefix of another id"; edit get-t2.json ".title = \"${cid3[1,29]}... | task | /r\""; run_park
kept t2 "t2: kept, no resume record for its session"
check "another id: the thread is never asked" counts '^xreview-rpc ' 0
parkcase "a title prefix whose record is another app"; record t2 claude $cid2; run_park
kept t2 "t2: kept, no resume record for its session"
parkcase "a title prefix with no record"; jq 'del(.["resume.sessions"].t2)' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t2 "t2: kept, no resume record for its session"
parkcase "a record that is not valid"; jq '.["resume.sessions"].t2.cmd = "'"'"'codex'"'"'; x"' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t2 "t2: kept, no resume record for its session"
parkcase "a title whose id is not at its start"; edit get-t2.json ".title = \"task ${cid2[1,29]}...\""; run_park
kept t2 "t2: kept, its session cannot be read"
parkcase "a title with a 28 character prefix"; edit get-t2.json ".title = \"${cid2[1,28]}... | task\""; run_park
kept t2 "t2: kept, its session cannot be read"
parkcase "a title with a 37 character id"; edit get-t2.json ".title = \"${cid2}2 | task\""; run_park
kept t2 "t2: kept, its session cannot be read"
parkcase "a title in upper case"; edit get-t2.json ".title = \"AAAAAAAA${cid2[9,29]}... | task\""; run_park
kept t2 "t2: kept, its session cannot be read"
parkcase "a prefix title and a busy thread"; print '{"loaded":true,"status":"active","running":true}' > $STUB_DIR/thread-$cid2; run_park
kept t2 "t2: kept, its thread is active"
parkcase "thread fails"; : > $STUB_DIR/thread-fail; run_park
kept t2 "t2: kept, its thread is unknown"
parkcase "thread active"; print '{"loaded":true,"status":"active","running":true}' > $STUB_DIR/thread-$cid2; run_park
kept t2 "t2: kept, its thread is active"
parkcase "thread without a status"; print '{"loaded":true}' > $STUB_DIR/thread-$cid2; run_park
kept t2 "t2: kept, its thread is unknown"
parkcase "thread not loaded"; print '{"loaded":false,"status":"notLoaded","running":false}' > $STUB_DIR/thread-$cid2; run_park
parked_both
section_end; fi
if section; then
parkcase "no record"; jq 'del(.["resume.sessions"].t1)' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t1 "t1: kept, no resume record for its session"
parkcase "record of another id"; record t1 claude $cid3; run_park
kept t1 "t1: kept, no resume record for its session"
parkcase "record of another app"; record t2 claude $cid2; run_park
kept t2 "t2: kept, no resume record for its session"
parkcase "no session file"; rm $HOME/.claude/sessions/101.json; run_park
kept t1 "t1: kept, no resume record for its session"
typeset -i nbad=0
for bad in "'claude'; rm -rf x" "'claude' '--resume' '$cid1'; rm -rf x" "'claude' \$(x) '$cid1'" $'\'claude\' \'--resume\' \'11111111-1111-4111-8111-111111111111\'\nrm' \
           "'claude' --resume '$cid1'" "'codex' 'resume' '$cid1'" "'claude' '--resume'" "'claude' '--resume' '$cid1' extra" \
           "'claude' 'a"$'\x03'"b' '--resume' '$cid1'" "'claude' 'a"$'\n'"b' '--resume' '$cid1'" \
           "'claude' '$cid1'" "'claude' '--resume' '$cid1' 'x'" "'claude' '--session-id' '$cid1'" \
           "'claude' '--' '--resume' '$cid1'" "'claude' '--' 'a prompt' '--resume' '$cid1'"; do
  parkcase "a record whose cmd is shell syntax, $((++nbad))"
  jq --arg c "$bad" '.["resume.sessions"].t1.cmd = $c' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json
  run_park
  kept t1 "t1: kept, no resume record for its session"
done
parkcase "a record whose fresh is shell syntax"
jq '.["resume.sessions"].t1.fresh = "'"'"'claude'"'"' && x"' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t1 "t1: kept, no resume record for its session"
parkcase "a record with a relative cwd"
jq '.["resume.sessions"].t1.cwd = "r"' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t1 "t1: kept, no resume record for its session"
parkcase "a record whose id is in upper case"
jq '.["resume.sessions"].t1.id = "AAAAAAAA-1111-4111-8111-111111111111"' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json; run_park
kept t1 "t1: kept, no resume record for its session"
parkcase "a stale label is overwritten"
edit get-t1.json '.labels["michael.agent"] = "{\"start\":\"claude\",\"cwd\":\"/r\"}"'; run_park
parked_both
check "stale label: replaced by the park label" label_is_park t1

parkcase "the agent turns working after the label"
print '{"status":{"app":"claude-code","state":"working"}}' > $STUB_DIR/labeled-t1.json; run_park
check "working after the label: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "working after the label: exit 0" rc_is 0
check "working after the label: no key for t1" counts '^hc-args \[keys\] \[t1\]' 0
check "working after the label: the label was written, then removed" test "$(count '^hc-args \[label\] \[t1\]')" = 2
check "working after the label: no park label left" label_gone t1

parkcase "hc get fails after the label"
: > $STUB_DIR/labeled-t1.getfail; run_park
check "get fails after the label: named, label removed" out_is $'t1: cannot read it (hc get failed); its park label is removed\nt2: parked codex'
check "get fails after the label: exit 1, no key for t1, no park label left" test "$rc$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 10gone

parkcase "the label cannot be removed after a change"
print '{"status":{"app":"claude-code","state":"working"}}' > $STUB_DIR/labeled-t1.json; print 2 > $STUB_DIR/labelfail-t1.after; run_park
check "change, label stuck: said so" out_is $'t1: kept, it changed while parking; its park label could not be removed\nt2: parked codex'
check "change, label stuck: exit 1, no key for t1" test "$rc$(count '^hc-args \[keys\] \[t1\]')" = 10

parkcase "a Claude session replaced after the label"
cp $HERDR_APP_HOME/shared.json $world/shared-old; record t1 claude $cid3; mv $HERDR_APP_HOME/shared.json $world/shared-new; cp $world/shared-old $HERDR_APP_HOME/shared.json
print -r -- "cp $world/shared-new $HERDR_APP_HOME/shared.json; printf '{\"sessionId\":\"$cid3\"}' > $HOME/.claude/sessions/101.json" > $STUB_DIR/labeled-t1.sh
run_park
check "Claude session replaced: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "Claude session replaced: no key for t1, the label removed" test "$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 0gone

parkcase "a Codex session replaced after the label"
cp $HERDR_APP_HOME/shared.json $world/shared-old; record t2 codex $cid3; mv $HERDR_APP_HOME/shared.json $world/shared-new; cp $world/shared-old $HERDR_APP_HOME/shared.json
print -r -- "cp $world/shared-new $HERDR_APP_HOME/shared.json" > $STUB_DIR/labeled-t2.sh
print "{\"title\":\"${cid3[1,29]}... | task | $world/r2\"}" > $STUB_DIR/labeled-t2.json
run_park
check "Codex session replaced: kept, it changed while parking" out_is $'t1: parked claude\nt2: kept, it changed while parking'
check "Codex session replaced: no key for t2, the label removed" test "$(count '^hc-args \[keys\] \[t2\]')$(label_gone t2 && print gone)" = 0gone

parkcase "a sub-agent terminal appears for the next candidate"
agent t2 claude 200 201 $world/r2 ""; print "{\"sessionId\":\"$cid2\"}" > $HOME/.claude/sessions/201.json; record t2 claude $cid2
print '{"terminals":[]}' > $STUB_DIR/hc-ls-all.json
child t7 t2; print '{"terminals":[{"address":"t7"}]}' > $STUB_DIR/hc-ls-all-2.json
run_park
check "a sub-agent terminal appears later: the second Claude is kept" out_is $'t1: parked claude\nt2: kept, a sub-agent terminal is open'
check "a sub-agent terminal appears later: exit 0, no key for t2" test "$rc$(count '^hc-args \[keys\] \[t2\]')" = 00

parkcase "a sub-agent terminal appears after the label"
print '{"terminals":[]}' > $STUB_DIR/hc-ls-all.json
child t7 t1; print '{"terminals":[{"address":"t7"}]}' > $STUB_DIR/hc-ls-all-2.json
run_park
check "a sub-agent after the label: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "a sub-agent after the label: no key for t1, the label removed" test "$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 0gone

parkcase "a thread turns active after the label"
print '{"loaded":true,"status":"active","running":true}' > $STUB_DIR/thread-$cid2-2; run_park
check "a thread turns active: kept, it changed while parking" out_is $'t1: parked claude\nt2: kept, it changed while parking'
check "a thread turns active: no key for t2, the label removed" test "$(count '^hc-args \[keys\] \[t2\]')$(label_gone t2 && print gone)" = 0gone
section_end; fi

if section; then
# what changes while the re-check reads (its mandate, its thread): the last read before the keys sees it
flipper() { print -r -- "jq '$3' $STUB_DIR/$2 > $STUB_DIR/$2.flip && mv $STUB_DIR/$2.flip $STUB_DIR/$2" > $STUB_DIR/$1 }
t1_changed() {
  check "$casename: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
  check "$casename: no key for t1, the label removed" test "$(keys_of t1)$(label_gone t1 && print gone)" = 0gone
  check "$casename: exit 0" rc_is 0
}
t2_changed() {
  check "$casename: kept, it changed while parking" out_is $'t1: parked claude\nt2: kept, it changed while parking'
  check "$casename: no key for t2, the label removed" test "$(keys_of t2)$(label_gone t2 && print gone)" = 0gone
  check "$casename: exit 0" rc_is 0
}
parkcase "a turn starts while a Claude is re-checked"
flipper mandate-run.r1.2 get-t1.json '.status.state = "working"'; run_park
t1_changed
check "$casename: it was asked in the rung" counts "^mandate status cwd=$world/r1\$" 2
parkcase "a turn starts while a Codex is re-checked"
flipper thread-run-$cid2.2 get-t2.json '.status.state = "working"'; run_park
t2_changed
parkcase "a Codex is renamed while it is re-checked"
flipper thread-run-$cid2.2 get-t2.json ".title = \"${cid3[1,29]}... | task | /r\""; run_park
t2_changed
parkcase "the foreground of a Claude changes while it is re-checked"
flipper mandate-run.r1.2 get-t1.json '.foreground.pid = 300'; run_park
t1_changed
parkcase "the status app of a Claude changes while it is re-checked"
flipper mandate-run.r1.2 get-t1.json '.status.app = "codex"'; run_park
t1_changed
parkcase "a done Claude is parked after a re-check that leaves it done"
flipper mandate-run.r1.2 get-t1.json '.status.state = "done"'; run_park
parked_both

parkcase "a mandate turns active between the rungs"
rm $STUB_DIR/keyed-t1.json
print 'active docs/spec.md since now' > $STUB_DIR/mandate-out-2; print 3 > $STUB_DIR/mandate-after; print none > $STUB_DIR/mandate-out.r2
run_park
check "a mandate turns active: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "a mandate turns active: one pair of keys in all, the label removed" test "$(keys_of t1)$(label_gone t1 && print gone)" = 2gone
check "a mandate turns active: exit 0" rc_is 0

parkcase "another program in front after the label"
print '{"foreground":{"name":"vim","pid":300}}' > $STUB_DIR/labeled-t1.json; run_park
check "vim after the label: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "vim after the label: no key, the label removed" test "$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 0gone

parkcase "another process of the same agent in front after the label"
print '{"foreground":{"pid":300}}' > $STUB_DIR/labeled-t1.json; print -r -- "{\"sessionId\":\"$cid1\"}" > $HOME/.claude/sessions/300.json; run_park
check "same agent, other pid after the label: kept, it changed while parking" out_is $'t1: kept, it changed while parking\nt2: parked codex'
check "same agent, other pid after the label: no key, the label removed" test "$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 0gone

parkcase "a shell in front after the label"
print '{"foreground":{"name":"zsh","pid":100}}' > $STUB_DIR/labeled-t1.json; run_park
check "quit by itself: kept, it quit by itself" out_is $'t1: kept, it quit by itself\nt2: parked codex'
check "quit by itself: exit 0, no key, the label removed" test "$rc$(count '^hc-args \[keys\] \[t1\]')$(label_gone t1 && print gone)" = 00gone

parkcase "it never quits"
rm $STUB_DIR/keyed-t1.json; run_park
check "never quits: named, label removed" out_is $'t1: did not quit; its park label is removed\nt2: parked codex'
check "never quits: exit 1" rc_is 1
check "never quits: three pairs of keys" test "$(keys_of t1)" = 6
check "never quits: no park label left" label_gone t1
check "never quits: the other terminal still parked" label_is_park t2

parkcase "it never quits and its label cannot be removed"
rm $STUB_DIR/keyed-t1.json; print 2 > $STUB_DIR/labelfail-t1.after; run_park
check "label stuck: said so" out_is $'t1: did not quit; its park label could not be removed\nt2: parked codex'
check "label stuck: exit 1" rc_is 1

parkcase "a label that cannot be written"
: > $STUB_DIR/labelfail-t1; run_park
check "label write fails: named, nothing keyed for it" out_is $'t1: cannot read it (hc label failed)\nt2: parked codex'
check "label write fails: exit 1, no key for t1" test "$rc$(count '^hc-args \[keys\] \[t1\]')" = 10

parkcase "a key that cannot be sent"
: > $STUB_DIR/keysfail-t1; run_park
check "keys fail: named, label removed" out_is $'t1: cannot read it (hc keys failed); its park label is removed\nt2: parked codex'
check "keys fail: exit 1, no park label left" test "$rc$(label_gone t1 && print gone)" = 1gone

parkcase "it quits after the second rung"
print 4 > $STUB_DIR/keyed-t1.after; run_park
parked_both
check "second rung: four keys for t1" test "$(keys_of t1)" = 4

parkcase "a shell and vim in front of start slots"
slot t1 claude /r
lab=$(label_of claude /r); get_json get-t2.json "$lab" 101 300 vim ""
run_park
check "slots: no line, exit 0" test "$(<$world/out)$rc" = 0
check "slots: nothing sent, labeled or keyed" test "$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 000

parkcase "the lock is held"
mkdir -p ${lockfile:h}; : > $lockfile
zsh -c 'zmodload zsh/system; zsystem flock -f fd "$1" && touch "$2" && sleep 3' _ $lockfile $world/ready &
holder=$!
waitfor $world/ready
export SPACE_AGENTS_LOCK_WAIT=1
run_park
unset SPACE_AGENTS_LOCK_WAIT
check "park, lock held: exit 1" rc_is 1
check "park, lock held: named on stderr" err_is "space-agents: another run holds the lock"
check "park, lock held: nothing labeled or keyed" test "$(labelings)$(count '^hc-args \[keys\]')" = 00
kill $holder 2>/dev/null; wait $holder 2>/dev/null

parkcase "up against a held park"
slot t3 claude /r
terminals t1 t2 t3
: > $STUB_DIR/hold-send
( STUB_HOLD_KEYS=1 "$subject" park sp1 >$world/outA 2>$world/errA; print -r -- $? > $world/rcA ) &
runner=$!
waitfor $STUB_DIR/keying-t1
export STUB_LOG=$world/log-b SPACE_AGENTS_LOCK_WAIT=1
run_up up sp1
export STUB_LOG=$world/state/log; unset SPACE_AGENTS_LOCK_WAIT
check "up while park sends: refused with the lock message" err_is "space-agents: another run holds the lock"
check "up while park sends: exit 1" rc_is 1
check "up while park sends: nothing sent" no_send_in $world/log-b
rm -f $STUB_DIR/hold-send
wait $runner
check "up while park sends: park parked both" test "$(<$world/outA)" = $'t1: parked claude\nt2: parked codex'
check "up while park sends: park exits 0" test "$(<$world/rcA)" = 0

parkcase "park is terminated while it keys"
: > $STUB_DIR/hold-send
STUB_HOLD_KEYS=1 "$subject" park sp1 >$world/outA 2>$world/errA &
runner=$!
waitfor $STUB_DIR/keying-t1
kill -TERM $runner
rm -f $STUB_DIR/hold-send
for i in {1..100}; do kill -0 $runner 2>/dev/null || break; sleep 0.1; done
if kill -0 $runner 2>/dev/null; then kill -KILL $runner; ended=no; else ended=yes; fi
wait $runner 2>/dev/null; rc=$?
check "terminated while keying: the script ended" test $ended = yes
check "terminated while keying: exit 1" rc_is 1
check "terminated while keying: its park label is removed" label_gone t1
check "terminated while keying: nothing after it was labeled" test "$(count '^hc-args \[label\] \[t2\]')" = 0

for sig in INT HUP; do
  parkworld pk-$sig; casename=$sig
  : > $STUB_DIR/hold-send
  STUB_HOLD_KEYS=1 "$subject" park sp1 >$world/outA 2>$world/errA &
  runner=$!
  waitfor $STUB_DIR/keying-t1
  kill -$sig $runner
  rm -f $STUB_DIR/hold-send
  for i in {1..100}; do kill -0 $runner 2>/dev/null || break; sleep 0.1; done
  if kill -0 $runner 2>/dev/null; then kill -KILL $runner; ended=no; else ended=yes; fi
  wait $runner 2>/dev/null
  check "$sig while keying: ended, label removed" test "$ended$(label_gone t1 && print gone)" = yesgone
done

parkcase "the listing fails"
: > $STUB_DIR/hc-ls-fail; run_park
check "park, ls fails: exit 1, named on stderr" test "$rc$(<$world/err)" = "1space-agents: cannot list the terminals of sp1"

parkcase "a terminal that closed since the listing"
: > $STUB_DIR/gone-t1; run_park
check "park, gone: no line for it, the other parked" out_is "t2: parked codex"
check "park, gone: exit 0" rc_is 0

parkcase "hc get fails for one terminal"
: > $STUB_DIR/fail-t1; run_park
check "park, get fails: named, the other parked" out_is $'t1: cannot read it (hc get failed)\nt2: parked codex'
check "park, get fails: exit 1" rc_is 1

parkcase "no terminal"
terminals; run_park
check "park, no terminal: no output, exit 0" test "$(<$world/out)$rc" = 0

# --- up wakes parked slots ------------------------------------------------------------------------
# precord <app> <id> <cwd> [cmd [fresh]] — a park record, as the resume mod keeps it
precord() {
  local cmd fresh
  [[ $1 == claude ]] && cmd="'claude' '--resume' '$2'" || cmd="'codex' 'resume' '$2'"
  fresh="'$1'"
  jq -nc --arg app $1 --arg id $2 --arg cwd $3 --arg cmd "${4:-$cmd}" --arg fresh "${5:-$fresh}" '{app: $app, id: $id, cwd: $cwd, cmd: $cmd, fresh: $fresh}'
}
# pslot <t> <label> <app> — a slot with a shell in front whose send brings the agent
pslot() {
  get_json get-$1.json "$2" 100 100 zsh ""
  get_json sent-$1.json "$2" 100 200 $3 "$(app_of $3)"
}
# wakeworld <name> — t1 is empty of labels; each case sets its slots
wakeworld() {
  newworld $1
  get_json get-t1.json "" 100 100 zsh ""
  get_json get-t2.json "" 101 101 zsh ""
}
transcript() { mkdir -p $HOME/.claude/projects/x && : > $HOME/.claude/projects/x/$1.jsonl }
rollout() { mkdir -p $HOME/.codex/sessions/2026/12/18 && : > $HOME/.codex/sessions/2026/12/18/rollout-2026-12-18T00-00-00-$1.jsonl }
nothing_typed() { test "$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 000 }

wakeworld wake-claude; pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude; transcript $cid1
run_up up sp1
check "wake claude: resumed, exit 0" test "$(<$world/out)$rc" = "t1: resumed claude0"
check "wake claude: the resume command typed with the absolute program" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude' '--resume' '$cid1']"
check "wake claude: Ctrl+C first, one send" test "$(sent_after_keys t1 && print yes)$(sends)" = yes1
check "wake claude: the label removed" did "hc-args [label] [t1] [michael.agent=]"

wakeworld wake-fresh; pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude
run_up up sp1
check "wake without a transcript: started fresh, exit 0" test "$(<$world/out)$rc" = "t1: started claude fresh (its session was never written)0"
check "wake without a transcript: the fresh command typed" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude']"
check "wake without a transcript: the label removed" did "hc-args [label] [t1] [michael.agent=]"

wakeworld wake-codex
pslot t1 "$(jq -nc --argjson r "$(precord codex $cid2 /r "'codex' 'resume' '--sandbox' 'read-only' '$cid2'" "'codex' '--sandbox' 'read-only'")" '{park: $r}')" codex; rollout $cid2
run_up up sp1
check "wake codex: resumed, exit 0" test "$(<$world/out)$rc" = "t1: resumed codex0"
check "wake codex: the flags as written, the program absolute" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/codex' 'resume' '--sandbox' 'read-only' '$cid2']"

wakeworld wake-codex-fresh
pslot t1 "$(jq -nc --argjson r "$(precord codex $cid2 /r "'codex' 'resume' '--sandbox' 'read-only' '$cid2'" "'codex' '--sandbox' 'read-only'")" '{park: $r}')" codex
run_up up sp1
check "wake codex without a rollout: its fresh command with the flags" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/codex' '--sandbox' 'read-only']"
check "wake codex without a rollout: said so" out_is "t1: started codex fresh (its session was never written)"

wakeworld wake-running; transcript $cid1
pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude
mkdir -p $HOME/.claude/sessions; sleep 60 & live=$!
print -r -- "{\"pid\":$live,\"sessionId\":\"$cid1\"}" > $HOME/.claude/sessions/$live.json
run_up up sp1
kill $live 2>/dev/null; wait $live 2>/dev/null
check "wake, session runs: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, its session runs elsewhere or cannot be told1"
check "wake, session runs: nothing typed, keyed or labeled" nothing_typed

wakeworld wake-cannot-tell; transcript $cid1
pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude
mkdir -p $HOME/.claude/sessions; sleep 60 & live=$!
print -r -- "{\"pid\":$live}" > $HOME/.claude/sessions/$live.json
run_up up sp1
kill $live 2>/dev/null; wait $live 2>/dev/null
check "wake, registry unreadable: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, its session runs elsewhere or cannot be told1"
check "wake, registry unreadable: nothing typed, keyed or labeled" nothing_typed

wakeworld wake-silent; pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude; transcript $cid1
rm $STUB_DIR/sent-t1.json
run_up up sp1
check "wake, the agent never reports: named, label kept" test "$(<$world/out)$rc$(labelings)" = "t1: not started in 1 s; its label is kept10"

wakeworld wake-quoted; pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 "/r/a b'c")" '{park: $r}')" claude; transcript $cid1
run_up up sp1
check "wake, a cwd with a space and a quote: single-quoted" did "hc-args [send] [t1] [cd '/r/a b'\\''c' && '$HOME/.local/bin/claude' '--resume' '$cid1']"

wakeworld wake-hostile; pslot t1 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude; transcript $cid1
mkdir -p $world/evil; print -r -- $'#!/bin/sh\nexit 0' > $world/evil/claude; chmod 755 $world/evil/claude
PATH=$world/evil:$PATH run_up up sp1
check "wake, hostile PATH: the trusted absolute program typed" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude' '--resume' '$cid1']"
check "wake, hostile PATH: nothing typed names the hostile folder" test "$(grep -c "$world/evil" $STUB_LOG)" = 0

# a space with a start slot, a park slot and a running agent
wakeworld wake-mixed; transcript $cid1
slot t1 claude /r
pslot t2 "$(jq -nc --argjson r "$(precord claude $cid1 /r)" '{park: $r}')" claude
get_json get-t3.json "$(label_of claude /r)" 102 300 claude claude-code
terminals t1 t2 t3
run_up up sp1
check "wake, mixed space: each slot has its line, exit 0" test "$(sort $world/out)$rc" = $'t1: started claude\nt2: resumed claude\nt3: label removed, claude already runs0'
check "wake, mixed space: the start slot's command" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude']"
check "wake, mixed space: the park slot's command" did "hc-args [send] [t2] [cd '/r' && '$HOME/.local/bin/claude' '--resume' '$cid1']"
check "wake, mixed space: exactly two sends, nothing typed for the running agent" counts '^hc-args \[send\]' 2

# a label that is not exactly a valid park record
typeset -i nwb=0
refuse_wake() { # <description> <label>
  wakeworld wake-refused-$((++nwb)); pslot t1 "$2" claude; transcript $cid1
  run_up up sp1
  check "wake refused, $1: named, exit 1" test "$(<$world/out)$rc" = "t1: label refused (not a valid park record)1"
  check "wake refused, $1: nothing typed, keyed or labeled" nothing_typed
}
good=$(precord claude $cid1 /r)
bads=( "cmd is shell syntax after a quote|$(jq -c '.cmd = "'"'"'claude'"'"'; rm -rf x"' <<<$good)"
       "cmd holds a substitution|$(jq -c '.cmd = "'"'"'claude'"'"' $(x) '"'$cid1'"'"' <<<$good)"
       "cmd holds a newline|$(jq -c --arg c $'\'claude\' \'--resume\' \''$cid1$'\'\nrm' '.cmd = $c' <<<$good)"
       "cmd holds a control character inside a quoted word|$(jq -c --arg c "'claude' 'a"$'\x03'"b' '--resume' '$cid1'" '.cmd = $c' <<<$good)"
       "cmd holds a newline inside a quoted word|$(jq -c --arg c "'claude' 'a"$'\n'"b' '--resume' '$cid1'" '.cmd = $c' <<<$good)"
       "fresh holds a control character inside a quoted word|$(jq -c --arg c "'claude' 'a"$'\x03'"b'" '.fresh = $c' <<<$good)"
       "cmd has an unquoted word|$(jq -c '.cmd = "'"'"'claude'"'"' --resume '"'$cid1'"'"' <<<$good)"
       "cmd is the other app's|$(jq -c '.cmd = "'"'"'codex'"'"' '"'$cid1'"'"' <<<$good)"
       "cmd lacks the id|$(jq -c '.cmd = "'"'"'claude'"'"' '"'--resume'"'"' <<<$good)"
       "cmd passes the id as a prompt|$(jq -c --arg c "'claude' '$cid1'" '.cmd = $c' <<<$good)"
       "cmd has a word after the id|$(jq -c --arg c "'claude' '--resume' '$cid1' 'x'" '.cmd = $c' <<<$good)"
       "cmd resumes after an end of options|$(jq -c --arg c "'claude' '--' '--resume' '$cid1'" '.cmd = $c' <<<$good)"
       "a Codex cmd with an end of options|$(jq -c --arg f "'codex'" --arg c "'codex' 'resume' '--' '$cid1'" '.app = "codex" | .fresh = $f | .cmd = $c' <<<$good)"
       "a Codex cmd without resume|$(jq -c --arg f "'codex'" --arg c "'codex' '$cid1'" '.app = "codex" | .fresh = $f | .cmd = $c' <<<$good)"
       "a Codex cmd whose id is not last|$(jq -c --arg f "'codex'" --arg c "'codex' 'resume' '$cid1' 'x'" '.app = "codex" | .fresh = $f | .cmd = $c' <<<$good)"
       "fresh is shell syntax|$(jq -c '.fresh = "'"'"'claude'"'"' && x"' <<<$good)"
       "the id is in upper case|$(jq -c '.id = "AAAAAAAA-1111-4111-8111-111111111111"' <<<$good)"
       "the cwd is relative|$(jq -c '.cwd = "r"' <<<$good)"
       "the cwd holds a control character|$(jq -c '.cwd = "/r\u0001"' <<<$good)"
       "a sixth key|$(jq -c '.extra = 1' <<<$good)"
       "a missing key|$(jq -c 'del(.fresh)' <<<$good)"
       "the app is neither claude nor codex|$(jq -c '.app = "bash"' <<<$good)" )
for b in $bads; do refuse_wake ${b%%|*} "$(jq -nc --argjson r ${b#*|} '{park: $r}')"; done
refuse_wake "the record is a string" '{"park":"x"}'
refuse_wake "the record is null" '{"park":null}'

wakeworld wake-park-and-start; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r, start: "claude"}')" claude; transcript $cid1
run_up up sp1
check "wake, park and start keys together: refused, exit 1" test "$(<$world/out)$rc" = "t1: label refused (not exactly start and cwd)1"
check "wake, park and start keys together: nothing typed, keyed or labeled" nothing_typed

# the label text holds two JSON documents, the park value of each fine
wakeworld wake-two-docs; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}') $(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
run_up up sp1
check "wake, two JSON documents in the label: refused, exit 1" test "$(<$world/out)$rc" = "t1: label refused (not one JSON object)1"
check "wake, two JSON documents in the label: nothing typed, keyed or labeled" nothing_typed

# what is in front of a park slot is judged as for a start slot
wakeworld wake-front; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
get_json get-t1.json "$(jq -nc --argjson r "$good" '{park: $r}')" 100 300 vim ""
get_json get-t2.json "$(jq -nc --argjson r "$good" '{park: $r}')" 101 200 claude claude-code
run_up up sp1
check "wake, another program in front: kept and named; an agent already there: label removed" test "$(<$world/out)$rc" = $'t1: kept, vim is running there\nt2: label removed, claude already runs1'
check "wake, in front: nothing typed or keyed, one label call" test "$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 010

# the last read before a command is typed shows a shell in front, whatever ran in between
untouched() { test "$(sends)$(labelings)$(count '^hc-args \[keys\]')" = 000 }
wakeworld recheck-start; slot t1 claude /r
get_json get-t1.n3.json "$(label_of claude /r)" 100 300 vim ""
run_up up sp1
check "start slot, vim in front at the last read: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, vim is running there1"
check "start slot, vim in front at the last read: nothing typed, keyed or labeled" untouched

wakeworld recheck-start-agent; slot t1 claude /r
get_json get-t1.n3.json "$(label_of claude /r)" 100 200 claude claude-code
run_up up sp1
check "start slot, an agent in front at the last read: label removed, nothing typed" test "$(<$world/out)$rc$(sends)$(count '^hc-args \[keys\]')$(labelings)" = "t1: label removed, claude already runs0001"

# a wrapper for the helper that changes the terminal while it runs, as a slow helper would
slowhelper() { # <jq filter for get-t1.json>
  mv $HOME/.config/herdr-app/bin/session-written $HOME/.config/herdr-app/bin/session-written.real
  print -r -- "#!/bin/sh
jq '$1' $STUB_DIR/get-t1.json > $STUB_DIR/get-t1.json.flip && mv $STUB_DIR/get-t1.json.flip $STUB_DIR/get-t1.json
exec $HOME/.config/herdr-app/bin/session-written.real \"\$@\"" > $HOME/.config/herdr-app/bin/session-written
  chmod 755 $HOME/.config/herdr-app/bin/session-written
}
wakeworld recheck-park; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
slowhelper '.foreground = {argv: ["vim"], cwd: "/", name: "vim", pid: 300}'
run_up up sp1
check "park slot, vim started while its session was looked up: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, vim is running there1"
check "park slot, vim started while its session was looked up: nothing typed, keyed or labeled" untouched

wakeworld recheck-park-agent; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
slowhelper '.foreground = {argv: ["claude"], cwd: "/", name: "claude", pid: 300} | .status = {app: "claude-code", state: "idle"}'
run_up up sp1
check "park slot, an agent started while its session was looked up: label removed, nothing typed" test "$(<$world/out)$rc$(sends)$(count '^hc-args \[keys\]')$(labelings)" = "t1: label removed, claude already runs0001"

# whether the session runs elsewhere is asked last, after the slower look for its transcript
wakeworld wake-helper-order; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
for h in session-written session-running; do
  mv $HOME/.config/herdr-app/bin/$h $HOME/.config/herdr-app/bin/$h.real
  print -r -- "#!/bin/sh
echo $h >> $world/helper-order
exec $HOME/.config/herdr-app/bin/$h.real \"\$@\"" > $HOME/.config/herdr-app/bin/$h
  chmod 755 $HOME/.config/herdr-app/bin/$h
done
run_up up sp1
check "wake: session-running is asked after session-written" test "$(<$world/out)$(<$world/helper-order)" = $'t1: resumed claudesession-written\nsession-running'

wakeworld wake-written-missing; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
rm $HOME/.config/herdr-app/bin/session-written
run_up up sp1
check "wake, session-written missing: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, whether its session was written cannot be told1"
check "wake, session-written missing: nothing typed, keyed or labeled" untouched

wakeworld wake-written-broken; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
print -r -- $'#!/bin/sh\nexit 2' > $HOME/.config/herdr-app/bin/session-written
run_up up sp1
check "wake, session-written fails: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, whether its session was written cannot be told1"
check "wake, session-written fails: nothing typed, keyed or labeled" untouched

wakeworld wake-written-not-executable; pslot t1 "$(jq -nc --argjson r "$good" '{park: $r}')" claude; transcript $cid1
chmod 644 $HOME/.config/herdr-app/bin/session-written
run_up up sp1
check "wake, session-written not executable: kept and named, exit 1" test "$(<$world/out)$rc" = "t1: kept, whether its session was written cannot be told1"
check "wake, session-written not executable: nothing typed, keyed or labeled" untouched

# a park, then an up: the session typed is the one parked
parkcase "a round trip"
run_park
rm -f $HOME/.claude/sessions/101.json; transcript $cid1; rollout $cid2
jq '.foreground = {argv: ["claude"], cwd: "/", name: "claude", pid: 301} | .status = {app: "claude-code", state: "idle"}' $STUB_DIR/get-t1.json > $STUB_DIR/sent-t1.json
jq '.foreground = {argv: ["codex"], cwd: "/", name: "codex", pid: 302} | .status = {app: "codex", state: "idle"}' $STUB_DIR/get-t2.json > $STUB_DIR/sent-t2.json
: > $STUB_LOG
run_up up sp1
check "round trip: both resumed, exit 0" test "$(<$world/out)$rc" = $'t1: resumed claude\nt2: resumed codex0'
check "round trip: Claude's parked session typed" did "hc-args [send] [t1] [cd '/r' && '$HOME/.local/bin/claude' '--resume' '$cid1']"
check "round trip: Codex's parked session typed" did "hc-args [send] [t2] [cd '/r' && '$HOME/.local/bin/codex' 'resume' '$cid2']"
check "round trip: both labels removed" test "$(label_gone t1 && label_gone t2 && print yes)" = yes

# --- usage --------------------------------------------------------------------------------------
newworld usage
for args in "" "park" "park hercules/sp1" "park sp1 sp2" "down sp1" "up" "up hercules/sp1" "up sp1 sp2" "up sp1;x"; do
  run_up ${=args}
  check "usage ($args): exit 2" rc_is 2
  check "usage ($args): the usage line on stderr" err_is "usage: space-agents up|park <space-id>"
  check "usage ($args): no hc call" test ! -s $STUB_LOG
done
section_end; fi
sections_done

print -- "$passed/$total passed"
(( passed == total ))
