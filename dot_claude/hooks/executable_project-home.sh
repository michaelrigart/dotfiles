#!/usr/bin/env bash
# SessionStart hook: tells the agent when the session's project lives on another machine than this
# one (spec 2026-11-30-project-homes, Agents), so it does not edit or commit in a copy that is not
# the working copy. The rule is zsh's _code_home, called through the functions file, so it lives in
# one place: ~/.config/code/config.json names each project's home machine.
#
#   - a project whose home is another machine: one line of context saying so;
#   - a config file that is not the expected shape: one line of context quoting the problem;
#   - everything else (home here, no file, a directory outside ~/Code or a repository, no jq, git
#     or functions file, an unreadable computer name): nothing.
#
# Read-only. Fails open and silent on every error: stdout and stderr stay empty and it exits 0, so
# a broken hook costs the warning, never the session.
# Runs outside the sandbox, so it resolves nothing a sandboxed command can write (spec
# 2026-10-16, sandbox write boundary). PINNED_PATH is for the suites only.
PATH=${PINNED_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin}; export PATH
set -uo pipefail
exec 2>/dev/null

funcs="$HOME/.config/zsh/functions"
command -v jq >/dev/null 2>&1 || exit 0
[ -r "$funcs" ] || exit 0
payload=$(cat) || exit 0
cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty') || exit 0
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0

# -f: no startup files. The answer is one marked line on stdout; _code_home's complaint goes to
# stderr, which is folded in so a broken file can be quoted.
out=$(/bin/zsh -f -c 'source "$HOME/.config/zsh/functions" && _code_home "$1" && print -r -- "project-home: $_CODE_HOME $_CODE_THIS"' _ "$cwd" 2>&1)
rc=$?

case $rc in
  0)
    line=$(printf '%s\n' "$out" | sed -n 's/^project-home: //p' | head -1)
    read -r home this <<EOF
$line
EOF
    [ -n "${home:-}" ] && [ -n "${this:-}" ] && [ "$home" != "$this" ] || exit 0
    msg="This project lives on $home; this copy on $this is not the working copy: do not edit or commit here. wt and dev run from here open on $home, so open a line with wt as usual; if that hand-over fails, report it to Michael."
    ;;
  2)
    line=$(printf '%s\n' "$out" | sed -n 's/^code-home: //p' | head -1)
    [ -n "$line" ] || exit 0
    msg="Project homes: $line"
    ;;
  *) exit 0 ;;
esac

jq -cn --arg m "$msg" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}' || exit 0
exit 0
