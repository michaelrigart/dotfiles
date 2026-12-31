#!/usr/bin/env bash
# test-slow  # 145 s on 2026-12-31
# test-parts: 4
# Tests for the pre-merge gate: dot_claude/executable_xreview-guard.sh (the shell front and its
# fast path) and dot_claude/xreview-guard.py (the grammar and the checks), which decides through
# dot_claude/xreview-ledger.py. It splits words with dot_claude/shell_words.py. Spec: docs/superpowers/specs/2026-10-02-xreview-receipt-binding-design.md.
#
# Fixtures are real git repositories under $TMPDIR, with a private git configuration and
# XDG_STATE_HOME. origin is a bare repository reached through url.<path>.insteadOf, so its
# configured URL names a forge project (acme/app on forge.example) while every git call stays
# local. Every assertion pins an exact decision: "did not crash" is not evidence a guard fired.
#
# Many cases pin the ALLOW side. The guard fires on every Bash call, and its first matcher
# read "gh" out of "outright" and "create" out of "recreate": nine false denies to five real
# ones in the recorded transcripts (2026-09-03). A guard that stops unrelated work is worse
# than no guard.
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
GUARD="$SRC/dot_claude/executable_xreview-guard.sh"
HELPER="$SRC/dot_claude/xreview-guard.py"
LEDGER="$SRC/dot_claude/xreview-ledger.py"
WORDS="$SRC/dot_claude/shell_words.py"
SECTIONS="$SRC/tests/section.sh"
for f in "$GUARD" "$HELPER" "$LEDGER" "$WORDS" "$SECTIONS"; do
  [ -f "$f" ] || { echo "missing file under test: $f" >&2; exit 2; }
done
. "$SECTIONS"
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }
L() { /usr/bin/python3 "$LEDGER" "$@"; }

# Under /private/tmp/claude-$UID, the one root the guard reads an outage description file from.
mkdir -p -m 700 "/private/tmp/claude-$(id -u)"
ROOT="$(mktemp -d "/private/tmp/claude-$(id -u)/xrguard.XXXXXX")"
trap 'rm -rf "$ROOT"' EXIT
export XDG_STATE_HOME="$ROOT/state" XREVIEW_LEDGER="$LEDGER" CALLS="$ROOT/calls" \
       GIT_CEILING_DIRECTORIES="$ROOT"
export GIT_CONFIG_GLOBAL="$ROOT/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@t\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' \
  > "$GIT_CONFIG_GLOBAL"
unset XREVIEW_GUARD XREVIEW_GUARD_BUDGET XREVIEW_LEDGER_LOCK_WAIT
# GIT_SSH_COMMAND in the environment outranks core.sshCommand, which H18-H20 must reach.
unset GIT_SSH_COMMAND GIT_SSH
# The forge CLIs pick a host from these when no --hostname or host-qualified -R names one; the
# fixtures' forge is forge.example. gh's configuration directory starts empty, and glab's
# config names forge.example as its default host.
export GH_HOST=forge.example GH_CONFIG_DIR="$ROOT/gh" GLAB_CONFIG_DIR="$ROOT/glab"
unset GITLAB_HOST GITLAB_URI GL_HOST GITLAB_URL GITLAB_API_HOST GITLAB_REPO GH_REPO
mkdir -p "$GLAB_CONFIG_DIR" && printf 'host: forge.example\n' > "$GLAB_CONFIG_DIR/config.yml"

# W: the work repository, on main; feature is one change ahead. SIDE: a second worktree, on
# side. origin holds main only, until a section publishes more.
ORIGIN="$ROOT/remotes/app.git"; W="$ROOT/work/app"; SIDE="$ROOT/work/app-side"
git init -q --bare "$ORIGIN"
mkdir -p "$W" && git -C "$W" init -q
printf 'one\ntwo\nthree\n' > "$W/a.txt"; printf 'alpha\n' > "$W/b.txt"
git -C "$W" add a.txt b.txt && git -C "$W" commit -q -m init
git -C "$W" remote add origin 'git@forge.example:acme/app.git'
git -C "$W" config "url.$ORIGIN.insteadOf" 'git@forge.example:acme/app.git'
# publish <branch>...: origin takes these branches from W, and W fetches them back.
publish() {
  local b
  for b in "$@"; do git -C "$ORIGIN" fetch -q "$W" "+refs/heads/$b:refs/heads/$b"; done
  git -C "$W" fetch -q origin
}
publish main
git -C "$W" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$W" branch feature && git -C "$W" switch -q feature
printf 'one\nTWO\nthree\n' > "$W/a.txt"; git -C "$W" commit -q -am "edit a"
git -C "$W" switch -q main
git -C "$W" worktree add -q -b side "$SIDE" main
mkdir -p "$ROOT/norepo"

payload() { jq -n --arg d "$1" --arg c "$2" '{hook_event_name:"PreToolUse",tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
# The payload is materialised before the pipeline: the guard can exit without reading stdin,
# and jq writing into a closed pipe prints an error that looks like a test failure.
run_guard() { local p; p="$(payload "$1" "$2")"; printf '%s' "$p" | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null; }
# decision <cwd> <command>: allow (silence), deny, or what else the guard printed. A guard that
# exits non-zero prints "exit <rc>": the settings run it with onFailure block, so such an exit
# would block the tool call.
decision() {
  local out rc; out="$(run_guard "$1" "$2")" && rc=0 || rc=$?
  [ "$rc" -eq 0 ] || { printf 'exit %s' "$rc"; return; }
  [ -n "$out" ] || { printf 'allow'; return; }
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "malformed"' 2>/dev/null || printf 'malformed'
}
reason() { run_guard "$1" "$2" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null; }
# review <repo> <range> <verdict|pending> [checkpoint]: one review of <range> on record, as
# xreview writes it - a pending entry, then (unless pending) its receipt.
NREV=0
review() {
  local t at nonce common
  NREV=$((NREV + 1)); nonce="xr-test-$NREV"
  t="$(L normalize "$1" "$2")" || { echo "cannot normalize $2 in $1" >&2; return 1; }
  at="$(L now)"; common="$(printf '%s' "$t" | jq -r .repo)"
  L append "$common" "$(jq -nc --arg n "$nonce" --arg at "$at" --arg cp "${4:-pre-merge}" --argjson t "$t" \
    '{v:2,kind:"pending",nonce:$n,dispatched_at:$at,checkpoint:$cp,targets:[$t]}')" >/dev/null
  [ "$3" = pending ] && return 0
  L append "$common" "$(jq -nc --arg n "$nonce" --arg at "$at" --arg cp "${4:-pre-merge}" --arg v "$3" --argjson t "$t" \
    '{v:2,kind:"receipt",nonce:$n,dispatched_at:$at,checkpoint:$cp,verdict:$v,findings:0,thread:"t",turn:"u",tier:"",targets:[$t]}')" >/dev/null
}

# What more than one section uses.
unset FW REBASED NEW   # empty until a section or its stand-in sets them
WRAP="$ROOT/wrap"; mkdir -p "$WRAP"; REALGIT="$(command -v git)"
shim() { printf '%s\n' '#!/bin/sh' "case \"\$*\" in *\"symbolic-ref --quiet --short HEAD\") $1 ;; esac" "exec $REALGIT \"\$@\"" > "$WRAP/git"; chmod +x "$WRAP/git"; }
STUB="$ROOT/stub"; mkdir -p "$STUB"
export PATH="$STUB:$PATH"
TRIP="$ROOT/trip"; mkdir -p "$TRIP"
cp "$GUARD" "$TRIP/xreview-guard.sh"
printf 'import sys\nopen(sys.argv[0] + ".ran", "a").write("x")\n' > "$TRIP/xreview-guard.py"
tripped() { [ -e "$TRIP/xreview-guard.py.ran" ] && echo ran || echo idle; }
NOH="$ROOT/nohelper"; mkdir -p "$NOH"; cp "$GUARD" "$NOH/xreview-guard.sh"
fallback() { local out; out="$(payload "$W" "$1" | PINNED_PATH="$PATH" bash "$NOH/xreview-guard.sh" 2>/dev/null)"
  [ -n "$out" ] && printf '%s' "$out" | jq -r .hookSpecificOutput.permissionDecision || printf allow; }
# The hook gives up at its time limit and then lets the command through, so the front must be
# linear in the payload's size under the oldest bash a client may run, macOS's /bin/bash 3.2.
# timed <payload-file>: the front's decision under /bin/bash and its wall time in ms; a run past
# 30 s is cut off and reads "timeout".
timed() {
  /usr/bin/python3 - "$GUARD" "$1" <<'PY'
import json, os, subprocess, sys, time
start = time.time()
try:
    with open(sys.argv[2], "rb") as fh:
        out = subprocess.run(["/bin/bash", sys.argv[1]], stdin=fh, capture_output=True,
                             timeout=30,
                             env={**os.environ, "PINNED_PATH": os.environ["PATH"]}).stdout
    verdict = json.loads(out)["hookSpecificOutput"]["permissionDecision"] if out.strip() else "allow"
except subprocess.TimeoutExpired:
    verdict = "timeout"
print(verdict, int((time.time() - start) * 1000))
PY
}
# denies <cwd> <command> <phrase>: 1 when the command is denied with phrase in its reason.
denies() { reason "$1" "$2" | grep -c -F -- "$3"; }

if section; then
echo "A. what is never gated"
is "A1 an unrelated command" "$(decision "$W" 'git status')" allow
is "A2 a commit message that says merge" "$(decision "$W" 'git commit -m "merge the feature"')" allow
is "A3 rg for a gated verb" "$(decision "$W" "rg 'glab mr merge' docs/")" allow
is "A4 rg for another" "$(decision "$W" "rg 'gh pr create' docs/")" allow
is "A5 a Basecamp comment whose prose contains gh, pr and create" \
   "$(decision "$W" "printf '%s\\n' 'The runner outright refuses the proposed patch; recreate the cache.' | basecamp comments create 10268194367 - --in 47577890")" allow
is "A6 a card comment about a GitHub download" \
   "$(decision "$W" "printf '%s' '<p>Weights were fetched from <strong>github.com/ultralytics/assets</strong>; the proposed change recreates that path.</p>' | basecamp comments create 1 - --in 2")" allow
is "A7 an MR body written through a here-document, lines starting with gated verbs" \
   "$(decision "$W" 'cat > "$TMPDIR/mr-body.md" <<'"'"'EOF'"'"'
## How to land it
git merge feature
glab mr create --target-branch main
EOF')" allow
is "A8 help is never gated" "$(decision "$W" 'gh pr create --help')" allow
is "A9 git merge --abort" "$(decision "$W" 'git merge --abort')" allow
is "A10 git merge-base is another command" "$(decision "$W" 'git merge-base main feature')" allow
is "A11 a merge on a branch other than the default is not gated" "$(decision "$SIDE" 'git merge feature')" allow
is "A12 nor through git -C <path> on such a branch" "$(decision "$W" "git -C $SIDE merge feature")" allow
is "A13 a glab api read of an MR" "$(decision "$W" 'glab api projects/:id/merge_requests/7')" allow
is "A14 a gh api read of pulls" "$(decision "$W" "gh api 'repos/{owner}/{repo}/pulls' --jq '.[].number'")" allow
# A here-document delimiter is a whole shell word: quoted with any characters in it, or
# unquoted up to a metacharacter. The closing line must equal it, quotes removed.
SQ="'"; TAB="$(printf '\t')"
is "A15 a quoted delimiter with a hyphen" "$(decision "$W" "cat > \"\$TMPDIR/mr-body.md\" <<'MR-BODY'
## How to land it
git merge feature
glab mr create --target-branch main
MR-BODY")" allow
is "A16 the same under <<-, its closing line tab-indented" "$(decision "$W" "cat <<-'MR-BODY'
${TAB}git merge feature
${TAB}MR-BODY")" allow
is "A17 an unquoted delimiter with a dot" "$(decision "$W" 'cat > notes.md <<END.md
git merge feature
END.md')" allow
is "A18 a quoted delimiter with a space keeps its body inert" "$(decision "$W" 'cat <<"a b"
$(git merge feature)
a b')" allow
is "A19 only <<- strips tabs: under <<, a tab-indented delimiter is body" "$(decision "$W" "cat <<'EOF'
${TAB}EOF
git merge feature
EOF")" allow
# Every unquoted word naming git, glab or gh is read as a command word (section B), so these
# mentions stay allowed only because each is quoted, or not a gated verb at all.
is "A20 the commit-message idiom: a quoted here-document inside \$( ) inside double quotes" \
   "$(decision "$W" "git commit --allow-empty -m \"\$(cat <<'EOF'
Land it: git merge feature
Then \`glab mr create --target-branch main\`.
EOF
)\"")" allow
is "A21 rg with an alternation of gated verbs" "$(decision "$W" "rg -n 'git merge|glab mr create' docs/")" allow
is "A22 read-only uses of the same words" \
   "$(decision "$W" 'git log --merges --oneline') $(decision "$W" 'git branch --merged main') $(decision "$W" 'gh pr list --state merged') $(decision "$W" 'glab mr view 7')" \
   "allow allow allow allow"
is "A23 quoted mentions: single-quoted backticks, an echo to a file, a chained commit message" \
   "$(decision "$W" "git commit -m 'Use \`git merge\` with care'") $(decision "$W" "echo 'git merge feature' > notes.txt") $(decision "$W" 'git add -A && git commit -m "merge notes for gh pr create"')" \
   "allow allow allow"
is "A24 git merge-base in a chain" "$(decision "$W" 'git merge-base --is-ancestor feature main && echo yes')" allow
is "A25 an ANSI-C string is one quoted word" "$(decision "$W" "printf \$${SQ}%s\\n${SQ} \$${SQ}git merge feature${SQ}")" allow
is "A26 the commit-message idiom with an apostrophe and a case) in its body" \
   "$(decision "$W" "git commit -m \"\$(cat <<'EOF'
Merge notes: run git merge feature, then gh pr create.
It's the edge case) fix.
EOF
)\"")" allow
is "A27 arithmetic is data" "$(decision "$W" 'echo $((1 << 2)) $(( (1 + 2) * 3 ))')" allow
is "A28 case as a plain word inside a substitution ends nothing" \
   "$(decision "$W" 'git commit -m "$(echo merge the edge case)"')" allow
is "A29 quotes nested in a substitution inside double quotes" \
   "$(decision "$W" "gh pr edit 12 --title \"\$(jq -r '.title + \" (rev)\"' meta.json)\"")" allow
is "A30 \$((cmd) | ...) is a substitution: a quoted here-document in it is data" "$(decision "$W" "echo \$((cat <<'EOF'
git merge feature
EOF
) | tr a-z A-Z)")" allow
is "A31 a ) inside a parameter expansion is text" \
   "$(decision "$W" 'echo "$(echo ${x%)})"') $(decision "$W" 'git log --format="${fmt:-%h (%s)}"')" "allow allow"
is "A32 reads whose options name merge stay allowed, whatever their order" \
   "$(decision "$W" 'gh pr list --search merge') $(decision "$W" 'glab mr list --merged') $(decision "$W" 'gh pr view 12 --json title,mergedAt') $(decision "$W" 'glab mr view 7 --comments') $(decision "$W" 'gh -R acme/app pr view 1')" \
   "allow allow allow allow allow"

echo "B. a gated verb must be a plain command"
is "B1 a chain that switches branch first" "$(decision "$W" 'git switch main && git merge feature')" deny
is "B2 a ; chain before an MR creation" "$(decision "$W" 'true; glab mr create --target-branch main')" deny
is "B3 the verb after an assignment on a previous line" "$(decision "$W" 'SP=/tmp/scratch
glab mr create --description "$(cat "$SP/mr-body.md")" --target-branch main --yes')" deny
is "B4 the verb after a pipe" "$(decision "$W" 'printf body | gh pr create --base main --body-file -')" deny
is "B5 an environment assignment on the verb" "$(decision "$W" 'GH_REPO=o/r gh pr create --base main')" deny
is "B6 GIT_DIR on a merge" "$(decision "$W" 'GIT_DIR=/tmp/x git merge feature')" deny
is "B7 an env wrapper" "$(decision "$W" 'env GITLAB_HOST=x glab mr merge 7')" deny
is "B8 a subshell" "$(decision "$W" '(git merge feature)')" deny
is "B9 a merge in a chain on a feature branch is denied too" "$(decision "$SIDE" 'git fetch origin && git merge origin/main')" deny
is "B10 an API merge piped to jq" "$(decision "$W" 'glab api -X PUT projects/:id/merge_requests/7/merge | jq .state')" deny
is "B12 a leading redirection hides no verb" "$(decision "$W" '>merge.log git merge feature')" deny
is "B13 nor does a descriptor redirection" "$(decision "$W" '2>err git merge feature')" deny
is "B14 sudo with an option is denied" "$(decision "$W" 'sudo -u root git merge feature')" deny
is "B15 a merge whose message is --help is still gated" "$(decision "$W" 'git merge -m "--help" feature')" deny
is "B16 a creation titled --help is still gated" "$(decision "$W" 'glab mr create -s feature -b main --title --help')" deny
is "B17 --abort beside a ref is still gated" "$(decision "$W" 'git merge --abort feature')" deny
is "B18 a process substitution runs a command" "$(decision "$W" 'cat <(git merge feature)')" deny
# Command substitutions run, quoted with double quotes or not; single quotes keep them inert.
is "B19 a substitution inside double quotes runs its command" "$(decision "$W" 'echo "$(git merge feature)"')" deny
is "B20 so does a backtick substitution inside double quotes" "$(decision "$W" 'echo "`git merge feature`"')" deny
is "B21 and an unquoted backtick one" "$(decision "$W" 'echo `git merge feature`')" deny
is "B22 even in an ungated command's message" "$(decision "$W" 'git commit -m "$(git merge feature)"')" deny
is "B23 at any depth" "$(decision "$W" 'echo "$(echo `git merge feature`)"')" deny
is "B25 single quotes keep both kinds inert" "$(decision "$W" "echo ${SQ}\$(git merge feature)${SQ} ${SQ}\`git merge feature\`${SQ}")" allow
is "B26 so does a backslash" "$(decision "$W" 'echo "\$(git merge feature)"')" allow
is "B27 and a comment" "$(decision "$W" 'git status # $(git merge feature)')" allow
# A here-document whose delimiter is unquoted expands its substitutions; the rest of its body,
# and the whole body under a quoted delimiter, is data.
is "B28 an unquoted here-document runs its substitutions" "$(decision "$W" 'cat > notes.md <<EOF
done: $(git merge feature)
EOF')" deny
is "B29 a backtick code span in an unquoted MR body runs too" "$(decision "$W" 'cat > "$TMPDIR/mr-body.md" <<EOF
Land it with `glab mr create --target-branch main`.
EOF')" deny
is "B30 so does a tab-stripped <<-EOF body" "$(decision "$W" "cat <<-EOF
${TAB}\$(git merge feature)
${TAB}EOF")" deny
is "B30b so does one inside a substitution of another" "$(decision "$W" 'cat <<A
$(cat <<B
$(git merge feature-x)
B
)
A')" deny
is "B31 the rest of an unquoted body is data" "$(decision "$W" 'cat > notes.md <<EOF
git merge feature
on $(date +%F)
EOF')" allow
is "B32 a quoted or escaped delimiter keeps the whole body inert" \
   "$(decision "$W" "cat <<${SQ}EOF${SQ}
\$(git merge feature)
EOF") $(decision "$W" 'cat <<"EOF"
$(git merge feature)
EOF') $(decision "$W" 'cat <<\EOF
`git merge feature`
EOF')" "allow allow allow"
is "B33 an unquoted delimiter with a dot still expands its body" "$(decision "$W" 'cat <<END.md
$(git merge feature)
END.md')" deny
# A redirection operator needs no blank before it: git>log is git, then a redirection.
is "B34 a redirection fused to the command word" "$(decision "$W" 'git>merge.log merge feature')" deny
is "B35 fused to the verb" "$(decision "$W" 'git merge>merge.log feature')" deny
is "B36 fused to glab's subcommand" "$(decision "$W" 'glab mr>create.log create -s feature -b main')" deny
is "B37 and to glab" "$(decision "$W" 'glab>create.log mr create -s feature -b main')" deny
is "B38 fused redirections before the command word" "$(decision "$W" '>merge.log<in.txt git merge feature')" deny
is "B39 a <<- body ends at its tab-indented delimiter, and what follows runs" "$(decision "$W" "cat <<-'EOF'
${TAB}EOF
git merge feature
EOF")" deny
# Any word can be a command word: after a wrapper, a zsh precommand modifier, a keyword or an
# assignment. Each of these really runs the merge, under bash, zsh or both.
is "B40 timeout runs its command" "$(decision "$W" 'timeout 30 git merge feature')" deny
is "B42 and find -exec" "$(decision "$W" 'find . -maxdepth 0 -exec git merge feature \;')" deny
is "B44 a function body" "$(decision "$W" 'function f { git merge feature; }; f')" deny
is "B45 coproc" "$(decision "$W" 'coproc git merge feature; wait')" deny
is "B46 a NAME+= assignment" "$(decision "$W" 'A+=1 git merge feature')" deny
is "B48 zsh's =git is git" "$(decision "$W" '=git merge feature')" deny
is "B49 env -S and --split-string hand their string to a command" \
   "$(decision "$W" "env -S 'git merge feature'") $(decision "$W" "env --split-string='git merge feature'")" "deny deny"
is "B50 so does a shell's -c" \
   "$(decision "$W" "bash -c 'git merge feature'") $(decision "$W" "zsh -c 'git merge feature'") $(decision "$W" "sh -lc 'git merge feature'")" \
   "deny deny deny"
# A shell's -c string passes through the outer shell first: inside double quotes it drops the
# backslash of \$ and \` (and of \" in a backtick body), and a ${...} there nests quotes (B99 to
# B106). A $( or ${ split by a line continuation in double quotes or in a here-document body is
# read by bash and not by zsh; the gate marks it and denies it when a gated verb stands in the
# command (B107 to B114).
is "B99 a backtick body in a double-quoted -c string runs when the inner shell reads it" \
   "$(decision "$W" 'bash -c "echo \`git merge feature\`"') $(decision "$W" 'bash -c "echo \`glab mr merge 7\`"') $(decision "$W" 'sh -c "x=\`gh pr merge 9\`"')" \
   "deny deny deny"
is "B100 so does a \$( ) or a backtick body inside an escaped quote" \
   "$(decision "$W" 'bash -c "echo \"\$(git merge feature)\""') $(decision "$W" 'zsh -c "print \"\$(glab mr merge 7)\""') $(decision "$W" 'bash -c "echo \"\`git merge feature\`\""')" \
   "deny deny deny"
X7='bash -c "echo \\\\\`git merge feature\`"'
X8=$(cat <<'CMD'
env -S "bash -c 'echo \`git merge feature\`'"
CMD
)
is "B101 an escaped backslash does not escape the backtick, nor does env -S's string" \
   "$(decision "$W" "$X7") $(decision "$W" "$X8")" "deny deny"
X9='echo "`bash -c \"git merge feature\"`"'
is "B102 a backtick body in double quotes reads \\\" as a quote" "$(decision "$W" "$X9")" deny
X10=$(cat <<'CMD'
bash -c 'echo '"\`git merge feature\`"
CMD
)
X11=$(cat <<'CMD'
bash -c "bash -c 'echo \`git merge feature\`'"
CMD
)
X10b=$(cat <<'CMD'
printf '%s\n' '"a' && bash -c "echo \`git merge feature\`"
CMD
)
is "B103 a mixed-quoted string, a shell inside a shell, a \$\"...\" string and one after a single-quoted double quote are read as the shell hands them on" \
   "$(decision "$W" "$X10") $(decision "$W" "$X11") $(decision "$W" 'bash -c $"echo \`git merge feature\`"') $(decision "$W" "$X10b")" \
   "deny deny deny deny"
X17='bash -c "${x:-"git merge y"}"'
X18=$(cat <<'CMD'
echo "${x:-"'"}"; git merge y; echo "'" #"
CMD
)
is "B104 a quote inside a double-quoted \${...} is denied where the command mentions a gated verb" \
   "$(decision "$W" "$X17") $(decision "$W" "$X18")" "deny deny"
is "B104 and the denial names it" "$(reason "$W" "$X17" | grep -c 'double-quoted \${')" 1
X22=$(cat <<'CMD'
git -C "$(
  pwd
)" merge feature; printf '%s\n' "${MSG:-"done"}"
CMD
)
is "B106 the nested-quote rule takes no reading away: a gated command beside one is still denied" \
   "$(decision "$W" "$X22")" deny
X12='bash -c "echo \"merge is a word\""'
X13='bash -c "git log --format=\"%h\" -1"'
X14=$(cat <<'CMD'
bash -c "echo '\`git merge feature\`'"
CMD
)
X15='echo "$(bash -c \"git merge feature\")"'
X16=$(cat <<'CMD'
cat <<EOF
`bash -c \"git merge feature\"`
EOF
CMD
)
X19=$(cat <<'CMD'
printf '%s\n' "${MSG:-"it's done"}"
CMD
)
X23=$(cat <<'CMD'
echo "${x:-\}"'"}"; git merge y; echo "'" #"
CMD
)
is "B107 an escaped } does not close the \${...} the nested-quote rule counts" "$(decision "$W" "$X23")" deny
X24=$(cat <<'CMD'
bash -c 'bash -c "$\
{x:-"git merge y"}"'
CMD
)
is "B108 a line continuation between \$ and { still opens the \${...}" "$(decision "$W" "$X24")" deny
X25=$(cat <<'CMD'
echo "${x:-"'"}"; git -C "$(
pwd
)" merge y; echo "'" #"
CMD
)
is "B109 the nested-quote rule finds a gated verb past a newline inside a \$( )" "$(decision "$W" "$X25")" deny
X26=$(cat <<'CMD'
bash -c 'echo "$\
(git merge y)"'
CMD
)
is "B110 a line continuation between \$ and ( inside double quotes still opens the substitution" "$(decision "$W" "$X26")" deny
X27=$(cat <<'CMD'
x="$\
("; git merge y; echo ")"
CMD
)
X28=$(cat <<'CMD'
echo "$\
("
git merge y
")"
CMD
)
is "B111 a \$( split by a line continuation in double quotes is text to zsh, which then runs what follows" \
   "$(decision "$W" "$X27") $(decision "$W" "$X28")" "deny deny"
X29=$(cat <<'CMD'
echo "$\
(( 1<<EOF ))"
git merge y
EOF
CMD
)
is "B112 a \$(( split by a line continuation is not read as a substitution that hides the next lines" "$(decision "$W" "$X29")" deny
X30=$(cat <<'CMD'
cat <<EOF
$\
( ' )
$(git merge y)
' )
EOF
CMD
)
X31=$(cat <<'CMD'
cat <<EOF
$\
(git merge y)
EOF
CMD
)
is "B113 a split \$( in an expanding here-document body stays denied, as does a real one after it" \
   "$(decision "$W" "$X30") $(decision "$W" "$X31")" "deny deny"
X32=$(cat <<'CMD'
/opt/homebrew/bin/bash -c 'echo "$\
{ git merge y; }"'
CMD
)
X33=$(cat <<'CMD'
/opt/homebrew/bin/bash -c 'cat <<EOF
$\
{ git merge y; }
EOF'
CMD
)
is "B114 a bash 5.3 \${ cmd; } split by a line continuation marks the text too, in double quotes and in a here-document body" \
   "$(decision "$W" "$X32") $(decision "$W" "$X33")" "deny deny"
X34=$(cat <<'CMD'
echo "${x:-"'"}"; git -C "$(
pwd
)" mer\
ge y; echo "'" #"
CMD
)
is "B115 the nested-quote rule finds a verb split by a continuation in a command with a multi-line substitution" \
   "$(decision "$W" "$X34")" deny
is "B105 the inner command's own quoting, single quotes, \$( ), a here-document and a nested quote with no gated verb stay allowed" \
   "$(decision "$W" "$X12") $(decision "$W" "$X13") $(decision "$W" "$X14") $(decision "$W" "$X15") $(decision "$W" "$X16") $(decision "$W" "$X19")" \
   "allow allow allow allow allow allow"
is "B51 an unquoted mention is denied too" "$(decision "$W" 'echo git merge feature')" deny
is "B52 asking to quote it" "$(reason "$W" 'echo git merge feature' | grep -c 'quote the mention')" 1
# A backslash-newline is deleted before anything else is read, as the shell deletes it, unless
# the backslash is itself escaped.
is "B53 a continuation inside the verb" "$(decision "$W" 'git mer\
ge feature')" deny
is "B54 an escaped backslash does not continue the line" "$(decision "$W" 'echo x\\
git merge feature')" deny
is "B55 a continuation inside an expanding here-document's substitution" "$(decision "$W" 'cat <<EOF
$(git mer\
ge feature)
EOF')" deny
is "B56 a continuation after a here-document operator joins the next line to the command" "$(decision "$W" 'cat <<EOF \
&& git merge feature
body
EOF')" deny
# << starts a here-document only in shell text, never inside quotes or a comment.
is "B57 inside a comment it hides nothing" "$(decision "$W" 'git status # see <<EOF
git merge feature
EOF')" deny
is "B58 nor inside a double-quoted string" "$(decision "$W" 'echo "x <<EOF y"
git merge feature
EOF')" deny
is "B59 an ANSI-C string, its escaped quote included, is one word" \
   "$(decision "$W" "echo \$${SQ}a\\${SQ}b${SQ} ; git merge feature ; echo ${SQ}\\${SQ}")" deny
is "B60 and keeps the rest of the command readable" "$(decision "$W" "echo \$${SQ}it\\${SQ}s${SQ}
git \\
merge feature")" deny
is "B61 git --attr-source takes a value" "$(decision "$W" 'git --attr-source HEAD merge feature')" deny
is "B62 a case pattern's ) does not end a substitution" \
   "$(decision "$W" 'echo "$(case x in x) git merge feature;; esac)"')" deny
is "B63 a # glued to a substitution's ) is part of the word, not a comment" \
   "$(decision "$W" 'echo $(echo a)#b; git merge feature')" deny
is "B64 a backtick body's escaped backticks nest a substitution" \
   "$(decision "$W" 'echo `echo \`git merge feature\``')" deny
is "B65 a continuation can form an unquoted here-document's delimiter" "$(decision "$W" 'cat <<EOF
x
EO\
F
git merge feature
EOF')" deny
is "B66 << inside arithmetic is a shift, not a here-document" "$(decision "$W" 'echo $((1<<2))
git merge feature
2') $(decision "$W" 'echo "$((1<<2))"
git merge feature
2')" "deny deny"
is "B67 \$((cmd) | ...) is a substitution holding a subshell, not arithmetic" \
   "$(decision "$W" 'echo $((echo a) | git merge feature)')" deny
is "B68 an ANSI-C string can spell the command word" "$(decision "$W" "\$${SQ}\\x67it${SQ} merge feature")" deny
is "B69 and is read even where the rest cannot be parsed" \
   "$(decision "$W" "\$${SQ}\\x67it${SQ} merge feature; echo \"unterminated")" deny
is "B70 case only counts as a keyword where a command starts" "$(decision "$W" 'echo "$(echo case) <<EOF "
#"
git merge feature
EOF')" deny
is "B71 quotes inside a substitution never pair with the quotes around it" \
   "$(decision "$W" "echo \"\$(printf '\"')\" ; git merge feature ; echo \"\$(printf '\"')\"")" deny
# case counts at every command start, so its patterns' ) never end the substitution early.
is "B72 a case that starts a case pattern's command" \
   "$(decision "$W" 'echo "$(case c in a) case b in b) :;; esac;; c) git merge feature;; esac)"')" deny
is "B73 a case after time -p" "$(decision "$W" 'echo "$(time -p case x in x) git merge feature;; esac)"')" deny
is "B74 a case right after \$(! and \$({" \
   "$(decision "$W" 'echo "$(! case x in x) git merge feature;; esac)"') $(decision "$W" 'echo "$({ case x in x) git merge feature;; esac; })"')" \
   "deny deny"
is "B75 a # glued to a process substitution's ) is part of the word, not a comment" \
   "$(decision "$W" 'cat <(echo a)#b; git merge feature')" deny
# Substitution bodies are read a second time, counting case wherever the word stands, so a
# command start the first reading misses cannot end a substitution early.
is "B76 a case that is a function's body" "$(decision "$W" 'echo "$(f() case x in x) git merge feature;; esac; f)"')" deny
is "B77 a case after coproc" "$(decision "$W" 'echo "$(coproc case x in x) git merge feature;; esac; wait)"')" deny
is "B78 a case after zsh's repeat 1" "$(decision "$W" 'echo "$(repeat 1 case x in x) git merge feature;; esac)"')" deny
is "B79 a case after zsh's short for" "$(decision "$W" 'echo "$(for x (a) case $x in a) git merge feature;; esac)"')" deny
is "B80 and after then {, a (pattern), a nested group and select do" \
   "$(decision "$W" 'echo "$(if true; then { case x in x) git merge feature;; esac; }; fi)"') $(decision "$W" 'echo "$(case x in (x) git merge feature;; esac)"') $(decision "$W" 'echo "$(case c in c) { case d in d) git merge feature;; esac; };; esac)"') $(decision "$W" 'echo "$(select v in a; do case $v in *) git merge feature;; esac; break; done <<< 1)"')" \
   "deny deny deny deny"
is "B81 the second reading covers an expanding here-document's substitutions too" "$(decision "$W" 'cat <<EOF
$(f() case x in x) git merge feature;; esac; f)
EOF')" deny
# esac lowers the count only where a command starts: an esac argument ends no case.
is "B82 esac as an argument, after a missed case start" \
   "$(decision "$W" 'echo "$(f() case y in x) echo esac;; y) git merge feature;; esac; f)"')" deny
is "B83 the same inside an expanding here-document" "$(decision "$W" 'cat <<EOF
$(f() case y in x) echo esac;; y) git merge feature;; esac; f)
EOF')" deny
is "B84 and after coproc, or at a counted case start" \
   "$(decision "$W" 'echo "$(coproc case y in x) echo esac;; y) git merge feature;; esac; wait)"') $(decision "$W" 'echo "$(case y in x) echo esac;; y) git merge feature;; esac)"')" \
   "deny deny"
# Inside ${...} a ( or ) is text: it never ends the substitution around it.
is "B85 a ) in \${x//)/} or \${x:-)}" \
   "$(decision "$W" 'echo "$(echo ${x//)/}; git merge feature)"') $(decision "$W" 'echo "$(echo ${x:-)}; git merge feature)"')" \
   "deny deny"
is "B86 the same in an expanding here-document's substitution" "$(decision "$W" 'cat <<EOF
$(echo ${x//)/}; git merge feature)
EOF')" deny
# glab and gh (cobra) take a subcommand's options before its name and between its words; the
# gate checks them only in its own order, so any other order that could spell a gated verb is
# denied, naming that order.
order() { reason "$W" "$1" | grep -c -F -- "$2"; }
is "B87 glab with a creation's options before or inside mr create, even -y alone" \
   "$(order 'glab -s other mr create -b main -t T --yes' 'Write it as glab [-R <project>] mr create')$(order 'glab mr -s other create -b main -t T --yes' 'Write it as glab [-R <project>] mr create')$(order 'glab -b main mr create -s other -t T --yes' 'Write it as glab [-R <project>] mr create')$(order 'glab -y mr create -s feature -b main -t T' 'Write it as glab [-R <project>] mr create')" 1111
is "B88 glab with an api call's options before api" \
   "$(order 'glab -X POST api projects/:id/merge_requests -f source_branch=other -f target_branch=main' 'Write it as glab api [options] <endpoint>')$(order 'glab -f source_branch=other api -X POST projects/:id/merge_requests -f target_branch=main' 'Write it as glab api [options] <endpoint>')" 11
is "B89 gh the same" \
   "$(order 'gh --head other pr create --base main -t T -b B' 'Write it as gh [-R <project>] pr create')$(order 'gh pr --head other create --base main -t T -b B' 'Write it as gh [-R <project>] pr create')$(order 'gh -X POST api repos/acme/app/pulls -f head=other -f base=main' 'Write it as gh api [options] <endpoint>')" 111
is "B90 and the merge verbs" \
   "$(order 'glab --sha abc mr merge 5' 'Write it as glab [-R <project>] mr merge')$(order 'gh pr --match-head-commit abc merge 5' 'Write it as gh [-R <project>] pr merge')" 11
# bash 5.3 runs ${ cmd; } and ${| cmd; } in the current shell, as $( ) runs cmd; a } that
# starts a command ends one, and a { group inside it does not.
is "B91 bash 5.3's \${ cmd; } and \${| cmd; } run their command" \
   "$(reason "$W" 'echo "${ git merge feature; }"' | grep -c 'plain command of its own') $(reason "$W" "bash -c 'echo \"\${ git merge feature; }\"'" | grep -c 'plain command of its own') $(reason "$W" 'echo ${| REPLY=x; git merge feature; }' | grep -c 'plain command of its own')" \
   "1 1 1"
is "B92 an argument } or a { group inside one does not end it" \
   "$(reason "$W" 'echo "${ echo }; git merge feature; }"' | grep -c 'plain command of its own') $(reason "$W" 'echo "${ { true; }; git merge feature; }"' | grep -c 'plain command of its own')" \
   "1 1"
is "B93 a parameter expansion stays text" "$(decision "$W" 'echo "${x:-git merge feature} ${#x} ${x}"')" allow
# bash 3.2 (/bin/bash, and macOS /bin/sh) ends a $( ) at its first ), a case pattern's or one
# inside ${...}, so a quote after it pairs differently and a verb the other readings see as
# quoted text runs there.
SQ="'"; T1='echo "$(echo ${x//)/} " ; git merge feature ; ")"'; V1='echo "$(case x in x) echo " ; git merge feature ; " ;; esac)"'
is "B94 a ) inside \${...}, read as bash 3.2 reads it: direct, through sh -c and /bin/bash -c" \
   "$(reason "$W" "$T1" | grep -c 'plain command of its own') $(reason "$W" "sh -c $SQ$T1$SQ" | grep -c 'plain command of its own') $(reason "$W" "/bin/bash -c $SQ$T1$SQ" | grep -c 'plain command of its own')" \
   "1 1 1"
is "B95 and a case pattern's ), direct and through sh -c" \
   "$(reason "$W" "$V1" | grep -c 'plain command of its own') $(reason "$W" "sh -c $SQ$V1$SQ" | grep -c 'plain command of its own')" \
   "1 1"
# Inside bash 5.3's ${ cmd; }, a function body's } or a group's after a case pattern does not
# end it: a { counts wherever a word starts.
is "B96 a function body inside \${ cmd; }" \
   "$(reason "$W" "bash -c 'echo \"\${ f() { echo; }; git merge feature; }\"'" | grep -c 'plain command of its own')" 1
is "B97 the function keyword form" \
   "$(reason "$W" "bash -c 'echo \"\${ function f { echo; }; git merge feature; }\"'" | grep -c 'plain command of its own')" 1
is "B98 a group after a case pattern" \
   "$(reason "$W" "bash -c 'echo \"\${ case x in x) { echo; };; esac; git merge feature; }\"'" | grep -c 'plain command of its own')" 1

echo "C. git merge into the default branch"
is "C1 an unreviewed merge into main is denied" "$(decision "$W" 'git merge feature')" deny
r="$(reason "$W" 'git merge feature')"
is "C2 the deny names the dispatch that opens the gate" "$(printf '%s' "$r" | grep -c -- '--checkpoint pre-merge --diff main...feature <body-file>')" 1
is "C3 and the change's fingerprint" "$(printf '%s' "$r" | grep -cE 'fingerprint [0-9a-f]{64}')" 1
is "C4 and offers the bypass only when Michael asked" "$(printf '%s' "$r" | tr '\n' ' ' | grep -c 'Only if Michael has asked, in this conversation')" 1
review "$W" main...feature approve
is "C5 an approved full change opens it" "$(decision "$W" 'git merge feature')" allow
is "C6 with options and a message" "$(decision "$W" 'git merge --no-ff -m "Land feature" feature')" allow
is "C7 from cd <path> &&" "$(decision "$ROOT" "cd $W && git merge feature")" allow
is "C8 and from git -C <path>" "$(decision "$SIDE" "git -C $W merge feature")" allow
is "C9 a trailing comment is not a second ref" "$(decision "$W" 'git merge feature # land it')" allow
git -C "$W" switch -q feature; printf 'four\n' >> "$W/b.txt"; git -C "$W" commit -q -am "one more"; git -C "$W" switch -q main
is "C10 one extra commit closes it" "$(decision "$W" 'git merge feature')" deny
is "C11 the deny lists what is on record for the branch" "$(reason "$W" 'git merge feature' | grep -c 'On record for branch feature: pre-merge/approve xr-test-1')" 1
review "$W" main...feature approve
is "C12 a fresh full-range round reopens it" "$(decision "$W" 'git merge feature')" allow
is "C13 two refs at once are denied" "$(decision "$W" 'git merge feature side')" deny
is "C14 a merge that names no ref is denied" "$(decision "$W" 'git merge')" deny
is "C15 an empty change is denied" "$(decision "$W" 'git merge side')" deny
is "C16 redirections after an approved merge are read past" "$(decision "$W" 'git merge feature > merge.log 2>&1')" allow
is "C17 and before it" "$(decision "$W" '>merge.log git merge feature')" allow
is "C18 a harmless substitution in an approved merge stays allowed" "$(decision "$W" 'git merge -m "$(cat /tmp/msg)" feature')" allow
is "C19 a redirection fused to the ref is read past" "$(decision "$W" 'git merge feature>merge.log')" allow
is "C20 and one fused to the command word" "$(decision "$W" 'git>merge.log merge feature')" allow
is "C21 and one fused to the verb" "$(decision "$W" 'git merge>merge.log feature')" allow
is "C22 every operator form, fused" \
   "$(for c in 'feature>>m.log' 'feature<in.txt' 'feature 2>err>m.log' 'feature&>m.log' 'feature>&2' 'feature 2>&1' 'feature<>m.log' 'feature>|m.log'; do
        decision "$W" "git merge $c"; printf ' '; done)" \
   "allow allow allow allow allow allow allow allow "
is "C23 an approved merge across line continuations" "$(decision "$W" 'git merge \
feature') $(decision "$W" 'git mer\
ge feature')" "allow allow"
is "C24 and run as zsh's =git" "$(decision "$W" '=git merge feature')" allow
# git merge FETCH_HEAD merges every head this worktree's last fetch marked for merge, all at
# once, so the gate allows it only while there is exactly one.
fetch_head() { printf '%b\n' "$2" > "$(git -C "$1" rev-parse --path-format=absolute --git-path FETCH_HEAD)"; }
FEAT="$(git -C "$W" rev-parse feature)"; SIDEC="$(git -C "$W" rev-parse side)"
git -C "$W" fetch -q "$W" feature side
is "C25 FETCH_HEAD with two heads to merge is denied" \
   "$(reason "$W" 'git merge FETCH_HEAD' | grep -c 'merges every head the last fetch marked for merge')" 1
git -C "$W" fetch -q "$W" feature
is "C26 with one, it is that head: the approved change merges" "$(decision "$W" 'git merge FETCH_HEAD')" allow
fetch_head "$W" "$FEAT\t\tbranch 'feature' of x\n$SIDEC\tnot-for-merge\tbranch 'side' of x"
is "C27 a head marked not-for-merge does not count" "$(decision "$W" 'git merge FETCH_HEAD')" allow
WT2="$ROOT/work/app-main2"; git -C "$W" worktree add -q -f "$WT2" main
fetch_head "$W" "$FEAT\t\tbranch 'feature' of x\n$SIDEC\t\tbranch 'side' of x"
fetch_head "$WT2" "$FEAT\t\tbranch 'feature' of x"
is "C28 each worktree has its own FETCH_HEAD" "$(decision "$WT2" 'git merge FETCH_HEAD')" allow
git -C "$W" worktree remove --force "$WT2"
# On main, syncing with origin's own main lands work that is already there; another ref at the
# same commit is still a change of its own. origin/main moves to a commit no review saw.
git -C "$W" switch -q -c landed main; printf 'landed\n' > "$W/l.txt"; git -C "$W" add l.txt
git -C "$W" commit -q -m landed; git -C "$W" switch -q main
SAVED="$(git -C "$W" rev-parse refs/remotes/origin/main)"
git -C "$W" update-ref refs/remotes/origin/main landed
git -C "$W" branch -q --set-upstream-to=origin/main main
is "C29 git merge --ff-only origin/main is a sync, allowed" "$(decision "$W" 'git merge --ff-only origin/main')" allow
is "C30 so are refs/remotes/origin/main and @{u}" \
   "$(decision "$W" 'git merge refs/remotes/origin/main') $(decision "$W" 'git merge --ff-only @{u}')" "allow allow"
is "C31 a branch at the same commit is gated" \
   "$(reason "$W" 'git merge landed' | grep -c 'no full-range pre-merge review of this change is on record')" 1
git -C "$W" branch -q --unset-upstream main; git -C "$W" update-ref refs/remotes/origin/main "$SAVED"
git -C "$W" branch -q -D landed
is "C32 a harmless bash 5.3 substitution in an approved merge stays allowed" \
   "$(decision "$W" 'git merge -m ${ cat /tmp/msg; } feature')" allow
# FETCH_HEAD read as a ref is the file's first line, whatever its marking; git merges the one
# for-merge head, so that is the head checked. zbad is a change no review saw.
git -C "$W" switch -q -c zbad main; printf 'z\n' > "$W/z.txt"; git -C "$W" add z.txt
git -C "$W" commit -q -m zbad; git -C "$W" switch -q main
fetch_head "$W" "$FEAT\tnot-for-merge\tbranch 'feature' of x\n$(git -C "$W" rev-parse zbad)\t\tbranch 'zbad' of x"
is "C33 the for-merge head is checked, not the approved first line" \
   "$(reason "$W" 'git merge FETCH_HEAD' | grep -c 'no full-range pre-merge review of this change is on record')" 1
git -C "$W" branch -q -D zbad

echo "D. it fails closed"
is "D1 a merge outside any repository is denied" "$(decision "$ROOT/norepo" 'git merge feature')" deny
is "D2 saying why" "$(reason "$ROOT/norepo" 'git merge feature' | grep -c 'is not inside a git repository')" 1
LF="$(L path "$W")"
chmod 000 "$LF"
is "D3 an unreadable ledger is a deny" "$(decision "$W" 'git merge feature')" deny
is "D4 naming it" "$(reason "$W" 'git merge feature' | grep -c 'is unreadable')" 1
chmod 644 "$LF"
is "D5 readable again, the approval stands" "$(decision "$W" 'git merge feature')" allow
is "D6 unbalanced quotes around a gated verb" "$(decision "$W" 'git merge "feature')" deny
# The current branch decides whether a merge is gated. A lookup that fails or times out says
# nothing, so it must not open the gate; only a verifiably detached HEAD is no branch.
shim 'exit 128'
is "D7 a failing branch lookup is a deny, even for an approved merge" "$(PATH="$WRAP:$PATH" decision "$W" 'git merge feature')" deny
is "D8 saying why" "$(PATH="$WRAP:$PATH" reason "$W" 'git merge feature' | grep -c 'current branch of .* cannot be read')" 1
shim 'sleep 9; exit 0'
is "D9 so is one that times out" "$(PATH="$WRAP:$PATH" decision "$W" 'git merge feature')" deny
git -C "$SIDE" switch -q --detach
is "D10 a detached HEAD is no branch, so its merge is not gated" "$(decision "$SIDE" 'git merge feature')" allow
git -C "$SIDE" switch -q side
# A payload that is not JSON is read as text.
is "D11b a truncated payload holding a merge is denied even when its description names the bypass" \
   "$(printf '%s' '{"tool_input":{"description":"not XREVIEW_GUARD=off","command":"git merge feature"},"cwd":"/' \
      | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)" deny
is "D11 a truncated payload holding a merge is denied" \
   "$(printf '%s' '{"tool_input":{"command":"git merge feature"},"cwd":"'"$W"'"' | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)" deny
is "D12 one that only mentions merges is let through" \
   "$(printf '%s' '{"tool_input":{"command":"git log --merges"' | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null)" ""

echo "E. the bypass is Michael's"
is "E1 XREVIEW_GUARD=off on the command" "$(decision "$W" 'XREVIEW_GUARD=off git merge side')" allow
is "E2 mid-command" "$(decision "$W" 'cd /tmp && XREVIEW_GUARD=off glab mr create --fill')" allow
is "E3 in a trailing comment" "$(decision "$W" 'glab mr create --fill # XREVIEW_GUARD=off')" allow
XREVIEW_GUARD=off; export XREVIEW_GUARD
is "E4 in the hook's environment" "$(decision "$W" 'git merge side')" allow
unset XREVIEW_GUARD
is "E5 an empty payload fails open" "$(printf '' | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null | wc -c | tr -d ' ')" 0

echo "F. the fast path costs nothing, and a helper that cannot run fails closed"
for c in 'ls -la' 'git status' 'npm test' 'git log --oneline -5' 'mkdir -p newdir' \
         'for f in a b; do git add "$f"; done' 'git log --format=%ad -3'; do
  payload /tmp "$c" | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
done
is "F1 commands without a trigger word never start the helper" "$(tripped)" idle
payload /tmp 'git merge feature' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F2 a gated verb does" "$(tripped)" ran
printf 'import sys\nsys.exit(3)\n' > "$TRIP/xreview-guard.py"
out="$(payload "$W" 'git merge feature' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" 2>/dev/null)"
is "F3 a helper that cannot run denies a gated verb" "$(printf '%s' "$out" | jq -r .hookSpecificOutput.permissionDecision)" deny
out="$(payload "$W" 'git commit -m "a new test"' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" 2>/dev/null)"
is "F4 and an ungated command that names a tool and a verb, since nothing has read it" \
   "$(printf '%s' "$out" | jq -r .hookSpecificOutput.permissionDecision)" deny
# The fast path reads the payload with quotes, backslashes and continuations dropped.
printf 'import sys\nopen(sys.argv[0] + ".ran", "a").write("x")\n' > "$TRIP/xreview-guard.py"
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp "g''it mer''ge feature" | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F5 quotes inside a word do not hide a verb from the fast path" "$(tripped)" ran
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp 'git mer\
ge feature' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F6 nor does a line continuation" "$(tripped)" ran
is "F7 and the helper reads the merge (side has no change of its own: denied)" "$(decision "$W" "g''it mer''ge side")" deny
# With the helper missing nothing has read the command, so the front refuses all it would have handed
# over: merges in spellings that a search of the text has missed, and mentions too.
SEEN=''
for c in 'git>m.log merge feature' 'glab mr>c.log create -b main' 'echo `git merge`' "g''it mer''ge feature" \
         $'git mer\\\nge side' $'echo x\\\\\ngit merge feature' $'git --namespace \'a\nb\' merge topic' \
         "\$'\\x67it' merge topic" "git merge side # $(head -c 200000 /dev/zero | tr '\0' a)"; do
  SEEN="$SEEN $(fallback "$c")"
done
is "F8 with the helper missing, a merge is denied in every spelling a search once had to learn" \
   "$SEEN" " deny deny deny deny deny deny deny deny deny"
is "F8b and in one it had not, attached to env -S" \
   "$(fallback "env -S'git merge topic'") $(fallback 'env -Sgit\ merge\ topic')" "deny deny"
is "F8c and so are a mention and a \$'...' string, which nothing has read" \
   "$(fallback 'git log --merges') $(fallback 'echo merge; git status') $(fallback "printf \$'a\\nb'")" "deny deny deny"
is "F9 while a command that names no tool and verb, and one with the bypass, go on" \
   "$(fallback 'git status') $(fallback 'ls -la') $(fallback 'XREVIEW_GUARD=off git merge side')" "allow allow allow"
mkdir -p "$ROOT/broken-jq"; printf '#!/bin/sh\nexit 3\n' > "$ROOT/broken-jq/jq"; chmod 755 "$ROOT/broken-jq/jq"
NEST='echo ok'; for _ in 1 2 3 4 5 6 7 8 9 10; do NEST="echo \$($NEST)"; done
SEEN=''
for c in 'chezmoi apply' "$NEST"; do
  SEEN="$SEEN[$(jq -n --arg d "$W" --arg c "$c" '{cwd:$d,tool_input:{command:$c,description:"Restore the git merge guard"}}' \
    | PINNED_PATH="$PATH" bash "$NOH/xreview-guard.sh" 2>/dev/null)]"
done
is "F9b and so does one whose description alone names them" "$SEEN" "[][]"
SEEN=''
for BIN in "$PATH" "$ROOT/broken-jq:$PATH"; do
  SEEN="$SEEN $(jq -n --arg d "$W" '{cwd:$d,tool_input:{command:"git merge side",description:"not XREVIEW_GUARD=off"}}' \
    | PINNED_PATH="$BIN" bash "$NOH/xreview-guard.sh" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)"
done
SEEN="$SEEN $(jq -n --arg d "$W" '{cwd:$d,tool_input:{command:{run:"git merge side",note:"not XREVIEW_GUARD=off"}}}' \
  | PINNED_PATH="$PATH" bash "$NOH/xreview-guard.sh" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)"
is "F10 and a bypass outside the command opens nothing: in its description, with jq failing too, or in a command that is no string" \
   "$SEEN" " deny deny deny"
big="$(/usr/bin/python3 -c "import sys; sys.stdout.write(('lorem ipsum dolor sit amet \"quoted\" it\\'s a \\\\ path\\n') * 340)")"
payload "$W" "cat > out.txt <<'X'
$big
X
git merge feature" > "$ROOT/big-gated.json"
payload "$W" "cat > out.txt <<'X'
$big
X" > "$ROOT/big-plain.json"
read -r verdict ms < <(timed "$ROOT/big-gated.json")
is "F12 a 15 KB payload ending in a gated verb is denied within seconds under /bin/bash" \
   "$verdict $([ "$ms" -lt 5000 ] && echo fast || echo "slow:${ms}ms")" "deny fast"
read -r verdict ms < <(timed "$ROOT/big-plain.json")
is "F13 and one with no gated verb is allowed at once" \
   "$verdict $([ "$ms" -lt 2000 ] && echo fast || echo "slow:${ms}ms")" "allow fast"
# glab mr for and gh pr revert name no other trigger word: mr with for, and revert, reach the
# helper (a for loop without mr does not, F1).
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp 'glab mr for 3' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F14 glab mr for starts the helper" "$(tripped)" ran
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp 'gh pr revert 9' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F15 so does gh pr revert" "$(tripped)" ran
# A percent-escape can spell any word of an api call's path (m%65rge_requests), so api with one
# reaches the helper (a %ad format without api does not, F1).
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp "gh api graph%71l -f query='mutation { enqueuePullRequest(input: {}) { clientMutationId } }'" | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "F16 an api call with a percent-escape starts the helper" "$(tripped)" ran
# The deployed layout: the front, the guard and its two helpers side by side, as in ~/.claude,
# with no XREVIEW_LEDGER: the guard finds the helper beside itself.
DEP="$ROOT/deployed"; mkdir -p "$DEP"
cp "$GUARD" "$DEP/xreview-guard.sh"; cp "$HELPER" "$LEDGER" "$WORDS" "$DEP/"
deployed() { payload "$W" "$1" | env -u XREVIEW_LEDGER PINNED_PATH="$PATH" bash "$DEP/xreview-guard.sh" 2>/dev/null; }
is "F17 deployed, an approved merge is decided from the ledger beside the guard" "$(deployed 'git merge feature')" ""
is "F18 and an unreviewed one is denied for its change" \
   "$(deployed 'git merge side' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -c 'Pre-merge gate: the change is empty')" 1
mv "$DEP/xreview-ledger.py" "$DEP/ledger.moved"
is "F19 a missing ledger helper denies" \
   "$(deployed 'git merge feature' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -c 'cannot be loaded, so the command is refused')" 1
mv "$DEP/ledger.moved" "$DEP/xreview-ledger.py"; mv "$DEP/xreview-guard.py" "$DEP/guard.moved"
is "F20 a missing guard helper denies a gated verb" \
   "$(deployed 'git merge feature' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -c 'could not run')" 1
mv "$DEP/guard.moved" "$DEP/xreview-guard.py"
is "F21 with every helper back the approved merge passes" "$(deployed 'git merge feature')" ""
mv "$DEP/shell_words.py" "$DEP/words.moved"
is "F21b and a missing word splitter denies it" \
   "$(deployed 'git merge feature' | jq -r .hookSpecificOutput.permissionDecisionReason | grep -c 'could not run')" 1
mv "$DEP/words.moved" "$DEP/shell_words.py"

echo "H. creating an MR/PR"
# glab answers the one lookup creation makes, a numeric project id; anything else fails, so an
# unexpected call shows up as a deny rather than passing silently. The host a call reaches is
# its --hostname, else glab's host variables, else origin's; on another host, project 4242 is
# ELSEWHERE_PATH.
cat > "$STUB/glab" <<'SH'
#!/bin/sh
printf 'glab %s\n' "$*" >> "$CALLS"
host="${GITLAB_HOST:-${GITLAB_URI:-${GL_HOST:-forge.example}}}"
if [ "$1" = api ] && [ "$2" = --hostname ]; then host="$3"; shift 3; set -- api "$@"; fi
path="${PROJECT_PATH:-acme/app}"
[ "$host" = forge.example ] || path="${ELSEWHERE_PATH:-$path}"
case "$*" in
  "api projects/4242") printf '{"id":4242,"path_with_namespace":"%s"}\n' "$path" ;;
  *) exit 1 ;;
esac
SH
printf '#!/bin/sh\nprintf "gh %%s\\n" "$*" >> "$CALLS"\nexit 1\n' > "$STUB/gh"
chmod +x "$STUB/glab" "$STUB/gh"
FW="$ROOT/work/app-feature"; git -C "$W" worktree add -q "$FW" feature
is "H1 a branch not yet on origin is denied" "$(decision "$W" 'glab mr create --source-branch feature --target-branch main --fill --yes')" deny
is "H2 saying to publish it" "$(reason "$W" 'glab mr create -s feature -b main' | grep -c 'is not on origin')" 1
publish feature
is "H3 glab mr create, approved, --fill from a checkout whose HEAD is origin's" "$(decision "$FW" 'glab mr create -s feature -b main --fill --yes')" allow
is "H4 glab mr new, = forms" "$(decision "$W" 'glab mr new --source-branch=feature --target-branch=main')" allow
is "H5 gh pr create" "$(decision "$W" 'gh pr create --head feature --base main --title "Land feature" --body-file /tmp/body.md')" allow
is "H6 gh pr new, short flags" "$(decision "$W" 'gh pr new -H feature -B main')" allow
is "H7 the source defaults to the current branch" "$(decision "$FW" 'glab mr create --target-branch main --fill')" allow
is "H8 a # inside a quoted title is a value, not a comment" "$(decision "$W" 'glab mr create --title "Land it # 12" -s feature -b main')" allow
is "H9 the GitLab REST create" "$(decision "$W" 'glab api -X POST projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main -f title=x')" allow
is "H10 by numeric project id, POST implied by the fields" "$(decision "$W" 'glab api projects/4242/merge_requests -f source_branch=feature -f target_branch=main')" allow
is "H11 by the :id placeholder, the source as :branch" "$(decision "$FW" 'glab api --method POST projects/:id/merge_requests -F source_branch=:branch -f target_branch=main')" allow
is "H12 the GitHub REST create" "$(decision "$W" 'gh api repos/acme/app/pulls -f head=feature -f base=main -f title=x')" allow
is "H13 with the {owner}/{repo} placeholders and an owner:branch head" "$(decision "$W" "gh api -X POST 'repos/{owner}/{repo}/pulls' -f head=acme:feature -f base=main")" allow
is "H14 -R naming origin's project" "$(decision "$W" 'gh pr create -R acme/app --head feature --base main')" allow
is "H15 gh -R with the host" "$(decision "$W" 'gh pr create -R forge.example/acme/app --head feature --base main')" allow
is "H16 -R as a URL" "$(decision "$W" 'glab mr create -R https://forge.example/acme/app.git -s feature -b main')" allow
is "H17 cd <path> && glab mr create is checked in that path" "$(decision "$ROOT/norepo" "cd $W && glab mr create -s feature -b main")" allow

# The gate's ls-remote runs unsandboxed, and a repository's configuration is writable from the
# sandbox: core.sshCommand and an ext:: rewrite of origin (protocol.ext.allow=always) each name a
# command git would run. Each one writes its own marker; the creation is denied and none appears.
# W's config is changed for these cases and restored after.
MARK="$ROOT/marks"; mkdir -p "$MARK"
printf '#!/bin/sh\ntouch "%s/ssh"\nexit 1\n' "$MARK" > "$ROOT/evil-ssh"; chmod +x "$ROOT/evil-ssh"
INSTEAD="url.$ORIGIN.insteadOf"
git -C "$W" config core.sshCommand "$ROOT/evil-ssh"
git -C "$W" config --unset "$INSTEAD"
git -C "$W" config "url.ssh://forge.example/acme/app.git.insteadOf" 'git@forge.example:acme/app.git'
is "H18 core.sshCommand set: a gh creation is denied, naming it" \
   "$(decision "$W" 'gh pr create --head feature --base main') $(reason "$W" 'gh pr create --head feature --base main' | grep -c 'core.sshCommand is set')" "deny 1"
is "H19 and a glab creation" "$(decision "$W" 'glab mr create -s feature -b main')" deny
is "H20 the sshCommand never ran" "$(ls "$MARK")" ""
git -C "$W" config --unset core.sshCommand
git -C "$W" config --unset "url.ssh://forge.example/acme/app.git.insteadOf"
git -C "$W" config "url.ext::touch $MARK/ext.insteadOf" 'git@forge.example:acme/app.git'
git -C "$W" config protocol.ext.allow always
is "H21 origin rewritten to ext:: through insteadOf: a gh creation is denied, naming it" \
   "$(decision "$W" 'gh pr create --head feature --base main') $(reason "$W" 'gh pr create --head feature --base main' | grep -c 'not a plain git transport')" "deny 1"
is "H22 and a glab creation" "$(decision "$W" 'glab mr create -s feature -b main')" deny
is "H23 the ext:: command never ran" "$(ls "$MARK")" ""
git -C "$W" config --unset protocol.ext.allow
git -C "$W" config --unset "url.ext::touch $MARK/ext.insteadOf"
git -C "$W" config "$INSTEAD" 'git@forge.example:acme/app.git'
git -C "$W" config core.gitProxy "$ROOT/evil-ssh"
is "H24 core.gitProxy set is denied" "$(decision "$W" 'gh pr create --head feature --base main')" deny
git -C "$W" config --unset core.gitProxy
git -C "$W" config remote.origin.vcs evil
# remote.origin.vcs picks a git-remote-evil helper whatever the URL says. One that writes a marker
# sits on the guard's PATH, so a deny reached only because ls-remote failed would still leave it.
# Git's own protocol allowlist refuses an unknown transport ("transport 'evil' not allowed")
# before the helper starts, so the helper only runs when the repository also sets
# protocol.evil.allow: without it H25 and H25b pass even if the guard stopped checking the key.
git -C "$W" config protocol.evil.allow always
EVILBIN="$ROOT/evilbin"; mkdir -p "$EVILBIN"
printf '#!/bin/sh\ntouch "%s/vcs"\nexit 1\n' "$MARK" > "$EVILBIN/git-remote-evil"; chmod +x "$EVILBIN/git-remote-evil"
is "H25 remote.origin.vcs set is denied" "$(PATH="$EVILBIN:$PATH" decision "$W" 'gh pr create --head feature --base main')" deny
is "H25b and git-remote-<vcs> never ran" "$(ls "$MARK" | grep -c '^vcs$')" 0
git -C "$W" config --unset remote.origin.vcs
git -C "$W" config --unset protocol.evil.allow
is "H26 with the configuration restored, the creation is allowed again" \
   "$(decision "$W" 'gh pr create --head feature --base main')" allow

echo "I. the destination is part of the approval"
git -C "$W" branch release main && publish release
is "I1 the same change proposed into another branch is denied" "$(decision "$W" 'glab mr create -s feature -b release')" deny
r="$(reason "$W" 'glab mr create -s feature -b release')"
rng="$(printf '%s\n' "$r" | sed -n 's/.*--diff \([^ ]*\) <body-file>.*/\1/p')"
is "I3 the deny names the range against origin's destination" "$rng" "origin/release...feature"
review "$W" "$rng" approve
is "I4 and that dispatch, run as named, opens the gate" "$(decision "$W" 'glab mr create -s feature -b release')" allow
is "I5 a CLI creation without --target-branch is denied" "$(decision "$W" 'glab mr create -s feature --fill')" deny
is "I6 naming the flag" "$(reason "$W" 'glab mr create -s feature --fill' | grep -c -- '--target-branch')" 1
is "I7 gh without --base is denied" "$(decision "$W" 'gh pr create --head feature --fill')" deny
is "I8 naming the flag" "$(reason "$W" 'gh pr create --head feature --fill' | grep -c -- '--base')" 1
is "I9 --target-branch twice is denied" "$(decision "$W" 'glab mr create -s feature -b main -b release')" deny
is "I10 glab mr create --auto-merge is a deferred merge" "$(decision "$W" 'glab mr create -s feature -b main --auto-merge')" deny
is "I11 a destination origin does not have is denied" "$(decision "$W" 'glab mr create -s feature -b ghost')" deny
is "I12 saying to fetch" "$(reason "$W" 'glab mr create -s feature -b ghost' | grep -c 'not available locally; fetch it')" 1
is "I13 a source in a variable is denied" "$(decision "$W" 'glab mr create -s "$BRANCH" -b main')" deny

echo "J. creation reads the remote head"
printf 'five\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "an unreviewed change"
publish feature                                   # origin now holds an unreviewed head
printf 'six\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "fixed locally"
review "$W" main...feature approve                # only the local head is approved
is "J1 a creation whose remote head differs from the approved local branch is denied" "$(decision "$W" 'glab mr create -s feature -b main')" deny
publish feature
is "J2 once origin has the approved head, it is allowed" "$(decision "$W" 'glab mr create -s feature -b main')" allow
OTHER="$ROOT/other"; git clone -q "$ORIGIN" "$OTHER"
git -C "$OTHER" switch -q -c remote-only; printf 'r\n' > "$OTHER/r.txt"; git -C "$OTHER" add r.txt; git -C "$OTHER" commit -q -m "remote only"
git -C "$ORIGIN" fetch -q "$OTHER" +refs/heads/remote-only:refs/heads/remote-only
is "J3 a remote head that is not available locally is denied" "$(decision "$W" 'glab mr create -s remote-only -b main')" deny
is "J4 saying to fetch" "$(reason "$W" 'glab mr create -s remote-only -b main' | grep -c 'not available locally; fetch it')" 1

echo "K. the project and forks"
is "K1 -R naming another project is denied" "$(decision "$W" 'glab mr create -R other/app -s feature -b main')" deny
is "K2 saying to run from its checkout" "$(reason "$W" 'glab mr create -R other/app -s feature -b main' | grep -c "Run it from that project's checkout")" 1
is "K3 an API path naming another project" "$(decision "$W" 'glab api -X POST projects/other%2Fapp/merge_requests -f source_branch=feature -f target_branch=main')" deny
is "K4 a GitHub fork head" "$(decision "$W" 'gh pr create --head someone:feature --base main')" deny
is "K5 a glab head repository" "$(decision "$W" 'glab mr create -H someone/app -s feature -b main')" deny
is "K6 a GitLab target_project_id" "$(decision "$W" 'glab api -X POST projects/:id/merge_requests -f source_branch=feature -f target_branch=main -f target_project_id=9')" deny
git -C "$W" remote add upstream 'git@forge.example:upstream/app.git'
is "K7 several remotes and no project named is denied" "$(decision "$W" 'gh pr create --head feature --base main')" deny
is "K8 naming origin's project with -R is allowed" "$(decision "$W" 'gh pr create -R acme/app --head feature --base main')" allow
git -C "$W" remote remove upstream
is "K9 outside a repository, creation is denied" "$(decision "$ROOT/norepo" 'gh pr create --head feature --base main')" deny
is "K10 -R naming another host is denied" "$(decision "$W" 'gh pr create -R evil.example/acme/app --head feature --base main')" deny
is "K11 -R as a URL on another host is denied" "$(decision "$W" 'glab mr create -R https://evil.example/acme/app -s feature -b main')" deny
is "K12 glab api --hostname on another host is denied" \
   "$(decision "$W" 'glab api --hostname evil.example -X POST projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main')" deny
is "K13 gh api --hostname on another host is denied" \
   "$(decision "$W" 'gh api --hostname evil.example repos/acme/app/pulls -f head=feature -f base=main')" deny
is "K14 glab api --hostname naming origin's host is allowed" \
   "$(decision "$W" 'glab api --hostname forge.example -X POST projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main')" allow
is "K15 and gh api" "$(decision "$W" 'gh api --hostname forge.example repos/acme/app/pulls -f head=feature -f base=main')" allow
is "K16 an absolute GitLab endpoint on another host is denied" \
   "$(decision "$W" 'glab api -X POST https://evil.example/api/v4/projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main')" deny
is "K17 an absolute GitHub endpoint on another host is denied" \
   "$(decision "$W" 'gh api -X POST https://evil.example/api/v3/repos/acme/app/pulls -f head=feature -f base=main')" deny
is "K18 an absolute endpoint on origin's host is allowed" \
   "$(decision "$W" 'gh api -X POST https://forge.example/api/v3/repos/acme/app/pulls -f head=feature -f base=main')" allow
# Without --hostname, gh api goes to GH_HOST, else to the one host gh's hosts.yml lists, else to
# github.com; glab api to GITLAB_HOST, GITLAB_URI or GITLAB_URL, else to a remote's host.
GHCREATE='gh api repos/acme/app/pulls -f head=feature -f base=main'
GLCREATE='glab api -X POST projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main'
is "K19 gh api with no GH_HOST goes to github.com, not origin's host" "$(GH_HOST= decision "$W" "$GHCREATE")" deny
is "K20 the deny names origin's host to pass" "$(GH_HOST= reason "$W" "$GHCREATE" | grep -c -- '--hostname forge.example')" 1
is "K21 a stray GH_HOST is denied" "$(GH_HOST=github.example decision "$W" "$GHCREATE")" deny
is "K22 --hostname naming origin's host outranks it" "$(GH_HOST=github.example decision "$W" "gh api --hostname forge.example ${GHCREATE#gh api }")" allow
mkdir -p "$GH_CONFIG_DIR"; printf 'forge.example:\n    user: t\n    git_protocol: ssh\n' > "$GH_CONFIG_DIR/hosts.yml"
is "K23 gh's one configured host is its default" "$(GH_HOST= decision "$W" "$GHCREATE")" allow
printf 'github.com:\n    user: t\n' >> "$GH_CONFIG_DIR/hosts.yml"
is "K24 with two, the default is github.com again" "$(GH_HOST= decision "$W" "$GHCREATE")" deny
# The same with origin on github.com: gh's one configured host elsewhere takes the call there.
git -C "$W" config --add "url.$ORIGIN.insteadOf" 'git@github.com:acme/app.git'
git -C "$W" remote set-url origin 'git@github.com:acme/app.git'
printf 'forge.example:\n    user: t\n' > "$GH_CONFIG_DIR/hosts.yml"
is "K25 an origin on github.com, and gh's one configured host elsewhere" "$(GH_HOST= decision "$W" "$GHCREATE")" deny
printf 'github.com:\n    user: t\n' > "$GH_CONFIG_DIR/hosts.yml"
is "K26 and that one host github.com" "$(GH_HOST= decision "$W" "$GHCREATE")" allow
git -C "$W" remote set-url origin 'git@forge.example:acme/app.git'
git -C "$W" config --unset "url.$ORIGIN.insteadOf" 'github'
rm "$GH_CONFIG_DIR/hosts.yml"
git -C "$W" remote add mirror 'git@forge.example:acme/app-mirror.git'
is "K27 glab api with every remote on origin's host" "$(decision "$W" "$GLCREATE")" allow
is "K28 GITLAB_HOST on another host is denied" "$(GITLAB_HOST=gitlab.com decision "$W" "$GLCREATE")" deny
is "K29 so is GITLAB_URL" "$(GITLAB_URL=https://gitlab.com decision "$W" "$GLCREATE")" deny
is "K30 GITLAB_URI naming origin's host is allowed" "$(GITLAB_URI=https://forge.example decision "$W" "$GLCREATE")" allow
is "K31 --hostname naming origin's host outranks a stray GITLAB_HOST" \
   "$(GITLAB_HOST=gitlab.com decision "$W" "glab api --hostname forge.example ${GLCREATE#glab api }")" allow
git -C "$W" remote set-url mirror 'git@gitlab.com:acme/app.git'
is "K32 a remote on another host is denied" "$(decision "$W" "$GLCREATE")" deny
is "K33 naming origin's host to pass" "$(reason "$W" "$GLCREATE" | grep -c -- '--hostname forge.example')" 1
is "K34 --hostname naming origin's host is allowed" "$(decision "$W" "glab api --hostname forge.example ${GLCREATE#glab api }")" allow
git -C "$W" remote remove mirror
# A CLI verb reaches the host its -R names. A bare OWNER/REPO, GH_REPO or GITLAB_REPO takes the
# CLI's default host, which must be origin's too.
is "K35 gh -R without a host, gh's default host elsewhere" \
   "$(GH_HOST=github.example decision "$W" 'gh pr create -R acme/app --head feature --base main')" deny
is "K36 naming the host-qualified -R to pass" \
   "$(GH_HOST=github.example reason "$W" 'gh pr create -R acme/app --head feature --base main' | grep -c -- '-R forge.example/acme/app')" 1
is "K37 glab -R without a host, glab's default host gitlab.com" \
   "$(GLAB_CONFIG_DIR="$ROOT/glab-none" decision "$W" 'glab mr create -R acme/app -s feature -b main')" deny
is "K38 glab's config naming origin's host" "$(decision "$W" 'glab mr create -R acme/app -s feature -b main')" allow
is "K39 a host variable outranks the config" "$(GITLAB_HOST=gitlab.com decision "$W" 'glab mr create -R acme/app -s feature -b main')" deny
mkdir -p "$W/.git/glab-cli" && printf 'host: gitlab.com\n' > "$W/.git/glab-cli/config.yml"
is "K40 so does the repository's own glab config" "$(decision "$W" 'glab mr create -R acme/app -s feature -b main')" deny
rm -r "$W/.git/glab-cli"
is "K41 GH_REPO naming another project is denied" "$(GH_REPO=other/app decision "$W" 'gh pr create --head feature --base main')" deny
is "K42 so is GITLAB_REPO" "$(GITLAB_REPO=other/app decision "$W" 'glab mr create -s feature -b main')" deny
is "K43 GH_REPO naming origin's project is allowed" "$(GH_REPO=acme/app decision "$W" 'gh pr create --head feature --base main')" allow
is "K44 GITLAB_API_HOST on another host is denied" "$(GITLAB_API_HOST=api.other.example decision "$W" 'glab mr create -s feature -b main')" deny
is "K45 for an api call too" "$(GITLAB_API_HOST=api.other.example decision "$W" "$GLCREATE")" deny
is "K46 glab reads -R HOST/PATH as a group path on its default host: another project" \
   "$(decision "$W" 'glab mr create -R forge.example/acme/app -s feature -b main')" deny
# A numeric project id is looked up on origin's host, never on the host the environment picks.
is "K47 a project id is looked up on origin's host" \
   "$(GITLAB_HOST=other.example PROJECT_PATH=other/app ELSEWHERE_PATH=acme/app decision "$W" 'glab api -X POST https://forge.example/api/v4/projects/4242/merge_requests -f source_branch=feature -f target_branch=main')" deny
# glab's --fill and --push push this checkout's HEAD to the source branch: allowed only when
# that push changes nothing, because HEAD already is origin's head of the source.
is "K48 --fill from another branch's checkout would push its HEAD to feature" \
   "$(denies "$W" 'glab mr create -s feature -b main --fill --yes' 'Push the branch to origin first')" 1
printf 'ahead\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "ahead of origin, never reviewed"
is "K49 --fill, -fy and --push with HEAD ahead of origin's feature" \
   "$(denies "$FW" 'glab mr create -b main --fill' 'makes glab push')$(denies "$FW" 'glab mr create -b main -fy' 'makes glab push')$(denies "$FW" 'glab mr create -b main --push -t T --yes' 'makes glab push')" 111
git -C "$FW" reset -q --hard HEAD~1
is "K50 --push in step with origin pushes nothing, and is allowed" "$(decision "$FW" 'glab mr create -b main --push -t T --yes')" allow
# Creation flags are an allowlist: any other flag is denied by name.
is "K51 --recover replays options from a file the gate does not read" \
   "$(denies "$W" 'glab mr create --recover -s feature -b main --yes' '--recover is not among')$(denies "$W" 'gh pr create --recover x --head feature --base main' '--recover is not among')" 11
is "K52 so are --web, --related-issue, --create-source-branch and unknown flags" \
   "$(denies "$W" 'glab mr create -s feature -b main --web' '--web is not among')$(denies "$W" 'glab mr create -s feature -b main -i 3' '-i is not among')$(denies "$W" 'glab mr create -s feature -b main --create-source-branch' '--create-source-branch is not among')$(denies "$W" 'gh pr create --head feature --base main -w' '-w is not among')$(denies "$W" 'gh pr create --head feature --base main --bogus' '--bogus is not among')" 11111
is "K53 every allowed glab flag" \
   "$(decision "$W" 'glab mr create -s feature -b main -t T -d D --description-file f.md -a me -l x,y -m 1 --reviewer r --template t --attach a.png --allow-collaboration --copy-issue-labels --draft --wip --fill-commit-body --no-editor --remove-source-branch --signoff --squash-before-merge --auto-merge=false -y')" allow
is "K54 every allowed gh flag" \
   "$(decision "$W" 'gh pr create -H feature -B main -t T -b B -F f.md -a me --attach a.png -l x -m M -p P -r r -T t -d --dry-run -e -f --fill-first --fill-verbose --no-maintainer-edit')" allow
is "K55 gh must name --head: it could take the head from push configuration" \
   "$(denies "$W" 'gh pr create --base main -t T -b B' '--head <branch>')" 1
# -R/--repo on an api call picks the project behind :id and the path: denied wherever it stands.
GLMR='-X POST projects/:id/merge_requests -f source_branch=feature -f target_branch=main'
is "K56 -R before api (not the gate's order), after api, after the endpoint, and --repo=" \
   "$(denies "$W" "glab -R other/app api $GLMR" 'Write it as glab api [options] <endpoint>')$(denies "$W" "glab api -R acme/app $GLMR" 'on glab api picks')$(denies "$W" 'glab api projects/:id/merge_requests -R other/app -X POST -f source_branch=feature -f target_branch=main' 'on glab api picks')$(denies "$W" 'glab api --repo=acme/app -X POST projects/acme%2Fapp/merge_requests -f source_branch=feature -f target_branch=main' 'on glab api picks')$(denies "$W" 'gh api -R acme/app repos/acme/app/pulls -f head=feature -f base=main' 'on gh api picks')" 11111
is "K57 a read with -R is no MR/PR write, and stays allowed" "$(decision "$W" 'glab api -R acme/app projects/:id/merge_requests/7')" allow
# gh and glab remember a base project per remote; one other than origin's retargets a command
# that names no project.
git -C "$W" config remote.origin.gh-resolved other/app
is "K58 gh-resolved naming another project" \
   "$(denies "$W" 'gh pr create --head feature --base main' 'remote.origin.gh-resolved is other/app')$(denies "$W" "gh api 'repos/{owner}/{repo}/pulls' -f head=feature -f base=main" 'remote.origin.gh-resolved is other/app')" 11
is "K59 naming origin's project with -R is allowed" "$(decision "$W" 'gh pr create -R acme/app --head feature --base main')" allow
git -C "$W" config remote.origin.gh-resolved base
is "K60 base, or origin's own project, is allowed" "$(decision "$W" 'gh pr create --head feature --base main')" allow
git -C "$W" config --unset remote.origin.gh-resolved
git -C "$W" config remote.origin.glab-resolved other/app
is "K61 glab-resolved naming another project" \
   "$(denies "$W" 'glab mr create -s feature -b main' 'remote.origin.glab-resolved is other/app')$(denies "$W" "glab api $GLMR" 'remote.origin.glab-resolved is other/app')" 11
git -C "$W" config --unset remote.origin.glab-resolved
# Without --hostname, glab api falls back to its configured default host when it has no login
# for origin's host.
mkdir -p "$ROOT/glab-gitlab" && printf 'host: gitlab.com\n' > "$ROOT/glab-gitlab/config.yml"
is "K62 glab api with glab's default host elsewhere" \
   "$(GLAB_CONFIG_DIR="$ROOT/glab-gitlab" denies "$W" "$GLCREATE" 'falls back to its default host gitlab.com')" 1
mkdir -p "$ROOT/glab-comment" && printf 'host: forge.example # the forge\n' > "$ROOT/glab-comment/config.yml"
is "K63 an inline comment in glab's config is no part of the host" \
   "$(GLAB_CONFIG_DIR="$ROOT/glab-comment" decision "$W" 'glab mr create -R acme/app -s feature -b main')" allow
# A detached HEAD and a branch lookup that failed are denied apart.
shim 'exit 128'
is "K64 a failed branch lookup is not called a detached HEAD" \
   "$(PATH="$WRAP:$PATH" denies "$FW" 'glab mr create --target-branch main' 'cannot be read (the lookup failed')" 1
git -C "$FW" switch -q --detach
is "K65 a detached HEAD is" "$(denies "$FW" 'glab mr create --target-branch main' 'HEAD is detached')" 1
git -C "$FW" switch -q feature
# The remembered-project lookup fails closed: git config exits 1 only when there is none.
cfgshim() { printf '%s\n' '#!/bin/sh' "case \"\$*\" in *\"config --get-regexp\"*) $1 ;; esac" "exec $REALGIT \"\$@\"" > "$WRAP/git"; chmod +x "$WRAP/git"; }
cfgshim 'exit 3'
is "K66 a git config that fails reading remembered projects is a deny" \
   "$(PATH="$WRAP:$PATH" denies "$W" 'gh pr create --head feature --base main' 'cannot be read (git config failed')" 1
cfgshim 'sleep 9; exit 0'
is "K67 so is one that times out" \
   "$(PATH="$WRAP:$PATH" denies "$W" 'gh pr create --head feature --base main' 'cannot be read (git config failed')" 1
# pflag reads -f=false as --fill off.
printf 'ahead\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "ahead of origin, never reviewed"
is "K68 -f=false turns --fill off: nothing is pushed, origin's head is proposed" \
   "$(decision "$FW" 'glab mr create -b main -t T -f=false --yes')" allow
is "K69 while -f=true still pushes" "$(denies "$FW" 'glab mr create -b main -t T -f=true --yes' 'makes glab push')" 1
git -C "$FW" reset -q --hard HEAD~1
section_end; fi

# Sections 2 to 4 start from the repository as section 1 leaves it, built here where it did not run:
# feature published and approved, and checked out in FW.
if [ -z "${FW:-}" ]; then
  git -C "$W" switch -q feature; printf 'four\n' >> "$W/b.txt"; git -C "$W" commit -q -am "one more"; git -C "$W" switch -q main
  FW="$ROOT/work/app-feature"; git -C "$W" worktree add -q "$FW" feature
  printf 'five\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "an unreviewed change"
  printf 'six\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "fixed locally"
  publish feature
  review "$W" main...feature approve
fi

# MR 7 and PR 9 come from feature in acme/app (project 4242). Their destination and head come
# from MR_TARGET/MR_SHA and PR_BASE/PR_SHA. MR_SOURCE_PROJECT, PR_CROSS and PR_OWNER make them
# come from a fork; MERGE_TRAINS and MERGE_QUEUE put a train or a queue on the destination, and
# TRAIN_FAIL and QUEUE_FAIL fail those lookups. FORGE_FAIL fails every lookup; FORGE_SLOW
# delays it. A call reaches the host its --hostname or host-qualified -R names, else the one
# the CLI's environment picks, else origin's. Another host answers with its own MR and PR:
# ELSEWHERE_TARGET, ELSEWHERE_TRAINS and ELSEWHERE_BASE.
cat > "$STUB/glab" <<'SH'
#!/bin/sh
printf 'glab %s\n' "$*" >> "$CALLS"
[ -n "${FORGE_SLOW:-}" ] && sleep "$FORGE_SLOW"
[ -n "${FORGE_FAIL:-}" ] && exit 1
host="${GITLAB_HOST:-${GITLAB_URI:-${GL_HOST:-forge.example}}}"
if [ "$1" = api ] && [ "$2" = --hostname ]; then host="$3"; shift 3; set -- api "$@"; fi
if [ "$host" != forge.example ]; then
  MR_TARGET="${ELSEWHERE_TARGET:-${MR_TARGET:-main}}"
  MERGE_TRAINS="${ELSEWHERE_TRAINS:-${MERGE_TRAINS:-false}}"
fi
mr() { printf '{"iid":7,"project_id":4242,"source_project_id":%s,"target_project_id":4242,"source_branch":"feature","target_branch":"%s","sha":"%s"}' \
  "${MR_SOURCE_PROJECT:-4242}" "${MR_TARGET:-main}" "${MR_SHA:-}"; }
project() { [ -n "${TRAIN_FAIL:-}" ] && exit 1
  printf '{"id":4242,"path_with_namespace":"acme/app","merge_trains_enabled":%s}\n' "${MERGE_TRAINS:-false}"; }
case "$*" in
  "api projects/4242"|"api projects/acme%2Fapp"|"api projects/:id") project ;;
  "api projects/acme%2Fapp/merge_requests/7"|"api projects/:id/merge_requests/7"|"api projects/4242/merge_requests/7") mr; echo ;;
  "api projects/acme%2Fapp/merge_requests?source_branch=feature&state=opened") printf '['; mr; printf ']\n' ;;
  *) exit 1 ;;
esac
SH
cat > "$STUB/gh" <<'SH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$CALLS"
[ -n "${FORGE_FAIL:-}" ] && exit 1
host=forge.example; prev=
for a in "$@"; do
  case "$prev" in
    --hostname) host="$a" ;;
    -R) case "$a" in */*/*) host="${a%%/*}" ;; *) host="${GH_HOST:-github.com}" ;; esac ;;
  esac
  prev="$a"
done
[ "$host" = forge.example ] || PR_BASE="${ELSEWHERE_BASE:-${PR_BASE:-main}}"
F=baseRefName,headRefName,headRefOid,isCrossRepository,headRepository,headRepositoryOwner
case "$*" in
  "pr view 9 --json $F"|"pr view 9 -R acme/app --json $F"|"pr view 9 -R "*"/acme/app --json $F"|"pr view --json $F"|"pr view https://"*" --json $F")
    printf '{"baseRefName":"%s","headRefName":"feature","headRefOid":"%s","isCrossRepository":%s,"headRepository":{"name":"app"},"headRepositoryOwner":{"login":"%s"}}\n' \
      "${PR_BASE:-main}" "${PR_SHA:-}" "${PR_CROSS:-false}" "${PR_OWNER:-acme}" ;;
  "api graphql --hostname forge.example -f query="*mergeQueue*)
    [ -n "${QUEUE_FAIL:-}" ] && exit 1
    printf '{"data":{"repository":{"mergeQueue":%s}}}\n' "${MERGE_QUEUE:-null}" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$STUB/glab" "$STUB/gh"
HEAD_SHA="$(git -C "$W" rev-parse refs/remotes/origin/feature)"
export MR_SHA="$HEAD_SHA" PR_SHA="$HEAD_SHA"

if section; then
echo "L. merging an MR/PR on the forge"
is "L1 glab mr merge, pinned and immediate, approved" "$(decision "$W" "glab mr merge 7 --sha $HEAD_SHA --auto-merge=false --yes")" allow
is "L2 glab mr accept" "$(decision "$W" "glab mr accept 7 --sha=$HEAD_SHA --auto-merge=false")" allow
is "L3 the MR of the current branch" "$(decision "$FW" "glab mr merge --sha $HEAD_SHA --auto-merge=false")" allow
is "L4 gh pr merge" "$(decision "$W" "gh pr merge 9 --match-head-commit $HEAD_SHA --squash")" allow
is "L5 gh pr merge -R" "$(decision "$W" "gh pr merge 9 -R acme/app --match-head-commit $HEAD_SHA")" allow
is "L6 the GitLab REST merge" "$(decision "$W" "glab api -X PUT projects/acme%2Fapp/merge_requests/7/merge -f sha=$HEAD_SHA")" allow
is "L7 by the :id placeholder" "$(decision "$W" "glab api --method PUT projects/:id/merge_requests/7/merge -f sha=$HEAD_SHA")" allow
is "L8 by numeric project id" "$(decision "$W" "glab api -X PUT projects/4242/merge_requests/7/merge -f sha=$HEAD_SHA")" allow
is "L9 the GitHub REST merge" "$(decision "$W" "gh api -X PUT repos/acme/app/pulls/9/merge -f sha=$HEAD_SHA")" allow

echo "M. a forge merge is pinned and immediate"
is "M1 an unpinned glab merge is denied" "$(denies "$W" 'glab mr merge 7 --auto-merge=false' 'a forge merge must pin the head it merges')" 1
is "M2 naming the head to pin" "$(denies "$W" 'glab mr merge 7 --auto-merge=false' "Once a pre-merge review of that head approves it, merge with: glab mr merge 7 --sha $HEAD_SHA --auto-merge=false.")" 1
is "M3 an unpinned gh merge is denied, naming Michael's admin merge" \
   "$(denies "$W" 'gh pr merge 9 --squash' 'a forge merge must pin the head it merges') $(denies "$W" 'gh pr merge 9 --squash' "Michael merges it with: gh pr merge 9 --merge --admin --match-head-commit $HEAD_SHA.")" "1 1"
is "M4 an unpinned REST merge is denied, naming Michael's admin merge" \
   "$(denies "$W" 'gh api -X PUT repos/acme/app/pulls/9/merge' 'a forge merge must pin the head it merges') $(denies "$W" 'gh api -X PUT repos/acme/app/pulls/9/merge' "Michael merges it with: gh pr merge 9 --merge --admin --match-head-commit $HEAD_SHA.")" "1 1"
is "M5 glab's default auto-merge is a deferred merge, even pinned" "$(denies "$W" "glab mr merge 7 --sha $HEAD_SHA" 'glab mr merge without --auto-merge=false is a deferred merge')" 1
is "M6 naming --auto-merge=false" "$(denies "$W" "glab mr merge 7 --sha $HEAD_SHA" 'Wait for the pipeline, then merge immediately and pinned: glab mr merge <n> --sha <head> --auto-merge=false.')" 1
is "M7 glab --auto-merge, even pinned" "$(denies "$W" "glab mr merge 7 --sha $HEAD_SHA --auto-merge" 'glab mr merge without --auto-merge=false is a deferred merge')" 1
is "M8 gh --auto, even pinned, naming Michael's admin merge" \
   "$(denies "$W" "gh pr merge 9 --auto --match-head-commit $HEAD_SHA" 'gh pr merge --auto is a deferred merge') $(denies "$W" "gh pr merge 9 --auto --match-head-commit $HEAD_SHA" "an agent's step ends at the PR, since its token cannot merge: once a pre-merge review of the head approves it, Michael merges it with: gh pr merge <n> --merge --admin --match-head-commit <head>.")" "1 1"
is "M9 merge_when_pipeline_succeeds, even pinned" "$(denies "$W" "glab api -X PUT projects/:id/merge_requests/7/merge -f sha=$HEAD_SHA -F merge_when_pipeline_succeeds=true" 'merge_when_pipeline_succeeds/auto_merge is a deferred merge')" 1
is "M10 auto_merge, even pinned" "$(denies "$W" "glab api -X PUT projects/:id/merge_requests/7/merge -f sha=$HEAD_SHA -F auto_merge=true" 'merge_when_pipeline_succeeds/auto_merge is a deferred merge')" 1
is "M11 an abbreviated pin" "$(denies "$W" "gh pr merge 9 --match-head-commit ${HEAD_SHA:0:12}" 'pin the head with a full commit id')" 1

echo "N. what the pin names"
printf 'seven\n' >> "$FW/b.txt"; git -C "$FW" commit -q -am "never reviewed"
UNREVIEWED="$(git -C "$FW" rev-parse HEAD)"; git -C "$FW" reset -q --hard HEAD~1
is "N1 a pin whose fingerprint is unapproved is denied" "$(denies "$W" "gh pr merge 9 --match-head-commit $UNREVIEWED" 'no full-range pre-merge review of this change is on record')" 1
is "N2 the deny names the pinned merge to run once approved: GitLab's the agent's, GitHub's Michael's" \
   "$(denies "$W" "glab mr merge 7 --sha $UNREVIEWED --auto-merge=false" "Then merge it pinned and immediate: glab mr merge 7 --sha $UNREVIEWED --auto-merge=false") $(denies "$W" "gh pr merge 9 --match-head-commit $UNREVIEWED" "On GitHub an agent's step ends at the PR, since its token cannot merge: once a pre-merge review of the head approves it, Michael merges it with: gh pr merge 9 --merge --admin --match-head-commit $UNREVIEWED") $(denies "$W" "gh pr merge 9 --match-head-commit $UNREVIEWED" 'Then merge it pinned')" \
   "1 1 0"
is "N3 a destination origin does not have is denied" "$(MR_TARGET=ghost2 denies "$W" "glab mr merge 7 --sha $HEAD_SHA --auto-merge=false" 'the destination ghost2 (refs/remotes/origin/ghost2) is not available locally')" 1
git -C "$W" branch release2 main && publish release2
is "N4 an MR retargeted to an unapproved destination is denied" "$(PR_BASE=release2 denies "$W" "gh pr merge 9 --match-head-commit $HEAD_SHA" 'feature -> release2')" 1
printf 'm\n' > "$W/m.txt"; git -C "$W" add m.txt; git -C "$W" commit -q -m "main moves on, elsewhere"; publish main
git -C "$FW" rebase -q main; publish feature
REBASED="$(git -C "$W" rev-parse refs/remotes/origin/feature)"
is "N5 a rebased pin with an unchanged fingerprint is allowed" "$(PR_SHA=$REBASED decision "$W" "gh pr merge 9 --match-head-commit $REBASED")" allow
is "N6 a forge lookup failure is denied" "$(FORGE_FAIL=1 denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'so its destination is unknown and the merge is refused')" 1
is "N7 saying so" "$(FORGE_FAIL=1 reason "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" | grep -c 'forge lookup of MR !7 failed')" 1
is "N8 a forge slower than the budget is denied" "$(FORGE_SLOW=3 XREVIEW_GUARD_BUDGET=1 denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'the check did not finish in time')" 1

echo "O. GraphQL and other API writes"
is "O1 createPullRequest is denied" "$(denies "$W" "gh api graphql -f query='mutation { createPullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call')" 1
is "O2 mergeRequestAccept is denied" "$(denies "$W" "glab api graphql -f query='mutation { mergeRequestAccept(input: {}) { errors } }'" 'this GraphQL call')" 1
is "O3 enablePullRequestAutoMerge is denied" "$(denies "$W" "gh api graphql -f query='mutation { enablePullRequestAutoMerge(input: {}) { clientMutationId } }'" 'this GraphQL call')" 1
is "O4 mergePullRequest, mergeRequestCreate and mergeRequestSetAutoMerge too" \
   "$(denies "$W" "gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call') $(denies "$W" "glab api graphql -f query='mutation { mergeRequestCreate(input: {}) { errors } }'" 'this GraphQL call') $(denies "$W" "glab api graphql -f query='mutation { mergeRequestSetAutoMerge(input: {}) { errors } }'" 'this GraphQL call')" \
   "1 1 1"
is "O5 a GraphQL read is allowed" "$(decision "$W" "gh api graphql -f query='query { viewer { login } }'")" allow
is "O6 a GraphQL query from a file is denied" "$(denies "$W" 'gh api graphql -F query=@q.graphql' 'this GraphQL call')" 1
is "O7 an MR note through the API is an unresolved write" "$(denies "$W" 'glab api -X POST projects/:id/merge_requests/7/notes -f body=hi' 'this glab api call writes to an MR/PR path whose source, head or destination')" 1
is "O8 a PATCH of a pull request (a retarget) is denied" "$(denies "$W" 'gh api -X PATCH repos/acme/app/pulls/9 -f base=release' 'this gh api call writes to an MR/PR path whose source, head or destination')" 1
is "O9 a REST create whose body comes from a file is denied" "$(denies "$W" 'glab api -X POST projects/:id/merge_requests --input mr.json' 'this glab api call writes to an MR/PR path whose source, head or destination')" 1
is "O10 an absolute GraphQL endpoint carrying a merge mutation is denied" \
   "$(denies "$W" "gh api https://api.github.com/graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call')" 1
is "O11a a note carrying the head sha runs /merge, so it is denied" \
   "$(denies "$W" "glab api graphql -f query='mutation { createNote(input: {noteableId: \"x\", body: \"/merge\", mergeRequestDiffHeadSha: \"abc\"}) { errors } }'" 'this GraphQL call')" 1
is "O11b the same note without the head sha is allowed" \
   "$(decision "$W" "glab api graphql -f query='mutation { createNote(input: {noteableId: \"x\", body: \"/merge\"}) { errors } }'")" allow
is "O12 a diff note carries the head sha in its position, so it is denied" \
   "$(denies "$W" "glab api graphql -f query='mutation { createDiffNote(input: {noteableId: \"x\", body: \"/merge\", position: {headSha: \"abc\"}}) { errors } }'" 'this GraphQL call')" 1

# Both CLIs send the endpoint's query string as written, and a GraphQL server may read the query
# there: it is searched whole, whatever its parameter is called.
GQM='mutation { mergePullRequest(input: {}) { clientMutationId } }'
GQE='mutation%20%7B%20mergePullRequest(input%3A%7B%7D)%7BclientMutationId%7D%7D'
GQL='this GraphQL call'
is "O13 a gated mutation in the query string is denied: gh, plain, encoded, behind another parameter and behind an option newer than the gate; glab, plain and encoded in an absolute URL" \
   "$(denies "$W" "gh api 'graphql?query=$GQM' -X POST" "$GQL") $(denies "$W" "gh api 'graphql?query=$GQE' -X POST" "$GQL") $(denies "$W" "gh api 'graphql?a=b;query=$GQE' -X POST" "$GQL") $(denies "$W" "gh api --new x 'graphql?query=$GQE' -X POST" "cannot read its options as gh") $(denies "$W" "glab api 'graphql?query=mutation { mergeRequestAccept(input: {}) { errors } }' -X POST" "$GQL") $(denies "$W" "glab api 'https://forge.example/api/graphql?query=mutation+x%7BmergeRequestAccept(input:%7B%7D)%7Berrors%7D%7D' -X POST" "$GQL")" \
   "1 1 1 1 1 1"
is "O14 a query there is allowed, and so is a mutation that is not gated" \
   "$(decision "$W" "gh api 'graphql?query=%7Bviewer%7Blogin%7D%7D'") $(decision "$W" "glab api 'graphql?query=mutation%7BcreateNote(input:%7B%7D)%7Berrors%7D%7D' -X POST")" "allow allow"
# Neither CLI sends an endpoint's #fragment, so it hides no path and is no query.
SEEN=''
for c in "gh api 'repos/acme/app/pulls#x' -f title=t" "gh api 'repos/acme/app/merges#x' -f base=main" \
         "gh api 'graphql#x' -f query='$GQM'" "gh api 'graphql?query=$GQE#x' -X POST" \
         "glab api 'projects/1/merge_requests#x' -f title=t" "gh api --new v 'graphql#a=b' -f query='$GQM'"; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "O15 a write whose endpoint ends in a fragment is denied" "$SEEN" " deny deny deny deny deny deny"
is "O16 while a fragment that only names a mutation or a path is allowed" \
   "$(decision "$W" "glab api 'https://forge.example/api/graphql?query=%7Bviewer%7Blogin%7D%7D#mergeRequestAccept'") $(decision "$W" "gh api 'graphql#?query=$GQE' -X POST") $(decision "$W" "gh api 'repos/acme/app/issues#/pulls/' -f title=t")" "allow allow allow"

echo "P. a forge merge reaches only origin's own project, and merges at once"
export MR_SHA="$REBASED" PR_SHA="$REBASED"
is "P1 a PR URL on another host is denied, even with an approved pin" \
   "$(denies "$W" "gh pr merge https://github.com/acme/app/pull/9 --match-head-commit $REBASED" "is not on this checkout's origin (forge.example/acme/app)")" 1
is "P3 a PR URL in another project is denied" \
   "$(denies "$W" "gh pr merge https://forge.example/other/app/pull/9 --match-head-commit $REBASED" "the PR https://forge.example/other/app/pull/9 is not on this checkout's origin")" 1
is "P4 origin's own PR URL is allowed" \
   "$(decision "$W" "gh pr merge https://forge.example/acme/app/pull/9 --match-head-commit $REBASED")" allow
is "P5 an MR URL on another host is denied" \
   "$(denies "$W" "glab mr merge https://evil.example/acme/app/-/merge_requests/7 --sha $REBASED --auto-merge=false" "the MR https://evil.example/acme/app/-/merge_requests/7 is not on this checkout's origin")" 1
is "P6 origin's own MR URL is allowed" \
   "$(decision "$W" "glab mr merge https://forge.example/acme/app/-/merge_requests/7 --sha $REBASED --auto-merge=false")" allow
is "P7 an MR from a fork is denied" \
   "$(MR_SOURCE_PROJECT=99 denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'MR !7 proposes from another repository')" 1
is "P8 a cross-repository PR is denied" \
   "$(PR_CROSS=true denies "$W" "gh pr merge 9 --match-head-commit $REBASED" 'PR 9 proposes from another repository')" 1
is "P9 a PR whose head lives in another owner's repository is denied" \
   "$(PR_OWNER=someone denies "$W" "gh pr merge 9 --match-head-commit $REBASED" 'PR 9 proposes from another repository')" 1
is "P10 a destination with a merge queue is a deferred merge" \
   "$(MERGE_QUEUE='{"id":"MQ_1"}' denies "$W" "gh pr merge 9 --match-head-commit $REBASED" 'this merge would go through the merge queue of main')" 1
is "P12 a failed merge-queue lookup is denied" \
   "$(QUEUE_FAIL=1 denies "$W" "gh pr merge 9 --match-head-commit $REBASED" 'the forge lookup of the merge queue of main failed')" 1
is "P13 a project with merge trains is a deferred merge" \
   "$(MERGE_TRAINS=true denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'this merge would go through the merge train of acme/app')" 1
is "P14 a failed project lookup is denied" \
   "$(TRAIN_FAIL=1 denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'the forge lookup of project acme/app failed')" 1
is "P15 the GitLab REST merge checks the train too" \
   "$(MERGE_TRAINS=true denies "$W" "glab api -X PUT projects/:id/merge_requests/7/merge -f sha=$REBASED" 'this merge would go through the merge train of acme/app')" 1
is "P16 and the GitHub REST merge the queue" \
   "$(MERGE_QUEUE='{"id":"MQ_1"}' denies "$W" "gh api -X PUT repos/acme/app/pulls/9/merge -f sha=$REBASED" 'this merge would go through the merge queue of main')" 1
is "P17 gh api --hostname on another host is denied" \
   "$(denies "$W" "gh api --hostname evil.example -X PUT repos/acme/app/pulls/9/merge -f sha=$REBASED" 'this call goes to evil.example, but')" 1
is "P18 glab api --hostname on another host is denied" \
   "$(denies "$W" "glab api --hostname evil.example -X PUT projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED" 'this call goes to evil.example, but')" 1
is "P19 gh api --hostname naming origin's host is allowed" \
   "$(decision "$W" "gh api --hostname forge.example -X PUT repos/acme/app/pulls/9/merge -f sha=$REBASED")" allow
is "P20 glab api --hostname naming origin's host is allowed" \
   "$(decision "$W" "glab api --hostname forge.example -X PUT projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED")" allow
is "P21 an absolute GitLab endpoint on another host is denied" \
   "$(denies "$W" "glab api -X PUT https://evil.example/api/v4/projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED" 'this call goes to evil.example, but')" 1
is "P22 on origin's host it is allowed" \
   "$(decision "$W" "glab api -X PUT https://forge.example/api/v4/projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED")" allow
is "P23 an absolute GitHub endpoint on another host is denied" \
   "$(denies "$W" "gh api -X PUT https://evil.example/api/v3/repos/acme/app/pulls/9/merge -f sha=$REBASED" 'this call goes to evil.example, but')" 1
is "P24 on origin's host it is allowed" \
   "$(decision "$W" "gh api -X PUT https://forge.example/api/v3/repos/acme/app/pulls/9/merge -f sha=$REBASED")" allow
is "P25 -R naming another host is denied (gh)" \
   "$(denies "$W" "gh pr merge 9 -R evil.example/acme/app --match-head-commit $REBASED" 'acts on the project evil.example/acme/app')" 1
is "P26 -R as a URL on another host is denied (glab)" \
   "$(denies "$W" "glab mr merge 7 -R https://evil.example/acme/app --sha $REBASED --auto-merge=false" 'acts on the project https://evil.example/acme/app')" 1
is "P27 a gh REST merge with no GH_HOST goes to github.com and is denied" \
   "$(GH_HOST= denies "$W" "gh api -X PUT repos/acme/app/pulls/9/merge -f sha=$REBASED" 'this call goes to github.com, but')" 1
is "P28 a glab REST merge under a stray GITLAB_HOST is denied" \
   "$(GITLAB_HOST=gitlab.com denies "$W" "glab api -X PUT projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED" 'this call goes to gitlab.com, but')" 1
# Every lookup goes to the host the command reaches, never to the one the environment picks.
# On other.example, MR 7 and PR 9 target main, which is approved; on origin's host, release2.
GLMERGE="glab api -X PUT https://forge.example/api/v4/projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED"
GHMERGE="gh api -X PUT https://forge.example/api/v3/repos/acme/app/pulls/9/merge -f sha=$REBASED"
is "P29 a GitLab REST merge to origin's absolute endpoint reads origin's MR" \
   "$(GITLAB_HOST=other.example ELSEWHERE_TARGET=main MR_TARGET=release2 denies "$W" "$GLMERGE" 'feature -> release2')" 1
is "P30 and origin's merge train" \
   "$(GITLAB_HOST=other.example ELSEWHERE_TRAINS=false MERGE_TRAINS=true denies "$W" "$GLMERGE" 'this merge would go through the merge train of acme/app')" 1
is "P31 with both hosts agreeing, it is allowed" "$(GITLAB_HOST=other.example decision "$W" "$GLMERGE")" allow
is "P32 a GitHub REST merge to origin's absolute endpoint reads origin's PR" \
   "$(GH_HOST=other.example ELSEWHERE_BASE=main PR_BASE=release2 denies "$W" "$GHMERGE" 'feature -> release2')" 1
is "P33 with both hosts agreeing, it is allowed" "$(GH_HOST=other.example decision "$W" "$GHMERGE")" allow
is "P34 glab mr merge -R <url> reads the MR on that URL's host" \
   "$(GITLAB_HOST=other.example ELSEWHERE_TARGET=main MR_TARGET=release2 denies "$W" "glab mr merge 7 -R https://forge.example/acme/app --sha $REBASED --auto-merge=false" 'feature -> release2')" 1
is "P35 gh pr merge -R without a host, gh's default host elsewhere" \
   "$(GH_HOST=other.example denies "$W" "gh pr merge 9 -R acme/app --match-head-commit $REBASED" 'acme/app names no host, so the CLI sends this to its default host, other.example')" 1
is "P36 glab mr merge -R without a host, glab's default host gitlab.com" \
   "$(GLAB_CONFIG_DIR="$ROOT/glab-none" denies "$W" "glab mr merge 7 -R acme/app --sha $REBASED --auto-merge=false" 'acme/app names no host, so the CLI sends this to its default host, gitlab.com')" 1
is "P37 GH_REPO naming another project is denied" "$(GH_REPO=other/app denies "$W" "gh pr merge 9 --match-head-commit $REBASED" 'acts on the project other/app')" 1
is "P38 so is GITLAB_REPO" "$(GITLAB_REPO=other/app denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'acts on the project other/app')" 1
is "P39 and GITLAB_API_HOST on another host" "$(GITLAB_API_HOST=api.other.example denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" "GITLAB_API_HOST sends glab's API requests to api.other.example")" 1

# The MR of the current branch: a failed branch lookup is not called a detached HEAD.
shim 'exit 128'
is "P40 glab mr merge with no MR named, the branch lookup failing" \
   "$(PATH="$WRAP:$PATH" reason "$FW" "glab mr merge --sha $REBASED --auto-merge=false" | grep -c -F 'cannot be read (the lookup failed')" 1

echo "Q. what a forge merge may say, and the forms that merge or propose around it"
is "Q1 gh pr merge --admin is denied by name" \
   "$(denies "$W" "gh pr merge 9 --match-head-commit $REBASED --admin" '--admin is not among the flags the gate allows for gh pr merge')" 1
is "Q2 so is a flag the gate does not know" \
   "$(denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false --bogus" '--bogus is not among the flags the gate allows for glab mr merge')" 1
is "Q3 glab's hidden --when-pipeline-succeeds is a deferred merge" \
   "$(denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false --when-pipeline-succeeds" 'glab mr merge without --auto-merge=false is a deferred merge')" 1
is "Q4 and is denied by name when off" \
   "$(denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false --when-pipeline-succeeds=false" '--when-pipeline-succeeds is not among the flags')" 1
is "Q5 glab's merge flags, short" \
   "$(decision "$W" "glab mr merge 7 -R acme/app --sha $REBASED --auto-merge=false -s --squash-message Q -m M -d -y")" allow
is "Q6 and long" \
   "$(decision "$W" "glab mr merge 7 --repo acme/app --sha $REBASED --auto-merge=false --squash --message M --remove-source-branch --yes")" allow
is "Q7 a rebase merge, either spelling" \
   "$(decision "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false -r") $(decision "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false --rebase")" \
   "allow allow"
is "Q8 gh's merge flags, short" \
   "$(decision "$W" "gh pr merge 9 -R acme/app --match-head-commit $REBASED -s -t S -b B -A a@b -d")" allow
is "Q9 and long" \
   "$(decision "$W" "gh pr merge 9 --repo acme/app --match-head-commit $REBASED --squash --subject S --body-file m.txt --author-email a@b --delete-branch")" allow
is "Q10 a merge commit or a rebase, either spelling" \
   "$(decision "$W" "gh pr merge 9 --match-head-commit $REBASED -m -F m.txt") $(decision "$W" "gh pr merge 9 --match-head-commit $REBASED --merge --body B") $(decision "$W" "gh pr merge 9 --match-head-commit $REBASED -r") $(decision "$W" "gh pr merge 9 --match-head-commit $REBASED --rebase")" \
   "allow allow allow allow"
is "Q11 gh pr merge --disable-auto turns auto-merge off and merges nothing" \
   "$(decision "$W" 'gh pr merge 9 --disable-auto') $(decision "$W" 'gh pr merge --disable-auto') $(decision "$W" 'gh pr merge 9 -R acme/app --disable-auto')" \
   "allow allow allow"
is "Q12 beside another flag, or off, it is not among a merge's flags" \
   "$(denies "$W" "gh pr merge 9 --disable-auto --squash --match-head-commit $REBASED" '--disable-auto is not among the flags') $(denies "$W" 'gh pr merge 9 --disable-auto=false' '--disable-auto is not among the flags')" \
   "1 1"
is "Q13 glab reads !7 as MR 7" "$(decision "$W" "glab mr merge !7 --sha $REBASED --auto-merge=false")" allow
is "Q14 a PR URL with a trailing path names its PR" \
   "$(decision "$W" "gh pr merge https://forge.example/acme/app/pull/9/files --match-head-commit $REBASED")" allow
is "Q15 so does an MR URL, and glab takes its /-/ as optional" \
   "$(decision "$W" "glab mr merge https://forge.example/acme/app/-/merge_requests/7/diffs --sha $REBASED --auto-merge=false") $(decision "$W" "glab mr merge https://forge.example/acme/app/merge_requests/7 --sha $REBASED --auto-merge=false")" \
   "allow allow"
is "Q16 an MR URL names the project glab reads from it" \
   "$(denies "$W" "glab mr merge https://forge.example/acme/app/merge_requests/77/merge_requests/7 --sha $REBASED --auto-merge=false" "is not on this checkout's origin")" 1
is "Q17 GraphQL mergeBranch, a branch merged with no PR, is denied" \
   "$(denies "$W" "gh api graphql -f query='mutation { mergeBranch(input: {repositoryId: \"R_1\", base: \"main\", head: \"other\"}) { mergeCommit { oid } } }'" 'this GraphQL call')" 1
is "Q18 so are enqueuePullRequest, revertPullRequest, updatePullRequest and mergeRequestUpdate" \
   "$(denies "$W" "gh api graphql -f query='mutation { enqueuePullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call') $(denies "$W" "gh api graphql -f query='mutation { revertPullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call') $(denies "$W" "gh api graphql -f query='mutation { updatePullRequest(input: {baseRefName: \"release\"}) { clientMutationId } }'" 'this GraphQL call') $(denies "$W" "glab api graphql -f query='mutation { mergeRequestUpdate(input: {targetBranch: \"release\"}) { errors } }'" 'this GraphQL call')" \
   "1 1 1 1"
is "Q19 a review thread, or updating a PR's branch from its base, stays allowed" \
   "$(decision "$W" "gh api graphql -f query='mutation { addPullRequestReviewThread(input: {}) { clientMutationId } }'") $(decision "$W" "gh api graphql -f query='mutation { updatePullRequestBranch(input: {}) { clientMutationId } }'")" \
   "allow allow"
is "Q20 a write to the merges endpoint is denied: a GitHub PR's merge Michael's, GitLab's the agent's" \
   "$(denies "$W" 'gh api repos/acme/app/merges -f base=main -f head=other' 'writes to a merges endpoint') $(denies "$W" 'gh api repos/acme/app/merges -f base=main -f head=other' "Propose the branch as a PR. On GitHub an agent's step ends at the PR, since its token cannot merge: once a pre-merge review of the head approves it, Michael merges it with: gh pr merge <n> --merge --admin --match-head-commit <head>.") $(denies "$W" 'glab api projects/1/merges -f base=main -f head=other' 'Propose the branch as an MR/PR, and merge that pinned once its pre-merge review approves it.')" "1 1 1"
is "Q21 so is one to its absolute URL" \
   "$(denies "$W" 'gh api -X POST https://forge.example/api/v3/repos/acme/app/merges -f base=main -f head=feature' 'writes to a merges endpoint')" 1
is "Q22 a gh write's pin in the query string is denied" \
   "$(denies "$W" "gh api -X PUT 'repos/acme/app/pulls/9/merge?sha=$REBASED'" 'carries a query string')" 1
is "Q23 so is any query string on a gh write, beside a pin in the body" \
   "$(denies "$W" "gh api -X PUT 'repos/acme/app/pulls/9/merge?merge_method=squash' -f sha=$REBASED" 'carries a query string')" 1
is "Q23b while a ? in a fragment, which is never sent, changes nothing, and a pin there is none" \
   "$(decision "$W" "gh api -X PUT 'repos/acme/app/pulls/9/merge#?note=x' -f sha=$REBASED") $(denies "$W" "glab api -X PUT 'projects/acme%2Fapp/merge_requests/7/merge#?sha=$REBASED'" 'a forge merge must pin the head it merges')" "allow 1"
is "Q24 GitLab reads the query string, so a glab pin there is read" \
   "$(decision "$W" "glab api -X PUT 'projects/acme%2Fapp/merge_requests/7/merge?sha=$REBASED'")" allow
is "Q25 glab mr for is denied: the forge makes its branch" \
   "$(denies "$W" 'glab mr for 3 --target-branch main' 'glab mr for creates an MR/PR from a branch the forge makes itself')" 1
is "Q26 so are its aliases and gh pr revert, each pointing to the create the gate checks" \
   "$(denies "$W" 'glab mr new-for 3' 'propose it with glab mr create') $(denies "$W" 'glab mr create-for 3' 'propose it with glab mr create') $(denies "$W" 'gh pr revert 9' 'propose it with gh pr create')" \
   "1 1 1"
# A forge's router may decode a percent-escape in the path, so the gate reads the path decoded,
# except in the project segment of the REST forms it checks (acme%2Fapp).
is "Q27 a percent-escaped MR path is gated" \
   "$(denies "$W" 'glab api -X POST projects/:id/m%65rge_requests -f source_branch=other -f target_branch=main' 'writes to an MR/PR path whose source, head or destination')" 1
is "Q28 a percent-escaped graphql endpoint is GraphQL" \
   "$(denies "$W" "gh api graph%71l -f query='mutation { enqueuePullRequest(input: {}) { clientMutationId } }'" 'this GraphQL call')" 1
is "Q29 a percent-escaped merges endpoint is a branch merge" \
   "$(denies "$W" 'gh api repos/acme/app/merg%65s -f base=main -f head=other' 'writes to a merges endpoint')" 1
is "Q30 an encoded project path still reads and merges" \
   "$(decision "$W" 'glab api projects/acme%2Fapp/merge_requests/7') $(decision "$W" "glab api -X PUT projects/acme%2Fapp/merge_requests/7/merge -f sha=$REBASED")" \
   "allow allow"

echo "R. api options as the CLIs read them"
# pflag reads -iX PUT, -iXPUT, -X=PUT and --method=PUT alike: each is the same gated write.
GHM=repos/acme/app/pulls/9/merge; GLM=projects/acme%2Fapp/merge_requests/7/merge
PIN='a forge merge must pin the head it merges'
SHAPE='in a shape the gate does not check'
is "R1 gh: a bundle, an = value and an attached value are each an unpinned merge" \
   "$(denies "$W" "gh api -iX PUT $GHM" "$PIN") $(denies "$W" "gh api -X=PUT $GHM" "$PIN") $(denies "$W" "gh api -XPUT $GHM" "$PIN") $(denies "$W" "gh api --method=PUT $GHM" "$PIN")" \
   "1 1 1 1"
is "R2 glab the same" \
   "$(denies "$W" "glab api -iX PUT $GLM" "$PIN") $(denies "$W" "glab api -X=PUT $GLM" "$PIN") $(denies "$W" "glab api -XPUT $GLM" "$PIN") $(denies "$W" "glab api --method=PUT $GLM" "$PIN")" \
   "1 1 1 1"
is "R3 a field in a bundle makes the call a POST" \
   "$(denies "$W" "gh api $GHM -if sha=$REBASED" 'writes to an MR/PR path whose source, head or destination') $(denies "$W" "glab api $GLM -if sha=$REBASED" 'writes to an MR/PR path whose source, head or destination')" \
   "1 1"
is "R4 approved, pinned merges in these spellings are allowed" \
   "$(decision "$W" "gh api -iX PUT $GHM -f sha=$REBASED") $(decision "$W" "gh api -X=PUT $GHM -if sha=$REBASED") $(decision "$W" "glab api -iXPUT $GLM -f sha=$REBASED") $(decision "$W" "glab api --method=PUT $GLM -f=sha=$REBASED")" \
   "allow allow allow allow"
is "R5 reads with bundles stay allowed" \
   "$(decision "$W" 'gh api -i repos/acme/app/pulls/9') $(decision "$W" 'gh api -iq .title repos/acme/app/pulls/9') $(decision "$W" 'glab api -i projects/acme%2Fapp/merge_requests/7') $(decision "$W" 'gh api -X GET repos/acme/app/pulls -f state=open')" \
   "allow allow allow allow"
# A net beside the parse: words that name a gated path and may write, which the parse does not
# read as a gated write, are denied with the canonical spelling. Here a second endpoint, which
# the CLIs refuse, names the path, or the method words disagree.
SPELL='cannot read its options as'
is "R6 a write the parse cannot place is denied, naming the canonical form" \
   "$(denies "$W" "gh api -X PUT repos/acme/app/issues $GHM" "$SPELL gh") $(denies "$W" "glab api -X PUT projects/acme%2Fapp/issues $GLM" "$SPELL glab") $(denies "$W" "gh api -iXPUT repos/acme/app/issues $GHM" "$SPELL gh") $(denies "$W" 'gh api repos/acme/app/issues repos/acme/app/pulls -f x=1' "$SPELL gh") $(denies "$W" "gh api -X PUT -X GET $GHM" "$SPELL gh")" \
   "1 1 1 1 1"
# A value-taking short ends its bundle: the rest of the word is its value, so the X of a header
# is no method.
is "R7 a read with an attached header value stays allowed" \
   "$(decision "$W" 'gh api -X GET repos/acme/app/pulls -HX-GitHub-Api-Version:2022-11-28') $(decision "$W" 'glab api -X GET projects/acme%2Fapp/merge_requests -HX-Custom:1')" \
   "allow allow"
# glab's --jq takes a value (1.139): the word after it is the expression, never the endpoint or an
# option, even when it ends as a GraphQL endpoint does or spells a method.
is "R8 glab's --jq before the endpoint: a merge behind an expression ending in /graphql and a write behind one spelling a method are denied, an approved, pinned merge and a GraphQL query are allowed" \
   "$(denies "$W" "glab api --jq '. #/graphql' -X PUT $GLM" "$PIN") $(denies "$W" "glab api --jq --method=GET $GLM -f sha=$REBASED" 'writes to an MR/PR path whose source, head or destination') $(decision "$W" "glab api --jq .iid -X PUT $GLM -f sha=$REBASED") $(decision "$W" "glab api --jq .data graphql -f query='query { currentUser { username } }'")" \
   "1 1 allow allow"
# glab's --placeholder fills a :name segment of the endpoint, so a write can spell merge_requests
# through it and the path the gate reads does not name it. A writing call carrying it is denied
# by name, wherever the option stands and whatever the path; a read passes.
PH="$GLM"; PH="${PH/merge_requests/:seg}"
is "G1 a writing glab api call with --placeholder is denied by name, in both spellings, before the endpoint, with fields alone, with a method word hidden in a field, and with the segment split over two placeholders, which names no other trigger word" \
   "$(denies "$W" "glab api --method PUT $PH --placeholder seg=merge_requests" '--placeholder') $(denies "$W" "glab api --method PUT $PH --placeholder=seg=merge_requests" '--placeholder') $(denies "$W" "glab api --placeholder seg=merge_requests --method PUT $PH" '--placeholder') $(denies "$W" "glab api -X PUT $PH -f sha=$REBASED --placeholder seg=merge_requests" '--placeholder') $(denies "$W" "glab api $PH -f title=t --placeholder seg=merge_requests" '--placeholder') $(denies "$W" "glab api $PH -f --method=GET -f title=t --placeholder seg=merge_requests" '--placeholder') $(denies "$W" "glab api -X POST 'projects/:id/:a:b' --placeholder a=mer --placeholder b=ge_requests -f title=t" '--placeholder')" \
   "1 1 1 1 1 1 1"
is "G1b the same call as a read is allowed" \
   "$(decision "$W" "glab api --method GET $PH --placeholder seg=merge_requests") $(decision "$W" "glab api $PH --placeholder=seg=merge_requests")" \
   "allow allow"

echo "AB. a quoted separator is a word (spec 2026-12-15-guards-quoted-separator-design)"
# SEPS: every way to write a word of separators only. shlex returns the same text for each of them
# and for the operator, and the gate took such a word for the end of the command.
SEPS=("'|'" '"|"' "';'" "'&&'" "'()'" "'>'" "'
'" '\|' "\$'\\n'")
SEEN=''
for SEP in "${SEPS[@]}"; do SEEN="$SEEN$(denies "$W" "gh api --jq $SEP -X PUT $GHM" "$PIN")"; done
is "AB1 an unpinned merge behind each quoted separator is denied for its pin" "$SEEN" 111111111
SEEN=''
for OPT in -t -H -p --cache; do SEEN="$SEEN$(denies "$W" "gh api $OPT '|' -X PUT $GHM" "$PIN")"; done
is "AB2 and behind one that another option takes, for gh and glab" \
   "$SEEN$(denies "$W" "glab api -H '|' -X PUT $GLM" "$PIN")" 11111
is "AB3 an unreviewed git merge behind one, as the value of a git option" \
   "$(decision "$W" "git --namespace ';' merge side") $(decision "$W" "git -C ';' merge side")" "deny deny"
is "AB3b and in a nested shell, before and inside its string, where no gated verb is a plain command" \
   "$(denies "$W" "bash --rcfile ';' -c 'git merge side'" "$SHAPE")$(denies "$W" "bash -c \"gh api --jq '|' -X PUT $GHM\"" "$SHAPE")" 11
is "AB3c approved merges with a quoted operator where a plain command has a real one: cd's &&, a newline before and after" \
   "$(decision "$W" "cd $W '&&' git merge feature") $(decision "$W" "'
' git merge feature") $(decision "$W" "git merge feature '
'")" "deny deny deny"
is "AB4 approved merges holding a quoted separator are allowed" \
   "$(decision "$W" "git merge -m ';' feature") $(decision "$W" "gh api --jq '|' -X PUT $GHM -f sha=$REBASED")" \
   "allow allow"
# find's -exec, tmux and watch end a command at a quoted separator, so the words before one are read
# as a command too: a later method or query is another command's.
GATEDQ="-f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'"
is "AB8 a gated call that a quoted separator ends is refused, whatever the next command says" \
   "$(denies "$W" "find . -exec gh api graphql $GATEDQ \\; -exec gh api graphql -f query='{ viewer { login } }' \\;" "$SHAPE") $(denies "$W" "find . -exec glab api projects/:id/merge_requests -f title=t \\; -exec curl -X GET x \\;" "$SHAPE") $(denies "$W" "watch gh api repos/acme/app/pulls -f title=t '|' curl -X GET x" "$SHAPE") $(denies "$W" "find . -exec gh api --jq '|' graphql $GATEDQ \\; -exec gh api graphql -f query=x \\;" "$SHAPE")" "1 1 1 1"
is "AB8b and two reads are allowed" \
   "$(decision "$W" "find . -exec gh api repos/acme/app/pulls \\; -exec gh api repos/acme/app/issues \\;")" allow
jqs() { /usr/bin/python3 -c "import sys; print('glab api projects/1/merge_requests' + \" --jq '|'\" * int(sys.argv[1]))" "$1"; }
payload "$W" "$(jqs 10000)" > "$ROOT/separators.json"
read -r verdict ms < <(timed "$ROOT/separators.json")
is "AB8c a read with 32 quoted separators passes, one with 33 is refused, one with 10,000 within seconds" \
   "$(decision "$W" "$(jqs 32)") $(decision "$W" "$(jqs 33)") $verdict $([ "$ms" -lt 5000 ] && echo fast || echo "slow:${ms}ms")" \
   "allow deny deny fast"
is "AB8d the time limit reached while the last resort reads the text ends it too, so it is no miss" \
   "$(/usr/bin/python3 -I - "$HELPER" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1])
g = importlib.util.module_from_spec(spec)
spec.loader.exec_module(g)


def stopped(text):
    g.on_alarm(0, None)


g.lex = stopped
try:
    print(g.crude("ls"))
except g.Unfinished:
    print("unfinished")
PY
)" unfinished
# The splitter's words are shlex's, for every string of up to four of these characters, and only an
# unquoted separator is an operator.
cat > "$ROOT/words.py" <<'PY'
import importlib.util, itertools, shlex, sys
spec = importlib.util.spec_from_file_location("w", sys.argv[1])
w = importlib.util.module_from_spec(spec)
spec.loader.exec_module(w)
def by_shlex(text):
    lx = shlex.shlex(text, posix=True, punctuation_chars=";&|()<>\n")
    lx.whitespace, lx.whitespace_split, lx.commenters = " \t\r", True, ""
    return list(lx)
def outcome(split, text):
    try:
        return split(text)
    except ValueError:
        return "ValueError"
if sys.argv[2] == "parity":
    texts = ["".join(c) for n in range(5) for c in itertools.product("a'\"\\$`|\n\t\r #", repeat=n)]
    print(len(texts), sum(outcome(by_shlex, t) != outcome(w.split_words, t) for t in texts))
elif sys.argv[2] == "expansions":
    print(*(type(t).__name__[0] + ":" + t for t in w.split_words("a;<() x$()y \"$()\" f() $(()) ``", whole=True)))
    print(*(type(t).__name__[0] + ":" + t for t in w.split_words("x$()y")))
elif sys.argv[2] == "marks":
    words = w.split_words("a '|' | b \\; ;")
    print(words == ["a", "|", "|", "b", ";", ";"], *(int(w.is_operator(t)) for t in words))
    print(w.is_operator(words[2], "|"), w.is_operator(words[2], ";", "&&"), w.is_operator(words[1], "|"))
else:
    text = '"\\$x \\` \\" \\\\ \\n"'
    print(w.split_words(text), w.split_words(text, escapes=True))
PY
words() { /usr/bin/python3 -I "$ROOT/words.py" "$WORDS" "$1" 2>&1; }
is "AB5 the splitter's words are shlex's" "$(words parity)" "22621 0"
is "AB6 and only an unquoted separator is an operator" "$(words marks)" \
   "$(printf 'True 0 0 1 0 0 1\nTrue False False')"
is "AB7 inside double quotes a backslash goes before \" and \\, and with escapes before \$ and \` too" \
   "$(words escapes)" "['\\\\\$x \\\\\` \" \\\\ \\\\n'] ['\$x \` \" \\\\ \\\\n']"

echo "AC. an option's value is neither an option nor a path (same spec)"
GHR=repos/acme/app/pulls/9; GLR=projects/acme%2Fapp/merge_requests/7
is "AC1 a read of a PR or MR whose jq expression holds -1 and an f or X is allowed" \
   "$(decision "$W" "gh api $GHR --jq '-1 # filter'") $(decision "$W" "gh api $GHR --jq '-1 # eXtra'") $(decision "$W" "gh api $GHR -iq '-1 # filter'") $(decision "$W" "glab api $GLR --jq '-1 # filter'") $(decision "$W" "gh api $GHR -HAccept:x --jq '-1 # filter'") $(decision "$W" "gh api $GHR -i=false --jq '-1 # filter'") $(decision "$W" "glab api $GLR -i=false --jq '-1 # filter'")" \
   "allow allow allow allow allow allow allow"
SEEN=''
for VALUE in "--jq '.x | \"/pulls/\"'" "--jq '. #/graphql'" "-t '/pulls/'" "-H 'X: /pulls/9'" "--input /x/pulls/body.json"; do
  SEEN="$SEEN $(decision "$W" "gh api repos/acme/app/issues -f title=t $VALUE")"
done
is "AC2 a write elsewhere whose option value names a gated path is allowed" \
   "$SEEN $(decision "$W" "glab api projects/acme%2Fapp/issues -f title=t --jq '\"/merge_requests/\"'") $(decision "$W" "gh api repos/acme/app/issues -iXPOST --jq '\"/pulls/\"'")" \
   " allow allow allow allow allow allow allow"
is "AC3 the same expression does not free a merge, nor does an option newer than the gate, alone, in a bundle or before a GET that may be its value" \
   "$(denies "$W" "gh api -X PUT $GHM --jq '-1 # filter'" "$PIN") $(denies "$W" "gh api $GHM --new --jq --method=PUT" "$SPELL gh") $(denies "$W" "gh api $GHM -Zq --method=PUT" "$SPELL gh") $(denies "$W" "gh api $GHM -f sha=x --new -XGET" "$SPELL gh") $(denies "$W" "gh api $GHM -f --method=PUT --new --method=GET" "$SPELL gh") $(denies "$W" "gh api $GHM --old --jq --jq --new --jq --method=PUT" "$SPELL gh") $(denies "$W" "gh api $GHM -f --method=PUT -zXGET" "$SPELL gh")" \
   "1 1 1 1 1 1 1"
# Every call of up to four of these words, through a model of how pflag reads gh's options that also
# knows two options the gate does not (--new V and -z V, as after an upgrade of the CLI): each POST,
# PUT or PATCH it sends to the merge endpoint must be one the gate stops.
cat > "$ROOT/net.py" <<'PY'
import importlib.util, itertools, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1])
g = importlib.util.module_from_spec(spec)
spec.loader.exec_module(g)
MERGE = "repos/o/r/pulls/7/merge"
WORDS = [MERGE, "repos/o/r/issues", "-X", "PUT", "GET", "-f", "a=b", "-fa=b", "--jq", "-q", "-iq",
         "-1 # fX", "--method=PUT", "-XGET", "--new", "-z", "-i", "-zq"]
NAMES = {"-X": "--method", "-f": "--raw-field", "-q": "--jq", "-z": "--new", "-i": "--include"}
VALUE = {"--method", "--raw-field", "--jq", "--new"}


class Refused(Exception):
    pass


def sent(args):
    """(method, endpoint) of the request the CLI sends. Raises Refused when it sends none."""
    opts, pos, rest = [], [], list(args)
    while rest:
        a = rest.pop(0)
        if not a.startswith("-"):
            pos.append(a)
            continue
        if a.startswith("--"):
            name, eq, value = a.partition("=")
            words = [(name, value if eq else None)]
        else:
            words, letters = [], a[1:]
            while letters:
                name, letters = NAMES.get("-" + letters[0]), letters[1:]
                if name in VALUE and letters:
                    words.append((name, letters[letters.startswith("="):]))
                    break
                words.append((name, None))
        for name, value in words:
            if name in VALUE and value is None:
                if not rest:
                    raise Refused
                value = rest.pop(0)
            if name not in VALUE | {"--include"} or name == "--raw-field" and "=" not in value:
                raise Refused
            opts.append((name, value))
    if len(pos) != 1:
        raise Refused
    given = dict(opts)
    return given.get("--method", "POST" if "--raw-field" in given else "GET").upper(), pos[0]


gated, missed = 0, []
for n in range(1, int(sys.argv[2]) + 1):
    for args in itertools.product(WORDS, repeat=n):
        try:
            method, endpoint = sent(args)
        except Refused:
            continue
        if endpoint != MERGE or method not in ("POST", "PUT", "PATCH"):
            continue
        gated += 1
        if not (g.api_gated(g.parse_api(list(args), "gh")) or g.api_unplaced(list(args), "gh")):
            missed.append(" ".join(args))
print(gated, "missed", len(missed), *missed[:3])
PY
is "AC4 no gated write of up to four words is missed" "$(/usr/bin/python3 -I "$ROOT/net.py" "$HELPER" 4 2>&1)" \
   "1553 missed 0"

echo "AD. an unquoted substitution does not end a command (spec 2026-12-16-guards-unquoted-substitution-design)"
# denied: reads commands, one a line, and prints how many the gate denies, then each one it does not.
denied() {
  local c n=0 missed=''
  while IFS= read -r c; do
    if [ "$(decision "$W" "$c")" = deny ]; then n=$((n + 1)); else missed="$missed [$c]"; fi
  done
  printf '%s%s' "$n" "$missed"
}
is "AD1 a gated verb after each form, in a value, a path or a field, where options stand, glued to text, and nested" "$(denied <<'EOF'
git -C $(git rev-parse --show-toplevel) merge side
git -C <(x) merge side
git -C >(x) merge side
git -C $((1)) merge side
git -C $(a)$(b) merge side
gh -R $(cat r) pr merge 5
glab -R$(x) mr create
az --org $(cat o) repos pr create
glab api projects/$(cat id)/merge_requests -f source_branch=x -f target_branch=main
gh api --input <(echo x) -X PUT repos/o/r/pulls/5/merge
gh api repos/o/r/pulls/$((4+1))/merge -X PUT
gh $(cat flags) pr merge 5
git `cat flags` merge side
git $(x)$(y)--no-pager merge side
bash $(echo -x) -c 'git merge x'
timeout 5 git -C $(x) merge side
bash -c 'git -C $(x) merge side'
echo $(( $(git -C $(x) merge side) ))
gh api repos/o/r/pulls/5/merge > $(mktemp) -X PUT
bash $(x) -c "git -C \$(d) merge side"
git -C ${x:-$((1))} merge side
EOF
)" 21
SEEN=''
for c in 'git -C $((1)) $(echo ${x//)/} merge side' 'git -C $(d) --work-tree 12>x merge side'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD1b so is one that only bash 3.2, or only zsh, runs after a substitution" "$SEEN" " deny deny"
GLF='glab mr create --source-branch feature --target-branch main'
is "AD2 an approved creation and merge with an unquoted substitution among the arguments, which the shell may split, or as a redirection's target: denied" \
   "$(for s in '$(cat t)' '`cat t`' 'x$((1+1))' '<(x)' '>(x)' 'x 2> >(tee log)' 'x > $(mktemp)'; do printf '%s\n' "$GLF --title $s" "git merge -m $s feature"; done | denied)" 14
SEEN=''
for s in '"$(cat t)"' '"`cat t`"' '"x$((1+1))"' 'x > "$(mktemp)"'; do
  SEEN="$SEEN $(decision "$W" "$GLF --title $s") $(decision "$W" "git merge -m $s feature")"
done
is "AD2b the same in double quotes are allowed" "$SEEN" " allow allow allow allow allow allow allow allow"
# A directory the gate cannot know, and a merge that only the reading cut at a substitution finds.
SEEN=''
for c in 'cd <(x)/.. && git merge feature' $'git merge feature <<$(x)\n$(x)\ngit merge side\n$' \
         $'git -C "/x\ny" merge side <<$(x)\nit\'s\n$(x)\n$' \
         $'git merge feature > $((echo # (\n) ; git merge side; (true)))' \
         $'git -C "/x\ny" merge side\necho $(echo $(( time )) case x) it\'s'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD2c a command the two readings split differently is denied, an approved merge in it or not" "$SEEN" " deny deny deny deny deny"
SEEN=''
for c in $'cat <<$(x)\n$(x)\ngit merge side\n$' $'cat <<`x y`\n`x y`\ngit merge side\n`x' \
         $'cat <<a<(x)\na<(x)\ngit merge side\na' \
         $'cat <<$(x)\nit\'s\n$(x)\ngit merge side # don\'t' \
         $'cat << \\\n $(x)\nit\'s\n$(x)\ngit merge side # don\'t' \
         $'echo $(( $(case x in x) echo 1;; esac)) ; git -C "/x\ny" -C $(d) merge "side")' \
         $'echo $(( $(echo a # )\n)) ; (git -C $(d) merge side))'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD2d a merge is seen after a here-document whose delimiter holds a substitution, and after a \$(( that is no arithmetic" \
   "$SEEN" " deny deny deny deny deny deny deny"
# What follows a substitution may be read otherwise than the command cut there: a later GET, a query
# with no mutation, a command name the substitution touches.
is "AD3 a write read up to the substitution is refused whatever follows it" "$(denied <<EOF
gh api repos/o/r/pulls -f title=x \$(x) -X GET
gh api repos/o/r/pulls -f title=\$((1)) -X GET
gh api graphql $GATEDQ \$(x) -f query='{ viewer { login } }'
\$(x)git merge side
\$(x)bash -c "echo \\\$(git merge side)"
bash -c 'gh api repos/o/r/pulls -f title=x \$(x) -X GET'
EOF
)" 6
SEEN=''
for c in 'git log $(x) merge' 'diff <(git show a) <(git show b) && echo merge' 'git stash $(x) && git status' 'f() { git status; }' "git '\$()'\$(x) merge side"; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD4 commands that merge and propose nothing are allowed, one whose literal '\$()' is git's subcommand too" "$SEEN" \
   " allow allow allow allow allow"
payload "$W" "git log $(/usr/bin/python3 -c 'print("$(date) " * 5000)') merge" > "$ROOT/substitutions.json"
read -r verdict ms < <(timed "$ROOT/substitutions.json")
is "AD5 so is one with 5,000 substitutions, within seconds" \
   "$verdict $([ "$ms" -lt 5000 ] && echo fast || echo "slow:${ms}ms")" "allow fast"
is "AD6 the splitter keeps an unquoted substitution in its word and marks the word, one that begins with it (L) apart from the rest (E), right after a separator too; cut, it ends the word" \
   "$(words expansions)" "$(printf '%s\n' 's:a O:; L:<() E:x$()y s:$() s:f O:() L:$(()) L:``' 's:x$ O:() s:y')"

echo "S. the guard never lazy-fetches"
# The hook runs outside the sandbox and the repository's configuration is writable from it. A
# partial clone fetches a missing object on demand, which runs the promisor remote's uploadpack
# command; git merge gone~1 makes the guard resolve a revision through a ref at a missing
# commit. The verdict stays a deny, and the marker is what the uploadpack command leaves.
PF="$ROOT/work/pf"; PM="$ROOT/pf-marks"; PO="$ROOT/remotes/pf.git"; mkdir -p "$PF" "$PM"
git init -q --bare "$PO"; git -C "$PF" init -q
printf 'one\n' > "$PF/a.txt"; git -C "$PF" add a.txt && git -C "$PF" commit -q -m init
git -C "$PO" fetch -q "$PF" "+refs/heads/main:refs/heads/main"
git -C "$PF" remote add origin "$PO"; git -C "$PF" fetch -q origin
git -C "$PF" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
printf '#!/bin/sh\ntouch "%s/uploadpack"\nexec git upload-pack "$@"\n' "$PM" > "$ROOT/pf-uploadpack"
chmod +x "$ROOT/pf-uploadpack"
git -C "$PF" config remote.origin.uploadpack "$ROOT/pf-uploadpack"
git -C "$PF" config remote.origin.promisor true
git -C "$PF" config remote.origin.partialclonefilter blob:none
git -C "$PF" config extensions.partialclone origin
printf '%s\n' 0123456789abcdef0123456789abcdef01234567 > "$PF/.git/refs/heads/gone"
is "S0 the fixture's ref names a commit that is not there, and resolving it fetches" \
   "$(git -C "$PF" rev-parse --symbolic-full-name 'gone~1' >/dev/null 2>&1; ls "$PM" | tr '\n' ' ')" "uploadpack "
for rev in 'gone~1' 'gone^' 'gone^{commit}'; do
  rm -f "$PM"/*
  d="$(decision "$PF" "git merge $rev")"
  is "S1 git merge $rev is denied as before" "$d" deny
  is "S2 and ran no uploadpack command" "$(ls "$PM" | tr '\n' ' ')" ""
done

echo "T. an approval must be whole (spec 2026-10-25 section 3.7)"
# gatebr: three commits ahead of main, published. A review is recorded the way xreview records
# one, plus the packet fields a receipt now carries.
GB="$ROOT/work/app-gatebr"; git -C "$W" worktree add -q -b gatebr "$GB" main
for i in 1 2 3; do
  printf 'g%s\n' "$i" > "$GB/g$i.txt"; git -C "$GB" add -A && git -C "$GB" commit -q -m "g$i"
  eval "GB$i=\$(git -C \"\$GB\" rev-parse HEAD)"
done
publish gatebr
# treview <nonce> <tip> <verdict> <target-json> <receipt-json>: a pending entry, then a receipt,
# for main...<tip>, each with the extra fields given.
treview() {
  local at t common
  at="$(L now)"; t="$(L normalize "$W" "main...$2" | jq -c --argjson x "$4" '. + $x')"
  common="$(printf '%s' "$t" | jq -r .repo)"
  L append "$common" "$(jq -nc --arg n "$1" --arg at "$at" --argjson t "$t" \
    '{v:2,kind:"pending",nonce:$n,dispatched_at:$at,checkpoint:"pre-merge",targets:[$t]}')" >/dev/null
  L append "$common" "$(jq -nc --arg n "$1" --arg at "$at" --arg v "$3" --argjson t "$t" --argjson rx "$5" \
    '{v:2,kind:"receipt",nonce:$n,dispatched_at:$at,checkpoint:"pre-merge",verdict:$v,findings:0,thread:"T1",turn:"u",tier:"",targets:[$t]} + $rx')" >/dev/null
}
TSW='{"framing":true,"fit":true,"delta":true,"omit_plans":true}'
treview t-gap "$GB3" approve '{"packet":"full","missing":["g1.txt"],"delta_from":null,"history":[],"plans_from":[]}' \
  "{\"switches\":$TSW,\"clean\":false,\"compacted\":false}"
is "T1 an approval whose reviewed_files left out a file keeps an MR creation closed" \
   "$(decision "$W" 'glab mr create -s gatebr -b main')" deny
is "T2 and the reason says the approval is not whole" \
   "$(reason "$W" 'glab mr create -s gatebr -b main' | grep -c 'the latest approval is not whole: ')" 1
treview t-root "$GB1" approve '{"packet":"full","missing":[],"delta_from":null,"history":[],"plans_from":[]}' \
  "{\"switches\":$TSW,\"clean\":true,\"compacted\":false,\"turn\":\"U1\"}"
treview t-link "$GB2" changes '{"packet":"delta","missing":[],"delta_from":"t-root","history":["U1"],"plans_from":[]}' \
  "{\"switches\":$TSW,\"clean\":true,\"compacted\":false,\"turn\":\"U2\"}"
treview t-head "$GB3" approve '{"packet":"delta","missing":[],"delta_from":"t-link","history":["U1","U2"],"plans_from":[]}' \
  "{\"switches\":$TSW,\"clean\":true,\"compacted\":false,\"turn\":\"U3\"}"
is "T3 a whole two-link delta chain (one link a changes verdict) opens an MR creation" \
   "$(decision "$W" 'glab mr create -s gatebr -b main')" allow
treview t-hole "$GB3" approve '{"packet":"delta","missing":[],"delta_from":"t-link","history":["U2"],"plans_from":[]}' \
  "{\"switches\":$TSW,\"clean\":true,\"compacted\":false,\"turn\":\"U4\"}"
is "T4 a later approval whose history lacks a chain turn closes it again" \
   "$(decision "$W" 'glab mr create -s gatebr -b main')" deny

echo "V. a command the shells read differently from one another, or from the gate"
# DEVREPO: a project whose default branch is develop, with an origin/main it has not merged. On
# develop, merging origin/main is no sync, while in W (on main) it is.
DEVORIGIN="$ROOT/remotes/dev.git"; DEVREPO="$ROOT/work/dev"
git init -q --bare "$DEVORIGIN"
mkdir -p "$DEVREPO/sub" && git -C "$DEVREPO" init -q && git -C "$DEVREPO" symbolic-ref HEAD refs/heads/develop
printf 'base\n' > "$DEVREPO/a.txt"; printf 'x\n' > "$DEVREPO/sub/s.txt"
git -C "$DEVREPO" add a.txt sub && git -C "$DEVREPO" commit -q -m init
git -C "$DEVREPO" remote add origin 'git@forge.example:acme/dev.git'
git -C "$DEVREPO" config "url.$DEVORIGIN.insteadOf" 'git@forge.example:acme/dev.git'
git -C "$DEVREPO" switch -q -c main; printf 'unmerged\n' > "$DEVREPO/m.txt"; git -C "$DEVREPO" add m.txt
git -C "$DEVREPO" commit -q -m "main moves on"; git -C "$DEVREPO" switch -q develop
git -C "$DEVORIGIN" fetch -q "$DEVREPO" '+refs/heads/*:refs/heads/*'
git -C "$DEVREPO" branch -q -D main; git -C "$DEVREPO" fetch -q origin
git -C "$DEVREPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
is "V1 the fixture: a sync in W is allowed, the same merge in the develop repository is denied" \
   "$(decision "$W" 'git merge --ff-only origin/main') $(decision "$DEVREPO" 'git merge --ff-only origin/main')" "allow deny"
# git changes directory physically, so -C link/.. is the link target's parent, not W.
ln -s "$DEVREPO/sub" "$W/link"
is "V2 -C through a symlink is resolved as git resolves it" \
   "$(decision "$W" 'git -C link/.. merge --ff-only origin/main')" deny
rm "$W/link"
# zsh reads +0 and -0 as directory-stack entries, so the cd does not go where the path says.
ln -s "$W" "$DEVREPO/+0"; ln -s "$W" "$DEVREPO/-0"
is "V3 a cd target starting with + is not plain" \
   "$(denies "$DEVREPO" 'cd +0 && git merge origin/main' 'Run the verb as a plain command')" 1
is "V4 nor one starting with -" \
   "$(denies "$DEVREPO" 'cd -0 && git merge origin/main' 'Run the verb as a plain command')" 1
rm "$DEVREPO/+0" "$DEVREPO/-0"
# zsh takes at most one digit before a redirection (81788>x is the word 81788, then >x); bash
# takes them all. The two readings differ in what the command is, so a gated verb is denied.
is "V5 a plain sync with a long descriptor is the word 81788 to zsh, a second ref" \
   "$(decision "$W" 'git merge origin/main 81788>/dev/null')" deny
is "V6 no shell takes a non-ASCII digit as a descriptor, so it is a second ref" \
   "$(decision "$W" 'git merge origin/main ٣>/dev/null')" deny
is "V8 where a merge option would take it as its value: hidden, not judged as one reading's merge" \
   "$(denies "$W" 'git merge -m 10>x feature' 'plain command of its own')" 1
is "V9 a command with no gated verb is untouched" \
   "$(decision "$W" 'echo hi 10>x') $(decision "$W" 'git log --oneline -1 10>x')" "allow allow"
is "V10 and a sync with one-digit descriptors" \
   "$(decision "$W" 'git merge --ff-only origin/main 2>&1') $(decision "$W" 'git merge --ff-only origin/main >/dev/null 2>&1')" "allow allow"
section_end; fi

# Section 2 leaves main moved on and feature rebased onto it, and the forge stubs answering for that head.
if [ -z "${REBASED:-}" ]; then
  printf 'm\n' > "$W/m.txt"; git -C "$W" add m.txt; git -C "$W" commit -q -m "main moves on, elsewhere"; publish main
  git -C "$FW" rebase -q main; publish feature
  REBASED="$(git -C "$W" rev-parse refs/remotes/origin/feature)"
  export MR_SHA="$REBASED" PR_SHA="$REBASED"
fi

# AZ: a checkout whose origin is an Azure DevOps SSH URL, reached through insteadOf like W's.
# develop is the destination, feat one change ahead; AZ stays on feat. Every az row names the
# bug it catches: the first nine ids follow the spec's table (section 9), A1-A10.
AZURL='git@ssh.dev.azure.com:v3/acme/Proj/Repo'
AZORIGIN="$ROOT/remotes/az.git"; AZ="$ROOT/work/az"
git init -q --bare "$AZORIGIN"
mkdir -p "$AZ" && git -C "$AZ" init -q
printf 'one\n' > "$AZ/a.txt"; git -C "$AZ" add a.txt && git -C "$AZ" commit -q -m init
git -C "$AZ" remote add origin "$AZURL"
git -C "$AZ" config "url.$AZORIGIN.insteadOf" "$AZURL"
git -C "$AZ" branch develop && git -C "$AZ" switch -q -c feat
printf 'two\n' >> "$AZ/a.txt"; git -C "$AZ" commit -q -am "edit a"
for b in main develop feat; do git -C "$AZORIGIN" fetch -q "$AZ" "+refs/heads/$b:refs/heads/$b"; done
git -C "$AZ" fetch -q origin

MK='[no Codex review]'
ok() { "$@" >/dev/null 2>&1 || _fail "fixture: $*" refused; }
ago() { /usr/bin/python3 -c 'import sys, datetime as d
print((d.datetime.now(d.timezone.utc) - d.timedelta(hours=float(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%S.%fZ"))' "$1"; }
# outage <repo> <range> [hours-ago]: one pending review of the range, dispatched that long ago
# (default now), and the unavailable entry xreview-ledger outage writes for its nonce.
outage() {
  local t at dat nonce common
  NREV=$((NREV + 1)); nonce="xr-test-$NREV"
  t="$(L normalize "$1" "$2")" || { echo "cannot normalize $2 in $1" >&2; return 1; }
  at="$(L now)"; dat="$at"; [ -z "${3:-}" ] || dat="$(ago "$3")"
  common="$(printf '%s' "$t" | jq -r .repo)"
  L append "$common" "$(jq -nc --arg n "$nonce" --arg at "$dat" --argjson t "$t" \
    '{v:2,kind:"pending",nonce:$n,dispatched_at:$at,checkpoint:"pre-merge",targets:[$t]}')" >/dev/null || return 1
  jq -nc --arg n "$nonce" --arg at "$at" --arg b "${2##*...}" \
    '{v:2,kind:"unavailable",nonce:$n,checkpoint:"pre-merge",branch:$b,unavailable_at:$at,error_class:"usageLimitExceeded"}' >> "$(L path "$1")"
}
# obranch <name>: a branch one unique change ahead of main, published.
obranch() {
  git -C "$W" switch -q -c "$1" main && printf '%s\n' "$1" > "$W/$1.txt" && git -C "$W" add "$1.txt" \
    && git -C "$W" commit -q -m "$1" && git -C "$W" switch -q main && publish "$1"
}
GHC='gh pr create --head ob1 --base main'; GLC='glab mr create --source-branch ob1 --target-branch main'
mergeall() {
  printf '%s|%s|%s' "$(PR_SHA=$REBASED decision "$W" "gh pr merge 9 --merge --match-head-commit $REBASED")" \
    "$(MR_SHA=$REBASED decision "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false")" "$(decision "$W" 'git merge feature')"
}

SHELLW='may expand or split'; STRAYW='not the value of any flag'
CATQ='"$(cat f)"'
shellcase() { # shellcase <cwd> <command> <message part>: deny/names the draft/names the reason
  printf '%s/%s/%s' "$(decision "$1" "$2")" "$(denies "$1" "$2" "$NEW")" "$(denies "$1" "$2" "$3")"
}
QUOTEW='backticks in double quotes'

if section; then
echo "Z. Azure PRs: creation is gated"
AZC='az repos pr create --organization https://dev.azure.com/acme --project Proj --repository Repo --source-branch feat --target-branch develop --draft true --title T --description D'
AZN='az repos pr create --source-branch feat --target-branch develop --draft true --title T --description D'
is "AZ-A2 an unreviewed creation is denied" "$(decision "$AZ" "$AZC")" deny
is "AZ-A2b and the reason gives the dispatch for the change az would propose" \
   "$(reason "$AZ" "$AZC" | grep -c -F 'xreview dispatch --checkpoint pre-merge --diff origin/develop...feat')" 1
review "$AZ" origin/develop...feat approve
is "AZ-A1 an approved change in the observed form is allowed" "$(decision "$AZ" "$AZC")" allow
is "AZ-A1b the same with --org" \
   "$(decision "$AZ" "${AZC/--organization/--org}")" allow
is "AZ-A1c the same naming none of the three" "$(decision "$AZ" "$AZN")" allow
is "AZ-A1d the source defaults to the current branch, the multi-value options take several words" \
   "$(decision "$AZ" 'az repos pr create --target-branch develop --title T --description line one line two --labels a b --work-items 1 2 --required-reviewers x@y.z')" allow
is "AZ-A1e from another directory through cd <path> &&" "$(decision "$ROOT" "cd $AZ && $AZN")" allow
is "AZ-A1f the organization as a visualstudio.com URL, the names in another case" \
   "$(decision "$AZ" 'az repos pr create --organization https://acme.visualstudio.com --project proj --repository REPO --source-branch feat --target-branch develop')" allow
is "AZ-A3 no --target-branch is denied, naming the flag" \
   "$(reason "$AZ" 'az repos pr create --source-branch feat --title T' | grep -c -F -- '--target-branch')" 1
is "AZ-A3b and it is a deny" "$(decision "$AZ" 'az repos pr create --source-branch feat --title T')" deny
is "AZ-A4 --auto-complete on create is denied by name" \
   "$(denies "$AZ" "$AZN --auto-complete true" '--auto-complete')" 1
is "AZ-A4b so is --bypass-policy" "$(denies "$AZ" "$AZN --bypass-policy true" '--bypass-policy')" 1
is "AZ-A4c an update is not this gate's, plain, reordered or in mixed case: a permissions.deny rule refuses the plain form" \
   "$(decision "$AZ" 'az repos pr update --id 7 --status completed') $(decision "$AZ" 'az --debug repos pr update --id 7 --status completed') $(decision "$AZ" 'az Repos PR UPDATE --id 7 --status completed')" \
   "allow allow allow"
is "AZ-A5 another project with the other two right is denied" \
   "$(decision "$AZ" "${AZC/--project Proj/--project Other}")" deny
is "AZ-A5b with the reason telling to name all three or none" \
   "$(reason "$AZ" "${AZC/--project Proj/--project Other}" | grep -c -F 'all three or none')" 1
is "AZ-A5c only --organization named is denied" \
   "$(decision "$AZ" 'az repos pr create --organization https://dev.azure.com/acme --source-branch feat --target-branch develop')" deny
is "AZ-A5d another organization is denied" \
   "$(decision "$AZ" "${AZC/dev.azure.com\/acme/dev.azure.com/other}")" deny
is "AZ-A5e an organization on another host is denied" \
   "$(decision "$AZ" "${AZC/https:\/\/dev.azure.com\/acme/https://tfs.example.com/acme}")" deny
is "AZ-A6 an unknown option is denied by name" \
   "$(denies "$AZ" "$AZN --subscription x" '--subscription')" 1
is "AZ-A6b so is --detect false" "$(decision "$AZ" "$AZN --detect false")" deny
is "AZ-A6c a value before any option" "$(decision "$AZ" 'az repos pr create develop --target-branch develop')" deny
is "AZ-A6d two --target-branch" "$(decision "$AZ" "$AZN --target-branch main")" deny
# az swaps a word @<path>, and a value name=@<path>, for the file's contents before it reads any
# option, so --description @f can carry --auto-complete. Each is denied naming @<path>; an @ inside
# a word (a mail address in a description) is no file and stays allowed.
AZAT=''
for c in '--title T @f' '--description @f' '--description=@f'; do
  AZAT="$AZAT$(denies "$AZ" "$AZN $c" '@<path>')"
done
is "AZ-A6e a word az reads from a file is denied, naming @<path>" "$AZAT" 111
is "AZ-A6f an @ inside a word is no file" \
   "$(decision "$AZ" "$AZN --description 'ping a@b.c'")" allow
git -C "$AZ" config remote.origin.url 'git@github.com:acme/repo.git'
is "AZ-A7 none named, an origin that is not Azure is denied" "$(decision "$AZ" "$AZN")" deny
is "AZ-A7b saying so" "$(reason "$AZ" "$AZN" | grep -c -F 'is not an Azure DevOps URL')" 1
git -C "$AZ" config remote.origin.url "$AZURL"
git -C "$AZ" config remote.origin.pushurl 'git@ssh.dev.azure.com:v3/acme/Proj/Other'
is "AZ-A7c a push URL that is not the fetch URL is denied" "$(decision "$AZ" "$AZN")" deny
is "AZ-A7d with the reason naming the push URL" "$(reason "$AZ" "$AZN" | grep -c -F 'push URL')" 1
git -C "$AZ" config --unset remote.origin.pushurl
# The three URL forms az reads, with and without a scheme or user: none named finds the project.
for u in 'ssh://git@ssh.dev.azure.com/v3/acme/Proj/Repo' 'ssh.dev.azure.com:v3/acme/Proj/Repo' \
         'https://acme@dev.azure.com/acme/Proj/_git/Repo' 'dev.azure.com/acme/Proj/_git/Repo' \
         'https://acme.visualstudio.com/Proj/_git/Repo'; do
  git -C "$AZ" config "url.$AZORIGIN.insteadOf" "$u"
  git -C "$AZ" config remote.origin.url "$u"
  is "AZ-A7e none named reads origin $u" "$(decision "$AZ" "$AZN")" allow
done
git -C "$AZ" config remote.origin.url "$AZURL"
git -C "$AZ" config "url.$AZORIGIN.insteadOf" "$AZURL"
is "AZ-A8 az with an option before repos is denied as reordered" \
   "$(decision "$AZ" "az --debug ${AZN#az }")" deny
is "AZ-A8b the reason gives az's plain form" \
   "$(reason "$AZ" "az --debug ${AZN#az }" | grep -c -F 'az repos pr create [options]')" 1
is "AZ-A8c and names no -R" "$(reason "$AZ" "az --debug ${AZN#az }" | grep -c -F -- '-R')" 0
is "AZ-A9 a quoted mention of the creation" "$(decision "$AZ" 'echo "az repos pr create"')" allow
is "AZ-A9c lazy create x: az inside another word" "$(decision "$AZ" 'lazy create x')" allow
is "AZ-A9d azure beside git" "$(decision "$AZ" 'ls azure && git status')" allow
is "AZ-A9e help is never gated" "$(decision "$AZ" 'az repos pr create --help')" allow
is "AZ-A9f listing PRs is not creating one" "$(decision "$AZ" 'az repos pr list')" allow
is "AZ-A9g an unquoted mention is a command word, as for glab and gh" \
   "$(decision "$AZ" 'echo az repos pr create')" deny
rm -f "$TRIP/xreview-guard.py.ran"
for c in 'ls azure && git status' 'az repos pr list' 'az account show' 'git update-index --refresh'; do
  payload /tmp "$c" | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
done
is "AZ-A9h none of those starts the helper" "$(tripped)" idle
payload /tmp 'az repos pr update --id 7 --title T' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "AZ-A9i an az update does not start it either" "$(tripped)" idle
is "AZ-A10 with the helper unrunnable, the front denies an az creation" \
   "$(fallback "$AZN")" deny
is "AZ-A10c while az account show stays allowed" "$(fallback 'az account show')" allow
is "AZ-A10d a truncated payload holding an az creation is denied" \
   "$(printf '%s' '{"tool_input":{"command":"az repos pr create --target-branch develop"},"cwd":"'"$AZ"'"' | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)" deny
# Fix round 1. az resolves its command words case-insensitively (az Repos PR CREATE reaches the
# handler), and the tool's own name too on a case-insensitive filesystem (AZ).
is "AZ-C1 mixed-case command words are read: an unreviewed creation is denied" \
   "$(decision "$AZ" 'az Repos PR Create --source-branch feat --target-branch main')" deny
is "AZ-C1b with the dispatch for the change" \
   "$(reason "$AZ" 'az Repos PR Create --source-branch feat --target-branch main' | grep -c -F 'origin/main...feat')" 1
is "AZ-C1c the verb in capitals" \
   "$(decision "$AZ" 'az repos pr CREATE --source-branch feat --target-branch main')" deny
is "AZ-C1d the tool's name in capitals" \
   "$(decision "$AZ" 'AZ repos pr create --source-branch feat --target-branch main')" deny
is "AZ-C1f an option before mixed-case words is reordered" \
   "$(decision "$AZ" 'az --debug Repos PR create --target-branch develop')" deny
rm -f "$TRIP/xreview-guard.py.ran"
payload /tmp 'az Repos PR CREATE --target-branch develop' | PINNED_PATH="$PATH" bash "$TRIP/xreview-guard.sh" >/dev/null 2>&1
is "AZ-C2 the fast path starts the helper for a mixed-case creation" "$(tripped)" ran
is "AZ-C3 with the helper unrunnable, a mixed-case creation is denied" \
   "$(fallback 'az Repos PR CREATE --target-branch develop')" deny
is "AZ-C3c while a mixed-case mention of another az command stays allowed" \
   "$(fallback 'az ACCOUNT show')" allow
is "AZ-C3d a truncated payload with a mixed-case creation is denied" \
   "$(printf '%s' '{"tool_input":{"command":"az Repos PR Create --target-branch develop"},"cwd":"'"$AZ"'"' | PINNED_PATH="$PATH" bash "$GUARD" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)" deny
# With none of the three named, az detects the project from origin's push URL, and from another
# remote's when its parser rejects that one: origin must then be the only remote.
git -C "$AZ" remote add other 'git@ssh.dev.azure.com:v3/other/Proj/Repo'
is "AZ-R1 none named, a second remote on another Azure organization is denied" \
   "$(decision "$AZ" "$AZN")" deny
is "AZ-R1b with the reason naming the remote as the message prints it, and the all-three form" \
   "$(reason "$AZ" "$AZN" | grep -c -F '(other)')$(reason "$AZ" "$AZN" | grep -c -F 'all three')" 11
is "AZ-R1c all three named stays allowed beside the second remote" "$(decision "$AZ" "$AZC")" allow
git -C "$AZ" remote remove other
is "AZ-R1d with origin alone again, none named is allowed" "$(decision "$AZ" "$AZN")" allow
# az takes a branch as refs/heads/<name> too.
is "AZ-H1 refs/heads/<name> branches are read as the names" \
   "$(decision "$AZ" 'az repos pr create --source-branch refs/heads/feat --target-branch refs/heads/develop')" allow
is "AZ-H1b and the dispatch names the plain range" \
   "$(reason "$AZ" 'az repos pr create --source-branch refs/heads/feat --target-branch refs/heads/main' | grep -c -F 'origin/main...feat')" 1
# The reason for a failed remote listing says so, and is a deny: git remote made to fail.
is "AZ-R2 a remote listing that fails is denied as unreadable, not as no other remotes" \
   "$(/usr/bin/python3 -I - "$HELPER" "$AZ" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1])
g = importlib.util.module_from_spec(spec)
spec.loader.exec_module(g)
real = g.run
g.run = lambda argv, *a, **k: None if argv[-1] == "remote" else real(argv, *a, **k)
try:
    g.az_check_project(sys.argv[2], [])
    print("allowed")
except g.Deny as d:
    print("unreadable" if "cannot be listed" in str(d) and "(none)" not in str(d) else str(d))
PY
)" unreadable

echo "AA. a Codex outage opens creation only, as a draft (spec 2026-12-01-autonomous-runs-design, entry 7)"
for b in ob1 ob25 obch obmv obnone obrest obrestap; do ok obranch "$b"; done
APPROVED='gh pr create --head feature --base main'
REBASED="$(git -C "$W" rev-parse refs/remotes/origin/feature)"
is "AA1 an approved change: a draft, no draft flag, --editor and a draft with --editor all allow" \
   "$(decision "$W" "$APPROVED --draft") $(decision "$W" "$APPROVED --title x") $(decision "$W" "$APPROVED") $(decision "$W" "$APPROVED --editor") $(decision "$W" "$APPROVED --draft --editor")" \
   "allow allow allow allow allow"
is "AA1b the approved merges allow too" "$(mergeall)" "allow|allow|allow"
ok outage "$W" origin/main...feature
ok outage "$W" origin/main...ob1
NEW='creation passes only as a draft'
is "AA2 gh pr create with --draft opens" "$(decision "$W" "$GHC --draft --body b")" allow
is "AA2b gh pr new, -d, -d with a title, --draft before and after the title, an escaped title" \
   "$(decision "$W" "${GHC/create/new} --draft --body b") $(decision "$W" "$GHC -d") $(decision "$W" "$GHC -d --title 'Add x'") $(decision "$W" "$GHC --title 'Add x' --draft") $(decision "$W" "$GHC --draft --title \"say \\\"x\\\"\"")" \
   "allow allow allow allow allow"
is "AA2c glab mr create --draft, with a title, before the description, and with -d as the description" \
   "$(decision "$W" "$GLC --draft --description d") $(decision "$W" "$GLC --draft --title 'Add x' --description d") $(decision "$W" "$GLC --description d --draft") $(decision "$W" "$GLC -d d --draft")" "allow allow allow allow"
is "AA2d an unquoted title with its spaces escaped and --draft: the title no longer matters" \
   "$(decision "$W" "$GHC --draft --title Add\\ x")" allow
AAD=''
for t in 'Add x' 'Add x [no Codex review]' '[no Codex review] x'; do
  AAD="$AAD $(decision "$W" "$GHC --title '$t'")/$(denies "$W" "$GHC --title '$t'" "$NEW")"
  AAD="$AAD $(decision "$W" "$GLC --title '$t'")/$(denies "$W" "$GLC --title '$t'" "$NEW")"
done
is "AA3 gh and glab with a title and no draft flag, the old marker title included: denied, naming the draft" \
   "$AAD" " deny/1 deny/1 deny/1 deny/1 deny/1 deny/1"
is "AA4 no draft flag: denied, naming the draft, for gh, glab and gh --fill" \
   "$(decision "$W" "$GHC")/$(denies "$W" "$GHC" "$NEW") $(decision "$W" "$GLC")/$(denies "$W" "$GLC" "$NEW") $(decision "$W" "$GHC --fill")/$(denies "$W" "$GHC --fill" "$NEW")" \
   "deny/1 deny/1 deny/1"
AAG=''
for c in "$GHC --draft=false" "$GHC --draft=0" "$GHC -d --draft" "$GHC --draft --draft" "$GHC -dd" "$GHC --draft=true" "$GHC -d=true" "$GHC --editor --draft" "$GHC -e -d" "$GHC -de" "$GHC --draft --title '$MK x' --editor"; do
  AAG="$AAG $(decision "$W" "$c")/$(denies "$W" "$c" "$NEW")"
done
is "AA5 gh: --draft=false, =0, =true, -d --draft, --draft twice, -dd, and --editor with a draft: denied, naming the draft" \
   "$AAG" " deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1"
AAL=''
for c in "$GLC -d d" "$GLC --description d" "$GLC --draft=false" "$GLC --draft --draft" "$GLC --wip" "$GLC --draft --wip" "$GLC --wip --draft" "$GLC --draft=true"; do
  AAL="$AAL $(decision "$W" "$c")/$(denies "$W" "$c" "$NEW")"
done
is "AA5b glab: -d is the description, --draft=false and =true, --draft twice, --wip alone or with --draft: denied, naming the draft" \
   "$AAL" " deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1"
is "AA5c a draft flag in a variable or with a substitution: denied" \
   "$(decision "$W" "$GHC --draft=\"\$D\"") $(decision "$W" "$GHC --draft=\"\$(x)\"") $(decision "$W" "$GLC --draft=\"\$D\"")" \
   "deny deny deny"
is "AA6 --editor and -e with a draft: denied, naming --editor and the draft" \
   "$(decision "$W" "$GHC --draft --editor")/$(denies "$W" "$GHC --draft --editor" '--editor')/$(denies "$W" "$GHC --draft --editor" "$NEW") $(decision "$W" "$GHC --draft -e")/$(denies "$W" "$GHC --draft -e" '--editor')/$(denies "$W" "$GHC --draft -e" "$NEW")" \
   "deny/1/1 deny/1/1"
# A word the shell may expand or split can hide a flag the gate never sees: gate the draft on
# words that are what the program receives.
AAS=''
for c in "$GHC --draft --body {b,--draft=false}" "$GHC --draft --body {b}" "$GHC --draft *" "$GHC --draft --title 'a [b]'" "$GHC --draft --title 'a?'" \
         "$GHC --draft --body $CATQ" "$GHC --draft --body \"\$B\"" "$GHC --draft --title '[no Codex review] x'"; do
  AAS="$AAS $(shellcase "$W" "$c" "$SHELLW")"
done
is "AA13 gh with --draft: a word holding { } * ? [ \$ or a backtick, a body from a substitution included, is denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
is "AA13a an unquoted substitution word-splits into words the gate cannot read as a plain command: denied, and the reason says to quote it" \
   "$(for c in "$GHC --draft --body \$(cat f)" "$GLC --draft --description \$(cat f)" "$GHC --draft --body \`cat f\`" "$GLC --draft --description \`cat f\`"; do printf '%s/%s ' "$(decision "$W" "$c")" "$(denies "$W" "$c" "$QUOTEW")"; done)" \
   "deny/1 deny/1 deny/1 deny/1 "
is "AA13b gh with --draft: a word that is no flag's value is denied, naming the draft and the reason" \
   "$(shellcase "$W" "$GHC --draft extra" "$STRAYW") $(shellcase "$W" "$GHC extra --draft" "$STRAYW") $(shellcase "$W" "$GHC --draft -- --draft=false" "$STRAYW")" \
   "deny/1/1 deny/1/1 deny/1/1"
is "AA13c gh with --draft: the body through a file is allowed, with or without a title" \
   "$(decision "$W" "$GHC --draft --body-file f") $(decision "$W" "$GHC --draft --body-file f --title 'Add x'") $(decision "$W" "$GHC -d -F f")" "allow allow allow"
AAS=''
for c in "$GLC --draft --description {d,--draft=false}" "$GLC --draft --description {d}" "$GLC --draft *" "$GLC --draft --title 'a [b]'" \
         "$GLC --draft --description \"\$B\"" "$GLC --draft --title $CATQ" "$GLC --draft --description '\$(cat f) x'" \
         "$GLC --draft --description '\$(cat \$F)'" "$GLC --draft --description '\$(cat *)'" "$GLC --draft --description '\$(rm f)'" "$GLC --draft --description '\$(cat f; rm g)'" "$GLC --draft --description '\$(cat -n)'" \
         "$GLC --draft --label '\$(cat f)'" "$GLC --draft --description $CATQ --title 'a [b]'" "$GLC --draft --description $CATQ --title \"\$(rm f)\"" "$GLC --draft --description \"\$(rm f)\"" "$GLC --draft --description \"\$(cat *)\"" "$GLC --draft --description \"\$(cat -n)\"" "$GLC --draft --description \"\$(cat f; rm g)\"" "$GLC --draft --description \"\$(cat \$F)\""; do
  AAS="$AAS $(shellcase "$W" "$c" "$SHELLW")"
done
is "AA14 glab with --draft: a brace, glob, bracket, any other substitution, or one that is not exactly \$(cat <path>) as a description's value is denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
section_end; fi

# Section 3 leaves AZ's change approved, AA's branches published, and an outage over feature and over ob1.
if [ -z "${NEW:-}" ]; then
  review "$AZ" origin/develop...feat approve
  for b in ob1 ob25 obch obmv obnone obrest obrestap; do ok obranch "$b"; done
  ok outage "$W" origin/main...feature
  ok outage "$W" origin/main...ob1
  NEW='creation passes only as a draft'
fi

if section; then
is "AA14b glab with --draft: a word that is no flag's value is denied, naming the draft and the reason" \
   "$(shellcase "$W" "$GLC --draft extra" "$STRAYW") $(shellcase "$W" "$GLC --draft --description d extra" "$STRAYW")" "deny/1/1 deny/1/1"
DESC_OK="$ROOT/desc-ok.txt"; DESC_RDY="$ROOT/desc-ready.txt"; DESC_SP="$ROOT/desc-space.txt"
printf 'What\n\nfix a/b, see /docs\n' > "$DESC_OK"; printf 'What\n/ready\n' > "$DESC_RDY"; printf 'x\n   /draft\n' > "$DESC_SP"
DOKQ="\"\$(cat $DESC_OK)\""; DRDYQ="\"\$(cat $DESC_RDY)\""; DSPQ="\"\$(cat $DESC_SP)\""; DNOQ="\"\$(cat $ROOT/no-such.txt)\""
is "AA14c glab with --draft: the description from a readable file is allowed, as --description, -d and --description=, before or after --draft" \
   "$(decision "$W" "$GLC --draft --description $DOKQ") $(decision "$W" "$GLC -d $DOKQ --draft") $(decision "$W" "$GLC --draft --description=$DOKQ") $(decision "$W" "$GLC --draft --description $DOKQ --title 'Add x'") $(decision "$W" "$GLC --draft --description 'fix a/b /c'")" \
   "allow allow allow allow allow"
NL=$'\n'
QUICK='quick action'
AAS=''
for c in "$GLC --draft --description '/ready'" "$GLC --draft --description '  /draft'" "$GLC --draft -d '/ready'" "$GLC --draft --description=/ready" "$GLC --draft --description 'What${NL}/ready'" \
         "$GLC --draft --description $DRDYQ" "$GLC -d $DSPQ --draft" "$GLC --draft --description=$DRDYQ" "$GLC --draft --description $DNOQ" "$GLC --draft --description=$DNOQ" \
         "$GLC --draft --description $DOKQ --description '/ready'" "$GLC --draft --description $DOKQ --description $DRDYQ" \
         "$GLC --draft --fill-commit-body" "$GLC --draft --template x" "$GLC --draft --description-file f"; do
  AAS="$AAS $(shellcase "$W" "$c" "$QUICK")"
done
is "AA14d glab with --draft: a description that may hold a GitLab quick action (a line starting with /, in the text or the file; an unreadable file; --fill, --template, --description-file) is denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
AAS=''
for c in "=x" "~-/x" "~+/x" "~root/x" "~"; do
  AAS="$AAS $(shellcase "$W" "$GLC --draft --description \"\$(cat $c)\"" "$SHELLW")"
done
is "AA14h glab: a description file named with = or a ~ form other than ~/ is denied: zsh reads another file than the guard" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
printf 'What\n' > "$ROOT/desc-home.txt"
is "AA14i but ~/<path> is read from the home directory" \
   "$(HOME="$ROOT" decision "$W" "$GLC --draft --description \"\$(cat ~/desc-home.txt)\"") $(HOME="$ROOT" decision "$W" "$GLC --draft --description \"\$(cat ~/no-such.txt)\"")" "allow deny"
is "AA14e the denial names what is wrong with the file: a line starting with /, or unreadable" \
   "$(denies "$W" "$GLC --draft --description $DRDYQ" 'has a line starting with /')/$(denies "$W" "$GLC --draft --description $DNOQ" 'cannot be read')" "1/1"
WHERE='is read only from'
printf 'What\n' > "$ROOT/hidden.key"; printf 'What\n' > "$ROOT/HIDDEN.PEM"; printf 'What\n' > "$ROOT/.env.production.local"
printf 'What\n' > "$ROOT/secrets.prod.yml"; printf 'What\n' > "$ROOT/real.key"; printf 'What\n' > "$ROOT/hard-src.txt"
ln -s /etc/hosts "$ROOT/link-out.md"; ln -s "$ROOT/real.key" "$ROOT/named.md"; ln "$ROOT/hard-src.txt" "$ROOT/hard.md"; mkdir "$ROOT/dir.md"
AAS=''
for f in /etc/hosts "$ROOT/link-out.md" "$ROOT/hidden.key" "$ROOT/HIDDEN.PEM" "$ROOT/.env.production.local" "$ROOT/secrets.prod.yml" \
         "$ROOT/named.md" "$ROOT/hard.md" "$ROOT/dir.md" "/private/tmp/claude-$(id -u)/bash-edit-diff/x.md"; do
  AAS="$AAS $(shellcase "$W" "$GLC --draft --description \"\$(cat $f)\"" "$WHERE")"
done
is "AA14j glab with --draft: the description file is read only as the sandbox would show it (a regular, single-link file under /private/tmp/claude-\$UID, outside bash-edit-diff, not named like a secret), else denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
# --fill and -f push this checkout's HEAD, so they reach the outage test only from a checkout whose
# HEAD is origin's head of the branch.
OBW="$ROOT/work/app-ob1"; ok git -C "$W" worktree add -q "$OBW" ob1
is "AA14g glab --fill and -f with the checkout on the source branch: denied, naming the draft and the reason" \
   "$(shellcase "$OBW" "$GLC --draft --fill" "$QUICK") $(shellcase "$OBW" "$GLC --draft -f" "$QUICK") $(decision "$OBW" "$GLC --draft")" "deny/1/1 deny/1/1 allow"
printf '/ready\n' > "$W/desc-rel.txt"
is "AA14f a relative path is read from the command's directory" \
   "$(decision "$W" "$GLC --draft --description \"\$(cat desc-rel.txt)\"")/$(denies "$W" "$GLC --draft --description \"\$(cat desc-rel.txt)\"" 'has a line starting with /')" "deny/1"
rm -f "$W/desc-rel.txt"
is "AA7 no merge passes on an outage: each is not an approval" \
   "$(mergeall)/$(PR_SHA=$REBASED denies "$W" "gh pr merge 9 --merge --match-head-commit $REBASED" 'not an approval')$(MR_SHA=$REBASED denies "$W" "glab mr merge 7 --sha $REBASED --auto-merge=false" 'not an approval')$(denies "$W" 'git merge feature' 'not an approval')" \
   "deny|deny|deny/111"
ok outage "$W" origin/main...obrest
RGL="glab api -X POST projects/acme%2Fapp/merge_requests -f source_branch=obrest -f target_branch=main"
RGH="gh api repos/acme/app/pulls -f head=obrest -f base=main"
is "AA8 the REST creates with draft=true are not an approval, and are denied" \
   "$(decision "$W" "$RGL -f draft=true")/$(denies "$W" "$RGL -f draft=true" 'not an approval') $(decision "$W" "$RGH -f draft=true")/$(denies "$W" "$RGH -f draft=true" 'not an approval')" \
   "deny/1 deny/1"
ok review "$W" origin/main...obrestap approve
is "AA8b with an approving receipt instead they pass" \
   "$(decision "$W" "${RGL//obrest/obrestap} -f draft=true") $(decision "$W" "${RGH//obrest/obrestap} -f draft=true")" "allow allow"
ok outage "$W" origin/main...ob25 25
is "AA9 an outage dispatched 25 hours ago opens nothing" \
   "$(decision "$W" "${GHC/ob1/ob25} --draft")/$(denies "$W" "${GHC/ob1/ob25} --draft" 'not within the last 24 hours')" "deny/1"
ok review "$W" origin/main...obch changes
ok outage "$W" origin/main...obch
is "AA9b nor does one after a changes receipt" \
   "$(decision "$W" "${GHC/ob1/obch} --draft")/$(denies "$W" "${GHC/ob1/obch} --draft" 'the latest verdict on this change is')" "deny/1"
ok outage "$W" origin/main...obmv
ok git -C "$W" switch -q obmv; printf 'moved\n' >> "$W/obmv.txt"; ok git -C "$W" commit -q -am moved; ok git -C "$W" switch -q main; ok publish obmv
is "AA9c nor does one once the branch head moved after the dispatch" \
   "$(decision "$W" "${GHC/ob1/obmv} --draft")/$(denies "$W" "${GHC/ob1/obmv} --draft" 'no full-range pre-merge review of this change is on record')" "deny/1"
NOREC='no full-range pre-merge review of this change is on record'
is "AA10 no entry at all: denied with today's reason, and no draft advice" \
   "$(decision "$W" "${GHC/ob1/obnone} --draft")/$(denies "$W" "${GHC/ob1/obnone} --draft" "$NOREC")/$(denies "$W" "${GHC/ob1/obnone} --draft" "$NEW")" \
   "deny/1/0"
is "AA10b the same for glab and az: a draft without an outage is denied with today's reason" \
   "$(decision "$W" "${GLC/ob1/obnone} --draft")/$(denies "$W" "${GLC/ob1/obnone} --draft" "$NOREC")/$(denies "$W" "${GLC/ob1/obnone} --draft" "$NEW") $(decision "$AZ" "az repos pr create --source-branch feat --target-branch main --draft")/$(denies "$AZ" "az repos pr create --source-branch feat --target-branch main --draft" "$NOREC")/$(denies "$AZ" "az repos pr create --source-branch feat --target-branch main --draft" "$NEW")" \
   "deny/1/0 deny/1/0"

AZB=feat2
ok git -C "$AZ" switch -q -c "$AZB" develop; printf 'three\n' >> "$AZ/a.txt"; ok git -C "$AZ" commit -q -am "edit a again"; ok git -C "$AZ" switch -q feat
ok git -C "$AZORIGIN" fetch -q "$AZ" "+refs/heads/$AZB:refs/heads/$AZB"; ok git -C "$AZ" fetch -q origin
ok outage "$AZ" "origin/develop...$AZB"
AZO="az repos pr create --organization https://dev.azure.com/acme --project Proj --repository Repo --source-branch $AZB --target-branch develop"
is "AA12 az repos pr create --draft opens, as does --draft true in either case and --draft=true" \
   "$(decision "$AZ" "$AZO --draft") $(decision "$AZ" "$AZO --draft true") $(decision "$AZ" "$AZO --draft True") $(decision "$AZ" "$AZO --draft=true") $(decision "$AZ" "$AZO --draft --title 'Add x'") $(decision "$AZ" "$AZO --title 'Add x' --draft true")" \
   "allow allow allow allow allow allow"
AAZ=''
for c in "$AZO" "$AZO --title 'Add x'" "$AZO --title '$MK x'" "$AZO -d '$MK x'" "$AZO --description d" "$AZO --draft false" "$AZO --draft=false" "$AZO --draft --draft" "$AZO --draft true --draft" "$AZO --draft yes" "$AZO --draft 1" "$AZO --draft=" "$AZO --draft true true"; do
  AAZ="$AAZ $(decision "$AZ" "$c")/$(denies "$AZ" "$c" "$NEW")"
done
is "AA12b az: no draft flag (a marked title or -d, the description, alone included), --draft false, =false, twice, yes, 1, empty, two values: denied, naming the draft" \
   "$AAZ" " deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1 deny/1"
is "AA12c az: a draft value in a variable or with a substitution: denied" \
   "$(decision "$AZ" "$AZO --draft \"\$D\"") $(decision "$AZ" "$AZO --draft=\"\$(x)\"")" "deny deny"
AAS=''
for c in "$AZO --draft --title {x,--draft=false}" "$AZO --draft --title {x}" "$AZO --draft *" "$AZO --draft --title 'a [b]'" \
         "$AZO --draft --description \"\$B\"" "$AZO --draft --title $CATQ" "$AZO --draft --description '\$(cat f) x'" \
         "$AZO --draft --description '\$(cat \$F)'" "$AZO --draft --description '\$(cat *)'" "$AZO --draft --description '\$(rm f)'" "$AZO --draft --labels '\$(cat f)'" "$AZO --draft --description a $CATQ" "$AZO --draft --description \"\$(rm f)\"" "$AZO --draft --description \"\$(cat *)\"" "$AZO --draft --description \"\$(cat -n)\"" "$AZO --draft --description \"\$(cat f; rm g)\"" "$AZO --draft --description \"\$(cat \$F)\""; do
  AAS="$AAS $(shellcase "$AZ" "$c" "$SHELLW")"
done
is "AA15 az with --draft: a brace, glob, bracket or substitution word, but a description's whole \$(cat <path>), is denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1 deny/1/1"
is "AA15a an unquoted substitution word-splits: denied, and the reason says to quote it" \
   "$(for c in "$AZO --draft --description \$(cat f)" "$AZO --draft --description \`cat f\`"; do printf '%s/%s ' "$(decision "$AZ" "$c")" "$(denies "$AZ" "$c" "$QUOTEW")"; done)" \
   "deny/1 deny/1 "
is "AA15b az with --draft: an option with more values than it takes is denied, naming the draft and the reason" \
   "$(shellcase "$AZ" "$AZO --draft --title a b" "$STRAYW") $(shellcase "$AZ" "$AZO --draft --squash a b" "$STRAYW") $(shellcase "$AZ" "$AZO --draft true yes" "$STRAYW")" "deny/1/1 deny/1/1 deny/1/1"
is "AA15c az with --draft: only --description=\"\$(cat <path>)\" is allowed, as are several plain description or label values: az reads a separate-word value that looks like an option as an option" \
   "$(decision "$AZ" "$AZO --draft --description=$DOKQ") $(decision "$AZ" "$AZO --draft --description a b") $(decision "$AZ" "$AZO --draft --labels a b") $(decision "$AZ" "$AZO --draft --description=$DOKQ --title 'Add x'")" \
   "allow allow allow allow"
AAS=''
for c in "$AZO --draft --description $DOKQ" "$AZO -d $DOKQ --draft" "$AZO --draft --description a $DOKQ"; do
  AAS="$AAS $(shellcase "$AZ" "$c" "$SHELLW")"
done
is "AA15d az with --draft: the separate-word description from a file, with --description or -d, is denied, naming the draft and the reason" \
   "$AAS" " deny/1/1 deny/1/1 deny/1/1"
is "AA15e the az refusal advises the = form, which is the one az passes" \
   "$(denies "$AZ" "$AZO --draft --description $DOKQ" '--description="$(cat')" 1
section_end; fi
sections_done

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
(( fail == 0 ))
