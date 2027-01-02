#!/usr/bin/env bash
# Runs the suites in this directory and reports passed/total.
#
#   ./tests/run.sh                 # every suite with no special requirement
#   ./tests/run.sh --all           # those too, requirements printed, run anyway
#   ./tests/run.sh forge worktree  # only suites whose name contains one of these
#   ./tests/run.sh --changed       # the default suites, plus each heavy suite whose subject changed against main
#   ./tests/run.sh --changed=<ref> # the same against another base
#
# This exists because all three ways of getting a run wrong are silent:
#
#   1. Wrong interpreter. `bash a-zsh-suite.sh` reports bogus syntax errors that read
#      as a regression. Every suite here carries a correct shebang, so this runner
#      EXECUTES the file and never prefixes an interpreter. Neither should you.
#   2. Brace expansion. `bash tests/live-{a,b}.test.sh` runs only the first and passes
#      the second as an ignored $1 — the skipped suite prints nothing, so the run looks
#      clean. This runner takes a glob and a filter, never a brace list.
#   3. Miscounting. A suite that dies partway prints only the assertions it reached and
#      can look green. Every suite is judged on its EXIT STATUS, and the counted
#      assertions are cross-checked against it; a suite that exits 0 while printing a
#      FAIL, or exits non-zero with none, is reported as INCONSISTENT rather than
#      folded into a total.
#
# A suite may declare arguments with `# test-args:` (`{repo}` = this repo's root).
# Each suite starts in an empty folder of its own, outside the checkout, which goes when the run ends.
#
# Suites run concurrently, RUN_JOBS at a time (default: one and a half times the online CPUs, because many
# suites mostly wait; at least 2; 4 when the count cannot be read). RUN_JOBS=1 restores sequential order. Each suite's
# output is buffered and printed in name order, so the verdicts are the same either way (a
# load-sensitive suite's assertion count may differ). A suite that cannot share the
# machine (timing assertions, fixed ports, shared state) carries a `# test-serial` line and
# runs alone after the parallel ones; so does every suite gated on a condition other than
# `heavy` (a live app, a pty, the real daemon), which --all or an exact name selects.
# A suite marked `# test-slow` is dispatched ahead of the unmarked ones in the parallel phase (a
# `heavy` one too, when a run selects it), so a long one does not start last; the marked ones go
# longest first, by the first integer in the marker's comment (`# test-slow  # 508 s on ...`; none
# counts as 0), ties by name. The marker orders dispatch only, and a serial suite, or one gated on
# something other than `heavy`, is unaffected.
#
# A suite marked `# test-parts: <n>` (2 to 99) has n sections (tests/section.sh). It is started n times
# side by side, with RUN_PART=<k> for section k, and reported as one suite: assertions added up, red when
# any part is red, and ???? naming the part when one asserted nothing, contradicts its exit status or did
# not count n sections. Its `# test-slow` seconds, like its time in the closing lines, are those of its
# longest part. With `# test-parts: <n> last-alone` the last part runs alone after the parallel suites,
# as a serial suite does. A serial suite runs whole.
#
# The closing lines name the three slowest suites and, when every suite passed, how long the run took
# (from the lock on) and when it ended. `time-budget` reads them from the agents' session logs, so a
# change to their wording changes its pattern too; its suite runs this runner and fails until it does.
#
# One runner per machine: every invocation, filtered or not, takes a lockf lock on
# RUN_SH_LOCK (default /tmp/claude-$(id -u)/tests-run.lock). The runner that holds it writes
# <lock>.holder (start time, checkout and arguments, one line) and removes it on exit; one
# that has to wait prints at once, and then each minute, who holds the lock and for how
# long, and, once it has the lock, how long it waited. The record is advisory: without a
# usable one the line says only that another run holds it. RUN_SH_LOCK_WAIT=<seconds> bounds
# the wait (0 does not wait): the runner then prints "giving up", runs nothing and exits 75;
# unset, it waits without bound. A value that is not a non-negative integer exits 2.
# The runner exports RUN_SH_LOCKED=1 to its suites, and an invocation that sees it does not
# lock again, so a runner nested in a suite cannot wait for its parent's lock.
# Never wrap this runner in lockf yourself.
#
# Suites get the first jq on PATH that is not a mise shim, linked first on their PATH, because
# an inactive mise shim costs about 90 ms a call. With none, or one older than 1.8.1 or whose
# --version does not parse, the runner prints one line on stderr and exits 2 before any suite.
#
# Suites with a `# test-requires:` line need conditions this runner cannot create
# (an unsandboxed shell, a live app, a fresh Claude session) or are `heavy`, a policy
# choice for their length (minutes), not a missing condition. They are listed and
# skipped unless named EXACTLY (`./tests/run.sh live-agent-auth`) or --all is passed; a
# substring filter (`live`) still skips them. Read the tag before believing their output.
#
# --changed lifts the `heavy` gate, and only that gate (a suite is heavy when its requirement
# is exactly `heavy`), for each heavy suite with a changed subject. A suite's subjects are the
# files of tests/subjects/<suite>.tsv (one `file<TAB>lang<TAB>role` row per file) in the working
# tree or at the merge base, its own file and tests/run.sh.
# The changed files are those of `git diff` against the merge base of
# <ref> (default main) and HEAD, that is the working tree against the merge base (so a change
# staged and then reverted in the working tree is not listed), plus untracked unignored files;
# they are read NUL-delimited and compared byte for byte. A heavy suite left out prints
# "(no subject changed since <merge base>)"; one that runs carries [needs: heavy; changed:
# <first changed subject>(, +N more)]. Whatever the runner cannot read or decide runs every
# heavy suite and says why in the same bracket: not a git work tree, an unresolvable base, no
# merge base, a failing git command while computing the selection, or a missing tests/subjects
# directory. A missing or empty suite file in the working tree, or an unreadable or malformed one
# in either, or a failing git read of it at the merge base, runs that suite only. An exact name
# or --all still runs a heavy suite whatever the diff; every other gate stays.
set -uo pipefail

self=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")
# Suites run from tests/, so a suite cannot tell which directory the session started in; tell it.
[ "${1:-}" = --run-one ] || RUN_SH_START_DIR=$(pwd -P)
export RUN_SH_START_DIR

all=0 one=0 changed=0 base=main
filters=()
for a in "$@"; do
  case "$a" in
    --all) all=1 ;;
    --changed) changed=1 base=main ;;
    --changed=?*) changed=1 base=${a#--changed=} ;;
    --run-one) one=1 ;; # internal: the xargs driver runs a single suite, named by the filter
    -h|--help) sed -n '2,/^set /p' "$self" | sed '$d; s/^#\{0,1\} \{0,1\}//'; exit 0 ;;
    -*) echo "unknown option: $a" >&2; exit 2 ;;
    *) filters+=("$a") ;;
  esac
done

lock=${RUN_SH_LOCK:-/tmp/claude-$(id -u)/tests-run.lock}
case "$lock" in /*) ;; *) lock=$PWD/$lock ;; esac # the record is written after a cd

# norm <digits>: the value in base 10 (a leading 0 would read as octal), capped so it cannot overflow.
norm() {
  local v=${1#"${1%%[!0]*}"}
  [ -n "$v" ] || v=0
  [ ${#v} -le 9 ] || v=999999999
  echo "$v"
}

# Who holds the lock, as the clause of the waiting and giving-up lines. The record is
# advisory: a missing or unparsable one degrades to "held by another run"; a parsable one is
# shown with its age, even when the runner that wrote it died without removing it.
holder_clause() {
  local rec= ts chk args age
  [ -r "$lock.holder" ] && IFS= read -r rec <"$lock.holder"
  case "$rec" in
    *$'\t'*$'\t'*)
      ts=${rec%%$'\t'*}; rec=${rec#*$'\t'}
      chk=${rec%%$'\t'*}; args=${rec#*$'\t'} ;;
    *) ts= chk= ;;
  esac
  case "$ts" in ''|*[!0-9]*) ts= ;; esac
  if [ -z "$ts" ] || [ ${#ts} -gt 12 ] || [ -z "$chk" ]; then
    echo "held by another run"
    return
  fi
  age=$(($(date +%s) - 10#$ts)); [ "$age" -lt 0 ] && age=0
  args=${args//$'\t'/ }
  echo "held for $((age / 60)) min by 'run.sh${args:+ $args}' in ${chk//$'\t'/ }"
}

# The outer runner only waits; the locked one it starts runs the suites and is the only one
# that writes the holder record. lockf runs in the foreground, so an interrupt reaches the
# whole chain at once, as it did before the runner reported its wait. Every path out of
# this function is an exit; the guard after the call is for an expansion error, which bash
# answers by abandoning the whole top-level `if` (and its `exit`), not just the function.
take_lock() {
  local wait_max= poll since= waited=0 t=0 rc
  if [ -n "${RUN_SH_LOCK_WAIT+x}" ]; then
    case "$RUN_SH_LOCK_WAIT" in
      ''|*[!0-9]*) echo "run.sh: RUN_SH_LOCK_WAIT must be a non-negative integer" >&2; exit 2 ;;
    esac
    wait_max=$(norm "$RUN_SH_LOCK_WAIT")
  fi
  poll=${RUN_SH_LOCK_POLL:-60} # seconds between waiting lines; a seam for the tests
  case "$poll" in ''|*[!0-9]*) poll=60 ;; *) poll=$(norm "$poll"); [ "$poll" -gt 0 ] || poll=60 ;; esac
  mkdir -p "$(dirname "$lock")" || exit 2
  while :; do
    RUN_SH_LOCKED=1 RUN_SH_LOCK_OWNER=1 RUN_SH_LOCK_SINCE=$since lockf -s -k -t "$t" "$lock" "$self" "$@"
    rc=$?
    [ "$rc" -eq 73 ] && exit 2 # lockf could not open the lock file and said so
    [ "$rc" -eq 75 ] || exit "$rc"
    if [ -z "$since" ]; then
      since=$(date +%s)
    else
      waited=$(($(date +%s) - since)); [ "$waited" -lt 0 ] && waited=0
    fi
    if [ -n "$wait_max" ] && [ "$waited" -ge "$wait_max" ]; then
      echo "run.sh: giving up after $waited s: $(holder_clause)" >&2
      exit 75
    fi
    echo "run.sh: waiting for the test-run lock $lock, $(holder_clause)" >&2
    t=$poll
    [ -n "$wait_max" ] && [ $((wait_max - waited)) -lt "$t" ] && t=$((wait_max - waited))
  done
}

if [ "$one" -eq 0 ] && [ "${RUN_SH_LOCKED:-}" != 1 ]; then
  take_lock "$@"
  exit 2
fi
[ "$one" -eq 1 ] || [ "${RUN_SH_LOCKED:-}" = 1 ] || { echo "run.sh: the lock block failed; not running unlocked" >&2; exit 2; }
lock_owner=${RUN_SH_LOCK_OWNER:-} lock_since=${RUN_SH_LOCK_SINCE:-}
unset RUN_SH_LOCK_OWNER RUN_SH_LOCK_SINCE RUN_SH_LOCK_WAIT RUN_SH_LOCK_POLL
export RUN_SH_LOCKED=1
if [ "$lock_owner" = 1 ] && [ -n "$lock_since" ]; then
  e=$(($(date +%s) - lock_since)); [ "$e" -lt 0 ] && e=0
  if [ "$e" -ge 60 ]; then echo "run.sh: waited $((e / 60)) min for the test-run lock" >&2
  else echo "run.sh: waited $e s for the test-run lock" >&2; fi
fi

cd "$(dirname "$self")" || exit 2
repo_root=$(cd .. && pwd)

matches() { # matches <name>
  [ ${#filters[@]} -eq 0 ] && return 0
  local f
  for f in "${filters[@]}"; do case "$1" in *"$f"*) return 0 ;; esac; done
  return 1
}

# Only an exact suite name lifts the requirement gate. A substring filter used to lift it
# too, so `./tests/run.sh live` ran the sandbox-measuring suites in whatever mode the
# shell happened to be in — the inverted-result trap AGENTS.md warns about.
named() { # named <name>
  [ ${#filters[@]} -eq 0 ] && return 1
  local f
  for f in "${filters[@]}"; do [ "$f" = "$1" ] && return 0; done
  return 1
}

# A suite that cannot decide (a cold cache, say) prints `INCONCLUSIVE:` plus indented
# lines saying how to fix it. It lands in a ???? row, which otherwise hides its output.
show_inconclusive() {
  printf '%s\n' "$out" | awk '
    /^[[:space:]]*INCONCLUSIVE:/ { print; keep = 1; next }
    keep && /^[[:space:]]+[^[:space:]]/ && !/^[[:space:]]*(ok|PASS|FAIL|not ok)([[:space:]]|:)/ { print; next }
    { keep = 0 }' | sed 's/^/          /'
}

# map_check <file>: 0 when every row (comment and empty lines are skipped) has exactly three
# tab-separated fields, none with whitespace at either end, and no CR; 1 when one has not, 2 when
# awk cannot read the file. Whitespace would otherwise become part of a name that never matches.
map_check() {
  awk -F'\t' '/^#/ || $0 == "" { next }
    NF != 3 || /\r/ { bad = 1; next }
    { for (i = 1; i <= 3; i++) if ($i ~ /^[[:space:]]|[[:space:]]$/) bad = 1 }
    END { exit bad }' "$1"
}

# map_files <file>: the first field of every row, one per line.
map_files() {
  awk -F'\t' '/^#/ || $0 == "" { next } { print $1 }' "$1" 2>/dev/null
}

# The files the branch changed and the merge base, read once for --changed. Any reason left in
# sel_reason selects every heavy suite. The caller sets it before the call and only a
# computation that ran to the end clears it, so a shell error that abandons this function
# (bash drops the whole enclosing command) can only select, never skip.
compute_selection() {
  local inside sha b rc c
  case $base in -*) sel_reason="base $base does not resolve"; return ;; esac
  inside=$(git -C "$repo_root" rev-parse --is-inside-work-tree --show-prefix 2>/dev/null) || inside=
  [ "$inside" = true ] || { sel_reason="not a git work tree"; return; }
  sha=$(git -C "$repo_root" rev-parse --verify -q "$base^{commit}" 2>/dev/null) || { sel_reason="base $base does not resolve"; return; }
  b=$(git -C "$repo_root" merge-base "$sha" HEAD 2>/dev/null); rc=$?
  if [ "$rc" -eq 1 ]; then sel_reason="no merge base with $base"; return; fi
  if [ "$rc" -ne 0 ] || [ -z "$b" ]; then sel_reason="git failed"; return; fi
  sel_short=$(git -C "$repo_root" rev-parse --short "$b" 2>/dev/null) || { sel_reason="git failed"; return; }
  sel_base=$b

  [ -d "$repo_root/tests/subjects" ] || { sel_reason="subject map missing"; return; }

  git -C "$repo_root" diff --name-only --no-renames -z "$b" -- >"$RUN_SH_WORK/changed.z" 2>/dev/null || { sel_reason="git failed"; return; }
  git -C "$repo_root" ls-files --others --exclude-standard -z >>"$RUN_SH_WORK/changed.z" 2>/dev/null || { sel_reason="git failed"; return; }
  changed_files=()
  while IFS= read -r -d '' c; do changed_files+=("$c"); done <"$RUN_SH_WORK/changed.z"
  sel_reason=
}

# decide_subjects <suite> sets why; returns 0 to run the heavy suite, 2 to skip it. The suite's
# subjects are the files of tests/subjects/<suite>.tsv in the working tree and at the merge base,
# its own file and tests/run.sh.
decide_subjects() {
  local rel=tests/subjects/$1.tsv wt=$RUN_SH_WORK/map.wt mb=$RUN_SH_WORK/map.base
  local subjects base_subjects tree rc i c hits
  if [ -n "$sel_reason" ]; then why=$sel_reason; return 0; fi
  if [ ! -e "$repo_root/$rel" ]; then why="no subject-map row"; return 0; fi
  cat "$repo_root/$rel" >"$wt" 2>/dev/null || { why="subject map unreadable"; return 0; }
  map_check "$wt"; rc=$?
  if [ "$rc" -eq 1 ]; then why="subject map malformed"; return 0; fi
  if [ "$rc" -ne 0 ]; then why="subject map unreadable"; return 0; fi
  subjects=$(map_files "$wt") || { why="subject map unreadable"; return 0; }
  if [ -z "$subjects" ]; then why="no subject-map row"; return 0; fi
  # Absence at the base is only a successful ls-tree that names nothing.
  tree=$(git -C "$repo_root" ls-tree "$sel_base" -- "$rel" 2>/dev/null) || { why="git failed"; return 0; }
  if [ -n "$tree" ]; then
    git -C "$repo_root" show "$sel_base:$rel" >"$mb" 2>/dev/null || { why="subject map at $sel_short unreadable"; return 0; }
    map_check "$mb"; rc=$?
    if [ "$rc" -eq 1 ]; then why="subject map at $sel_short malformed"; return 0; fi
    if [ "$rc" -ne 0 ]; then why="subject map at $sel_short unreadable"; return 0; fi
    base_subjects=$(map_files "$mb") || { why="subject map at $sel_short unreadable"; return 0; }
    subjects="$subjects"$'\n'"$base_subjects"
  fi
  subjects="$subjects"$'\n'"tests/$1.test.sh"$'\n'"tests/run.sh"
  hits=()
  i=0
  while [ "$i" -lt "${#changed_files[@]}" ]; do
    c=${changed_files[$i]}
    case $'\n'"$subjects"$'\n' in *$'\n'"$c"$'\n'*) hits+=("$c") ;; esac
    i=$((i + 1))
  done
  if [ "${#hits[@]}" -eq 0 ]; then why="(no subject changed since $sel_short)"; return 2; fi
  why="changed: ${hits[0]}"
  if [ "${#hits[@]}" -gt 1 ]; then why="$why, +$((${#hits[@]} - 1)) more"; fi
  return 0
}

# changed_subjects <suite> sets why; returns 0 to run the heavy suite, 2 to skip it. The decision
# is made once per suite per run, by the first call, and kept in $RUN_SH_WORK/<suite>.sel (status,
# then why), so the dispatch loop and the report loop agree even when a suite edits its own
# subject file while it runs.
changed_subjects() {
  local cache=$RUN_SH_WORK/$1.sel st=
  if [ -f "$cache" ]; then
    { IFS= read -r st; IFS= read -r why; } <"$cache"
    case $st in
      0) return 0 ;;
      2) return 2 ;;
    esac
    why="subject map unreadable"; return 0
  fi
  decide_subjects "$1"; st=$?
  printf '%s\n%s\n' "$st" "$why" >"$cache" 2>/dev/null
  return "$st"
}

# select <file> sets name, req and why; returns 1 when the filters exclude the suite and 2 when
# its requirement gate skips it. Under --changed a heavy suite is gated by its subjects instead.
select_suite() {
  name=$(basename "$1" .test.sh)
  why=
  matches "$name" || return 1
  req=$(sed -n 's/^# test-requires: *//p' "$1" | head -1)
  req=${req%%  #*}
  if [ -n "$req" ] && [ "$all" -eq 0 ] && ! named "$name"; then
    [ "$changed" -eq 1 ] && [ "$req" = heavy ] && { changed_subjects "$name"; return $?; }
    return 2
  fi
  return 0
}

if [ "$one" -eq 1 ]; then
  key=${filters[0]} # <suite>, or <suite>:<k> for its part k
  name=${key%%:*}
  unset RUN_PART
  case $key in *:*) export RUN_PART=${key#*:} ;; esac
  f=$PWD/$name.test.sh
  # A suite may declare its arguments; `{repo}` is this repository's root. Without this
  # live-agent-auth ran with no $1, died in its own usage guard, and reported nothing.
  args=$(sed -n 's/^# test-args: *//p' "$f" | head -1)
  args=${args%%  #*}
  set --
  [ -n "$args" ] && set -- ${args//\{repo\}/$repo_root}
  # Never in the checkout: macOS's bash 3.2 puts a here-document in the current folder where a sandbox
  # closes /tmp, and chezmoi, which reads the whole checkout, stops when a file vanishes under it.
  mkdir "$RUN_SH_WORK/$key.cwd" && cd "$RUN_SH_WORK/$key.cwd" || exit 2
  "$f" "$@" </dev/null >"$RUN_SH_WORK/$key.out" 2>&1
  echo $? >"$RUN_SH_WORK/$key.rc"
  echo "$SECONDS $name" >"$RUN_SH_WORK/$key.secs"
  exit 0
fi

jobs=${RUN_JOBS:-}
if [ -z "$jobs" ]; then
  cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
  case "$cpus" in
    ''|*[!0-9]*) jobs=4 ;;
    *) jobs=$((cpus * 3 / 2)); [ "$jobs" -lt 2 ] && jobs=2 ;;
  esac
fi

# The suites' folders go in here, so never inside the checkout (see --run-one). What is checked is the folder
# that was made, by its real path, which also serves a suite that starts in a folder of its own.
made=$(mktemp -d "${TMPDIR:-/tmp}/run-sh.XXXXXX") && RUN_SH_WORK=$(CDPATH='' cd -P -- "$made" && pwd -P) || exit 2
up=$RUN_SH_WORK
while [ -n "$up" ]; do
  [ "$up" -ef .. ] && { rmdir "$RUN_SH_WORK"; echo "run.sh: TMPDIR must be outside this checkout: $TMPDIR" >&2; exit 2; }
  up=${up%/*}
done
case ${TMPDIR:-/} in /*) ;; *) TMPDIR=${RUN_SH_WORK%/*} ;; esac # the suites make folders of their own in it
export RUN_SH_WORK
trap 'rm -rf "$RUN_SH_WORK"; [ "$lock_owner" != 1 ] || rm -f "$lock.holder"' EXIT
trap 'exit 130' INT TERM

# The runner that took the lock says who it is: start time, checkout and arguments, one line
# with no tab or newline inside a field, written to a temporary file and renamed.
if [ "$lock_owner" = 1 ] && [ "$one" -eq 0 ]; then
  rec_args="$*"
  rec_args=${rec_args//$'\t'/ }; rec_args=${rec_args//$'\n'/ }
  rec_dir=${RUN_SH_START_DIR//$'\t'/ }; rec_dir=${rec_dir//$'\n'/ }
  { printf '%s\t%s\t%s\n' "$(date +%s)" "$rec_dir" "$rec_args" >"$lock.holder.$$" && mv "$lock.holder.$$" "$lock.holder"; } 2>/dev/null || rm -f "$lock.holder.$$"
fi

# The suites call jq many times, and a mise shim ahead of it on PATH costs about 90 ms a call
# even when mise is inactive. Link the first jq on PATH that is not a shim into a private
# directory and put that first; with none, or one that is too old, stop before any suite runs.
jq_floor=1.8.1
link_jq() {
  local rest=$PATH: dir cand tgt ver nums maj min pat
  while [ -n "$rest" ]; do
    dir=${rest%%:*}; rest=${rest#*:}
    case $dir in /*) ;; *) continue ;; esac
    cand=$dir/jq
    [ -d "$cand" ] && continue
    [ -x "$cand" ] || continue
    if [ -L "$cand" ]; then
      tgt=$(readlink "$cand") || continue
      [ "${tgt##*/}" = mise ] && continue
    fi
    ver=$("$cand" --version 2>/dev/null | head -n 1)
    if [[ $ver =~ ^jq-([0-9]+)\.([0-9]+)(\.([0-9]+))?(-.*)?$ ]]; then
      maj=${BASH_REMATCH[1]} min=${BASH_REMATCH[2]} pat=${BASH_REMATCH[4]:-0}
      if [ $((10#$maj)) -lt 1 ] || { [ $((10#$maj)) -eq 1 ] && { [ $((10#$min)) -lt 8 ] || { [ $((10#$min)) -eq 8 ] && [ $((10#$pat)) -lt 1 ]; }; }; }; then
        echo "run.sh: $cand is ${ver#jq-}, older than jq $jq_floor; the suites need $jq_floor or newer" >&2
        return 1
      fi
    else
      echo "run.sh: cannot read the version of $cand ('$ver'); the suites need jq $jq_floor or newer" >&2
      return 1
    fi
    mkdir -p "$RUN_SH_WORK/bin" && ln -s "$cand" "$RUN_SH_WORK/bin/jq" || { echo "run.sh: cannot link $cand into $RUN_SH_WORK/bin" >&2; return 1; }
    PATH=$RUN_SH_WORK/bin:$PATH
    return 0
  done
  echo "run.sh: no jq on PATH other than a mise shim; the suites need jq $jq_floor or newer" >&2
  return 1
}
link_jq || exit 2
export PATH

# part_keys <file> <name> sets keys, what --run-one gets for a suite: its name, or one key for each part (a
# last part that runs alone goes to serial instead). The report reads all of them from
# $RUN_SH_WORK/<name>.keys, so both agree even when a suite file changes meanwhile.
part_keys() {
  local n k
  keys=()
  n=$(sed -nE 's/^# test-parts: *([1-9][0-9]?)([[:space:]].*)?$/\1/p' "$1" | head -1)
  for ((k = 1; k <= ${n:-1}; k++)); do keys+=("$2:$k"); done
  [ "${n:-1}" -gt 1 ] || keys=("$2")
  printf '%s\n' "${keys[@]}" >"$RUN_SH_WORK/$2.keys" || exit 2 # a shorter list would hide the parts it lacks
  if [ "${n:-1}" -gt 1 ] && grep -qE '^# test-parts: *[0-9]+ +last-alone([[:space:]]|$)' "$1"; then
    serial+=("${keys[n - 1]}")
    unset "keys[n - 1]"
  fi
}

# The names become keys (<suite>:<k>), lines and files (<key>.<kind>) here, so no character in one may mean anything.
for f in ./*.test.sh; do
  [ -e "$f" ] || [ -L "$f" ] || continue
  name=${f#./}
  case ${name%.test.sh} in *[!A-Za-z0-9_-]*)
    printf 'run.sh: a suite name has only letters, digits, "_" and "-": %q\n' "$name" >&2; exit 2 ;;
  esac
done
sel_reason="git failed" # the safe state; compute_selection clears it only when it ran to the end
[ "$changed" -eq 0 ] || compute_selection
# A shell error in a loop (an expansion error, say) abandons the whole top-level command, not
# just the loop, and the script goes on with what it had. Each suite loop is therefore a group
# whose last command records that it ran to the end: a selection that stopped partway runs no
# suite, and a report that stopped partway gives no verdict.
slow=() parallel=() serial=() slow_rows="" dispatch_done=0
{ for f in ./*.test.sh; do
  select_suite "$f" || continue
  if grep -qE '^# test-serial([[:space:]]|$)' "$f" || { [ -n "$req" ] && [ "$req" != heavy ]; }; then
    serial+=("$name")
    continue
  fi
  part_keys "$f" "$name"
  if marker=$(grep -m1 -E '^# test-slow([[:space:]]|$)' "$f"); then
    # The marker's seconds are the first integer after it; none counts as 0.
    secs=$(printf '%s\n' "$marker" | sed -e 's/^# test-slow//' -e 's/^[^0-9]*//' -e 's/[^0-9].*//')
    slow_rows="$slow_rows$(printf "${secs:-0} %s\n" "${keys[@]}")
"
  else
    parallel+=("${keys[@]}")
  fi
done; dispatch_done=1; }
[ "$dispatch_done" = 1 ] || { echo "run.sh: selecting the suites failed; running none" >&2; exit 2; }
# The marked suites go longest first (seconds descending, ties by name).
if [ -n "$slow_rows" ]; then
  while read -r _ name; do slow+=("$name"); done < <(printf '%s' "$slow_rows" | LC_ALL=C sort -k1,1nr -k2,2)
fi
# An empty array expands as unbound under set -u in bash 3.2, so each is guarded.
[ $((${#slow[@]} + ${#parallel[@]})) -gt 0 ] && { [ ${#slow[@]} -eq 0 ] || printf '%s\0' "${slow[@]}"; [ ${#parallel[@]} -eq 0 ] || printf '%s\0' "${parallel[@]}"; } | xargs -0 -n1 -P "$jobs" "$self" --run-one
[ ${#serial[@]} -gt 0 ] && printf '%s\0' "${serial[@]}" | xargs -0 -n1 -P 1 "$self" --run-one

# count_lines sets p and fl, the passed and failed assertions in out.
count_lines() {
  p=$(printf '%s\n' "$out" | grep -cE '^[[:space:]]*(ok|PASS)([[:space:]]|:)')
  fl=$(printf '%s\n' "$out" | grep -cE '^[[:space:]]*(FAIL|not ok)([[:space:]]|:)')
}

# show_failures: each failure in out with up to 3 continuation lines (the suite's `| got:` detail).
show_failures() {
  printf '%s\n' "$out" | awk '
    /^[[:space:]]*(FAIL|not ok)/ { print; keep = 3; next }
    keep > 0 && /^[[:space:]]+[^[:space:]]/ && !/^[[:space:]]*(ok|PASS)([[:space:]]|:)/ { print; keep--; next }
    { keep = 0 }' | sed 's/^/          /'
}

# first_lines shows why the suite or part whose output is $1 asserted nothing: a guard says so in its first
# lines (`missing file under test: …`). Never a KEY=VALUE line, so no status value is echoed.
first_lines() {
  printf '%s\n' "$1" | grep -vE '^[[:space:]]*$|^[A-Za-z_][A-Za-z0-9_.-]*=' | head -n 3 | sed 's/^/          /'
}

# read_result sets out, rc, p and fl for the suite in name: its output, exit status and counts, or for a
# suite in parts all outputs in order and the first exit status that is not 0. odd then names the first
# part whose result cannot stand for its share, and silent holds that part's output if it asserted nothing.
read_result() {
  local key all_out= all_rc=0 k=0 n seen
  keys=() odd= silent=
  [ ! -f "$RUN_SH_WORK/$name.keys" ] || while IFS= read -r key; do keys+=("$key"); done <"$RUN_SH_WORK/$name.keys"
  [ ${#keys[@]} -gt 0 ] || keys=("$name")
  n=${#keys[@]}
  for key in "${keys[@]}"; do
    k=$((k + 1))
    rc=$(cat "$RUN_SH_WORK/$key.rc" 2>/dev/null)
    case $rc in
      ''|*[!0-9]*) out="run.sh: $name left no result"; rc=70 ;;
      *) out=$(<"$RUN_SH_WORK/$key.out") ;;
    esac
    count_lines
    [ "$n" -gt 1 ] || return 0
    seen=$(printf '%s\n' "$out" | sed -n 's/^sections: \([0-9][0-9]*\)$/\1/p' | tail -n 1)
    if [ -n "$odd" ]; then :
    elif [ $((p + fl)) -eq 0 ]; then odd="part $k of $n: no assertions, exit=$rc" silent=$out
    elif { [ "$rc" -eq 0 ] && [ "$fl" -gt 0 ]; } || { [ "$rc" -ne 0 ] && [ "$fl" -eq 0 ]; }; then odd="part $k of $n: $p/$((p + fl)) asserted but exit=$rc"
    elif [ "$rc" -eq 0 ] && [ "$seen" != "$n" ]; then odd="part $k of $n: it counted ${seen:-no} sections"
    fi
    all_out=$all_out${all_out:+$'\n'}$out
    [ "$all_rc" -ne 0 ] || all_rc=$rc
  done
  out=$all_out rc=$all_rc
  count_lines
  # parts stopped by the same guard say the same
  [ $((p + fl)) -gt 0 ] || out=$(printf '%s\n' "$out" | awk '!seen[$0]++')
}

suites=0 green=0 red=0 broken=0 skipped=0 report_done=0
declare -a problems=()

{ for f in ./*.test.sh; do
  select_suite "$f"
  case $? in
    1) continue ;;
    2)
      printf '  skip  %-28s needs: %s%s\n' "$name" "$req" "${why:+ $why}"
      skipped=$((skipped + 1))
      continue ;;
  esac

  read_result
  # The live-* suites deliberately report machine-readable status (`michael=DENIED`,
  # `AUTH=READY`) instead of prose, so they never emit an `ok`/`PASS` line. Counting
  # only the prose idiom reported them as "asserted nothing" — a false alarm on the
  # three suites whose output matters most. Fall back to the KEY=VALUE shape.
  idiom=prose
  if [ "$((p + fl))" -eq 0 ]; then
    # A probe that reports SKIPPED did not assert anything, so it is not counted.
    p=$(printf '%s\n' "$out" | grep -E '^[A-Za-z_][A-Za-z0-9_.-]*=[A-Za-z_]+$' | grep -vcE '=SKIPPED$|^failed_keys=')
    [ "$p" -gt 0 ] && idiom=kv
  fi
  tot=$((p + fl))
  suites=$((suites + 1))
  note=""
  [ -n "$req" ] && note="  [needs: $req${why:+; $why}]"

  # Exit status is the verdict; the counts only describe it. Disagreement means the
  # suite died partway or never asserted, and either way its total is not trustworthy.
  # The cross-check needs both signals, so it applies only to the prose idiom. A kv
  # suite encodes its failures in the VALUES (`michael=READABLE`) and its exit status
  # is the count of them, so "non-zero with no FAIL line" is its normal way to fail,
  # not an inconsistency.
  if [ -n "$odd" ] && [ "$tot" -gt 0 ]; then
    printf '  ????  %-28s %s/%s asserted but %s — INCONSISTENT%s\n' "$name" "$p" "$tot" "$odd" "$note"
    [ -z "$silent" ] || grep -qE '^[[:space:]]*INCONCLUSIVE:' <<< "$silent" || first_lines "$silent"
    show_failures
    show_inconclusive
    problems+=("$name (inconsistent: $odd)")
    broken=$((broken + 1))
  elif [ "$idiom" = prose ] && { { [ "$rc" -eq 0 ] && [ "$fl" -gt 0 ]; } || { [ "$rc" -ne 0 ] && [ "$fl" -eq 0 ] && [ "$tot" -gt 0 ]; }; }; then
    printf '  ????  %-28s %s/%s asserted but exit=%s — INCONSISTENT%s\n' "$name" "$p" "$tot" "$rc" "$note"
    show_inconclusive
    problems+=("$name (inconsistent: exit=$rc, $fl failed assertions)")
    broken=$((broken + 1))
  elif [ "$tot" -eq 0 ]; then
    printf '  ????  %-28s no assertions, exit=%s%s\n' "$name" "$rc" "$note"
    if grep -qE '^[[:space:]]*INCONCLUSIVE:' <<< "$out"; then
      show_inconclusive
    else
      first_lines "$out"
    fi
    problems+=("$name (asserted nothing)")
    broken=$((broken + 1))
  elif [ "$rc" -eq 0 ]; then
    printf '  ok    %-28s %s/%s%s\n' "$name" "$p" "$tot" "$note"
    green=$((green + p))
  else
    printf '  FAIL  %-28s %s/%s (exit=%s)%s\n' "$name" "$p" "$tot" "$rc" "$note"
    if [ "$idiom" = kv ]; then
      # A kv suite closes with failed_keys=<key>,<key> when it fails. That line is shown, and only when
      # it is made of key characters; no other line is echoed except INCONCLUSIVE: ones (below), so no
      # status value leaks.
      printf '%s\n' "$out" | grep -E '^failed_keys=[A-Za-z0-9_.,-]+$' | tail -n 1 | sed 's/^/          /'
      # A suite that could not measure one probe says so on INCONCLUSIVE: lines, which carry a
      # reason and a command, never a status value; a run that exits on that alone has no failed_keys.
      show_inconclusive
      problems+=("$name (exit=$rc)")
    else
      show_failures
      problems+=("$name ($fl failed)")
    fi
    red=$((red + p))
  fi
done; report_done=1; }
[ "$report_done" = 1 ] || { echo "run.sh: the report stopped partway; no verdict" >&2; exit 2; }

echo
printf '%s suites run' "$suites"
[ "$skipped" -gt 0 ] && printf ', %s skipped (see the needs: lines)' "$skipped"
printf '\n'
cat "$RUN_SH_WORK"/*.secs 2>/dev/null | LC_ALL=C sort -k1,1nr -k2,2 | awk '!seen[$2]++' | head -n 3 |
  awk '{ printf "%s%s %s s", (NR == 1 ? "slowest: " : ", "), $2, $1 } END { if (NR) print "" }'

if [ ${#problems[@]} -gt 0 ]; then
  echo "NOT OK:"
  printf '  - %s\n' "${problems[@]}"
  exit 1
fi
[ "$suites" -eq 0 ] && { echo "no suites matched"; exit 2; }
printf 'all %s suites passed (%s assertions) in %s s, ended %s\n' "$suites" "$green" "$SECONDS" "$(date +%H:%M:%S)"
