#!/usr/bin/env bash
# PreToolUse(Bash) guard for the pre-merge cross-review gate.
#
# Enforces the one part of the cross-review workflow that prose cannot: that nothing is
# proposed or merged without an approving pre-merge Codex review of exactly that change. A
# skipped review is otherwise indistinguishable from one that found nothing.
# Design: docs/superpowers/specs/2026-10-02-xreview-receipt-binding-design.md, section 3.6.
#
# Gated: MR/PR creation and agent-run merges - glab mr create|new|merge|accept, gh pr
# create|new|merge, az repos pr create, their REST forms through glab api / gh api, and a local
# git merge into the default branch. Each opens only when the latest full-range pre-merge
# review of that exact change, for that destination, approved it. GraphQL mutations that create or merge, glab mr
# for and gh pr revert are denied outright. The change is named by a content fingerprint, so
# any content change after the approval closes the gate again, while a clean rebase keeps it
# open. The receipts live in one ledger per repository, shared by all its worktrees
# (xreview-ledger.py beside this file).
#
# This shell front is the fast path. The hook fires on EVERY Bash call, so a payload that
# names none of create, new, merge, accept, pulls, graphql, revert or placeholder (nor mr together with
# for, nor api together with a percent-escape such as m%65rge, nor create in any letter case
# together with az, repos and pr), or none of glab, gh, git or az, costs no subprocess at all. It matches each
# word as the raw JSON payload can spell it, with quotes, backslashes and line continuations
# allowed between its letters: g''it, mer""ge and mer\<newline>ge all name their verb. A payload holding an ANSI-C $'...' string, which can
# spell any word with escapes, always goes on.
# Everything else goes to xreview-guard.py beside this file, which owns the grammar and the
# checks and fails closed on a gated shape.
#
# The bypass is XREVIEW_GUARD=off, for Michael's explicit use only: in this hook's
# environment, or anywhere in the command (the only place a model can write it).
#
# Bash 3.2 compatible (macOS system bash).
# Runs outside the sandbox, so it resolves nothing a sandboxed command can write (spec
# 2026-10-16, sandbox write boundary). PINNED_PATH is for the suites only.
PATH=${PINNED_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin}; export PATH
set -uo pipefail
set -f

[ "${XREVIEW_GUARD:-}" = "off" ] && exit 0

payload=$(cat)
[ -n "$payload" ] || exit 0

# Between two letters of a word the JSON payload may hold a single quote, or an escaped double
# quote, backslash or newline (\" \\ \n): g is that gap. One [[ =~ ]] per word keeps this
# linear; a ${payload//...} substitution is quadratic in bash 5 and far worse in bash 3.2,
# which leaves a large command without a decision inside the hook's time limit.
g="('|\\\\[\"\\\\n])*"
pct='%[0-9A-Fa-f][0-9A-Fa-f]'
spells() {
  local word re i
  for word in "$@"; do
    re=${word:0:1}
    for (( i = 1; i < ${#word}; i++ )); do re="$re$g${word:i:1}"; done
    [[ $payload =~ $re ]] && return 0
  done
  return 1
}
# az reads its command words case-insensitively (az Repos PR CREATE), and on a case-insensitive
# filesystem the tool's name too (AZ), so its words are matched without regard to case. az is
# matched as a substring on purpose, like gh and git: a word such as lazy beside create costs a
# helper start, never a deny.
spells_i() {
  local r
  shopt -s nocasematch
  spells "$@"; r=$?
  shopt -u nocasematch
  return $r
}
case "$payload" in
  *"\$'"*) ;;
  *) spells create new merge accept pulls graphql revert placeholder || { spells mr && spells for; } \
       || { spells api && [[ $payload =~ $pct ]]; } \
       || { spells_i az && spells_i repos && spells_i pr && spells_i create; } || exit 0
     spells glab gh git || spells_i az || exit 0 ;;
esac

py=/usr/bin/python3
[ -x "$py" ] || py=python3
helper="$(dirname "$0")/xreview-guard.py"
verdict=$(printf '%s' "$payload" | "$py" "$helper" 2>/dev/null)
rc=$?
if [ -n "$verdict" ]; then
  printf '%s\n' "$verdict"
  exit 0
fi
[ "$rc" -eq 0 ] && exit 0

# The helper could not run at all. FAIL DIRECTION IS CLOSED for a command that may propose or
# merge: glab/gh with mr, pr or api, git with merge, or az with repos and pr, as whole words in
# that order, anywhere in the command: a newline between them may be a quoted one. The text is
# read with quotes and backslashes dropped, once with every backslash-newline joined and once
# without, each reading on a line of its own, so neither a fused redirection (git>log merge), a
# continuation (git \<newline>merge) nor a backtick hides the verb. The az words are read without
# regard to case. A $'...' string can spell any word and is not decoded here, so a command holding
# one is refused, and so is every command when a text tool fails: that is no miss. Anything else is
# allowed.
refuse=0
cmd=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null) || { cmd=$payload; refuse=1; }
case "$cmd" in *XREVIEW_GUARD=off*) exit 0 ;; esac
crude='\b(glab|gh)\b.*\b(mr|pr|api)\b|\bgit\b.*\bmerge\b'
crude_az='\baz\b.*\brepos\b.*\bpr\b'
case "$cmd" in *"\$'"*) refuse=1 ;; esac
joined=$(printf '%s\n' "$cmd" | awk '{ if (sub(/\\$/, "")) printf "%s", $0; else print }' | tr '\n' ' ') || refuse=1
written=$(printf '%s\n' "$cmd" | tr '\n' ' ') || refuse=1
text=$(printf '%s\n' "$joined" "$written" | tr -d "'\"\\\\") || refuse=1
# Only grep's 1 means no match; any other status is a failure, which counts as a find. grep reads all
# its input (no -q): an early match would end printf with SIGPIPE or, where that is ignored, with a 1.
finds() { printf '%s\n' "$text" | grep "$@" >/dev/null; [ $? -ne 1 ]; }
if [ "$refuse" = 1 ] || finds -E "$crude" || finds -Ei "$crude_az"; then
  reason="Pre-merge gate: the gate's check could not run ($helper exited $rc), so this command, which may propose or merge a change, is refused. Restore the helper (chezmoi apply)."
  printf '%s' "$reason" | jq -Rs \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:.}}' 2>/dev/null \
    || printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Pre-merge gate: the check could not run, so this command is refused."}}'
fi
exit 0
