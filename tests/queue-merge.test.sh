#!/usr/bin/env bash
# Tests for dot_local/bin/executable_queue-merge: it writes the Merge, PR, Head and MergeCommand
# properties of a queue note and merges nothing. `gh`, `glab` and `az` are stubs first on PATH
# that log every call and answer from files the case writes; QUEUE_DIR is a temporary directory.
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

T="$(mktemp -d "${TMPDIR:-/tmp}/queue-merge.XXXXXX")"
trap 'rm -rf "$T"' EXIT
BIN="$T/bin"; STUB="$T/stub"; Q="$T/queue"; OUT="$T/outside"
mkdir "$BIN" "$STUB" "$Q" "$OUT"
# One stub for gh, glab and az: it logs its arguments, runs hook.<name> when there is one, logs a
# merge call to merge.log, and answers from <name>.<sub>.<sub>[.<id>].out and .rc (the id is the
# PR number in the URL, the number argument or --id).
cat > "$BIN/gh" <<'EOF'
#!/bin/sh
n=${0##*/}; d=$STUB
printf '%s %s\n' "$n" "$*" >> "$d/calls.log"
id=; prev=
for a in "$@"; do [ "$prev" = --id ] && id=$a; prev=$a; done
[ -n "$id" ] || id=${3##*/}
k="$n.$1.$2"
[ -f "$d/hook.$n" ] && sh "$d/hook.$n"
case $k in *.merge) printf '%s %s\n' "$n" "$*" >> "$d/merge.log"; exit 0 ;; esac
for f in "$d/$k.$id.out" "$d/$k.out"; do [ -f "$f" ] && { cat "$f"; break; }; done
for f in "$d/$k.$id.rc" "$d/$k.rc"; do [ -f "$f" ] && exit "$(cat "$f")"; done
exit 0
EOF
cp "$BIN/gh" "$BIN/glab"; cp "$BIN/gh" "$BIN/az"; chmod 755 "$BIN/gh" "$BIN/glab" "$BIN/az"
export STUB QUEUE_DIR="$Q"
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
GLPRE="glab mr view 34 -R gitlab.example.com/grp/sub/repo --output json | jq -e '.head_pipeline.status == \"success\" and .sha == \"$H\"' && "
READS='^(gh pr view https://github.com/Org/repo/pull/[0-9]+ --json state,headRefOid|glab mr view [0-9]+ -R gitlab.example.com/grp/sub/repo --output json|az repos pr show --id [0-9]+ --org https://dev.azure.com/org --output json)$'
ROWFILE="$T/rowlines"

rc=0
# qm <args>: run the tool against the stubs; $T/out, $T/err and rc
qm() { PATH="$BIN:$PATH" "$QM" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
gh_view() { printf '{"state":"%s","headRefOid":"%s"}' "$1" "$2" > "$STUB/gh.pr.view${3:+.$3}.out"; }
gl_view() { printf '{"state":"%s","sha":"%s","title":"t","head_pipeline":{"status":"%s"}}' "$1" "$2" "${3:-success}" > "$STUB/glab.mr.view${4:+.$4}.out"; }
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
val() { sed -n '2,/^---$/{/^---$/q;p;}' "$1" | sed -n "s/^$2: \"\\(.*\\)\"\$/\\1/p" | sed 's/\\"/"/g; s/\\\\/\\/g'; }
cleared() { grep -qx 'Merge: ""' "$1" && grep -qx 'PR: ""' "$1" && grep -qx 'Head: ""' "$1" && grep -qx 'MergeCommand: ""' "$1"; }
strip4() { grep -vE '^(Merge|PR|Head|MergeCommand): ' "$1"; }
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
gl_cond() { # <state> <sha> <pipeline status> <label> <merge calls expected: 0 or 1>
  gl_view "$1" "$2" "$3"
  run_cmd "$GLC"
  if [ "$5" = 0 ]; then check "conditional GitLab command, $4: the merge stub is never called" no_merge
  else check "conditional GitLab command, $4: the merge stub is called once, with the head pin" eq "$(cat "$STUB/merge.log")" "$GLCMD"; fi
}
gl_cond opened $H pending "pipeline pending" 0
gl_cond opened $H failed "pipeline failed" 0
gl_cond opened $H2 success "green pipeline reported for another sha" 0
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
  check "set with '$state': all four are empty" cleared "$Q/b.md"
  check "set with '$state': the rest of the note is byte for byte" eq "$(strip4 "$Q/b.md")" "$(strip4 "$T/b.orig")"
  qm set "$Q/c.md" $GH $H "${PFX}$state"
  check "set with '$state' on a note without the keys: byte for byte unchanged" same "$Q/c.md" "$T/c.orig"
  reset_calls
done
for case in "MERGED $H|a merged PR" "CLOSED $H|a closed PR" "OPEN $H2|a forge head other than <head>"; do
  label=${case#*|}; set -- ${case%%|*}
  cp "$T/b.orig" "$Q/b.md"; cp "$T/c.orig" "$Q/c.md"
  gh_view "$1" "$2"
  qm set "$Q/b.md" $GH $H "$SAFE"
  check "set with $label clears a row the note had: exit 0, a reason on stderr" test "$rc" = 0 -a -s "$T/err"
  check "set with $label: all four are empty" cleared "$Q/b.md"
  qm set "$Q/c.md" $GH $H "$SAFE"
  check "set with $label on a note without the keys: byte for byte unchanged" same "$Q/c.md" "$T/c.orig"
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
  check "set with a forge answering '$how': a note without the keys is unchanged" same "$Q/c.md" "$T/c.orig"
  reset_calls
done
clear_stubs

# 5. set keeps every other byte of the note
note "$Q/d.md"; cp "$Q/d.md" "$T/d.orig"
gh_view OPEN $H
qm set "$Q/d.md" $GH $H "$SAFE"
row "safe to merge" "$GH" "$H" "$GHCMD" > "$ROWFILE"
sed '/^Item: /r '"$ROWFILE" "$T/d.orig" > "$T/d.want"
check "set adds the four keys after Item and changes nothing else (Next holding ': ' and a quote, a body, a second block)" same "$Q/d.md" "$T/d.want"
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
awk -v rows="$ROWFILE" 'NR > 1 && $0 == "---" && !done { while ((getline l < rows) > 0) print l; done = 1 } { print }' "$T/e.orig" > "$T/e.want"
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
check "clear: all four are empty" cleared "$Q/h.md"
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
GH1=https://github.com/Org/repo/pull/1; GH2=https://github.com/Org/repo/pull/2; GH3=https://github.com/Org/repo/pull/3
GH4=https://github.com/Org/repo/pull/4; GH5=https://github.com/Org/repo/pull/5; GH88=https://github.com/Org/repo/pull/88
GL6=https://gitlab.example.com/grp/sub/repo/-/merge_requests/6; GL7=https://gitlab.example.com/grp/sub/repo/-/merge_requests/7
GL9=https://gitlab.example.com/grp/sub/repo/-/merge_requests/9
AZ10=https://dev.azure.com/org/Project/_git/repo/pullrequest/10; AZ11=https://dev.azure.com/org/Project/_git/repo/pullrequest/11
mkrow 1-merged.md "safe to merge" $GH1 $H "gh pr merge 1 pin"
mkrow 2-closed.md "safe to merge" $GH2 $H "gh pr merge 2 pin"
mkrow 3-moved.md "safe to merge once CI is green" $GH3 $H "gh pr merge 3 pin"
mkrow 4-open.md "safe to merge" $GH4 $H "gh pr merge 4 pin" doing
mkrow 5-open-done.md "safe to merge once CI is green" $GH5 $H "gh pr checks 5 && gh pr merge 5 pin" done
mkrow 6-gitlab-open.md "safe to merge" $GL6 $H "glab mr merge 6 pin"
mkrow 7-gitlab-down.md "safe to merge" $GL7 $H "glab mr merge 7 pin"
mkrow 8-invalid.md "check first" $GH88 $H "gh pr merge 88 pin"
mkrow 9-gitlab-merged.md "safe to merge" $GL9 $H "glab mr merge 9 pin"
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
check "sync keeps an open row whatever the note's State (doing and done)" eq "$(val "$Q/4-open.md" Merge)|$(val "$Q/5-open-done.md" Merge)" "safe to merge|safe to merge once CI is green"
check "sync names the note whose forge failed on stderr" grep -q '7-gitlab-down' "$T/err"
for u in $GH4 $GH5 $GL6 $GL7 $AZ10; do check "sync prints the row left: $u" grep -qxF "$u" "$T/out"; done
for u in $GH1 $GH2 $GH3 $GH88 $GL9 $AZ11; do check "sync prints no cleared row: $u" eq "$(grep -cF "$u" "$T/out")" 0; done
check "sync prints one block each: the head and the command follow the URL" eq "$(grep -A2 -xF "$GH4" "$T/out" | tail -n +2 | tr '\n' '|')" "$H|gh pr merge 4 pin|"
check "sync prints the project before the URL" eq "$(grep -B1 -xF "$GH4" "$T/out" | head -n 1)" "Org/repo"
check "sync prints five blocks and nothing else" eq "$(grep -c '^Org/repo$' "$T/out")|$(grep -c . "$T/out")" "5|20"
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
mkrow 16-badhead.md "safe to merge" $GH4 "zz" "gh pr merge 4 pin"
mkrow 17-badurl.md "safe to merge" "https://example.com/x" $H "gh pr merge"
mkrow 18-meta.md "safe to merge" "https://github.com/Org/repo;id/pull/4" $H "gh pr merge"
qm sync
check "sync clears a row whose Head is not 40 hex characters" cleared "$Q/16-badhead.md"
check "sync clears a row whose PR is not a URL of a known forge" cleared "$Q/17-badurl.md"
check "sync clears a row whose PR URL has a shell metacharacter" cleared "$Q/18-meta.md"
check "sync calls no forge for those" eq "$(grep -cE 'pull/4 |https://example.com|;id' "$STUB/calls.log")" 0
reset_calls
rm -f "$Q"/*.md "$Q"/*.txt
qm sync
check "sync of an empty folder: exit 0, nothing printed" test "$rc" = 0 -a ! -s "$T/out" -a ! -s "$T/err"
QUEUE_DIR="$T/nofolder" qm sync
check "sync with no queue folder: exit 2" rc_is 2
clear_stubs

# 10. a note changed while the forge was asked
mkrow j.md "safe to merge" $GH4 $H "gh pr merge 4 pin"; cp "$Q/j.md" "$T/j.orig"
mkrow j2.md "safe to merge" $GH4 $H2 "gh pr merge 4 other"; mv "$Q/j2.md" "$T/j.changed"
gh_view MERGED $H 4
printf 'cp "$STUB_CHANGED" "$QUEUE_DIR/j.md"\n' > "$STUB/hook.gh"
STUB_CHANGED="$T/j.changed" qm sync
check "sync: a note whose four values changed during the forge call is not written" same "$Q/j.md" "$T/j.changed"
check "sync: that run exits 1 and names the note on stderr" test "$rc" = 1 -a -n "$(grep 'j.md' "$T/err")"
check "sync: the row printed is what the note holds now" eq "$(grep -c 'gh pr merge 4 other' "$T/out")|$(grep -c 'gh pr merge 4 pin' "$T/out")" "1|0"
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

# 11. the tool only reads from the forges
check "across the whole suite the tool made forge calls" test -s "$STUB/all.log"
check "across the whole suite the tool made only the three reads" eq "$(grep -cvE "$READS" "$STUB/all.log")" 0
check "the tool source runs no shell and gives every forge call a 30-second timeout" \
  sh -c "! grep -qE 'shell=True|os\.system|os\.popen' '$QM' && grep -q 'timeout=30' '$QM'"

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
