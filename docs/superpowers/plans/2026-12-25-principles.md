# Ten principles Implementation Plan

**Status:** completed 2026-12-25 on branch `chore/rethink`; do not run again.

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** A fragment of ten ranked principles opens all three global instruction targets and is
the only ranking they carry.

**Architecture:** A fourth plain-text fragment, `principles.md`, beside `global.md`; each render
template includes it first. `global.md` hands conflicts to it. `tests/agent-instructions.test.sh`
pins the render, the limits, the order and the wording.

**Tech Stack:** chezmoi templates, bash, the suite's `rule` helper and `rules.tsv`.

**Spec:** `docs/superpowers/specs/2026-12-24-principles-design.md`

## Global Constraints

- Touch only the files the spec's May touch names; nothing else.
- `principles.md`: at most 60 lines, at most 100 columns, plain text, no template action, its
  text exactly the spec's "The page" block.
- `global.md` stays within 150 lines; `AGENTS.md` within 220 lines and 17,200 bytes (it is at
  220 and 17,003: add no line and, as the spec has it, at most 190 bytes: 17,193 at most).
- All four tasks are small and coupled through one suite, so the line's own session does them;
  none gets a per-task review (no safety boundary, nothing a later task calls). Each gets the
  controller's check: the focused suite, the commit's files against the task's list, and the
  lines removed from test files.
- Focused suite for every task: `./tests/agent-instructions.test.sh`. Never the full suite
  before the last task.

## Review Focus

- A template that loses its include: the render assertion for that target fails (Task 1).
- Two principles swapped, or one renumbered: the order assertion fails (Task 1).
- A principle that loses its check: its `rules.tsv` row fails on the `*Check:*` term (Task 1).
- An exception appended to the "When goals conflict" bullet: the exact-bullet assertion fails
  (Task 2).
- The flag option returning to the skill: the superseded-wording check fails (Task 3).

---

### Task 1: The page and its render

**Depends on:** none

**Files:**
- Create: `.chezmoitemplates/agents/principles.md`
- Modify: `dot_config/agents/GLOBAL.md.tmpl`, `dot_codex/AGENTS.md.tmpl`,
  `dot_claude/CLAUDE.md.tmpl` (each gains `{{ template "agents/principles.md" . }}` and a blank
  line before the `global.md` include)
- Modify: `tests/agent-instructions.test.sh`, `tests/fixtures/agent-instructions/rules.tsv`,
  `tests/subjects/agent-instructions.tsv` (row `.chezmoitemplates/agents/principles.md prose own`)

- [x] **Step 1: Extend the suite, failing first.**
  - `principles.md` joins the guard list (missing file exits 2).
  - "carries the shared fragment": each target opens with `principles.md`, one blank line,
    `global.md`, verbatim. The marker-position checks count from that combined length.
  - `renders_exactly` gets `principles.md` as the first fragment for all three targets.
  - `principles.md` joins the loops for the finished last sentence and no template action, and
    gets: at most 60 lines, no line over 100 columns, no Claude-only or Codex-only heading.
  - Order: every line that opens a numbered item (`^[0-9]+\. `), cut after its bold name, equals
    in this order Security, Quality, Truth, Michael's attention, The right thing, Economy,
    Autonomy, Simplicity, Recoverability, Evidence, numbered 1 to 10: an eleventh item, bold or
    not, fails it.
  - Checks: each numbered item's block holds `*Check:*` exactly once (an awk count per block),
    so a missing or a doubled check fails.
  - `rules.tsv`: ten rows `p-01` … `p-10`, anchor `<n>. **<Name>.**`, terms the identifying
    phrases of the statement plus `*Check:*`; `p-01` is a safety row with every clause.
- [x] **Step 2:** Run the suite: exit 2, "missing file under test".
- [x] **Step 3:** Add the fragment (the spec's block, verbatim) and the three includes.
- [x] **Step 4:** Run the suite: all pass. Revert check: drop one include, see that target's
  render assertion fail; swap two principles, see the order assertion fail; append an
  unbolded item 11, see the order assertion fail; double one check, see the count fail;
  restore.
- [x] **Step 5:** Commit: `Agents: ten principles open every instruction target`.

### Task 2: One ranking

**Depends on:** Task 1

**Files:**
- Modify: `.chezmoitemplates/agents/global.md:72-73`
- Modify: `tests/agent-instructions.test.sh`, `tests/fixtures/agent-instructions/rules.tsv`

- [x] **Step 1: Test first.** Remove the `g-goal-order` row. Add an assertion that the block
  holding "When goals conflict" is, whitespace collapsed, exactly
  `- When goals conflict, the order of the Principles decides: the earlier one wins.`
- [x] **Step 2:** Run the suite: that assertion fails.
- [x] **Step 3:** Replace the two-line bullet with that one line.
- [x] **Step 4:** Run the suite: passes. Revert check: append " except that speed comes first"
  to the bullet, see the assertion fail; restore.
- [x] **Step 5:** Commit: `Agents: the principles' order is the only ranking`.

### Task 3: No feature flags

**Depends on:** none

**Files:**
- Modify: `dot_agents/skills/design-records/SKILL.md:28`
- Modify: `tests/agent-instructions.test.sh`, `tests/fixtures/agent-instructions/rules.tsv`

- [x] **Step 1: Test first.** The `dr-increments-flag` row's terms become `still split;merge
  unreferenced, never behind a feature flag;released after the last one has merged;names the
  increment that turns it on`. Add to the superseded-wording list, for that skill: `behind a
  flag, or unreferenced` and `The spec says which`.
- [x] **Step 2:** Run the suite: the row and both checks fail.
- [x] **Step 3:** The paragraph becomes: "Work that needs several pieces before anything works
  is still split: the early increments merge unreferenced, never behind a feature flag, and the
  feature is released after the last one has merged. The spec names the increment that turns it
  on."
- [x] **Step 4:** Run the suite: passes.
- [x] **Step 5:** Commit: `Skills: early increments merge unreferenced, never behind a flag`.

### Task 4: `AGENTS.md`

**Depends on:** Task 1

**Files:**
- Modify: `AGENTS.md` (the paragraph that opens "The global agent instructions are tracked
  fragments")
- Modify: `tests/fixtures/agent-instructions/rules.tsv`

- [x] **Step 1: Test first.** Add the row `agents-md-principles`: file `AGENTS.md`, anchor
  `The global agent instructions are tracked fragments`, terms `principles.md;renders first
  in all three targets;within 60 lines`.
- [x] **Step 2:** Run the suite: that row fails.
- [x] **Step 3:** Rewrite the paragraph in place: `principles.md` (the ten ranked principles,
  within 60 lines) renders first in all three targets, then `global.md`; the rest as it is,
  shortened where needed to add no line and stay within 17,200 bytes.
- [x] **Step 4:** Run the suite: the row and the line and byte pins pass, and `wc -c AGENTS.md`
  reads 17,193 or less. Revert check: restore
  the old paragraph, see the row fail; put the new one back.
- [x] **Step 5:** Commit: `AGENTS.md: the principles fragment and its limit`.

### Finish

In this order, so the checks and the review are of the final commit:

- [x] Final whole-branch review (`sp-architect`); its fixes are committed.
- [x] Set the spec's `**Status:** Implemented` and commit. This is the last planned commit.
- [x] `./tests/run.sh --changed` on that commit; quote its `needs:` lines.
- [x] `command chezmoi --source <checkout> cat ~/.claude/CLAUDE.md` (and the Codex and shared
  targets): each opens with the page, then `global.md`.
- [x] `change-facts origin/main...HEAD`; `git diff --stat origin/main...HEAD` names only May
  touch paths.
- [x] Codex pre-merge review of that commit, then the PR. Any commit after this point repeats
  the `--changed` run and the pre-merge review.
