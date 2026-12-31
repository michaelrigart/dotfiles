#!/usr/bin/env bash
# test-slow  # 97 s on 2026-12-31
# Tests for dot_local/bin/executable_merge-state: it prints the first three fields of the merge
# state. One case per row of its condition table, each in a fixture repository with a stub review
# ledger; `safe to merge` only with every row clear; hold; every required option missing in turn;
# the tools it depends on missing; the Checks line read from origin's default branch only.
#
#   ./tests/merge-state.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
MS="$SRC/dot_local/bin/executable_merge-state"
CF="$SRC/dot_local/bin/executable_change-facts"
[ -f "$MS" ] || { echo "missing script under test: $MS" >&2; exit 2; }
[ -f "$CF" ] || { echo "missing script under test: $CF" >&2; exit 2; }
pass=0; fail=0; swept=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/merge-state.XXXXXX")"
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@t\n[commit]\n\tgpgsign = false\n' > "$GIT_CONFIG_GLOBAL"

BIN="$T/bin"; mkdir "$BIN" "$T/solo" "$T/ledger" "$T/norepo"
cp "$MS" "$BIN/merge-state"; cp "$CF" "$BIN/change-facts"; cp "$MS" "$T/solo/merge-state"
chmod 755 "$BIN/merge-state" "$BIN/change-facts" "$T/solo/merge-state"
printf 'import os, sys\nd = os.path.dirname(os.path.abspath(__file__))\nopen(d + "/args.log", "a").write(" ".join(sys.argv[1:]) + "\\n")\nsys.stdout.write(open(d + "/answer").read())\n' > "$T/ledger/ledger.py"
export XREVIEW_LEDGER="$T/ledger/ledger.py"
approve() { printf '{"allow":true,"reason":"approved by the pre-merge review xr-1-abc"}\n' > "$T/ledger/answer"; }
refuse() { printf '{"allow":false,"reason":"%s"}\n' "$1" > "$T/ledger/answer"; }
approve

STRONG='**Checks:** strong — ./tests/run.sh --changed; CI required to merge: no'
SPEC=docs/superpowers/specs/2026-01-01-x-design.md
R=""; rc=0
# commit [msg]: commit what is written in $R.
commit() { git -C "$R" add -A && git -C "$R" commit -q --allow-empty -m "${1:-c}"; }
wn() { mkdir -p "$R/$(dirname "$1")"; seq -f "${3:-l}%g" 1 "$2" > "$R/$1"; }
wt() { mkdir -p "$R/$(dirname "$1")"; printf '%s\n' "$2" > "$R/$1"; }
# mk <name> [AGENTS.md text]: a clone of a bare origin; main holds the spec, a test file and AGENTS.md,
# origin/HEAD names main, and feat holds one small code change.
mk() {
  R="$T/$1"; git init -q --bare -b main "$T/$1.git"; git init -q -b main "$R"
  git -C "$R" remote add origin "$T/$1.git"
  wt AGENTS.md "${2-$STRONG}"; wt "$SPEC" spec; wn spec/x_spec.rb 10
  commit base; git -C "$R" push -q origin main
  git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  newhead; wn app/a.rb 5; commit head
}
newhead() { git -C "$R" checkout -q -B feat main; }
ms_in() { local d=$1; shift; ( CDPATH= cd -- "$d" && "$BIN/merge-state" "$@" ) >"$T/out" 2>"$T/err"; rc=$?; }
# the declared facts of the all-clear case; a case changes one before it runs
defaults() {
  A_DEST=main; A_HEAD=HEAD; A_REVIEW=sp-reviewer:$(git -C "$R" rev-parse HEAD); A_SUITE=10/10; A_LINT=pass; A_CI=green
  A_SPEC=$SPEC; A_BOUNDARY=(none); A_CHECK=(none); A_SKIP=""; A_EXTRA=()
}
ms() {
  local a=("$A_DEST" "$A_HEAD") b c
  [ "$A_SKIP" = --claude-review ] || a+=(--claude-review "$A_REVIEW")
  [ "$A_SKIP" = --suite ] || a+=(--suite "$A_SUITE")
  [ "$A_SKIP" = --lint ] || a+=(--lint "$A_LINT")
  [ "$A_SKIP" = --ci ] || a+=(--ci "$A_CI")
  [ "$A_SKIP" = --spec ] || a+=(--spec "$A_SPEC")
  if [ "$A_SKIP" != --boundary ]; then for b in "${A_BOUNDARY[@]}"; do a+=(--boundary "$b"); done; fi
  if [ "$A_SKIP" != --check ]; then for c in "${A_CHECK[@]}"; do a+=(--check "$c"); done; fi
  if [ "${#A_EXTRA[@]}" -gt 0 ]; then a+=("${A_EXTRA[@]}"); fi
  ms_in "$R" "${a[@]}"
  if ! printf '%s\n' "${A_CHECK[@]}" "${A_BOUNDARY[@]}" ${A_EXTRA[@]+"${A_EXTRA[@]}"} | grep -qE 'Codex|Claude|xr-'; then
    cat "$T/out" >> "$T/sweep"; swept=$((swept + 1))
  fi
}
numbered() { grep '^[0-9][0-9]*\. ' "$T/out"; }
# numbered_want <item>...: the numbered lines those items print as: `1. <a>`, `2. <b>`, ...
numbered_want() { local i=0 t; for t in "$@"; do i=$((i + 1)); printf '%d. %s\n' "$i" "$t"; done; }
# chk <label> <Merge text> <item>...: exit 0, that Merge line, exactly these numbered lines in order
# (no `Check by hand` line when none), no `Checked` on stdout, and on stderr the `Checked` line first,
# then one `merge-state: ` line for each fact the Merge line names
chk() {
  local label=$1 merge=$2 bad="" facts=0 want got; shift 2
  case $merge in
    hold:*"; then check first: "*) facts="${merge##*; then check first: }" ;;
    hold:*) ;;
    "check first: "*) facts="${merge#check first: }" ;;
  esac
  [ "$facts" = 0 ] || facts=$(( $(printf '%s' "$facts" | tr -cd ',' | wc -c) + 1 ))
  want="$(numbered_want "$@")"; got="$(numbered)"
  [ "$(sed -n 1p "$T/out")" = "**Merge:** $merge" ] || bad+="[merge line]"
  [ "$got" = "$want" ] || bad+="[items]"
  [ "$#" -gt 0 ] || ! grep -q 'Check by hand' "$T/out" || bad+="[check by hand without items]"
  [ "$#" -eq 0 ] || [ "$(sed -n 2p "$T/out")" = '**Check by hand:**' ] || bad+="[check by hand header]"
  ! grep -q 'Checked' "$T/out" || bad+="[checked on stdout]"
  [ "$(wc -l < "$T/err" | tr -d ' ')" = "$((facts + 1))" ] || bad+="[$facts fact lines and the Checked line on stderr]"
  [[ "$(sed -n 1p "$T/err")" == '**Checked:** '* ]] || bad+="[Checked first on stderr]"
  ! tail -n +2 "$T/err" | grep -qv '^merge-state: ' || bad+="[stderr form]"
  [ "$rc" = 0 ] || bad+="[rc=$rc]"
  if [ -z "$bad" ]; then _pass "$label"; else _fail "$label" "$bad | $(head -c 900 "$T/out") | $(cat "$T/err")"; fi
}
# pos <label> <n> <text>: the n-th numbered line of the output is exactly `<n>. <text>`
pos() {
  local got; got="$(numbered | sed -n "${2}p")"
  if [ "$got" = "$2. $3" ]; then _pass "$1"; else _fail "$1" "line $2: '$got' | $(head -c 900 "$T/out")"; fi
}
# more <label> <text>: the last line of the output is exactly <text>, the one line starting `- and`
more() {
  if [ "$(tail -n 1 "$T/out")" = "$2" ] && [ "$(grep -c '^- and ' "$T/out")" = 1 ]; then _pass "$1"
  else _fail "$1" "$(tail -n 3 "$T/out")"; fi
}
# no_more <label>: no line of the output starts with `- and`
no_more() {
  if ! grep -q '^- and ' "$T/out"; then _pass "$1"; else _fail "$1" "$(grep '^- and ' "$T/out")"; fi
}
# err_has <label> <text>: a merge-state: line of stderr contains the text
err_has() {
  if grep '^merge-state: ' "$T/err" | grep -qF -- "$2"; then _pass "$1"; else _fail "$1" "stderr: $(cat "$T/err")"; fi
}
# state <label> <Merge text>: exit 0 and that Merge line
state() {
  if [ "$rc" = 0 ] && [ "$(sed -n '1p' "$T/out")" = "**Merge:** $2" ]; then _pass "$1"
  else _fail "$1" "rc=$rc $(head -c 900 "$T/out") | $(cat "$T/err")"; fi
}
# lines_ok <label> <line>...: exit 0 and each is a whole line of the output
lines_ok() {
  local label=$1 l miss="" ; shift
  for l in "$@"; do grep -qxF -- "$l" "$T/out" || miss+="[$l]"; done
  if [ "$rc" = 0 ] && [ -z "$miss" ]; then _pass "$label"; else _fail "$label" "rc=$rc missing: $miss | $(head -c 900 "$T/out")"; fi
}
# usage_err <label>: exit 2, exactly one merge-state: line on stderr, nothing on stdout
usage_err() {
  if [ "$rc" = 2 ] && [ "$(wc -l < "$T/err" | tr -d ' ')" = 1 ] && grep -q '^merge-state: ' "$T/err" && [ ! -s "$T/out" ]; then _pass "$1"
  else _fail "$1" "rc=$rc out: $(head -c 300 "$T/out") err: $(cat "$T/err")"; fi
}

# 1. the all-clear case
mk clear; H="$(git -C "$R" rev-parse HEAD)"
defaults; ms
same_out="**Merge:** safe to merge"
same_err="**Checked:** Codex pre-merge approve xr-1-abc on $H into main; Claude review approve (sp-reviewer, on $H, whole range); suite 10/10; lint pass; CI green; Checks strong; size 5 / 0 lines; tests deleted 0; new dependencies none; spec $SPEC; safety boundary none"
if [ "$rc" = 0 ] && [ "$(cat "$T/out")" = "$same_out" ] && [ "$(cat "$T/err")" = "$same_err" ]; then _pass "all clear prints the Merge line, and the Checked line on stderr alone"
else _fail "all clear prints the Merge line, and the Checked line on stderr alone" "rc=$rc $(cat "$T/out") | $(cat "$T/err")"; fi
cp "$T/out" "$T/first"
if grep -qxF "decide . main refs/remotes/origin/main $H" "$T/ledger/args.log"; then _pass "the ledger is asked about this destination, its remote-tracking ref and the head's commit id"
else _fail "the ledger is asked about this destination, its remote-tracking ref and the head's commit id" "$(cat "$T/ledger/args.log")"; fi
defaults; A_CI=pending; ms
state "ci pending on the all-clear case" "safe to merge once CI is green"
defaults; A_CI=pending; A_SUITE=none; ms
chk "ci pending with a fact that holds is check first, not once CI is green" "check first: suite none"
defaults; A_REVIEW=sp-reviewer:$(printf '%s' "$H" | tr a-f A-F); ms
if [ "$rc" = 0 ] && cmp -s "$T/first" "$T/out"; then _pass "an upper-case review commit id is accepted and printed lower case"
else _fail "an upper-case review commit id is accepted and printed lower case" "rc=$rc $(head -c 500 "$T/out") | $(cat "$T/err")"; fi
R0=$R; R="$R0/app"; defaults; ms; R=$R0
if [ "$rc" = 0 ] && cmp -s "$T/first" "$T/out"; then _pass "the all-clear block is the same from a subdirectory"
else _fail "the all-clear block is the same from a subdirectory" "rc=$rc $(head -c 500 "$T/out") | $(cat "$T/err")"; fi
defaults; A_LINT=none; A_CI=none; ms
state "lint none and ci none (CI not required) are clear" "safe to merge"
defaults; A_REVIEW=sp-architect:$(git -C "$R" rev-parse HEAD); ms
state "an sp-architect review of the head is clear" "safe to merge"

# row 14: a destination that is not origin's default branch is a stacked PR, which is hold
git -C "$R" update-ref refs/remotes/origin/lower main
defaults; A_DEST=lower; ms
chk "row 14: a destination other than the default branch" "check first: destination lower is not the default branch main"
err_has "row 14: stderr says a stacked PR is hold" "a stacked PR is hold"
defaults; A_DEST=lower; A_EXTRA=(--hold "until lower merges"); ms
chk "row 14: with --hold the fact is not named" "hold: until lower merges"
defaults; A_DEST=lower; A_CHECK=(first); ms
chk "row 14 with a --check: the fact on the Merge line, the item numbered" "check first: destination lower is not the default branch main" "first"
mk nohead; git -C "$R" symbolic-ref --delete refs/remotes/origin/HEAD
defaults; ms
chk "row 14: no origin/HEAD" "check first: Checks weak, default branch unknown"
err_has "row 14: no origin/HEAD, stderr" "the default branch of origin cannot be read"
defaults; A_EXTRA=(--hold "x"); ms
chk "row 14: no origin/HEAD under --hold is hold, then the tier" "hold: x; then check first: Checks weak"
R="$T/clear"

# 2. row 1: the ledger does not approve
refuse "no full-range pre-merge review of this change is on record"; defaults; ms
chk "row 1: the fact is named" "check first: pre-merge review missing"
err_has "row 1: the ledger's own reason on stderr" "no full-range pre-merge review of this change is on record"
if sed -n 1p "$T/err" | grep -q '^\*\*Checked:\*\* Codex pre-merge none; Claude review'; then _pass "row 1: Checked says none for Codex"; else _fail "row 1: Checked says none for Codex" "$(sed -n 1p "$T/err")"; fi
printf '{"allow":true,"reason":"approved"}\n' > "$T/ledger/answer"; defaults; ms
chk "row 1: an approval without a nonce is not one" "check first: pre-merge review missing"
err_has "row 1: stderr says the ledger approved without a nonce" "the ledger approved without a nonce"
approve

# 3. row 2: the Claude review
defaults; A_REVIEW=none; ms
chk "row 2: none" "check first: final review missing"
P="$(git -C "$R" rev-parse HEAD~1)"
defaults; A_REVIEW=sp-reviewer:$P; ms
chk "row 2: another commit than the head" "check first: final review not of the head"
err_has "row 2: stderr names the commit read" "$P"

# 4. row 3: the suite
for v in none 9/10 0/0; do defaults; A_SUITE=$v; ms; chk "row 3: suite $v" "check first: suite $v"; err_has "row 3: stderr for suite $v" "suite: $v"; done

# 5. row 4: lint
for v in fail not-run; do defaults; A_LINT=$v; ms; chk "row 4: lint $v" "check first: lint $v"; err_has "row 4: stderr for lint $v" "lint: $v"; done

# 6. row 5: CI
defaults; A_CI=failed; ms; chk "row 5: failed" "check first: CI failed"; err_has "row 5: stderr for failed" "CI: failed"
mk ciyes "**Checks:** strong — make test; CI required to merge: yes"
defaults; A_CI=none; ms; chk "row 5: none where the Checks line requires CI" "check first: CI none"; err_has "row 5: stderr for none" "CI: none"
defaults; A_CI=green; ms; state "CI green where required is clear" "safe to merge"
defaults; A_CI=pending; ms; state "CI pending where required is still pending" "safe to merge once CI is green"

# 7. row 6: the Checks tier, read from origin's default branch
mk weak "**Checks:** weak — none; CI required to merge: yes"
defaults; ms; chk "row 6: a weak line" "check first: Checks weak"
err_has "row 6: a weak line, stderr" "no Checks: strong line"
mk noline "# a repository"
defaults; ms; chk "row 6: no line" "check first: Checks weak"
err_has "row 6: no line, stderr" "no Checks: strong line"
mk twice "$STRONG
$STRONG"
defaults; ms; chk "row 6: two Checks lines" "check first: Checks weak"
err_has "row 6: two Checks lines, stderr" "no Checks: strong line"
mk bad '**Checks:** strong — ./tests/run.sh --changed'
defaults; ms; chk "row 6: a line it cannot parse" "check first: Checks weak"
err_has "row 6: a line it cannot parse, stderr" "no Checks: strong line"
mk headonly "# a repository"
newhead; wt AGENTS.md "$STRONG"; commit h
defaults; ms
chk "row 6: a strong line only on the head, not on origin's main" "check first: Checks weak" \
  "agent instruction text: AGENTS.md (edits its Checks line)"

# 8. row 7: the change touches a Checks line
mk edit; newhead; wt AGENTS.md '**Checks:** weak — none; CI required to merge: no'; commit h
defaults; ms; chk "row 7: a Checks line edited" "check first" "agent instruction text: AGENTS.md (edits its Checks line)"
R0=$R; R="$R0/spec"; defaults; ms; R=$R0
chk "row 7: a Checks line edited, run from a subdirectory" "check first" "agent instruction text: AGENTS.md (edits its Checks line)"
newhead; wt AGENTS.md '# a repository'; commit h
defaults; ms; chk "row 7: a Checks line deleted" "check first" "agent instruction text: AGENTS.md (edits its Checks line)"
newhead; wt sub/AGENTS.md "$STRONG"; commit h
defaults; ms; chk "row 7: a Checks line added to another AGENTS.md" "check first" "agent instruction text: sub/AGENTS.md (edits its Checks line)"
newhead; printf '%s\nmore\n' "$STRONG" > "$R/AGENTS.md"; commit h
defaults; ms; chk "row 7: an AGENTS.md edit that leaves the Checks line alone is row 8 only" "check first" "agent instruction text: AGENTS.md"

newhead; wt dot_codex/AGENTS.md.tmpl "$STRONG"; commit h
defaults; ms; chk "row 7: a Checks line added to a chezmoi template of AGENTS.md" "check first" "agent instruction text: dot_codex/AGENTS.md.tmpl (edits its Checks line)"
newhead; wt sub/agents.md "$STRONG"; commit h
defaults; ms; chk "row 7: the file name is compared without case" "check first" "agent instruction text: sub/agents.md (edits its Checks line)"
newhead; wt sub/AGENTS.md "$STRONG"; wt CLAUDE.md x; commit h
defaults; ms
chk "rows 7 and 8 are one item: the paths that edit a Checks line first, though CLAUDE.md sorts earlier" "check first" "agent instruction text: sub/AGENTS.md (edits its Checks line), CLAUDE.md"
newhead; wt AGENTS.md '**Checks:** weak — none; CI required to merge: no'; wt sub/AGENTS.md "$STRONG"; wt CLAUDE.md x; wt dot_codex/AGENTS.md.tmpl "$STRONG"; commit h
defaults; ms
chk "row 7 with several Checks-line edits: each group sorted, the marked ones first" "check first" "agent instruction text: AGENTS.md (edits its Checks line), dot_codex/AGENTS.md.tmpl (edits its Checks line), sub/AGENTS.md (edits its Checks line), CLAUDE.md"

# 9. row 8: instruction text, once per path kind
for p in sub/AGENTS.md CLAUDE.md skills/x/SKILL.md .chezmoitemplates/agents/global.md dot_claude/agents/a.md \
         .claude/agents/a.md .codex/agents/a.toml dot_codex/agents/a.toml dot_claude/agents/sub/nested.md \
         dot_claude/hooks/executable_subagent-shell-context.sh dot_codex/hooks/x.py .claude/hooks/sub/deep/a.sh dot_claude/exact_hooks/b.sh; do
  newhead; wt "$p" x; commit h; defaults; ms; chk "row 8: $p" "check first" "agent instruction text: $p"
done
for p in dot_claude/CLAUDE.md.tmpl dot_codex/AGENTS.md.tmpl dot_config/agents/GLOBAL.md.tmpl sub/claude.md sub/Agents.md \
         dot_claude/skills/x/private_SKILL.md dot_claude/skills/x/skill.md dot_claude/private_agents/a.md dot_codex/exact_agents/b.md \
         dot_claude/readonly_private_agents/executable_c.sh.tmpl .config/agents/x/y.md dot_config/agents/sub/z.json; do
  newhead; wt "$p" x; commit h; defaults; ms; chk "row 8: $p" "check first" "agent instruction text: $p"
done
newhead; wt sub/AGENTS.md x; wt CLAUDE.md x; commit h
defaults; ms; chk "row 8: two files, comma-separated and sorted" "check first" "agent instruction text: CLAUDE.md, sub/AGENTS.md"
for p in dot_claude/skills/a.md agents/a.md foo/agents/a.md dot_claude/x/agents/a.md dot_claude/x/hooks/a.sh src/hooks/a.sh dot_config/git/hooks/pre-push dot_claude/hooksy/a.sh .chezmoitemplates/other/a.md notes/AGENTS.md.bak docs/CLAUDE.md.txt src/agents/a.md \
         dot_config/zsh/a.md dot_claude/skills/x/SKILL.md.bak dot_claude/xagents/a.md dot_dir/AGENTS.mdx; do
  newhead; wt "$p" x; commit h; defaults; ms; state "row 8: $p is not instruction text" "safe to merge"
done

# 10. row 9: safety boundaries
defaults; A_BOUNDARY=(migrations auth); ms
chk "row 9: one item, the values joined by a semicolon" "check first" "safety boundary: migrations; auth"
if sed -n '1p' "$T/err" | grep -q 'safety boundary migrations, auth$'; then _pass "row 9: Checked names the values, comma-separated"; else _fail "row 9: Checked names the values, comma-separated" "$(sed -n 1p "$T/err")"; fi

# 11. row 10: dependency lines
newhead; wt Gemfile 'gem "rack"'; commit h
defaults; ms
if [ "$rc" = 0 ] && [ "$(sed -n '/^\*\*Check by hand:\*\*/,$p' "$T/out")" = '**Check by hand:**
1. new dependency lines:
  Gemfile
    + gem "rack"' ] && sed -n 1p "$T/err" | grep -q 'new dependencies 1 lines;'; then _pass "row 10: the lines as change-facts prints them"
else _fail "row 10: the lines as change-facts prints them" "rc=$rc $(cat "$T/out")"; fi

# 12. row 11: size
newhead; wn app/big.rb 150; commit h; defaults; A_SPEC=none; ms; state "row 11: 150 lines without a spec is clear" "safe to merge"
newhead; wn app/big.rb 151; commit h
defaults; A_SPEC=none; ms; chk "row 11: 151 lines without a spec" "check first: size 151 over 150"
err_has "row 11: stderr for 151 lines" "151 code lines"
defaults; ms; state "row 11: 151 lines with a spec is clear" "safe to merge"
newhead; wn app/big.rb 2001; commit h
defaults; ms; chk "row 11: 2001 lines with a spec" "check first: size 2001 over 2000"
err_has "row 11: stderr for 2001 lines" "2001 code lines"

# 13. row 12: test lines deleted
newhead; wn spec/x_spec.rb 7; commit h
defaults; ms; chk "row 12: three test lines deleted" "check first: tests deleted 3"
err_has "row 12: stderr for the deletions" "3 test lines deleted"

# 14. row 13: declared checks
newhead; wn app/a.rb 5; commit h
defaults; A_CHECK=("run it by hand" "ruling on the retry waits for Michael"); ms
chk "row 13: each as given" "check first" "run it by hand" "ruling on the retry waits for Michael"

# 15. facts and items together; hold
defaults; A_SUITE=none; A_LINT=fail; A_CHECK=(last); A_BOUNDARY=(auth); ms
chk "facts name themselves on the Merge line, the items stay numbered in order" "check first: suite none, lint fail" "safety boundary: auth" "last"
defaults; A_CHECK=(x); ms
chk "items only: a bare check first and nothing on stderr" "check first" "x"
defaults; A_EXTRA=(--hold "waiting for Michael's manual test"); ms
chk "hold with no item" "hold: waiting for Michael's manual test"
defaults; A_SUITE=none; A_EXTRA=(--hold "stacked"); ms
chk "hold still names the facts that hold" "hold: stacked; then check first: suite none"
defaults; A_CHECK=(y); A_EXTRA=(--hold "x"); ms
chk "hold with only items is the hold line alone" "hold: x" "y"
defaults; A_SUITE=none; A_LINT=fail; A_CI=failed; A_EXTRA=(--hold "a, b; c"); ms
chk "a hold reason with separators is printed as given" "hold: a, b; c; then check first: suite none, lint fail, CI failed"

# 15b. ranking and the cap: at most three numbered items, safety first, the rest on one line
R0=$R; mk cap; newhead; wt CLAUDE.md x; wt Gemfile 'gem "rack"'; commit h
defaults; A_BOUNDARY=(auth); A_CHECK=(c1 c2 c3 c4); ms
chk "R2: instruction text, boundaries, dependency lines, then the checks" "check first" \
  "agent instruction text: CLAUDE.md" "safety boundary: auth" "new dependency lines:"
pos "R2: the first item is the instruction text" 1 "agent instruction text: CLAUDE.md"
pos "R2: the second item is the boundary" 2 "safety boundary: auth"
pos "R2: the third item is the dependency lines" 3 "new dependency lines:"
if [ "$(sed -n '/^3\. /,$p' "$T/out")" = '3. new dependency lines:
  Gemfile
    + gem "rack"
- and 4 more: c1; c2; c3; c4' ]; then _pass "R4: the extra lines stay under their item, the overflow line follows"
else _fail "R4: the extra lines stay under their item, the overflow line follows" "$(cat "$T/out")"; fi
more "R1, R4: no safety item is on the overflow line, every check is" "- and 4 more: c1; c2; c3; c4"
newhead; wt Gemfile 'gem "rack"'; commit h
defaults; A_BOUNDARY=(auth); A_CHECK=(c1 c2); ms
chk "R1, R3: safety first, then the first check" "check first" "safety boundary: auth" "new dependency lines:" "c1"
pos "R3: the third item is the first check" 3 "c1"
more "R3: the second check is the overflow" "- and 1 more: c2"
newhead; wn app/a.rb 5; commit h
defaults; A_CHECK=(c1 c2 c3); ms
chk "R4: exactly three items" "check first" "c1" "c2" "c3"
no_more "R4: exactly three items print no overflow line"
defaults; A_CHECK=(c1 c2 c3 c4 c5); ms
chk "R4: five checks print three" "check first" "c1" "c2" "c3"
more "R4: the other two are on one line" "- and 2 more: c4; c5"
defaults; A_CHECK=(c1 c2 c3 "a; b" "c, d"); ms
more "R4: a check with separators is printed as given" "- and 2 more: a; b; c, d"
defaults; A_CHECK=(c1 c2 c3 $'x\x01y'); ms
more "R4: a control character on the overflow line shows as ?" "- and 1 more: x?y"
defaults; A_SUITE=none; A_CHECK=(c1 c2 c3 c4); A_EXTRA=(--hold "x"); ms
chk "R4: under a hold with a fact, three items" "hold: x; then check first: suite none" "c1" "c2" "c3"
more "R4: under a hold with a fact, the rest on one line" "- and 1 more: c4"
R=$R0

# 16. usage errors
for opt in --claude-review --suite --lint --ci --spec --boundary --check; do defaults; A_SKIP=$opt; ms; usage_err "$opt left out"; done
defaults; A_BOUNDARY=(none auth); ms; usage_err "none beside a --boundary value"
defaults; A_BOUNDARY=(auth none); ms; usage_err "a --boundary value beside none"
defaults; A_CHECK=(none x); ms; usage_err "none beside a --check value"
defaults; A_REVIEW=sp-nope:HEAD; ms; usage_err "a bad reviewer type"
defaults; A_REVIEW=sp-reviewer; ms; usage_err "a review with no commit"
defaults; A_REVIEW=sp-reviewer:nope; ms; usage_err "a review commit that is not an id"
defaults; A_REVIEW=sp-reviewer:HEAD; ms; usage_err "a review of HEAD spelled as a revision"
defaults; A_REVIEW=sp-reviewer:main; ms; usage_err "a review of a branch name"
defaults; A_REVIEW=sp-reviewer:$(git -C "$R" rev-parse --short=12 HEAD); ms; usage_err "a review commit abbreviated"
defaults; A_REVIEW=sp-reviewer:$(printf '0%.0s' $(seq 40)); ms; usage_err "a review commit id that names no commit"
for v in 3 a/b -1/2 3/ 1/2/3 ""; do defaults; A_SUITE=$v; ms; usage_err "suite figure '$v'"; done
defaults; A_SUITE=11/10; ms; usage_err "a passed count above the total"
defaults; A_LINT=maybe; ms; usage_err "a bad lint outcome"
defaults; A_CI=maybe; ms; usage_err "a bad CI state"
defaults; A_SPEC=docs/other.md; ms; usage_err "a spec outside docs/superpowers/specs/"
defaults; A_SPEC=docs/superpowers/specs/absent.md; ms; usage_err "a spec absent at the head"
defaults; A_SPEC=docs/superpowers/specs; ms; usage_err "a spec that is a directory"
defaults; A_HEAD=nope; ms; usage_err "an unknown head"
defaults; A_HEAD=--stat; ms; usage_err "an option as the head"
defaults; A_EXTRA=(--suite 1/1); ms; usage_err "an option given twice"
defaults; A_EXTRA=(--hold a --hold b); ms; usage_err "--hold given twice"
defaults; A_EXTRA=(--bogus x); ms; usage_err "an unknown option"
defaults; A_EXTRA=(--hold); ms; usage_err "an option without a value"
ms_in "$R"; usage_err "no argument"
ms_in "$R" main; usage_err "one positional"
git -C "$T/norepo" rev-parse --git-dir >/dev/null 2>&1 && _fail "control: the not-a-repository directory has no repository above it" "$T" || _pass "control: the not-a-repository directory has no repository above it"
defaults; R="$T/norepo"; ms; usage_err "a directory that is not a repository"
R="$T/clear"

# 17. a tool it depends on cannot run: check first with an item naming it
defaults; XREVIEW_LEDGER="$T/none.py" ms
chk "no ledger script" "check first: pre-merge review missing"
err_has "no ledger script: stderr names the path" "$T/none.py"
printf 'not json\n' > "$T/ledger/answer"; defaults; ms
chk "a ledger that prints no JSON" "check first: pre-merge review missing"
err_has "a ledger that prints no JSON: stderr" "the review ledger gave no usable answer"
printf '["a"]\n' > "$T/ledger/answer"; defaults; ms
chk "a ledger that prints another JSON shape" "check first: pre-merge review missing"
err_has "a ledger that prints another JSON shape: stderr" "the review ledger gave no usable answer"
approve
defaults; ( CDPATH= cd -- "$R" && "$T/solo/merge-state" main HEAD --claude-review sp-reviewer:$(git -C "$R" rev-parse HEAD) --suite 10/10 --lint pass --ci green --spec "$SPEC" --boundary none --check none ) >"$T/out" 2>"$T/err"; rc=$?
chk "no sibling change-facts" "check first: size unknown" "new dependency lines unknown: change-facts is not beside merge-state"
err_has "no sibling change-facts: stderr" "change-facts is not beside merge-state"
mkdir "$T/stub"; cp "$MS" "$T/stub/merge-state"; chmod 755 "$T/stub/merge-state"
stub_cf() { printf '#!/bin/sh\ncat <<EOF\n%s\nEOF\n' "$1" > "$T/stub/change-facts"; chmod 755 "$T/stub/change-facts"; }
stub_run() { ( CDPATH= cd -- "$R" && "$T/stub/merge-state" main HEAD --claude-review sp-reviewer:$(git -C "$R" rev-parse HEAD) --suite 10/10 --lint pass --ci green --spec "$SPEC" --boundary none --check none ) >"$T/out" 2>"$T/err"; rc=$?; }
REPORT='code: 5 lines (+5 -0)
test: 0 lines (+0 -0)
docs: 0 lines (+0 -0)
code over 2000: no
test lines deleted: 0
ci workflow files: none'
stub_cf "$REPORT
dependency lines: none"; stub_run
state "a stub change-facts report with every line the parse needs is clear" "safe to merge"
stub_cf "$REPORT"; stub_run
chk "a change-facts report without its dependency section" "check first: size unknown" "new dependency lines unknown: change-facts printed a report merge-state cannot read"
stub_cf "$REPORT
dependency lines:
  Gemfile
    + gem \"rack\""; stub_run
chk "a stub report listing a dependency" "check first" "new dependency lines:"
for gone in 'code: ' 'test: ' 'test lines deleted'; do
  stub_cf "$(printf '%s\n' "$REPORT" "dependency lines: none" | grep -v "^$gone")"; stub_run
  chk "a change-facts report without its '$gone' line" "check first: size unknown" "new dependency lines unknown: change-facts printed a report merge-state cannot read"
done
mk gone; git -C "$R" update-ref -d refs/remotes/origin/main
defaults; ms
chk "no origin/<destination>: the facts on the Merge line, the unknown measurements as items" \
  "check first: pre-merge review missing, Checks weak, size unknown" \
  "agent instruction text and Checks lines unknown: the change against origin/main cannot be read" \
  "new dependency lines unknown: change-facts has no destination to compare with"
err_has "no origin/<destination>: stderr says to fetch it" "origin/main is not available locally; fetch it"
defaults; A_CHECK=(c1 c2 c3 c4); ms
chk "unknown measurements rank before the checks" "check first: pre-merge review missing, Checks weak, size unknown" \
  "agent instruction text and Checks lines unknown: the change against origin/main cannot be read" \
  "new dependency lines unknown: change-facts has no destination to compare with" "c1"
pos "unknowns: the first item is the instruction-text unknown" 1 "agent instruction text and Checks lines unknown: the change against origin/main cannot be read"
pos "unknowns: the second item is the dependency-lines unknown" 2 "new dependency lines unknown: change-facts has no destination to compare with"
pos "unknowns: the third item is the first check" 3 "c1"
more "unknowns: the other three checks on one line" "- and 3 more: c2; c3; c4"
defaults; A_DEST=nobranch; ms
chk "a destination origin does not have" \
  "check first: pre-merge review missing, Checks weak, size unknown, destination nobranch is not the default branch main" \
  "agent instruction text and Checks lines unknown: the change against origin/nobranch cannot be read" \
  "new dependency lines unknown: change-facts has no destination to compare with"
err_has "a destination origin does not have: stderr says to fetch it" "origin/nobranch is not available locally; fetch it"
R="$T/clear"
mk tagged; newhead; wn app/big.rb 151; commit h; git -C "$R" tag origin/main HEAD
defaults; A_SPEC=none; ms
chk "a local tag named origin/main does not stand for the destination" "check first: size 151 over 150"
R="$T/clear"

# a stderr that cannot be written never changes the block on stdout or the exit status
H="$(git -C "$R" rev-parse HEAD)"
shut_args=(main HEAD --claude-review "sp-reviewer:$H" --suite none --lint pass --ci green --spec "$SPEC" --boundary none --check none)
# three_fields <label>: exit 0 and the Merge line of a check first block alone on stdout (no items,
# and the Checked line is on stderr)
three_fields() {
  local bad=""
  [ "$rc" = 0 ] || bad+="[rc=$rc]"
  sed -n 1p "$T/out" | grep -q '^\*\*Merge:\*\* check first' || bad+="[merge]"
  [ "$(wc -l < "$T/out" | tr -d ' ')" = 1 ] || bad+="[more than the Merge line]"
  if [ -z "$bad" ]; then _pass "$1"; else _fail "$1" "$bad $(cat "$T/out")"; fi
}
( CDPATH= cd -- "$R" && "$BIN/merge-state" "${shut_args[@]}" ) >"$T/out" 2>&-; rc=$?
three_fields "stderr closed: the Merge line on stdout, exit 0"
rc=$(/usr/bin/python3 -I -c '
import os, subprocess, sys
r, w = os.pipe()
os.close(r)
with open(sys.argv[1], "wb") as out:
    print(subprocess.run(sys.argv[3:], cwd=sys.argv[2], stdout=out, stderr=w).returncode)
' "$T/out" "$R" "$BIN/merge-state" "${shut_args[@]}")
three_fields "stderr a pipe with no reader: the Merge line on stdout, exit 0"
( CDPATH= cd -- "$R" && "$BIN/merge-state" "${shut_args[@]}" ) >"$T/out" 2>&1; rc=$?
if [ "$rc" = 0 ] && [[ "$(sed -n 1p "$T/out")" == '**Merge:** '* ]] && [[ "$(sed -n 2p "$T/out")" == '**Checked:** '* ]] && [[ "$(tail -n 1 "$T/out")" == 'merge-state: '* ]]; then _pass "stdout and stderr in one file: the Merge line first, the Checked line, the merge-state: lines last"
else _fail "stdout and stderr in one file: the Merge line first, the Checked line, the merge-state: lines last" "rc=$rc $(head -c 900 "$T/out")"; fi

# 18. declared text shows control characters as ?
defaults; A_CHECK=($'a\x01b\nc\x1b[2Kd'); ms
lines_ok "a control character and a line break in --check print as ?" '1. a?b?c?[2Kd'
defaults; A_EXTRA=(--hold $'x\ry\nz'); ms
state "a control character and a line break in --hold print as ?" 'hold: x?y?z'
defaults; A_BOUNDARY=($'b\tt'); ms
lines_ok "a tab in --boundary prints as ?" '1. safety boundary: b?t'

# 19. nothing the caller exports changes the output
mkdir "$T/fakebin"; printf '#!/bin/sh\necho junk\nexit 0\n' > "$T/fakebin/git"; chmod 755 "$T/fakebin/git"
defaults; PATH="$T/fakebin:$PATH" ms
if [ "$rc" = 0 ] && cmp -s "$T/first" "$T/out"; then _pass "a git first on PATH is never run"; else _fail "a git first on PATH is never run" "rc=$rc $(head -c 400 "$T/out")"; fi
defaults; GIT_DIR="$T/ciyes/.git" ms
if [ "$rc" = 0 ] && cmp -s "$T/first" "$T/out"; then _pass "GIT_DIR naming another repository does not redirect it"; else _fail "GIT_DIR naming another repository does not redirect it" "rc=$rc $(head -c 400 "$T/out")"; fi
defaults; GIT_DIR="$T/clear/.git" R="$T/norepo" ms
usage_err "GIT_DIR does not make a directory that is no repository one"
R="$T/clear"

# 20. --help
ms_in "$R" --help
miss=""
for c in "the ledger does not approve this change for this destination" "--claude-review none, or its commit is not the head" \
         "--suite none, passed < total, or total 0" "--lint fail or not-run" "--ci failed; or --ci none where the Checks line requires CI" \
         "the tier is weak" "the change touches a Checks line" "the change touches instruction text" "any --boundary but none" \
         "any dependency line" "code over the limit (2000 with --spec, 150 with --spec none), or size unknown" \
         "test lines deleted not 0" "any --check but none" "no --hold, and the destination is not origin's default branch" "--hold <reason>"; do
  grep -qF -- "$c" "$T/out" || miss+="[$c]"
done
if [ "$rc" = 0 ] && [ -z "$miss" ] && [ ! -s "$T/err" ]; then _pass "--help exits 0 and holds each of the fourteen conditions"; else _fail "--help exits 0 and holds each of the fourteen conditions" "rc=$rc missing: $miss"; fi
miss=""
for c in "Rows 1-6, 11, 12 and 14 are facts: each is named after the state on the Merge line" \
         "(check first: <fact>, <fact>; or hold: <reason>; then check first: <facts>), and its detail" \
         "goes to stderr as one merge-state: <detail> line. The others are items under Check by hand:" \
         "  S1 (rows 7, 8)  agent instruction text: <paths>, those that edit a Checks line first" \
         "  S2 (row 9)      safety boundary: <values>" \
         "  S3 (row 10)     new dependency lines: and the lines" \
         "  row 13          each --check, as given" \
         "A measurement of the change that cannot run is a safety item: the change cannot be read" \
         "(S1), or change-facts cannot answer (S3, with the fact size unknown)." \
         "R1 safety items come before every --check." \
         "R2 S1, S2, S3, each when present." \
         "R3 each --check in the order given." \
         "R4 the first three items print numbered; the rest on one line: - and N more: <a>; <b>"; do
  grep -qxF -- "$c" "$T/out" || miss+="[$c]"
done
grep -q 'prints one numbered item' "$T/out" && miss+="[a stale one-item-per-condition sentence]"
flat="$(tr '\n' ' ' < "$T/out" | tr -s ' ')"
for c in "The Checked line goes to stderr, first" "pre-merge review missing" "final review missing" "final review not of the head"; do
  [[ "$flat" == *"$c"* ]] || miss+="[$c]"
done
grep -qE 'Codex pre-merge none|Claude review none|Claude review not of the head' "$T/out" && miss+="[a stale fact label]"
if [ -z "$miss" ]; then _pass "--help places each condition: facts, S1 to S3, the ranking and the cap"; else _fail "--help places each condition: facts, S1 to S3, the ranking and the cap" "missing: $miss"; fi

# the Merge line and the items name no tool: where --check, --hold, --boundary hold none of them, stdout has none
if [ "$swept" -gt 50 ] && [ -s "$T/sweep" ] && ! grep -qE 'Codex|Claude|xr-' "$T/sweep"; then _pass "sweep: $swept cases print none of Codex, Claude, xr- on stdout"
else _fail "sweep: swept $swept cases, none of Codex, Claude, xr- may reach stdout" "$(grep -nE 'Codex|Claude|xr-' "$T/sweep" | head -n 5)"; fi

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
