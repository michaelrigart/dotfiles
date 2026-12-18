# Little Snitch rules command Implementation Plan (increment 2)

> **For agentic workers:** run it with the `plan-run` skill. Steps use checkbox (`- [ ]`)
> syntax for tracking.

> **Executed 2026-12-18.** Tasks 1 to 3 and Task 4 Steps 1 and 2 are done; do not run them again.
> Task 4 Steps 3 to 6 are the finish, which the line that ran this plan carries out.

**Goal:** Increment 2 of the Little Snitch agent access: the command `little-snitch-rules`, its
Claude Code settings, the README procedure and the `little-snitch-rules` checklist row, in a PR
stacked on increment 1 (`feat/little-snitch-agent-access`).

**Spec:** `docs/superpowers/specs/2026-12-18-little-snitch-agent-access-design.md` (signed at
d385025; Increments, 2). **Increment 1's plan:** `2026-12-18-little-snitch-agent-access.md`; its
Global Constraints and Review Focus bind this plan too, with the branch name
`feat/little-snitch-rules`.

**Size:** about 690 lines of non-test code (the spec's estimate for this increment). Past 1035
(half again), split it as a decision made without Michael.

## Not this line's

The pre-authorised actions belong to increment 1's line. This line never runs
`little-snitch-rules` against the real helper, `sudo`, the installer for real, or an `op` write.
Every run of the command below is a copy whose `HELPER` line names a stub.

## Tasks

### Task 1: The parts built in increment 1's line

**Depends on:** none. **Who:** the controller. **Review:** done there (task reviews); the
whole-branch review of Task 4 covers them again.

- [x] **Step 1.** `git revert --no-commit 23314d9`, committed as `Add little-snitch-rules, its
  Claude Code settings and the README procedure` (a6bca36). It restores, unchanged:
  - increment 1's plan Task 3: `dot_local/bin/executable_little-snitch-rules`,
    `tests/little-snitch-rules.test.sh`, `tests/subjects/little-snitch-rules.tsv`;
  - Task 4 without its `AGENTS.md` sentence: `dot_claude/modify_private_settings.json`,
    `tests/claude-settings.test.sh`, `.chezmoitemplates/agents/claude-code.md`, the
    `cc-excluded-tools` row of `tests/fixtures/agent-instructions/rules.tsv`;
  - Task 5: the README's `### Little Snitch` section and `tests/readme-little-snitch.test.sh`.

Rulings carried over from the task reviews, no code:

- The lock's regular-file check cannot be reached on macOS; kept because the plan names it.
- A signal between the open state and the timer's start leaves an open restore with no timer;
  nothing has been restored and `rollback <n>` clears it.
- A private auto-mode rule that begins with "Running `little-snitch-rules`" would be dropped on
  every apply; theoretical, and the delete rule has the same design.

### Task 2: The checklist row and the spec's Provisioning line

**Depends on:** none. **Who:** the controller. **Review:** controller's check.

- [x] **Step 1.** The `little-snitch-rules` row of `.scripts/machine-checklist.tsv` takes the step
  and verify of increment 1's plan, Task 2 Step 7, second bullet. The spec's `**Provisioning:**`
  line names `little-snitch-rules` after `little-snitch-access`.
- [x] **Step 2.** `./tests/provisioning.test.sh` (431/431), `./tests/machine-check.test.sh`
  (126/126). Committed as 1f4958f.

### Task 3: Integration

**Depends on:** Tasks 1 and 2. **Who:** the controller. **Review:** controller's check.

- [x] **Step 1: The helper and the command agree on rule actions.** In
  `tests/little-snitch-rules.test.sh`, one case parses the action list out of the `RULE_ACTIONS`
  line of the command and out of the `rules_ok` jq definition (`IN(…)`) in
  `.scripts/little-snitch-root.sh`, and asserts the two sorted sets are equal and not empty. The
  suite exits 2 when the helper is missing. Add `.scripts/little-snitch-root.sh	bash	guard` to
  `tests/subjects/little-snitch-rules.tsv` (`own` stays with `little-snitch-access`), so
  `missing-subject` hides the helper and pins that exit. Revert check: drop one action from the helper's list
  in the working tree, see the case fail, restore it. Run the suite and
  `./tests/missing-subject.test.sh`. Commit `little-snitch-rules: the helper and the command agree
  on rule actions`.
- [x] **Step 2: Run the change once, sandboxed.** In a scratch folder under `$TMPDIR`:
  - a copy of the command with `HELPER = ["<scratch>/stubhelper"]`, where the stub prints a
    fixture configuration of invented rules on `export` and replaces its `.rules` on `restore`,
    as the suite's stub does;
  - with `HOME` and `XDG_STATE_HOME` in the scratch folder: `export`; `restore <rules> <export>`
    with the fixture's own rules plus one added allow; `confirm <n>`; a second `export` shows the
    added rule; the state folder is 700 and its files 600;
  - `command chezmoi --source <checkout> cat ~/.local/bin/little-snitch-rules | head -3`;
  - `command chezmoi --source <checkout> cat ~/.claude/settings.json | jq 'del(.env.GH_TOKEN,
    .env.GITLAB_TOKEN) | (.sandbox.excludedCommands | index("little-snitch-rules *") != null),
    ([.autoMode.allow[] | select(startswith("Running `little-snitch-rules`"))] | length)'`:
    expect `true` and `1`. The render holds private rules and tokens: never print it whole, or
    either list, and record only these two values.

  Record the commands and their output in the ledger.
- [x] **Step 3.** `./tests/run.sh --changed`; fix a red run and quote its heavy-suite lines.
  `change-facts origin/feat/little-snitch-agent-access...HEAD` (the local branch while origin has
  none) against the Size line.

### Task 4: Finish, stacked on increment 1

**Depends on:** Task 3. **Who:** the controller.

- [x] **Step 1: The whole-branch review.** `sp-architect`, cold, of
  `feat/little-snitch-agent-access...HEAD`, with the rulings of Task 1. Its fix wave under the
  Claude review findings rule; a green `./tests/run.sh --changed` after it.
- [x] **Step 2: Status.** In the last commit before the pre-merge dispatch, set the spec's
  `**Status:**` to `Implemented`, naming both increments' branches. Mark this plan completed in
  the same commit. A fix round after it keeps the line as it is.
- [ ] **Step 3: Codex's pre-merge review.** Push `feat/little-snitch-rules`. Once
  `origin/feat/little-snitch-agent-access` exists: `xreview dispatch --checkpoint pre-merge --diff
  origin/feat/little-snitch-agent-access...feat/little-snitch-rules`, rounds until it approves.
  After the approval, `./tests/run.sh --changed` on the approved head; a red run is fixed and
  starts a new round. The PR opens only from a head that is both approved and green.
  While that branch is not on origin, poll for it on a background timer (15 minutes, at most 24
  hours); past that, the review is parked and the run ends without a PR.
- [ ] **Step 4: The PR.** `gh pr create --head feat/little-snitch-rules --base
  feat/little-snitch-agent-access`, assigned to Michael (the `merge-request` skill). `merge-state`
  with `--boundary` and `--hold "until <increment 1's PR> merges and this PR has a fresh review
  against main"`; `queue-merge set` on this line's note, then `queue-merge sync`.
- [ ] **Step 5: The watch.** A background poll of increment 1's PR state (the state field only)
  every 15 minutes, for at most 24 hours. Once `MERGED`: `git fetch origin main`, read the PR's
  `mergeCommit.oid` and check `git merge-base --is-ancestor <oid> origin/main` (not an ancestor:
  fetch again at the next poll, rebase nothing). Then rebase onto `origin/main`, check that
  `git log origin/main..HEAD` holds only this increment's commits, push with a lease,
  `./tests/run.sh --changed`, a fresh full-range pre-merge round against
  `origin/main...feat/little-snitch-rules` until it approves on a green head, and only then `gh pr edit <n> --base
  main`, `merge-state` again without the hold, `queue-merge set`. Past 24 hours: stop watching,
  the hold stays, and the report says so.
- [ ] **Step 6: The close.** The queue note is current, `mandate end pr <url>`, the final report
  (the `wt-line` skill). No `--last`: increment 1's line closes the item after the review run.
