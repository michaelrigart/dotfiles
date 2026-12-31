#!/usr/bin/env bash
# test-slow  # 48 s on 2026-12-31
# Tests for dot_local/bin/executable_mandate, the command that starts and ends an autonomous
# run's mandate marker (<git directory>/mandate.json; spec 2026-12-01-autonomous-runs-design,
# "The stop-guard" and entry 4 of "Decisions made without you"; plan
# 2026-12-01-autonomous-runs-increment-2, Task 1).
#
# Bugs caught: a start on a spec that is not committed, not signed or has no mandate section;
# a session bound from anything but a well-formed CLAUDE_CODE_SESSION_ID; an `end` that a corrupt
# marker can refuse; a path or reason with quotes that reaches the marker as invalid JSON; a
# marker that reaches the working tree or the index; a checkout found through git's own discovery
# (an inherited GIT_DIR, GIT_WORK_TREE or GIT_INDEX_FILE) instead of the stop-guard's walk; a git
# directory inside the working tree; a walk that finds a directory git does not accept as a
# checkout; a dangling link at the marker path.
#
#   ./tests/mandate.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
CMD="$SRC/dot_local/bin/executable_mandate"
[ -f "$CMD" ] || { echo "missing script under test: $CMD" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "missing tool: jq" >&2; exit 2; }
command -v git >/dev/null 2>&1 || { echo "missing tool: git" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2 (want: $3)"; fi; }
has() { case $2 in *"$3"*) _pass "$1" ;; *) _fail "$1" "$2 (want it to contain: $3)" ;; esac; }
hasnt() { case $2 in *"$3"*) _fail "$1" "$2 (must not contain: $3)" ;; *) _pass "$1" ;; esac; }
matches() { if printf '%s' "$2" | grep -Eq "$3"; then _pass "$1"; else _fail "$1" "$2 (want match: $3)"; fi; }

die() { echo "mandate.test.sh: $1" >&2; exit 2; }
need_dir() { { [ -n "${1:-}" ] && [ -d "$1" ]; } || die "$2: empty or missing directory"; }
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/mandate.XXXXXX") || die "mktemp -d failed"
need_dir "$ROOT" "scratch root"
ROOT=$(cd -P "$ROOT" && pwd -P) || die "cannot resolve the scratch root"
need_dir "$ROOT" "scratch root"
trap 'chmod -R u+w "$ROOT" 2>/dev/null; rm -rf "$ROOT"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset $(git rev-parse --local-env-vars) GIT_CEILING_DIRECTORIES GIT_DEFAULT_HASH
d=$ROOT
while [ "$d" != / ]; do
  [ ! -e "$d/.git" ] || die "the scratch root lies inside a checkout: $d"
  d=$(dirname "$d")
done
UUID=3f2b8c1e-5d4a-4b6c-9e7f-0a1b2c3d4e5f
UUID2=0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
SID=$UUID

# M <dir> <args...>: the command in <dir>, with CLAUDE_CODE_SESSION_ID exactly as $SID says
# (unset when $SID is unset) and the assignments in MENV, which one call consumes. Sets OUT, ERR
# and RC.
MENV=()
# QUEUE_DIR is always set, to an empty folder unless a case overrides it: `end` never reads the vault.
QD=$ROOT/queue-empty; mkdir -p "$QD"
M() {
  local d=$1; shift
  need_dir "$d" "M"
  local envargs=(-u CLAUDE_CODE_SESSION_ID "QUEUE_DIR=$QD")
  [ "${SID+x}" ] && envargs=("CLAUDE_CODE_SESSION_ID=$SID" "QUEUE_DIR=$QD")
  ( cd "$d" && env "${envargs[@]}" ${MENV[@]+"${MENV[@]}"} bash "$CMD" "$@" ) >"$ROOT/out" 2>"$ROOT/err"
  RC=$?; OUT=$(<"$ROOT/out"); ERR=$(<"$ROOT/err"); MENV=()
}

R=""
gitc() { need_dir "$R" "gitc"; git -C "$R" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com "$@"; }
barerepo() {
  R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
  need_dir "$R" "barerepo"
  R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
  git -C "$R" init -q && gitc commit -q --allow-empty -m init
}
good_spec() { printf '# T\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n\nbody\n'; }
# commit_spec <path>: stdin becomes the file, committed
commit_spec() {
  need_dir "$R" "commit_spec"
  mkdir -p "$(dirname "$R/$1")"; cat >"$R/$1"
  gitc add -- "$1" && gitc commit -q -m "add $1"
}
MK() { need_dir "$R" "MK"; printf '%s/.git/mandate.json' "$R"; }
field() { jq -r "$1" "$(MK)"; }
nomarker() { if [ ! -e "$(MK)" ]; then _pass "$1"; else _fail "$1" "a marker exists"; fi; }
set_marker() { need_dir "$R" "set_marker"; printf '%s' "$1" >"$(MK)"; }

echo "== start refusals"
barerepo
good_spec >"$R/s.md"
M "$R" start s.md
is "M1 an untracked spec: exit 1" "$RC" 1
has "M1 says is not committed" "$ERR" "is not committed"
has "M1 the refusal starts mandate: " "$ERR" "mandate: "
nomarker "M1 no marker"

barerepo
good_spec >"$R/real.md"
ln -s real.md "$R/link.md"; gitc add -- link.md && gitc commit -q -m link
M "$R" start link.md
is "M1a a committed symlink: exit 1" "$RC" 1
has "M1a says is not a regular file" "$ERR" "is not a regular file"
nomarker "M1a no marker"

barerepo
good_spec | commit_spec s.md
echo "more" >>"$R/s.md"
M "$R" start s.md
is "M2 an unstaged change: exit 1" "$RC" 1
has "M2 unstaged: is not committed" "$ERR" "is not committed"
gitc add -- s.md
M "$R" start s.md
is "M2 a staged change: exit 1" "$RC" 1
has "M2 staged: is not committed" "$ERR" "is not committed"
nomarker "M2 no marker"

barerepo
{ good_spec | grep -v '^## Mandate'; printf '\n### Mandate\n'; } | commit_spec h3.md
{ good_spec | grep -v '^## Mandate'; printf '\n## Mandate notes\n'; } | commit_spec notes.md
for f in h3.md notes.md; do
  M "$R" start "$f"
  is "M3 $f: exit 1" "$RC" 1
  has "M3 $f: has no ## Mandate section" "$ERR" "has no ## Mandate section"
done
nomarker "M3 no marker"

barerepo
printf '# T\n\n## Mandate\n\nbody\n' | commit_spec nosign.md
M "$R" start nosign.md
is "M4 no sign-off line: exit 1" "$RC" 1
has "M4 has no **Sign-off:** line" "$ERR" 'has no **Sign-off:** line'
nomarker "M4 no marker"

barerepo
i=0
for line in '**Sign-off:** pending' '**Sign-off:**   Pending until review' '**Sign-off:**' '**Sign-off:** PENDING'; do
  i=$((i + 1))
  printf '# T\n\n%s\n\n## Mandate\n' "$line" | commit_spec "p$i.md"
  M "$R" start "p$i.md"
  is "M5 [$line]: exit 1" "$RC" 1
  has "M5 [$line]: is not signed" "$ERR" "is not signed"
done
nomarker "M5 no marker"

echo "== start"
barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
is "M6 a good spec: exit 0" "$RC" 0
commit=$(git -C "$R" log -1 --format=%H -- docs/s.md)
is "M6 stdout" "$OUT" "mandate: active for docs/s.md at $commit, holding session $UUID"
matches "M6 the commit is 40 hex" "$commit" '^[0-9a-f]{40}$'
is "M6 exactly the keys" "$(jq -c 'keys' "$(MK)")" '["commit","session_id","spec","started","state","version"]'
is "M6 session_id" "$(field .session_id)" "$UUID"
is "M6 state" "$(field .state)" active
is "M6 version" "$(field .version)" 1
is "M6 spec" "$(field .spec)" docs/s.md
is "M6 commit" "$(field .commit)" "$commit"
matches "M6 started is UTC ISO-8601" "$(field .started)" '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
is "M6 no temporary file left" "$(ls -A "$R/.git" | grep '^mandate')" mandate.json

for v in unset empty bad; do
  case $v in unset) unset SID ;; empty) SID= ;; bad) SID="not an id!" ;; esac
  M "$R" start docs/s.md
  is "M6a [$v] exit 0" "$RC" 0
  is "M6a [$v] session_id is empty" "$(field .session_id)" ""
  matches "M6a [$v] stdout ends holding no session" "$OUT" ', holding no session$'
  has "M6a [$v] stderr says the guard holds nobody" "$ERR" "the stop-guard holds nobody"
  is "M6a [$v] state still active" "$(field .state)" active
done
for v in abc1234 "$(printf 'a%.0s' $(seq 1 65))" "3f2b8c1e-5d4a-4b6c-9e7f-0a1b2c3d4e5g"; do
  SID=$v; M "$R" start docs/s.md
  is "M6a [${v:0:12}…] session_id is empty" "$(field .session_id)" ""
done
SID=$UUID

barerepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/sub/deep"
M "$R/sub/deep" start ../../docs/s.md
is "M7 relative from a subdirectory: exit 0" "$RC" 0
is "M7 the marker is in the root" "$(field .spec)" docs/s.md
is "M7 nothing in the subdirectory" "$(ls -A "$R/sub/deep")" ""
M "$R/sub/deep" status
is "M7 status from the subdirectory" "$OUT" "active docs/s.md since $(field .started)"
rm -f "$(MK)"
M "$R/sub" start "$R/docs/s.md"
is "M7 absolute path: exit 0" "$RC" 0
is "M7 absolute: spec is root-relative" "$(field .spec)" docs/s.md

M "$R" start docs/s.md
set_marker "$(jq -c '.started = "2000-01-01T00:00:00Z"' "$(MK)")"
before=$(field .started)
SID=$UUID2; M "$R" start docs/s.md
is "M8 start again: exit 0" "$RC" 0
is "M8 still active" "$(field .state)" active
is "M8 the new session is held" "$(field .session_id)" "$UUID2"
[[ "$(field .started)" > "$before" ]] && _pass "M8 a restart takes a new start time" || _fail "M8 a restart takes a new start time" "$(field .started) vs $before"
SID=$UUID

good_spec | commit_spec docs/other.md
snap=$(cat "$(MK)")
M "$R" start docs/other.md
is "M9 a second spec while one is active: exit 1" "$RC" 1
has "M9 names the active spec" "$ERR" "a mandate is active for docs/s.md"
is "M9 marker unchanged" "$(cat "$(MK)")" "$snap"

echo "== end"
barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
kept=$(jq -c '[.spec, .commit, .started]' "$(MK)")
M "$R" end pr https://example.com/pr/1
is "M10 end pr: exit 0" "$RC" 0
is "M10 stdout" "$OUT" "mandate: ended pr"
is "M10 state" "$(field .state)" ended
is "M10 outcome" "$(jq -c .outcome "$(MK)")" '{"kind":"pr","detail":"https://example.com/pr/1"}'
matches "M10 ended is UTC" "$(field .ended)" '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
is "M10 spec kept" "$(field .spec)" docs/s.md
is "M10 commit kept" "$(field .commit)" "$(git -C "$R" log -1 --format=%H -- docs/s.md)"
is "M10 spec, commit and started kept" "$(jq -c '[.spec, .commit, .started]' "$(MK)")" "$kept"
is "M10 session_id kept" "$(field .session_id)" "$UUID"

M "$R" start docs/s.md
M "$R" end blocked "waiting for review"$'\n'
is "M11 a reason is kept byte for byte, a final newline included" \
  "$(jq -c .outcome.detail "$(MK)")" '"waiting for review\n"'

i=0
while IFS='|' read -r kind detail; do
  i=$((i + 1))
  M "$R" start docs/s.md
  if [ "$kind" = paused ]; then M "$R" end paused; else M "$R" end "$kind" $detail; fi
  is "M11 $kind: exit 0" "$RC" 0
  is "M11 $kind: stdout" "$OUT" "mandate: ended $kind"
  is "M11 $kind: kind" "$(field .outcome.kind)" "$kind"
  is "M11 $kind: detail" "$(field .outcome.detail)" "$detail"
done <<'EOF'
no-pr|the restart did not converge
blocked|all left is parked
paused|
EOF

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
snap=$(cat "$(MK)")
usage_case() {
  local label=$1; shift
  M "$R" "$@"
  is "M12 $label: exit 2" "$RC" 2
  has "M12 $label: usage line" "$ERR" "usage"
  is "M12 $label: marker unchanged" "$(cat "$(MK)")" "$snap"
}
usage_case "end pr without url" end pr
usage_case "end pr ftp" end pr ftp://x
usage_case "end pr with two words" end pr https://example.com extra
usage_case "end no-pr without reason" end no-pr
usage_case "end no-pr with a blank reason" end no-pr ""
usage_case "end paused extra" end paused extra
usage_case "end alone" end
usage_case "end bogus" end bogus x
usage_case "no arguments"
usage_case "start without path" start
usage_case "start a b" start a b
usage_case "status extra" status extra
usage_case "unknown command" frob

barerepo
M "$R" end paused
is "M13 no marker: exit 1" "$RC" 1
has "M13 no marker: says so" "$ERR" "no mandate here"
nomarker "M13 no marker is written"
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
M "$R" end paused
is "M13 first end: exit 0" "$RC" 0
snap=$(cat "$(MK)")
M "$R" end paused
is "M13 second end: exit 0" "$RC" 0
is "M13 second end: already ended" "$OUT" "mandate: already ended"
M "$R" end blocked other reason
is "M13 end of another kind: already ended" "$OUT" "mandate: already ended"
is "M13 first outcome kept, file unchanged" "$(cat "$(MK)")" "$snap"
is "M13 first outcome kept" "$(field .outcome.kind)" paused

echo "== a corrupt marker"
barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
valid_active=$(cat "$(MK)")
cases=(
  "not json"
  '{"state":"active"}'
  "$(printf '%s' "$valid_active" | jq -c '.version = 2')"
  '{"version":1,"state":"ended","spec":"s","commit":"c","started":"t","session_id":""}'
  '{"version":1,"state":"ended","spec":"s","commit":"c","started":"t","session_id":"","ended":"t","outcome":{"kind":"bogus","detail":""}}'
  "$(printf '%s' "$valid_active" | jq -c '.session_id = 7')"
  ''
)
n=0
for body in "${cases[@]}"; do
  n=$((n + 1))
  set_marker "$body"
  M "$R" status
  is "M14.$n status: exit 1" "$RC" 1
  is "M14.$n status: corrupt <path>" "$OUT" "corrupt $(MK)"
  M "$R" end blocked x
  is "M14.$n end: exit 0" "$RC" 0
  is "M14.$n end: stdout" "$OUT" "mandate: ended blocked"
  is "M14.$n marker is a valid ended one" \
    "$(jq -c '[.version, .state, .outcome, .spec, .commit, .started, .session_id, (.ended | type)]' "$(MK)")" \
    '[1,"ended",{"kind":"blocked","detail":"x"},"","","","","string"]'
  M "$R" status
  is "M14.$n status afterwards: exit 0" "$RC" 0
  matches "M14.$n status afterwards" "$OUT" '^ended blocked x at [0-9]{4}-'
done

echo "== status and restart"
barerepo
good_spec | commit_spec docs/s.md
M "$R" status
is "M15 none: exit 0" "$RC" 0
is "M15 none" "$OUT" none
M "$R" start docs/s.md
M "$R" status
is "M15 active: exit 0" "$RC" 0
is "M15 active" "$OUT" "active docs/s.md since $(field .started)"
M "$R" end paused
M "$R" status
is "M15 ended paused: exit 0" "$RC" 0
is "M15 ended paused" "$OUT" "ended paused  at $(field .ended)"
M "$R" start docs/s.md
is "M15 start after ended: exit 0" "$RC" 0
is "M15 start after ended: active" "$(field .state)" active
M "$R" end no-pr "reason one"
M "$R" status
is "M15 ended no-pr" "$OUT" "ended no-pr reason one at $(field .ended)"
set_marker "not json"
M "$R" start docs/s.md
is "M15 start after corrupt: exit 0" "$RC" 0
is "M15 start after corrupt: active" "$(field .state)" active

echo "== the committed blob"
barerepo
printf '# T\n\n**Sign-off:** pending\n' | commit_spec s.md
gitc update-index --assume-unchanged s.md
good_spec >"$R/s.md"
M "$R" start s.md
is "M18 a working tree that differs from HEAD, hidden from git: exit 1" "$RC" 1
has "M18 the committed blob is read" "$ERR" "has no ## Mandate section"
nomarker "M18 no marker"
barerepo
printf '# T\n\n**Sign-off:** pending\n\n## Mandate\n' | commit_spec s.md
gitc update-index --assume-unchanged s.md
good_spec >"$R/s.md"
M "$R" start s.md
is "M18 a signed working copy over a pending commit: exit 1" "$RC" 1
has "M18 the committed sign-off is read" "$ERR" "is not signed"
nomarker "M18 no marker for the pending commit"

echo "== the spec path reaches git byte for byte, and its commit must be found"
barerepo
good_spec | commit_spec spec.md
NLNAME=$'spec.md\n'
printf '# T\n\n**Sign-off:** pending\n\n## Mandate\n' >"$R/$NLNAME"
gitc add -- "$NLNAME" && gitc commit -q -m "add a file named spec.md and a newline" || die "cannot commit the newline-named file"
[ "$(git -C "$R" ls-tree --name-only -z HEAD | tr '\0' '|')" = "spec.md|spec.md
|" ] || die "the fixture does not hold both spec.md and spec.md plus a newline"
M "$R" start "$NLNAME"
is "M45 start on a name with a trailing newline: exit 1" "$RC" 1
is "M45 it is refused for its control character" "$ERR" "mandate: the spec path holds a control character"
nomarker "M45 no marker"
M "$R" start spec.md
is "M45 start spec.md still succeeds: exit 0" "$RC" 0
is "M45 and records spec.md" "$(field .spec)" spec.md

barerepo
good_spec | commit_spec docs/s.md
REALGIT=$(command -v git)
mkdir -p "$ROOT/gitwrap"
printf '#!/bin/sh\nfor a; do\n  if [ "$a" = log ]; then\n    case ${WRAP_LOG:-fail} in empty) exit 0 ;; garbage) echo not-a-commit-id; exit 0 ;; long) echo %s; exit 0 ;; lazy) [ "${GIT_NO_LAZY_FETCH:-}" = 1 ] || exit 1 ;; *) exit 1 ;; esac\n  fi\ndone\nexec "%s" "$@"\n' "$(printf 'a%.0s' $(seq 1 41))" "$REALGIT" >"$ROOT/gitwrap/git"
chmod 755 "$ROOT/gitwrap/git"
MENV=(PATH="$ROOT/gitwrap:$PATH"); M "$R" start docs/s.md
is "M46 a failed lookup of the spec's commit: exit 1" "$RC" 1
has "M46 it is refused as not committed" "$ERR" "docs/s.md is not committed"
nomarker "M46 no marker"
for w in empty garbage long; do
  MENV=(PATH="$ROOT/gitwrap:$PATH" WRAP_LOG=$w); M "$R" start docs/s.md
  is "M46 a commit lookup that exits 0 and prints [$w]: exit 1" "$RC" 1
  has "M46 [$w]: refused as not committed" "$ERR" "docs/s.md is not committed"
  nomarker "M46 [$w]: no marker"
done
MENV=(PATH="$ROOT/gitwrap:$PATH" WRAP_LOG=lazy); M "$R" start docs/s.md
is "M46 git is run with lazy fetching off (the lookup only answers then): exit 0" "$RC" 0
M "$R" end paused
M "$R" start docs/s.md
is "M46 control: without the wrapper the same start succeeds" "$RC" 0

echo "== a path that holds a control character is not supported"
PAIR=$(mktemp -d "$ROOT/pair.XXXXXX") || die "mktemp -d failed"
need_dir "$PAIR" "sibling checkouts"
PAIR=$(cd -P "$PAIR" && pwd -P) || die "cannot resolve $PAIR"
L1="$PAIR/line"; L2="$PAIR/line"$'\n'
for d in "$L1" "$L2"; do
  mkdir "$d" && git init -q "$d" || die "cannot make the checkout $d"
  good_spec >"$d/s.md"
  git -C "$d" add -- s.md && git -C "$d" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com commit -q -m spec || die "cannot commit in $d"
done
M "$L1" start s.md
[ "$RC" = 0 ] || die "the fixture start failed: $ERR"
before=$(cat "$L1/.git/mandate.json")
for c in "status" "end paused" "start s.md"; do
  M "$L2" $c
  is "M47 from a checkout whose name is line plus a newline [$c]: exit 1" "$RC" 1
  is "M47 [$c]: not in a git checkout" "$ERR" "mandate: not in a git checkout"
  is "M47 [$c]: no stdout" "$OUT" ""
done
is "M47 the sibling's marker bytes are unchanged" "$(cat "$L1/.git/mandate.json")" "$before"
is "M47 nothing is written in the newline-named checkout's git directory" "$(ls "$L2/.git" | grep -c '^mandate')" 0

barerepo
good_spec | commit_spec docs/s.md
jq -n --arg spec $'docs/s.md\n' '{version:1,state:"active",spec:$spec,commit:"c",started:"t",session_id:""}' >"$(MK)"
snap=$(cat "$(MK)")
M "$R" start docs/s.md
is "M48 an active marker whose spec is docs/s.md plus a newline: start docs/s.md exit 1" "$RC" 1
has "M48 it is refused as another mandate" "$ERR" "a mandate is active for docs/s.md"
has "M48 end it first" "$ERR" "end it first"
is "M48 the marker is unchanged" "$(cat "$(MK)")" "$snap"

echo "== a committed spec that is not text, and a SHA-256 repository"
barerepo
printf '# T\n\n**Sign-off:** Michael, 2026-12-01\n\n## Man\000date\n\nbody\n' | commit_spec docs/n.md
is "M49 the committed blob holds one NUL byte" "$(git -C "$R" show HEAD:docs/n.md | LC_ALL=C tr -cd '\000' | wc -c | tr -d ' ')" 1
M "$R" start docs/n.md
is "M49 a spec with a NUL inside its ## Mandate heading: exit 1" "$RC" 1
is "M49 it is refused as not a text file" "$ERR" "mandate: docs/n.md is not a text file"
nomarker "M49 no marker"
barerepo
good_spec | commit_spec docs/g.md
M "$R" start docs/g.md
is "M49 control: the good spec without the NUL starts" "$RC" 0

R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
need_dir "$R" "sha256 repository"
R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
if git init -q --object-format=sha256 "$R" >/dev/null 2>&1; then
  gitc commit -q --allow-empty -m init
  good_spec | commit_spec docs/s.md
  M "$R" start docs/s.md
  is "M50 a SHA-256 repository, a good committed spec: exit 0" "$RC" 0
  matches "M50 the marker's commit is a 64-character id" "$(field .commit)" '^[0-9a-f]{64}$'
  is "M50 and it is the spec's commit" "$(field .commit)" "$(git -C "$R" log -1 --format=%H -- docs/s.md)"
else
  echo "  SKIP: M50 this git cannot create a SHA-256 repository"
fi

echo "== start writes nothing but its marker, and reads any bytes"
idx_state() { printf '%s %s\n' "$(stat -f '%i %m' "$1")" "$(shasum "$1" | cut -d' ' -f1)"; }
barerepo
good_spec | commit_spec docs/s.md
touch -t 202001010000 "$R/docs/s.md"
IDX="$R/.git/index"
before=$(idx_state "$IDX")
M "$R" start docs/s.md
is "M51 a committed spec with a stale stat, start: exit 0" "$RC" 0
is "M51 the index's inode, mtime and checksum are unchanged" "$(idx_state "$IDX")" "$before"
M "$R" end paused
printf 'more\n' >>"$R/docs/s.md"
M "$R" start docs/s.md
is "M51 a modified spec is still refused: exit 1" "$RC" 1
has "M51 as not committed" "$ERR" "docs/s.md is not committed"
barerepo
good_spec | commit_spec docs/s.md
WT="$R-idxwt"
if gitc worktree add -q "$WT" -b wtidx >/dev/null 2>&1; then
  WTG="$R/.git/worktrees/$(basename "$WT")"
  [ -f "$WTG/index" ] || die "the linked worktree has no index at $WTG/index"
  touch -t 202001010000 "$WT/docs/s.md"
  before=$(idx_state "$WTG/index")
  M "$WT" start docs/s.md
  is "M51 in a linked worktree, start: exit 0" "$RC" 0
  is "M51 the worktree's index is unchanged" "$(idx_state "$WTG/index")" "$before"
else
  _fail "M51 a linked worktree" "git worktree add failed"
fi

bytes_case() { # <label> <expected exit> <expected stderr fragment> <printf format>
  barerepo
  printf "$4" | commit_spec docs/s.md
  MENV=(LC_ALL=en_US.UTF-8); M "$R" start docs/s.md
  is "M52 $1: exit $2" "$RC" "$2"
  case $3 in "") is "M52 $1: no stderr" "$ERR" "" ;; *) has "M52 $1: $3" "$ERR" "$3" ;; esac
  hasnt "M52 $1: no sed: line" "$ERR" "sed:"
}
bytes_case "a Latin-1 byte in the sign-off line" 0 "" '# T\n\n**Sign-off:** Mich\353l, 2026-12-01\n\n## Mandate\n'
bytes_case "a 0xff byte in the title" 0 "" '# T\377\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n'
bytes_case "a 0xff byte in the title and a pending sign-off" 1 "is not signed" '# T\377\n\n**Sign-off:** pending\n\n## Mandate\n'

barerepo
R1=$R
good_spec | commit_spec docs/s.md
barerepo
R2=$R
good_spec | commit_spec docs/s.md
R=$R1
M "$R1" start "$R2/docs/s.md"
is "M53 a spec in another repository: exit 1" "$RC" 1
is "M53 its own refusal" "$ERR" "mandate: $R2/docs/s.md lies outside this checkout; a run whose spec lives in another repository has no stop-guard"
[ ! -e "$R1/.git/mandate.json" ] && [ ! -e "$R2/.git/mandate.json" ] && _pass "M53 no marker in either repository" || _fail "M53 no marker in either repository" present

echo "== a failed write"
write_failed() {
  is "$1: exit 1" "$RC" 1
  is "$1: one stderr line" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" 1
  matches "$1: it says cannot write" "$ERR" '^mandate: cannot write'
  is "$1: no success line" "$OUT" ""
}
barerepo
good_spec | commit_spec docs/s.md
WT="$R-wt"
if gitc worktree add -q "$WT" -b wt1 >/dev/null 2>&1; then
  WTG="$R/.git/worktrees/$(basename "$WT")"
  [ -d "$WTG" ] || die "the linked worktree's git directory is not $WTG"
  chmod 555 "$WTG"
  M "$WT" start docs/s.md
  chmod 755 "$WTG"
  write_failed "M19 start with the worktree's git directory read-only"
  [ ! -e "$WTG/mandate.json" ] && _pass "M19 start: no marker in the git directory" || _fail "M19 start: no marker in the git directory" present
  M "$WT" start docs/s.md
  is "M19 start once it is writable: exit 0" "$RC" 0
  chmod 555 "$WTG"
  M "$WT" end paused
  chmod 755 "$WTG"
  write_failed "M19 end with the worktree's git directory read-only"
  M "$WT" status
  is "M19 the marker is still active" "$OUT" "active docs/s.md since $(jq -r .started "$WTG/mandate.json")"
else
  _fail "M19 a linked worktree" "git worktree add failed"
fi

echo "== quoting"
barerepo
good_spec | commit_spec "docs/a \"quoted\" dir/it's spec.md"
M "$R" start "docs/a \"quoted\" dir/it's spec.md"
is "M16 quoted path: exit 0" "$RC" 0
jq -e . "$(MK)" >/dev/null 2>&1 && _pass "M16 the marker parses" || _fail "M16 the marker parses" "not JSON"
is "M16 spec byte for byte" "$(field .spec)" "docs/a \"quoted\" dir/it's spec.md"
reason='a "b" \ c'"'"'s'
M "$R" end no-pr "$reason"
is "M16 end: exit 0" "$RC" 0
is "M16 detail byte for byte" "$(field .outcome.detail)" "$reason"

echo "== the marker lies in the git directory"
STAGED=""
staged() { # <dir>: STAGED holds the staged paths; non-zero when git add -A or the cached diff failed
  local rc=0
  git -C "$1" add -A >/dev/null 2>&1 || rc=1
  STAGED=$(git -C "$1" diff --cached --name-only 2>/dev/null) || rc=1
  git -C "$1" reset -q >/dev/null 2>&1
  return $rc
}
clean_tree() { # <label> <dir>: git sees nothing, stages nothing, and no .superpowers exists
  local st
  st=$(git -C "$2" status --porcelain 2>&1)
  is "$1: git status --porcelain is empty" "$st" ""
  [ ! -e "$2/.superpowers" ] && _pass "$1: no .superpowers" || _fail "$1: no .superpowers" present
  if staged "$2"; then is "$1: git add -A stages nothing" "$STAGED" ""
  else _fail "$1: git add -A stages nothing" "git add -A or the cached diff failed"; fi
}

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
is "M20 start: exit 0" "$RC" 0
is "M20 start: no stderr" "$ERR" ""
[ -f "$R/.git/mandate.json" ] && _pass "M20 the marker is in the git directory" || _fail "M20 the marker is in the git directory" absent
clean_tree "M20 after start" "$R"
is "M20 the working tree holds only .git and docs" "$(ls -A "$R" | tr '\n' ' ')" ".git docs "
M "$R" end paused
is "M20 end: exit 0" "$RC" 0
is "M20 end: no stderr" "$ERR" ""
clean_tree "M20 after end" "$R"
is "M20 the working tree still holds only .git and docs" "$(ls -A "$R" | tr '\n' ' ')" ".git docs "

barerepo
good_spec | commit_spec docs/s.md
MAIN=$R
WT="$MAIN-wt"
if gitc worktree add -q "$WT" -b wt1 >/dev/null 2>&1; then
  WTG="$MAIN/.git/worktrees/$(basename "$WT")"
  [ -d "$WTG" ] || die "the linked worktree's git directory is not $WTG"
  M "$WT" start docs/s.md
  is "M23 a linked worktree, start: exit 0" "$RC" 0
  [ -f "$WTG/mandate.json" ] && _pass "M23 the marker is in the worktree's own git directory" || _fail "M23 the marker is in the worktree's own git directory" absent
  [ ! -e "$MAIN/.git/mandate.json" ] && _pass "M23 the main checkout has no marker" || _fail "M23 the main checkout has no marker" present
  clean_tree "M23 the worktree after start" "$WT"
  M "$MAIN" status
  is "M23 the main checkout's status is none" "$OUT" none
  good_spec | commit_spec docs/other.md
  M "$MAIN" start docs/other.md
  is "M23 a start in the main checkout on another spec: exit 0" "$RC" 0
  is "M23 the main checkout's marker" "$(jq -r .spec "$MAIN/.git/mandate.json")" docs/other.md
  is "M23 the worktree's marker is untouched" "$(jq -r .spec "$WTG/mandate.json")" docs/s.md
  M "$WT" end paused
  is "M23 end in the worktree: exit 0" "$RC" 0
  is "M23 the worktree's marker is ended" "$(jq -r .state "$WTG/mandate.json")" ended
  is "M23 the main checkout's marker is still active" "$(jq -r .state "$MAIN/.git/mandate.json")" active
  clean_tree "M23 the worktree after end" "$WT"
else
  _fail "M23 a linked worktree" "git worktree add failed"
fi

barerepo
OTHER=$R
barerepo
good_spec | commit_spec docs/s.md
foreign() { MENV=(GIT_DIR="$OTHER/.git" GIT_WORK_TREE="$OTHER" GIT_INDEX_FILE="$OTHER/.git/index"); }
foreign; M "$R" start docs/s.md
is "M31 GIT_DIR and GIT_WORK_TREE of another repository, start: exit 0" "$RC" 0
[ -f "$R/.git/mandate.json" ] && _pass "M31 the marker is in the current directory's checkout" || _fail "M31 the marker is in the current directory's checkout" absent
is "M31 the other repository gets no marker" "$(ls -A "$OTHER/.git" | grep -c '^mandate')" 0
foreign; M "$R" status
is "M31 status acts on the current directory's checkout" "$OUT" "active docs/s.md since $(field .started)"
foreign; M "$R" end paused
is "M31 end: exit 0" "$RC" 0
is "M31 end acts on the current directory's checkout" "$(field .state)" ended
is "M31 the other repository still has no marker" "$(ls -A "$OTHER/.git" | grep -c '^mandate')" 0

barerepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/sub"
M "$R" start docs/s.md
MENV=(GIT_CEILING_DIRECTORIES="$R"); M "$R/sub" end paused
is "M32 GIT_CEILING_DIRECTORIES at the root, end from a subdirectory: exit 0" "$RC" 0
is "M32 the mandate is ended" "$(field .state)" ended
MENV=(GIT_CEILING_DIRECTORIES="$R"); M "$R/sub" start ../docs/s.md
is "M32 start from a subdirectory: exit 0" "$RC" 0
MENV=(GIT_CEILING_DIRECTORIES="$R"); M "$R/sub" status
is "M32 status from a subdirectory" "$OUT" "active docs/s.md since $(field .started)"

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
rm -f "$(MK)"; ln -s "$ROOT/does-not-exist" "$(MK)"
M "$R" status
is "M36 a dangling link at the marker path, status: exit 1" "$RC" 1
is "M36 status says corrupt" "$OUT" "corrupt $(MK)"
M "$R" end paused
is "M36 end: exit 0" "$RC" 0
[ -f "$(MK)" ] && [ ! -L "$(MK)" ] && _pass "M36 the marker is now a regular file" || _fail "M36 the marker is now a regular file" "not a regular file"
is "M36 and a valid ended marker" "$(jq -c '[.state, .outcome.kind]' "$(MK)" 2>/dev/null)" '["ended","paused"]'
rm -f "$(MK)"; ln -s "$ROOT/does-not-exist" "$(MK)"
M "$R" start docs/s.md
is "M36 start over a dangling link: exit 0" "$RC" 0
is "M36 start: the marker is active" "$(field .state)" active

R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
need_dir "$R" "git directory in the working tree"
R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
git init -q --separate-git-dir "$R/metadata" "$R" && gitc commit -q --allow-empty -m init || die "git init --separate-git-dir failed"
good_spec | commit_spec docs/s.md
printf 'gitdir: metadata\n' >"$R/.git"
[ -d "$R/metadata" ] && [ "$(git -C "$R" rev-parse --absolute-git-dir)" = "$R/metadata" ] || die "the fixture's git directory is not $R/metadata"
for c in "start docs/s.md" "end paused" "status"; do
  M "$R" $c
  is "M37 a git directory in the working tree [$c]: exit 1" "$RC" 1
  is "M37 [$c]: the refusal" "$ERR" "mandate: not in a git checkout"
  is "M37 [$c]: no stdout" "$OUT" ""
done
is "M37 no mandate.json anywhere under the checkout" "$(find "$R" -name 'mandate.json*' | tr '\n' ' ')" ""

d=$(mktemp -d "$ROOT/self.XXXXXX") || die "mktemp -d failed"
need_dir "$d" "gitdir . checkout"
d=$(cd -P "$d" && pwd -P) || die "cannot resolve $d"
printf 'gitdir: .\n' >"$d/.git"
printf 'project file, not a marker {' >"$d/mandate.json"
for c in "start docs/s.md" "end paused" "status"; do
  M "$d" $c
  is "M37 a git directory that is the root itself [$c]: exit 1" "$RC" 1
  is "M37 [$c]: the refusal" "$ERR" "mandate: not in a git checkout"
  is "M37 [$c]: no stdout" "$OUT" ""
done
is "M37 the project file's bytes are unchanged" "$(cat "$d/mandate.json")" 'project file, not a marker {'
is "M37 and nothing else was written" "$(ls -A "$d" | tr '\n' ' ')" ".git mandate.json "

d=$(mktemp -d "$ROOT/stale.XXXXXX") || die "mktemp -d failed"
need_dir "$d" "stale link checkout"
d=$(cd -P "$d" && pwd -P) || die "cannot resolve $d"
mkdir "$d-moved" && printf 'project file, not a marker {' >"$d-moved/mandate.json" && printf 'x\n' >"$d-moved/notes.txt" \
  || die "cannot build the stale target"
printf 'gitdir: %s\n' "$d-moved" >"$d/.git"
listing=$(ls -A "$d-moved" | tr '\n' ' ')
for c in "start docs/s.md" "end paused" "status"; do
  M "$d" $c
  is "M40 a gitdir line naming a directory with no HEAD [$c]: exit 1" "$RC" 1
  is "M40 [$c]: the refusal" "$ERR" "mandate: not in a git checkout"
  is "M40 [$c]: no stdout" "$OUT" ""
done
is "M40 the sentinel's bytes are unchanged" "$(cat "$d-moved/mandate.json")" 'project file, not a marker {'
is "M40 and the directory's listing is unchanged" "$(ls -A "$d-moved" | tr '\n' ' ')" "$listing"

barerepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/nest/docs"
printf '# T\n\n**Sign-off:** pending\n\n## Mandate\n' >"$R/nest/docs/s.md"
gitc add -- nest/docs/s.md && gitc commit -q -m nest
mkdir "$R/nest/.git"
M "$R/nest" start docs/s.md
is "M38 an empty .git directory inside another repository, start: exit 1" "$RC" 1
is "M38 the refusal" "$ERR" "mandate: not in a git checkout"
is "M38 no marker anywhere" "$(find "$R" -name 'mandate.json*' | tr '\n' ' ')" ""
M "$R/nest" status
is "M38 status: exit 1" "$RC" 1
is "M38 status: not in a git checkout" "$ERR" "mandate: not in a git checkout"
M "$R/nest" end paused
is "M38 end: exit 1" "$RC" 1
is "M38 end: not in a git checkout" "$ERR" "mandate: not in a git checkout"

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
printf '[[[ not a config\n' >"$R/.git/config"
if git -C "$R" rev-parse --git-dir >/dev/null 2>&1; then _fail "M39 control: git cannot open the repository" "rev-parse succeeded"
else _pass "M39 control: git cannot open the repository"; fi
M "$R" status
is "M39 a repository git cannot open, status: exit 0" "$RC" 0
is "M39 status still prints the active mandate" "$OUT" "active docs/s.md since $(field .started)"
M "$R" end paused
is "M39 end: exit 0" "$RC" 0
is "M39 end: stdout" "$OUT" "mandate: ended paused"
is "M39 the marker is a valid ended one" "$(jq -c '[.state, .outcome.kind]' "$(MK)" 2>/dev/null)" '["ended","paused"]'
snap=$(ls -A "$R/.git" | tr '\n' ' '; cat "$(MK)")
M "$R" start docs/s.md
is "M39 a following start: exit 1" "$RC" 1
is "M39 start: not in a git checkout" "$ERR" "mandate: not in a git checkout"
is "M39 start writes nothing" "$(ls -A "$R/.git" | tr '\n' ' '; cat "$(MK)")" "$snap"

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
mkdir -p "$ROOT/stubbin"
printf '#!/bin/sh\necho "$@" >>"%s/git.log"\nexit 1\n' "$ROOT" >"$ROOT/stubbin/git"
chmod 755 "$ROOT/stubbin/git"
rm -f "$ROOT/git.log"
MENV=(PATH="$ROOT/stubbin:$PATH"); M "$R" status
is "M39 status with a recording git first on PATH: exit 0" "$RC" 0
is "M39 status prints the active mandate" "$OUT" "active docs/s.md since $(field .started)"
MENV=(PATH="$ROOT/stubbin:$PATH"); M "$R" end paused
is "M39 end with a recording git first on PATH: exit 0" "$RC" 0
[ ! -e "$ROOT/git.log" ] && _pass "M39 neither status nor end ran git" || _fail "M39 neither status nor end ran git" "$(cat "$ROOT/git.log")"
MENV=(PATH="$ROOT/stubbin:$PATH"); M "$R" start docs/s.md
is "M39 control: start does run git (the stub is reached): exit 1" "$RC" 1
[ -s "$ROOT/git.log" ] && _pass "M39 control: the recording git was run by start" || _fail "M39 control: the recording git was run by start" "no record"

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
mkdir -p "$R/nest2"; ln -s "$ROOT/does-not-exist" "$R/nest2/.git"
outer=$(cat "$(MK)")
M "$R/nest2" status
is "M41 a dangling .git link in a nested directory, status: exit 1" "$RC" 1
is "M41 status: not in a git checkout" "$ERR" "mandate: not in a git checkout"
M "$R/nest2" end paused
is "M41 end: exit 1" "$RC" 1
is "M41 end: not in a git checkout" "$ERR" "mandate: not in a git checkout"
is "M41 the outer marker's bytes are unchanged" "$(cat "$(MK)")" "$outer"

barerepo
good_spec | commit_spec docs/s.md
WT="$R-crwt"
if gitc worktree add -q "$WT" -b wtcr >/dev/null 2>&1; then
  WTG=$(sed -n '1s/^gitdir: //p' "$WT/.git")
  [ -d "$WTG" ] || die "the linked worktree's git directory is not $WTG"
  printf 'gitdir: %s\r\n' "$WTG" >"$WT/.git"
  if git -C "$WT" rev-parse --git-dir >/dev/null 2>&1; then _pass "M42 control: git accepts a .git file with CRLF line endings"
  else _fail "M42 control: git accepts a .git file with CRLF line endings" "rev-parse failed"; fi
  M "$WT" start docs/s.md
  is "M42 start in a worktree whose .git file ends in CRLF: exit 0" "$RC" 0
  [ -f "$WTG/mandate.json" ] && _pass "M42 the marker is in the worktree's git directory" || _fail "M42 the marker is in the worktree's git directory" absent
  M "$WT" status
  is "M42 status" "$OUT" "active docs/s.md since $(jq -r .started "$WTG/mandate.json")"
else
  _fail "M42 a linked worktree" "git worktree add failed"
fi

R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
need_dir "$R" "gitfile shapes"
R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
SEP="$R-git"
git init -q --separate-git-dir "$SEP" "$R" && gitc commit -q --allow-empty -m init || die "git init --separate-git-dir failed"
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
[ "$RC" = 0 ] || die "the fixture start failed: $ERR"
shape=(
  "LF|gitdir: $SEP"$'\n'
  "CR LF|gitdir: $SEP"$'\r\n'
  "no final newline|gitdir: $SEP"
)
for sh in "${shape[@]}"; do
  printf '%s' "${sh#*|}" >"$R/.git"
  M "$R" status
  is "M43 a gitfile that is exactly one line, $(printf '%s' "${sh%%|*}"): status finds the marker" "$OUT" "active docs/s.md since $(jq -r .started "$SEP/mandate.json")"
done
bad_shape=(
  "a garbage second line|gitdir: $SEP"$'\ngarbage\n'
  "a garbage second line with no final newline|gitdir: $SEP"$'\ngarbage'
  "an empty second line|gitdir: $SEP"$'\n\n'
  "a CR LF first line and a garbage second line|gitdir: $SEP"$'\r\ngarbage\n'
)
marker_bytes=$(cat "$SEP/mandate.json")
for sh in "${bad_shape[@]}"; do
  printf '%s' "${sh#*|}" >"$R/.git"
  for c in "status" "end paused"; do
    M "$R" $c
    is "M43 a gitfile with ${sh%%|*} [$c]: exit 1" "$RC" 1
    is "M43 [$c]: not in a git checkout" "$ERR" "mandate: not in a git checkout"
  done
  is "M43 [${sh%%|*}]: the marker's bytes are unchanged" "$(cat "$SEP/mandate.json")" "$marker_bytes"
done

echo "== a spec committed with CR LF line endings"
crlf_spec() { # <sign-off line> : every line ends CR LF
  printf '# T\r\n\r\n%s\r\n\r\n## Mandate\r\n\r\nbody\r\n' "$1"
}
barerepo
[ -z "$(git -C "$R" config --get core.autocrlf)" ] || die "the fixture repository converts line endings"
crlf_spec '**Sign-off:** Michael, 2026-12-01' | commit_spec docs/crlf.md
is "M44 the committed blob holds carriage returns" "$(git -C "$R" show HEAD:docs/crlf.md | grep -c $'\r')" 7
M "$R" start docs/crlf.md
is "M44 a signed spec with CR LF line endings: exit 0" "$RC" 0
is "M44 it is active" "$(field .state)" active
barerepo
crlf_spec '**Sign-off:** pending' | commit_spec docs/crlf.md
is "M44 the committed blob holds carriage returns (pending)" "$(git -C "$R" show HEAD:docs/crlf.md | grep -c $'\r')" 7
M "$R" start docs/crlf.md
is "M44 pending with CR LF: exit 1" "$RC" 1
has "M44 pending with CR LF: is not signed" "$ERR" "is not signed"
barerepo
crlf_spec '**Sign-off:**' | commit_spec docs/crlf.md
M "$R" start docs/crlf.md
is "M44 an empty sign-off with CR LF: exit 1" "$RC" 1
has "M44 an empty sign-off with CR LF: is not signed" "$ERR" "is not signed"
nomarker "M44 no marker"

bad_checkout() { # <label> <.git content>: a directory whose .git file holds the content, byte for byte
  local d c
  d=$(mktemp -d "$ROOT/bad.XXXXXX") || die "mktemp -d failed"
  need_dir "$d" "bad_checkout"
  d=$(cd -P "$d" && pwd -P) || die "cannot resolve $d"
  printf '%s' "$2" >"$d/.git"
  for c in "start docs/s.md" "end paused" "status"; do
    M "$d" $c
    is "$1 [$c]: exit 1" "$RC" 1
    is "$1 [$c]: not in a git checkout" "$ERR" "mandate: not in a git checkout"
    is "$1 [$c]: no stdout" "$OUT" ""
  done
  is "$1: nothing written" "$(ls -A "$d")" ".git"
}
: >"$ROOT/afile"
bad_checkout "M33 a .git file with a garbage first line" $'garbage\n'
bad_checkout "M33 a garbage first line, a gitdir line second" $'garbage\ngitdir: '"$ROOT"$'\n'
bad_checkout "M33 an empty .git file" ""
bad_checkout "M33 a gitdir line with no path" $'gitdir: \n'
bad_checkout "M33 a gitdir naming no directory" $'gitdir: '"$ROOT"$'/does-not-exist\n'
bad_checkout "M33 a relative gitdir naming no directory" $'gitdir: does-not-exist\n'
bad_checkout "M33 a gitdir naming a regular file" $'gitdir: '"$ROOT"$'/afile\n'

barerepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/nest"; printf 'garbage\n' >"$R/nest/.git"
M "$R/nest" start docs/s.md
is "M33 a garbage .git nested in a real checkout: exit 1" "$RC" 1
is "M33 it does not walk on to the outer checkout" "$ERR" "mandate: not in a git checkout"
[ ! -e "$R/.git/mandate.json" ] && _pass "M33 and no marker is written" || _fail "M33 and no marker is written" present

R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
need_dir "$R" "separate git directory"
R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
SEP="$R-git"
git init -q --separate-git-dir "$SEP" "$R" && gitc commit -q --allow-empty -m init
good_spec | commit_spec docs/s.md
[ -f "$R/.git" ] && [ -d "$SEP" ] || die "git init --separate-git-dir did not make $SEP"
M "$R" start docs/s.md
is "M34 an absolute gitdir line, start: exit 0" "$RC" 0
[ -f "$SEP/mandate.json" ] && _pass "M34 the marker is in the named directory" || _fail "M34 the marker is in the named directory" absent
printf 'gitdir: ../%s\n' "$(basename "$SEP")" >"$R/.git"
M "$R" status
is "M34 a gitdir line relative to the checkout root" "$OUT" "active docs/s.md since $(jq -r .started "$SEP/mandate.json")"
M "$R" end paused
is "M34 end through the relative line: exit 0" "$RC" 0
is "M34 the marker in the named directory is ended" "$(jq -r .state "$SEP/mandate.json")" ended

echo "== a marker that is not a regular file"
bounded() { # <dir> <args...>: M, killed after 5 s (RC 124)
  local d=$1; shift
  local envargs=(-u CLAUDE_CODE_SESSION_ID) pid i=0
  [ "${SID+x}" ] && envargs=("CLAUDE_CODE_SESSION_ID=$SID")
  ( cd "$d" && exec env "${envargs[@]}" bash "$CMD" "$@" ) >"$ROOT/out" 2>"$ROOT/err" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  if kill -0 "$pid" 2>/dev/null; then
    pkill -KILL -P "$pid" 2>/dev/null; kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; RC=124
  else wait "$pid"; RC=$?; fi
  OUT=$(<"$ROOT/out"); ERR=$(<"$ROOT/err")
}
barerepo
good_spec | commit_spec docs/s.md
mkfifo "$R/.git/mandate.json"
bounded "$R" status
is "M30 status on a FIFO: exit 1 within 5 s" "$RC" 1
is "M30 status on a FIFO" "$OUT" "corrupt $(MK)"
bounded "$R" end paused
is "M30 end on a FIFO: exit 0 within 5 s" "$RC" 0
[ -f "$(MK)" ] && [ ! -p "$(MK)" ] && _pass "M30 the marker is now a regular file" || _fail "M30 the marker is now a regular file" "not a regular file"
if [ -f "$(MK)" ]; then is "M30 and a valid ended marker" "$(jq -c '[.state, .outcome.kind]' "$(MK)" 2>/dev/null)" '["ended","paused"]'
else _fail "M30 and a valid ended marker" "the marker is not a regular file"; fi

echo "== a directory at the marker path"
barerepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/.git/mandate.json"
M "$R" start docs/s.md
write_failed "M25 start with a directory at the marker path"
is "M25 start: no stray temporary file" "$(ls -A "$R/.git" | grep '^mandate')" mandate.json
is "M25 start: the directory is empty" "$(ls -A "$R/.git/mandate.json")" ""
M "$R" end paused
write_failed "M25 end with a directory at the marker path"
is "M25 end: no stray temporary file" "$(ls -A "$R/.git" | grep '^mandate')" mandate.json
is "M25 end: the directory is empty" "$(ls -A "$R/.git/mandate.json")" ""

echo "== a large spec"
filler() { awk 'BEGIN { for (i = 0; i < 6000; i++) print "filler line number " i " xxxxxxxxxxxxxxxxxxxxxxxxxxx" }'; }
barerepo
{ good_spec; filler; } | commit_spec docs/big.md
M "$R" start docs/big.md
is "M26 a good spec with 300 KB after the match: exit 0" "$RC" 0
is "M26 it is active" "$(field .state)" active
# A here-string or here-document can put the spec's text in a temporary file; the command
# writes nothing but its marker, so its source holds neither (comments aside).
is "M26 the command uses no here-string and no here-document" \
  "$(grep -v '^[[:space:]]*#' "$CMD" | grep -c '<<')" 0
barerepo
{ printf '# T\n\n**Sign-off:** pending\n\n## Mandate\n\nbody\n'; filler; } | commit_spec docs/big.md
M "$R" start docs/big.md
is "M26 the same spec pending: exit 1" "$RC" 1
has "M26 pending: is not signed" "$ERR" "is not signed"

echo "== outside a repository"
mkdir "$ROOT/norepo"
M "$ROOT/norepo" start spec.md
is "M17 start: exit 1" "$RC" 1
is "M17 start: refusal line" "$ERR" "mandate: not in a git checkout"
is "M17 no file written" "$(ls -A "$ROOT/norepo")" ""
M "$ROOT/norepo" end paused
is "M17 end: exit 1" "$RC" 1
is "M17 end: refusal line" "$ERR" "mandate: not in a git checkout"
M "$ROOT/norepo" status
is "M17 status: exit 1" "$RC" 1
is "M17 status: refusal line" "$ERR" "mandate: not in a git checkout"
is "M17 still no file written" "$(ls -A "$ROOT/norepo")" ""

d=$(mktemp -d "$ROOT/fifo.XXXXXX") || die "mktemp -d failed"
need_dir "$d" "fifo checkout"
d=$(cd -P "$d" && pwd -P) || die "cannot resolve $d"
mkfifo "$d/.git"
bounded "$d" start docs/s.md
is "M35 a .git that is a FIFO, start: exit 1 within 5 s" "$RC" 1
is "M35 start: not in a git checkout" "$ERR" "mandate: not in a git checkout"
bounded "$d" status
is "M35 status: exit 1 within 5 s" "$RC" 1

echo "== queue note"
barerepo
good_spec | commit_spec docs/s.md
RR=$R
QD=$ROOT/queue; mkdir -p "$QD"
qnote() { # <name> <line> <state> [machine]: a queue note with that front matter
  printf -- '---\nLine: %s\nState: %s\n%sOther: x\n---\nbody\n' "$2" "$3" "${4:+Machine: $4$'\n'}" >"$QD/$1.md"
}
qclear() { rm -f "$QD"/*.md; }
qend() { # <label> <end args...>: start, end; sets the result for the checks
  M "$RR" start docs/s.md; R=$RR
  M "$RR" end "${@:2}"
}
URL=https://example.com/pr/1

qclear; qnote mine "\"$RR\"" doing
qend q1 pr "$URL"
is "Q1 a doing note refuses end pr: exit 1" "$RC" 1
has "Q1 names the note" "$ERR" "the queue note mine.md for this checkout still says doing"
has "Q1 names the exceptions first, then queue-merge set and finish" "$ERR" "still says doing: if it is the work item's note rather than this line's own, empty its Line (each line keeps its own note); if the work moved to a restart line or Michael dropped it, set it to done by hand, and if it is unfinished without a PR (a parked step, an owed review, a restart that did not converge), to waiting-on-michael by hand, each after queue-merge clear if it has a merge row; otherwise end it with queue-merge set when the work has a PR, or queue-merge finish when it is finished without one"
is "Q1 one stderr line" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" 1
is "Q1 marker still active" "$(field .state)" active

qclear; qnote mine "$RR" todo
qend q2 no-pr "some reason"
is "Q2 a todo note refuses end no-pr: exit 1" "$RC" 1
has "Q2 says todo" "$ERR" "still says todo"
is "Q2 marker still active" "$(field .state)" active
M "$RR" end blocked "stuck"
is "Q2 a todo note refuses end blocked: exit 1" "$RC" 1
is "Q2 marker still active after blocked" "$(field .state)" active

for s in closing done waiting-on-michael; do
  qclear; qnote mine "$RR" "$s"
  qend q3 pr "$URL"
  is "Q3 $s passes: exit 0" "$RC" 0
  is "Q3 $s ended" "$(field .state)" ended
done

qclear; qnote other "$ROOT/some-other-checkout" doing
qend q4 pr "$URL"
is "Q4 another checkout's doing note passes: exit 0" "$RC" 0
mkdir -p "$RR-x"
for l in "$ROOT" "$RR-x" "."; do
  qclear; qnote other "$l" doing
  qend q4 pr "$URL"
  is "Q4 a note for '${l#"$ROOT"/}' (not this checkout) passes: exit 0" "$RC" 0
done
ln -s "$RR" "$ROOT/lnk"
qclear; qnote viaLink "$ROOT/lnk" doing
qend q4l pr "$URL"
is "Q4 a Line through a symlink to the checkout refuses: exit 1" "$RC" 1
has "Q4 names the note" "$ERR" "the queue note viaLink.md"

qclear; qnote home "~/${RR##*/}" doing
M "$RR" start docs/s.md
MENV=(HOME="${RR%/*}"); M "$RR" end pr "$URL"
is "Q5 a ~ Line matches: exit 1" "$RC" 1
has "Q5 names the note" "$ERR" "the queue note home.md"

qclear; qnote slash "$RR/" doing
qend q5b pr "$URL"
is "Q5b a trailing slash is dropped: exit 1" "$RC" 1

qclear; qnote mine "$RR" doing; chmod 000 "$QD/mine.md"
if [ -r "$QD/mine.md" ]; then
  echo "  SKIP: Q6 (the note stays readable, probably running as root)"
else
  qend q6 pr "$URL"
  is "Q6 an unreadable note passes: exit 0" "$RC" 0
  is "Q6 says only that it skipped the note" "$ERR" "mandate: cannot read the queue note mine.md; skipped"
fi
chmod 600 "$QD/mine.md"

# By default macOS refuses to read a note that is only in iCloud. No case can make such a note, so this awk refuses
# one as macOS does, unless the process it runs in has downloads on (2).
mkdir "$ROOT/dataless" || die "cannot make the awk stub"
cat >"$ROOT/dataless/awk" <<'EOF'
#!/bin/sh
case $1 in *'(Line|State|Machine)'*)
  policy=$(/usr/bin/python3 -Ic 'import ctypes; print(ctypes.CDLL(None).getiopolicy_np(3, 0))')
  echo "$policy" >>"${0%/*}/log"; [ "$policy" = 2 ] || exit 2 ;;
esac
exec /usr/bin/awk "$@"
EOF
chmod 755 "$ROOT/dataless/awk"
qclear; qnote mine "$RR" doing
M "$RR" start docs/s.md
MENV=(PATH="$ROOT/dataless:$PATH" /usr/bin/python3 -Ic 'import ctypes, os, sys
ctypes.CDLL(None).setiopolicy_np(3, 0, 1); os.execvp(sys.argv[1], sys.argv[1:])'); M "$RR" end pr "$URL"
is "Q6b a doing note that is not downloaded yet refuses: exit 1" "$RC" 1
has "Q6b names the note" "$ERR" "the queue note mine.md for this checkout still says doing"
is "Q6b read it once, with downloads on" "$(<"$ROOT/dataless/log")" 2
qclear
M "$RR" start docs/s.md
MENV=(DEVELOPER_DIR=/nonexistent); M "$RR" end pr "$URL"
is "Q6c without Apple's command line tools, and so without python3, it still ends" "$RC $(field .state)" "0 ended"

QD=$ROOT/no-such-queue
qend q7 pr "$URL"
is "Q7 no folder passes: exit 0" "$RC" 0
has "Q7 says so" "$ERR" "mandate: no queue folder at $ROOT/no-such-queue; the queue note was not checked"

QD=$ROOT/queue-locked; mkdir -p "$QD"; qnote mine "$RR" doing; chmod 000 "$QD"
if [ -r "$QD" ] || [ -x "$QD" ]; then
  echo "  SKIP: Q7b (the folder stays listable, probably running as root)"
else
  qend q7b pr "$URL"
  is "Q7b a folder that cannot be listed passes: exit 0" "$RC" 0
  has "Q7b says so" "$ERR" "mandate: cannot read the queue folder $ROOT/queue-locked; the queue note was not checked"
fi
chmod 700 "$QD"

QD=$ROOT/queue
qclear; qnote mine "$RR" doing
qend q8 paused
is "Q8 end paused ignores a doing note: exit 0" "$RC" 0
is "Q8 end paused prints no queue message" "$ERR" ""

qclear; qnote mine "" doing
qend q9 pr "$URL"
is "Q9 a doing note with an empty Line passes: exit 0" "$RC" 0

qclear; qnote mine "$RR" doing
M "$RR" start docs/s.md
M "$RR" status
is "Q10 status ignores a doing note: exit 0" "$RC" 0
has "Q10 status is active" "$OUT" "active docs/s.md"

qclear; qnote mine "$RR" doing
M "$RR" start docs/s.md; QD=$ROOT/queue-empty; M "$RR" end paused; QD=$ROOT/queue
M "$RR" end pr "$URL"
is "Q11 an ended mandate says so before the queue is read: exit 0" "$RC" 0
is "Q11 stdout" "$OUT" "mandate: already ended"
is "Q11 no queue message" "$ERR" ""
barerepo; QD=$ROOT/queue; qnote mine "$R" doing
M "$R" end pr "$URL"
is "Q11 no mandate: refused as before" "$ERR" "mandate: no mandate here"
barerepo; QD=$ROOT/queue; qnote mine "$R" doing
set_marker 'not json {'
M "$R" end pr "$URL"
is "Q11 a corrupt marker still gets the queue check: exit 1" "$RC" 1
has "Q11 corrupt: the queue refusal" "$ERR" "the queue note mine.md for this checkout still says doing"

# Machine and escapes (queue skill: a Line is written with \\ and \" inside quotes)
HS=$ROOT/hoststub; mkdir -p "$HS"
printf '#!/bin/sh\necho thisbox\n' >"$HS/hostname"; chmod 755 "$HS/hostname"
HSU=$ROOT/hoststub-upper; mkdir -p "$HSU"
printf '#!/bin/sh\necho THISBOX\n' >"$HSU/hostname"; chmod 755 "$HSU/hostname"
HSE=$ROOT/hoststub-empty; mkdir -p "$HSE"
printf '#!/bin/sh\nexit 0\n' >"$HSE/hostname"; chmod 755 "$HSE/hostname"
qmend() { # <label> <stub dir> <end args...>: start, end with that hostname stub first on PATH
  M "$RR" start docs/s.md; R=$RR
  MENV=(PATH="$2:$PATH"); M "$RR" end "${@:3}"
}

qclear; qnote mine "$RR" doing otherbox
qmend q12 "$HS" pr "$URL"
is "Q12 a doing note of another machine passes: exit 0" "$RC" 0
is "Q12 ended" "$(field .state)" ended

for m in thisbox THISBOX none NONE; do
  qclear; qnote mine "$RR" doing "$m"
  qmend q12 "$HS" pr "$URL"
  is "Q12 Machine $m refuses: exit 1" "$RC" 1
  has "Q12 Machine $m names the note" "$ERR" "the queue note mine.md for this checkout still says doing"
done
qclear; qnote mine "$RR" todo otherbox
qmend q12 "$HS" pr "$URL"
is "Q12 a todo note of another machine passes: exit 0" "$RC" 0

qclear; qnote mine "$RR" doing thisbox
qmend q12 "$HSU" pr "$URL"
is "Q12 an upper-case hostname matches a lower-case Machine and refuses: exit 1" "$RC" 1

qclear; qnote mine "$RR" doing
qmend q12 "$HS" pr "$URL"
is "Q12 no Machine refuses: exit 1" "$RC" 1

qclear; qnote mine "$RR" doing otherbox
qmend q12 "$HSE" pr "$URL"
is "Q12 a hostname printing nothing ignores Machine and refuses: exit 1" "$RC" 1

esc() { local s=${1//\\/\\\\}; printf '%s' "${s//\"/\\\"}"; }
WR=$ROOT/we\"ird\\dir; mkdir -p "$WR"; WR=$(cd -P "$WR" && pwd -P)
R=$WR; git -C "$WR" init -q && gitc commit -q --allow-empty -m init
good_spec | commit_spec docs/s.md
qclear; qnote mine "\"$(esc "$WR")\"" doing
M "$WR" start docs/s.md
M "$WR" end pr "$URL"
is "Q13 a path with a quote and a backslash, Line escaped, refuses: exit 1" "$RC" 1
has "Q13 names the note" "$ERR" "the queue note mine.md for this checkout still says doing"
is "Q13 marker still active" "$(field .state)" active

NR=$ROOT/a\\nb; mkdir -p "$NR"; NR=$(cd -P "$NR" && pwd -P)
R=$NR; git -C "$NR" init -q && gitc commit -q --allow-empty -m init
good_spec | commit_spec docs/s.md
qclear; qnote mine "\"$NR\"" doing
M "$NR" start docs/s.md
M "$NR" end pr "$URL"
is "Q13 a backslash-n in Line is not decoded: exit 1" "$RC" 1
R=$RR

QD=$ROOT/queue-empty

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
