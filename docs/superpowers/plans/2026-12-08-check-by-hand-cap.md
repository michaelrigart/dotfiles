# `Check by hand` cap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `merge-state` prints at most three numbered `Check by hand` items, safety first, with the
measured facts named on the Merge line, and the three skills say the same.

**Architecture:** In `dot_local/bin/executable_merge-state`, `items_of` becomes `conditions`, which
returns the facts (label, detail) and the items (text, extra lines, safety flag) separately;
`main` builds the Merge line from the facts, ranks and caps the items, writes stdout, then the
fact details on stderr. The suite `tests/merge-state.test.sh` is rewritten case by case. The skill
texts and their `rules.tsv` pins change in one task.

**Tech Stack:** Python 3.9 (`/usr/bin/python3 -I`, nothing newer), bash test suite, the
`agent-instructions` pin suite.

**Spec:** `docs/superpowers/specs/2026-12-08-check-by-hand-cap-design.md` (signed at `88bdc9d`).
Every value below comes from its sections "Where each condition prints", "Ranking and the cap",
"Skill text" and "Test cases".

## Global Constraints

- The 14 conditions are unchanged; any one makes the state `check first`; `safe to merge` only when
  none holds; `--ci pending` with none reads `safe to merge once CI is green`.
- Exit 0 whenever a block prints, 2 for a usage error; stdout written and flushed before stderr; a
  failure writing stderr is ignored.
- Every stdout line passes through `show()` (control characters as `?`); no new dependency; git
  stays `/usr/bin/git` in the scrubbed environment.
- At most three numbered items; a safety item is never on the overflow line.
- Read `tests/AGENTS.md` before changing the suite; run suites as `./tests/x.test.sh`, never via
  `bash`. Each new or changed assertion passes the revert check.
- Touch only the paths the spec's `May touch` names.

## Review Focus

1. A `--check` or `--hold` text containing `; ` or `, `: printed as given, never split or merged.
2. `--hold` with only items and no fact: the Merge line is `hold: <reason>` alone, no `; then`.
3. Row 2's two forms and row 14's two forms never both print for one run.
4. A run whose stderr is closed (`2>&-`): stdout complete, exit 0 (test 14 pins it).
5. S1 when the instruction paths include several Checks-line edits: all marked paths first, each
   group sorted, comma-separated.

---

### Task 1: Facts move to the Merge line and stderr

**Depends on:** none

**Files:**
- Modify: `dot_local/bin/executable_merge-state` (`items_of` → `conditions`, `main`)
- Test: `tests/merge-state.test.sh`

**Interfaces:**
- Produces: `conditions(dest, head, opts, facts) -> (list[tuple[str, str]], list[tuple[str, list[str], bool]])`:
  the facts as `(label, detail)` in table order, and the items as `(text, extra_lines, safety)`.
  Items in this task keep today's per-row texts, except as listed in Step 3.

- [ ] **Step 1: Add helpers and rewrite the fact-row cases to the new output**

  Add to the suite: `merge_is <label> <text>` (line 1 is exactly `**Merge:** <text>`, rc 0),
  `err_has <label> <text>` (stderr holds a line `merge-state: …` containing `<text>`), and change
  `chk` to take the expected Merge text first: `chk <label> <merge text> <item>...`. Then the
  cases, each with `Check by hand` exactly as listed (`nothing` when no item):
  - row 1 refused: Merge `check first: Codex pre-merge none`; stderr has the ledger's reason
    `no full-range pre-merge review of this change is on record`. No-nonce approval: stderr has
    `the ledger approved without a nonce`.
  - row 2: `check first: Claude review none`; other commit: `check first: Claude review not of the
    head`, stderr has `$P`.
  - row 3 for `none`, `9/10`, `0/0`: `check first: suite <v>`; row 4 `lint <v>`; row 5 `CI failed`,
    and `CI none` where CI is required.
  - row 6 (weak, no line, two lines, unparsable): `check first: Checks weak`.
  - row 11: `check first: size 151 over 150`, `size 2001 over 2000`.
  - row 12: `check first: tests deleted 3`.
  - row 14: `check first: destination lower is not the default branch main`; no origin/HEAD:
    `check first: Checks weak, default branch unknown`.
  - two facts and an item: suite none, lint fail, `--boundary auth`, `--check last` →
    `check first: suite none, lint fail`, items `safety boundary: auth`, `last` (order fixed in
    Task 2).
  - items only (`--check x`): `check first` exactly.
  - hold: `--hold stacked` with suite none → `hold: stacked; then check first: suite none`,
    `Check by hand: nothing`; `--hold x` with only `--check y` → `hold: x`, item `y`.
  - `--ci pending` with suite none → `check first: suite none`.
  - tool failures: no ledger script → `check first: Codex pre-merge none`, stderr names the path;
    no sibling `change-facts` → `check first: size unknown`, item `new dependency lines unknown:
    change-facts is not beside merge-state`; each stub report it cannot read → item `new
    dependency lines unknown: change-facts printed a report merge-state cannot read`; no
    `origin/<dest>` → Merge starts `check first: Codex pre-merge none` and holds `size unknown`,
    items `agent instruction text and Checks lines unknown: the change against origin/main cannot
    be read` and `new dependency lines unknown: change-facts has no destination to compare with`.
  - stderr closed: `( cd "$R" && "$BIN/merge-state" … --suite none ) 2>&-` prints all three fields
    on stdout and exits 0.
  - all clear: unchanged output, stderr empty (the existing case).

- [ ] **Step 2: Run the suite, see the new cases fail**

  Run: `./tests/merge-state.test.sh`. Expected: FAIL on the cases above; the all-clear, usage and
  environment cases still PASS.

- [ ] **Step 3: Implement `conditions` and the new `main` output**

  Facts, labels and details (table order 1, 2, 3, 4, 5, 6, 11, 12, 14; detail = today's item text):
  `Codex pre-merge none`; `Claude review none` / `Claude review not of the head`; `suite <v>`;
  `lint <v>`; `CI <v>`; `Checks weak`; `size <code> over <limit>` / `size unknown`;
  `tests deleted <n>`; `destination <dest> is not the default branch <default>` / `default branch
  unknown`. Items: rows 7, 8, 9, 10, 13 as today, flagged safety except `--check`; the unreadable
  change becomes the S1-unknown text and unknown size adds the S3-unknown text (both above),
  flagged safety. Merge line: `hold: <reason>` plus `; then check first: <labels>` when facts;
  else `check first` plus `: <labels>` when facts; else today's two `safe` states. stdout: write
  and flush as today; then for each fact `merge-state: <detail>\n` to stderr, inside a `try` that
  swallows `OSError`, `ValueError` and `AttributeError` (`sys.stderr` may be `None`). Detail text
  goes through `show()`.

- [ ] **Step 4: Run the suite**

  Run: `./tests/merge-state.test.sh`. Expected: `failed: 0`.

- [ ] **Step 5: Commit**

  `git add dot_local/bin/executable_merge-state tests/merge-state.test.sh` and commit
  `merge-state: name measured facts after check first, details on stderr`.

### Task 2: Safety kinds, ranking, the cap and the help

**Depends on:** Task 1

**Files:**
- Modify: `dot_local/bin/executable_merge-state` (`conditions`, the item printing, `CONDITIONS`)
- Test: `tests/merge-state.test.sh`

**Interfaces:**
- Consumes: `conditions` from Task 1.
- Produces: the items as one ranked list: S1, S2, S3 (each when present), then each `--check`.

- [ ] **Step 1: Write the failing cases**

  Add `pos <label> <n> <text>` (numbered item n is exactly `<text>`) and assert by position:
  - S1: rows 7 and 8 merge: `AGENTS.md` with an edited Checks line → one item `agent instruction
    text: AGENTS.md (edits its Checks line)`; `sub/AGENTS.md` edited plus `CLAUDE.md` touched →
    `agent instruction text: sub/AGENTS.md (edits its Checks line), CLAUDE.md` (marked first
    although `CLAUDE.md` sorts earlier); every former row 7 case expects this single item.
  - S2: `--boundary migrations --boundary auth` → one item `safety boundary: migrations; auth`;
    `Checked` still ends `safety boundary migrations, auth`.
  - S3: dependency lines beneath the item, as the existing row 10 case.
  - R1, R2, R4: a change touching `CLAUDE.md` and a `Gemfile` gem, `--boundary auth`, `--check c1`
    … `--check c4` → `pos 1` S1, `pos 2` `safety boundary: auth`, `pos 3` `new dependency lines:`,
    three numbered items, and a line exactly `- and 4 more: c1; c2; c3; c4`.
  - R1, R3: `--boundary auth`, the `Gemfile` gem, `--check c1 --check c2` → `pos 3` `c1`, line
    `- and 1 more: c2`.
  - R4: exactly three items print no `- and` line; `--check` c1 … c5 alone → c1, c2, c3 numbered,
    `- and 2 more: c4; c5`.
  - unknowns with four `--check`s: no `origin/<dest>` → both unknown safety items numbered first.
  - hold with a fact and four `--check`s: three numbered, `- and 1 more: c4`.
  - control character: `--check` c1 c2 c3 and `$'x\x01y'` → line `- and 1 more: x?y`.
  - `--help`: holds each of the 14 conditions as today, plus `is a fact`, `safety item`,
    `the change cannot be read`, `change-facts cannot answer`, `R1`, `R2`, `R3`, `R4` and
    `- and N more`.

- [ ] **Step 2: Run the suite, see them fail**

  Run: `./tests/merge-state.test.sh`. Expected: FAIL on the cases above only.

- [ ] **Step 3: Implement**

  S1 text `agent instruction text: ` + marked paths (sorted, each `<path> (edits its Checks
  line)`) then the other paths (sorted), joined by `, `. S2 `safety boundary: ` + values joined by
  `; `. Order S1, S2, S3, then `--check`s. Print the first three numbered with their extra lines;
  if more, one line `- and <N> more: ` + the rest's texts joined by `; `. Rewrite `CONDITIONS` so
  it keeps the 14 numbered conditions, then says which print as facts on the Merge line (`is a
  fact`) and which as safety items, names the two unknown measurements as safety items, and states
  R1 to R4 and the `- and N more` line in the spec's words.

- [ ] **Step 4: Run the suite**

  Run: `./tests/merge-state.test.sh`. Expected: `failed: 0`.

- [ ] **Step 5: Commit**

  `git add dot_local/bin/executable_merge-state tests/merge-state.test.sh` and commit
  `merge-state: cap Check by hand at three items, safety first`.

### Task 3: The skill texts and their pins

**Depends on:** none

**Files:**
- Modify: `dot_agents/skills/merge-request/SKILL.md` (the merge-state block, the `--check`
  definition, "In a run under a mandate")
- Modify: `dot_claude/skills/autonomous-run/SKILL.md` ("A small change", "Parked.")
- Modify: `dot_claude/skills/cross-review/SKILL.md` ("Pre-merge.")
- Test: `tests/fixtures/agent-instructions/rules.tsv` rows `mr-state-block`, `mr-state-tool`,
  `mr-run-fields`, `ar-small-change`, `ar-parked`, `cr-out-premerge`

- [ ] **Step 1: Change the pins first**

  Rewrite each row's anchor and terms to the new text below, so each new clause is a term:
  `mr-state-block` anchor `**Merge:** <safe to merge | safe to merge once CI is green | check
  first[: <the facts that hold>]`, adding the term `then "- and N more: …"`; `mr-state-tool` terms
  `paste its stdout unchanged; its stderr notes are for you` and `where each prints and how the
  items are ranked`; `mr-run-fields` terms `as one `--check``, `do the N steps under Parked for
  you`, `a step due after the merge goes under `After merge` alone`, `A small change's decisions
  and parked steps are passed the same way` (replacing `each decision and each parked step` and
  `are each passed as a `--check` too`); `ar-small-change` term `the decisions are passed as the
  one `--check` the `merge-request` skill names`; `ar-parked` term `under `Parked for you` (a step
  due before the merge) or `After merge` (a step due after it)`; `cr-out-premerge` term `names
  `Codex pre-merge none` among its facts, and its stderr names the ledger's reason`. Keep every
  other term.

- [ ] **Step 2: Run the pin suite, see those rows fail**

  Run: `./tests/agent-instructions.test.sh`. Expected: FAIL on exactly those six rows.

- [ ] **Step 3: Edit the three skills**

  `merge-request`: the template's Merge line reads `**Merge:** <safe to merge | safe to merge once
  CI is green | check first[: <the facts that hold>] | hold: <reason>[; then check first: <the
  facts>]>` and its Check by hand line `**Check by hand:** nothing | at most three numbered items,
  safety first: what to look at, how, and what he should see; then "- and N more: …"`; the
  merge-state bullet says `paste its stdout unchanged; its stderr notes are for you`, and that
  `merge-state --help` lists every condition of `check first`, where each prints and how the
  items are ranked; the `--check` definition and the mandate paragraph take the spec's "Skill
  text" wording. `autonomous-run` and `cross-review`: the spec's wording, as the pins name it.
  Keep each block's other sentences; wrap at 100 columns like the surrounding text.

- [ ] **Step 4: Run the pin suite**

  Run: `./tests/agent-instructions.test.sh`. Expected: `failed: 0`.

- [ ] **Step 5: Commit**

  `git add` the three skills and `tests/fixtures/agent-instructions/rules.tsv`; commit
  `Skills: Check by hand holds at most three items`.

### Task 4: Full run

**Depends on:** Task 1, Task 2, Task 3

- [ ] **Step 1:** `./tests/run.sh --changed`; expected: every suite passes, reported as
  passed/total, with the heavy-suite lines quoted.
- [ ] **Step 2:** `rg -n 'Check by hand|check first' dot_claude dot_agents .chezmoitemplates`
  and read each hit against the spec; fix any sentence that still says one item per condition.
