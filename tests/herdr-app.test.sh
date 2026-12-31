#!/bin/zsh
# test-slow  # 161 s on 2026-12-31
# Tests for bin/checkout-spaces, bin/retire, wt-app --prompt and open-space (--no-focus), and for what
# `chezmoi add` leaves alone in the app's folder, on dot_config/herdr-app as chezmoi renders it. Run:
# ./tests/herdr-app.test.sh
#
# herdr-app, hc, fzf, wt-rm, ps and lsof are stubs (tests/fixtures/herdr-app/stubs) first on PATH and
# linked into the scratch HOME's .local/bin, the first folder of the PATH open-space and
# close-own-tab pin; every call lands in one log, so the order of calls is what is asserted. The repositories are real, in a
# scratch folder, and so is dot_config/zsh/functions (linked into a scratch HOME): retire's own
# checks run for real, and checkout-spaces runs for real against the stubs. The real wt-rm is never
# run, and no stub touches the app.
emulate -L zsh
setopt no_unset pipe_fail

here=${0:A:h}
SRC=${0:A:h:h}
# The installed Herdr app's own mods, which the patch-mod checks read; taken before any
# newworld points HERDR_APP_HOME at a scratch folder.
shipped=${HERDR_APP_HOME:-$HOME/.config/herdr-app}/mods
for f in dot_config/herdr-app/bin/executable_{checkout-spaces,close-own-tab,edit-scrollback,folder-gone,open-space,patch-mod,respaces,retire,session-running,session-written,space-agents,wt-app} \
         dot_config/herdr-app/programs.json.tmpl dot_config/zsh/functions .scripts/machine-checklist.tsv; do
  [[ -f $SRC/$f ]] || { print -u2 -- "missing $f"; exit 2 }
done
source $here/fixtures/herdr-app/render.zsh
PATH_BASE=$PATH
# A run from an app terminal must not decide a case: each case that needs one of these sets it.
unset HC_SCOPE HC_TERMINAL_SOCKET
root=$(mktemp -d "${TMPDIR:-/tmp}/herdr-app-tests.XXXXXX") || exit 1
root=${root:A}  # the app reports resolved paths
trap 'rm -rf "$root"' EXIT
herdr_app_render $root/r || { print -u2 -- "INCONCLUSIVE: chezmoi could not render dot_config/herdr-app"; exit 2 }
bin=$root/r/home/.config/herdr-app/bin

typeset -i passed=0 total=0
exec 9>&1  # check reports here, so a check called with its output redirected still counts for run.sh
check() { # <description> <command...>: passes when the command succeeds
  local what=$1; shift
  (( ++total ))
  if "$@"; then (( ++passed )); print -u9 -- "  PASS: $what"; else print -u9 -- "  FAIL: $what"; fi
}
# line number of the first log line matching a pattern, 0 when none
at() { local n; n=$(grep -n -m1 -- "$1" "$LOG" | cut -d: -f1); print -r -- ${n:-0} }
did() { grep -q -- "$1" "$LOG" }
not_did() { ! did "$1" }
differs() { ! cmp -s "$@" }
lacks() { ! grep -qF -- "$1" "$2" }
before() { local a b; a=$(at "$1"); b=$(at "$2"); (( a > 0 && b > a )) }

# --- one scratch world per case ------------------------------------------------------------
# $main is a repository with one linked worktree $wt on branch feat, made as wt makes it.
newworld() {
  PATH=$PATH_BASE  # a case that shadowed programs on PATH must not reach the next world's setup
  world=$root/$1; mkdir -p $world/home/.config $world/app $world/state $world/repos/fresh
  ln -sfn $SRC/dot_config/zsh $world/home/.config/zsh
  # The Codex pane command, as open-space and xreview read it: the shipped file, as rendered.
  mkdir -p $world/home/.config/herdr-app
  cp ${bin:h}/codex-pane-command $world/home/.config/herdr-app/codex-pane-command
  export HOME=$world/home HERDR_APP_HOME=$world/app STUB_DIR=$world/state LOG=$world/state/log
  export XDG_STATE_HOME=$world/xdgstate SPACE_AGENTS_WAIT=1 SPACE_AGENTS_LOCK_WAIT=2
  export STUB_LOG=$LOG STUB_LS=$world/state/ls.json
  export RETIRE_WT_RM=$here/fixtures/herdr-app/stubs/wt-rm STUB_CHECKOUT_SPACES=$bin/checkout-spaces HC_TERMINAL_ID=t9 DEV_OPEN_SPACE=$bin/open-space HC_SCOPE=space
  # open-space and close-own-tab pin their PATH, whose first folder is $HOME/.local/bin: the
  # trusted stubs are there, whatever the caller's PATH holds.
  mkdir -p $world/home/.local/bin
  local s; for s in herdr-app hc fzf wt-rm ps lsof; do ln -s $here/fixtures/herdr-app/stubs/$s $world/home/.local/bin/$s; done
  # space-agents types the agents' absolute paths, found on that same PATH
  for s in claude codex; do print -r -- $'#!/bin/sh\nexit 0' > $world/home/.local/bin/$s; chmod 755 $world/home/.local/bin/$s; done
  unset STUB_WTRM_RC STUB_WTRM_WARN STUB_DOWN STUB_LS_DOWN STUB_WTRM_CLOSE STUB_SHIPPED CODEX_HOME XDG_CONFIG_HOME
  : > $LOG; : > $STUB_DIR/closed
  main=$world/repos/proj; wt=$world/repos/proj-feat
  local g=(git -c user.name=t -c user.email=t@t -c commit.gpgsign=false)
  $g init -q --template= -b main $main
  $g -C $main commit -q --allow-empty -m init
  $g -C $main worktree add -q -b feat $wt
  $g -C $main worktree lock --reason "wt-managed; remove with command wt-rm" $wt
  ls_json
  export PATH=$here/fixtures/herdr-app/stubs:$PATH_BASE
}
# ls_json [agent_status] — the app: the worktree's space (a Claude and a Codex), the main
# checkout's space with this terminal (t9), and a space for the terminals open-space makes.
ls_json() {
  local agent=${1:-idle}
  jq -n --arg wt $wt --arg main $main --arg st $agent '{spaces: [
    {id: "sp-wt", name: "proj-feat", folder: $wt, machine: null, active: false, tabs: [
      {id: "tb-a", name: "agents", terminals: [
        {terminal: "t1", pane: "p1", status: $st, app: "claude-code", sub_agents: []},
        {terminal: "t2", pane: "p2", status: "idle", app: "codex", sub_agents: []}]}]},
    {id: "sp-main", name: "proj", folder: $main, machine: null, active: true, tabs: [
      {id: "tb-r", name: "retire", terminals: [
        {terminal: "t9", pane: "p9", status: null, app: null, sub_agents: []}]}]},
    {id: "sp-x", name: "x", folder: "/nowhere", machine: null, active: false, tabs: [
      {id: "tb-x", name: "x", terminals: [
        {terminal: "tNEW1", pane: "pN1", status: null, app: null, sub_agents: []},
        {terminal: "tNEW2", pane: "pN2", status: null, app: null, sub_agents: []}]}]}]}' > $STUB_LS
}
# records <claude-id> <codex-id> — what resume keeps for the worktree's two agents
records() {
  jq -n --arg c $1 --arg x $2 '{"resume.sessions": {
    t1: {app: "claude", id: $c, cwd: "/", fresh: "'"'"'claude'"'"' '"'"'--fresh'"'"'", cmd: "'"'"'claude'"'"' '"'"'--resume'"'"' '"'"'\($c)'"'"'"},
    t2: {app: "codex", id: $x, cwd: "/", fresh: "'"'"'codex'"'"' '"'"'--fresh'"'"'", cmd: "'"'"'codex'"'"' '"'"'resume'"'"' '"'"'\($x)'"'"'"}}}' > $HERDR_APP_HOME/shared.json
}
# add_space <id> <folder> <terminal> <status> — one more space in the app, with one agent
add_space() {
  jq --arg id $1 --arg f $2 --arg t $3 --arg st $4 '.spaces += [{id: $id, name: $id, folder: $f, machine: null, active: false, tabs: [
    {id: ("tb-" + $id), name: "agents", terminals: [{terminal: $t, pane: ("p" + $t), status: $st, app: "claude-code", sub_agents: []}]}]}]' $STUB_LS > $STUB_LS.new
  mv $STUB_LS.new $STUB_LS
}
# launched_in <terminal> <folder> — `hc ls`'s folder for it: where it was STARTED
launched_in() { jq -n --arg t $1 --arg c $2 '{terminals: [{address: $t, cwd: $c}]}' > $STUB_DIR/hc-ls.json }
# now_in <terminal> <folder> — `hc get`'s foreground folder: where it is NOW
now_in() { print -r -- $2 > $STUB_DIR/cwd-$1 }
retire() { "$bin/retire" "$@" </dev/null }
cs() { "$bin/checkout-spaces" "$@" </dev/null }


# --- retire: refusals change nothing -------------------------------------------------------
newworld main
retire $main >/dev/null 2>&1; rc=$?
check "refuses the main checkout" test $rc -ne 0
check "main checkout: nothing closed, nothing removed" not_did 'space.close\|wt-rm'

newworld notrepo; mkdir $world/plain
retire $world/plain >/dev/null 2>&1; rc=$?
check "refuses a folder that is not a repository" test $rc -ne 0
check "not a repository: nothing closed, nothing removed" not_did 'space.close\|wt-rm'

newworld elsewhere; mv $wt $world/repos/moved; git -C $main worktree repair $world/repos/moved 2>/dev/null
retire $world/repos/moved >/dev/null 2>&1; rc=$?
check "refuses a worktree wt would not have made there" test $rc -ne 0
check "misplaced: nothing closed, nothing removed" not_did 'space.close\|wt-rm'

newworld detached; git -C $wt checkout -q --detach
retire $wt >/dev/null 2>&1; rc=$?
check "refuses a detached HEAD" test $rc -ne 0
check "detached: nothing closed, nothing removed" not_did 'space.close\|wt-rm'


# --- checkout-spaces: refusals change nothing ----------------------------------------------
for busy in working blocked; do
  newworld busy-$busy; ls_json $busy
  cs close $wt >$world/out 2>&1; rc=$?
  check "refuses while an agent is $busy" test $rc -ne 0
  check "$busy agent: nothing closed" not_did 'space.close'
done

newworld inside; jq '.spaces[0].tabs[0].terminals += [{terminal: "t9", pane: "p9", status: null, app: null, sub_agents: []}]' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
cs close $wt >/dev/null 2>&1; rc=$?
check "refuses when run from inside the space being closed" test $rc -ne 0
check "inside: nothing closed" not_did 'space.close'

newworld subagent; ls_json
# The app's listing names a sub-agent by address only; its status is the core's to give.
jq '.spaces[0].tabs[0].terminals[0].sub_agents = ["t1s"]' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
jq -n '{terminals: [{address: "t1s", agent: "claude-code", status: "working", cwd: "/x"}]}' > $STUB_DIR/hc-ls.json
cs check $wt >/dev/null 2>&1; rc=$?
check "refuses while a sub-agent is working" test $rc -ne 0
check "sub-agent: nothing closed" not_did 'space.close'

# A second space in a folder under the checkout is part of it.
newworld subspace; add_space sp-sub $wt/sub tS working
cs check $wt >/dev/null 2>&1; rc=$?
check "refuses while an agent in a subfolder space is working" test $rc -ne 0
check "subfolder space: nothing closed" not_did 'space.close'
newworld subspace-idle; add_space sp-sub $wt/sub tS idle; add_space sp-sibling $wt-other tO working
cs close $wt >/dev/null 2>&1; rc=$?
check "an idle subfolder space is closed with the checkout" did 'space.close {"id":"sp-sub","confirmed":true}'
check "a folder that only shares the prefix is left alone" not_did 'sp-sibling'
check "the checkout's own space closes before the subfolder's" before 'space.close {"id":"sp-wt"' 'space.close {"id":"sp-sub"'
# the caller (HC_TERMINAL_ID=t9) is read once for its own check; every hc call runs without it
check "hc runs without the caller's identity" test "$(grep -c '^hc ' $LOG)" -gt 0 -a "$(grep '^hc ' $LOG | grep -cv ' id=unset scope=unset$')" -eq 0

# Only the checkout's own spaces close. Another space's terminal counts by where it is now.
newworld wandered-out; add_space sp-away $main tA idle; launched_in tA $wt; now_in tA $main
cs close $wt >/dev/null 2>&1; rc=$?
check "a shell launched in the worktree that has cd'd out passes" test $rc -eq 0
check "...and its space is left open" not_did 'sp-away'
check "...while the worktree's own space closes" did 'space.close {"id":"sp-wt","confirmed":true}'

newworld wandered-in; add_space sp-away $main tA idle; launched_in tA $main; now_in tA $wt/src
cs check $wt >$world/out 2>&1; rc=$?
check "refuses a shell launched elsewhere that has cd'd in" test $rc -ne 0
check "the refusal names the terminal" grep -q 'tA' $world/out
check "a foreign space with a terminal inside is not closed" not_did 'sp-away'
check "foreign terminal inside: nothing closed" not_did 'space.close'
jq '.spaces |= map(select(.id != "sp-wt"))' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
cs check $wt >/dev/null 2>&1; rc=$?
check "...and refuses when the checkout has no space of its own" test $rc -eq 1

newworld unaskable; print x > $STUB_DIR/fail-t2
cs check $wt >$world/out 2>&1; rc=$?
check "refuses when a terminal of the set cannot be asked about" test $rc -ne 0
check "unaskable: nothing closed" not_did 'space.close'
check "unaskable: the terminal is named" grep -q 't2' $world/out
newworld unaskable-foreign; print x > $STUB_DIR/fail-tNEW1
cs check $wt >$world/out 2>&1; rc=$?
check "another space's terminal that cannot be asked about refuses" test $rc -eq 1
check "...and is named" grep -q 'tNEW1' $world/out
newworld nofolder; print '{"state":"live"}' > $STUB_DIR/get-tNEW1.json
cs check $wt >$world/out 2>&1; rc=$?
check "another space's terminal that answers without a folder refuses" test $rc -eq 1
check "...and is named" grep -q 'tNEW1.*gave no folder' $world/out
# A terminal that answers without a folder is judged by its foreground group: ps gives the group
# in its root's terminal, lsof each member's folder. The caller's own terminal is the one seen
# (wt-rm runs the helper from it, and hc often cannot name that foreground).
newworld group; print '{"state":"live","pid":4242}' > $STUB_DIR/get-t9.json; print 100777 > $STUB_DIR/tpgid-4242
print -l "$UID 100777" "0 1" "-2 1" > $STUB_DIR/uid-pgid
print -l / $main > $STUB_DIR/lsof-100777
cs check $wt >$world/out 2>&1; rc=$?
check "a terminal without a folder passes when its foreground group is outside the checkout" test $rc -eq 0
print -l / $wt/src > $STUB_DIR/lsof-100777
cs check $wt >$world/out 2>&1; rc=$?
check "...refuses when one process of that group is inside" test $rc -eq 1
check "...and names the terminal and the folder" grep -qF -- "t9 (proj / retire) is in $wt/src" $world/out
# lsof cannot read another user's process, so a listing that looks clean proves nothing then.
print -l / $main > $STUB_DIR/lsof-100777; print "0 100777" >> $STUB_DIR/uid-pgid
cs check $wt >$world/out 2>&1; rc=$?
check "...and refuses when another user's process is in the group, whatever lsof listed" test $rc -eq 1
print -l "$UID 100777" "0 1" "-2 1" > $STUB_DIR/uid-pgid
rm $STUB_DIR/lsof-100777
cs check $wt >$world/out 2>&1; rc=$?
check "...and refuses when the group cannot be read" test $rc -eq 1
# The real ps is setuid root, so it lists itself as uid 0. Read from the caller's own terminal,
# the group is the helper's own (here the suite's, which the helper inherits), and the snapshot
# must not count itself.
newworld own-group; g=$(/usr/bin/perl -e 'print getpgrp')
print '{"state":"live","pid":4242}' > $STUB_DIR/get-t9.json; print $g > $STUB_DIR/tpgid-4242
print -l "$UID $g" "-2 1" > $STUB_DIR/uid-pgid; print -l / $main > $STUB_DIR/lsof-$g
cs check $wt >$world/out 2>&1; rc=$?
check "the helper's own foreground group passes, though ps lists itself there as uid 0" test $rc -eq 0
print "0 $g" >> $STUB_DIR/uid-pgid
cs check $wt >$world/out 2>&1; rc=$?
check "...and refuses when another user's process is in that group" test $rc -eq 1
# lsof escapes bytes outside printable ASCII, so such a checkout path cannot be matched against its answer.
newworld group-café; print '{"state":"live","pid":4242}' > $STUB_DIR/get-t9.json; print 100777 > $STUB_DIR/tpgid-4242
print -l "$UID 100777" "0 1" "-2 1" > $STUB_DIR/uid-pgid
print -l / $main > $STUB_DIR/lsof-100777
cs check $wt >$world/out 2>&1; rc=$?
check "a checkout path lsof would escape refuses the group read" test $rc -eq 1
# A terminal of the set whose answer shows nothing about its foreground is not vouched for.
newworld empty-answer; print '{}' > $STUB_DIR/get-t2.json
cs check $wt >$world/out 2>&1; rc=$?
check "a terminal of the set that answers {} refuses" test $rc -eq 1
check "...and is named" grep -q 't2.*gave no foreground' $world/out
newworld finished; print '{"state":"finished"}' > $STUB_DIR/get-t2.json
cs check $wt >/dev/null 2>&1; rc=$?
check "a finished terminal, which answers without a foreground, passes" test $rc -eq 0
# Another local space that is not in the shape the traversals rely on is not read around.
newworld malformed-listing; jq '.spaces[2].tabs = null' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
cs check $wt >$world/out 2>&1; rc=$?
check "a listing with another local space whose tabs is null refuses" test $rc -eq 1
check "...and says the answer was not in the expected shape" grep -q 'expected shape' $world/out

# Unsaved buffers die with the terminal.
for editor in nvim vim; do
  newworld editor-$editor; print $editor > $STUB_DIR/fg-t2
  cs check $wt >$world/out 2>&1; rc=$?
  check "refuses while $editor is open" test $rc -ne 0
  check "$editor: nothing closed" not_did 'space.close'
  check "$editor: says where it is" grep -q 't2' $world/out
done

# No app: the stub link gone, and a copy of the helper whose pinned PATH lacks /opt/homebrew/bin,
# where Michael's machine has the live herdr-app. The copy is run only once it names no
# /opt/homebrew at all: if the pin line has changed shape, the case fails without running it.
newworld noapp; rm $HOME/.local/bin/herdr-app
sed 's#:/opt/homebrew/bin$##' $bin/checkout-spaces > $world/cs-noapp; chmod +x $world/cs-noapp
if grep -q /opt/homebrew $world/cs-noapp || ! differs $bin/checkout-spaces $world/cs-noapp; then
  check "no app: the test copy drops /opt/homebrew/bin from the pin (not run)" false
else
  check "no app: check passes" $world/cs-noapp check $wt
  check "no app: list is the empty set" test "$($world/cs-noapp list $wt)" = '{"spaces":[],"terminals":[],"records":[]}'
fi

newworld down; export STUB_LS_DOWN=1
cs check $wt >$world/out 2>&1; rc=$?
check "an unreachable app refuses" test $rc -eq 1
check "...and says to open the window" grep -q 'open its window' $world/out
newworld noobject; print '{"error":"no window"}' > $STUB_DIR/ls-raw
cs check $wt >/dev/null 2>&1; rc=$?
check "a listing without spaces refuses" test $rc -eq 1

newworld subagent-unknown
jq '.spaces[0].tabs[0].terminals[0].sub_agents = ["t1s"]' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
for how in missing malformed failing; do
  case $how in
    failing) : > $STUB_DIR/hc-ls-fail ;;
    malformed) print '{"terminals":["t1s"]}' > $STUB_DIR/hc-ls.json ;;
    *) print '{"terminals":[]}' > $STUB_DIR/hc-ls.json ;;
  esac
  cs check $wt >/dev/null 2>&1; rc=$?
  check "a sub-agent whose status hc ls does not give refuses ($how)" test $rc -eq 1
done
rm $STUB_DIR/hc-ls-fail; jq -n '{terminals: [{address: "t1s", agent: "claude-code", status: "idle", cwd: "/x"}]}' > $STUB_DIR/hc-ls.json
cs check $wt >/dev/null 2>&1; rc=$?
check "a sub-agent that hc ls lists as idle passes" test $rc -eq 0
check "hc ls runs without the caller's identity too" test "$(grep -c '^hc ls ' $LOG)" -gt 0 -a "$(grep '^hc ' $LOG | grep -cv ' id=unset scope=unset$')" -eq 0

newworld badrecords; print 'not json' > $HERDR_APP_HOME/shared.json
cs close $wt >$world/out 2>$world/err; rc=$?
check "unreadable records still close" test $rc -eq 0
check "...and name the agents without a record" grep -q 't1' $world/err

newworld onerecord; records cid-claude cid-codex; jq 'del(.["resume.sessions"].t2)' $HERDR_APP_HOME/shared.json > $world/sh.new; mv $world/sh.new $HERDR_APP_HOME/shared.json
cs close $wt >$world/out 2>$world/err; rc=$?
check "a readable file lacking an agent's record still closes" test $rc -eq 0
check "...and the warning names only the agent without one" grep -q 'no resume record for codex (t2);' $world/err

newworld stuck; : > $STUB_DIR/stuck-sp-wt
cs close $wt >/dev/null 2>&1; rc=$?
check "a space that survives the close refuses" test $rc -eq 1

newworld closefail; add_space sp-sub $wt/sub tS idle; add_space sp-sub2 $wt/sub2 tS2 idle
: > $STUB_DIR/closefail-sp-sub
cs close $wt >$world/out 2>&1; rc=$?
check "a failed close stops and names" test $rc -eq 1
check "...the space it closed" grep -q 'sp-wt' $world/out
check "...and the one that failed" grep -q 'sp-sub' $world/out
check "...and closes nothing after it" not_did 'space.close {"id":"sp-sub2"'

newworld gone; rm -rf $wt
check "a gone checkout's space closes" cs close $wt
check "...the space made there" did 'space.close {"id":"sp-wt","confirmed":true}'

newworld symlink; ln -s $wt $world/link
jq --arg l $world/link '.spaces[0].folder = $l' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
cs close $wt >/dev/null 2>&1
check "symlinked space folder is own" did 'space.close {"id":"sp-wt","confirmed":true}'

newworld shadow; mkdir $world/shadow
for p in herdr-app hc jq; do print -r -- "#!/bin/sh
: > $world/shadow-ran" > $world/shadow/$p; chmod +x $world/shadow/$p; done
PATH=$world/shadow:$PATH cs close $wt >/dev/null 2>&1
check "the helper ignores a caller PATH" test ! -e $world/shadow-ran

# --- retire: success -----------------------------------------------------------------------
newworld ok; export STUB_WTRM_CLOSE=$wt
records cid-claude cid-codex
retire $wt >/dev/null 2>&1; rc=$?
check "success exits 0" test $rc -eq 0
check "closes the space with confirmation" did 'space.close {"id":"sp-wt","confirmed":true}'
check "wt-rm runs in the main checkout with the branch" did "wt-rm cwd=${main:A} args=feat\$"
check "retire closes no space itself before wt-rm" before 'wt-rm ' 'space.close'
check "success closes its own tab" did 'tab.close {"id":"tb-r","confirmed":true}'
check "the own tab closes after wt-rm" before 'wt-rm ' 'tab.close'
check "success does not reopen" not_did 'space.new'

# wt-rm can succeed and still warn (branch kept, files recreated): the tab stays for Enter.
newworld warned; export STUB_WTRM_CLOSE=$wt STUB_WTRM_WARN=1
retire $wt >$world/out 2>&1; rc=$?
check "a warned success exits 0" test $rc -eq 0
check "a warned success keeps its warning on screen" grep -q "not fully merged" $world/out
check "a warned success keeps the tab" not_did 'tab.close'
print | "$bin/retire" $wt >/dev/null 2>&1
check "Enter closes the tab after a warned success" did 'tab.close {"id":"tb-r","confirmed":true}'

# --- retire: failure -----------------------------------------------------------------------
newworld fail; export STUB_WTRM_CLOSE=$wt STUB_WTRM_RC=3
retire $wt >$world/out 2>&1; rc=$?
check "failure exits non-zero" test $rc -ne 0
check "failure keeps wt-rm's output" grep -q STUB-WT-RM-OUTPUT $world/out
check "failure keeps the tab" not_did 'tab.close'
check "failure without Enter does not reopen" not_did 'space.new'
check "retire closes no space itself before wt-rm" before 'wt-rm ' 'space.close'

# Enter reopens, agents resumed from the records read before the close.
newworld reopen; export STUB_WTRM_CLOSE=$wt STUB_WTRM_RC=3
records cid-claude cid-codex
mkdir -p $HOME/.claude/projects/p; : > $HOME/.claude/projects/p/cid-claude.jsonl
export CODEX_HOME=$world/codex; mkdir -p $CODEX_HOME/sessions/2026
: > $CODEX_HOME/sessions/2026/rollout-cid-codex.jsonl
print | "$bin/retire" $wt >$world/out 2>&1; rc=$?
check "reopen: keeps wt-rm's exit status" test $rc -eq 3
check "reopen: a written Claude session is resumed" did 'space.new.*--resume'"'"' '"'"'cid-claude'
check "reopen: a written Codex session is resumed" did "pane.split.*resume.*cid-codex"
check "reopen: the reopened space is made after wt-rm" before 'wt-rm ' 'space.new'

# Every agent's resume command is printed before the close, not just the two reopened.
newworld allcmds; export STUB_WTRM_RC=3
jq '.spaces[0].tabs[0].terminals += [{terminal: "t3", pane: "p3", status: "idle", app: "claude-code", sub_agents: []}]' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
records cid-claude cid-codex
jq '."resume.sessions".t3 = {app: "claude", id: "cid-third", cwd: "/x", fresh: "x", cmd: "claude --resume cid-third"}' $HERDR_APP_HOME/shared.json > $HERDR_APP_HOME/s.new; mv $HERDR_APP_HOME/s.new $HERDR_APP_HOME/shared.json
cs close $wt >$world/out 2>&1
check "every agent's resume command is printed" test "$(grep -c -e cid-claude -e cid-codex -e cid-third $world/out)" -eq 3

# A session never written has nothing to resume: that agent starts fresh.
newworld fresh; export STUB_WTRM_CLOSE=$wt STUB_WTRM_RC=3
records cid-claude cid-codex
export CODEX_HOME=$world/codex; mkdir -p $CODEX_HOME/sessions
print | "$bin/retire" $wt >$world/out 2>&1
check "reopen: an unwritten Claude session starts fresh" did "space.new.*--fresh"
check "reopen: an unwritten Claude session is not resumed" not_did "space.new.*--resume"
check "reopen: an unwritten Codex session starts fresh" did "pane.split.*codex.*--fresh"

# The records of a second space, or a subfolder space listed first, never displace the worktree's own.
newworld ownrecords; export STUB_WTRM_CLOSE=$wt STUB_WTRM_RC=3
add_space sp-sub $wt/sub tS idle; add_space sp-away $main tA idle
jq '.spaces |= sort_by(.id != "sp-sub")' $STUB_LS > $STUB_LS.new; mv $STUB_LS.new $STUB_LS
records cid-claude cid-codex
jq '."resume.sessions".tS = {app: "claude", id: "cid-sub", cwd: "/x", fresh: "'"'"'claude'"'"' '"'"'--sub'"'"'", cmd: "sub-cmd"} | ."resume.sessions".tA = {app: "claude", id: "cid-away", cwd: "/x", fresh: "'"'"'claude'"'"' '"'"'--away'"'"'", cmd: "away-cmd"}' $HERDR_APP_HOME/shared.json > $HERDR_APP_HOME/s.new; mv $HERDR_APP_HOME/s.new $HERDR_APP_HOME/shared.json
mkdir -p $HOME/.claude/projects/p; : > $HOME/.claude/projects/p/cid-claude.jsonl
print | "$bin/retire" $wt >$world/out 2>&1
check "reopen takes the worktree's own record, not a subfolder space's" did "space.new.*cid-claude"
check "reopen never takes another space's record" not_did "space.new.*\(sub\|away\)"

# No records at all: open-space's defaults.
newworld norecords; export STUB_WTRM_CLOSE=$wt STUB_WTRM_RC=3
print | "$bin/retire" $wt >$world/out 2>&1
check "reopen without records starts plain claude" did 'space.new.*"argv":\["claude"\]'

newworld listdown; export STUB_LS_DOWN=1
retire $wt >/dev/null 2>&1; rc=$?
check "an unreachable app refuses retire" test $rc -ne 0
check "...before wt-rm runs" not_did 'wt-rm '

newworld refusedearly; export STUB_WTRM_RC=1
print | "$bin/retire" $wt >$world/out 2>&1
check "a wt-rm that closed nothing offers no reopen" not_did 'space.new'
grep -q 'Enter reopens' $world/out; check "...and does not ask" test $? -ne 0

# --- open-space --no-focus -----------------------------------------------------------------
# sp-main is active, so it is what focus must come back to.
newworld focus
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "open-space --no-focus succeeds" test $rc -eq 0
check "open-space --no-focus makes the space for the new folder" did 'space.new.*"folder":"'$world'/repos/fresh"'
check "open-space --no-focus gives focus back to the active space" did 'space.select {"id":"sp-main"}'
check "the focus comes back after the space is made" before 'space.new' 'space.select {"id":"sp-main"}'
check "the focus is the last thing that moves" test "$(grep '^herdr-app do' $LOG | tail -1)" = 'herdr-app do space.select {"id":"sp-main"}'

# run_held <stdin line, or "" for none> <command...> — the command with that line on stdin and
# its output in $world/out, stdin then held open until the command says "Press Enter to close"
# and a moment has passed. Its status comes back, and $world/held exists if it was still running
# when stdin was released: a hold is a blocking read, so a command that does not hold is gone by
# then.
run_held() {
  local line=$1; shift
  rm -f $world/released $world/held; : > $world/out
  ( [[ -z $line ]] || print -r -- "$line"; for i in {1..100}; do grep -q 'Press Enter to close' $world/out && break; sleep 0.1; done
    sleep 0.5; : > $world/released; print ) |
    ( "$@" >$world/out 2>&1; rc=$?; [[ -e $world/released ]] && : > $world/held; exit $rc )
}

# --prompt asks for the branch on stdin. It ends when wt does: a popup closes with it, and a tab
# (the key outside the michael layout) is closed by wt-app itself.
newworld prompt
( cd $main && print newbranch | "$bin/wt-app" --prompt ) >$world/out 2>&1; rc=$?
check "wt-app --prompt succeeds" test $rc -eq 0
check "wt-app --prompt makes the space for the entered branch" did 'space.new.*proj-newbranch'
check "wt-app --prompt closes its own tab" did 'tab.close {"id":"tb-r","confirmed":true}'
check "the tab closes after the space is made" before 'space.new' 'tab.close'
check "wt-app --prompt does not hold the popup open" test -z "$(grep 'Press Enter to close.' $world/out)"

# When wt fails the popup is held open, with the message on screen: a folder where the checkout
# would go that is not a worktree makes wt refuse. The tab stays too, if there is one.
newworld prompt-fails; mkdir $world/repos/proj-junk
( cd $main && run_held junk "$bin/wt-app" --prompt ); rc=$?
check "wt-app --prompt exits non-zero when wt fails" test $rc -ne 0
check "...makes no space" not_did 'space.new'
check "...says to press Enter" grep -q 'Press Enter to close.' $world/out
check "...and was still waiting for it when released" test -e $world/held
check "...and keeps its tab" not_did 'tab.close'

# Only --prompt is left: any other argument list (none, a branch, --no-focus, --prompt with more)
# is a form retired with the TUI. It prints the usage and exits 1 before sourcing anything, so no
# checkout and no space is made.
newworld wt-app-retired
mkdir -p $world/marker/.config/zsh
print -r -- ": > $world/sourced" > $world/marker/.config/zsh/functions
wt_app_refusal() { ( cd $main && HOME=$world/marker "$bin/wt-app" "$@" </dev/null ) >$world/out 2>$world/err; rc=$? }
for args in "" "newbranch" "newbranch start" "--no-focus newbranch" "--prompt --no-focus" "--prompt newbranch" "--no-focus --prompt" "--on otherbox /r" "--prompt --on otherbox"; do
  rm -f $world/sourced
  wt_app_refusal ${=args}
  check "wt-app $args is refused with exit 1" test $rc -eq 1
  check "...with the usage on stderr" grep -q -- 'wt-app --prompt' $world/err
  check "...and nothing on stdout" test ! -s $world/out
  check "...sourcing nothing" test ! -e $world/sourced
done
wt_app_refusal --prompt --on otherbox ""
check "wt-app --prompt --on with an empty folder is refused, sourcing nothing" test $rc -eq 1 -a ! -e $world/sourced

# --on: the branch is asked for here, and otherbox's wt runs in the folder.
newworld prompt-on
print 1 > $STUB_DIR/exec-zsh-rc
run_held newbranch "$bin/wt-app" --prompt --on otherbox /r/Org/repo; rc=$?
check "wt-app --prompt --on asks for the branch, naming the machine" grep -q 'Branch on otherbox: ' $world/out
check "...and has otherbox run wt in the folder" did 'hc exec --on otherbox --cwd /r/Org/repo .* wt wt newbranch id='
check "...holding the popup when that fails" test $rc -ne 0 -a -e $world/held
check "...with no checkout and no space here" not_did 'space.new'

# --- edit-scrollback ------------------------------------------------------------------------
# The terminal's text goes to Neovim in a temp file, cursor on the last line, and the file goes
# when Neovim does. The screen's trailing blank lines are not part of it.
newworld scrollback
mkdir -p $world/nvim-bin $world/tmp
cat > $world/nvim-bin/nvim <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/nvim-args"
cp "$3" "$STUB_DIR/nvim-saw"
echo "$3" > "$STUB_DIR/nvim-file"
exit ${STUB_NVIM_RC:-0}
EOF
chmod +x $world/nvim-bin/nvim
printf 'one\ntwo\n\n\n' > $STUB_DIR/read-t5
PATH=$world/nvim-bin:$PATH TMPDIR=$world/tmp "$bin/edit-scrollback" t5 >$world/out 2>&1; rc=$?
check "edit-scrollback succeeds" test $rc -eq 0
check "edit-scrollback reads the terminal's history" did 'hc read t5 --lines'
check "nvim opens at the last line of a file" test "$(sed -n 1p $STUB_DIR/nvim-args)" = +
check "nvim gets the terminal's text, without the trailing blank lines" test "$(<$STUB_DIR/nvim-saw)" = $'one\ntwo'
check "the temp file is gone afterwards" test ! -e "$(<$STUB_DIR/nvim-file)"
# A failing Neovim holds the popup open, as a failing read does, instead of closing it unread.
run_held "" env STUB_NVIM_RC=3 PATH=$world/nvim-bin:$PATH TMPDIR=$world/tmp "$bin/edit-scrollback" t5; rc=$?
check "edit-scrollback reports a failing nvim" test $rc -eq 1 -a "$(grep -c 'nvim exited 3' $world/out)" -eq 1
check "...and holds the popup open until it is read" test -e $world/held

newworld nofocus-off
"$bin/open-space" $world/repos/fresh >/dev/null 2>&1; rc=$?
check "open-space without the flag succeeds" test $rc -eq 0
check "open-space without the flag leaves focus to the new space" not_did 'space.select'

newworld existing
"$bin/open-space" --no-focus $wt >/dev/null 2>&1; rc=$?
check "--no-focus on a folder with a space succeeds" test $rc -eq 0
check "--no-focus does not select the existing space" not_did 'space.select {"id":"sp-wt"}'

newworld existing-focus
"$bin/open-space" $wt >/dev/null 2>&1
check "without the flag an existing space is selected" did 'space.select {"id":"sp-wt"}'

# An app that answers ls with its error instead of a listing (no window, as on a machine nobody is
# logged in to) is refused with that error, never jq's, and nothing is made.
for how in focus nofocus; do
  newworld lserror-$how; print '{"error":"no window"}' > $STUB_DIR/ls-raw
  "$bin/open-space" ${${how:#focus}:+--no-focus} $world/repos/fresh >/dev/null 2>$world/err; rc=$?
  check "an ls answer with no spaces in it is refused ($how)" test $rc -eq 1
  check "...naming the app's error ($how)" grep -qF 'open-space: the app did not list its spaces: no window' $world/err
  check "...not as jq's ($how)" test -z "$(grep -F 'Cannot iterate' $world/err)"
  check "...and makes no space ($how)" not_did 'space.new'
done

# --- the Codex pane outlives Ctrl+C ----------------------------------------------------------
# A second Ctrl+C to quit Codex can land after Codex has left raw mode, so the signal kills it;
# an interactive shell then drops the rest of its command line, `exec` included, and the pane
# closes. Run the split's own wrapper on a pty around a program killed that way: it must still
# reach the shell it hands over to ($0, here a stand-in that only says so).
# interrupted <pane.split json> <what the wrapper gets after $0...>
interrupted() {
  local -a sh; sh=("${(@f)$(jq -r '.argv[0,1,2]' <<<"$1")}")
  ZDOTDIR=$world/zdot script -q /dev/null "${sh[@]}" $world/after "${@[2,-1]}" </dev/null 2>&1
}
codex_split() { sed -n 's/^herdr-app do pane.split \(.*"argv".*\)$/\1/p' $LOG | head -1 }
ctrlc_world() {
  newworld $1; mkdir -p $world/zdot $world/repos/fresh; : > $world/zdot/.zshrc
  printf '#!/bin/sh\necho SHELL-REACHED\n' > $world/after; chmod +x $world/after
}
typeset -i skipped=0
if script -q /dev/null true </dev/null >/dev/null 2>&1; then
  ctrlc_world ctrlc
  "$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1
  check "the Codex pane survives a Ctrl+C that kills Codex" \
    grep -q SHELL-REACHED <(interrupted "$(codex_split)" 'sh -c "kill -INT \$\$"')
  ctrlc_world ctrlc-cmd
  "$bin/open-space" --no-focus --codex-cmd 'codex resume x' $world/repos/fresh >/dev/null 2>&1
  check "a resumed Codex pane survives a Ctrl+C that kills Codex" \
    grep -q SHELL-REACHED <(interrupted "$(codex_split)" 'sh -c "kill -INT \$\$"')
else
  skipped+=2; print -u2 -- "SKIP: no pseudo-terminal here (sandboxed?), the 2 Ctrl+C cases did not run"
fi

# --- the agents' commands --------------------------------------------------------------------
# Codex runs the TUI's pane command, read from the file the way xreview reads it: the first line
# that is neither a comment nor empty. Nothing of it is kept in open-space.
newworld panecmd
cat > $HOME/.config/herdr-app/codex-pane-command <<'EOF'
# a comment

  # an indented comment
codex --sandbox workspace-write --model x
codex --second line
EOF
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "the pane command is read from the file" test $rc -eq 0
check "the Codex split runs the file's first command line" test "$(jq -r '.argv[4]' <<<"$(codex_split)")" = 'codex --sandbox workspace-write --model x'
check "no Codex split carries --no-daemon" not_did 'no-daemon'
newworld panecmd-shipped
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1
check "the shipped pane command launches Codex read-only, never asking" test "$(jq -r '.argv[4]' <<<"$(codex_split)")" = 'codex --sandbox read-only --ask-for-approval never'
newworld panecmd-xdg; mkdir -p $world/xdg/herdr-app; print -r -- 'codex --from-xdg' > $world/xdg/herdr-app/codex-pane-command
XDG_CONFIG_HOME=$world/xdg "$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1
check "the file is looked for under XDG_CONFIG_HOME, as xreview does" test "$(jq -r '.argv[4]' <<<"$(codex_split)")" = 'codex --from-xdg'

# A file that is missing, empty or only comments is no command: refused before the app is asked
# anything, so nothing is half-built.
newworld panecmd-missing; rm $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" --no-focus $world/repos/fresh >$world/out 2>&1; rc=$?
check "a missing pane command file is refused" test $rc -ne 0
check "...naming the file" grep -q "$HOME/.config/herdr-app/codex-pane-command" $world/out
check "...nothing half-built: no tab made either" not_did 'tab.new'
check "...and makes no space" not_did 'space.new'
newworld panecmd-empty; : > $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "an empty pane command file is refused" test $rc -ne 0
check "...and makes no space" not_did 'space.new'
newworld panecmd-comments; printf '# only\n\n# comments\n' > $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "a pane command file of comments is refused" test $rc -ne 0
check "...and makes no space" not_did 'space.new'
# Focusing a space that exists needs no pane command: only making one does.
newworld panecmd-existing; rm $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" $wt >/dev/null 2>&1; rc=$?
check "an existing space is focused without the pane command file" test $rc -eq 0
check "...it is selected" did 'space.select {"id":"sp-wt"}'
check "...and nothing is made" not_did 'space.new'
# --pick closes its own tab when it is done, but not on a refusal, which must stay readable.
newworld panecmd-pick; git init -q $world/repos/fresh
( cd $world/repos/fresh && "$bin/open-space" --pick ) >$world/out 2>&1; rc=$?
check "--pick with the pane command file there makes the space" test $rc -eq 0 -a "$(grep -c 'space.new' $LOG)" -eq 1
check "--pick closes its own tab when it has made the space" did 'tab.close {"id":"tb-r","confirmed":true}'
newworld panecmd-pick-missing; git init -q $world/repos/fresh; rm $HOME/.config/herdr-app/codex-pane-command
( cd $world/repos/fresh && "$bin/open-space" --pick ) >$world/out 2>&1; rc=$?
check "--pick without the pane command file is refused" test $rc -ne 0
check "...naming the file" grep -q "$HOME/.config/herdr-app/codex-pane-command" $world/out
check "...makes no space" not_did 'space.new'
check "...and leaves its tab open, with the refusal on screen" not_did 'tab.close'
newworld panecmd-pick-existing; rm $HOME/.config/herdr-app/codex-pane-command
( cd $main && "$bin/open-space" --pick ) >$world/out 2>&1; rc=$?
check "--pick of an existing space needs no pane command file" test $rc -eq 0
check "...and closes its own tab" did 'tab.close {"id":"tb-r","confirmed":true}'

# The runtime tab is best effort: the app can adopt the tab tab.new made and refuse its split. The
# agents tab, with Claude and Codex, is what a line needs; Codex's pane is not optional.
# The stub's terminals: tNEW1 (pane pN1) is the agents tab's, tNEW2 (pN2) the runtime tab's.
newworld runtime-split-fails; : > $STUB_DIR/splitfail-pN2
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>$world/err; rc=$?
check "a runtime split that fails still exits 0" test $rc -eq 0
check "...with one line saying the runtime tab is incomplete" test "$(grep -c "open-space: the runtime tab of $world/repos/fresh is incomplete (.*); the agents tab is open\.\$" $world/err)" -eq 1
check "...and the line is the only thing on stderr" test "$(wc -l < $world/err)" -eq 1
check "...the Codex split came before it" before 'pane.split.*"pane":"pN1"' 'pane.split.*"pane":"pN2"'
check "...and the agents tab is selected after it" before 'pane.split.*"pane":"pN2"' 'tab.select {"id":"tbNEW"}'
newworld runtime-terminal-missing; : > $STUB_DIR/lsmiss-tNEW2
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>$world/err; rc=$?
check "a runtime terminal missing from ls still exits 0" test $rc -eq 0
check "...with the incomplete line" grep -q 'open-space: the runtime tab of .* is incomplete' $world/err
check "...splits no runtime pane" not_did 'pane.split.*"direction":"down"'
check "...and selects the agents tab" did 'tab.select {"id":"tbNEW"}'
newworld codex-split-fails; : > $STUB_DIR/splitfail-pN1
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "a Codex split that fails exits non-zero" test $rc -ne 0
check "...and makes no runtime tab" not_did 'tab.new'
newworld runtime-fails-pick; git init -q $world/repos/fresh; : > $STUB_DIR/splitfail-pN2
( cd $world/repos/fresh && "$bin/open-space" --pick ) >$world/out 2>&1; rc=$?
check "--pick with the runtime split failing exits 0" test $rc -eq 0
check "...keeps its own tab open" not_did 'tab.close'
check "...with the warning on screen" grep -q 'the runtime tab of .* is incomplete' $world/out

# --pick follows the project's home (~/.config/code/config.json): dev hands the selection to the
# machine the project lives on. The checkouts are under the scratch ~/Code/Org/repo, inside the
# rule; the stub fzf picks the first row (the primary checkout), `lastrow` swaps in one that picks
# the linked one. hc's `exec` is a stub that succeeds, and answers `machine ls` from a file.
HERE=$(/bin/hostname -s)
homeworld() { # <name> <config json|-> [detach]: a primary and a linked checkout under ~/Code/Org
  newworld $1; mkdir -p $HOME/Code/Org $HOME/.config/code
  local g=(git -c user.name=t -c user.email=t@t -c commit.gpgsign=false)
  $g init -q --template= -b main $HOME/Code/Org/repo
  $g -C $HOME/Code/Org/repo commit -q --allow-empty -m init
  $g -C $HOME/Code/Org/repo worktree add -q -b feat $HOME/Code/Org/repo-feat
  [[ ${3-} != detach ]] || $g -C $HOME/Code/Org/repo-feat checkout -q --detach
  [[ $2 == - ]] || print -r -- $2 > $HOME/.config/code/config.json
  print -r -- '{"machines":[{"name":"otherbox","state":"connected"}]}' > $STUB_DIR/hc-machines.json
}
lastrow() { rm $HOME/.local/bin/fzf; printf '#!/bin/sh\ntail -1\n' > $HOME/.local/bin/fzf; chmod +x $HOME/.local/bin/fzf }
pick_in() { ( cd $1 && "$bin/open-space" --pick "${@:2}" ) >$world/out 2>&1 }
remote_space() { # <id> <folder>: a space the app shows for a checkout that is open on otherbox
  jq --arg id $1 --arg f $2 '.spaces += [{id: $id, name: $id, folder: $f, machine: "otherbox", active: false, tabs: []}]' $STUB_LS > $STUB_LS.new
  mv $STUB_LS.new $STUB_LS
}
cfg_other='{"default_machine":"otherbox","projects":{}}'
tabclosed() { did 'tab.close {"id":"tb-r","confirmed":true}' }
after_ok() { (( rc == 0 )) && "$@" }  # the last run succeeded, and <command> holds
after_ok_not() { (( rc != 0 )) && "$@" }  # the last run failed, and <command> holds
count_is() { test "$(grep -c -- "$2" $LOG)" -eq $1 }

homeworld home-other $cfg_other
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick with the home on another machine succeeds" test $rc -eq 0
check "...hands the primary checkout to otherbox, as a path under ~/Code" did 'hc exec --on otherbox .* dev Org/repo Org/repo primary  id='
check "...makes no space here and selects none" test "$(grep -c 'space\.\(new\|select\)' $LOG)" -eq 0
check "...and closes its own tab" tabclosed
homeworld home-other-linked $cfg_other; lastrow
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick of a linked checkout hands over its path, project, kind and branch" did 'hc exec --on otherbox .* dev Org/repo-feat Org/repo branch refs/heads/feat id='
check "...and closes its own tab" tabclosed
homeworld home-other-entry '{"default_machine":"'$HERE'","projects":{"Org/repo":"otherbox"}}'
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick follows the project's own entry over the default" after_ok did 'hc exec --on otherbox'
homeworld home-other-detached $cfg_other detach; lastrow
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick of a detached checkout with the home elsewhere makes no space here" after_ok not_did 'space.new'
check "...and hands it over for the home machine to refuse or open" did 'hc exec --on otherbox .* dev Org/repo-feat Org/repo detached  id='
check "...closing its own tab" tabclosed
homeworld home-other-focus $cfg_other; lastrow; remote_space otherbox/spR $HOME/Code/Org/repo-feat
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick selects the space the home machine opened, on this screen" after_ok did 'space.select {"id":"otherbox/spR"}'
check "...and no local space" count_is 0 'space.new'
check "...and closes its own tab" tabclosed
homeworld home-other-nofocus $cfg_other; lastrow; remote_space otherbox/spR $HOME/Code/Org/repo-feat
pick_in $HOME/Code/Org/repo --no-focus; rc=$?
check "--pick --no-focus hands over" after_ok did 'hc exec --on otherbox .* dev Org/repo-feat Org/repo branch refs/heads/feat id='
check "...and does not select the remote space" not_did 'space.select {"id":"otherbox/spR"}'
check "...closing its own tab" tabclosed
homeworld home-other-down $cfg_other; rm $STUB_DIR/hc-machines.json
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick fails when the home machine is not connected" test $rc -ne 0
check "...says so" grep -q otherbox $world/out
check "...makes no space here and sends nothing" count_is 0 'space.new\|hc exec'
check "...and leaves its tab open, with the refusal on screen" not_did 'tab.close'

homeworld home-none -
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick with no file makes the space here" test $rc -eq 0 -a "$(grep -c 'space.new' $LOG)" -eq 1
check "...and sends nothing to hc" not_did 'hc exec'
homeworld home-none-detached - detach; lastrow
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick of a detached checkout with no file still makes its space here" after_ok did 'space.new.*"folder":"'$HOME'/Code/Org/repo-feat"'
check "...and closes its own tab" tabclosed
homeworld home-here '{"default_machine":"'$HERE'","projects":{}}'
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick with this machine as the home makes the space here" test $rc -eq 0 -a "$(grep -c 'space.new' $LOG)" -eq 1
check "...sends nothing to hc" not_did 'hc exec'
check "...and closes its own tab" tabclosed
homeworld home-here-detached '{"default_machine":"'$HERE'","projects":{}}' detach; lastrow
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick of a detached checkout whose home is this machine makes its space here" after_ok did 'space.new.*"folder":"'$HOME'/Code/Org/repo-feat"'
homeworld home-broken '{"default_machine":"otherbox"'
pick_in $HOME/Code/Org/repo; rc=$?
check "--pick with a broken file exits non-zero" test $rc -ne 0
check "...prints the code-home: line" grep -q '^code-home: ' $world/out
check "...makes no space and sends nothing" count_is 0 'space.new\|hc exec'
check "...and leaves its tab open, with the refusal on screen" not_did 'tab.close'
# --pick --on: the checkouts of another machine, chosen here in a popup. Its space is selected when
# the app lists it, whatever the project's home; otherwise otherbox's own dev opens it first.
far="/r/Org/my répo-feat"
far_lists() { printf 'worktree %s\nHEAD 0\nbranch refs/heads/feat\n\nworktree /r/Org/repo\nHEAD 0\nbranch refs/heads/main\n\n' $1 > $STUB_DIR/exec-git }
farworld() { # <name>: otherbox's listing has $far first; this computer has a space on that path too
  homeworld $1 '{"default_machine":"'$HERE'","projects":{}}'
  far_lists $far
  print -r -- $'noise: x\n:'$far > $STUB_DIR/exec-zsh
  add_space sp-here $far tH idle
}
on_cmd=($bin/open-space --pick --on otherbox /r/Org/repo)
pick_on() { $on_cmd </dev/null >$world/out 2>&1 }
no_hold() { ! grep -q 'Press Enter' $world/out }
selects_far() { did 'space.select {"id":"otherbox/spF"}' && not_did 'sp-here"}' }
farworld pick-on-listed; remote_space otherbox/spF $far
pick_on; rc=$?
check "--pick --on with the checkout's space open selects it" after_ok selects_far
check "...having only asked otherbox for its checkouts" test "$(grep 'hc exec' $LOG | cut -d' ' -f1-9)" = 'hc exec --on otherbox --cwd /r/Org/repo -- git worktree'
check "...and does not hold the popup" no_hold
homeworld pick-on-home-elsewhere '{"default_machine":"thirdbox","projects":{}}'
far_lists $HOME/Code/Org/repo-feat; remote_space otherbox/spF $HOME/Code/Org/repo-feat
pick_on; rc=$?
check "--pick --on selects an open space whose project lives on a third machine" after_ok selects_far
check "...and hands nothing over" not_did 'zsh -ic'
farworld pick-on-new
jq --arg f $far '.spaces += [{id: "otherbox/spF", folder: $f, machine: "otherbox", tabs: []}]' $STUB_LS > $STUB_DIR/ls-after.json
pick_on; rc=$?
check "--pick --on of a checkout with no space has otherbox's dev open it" did "hc exec --on otherbox --cwd $far .* dev dev $far id="
check "...then selects that space" after_ok selects_far
check "...makes none here" not_did 'space.new'
check "...and does not hold the popup" no_hold
for prog in git zsh; do
  farworld pick-on-$prog-fails; print 1 > $STUB_DIR/exec-$prog-rc
  run_held "" $on_cmd; rc=$?
  check "--pick --on with the $prog call failing exits non-zero" test $rc -ne 0
  check "...holds the popup with hc's message on screen" test -e $world/held -a "$(grep -c 'hc: stub' $world/out)" -eq 1
  check "...and selects nothing" not_did 'space.select'
done
fzf_exits() { rm $HOME/.local/bin/fzf; printf '#!/bin/sh\nexit %s\n' $1 > $HOME/.local/bin/fzf; chmod +x $HOME/.local/bin/fzf }
farworld pick-on-fzf-fails; fzf_exits 2
run_held "" $on_cmd; rc=$?
check "--pick --on with fzf failing holds the popup, with the reason on screen" test $rc -ne 0 -a -e $world/held -a "$(grep -c 'fzf exit 2' $world/out)" -eq 1
farworld pick-on-cancelled; fzf_exits 130
pick_on; rc=$?
check "--pick --on cancelled exits 0 without holding" after_ok no_hold
check "...and does nothing more" test "$(grep -c . $LOG)" -eq 1
newworld on-alone
for args in "--on otherbox /r" "--pick --on" "--pick --on otherbox"; do
  "$bin/open-space" ${=args} </dev/null >/dev/null 2>$world/err; rc=$?
  check "open-space $args is refused" test $rc -ne 0 -a "$(grep -c -- '--on needs' $world/err)" -eq 1
done
check "...and nothing was asked of anyone" test ! -s $LOG

homeworld home-notpick $cfg_other
"$bin/open-space" --no-focus $HOME/Code/Org/repo >/dev/null 2>&1; rc=$?
check "a plain open-space does not consult the file" test $rc -eq 0 -a "$(grep -c 'space.new' $LOG)" -eq 1

# A line's row nests in the sidebar only under a space of its main checkout, so making the line's
# space makes that one first when this machine has none. A homeworld has a space for neither.
mainspace() { homeworld mainspace-$1 -; prime=$HOME/Code/Org/repo; line=$prime-feat }
last_space_call() { grep '^herdr-app do space\.' $LOG | tail -1 | grep -q -- "$1" }
mainspace both; remote_space otherbox/spR $prime  # one on another machine does not count
"$bin/open-space" $line >/dev/null 2>$world/err; rc=$?
check "a line's new space comes with one for its main checkout" after_ok count_is 2 'space.new'
check "...made first" before 'space.new.*"folder":"'$prime'"' 'space.new.*"folder":"'$line'"'
check "...with a Codex pane" count_is 2 'pane.split.*"direction":"right"'
check "...and a runtime tab" did 'tab.new.*"folder":"'$prime'"'
check "...which gives focus back before the line's is made" before 'space.select {"id":"sp-main"}' 'space.new.*"folder":"'$line'"'
check "...leaving focus on the line" last_space_call 'space.new.*"folder":"'$line'"'
check "...and nothing on stderr" test ! -s $world/err
mainspace nofocus
GIT_DIR=$world/none "$bin/open-space" --no-focus $line >/dev/null 2>&1; rc=$?
check "--no-focus makes both spaces, whatever GIT_DIR the caller exports" after_ok count_is 2 'space.new'
check "...and focus ends where it was" last_space_call 'space.select {"id":"sp-main"}'
mainspace there; add_space sp-prime $prime tP idle
"$bin/open-space" $line >/dev/null 2>&1; rc=$?
check "a main checkout that has a space gets no second one" after_ok count_is 1 'space.new'
mainspace closed; add_space sp-line $line tL idle
"$bin/open-space" $line >/dev/null 2>&1; rc=$?
check "focusing a line's space opens none for its main checkout" after_ok not_did 'space.new'
mainspace resume
"$bin/open-space" --claude-cmd 'claude --resume c' --codex-cmd 'codex resume x' $line >/dev/null 2>&1; rc=$?
check "the line's resume commands do not reach its main checkout's Claude: its space is bare" after_ok not_did 'space.new.*"folder":"'$prime'".*"argv"'
check "...and that space is made" after_ok did 'space.new.*"folder":"'$prime'","tab":"agents"}'
check "...its Claude shell labeled for the main folder" did 'hc-args \[label\].*"start":"claude","cwd":"'$prime'"'
check "...its Codex shell labeled for the main folder" did 'hc-args \[label\].*"start":"codex","cwd":"'$prime'"'
check "...nor its Codex: the first pane to get one is the line's" before 'space.new.*"folder":"'$line'"' 'pane.split.*codex resume x'
# --codex-cmd spares the line the pane command file; open-space still reads it for the main checkout's bare space.
mainspace fails; rm $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" --codex-cmd 'codex resume x' $line >/dev/null 2>$world/err; rc=$?
check "a main space that cannot be opened leaves the line's" after_ok did 'space.new.*"folder":"'$line'"'
check "...with a warning naming the main checkout" grep -qF "open-space: no complete space for the main checkout ($prime);" $world/err
mainspace fails-pick; rm $HOME/.config/herdr-app/codex-pane-command; lastrow
pick_in $prime --codex-cmd 'codex resume x'; rc=$?
check "...and --pick keeps its tab open on it" after_ok not_did 'tab.close'
# Only the main checkout's runtime tab fails: both spaces are made, and what was said is kept in view.
mainspace runtime-pick; lastrow; : > $STUB_DIR/splitfail-once-pN2
pick_in $prime; rc=$?
check "--pick keeps its tab open on the main space's incomplete runtime tab" after_ok not_did 'tab.close'
check "...with the warning on screen" grep -qF "the runtime tab of $prime is incomplete" $world/out
check "...and both spaces made" count_is 2 'space.new'
mainspace bare
git clone -q --bare --template= $prime $world/bare.git && git -C $world/bare.git worktree add -q $world/bare-feat feat
"$bin/open-space" $world/bare-feat >/dev/null 2>$world/err; rc=$?
check "a line of a bare repository opens alone" after_ok count_is 1 'space.new'
check "...with the warning" grep -q 'open-space: no complete space for the main checkout' $world/err
# git names the git directory as the main checkout here, and a space must not open on that.
mainspace sepgit
git init -q --template= -b main --separate-git-dir=$world/sep.git $world/sep
git -C $world/sep -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m init
git -C $world/sep worktree add -q -b feat $world/sep-feat
"$bin/open-space" $world/sep-feat >/dev/null 2>$world/err; rc=$?
check "a line whose main checkout git does not name opens alone" after_ok count_is 1 'space.new'
check "...with the warning" grep -q 'open-space: no complete space for the main checkout' $world/err

# --- a bare space: two plain shells that carry the agents' start labels --------------------------
# --bare makes the space without argv, and labels the two shells (michael.agent, JSON); opening a
# space that has such labels starts them, through bin/space-agents, which the stubs answer.
newworld bare-new
"$bin/open-space" --no-focus --bare $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "open-space --bare makes the space" test $rc -eq 0
check "...with no program in either shell" not_did '"argv"'
check "...a Codex shell split to the right of the first" did 'pane.split {"direction":"right","pane":"pN1"}'
check "...the first shell labeled claude, as the app's terminal named it" \
  did 'hc-args \[label\] \[tNEW1\] \[michael.agent={"start":"claude","cwd":"'$world'/repos/fresh"}\]'
check "...the split's terminal labeled codex" \
  did 'hc-args \[label\] \[tNEW3\] \[michael.agent={"start":"codex","cwd":"'$world'/repos/fresh"}\]'
check "...with nothing else labeled" count_is 2 'hc-args \[label\]'
check "...every label call without the caller's identity" count_is 2 'hc label .* id=unset scope=unset'
check "...the runtime tab as for a full space" did 'tab.new.*"name":"runtime"'
check "...and nothing typed into a shell" not_did 'hc-args \[send\]'
check "...nothing on stderr" test ! -s $world/err

newworld bare-runtime-fails; : > $STUB_DIR/splitfail-pN2
"$bin/open-space" --no-focus --bare $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "a bare space whose runtime tab fails still succeeds" test $rc -eq 0
check "...with the incomplete-runtime warning once" test "$(grep -c 'the runtime tab of .* is incomplete' $world/err)" -eq 1
check "...and both shells labeled" count_is 2 'hc-args \[label\]'

newworld bare-label-fails; : > $STUB_DIR/labelfail-tNEW3
"$bin/open-space" --no-focus --bare $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "a bare space whose label fails exits 1" test $rc -eq 1
check "...saying the space is open but its agents cannot be started" \
  grep -qF "open-space: $world/repos/fresh is open, but its agents cannot be started (labeling tNEW3 failed)" $world/err
check "...with the space and its runtime tab made all the same" after_ok_not did 'tab.new.*"name":"runtime"'

for opt in --codex-cmd --claude-cmd; do
  newworld bare-$opt
  "$bin/open-space" --no-focus --bare $opt x $world/repos/fresh >$world/out 2>$world/err; rc=$?
  check "--bare with $opt is refused" test $rc -eq 1
  check "...saying why" grep -qF 'open-space: --bare starts no agents, so it takes no agent command' $world/err
  check "...making no space" not_did 'space.new'
done

# the pickers' hand-overs open a full space on the other side, so --bare cannot go with --pick
typeset -i bp=0
for args in "--pick --bare" "--bare --pick" "--pick --on otherbox --bare FOLDER"; do
  (( ++bp ))
  { newworld bare-pick-$bp; } 2>$root/bare-pick-setup-$bp
  check "open-space $args: its world is set up without a word on stderr" test ! -s $root/bare-pick-setup-$bp
  "$bin/open-space" ${=args//FOLDER/$world/repos/fresh} >$world/out 2>$world/err; rc=$?
  check "open-space $args: refused" test $rc -eq 1
  check "...saying why" grep -qF 'open-space: --bare takes no --pick' $world/err
  check "...with no app or hc call" test ! -s $LOG
done

# bare_space <folder> — the space sp-bare for a folder: an agents tab (tB1, tB2) and a runtime tab.
bare_space() {
  jq --arg f $1 '.spaces += [{id: "sp-bare", name: "bare", folder: $f, machine: null, active: false, tabs: [
    {id: "tb-runtime", name: "runtime", terminals: [{terminal: "tB3", pane: "pB3", status: null, app: null, sub_agents: []}]},
    {id: "tb-agents", name: "agents", terminals: [
      {terminal: "tB1", pane: "pB1", status: null, app: null, sub_agents: []},
      {terminal: "tB2", pane: "pB2", status: null, app: null, sub_agents: []}]}]}]' $STUB_LS > $STUB_LS.new
  mv $STUB_LS.new $STUB_LS
  jq -n '{terminals: [{address: "tB1"}, {address: "tB2"}]}' > $STUB_DIR/hc-ls.json
  local t s; for t s in tB1 claude tB2 codex; do
    jq -n --arg l "$(jq -nc --arg s $s --arg c $1 '{start: $s, cwd: $c}')" \
      '{pid: 100, labels: {"michael.agent": $l}, foreground: {argv: ["zsh"], cwd: "/", name: "zsh", pid: 100}, status: null}' > $STUB_DIR/get-$t.json
    # the label survives the send: only space-agents' own `hc label` call clears it
    jq -n --arg l "$(jq -nc --arg s $s --arg c $1 '{start: $s, cwd: $c}')" --arg a $([[ $s == claude ]] && print claude-code || print codex) --arg n $s \
      '{pid: 100, labels: {"michael.agent": $l}, foreground: {argv: [$n], cwd: "/", name: $n, pid: 200}, status: {app: $a, state: "idle"}}' > $STUB_DIR/sent-$t.json
  done
}
codex_first=$(grep -v '^[[:space:]]*#' ${bin:h}/codex-pane-command | grep . | head -1)

newworld bare-up; bare_space $world/repos/fresh
"$bin/open-space" $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "opening a space with start labels succeeds" test $rc -eq 0
check "...types Claude into its shell" did "hc-args \\[send\\] \\[tB1\\] \\[cd '$world/repos/fresh' && '$world/home/.local/bin/claude'\\]"
check "...and the Codex pane command into the other" did "hc-args \\[send\\] \\[tB2\\] \\[cd '$world/repos/fresh' && '$world/home/.local/bin/codex'${codex_first#codex}\\]"
check "...selects the space" did 'space.select {"id":"sp-bare"}'
check "...then its agents tab" before 'space.select {"id":"sp-bare"}' 'tab.select {"id":"tb-agents"}'
check "...makes no space" not_did 'space.new'
check "...each label released by a call of space-agents" test "$(grep -c 'hc-args \[label\] \[tB[12]\] \[michael.agent=\]' $LOG)" -eq 2
check "...and the labels are gone" test "$(jq -r '.labels | length' $STUB_DIR/get-tB1.json)$(jq -r '.labels | length' $STUB_DIR/get-tB2.json)" = 00
check "...and prints what space-agents said on stderr" grep -qF 'tB1: started claude' $world/err

newworld bare-up-nofocus; bare_space $world/repos/fresh
"$bin/open-space" --no-focus $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "--no-focus starts the agents of a space with start labels" test $rc -eq 0 -a "$(grep -c 'hc-args \[send\]' $LOG)" -eq 2
check "...selecting no tab and not that space" not_did 'tab.select\|space.select {"id":"sp-bare"}'

newworld bare-up-fails; bare_space $world/repos/fresh; : > $STUB_DIR/hc-ls-fail
"$bin/open-space" $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "a failed run of space-agents with no output fails open-space" test $rc -eq 1
check "...with the reason on stderr" grep -qF 'space-agents: cannot list the terminals of sp-bare' $world/err
check "...no tab selected" not_did 'tab.select'

newworld bare-up-reports; bare_space $world/repos/fresh; rm $STUB_DIR/sent-tB1.json
"$bin/open-space" $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "an agent that does not report fails open-space" test $rc -eq 1
check "...saying so on stderr" grep -qF 'tB1: not started in 1 s; its label is kept' $world/err
check "...and still selects the space and its agents tab" did 'tab.select {"id":"tb-agents"}'

# park_space <folder> <claude-id> — the space sp-bare whose agents tab has a parked Claude (tB1), as space-agents park leaves it
park_space() {
  bare_space $1
  local rec lab
  rec=$(jq -nc --arg c $2 --arg f $1 '{app: "claude", id: $c, cwd: $f, cmd: "'"'"'claude'"'"' '"'"'--resume'"'"' '"'"'\($c)'"'"'", fresh: "'"'"'claude'"'"'"}')
  lab=$(jq -nc --argjson r "$rec" '{park: $r}')
  jq --arg l "$lab" '.labels["michael.agent"] = $l' $STUB_DIR/get-tB1.json > $STUB_DIR/get-tB1.json.new && mv $STUB_DIR/get-tB1.json.new $STUB_DIR/get-tB1.json
  jq --arg l "$lab" '.labels["michael.agent"] = $l' $STUB_DIR/sent-tB1.json > $STUB_DIR/sent-tB1.json.new && mv $STUB_DIR/sent-tB1.json.new $STUB_DIR/sent-tB1.json
  jq -n '{terminals: [{address: "tB1"}]}' > $STUB_DIR/hc-ls.json
  rm -f $STUB_DIR/get-tB2.json $STUB_DIR/sent-tB2.json
}
newworld bare-parked; park_space $world/repos/fresh 11111111-1111-4111-8111-111111111111
mkdir -p $HOME/.claude/projects/p; : > $HOME/.claude/projects/p/11111111-1111-4111-8111-111111111111.jsonl
"$bin/open-space" $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "opening a space whose terminal is parked succeeds" test $rc -eq 0
check "...types the resume command of its session" did "hc-args \\[send\\] \\[tB1\\] \\[cd '$world/repos/fresh' && '$world/home/.local/bin/claude' '--resume' '11111111-1111-4111-8111-111111111111'\\]"
check "...selects the space, then its agents tab" before 'space.select {"id":"sp-bare"}' 'tab.select {"id":"tb-agents"}'
check "...the park label released by space-agents" did 'hc-args \[label\] \[tB1\] \[michael.agent=\]'
check "...and says what space-agents said on stderr" grep -qF 'tB1: resumed claude' $world/err

newworld bare-unlabeled
jq -n '{terminals: [{address: "t1"}, {address: "t2"}]}' > $STUB_DIR/hc-ls.json
"$bin/open-space" $wt >$world/out 2>$world/err; rc=$?
check "an existing space without labels is focused as before" test $rc -eq 0 -a -z "$(<$world/err)"
check "...selecting the space" did 'space.select {"id":"sp-wt"}'
check "...and no tab" not_did 'tab.select'
check "...typing nothing" not_did 'hc-args \[send\]'

newworld bare-existing; bare_space $world/repos/fresh
"$bin/open-space" --bare $world/repos/fresh >$world/out 2>$world/err; rc=$?
check "--bare on a folder with a space succeeds" test $rc -eq 0
check "...and only focuses it" did 'space.select {"id":"sp-bare"}'
check "...asking the core nothing, typing nothing" not_did '^hc '

# A line's space brings its main checkout's along as a bare space; its own is full.
mainspace bare-main
"$bin/open-space" $line >/dev/null 2>$world/err; rc=$?
check "a line's main checkout space is made bare" after_ok not_did 'space.new.*"folder":"'$prime'".*"argv"'
check "...with its two shells labeled for the main folder" count_is 2 'hc-args \[label\].*"cwd":"'$prime'"'
check "...the line's own space full, and none of it labeled" after_ok did 'space.new.*"folder":"'$line'".*"argv":\["claude"\]'
check "...no label for the line" not_did 'hc-args \[label\].*"cwd":"'$line'"'
check "...and nothing typed" not_did 'hc-args \[send\]'

# --codex-cmd names the command itself, so the file is not needed then.
newworld panecmd-given; rm $HOME/.config/herdr-app/codex-pane-command
"$bin/open-space" --no-focus --codex-cmd 'codex resume x' $world/repos/fresh >/dev/null 2>&1; rc=$?
check "--codex-cmd does not need the pane command file" test $rc -eq 0
check "...and runs that command" test "$(jq -r '.argv[4]' <<<"$(codex_split)")" = 'codex resume x'

# Claude starts as plain claude.
newworld claude-app
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1
check "the Claude tab starts plain claude" did 'space.new.*"argv":\["claude"\]'
# programs.json no longer overrides how the app's own menus start Claude.
check "programs.json has no claude override" \
  jq -e '.programs | has("claude") | not' ${bin:h}/programs.json >/dev/null
check "AGENTS.local.md, the notes the app has agents read, reaches the app's folder" test -s ${bin:h}/AGENTS.local.md
check "usage.sh reaches the app's folder, executable" test -x ${bin:h}/usage.sh
# The app names a key by the character the layout types: on ABC-AZERTY the digit row types
# & é " ' ( § è ! ç à, and only Shift makes it a digit. Each digit-row binding has both spellings.
azerty=$'&é"\'(§è!ç'
for mod action in cmd tab.select ctrl space.select cmd-alt agent.select; do
  check "keys.json binds $mod-1…9 and ABC-AZERTY's $mod-&…ç to $action 1…9" \
    jq -e --arg m $mod --arg a $action --arg az $azerty '($az | explode | map([.] | implode)) as $c
      | [range(1; 10) as $i | .global["\($m)-\($i)", "\($m)-\($c[$i - 1])"] == "\($a):\($i)"] | all' ${bin:h}/keys.json >/dev/null
done
check "keys.json binds cmd-0 and ABC-AZERTY's cmd-à to app.zoom_reset" \
  jq -e '[.global["cmd-0", "cmd-à"] == "app.zoom_reset"] | all' ${bin:h}/keys.json >/dev/null
check "keys.json binds Ctrl+Cmd+arrows to pane.resize that way" \
  jq -e '[("left", "right", "up", "down") as $d | .global["ctrl-cmd-\($d)"] == "pane.resize:\($d)"] | all' ${bin:h}/keys.json >/dev/null
check "keys.json binds alt-a to nav.agents and alt-shift-a to nav.park" \
  jq -e '.global["alt-a"] == "nav.agents" and .global["alt-shift-a"] == "nav.park"' ${bin:h}/keys.json >/dev/null
check "keys.json gives the michael layout popup.open on cmd-shift-o, and the rest open-space --pick in a tab" \
  jq -e '.["layout:michael"]["cmd-shift-o"] == "popup.open" and (.global["cmd-shift-o"].args.argv | (.[0] | endswith("/bin/open-space")) and .[1:] == ["--pick"])' ${bin:h}/keys.json >/dev/null
# A key written twice in one object keeps one of its bindings at most, and jq never says so.
check "keys.json names no key twice in one object" /usr/bin/python3 -I -c '
import json, sys
def once(pairs):
    keys = [k for k, _ in pairs]
    if len(set(keys)) != len(keys): sys.exit(1)
    return dict(pairs)
json.load(open(sys.argv[1]), object_pairs_hook=once)' ${bin:h}/keys.json

# --- the pinned PATH -------------------------------------------------------------------------
# open-space and close-own-tab run unsandboxed after the caller's PATH has served a repository's
# hooks, so a folder first on that PATH (a mise _.path the sandbox can write) must reach neither
# herdr-app nor jq: the trusted stubs are in $HOME/.local/bin, the shadows only touch a marker.
shadowed_world() {
  newworld $1; mkdir -p $world/evil
  local c; for c in herdr-app jq git fzf; do
    printf '#!/bin/sh\ntouch %s/marker\nexit 1\n' $world >| $world/evil/$c; chmod +x $world/evil/$c
  done
  export PATH=$world/evil:$PATH_BASE
}
shadowed_world pinned-open
"$bin/open-space" --no-focus $world/repos/fresh >/dev/null 2>&1; rc=$?
check "open-space succeeds with herdr-app and jq shadowed on the caller's PATH" test $rc -eq 0
check "...and made the space through the trusted herdr-app" did 'space.new'
check "...and split the Codex pane" did 'pane.split'
check "...and never ran a shadow" test ! -e $world/marker
shadowed_world pinned-pick; PATH=$PATH_BASE git init -q $world/repos/fresh
( cd $world/repos/fresh && "$bin/open-space" --pick ) >/dev/null 2>&1; rc=$?
check "open-space --pick succeeds with herdr-app, jq, git and fzf shadowed on the caller's PATH" test $rc -eq 0
check "...made the space and closed its own tab" test "$(grep -c 'space.new' $LOG)" -eq 1 -a "$(grep -c 'tab.close' $LOG)" -eq 1
check "...and never ran a shadow" test ! -e $world/marker
shadowed_world pinned-close
"$bin/close-own-tab" >/dev/null 2>&1; rc=$?
check "close-own-tab succeeds with herdr-app and jq shadowed on the caller's PATH" test $rc -eq 0
check "...and closed the tab through the trusted herdr-app" did 'tab.close {"id":"tb-r","confirmed":true}'
check "...and never ran a shadow" test ! -e $world/marker

# --- the helpers -----------------------------------------------------------------------------
newworld helpers
check "session-written: a Claude transcript on disk" test "$(mkdir -p $HOME/.claude/projects/p && : > $HOME/.claude/projects/p/sid.jsonl && $bin/session-written claude sid; print $?)" = 0
check "session-written: no Claude transcript" test "$($bin/session-written claude other; print $?)" = 1
export CODEX_HOME=$world/codex; mkdir -p $CODEX_HOME/sessions/d; : > $CODEX_HOME/sessions/d/rollout-xid.jsonl
check "session-written: a Codex transcript on disk" test "$($bin/session-written codex xid; print $?)" = 0
check "session-written: no Codex transcript" test "$($bin/session-written codex nope; print $?)" = 1
check "session-written: an unknown agent has none" test "$($bin/session-written pi sid; print $?)" = 1

mkdir -p $world/fg/locked/inner; chmod 000 $world/fg/locked
$bin/folder-gone $world/fg/absent; rc_absent=$?
$bin/folder-gone $world/fg; rc_there=$?
$bin/folder-gone $world/fg/locked/inner; rc_unknown=$?
chmod 755 $world/fg/locked
check "folder-gone: an absent folder is gone" test $rc_absent -eq 0
check "folder-gone: a present folder is not" test $rc_there -eq 1
check "folder-gone: an unreadable parent is unknown, not gone" test $rc_unknown -eq 2

# --- respaces ------------------------------------------------------------------------------
# The edits, against copies of the shipped mods' main.js (Herdr's own, read-only here). They need
# the installed app's mods; on a machine without them the 37 checks are skipped, not failed.
have_shipped() { [[ -f $shipped/menu/main.js && -f $shipped/spaces/main.js ]] }
# The patched menu's import from worktree-actions.js binds worktree, checkoutPlan, agentItems and agents, in any order.
imports_actions() {
  local line n
  line=$(grep -F 'from "./worktree-actions.js";' $1) || return 1
  for n in worktree checkoutPlan agentItems agents; do print -r -- $line | grep -qE "[{ ,]${n}[ ,}]" || return 1; done
}
if have_shipped; then
for mod in menu spaces new-menu tabs; do
  newworld patch-$mod; d=$world/$mod; mkdir -p $d; cp $shipped/$mod/main.js $d/main.js
  $bin/patch-mod $mod $d >/dev/null 2>&1; rc=$?
  check "patch-mod $mod applies to the shipped mod" test $rc -eq 0
  check "patch-mod $mod changed it" differs $shipped/$mod/main.js $d/main.js
done
# The "+" button opens the clone of the "+" menu, whose last two rows run wt's actions. The Open
# row's label is spelled with the six-character escape in Herdr's file, the New row's with the
# character itself.
check "the patched tabs opens michael-new-menu" grep -qF 'mod: "michael-new-menu", kind: "popup"' $root/patch-tabs/tabs/main.js
check "...and no longer opens new-menu" lacks 'mod: "new-menu"' $root/patch-tabs/tabs/main.js
nm=$root/patch-new-menu/new-menu/main.js
check "the patched new-menu imports plusRow" grep -qF 'import { plusRow } from "./worktree-actions.js";' $nm
check "...and spreads it into the New worktree row" grep -qF '"New worktree…", ...plusRow("new", space), () => openOverlay(' $nm
check "...and into the Open worktree row" grep -qF '"Open worktree\u2026", ...plusRow("open", space), () => openOverlay(' $nm
newworld patch-label; d=$world/new-menu; mkdir -p $d; sed 's/New worktree…/New worktree/' $shipped/new-menu/main.js > $d/main.js
cp $d/main.js $world/changed.js
$bin/patch-mod new-menu $d >$world/out 2>&1; rc=$?
check "patch-mod stops when a row's label changed" test $rc -ne 0
check "a changed label leaves the clone unpatched" cmp -s $d/main.js $world/changed.js
check "a changed label is reported as matching 0 times in edit 2" grep -q 'new-menu edit 2 matches 0 times' $world/out
newworld patch-signature; d=$world/new-menu; mkdir -p $d
sed 's/^  row(id, icon, name, action, hint = "", enabled = true) {$/  row(id, icon, name, action, hint = "", enabled = false) {/' $shipped/new-menu/main.js > $d/main.js
check "the signature case differs from the shipped mod by that one line" test "$(diff $shipped/new-menu/main.js $d/main.js | grep -c '^>')" -eq 1
cp $d/main.js $world/changed.js
$bin/patch-mod new-menu $d >$world/out 2>&1; rc=$?
check "patch-mod stops when row's signature changed" test $rc -ne 0
check "a changed row signature leaves the clone unpatched" cmp -s $d/main.js $world/changed.js
check "a changed row signature is reported as matching 0 times in edit 4" grep -q 'new-menu edit 4 matches 0 times' $world/out
anchor='} from "herdr";'
newworld patch-missing; d=$world/spaces; mkdir -p $d; grep -v -F "$anchor" $shipped/spaces/main.js > $d/main.js
$bin/patch-mod spaces $d >$world/out 2>&1; rc=$?
check "patch-mod stops when an anchor is missing" test $rc -ne 0
check "a missing anchor leaves the clone unpatched" cmp -s $d/main.js <(grep -v -F "$anchor" $shipped/spaces/main.js)
check "a missing anchor is reported as matching 0 times" grep -q 'matches 0 times' $world/out
newworld patch-twice; d=$world/spaces; mkdir -p $d; { cat $shipped/spaces/main.js; print -r -- "$anchor"; } > $d/main.js
$bin/patch-mod spaces $d >$world/out 2>&1; rc=$?
check "patch-mod stops when an anchor matches twice" test $rc -ne 0
check "a duplicated anchor leaves the clone unpatched" cmp -s $d/main.js <({ cat $shipped/spaces/main.js; print -r -- "$anchor"; })
check "a duplicated anchor is reported as matching 2 times" grep -q 'matches 2 times' $world/out
# rows.tail copies the mod's gitTail; a change of one character there must stop respaces.
newworld patch-gittail; d=$world/spaces; mkdir -p $d
sed 's/\.min_w(where ? SIDE_MIN : 0)/.min_w(where ? SIDE_MIN : 1)/' $shipped/spaces/main.js > $d/main.js
check "the gitTail case differs from the shipped mod by that one line" test "$(diff $shipped/spaces/main.js $d/main.js | grep -c '^>')" -eq 1
cp $d/main.js $world/changed.js
$bin/patch-mod spaces $d >$world/out 2>&1; rc=$?
check "patch-mod stops when Herdr's gitTail changed" test $rc -ne 0
check "a changed gitTail leaves the clone unpatched" cmp -s $d/main.js $world/changed.js
check "a changed gitTail is reported as a digest mismatch, naming rows.tail and the new digest" grep -q 'gitTail changed.*sha256 [0-9a-f]\{64\}.*rows\.tail.*set GITTAIL_SHA256' $world/out
# The method must also be found exactly once for its digest to mean anything.
sig='  gitTail(g, tree, name, t) {'
newworld patch-nogittail; d=$world/spaces; mkdir -p $d; grep -v -F "$sig" $shipped/spaces/main.js > $d/main.js
$bin/patch-mod spaces $d >$world/out 2>&1; rc=$?
check "patch-mod stops when gitTail is missing" test $rc -ne 0
check "a missing gitTail leaves the clone unpatched" cmp -s $d/main.js <(grep -v -F "$sig" $shipped/spaces/main.js)
check "a missing gitTail is reported as found 0 times, naming rows.tail" grep -q 'gitTail: its signature line is found 0 times.*rows\.tail' $world/out
newworld patch-twogittail; d=$world/spaces; mkdir -p $d
{ cat $shipped/spaces/main.js; awk -v s="$sig" '$0 == s { on = 1 } on { print } on && $0 == "  }" { exit }' $shipped/spaces/main.js; } > $d/main.js
cp $d/main.js $world/twice.js
check "the two-gitTail case holds the signature twice" test "$(grep -c -F "$sig" $d/main.js)" -eq 2
$bin/patch-mod spaces $d >$world/out 2>&1; rc=$?
check "patch-mod stops when gitTail is present twice" test $rc -ne 0
check "a duplicated gitTail leaves the clone unpatched" cmp -s $d/main.js $world/twice.js
check "a duplicated gitTail is reported as found 2 times, naming rows.tail" grep -q 'gitTail: its signature line is found 2 times.*rows\.tail' $world/out
else
  skipped+=37; print -u2 -- "SKIP: no installed Herdr app mods in $shipped; the 37 patch-mod checks did not run"
fi

# --- rows.js, phases.js and the usage mod: what the spaces pane draws, what waits while hidden ----
# Run headless under JavaScriptCore (the runtime herdr-app-resume uses): the modules' imports are
# pointed at fixtures/herdr-app/rows-stubs.js in a scratch copy, so the sources stay as they ship.
# The menus' worktree items and the popup mod run the same way, against
# fixtures/herdr-app/menu-stubs.js.
# Each test prints PASS/FAIL lines, counted here.
jsc=/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc
for f in $SRC/dot_config/herdr-app/patches/{phases,rows}.js $SRC/dot_config/herdr-app/mods/usage/main.js \
         $SRC/dot_config/herdr-app/mods/popup/main.js $SRC/dot_config/herdr-app/mods/nav/{main,agents,nvim}.js $SRC/dot_config/herdr-app/mods/resume/{main,decide}.js $SRC/dot_config/herdr-app/patches/worktree-actions.js $SRC/dot_config/herdr-app/mods/respaces-guard/main.js \
         $here/fixtures/herdr-app/{rows.test,hidden.test,usage.test,remote.test,local.test,respaces-guard.test,rows-stubs,plus.test,newmenu.test,menu.test,popup.test,nav.test,twins.test,resume.test,menu-stubs}.js; do
  [[ -f $f ]] || { print -u2 -- "missing ${f#$SRC/}"; exit 2 }
done
if [[ -x $jsc ]]; then
  d=$root/rows-js; mkdir -p $d
  stubbed() { sed -e "s|from \"gpui-kit\"|from \"./${2:-rows-stubs.js}\"|" -e "s|from \"gpui-base\"|from \"./${2:-rows-stubs.js}\"|" -e "s|from \"herdr\"|from \"./${2:-rows-stubs.js}\"|" $1 }
  stubbed $SRC/dot_config/herdr-app/patches/phases.js > $d/phases.js
  stubbed $SRC/dot_config/herdr-app/patches/rows.js > $d/rows.js
  stubbed $SRC/dot_config/herdr-app/mods/usage/main.js > $d/usage.js
  cp $here/fixtures/herdr-app/{rows.test,hidden.test,usage.test,remote.test,local.test,respaces-guard.test,rows-stubs,plus.test,newmenu.test,menu.test,popup.test,nav.test,twins.test,resume.test,menu-stubs}.js $d/
  # Each start of the guard the test makes is a fresh copy, so its module state is new and the stubs' shared values are not.
  for n in {1..24}; do stubbed $SRC/dot_config/herdr-app/mods/respaces-guard/main.js > $d/respaces-guard-$n.js; done
  stubbed $SRC/dot_config/herdr-app/patches/worktree-actions.js menu-stubs.js > $d/worktree-actions.js
  check "rows.js, phases.js, the usage mod and the respaces guard import only what the stubs stand in for" \
    test -z "$(grep -h '^import .* from "[^.]' $d/phases.js $d/rows.js $d/usage.js $d/respaces-guard-1.js)"
  stubbed $SRC/dot_config/herdr-app/mods/popup/main.js menu-stubs.js > $d/popup.js
  stubbed $SRC/dot_config/herdr-app/mods/nav/main.js menu-stubs.js > $d/nav.js
  stubbed $SRC/dot_config/herdr-app/mods/nav/agents.js menu-stubs.js > $d/agents.js
  stubbed $SRC/dot_config/herdr-app/mods/nav/nvim.js menu-stubs.js > $d/nvim.js
  stubbed $SRC/dot_config/herdr-app/mods/resume/main.js menu-stubs.js > $d/resume.js
  cp $SRC/dot_config/herdr-app/mods/resume/decide.js $d/decide.js
  check "worktree-actions.js, the popup mod, the nav mod's main.js, agents.js and nvim.js and the resume mod's main.js import only what menu-stubs.js stands in for" \
    test -z "$(grep -h '^import .* from "[^.]' $d/worktree-actions.js $d/popup.js $d/nav.js $d/agents.js $d/nvim.js $d/resume.js)"
  jstest() {
    js_out=$($jsc -m $d/$1.test.js 2>&1); js_rc=$?
    print -r -- $js_out
    js_pass=$(print -r -- $js_out | grep -c '^  PASS:'); js_fail=$(print -r -- $js_out | grep -c '^  FAIL:')
    (( passed += js_pass, total += js_pass + js_fail ))
    check "the $1 test ran cleanly (jsc exit $js_rc, $((js_pass + js_fail)) assertions)" test $js_rc -eq 0 -a $((js_pass + js_fail)) -gt 0
  }
  for t in rows hidden usage remote local respaces-guard plus popup nav twins resume; do jstest $t; done
  # The patched new-menu, as the installed app ships it: patch-mod's edits, then its imports stubbed.
  if have_shipped; then
    mkdir -p $d/nm; cp $shipped/new-menu/main.js $d/nm/main.js; $bin/patch-mod new-menu $d/nm >/dev/null 2>&1
    stubbed $d/nm/main.js menu-stubs.js > $d/new-menu.js
    check "the patched new-menu imports only what menu-stubs.js stands in for, and the row helper" \
      test -z "$(grep -h '^import .* from "[^.]' $d/new-menu.js)" -a -n "$(grep -F 'import { plusRow } from "./worktree-actions.js";' $d/new-menu.js)"
    jstest newmenu
    # The patched menu the same way; its items() is exported, so the test reads what render draws.
    mkdir -p $d/m; cp $shipped/menu/main.js $d/m/main.js; $bin/patch-mod menu $d/m >/dev/null 2>&1
    { stubbed $d/m/main.js menu-stubs.js; print 'export { items };' } > $d/menu.js
    check "the patched menu imports only what menu-stubs.js stands in for, and the actions" \
      test -z "$(grep -h '^import .* from "[^.]' $d/menu.js)" -a "$(imports_actions $d/menu.js; print $?)" = 0
    jstest menu
  else
    skipped+=4; print -u2 -- "SKIP: no installed Herdr app mods in $shipped; the 4 patched menu and new-menu checks did not run"
  fi
  # The remote read script: what phases.js sends to another machine, run here against scratch repositories.
  print 'import { FACTS } from "./phases.js"; print(FACTS);' > $d/facts.js
  $jsc -m $d/facts.js > $d/facts.sh; facts_rc=$?
  fr=$root/facts; fh=$fr/home; fh2=$fr/home-bare; T=$'\t'
  mkdir -p $fh/.config/herdr-app/bin $fh/.herdr/worktrees $fh2 $fr/plain
  print -r -- '#!/bin/sh
case $1 in *gone*) exit 0 ;; *unknown*) exit 2 ;; *) exit 1 ;; esac' > $fh/.config/herdr-app/bin/folder-gone
  chmod 755 $fh/.config/herdr-app/bin/folder-gone
  g() { HOME=$fh GIT_CONFIG_GLOBAL=/dev/null git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@" }
  g init -q --bare -b main $fr/origin.git
  g init -q -b main $fr/main
  g -C $fr/main commit -q --allow-empty -m one
  g -C $fr/main remote add origin $fr/origin.git
  g -C $fr/main push -q origin main
  for b in clean dirty ahead urlb; do g -C $fr/main worktree add -q -b $b $fr/w-$b; g -C $fr/w-$b push -q origin $b; done
  mkdir $fr/w-clean/sub
  odd=("tab:$fr/w${T}tab" "newline:$fr/w"$'\n'"nl")
  for p in $odd; do g -C $fr/main worktree add -q -b odd-${p%%:*} "${p#*:}"; done
  g -C $fr/main worktree add -q -b fresh $fr/w-fresh
  g -C $fr/main worktree add -q -b landed $fr/w-landed
  g -C $fr/main worktree add -q -b local $fr/w-local
  g -C $fr/main worktree add -q -b broken $fr/w-broken
  g -C $fr/main worktree add -q --detach $fr/w-det
  g -C $fr/main worktree add -q -b nw $fh/.herdr/worktrees/nw
  print x > $fr/w-dirty/new.txt
  g -C $fr/w-ahead commit -q --allow-empty -m two
  g -C $fr/w-landed commit -q --allow-empty -m three
  g -C $fr/w-landed push -q origin landed
  g -C $fr/w-local commit -q --allow-empty -m four
  g -C $fr/w-broken commit -q --allow-empty -m five
  print -n garbage > "$(g -C $fr/w-broken rev-parse --path-format=absolute --git-path index)"
  facts() { HOME=$fh PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c "$(<$d/facts.sh)" sh "$@" }
  sha=$(g -C $fr/w-clean rev-parse origin/clean)
  check "jsc exported the FACTS script from the stubbed phases.js (exit $facts_rc, a non-empty script)" test $facts_rc -eq 0 -a -s $d/facts.sh
  check "a clean linked worktree whose branch is pushed prints its wt line, ending on its resolved top-level folder" test "$(facts $fr/w-clean $fr/w-clean)" = "1${T}wt${T}0${T}$sha${T}clean${T}$fr/origin.git${T}${fr:A}/w-clean${T}-
end"
  check "a pair whose git folder is a subdirectory of the worktree prints the worktree's top-level folder, not the subdirectory" test "$(facts $fr/w-clean $fr/w-clean/sub | sed -n 1p | cut -f7)" = "${fr:A}/w-clean"
  top_field_empty() { [[ ${#${(@f)1}} -eq 2 && $(print -r -- ${${(@f)1}[1]} | awk -F'\t' '{print NF, ($7 == "")}') == "8 1" ]] }
  for p in $odd; do
    check "a worktree whose path holds a ${p%%:*} prints an empty top-level folder field: eight fields on one line, then end" top_field_empty "$(facts ${p#*:} ${p#*:})"
  done
  check "a dirty worktree has work 1 and no tip" test "$(facts $fr/w-dirty $fr/w-dirty | sed -n 1p | cut -f1-3,8)" = "1${T}wt${T}1${T}-"
  check "a worktree with an unpushed commit has work 1 and, its branch on origin, no tip" test "$(facts $fr/w-ahead $fr/w-ahead | sed -n 1p | cut -f1-3,8)" = "1${T}wt${T}1${T}-"
  check "a never pushed worktree with no commit has work 0, no pushed commit and no tip" test "$(facts $fr/w-fresh $fr/w-fresh | sed -n 1p | cut -f1-4,8)" = "1${T}wt${T}0${T}-${T}-"
  check "a pushed branch with a commit beyond the default branch and nothing unpushed has work 0 and no tip" test "$(facts $fr/w-landed $fr/w-landed | sed -n 1p | cut -f1-3,8)" = "1${T}wt${T}0${T}-"
  check "a branch origin does not have (never pushed, or deleted and pruned) with a local commit has work 1, no pushed commit, and HEAD as its tip" test "$(facts $fr/w-local $fr/w-local | sed -n 1p | cut -f1-4,8)" = "1${T}wt${T}1${T}-${T}$(g -C $fr/w-local rev-parse HEAD)"
  print x > $fr/w-local/new.txt
  check "...and with an uncommitted change it has work 1 and no tip" test "$(facts $fr/w-local $fr/w-local | sed -n 1p | cut -f1-4,8)" = "1${T}wt${T}1${T}-${T}-"
  check "...and with an index git status cannot read it has work 1 and no tip" test "$(facts $fr/w-broken $fr/w-broken | sed -n 1p | cut -f1-4,8)" = "1${T}wt${T}1${T}-${T}-"
  check "the main checkout prints no line" test "$(facts $fr/main $fr/main)" = end
  check "a folder that is no repository prints no line" test "$(facts $fr/plain $fr/plain)" = end
  check "a detached HEAD prints no line" test "$(facts $fr/w-det $fr/w-det)" = end
  check "a space folder that is gone prints gone and reads no git" test "$(facts $fr/gone-dir $fr/w-clean)" = "1${T}gone
end"
  check "a terminal folder that is gone prints no line, never gone" test "$(facts $fr/w-clean $fr/gone-dir)" = end
  check "folder-gone answering 2 is never gone" test "$(facts $fr/unknown $fr/w-clean | sed -n 1p | cut -f1-2)" = "1${T}wt"
  check "no folder-gone at all is never gone" test "$(HOME=$fh2 PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c "$(<$d/facts.sh)" sh $fr/w-clean $fr/w-clean | sed -n 1p | cut -f1-2)" = "1${T}wt"
  check "a checkout under HOME/.herdr/worktrees is not wt" test "$(facts $fh/.herdr/worktrees/nw $fh/.herdr/worktrees/nw)" = "1${T}not wt
end"
  check "an empty git folder prints no line and does not read the previous pair's folder" test "$(facts $fr/w-clean $fr/w-clean '' '' | cut -f1-2 | tr '\t\n' ' ')" = "1 wt end "
  one_line_each() { [[ ${#${(@f)1}} -eq 3 && $1 != *gone* && $(print -r -- ${${(@f)1}[1]} | awk -F'\t' '{print NF, ($6 == ""), ($7 != "")}') == "8 1 1" ]] }
  for u in $'u\n2\tgone' $'u\n' $'u\tv'; do
    g -C $fr/w-urlb config remote.origin.url $u
    facts_out=$(facts $fr/w-urlb $fr/w-urlb $fr/w-clean $fr/w-clean)
    check "an origin URL of ${(qqq)u} gives one line per pair, none gone, and an empty URL field" one_line_each "$facts_out"
  done
  # An origin's credentials never leave the machine: only a scheme URL's userinfo goes, an scp-style user and an `@` in a path stay.
  url_line() { g -C $fr/w-urlb config remote.origin.url $1; facts_out=$(facts $fr/w-urlb $fr/w-urlb) }
  url_is() { url_line $1; [[ ${#${(@f)facts_out}} -eq 2 && $(print -r -- ${${(@f)facts_out}[1]} | awk -F'\t' '{print NF, $6}') == "8 $2" ]] }
  url_line https://someone:s3cr3t-synthetic@gitlab.example/Org/repo.git
  check "an origin URL with credentials prints them nowhere in the output" test "${facts_out#*s3cr3t-synthetic}" = "$facts_out" -a "${facts_out#*someone}" = "$facts_out"
  check "an origin URL with credentials gives one 8-field line whose URL field has no userinfo" url_is https://someone:s3cr3t-synthetic@gitlab.example/Org/repo.git https://gitlab.example/Org/repo.git
  for u in https://gitlab.example/Org/repo.git git@gitlab.example:Org/repo.git https://gitlab.example/Org/re@po.git; do
    check "an origin URL of $u is printed as it is" url_is $u $u
  done
  url_line $'https://some\tone:s3cr3t-synthetic@gitlab.example/Org/repo.git'
  check "an origin URL with a tab in its credentials prints them nowhere in the output" test "${facts_out#*s3cr3t-synthetic}" = "$facts_out" -a "${facts_out#*some}" = "$facts_out"
  check "...and gives one 8-field line with an empty URL field, the tab rule applying before the userinfo goes" url_is $'https://some\tone:s3cr3t-synthetic@gitlab.example/Org/repo.git' ""
  check "the output ends with end and numbers lines by the pair's position" test "$(facts $fr/plain $fr/plain $fr/w-clean $fr/w-clean | cut -f1-2 | tr '\t\n' ' ')" = "2 wt end "
else
  skipped+=53; print -u2 -- "SKIP: no jsc here; the rows, phases, usage, remote look, remote read script, respaces guard, plus row, popup, nav, twins, resume and patched menu and new-menu checks did not run"
fi

# With the window closed respaces stops before anything is moved, and says why.
newworld respaces-down; mkdir -p $HERDR_APP_HOME/mods/michael-spaces; : > $HERDR_APP_HOME/mods/michael-spaces/marker
export STUB_DOWN=1
"$bin/respaces" >/dev/null 2>&1; rc=$?
check "respaces stops when the app is not reachable" test $rc -ne 0
check "respaces leaves the old clone in place" test -e $HERDR_APP_HOME/mods/michael-spaces/marker
check "respaces makes no clone when the app is not reachable" not_did 'mod.clone'

# A second run races the first on mv and mod.clone: it must stop before moving anything. The
# lock is held by this subshell's own open file, which respaces' child cannot inherit.
newworld respaces-locked; mkdir -p $HERDR_APP_HOME/mods/michael-spaces; : > $HERDR_APP_HOME/mods/michael-spaces/marker
touch $HERDR_APP_HOME/.respaces.lock
( zmodload zsh/system && zsystem flock -t 0 $HERDR_APP_HOME/.respaces.lock && "$bin/respaces" >/dev/null 2>&1 ); rc=$?
check "respaces stops when another run holds the lock" test $rc -ne 0
check "respaces leaves the old clone in place when locked" test -e $HERDR_APP_HOME/mods/michael-spaces/marker
check "respaces makes no clone when locked" not_did 'mod.clone'

# respaces against copies of Herdr's four mods: the stub's mod.clone copies $STUB_SHIPPED/<name> to
# mods/<as> and refuses an existing destination, as the app does. The cases need the installed
# app's mods; on a machine without them the 31 checks are skipped, not failed.
respaces_world() { # <name> [clone...]: the rendered patches, Herdr's four mods, and these clones as plain folders
  newworld $1; shift
  mkdir -p $HERDR_APP_HOME/patches $HERDR_APP_HOME/mods $world/tmp
  cp ${bin:h}/patches/*.js $HERDR_APP_HOME/patches/
  local m; for m in menu spaces new-menu tabs; do mkdir -p $world/shipped/$m; cp $shipped/$m/main.js $world/shipped/$m/; done
  for m in "$@"; do mkdir -p $HERDR_APP_HOME/mods/$m; : > $HERDR_APP_HOME/mods/$m/marker; : > $HERDR_APP_HOME/mods/$m/main.js; done
  export STUB_SHIPPED=$world/shipped
}
run_respaces() { TMPDIR=$world/tmp "$bin/respaces" >$world/out 2>$world/err }
clones() { sed -n 's/^herdr-app do mod.clone //p' $LOG | jq -r '"\(.name)>\(.as)"' | tr '\n' ' ' }
# which "+" menu mod the tab bar clone opens
opens() { grep -o 'mod: "[a-z-]*new-menu"' $HERDR_APP_HOME/mods/michael-tabs/main.js 2>/dev/null | sed 's/mod: "\(.*\)"/\1/' }
clone_has() { grep -qF -- "$2" $HERDR_APP_HOME/mods/$1/main.js }
# michael-new-menu as a plain clone: made, but without the row helper
plain_new_menu() { [[ -f $HERDR_APP_HOME/mods/michael-new-menu/main.js ]] && ! clone_has michael-new-menu plusRow }
if have_shipped; then
  respaces_world respaces-clean michael-menu michael-spaces
  run_respaces; rc=$?
  check "respaces from two old clones exits 0" test $rc -eq 0
  built=(${${=$(clones)}#*>})
  check "respaces seeds michael-tabs, then clones menu, spaces, new-menu and tabs" test "$(clones)" = "tabs>michael-tabs menu>michael-menu spaces>michael-spaces new-menu>michael-new-menu tabs>michael-tabs "
  check "respaces patches michael-menu" imports_actions $HERDR_APP_HOME/mods/michael-menu/main.js
  check "respaces patches michael-spaces" clone_has michael-spaces 'import { Rows } from "./rows.js";'
  check "respaces patches michael-new-menu" clone_has michael-new-menu 'plusRow("open", space)'
  check "respaces gives michael-new-menu the worktree actions" test -f $HERDR_APP_HOME/mods/michael-new-menu/worktree-actions.js
  check "respaces patches michael-tabs to open michael-new-menu" test "$(opens)" = michael-new-menu

  respaces_world respaces-seeded michael-tabs
  run_respaces; rc=$?
  check "respaces with michael-tabs present exits 0" test $rc -eq 0
  check "respaces with michael-tabs present makes no seed: four clones, menu first" test "$(clones)" = "menu>michael-menu spaces>michael-spaces new-menu>michael-new-menu tabs>michael-tabs "

  respaces_world respaces-miss-menu michael-menu michael-spaces
  grep -v -F 'function items(p, git) {' $shipped/menu/main.js > $world/shipped/menu/main.js
  run_respaces; rc=$?
  check "a missed menu edit stops respaces" test $rc -ne 0
  check "...after the seed: michael-tabs exists and opens Herdr's new-menu" test "$(opens)" = new-menu

  respaces_world respaces-miss-new-menu-first michael-menu michael-spaces
  sed 's/New worktree…/New worktree/' $shipped/new-menu/main.js > $world/shipped/new-menu/main.js
  run_respaces; rc=$?
  check "a missed new-menu edit stops respaces" test $rc -ne 0
  check "...from two old clones, michael-tabs is the seed and opens Herdr's new-menu" test "$(opens)" = new-menu
  check "...and michael-new-menu is a plain clone" plain_new_menu

  respaces_world respaces-miss-new-menu-later
  run_respaces
  sed 's/New worktree…/New worktree/' $shipped/new-menu/main.js > $world/shipped/new-menu/main.js
  run_respaces; rc=$?
  check "a missed new-menu edit on a second run stops respaces" test $rc -ne 0
  check "...and the earlier michael-tabs still opens michael-new-menu" test "$(opens)" = michael-new-menu
  check "...which is now a plain clone" plain_new_menu

  respaces_world respaces-miss-spaces
  run_respaces
  grep -v -F '} from "herdr";' $shipped/spaces/main.js > $world/shipped/spaces/main.js
  : > $LOG
  run_respaces; rc=$?
  check "a missed spaces edit stops respaces" test $rc -ne 0
  check "...before new-menu or tabs is cloned" not_did 'mod.clone.*"name":"\(new-menu\|tabs\)"'
  check "...so michael-new-menu still holds the row helper" clone_has michael-new-menu plusRow
  check "...and michael-tabs still opens it" test "$(opens)" = michael-new-menu

  # A clone the app refuses to replace is put back: the sidebar and the tab bar keep a mod to open.
  respaces_world respaces-clonefail-tabs
  run_respaces
  : > $STUB_DIR/clonefail-michael-tabs
  run_respaces; rc=$?
  check "a failed michael-tabs clone stops respaces" test $rc -ne 0
  check "...and the earlier michael-tabs is put back" test -f $HERDR_APP_HOME/mods/michael-tabs/main.js
  check "...still opening michael-new-menu" test "$(opens)" = michael-new-menu
  check "...and the last line respaces prints on stderr, the one the guard shows, says which clone failed" grep -q 'could not clone tabs as michael-tabs' <(tail -n 1 $world/err)

  respaces_world respaces-clonefail-new-menu
  run_respaces
  : > $STUB_DIR/clonefail-michael-new-menu
  run_respaces; rc=$?
  check "a failed michael-new-menu clone stops respaces" test $rc -ne 0
  check "...and the earlier michael-new-menu is put back, still holding the row helper" clone_has michael-new-menu plusRow

  # A clone the app calls made but that has no main.js is not one: it leaves no folder a later
  # run would take for a tab bar, and the next run seeds again before the first edit.
  respaces_world respaces-clonepartial michael-menu michael-spaces
  : > $STUB_DIR/clonepartial-michael-tabs
  run_respaces; rc=$?
  check "a michael-tabs clone that fails halfway stops respaces" test $rc -ne 0
  check "...and leaves no michael-tabs folder behind" test ! -e $HERDR_APP_HOME/mods/michael-tabs
  check "...and its last stderr line says which clone failed" grep -q 'could not clone tabs as michael-tabs' <(tail -n 1 $world/err)
  rm $STUB_DIR/clonepartial-michael-tabs; mkdir $HERDR_APP_HOME/mods/michael-tabs
  grep -v -F 'function items(p, git) {' $shipped/menu/main.js > $world/shipped/menu/main.js
  run_respaces; rc=$?
  check "a michael-tabs folder without main.js is seeded again before a missed menu edit" test $rc -ne 0 -a "$(opens)" = new-menu
else
  skipped+=31; print -u2 -- "SKIP: no installed Herdr app mods in $shipped; the 31 respaces build checks did not run"
fi

# --- the layout ----------------------------------------------------------------------------
# michael.json names Herdr's own mods beside this repository's. sheet-side's agents part reads
# the `helpers` choice of the shown layout (layoutOptions().helpers): a layout that does not
# declare it has no such setting, and helpers can never start folded.
layout=$SRC/dot_config/herdr-app/layouts/michael.json
layout_has() { jq -e "$1" $layout >/dev/null 2>&1 }
check "the pane header is Herdr's sheet-pane mod, at the height Herdr gives it" \
  layout_has '[.. | objects | select(.tab? == "active") | .pane.header | [.content.mod, .height]] == [["sheet-pane", 32]]'
check "the agents block is sheet-side's agents part" \
  layout_has '[.. | objects | select(.id? == "agents") | .content] == [{mod: "sheet-side", props: {part: "agents"}}]'
check "the layout declares the helpers choice sheet-side reads, shown until folded" \
  layout_has '.options.helpers | .kind == "choice" and (.label | length > 0)
    and ([.choices[].value] | sort) == ["folded", "show"] and .default == "show"'
# Each mod is this repository's, a clone respaces makes, or Herdr's own: the last needs the
# installed app, and without it the check is skipped, not failed. The app's type file says it
# is installed: no mod the layout names does, since one of those going is what this looks for.
if [[ -f ${shipped:h}/herdr.d.ts ]]; then
  absent=()
  for m in $(jq -r '[.. | objects | .content?.mod?, .header?.content?.mod? | strings] | unique[]' $layout); do
    [[ -f $SRC/dot_config/herdr-app/mods/$m/mod.json || $m == michael-(spaces|menu|new-menu|tabs) || -f $shipped/$m/main.js ]] || absent+=($m)
  done
  check "every mod the layout names exists: ${absent:-none} missing" test ${#absent} -eq 0
else
  skipped+=1; print -u2 -- "SKIP: no installed Herdr app beside $shipped; the layout's mods were not looked up"
fi

# The layout as chezmoi renders it opens the clones respaces builds: the tab bar is the clone that
# opens the "+" menu clone, and no michael- mod it names is one respaces does not make.
rendered_layout=${bin:h}/layouts/michael.json
check "the tab bar is michael-tabs" \
  jq -e '[.. | objects | select(.id? == "tabs")][0].content.mod == "michael-tabs"' $rendered_layout >/dev/null
if have_shipped; then
  unbuilt=()
  for m in $(jq -r '[.. | objects | .content?.mod?, .header?.content?.mod? | strings | select(startswith("michael-"))] | unique[]' $rendered_layout); do
    (( ${built[(Ie)$m]} )) || unbuilt+=($m)
  done
  check "every michael- mod the layout names is one respaces builds: ${unbuilt:-none} unbuilt" test ${#unbuilt} -eq 0
else
  skipped+=1; print -u2 -- "SKIP: no installed Herdr app mods in $shipped; the layout's michael- mods were not compared with respaces' clones"
fi

# The machine checklist's herdr-app row: its verify command, run against a scratch home.
verify=$(awk -F'\t' '$1 == "herdr-app" { print $5 }' $SRC/.scripts/machine-checklist.tsv)
not() { ! "$@" }
verifies() { # <missing clone>: the verify in a scratch home holding the michael layout and the clone folders but that one
  local h=$root/checklist-home-${1:-none}
  mkdir -p $h/.config/herdr-app/mods/michael-{spaces,menu,new-menu,tabs} || return
  [[ -z ${1:-} ]] || rmdir $h/.config/herdr-app/mods/$1
  print -r -- '{"layout":"michael"}' > $h/.config/herdr-app/shared.json
  HOME=$h /bin/zsh -f -c $verify >/dev/null 2>&1
}
check "the herdr-app checklist row has a verify" test -n "$verify"
check "the herdr-app verify passes with the layout and all four clone folders" verifies
check "the herdr-app verify fails without michael-new-menu" not verifies michael-new-menu
check "the herdr-app verify fails without michael-tabs" not verifies michael-tabs

# --- the allowlist: what chezmoi add leaves alone --------------------------------------------
# The app writes its own state beside the files the repository manages, and its shipped mods sit
# in mods/. `chezmoi add` of any of them must add nothing to the source, and of the whole folder
# only a script that is new. Each case has a source made the way the render's is, and a home
# holding what the app writes. No templated target is in it (keys.json, ...): `chezmoi add` of
# one stops at a prompt about removing the template attribute. Every add reads /dev/null, so an
# unexpected prompt fails instead of waiting.
allow_world() { # <name>: sets $a (the case's folder) and $app (the app's folder in its home)
  a=$root/allow-$1; app=$a/home/.config/herdr-app
  herdr_app_source $a || return
  mkdir -p $app/data/x $app/layouts/.state $app/mods/{michael-spaces,spaces,nav} $app/bin || return
  print '{}' > $app/view.json; print '{}' > $app/shared.json; print '{}' > $app/data/x/s.json
  print '{}' > $app/layouts/.state/michael.json
  print '// clone' > $app/mods/michael-spaces/main.js; print '// shipped' > $app/mods/spaces/main.js
  print '// types' > $app/mods/nav/gpui-kit.d.ts; print '{}' > $app/mods/nav/jsconfig.json
  print -r -- $'#!/bin/sh\nexit 0' > $app/bin/new-script; chmod 755 $app/bin/new-script
  # The managed files that sit beside the ignored ones, as they are deployed. Without them a
  # folder holding only ignored files (layouts/, mods/nav) gets a .keep in the source.
  cp $SRC/dot_config/herdr-app/layouts/michael.json $app/layouts/michael.json || return
  cp $SRC/dot_config/herdr-app/mods/nav/mod.json $app/mods/nav/mod.json
}
source_files() { find $a/src -type f | sort }
chezmoi_add() { herdr_app_chezmoi $a add "$1" </dev/null >$a/out 2>&1 }
for p in view.json shared.json data layouts/.state mods/michael-spaces mods/spaces mods/nav/gpui-kit.d.ts mods/nav/jsconfig.json; do
  allow_world ${p//\//_} || { print -u2 -- "INCONCLUSIVE: no scratch source for the allowlist cases"; exit 2 }
  before=$(source_files); chezmoi_add $app/$p
  check "chezmoi add of $p adds nothing" test "$(source_files)" = "$before"
done
allow_world tree || { print -u2 -- "INCONCLUSIVE: no scratch source for the allowlist cases"; exit 2 }
before=$(source_files); chezmoi_add $app
check "chezmoi add of the whole tree adds no runtime or shipped file, only the new script" \
  test "$(source_files | grep -vxF -f <(print -r -- $before))" = $a/src/dot_config/herdr-app/bin/executable_new-script

print -- "$passed/$total passed"
(( skipped == 0 )) || print -- "$skipped skipped"
(( passed == total ))
