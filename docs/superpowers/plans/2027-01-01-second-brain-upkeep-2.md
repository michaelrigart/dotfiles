# The second brain stays filled and true, increment 2: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does every task itself: the increment is one revert and its checks. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** the workflow of the signed spec is turned on: the skill texts that increment 1 wrote,
had reviewed and then took out are back, and once the PR is open the vault says the same.

**Architecture:** no code. One `git revert` of commit `440fd029280ecbf70eef1dbeeff6e2b488c9cfaf`
restores six files to what the first branch's reviews approved; the vault edits follow the PR, as
the rule they introduce says.

**Spec:** `docs/superpowers/specs/2026-12-31-second-brain-upkeep-design.md`, Increments, item 2.

**Base:** `origin/feat/second-brain-upkeep` at `86894e21357a2bd06dcd53dbeb67b5b22046b5fd`
(stacked; its pull request is #139).

## Global Constraints

- In the repository only these change: `.chezmoitemplates/agents/global.md`,
  `dot_agents/skills/second-brain/SKILL.md`, `dot_claude/skills/autonomous-run/SKILL.md`,
  `dot_claude/skills/queue/SKILL.md`, `dot_claude/skills/wt-line/SKILL.md`,
  `tests/fixtures/agent-instructions/rules.tsv`, this plan and the spec's Status line.
- The six files end byte-identical to their state in `440fd029…^`: no rewording on the way. A
  finding on the restored text is fixed as its own commit after the revert.
- `global.md` stays within 150 lines; the spec's `## Mandate` section is not edited.
- In the vault only what the mandate's `May touch` names, and only once the PR is open: `AGENTS.md`,
  `3. Areas/Dev Setup/Backups with BorgBase and Vorta.md`, the `describes:` field of notes under
  `3. Areas/Dev Setup/`, this line's own `Queue/` notes. No rename, move or delete, no other body.
- The repository is public: nothing private in tracked text, no tool named as author.
- `weekly-research` is not run for real, and `tests/live-weekly-research.test.sh` is not run.

## Review Focus

1. Does the revert restore all six files, and nothing else, to the reviewed state?
2. Do the restored pins in `rules.tsv` still match the restored text (the suite was 502/502)?
3. Does any text merged into the lower branch after `440fd029…` contradict the restored rules?
4. Are the vault steps inside the mandate's `May touch`, and after the PR?

---

## Task 1: restore the skill texts

**Depends on:** nothing

**Files:** the six named above.

- [ ] `git diff --stat 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf HEAD -- <the six files>` prints
  nothing: none changed since, so the revert applies cleanly.
- [ ] `git revert --no-edit 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf`, then reword the subject to
  `Restore the skill texts: the second brain workflow is on`.
- [ ] `git diff 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf^ HEAD -- <the six files>` prints nothing.
- [ ] `wc -l .chezmoitemplates/agents/global.md` reads 150 or less.
- [ ] `./tests/agent-instructions.test.sh` passes, 502/502 expected.
- [ ] Revert check of the pins, on one of them: change "Nothing is offered first" in the skill,
  see `sb-who-when` fail, restore it.

## Task 2: the change the way its user meets it, and the pre-merge run

**Depends on:** Task 1

- [ ] `command chezmoi --source <checkout> cat ~/.claude/CLAUDE.md` shows the new Second brain
  line; `command chezmoi --source <checkout> cat ~/.agents/skills/second-brain/SKILL.md` (the
  target the source file deploys to) shows the restored skill.
- [ ] `change-facts origin/feat/second-brain-upkeep...HEAD`: about 130 lines of instruction text
  and pins, no code; recorded for the final report.
- [ ] `RUN_SH_LOCK=/tmp/claude-501/tests-run.second-brain-2.lock ./tests/run.sh
  --changed=origin/feat/second-brain-upkeep` (the default lock is held by another checkout's run
  since 30 December, which this line leaves alone). `xreview-guard-cli` reading `INCONCLUSIVE` on
  its `gh` version pin is not a regression.

## Task 3: the records, the reviews and the pull request

**Depends on:** Task 2

- [ ] Final commit: the spec's `**Status:**` becomes `Implemented`, naming #139 and this branch's
  pull request; this plan's boxes are ticked and it is marked completed.
- [ ] Whole-range review by `sp-architect`, then the pre-merge review with
  `--diff origin/feat/second-brain-upkeep...feat/second-brain-upkeep-2`.
- [ ] Push, `merge-state` with `--hold "until #139 merges and this PR has a fresh review against
  the default branch"`, and `gh pr create --base feat/second-brain-upkeep`, assigned to Michael.

## Task 4: the vault, once the pull request is open

**Depends on:** Task 3

- [ ] The vault's `AGENTS.md` says what the `second-brain` skill says: notes are written unasked,
  in the folder and format it names, one per subject, the inbox only as fallback, and what
  `describes:` holds.
- [ ] `3. Areas/Dev Setup/Backups with BorgBase and Vorta.md` lists the sources of spec section 4,
  with one sentence on the dotfiles `wt` siblings.
- [ ] Every note under `3. Areas/Dev Setup/` that describes files of this repository and is
  downloaded gets `describes:`; a note that describes no file gets none (mandate decision 1); a
  note iCloud has not downloaded (empty, or errno 11) is left and named in the final report
  (mandate decision 2).
- [ ] `dot_local/bin/executable_vault-stale --base 983e65b930dc5d09c2f075d5700e79831010e88a` in
  the checkout; each note it prints is brought in line with both increments, inside the same
  limits. Notes it could not read go in the final report.

## Task 5: after #139 merges

**Depends on:** Task 3

- [ ] Watch #139 and this pull request (`queue-merge watch`). At `merged` for #139: rebase onto
  `origin/main` if needed, a fresh full-range pre-merge review against `origin/main`, then the
  retarget and a new `merge-state` without the hold.
