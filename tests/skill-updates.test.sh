#!/usr/bin/env bash
# test-slow  # 11 s on 2027-01-02
# Mocked test for .scripts/skill-updates.sh: stubs gh on PATH (served from per-case
# environment variables, every call appended to $CALLS) and asserts the stdout lines, the
# exit codes, the 404 fallback, the validation of every gh answer, and the --open-issues
# dedupe and ordering. The script runs under /bin/bash to pin Bash 3.2 compatibility.
# Run: ./tests/skill-updates.test.sh
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
SCAN=dot_local/bin/executable_agent-text-scan
for f in .scripts/skill-updates.sh "$SCAN"; do [ -f "$SRC/$f" ] || { echo "missing script under test: $SRC/$f" >&2; exit 2; }; done
T=$(mktemp -d "${TMPDIR:-/tmp}/skill-updates.XXXXXX") || { echo "cannot create a temp dir" >&2; exit 2; }
# The script works from its own repository root, and bash 3.2 may put here-documents there (run.sh, --run-one):
# run it from a copy, with the scanner it calls beside it.
SCRIPT="$T/repo/.scripts/skill-updates.sh"
mkdir -p "$T/repo/.scripts" "$T/repo/dot_local/bin" && cp "$SRC/.scripts/skill-updates.sh" "$SCRIPT" && cp "$SRC/$SCAN" "$T/repo/$SCAN" || exit 2
BIN="$T/bin"; NOGH="$T/nogh"; CALLS="$T/calls.log"
mkdir -p "$BIN" "$NOGH"
trap 'rm -rf "$T"' EXIT
PWDLOG="$T/gh-pwd.log"; export PWDLOG
pass=0; fail=0; OUT=""; ERR=""; RC=0

P=e27ceeff60368cf6966b4ea00a5b9b36418ee9a0
B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
C=cccccccccccccccccccccccccccccccccccccccc
Q=1111111111111111111111111111111111111111   # the second repo's pin
D=dddddddddddddddddddddddddddddddddddddddd   # the second repo's newer commit

# gh is stubbed on PATH. Responses come from variables keyed on the repo (and ref):
#   REL_{OUT,RC,ERR}_<REPO>          api repos/<o>/<r>/releases/latest --jq .tag_name
#   COM_{OUT,RC,ERR}_<REPO>_<REF>    api repos/<o>/<r>/commits/<ref> --jq .sha
#   LABEL_{RC,ERR}, LIST_{OUT,CLOSED,PAGE2,RC,ERR}, CREATE_{RC,ERR}, CMP_{OUT,RC,ERR}
#   (CMP serves `api -H Accept: application/vnd.github.diff repos/<o>/<r>/compare/<old>...<new>`)
# `api [--paginate] repos/{owner}/{repo}/issues?...` serves LIST_OUT, plus LIST_CLOSED when the query has
# state=all, plus LIST_PAGE2 when --paginate is also given.
# An unconfigured call fails loudly (rc 99), so a missing fixture never reads as a pass.
cat > "$BIN/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"; pwd > "$PWDLOG"
key() { printf '%s' "$1" | tr 'a-z' 'A-Z' | tr -c 'A-Z0-9' '_'; }
emit() {  # emit <OUT var> <RC var> <ERR var>
  local o=${!1-} r=${!2-99} e=${!3-stub: unconfigured call}
  [ -z "$o" ] || printf '%s\n' "$o"
  [ -z "$e" ] || [ "$r" = 0 ] || printf '%s\n' "$e" >&2
  exit "$r"
}
case "$*" in
  "api --paginate repos/{owner}/{repo}/issues?"*|"api repos/{owner}/{repo}/issues?"*)
    all=; case "$*" in *"state=all"*) all=1 ;; esac
    if [ -n "$all" ]; then
      LIST_OUT=$(printf '%s\n%s' "${LIST_OUT-}" "${LIST_CLOSED-}" | grep -v '^$')
      case "$*" in "api --paginate "*) LIST_OUT=$(printf '%s\n%s' "$LIST_OUT" "${LIST_PAGE2-}" | grep -v '^$') ;; esac
    fi
    emit LIST_OUT LIST_RC LIST_ERR ;;
  "api repos/"*"/releases/latest --jq .tag_name")
    p=${2#repos/}; r=$(key "$(basename "${p%/releases/latest}")")
    emit "REL_OUT_$r" "REL_RC_$r" "REL_ERR_$r" ;;
  "api repos/"*"/commits/"*" --jq .sha")
    p=${2#repos/}; repo=$(key "$(basename "$(dirname "$(dirname "$p")")")")
    ref=$(key "$(basename "$p")")
    emit "COM_OUT_${repo}_$ref" "COM_RC_${repo}_$ref" "COM_ERR_${repo}_$ref" ;;
  "api -H Accept: application/vnd.github.diff repos/"*"/compare/"*)
    emit CMP_OUT CMP_RC CMP_ERR ;;
  "label create"*)  r=${LABEL_RC-0}; [ "$r" = 0 ] || printf '%s\n' "${LABEL_ERR-}" >&2; exit "$r" ;;
  "issue create"*)  r=${CREATE_RC-0}; [ "$r" = 0 ] || printf '%s\n' "${CREATE_ERR-}" >&2; exit "$r" ;;
  *) echo "stub gh: unexpected call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "$BIN/gh"

key() { printf '%s' "$1" | tr 'a-z' 'A-Z' | tr -c 'A-Z0-9' '_'; }
# rel <repo> <out> [rc] [err]   com <repo> <ref> <out> [rc] [err]
rel() { local r; r=$(key "$1"); export "REL_OUT_$r=$2" "REL_RC_$r=${3:-0}" "REL_ERR_$r=${4:-}"; }
com() { local k; k="$(key "$1")_$(key "$2")"; export "COM_OUT_$k=$3" "COM_RC_$k=${4:-0}" "COM_ERR_$k=${5:-}"; }
CLEAN_DIFF=$(printf '%s\n' '--- a/README.md' '+++ b/README.md' '@@ -1,1 +1,2 @@' ' kept' '+an added line')
ZWSP=$(printf '\342\200\213')
ZW_DIFF=$(printf '%s\n' '--- a/README.md' '+++ b/README.md' '@@ -1,1 +1,2 @@' ' kept' "+a${ZWSP}b")
reset() {
  local v
  for v in $(compgen -v | grep -E '^(REL|COM|LABEL|LIST|CREATE|CMP)_'); do unset "$v"; done
  export LABEL_RC=0 LIST_OUT= LIST_CLOSED= LIST_PAGE2= LIST_RC=0 CREATE_RC=0
  export CMP_OUT="$CLEAN_DIFF" CMP_RC=0 CMP_ERR=
  rel clarity v0.2.1; com clarity v0.2.1 "$P"
  : > "$CALLS"
}
# entry <name> <owner/repo> <sha> [tag comment]
entry() {
  printf '[".agents/skills/%s"]\n    type = "archive"\n' "$1"
  [ -z "${4:-}" ] || printf '    # %s\n' "$4"
  printf '    url = "https://github.com/%s/archive/%s.tar.gz"\n    exact = true\n    stripComponents = 1\n' "$2" "$3"
  printf '    include = ["*/SKILL.md", "*/LICENSE"]\n\n'
}
clarity() { entry clarity addyosmani/clarity "$P" "${1-v0.2.1}"; }
# run <externals content> [script args...] ; sets OUT (stdout), ERR (stderr), RC
run() {
  printf '%s\n' "$1" > "$T/externals.toml"; shift
  : > "$CALLS"
  OUT=$(CALLS="$CALLS" PATH="$BIN:$PATH" /bin/bash "$SCRIPT" --externals "$T/externals.toml" "$@" 2>"$T/err"); RC=$?
  ERR=$(cat "$T/err")
}
_pass() { echo "  PASS: $1"; pass=$((pass + 1)); }
_fail() {
  echo "  FAIL: $1"
  printf '%s\n' "$OUT" | sed 's/^/    out| /'; printf '%s\n' "$ERR" | sed 's/^/    err| /'
  [ ! -s "$CALLS" ] || sed 's/^/    call| /' "$CALLS"
  fail=$((fail + 1))
}
out_is()    { if [ "$OUT" = "$1" ]; then _pass "$2"; else _fail "$2"; fi; }
out_has()   { case "$OUT" in *"$1"*) _pass "$2" ;; *) _fail "$2" ;; esac; }
out_hasnt() { case "$OUT" in *"$1"*) _fail "$2" ;; *) _pass "$2" ;; esac; }
err_has()   { case "$ERR" in *"$1"*) _pass "$2" ;; *) _fail "$2" ;; esac; }
rc_is()     { if [ "$RC" -eq "$1" ]; then _pass "$2"; else _fail "$2"; fi; }
called()     { if grep -qF -- "$1" "$CALLS"; then _pass "$2"; else _fail "$2"; fi; }
tail_is() {  # tail_is <expected block> <label>: the last lines of the recorded gh calls
  local want=$1 n got
  n=$(printf '%s\n' "$want" | wc -l | tr -d ' ')
  got=$(tail -n "$n" "$CALLS")
  if [ "$got" = "$want" ]; then _pass "$2"; else _fail "$2"; printf '    want| %s\n' "$want"; printf '    got | %s\n' "$got"; fi
}
called_line() { if grep -qxF -- "$1" "$CALLS"; then _pass "$2"; else _fail "$2"; fi; }
not_called() { if grep -qF -- "$1" "$CALLS"; then _fail "$2"; else _pass "$2"; fi; }
line_of() { grep -nF -- "$1" "$CALLS" | head -n 1 | cut -d: -f1; }

echo "A. default mode"
reset
run "$(clarity)"
out_is "current: clarity v0.2.1" "pin equals the release commit: current line"
rc_is 0 "current: exit 0"
not_called "vnd.github.diff" "default mode fetches no compare diff"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
run "$(clarity)"
out_is "update: clarity v0.2.1 → v0.3.0 https://github.com/addyosmani/clarity/compare/$P...$B" "newer release: update line with compare URL"
rc_is 1 "update: exit 1"

reset; rel clarity '{"message":"Not Found","status":"404"}' 1 "gh: Not Found (HTTP 404)"
com clarity HEAD "$C"
run "$(clarity)"
out_is "update: clarity v0.2.1 → ccccccc https://github.com/addyosmani/clarity/compare/$P...$C" "no releases: falls back to HEAD with a short-SHA label"
rc_is 1 "404 fallback: exit 1"
called "api repos/addyosmani/clarity/commits/HEAD --jq .sha" "404 fallback asked for HEAD"

reset; rel clarity '' 1 "gh: Bad Gateway (HTTP 502)"
run "$(clarity)"
rc_is 2 "releases HTTP 502: exit 2"
out_hasnt "current:" "releases HTTP 502: no current line"
out_hasnt "update:" "releases HTTP 502: no update line"
not_called "commits/HEAD" "releases HTTP 502: no HEAD fallback"

reset; rel clarity '' 0
run "$(clarity)"
rc_is 2 "empty release answer with exit 0: exit 2"
out_hasnt "current:" "empty release answer: no current line"

reset; rel clarity null 0
run "$(clarity)"
rc_is 2 "release lookup returns null: exit 2"
out_is "" "release null: no stdout"

reset; rel clarity 'v1 beta' 0
run "$(clarity)"
rc_is 2 "release tag with whitespace: exit 2"

reset; rel clarity 'v1|x' 0; com clarity 'v1|x' "$B"
run "$(clarity)"
rc_is 2 "release tag with a pipe: exit 2"
out_is "" "release tag with a pipe: no stdout"

reset; com clarity v0.2.1 null 0
run "$(clarity)"
rc_is 2 "commit lookup returns null: exit 2"
out_is "" "commit null: no current or update line"

reset; com clarity v0.2.1 not-a-sha 0
run "$(clarity)"
rc_is 2 "commit lookup returns not-a-sha: exit 2"
out_is "" "not-a-sha: no current or update line"

reset; com clarity v0.2.1 "${P%?}" 0
run "$(clarity)"
rc_is 2 "39-character commit: exit 2"

reset; com clarity v0.2.1 '' 0
run "$(clarity)"
rc_is 2 "empty commit answer with exit 0: exit 2"

reset; com clarity v0.2.1 '' 1 "gh: Not Found (HTTP 404)"
run "$(clarity)"
rc_is 2 "commit lookup HTTP 404 does not fall back: exit 2"
not_called "commits/HEAD" "commit 404 made no HEAD call"

reset
printf '%s\n' "$(clarity)" > "$T/externals.toml"
OUT=$(CALLS="$CALLS" PATH="$NOGH:/usr/bin:/bin" /bin/bash "$SCRIPT" --externals "$T/externals.toml" 2>"$T/err"); RC=$?; ERR=$(cat "$T/err")
rc_is 2 "gh absent from PATH: exit 2"
err_has "skill-updates: " "gh absent: diagnostic is prefixed"

reset
run '[".agents/skills/clarity"]
    type = "archive"
    url = "https://example.com/clarity.tar.gz"'
rc_is 2 "non-GitHub URL: exit 2"
out_is "" "non-GitHub URL: no stdout"

reset
run '[".agents/skills/clarity"]
    type = "archive"
    exact = true'
rc_is 2 "entry without a url: exit 2"

reset
run "$(clarity '')"
out_is "current: clarity e27ceef" "no tag comment: the pinned label is the 7-character SHA"

reset
run "$(clarity 'v1|x')"
out_is "current: clarity e27ceef" "a tag comment containing a pipe is ignored, not a corrupt record"
rc_is 0 "pipe in tag comment: exit 0"

reset
run "$(clarity 'some prose')"
out_is "current: clarity e27ceef" "a comment that is not a tag is ignored"

reset
run '[".agents/skills/clarity"]
    type = "archive"
    # v0.2.1

    url = "https://github.com/addyosmani/clarity/archive/'"$P"'.tar.gz"'
out_is "current: clarity e27ceef" "a blank line between the tag comment and url resets the label"

reset
run '[".agents/skills/clarity"]
    type = "archive"
    # v0.2.1
    exact = true
    url = "https://github.com/addyosmani/clarity/archive/'"$P"'.tar.gz"'
out_is "current: clarity e27ceef" "a tag comment must sit directly above url"

reset; rel other v1.0.0; com other v1.0.0 "$D"
run "$(clarity)
$(entry other someone/other "$Q" v0.9.0)"
out_is "current: clarity v0.2.1
update: other v0.9.0 → v1.0.0 https://github.com/someone/other/compare/$Q...$D" "two entries: only the stale one has update"
rc_is 1 "two entries, one stale: exit 1"

reset
run "$(printf '[".claude/other"]\n    url = "https://example.com/x"\n\n')
$(clarity)"
out_is "current: clarity v0.2.1" "entries outside .agents/skills are not read"
rc_is 0 "foreign entry skipped: exit 0"

reset
run "$(clarity)
[ \".agents/skills/spaced\" ]
    url = \"https://github.com/o/spaced/archive/$P.tar.gz\""
rc_is 2 "header with inner spaces is not silently dropped: exit 2"
err_has "unparseable entry header" "spaced header: diagnostic"
out_has "current: clarity" "spaced header: other entries are still checked"

reset
run "$(clarity)
[\".agents/skills/noted\"] # note
    url = \"https://github.com/o/noted/archive/$P.tar.gz\""
rc_is 2 "header with a trailing comment is not silently dropped: exit 2"
err_has "unparseable entry header" "commented header: diagnostic"

reset
run "# only a comment"
rc_is 2 "zero entries: exit 2"

reset
run "$(clarity)" --frobnicate
rc_is 2 "unknown option: exit 2"
not_called "api" "unknown option made no gh call"

reset
OUT=$(CALLS="$CALLS" PATH="$BIN:$PATH" /bin/bash "$SCRIPT" --externals "$T/missing.toml" 2>"$T/err"); RC=$?; ERR=$(cat "$T/err")
rc_is 2 "missing externals file: exit 2"

echo "B0. working directory"
reset
mkdir -p "$T/elsewhere"; REPO_ROOT="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
printf '%s\n' "$(clarity)" > "$T/elsewhere/ext.toml"
rm -f "$PWDLOG"; : > "$CALLS"
OUT=$(cd "$T/elsewhere" && CALLS="$CALLS" PATH="$BIN:$PATH" /bin/bash "$SCRIPT" --externals ext.toml 2>"$T/err"); RC=$?; ERR=$(cat "$T/err")
out_is "current: clarity v0.2.1" "relative --externals resolves against the caller's cwd"
rc_is 0 "run from another directory: exit 0"
if [ "$(cat "$PWDLOG" 2>/dev/null)" = "$REPO_ROOT" ]; then _pass "gh runs from the script's repository root"; else _fail "gh runs from the script's repository root"; fi

echo "B. --open-issues"
reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
run "$(clarity)" --open-issues
rc_is 0 "update with no open issue: exit 0"
called "label create skill-update --color 0E8A16 --description A pinned agent skill has a newer upstream release --force" "label create with its colour, description and --force"
called "api --paginate repos/{owner}/{repo}/issues?labels=skill-update&state=all&per_page=100 --jq .[] | select(.pull_request == null) | .title" "all issues listed"
called "issue create --title Skill update: clarity v0.3.0 --label skill-update --body clarity has a newer upstream release: v0.2.1 → v0.3.0." "issue created with title, label and body"
called "Compare: https://github.com/addyosmani/clarity/compare/$P...$B" "body carries the compare URL"
called "api -H Accept: application/vnd.github.diff repos/addyosmani/clarity/compare/$P...$B" "the compare diff is fetched from the exact path"
tail_is "$(printf '\n## Scan of added lines\n\nclean')" "a clean diff: the body ends with the exact scan section"
l=$(line_of "label create"); i=$(line_of "issue create")
if [ -n "$l" ] && [ -n "$i" ] && [ "$l" -lt "$i" ]; then _pass "label create is recorded before issue create"; else _fail "label create is recorded before issue create"; fi
out_has "update: clarity v0.2.1 → v0.3.0" "--open-issues still prints the update line"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export CMP_OUT="$ZW_DIFF"
run "$(clarity)" --open-issues
rc_is 0 "scan finding: exit 0"
tail_is "$(printf '\n## Scan of added lines\n\n~~~\nREADME.md:2: invisible: a<U+200B>b\n~~~')" "a finding: the body ends with the heading and the finding between two ~~~ fences, with the hidden character as <U+200B>"
not_called "$ZWSP" "the raw zero-width space never reaches the issue body"

# A stub scanner, to reach branches the real one cannot be made to take: the script is copied
# beside a fake dot_local/bin because REPO_ROOT comes from $0.
mkdir -p "$T/fake/.scripts" "$T/fake/dot_local/bin"
cp "$SCRIPT" "$T/fake/.scripts/skill-updates.sh"
run_fake() {  # run_fake <stub scanner body> ; one clarity update, --open-issues
  printf '#!/bin/sh\ncat >/dev/null\n%s\n' "$1" > "$T/fake/dot_local/bin/executable_agent-text-scan"
  chmod +x "$T/fake/dot_local/bin/executable_agent-text-scan"
  printf '%s\n' "$(clarity)" > "$T/externals.toml"
  : > "$CALLS"
  OUT=$(CALLS="$CALLS" PATH="$BIN:$PATH" /bin/bash "$T/fake/.scripts/skill-updates.sh" --externals "$T/externals.toml" --open-issues 2>"$T/err"); RC=$?
  ERR=$(cat "$T/err")
}

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
run_fake 'echo boom >&2; exit 2'
called "issue create" "scanner error: the issue is still created"
tail_is "$(printf '\n## Scan of added lines\n\nscan failed: agent-text-scan exited 2: boom')" "scanner error: the body names the exit code and the first stderr line"
rc_is 0 "scanner error: exit 0, ERRORS untouched"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
run_fake 'echo crashed >&2; exit 1'
tail_is "$(printf '\n## Scan of added lines\n\nscan failed: agent-text-scan exited 1: crashed')" "scanner exits 1 with no findings: reported as a failure, not an empty ~~~ block"
rc_is 0 "scanner exit 1 without output: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
run_fake 'exit 1'
tail_is "$(printf '\n## Scan of added lines\n\nscan failed: agent-text-scan exited 1: ')" "scanner exits 1, no output, no stderr: still a failure"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export CMP_OUT= CMP_RC=1 CMP_ERR="gh: Not Found (HTTP 404)"
run "$(clarity)" --open-issues
called "issue create" "failed diff fetch: the issue is still created"
called_line "scan failed: could not fetch the compare diff: gh: Not Found (HTTP 404)" "failed diff fetch: the body says why"
rc_is 0 "failed diff fetch: exit 0, ERRORS untouched"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_OUT='Skill update: clarity v0.3.0'
run "$(clarity)" --open-issues
not_called "issue create" "open issue with the same title: no issue create"
not_called "vnd.github.diff" "deduped update: no compare diff fetched"
rc_is 0 "deduped: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_CLOSED='Skill update: clarity v0.3.0'
run "$(clarity)" --open-issues
not_called "issue create" "closed issue with the same title: no issue create"
rc_is 0 "closed issue deduped: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_PAGE2='Skill update: clarity v0.3.0'
run "$(clarity)" --open-issues
not_called "issue create" "issue on a later page: no issue create"
rc_is 0 "later-page issue deduped: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_CLOSED='Skill update: clarity v0.2.9'
run "$(clarity)" --open-issues
called "issue create --title Skill update: clarity v0.3.0" "closed issue for an older version: new release still filed"
rc_is 0 "closed issue for another version: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_OUT='Skill update: clarity v0.2.9
Unrelated issue'
run "$(clarity)" --open-issues
called "issue create --title Skill update: clarity v0.3.0" "open issue for another version: issue create is called"
rc_is 0 "other version open: exit 0"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_OUT='Skill update: clarity v0.3.0 extra'
run "$(clarity)" --open-issues
called "issue create --title Skill update: clarity v0.3.0" "dedupe is an exact title match"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LABEL_RC=1 LABEL_ERR="gh: Forbidden (HTTP 403)"
run "$(clarity)" --open-issues
rc_is 2 "label create fails: exit 2"
not_called "issue create" "label create fails: no issue create"
not_called "repos/{owner}/{repo}/issues" "label create fails: no issue list"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export LIST_RC=1 LIST_ERR="gh: Bad Gateway (HTTP 502)"
run "$(clarity)" --open-issues
rc_is 2 "issue list fails: exit 2"
not_called "issue create" "issue list fails: no issue create"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"
export CREATE_RC=1 CREATE_ERR="gh: Forbidden (HTTP 403)"
run "$(clarity)" --open-issues
rc_is 2 "issue create fails: exit 2"
called "issue create" "issue create was attempted"

reset; rel clarity v0.3.0; com clarity v0.3.0 "$B"; rel other v1.0.0; com other v1.0.0 not-a-sha
run "$(entry other someone/other "$Q" v0.9.0)
$(clarity)" --open-issues
rc_is 2 "one update, one invalid answer: exit 2"
called "issue create --title Skill update: clarity v0.3.0" "the resolved update still gets its issue"
not_called "Skill update: other" "the unresolved skill gets no issue"
out_hasnt "update: other" "the unresolved skill has no update line"

reset
run "$(clarity)" --open-issues
rc_is 0 "every pin current: exit 0"
not_called "label" "every pin current: no label call"
not_called "issue" "every pin current: no issue call"

reset; rel clarity '' 1 "gh: Bad Gateway (HTTP 502)"
run "$(clarity)" --open-issues
rc_is 2 "only a failed lookup: exit 2"
not_called "label" "failed lookup, no updates: no label call"

# Static checks on the weekly workflow.
WF="$SRC/.github/workflows/skill-updates.yml"
: > "$CALLS"
chk() { if [ "$1" = 0 ]; then _pass "$2"; else OUT=""; ERR=""; _fail "$2"; fi; }
echo; echo "workflow: static checks"
if [ -f "$WF" ]; then _pass "workflow exists"; else OUT=""; ERR=""; _fail "workflow exists"; WF=/dev/null; fi
perms=$(awk '/^permissions:/{f=1;next} f&&/^[^ #]/{f=0} f&&NF' "$WF" | sed 's/^ *//' | sort | tr '\n' '|')
[ "$perms" = "contents: read|issues: write|" ]; chk $? "permissions are exactly contents: read and issues: write"
bad=$(grep -E '^[[:space:]-]*uses:' "$WF" | grep -vcE '@[0-9a-f]{40}( |$)')
[ "$bad" = 0 ] && grep -qE '^[[:space:]-]*uses:' "$WF"; chk $? "every uses: is pinned to a 40-hex commit"
grep -qE '^[[:space:]]+- cron: |^[[:space:]]+cron: ' "$WF" && grep -qE '^[[:space:]]*schedule:' "$WF"; chk $? "a schedule with a cron"
grep -qE '^[[:space:]]*workflow_dispatch:' "$WF"; chk $? "workflow_dispatch trigger"
grep -qE '^[[:space:]-]*run: \.scripts/skill-updates\.sh --open-issues$' "$WF"; chk $? "a run: invokes .scripts/skill-updates.sh --open-issues"
[ "$(grep -cE '^[[:space:]]*permissions:' "$WF")" = 1 ]; chk $? "exactly one permissions: line (no job-level override)"
grep -qxF '          GH_TOKEN: ${{ github.token }}' "$WF"; chk $? "run step env sets GH_TOKEN: github.token"
grep -qxF '          GH_REPO: ${{ github.repository }}' "$WF"; chk $? "run step env sets GH_REPO: github.repository"
grep -qE '^[[:space:]]*persist-credentials: false$' "$WF"; chk $? "checkout sets persist-credentials: false"
conc=$(awk '/^concurrency:/{f=1;next} f&&/^[^ #]/{f=0} f&&NF' "$WF" | sed 's/^ *//' | sort | tr '\n' '|')
[ "$conc" = "cancel-in-progress: false|group: skill-updates|" ]; chk $? "top-level concurrency: group skill-updates, cancel-in-progress false"

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
