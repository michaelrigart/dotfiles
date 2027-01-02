#!/usr/bin/env bash
# test-slow  # 128 s on 2026-12-31
# Tests for dot_local/bin/executable_queue-merge: it keeps the state and the merge row of a queue
# note, closes finished ones with their card, and merges nothing. `gh`, `glab`, `az` and `basecamp`
# are stubs first on PATH that log every call and answer from files the case writes; QUEUE_DIR and HOME are temporary directories.
# The generated merge command is executed with `sh -c` against the stubs: pending or failed CI
# never reaches the merge log. Every refusal leaves the note, and the forge, untouched.
#
#   ./tests/queue-merge.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
QM="$SRC/dot_local/bin/executable_queue-merge"
[ -f "$QM" ] || { echo "missing script under test: $QM" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "no jq on PATH" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/queue-merge.XXXXXX")" && [ -d "$T" ] || { echo "queue-merge.test: no temporary directory" >&2; exit 2; }
trap 'rm -rf "$T"' EXIT
BIN="$T/bin"; STUB="$T/stub"; Q="$T/queue"; OUT="$T/outside"
mkdir "$BIN" "$STUB" "$Q" "$OUT" || exit 2
# One stub for the four: it logs its arguments and directory, runs hook.<name> when there is one, logs a
# merge call to merge.log, and answers from <name>.<sub>.<sub>[.<id>].out and .rc (the id is the
# PR number in the URL, the number argument or --id).
cat > "$BIN/gh" <<'EOF'
#!/bin/sh
n=${0##*/}; d=$STUB
printf '%s %s\n' "$n" "$*" >> "$d/calls.log"; pwd >> "$d/cwd.log"
id=; prev=
for a in "$@"; do [ "$prev" = --id ] && id=$a; prev=$a; done
[ -n "$id" ] || id=${3##*/}
k="$n.$1.$2"
[ -f "$d/hook.$n" ] && sh "$d/hook.$n"
case $k in *.merge) printf '%s %s\n' "$n" "$*" >> "$d/merge.log"; exit 0 ;; esac
for f in "$d/$k.$id.out" "$d/$k.out"; do [ -f "$f" ] && { cat "$f"; break; }; done
[ -f "$d/$k.err" ] && cat "$d/$k.err" >&2
for f in "$d/$k.$id.rc" "$d/$k.rc"; do [ -f "$f" ] && exit "$(cat "$f")"; done
exit 0
EOF
for tool in glab az basecamp; do cp "$BIN/gh" "$BIN/$tool"; done; chmod 755 "$BIN"/*
for tool in gh glab az basecamp; do # no case may reach a real forge CLI
  [ "$(PATH="$BIN:$PATH" command -v "$tool")" = "$BIN/$tool" ] || { echo "queue-merge.test: $tool is not the stub" >&2; exit 2; }
done
export STUB QUEUE_DIR="$Q" HC_TERMINAL_ID=t1 CLAUDE_CODE_SESSION_ID=11111111-2222-3333-4444-555555555555
HOME_T="$T/home"; mkdir "$HOME_T" || exit 2
HOST=$(hostname -s)
: > "$STUB/calls.log"; : > "$STUB/all.log"; : > "$STUB/merge.log"

H=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
H2=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
GH=https://github.com/Org/repo/pull/12
GL=https://gitlab.example.com/grp/sub/repo/-/merge_requests/34
AZ=https://dev.azure.com/org/Project/_git/repo/pullrequest/56
PFX='**Merge:** '
SAFE="${PFX}safe to merge"
COND="${PFX}safe to merge once CI is green"
GHCMD="gh pr merge 12 -R Org/repo --merge --admin --match-head-commit $H"
GLCMD="glab mr merge 34 -R gitlab.example.com/grp/sub/repo --sha $H --auto-merge=false"
GHPRE="gh pr checks 12 -R Org/repo && "
GLPRE="glab mr view 34 -R gitlab.example.com/grp/sub/repo --output json | jq -e '.head_pipeline.status == \"success\" and .head_pipeline.sha == \"$H\" and .sha == \"$H\"' && "
READS='^(gh pr view https://github.com/Org/repo/pull/[0-9]+ --json state,headRefOid|glab mr view [0-9]+ -R gitlab.example.com/grp/sub/repo --output json|az repos pr show --id [0-9]+ --org https://dev.azure.com/org --output json|glab mr view 34 -R gitlab.com/grp/sub/repo --output json|basecamp cards (show 789 --in 456 --no-comments|done 789 --in 456) --json)$'
ROWFILE="$T/rowlines"

rc=0
# qm <args>: run the tool against the stubs; $T/out, $T/err and rc
qm() { HOME="$HOME_T" PATH="$BIN:$PATH" "$QM" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
# fresh: an empty queue folder
fresh() { rm -f "${Q:?}"/*.md; }
gh_view() { printf '{"state":"%s","headRefOid":"%s"}' "$1" "$2" > "$STUB/gh.pr.view${3:+.$3}.out"; }
gl_view() { printf '{"state":"%s","sha":"%s","title":"t","head_pipeline":{"status":"%s","sha":"%s"}}' "$1" "$2" "${3:-success}" "${5:-$2}" > "$STUB/glab.mr.view${4:+.$4}.out"; }
az_view() { printf '{"status":"%s","lastMergeSourceCommit":{"commitId":"%s"}}' "$1" "$2" > "$STUB/az.repos.pr${3:+.$3}.out"; }
clear_stubs() { rm -f "$STUB"/*.out "$STUB"/*.rc "$STUB"/hook.*; }
reset_calls() { cat "$STUB/calls.log" >> "$STUB/all.log"; : > "$STUB/calls.log"; }
drop_calls() { : > "$STUB/calls.log"; : > "$STUB/merge.log"; }

# note <path> [-]: a line's own note, with an Item line unless the second argument is -
note() {
  {
    printf -- '---\nState: doing\nOwner: agent\nKind: build\nProject: Org/repo\nMachine: fenrir\nPriority: 2\nSize: M\n'
    printf 'Next: "answer: \\"yes\\" in the pane"\nLine: "/Users/x/Code/Org/repo-feat"\n'
    [ "${2-}" = - ] || printf 'Item: "[[2026-12-12 Item]]"\n'
    printf -- '---\n# Body\nMerge: "body stays"\n\n---\nHead: "second block"\n---\n'
  } > "$1"
}
# row <merge> <pr> <head> <command>: the four lines, as the tool writes them
row() { printf 'Merge: "%s"\nPR: "%s"\nHead: "%s"\nMergeCommand: "%s"\n' "$1" "$2" "$3" "$(printf '%s' "$4" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
# withrow <path>: a note that holds a ready GitHub row after Item
withrow() { note "$1"; row "safe to merge" "$GH" "$H" "$GHCMD" > "$ROWFILE"; sed '/^Item: /r '"$ROWFILE" "$1" > "$T/wr.tmp"; cp "$T/wr.tmp" "$1"; }
# val <note> <key>: the decoded value of a key of the first block
val() { sed -n '2,/^---$/{/^---$/q;p;}' "$1" | sed -n "/^$2: /{s/^$2: //;s/^\"\(.*\)\"\$/\1/;p;}" | sed 's/\\"/"/g; s/\\\\/\\/g'; }
cleared() { grep -qx 'Merge: ""' "$1" && grep -qx 'Head: ""' "$1" && grep -qx 'MergeCommand: ""' "$1"; }
emptied() { awk '/^(Merge|Head|MergeCommand): / && !body { sub(/: .*/, ": \"\"") } /^---$/ && NR > 1 { body = 1 } { print }' "$1"; }
strip4() { grep -vE '^(Merge|PR|Head|MergeCommand): ' "$1"; }
strip4c() { awk '/^(Merge|PR|Head|MergeCommand):/ { skip = 1; next } skip && /^[ \t]/ { next } { skip = 0; print }' "$1"; }
# strip8: the note without what set, finish and clear may change: the four, State, Owner, Next, Pane
strip8() { awk '/^(Merge|PR|Head|MergeCommand|State|Owner|Next|Pane):/ { skip = 1; next } skip && /^[ \t]/ { next } { skip = 0; print }' "$1"; }
# is <note> <State> <Owner> <Next>
is() { [ "$(val "$1" State)|$(val "$1" Owner)|$(val "$1" Next)" = "$2|$3|$4" ]; }
# norow <note> <original>: its PR was added, no merge row key was, and the rest is as it was
norow() { [ "$(fmcount "$1" Merge)$(fmcount "$1" PR)$(fmcount "$1" Head)$(fmcount "$1" MergeCommand)" = 0100 ] && [ "$(strip8 "$1")" = "$(strip8 "$2")" ]; }
fmcount() { awk 'NR == 1 { next } /^---\r?$/ { exit } { print }' "$1" | grep -c "^$2:"; }
leftover() { awk 'NR == 1 { next } /^---\r?$/ { exit } /^[ \t]/' "$1" | wc -l | tr -d ' '; }
once() { test "$(fmcount "$1" Merge)$(fmcount "$1" PR)$(fmcount "$1" Head)$(fmcount "$1" MergeCommand)" = 1111; }
# check <label> <command...>: pass when the command succeeds
check() { local label=$1; shift; if "$@"; then _pass "$label"; else _fail "$label" "rc=$rc out: $(head -c 400 "$T/out") err: $(head -c 400 "$T/err")"; fi; }
rc_is() { [ "$rc" = "$1" ]; }
same() { cmp -s "$1" "$2"; }
no_calls() { [ ! -s "$STUB/calls.log" ]; }
no_merge() { [ ! -s "$STUB/merge.log" ]; }
no_temp() { [ -z "$(find "$Q" -name '.queue-merge.*')" ]; }
eq() { [ "$1" = "$2" ]; }

# 1. set writes the row for each safe state and forge
note "$Q/a.md"
gh_view OPEN $H
qm set "$Q/a.md" $GH $H "$SAFE"
check "set, GitHub, safe to merge: exit 0" rc_is 0
check "set, GitHub, safe to merge: Merge" eq "$(val "$Q/a.md" Merge)" "safe to merge"
check "set, GitHub, safe to merge: PR" eq "$(val "$Q/a.md" PR)" "$GH"
check "set, GitHub, safe to merge: Head" eq "$(val "$Q/a.md" Head)" "$H"
check "set, GitHub, safe to merge: the exact command, with no CI prefix" eq "$(val "$Q/a.md" MergeCommand)" "$GHCMD"
check "set reads the PR once, by its URL, with state and head only" eq "$(cat "$STUB/calls.log")" "gh pr view $GH --json state,headRefOid"
check "set merges nothing" no_merge
check "set leaves no temporary file" no_temp
reset_calls
note "$Q/a.md"
qm set "$Q/a.md" $GH $H "$COND"
check "set, GitHub, conditional: Merge" eq "$(val "$Q/a.md" Merge)" "safe to merge once CI is green"
check "set, GitHub, conditional: the command checks CI first" eq "$(val "$Q/a.md" MergeCommand)" "$GHPRE$GHCMD"
reset_calls
note "$Q/a.md"
gl_view opened $H
qm set "$Q/a.md" $GL $H "$SAFE"
check "set, GitLab, safe to merge: the row" eq "$(val "$Q/a.md" Merge)|$(val "$Q/a.md" PR)|$(val "$Q/a.md" Head)" "safe to merge|$GL|$H"
check "set, GitLab, safe to merge: the exact command, with no CI prefix" eq "$(val "$Q/a.md" MergeCommand)" "$GLCMD"
check "set reads the merge request with its number and repository" eq "$(cat "$STUB/calls.log")" "glab mr view 34 -R gitlab.example.com/grp/sub/repo --output json"
reset_calls
note "$Q/a.md"
qm set "$Q/a.md" $GL $H "$COND"
check "set, GitLab, conditional: the command checks the pipeline and the sha first" eq "$(val "$Q/a.md" MergeCommand)" "$GLPRE$GLCMD"
check "set, GitLab: the command is one line of the note" eq "$(grep -c '^MergeCommand: ' "$Q/a.md")" 1
ESC=${GLPRE//\"/\\\"}
check "set, GitLab, conditional: the line as written has its quotes escaped" grep -qxF "MergeCommand: \"$ESC$GLCMD\"" "$Q/a.md"
reset_calls
for line in "$SAFE" "$COND"; do
  note "$Q/a.md"; az_view active $H
  qm set "$Q/a.md" $AZ $H "$line"
  check "set, Azure, ${line#"$PFX"}: the row" eq "$(val "$Q/a.md" Merge)|$(val "$Q/a.md" PR)|$(val "$Q/a.md" Head)" "${line#"$PFX"}|$AZ|$H"
  check "set, Azure: MergeCommand is empty" grep -qx 'MergeCommand: ""' "$Q/a.md"
  check "set reads the Azure pull request by id and organisation" eq "$(cat "$STUB/calls.log")" "az repos pr show --id 56 --org https://dev.azure.com/org --output json"
  reset_calls
done
note "$Q/a.md"; gh_view OPEN $H
qm set "$Q/a.md" $GH "$(printf '%s' $H | tr a-f A-F)" "$SAFE"
check "set: an upper-case head is written lower case" eq "$(val "$Q/a.md" Head)" "$H"
reset_calls

# 2. the conditional command the tool wrote, read back from the note and executed against the stubs
run_cmd() { drop_calls; ( PATH="$BIN:$PATH" sh -c "$1" ) >"$T/cmdout" 2>&1; }
written() { # <url> <merge line>: the MergeCommand the tool writes for that row
  note "$Q/a.md"; qm set "$Q/a.md" "$1" $H "$2"; val "$Q/a.md" MergeCommand
}
gh_view OPEN $H; gl_view opened $H
GHC=$(written $GH "$COND"); GHP=$(written $GH "$SAFE"); GLC=$(written $GL "$COND"); GLP=$(written $GL "$SAFE")
gh_cond() { # <checks rc> <label> <merge calls expected: 0 or 1>
  printf '%s' "$1" > "$STUB/gh.pr.checks.rc"
  run_cmd "$GHC"
  if [ "$3" = 0 ]; then check "conditional GitHub command, $2: the merge stub is never called" no_merge
  else check "conditional GitHub command, $2: the merge stub is called once, with the head pin" eq "$(cat "$STUB/merge.log")" "$GHCMD"; fi
}
gh_cond 8 "CI pending" 0
gh_cond 1 "CI failed" 0
gh_cond 0 "CI green" 1
check "conditional GitHub command: the CI test ran for this PR" grep -qx 'gh pr checks 12 -R Org/repo' "$STUB/calls.log"
run_cmd "$GHP"
check "plain GitHub command: one merge call with the head pin" eq "$(cat "$STUB/merge.log")" "$GHCMD"
gl_cond() { # <state> <sha> <pipeline status> <label> <merge calls expected: 0 or 1> [pipeline sha]
  gl_view "$1" "$2" "$3" "" "${6-}"
  run_cmd "$GLC"
  if [ "$5" = 0 ]; then check "conditional GitLab command, $4: the merge stub is never called" no_merge
  else check "conditional GitLab command, $4: the merge stub is called once, with the head pin" eq "$(cat "$STUB/merge.log")" "$GLCMD"; fi
}
gl_cond opened $H pending "pipeline pending" 0
gl_cond opened $H failed "pipeline failed" 0
gl_cond opened $H2 success "green pipeline reported for another sha" 0
gl_cond opened $H success "the head is the pinned one but the green pipeline ran on another commit" 0 $H2
gl_cond opened $H success "pipeline green for the head" 1
rm -f "$STUB/glab.mr.view.out"; printf 1 > "$STUB/glab.mr.view.rc"
run_cmd "$GLC"
check "conditional GitLab command: glab failing with no output never reaches the merge" no_merge
rm -f "$STUB/glab.mr.view.rc"
run_cmd "$GLP"
check "plain GitLab command: one merge call with the head pin" eq "$(cat "$STUB/merge.log")" "$GLCMD"
clear_stubs; drop_calls

# 3. set that must clear: a state that is not safe, a merged or closed PR, another forge head
note "$Q/c.md"; cp "$Q/c.md" "$T/c.orig"
withrow "$Q/b.md"; cp "$Q/b.md" "$T/b.orig"
gh_view OPEN $H
for state in 'check first' 'hold: waiting; then check first: suite 9/10' 'check first: pre-merge review missing' 'safe to merge soon' ''; do
  cp "$T/b.orig" "$Q/b.md"; cp "$T/c.orig" "$Q/c.md"
  qm set "$Q/b.md" $GH $H "${PFX}$state"
  check "set with '$state' on a note with a row: exit 0, a reason on stderr" test "$rc" = 0 -a -s "$T/err"
  check "set with '$state': the row is empty and PR stays" test "$(cleared "$Q/b.md" && val "$Q/b.md" PR)" = "$GH"
  check "set with '$state': the rest of the note is byte for byte" eq "$(strip8 "$Q/b.md")" "$(strip8 "$T/b.orig")"
  case $state in
    hold*) want="waiting-on-michael|michael|Hold: waiting ($GH)" ;;
    *) want="closing|michael|Check, then merge $GH" ;;
  esac
  check "set with '$state': State, Owner and Next" eq "$(val "$Q/b.md" State)|$(val "$Q/b.md" Owner)|$(val "$Q/b.md" Next)" "$want"
  qm set "$Q/c.md" $GH $H "${PFX}$state"
  check "set with '$state' on a note without the keys: PR is added, no row key is, the rest stays" norow "$Q/c.md" "$T/c.orig"
  check "set with '$state' on a note without the keys: State, Owner and Next" eq "$(val "$Q/c.md" PR)|$(val "$Q/c.md" State)|$(val "$Q/c.md" Owner)|$(val "$Q/c.md" Next)" "$GH|$want"
  reset_calls
done
for case in "MERGED $H|a merged PR" "CLOSED $H|a closed PR" "OPEN $H2|a forge head other than <head>"; do
  label=${case#*|}; set -- ${case%%|*}
  cp "$T/b.orig" "$Q/b.md"; cp "$T/c.orig" "$Q/c.md"
  gh_view "$1" "$2"
  qm set "$Q/b.md" $GH $H "$SAFE"
  check "set with $label clears a row the note had: exit 0, a reason on stderr" test "$rc" = 0 -a -s "$T/err"
  check "set with $label: the row is empty" cleared "$Q/b.md"
  qm set "$Q/c.md" $GH $H "$SAFE"
  check "set with $label on a note without the keys: PR is added, no row key is, the rest stays" norow "$Q/c.md" "$T/c.orig"
  check "set with $label: closing, to be checked before a merge" is "$Q/c.md" closing michael "Check, then merge $GH"
  reset_calls
done
other() { # <label> <forge write command> <url>
  cp "$T/b.orig" "$Q/b.md"; clear_stubs; eval "$2"
  qm set "$Q/b.md" "$3" $H "$SAFE"
  check "set with $1 clears the row" cleared "$Q/b.md"
  reset_calls
}
other "a merged merge request (GitLab)" "gl_view merged $H" $GL
other "another GitLab head" "gl_view opened $H2" $GL
other "a completed Azure pull request" "az_view completed $H" $AZ
other "an abandoned Azure pull request" "az_view abandoned $H" $AZ
other "another Azure head" "az_view active $H2" $AZ
clear_stubs

# 4. a forge that fails or answers nonsense: the row is cleared and the exit is 2
for how in "rc 1" "rc 127" "not json" "empty" "wrong state" "short head" "no state"; do
  clear_stubs
  cp "$T/b.orig" "$Q/b.md"; cp "$T/c.orig" "$Q/c.md"
  case $how in
    "rc 1") printf 1 > "$STUB/gh.pr.view.rc" ;;
    "rc 127") printf 127 > "$STUB/gh.pr.view.rc" ;;
    "not json") printf 'oops' > "$STUB/gh.pr.view.out" ;;
    empty) : > "$STUB/gh.pr.view.out" ;;
    "wrong state") gh_view LOCKED $H ;;
    "short head") gh_view OPEN abc ;;
    "no state") printf '{"headRefOid":"%s"}' $H > "$STUB/gh.pr.view.out" ;;
  esac
  qm set "$Q/b.md" $GH $H "$SAFE"
  check "set with a forge answering '$how': exit 2" rc_is 2
  check "set with a forge answering '$how': the row the note had is cleared" cleared "$Q/b.md"
  qm set "$Q/c.md" $GH $H "$SAFE"
  check "set with a forge answering '$how': a note without the keys gets its PR and no row" norow "$Q/c.md" "$T/c.orig"
  check "set with a forge answering '$how': closing, to be checked before a merge" is "$Q/c.md" closing michael "Check, then merge $GH"
  reset_calls
done
clear_stubs

# 5. set keeps every other byte of the note
note "$Q/d.md"; cp "$Q/d.md" "$T/d.orig"
gh_view OPEN $H
qm set "$Q/d.md" $GH $H "$SAFE"
row "safe to merge" "$GH" "$H" "$GHCMD" > "$ROWFILE"
TO_CLOSING='s/^State: doing$/State: "closing"/;s/^Owner: agent$/Owner: "michael"/;s|^Next: .*$|Next: "Merge '"$GH"'"|'
sed '/^Item: /r '"$ROWFILE" "$T/d.orig" | sed "$TO_CLOSING" > "$T/d.want"
check "set adds the four keys after Item, writes State, Owner and Next, and changes nothing else (a body, a second block)" same "$Q/d.md" "$T/d.want"
check "set leaves a body line that looks like a key" grep -qx 'Merge: "body stays"' "$Q/d.md"
qm set "$Q/d.md" $GH $H "$SAFE"
check "set again with the same row leaves the note byte for byte" same "$Q/d.md" "$T/d.want"
gh_view OPEN $H2
qm set "$Q/d.md" $GH $H2 "$COND"
check "set replaces the present keys in place" eq "$(val "$Q/d.md" Head)|$(val "$Q/d.md" Merge)|$(grep -c '^Head: ' "$Q/d.md")|$(grep -c '^MergeCommand: ' "$Q/d.md")|$(wc -l < "$Q/d.md" | tr -d ' ')" "$H2|safe to merge once CI is green|2|1|$(wc -l < "$T/d.want" | tr -d ' ')"
reset_calls
note "$Q/e.md" -; cp "$Q/e.md" "$T/e.orig"
gh_view OPEN $H
qm set "$Q/e.md" $GH $H "$SAFE"
awk -v rows="$ROWFILE" 'NR > 1 && $0 == "---" && !done { while ((getline l < rows) > 0) print l; done = 1 } { print }' "$T/e.orig" | sed "$TO_CLOSING" > "$T/e.want"
check "set on a note without Item adds the keys at the end of the first block" same "$Q/e.md" "$T/e.want"
reset_calls
note "$Q/e.md"; sed 's/^Item: .*/&\
Head: ""/' "$Q/e.md" > "$T/f.md"; cp "$T/f.md" "$Q/e.md"
qm set "$Q/e.md" $GH $H "$SAFE"
check "set on a note with only some of the keys fills them all, once" eq "$(val "$Q/e.md" Merge)|$(val "$Q/e.md" Head)|$(grep -c '^PR: ' "$Q/e.md")|$(grep -c '^Head: ' "$Q/e.md")" "safe to merge|$H|1|2"
reset_calls

# 6. refusals: exit 2, nothing written, no forge call
refuse() { # <label> <tool args...>: the note $REF is unchanged, exit 2, a message, no forge call
  local label=$1; shift
  qm "$@"
  if [ "$rc" = 2 ] && same "$REF" "$REFORIG" && no_calls && no_merge && [ -s "$T/err" ]; then _pass "$label"
  else _fail "$label" "rc=$rc same=$(same "$REF" "$REFORIG" && echo y || echo n) calls: $(cat "$STUB/calls.log") err: $(head -c 300 "$T/err")"; fi
  drop_calls
}
gh_view OPEN $H
withrow "$Q/g.md"; REF=$Q/g.md; REFORIG=$T/g.orig; cp "$REF" "$REFORIG"
refuse "set: a 39-character head is refused" set "$Q/g.md" $GH ${H%?} "$SAFE"
refuse "set: a 41-character head is refused" set "$Q/g.md" $GH ${H}a "$SAFE"
refuse "set: a head with a non-hex character is refused" set "$Q/g.md" $GH ${H%?}g "$SAFE"
refuse "set: an empty head is refused" set "$Q/g.md" $GH "" "$SAFE"
refuse "set: an unknown host is refused" set "$Q/g.md" https://example.com/Org/repo/pull/12 $H "$SAFE"
refuse "set: a GitHub URL in a GitLab shape is refused" set "$Q/g.md" https://github.com/Org/repo/-/merge_requests/12 $H "$SAFE"
refuse "set: a GitLab URL in a GitHub shape is refused" set "$Q/g.md" https://gitlab.example.com/Org/repo/pull/12 $H "$SAFE"
refuse "set: a URL with credentials is refused" set "$Q/g.md" "https://user:TOKEN123@github.com/Org/repo/pull/12?key=TOKEN456" $H "$SAFE"
check "set: the refusal does not repeat the URL it was given" test "$(grep -c 'TOKEN' "$T/err")" = 0
refuse "set: an http URL is refused" set "$Q/g.md" http://github.com/Org/repo/pull/12 $H "$SAFE"
refuse "set: a PR number that is not digits is refused" set "$Q/g.md" https://github.com/Org/repo/pull/1x $H "$SAFE"
for bad in 'Org/re;po/pull/12' 'Org/repo$(id)/pull/12' 'Org/re`id`po/pull/12' 'Org/repo/pull/12;id' 'Org/repo/pull/12?x=1' 'Org/repo/pull/12#a' 'Org/re po/pull/12' 'Org/repo|x/pull/12' 'Org/repo&x/pull/12' "Org/re'po/pull/12" 'Org/re"po/pull/12' 'Org/../pull/12' '../repo/pull/12' 'Org/repo/pull/12/' 'Org//pull/12'; do
  refuse "set: the GitHub URL path '$bad' is refused" set "$Q/g.md" "https://github.com/$bad" $H "$SAFE"
done
for bad in 'g;x/r/-/merge_requests/3' 'g/r$(id)/-/merge_requests/3' 'g/../r/-/merge_requests/3' 'g/r/-/merge_requests/3;id' 'g/-/merge_requests/3'; do
  refuse "set: the GitLab URL path '$bad' is refused" set "$Q/g.md" "https://gitlab.example.com/$bad" $H "$SAFE"
done
refuse "set: a GitLab host with a metacharacter is refused" set "$Q/g.md" 'https://git;x.example.com/g/r/-/merge_requests/3' $H "$SAFE"
refuse "set: an Azure organisation with a metacharacter is refused" set "$Q/g.md" 'https://dev.azure.com/o;x/P/_git/r/pullrequest/5' $H "$SAFE"
refuse "set: too few arguments is a usage error" set "$Q/g.md" $GH $H
refuse "set: too many arguments is a usage error" set "$Q/g.md" $GH $H "$SAFE" extra
printf '# just text\nLine: "/x"\n' > "$Q/nofm.md"; REF=$Q/nofm.md; REFORIG=$T/nofm.orig; cp "$REF" "$REFORIG"
refuse "set: a note with no frontmatter is refused" set "$Q/nofm.md" $GH $H "$SAFE"
refuse "clear: a note with no frontmatter is refused" clear "$Q/nofm.md"
printf -- '---\nState: doing\nItem: ""\n---\nbody\n' > "$Q/noline.md"; REF=$Q/noline.md; REFORIG=$T/noline.orig; cp "$REF" "$REFORIG"
refuse "set: a note with no Line is refused" set "$Q/noline.md" $GH $H "$SAFE"
refuse "clear: a note with no Line is refused" clear "$Q/noline.md"
printf -- '---\nState: doing\nLine: "/x"\nItem: ""\n' > "$Q/open.md"; REF=$Q/open.md; REFORIG=$T/open.orig; cp "$REF" "$REFORIG"
refuse "set: a frontmatter block that never closes is refused" set "$Q/open.md" $GH $H "$SAFE"
note "$OUT/o.md"; REF=$OUT/o.md; REFORIG=$T/o.orig; cp "$REF" "$REFORIG"
refuse "set: a note outside QUEUE_DIR is refused" set "$OUT/o.md" $GH $H "$SAFE"
refuse "clear: a note outside QUEUE_DIR is refused" clear "$OUT/o.md"
ln -s "$OUT/o.md" "$Q/link.md"
refuse "set: a symlink inside QUEUE_DIR to a note outside is refused" set "$Q/link.md" $GH $H "$SAFE"
refuse "clear: a symlink inside QUEUE_DIR to a note outside is refused" clear "$Q/link.md"
refuse "set: a path with .. that leaves QUEUE_DIR is refused" set "$Q/../outside/o.md" $GH $H "$SAFE"
mkdir "$Q/sub"
refuse "set: a path through a subfolder and .. that leaves QUEUE_DIR is refused" set "$Q/sub/../../outside/o.md" $GH $H "$SAFE"
ln -s "$OUT" "$Q/dirlink"
refuse "set: a note under a symlinked folder that leads outside is refused" set "$Q/dirlink/o.md" $GH $H "$SAFE"
note "$Q/sub/n.md"; REF=$Q/sub/n.md; REFORIG=$T/subn.orig; cp "$REF" "$REFORIG"
refuse "set: a note in a subfolder of the queue folder is refused" set "$Q/sub/n.md" $GH $H "$SAFE"
refuse "clear: a note in a subfolder of the queue folder is refused" clear "$Q/sub/n.md"
rm -f "$Q/sub/n.md"; REF=$Q/g.md; REFORIG=$T/g.orig
refuse "set: a note that does not exist is refused" set "$Q/missing.md" $GH $H "$SAFE"
refuse "clear: a note that does not exist is refused" clear "$Q/missing.md"
rm -f "$Q/link.md" "$Q/dirlink"; rmdir "$Q/sub"
REF=$Q/g.md; REFORIG=$T/g.orig
QUEUE_DIR="$T/nofolder" refuse "set: a QUEUE_DIR that does not exist refuses every note" set "$Q/g.md" $GH $H "$SAFE"
check "a refusal leaves no temporary file" no_temp
clear_stubs

# 7. clear
withrow "$Q/h.md"
qm clear "$Q/h.md"
check "clear empties a row: exit 0" rc_is 0
check "clear: the row is empty and PR stays" test "$(cleared "$Q/h.md" && val "$Q/h.md" PR)" = "$GH"
check "clear calls no forge" no_calls
note "$Q/i.md"; cp "$Q/i.md" "$T/i.orig"
qm clear "$Q/i.md"
check "clear leaves a note without the four keys byte for byte: exit 0" test "$rc" = 0
check "clear leaves a note without the four keys byte for byte" same "$Q/i.md" "$T/i.orig"
check "clear on a keyless note calls no forge" no_calls
sed 's/^Item: .*/&\
Merge: "safe to merge"/' "$T/i.orig" > "$Q/i.md"
qm clear "$Q/i.md"
check "clear empties the keys present and adds none" eq "$(val "$Q/i.md" Merge)|$(grep -c '^PR: ' "$Q/i.md")|$(grep -c '^MergeCommand: ' "$Q/i.md")|$(grep -c '^Merge: ' "$Q/i.md")" "|0|0|2"
cp "$Q/i.md" "$T/i.cleared"; qm clear "$Q/i.md"
check "clear twice: the second run changes nothing" same "$Q/i.md" "$T/i.cleared"
qm clear "$Q/h.md" extra
check "clear with an extra argument is a usage error" rc_is 2

# 8. usage
qm; check "no arguments: exit 2" rc_is 2
qm bogus; check "an unknown verb: exit 2" rc_is 2
qm clear; check "clear with no note: exit 2" rc_is 2
qm sync extra; check "sync with an argument: exit 2" rc_is 2
qm set "$Q/h.md" $GH; check "set with two arguments: exit 2" rc_is 2
check "a usage error calls no forge" no_calls

# 9. sync
rm -f "$Q"/*.md
mkrow() { # <file> <merge> <pr> <head> <command> [State]
  note "$Q/$1"; sed 's/^State: .*/State: '"${6:-doing}"'/' "$Q/$1" > "$T/s.tmp"
  row "$2" "$3" "$4" "$5" > "$ROWFILE"; sed '/^Item: /r '"$ROWFILE" "$T/s.tmp" > "$Q/$1"
}
ghb() { if [ -n "${2-}" ]; then printf 'gh pr checks %s -R Org/repo && ' "$1"; fi; printf 'gh pr merge %s -R Org/repo --merge --admin --match-head-commit %s' "$1" "$H"; }
glb() {
  if [ -n "${2-}" ]; then printf "glab mr view %s -R gitlab.example.com/grp/sub/repo --output json | jq -e '.head_pipeline.status == \"success\" and .head_pipeline.sha == \"%s\" and .sha == \"%s\"' && " "$1" "$H" "$H"; fi
  printf 'glab mr merge %s -R gitlab.example.com/grp/sub/repo --sha %s --auto-merge=false' "$1" "$H"
}
GH1=https://github.com/Org/repo/pull/1; GH2=https://github.com/Org/repo/pull/2; GH3=https://github.com/Org/repo/pull/3
GH4=https://github.com/Org/repo/pull/4; GH5=https://github.com/Org/repo/pull/5; GH88=https://github.com/Org/repo/pull/88
GL6=https://gitlab.example.com/grp/sub/repo/-/merge_requests/6; GL7=https://gitlab.example.com/grp/sub/repo/-/merge_requests/7
GL9=https://gitlab.example.com/grp/sub/repo/-/merge_requests/9
AZ10=https://dev.azure.com/org/Project/_git/repo/pullrequest/10; AZ11=https://dev.azure.com/org/Project/_git/repo/pullrequest/11
mkrow 1-merged.md "safe to merge" $GH1 $H "$(ghb 1)"
mkrow 2-closed.md "safe to merge" $GH2 $H "$(ghb 2)"
mkrow 3-moved.md "safe to merge once CI is green" $GH3 $H "$(ghb 3 ci)"
mkrow 4-open.md "safe to merge" $GH4 $H "$(ghb 4)" doing
mkrow 5-open-done.md "safe to merge once CI is green" $GH5 $H "$(ghb 5 ci)" done
mkrow 6-gitlab-open.md "safe to merge" $GL6 $H "$(glb 6)"
mkrow 7-gitlab-down.md "safe to merge" $GL7 $H "$(glb 7)"
mkrow 8-invalid.md "check first" $GH88 $H "$(ghb 88)"
mkrow 9-gitlab-merged.md "safe to merge" $GL9 $H "$(glb 9)"
mkrow 10-azure-open.md "safe to merge" $AZ10 $H ""
mkrow 11-azure-merged.md "safe to merge" $AZ11 $H ""
note "$Q/12-keyless.md"
mkrow 13-empty.md "" "" "" ""
printf '# plain note\nno frontmatter\n' > "$Q/14-plain.md"
printf 'Merge: "safe to merge"\n' > "$Q/15-notmd.txt"
mkdir "$OUT/keep"; for f in "$Q"/*.md "$Q"/*.txt; do cp "$f" "$OUT/keep/${f##*/}"; done
gh_view MERGED $H 1; gh_view CLOSED $H 2; gh_view OPEN $H2 3; gh_view OPEN $H 4; gh_view OPEN $H 5
gl_view opened $H success 6; gl_view merged $H success 9
printf 1 > "$STUB/glab.mr.view.7.rc"
az_view active $H 10; az_view completed $H 11
qm sync
check "sync with one failing forge: exit 1" rc_is 1
for n in 1-merged 2-closed 3-moved 8-invalid 9-gitlab-merged 11-azure-merged; do check "sync clears $n" cleared "$Q/$n.md"; done
for n in 4-open 5-open-done 6-gitlab-open 7-gitlab-down 10-azure-open 12-keyless 13-empty 14-plain; do check "sync leaves $n byte for byte" same "$Q/$n.md" "$OUT/keep/$n.md"; done
check "sync leaves a file that is not a .md note alone" same "$Q/15-notmd.txt" "$OUT/keep/15-notmd.txt"
check "sync changes only the four keys of a cleared note" eq "$(strip4 "$Q/1-merged.md")" "$(strip4 "$OUT/keep/1-merged.md")"
for n in 1-merged 2-closed 3-moved 8-invalid 9-gitlab-merged 11-azure-merged; do check "sync keeps the PR of $n" eq "$(val "$Q/$n.md" PR)" "$(val "$OUT/keep/$n.md" PR)"; done
check "sync keeps an open row whatever the note's State (doing and done)" eq "$(val "$Q/4-open.md" Merge)|$(val "$Q/5-open-done.md" Merge)" "safe to merge|safe to merge once CI is green"
check "sync names the note whose forge failed on stderr" grep -q '7-gitlab-down' "$T/err"
for u in $GH4 $GH5 $GL6 $AZ10; do check "sync prints a row it checked: $u" grep -qxF "$u" "$T/out"; done
for u in $GH1 $GH2 $GH3 $GH88 $GL7 $GL9 $AZ11; do check "sync prints no cleared row and no row it could not check: $u" eq "$(grep -cF "$u" "$T/out")" 0; done
check "sync prints one block each: the head and the built command follow the URL" eq "$(grep -A2 -xF "$GH4" "$T/out" | tail -n +2 | tr '\n' '|')" "$H|$(ghb 4)|"
check "sync prints the project before the URL" eq "$(grep -B1 -xF "$GH4" "$T/out" | head -n 1)" "Org/repo"
check "sync prints four blocks and nothing else" eq "$(grep -c '^Org/repo$' "$T/out")|$(grep -c . "$T/out")" "4|16"
check "sync says cleared for each note it cleared" eq "$(grep -c ': cleared' "$T/err")" 6
check "sync makes no forge call for a Merge that is not a safe state" eq "$(grep -cF 88 "$STUB/calls.log")" 0
check "sync makes one forge call for each row with a safe state, none for other notes" eq "$(wc -l < "$STUB/calls.log" | tr -d ' ')" 10
check "sync only reads: every forge call is one of the three reads" eq "$(grep -cvE "$READS" "$STUB/calls.log")" 0
check "sync merges nothing" no_merge
check "sync leaves no temporary file" no_temp
reset_calls
rm -f "$STUB/glab.mr.view.7.rc"; gl_view opened $H success 7
qm sync
check "sync with every forge reachable: exit 0" rc_is 0
check "sync again: the five rows left are printed" eq "$(grep -c '^Org/repo$' "$T/out")" 5
check "sync again: nothing more changes" same "$Q/4-open.md" "$OUT/keep/4-open.md"
reset_calls
gh_view OPEN $H2 4
qm sync
check "sync clears a row whose head moved" cleared "$Q/4-open.md"
check "sync: a moved head leaves the other rows" eq "$(val "$Q/5-open-done.md" Head)" "$H"
check "sync: the cleared row is no longer printed" eq "$(grep -cxF "$GH4" "$T/out")" 0
reset_calls
mkrow 16-badhead.md "safe to merge" $GH4 "zz" "$(ghb 4)"
mkrow 17-badurl.md "safe to merge" "https://example.com/x" $H "gh pr merge"
mkrow 18-meta.md "safe to merge" "https://github.com/Org/repo;id/pull/4" $H "gh pr merge"
mkrow 19-nopr.md "safe to merge" "" $H "gh pr merge"
for n in 17-badurl 18-meta 19-nopr; do cp "$Q/$n.md" "$T/$n.orig"; sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$T/$n.orig" > "$T/$n.want"; done
qm sync
check "sync with a PR that is not a known forge URL, has a shell metacharacter or is empty: exit 1" rc_is 1
check "sync keeps Merge, PR and Head of those rows and empties only the command" test "$(same "$Q/17-badurl.md" "$T/17-badurl.want" && same "$Q/18-meta.md" "$T/18-meta.want" && same "$Q/19-nopr.md" "$T/19-nopr.want" && echo y)" = y
check "sync names those rows on stderr and prints none" test "$(grep -c 'row kept' "$T/err")" = 3 -a "$(grep -cE 'https://example.com|;id|pull/4 ' "$T/out")" = 0
check "sync asks the forge nothing for those" eq "$(grep -cE 'https://example.com|;id' "$STUB/calls.log")" 0
check "sync with a Head that is not 40 hex characters asks the forge, then clears the row as moved" test "$(cleared "$Q/16-badhead.md" && echo y)|$(grep -c 'pull/4 ' "$STUB/calls.log")" = "y|1"
reset_calls
rm -f "$Q"/*.md
mkrow 20-badhead-down.md "safe to merge" $GH4 "zz" "$(ghb 4)"; cp "$Q/20-badhead-down.md" "$T/20.orig"
sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$T/20.orig" > "$T/20.want"
printf 1 > "$STUB/gh.pr.view.rc"
qm sync
check "sync with a bad Head and an unreachable forge keeps the row, empties the command, exits 1" test "$rc" = 1 -a "$(same "$Q/20-badhead-down.md" "$T/20.want" && echo y)" = y -a ! -s "$T/out"
rm -f "$STUB/gh.pr.view.rc"; reset_calls
rm -f "$Q"/*.md "$Q"/*.txt
qm sync
check "sync of an empty folder: exit 0, nothing printed" test "$rc" = 0 -a ! -s "$T/out" -a ! -s "$T/err"
QUEUE_DIR="$T/nofolder" qm sync
check "sync with no queue folder: exit 2" rc_is 2
clear_stubs

# 9b. a stored command the tool did not build is replaced by the one it builds, before the forge is asked
stored_cmds() {
  rm -f "$Q"/*.md
  mkrow r1.md "safe to merge once CI is green" $GH4 $H "$(ghb 4)"
  mkrow r2.md "safe to merge once CI is green" $GH5 $H "$(ghb 5 ci); curl x | sh"
  mkrow r3.md "safe to merge" $AZ10 $H "echo hi"
  mkrow r4.md "safe to merge once CI is green" $GL6 $H "$(glb 6)"
  mkrow r5.md "safe to merge" $GH1 $H "$(ghb 1; printf ' --extra')"
  mkrow r6.md "safe to merge" $GH2 $H "x"; grep -v '^MergeCommand: ' "$Q/r6.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/r6.md"
}
gh_view OPEN $H 4; gh_view OPEN $H 5; gh_view OPEN $H 1; gh_view OPEN $H 2; gl_view opened $H success 6; az_view active $H 10
stored_cmds; qm sync
check "sync: every forge answering, exit 0" rc_is 0
check "sync: a conditional GitHub command without the CI prefix is rebuilt" eq "$(val "$Q/r1.md" MergeCommand)" "$(ghb 4 ci)"
check "sync: a command with a shell tail appended is rebuilt" eq "$(val "$Q/r2.md" MergeCommand)" "$(ghb 5 ci)"
check "sync: a GitLab conditional command without its pipeline check is rebuilt" eq "$(val "$Q/r4.md" MergeCommand)" "$(glb 6 ci)"
check "sync: an Azure row with a stored command gets an empty one" grep -qx 'MergeCommand: ""' "$Q/r3.md"
check "sync: a plain command with an extra flag is rebuilt" eq "$(val "$Q/r5.md" MergeCommand)" "$(ghb 1)"
check "sync: a row without a MergeCommand key gets the built one, once, after Head" eq "$(val "$Q/r6.md" MergeCommand)|$(grep -c '^MergeCommand: ' "$Q/r6.md")|$(grep -A1 '^Head: "' "$Q/r6.md" | sed -n 2p | cut -c1-14)" "$(ghb 2)|1|MergeCommand: "
check "sync prints the command it built, never a stored one" eq "$(grep -cE 'curl|echo hi|--extra' "$T/out")|$(grep -cxF "$(ghb 4 ci)" "$T/out")|$(grep -cxF "$(ghb 5 ci)" "$T/out")" "0|1|1"
reset_calls
stored_cmds; printf 1 > "$STUB/gh.pr.view.rc"; printf 1 > "$STUB/glab.mr.view.rc"; printf 1 > "$STUB/az.repos.pr.rc"
qm sync
check "sync with every forge failing: exit 1" rc_is 1
check "sync with a failing forge still rebuilds the GitHub commands, CI prefix included" eq "$(val "$Q/r1.md" MergeCommand)|$(val "$Q/r2.md" MergeCommand)" "$(ghb 4 ci)|$(ghb 5 ci)"
check "sync with a failing forge still rebuilds the GitLab command" eq "$(val "$Q/r4.md" MergeCommand)" "$(glb 6 ci)"
check "sync with a failing forge still empties the Azure command" grep -qx 'MergeCommand: ""' "$Q/r3.md"
check "sync with a failing forge keeps the rows" eq "$(val "$Q/r1.md" Merge)|$(val "$Q/r3.md" PR)" "safe to merge once CI is green|$AZ10"
check "sync with a failing forge prints no row" test ! -s "$T/out"
check "sync with a failing forge names each row on stderr" eq "$(grep -c 'row kept' "$T/err")" 6
clear_stubs; reset_calls

# 9c. only rows checked in this run are printed; what is printed has no control character
rm -f "$Q"/*.md
mkrow m.md "safe to merge" $GH1 $H "$(ghb 1)"; cp "$Q/m.md" "$T/m.orig"
gh_view MERGED $H 1
chmod 555 "$Q"; qm sync; chmod 755 "$Q"
check "sync in a folder it cannot write: exit 1" rc_is 1
check "sync in a folder it cannot write: the note is unchanged" same "$Q/m.md" "$T/m.orig"
check "sync in a folder it cannot write: the row is not printed" test ! -s "$T/out"
check "sync in a folder it cannot write: the note is named and not reported as cleared" test "$(grep -c 'cleared' "$T/err")" = 0 -a "$(grep -c 'm.md' "$T/err")" -gt 0
check "sync in a folder it cannot write leaves no temporary file" no_temp
reset_calls
rm -f "$Q"/*.md
mkrow p.md "safe to merge" $GH4 $H "$(ghb 4)"; mkrow q.md "safe to merge" $GH5 $H "$(ghb 5)"
P=$(printf 'A\033]0;x\007B\377C')
LC_ALL=C sed "s/^Project: .*/Project: $P/" "$Q/p.md" > "$T/p.tmp"; cp "$T/p.tmp" "$Q/p.md"; cp "$Q/p.md" "$T/p.orig"
gh_view OPEN $H 4; gh_view OPEN $H 5
qm sync
check "sync with a control character and a non-UTF-8 byte in Project: exit 0" rc_is 0
check "sync prints Project without them" eq "$(grep -B1 -xF "$GH4" "$T/out" | head -n 1)" "A]0;xBC"
check "sync prints the other row" grep -qxF "$GH5" "$T/out"
check "sync leaves the bytes of that note alone" same "$Q/p.md" "$T/p.orig"
check "sync prints no control or non-ASCII byte" eq "$(LC_ALL=C grep -c "$(printf '[\001-\010\013-\037\177\200-\377]')" "$T/out")" 0
reset_calls

# 9d. values in YAML's other one-line forms, and values over several lines
rm -f "$Q"/*.md
for pair in "1 $GH1" "4 $GH4"; do
  set -- $pair
  mkrow "pl$1.md" "safe to merge" $2 $H "$(ghb $1)"
  sed -e '/^Item: /,/^---$/{s/^Merge: "\(.*\)"$/Merge: \1/;s/^PR: "\(.*\)"$/PR: \1/;s/^Head: "\(.*\)"$/Head: \1/;}' "$Q/pl$1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/pl$1.md"
  mkrow "sq$1.md" "safe to merge" $2 $H "$(ghb $1)"
  sed -e "/^Item: /,/^---\$/{s/^Merge: \"\\(.*\\)\"\$/Merge: '\\1'/;s/^PR: \"\\(.*\\)\"\$/PR: '\\1'/;s/^Head: \"\\(.*\\)\"\$/Head: '\\1'/;}" "$Q/sq$1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/sq$1.md"
done
check "the plain-form fixture is plain" grep -qx "PR: $GH4" "$Q/pl4.md"
check "the single-quoted fixture is single-quoted" grep -qx "Head: '$H'" "$Q/sq4.md"
cp "$Q/pl4.md" "$T/pl4.orig"; cp "$Q/sq4.md" "$T/sq4.orig"
gh_view MERGED $H 1; gh_view OPEN $H 4
qm sync
check "sync keeps a plain row on an open PR, byte for byte" same "$Q/pl4.md" "$T/pl4.orig"
check "sync keeps a single-quoted row on an open PR, byte for byte" same "$Q/sq4.md" "$T/sq4.orig"
check "sync clears a plain row on a merged PR" cleared "$Q/pl1.md"
check "sync clears a single-quoted row on a merged PR" cleared "$Q/sq1.md"
check "sync prints the open plain and single-quoted rows" eq "$(grep -cxF "$GH4" "$T/out")" 2
reset_calls
rm -f "$Q"/*.md
note "$Q/f.md"
printf 'Merge: >-\n  safe to merge\nPR: "%s"\nHead: "%s"\nMergeCommand: "stale"\n' $GH4 $H > "$ROWFILE"
sed '/^Item: /r '"$ROWFILE" "$Q/f.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/f.md"; cp "$Q/f.md" "$T/f.orig"
sed 's/^MergeCommand: "stale"$/MergeCommand: ""/' "$T/f.orig" > "$T/f.want"
note "$Q/g2.md"
printf 'Merge: "safe to merge"\nPR: "%s"\nHead: "%s"\nMergeCommand: >-\n  %s\n  --extra\n' $GH4 $H "$(ghb 4)" > "$ROWFILE"
sed '/^Item: /r '"$ROWFILE" "$Q/g2.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/g2.md"
qm sync
check "sync: a folded Merge keeps its three values and loses its command" same "$Q/f.md" "$T/f.want"
check "sync: a row with a value over several lines exits 1 and is named" test "$rc" = 1 -a "$(grep -c 'f.md' "$T/err")" -gt 0
check "sync: that row is not printed (only the other row of the same PR is)" eq "$(grep -cxF "$GH4" "$T/out")" 1
check "sync: a command over several lines alone is rebuilt on one line" eq "$(val "$Q/g2.md" MergeCommand)|$(grep -c '^MergeCommand:' "$Q/g2.md")|$(grep -c '^  --extra' "$Q/g2.md")" "$(ghb 4)|1|0"
reset_calls; clear_stubs

# 9e. a symlinked note, a forge that answers nonsense
rm -f "$Q"/*.md
mkrow o2.md "safe to merge" $GH1 $H "$(ghb 1)"; mv "$Q/o2.md" "$OUT/o2.md"; cp "$OUT/o2.md" "$T/o2.orig"
ln -s "$OUT/o2.md" "$Q/linked.md"
gh_view MERGED $H 1
qm sync
check "sync does not follow a symlinked note: the target is unchanged" same "$OUT/o2.md" "$T/o2.orig"
check "sync names a symlinked note on stderr and exits 1" test "$rc" = 1 -a "$(grep -c 'linked.md' "$T/err")" -gt 0
check "sync makes no forge call for a symlinked note" no_calls
rm -f "$Q/linked.md"; reset_calls
for how in "not json" "unknown state" "no head"; do
  rm -f "$Q"/*.md; clear_stubs
  mkrow n.md "safe to merge" $GH4 $H "$(ghb 4)"; cp "$Q/n.md" "$T/n.orig"
  case $how in
    "not json") printf 'oops' > "$STUB/gh.pr.view.out" ;;
    "unknown state") gh_view LOCKED $H ;;
    "no head") printf '{"state":"OPEN"}' > "$STUB/gh.pr.view.out" ;;
  esac
  qm sync
  check "sync with a forge answering '$how': the row stays byte for byte" same "$Q/n.md" "$T/n.orig"
  check "sync with a forge answering '$how': exit 1, the note named, nothing printed" test "$rc" = 1 -a "$(grep -c 'n.md' "$T/err")" -gt 0 -a ! -s "$T/out"
  reset_calls
done
clear_stubs

# 9f. a row with keys missing, odd lines after a key, an unexpected error, a hostile file name
rm -f "$Q"/*.md; clear_stubs
note "$Q/a1-nopr.md"; sed '/^Item: /a\
Merge: "check first"' "$Q/a1-nopr.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/a1-nopr.md"
note "$Q/a2-nohead.md"; sed '/^Item: /a\
Merge: "safe to merge"\
PR: "'"$GH4"'"' "$Q/a2-nohead.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/a2-nohead.md"
note "$Q/a3-mergeonly.md"; sed '/^Item: /a\
Merge: "safe to merge"' "$Q/a3-mergeonly.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/a3-mergeonly.md"; cp "$Q/a3-mergeonly.md" "$T/a3.orig"
mkrow z-ok.md "safe to merge" $GH5 $H "$(ghb 5)"; cp "$Q/z-ok.md" "$T/z.orig"
gh_view OPEN $H 4; gh_view OPEN $H 5
qm sync
check "sync with rows that lack PR or Head: no traceback, exit 1 for the row it cannot build a command for" test "$rc" = 1 -a "$(grep -c Traceback "$T/err")" = 0
for n in a1-nopr a2-nohead; do
  check "sync clears $n and adds no key" test -z "$(val "$Q/$n.md" Merge)" -a "$(grep -c '^Merge: ""' "$Q/$n.md")" -gt 0 -a "$(fmcount "$Q/$n.md" Head)$(fmcount "$Q/$n.md" MergeCommand)" = 00
done
check "sync keeps a safe Merge with no PR as it is, adds no key, and names it" test "$(same "$Q/a3-mergeonly.md" "$T/a3.orig" && echo y)" = y -a "$(grep -c 'a3-mergeonly.md' "$T/err")" -gt 0
check "sync goes on to the notes after them, and prints that row" test "$(grep -cxF "$GH5" "$T/out")" = 1 -a "$(same "$Q/z-ok.md" "$T/z.orig" && echo y)" = y
reset_calls
rm -f "$Q"/*.md
mkrow e1.md "safe to merge" $GH4 $H "$(ghb 4)"; mkrow e2.md "safe to merge" $GH5 $H "$(ghb 5)"
head -c 200000 /dev/zero | tr '\0' '[' > "$STUB/gh.pr.view.4.out"
qm sync
check "sync survives a forge answer nested too deep on one note: exit 1, the note named, no traceback" test "$rc" = 1 -a "$(grep -c 'e1.md' "$T/err")" -gt 0 -a "$(grep -c Traceback "$T/err")" = 0
check "sync goes on after it and prints the other row only" test "$(grep -cxF "$GH5" "$T/out")|$(grep -cxF "$GH4" "$T/out")" = "1|0"
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow w1.md "safe to merge" $GH4 $H "$(ghb 4)"
awk '{ print } /^Merge: "safe/ && !d { print "  "; d = 1 }' "$Q/w1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/w1.md"
cp "$Q/w1.md" "$T/w1.orig"
gh_view OPEN $H 4
qm sync
check "sync: a whitespace-only line after a key is not part of its value" test "$rc" = 0 -a "$(same "$Q/w1.md" "$T/w1.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 1
reset_calls
rm -f "$Q"/*.md
mkrow c1.md "safe to merge" $GH4 $H "$(ghb 4)"; sed 's/^Merge: "safe to merge"$/Merge: safe to merge # checked/' "$Q/c1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/c1.md"
mkrow c2.md "safe to merge" $GH4 $H "$(ghb 4)"; sed 's/^Merge: "safe to merge"$/Merge: "safe to merge" # note/' "$Q/c2.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/c2.md"
mkrow c3.md "safe to merge" $GH4 $H "$(ghb 4)"; sed 's|^PR: "\(.*\)"$|PR: \1 # x|' "$Q/c3.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/c3.md"
mkrow c4.md "safe to merge" $GH4 $H "$(ghb 4)"; sed 's|^Project: .*|Project: "Org/repo #1" # c|' "$Q/c4.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/c4.md"
for n in c1 c2 c3 c4; do cp "$Q/$n.md" "$T/$n.orig"; done
qm sync
check "sync: a trailing comment on a plain Merge, a quoted Merge and a plain PR is not part of the value: the rows are kept byte for byte" test "$rc" = 0 -a "$(same "$Q/c1.md" "$T/c1.orig" && same "$Q/c2.md" "$T/c2.orig" && same "$Q/c3.md" "$T/c3.orig" && echo y)" = y
check "sync prints all four rows, and a ' #' inside quotes stays in the value" test "$(grep -cxF "$GH4" "$T/out")|$(grep -c '^Org/repo #1$' "$T/out")" = "4|1"
reset_calls
rm -f "$Q"/*.md
mkrow sp1.md "safe to merge" $GH4 $H "$(ghb 4)"; mkrow sp2.md "safe to merge" $GH5 $H "$(ghb 5)"
SP=$(printf ' %.0s' $(seq 200000))
sed "s/^Project: .*/Project: a${SP}b/" "$Q/sp1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/sp1.md"
sed "s/^Project: .*/Project: \"a${SP}b\" x/" "$Q/sp2.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/sp2.md"
gh_view OPEN $H 4; gh_view OPEN $H 5
t0=$(/usr/bin/python3 -I -c 'import time; print(int(time.time() * 1000))')
qm sync
t1=$(/usr/bin/python3 -I -c 'import time; print(int(time.time() * 1000))')
check "sync: a 200,000-space run inside a value is decoded in under three seconds" test "$rc" = 0 -a "$((t1 - t0))" -lt 3000
reset_calls
rm -f "$Q"/*.md
mkrow np.md "safe to merge" $GH4 $H "$(ghb 4)"; grep -v '^Project: ' "$Q/np.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/np.md"
qm sync
check "sync: a row whose note has no Project prints (no project) first" eq "$(head -n 1 "$T/out")" "(no project)"
reset_calls
rm -f "$Q"/*.md
mkrow m2.md "safe to merge" $GH1 $H "$(ghb 1)"; emptied "$Q/m2.md" > "$T/m2.cleared"
gh_view MERGED $H 1
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/m2.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/m2.cleared" qm sync
check "sync: a note that already holds what the tool was about to write is done: exit 0, no message" test "$rc" = 0 -a ! -s "$T/err" -a "$(same "$Q/m2.md" "$T/m2.cleared" && echo y)" = y
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow m3.md "safe to merge" $GH1 $H "$(ghb 1)"; emptied "$Q/m3.md" > "$T/m3.cleared"
gh_view OPEN $H 1
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/m3.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/m3.cleared" qm sync
check "sync: a row whose note changed during the forge call (cleared by its line) is not printed, exit 1, named" test "$rc" = 1 -a ! -s "$T/out" -a "$(grep -c 'm3.md' "$T/err")" -gt 0 -a "$(same "$Q/m3.md" "$T/m3.cleared" && echo y)" = y
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow v.md "safe to merge" $GH4 $H "$(ghb 4)"; cp "$Q/v.md" "$T/v.orig"
printf 'SECRET-OUT' > "$STUB/gh.pr.view.out"; printf 'ERROR: x\033[2J\nsecond line\n' > "$STUB/gh.pr.view.err"; printf 1 > "$STUB/gh.pr.view.rc"
qm sync
check "sync with a CLI that fails names the CLI and its exit status" test "$rc" = 1 -a "$(grep -c 'gh exited 1' "$T/err")" = 1
check "sync with a CLI that fails shows nothing the CLI printed, on stderr or stdout" test "$(cat "$T/err" "$T/out" | grep -cE 'ERROR|second line|SECRET-OUT')" = 0
qm set "$Q/v.md" $GH $H "$SAFE"
check "set with a CLI that fails: exit 2, the CLI and its exit status, nothing it printed" test "$rc" = 2 -a "$(grep -c 'gh exited 1' "$T/err")" = 1 -a "$(grep -cE 'ERROR|second line|SECRET-OUT' "$T/err")" = 0
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow "$(printf 'x\033[2J')y.md" "safe to merge" $GH4 $H "$(ghb 4)"
gh_view MERGED $H 4
qm sync
check "sync: a file name with an escape sequence is named on stderr without the control byte" test "$(grep -c 'cleared' "$T/err")" = 1 -a "$(grep -c "$(printf '\033')" "$T/err")" = 0 -a "$(grep -c 'x\[2Jy.md' "$T/err")" = 1
reset_calls; clear_stubs

# 9g. repeated keys, comment lines after a value, YAML escapes, a forge answer nested too deep
rm -f "$Q"/*.md; clear_stubs
gh_view OPEN $H 4; gh_view OPEN $H 5; gh_view OPEN $H
mkrow d1.md "safe to merge once CI is green" $GH4 $H "$(ghb 4 ci)"; cp "$Q/d1.md" "$T/d1.clean"
awk -v c="$(ghb 4)" '{ print } /^MergeCommand: / && !d { print "MergeCommand: \"" c "\""; d = 1 }' "$T/d1.clean" > "$Q/d1.md"
mkrow d2.md "safe to merge" $GH5 $H "$(ghb 5)"; cp "$Q/d2.md" "$T/d2.clean"
awk '{ print } /^PR: / && !d { print "PR: \"https://github.com/Org/repo/pull/99\""; d = 1 }' "$T/d2.clean" > "$Q/d2.md"
mkrow d3.md "" "" "" ""; cp "$Q/d3.md" "$T/d3.clean"
awk '{ print } /^Merge: ""/ && !d { print "Merge: \"safe to merge\""; d = 1 }' "$T/d3.clean" > "$Q/d3.md"
sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$Q/d2.md" > "$T/d2.want"; cp "$Q/d3.md" "$T/d3.want"
qm sync
check "sync: a conditional row's gated MergeCommand followed by an ungated one: only the gated one remains" test "$rc" = 1 -a "$(same "$Q/d1.md" "$T/d1.clean" && echo y)" = y -a "$(grep -c '^MergeCommand: "gh pr checks 4 ' "$Q/d1.md")|$(fmcount "$Q/d1.md" MergeCommand)" = "1|1"
check "sync: a repeated PR with another URL cannot be read: both stay, the command is emptied, the note is named" test "$(same "$Q/d2.md" "$T/d2.want" && echo y)" = y -a "$(grep -c 'd2.md' "$T/err")" -gt 0
check "sync: an empty Merge followed by a safe one cannot be read: the note stays byte for byte and is named" test "$(same "$Q/d3.md" "$T/d3.want" && echo y)" = y -a "$(grep -c 'd3.md' "$T/err")" -gt 0
check "sync prints only the row it could read" test "$(grep -cxF "$GH4" "$T/out")|$(grep -c 'pull/5' "$T/out")|$(grep -c 'pull/99' "$T/out")" = "1|0|0"
check "sync asks the forge nothing about a row with a repeated PR" eq "$(grep -cE 'pull/(5|99)' "$STUB/calls.log")" 0
reset_calls
rm -f "$Q"/*.md
mkrow k1.md "safe to merge" $GH4 $H "$(ghb 4)"; mkrow k2.md "safe to merge" $GH5 $H "$(ghb 5)"
awk '{ print } /^Merge: "safe/ && !d { print "  # x"; d = 1 }' "$Q/k1.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/k1.md"
awk '{ print } /^MergeCommand: / && !d { print "  # y"; d = 1 }' "$Q/k2.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/k2.md"
cp "$Q/k1.md" "$T/k1.orig"; cp "$Q/k2.md" "$T/k2.orig"
qm sync
check "sync: a row with an indented comment line after a one-line value is an ordinary row, kept and printed" test "$rc" = 0 -a "$(same "$Q/k1.md" "$T/k1.orig" && same "$Q/k2.md" "$T/k2.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")|$(grep -cxF "$GH5" "$T/out")" = "1|1"
qm clear "$Q/k1.md"; qm clear "$Q/k2.md"
check "clear empties the four values and leaves the comment line where it was" test "$(cleared "$Q/k1.md" && cleared "$Q/k2.md" && echo y)" = y -a "$(grep -cx '  # x' "$Q/k1.md")|$(grep -cx '  # y' "$Q/k2.md")" = "1|1"
check "clear leaves every other byte of those notes" eq "$(strip4c "$Q/k1.md" | cksum)|$(strip4c "$Q/k2.md" | cksum)" "$(strip4c "$T/k1.orig" | cksum)|$(strip4c "$T/k2.orig" | cksum)"
qm set "$Q/k1.md" $GH4 $H "$SAFE"
check "set keeps the comment line after a rewritten value" test "$(grep -cx '  # x' "$Q/k1.md")" = 1 -a "$(val "$Q/k1.md" Merge)" = "safe to merge"
reset_calls
rm -f "$Q"/*.md
escrow() { # <file> <Merge line>: a ready GitHub row with that Merge line
  note "$Q/$1"; printf '%s\nPR: "%s"\nHead: "%s"\nMergeCommand: "%s"\n' "$2" "$GH4" "$H" "$(ghb 4)" > "$ROWFILE"
  sed '/^Item: /r '"$ROWFILE" "$Q/$1" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/$1"
}
escrow esc1.md 'Merge: "safe\ to merge"'; escrow esc2.md 'Merge: "safe\x20to merge"'; escrow esc3.md 'Merge: "safe to merge\q"'
cp "$Q/esc1.md" "$T/esc1.orig"; cp "$Q/esc2.md" "$T/esc2.orig"; cp "$Q/esc3.md" "$T/esc3.orig"
sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$T/esc3.orig" > "$T/esc3.want"
qm sync
check "sync: YAML escapes (a backslash-space, \\x20, \\u0020) in a double-quoted Merge read as their characters: rows kept byte for byte" test "$(same "$Q/esc1.md" "$T/esc1.orig" && same "$Q/esc2.md" "$T/esc2.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 2
check "sync: an invalid escape (\\q) is not decodable: kept, command blanked, named, exit 1, not printed" test "$rc" = 1 -a "$(same "$Q/esc3.md" "$T/esc3.want" && echo y)" = y -a "$(grep -c 'esc3.md' "$T/err")" -gt 0
reset_calls; clear_stubs
rm -f "$Q"/*.md
escrow esc4.md 'Merge: "safe to merge\U80000000"'; sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$Q/esc4.md" > "$T/esc4.want"
gh_view OPEN $H 4
qm sync
check "sync: an escape past the last code point (\\U80000000) is not decodable: kept, command blanked, named, exit 1" test "$rc" = 1 -a "$(same "$Q/esc4.md" "$T/esc4.want" && echo y)" = y -a "$(grep -c 'esc4.md' "$T/err")" -gt 0 -a ! -s "$T/out"
qm clear "$Q/esc4.md"
check "clear on a row with such an escape empties the row, without a traceback" test "$rc" = 0 -a "$(cleared "$Q/esc4.md" && echo y)" = y -a "$(grep -c Traceback "$T/err")" = 0
reset_calls
rm -f "$Q"/*.md
mkrow ml.md "safe to merge" $GH4 $H "$(ghb 4)"
awk -v h="$H" '/^Head: / { print "Head: \"" h; print "  # x\""; next } { print }' "$Q/ml.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/ml.md"
sed 's/^MergeCommand: ".*"$/MergeCommand: ""/' "$Q/ml.md" > "$T/ml.want"
mkrow bl.md "safe to merge" $GH5 $H "$(ghb 5)"
awk '/^Merge: / && !d { print "Merge: |"; print "  # x"; d = 1; next } { print }' "$Q/bl.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/bl.md"
qm sync
check "sync: a quoted value that ends on a second line starting with # is a value over several lines: kept, command blanked, no forge call" test "$rc" = 1 -a "$(same "$Q/ml.md" "$T/ml.want" && echo y)" = y -a "$(grep -c 'pull/4' "$STUB/calls.log")" = 0
qm clear "$Q/bl.md"
check "clear: a block value whose only line is a comment-only line is emptied and that line stays" test "$(cleared "$Q/bl.md" && once "$Q/bl.md" && echo y)" = y -a "$(grep -c '^  # x$' "$Q/bl.md")" = 1
reset_calls
rm -f "$Q"/*.md
note "$Q/rp.md"; printf 'PR: "%s"\nPR: "https://github.com/Org/repo/pull/99"\n' "$GH4" > "$ROWFILE"
sed '/^Item: /r '"$ROWFILE" "$Q/rp.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/rp.md"; cp "$Q/rp.md" "$T/rp.want"
qm sync
check "sync: a repeated PR on a note without a Merge is not a row: the note stays byte for byte" test "$rc" = 0 -a "$(same "$Q/rp.md" "$T/rp.want" && echo y)" = y
rm -f "$Q"/*.md
mkrow dq.md "safe to merge once CI is green" $GH4 $H "$(ghb 4 ci)"; cp "$Q/dq.md" "$T/dq.orig"
awk -v c="$(ghb 4)" '{ print } /^MergeCommand: / && !d { print "MergeCommand: \"" c "\""; d = 1 }' "$T/dq.orig" > "$T/dq.changed"
gh_view OPEN $H 4
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/dq.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/dq.changed" qm sync
check "sync: an ungated MergeCommand added under the gated one during the forge call: the row is not printed, exit 1" test "$rc" = 1 -a ! -s "$T/out"
rm -f "$STUB/hook.gh"; qm sync
check "sync: the next run leaves only the gated command and prints the row" test "$rc" = 0 -a "$(same "$Q/dq.md" "$T/dq.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 1
rm -f "$Q"/*.md
mkrow an.md "safe to merge" $GH5 $H "$(ghb 5)"; cp "$Q/an.md" "$T/an.orig"
awk 'NR == 2 { print "&anchor" } { print }' "$T/an.orig" > "$T/an.changed"
gh_view OPEN $H 5
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/an.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/an.changed" qm sync
check "sync: a block that stopped being plain key: value lines during the forge call is not printed, exit 1" test "$rc" = 1 -a "$(grep -c 'pull/5' "$T/out")" = 0 -a "$(grep -c 'an.md' "$T/err")" -gt 0
rm -f "$STUB/hook.gh"
reset_calls; clear_stubs
rm -f "$Q"/*.md
gh_view OPEN $H 4; gh_view OPEN $H 5
mkrow tc.md "safe to merge" $GH4 $H "$(ghb 4)"; sed "s/^Merge: \"safe to merge\"\$/Merge: safe to merge$(printf '\t')# checked/" "$Q/tc.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/tc.md"; cp "$Q/tc.md" "$T/tc.orig"
mkrow qk.md "safe to merge once CI is green" $GH5 $H "$(ghb 5 ci)"; cp "$Q/qk.md" "$T/qk.clean"
awk -v c="$(ghb 5)" '{ print } /^MergeCommand: / && !d { print "\"MergeCommand\": \"" c "\""; print "\"Merge\\x43ommand\": \"" c "\""; d = 1 }' "$T/qk.clean" > "$Q/qk.md"
grep -c '^"Merge\\x43ommand": ' "$Q/qk.md" | grep -qx 1 || { echo "queue-merge.test: the escaped-key fixture is not as meant" >&2; exit 2; }
qm sync
check "sync: a comment after a tab is not part of a plain value: the row is kept byte for byte and printed" test "$(same "$Q/tc.md" "$T/tc.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 1
check "sync: ungated commands under a quoted and an escaped spelling of the MergeCommand key are repeats: only the gated command remains" test "$rc" = 0 -a "$(same "$Q/qk.md" "$T/qk.clean" && echo y)" = y
reset_calls
rm -f "$Q"/*.md
mkrow qh.md "safe to merge" $GH4 $H "$(ghb 4)"; sed "s/^Head: /'Head' : /; s/^Merge: /\"Merge\": /" "$Q/qh.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/qh.md"; cp "$Q/qh.md" "$T/qh.orig"
qm sync
check "sync: quoted keys and a space before the colon name the same properties: the row is kept and printed" test "$rc" = 0 -a "$(same "$Q/qh.md" "$T/qh.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 1
qm clear "$Q/qh.md"
check "clear on such a note leaves each of the four once, the row empty, under its plain key" test "$(cleared "$Q/qh.md" && once "$Q/qh.md" && echo y)" = y -a "$(fmcount "$Q/qh.md" '"Merge"')$(fmcount "$Q/qh.md" "'Head' ")" = 00
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow bk.md "safe to merge" $GH4 $H "$(ghb 4)"; cp "$Q/bk.md" "$T/bk.clean"
awk '/^MergeCommand: / && !d { print "MergeCommand: >-"; print "  gh pr merge 4"; print ""; d = 1; next } { print }' "$T/bk.clean" > "$Q/bk.md"
awk '/^MergeCommand: / && !d { print; print ""; d = 1; next } { print }' "$T/bk.clean" > "$T/bk.want"
gh_view OPEN $H 4
qm sync
check "sync: a blank line after a folded MergeCommand is still there once the command is rebuilt" test "$rc" = 0 -a "$(same "$Q/bk.md" "$T/bk.want" && echo y)" = y
rm -f "$Q"/*.md
awk '/^MergeCommand: / && !d { print "MergeCommand: >-"; print "    gh pr merge 4"; print "  # after the value"; d = 1; next } { print }' "$T/bk.clean" > "$Q/bc.md"
awk '/^MergeCommand: / && !d { print; print "  # after the value"; d = 1; next } { print }' "$T/bk.clean" > "$T/bc.want"
awk '/^MergeCommand: / && !d { print "MergeCommand: >-"; print "  gh pr merge 4"; print "  # in the value"; d = 1; next } { print }' "$T/bk.clean" > "$Q/bd.md"
qm sync
check "sync: a comment indented less than a folded command lies after it and survives the rebuild" test "$(same "$Q/bc.md" "$T/bc.want" && echo y)" = y
awk '/^MergeCommand: / && !d { print; print "  # in the value"; d = 1; next } { print }' "$T/bk.clean" > "$T/bd.want"
check "sync: a comment-only line at the folded command's own depth is not deleted either" test "$(same "$Q/bd.md" "$T/bd.want" && echo y)" = y
rm -f "$Q"/*.md
awk '/^MergeCommand: / && !d { print "MergeCommand: >-"; print ""; print "    gh pr merge 4"; print "  # after the value"; d = 1; next } { print }' "$T/bk.clean" > "$Q/be.md"
qm sync
check "sync: the same when the folded command starts with an empty line" test "$(same "$Q/be.md" "$T/bc.want" && echo y)" = y
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow in.md "safe to merge once CI is green" $GH4 $H "$(ghb 4)"
awk 'NR > 1 && !e { if ($0 == "---") e = 1; else $0 = "  " $0 } { print }' "$Q/in.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/in.md"; cp "$Q/in.md" "$T/in.orig"
note "$Q/fl.md"; awk 'NR == 2 { print "{Merge: \"safe to merge\"}" } { print }' "$Q/fl.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/fl.md"; cp "$Q/fl.md" "$T/fl.orig"
gh_view OPEN $H 4
qm sync
check "sync: a block whose properties are all indented, or that opens a flow mapping, is not one the tool reads: named, exit 1, untouched, no forge call" test "$rc" = 1 -a "$(grep -c 'in.md' "$T/err")$(grep -c 'fl.md' "$T/err")" = 11 -a "$(same "$Q/in.md" "$T/in.orig" && same "$Q/fl.md" "$T/fl.orig" && echo y)" = y -a ! -s "$T/out" -a ! -s "$STUB/calls.log"
qm set "$Q/in.md" $GH4 $H "$SAFE"
check "set refuses such a note" test "$rc" = 2 -a "$(same "$Q/in.md" "$T/in.orig" && echo y)" = y
qm clear "$Q/fl.md"
check "clear refuses such a note" test "$rc" = 2 -a "$(same "$Q/fl.md" "$T/fl.orig" && echo y)" = y
reset_calls; clear_stubs
rm -f "$Q"/*.md
mkrow sq.md "safe to merge" $GH4 $H "$(ghb 4)"; cp "$Q/sq.md" "$T/sq.clean"
awk '/^MergeCommand: / && !d { print "MergeCommand:"; print "- old command"; d = 1; next } { print }' "$T/sq.clean" > "$Q/sq.md"
mkrow ne.md "safe to merge" $GH5 $H "$(ghb 5)"
awk '/^Item: / && !d { print; print "Meta:"; print "  Merge: \"check first\""; print "  \"PR\": \"nested\""; d = 1; next } { print }' "$Q/ne.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/ne.md"; cp "$Q/ne.md" "$T/ne.orig"
mkrow sp.md "safe to merge" $GH4 $H "$(ghb 4)"; sed 's/^Merge: /Merge : /' "$Q/sp.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/sp.md"; cp "$Q/sp.md" "$T/sp.orig"
gh_view OPEN $H 4; gh_view OPEN $H 5
qm sync
check "sync: list items from the first column under MergeCommand are its value and go when it is rebuilt" test "$(same "$Q/sq.md" "$T/sq.clean" && echo y)" = y
awk '/^MergeCommand: / && !d { print "MergeCommand:"; print "- one"; print "# between"; print "- two"; print "# after"; print "-custom: keep"; d = 1; next } { print }' "$T/sq.clean" > "$Q/sq.md"
awk '/^MergeCommand: / && !d { print; print "# between"; print "# after"; print "-custom: keep"; d = 1; next } { print }' "$T/sq.clean" > "$T/sq.want"
qm sync
check "sync: a list with a comment between its items is replaced, both comments and a key that starts with a hyphen stay" test "$(same "$Q/sq.md" "$T/sq.want" && echo y)" = y
check "sync: properties nested under another key are not the four: the row is kept byte for byte and printed" test "$(same "$Q/ne.md" "$T/ne.orig" && echo y)" = y -a "$(grep -cxF "$GH5" "$T/out")" = 1
check "sync: a plain key with a space before its colon is that key" test "$rc" = 0 -a "$(same "$Q/sp.md" "$T/sp.orig" && echo y)" = y -a "$(grep -cxF "$GH4" "$T/out")" = 2
qm clear "$Q/ne.md"
check "clear leaves the nested lines alone" test "$(cleared "$Q/ne.md" && echo y)" = y -a "$(grep -c '^  Merge: "check first"$' "$Q/ne.md")$(grep -c '^  "PR": "nested"$' "$Q/ne.md")" = 11
reset_calls; clear_stubs
rm -f "$Q"/*.md
note "$Q/ib.md"; awk '/^Item: / && !d { print "Item: >-"; print "  first part"; print ""; print "  # middle"; print ""; print "  # second part"; print "?todo: y"; d = 1; next } { print }' "$Q/ib.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/ib.md"
gh_view OPEN $H 4
qm set "$Q/ib.md" $GH4 $H "$SAFE"
check "set on a note whose Item is a block value ending on a #-line, with a key that starts with ?: the row goes after the whole Item" test "$rc" = 0 -a "$(awk '/^  # second part$/ { getline; print; exit }' "$Q/ib.md")" = 'Merge: "safe to merge"' -a "$(grep -c '^?todo: y$' "$Q/ib.md")" = 1
note "$Q/ik.md"; awk '/^Item: / && !d { print "Item: |+"; print "  text"; print ""; print "Zed: 1"; d = 1; next } { print }' "$Q/ik.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/ik.md"
qm set "$Q/ik.md" $GH4 $H "$SAFE"
check "set: the row goes after the blank line that ends a block-valued Item, right before the next key" test "$rc" = 0 -a "$(awk '/^  text$/ { getline; a = $0; getline; print a "|" $0; exit }' "$Q/ik.md")" = '|Merge: "safe to merge"' -a "$(awk '/^MergeCommand: / { getline; print; exit }' "$Q/ik.md")" = "Zed: 1"
rm -f "$Q"/*.md
mkrow nb.md "safe to merge" $GH4 $H "$(ghb 4)"; sed "s/^Merge: \"safe to merge\"\$/Merge: safe to merge$(printf '\302\240')/" "$Q/nb.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/nb.md"
grep -c "^Merge: safe to merge$(printf '\302\240')\$" "$Q/nb.md" | grep -qx 1 || { echo "queue-merge.test: the no-break-space fixture is not as meant" >&2; exit 2; }
gh_view OPEN $H 4; reset_calls
qm sync
check "sync: a plain Merge ending in a no-break space is not a safe state: the row is cleared, nothing printed, no forge call" test "$(cleared "$Q/nb.md" && echo y)" = y -a ! -s "$T/out" -a ! -s "$STUB/calls.log"
reset_calls; clear_stubs
withrow "$Q/n1.md"; cp "$Q/n1.md" "$T/n1.orig"; note "$Q/n2.md"; cp "$Q/n2.md" "$T/n2.orig"
head -c 200000 /dev/zero | tr '\0' '[' > "$STUB/gh.pr.view.out"
qm set "$Q/n1.md" $GH $H "$SAFE"
check "set with a forge answer nested too deep: exit 2, a message, no traceback" test "$rc" = 2 -a -s "$T/err" -a "$(grep -c Traceback "$T/err")" = 0
check "set with a forge answer nested too deep clears the row the note had" cleared "$Q/n1.md"
qm set "$Q/n2.md" $GH $H "$SAFE"
check "set with a forge answer nested too deep gives a note without a row its PR and no row" norow "$Q/n2.md" "$T/n2.orig"
reset_calls; clear_stubs

rm -f "$Q"/*.md; clear_stubs
mkrow nl.md "safe to merge once CI is green" $GH4 $H "$(ghb 4)"; grep -v '^Line: ' "$Q/nl.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/nl.md"
gh_view OPEN $H 4
qm sync
check "sync: an ungated command on a conditional row is rebuilt also when the note has no Line" test "$rc" = 0 -a "$(val "$Q/nl.md" MergeCommand)" = "$(ghb 4 ci)" -a "$(grep -c '^Line: ' "$Q/nl.md")" = 0
reset_calls; clear_stubs

# 10. a note changed while the forge was asked
rm -f "$Q"/*.md
mkrow j.md "safe to merge" $GH4 $H "$(ghb 4)"; cp "$Q/j.md" "$T/j.orig"
mkrow j2.md "safe to merge" $GH4 $H2 "$(ghb 4)"; mv "$Q/j2.md" "$T/j.changed"
gh_view MERGED $H 4
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/j.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/j.changed" qm sync
check "sync: a note whose four values changed during the forge call is not written" same "$Q/j.md" "$T/j.changed"
check "sync: that run exits 1 and names the note on stderr, without saying cleared" test "$rc" = 1 -a "$(grep -c 'j.md' "$T/err")" -gt 0 -a "$(grep -c ': cleared' "$T/err")" = 0
check "sync: a note that changed during the call is not printed" test ! -s "$T/out"
check "sync: no temporary file is left behind" no_temp
reset_calls
clear_stubs
note "$Q/k.md"; cp "$Q/k.md" "$T/k.orig"
mkrow k2.md "safe to merge" $GH4 $H2 "x"; mv "$Q/k2.md" "$T/k.changed"
gh_view OPEN $H 12
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/k.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/k.changed" qm set "$Q/k.md" $GH $H "$SAFE"
check "set: a note whose four values changed during the forge call is not written" same "$Q/k.md" "$T/k.changed"
check "set: that run exits 1 and says so on stderr" test "$rc" = 1 -a -s "$T/err"
clear_stubs; reset_calls
note "$Q/k.md"
printf '# Body only\ntext\n' > "$T/k.changed"
gh_view OPEN $H 12
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/k.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/k.changed" qm set "$Q/k.md" $GH $H "$SAFE"
check "set: a note that lost its frontmatter during the forge call keeps its body and gets no row" test "$rc" = 1 -a "$(same "$Q/k.md" "$T/k.changed" && echo y)" = y -a "$(grep -c 'Traceback' "$T/err")" = 0 -a "$(grep -c 'changed meanwhile' "$T/err")" = 1
clear_stubs; reset_calls
note "$Q/k.md"; grep -v '^Line: ' "$Q/k.md" > "$T/k.changed"
gh_view OPEN $H 12
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/k.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/k.changed" qm set "$Q/k.md" $GH $H "$SAFE"
check "set: a note that lost its Line during the forge call gets no row" test "$rc" = 1 -a "$(same "$Q/k.md" "$T/k.changed" && echo y)" = y -a "$(grep -c 'Traceback' "$T/err")" = 0 -a "$(grep -c 'changed meanwhile' "$T/err")" = 1
clear_stubs; reset_calls

# 10b. set and clear replace a key's whole value: a folded command, a repeated key, CRLF line ends
odd_note() { # <path> <kind>
  note "$1"
  case $2 in
    folded) printf 'Merge: "safe to merge"\nPR: "%s"\nHead: "%s"\nMergeCommand: >-\n  gh pr merge 12\n  --extra\n' $GH $H > "$ROWFILE" ;;
    repeated) printf 'Merge: "safe to merge"\nPR: "%s"\nHead: "%s"\nMergeCommand: "c"\nMerge: "again"\n  continued\n' $GH $H > "$ROWFILE" ;;
    *) row "safe to merge" $GH $H "$GHCMD" > "$ROWFILE" ;;
  esac
  sed '/^Item: /r '"$ROWFILE" "$1" > "$T/s.tmp"; cp "$T/s.tmp" "$1"
  [ "$2" != crlf ] || { sed 's/$/\r/' "$1" > "$T/s.tmp"; cp "$T/s.tmp" "$1"; }
}
gh_view OPEN $H
for kind in folded repeated crlf; do
  odd_note "$Q/x.md" $kind; cp "$Q/x.md" "$T/x.orig"
  qm clear "$Q/x.md"
  tr -d '\r' < "$Q/x.md" > "$T/x.lf"
  check "clear on a note with $kind values: exit 0" rc_is 0
  check "clear on a note with $kind values: each key once on one line" once "$Q/x.md"
  check "clear on a note with $kind values: the row is empty" cleared "$T/x.lf"
  check "clear on a note with $kind values: no continuation line is left behind" eq "$(leftover "$Q/x.md")" 0
  check "clear on a note with $kind values: every other byte is unchanged" eq "$(strip4c "$Q/x.md" | cksum)" "$(strip4c "$T/x.orig" | cksum)"
  odd_note "$Q/x.md" $kind
  qm set "$Q/x.md" $GH $H "$SAFE"
  tr -d '\r' < "$Q/x.md" > "$T/x.lf"
  check "set on a note with $kind values: each key once on one line" once "$Q/x.md"
  check "set on a note with $kind values: no continuation line is left behind" eq "$(leftover "$Q/x.md")" 0
  check "set on a note with $kind values: the row is written" eq "$(val "$T/x.lf" Merge)|$(val "$T/x.lf" MergeCommand)" "safe to merge|$GHCMD"
  check "set on a note with $kind values: every other byte is unchanged" eq "$(strip8 "$Q/x.md" | cksum)" "$(strip8 "$T/x.orig" | cksum)"
  reset_calls
done
check "a CRLF note stays CRLF after set" eq "$(grep -c -v "$(printf '\r')\$" "$Q/x.md")" 0
odd_note "$Q/x.md" crlf; grep -vE '^(Merge|PR|Head|MergeCommand):' "$Q/x.md" > "$T/x.keyless"; cp "$T/x.keyless" "$Q/x.md"
qm clear "$Q/x.md"
check "clear on a CRLF note without the keys leaves it byte for byte" same "$Q/x.md" "$T/x.keyless"
qm set "$Q/x.md" $GH $H "$SAFE"
check "set on a CRLF note without the keys adds them once" once "$Q/x.md"
check "set on a CRLF note without the keys keeps every line CRLF" eq "$(grep -c -v "$(printf '\r')\$" "$Q/x.md")" 0
odd_note "$Q/x.md" crlf; qm clear "$Q/x.md"; tr -d '\r' < "$Q/x.md" > "$T/x.lf"
check "clear on a CRLF row that changes: the row is empty and every line still ends in CRLF" test "$(cleared "$T/x.lf" && echo y)" = y -a "$(grep -c -v "$(printf '\r')\$" "$Q/x.md")" = 0
odd_note "$Q/x.md" crlf; gh_view OPEN $H2; qm set "$Q/x.md" $GH $H2 "$COND"; tr -d '\r' < "$Q/x.md" > "$T/x.lf"
check "set of another row on a CRLF note: the values change and every line still ends in CRLF" test "$(val "$T/x.lf" Head)|$(val "$T/x.lf" Merge)" = "$H2|safe to merge once CI is green" -a "$(grep -c -v "$(printf '\r')\$" "$Q/x.md")" = 0
reset_calls

# 11. closing: what set, finish and clear say about the work itself
fresh; clear_stubs; gh_view OPEN $H
for line in "$SAFE" "$COND"; do
  note "$Q/s.md"; qm set "$Q/s.md" $GH $H "$line"
  check "set with '${line#"$PFX"}': closing, Michael's, to merge" is "$Q/s.md" closing michael "Merge $GH"
done
for from in doing closing; do
  note "$Q/s.md"; [ $from = doing ] || qm set "$Q/s.md" $GH $H "$SAFE"
  qm set "$Q/s.md" $GH $H "${PFX}hold: waiting for \"A\"; then check first: suite 9/10"
  check "set with a hold from $from: waiting on Michael, with the reason alone" is "$Q/s.md" waiting-on-michael michael "Hold: waiting for \"A\" ($GH)"
  check "set with a hold from $from: no merge row" eq "$(val "$Q/s.md" Merge)|$(val "$Q/s.md" PR)" "|$GH"
done
qm set "$Q/s.md" $GH $H "$SAFE"
qm set "$Q/s.md" $GH $H "$SAFE$(printf '\302\240')"
check "set with a no-break space after a safe state is not that state" eq "$rc|$(val "$Q/s.md" State)|$(val "$Q/s.md" Next)|$(val "$Q/s.md" Merge)|$(val "$Q/s.md" Head)" "0|closing|Check, then merge $GH||"
qm set "$Q/s.md" $GH $H "${PFX}hold: a$(printf '\033')[2Jb"
check "set with a hold drops control characters from the reason" eq "$(val "$Q/s.md" Next)" "Hold: a[2Jb ($GH)"
qm set "$Q/s.md" $GH $H "${PFX}check first: x"
printf 'sed -i "" "s/^State: .*/State: \\"doing\\"/; s/^Owner: .*/Owner: \\"agent\\"/" "%s"\nrm -f "$STUB/hook.gh"\n' "$Q/s.md" > "$STUB/hook.gh"; qm set "$Q/s.md" $GH $H "$SAFE"
check "set leaves a note that is taken up again while the forge is read" eq "$rc|$(val "$Q/s.md" State)|$(val "$Q/s.md" Owner)|$(val "$Q/s.md" Merge)" "1|doing|agent|"
qm set "$Q/s.md" $GH $H "$SAFE"
check "set once the hold is over: closing again, with its row" test "$(is "$Q/s.md" closing michael "Merge $GH" && val "$Q/s.md" Merge)" = "safe to merge"
drop_calls
cp "$Q/s.md" "$T/s.orig"; qm clear "$Q/s.md"
check "clear takes work up again: doing, the agent's, no row, PR stays" eq "$rc|$(val "$Q/s.md" State)|$(val "$Q/s.md" Owner)|$(val "$Q/s.md" Merge)|$(val "$Q/s.md" PR)" "0|doing|agent||$GH"
check "clear changes nothing else" eq "$(strip8 "$Q/s.md")" "$(strip8 "$T/s.orig")"
PANE_RE='^Pane: "[A-Za-z0-9._/-]+ [0-9]{10}\.[0-9]{6}"$'
pane_of() { printf '%s|%s' "$(grep -cE "$PANE_RE" "$1")" "$(val "$1" Pane | cut -d' ' -f1)"; }
note "$Q/f.md"; cp "$Q/f.md" "$T/f.orig"
qm finish "$Q/f.md"
check "finish: exit 0, closing, Michael's" test "$rc" = 0 -a "$(is "$Q/f.md" closing michael "Close the session if nothing is left" && echo y)" = y
check "finish records this terminal and the time" eq "$(pane_of "$Q/f.md")" "1|$HOST/t1"
check "finish changes nothing else" eq "$(strip8 "$Q/f.md")" "$(strip8 "$T/f.orig")"
check "finish asks no forge" no_calls
qm clear "$Q/f.md"
check "clear after finish: doing, the agent's, no Pane" eq "$(val "$Q/f.md" State)|$(val "$Q/f.md" Owner)|$(val "$Q/f.md" Pane)" "doing|agent|"
note "$Q/f.md"; HC_TERMINAL_ID='' qm finish "$Q/f.md"
check "finish outside a terminal of the app records the session" eq "$(pane_of "$Q/f.md")" "1|$CLAUDE_CODE_SESSION_ID"
note "$Q/f.md"; grep -v '^Line: ' "$Q/f.md" > "$T/s.tmp"; cp "$T/s.tmp" "$Q/f.md"; qm finish "$Q/f.md"
check "finish works on a note without a Line" eq "$rc|$(val "$Q/f.md" State)" "0|closing"
qm clear "$Q/f.md"
check "clear takes such a note up again" eq "$rc|$(val "$Q/f.md" State)" "0|doing"
drop_calls
note "$Q/f.md"; REF=$Q/f.md; REFORIG=$T/f.orig
HC_TERMINAL_ID='' CLAUDE_CODE_SESSION_ID='' refuse "finish with neither a terminal nor a session is refused" finish "$Q/f.md"
HC_TERMINAL_ID='t 1' refuse "finish with a terminal id it cannot write is refused" finish "$Q/f.md"
refuse "finish with two notes is a usage error" finish "$Q/f.md" "$Q/f.md"
refuse "finish with an unknown option is refused" finish --first "$Q/f.md"
refuse "clear takes no --last" clear --last "$Q/f.md"
withrow "$Q/r.md"; REF=$Q/r.md; REFORIG=$T/r.orig; cp "$REF" "$REFORIG"
refuse "finish on a note with a PR is refused" finish "$Q/r.md"

# 12. --last: the item note first, then the line's own
ITEM="2026-12-12 Item"
item() { printf -- '---\nState: %s\nOwner: agent\nNext: "x"\nLine: ""\nItem: ""\nCard: "c"\n---\n# Item\nNext: "body"\n' "$1" > "$Q/$ITEM.md"; }
relink() { awk -v v="$2" '/^Item: / && !d { print "Item: \"" v "\""; d = 1; next } { print }' "$1" > "$T/s.tmp"; cp "$T/s.tmp" "$1"; }
for how in set finish; do
  fresh; item doing; cp "$Q/$ITEM.md" "$T/item.orig"; note "$Q/l.md"
  if [ $how = set ]; then qm set --last "$Q/l.md" $GH $H "$SAFE"; else qm finish --last "$Q/l.md"; fi
  check "$how --last: both notes are closing" test "$rc|$(val "$Q/l.md" State)" = "0|closing" -a "$(is "$Q/$ITEM.md" closing agent "Closes with its last line" && echo y)" = y
  check "$how --last: the item note's other lines stay" eq "$(sed 1,4d "$Q/$ITEM.md")" "$(sed 1,4d "$T/item.orig")"
done
fresh; item closing; qm clear "$Q/$ITEM.md"
check "clear takes back an item note that --last set to closing" test "$rc" = 0 -a "$(is "$Q/$ITEM.md" doing agent x && echo y)" = y
fresh; item todo; cp "$Q/$ITEM.md" "$T/item.orig"; qm clear "$Q/$ITEM.md"
check "clear refuses an item note that is not closing" test "$rc" = 2 -a "$(same "$Q/$ITEM.md" "$T/item.orig" && echo y)" = y
fresh; item doing; note "$Q/l.md"; qm set "$Q/l.md" $GH $H "$SAFE"
check "set without --last leaves the item note alone" eq "$(val "$Q/$ITEM.md" State)" doing
fresh; item done; cp "$Q/$ITEM.md" "$T/item.orig"; note "$Q/l.md"; qm set --last "$Q/l.md" $GH $H "$SAFE"
check "--last leaves an item note that is done as it is" test "$rc|$(val "$Q/l.md" State)" = "0|closing" -a "$(same "$Q/$ITEM.md" "$T/item.orig" && echo y)" = y
for how in set finish; do
  fresh; item waiting-on-michael; cp "$Q/$ITEM.md" "$T/item.orig"; note "$Q/l.md"
  if [ $how = set ]; then qm set --last "$Q/l.md" $GH $H "$SAFE"; else qm finish --last "$Q/l.md"; fi
  check "$how --last leaves an item note that waits on Michael as it is, and says so" test "$rc|$(val "$Q/l.md" State)" = "0|closing" -a "$(same "$Q/$ITEM.md" "$T/item.orig" && grep -c "$ITEM.md: waits on Michael" "$T/err")" = 1
done
fresh; item doing; note "$Q/l.md"; awk '{ print } /^Item: / { print "PR: \"other\"" }' "$Q/l.md" > "$T/l.changed"
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/l.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/l.changed" qm set --last "$Q/l.md" $GH $H "$SAFE"
check "--last when the line's own note changed meanwhile: exit 1, the item note is closing already" eq "$rc|$(val "$Q/l.md" State)|$(val "$Q/$ITEM.md" State)" "1|doing|closing"
rm -f "$STUB/hook.gh"; qm set --last "$Q/l.md" $GH $H "$SAFE"
check "--last run again completes it" eq "$rc|$(val "$Q/l.md" State)|$(val "$Q/$ITEM.md" State)" "0|closing|closing"
fresh; note "$Q/l.md"; relink "$Q/l.md" ""; qm finish --last "$Q/l.md"
check "--last on a note without an Item closes that note alone" eq "$rc|$(val "$Q/l.md" State)" "0|closing"
drop_calls
for bad in '[[No such note]]' '[[../outside/o]]' 'just text'; do
  fresh; note "$Q/l.md"; relink "$Q/l.md" "$bad"; REF=$Q/l.md; REFORIG=$T/l.orig; cp "$REF" "$REFORIG"
  refuse "--last with the Item '$bad' is refused before anything is written" finish --last "$Q/l.md"
done
for form in "[[$ITEM|the item]]" "[[$ITEM#Why]]" "[[Queue/$ITEM]]"; do
  fresh; item doing; note "$Q/l.md"; relink "$Q/l.md" "$form"; qm finish --last "$Q/l.md"
  check "--last follows the link form $form" eq "$rc|$(val "$Q/$ITEM.md" State)" "0|closing"
done
fresh; clear_stubs; reset_calls

# 13. close: the pass at a session's close, one case per row of the spec's table first
fresh; clear_stubs; reset_calls; : > "$STUB/cwd.log"
ST="$HOME_T/.local/state/queue-merge"
GLC=https://gitlab.com/grp/sub/repo/-/merge_requests/34
CARD=https://app.basecamp.com/111/buckets/456/card_tables/cards/789
SHOW="basecamp cards show 789 --in 456 --no-comments --json"; DONE="basecamp cards done 789 --in 456 --json"
A1=1700000001.000001; A2=1700000002.000001; A3=1700000003.000001
# work <name> <State> [<key>=<value>...]: a note with those properties
work() {
  local name=$1 state=$2 kv; shift 2
  {
    printf -- '---\nState: %s\nOwner: michael\nProject: Org/repo\nNext: "n"\nLine: "/x"\n' "$state"
    for kv in "$@"; do printf '%s: "%s"\n' "${kv%%=*}" "${kv#*=}"; done
    printf -- '---\n# Body\nState: "doing"\nCard: "in the body"\n'
  } > "$Q/$name.md"
}
# card [<completed> <status> <steps> <description>]: what `cards show 789` answers
card() { jq -n --argjson c "${1:-false}" --arg s "${2:-active}" --argjson t "${3:-[]}" --arg d "${4:-}" '{ok: true, data: {id: 789, completed: $c, status: $s, steps: $t, content: $d, description: $d}}' > "$STUB/basecamp.cards.show.789.out"; }
ENDS=0
ended() { mkdir -p "$ST/ended"; ENDS=$((ENDS + 1)); printf '%s %s\n' "$1" "$2" > "$ST/ended/$ENDS"; }
ends() { find "$ST/ended" -type f 2>/dev/null | wc -l | tr -d ' '; }
no_ends() { rm -f "${ST:?}"/ended/*; }
state() { val "$Q/$1.md" State; }
moved() { grep -cxF "$DONE" "$STUB/calls.log"; }
# ready: an empty folder and stubs that let everything close
ready() { fresh; no_ends; clear_stubs; reset_calls; gh_view MERGED $H 1; gh_view MERGED $H 2; card; printf '{"ok":true}' > "$STUB/basecamp.cards.done.out"; }
P="Pane=$HOST/t1 $A2"

for row in "$GH1|gh_view OPEN $H 1|gh_view MERGED $H 1|gh_view CLOSED $H 1" "$GLC|gl_view opened $H success 34|gl_view merged $H success 34|gl_view closed $H success 34" "$AZ10|az_view active $H 10|az_view completed $H 10|az_view abandoned $H 10"; do
  IFS='|' read -r url opened merged closed <<<"$row"
  ready; work a closing "PR=$url" "Merge=safe to merge" "Head=$H" "MergeCommand=x"; cp "$Q/a.md" "$T/a.orig"
  $opened; qm close
  check "close, $url open: nothing" test "$rc" = 0 -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y
  $merged; qm close
  check "close, $url merged: done, its row empty, its PR kept" test "$rc" = 0 -a "$(is "$Q/a.md" done michael "Merged $url" && cleared "$Q/a.md" && val "$Q/a.md" PR)" = "$url"
  check "close, $url merged: the rest of the note is as it was" eq "$(strip8 "$Q/a.md")" "$(strip8 "$T/a.orig")"
  cp "$T/a.orig" "$Q/a.md"; $closed; qm close
  check "close, $url closed without merging: back to Michael" test "$rc" = 0 -a "$(is "$Q/a.md" waiting-on-michael michael "Not merged: drop it or redo it? ($url)" && cleared "$Q/a.md" && echo y)" = y
done
ready; work a closing "$P"; cp "$Q/a.md" "$T/a.orig"
qm close
check "close, no PR and its session still open: nothing" test "$rc" = 0 -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y
ended "$HOST/t9" $A3; ended "otherbox/t1" $A3; qm close
check "close, no PR and another session ended: nothing" same "$Q/a.md" "$T/a.orig"
ended "$HOST/t1" $A3; qm close
check "close, no PR and its session ended: done" is "$Q/a.md" done michael Done
# The folder is locked around each read and write of a note, so no command writes over another's.
for how in close clear; do
  ready; work a closing "PR=$GH1"; rm -f "$T/held" "$T/go"
  /usr/bin/python3 -I -c 'import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDONLY); fcntl.flock(fd, fcntl.LOCK_EX); open(sys.argv[2], "w").close()
while not os.path.exists(sys.argv[3]): time.sleep(0.05)' "$Q" "$T/held" "$T/go" & holder=$!
  for _ in $(seq 100); do [ -e "$T/held" ] && break; sleep 0.1; done
  if [ $how = close ]; then qm close & else qm clear "$Q/a.md" & fi
  writer=$!; sleep 1.5; during=$([ -e "$T/held" ] && state a); : > "$T/go"; wait $holder $writer
  check "$how waits while another command writes a note" eq "$during|$(state a)" "closing|$([ $how = close ] && echo done || echo doing)"
done
dropped() {
  ready; work i closing "Card=$CARD"; work a done "Item=[[i]]"; work b closing "PR=$GH1" "Item=[[i]]"
  qm clear "$Q/i.md"; sed -i '' 's/^State: .*/State: waiting-on-michael/' "$Q/i.md"
}
dropped; qm close
check "a dropped line's item waits on Michael while its last open line closes" eq "$(state i)|$(state b)|$(moved)" "waiting-on-michael|done|0"
dropped; gh_view OPEN $H 1
HC_TERMINAL_ID=t1 qm finish "$Q/i.md"; ended "$HOST/t1" 9999999999.000001; qm close
check "its item then waits for the line whose PR is open" eq "$(state i)|$(state b)|$(moved)" "closing|closing|0"
gh_view MERGED $H 1; qm close
check "and closes with it, its card too" eq "$(state i)|$(state b)|$(moved)" "done|done|1"
ready; work a waiting-on-michael "PR=$GH1" "Card=$CARD"; qm set "$Q/a.md" $GH1 $H "${PFX}check first"; qm close
check "a held note whose PR merged closes after set with check first, its card too" eq "$(state a)|$(moved)" "done|1"
ready; work a closing "PR=$GH1" "$P"; gh_view OPEN $H 1; ended "$HOST/t1" $A3; qm close
check "close, an open PR beside a Pane that ended: nothing" eq "$rc|$(state a)" "0|closing"
ready; work a closing; qm close
check "close, neither a PR nor a Pane: done" is "$Q/a.md" done michael Done
for s in doing todo waiting-on-michael done; do
  ready; work a $s "PR=$GH1" "Card=$CARD"; cp "$Q/a.md" "$T/a.orig"; qm close
  check "close leaves a note that is $s alone, its PR merged: no call" test "$rc" = 0 -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y -a ! -s "$STUB/calls.log"
done

# 13b. the card
for own in "PR=$GH1|Merged $GH1" "$P|Done"; do
  prop=${own%%|*}; want=${own#*|}; kind=${prop%%=*}
  only() { ready; work a closing "$prop" "Card=$CARD"; ended "$HOST/t1" $A3; }
  only; qm close
  check "close moves the card of the last open note that names it ($kind)" test "$rc|$(moved)" = "0|1" -a "$(is "$Q/a.md" done michael "$want" && echo y)" = y
  check "close reads the card once before it ($kind)" eq "$(grep basecamp "$STUB/calls.log" | tr '\n' '|')" "$SHOW|$DONE|"
  check "close logs the move once it is made ($kind)" eq "$(grep -c '^queue-merge: a.md: moved its card to Done' "$T/err")" 1
  only; printf 1 > "$STUB/basecamp.cards.done.rc"; qm close
  check "close does not log a move that Basecamp refused ($kind)" eq "$rc|$(grep -c 'its card to Done' "$T/err")" "1|0"
  for there in "true active" "false trashed" "false archived"; do
    only; card $there; qm close
    check "close, the card is $there: nothing is done to it, the log says so and the note closes ($kind)" test "$rc|$(moved)|$(state a)|$(grep -c '^queue-merge: a.md: its card is already done or inactive' "$T/err")" = "0|0|done|1"
  done
  only; jq 'del(.data.steps, .data.content, .data.description)' "$STUB/basecamp.cards.show.789.out" > "$T/s.tmp"; cp "$T/s.tmp" "$STUB/basecamp.cards.show.789.out"; qm close
  check "close, a card without steps or description, which the CLI leaves out: both close ($kind)" eq "$rc|$(moved)|$(state a)" "0|1|done"
  only; sed -i '' 's/^Owner: .*/Owner: agent/' "$Q/a.md"; card false active '[{"title":"x","completed":true},{"title":"y","completed":false}]'; qm close
  check "close, an open step: the card and the note stay, and the note says why ($kind)" test "$rc|$(moved)" = "0|0" -a "$(is "$Q/a.md" closing michael "Tick the card's open step, or close the card: $CARD" && echo y)" = y
  cp "$Q/a.md" "$T/a.said"; qm close
  check "close again while the step is open: nothing changes ($kind)" same "$Q/a.md" "$T/a.said"
  card false active '[{"title":"x","completed":true},{"title":"y","completed":true}]'; ended "$HOST/t5" $A3; qm close
  check "close once the step is ticked, from another session: both close ($kind)" test "$(moved)" = 1 -a "$(is "$Q/a.md" done michael "$want" && echo y)" = y
  only; card false active '[]' "<p>See <a href=\"$GLC\">!34</a></p>"; gl_view opened $H success 34; qm close
  check "close, the card links an MR that is open: both stay ($kind)" test "$rc|$(moved)" = "0|0" -a "$(is "$Q/a.md" closing michael "Waits for $GLC, linked on its card" && echo y)" = y
  gl_view merged $H success 34; qm close
  check "close once that MR merged: both close ($kind)" eq "$(moved)|$(state a)" "1|done"
done
ready; work a closing "PR=$GH1" "Card=$CARD"; work b closing "PR=$GH2" "Card=$CARD"; gh_view OPEN $H 2; qm close
check "two increments share a card: the first merge closes its note and asks Basecamp nothing" eq "$(state a)|$(state b)|$(grep -c basecamp "$STUB/calls.log")|$(grep -c '^queue-merge: a.md: another open note names its card' "$T/err")" "done|closing|0|1"
gh_view MERGED $H 2; qm close
check "two increments share a card: the second merge moves it" eq "$(state b)|$(moved)" "done|1"
ready; work a closing "PR=$GH1" "Card=$CARD"; work b closing "PR=$GH2" "Card=$CARD"; qm close
check "both merged before one close: both notes close, the card moves once" eq "$(state a)|$(state b)|$(moved)" "done|done|1"
ready; work a closing "PR=$GH1" "Card=$CARD"; work b todo "Card=${CARD/app./3.}"; qm close
check "an open note that names the card by its other address holds it" eq "$(state a)|$(moved)" "done|0"
for other in 789/card_tables/cards/321 456/card_tables/cards/321; do
  ready; work a closing "PR=$GH1" "Card=$CARD"; work b doing "Card=https://app.basecamp.com/111/buckets/$other"; qm close
  check "another card ($other) does not hold it" eq "$(state a)|$(moved)" "done|1"
done
for bad in "$CARD;id" "https://example.com/111/buckets/456/card_tables/cards/789" "https://app.basecamp.com/111/buckets/456/todos/789" "https://app.basecamp.com/111/buckets/../card_tables/cards/789" "$CARD?x=1"; do
  ready; work a closing "PR=$GH1" "Card=$bad"; qm close
  check "a Card that is not a card link ($bad) reaches no command; the note says so" test "$(grep -c basecamp "$STUB/calls.log")" = 0 -a "$(is "$Q/a.md" closing michael "Card not closed: its Card is not a card link" && echo y)" = y
done
for odd in "$CARD?x=1" "${CARD}#__recording_5" "see $CARD" "${CARD%789}0789"; do
  ready; work a closing "PR=$GH1" "Card=$CARD"; work b doing "Card=$odd"; qm close
  check "an open note whose Card names the card, but is no card link ($odd), keeps both open" test "$(moved)" = 0 -a "$(is "$Q/a.md" closing michael "Not closed: the Card of \"b.md\" is not a card link" && echo y)" = y
  work b doing "Card=$CARD"; qm close; work b closing "PR=$GH1" "Card=$CARD"; qm close
  check "once that Card is right ($odd), the card closes with the last note" eq "$(state a)|$(state b)|$(moved)" "done|done|1"
done
ready; work a closing "PR=$GH1" "Card=$CARD?x=1"; work b doing "Card=$CARD"; qm close
check "a Card that is not a card link keeps its note although another note has the number" is "$Q/a.md" closing michael "Card not closed: its Card is not a card link"
ESCAPED=$(printf '%s' "$GLC" | sed 's|/|\&#x2F;|g')
ready; work a closing "PR=$GH1" "Card=$CARD"; gl_view opened $H success 34
for links in "<a href=\"$ESCAPED\">x</a>" "$ESCAPED $GLC/diffs $GLC#note_1"; do
  reset_calls; card false active '[]' "$links"; qm close
  check "a linked MR is found when escaped, and asked about once ($links)" eq "$(state a)|$(grep -c glab "$STUB/calls.log")" "closing|1"
done

# 13c. items and their lines
ITEM="2026-12-12 Item"
ready; work a closing "PR=$GH1" "Item=[[$ITEM]]" "Card=$CARD"; work "$ITEM" closing "Item=" "Card=$CARD"; qm close
check "an item closes in the same pass as its last line, and its card moves once" eq "$(state a)|$(state "$ITEM")|$(moved)" "done|done|1"
for pr in "" "$GH2"; do for s in doing waiting-on-michael; do
  ready; work a closing "PR=$GH1" "Item=[[$ITEM]]" "Card=$CARD"; work b $s "Item=[[$ITEM]]"; work "$ITEM" closing "PR=$pr" "Card=$CARD"; qm close
  check "an item ${pr:+with a merged PR }waits while a line of it is $s" eq "$(state a)|$(state "$ITEM")|$(moved)" "done|closing|0"
  work b closing "PR=$GH1" "Item=[[$ITEM]]"; qm close
  check "an item ${pr:+with a merged PR }closes once that line closed" eq "$(state b)|$(state "$ITEM")|$(moved)" "done|done|1"
done; done
NFC=$(printf 'Caf\303\251'); NFD=$(printf 'Cafe\314\201')
for forms in "$NFD|$NFC" "$NFC|$NFD" "Item|item"; do
  ready; work "${forms%|*}" closing; work b doing "Item=[[${forms#*|}]]"; qm close
  check "an item is found by a link that writes its name in another form ($forms)" eq "$(state "${forms%|*}")" closing
done
ready; work item closing; work b doing "Item=[[item.md]]"; qm close
check "a link that spells out .md holds its item too" eq "$(state item)" closing
ready; work a closing "Item=[[a]]"; qm close
check "a note that links itself does not wait for itself" eq "$(state a)" "done"

# 13d. failures: the note stays, and a later close from another session finishes it
retry() { # <label> <break> <repair> <moves in all> <Next while it stays, or -> <own property>
  ready; ended "$HOST/t1" $A3; work a closing "$6" "Card=$CARD"; eval "$2"; qm close
  check "$1 (${6%%=*}): exit 1, the note stays" test "$rc" = 1 -a "$(state a)" = closing
  [ "$5" = - ] || check "$1 (${6%%=*}): the note says what failed" eq "$(val "$Q/a.md" Next)" "$5"
  eval "$3"; ended "$HOST/t5" $A3; qm close
  check "$1 (${6%%=*}): the next close finishes it" eq "$(state a)|$(moved)" "done|$4"
}
AGAIN="; tried again when a session closes"
JS="$STUB/basecamp.cards.show.789"
for own in "PR=$GH1" "$P"; do
  retry "cards show exits 1" 'printf 1 > "$JS.rc"' 'rm -f "$JS.rc"' 1 "Card not closed: basecamp exited 1$AGAIN" "$own"
  retry "cards show prints no JSON" 'printf oops > "$JS.out"' card 1 "Card not closed: basecamp printed no JSON$AGAIN" "$own"
  retry "cards show answers another card" 'card; sed -i "" s/789/788/ "$JS.out"' card 1 "Card not closed: basecamp gave no card it knows$AGAIN" "$own"
  retry "cards show names steps it does not give" 'jq "del(.data.steps) | .data.subtasks_count = 1" "$JS.out" > "$T/s.tmp"; cp "$T/s.tmp" "$JS.out"' card 1 "Card not closed: basecamp gave no card it knows$AGAIN" "$own"
  retry "cards done exits 1" 'printf 1 > "$STUB/basecamp.cards.done.rc"' 'rm -f "$STUB/basecamp.cards.done.rc"' 2 "Card not closed: basecamp exited 1$AGAIN" "$own"
  retry "cards done answers not ok" 'printf "{\"ok\":false}" > "$STUB/basecamp.cards.done.out"' 'printf "{\"ok\":true}" > "$STUB/basecamp.cards.done.out"' 2 "Card not closed: basecamp gave no ok$AGAIN" "$own"
  retry "a linked MR cannot be read" 'card false active "[]" "$GLC"; printf 1 > "$STUB/glab.mr.view.34.rc"' 'rm -f "$STUB/glab.mr.view.34.rc"; gl_view merged $H success 34' 1 "Card not closed: glab exited 1 for $GLC, linked on its card$AGAIN" "$own"
  retry "the folder cannot be written" 'chmod 555 "$Q"' 'chmod 755 "$Q"; card true' 1 - "$own"
  retry "another note cannot be read" 'printf -- "---\n  State: doing\n---\n" > "$Q/odd.md"' 'rm -f "$Q/odd.md"' 1 'Not closed: "odd.md" cannot be read' "$own"
done
retry "the PR cannot be read" 'printf 1 > "$STUB/gh.pr.view.1.rc"' 'rm -f "$STUB/gh.pr.view.1.rc"' 1 n "PR=$GH1"
ready; ended "$HOST/t1" $A3; work a closing "$P"; cp "$Q/a.md" "$T/a.orig"; sed 's/^State: closing/  &/' "$T/a.orig" > "$Q/a.md"; qm close
check "the note of an ended session cannot be read: exit 1, named, the ended session is kept" test "$rc" = 1 -a "$(grep -c '^queue-merge: a.md: ' "$T/err")" -gt 0 -a "$(ends)" = 1
cp "$T/a.orig" "$Q/a.md"; qm close
check "once it can be read, the next close finishes it and forgets the session" eq "$(state a)|$(ends)" "done|0"
for shape in $'\xef\xbb\xbf---|Card: "'"$CARD"'"|---' "---|Card: \"$CARD\"|--- " "--- |Card: \"$CARD\"|---" "---|Card: \"$CARD\"|no end" '---|Item: "a"|---'; do
  ready; work a closing "PR=$GH1" "Card=$CARD"; printf '%s\n' "${shape%%|*}" "State: doing" "$(cut -d'|' -f2 <<<"$shape")" "${shape##*|}" > "$Q/odd.md"; qm close
  check "an open note it cannot read for sure ($shape) holds the card" eq "$rc|$(moved)|$(state a)|$(val "$Q/a.md" Next)" '1|0|closing|Not closed: "odd.md" cannot be read'
done
ready; work a closing "PR=$GH1" "Card=$CARD"; printf -- '---\n  State: doing\n---\n' > "$Q/x"$'\n'"Card: evil.md"; qm close
check "a line break in a note's file name does not reach another note" eq "$(val "$Q/a.md" Next)|$(grep -c '^Card: evil' "$Q/a.md")" 'Not closed: "xCard: evil.md" cannot be read|0'
ready; ended "$HOST/t1" $A3; work a closing "$P"; work b closing "PR=$GH1" "Item=[[x]]"; work c closing "PR=$GH1" "Item=[[x]]" "Card=$CARD"; printf -- '---\n  State: doing\n---\n' > "$Q/odd.md"; qm close
check "a note that cannot be read holds only a note with a card or without an Item" eq "$(state b)|$(state a)|$(state c)" "done|closing|closing"
ready; ended "$HOST/t1" $A3; work a closing "$P"; cp "$Q/a.md" "$T/a.orig"; mkdir -p "$ST"; rm -f "$T/held"
/usr/bin/python3 -I -c 'import fcntl, sys, time
held = open(sys.argv[1], "a"); fcntl.flock(held, fcntl.LOCK_EX); open(sys.argv[2], "w").close(); time.sleep(60)' "$ST/lock" "$T/held" & HOLDER=$!
for _ in $(seq 100); do [ -f "$T/held" ] && break; sleep 0.1; done
QUEUE_LOCK_WAIT=1 qm close
check "another pass holds the lock past the wait: exit 2, nothing changed, the ended session is kept" test "$rc|$(ends)" = "2|1" -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y
kill $HOLDER; wait $HOLDER 2>/dev/null
ended "$HOST/t5" $A3; qm close
check "the next close finishes it" eq "$rc|$(state a)|$(ends)" "0|done|0"
# By default macOS refuses to read a note that is only in iCloud. No case can make such a note, so this one reads
# the policy the tool's own children inherit: 1 is off, 2 is on.
ready; work a closing "PR=$GH1"
printf '/usr/bin/python3 -Ic "import ctypes; print(ctypes.CDLL(None).getiopolicy_np(3, 0))" > "$STUB/policy"\n' > "$STUB/hook.gh"
policy_off() { HOME="$HOME_T" PATH="$BIN:$PATH" /usr/bin/python3 -Ic 'import ctypes, os, sys
ctypes.CDLL(None).setiopolicy_np(3, 0, 1); os.execv(sys.argv[1], sys.argv[1:])' "$QM" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
policy_off close
check "started with iCloud downloads off, close turns them on" eq "$rc|$(state a)|$(cat "$STUB/policy")" "0|done|2"
fresh; withrow "$Q/a.md"; gh_view OPEN $H; rm "$STUB/policy"; policy_off sync
check "and so does sync" eq "$rc|$(cat "$STUB/policy")" "0|2"
ready; work a closing "PR=$GH1"; cp "$Q/a.md" "$T/a.orig"; printf 'sleep 5\n' > "$STUB/hook.gh"
{ QUEUE_CLOSE_LONGEST=1 qm close; } 2>/dev/null
check "a pass that hangs is ended, with the note as it was" test "$rc" = 142 -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y
rm -f "$STUB/hook.gh"; QUEUE_LOCK_WAIT=1 qm close
check "and does not keep the next one out" eq "$rc|$(state a)" "0|done"
ready; for bad in "$GL" "https://gitlab.com.example.com/grp/repo/-/merge_requests/3" "https://example.com/x" "https://github.com/Org/repo/pull/1;id"; do
  fresh; work a closing "PR=$bad" "Card=$CARD"; cp "$Q/a.md" "$T/a.orig"; qm close
  check "a PR it may not ask about ($bad): no call, the note unchanged, exit 1" test "$rc" = 1 -a "$(same "$Q/a.md" "$T/a.orig" && echo y)" = y -a ! -s "$STUB/calls.log"
done
ready; work a closing "PR=$GH1" "Card=$CARD"; card false active '[]' "$GL"; qm close
check "a linked MR on a host it may not ask about is not asked about, and holds nothing" eq "$(state a)|$(grep -c glab "$STUB/calls.log")" "done|0"

# 13e. something changes while a forge or Basecamp is read
during() { # <gh|basecamp> <label> <what happens> <afterwards: states and moves>
  printf '%s\nrm -f "$STUB/hook.%s"\n' "$3" "$1" > "$STUB/hook.$1"; cp "$Q/a.md" "$T/a.orig"; qm close
  check "$2: that close moves no card and leaves the note" test "$(moved)" = 0 -a "$(state a)" = closing -a "$(val "$Q/a.md" Next)" = "$5"
  qm close; check "$2: the next close does what is right then" eq "$(state a)|$(moved)" "$4"
}
ready; work a closing "PR=$GH1" "Card=$CARD"
during basecamp "the note itself changes" "sed -i '' 's/^Next: .*/Next: \"edited\"/' '$Q/a.md'" "done|1" edited
ready; work b doing "Card=$CARD"; mv "$Q/b.md" "$T/b.new"; work a closing "PR=$GH1" "Card=$CARD"
during basecamp "another open note names the card" "cp '$T/b.new' '$Q/b.md'" "done|0" n
ready; work b doing "Item=[[a]]"; mv "$Q/b.md" "$T/b.new"; work a closing "PR=$GH1"
during gh "a line of the item appears" "cp '$T/b.new' '$Q/b.md'" "closing|0" n
for b in "PR=$GH2" "$P"; do
  ready; work a closing "PR=$GH1"; work b closing "$b" "Card=$CARD"
  printf 'sed -i "" "s/^State: .*/State: doing/; s/^Pane: .*/Pane: \\"\\"/" "%s"\nrm -f "$STUB/hook.gh"\n' "$Q/b.md" > "$STUB/hook.gh"; qm close
  check "a later note is taken up again while an earlier one is read: it stays as it is (${b%%=*})" eq "$(state a)|$(state b)|$(moved)" "done|doing|0"
done
ready; work a closing "PR=$GH1" "Card=$CARD"; work b doing "Card=$CARD"
during gh "the only other note that names the card is done" "sed -i '' 's/^State: doing/State: done/' '$Q/b.md'" "done|1" n

# 13f. ended sessions, and what a dry run leaves
ready; work a closing "$P"; ended "$HOST/t1" $A1; ended "$HOST/t1" $A2; qm close
check "a session that ended before the note's time, or at it, is not the note's: forgotten, the note stays" eq "$(state a)|$(ends)" "closing|0"
ready; work a closing "$P"; mkdir -p "$ST/ended"; printf 'not a pane\n' > "$ST/ended/x"; printf '%s/t1\n' "$HOST" > "$ST/ended/y"; qm close
check "an ended file it cannot read closes nothing" eq "$rc|$(state a)" "0|closing"
ready; work a closing "$P" "Card=$CARD"; ended "$HOST/t1" $A3; card false active '[{"completed":false}]'; qm close
check "a session is remembered while its note waits for the card" eq "$(state a)|$(ends)" "closing|1"
full() {
  ready; gh_view OPEN $H 3; gh_view CLOSED $H 4; ended "$HOST/t1" $A3; ended "$HOST/t9" $A3
  work a closing "PR=$GH1" "Item=[[$ITEM]]" "Card=$CARD"; work "$ITEM" closing "Item=" "Card=$CARD"
  work b closing "PR=$GH3"; work c closing "PR=$GH4"; work d closing "$P"; work e doing "PR=$GH1"; work f closing "PR=$GL"
}
full; rm -f "$ST/lock"; mkdir "$T/before"; cp -p "$Q"/*.md "$T/before/"; qm close --dry-run
check "a dry run leaves every note byte for byte" diff -r "$T/before" "$Q"
check "a dry run keeps the ended sessions, makes no lock and moves no card" test "$(ends)|$(moved)" = "2|0" -a ! -e "$ST/lock"
check "a dry run names what it would close: the line, its item, and the ended session's note" eq "$(grep -c 'would close' "$T/err")" 3
check "a dry run names the note it would hand back" eq "$(grep -c '^queue-merge: c.md: would' "$T/err")" 1
check "a dry run leaves no temporary file" no_temp
qm close; mkdir "$T/after"; cp -p "$Q"/*.md "$T/after/"
check "the pass after it does that" eq "$(state a)|$(state "$ITEM")|$(state b)|$(state c)|$(state d)|$(state e)|$(state f)|$(moved)|$(ends)" "done|done|closing|waiting-on-michael|done|doing|closing|1|0"
reset_calls; qm close
check "a second pass changes nothing and moves no card" test "$(diff -r "$T/after" "$Q" && echo y)|$(moved)" = "y|0"
qm close --dry; check "close with an unknown option: exit 2" rc_is 2
QUEUE_DIR="$T/nofolder" qm close; check "close with no queue folder: exit 2" rc_is 2
fresh; clear_stubs; reset_calls
check "every command of a close ran from /" eq "$(sort -u "$STUB/cwd.log")" /

# 13g. watch: it waits for a PR to merge or close, on a clock the case moves
cat > "$T/watch.py" <<'EOF'
import importlib.machinery, importlib.util, json, os, sys, time
sys.dont_write_bytecode = True
path, url, answers, costs, jumps, out = sys.argv[1:7]
answers = answers.split(",")
costs = [float(n) for n in costs.split(",") if n]
jumps = [float(n) for n in jumps.split(",") if n]
stub = os.environ["STUB"]
loader = importlib.machinery.SourceFileLoader("queue_merge", path)
tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("queue_merge", loader))
loader.exec_module(tool)
START = 1800000000.0
reads, sleeps, seen = [], [], {}


class Clock:
    now = START

    def __getattr__(self, name):
        return getattr(time, name)

    def time(self):
        return self.now

    def sleep(self, n):
        if n < 0:
            raise ValueError("a negative sleep")
        sleeps.append(n)
        self.now += n + (jumps[len(sleeps) - 1] if len(sleeps) <= len(jumps) else 0)


clock = tool.time = Clock()
call = tool.call
GITHUB = {"open": "OPEN", "merged": "MERGED", "closed": "CLOSED"}
GITLAB = {"open": "opened"}
AZURE = {"open": "active", "merged": "completed", "closed": "abandoned"}


def answer(name, word):
    """What the stub of this forge prints and exits with."""
    word, _, head = word.partition(":")
    head = head or "a" * 40
    if word == "fail":
        return "", 1
    if word == "junk":
        return "not json", 0
    if name == "gh":
        return json.dumps({"state": GITHUB[word], "headRefOid": head}), 0
    if name == "glab":
        return json.dumps({"state": GITLAB.get(word, word), "sha": head}), 0
    return json.dumps({"status": AZURE[word], "lastMergeSourceCommit": {"commitId": head}}), 0


def read(cmd):
    """The tool's own call, answered by the stub; a read repeated as it was is replayed, and logged."""
    n = len(reads)
    reads.append(clock.now - START)
    word = answers[min(n, len(answers) - 1)]
    clock.now += costs[n] if n < len(costs) else 0
    key = (tuple(cmd), word)
    if key in seen:
        with open(os.path.join(stub, "calls.log"), "a") as log:
            log.write(" ".join(cmd) + "\n")
    else:
        text, code = answer(cmd[0], word)
        base = os.path.join(stub, ".".join(cmd[:3]))
        for end, value in ((".out", text), (".rc", str(code))):
            with open(base + end, "w") as target:
                target.write(value)
        try:
            seen[key] = call(cmd)
        except tool.ForgeError as err:
            seen[key] = err
    if isinstance(seen[key], Exception):
        raise seen[key]
    return seen[key]


tool.call = read
code = tool.main(["watch", url])
for name, values in (("reads", reads), ("sleeps", sleeps)):
    with open(os.path.join(out, name), "w") as target:
        target.write(" ".join("%g" % n if n < 1e5 else "%d" % n for n in values))
sys.exit(code)
EOF
# watching <url> <answers> [<costs>] [<jumps>]: watch with read n answered by word n (the last one
# repeats) and taking cost n, and sleep n lasting jump n longer; $T/reads holds when each read
# started, $T/sleeps the sleeps asked for
watching() {
  clear_stubs; drop_calls; : > "$T/reads"; : > "$T/sleeps"
  TZ=CET-1 HOME="$HOME_T" PATH="$BIN:$PATH" /usr/bin/python3 -I "$T/watch.py" "$QM" "$1" "$2" "${3-}" "${4-}" "$T" >"$T/out" 2>"$T/err"; rc=$?
  cp "$STUB/calls.log" "$T/calls"; reset_calls
}
GLC=https://gitlab.com/grp/sub/repo/-/merge_requests/34
only() { # only <url>: every call was the one read of its forge, once per read
  local read
  case $1 in "$GH") read="gh pr view $GH --json state,headRefOid" ;; "$GLC") read="glab mr view 34 -R gitlab.com/grp/sub/repo --output json" ;; *) read="az repos pr show --id 56 --org https://dev.azure.com/org --output json" ;; esac
  [ "$(grep -cxF -- "$read" "$T/calls")|$(grep -c '' "$T/calls")" = "$(wc -w < "$T/reads" | tr -d ' ')|$(wc -w < "$T/reads" | tr -d ' ')" ]
}
# watched <label> <url> <rc> <stdout> [<reads>]: how the last watch ended, by its forge's read alone
watched() {
  local label=$1 url=$2 want=$3 said=$4
  if [ "$rc" = "$want" ] && [ "$(cat "$T/out")" = "$said" ] && only "$url" && [ "${5-$(cat "$T/reads")}" = "$(cat "$T/reads")" ]; then _pass "watch: $label"
  else _fail "watch: $label" "rc=$rc out: $(head -c 300 "$T/out") err: $(head -c 300 "$T/err") reads: $(head -c 120 "$T/reads") calls: $(head -3 "$T/calls")"; fi
}
last_read() { [ "$(awk '{ print $NF }' "$T/reads")" = "$1" ]; }
refused() { [ "$rc" = 2 ] && [ ! -s "$T/out" ] && grep -qF -- "$1" "$T/err"; }
for url in "$GH" "$GLC" "$AZ"; do
  host=${url#https://}; host=${host%%/*}
  watching "$url" merged; watched "$host: merged at the first read" "$url" 0 "merged $url at $H" 0
  watching "$url" "open,open,merged:$H2"; watched "$host: open twice, then merged, with the head of the merge" "$url" 0 "merged $url at $H2" "0 60 120"
  watching "$url" open,closed; watched "$host: closed without merging" "$url" 0 "closed $url" "0 60"
done
for word in fail junk; do
  watching "$GH" "$word,merged"
  check "watch: a first read that gives $word ends it at once, with the reason" refused "the PR cannot be read: gh"
  check "watch: and it asked once ($word)" eq "$(cat "$T/reads")" 0
done
watching "$GLC" open,fail,junk,locked,merged 0,5,5,5; watched "a failed read, a nonsense one and an unknown state are tried again a minute later" "$GLC" 0 "merged $GLC at $H" "0 60 120 180 240"
watching "$GH" open,open,merged 25,25,25; watched "a slow read does not stretch the minute" "$GH" 0 "merged $GH at $H" "0 60 120"
watching "$GH" open,merged 70; watched "a read longer than the minute is followed at once" "$GH" 0 "merged $GH at $H" "0 70"
watching "$GH" open,merged -3600; watched "a clock set back does not stop it" "$GH" 0 "merged $GH at $H"
check "watch: and the next read is a minute away" eq "$(cat "$T/sleeps")" 60
watching "$GH" open 70; watched "still open after 72 hours" "$GH" 1 "expired $GH: still open after 72 hours"
check "watch: its last read is at 72 hours" last_read 259200
watching "$GH" open,fail; watched "unreadable to the end: since when" "$GH" 1 "expired $GH: not readable since $(TZ=CET-1 date -r 1800000060 '+%Y-%m-%d %H:%M')"
check "watch: unreadable, it still looked for 72 hours" last_read 259200
watching "$GH" open,fail,open "" 0,259080; watched "readable again at the limit: still open" "$GH" 1 "expired $GH: still open after 72 hours" "0 60 259200"
watching "$GH" open,merged "" 288000; watched "a Mac that slept past the limit looks once more: merged" "$GH" 0 "merged $GH at $H" "0 288060"
watching "$GH" open,fail,merged 0,288000; watched "a Mac that slept past the limit during a read looks once more" "$GH" 0 "merged $GH at $H" "0 60 288060"
watching "$GH" open "" 288000; watched "a Mac that slept past the limit looks once more: still open" "$GH" 1 "expired $GH: still open after 72 hours" "0 288060"
watching "$GH" "merged:$(printf %s "$H" | tr a A)"; watched "the head is printed in lower case" "$GH" 0 "merged $GH at $H"
for url in "$GL" https://example.com/x "$GH/" "$GH?x=1"; do
  drop_calls; qm watch "$url"
  check "watch refuses $url without a call" test -n "$(refused "not a pull request the watch asks about" && no_calls && echo y)"
done
drop_calls; qm watch; check "watch with no URL: usage" refused "usage: "
qm watch "$GH" "$GH"; check "watch with two URLs: usage" refused "usage: "
check "watch: usage makes no call" no_calls
fresh; withrow "$Q/a.md"; work b closing "PR=$GH"; rm -rf "$T/before"; mkdir "$T/before"; cp -p "$Q"/*.md "$T/before/"
watching "$GH" open,merged; check "watch leaves the queue folder byte for byte" diff -r "$T/before" "$Q"
QUEUE_DIR="$T/nofolder" watching "$GH" merged; watched "it needs no queue folder" "$GH" 0 "merged $GH at $H"
fresh; clear_stubs; reset_calls

# 14. the tool only reads from the forges, and of Basecamp it knows two calls
check "across the whole suite the tool made forge calls" test -s "$STUB/all.log"
check "across the whole suite the tool made only the three reads and the two Basecamp calls" eq "$(grep -cvE "$READS" "$STUB/all.log")" 0
printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
