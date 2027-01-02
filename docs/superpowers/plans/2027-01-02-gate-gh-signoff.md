# Weigh `gh signoff`: deny, pin, provision — implementation plan

**Status:** Completed on 2027-01-02 (branch `feat/gate-gh-signoff`); do not run again.

**Goal:** Deny `gh signoff` to Claude Code sessions, provision the extension at one commit with a
checklist row that verifies it, and add `signoff` to the canary's pin.

**Architecture:** Three small edits in existing files, each with its test in the suite that already
owns the file. No new file besides this plan; no new subject-map row (the suites already list the
files they load).

**Tech stack:** zsh (`provision.sh`), bash suites, a chezmoi `modify_` template with jq.

**Spec:** `docs/superpowers/specs/2027-01-02-gate-gh-signoff-design.md`

**Execution:** the line's own session runs all three tasks (about 25 lines of non-test code,
tightly coupled through one commit id), test first, one commit per task.

## Global constraints

- The commit, everywhere it appears: `24f274070c9dfbb3916347dbf6f9d38d4fb64eca`.
- The install command, exactly:
  `gh extension install basecamp/gh-signoff --pin 24f274070c9dfbb3916347dbf6f9d38d4fb64eca`.
- The extension's folder: `$XDG_DATA_HOME/gh/extensions/gh-signoff`.
- May touch only the paths in the spec's mandate. Not `dot_claude/xreview-guard.py`, not `dot_codex/`.
- Never run `gh signoff` or the real install; suites use stubs.
- Suites are executed (`./tests/x.test.sh`), never prefixed with an interpreter.

## Review focus

1. The provision suite's `PATH` is `$T/bin:/usr/bin:/bin`: without a `gh` stub the new step is
   skipped and its cases would pass for the wrong reason. The stub is added before the cases, and
   the first case asserts the call was made.
2. The checklist verify runs under `env -i` and `zsh -f`: it must use only `git`, `$XDG_DATA_HOME`
   and `[`, and must fail, not error out loud, when the folder is missing (`2>/dev/null`).
3. A folder that exists at another commit: provisioning leaves it alone (no call), the verify fails.
4. The deny list is pinned as a whole list in `tests/claude-settings.test.sh`: the rule is added
   in the same position in template and pin.
5. The install must not read the run's stdin (section T of the provision suite).

---

### Task 1: the deny rule

**Depends on:** none

**Files:** `dot_claude/modify_private_settings.json` (the deny list, after the `gh agent create`
line), `tests/claude-settings.test.sh` (the pinned list, same position).

- [ ] Add `"Bash(gh signoff*)"` to the pinned list in the suite; run
  `./tests/claude-settings.test.sh`; expected: the deny-list assertion fails.
- [ ] Add the rule to the template with a two-line comment: the gh-signoff extension writes a
  commit status in Michael's name and replaces or deletes branch protection; every word after it
  can be a signoff, so the whole command is denied.
- [ ] Run the suite; expected: all pass. Commit.

### Task 2: the provisioning step and the checklist row

**Depends on:** none

**Files:** `.scripts/provision.sh` (a step `8a2` directly after 8a), `.scripts/machine-checklist.tsv`
(a row directly under `azure-devops-extension`), `tests/provision.test.sh`,
`tests/provisioning.test.sh`.

**Produces:** row id `gh-signoff-extension`; warning text
`gh's signoff extension not installed — run: <the install command>`.

- [ ] `tests/provision.test.sh`: a `gh` stub in `$T/bin` beside the `az` one. It logs `gh $*` to
  `$CALLS`; on `extension install` it exits 1 when `$SBX_ROOT/fail-gh` exists, reads one line and
  fails on EOF when `$SBX_ROOT/read-stdin-gh` exists, else creates
  `$XDG_DATA_HOME/gh/extensions/gh-signoff`. Cases `N3`, modelled on `N2`:
  - a run without the folder: rc 0, the exact install command was called, the folder exists;
  - a second run: exactly one `gh extension install` in the log;
  - the folder present beforehand (any content): no install call;
  - `fail-gh`: rc 0 and the output has `run: <the install command>`;
  - no `gh` on `PATH` (the stub moved aside, the folder absent): rc 0, no folder, and the output
    does not have `signoff extension not installed`; the stub is put back;
  - section T: the scratch extension folder is removed beside `.azure` before the run (earlier
    cases leave it, and `reset` does not clear it), `gh` joins the `read-stdin-` loop, and the
    output has `gh's signoff extension not installed`.
  Run the suite; expected: the new cases fail.
- [ ] `tests/provisioning.test.sh`, with `row_verify gh-signoff-extension`, `guard … git`,
  `run_verify` and `verdict`, and a stub `git` that accepts only the exact arguments
  `-C $XDG_DATA_HOME/gh/extensions/gh-signoff rev-parse HEAD`: when that folder exists it prints
  the content of `$HOME/head`; for a missing folder or any other arguments it writes a diagnostic
  to stderr and exits 128:
  - folder present, head the commit: pass;
  - folder present, another 40-character id: fail;
  - no folder but its parent `…/gh/extensions` present, `$HOME/head` still the commit: fail, and
    `$VOUT` is empty (the `2>/dev/null`).
  And one assertion that the commit in the row equals the one after `--pin` in `provision.sh`.
  Run the suite; expected: the new cases fail (the row does not exist).
- [ ] `provision.sh`, step 8a2, only when `gh` is on `PATH`: folder present, log `✓`; else log,
  run the install command with `</dev/null >/dev/null 2>&1`, and on failure `warn` the text above.
  The commit is one variable in that step.
- [ ] `machine-checklist.tsv`: `gh-signoff-extension`, `all`, `script`, step text
  "gh has its signoff extension at the reviewed commit (a bump is a change to the dotfiles)",
  verify `[ "$(git -C "$XDG_DATA_HOME/gh/extensions/gh-signoff" rev-parse HEAD 2>/dev/null)" = 24f274070c9dfbb3916347dbf6f9d38d4fb64eca ]`.
- [ ] Run `./tests/provision.test.sh` and `./tests/provisioning.test.sh`; expected: all pass.
  Revert check: drop the step from `provision.sh`, N3 fails; change `=` to `!=` in the row, the
  verify cases fail; restore both. Commit.

### Task 3: the pin

**Depends on:** Task 1, Task 2

**Files:** `tests/xreview-guard-cli.test.sh`.

- [ ] Add `signoff` to `PIN_GH_TOP` in `LC_ALL=C` sorted order: after `secret`, before
  `skill`. `PIN_VERSIONS` and the header stay.
- [ ] Run `./tests/xreview-guard-cli.test.sh`; expected: exit 0, seven PASS lines.
- [ ] Set the spec's `**Status:**` to
  ``Implemented (the pull request of branch `feat/gate-gh-signoff`)``, which needs no PR number.
  Commit.

### Finishing

**Depends on:** Task 3

- [ ] Run `./tests/run.sh --changed` on the final commit; expected: the runner exits 0, with
  its passed/total per suite and no FAIL or `????` row; the skip rows of gated suites and of
  heavy suites with no changed subject are expected. Quote the heavy-suite lines.
- [ ] Final whole-branch review (`sp-architect`) and Codex's pre-merge review of
  `origin/main...feat/gate-gh-signoff`, together. Any commit after an approval gets the suite run
  and a fresh full-range round again.
- [ ] Only then: push, `merge-state`, the pull request against `main`, assigned to Michael.
