#!/usr/bin/env zsh
# Mocked test for dev.
#
#   A  dev            repo resolution cascade
#   B  dev            the linked-worktree guard
#   M  smart-splits   the Neovim maps that still ship
#   K  dev            the front end it picks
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
# dev picks its front end from these; a case that wants the app or the TUI sets them itself.
unset HC_TERMINAL_ID HC_SCOPE HC_TERMINAL_SOCKET HERDR_ENV HERDR_PANE_ID
# The TUI unless a case clears it: outside both front ends is the app (spec 2026-11-15 section 1).
export HERDR_PANE_ID=w0:p0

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

# Stub layout.sh: record every argument it was handed, do nothing else.
LSTUB="$STUBS/layout.sh"
cat > "$LSTUB" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$LAYOUT_ARG"
S
chmod +x "$LSTUB"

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
OSTUB="$STUBS/open-space"
cat > "$OSTUB" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$OS_ARG"
exit "${MOCK_OS_RC:-0}"
S
chmod +x "$OSTUB"

run_dev() {
  export LAYOUT_ARG="$(mktemp "${TMPROOT%/}/larg.XXXXXX")"
  export OS_ARG="$(mktemp "${TMPROOT%/}/osarg.XXXXXX")"
  export FZFLOG="$(mktemp "${TMPROOT%/}/fzflog.XXXXXX")"
  OUT="$(HOME="$ROOTTMP" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" zsh -c "
    source '$FUNCS'; dev $1" 2>&1)"; RC=$?
}

run_dev "'$R1'"
eq "$(<$LAYOUT_ARG)" "$R1" "A1 explicit path resolves to that repo"

run_dev "Netronix/curato"
eq "$(<$LAYOUT_ARG)" "$R1" "A2 path relative to ~/Code resolves"

run_dev "'$ROOTTMP/notrepo'"
rc_is 1 "A3 a non-repo directory fails"
has "not inside a git repo" "A3 says why"
eq "$(<$LAYOUT_ARG)" "" "A3 layout.sh is never invoked"

# Ambiguity must reach the picker, never silently pick one.
run_dev "curato"
eq "$(<$LAYOUT_ARG)" "" "A4 an ambiguous basename resolves to nothing"
[[ -s "$FZFLOG" ]] && _pass "A4 the picker is consulted" || _fail "A4 the picker was never invoked"

# The other half: when the picker DOES choose, that choice must be honoured.
MOCK_FZF_SELECT="ViuMore/curato" run_dev "curato"
eq "$(<$LAYOUT_ARG)" "$R2" "A5 a picker selection resolves to the chosen repo"

run_dev "--no-focus '$R1'"
eq "$(<$LAYOUT_ARG)" "--no-focus $R1" "A6 a leading --no-focus reaches layout.sh first for a primary checkout"

# --- B: linked worktrees route through Herdr's native worktree mode ---------
print -r -- "-- B: linked worktree routing"
WT="$CODE/Netronix/curato-feature"
git -C "$R1" worktree add -q -b feature "$WT" 2>/dev/null
WT="${WT:A}"

run_dev "'$WT'"
rc_is 0 "B1 a linked worktree is accepted"
eq "$(<$LAYOUT_ARG)" "--worktree $R1 ${WT:A}" \
  "B1 the checkout is opened through the primary repo's Herdr worktree group"

run_dev "--no-focus '$WT'"
eq "$(<$LAYOUT_ARG)" "--no-focus --worktree $R1 ${WT:A}" \
  "B3 a leading --no-focus reaches layout.sh before the worktree mode"

# Claude Code's shell snapshot keeps no function named _x, so dev meets its helpers missing.
# Source the file, drop every single-underscore function, and make $HOME/.config/zsh/functions a
# link to the file under test, so the reload loads it and never the deployed one. XDG_CONFIG_HOME
# points at an unused dir: the reload must not consult it.
mkdir -p "$ROOTTMP/.config/zsh"; ln -sf "$FUNCS" "$ROOTTMP/.config/zsh/functions"
mkdir -p "$ROOTTMP/snap-nohome"
run_dev_snap() {
  export LAYOUT_ARG="$(mktemp "${TMPROOT%/}/larg.XXXXXX")"
  export FZFLOG="$(mktemp "${TMPROOT%/}/fzflog.XXXXXX")"
  OUT="$(HOME="${SNAP_HOME:-$ROOTTMP}" XDG_CONFIG_HOME="${SNAP_XDG:-$ROOTTMP/xdg-unused}" DEV_LAYOUT="$LSTUB" zsh -c "
    source '$FUNCS'; unfunction -m '_[^_]*'; dev $1" 2>&1)"; RC=$?
}

# Catches dev failing on the missing _wt_git when the snapshot drops its helpers. The unfixed dev
# hides "command not found" behind 2>/dev/null and reports "is not inside a git repo" instead.
run_dev_snap "--no-focus '$R1'"
rc_is 0 "B4 snapshot: dev --no-focus reloads its helpers and succeeds"
hasnt "is not inside a git repo" "B4 snapshot: the missing helper is not reported as a non-repo"
eq "$(<$LAYOUT_ARG)" "--no-focus $R1" "B4 snapshot: the call reaches layout.sh with its flag"

# The linked-worktree path needs _wt_primary and _wt_prepare_for_herdr too.
run_dev_snap "--no-focus '$WT'"
rc_is 0 "B5 snapshot: a linked worktree reloads its helpers and succeeds"
hasnt "is not inside a git repo" "B5 snapshot: the missing helper is not reported as a non-repo"
eq "$(<$LAYOUT_ARG)" "--no-focus --worktree $R1 ${WT:A}" "B5 snapshot: layout.sh gets the worktree mode"

# A file that cannot define the helper fails once, with the loader's message; it never loops.
SNAP_HOME="$ROOTTMP/snap-nohome" run_dev_snap "--no-focus '$R1'"
rc_is 1 "B6 snapshot: a missing functions file fails with status 1"
has "did not define _wt_git" "B6 snapshot: the loader says what is missing"
eq "$(<$LAYOUT_ARG)" "" "B6 snapshot: layout.sh is never invoked"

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
eq "$(<$LAYOUT_ARG)" "--worktree $R1 ${WT:A}" \
  "B2 subdirectories still resolve to the worktree root"

run_dev "'$R1'"
eq "$(<$LAYOUT_ARG)" "$R1" "B2 the primary checkout is still allowed"

# --- M: seamless Neovim/Herdr navigation ----------------------------------
print -r -- "-- M: smart-splits Herdr navigation"

OUT="$(<"$SMART_SPLITS")"
has 'lazy = false' "smart-splits loads early enough to establish multiplexer integration"
for key in h j k l; do
  has "<C-$key>" "Neovim keeps the Ctrl-$key smart-splits mapping"
done

# --- K: dev picks its front end ----------------------------------------------
# HERDR_ENV or HERDR_PANE_ID non-empty: the TUI. Otherwise the Herdr app, through open-space
# (HC_TERMINAL_ID decides nothing). There is no override variable.
print -r -- "-- K: front end"
# The C-N sections' run_layout evals leave HERDR_ENV=1 in this shell; the app is only chosen without it.
unset HC_TERMINAL_ID HC_SCOPE HC_TERMINAL_SOCKET HERDR_ENV HERDR_PANE_ID
# B1 already locked $WT; unlock it so K2 shows dev applying the lifecycle lock itself.
git -C "$R1" worktree unlock "$WT"

HC_TERMINAL_ID=t9 run_dev "--no-focus '$R1'"
rc_is 0 "K1 the app opens a primary checkout"
eq "$(<$OS_ARG)" "--no-focus
$R1" "K1 open-space gets the flag and the repo, one per line"
eq "$(<$LAYOUT_ARG)" "" "K1 layout.sh is never invoked"

HC_TERMINAL_ID=t9 run_dev "--no-focus '$WT'"
rc_is 0 "K2 the app opens a linked checkout"
eq "$(<$OS_ARG)" "--no-focus
${WT:A}" "K2 open-space gets the flag and the checkout"
LOCK_REASON="$(zsh -c "source '$FUNCS'; _wt_herdr_lock_reason")"
OUT="$(git -C "$R1" worktree list --porcelain)"
[[ "$OUT" == *"worktree ${WT:A}"*"locked $LOCK_REASON"* ]] && _pass "K2 the checkout carries the lifecycle lock" \
                                                          || _fail "K2 the checkout carries the lifecycle lock"
eq "$(<$LAYOUT_ARG)" "" "K2 layout.sh is never invoked"

HERDR_ENV=1 HC_TERMINAL_ID=t9 run_dev "'$R1'"
eq "$(<$LAYOUT_ARG)" "$R1" "K3 HERDR_ENV wins over HC_TERMINAL_ID: layout.sh"
eq "$(<$OS_ARG)" "" "K3 HERDR_ENV: open-space is never invoked"
HERDR_PANE_ID=w1:p2 HC_TERMINAL_ID=t9 run_dev "'$R1'"
eq "$(<$LAYOUT_ARG)" "$R1" "K3 HERDR_PANE_ID wins over HC_TERMINAL_ID: layout.sh"
eq "$(<$OS_ARG)" "" "K3 HERDR_PANE_ID: open-space is never invoked"

run_dev "'$R1'"
eq "$(<$OS_ARG)" "$R1" "K4 neither front end's variable: open-space"
eq "$(<$LAYOUT_ARG)" "" "K4 neither front end's variable: layout.sh is never invoked"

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
eq "$(<$LAYOUT_ARG)" "" "K7 a primary checkout: layout.sh is never invoked"
HC_TERMINAL_ID=t9 MOCK_OS_RC=3 run_dev "'$WT'"
rc_is 3 "K7 a linked checkout: dev returns open-space's status"
eq "$(<$LAYOUT_ARG)" "" "K7 a linked checkout: layout.sh is never invoked"

# --- L: a project homed on another machine --------------------------------------------------
# $LHOME/.config/code/config.json names where each project lives. The pinned $HOME/.local/bin/hc
# is a loopback fake: `exec` runs the argv after `--` here, in the cwd rewritten to a second home
# ($RH) with HOME pointing at it, so the remote dev is the real code on a real checkout there.
print -r -- "-- L: project homes"
unset HC_TERMINAL_ID HC_SCOPE HC_TERMINAL_SOCKET HERDR_ENV HERDR_PANE_ID
HERE="$(/bin/hostname -s)"
LROOT="$(mkd)"
[[ -n "$LROOT" && -d "$LROOT" ]] || { print -ru2 -- "INCONCLUSIVE: mktemp -d made no scratch folder"; exit 2 }
LROOT="${LROOT:A}"
LHOME="$LROOT/home"; RH="$LROOT/rhome"
export CLOG="$LROOT/hc.log" ALOG="$LROOT/herdr-app.log" MOCK_REMOTE_HOME="$RH"
trap 'rm -rf "$STUBS" "${ROOTTMP:-}" "$LROOT"' EXIT
mkdir -p "$LHOME/.local/bin" "$LHOME/.config/code" "$RH/.config/zsh" "$RH/.config/code"
cat > "$LHOME/.local/bin/hc" <<'S'
#!/bin/bash
{ for a in "$@"; do printf '%s\n' "$a"; done; echo; } >> "$CLOG"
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
  exec env -u HERDR_PANE_ID -u HERDR_ENV HOME="$MOCK_REMOTE_HOME" ${envs[@]+"${envs[@]}"} "$@"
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
export LAYOUT_ARG="$LROOT/layout.arg" OS_ARG="$LROOT/os.arg" FZFLOG="$LROOT/fzf.log"
: > "$CLOG"; : > "$ALOG"; : > "$LAYOUT_ARG"; : > "$OS_ARG"; : > "$FZFLOG"

LR1=$(mkrepo "$LHOME/Code/Org/repo")
LR2=$(mkrepo "$LHOME/Code/Org/other")
RR1=$(mkrepo "$RH/Code/Org/repo")

# run_l <dev args...> — dev as the app would run it, HOME the local home
run_l() {
  : > "$LAYOUT_ARG"; : > "$OS_ARG"; : > "$FZFLOG"; : > "$CLOG"; : > "$ALOG"; : > "$SLOG"
  OUT="$(HOME="$LHOME" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" zsh -c 'source "$1"; _code_pause() { print -r -- 1 >> "$SLOG" }; shift; dev "$@"' _ "$FUNCS" "$@" 2>&1)"; RC=$?
}
lhomes() { print -r -- "$1" > "$LHOME/.config/code/config.json" }
l_entry() { lhomes "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo\":\"otherbox\"}}" }
l_sent() { [[ "$(<$CLOG)" == *$'\nexec\n'* ]] && _pass "$1" || { OUT="$(<$CLOG)"; _fail "$1" } }
AADEV="$(zsh -fc 'source "$1" && _code_script dev' _ "$FUNCS" 2>/dev/null)"
l_expect() {   # <script> <arg>... — the two call records a hand-over leaves in $CLOG
  local script="$1"; shift
  print -rl -- machine ls --json "" exec --on otherbox --cwd "$LHOME/Code" --timeout 600 --env WT_DELEGATED=1 -- /bin/zsh -ic "$script" "$@" ""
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
eq "$(<$CLOG)" "$(l_expect "$AADEV" dev Org/repo Org/repo primary)" "L2 hc gets the path relative to ~/Code, and the kind"
eq "$(<$OS_ARG)" "--no-focus
$RR1" "L2 only the remote open-space runs, with --no-focus"
eq "$(<$LAYOUT_ARG)" "" "L2 layout.sh is never invoked"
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
eq "$(<$LAYOUT_ARG)" "" "L8 ... and no layout either"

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
MOCK_APP_LS_FROM=3 run_l Org/repo
rc_is 0 "L14 a space listed from the third listing: dev hands over"
[[ "$(<$ALOG)" == *'do space.select {"id":"otherbox/sp1"}'* ]] && _pass "L14 ... and selects it" || _fail "L14 ... and selects it"
eq "$(grep -cx ls "$ALOG")" "3" "L14 ... after exactly three listings"
eq "$(<$SLOG)" "1
1" "L14 ... with a one-second wait between them"
run_l Org/repo
eq "$(grep -cx ls "$ALOG")" "1" "L14 a space that is already listed is read once"
eq "$(<$SLOG)" "" "L14 ... without waiting"
unset MOCK_APP_LS
run_l Org/repo
rc_is 0 "L14 a space that never appears: dev still succeeds"
eq "$(grep -cx ls "$ALOG")" "10" "L14 ... after exactly ten listings"
eq "$(wc -l < "$SLOG" | tr -d ' ')" "9" "L14 ... with nine waits between them"
[[ "$(<$ALOG)" == *space.select* ]] && _fail "L14 ... and nothing is selected" || _pass "L14 ... and nothing is selected"
has "dev: opened Org/repo on otherbox; its space is not in herdr-app ls, so it was not selected here." "L14 ... and says where it opened"
l_app Org/repo
run_l --no-focus Org/repo
eq "$(grep -cx ls "$ALOG")" "0" "L14 --no-focus never looks for the space"
eq "$(<$SLOG)" "" "L14 --no-focus never waits"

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
  OUT="$(cd "$RH/Code" && HOME="$RH" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev "$@" 2>&1)"; RC=$?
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
OUT="$(cd "$RH/Code" && HOME="$RH" PATH="$LROOT/revil:$PATH" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev Org/repo Org/other primary 2>&1)"; RC=$?
rc_is 1 "L17 the remote script with a hostile git and env first on PATH: the wrong key is still refused"
has "$RR1" "L17 ... naming the repository git resolved on the fixed PATH"
[[ -e "$LROOT/revil-ran" ]] && _fail "L17 ... and neither hostile tool ran" || _pass "L17 ... and neither hostile tool ran"
OUT="$(cd "$RH/Code" && HOME="$RH" PATH="$LROOT/revil:$PATH" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" /bin/zsh -ic "$AADEV" dev Org/repo-feature-b Org/repo branch refs/heads/other-branch 2>&1)"; RC=$?
rc_is 1 "L17 the same hostile PATH, the right key and another branch: refused"
has "is on feature-b" "L17 ... naming the branch git read on the fixed PATH"
[[ -e "$LROOT/revil-ran" ]] && _fail "L17 ... and still neither hostile tool ran" || _pass "L17 ... and still neither hostile tool ran"

# dev . asks git for the checkout on the fixed PATH: a git or env the repository puts first never runs
mkdir -p "$LROOT/evil"
print -r -- "#!/bin/sh" > "$LROOT/evil/git"; print -r -- "touch '$LROOT/evil-ran'; exit 1" >> "$LROOT/evil/git"
cp "$LROOT/evil/git" "$LROOT/evil/env"; chmod +x "$LROOT/evil/git" "$LROOT/evil/env"
l_entry
: > "$CLOG"
OUT="$(cd "$LR1" && HOME="$LHOME" DEV_LAYOUT="$LSTUB" DEV_OPEN_SPACE="$OSTUB" MOCK_HC_MACHINES='{"machines":[]}' zsh -c 'source "$1"; PATH="$2:$PATH"; dev .' _ "$FUNCS" "$LROOT/evil" 2>&1)"; RC=$?
rc_is 1 "L18 dev . with a hostile git and env first on PATH, the home not listed: refused"
has "does not list otherbox" "L18 ... by the hand-over, so the checkout and its home were found"
[[ -e "$LROOT/evil-ran" ]] && _fail "L18 ... and neither hostile tool ran" || _pass "L18 ... and neither hostile tool ran"

rm -rf "$LROOT"

finish
