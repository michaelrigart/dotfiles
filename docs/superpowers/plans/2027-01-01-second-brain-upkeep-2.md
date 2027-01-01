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
  `tests/fixtures/agent-instructions/rules.tsv`, this plan, and in the spec its Status line and
  the decisions this increment records (9 and 10). Decision 10 adds
  `dot_local/bin/executable_vault-stale` and `tests/vault-stale.test.sh`.
- The six files end byte-identical to their state in `440fd029…^`: no rewording, in the revert
  or after it. The comparison of Task 1 is repeated on every later head and must print nothing.
  A verified defect in the restored text that cannot be fixed with those bytes kept is outside
  this plan: no head is accepted with it. It is a change to the spec, which says the texts return
  as reviewed, so it is decided and recorded under the spec's `## Decisions made without you` and
  reviewed at a `spec` checkpoint, and this plan is amended and reviewed again, before any such
  edit is made. Decision 10 of the spec is that case, and Task 2a holds its five fixes: from
  there on the comparison must show the lines of Task 2a's commits in `second-brain`,
  `autonomous-run`, `queue` and `rules.tsv`, and nothing else; `global.md` and `wt-line` stay
  byte-identical.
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

- [x] `git diff --stat 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf HEAD -- <the six files>` prints
  nothing: none changed since, so the revert applies cleanly.
- [x] `git revert --no-edit 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf`, then reword the subject to
  `Restore the skill texts: the second brain workflow is on`.
- [x] `git diff 440fd029280ecbf70eef1dbeeff6e2b488c9cfaf^ HEAD -- <the six files>` prints nothing.
- [x] `wc -l .chezmoitemplates/agents/global.md` reads 150 or less.
- [x] `./tests/agent-instructions.test.sh` passes, 502/502 expected.
- [x] Revert check of the pins, on one of them: change "Nothing is offered first" in the skill,
  see `sb-who-when` fail, restore it.

## Task 2: the change the way its user meets it, and the pre-merge run

**Depends on:** Task 1

- [x] `command chezmoi --source <checkout> cat ~/.claude/CLAUDE.md` shows the new Second brain
  line; `command chezmoi --source <checkout> cat ~/.agents/skills/second-brain/SKILL.md` (the
  target the source file deploys to) shows the restored skill.
- [x] `change-facts origin/feat/second-brain-upkeep...HEAD`: about 130 lines of instruction text
  and pins, no code; recorded for the final report.
- [x] `RUN_SH_LOCK_WAIT=600 ./tests/run.sh --changed=origin/feat/second-brain-upkeep`, on the
  runner's own lock: a first reading of what the revert does to the suites. A run that gives up
  on the lock is tried again; no other lock is used.

## Task 2a: the five fixes of decision 10

**Depends on:** Task 1. Added after the whole-range review of Task 3 found five defects; the spec
checkpoint approved decision 10 first. Each fix is one commit, and its pin or case fails before
the fix and passes after it.

**Files:** `dot_local/bin/executable_vault-stale`, `tests/vault-stale.test.sh`,
`dot_agents/skills/second-brain/SKILL.md`, `dot_claude/skills/autonomous-run/SKILL.md`,
`dot_claude/skills/queue/SKILL.md`, `tests/fixtures/agent-instructions/rules.tsv`.

- [x] **A project directly under `~/Code`.** Test first, in `tests/vault-stale.test.sh`: the
  refusal loop keeps `elsewhere-repo` and `.local/share/other` and gains a repository at the
  fixture's `Code` itself; new cases make a checkout at `Code/repo` match a `repo:f` entry and
  one at `Code/Org/sub/repo` match `Org/sub/repo:f`, and neither match another project's entry.
  See them fail. Then `project()` returns the main worktree's path under `~/Code` at any depth;
  `~/Code` itself and a path outside it still raise the same refusal. A checkout at
  `Code/dotfiles` gets that same refusal, with no message of its own, and the suite holds both
  directions: the chezmoi checkout matches a `dotfiles:f` entry, and the `Code/dotfiles`
  checkout exits 2 and prints no note for that entry. The header comment and the
  skill's `describes:` sentence name the project as `dotfiles` or the checkout's path under
  `~/Code`; pin `sb-describes` gets that term. `./tests/vault-stale.test.sh` passes.
- [x] **Who writes.** `second-brain`, Who and when: the top-level session writes, a line's or
  one working without a line, and a session without a queue note writes when its work is done.
  Pin `sb-who-when` follows. `second-brain`, Stale notes: with no repository, or on `not a git
  repository` or `not a checkout under ~/Code or the dotfiles`, the place has no project key:
  the notes are still written, the check is skipped and the final report says so; only another
  exit 2 means fix the call. `second-brain`, `describes:`: a note about files of a place without
  a project key gets no entry for them. Pins `sb-stale` and `sb-describes` follow.
- [x] **A dropped PR's notes.** `second-brain`, Report: the line's queue note also names the
  notes written or updated, under `Links`. Pin `sb-report` follows.
- [x] **A mandate that limits the vault.** `autonomous-run`, The end of a run: one sentence after
  the standing instruction, that a mandate whose `May touch` names the vault keeps its own limit.
  Pin `ar-end` gains the sentence.
- [ ] **Three corrections from the second whole-range review,** each a commit of its own, after
  decision 10's amended text passed its spec checkpoint. (1) `autonomous-run`: the sentence
  becomes "A mandate that names vault paths outside `Queue/`, or rules knowledge notes out, keeps
  its own limit."; pin `ar-end` follows, and the old sentence fails it. (2) `vault-stale`, test
  first: a submodule checked out under `Code/Org/repo` and a worktree of a bare repository
  `Code/Org/bare.git` each exit 2 with the place refusal and print nothing, though a note names
  the key the path arithmetic would give; see both fail; then `project()` refuses when the
  common git directory is not named `.git`. (3) `second-brain`, Stale notes: for commits made on
  the default branch itself, `--base <the commit the work started from>`; pin `sb-stale` follows.
- [x] **The never-store list in `queue`.** Beside `second-brain`: the list names people at
  customers too. Pin `q-beside` follows.
- [x] `./tests/agent-instructions.test.sh` passes; for each changed pin, the old text fails it.
  `global.md` still reads 150 lines. The renders of Task 2 are repeated for `second-brain`.

## Task 3: the records, the reviews and the pull request

**Depends on:** Task 2 and Task 2a

- [ ] Records commit: the spec's `**Status:**` stays `In progress` and names both increments'
  pull requests; the boxes of Tasks 1 to 3 that are done are ticked, and no other.
- [ ] On that commit: the byte comparison of Task 1 again, and `RUN_SH_LOCK_WAIT=600
  ./tests/run.sh --changed=origin/feat/second-brain-upkeep`. It passes only when the runner
  exits 0. Any other exit, an `INCONCLUSIVE:` row included, is not a pass: its cause is fixed and
  the run repeated. A cause this increment may not fix (an installed tool's version against a pin
  that is a safety boundary) leaves done-when 8 unmet: the pull request is not opened as passing.
  That case is a spec decision like the one under Global Constraints, recorded and reviewed at a
  `spec` checkpoint first, and it reaches the merge state as a `--check` with the row quoted.
- [ ] Whole-range review by `sp-architect`, then the pre-merge review with
  `--diff origin/feat/second-brain-upkeep...feat/second-brain-upkeep-2`. A fix commit repeats the
  comparison, the suite run and the review.
- [ ] Push, `merge-state` with `--hold "until #139 merges and this PR has a fresh review against
  the default branch"`, and `gh pr create --base feat/second-brain-upkeep`, assigned to Michael.

## Task 4: the vault, once the pull request is open

**Depends on:** Task 3

- [ ] The vault's `AGENTS.md` says what the `second-brain` skill says: notes are written unasked,
  in the folder and format it names, one per subject, the inbox only as fallback, and what
  `describes:` holds.
- [ ] `3. Areas/Dev Setup/Backups with BorgBase and Vorta.md` lists the sources of spec section 4,
  with one sentence on the dotfiles `wt` siblings.
- [ ] A note the check prints whose body this run may not edit (any note but `AGENTS.md` and the
  Backups note) is left as it is and named in the final report with what is stale in it.
- [ ] Every note under `3. Areas/Dev Setup/` that describes files of this repository and is
  downloaded gets `describes:`; a note that describes no file gets none (mandate decision 1); a
  note iCloud has not downloaded (empty, or errno 11) is left and named in the final report
  (mandate decision 2).
- [ ] `dot_local/bin/executable_vault-stale --base 983e65b930dc5d09c2f075d5700e79831010e88a` in
  the checkout; each note it prints is brought in line with both increments, inside the same
  limits. Notes it could not read go in the final report.

## Task 5: the last commit and the retarget, after #139 merges

**Depends on:** Task 3 for the watches; Task 4 for everything after them. The hold stays until
Task 4 is complete, also when #139 merges first.

- [ ] Once the pull request is open: watch #139 and this pull request (`queue-merge watch`).
- [ ] At `merged` for #139 and with Task 4 complete: `git fetch origin`, then check that
  `origin/main` holds the first increment (`git merge-base --is-ancestor` for a merge commit, or
  an empty `git diff origin/main origin/feat/second-brain-upkeep` over its files). Only then
  rebase onto `origin/main` if the branch is not already on it.
- [ ] The last commit: the spec's `**Status:**` becomes `Implemented`, naming both pull
  requests; the boxes of Tasks 4 and 5 that are done are ticked and the plan is marked completed.

The steps below follow the last commit, so they have no box; the pull request's merge state and
the line's queue note record them.

1. On that head: the byte comparison of Task 1, and `RUN_SH_LOCK_WAIT=600 ./tests/run.sh
   --changed=origin/main` (done-when 8), judged as in Task 3. Any later head change repeats both.
2. The whole-range review by `sp-architect` again, on that head against `origin/main`, then a
   fresh full-range pre-merge review with `--diff origin/main...feat/second-brain-upkeep-2`,
   whose range must hold this increment's commits only. `merge-state` gets that `sp-architect`
   run and its commit id.
3. After its approval: `git push origin feat/second-brain-upkeep-2`, with `--force-with-lease`
   when the branch was rebased, and `gh pr view --json headRefOid` must name the approved head.
4. Only then: the retarget to `main` and a new `merge-state` without the hold.
