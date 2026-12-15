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
# checks and fails closed on a gated shape. When it cannot run, each of them is refused.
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
# helper start, and a deny only while the helper cannot run.
spells_i() {
  local r
  shopt -s nocasematch
  spells "$@"; r=$?
  shopt -u nocasematch
  return $r
}
# Can the payload's text spell a tool and a verb?
candidate() {
  case "$payload" in *"\$'"*) return 0 ;; esac
  spells create new merge accept pulls graphql revert placeholder || { spells mr && spells for; } \
    || { spells api && [[ $payload =~ $pct ]]; } \
    || { spells_i az && spells_i repos && spells_i pr && spells_i create; } || return 1
  spells glab gh git || spells_i az
}
candidate || exit 0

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

# The helper could not run at all, so nothing has read the command. FAIL DIRECTION IS CLOSED: telling
# a call from a mention is the helper's work, so a command that can spell a tool and a verb is refused
# whatever it says. The payload also holds a description, which can neither open the gate nor make a
# command a candidate, so the command is taken out of it, still spelled as JSON. With no such string,
# or a failing jq, the whole payload is refused.
if cmd=$(printf '%s' "$payload" | jq -e '.tool_input.command | strings' 2>/dev/null); then
  case "$cmd" in *XREVIEW_GUARD=off*) exit 0 ;; esac
  payload=$cmd
  candidate || exit 0
fi
reason="Pre-merge gate: the gate's check could not run ($helper exited $rc), so this command, which may propose or merge a change, is refused. Restore the helper (chezmoi apply)."
printf '%s' "$reason" | jq -Rs \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:.}}' 2>/dev/null \
  || printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Pre-merge gate: the check could not run, so this command is refused."}}'
exit 0
