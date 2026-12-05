# Claude Code's `/ship` and `/steward` stay off

**Status:** In progress — branch `feat/disable-ship-steward`

**Sign-off:** pending

**Size:** about 12 lines of non-test code, all in `dot_claude/modify_private_settings.json`: one
`env` entry, two `skillOverrides` entries, and the comments that say why. The suite grows by about
15 lines in `tests/claude-settings.test.sh`. One increment. The line count makes this a small
change, but it gets a spec because it changes the guard layer.

**Provisioning:** none — the settings file deploys with `chezmoi apply`; no machine setup.

## Mandate

- **Goal.** Turn off `/ship` and `/steward` in every Claude Code session on every machine that
  applies these dotfiles, and keep them off: each `chezmoi apply` sets them off again.
- **Done when.**
  1. The rendered `~/.claude/settings.json` has `env.CLAUDE_CODE_DISABLE_SHIP` set to `"1"`, and
     `skillOverrides` sets `ship-local` and `steward` to `"off"`. This holds for a bare file, and for
     a live file that sets any of the three to something else.
  2. `tests/claude-settings.test.sh` asserts all three. It passes, and it fails again when any of
     the three lines is removed from the modify script.
  3. `./tests/run.sh --changed` passes, with totals reported as passed/total.
  4. Check by hand in the PR: in a fresh session after `chezmoi apply`, typing `/ship` or
     `/steward` offers neither command, and the session's skill list names neither.
- **May touch.** In this repository: `dot_claude/modify_private_settings.json`,
  `tests/claude-settings.test.sh`, and this spec. It must not touch the managed policy
  (`.scripts/claude-managed-settings.json` or its installer), any deployed file, or
  `~/.claude/settings.json`.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A reviewer asks for the keys in the managed policy as well. That is outside `May touch`, so I
     record it under Rulings and do not build it.
  2. The installed Claude Code changes the variable's name or the two skill names before the PR.
     I follow the installed binary's own help text and record the change as a decision.

## Why

During a watch, `/ship` and `/steward` run their own git fetches, merges, commits and pushes, with
`core.hooksPath=/dev/null`. They run these outside the sandbox. Neither auto mode's check nor
`PreToolUse` hooks apply to them (https://code.claude.com/docs/en/ship-command.md, the table
"Permission rules and hooks that apply to /ship and /steward"). That skips the global pre-push
secret scan, on a public repository; the forge guard; and the xreview pre-merge gate. On GitLab,
a watch also merges the base branch and other people's commits into the branch, then pushes the
result. Michael's lines already watch their own CI and fix review findings with every guard in
place, so these commands add little.

## Design

There are two layers. Each one is enough on its own on 2.1.337. Both are forced on every apply.

- **`env.CLAUDE_CODE_DISABLE_SHIP = "1"`** goes in the owned `env` object. That object replaces the
  live `env` wholesale, so the value cannot drift. The docs require v2.1.331 or later; 2.1.337 is
  installed. The binary's own help text says the variable works "in your shell or under "env" in a
  settings file", and that it turns off both `/ship` and `/steward`.
- **`skillOverrides`: `"ship-local": "off"` and `"steward": "off"`.** These are forced entry by
  entry, like the synced skills already listed there. Every other live override is carried.
  `ship-local` is the skill behind `/ship`. At user level, entries match skill names only, so the
  alias `ship` would match nothing. `"off"` hides a skill from the model and from the `/` menu.
  This layer still holds if a later release drops or renames the variable.

**Rejected:** the managed policy; `disableBundledSkills`; a `Bash(git push *)` deny rule.
