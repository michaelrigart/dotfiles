#!/usr/bin/env zsh
# test-slow  # 21 s on 2026-12-31
# Mocked test for dev.
#
#   A  dev            repo resolution cascade
#   B  dev            the linked-worktree guard
#   M  smart-splits   the Neovim maps that still ship
#   K  dev            it opens an app space, whatever the pane variables say
#   L  dev            a project homed on another machine is opened there (a loopback hc)
#
# Git is NOT stubbed: real repos are used, because git's own answers about worktrees are
# part of what is under test.
#
# Run: ./tests/dev.test.sh
set -u
ROOT="$(cd "${0:h}/.." && pwd)"
FUNCS="$ROOT/dot_config/zsh/functions"
SMART_SPLITS="$ROOT/dot_config/nvim/lua/plugins/smart-splits.lua"
for f in "$FUNCS" "$SMART_SPLITS"; do
  [[ -r "$f" ]] || { print -ru2 -- "missing file under test: $f"; exit 2 }
done

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset HC_TERMINAL_ID HC_SCOPE HC_TERMINAL_SOCKET

pass=0 fail=0 OUT="" RC=0
_pass() { print -r -- "  PASS: $1"; pass=$((pass + 1)) }
_fail() { print -r -- "  FAIL: $1"; print -r -- "$OUT" | sed 's/^/    | /'; fail=$((fail + 1)) }
has()      { [[ "$OUT" == *"$1"* ]] && _pass "$2" || _fail "$2" }
hasnt()    { [[ "$OUT" == *"$1"* ]] && _fail "$2" || _pass "$2" }
rc_is()    { [[ "$RC" == "$1" ]] && _pass "$2" || _fail "$2 (rc=$RC)" }
eq()       { [[ "$1" == "$2" ]] && _pass "$3" || _fail "$3 ('$1' != '$2')" }

TMPROOT="${TMPDIR:-/tmp}"
mkd() { mktemp -d "${TMPROOT%/}/dev-test.XXXXXX" }
STUBS=$(mkd)
trap 'rm -rf "$STUBS" "${ROOTTMP:-}"' EXIT

mkrepo() {  # <path> — a real git repo
  mkdir -p "$1" && git -C "$1" init -q && git -C "$1" commit -q --allow-empty -m init
  print -r -- "${1:A}"
}

export PATH="$STUBS:$PATH"

print -r -- "=== dev test suite ==="

# --- summary ----------------------------------------------------------------
# Defined NOW, not in the last task. Without it Tasks 3-7 exit 0 while assertions
# fail, and each of those tasks commits green on a suite that never gated anything.
# Every later task inserts its section ABOVE this block.
finish() {
  print -r -- ""
  print -r -- "=== $pass passed, $fail failed ==="
  (( fail == 0 ))
}
# --- A: resolution ----------------------------------------------------------
print -r -- "-- A: dev resolution"
ROOTTMP=$(mkd); CODE="$ROOTTMP/Code"
R1=$(mkrepo "$CODE/Netronix/curato")
R2=$(mkrepo "$CODE/ViuMore/curato")     # same basename, different org
mkdir -p "$ROOTTMP/notrepo"

# fzf declines (exit 1), so an ambiguous name must resolve to nothing.
# Declines by default; MOCK_FZF_SELECT makes it choose, so both the cancel and the
# select path are covered. Cancellation alone would let an implementation that always
# bails after fzf pass every assertion.
cat > "$STUBS/fzf" <<'S'
#!/usr/bin/env bash
printf '%s\n' "fzf-invoked" >> "$FZFLOG"
[ -n "${MOCK_FZF_SELECT:-}" ] && { printf '%s\n' "$MOCK_FZF_SELECT"; exit 0; }
exit 1
S
chmod +x "$STUBS/fzf"

# Stub open-space: one argument per line, so a case can count them; MOCK_OS_RC is its status.
# On entry it also records the worktree list of its last argument's repository, to show what
# was locked before it ran.
OSTUB="$STUBS/open-space"
cat > "$OSTUB" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$OS_ARG"
git -C "${@: -1}" worktree list --porcelain > "${OS_LOCKS:-/dev/null}" 2>&1
exit "${MOCK_OS_RC:-0}"
S
chmod +x "$OSTUB"

run_dev() {
  export OS_ARG="$(mktemp "${TMPROOT%/}/osarg.XXXXXX")"
  export OS_LOCKS="$(mktemp "${TMPROOT%/}/oslocks.XXXXXX")"
  export FZFLOG="$(mktemp "${TMPROOT%/}/fzflog.XXXXXX")"
  OUT="$(HOME="$ROOTTMP" DEV_OPEN_SPACE="$OSTUB" zsh -c "
    source '$FUNCS'; dev $1" 2>&1)"; RC=$?
}

run_dev "'$R1'"
eq "$(<$OS_ARG)" "$R1" "A1 explicit path resolves to that repo"

run_dev "Netronix/curato"
eq "$(<$OS_ARG)" "$R1" "A2 path relative to ~/Code resolves"

run_dev "'$ROOTTMP/notrepo'"
rc_is 1 "A3 a non-repo directory fails"
has "not inside a git repo" "A3 says why"
eq "$(<$OS_ARG)" "" "A3 open-space is never invoked"

# Ambiguity must reach the picker, never silently pick one.
run_dev "curato"
eq "$(<$OS_ARG)" "" "A4 an ambiguous basename resolves to nothing"
[[ -s "$FZFLOG" ]] && _pass "A4 the picker is consulted" || _fail "A4 the picker was never invoked"

# The other half: when the picker DOES choose, that choice must be honoured.
MOCK_FZF_SELECT="ViuMore/curato" run_dev "curato"
eq "$(<$OS_ARG)" "$R2" "A5 a picker selection resolves to the chosen repo"

run_dev "--no-focus '$R1'"
rc_is 0 "A6 a primary checkout opens"
eq "$(<$OS_ARG)" "--no-focus
$R1" "A6 a leading --no-focus reaches open-space first for a primary checkout"

# --- B: linked worktrees are locked, then opened ----------------------------
print -r -- "-- B: linked worktree routing"
WT="$CODE/Netronix/curato-feature"
git -C "$R1" worktree add -q -b feature "$WT" 2>/dev/null
WT="${WT:A}"

run_dev "'$WT'"
rc_is 0 "B1 a linked worktree is accepted"
eq "$(<$OS_ARG)" "${WT:A}" "B1 open-space gets the checkout itself"
LOCK_REASON="$(zsh -c "source '$FUNCS'; _wt_herdr_lock_reason")"
OUT="$(<$OS_LOCKS)"
[[ "$OUT" == *"worktree ${WT:A}"*"locked $LOCK_REASON"* ]] && _pass "B1 the checkout carried the lifecycle lock when open-space ran" \
                                                          || _fail "B1 the checkout carried the lifecycle lock when open-space ran"

run_dev "--no-focus '$WT'"
rc_is 0 "B3 a linked checkout opens again"
eq "$(<$OS_ARG)" "--no-focus
${WT:A}" "B3 a leading --no-focus reaches open-space before the checkout"

# Claude Code's shell snapshot keeps no function named _x, so dev meets its helpers missing.
# Source the file, drop every single-underscore function, and make $HOME/.config/zsh/functions a
# link to the file under test, so the reload loads it and never the deployed one. XDG_CONFIG_HOME
# points at an unused dir: the reload must not consult it.
mkdir -p "$ROOTTMP/.config/zsh"; ln -sf "$FUNCS" "$ROOTTMP/.config/zsh/functions"
mkdir -p "$ROOTTMP/snap-nohome"
run_dev_snap() {
  export OS_ARG="$(mktemp "${TMPROOT%/}/osarg.XXXXXX")"
  export FZFLOG="$(mktemp "${TMPROOT%/}/fzflog.XXXXXX")"
  OUT="$(HOME="${SNAP_HOME:-$ROOTTMP}" XDG_CONFIG_HOME="${SNAP_XDG:-$ROOTTMP/xdg-unused}" DEV_OPEN_SPACE="$OSTUB" zsh -c "
    source '$FUNCS'; unfunction -m '_[^_]*'; dev $1" 2>&1)"; RC=$?
}

# Catches dev failing on the missing _wt_git when the snapshot drops its helpers. The unfixed dev
# hides "command not found" behind 2>/dev/null and reports "is not inside a git repo" instead.
run_dev_snap "--no-focus '$R1'"
rc_is 0 "B4 snapshot: dev --no-focus reloads its helpers and succeeds"
hasnt "is not inside a git repo" "B4 snapshot: the missing helper is not reported as a non-repo"
eq "$(<$OS_ARG)" "--no-focus
$R1" "B4 snapshot: the call reaches open-space with its flag"

# The linked-worktree path needs _wt_primary and _wt_prepare_for_herdr too.
run_dev_snap "--no-focus '$WT'"
rc_is 0 "B5 snapshot: a linked worktree reloads its helpers and succeeds"
hasnt "is not inside a git repo" "B5 snapshot: the missing helper is not reported as a non-repo"
eq "$(<$OS_ARG)" "--no-focus
${WT:A}" "B5 snapshot: open-space gets the checkout"

# A file that cannot define the helper fails once, with the loader's message; it never loops.
SNAP_HOME="$ROOTTMP/snap-nohome" run_dev_snap "--no-focus '$R1'"
rc_is 1 "B6 snapshot: a missing functions file fails with status 1"
has "did not define _wt_git" "B6 snapshot: the loader says what is missing"
eq "$(<$OS_ARG)" "" "B6 snapshot: open-space is never invoked"

# Catches the reload honouring XDG_CONFIG_HOME: wt runs unsandboxed, and a repository's mise [env]
# can redirect that variable to a file the sandbox can write. Only $HOME/.config/zsh/functions loads.
mkdir -p "$ROOTTMP/plant/zsh"
print -r -- '_wt_git() { : > "$PLANT_MARK"; return 1 }' > "$ROOTTMP/plant/zsh/functions"
rm -f "$ROOTTMP/plant.mark"
PLANT_MARK="$ROOTTMP/plant.mark" SNAP_XDG="$ROOTTMP/plant" run_dev_snap "--no-focus '$R1'"
rc_is 0 "B7 snapshot: a planted XDG_CONFIG_HOME file is ignored, the real one loads"
[[ -e "$ROOTTMP/plant.mark" ]] && _fail "B7 snapshot: the planted file never runs" \
                               || _pass "B7 snapshot: the planted file never runs"

mkdir -p "$WT/src/deep"
run_dev "'$WT/src/deep'"
rc_is 0 "B2 a directory inside a linked worktree is accepted"
eq "$(<$OS_ARG)" "${WT:A}" \
  "B2 subdirectories still resolve to the worktree root"

run_dev "'$R1'"
eq "$(<$OS_ARG)" "$R1" "B2 the primary checkout is still allowed"

# --- M: seamless Neovim/Herdr navigation ----------------------------------
print -r -- "-- M: smart-splits Herdr navigation"

OUT="$(<"$SMART_SPLITS")"
has 'lazy = false' "smart-splits loads early enough to establish multiplexer integration"
for key in h j k l; do
  has "<C-$key>" "Neovim keeps the Ctrl-$key smart-splits mapping"
done

# --- K: dev opens an app space ------------------------------------------------
print -r -- "-- K: app space"
WT2="$CODE/Netronix/curato-k5"
git -C "$R1" worktree add -q -b k5 "$WT2" 2>/dev/null
git -C "$WT2" checkout -q --detach
HC_TERMINAL_ID=t9 run_dev "'$WT2'"
rc_is 1 "K5 a detached linked checkout fails in the app"
has "is detached" "K5 says why"
eq "$(<$OS_ARG)" "" "K5 open-space is never invoked"

R3=$(mkrepo "$CODE/Netronix/sp ace")
HC_TERMINAL_ID=t9 run_dev "'$R3'"
rc_is 0 "K6 the app opens a repository whose path has a space"
eq "$(wc -l < "$OS_ARG" | tr -d ' ')" "1" "K6 open-space gets one argument line"
eq "$(<$OS_ARG)" "$R3" "K6 that line is the repository, space intact"

# wt reports a failed open through dev's status, so dev must return open-space's own.
HC_TERMINAL_ID=t9 MOCK_OS_RC=3 run_dev "'$R1'"
rc_is 3 "K7 a primary checkout: dev returns open-space's status"
HC_TERMINAL_ID=t9 MOCK_OS_RC=3 run_dev "'$WT'"
rc_is 3 "K7 a linked checkout: dev returns open-space's status"

# --- L: a project homed on another machine --------------------------------------------------
# $LHOME/.config/code/config.json names where each project lives. The pinned $HOME/.local/bin/hc
# is a loopback fake: `exec` runs the argv after `--` here, in the cwd rewritten to a second home
# ($RH) with HOME pointing at it, so the remote dev is the real code on a real checkout there.
print -r -- "-- L: project homes"
HERE="$(/bin/hostname -s)"
LROOT="$(mkd)"
[[ -n "$LROOT" && -d "$LROOT" ]] || { print -ru2 -- "INCONCLUSIVE: mktemp -d made no scratch folder"; exit 2 }
LROOT="${LROOT:A}"
LHOME="$LROOT/home"; RH="$LROOT/rhome"
export CLOG="$LROOT/hc.log" GLOG="$LROOT/hc-get.log" ALOG="$LROOT/herdr-app.log" MOCK_REMOTE_HOME="$RH"
trap 'rm -rf "$STUBS" "${ROOTTMP:-}" "$LROOT"' EXIT
mkdir -p "$LHOME/.local/bin" "$LHOME/.config/code" "$RH/.config/zsh" "$RH/.config/code"
cat > "$LHOME/.local/bin/hc" <<'S'
#!/bin/bash
{ for a in "$@"; do printf '%s\n' "$a"; done; echo .; } >> "$CLOG"
if [ "${1:-}" = get ]; then
  echo "get $2 id=${HC_TERMINAL_ID-unset} scope=${HC_SCOPE-unset}" >> "$GLOG"
  v='{}'; [ -z "${MOCK_HC_GET:-}" ] || v="$(jq -c --arg a "$2" '.[$a] // {}' "$MOCK_HC_GET")"
  if [ "$v" = '"gone"' ]; then
    echo "{\"error\":{\"kind\":\"not_found\",\"message\":\"no terminal $2\"}}" >&2; exit 3
  fi
  printf '%s\n' "$v"; exit 0
fi
if [ "${1:-}" = machine ] && [ "${2:-}" = ls ]; then
  listing='{"machines":[{"name":"otherbox","state":"connected"}]}'
  [ -n "${MOCK_HC_LS_ERR:-}" ] && printf '%s\n' "$MOCK_HC_LS_ERR" >&2
  printf '%s' "${MOCK_HC_MACHINES-$listing}"
  exit "${MOCK_HC_LS_RC:-0}"
fi
if [ "${1:-}" = exec ]; then
  shift; cwd=.; envs=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    case "$1" in
      --on|--timeout) shift 2 ;;
      --cwd) cwd="$2"; shift 2 ;;
      --env) envs+=("$2"); shift 2 ;;
      *) shift ;;
    esac
  done
  shift
  cwd="${cwd/#$HOME/$MOCK_REMOTE_HOME}"
  cd "$cwd" || exit 1
  exec env HOME="$MOCK_REMOTE_HOME" ${envs[@]+"${envs[@]}"} "$@"
fi
exit 2
S
cat > "$LHOME/.local/bin/herdr-app" <<'S'
#!/bin/bash
printf '%s\n' "$*" >> "$ALOG"
if [ "${1:-}" = ls ]; then
  n="$(grep -cx ls "$ALOG")"
  if [ -n "${MOCK_APP_LS_FROM:-}" ] && [ "$n" -lt "$MOCK_APP_LS_FROM" ]; then printf '{"spaces":[]}'
  elif [ -n "${MOCK_APP_LS:-}" ]; then printf '%s' "$MOCK_APP_LS"; else printf '{"spaces":[]}'; fi
fi
exit 0
S
chmod +x "$LHOME/.local/bin/hc" "$LHOME/.local/bin/herdr-app"
# the wait for the new space is counted in $SLOG, never served: run_l redefines _code_pause
export SLOG="$LROOT/sleep.log"
: > "$SLOG"
ln -s "$FUNCS" "$RH/.config/zsh/functions"
print -r -- "{\"default_machine\":\"$HERE\",\"projects\":{}}" > "$RH/.config/code/config.json"
export OS_ARG="$LROOT/os.arg" FZFLOG="$LROOT/fzf.log"
: > "$CLOG"; : > "$GLOG"; : > "$ALOG"; : > "$OS_ARG"; : > "$FZFLOG"

LR1=$(mkrepo "$LHOME/Code/Org/repo")
LR2=$(mkrepo "$LHOME/Code/Org/other")
RR1=$(mkrepo "$RH/Code/Org/repo")

# run_l <dev args...> — dev as the app would run it, HOME the local home
run_l() {
  : > "$OS_ARG"; : > "$FZFLOG"; : > "$CLOG"; : > "$GLOG"; : > "$ALOG"; : > "$SLOG"
  OUT="$(HOME="$LHOME" DEV_OPEN_SPACE="$OSTUB" zsh -c 'source "$1"; _code_pause() { print -r -- 1 >> "$SLOG" }; shift; dev "$@"' _ "$FUNCS" "$@" 2>&1)"; RC=$?
}
lhomes() { print -r -- "$1" > "$LHOME/.config/code/config.json" }
l_entry() { lhomes "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo\":\"otherbox\"}}" }
l_sent() { [[ "$(<$CLOG)" == *$'\nexec\n'* ]] && _pass "$1" || { OUT="$(<$CLOG)"; _fail "$1" } }
AADEV="$(zsh -fc 'source "$1" && _code_script dev' _ "$FUNCS" 2>/dev/null)"
l_expect() {   # <script> <arg>... — the two call records a hand-over leaves in $CLOG, each ending in a . line
  local script="$1"; shift
  print -rl -- machine ls --json . exec --on otherbox --cwd "$LHOME/Code" --timeout 600 --env WT_DELEGATED=1 -- /bin/zsh -ic "$script" "$@" .
}
l_app() {   # <rel> — a local space and an otherbox space at <rel>
  export MOCK_APP_LS="{\"spaces\":[{\"id\":\"sp9\",\"name\":\"local\",\"machine\":null,\"folder\":\"$LHOME/Code/$1\",\"active\":false,\"tabs\":[]},{\"id\":\"otherbox/sp1\",\"name\":\"remote\",\"machine\":\"otherbox\",\"folder\":\"$LHOME/Code/$1\",\"active\":false,\"tabs\":[]}]}"
}
unset MOCK_APP_LS MOCK_APP_LS_FROM MOCK_HC_MACHINES MOCK_HC_LS_RC MOCK_HC_LS_ERR WT_DELEGATED
[[ -n "$AADEV" ]] && _pass "L0 the dev remote script exists" || _fail "L0 the dev remote script exists"

run_l Org/repo
rc_is 0 "L1 no file: dev opens locally"
eq "$(<$OS_ARG)" "$LR1" "L1 no file: open-space gets the checkout"
eq "$(<$CLOG)" "" "L1 no file: hc is never called"

lhomes "{\"default_machine\":\"$HERE\",\"projects\":{}}"
run_l Org/repo
rc_is 0 "L1 this machine is home: dev opens locally"
eq "$(<$OS_ARG)" "$LR1" "L1 this machine is home: open-space gets the checkout"
eq "$(<$CLOG)" "" "L1 this machine is home: hc is never called"

l_entry
l_app Org/repo
run_l Org/repo
rc_is 0 "L2 entry elsewhere: dev hands over"
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo Org/repo primary "")" "L2 hc gets the path relative to ~/Code, the kind and an empty branch"
eq "$(<$OS_ARG)" "--no-focus
$RR1" "L2 only the remote open-space runs, with --no-focus"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L2 the remote space is selected on this screen" || _fail "L2 the remote space is selected on this screen"
[[ "$(<$ALOG)" == *'"id":"sp9"'* ]] && _fail "L2 the local space is not selected" || _pass "L2 the local space is not selected"

run_l --no-focus Org/repo
rc_is 0 "L3 --no-focus: dev hands over"
[[ "$(<$ALOG)" == *space.select* ]] && _fail "L3 --no-focus: nothing is selected here" || _pass "L3 --no-focus: nothing is selected here"
eq "$(<$OS_ARG)" "--no-focus
$RR1" "L3 --no-focus: the remote call still carries it"

# a path that does not exist on the home machine never reaches the picker
lhomes "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo\":\"otherbox\",\"Org/other\":\"otherbox\"}}"
MOCK_FZF_SELECT=Org/repo run_l Org/other
rc_is 1 "L4 a path missing on the home machine: dev exits 1"
eq "$(<$FZFLOG)" "" "L4 ... and the picker never runs"
eq "$(<$OS_ARG)" "" "L4 ... nor a space"
has "dev:" "L4 ... with a dev line"
l_entry

# linked checkouts: the twin must be on the same branch
git -C "$LR1" worktree add -q -b feature/a "$LHOME/Code/Org/repo-feature-a" 2>/dev/null
git -C "$RR1" worktree add -q -b feature-a "$RH/Code/Org/repo-feature-a" 2>/dev/null
run_l Org/repo-feature-a
rc_is 1 "L5 the twin is on feature-a, the caller's on feature/a: exit 1"
eq "$(<$OS_ARG)" "" "L5 ... no space is opened there"
l_sent "L5: the home machine was asked"
eq "$(<$FZFLOG)" "" "L5 ... and the picker never runs"
has "dev:" "L5 ... with a dev line"

git -C "$LR1" worktree add -q -b feature-b "$LHOME/Code/Org/repo-feature-b" 2>/dev/null
git -C "$RR1" worktree add -q -b feature-b "$RH/Code/Org/repo-feature-b" 2>/dev/null
run_l Org/repo-feature-b
rc_is 0 "L6 a linked checkout whose twin is on the same branch: handed over"
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo-feature-b Org/repo branch refs/heads/feature-b)" "L6 hc gets the kind and the branch"
eq "$(<$OS_ARG)" "--no-focus
$RH/Code/Org/repo-feature-b" "L6 the remote opens it"
[[ "$(git -C "$LR1" worktree list --porcelain)" == *"locked"* ]] && _fail "L6 the caller applied no Herdr lock to its own copy" || _pass "L6 the caller applied no Herdr lock to its own copy"
git -C "$LR1" tag feature-b
run_l Org/repo-feature-b
rc_is 0 "L6 a tag of the same name on this copy alone: still handed over and opened"
eq "$(<$OS_ARG)" "--no-focus
$RH/Code/Org/repo-feature-b" "L6 ... the remote opens it"
git -C "$LR1" tag -d feature-b >/dev/null

git -C "$LR1" worktree add -q --detach "$LHOME/Code/Org/repo-det" 2>/dev/null
run_l Org/repo-det
rc_is 1 "L7 a detached checkout here whose twin does not exist there: exit 1"
eq "$(<$OS_ARG)" "" "L7 ... no space is opened there"
l_sent "L7: the home machine was asked"

git -C "$RR1" worktree add -q -b det "$RH/Code/Org/repo-det" 2>/dev/null
run_l Org/repo-det
rc_is 1 "L8 detached here, on a branch there: exit 1"
eq "$(<$OS_ARG)" "" "L8 ... no space is opened there"
l_sent "L8: the home machine was asked"

git -C "$RR1" worktree remove --force "$RH/Code/Org/repo-det" 2>/dev/null
git -C "$RR1" worktree add -q --detach "$RH/Code/Org/repo-det" 2>/dev/null
run_l Org/repo-det
rc_is 1 "L9 detached on both sides: the remote dev refuses it"
has "is detached" "L9 ... with its own message"
eq "$(<$OS_ARG)" "" "L9 ... and opens nothing"
l_sent "L9: the home machine was asked"

# a broken file refuses
lhomes '{"default_machine":"otherbox","projects":{"Org/repo":null}}'
run_l Org/repo
rc_is 1 "L10 a broken file: dev refuses"
has "code-home:" "L10 ... with a code-home line"
eq "$(<$CLOG)" "" "L10 ... nothing sent"
eq "$(<$OS_ARG)" "" "L10 ... nothing opened"

# the home machine must be connected
l_entry
MOCK_HC_MACHINES='{"machines":[]}' run_l Org/repo
rc_is 1 "L11 the home is not connected: dev refuses"
has "otherbox" "L11 ... naming it"
has "nothing was created." "L11 ... and that nothing was created"
eq "$(<$OS_ARG)" "" "L11 ... nothing opened"

MOCK_HC_MACHINES='{"machines":[{"name":"otherbox","state":"disconnected"}]}' run_l Org/repo
rc_is 1 "L11 the home is listed but disconnected: dev refuses"
eq "$(<$OS_ARG)" "" "L11 ... nothing opened"

WT_DELEGATED=1 run_l Org/repo
rc_is 1 "L12 WT_DELEGATED: dev refuses"
has "chezmoi apply" "L12 ... telling to apply on both machines"

# hc failing is not the home being absent
MOCK_HC_LS_RC=1 MOCK_HC_LS_ERR='hc: cannot reach the local daemon' run_l Org/repo
rc_is 1 "L13 hc machine ls fails: dev refuses"
has "hc machine ls failed" "L13 ... as a failure of hc machine ls"
hasnt "does not list" "L13 ... not as a machine that is not listed"
has "hc: cannot reach the local daemon" "L13 ... with hc's own stderr"
[[ "${OUT##*$'\n'}" == *"nothing was created." ]] && _pass "L13 ... ending nothing was created." || _fail "L13 ... ending nothing was created."
eq "$(<$OS_ARG)" "" "L13 ... nothing opened"
l_entry
MOCK_HC_MACHINES='{"machines":[]}' run_l Org/repo
has "does not list otherbox as connected" "L13 a listing without the home: it is not listed as connected"
hasnt "machine ls failed" "L13 ... and hc did not fail"

# the new space may reach this machine's app a moment late
l_app Org/repo
MOCK_APP_LS_FROM=4 run_l Org/repo
rc_is 0 "L14 a space listed from the fourth listing: dev hands over"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L14 ... and selects it" || _fail "L14 ... and selects it"
eq "$(grep -cx ls "$ALOG")" "4" "L14 ... after exactly four listings (one before the hand-over, three waiting)"
eq "$(<$SLOG)" "1
1" "L14 ... with a one-second wait between them"
run_l Org/repo
eq "$(grep -cx ls "$ALOG")" "2" "L14 a space that is already listed: the preflight and one listing"
eq "$(<$SLOG)" "" "L14 ... without waiting"
unset MOCK_APP_LS
run_l Org/repo
rc_is 0 "L14 a space that never appears: dev still succeeds"
eq "$(grep -cx ls "$ALOG")" "11" "L14 ... after exactly eleven listings"
eq "$(wc -l < "$SLOG" | tr -d ' ')" "9" "L14 ... with nine waits between them"
[[ "$(<$ALOG)" == *space.select* ]] && _fail "L14 ... and nothing is selected" || _pass "L14 ... and nothing is selected"
has "dev: opened Org/repo on otherbox; its space is not in herdr-app ls, so it was not selected here." "L14 ... and says where it opened"
l_app Org/repo
run_l --no-focus Org/repo
eq "$(grep -cx ls "$ALOG")" "0" "L14 --no-focus never looks for the space"
eq "$(<$SLOG)" "" "L14 --no-focus never waits"
run_l --bare Org/repo
eq "$(grep -cx ls "$ALOG")" "1" "L14 --bare alone has no preflight: the one listing of the wait"
eq "$(<$SLOG)" "" "L14 ... and no waiting for a space that is listed"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L14 ... the space is selected" || _fail "L14 ... the space is selected"
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L14 ... and no tab is" || _pass "L14 ... and no tab is"

# a path that is a linked checkout of another repository there never opens, even on the same branch
# (dev's own wt-managed check already refuses it, so this pins the outcome, not the key check)
RO=$(mkrepo "$RH/Code/Org/other")
git -C "$LR1" worktree add -q -b xb "$LHOME/Code/Org/repo-x" 2>/dev/null
git -C "$RO" worktree add -q -b xb "$RH/Code/Org/repo-x" 2>/dev/null
run_l Org/repo-x
rc_is 1 "L15 the twin is a worktree of another repository, on the same branch: exit 1"
eq "$(<$OS_ARG)" "" "L15 ... no space is opened there"
l_sent "L15: the home machine was asked"
has "dev:" "L15 ... with a dev line"
eq "$(<$FZFLOG)" "" "L15 ... and the picker never runs"

# the remote script on its own, as hc exec runs it (HOME the home machine's): the primary checkout git
# resolves for the path must be ~/Code/<key>. Handed over by dev the key is always the caller's own,
# and dev's wt-managed check already refuses a linked checkout named after another repository, so
# this is the one place a wrong key is observable.
l_script() {   # <rel> <key> <kind> [branch] — the dev remote script on the home machine
  : > "$OS_ARG"
  OUT="$(cd "$RH/Code" && HOME="$RH" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev "$@" 2>&1)"; RC=$?
}
l_script Org/repo-feature-b Org/repo branch refs/heads/feature-b
rc_is 0 "L16 the remote script, key of the checkout's own repository: opens it"
eq "$(<$OS_ARG)" "--no-focus
$RH/Code/Org/repo-feature-b" "L16 ... the remote opens the checkout"
l_script Org/repo-feature-b Org/other branch refs/heads/feature-b
rc_is 1 "L16 the same checkout, the key of another repository: exit 1"
eq "$(<$OS_ARG)" "" "L16 ... no space is opened"
has "dev:" "L16 ... with a dev line"
has "$RR1" "L16 ... naming the repository it belongs to"
has "$RH/Code/Org/other" "L16 ... and the repository the key names"
l_script Org/repo Org/other primary
rc_is 1 "L16 a primary checkout under the key of another repository: exit 1"
eq "$(<$OS_ARG)" "" "L16 ... no space is opened"

# a folder there that is a link to another project is not that project, under its own name or the other's
ln -s other "$RH/Code/Org/alias"
l_script Org/alias Org/alias primary
rc_is 1 "L17 a folder that links to another project, under its own name: exit 1"
eq "$(<$OS_ARG)" "" "L17 ... no space is opened"
has "dev:" "L17 ... with a dev line"
l_script Org/alias Org/other primary
rc_is 1 "L17 the same link under the key of the project it leads to: exit 1"
eq "$(<$OS_ARG)" "" "L17 ... no space is opened"
mkdir -p "$LROOT/revil"
print -r -- "#!/bin/sh" > "$LROOT/revil/git"; print -r -- "touch '$LROOT/revil-ran'; exit 1" >> "$LROOT/revil/git"
cp "$LROOT/revil/git" "$LROOT/revil/env"; chmod +x "$LROOT/revil/git" "$LROOT/revil/env"
OUT="$(cd "$RH/Code" && HOME="$RH" PATH="$LROOT/revil:$PATH" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev Org/repo Org/other primary 2>&1)"; RC=$?
rc_is 1 "L17 the remote script with a hostile git and env first on PATH: the wrong key is still refused"
has "$RR1" "L17 ... naming the repository git resolved on the fixed PATH"
[[ -e "$LROOT/revil-ran" ]] && _fail "L17 ... and neither hostile tool ran" || _pass "L17 ... and neither hostile tool ran"
OUT="$(cd "$RH/Code" && HOME="$RH" PATH="$LROOT/revil:$PATH" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev Org/repo-feature-b Org/repo branch refs/heads/other-branch 2>&1)"; RC=$?
rc_is 1 "L17 the same hostile PATH, the right key and another branch: refused"
has "is on feature-b" "L17 ... naming the branch git read on the fixed PATH"
[[ -e "$LROOT/revil-ran" ]] && _fail "L17 ... and still neither hostile tool ran" || _pass "L17 ... and still neither hostile tool ran"

# dev . asks git for the checkout on the fixed PATH: a git or env the repository puts first never runs
mkdir -p "$LROOT/evil"
print -r -- "#!/bin/sh" > "$LROOT/evil/git"; print -r -- "touch '$LROOT/evil-ran'; exit 1" >> "$LROOT/evil/git"
cp "$LROOT/evil/git" "$LROOT/evil/env"; chmod +x "$LROOT/evil/git" "$LROOT/evil/env"
l_entry
: > "$CLOG"
OUT="$(cd "$LR1" && HOME="$LHOME" DEV_OPEN_SPACE="$OSTUB" MOCK_HC_MACHINES='{"machines":[]}' zsh -c 'source "$1"; PATH="$2:$PATH"; dev .' _ "$FUNCS" "$LROOT/evil" 2>&1)"; RC=$?
rc_is 1 "L18 dev . with a hostile git and env first on PATH, the home not listed: refused"
has "does not list otherbox" "L18 ... by the hand-over, so the checkout and its home were found"
[[ -e "$LROOT/evil-ran" ]] && _fail "L18 ... and neither hostile tool ran" || _pass "L18 ... and neither hostile tool ran"
# The same, with the remote space already listed and a terminal to read: the preflight's label read
# runs before the hand-over is refused, and it too never reaches the hostile env.
OUT="$(cd "$LR1" && HOME="$LHOME" DEV_OPEN_SPACE="$OSTUB" MOCK_HC_MACHINES='{"machines":[]}' \
  MOCK_APP_LS="{\"spaces\":[{\"id\":\"otherbox/sp1\",\"name\":\"remote\",\"machine\":\"otherbox\",\"folder\":\"$LHOME/Code/Org/repo\",\"active\":false,\"tabs\":[{\"id\":\"otherbox/tb1\",\"name\":\"agents\",\"terminals\":[{\"terminal\":\"otherbox/t1\"}]}]}]}" \
  zsh -c 'source "$1"; PATH="$2:$PATH"; dev .' _ "$FUNCS" "$LROOT/evil" 2>&1)"; RC=$?
rc_is 1 "L18 the same with the remote space listed and a terminal to read: refused"
[[ -e "$LROOT/evil-ran" ]] && _fail "L18 ... and the label read ran no hostile env" || _pass "L18 ... and the label read ran no hostile env"

# --bare, in both orders, here and on the home machine
run_l --bare Org/repo
rc_is 0 "L19 --bare: dev hands over"
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo Org/repo primary "" --bare)" "L19 ... with --bare last, after the empty branch"
eq "$(<$OS_ARG)" "--no-focus
--bare
$RR1" "L19 ... the remote open-space gets --no-focus, then --bare"
run_l --no-focus --bare Org/repo
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo Org/repo primary "" --bare)" "L19 --no-focus --bare hands over the same way"
eq "$(<$OS_ARG)" "--no-focus
--bare
$RR1" "L19 ... and the remote open-space too"
run_l --bare --no-focus Org/repo
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo Org/repo primary "" --bare)" "L19 --bare --no-focus hands over the same way"
eq "$(<$OS_ARG)" "--no-focus
--bare
$RR1" "L19 ... and the remote open-space too"
run_l --bare Org/repo-feature-b
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo-feature-b Org/repo branch refs/heads/feature-b --bare)" "L19 a linked checkout: --bare follows its branch"

lhomes "{\"default_machine\":\"$HERE\",\"projects\":{}}"
run_l --bare Org/repo
eq "$(<$OS_ARG)" "--bare
$LR1" "L20 locally, --bare reaches open-space before the repository"
run_l --no-focus --bare Org/repo
eq "$(<$OS_ARG)" "--no-focus
--bare
$LR1" "L20 --no-focus --bare reaches open-space in that order"
run_l --bare --no-focus Org/repo
eq "$(<$OS_ARG)" "--no-focus
--bare
$LR1" "L20 --bare --no-focus too"
l_entry

# the remote script on its own: a fifth argument is empty or --bare
l_script Org/repo-feature-b Org/repo branch refs/heads/feature-b --x
rc_is 1 "L21 the remote script refuses a fifth argument that is not --bare"
has "dev: unknown option --x from the hand-over" "L21 ... naming it"
eq "$(<$OS_ARG)" "" "L21 ... and opens nothing"
l_script Org/repo-feature-b Org/repo branch refs/heads/feature-b --bare
rc_is 0 "L21 --bare: the remote script passes it on"
eq "$(<$OS_ARG)" "--no-focus
--bare
$RH/Code/Org/repo-feature-b" "L21 ... after --no-focus"
l_script Org/repo Org/repo primary ""
rc_is 0 "L21 an empty fifth argument is no option"
eq "$(<$OS_ARG)" "--no-focus
$RR1" "L21 ... and the remote open-space gets no --bare"

# a home whose functions predate this change (no _code_space_waiting) would take --bare for the repository
OH="$LROOT/oldhome"; mkdir -p "$OH/.config/zsh" "$OH/.config/code"
awk '/^_code_space_waiting\(\) \{/ { skip = 1 } !skip { print } skip && /^\}/ { skip = 0 }' "$FUNCS" > "$OH/.config/zsh/functions"
print -r -- "{\"default_machine\":\"$HERE\",\"projects\":{}}" > "$OH/.config/code/config.json"
OR1=$(mkrepo "$OH/Code/Org/repo")
l_old() {   # <arg>... — the remote script on the old home
  : > "$OS_ARG"
  OUT="$(cd "$OH/Code" && HOME="$OH" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev "$@" 2>&1)"; RC=$?
}
( source "$OH/.config/zsh/functions"; (( $+functions[_code_space_waiting] )) ) && _fail "L21 the old home's functions lack _code_space_waiting" || _pass "L21 the old home's functions lack _code_space_waiting"
l_old Org/repo Org/repo primary "" --bare
rc_is 1 "L21 a home that predates --bare refuses it"
has "dev: dev on this computer predates --bare; run chezmoi apply here." "L21 ... saying to apply there"
eq "$(<$OS_ARG)" "" "L21 ... and opens nothing"
l_old Org/repo Org/repo primary ""
rc_is 0 "L21 the same home without --bare still opens"
eq "$(<$OS_ARG)" "--no-focus
$OR1" "L21 ... as before"

# a space that had a start or park label before the hand-over gets its agents tab selected here
cat > "$LROOT/get.json" <<'J'
{"otherbox/t5": {"labels": {"michael.agent": "{\"start\":\"claude\",\"cwd\":\"/r\"}"}},
 "otherbox/t6": {"labels": {}}, "otherbox/t8": {"labels": {"herdr.space": "sp1"}}}
J
l_tabs() {   # <runtime-terminal> <agents-terminal>... — the otherbox space with a runtime tab and an agents tab
  local t terms=""
  for t in "${@:2}"; do terms+="${terms:+,}{\"terminal\":\"$t\"}"; done
  export MOCK_APP_LS="{\"spaces\":[{\"id\":\"sp9\",\"name\":\"local\",\"machine\":null,\"folder\":\"$LHOME/Code/Org/repo\",\"active\":false,\"tabs\":[{\"id\":\"tb9\",\"name\":\"agents\",\"terminals\":[{\"terminal\":\"t5\"}]}]},{\"id\":\"otherbox/sp1\",\"name\":\"remote\",\"machine\":\"otherbox\",\"folder\":\"$LHOME/Code/Org/repo\",\"active\":false,\"tabs\":[{\"id\":\"otherbox/tb0\",\"name\":\"runtime\",\"terminals\":[{\"terminal\":\"$1\"}]},{\"id\":\"otherbox/tb1\",\"name\":\"agents\",\"terminals\":[$terms]}]}]}"
}
export MOCK_HC_GET="$LROOT/get.json"
l_tabs otherbox/t8 otherbox/t5 otherbox/t6
HC_TERMINAL_ID=t9 HC_SCOPE=space run_l Org/repo
rc_is 0 "L22 a labeled terminal: dev hands over"
eq "$(<$ALOG)" "ls
ls
do space.select {\"id\":\"otherbox/sp1\"}
do tab.select {\"id\":\"otherbox/tb1\"}" "L22 ... the space, then its agents tab, are selected here after one listing before and one after"
eq "$(grep -vc ' id=unset scope=unset$' "$GLOG")" "0" "L22 ... and every terminal read dropped the caller's identity"
[[ -s "$GLOG" ]] && _pass "L22 ... the terminals were read" || _fail "L22 ... the terminals were read"
l_tabs otherbox/t8 otherbox/t6
run_l Org/repo
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L22 no label on the agents tab or elsewhere: no tab is selected" || _pass "L22 no label on the agents tab or elsewhere: no tab is selected"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L22 ... the space still is" || _fail "L22 ... the space still is"
l_tabs otherbox/t5 otherbox/t6
run_l Org/repo
[[ "$(<$ALOG)" == *'do tab.select {"id":"otherbox/tb1"}'* ]] && _pass "L22 a label on the runtime tab's terminal still selects the agents tab" || _fail "L22 a label on the runtime tab's terminal still selects the agents tab"
# a terminal hc cannot read has no label, and what hc says about it is not dev's output
printf '%s\n' '{"otherbox/t5": "gone", "otherbox/t6": {"labels": {"michael.agent": "x"}}, "otherbox/t8": "gone"}' > "$LROOT/get.json"
l_tabs otherbox/t8 otherbox/t5 otherbox/t6
run_l Org/repo
rc_is 0 "L22 a terminal that is gone: dev still hands over"
hasnt "not_found" "L22 ... and prints nothing of hc's error"
[[ "$(<$ALOG)" == *'do tab.select {"id":"otherbox/tb1"}'* ]] && _pass "L22 ... the others are still read" || _fail "L22 ... the others are still read"
printf '%s\n' '{"otherbox/t5": "gone", "otherbox/t6": "gone", "otherbox/t8": "gone"}' > "$LROOT/get.json"
run_l Org/repo
rc_is 0 "L22 every terminal gone: dev still hands over"
hasnt "not_found" "L22 ... printing nothing of hc's error"
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L22 ... and selects no tab" || _pass "L22 ... and selects no tab"
printf '%s\n' '{"otherbox/t5": {"labels": {"michael.agent": "x"}}}' > "$LROOT/get.json"
export MOCK_APP_LS="{\"spaces\":[{\"id\":\"otherbox/sp1\",\"name\":\"remote\",\"machine\":\"otherbox\",\"folder\":\"$LHOME/Code/Org/repo\",\"active\":false,\"tabs\":[{\"id\":\"otherbox/tb0\",\"name\":\"runtime\",\"terminals\":[{\"terminal\":\"otherbox/t5\"}]}]}]}"
run_l Org/repo
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L22 a labeled space with no agents tab: no tab is selected" || _pass "L22 a labeled space with no agents tab: no tab is selected"
l_tabs otherbox/t8 otherbox/t5 otherbox/t6
printf '%s\n' '{"otherbox/t5": {"labels": {"michael.agent": "x"}}}' > "$LROOT/get.json"
: > "$GLOG"
run_l --bare Org/repo
eq "$(<$GLOG)" "" "L22 --bare reads no terminal"
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L22 ... and selects no tab" || _pass "L22 ... and selects no tab"
run_l --no-focus Org/repo
eq "$(<$GLOG)" "" "L22 --no-focus reads no terminal"
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L22 ... and selects no tab" || _pass "L22 ... and selects no tab"
unset MOCK_HC_GET MOCK_APP_LS

# a hand-over that failed after it was sent (the home's open-space exits 1: a start that partly
# failed) still selects the space when it is listed, as a local open-space does; one listing, no wait
l_app Org/repo
MOCK_OS_RC=1 run_l Org/repo
rc_is 1 "L23 the hand-over exits 1, the space listed: dev exits 1"
has "dev: the hand-over to otherbox failed (hc exec exit 1); see the output above." "L23 ... with the failure line"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L23 ... and the space is selected here" || _fail "L23 ... and the space is selected here"
[[ "$(<$ALOG)" == *tab.select* ]] && _fail "L23 ... no agents tab when none held a label" || _pass "L23 ... no agents tab when none held a label"
eq "$(grep -cx ls "$ALOG")" "2" "L23 ... after the preflight listing and one more"
eq "$(<$SLOG)" "" "L23 ... without waiting"
printf '%s\n' '{"otherbox/t5": {"labels": {"michael.agent": "x"}}}' > "$LROOT/get.json"
export MOCK_HC_GET="$LROOT/get.json"
l_tabs otherbox/t8 otherbox/t5 otherbox/t6
MOCK_OS_RC=1 run_l Org/repo
rc_is 1 "L23 a label before the hand-over: dev exits 1"
eq "$(<$ALOG)" "ls
ls
do space.select {\"id\":\"otherbox/sp1\"}
do tab.select {\"id\":\"otherbox/tb1\"}" "L23 ... the space, then its agents tab, are selected"
has "the hand-over to otherbox failed" "L23 ... with the failure line"
unset MOCK_HC_GET
unset MOCK_APP_LS
MOCK_OS_RC=1 run_l Org/repo
rc_is 1 "L23 the space not listed: dev exits 1"
has "the hand-over to otherbox failed" "L23 ... with the failure line"
[[ "$(<$ALOG)" == *select* ]] && _fail "L23 ... and nothing is selected" || _pass "L23 ... and nothing is selected"
eq "$(grep -cx ls "$ALOG")" "2" "L23 ... after the preflight listing and exactly one more"
eq "$(<$SLOG)" "" "L23 ... and no wait"
l_app Org/repo
MOCK_OS_RC=1 run_l --no-focus Org/repo
rc_is 1 "L23 --no-focus: dev exits 1"
eq "$(<$ALOG)" "" "L23 ... and never looks at the app"
MOCK_HC_MACHINES='{"machines":[]}' run_l Org/repo
rc_is 1 "L23 a refused hand-over (nothing sent): dev exits 1"
eq "$(grep -cx ls "$ALOG")" "1" "L23 ... with the preflight listing alone"
[[ "$(<$ALOG)" == *select* ]] && _fail "L23 ... and nothing is selected" || _pass "L23 ... and nothing is selected"
unset MOCK_APP_LS

rm -rf "$LROOT"

finish
