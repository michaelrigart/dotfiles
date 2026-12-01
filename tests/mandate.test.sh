#!/usr/bin/env bash
# Tests for dot_local/bin/executable_mandate, the command that starts and ends an autonomous
# run's mandate marker (.superpowers/mandate.json; spec 2026-12-01-autonomous-runs-design,
# "The stop-guard"; plan 2026-12-01-autonomous-runs-increment-2, Task 1).
#
# Bugs caught: a start on a spec that is not committed, not signed or has no mandate section;
# a session bound from anything but a well-formed CLAUDE_CODE_SESSION_ID; an `end` that a corrupt
# marker can refuse; a path or reason with quotes that reaches the marker as invalid JSON.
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
trap 'rm -rf "$ROOT"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$ROOT"
UUID=3f2b8c1e-5d4a-4b6c-9e7f-0a1b2c3d4e5f
UUID2=0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
SID=$UUID

# M <dir> <args...>: the command in <dir>, with CLAUDE_CODE_SESSION_ID exactly as $SID says
# (unset when $SID is unset). Sets OUT, ERR and RC.
M() {
  local d=$1; shift
  need_dir "$d" "M"
  local envargs=(-u CLAUDE_CODE_SESSION_ID)
  [ "${SID+x}" ] && envargs=("CLAUDE_CODE_SESSION_ID=$SID")
  ( cd "$d" && env "${envargs[@]}" bash "$CMD" "$@" ) >"$ROOT/out" 2>"$ROOT/err"
  RC=$?; OUT=$(<"$ROOT/out"); ERR=$(<"$ROOT/err")
}

R=""
gitc() { need_dir "$R" "gitc"; git -C "$R" -c commit.gpgsign=false -c user.name=t -c user.email=t@example.com "$@"; }
barerepo() {
  R=$(mktemp -d "$ROOT/r.XXXXXX") || die "mktemp -d failed"
  need_dir "$R" "barerepo"
  R=$(cd -P "$R" && pwd -P) || die "cannot resolve $R"
  git -C "$R" init -q && gitc commit -q --allow-empty -m init
}
newrepo() {
  barerepo
  printf '.superpowers/\n' >"$R/.gitignore"
  gitc add -- .gitignore && gitc commit -q -m ignore
}
good_spec() { printf '# T\n\n**Sign-off:** Michael, 2026-12-01\n\n## Mandate\n\nbody\n'; }
# commit_spec <path>: stdin becomes the file, committed
commit_spec() {
  need_dir "$R" "commit_spec"
  mkdir -p "$(dirname "$R/$1")"; cat >"$R/$1"
  gitc add -- "$1" && gitc commit -q -m "add $1"
}
MK() { need_dir "$R" "MK"; printf '%s/.superpowers/mandate.json' "$R"; }
field() { jq -r "$1" "$(MK)"; }
nomarker() { if [ ! -e "$(MK)" ]; then _pass "$1"; else _fail "$1" "a marker exists"; fi; }
set_marker() { need_dir "$R" "set_marker"; mkdir -p "$R/.superpowers"; printf '%s' "$1" >"$(MK)"; }

echo "== start refusals"
newrepo
good_spec >"$R/s.md"
M "$R" start s.md
is "M1 an untracked spec: exit 1" "$RC" 1
has "M1 says is not committed" "$ERR" "is not committed"
has "M1 the refusal starts mandate: " "$ERR" "mandate: "
nomarker "M1 no marker"

newrepo
good_spec >"$R/real.md"
ln -s real.md "$R/link.md"; gitc add -- link.md && gitc commit -q -m link
M "$R" start link.md
is "M1a a committed symlink: exit 1" "$RC" 1
has "M1a says is not a regular file" "$ERR" "is not a regular file"
nomarker "M1a no marker"

newrepo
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

newrepo
{ good_spec | grep -v '^## Mandate'; printf '\n### Mandate\n'; } | commit_spec h3.md
{ good_spec | grep -v '^## Mandate'; printf '\n## Mandate notes\n'; } | commit_spec notes.md
for f in h3.md notes.md; do
  M "$R" start "$f"
  is "M3 $f: exit 1" "$RC" 1
  has "M3 $f: has no ## Mandate section" "$ERR" "has no ## Mandate section"
done
nomarker "M3 no marker"

newrepo
printf '# T\n\n## Mandate\n\nbody\n' | commit_spec nosign.md
M "$R" start nosign.md
is "M4 no sign-off line: exit 1" "$RC" 1
has "M4 has no **Sign-off:** line" "$ERR" 'has no **Sign-off:** line'
nomarker "M4 no marker"

newrepo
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
newrepo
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
is "M6 no temporary file left" "$(ls -A "$R/.superpowers")" mandate.json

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

newrepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/sub/deep"
M "$R/sub/deep" start ../../docs/s.md
is "M7 relative from a subdirectory: exit 0" "$RC" 0
is "M7 the marker is in the root" "$(field .spec)" docs/s.md
[ ! -e "$R/sub/deep/.superpowers" ] && _pass "M7 nothing in the subdirectory" || _fail "M7 nothing in the subdirectory" present
rm -f "$(MK)"
M "$R/sub" start "$R/docs/s.md"
is "M7 absolute path: exit 0" "$RC" 0
is "M7 absolute: spec is root-relative" "$(field .spec)" docs/s.md

M "$R" start docs/s.md
before=$(field .started)
SID=$UUID2; M "$R" start docs/s.md
is "M8 start again: exit 0" "$RC" 0
is "M8 still active" "$(field .state)" active
is "M8 the new session is held" "$(field .session_id)" "$UUID2"
[[ ! "$(field .started)" < "$before" ]] && _pass "M8 started is not earlier" || _fail "M8 started is not earlier" "$(field .started) < $before"
SID=$UUID

good_spec | commit_spec docs/other.md
snap=$(cat "$(MK)")
M "$R" start docs/other.md
is "M9 a second spec while one is active: exit 1" "$RC" 1
has "M9 names the active spec" "$ERR" "a mandate is active for docs/s.md"
is "M9 marker unchanged" "$(cat "$(MK)")" "$snap"

echo "== end"
newrepo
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

newrepo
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

newrepo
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
newrepo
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
newrepo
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
newrepo
printf '# T\n\n**Sign-off:** pending\n' | commit_spec s.md
gitc update-index --assume-unchanged s.md
good_spec >"$R/s.md"
M "$R" start s.md
is "M18 a working tree that differs from HEAD, hidden from git: exit 1" "$RC" 1
has "M18 the committed blob is read" "$ERR" "has no ## Mandate section"
nomarker "M18 no marker"

echo "== a failed write"
write_failed() {
  is "$1: exit 1" "$RC" 1
  is "$1: one stderr line" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" 1
  matches "$1: it says cannot write" "$ERR" '^mandate: cannot write'
  is "$1: no success line" "$OUT" ""
}
newrepo
good_spec | commit_spec docs/s.md
: >"$R/.superpowers"
M "$R" start docs/s.md
write_failed "M19 start with .superpowers a regular file"
rm -f "$R/.superpowers"
M "$R" start docs/s.md
chmod 555 "$R/.superpowers"
M "$R" end paused
chmod 755 "$R/.superpowers"
write_failed "M19 end with .superpowers read-only"
M "$R" status
is "M19 the marker is still active" "$OUT" "active docs/s.md since $(field .started)"

echo "== quoting"
newrepo
good_spec | commit_spec "docs/a \"quoted\" dir/it's spec.md"
M "$R" start "docs/a \"quoted\" dir/it's spec.md"
is "M16 quoted path: exit 0" "$RC" 0
jq -e . "$(MK)" >/dev/null 2>&1 && _pass "M16 the marker parses" || _fail "M16 the marker parses" "not JSON"
is "M16 spec byte for byte" "$(field .spec)" "docs/a \"quoted\" dir/it's spec.md"
reason='a "b" \ c'"'"'s'
M "$R" end no-pr "$reason"
is "M16 end: exit 0" "$RC" 0
is "M16 detail byte for byte" "$(field .outcome.detail)" "$reason"

echo "== the marker stays out of git"
WARN="mandate: .superpowers/mandate.json is not ignored by git here; add .superpowers/ to .gitignore"
LINE='/.superpowers/mandate.json*'
exfile() {
  local p; p=$(git -C "$1" rev-parse --git-path info/exclude)
  case $p in /*) printf '%s' "$p" ;; *) printf '%s/%s' "$1" "$p" ;; esac
}
exstate() { if [ -e "$1" ]; then cat "$1"; else echo ABSENT; fi; }
exlines() { grep -cxF "$LINE" "$1" 2>/dev/null || true; }
STAGED=""
staged() { # <dir>: STAGED holds the staged paths; non-zero when git add -A or the cached diff failed
  local rc=0
  git -C "$1" add -A >/dev/null 2>&1 || rc=1
  STAGED=$(git -C "$1" diff --cached --name-only 2>/dev/null) || rc=1
  git -C "$1" reset -q >/dev/null 2>&1
  return $rc
}
SP=""
sp_staged() { # <dir>: SP holds the staged .superpowers paths; non-zero when git failed
  SP=""
  staged "$1" || return 1
  SP=$(printf '%s\n' "$STAGED" | { grep '^\.superpowers' || true; } | tr '\n' ' ')
  return 0
}
nosuper() { # <label> <dir>
  if sp_staged "$2"; then is "$1: git add -A stages no .superpowers path" "$SP" ""
  else _fail "$1: git add -A stages no .superpowers path" "git add -A or the cached diff failed"; fi
}

barerepo
good_spec | commit_spec docs/s.md
EX=$(exfile "$R")
M "$R" start docs/s.md
is "M20 no ignore rule, start: exit 0" "$RC" 0
is "M20 start: no warning" "$ERR" ""
nosuper "M20 start" "$R"
[ ! -e "$R/.superpowers/.gitignore" ] && _pass "M20 start: no .superpowers/.gitignore" || _fail "M20 start: no .superpowers/.gitignore" present
is "M20 start: the exclude file holds the line once" "$(exlines "$EX")" 1
M "$R" end paused
is "M20 end: exit 0" "$RC" 0
nosuper "M20 end" "$R"
[ ! -e "$R/.superpowers/.gitignore" ] && _pass "M20 end: no .superpowers/.gitignore" || _fail "M20 end: no .superpowers/.gitignore" present
is "M20 end: the exclude file holds the line once" "$(exlines "$EX")" 1
M "$R" start docs/s.md
is "M20 second start: the exclude file holds the line once" "$(exlines "$EX")" 1
nosuper "M20 second start" "$R"
printf 'keep' >"$EX"; rm -f "$R/.superpowers/mandate.json"
M "$R" start docs/s.md
is "M20 an exclude file with no final newline: the line is on its own" "$(exlines "$EX")" 1
is "M20 and the old text is kept" "$(head -n1 "$EX")" keep

newrepo
good_spec | commit_spec docs/s.md
EX=$(exfile "$R"); before=$(exstate "$EX")
M "$R" start docs/s.md
M "$R" end paused
is "M21 the repository ignores it: exit 0" "$RC" 0
is "M21 the exclude file is unchanged" "$(exstate "$EX")" "$before"
[ ! -e "$R/.superpowers/.gitignore" ] && _pass "M21 no .superpowers/.gitignore" || _fail "M21 no .superpowers/.gitignore" present
is "M21 repository .gitignore untouched" "$(cat "$R/.gitignore")" ".superpowers/"

barerepo
good_spec | commit_spec docs/s.md
EX=$(exfile "$R")
mkdir -p "$R/.superpowers"
printf '# nothing here\n' >"$R/.superpowers/.gitignore"
for step in start end; do
  if [ $step = start ]; then M "$R" start docs/s.md; else M "$R" end paused; fi
  is "M22 $step with a comment-only .superpowers/.gitignore: exit 0" "$RC" 0
  is "M22 $step: no warning" "$ERR" ""
  is "M22 $step: left byte for byte" "$(cat "$R/.superpowers/.gitignore")" "# nothing here"
  if sp_staged "$R"; then is "M22 $step: git add -A stages that file and not the marker" "$SP" ".superpowers/.gitignore "
  else _fail "M22 $step: git add -A stages that file and not the marker" "git add -A or the cached diff failed"; fi
done
[ ! -e "$R/.gitignore" ] && _pass "M22 no repository .gitignore written" || _fail "M22 no repository .gitignore written" present

barerepo
good_spec | commit_spec docs/s.md
WT="$R-wt"
if gitc worktree add -q "$WT" -b wt1 >/dev/null 2>&1; then
  M "$WT" start docs/s.md
  is "M23 a linked worktree, start: exit 0" "$RC" 0
  is "M23 start: no warning" "$ERR" ""
  nosuper "M23 start" "$WT"
  M "$WT" end paused
  nosuper "M23 end" "$WT"
else
  _fail "M23 a linked worktree" "git worktree add failed"
fi

START_LINE="mandate: git does not ignore .superpowers/mandate.json here and the exclusion cannot be added; no marker is written, the stop-guard holds nobody and this run relies on the rules"
END_LINE="mandate: git does not ignore .superpowers/mandate.json here; the marker was removed instead of rewritten"
REINCLUDE=$(printf '/.superpowers/*\n!/.superpowers/mandate.json\n')
nothing_written() { # <label>
  local n; n=$(ls -A "$R/.superpowers" 2>/dev/null | grep -c '^mandate\.json')
  is "$1: no mandate.json* file under .superpowers" "$n" 0
}

barerepo
good_spec | commit_spec docs/s.md
rm -rf "$R/.git/info"; : >"$R/.git/info"
M "$R" start docs/s.md
is "M24 an exclude file that cannot be written, start: exit 1" "$RC" 1
is "M24 start: the one stderr line" "$ERR" "$START_LINE"
is "M24 start: no stdout" "$OUT" ""
[ ! -e "$R/.superpowers" ] && _pass "M24 start: .superpowers is not created" || _fail "M24 start: .superpowers is not created" present

barerepo
good_spec | commit_spec docs/s.md
printf '%s\n' "$REINCLUDE" >"$R/.gitignore"
M "$R" start docs/s.md
is "M27 a .gitignore that re-includes the marker, start: exit 1" "$RC" 1
is "M27 start: the one stderr line" "$ERR" "$START_LINE"
[ ! -e "$R/.superpowers" ] && _pass "M27 start: .superpowers is not created" || _fail "M27 start: .superpowers is not created" present

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
snap=$(cat "$(MK)")
printf '%s\n' "$REINCLUDE" >"$R/.gitignore"
M "$R" start docs/s.md
is "M27 start over an existing marker, protection failing: exit 1" "$RC" 1
is "M27 the marker is left as it is" "$(cat "$(MK)")" "$snap"
nothing_written_extra=$(ls -A "$R/.superpowers")
is "M27 and nothing else is written" "$nothing_written_extra" mandate.json

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
printf '%s\n' "$REINCLUDE" >"$R/.gitignore"
M "$R" end blocked x
is "M28 end under a failing protection: exit 0" "$RC" 0
is "M28 stdout" "$OUT" "mandate: ended blocked"
is "M28 the one stderr line" "$ERR" "$END_LINE"
[ ! -e "$(MK)" ] && _pass "M28 the marker is gone" || _fail "M28 the marker is gone" present
M "$R" status
is "M28 status afterwards: exit 0" "$RC" 0
is "M28 status afterwards" "$OUT" none
nosuper "M28" "$R"
M "$R" end paused
is "M28 end with no marker: exit 1" "$RC" 1
has "M28 end with no marker: says so" "$ERR" "no mandate here"

barerepo
good_spec | commit_spec docs/s.md
M "$R" start docs/s.md
touch "$R/.superpowers/mandate.json.abc123"
nosuper "M29 a leftover temporary file" "$R"
mkdir -p "$ROOT/fakebin"
REALMKTEMP=$(command -v mktemp)
printf '#!/bin/sh\nfor a; do last=$a; done\nprintf "%%s\\n" "$last" >>"%s/mktemp.log"\nexec "%s" "$@"\n' "$ROOT" "$REALMKTEMP" >"$ROOT/fakebin/mktemp"
chmod 755 "$ROOT/fakebin/mktemp"
: >"$ROOT/mktemp.log"
SAVEPATH=$PATH; PATH="$ROOT/fakebin:$PATH"
M "$R" end paused
PATH=$SAVEPATH
tmpl=$(basename -- "$(tail -n1 "$ROOT/mktemp.log")")
is "M29 the script's temporary file template was seen" "$(wc -l <"$ROOT/mktemp.log" | tr -d ' ')" 1
git -C "$R" check-ignore -q -- ".superpowers/${tmpl//XXXXXX/abc123}" \
  && _pass "M29 the temporary name ($tmpl) is covered by the excluded pattern" \
  || _fail "M29 the temporary name is covered by the excluded pattern" "$tmpl"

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
newrepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/.superpowers"; mkfifo "$R/.superpowers/mandate.json"
bounded "$R" status
is "M30 status on a FIFO: exit 1 within 5 s" "$RC" 1
is "M30 status on a FIFO" "$OUT" "corrupt $(MK)"
bounded "$R" end paused
is "M30 end on a FIFO: exit 0 within 5 s" "$RC" 0
[ -f "$(MK)" ] && [ ! -p "$(MK)" ] && _pass "M30 the marker is now a regular file" || _fail "M30 the marker is now a regular file" "not a regular file"
if [ -f "$(MK)" ]; then is "M30 and a valid ended marker" "$(jq -c '[.state, .outcome.kind]' "$(MK)" 2>/dev/null)" '["ended","paused"]'
else _fail "M30 and a valid ended marker" "the marker is not a regular file"; fi

echo "== a directory at the marker path"
newrepo
good_spec | commit_spec docs/s.md
mkdir -p "$R/.superpowers/mandate.json"
M "$R" start docs/s.md
write_failed "M25 start with a directory at the marker path"
is "M25 start: no stray temporary file" "$(ls -A "$R/.superpowers")" mandate.json
is "M25 start: the directory is empty" "$(ls -A "$R/.superpowers/mandate.json")" ""
M "$R" end paused
write_failed "M25 end with a directory at the marker path"
is "M25 end: no stray temporary file" "$(ls -A "$R/.superpowers")" mandate.json
is "M25 end: the directory is empty" "$(ls -A "$R/.superpowers/mandate.json")" ""

echo "== a large spec"
filler() { awk 'BEGIN { for (i = 0; i < 6000; i++) print "filler line number " i " xxxxxxxxxxxxxxxxxxxxxxxxxxx" }'; }
newrepo
{ good_spec; filler; } | commit_spec docs/big.md
M "$R" start docs/big.md
is "M26 a good spec with 300 KB after the match: exit 0" "$RC" 0
is "M26 it is active" "$(field .state)" active
newrepo
{ printf '# T\n\n**Sign-off:** pending\n\n## Mandate\n\nbody\n'; filler; } | commit_spec docs/big.md
M "$R" start docs/big.md
is "M26 the same spec pending: exit 1" "$RC" 1
has "M26 pending: is not signed" "$ERR" "is not signed"

echo "== outside a repository"
mkdir "$ROOT/norepo"
M "$ROOT/norepo" start spec.md
is "M17 start: exit 1" "$RC" 1
has "M17 start: refusal line" "$ERR" "mandate: "
is "M17 no file written" "$(ls -A "$ROOT/norepo")" ""
M "$ROOT/norepo" end paused
is "M17 end: exit 1" "$RC" 1
M "$ROOT/norepo" status
is "M17 status: exit 1" "$RC" 1
is "M17 still no file written" "$(ls -A "$ROOT/norepo")" ""

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
