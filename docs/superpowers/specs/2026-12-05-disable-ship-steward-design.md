# Claude Code's `/ship` and `/steward` stay off

**Status:** Implemented — the pull request from branch `feat/disable-ship-steward`; done when 4
is Michael's look after the merge and `chezmoi apply`

**Sign-off:** Michael, 2026-12-05, in the line's own pane: "continue, I follow your
recommendations", to the spec as presented at `956a85f`, after `sp-architect`'s spec review
(standing in for Codex, whose dispatch `xr-1796502631-dff01b4e` is recorded unavailable) approved
it in round 2.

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
  4. One look by Michael after the merge and `chezmoi apply`, in a session started afterwards:
     neither the built-in `/ship` nor `/steward` is in the `/` menu, and typing either starts
     nothing. The PR lists this under `After merge` and as a check by hand.
- **May touch.** This repository: `dot_claude/modify_private_settings.json`,
  `tests/claude-settings.test.sh` and `docs/superpowers/` (this spec and its plan); and the queue
  folder in the vault. Not the managed policy (`.scripts/claude-managed-settings.json` or its
  installer), and no deployed file: `~/.claude/settings.json` changes only at Michael's apply.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A reviewer asks for the keys in the managed policy as well. That is outside `May touch`, so I
     record it under Rulings and do not build it.
  2. The installed Claude Code changes the variable's name or the two skill names before the PR.
     I follow the installed binary's own help text and record the change as a decision.

## Why

The docs (https://code.claude.com/docs/en/ship-command.md, "Permission rules and hooks that apply
to /ship and /steward") describe two kinds of steps:
- **`/ship`'s own steps.** Claude Code runs its own commit, push and pull request commands outside
  the sandbox, and neither auto mode's check nor `PreToolUse` hooks run for them. That skips the
  forge guard, the push guard and the xreview pre-merge gate.
- **During a watch.** Claude writes its fetches, merges, commits and pushes as
  `git -c core.hooksPath=/dev/null …`, so no git hook runs. That skips the global pre-push secret
  scan, on a public repository. A watch also merges the base branch into the branch, and it is told
  to merge other people's pushes too.

Michael's lines already watch their own CI and fix review findings with every guard in place, so
these commands add little.

## Design

There are two layers. Both are forced on every apply, and either one alone turns the commands off.
- **`env.CLAUDE_CODE_DISABLE_SHIP = "1"`** goes in the owned `env` object, which replaces the live
  `env` wholesale. The variable needs v2.1.331 or later; 2.1.337 is installed. The binary's own
  help text says it works "in your shell or under "env" in a settings file" and "turns off both
  built-in commands, /ship and /steward".
- **`skillOverrides`: `"ship-local": "off"` and `"steward": "off"`.** These are forced entry by
  entry, like the synced skills already there; other live overrides are carried. `ship-local` is
  the skill behind `/ship`. At user level, entries match skill names only, so the alias `ship`
  would match nothing. The binary's hint tells users to put `"ship-local": "off"` in
  `~/.claude/settings.json`. This layer still holds if a release drops the variable.

**Rejected:** the managed policy; `disableBundledSkills`; a `Bash(git push *)` deny rule.

## Decisions made without you

1. **Spec review by `sp-architect`.** Codex's spec dispatch `xr-1796502631-dff01b4e` ended out of
   usage (until 2026-12-10), recorded unavailable. Options: wait for Codex, or let `sp-architect`
   review in its place as the cross-review skill allows. Taken: `sp-architect`, cold; round 1 asked
   for four changes, round 2 approved `956a85f`. Reverse: have Codex review the spec when it is back.
2. **Plan review by `sp-architect`.** Codex's plan dispatch `xr-1796503562-14377f91` ended out of
   usage too, recorded unavailable. Taken, as in 1: `sp-architect` reviews the plan cold. Reverse:
   have Codex review the plan when it is back.
