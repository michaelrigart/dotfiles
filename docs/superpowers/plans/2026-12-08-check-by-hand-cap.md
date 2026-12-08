# `Check by hand` cap Implementation Plan

> **Completed 2026-12-08** on branch `feat/check-by-hand-cap`; do not run it again.
>
> **For agentic workers:** run by its controller with the `plan-run` skill, which overrides
> superpowers' subagent-driven-development. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `merge-state` prints at most three numbered `Check by hand` items, safety first, with the
measured facts named on the Merge line, and the three skills say the same.

**Architecture:** In `dot_local/bin/executable_merge-state`, `items_of` becomes `conditions`, which
returns the facts (label, detail) and the ranked items (text, extra lines) separately; `main`
builds the Merge line from the facts, caps the items, writes stdout, then the fact details on
stderr. The suite `tests/merge-state.test.sh` is reworked case by case. The skill texts and their
`rules.tsv` pins change in one task, with the exact text given below.

**Tech Stack:** Python 3.9 (`/usr/bin/python3 -I`, nothing newer), bash test suite, the
`agent-instructions` pin suite.

**Spec:** `docs/superpowers/specs/2026-12-08-check-by-hand-cap-design.md` (signed at `88bdc9d`).
Every value below comes from its sections "Where each condition prints", "Ranking and the cap",
"Skill text" and "Test cases".

## Global Constraints

- The 14 conditions are unchanged; any one makes the state `check first`; `safe to merge` only when
  none holds; `--ci pending` with none reads `safe to merge once CI is green`.
- Exit 0 whenever a block prints, 2 for a usage error; stdout written and flushed before stderr; a
  failure writing stderr is ignored and never changes the exit status.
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
4. stderr closed (`2>&-`) or a pipe whose reader has gone: stdout complete, exit 0 (Task 1).
5. S1 when the instruction paths include several Checks-line edits: all marked paths first, each
   group sorted, comma-separated (Task 2).

---

### Task 1: Facts move to the Merge line and stderr

**Depends on:** none

**Files:**
- Modify: `dot_local/bin/executable_merge-state` (`items_of` → `conditions`, `main`)
- Test: `tests/merge-state.test.sh`

**Interfaces:**
- Produces: `conditions(dest, head, opts, measured) -> (list[tuple[str, str]], list[tuple[str, list[str]]])`:
  the facts as `(label, detail)` in table order, and the items as `(text, extra_lines)` in today's
  order. `measured` is today's `facts` tuple, renamed.

- [ ] **Step 1: Rework the helpers and the fact-row cases**

  Keep `state` for exact Merge lines. Add `err_has <label> <text>` (stderr holds a line starting
  `merge-state: ` that contains `<text>`). Change `chk` to `chk <label> <merge text> <item>...`: it
  asserts rc 0, line 1 exactly `**Merge:** <merge text>`, the numbered items exactly as given,
  `**Check by hand:** nothing` as line 3 when no item is given, and that stderr holds exactly as
  many lines as the Merge line has facts (the comma-separated labels after `check first: `, under
  a hold after `then check first: `; 0 for a bare `check first` or `hold: <reason>`), each
  starting `merge-state: `. A `--hold` case uses `chk` too: its Merge text is the hold line. Then these cases (`nothing` when no item):
  - row 1 refused: `check first: Codex pre-merge none`; `err_has` the ledger's reason `no
    full-range pre-merge review of this change is on record`. No-nonce approval: `err_has` `the
    ledger approved without a nonce`.
  - row 2: `check first: Claude review none`; other commit: `check first: Claude review not of the
    head`, `err_has` `$P`.
  - row 3 for `none`, `9/10`, `0/0`: `check first: suite <v>`, `err_has` `suite: <v>`; row 4
    `lint <v>`; row 5 `CI failed`, and `CI none` where CI is required.
  - row 6 (weak, no line, two lines, unparsable): `check first: Checks weak`, `err_has` `no Checks:
    strong line`.
  - row 11: `check first: size 151 over 150`, `size 2001 over 2000`, `err_has` `151 code lines`.
  - row 12: `check first: tests deleted 3`, `err_has` `3 test lines deleted`.
  - row 14: `check first: destination lower is not the default branch main`; with `--check first`
    the same Merge line and item `first` (replaces "row 14 comes after the --check items"; delete
    "row 14 is the last item"); no origin/HEAD: `check first: Checks weak, default branch unknown`;
    no origin/HEAD under `--hold x`: `hold: x; then check first: Checks weak`.
  - two facts and an item: suite none, lint fail, `--boundary auth`, `--check last` →
    `check first: suite none, lint fail`, items `safety boundary: auth`, `last`.
  - items only (`--check x`): `check first`, stderr empty.
  - hold: `--hold stacked` with suite none → `hold: stacked; then check first: suite none`,
    `nothing`; `--hold x` with only `--check y` → `hold: x`, item `y`.
  - `--ci pending` with suite none → `check first: suite none`.
  - tool failures: no ledger script → `check first: Codex pre-merge none`, `err_has` the path;
    no sibling `change-facts` → `check first: size unknown`, item `new dependency lines unknown:
    change-facts is not beside merge-state`; each stub report it cannot read → item `new
    dependency lines unknown: change-facts printed a report merge-state cannot read`; no
    `origin/main` → `check first: Codex pre-merge none, Checks weak, size unknown`, items `agent
    instruction text and Checks lines unknown: the change against origin/main cannot be read` and
    `new dependency lines unknown: change-facts has no destination to compare with`; destination
    `nobranch` → `check first: Codex pre-merge none, Checks weak, size unknown, destination
    nobranch is not the default branch main`, with the same two unknown items.
  - stderr closed: `( CDPATH= cd -- "$R" && "$BIN/merge-state" <all-clear args but --suite none> )
    >"$T/out" 2>&-` → rc 0, three fields on stdout.
  - stderr a pipe with no reader: a `/usr/bin/python3 -I -c` harness makes `os.pipe()`, closes
    the read end, then runs `"$BIN/merge-state" … --suite none` in `$R` with `subprocess.run`,
    stdout to `$T/out` and stderr to the write end, and prints the exit status → 0, three fields
    in `$T/out`. The read end is closed before the run, so the write fails every time; never
    `| true` (a race) or `2> >(…)` (process substitution fails in the sandbox).
  - all clear: unchanged output, stderr empty (the existing case).

- [ ] **Step 2: Run the suite, see the new cases fail**

  Run: `./tests/merge-state.test.sh`. Expected: FAIL on the cases above, except four that already
  pass on today's code and pin behaviour that must not change: the `2>&-` case and the
  pipe-with-no-reader case (today writes nothing on stderr; their revert check is Step 3's `try`
  and its `os.dup2` removed), "items only", and "`--hold x` with only `--check y`". The all-clear,
  usage and environment cases still PASS.

- [ ] **Step 3: Implement `conditions` and the new `main` output**

  Facts, label and detail (table order 1, 2, 3, 4, 5, 6, 11, 12, 14; the detail is today's item
  text): `Codex pre-merge none`; `Claude review none` / `Claude review not of the head`;
  `suite <v>`; `lint <v>`; `CI <v>`; `Checks weak`; `size <code> over <limit>` / `size unknown`;
  `tests deleted <n>`; `destination <dest> is not the default branch <default>` / `default branch
  unknown`. Items: rows 7, 8, 9, 10 and 13 as today; the unreadable change becomes the S1-unknown
  text and an unknown size adds the S3-unknown text (both above). Merge line: with `--hold`,
  `hold: <reason>`, plus `; then check first: <labels>` when there are facts; otherwise, when any
  fact or item, `check first`, plus `: <labels>` when there are facts; otherwise today's two safe
  states. Labels join with `, `. Write and flush stdout as today; then each fact's
  `merge-state: <detail>` line, through `show()`, to stderr and flush, inside one `try` that
  catches `OSError`, `ValueError` and `AttributeError` (`sys.stderr` may be `None`) and on
  `OSError` points fd 2 at `os.devnull` with `os.dup2`, as stdout's `BrokenPipeError` path does,
  so the interpreter's own flush at exit cannot fail.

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
- Produces: the items as one list in rank order: S1, S2, S3 (each when present), then each
  `--check`. Built in that order; no sort.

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
    … `--check c4` → `pos 1` `agent instruction text: CLAUDE.md`, `pos 2` `safety boundary: auth`,
    `pos 3` `new dependency lines:`, three numbered items, a line exactly
    `- and 4 more: c1; c2; c3; c4`.
  - R1, R3: `--boundary auth`, the `Gemfile` gem, `--check c1 --check c2` → `pos 3` `c1`, line
    `- and 1 more: c2`.
  - R4: exactly three items print no line starting `- and`; `--check` c1 … c5 alone → c1, c2, c3
    numbered, `- and 2 more: c4; c5`.
  - unknowns with four `--check`s: no `origin/main` → `pos 1` the S1-unknown text, `pos 2` the
    S3-unknown text, `pos 3` `c1`, `- and 3 more: c2; c3; c4`.
  - hold with a fact and four `--check`s: three numbered, `- and 1 more: c4`.
  - control character: `--check` c1 c2 c3 and `$'x\x01y'` → line `- and 1 more: x?y`.
  - `--help`: the 14 conditions as today, and each line of the placement text in Step 3, by
    `grep -qxF`.

- [ ] **Step 2: Run the suite, see them fail**

  Run: `./tests/merge-state.test.sh`. Expected: FAIL on the cases above, except two that already
  pass after Task 1: the S3 case and "exactly three items print no line starting `- and`".

- [ ] **Step 3: Implement**

  S1 text `agent instruction text: ` + marked paths (sorted, each `<path> (edits its Checks
  line)`) then the other paths (sorted), joined by `, `. S2 `safety boundary: ` + values joined by
  `; `. Order S1, S2, S3, then `--check`s. Print the first three numbered with their extra lines;
  if more, one line `- and <N> more: ` + the rest's texts joined by `; `. In `CONDITIONS`, the
  first paragraph becomes "The state is `hold` when --hold is given. Otherwise it is `check first`
  when any condition below holds. Otherwise it is `safe to merge`, or `safe to merge once CI is
  green` with --ci pending."; the 14 numbered conditions stay; after them comes this text, line
  for line, before the paragraph on the Checks line and instruction text:

  ```
  Rows 1-6, 11, 12 and 14 are facts: each is named after the state on the Merge line
  (check first: <fact>, <fact>; or hold: <reason>; then check first: <facts>), and its detail
  goes to stderr as one merge-state: <detail> line. The others are items under Check by hand:
    S1 (rows 7, 8)  agent instruction text: <paths>, those that edit a Checks line first
    S2 (row 9)      safety boundary: <values>
    S3 (row 10)     new dependency lines: and the lines
    row 13          each --check, as given
  A measurement that cannot run is a safety item: the change cannot be read (S1), or
  change-facts cannot answer (S3, with the fact size unknown).
  R1 safety items come before every --check.
  R2 S1, S2, S3, each when present.
  R3 each --check in the order given.
  R4 the first three items print numbered; the rest on one line: - and N more: <a>; <b>
  ```

- [ ] **Step 4: Run the suite**

  Run: `./tests/merge-state.test.sh`. Expected: `failed: 0`.

- [ ] **Step 5: Commit**

  `git add dot_local/bin/executable_merge-state tests/merge-state.test.sh` and commit
  `merge-state: cap Check by hand at three items, safety first`.

### Task 3: The skill texts and their pins

**Depends on:** none

**Files:**
- Modify: `dot_agents/skills/merge-request/SKILL.md`, `dot_claude/skills/autonomous-run/SKILL.md`,
  `dot_claude/skills/cross-review/SKILL.md`
- Test: `tests/fixtures/agent-instructions/rules.tsv` rows `mr-state-block`, `mr-state-tool`,
  `mr-state-declared`, `mr-run-fields`, `ar-small-change`, `ar-parked`, `cr-out-premerge`

In rules.tsv a `;` inside a term is written `\;`. Wrap prose at 100 columns like its neighbours.

- [ ] **Step 1: Change the seven pin rows**

  - `mr-state-block`: anchor `**Merge:** <safe to merge | safe to merge once CI is green | check
    first[: <the facts that hold>] |`; add terms `hold: <reason>[\; then check first: <the facts
    that hold>]>`, `at most three numbered items, safety first`, `then "- and N more: …" for the
    rest`; keep the others.
  - `mr-state-tool`: replace the first term with `Run it in the checkout after the pre-merge review
    and the last suite run, with this command, and paste its stdout unchanged\; its stderr notes
    are for you:`; replace the `merge-state --help` term with ``merge-state --help` lists every
    condition of `check first`, where each prints and how the items are ranked\; `safe to merge`
    is what remains when none holds.`; add `` `Check by hand` holds only what needs Michael``,
    `the safety items first (instruction text, boundaries, dependency lines, or a measurement of
    them that could not run), then each `--check` in the order given`, `at most three numbered and
    the rest on one `- and N more: …` line`, `A measured fact (a review, a suite, a size, the tier)
    is named after `check first` on the Merge line instead.`.
  - `mr-state-declared`: replace the `--check` term with the sentence of block C below, with `\;`.
  - `mr-run-fields`: delete `each decision and each parked step`, `as a `--check`` and `A small
    change's decisions and parked steps are each passed as a `--check` too`; add the clauses of
    block D below: `Pass the decisions to `merge-state` as one `--check`, `accept or overrule the N
    decisions under Decisions made without you``, `the parked steps due before the merge as one,
    `do the N steps under Parked for you``, `each entry stays in full in those fields`, `a step
    due after the merge goes under `After merge` alone`, `A small change's decisions and parked
    steps are passed the same way`; the note reads `under a mandate the PR carries two fields
    under the merge state; the decisions and the parked steps due before the merge are one
    --check each; a stacked PR keeps --hold; a parked command holds no secret`.
  - `ar-small-change`: replace `It has no spec, so a decision is recorded … and passed as a
    `--check`` with block E's sentence up to its `;`.
  - `ar-parked`: replace `under `After merge` or `Check by hand`` with `under `Parked for you` (a
    step due before the merge) or `After merge` (a step due after it), not under `Check by
    hand``.
  - `cr-out-premerge`: replace `For the marked PR `merge-state` reads `check first` and names the
    ledger's reason.` with block G's sentence.

- [ ] **Step 2: Run the pin suite, see those seven rows fail**

  Run: `./tests/agent-instructions.test.sh`. Expected: FAIL on exactly those seven rows.

- [ ] **Step 3: Edit the three skills to this text**

  A. merge-request, the template's Merge and Check by hand lines:
  ```
  **Merge:** <safe to merge | safe to merge once CI is green | check first[: <the facts that hold>] |
    hold: <reason>[; then check first: <the facts that hold>]>
  **Check by hand:** nothing | at most three numbered items, safety first: what to look at, how, and
    what he should see; then "- and N more: …" for the rest
  ```
  B. merge-request, the `merge-state writes the first three fields` bullet: "paste what it prints
  unchanged:" becomes "paste its stdout unchanged; its stderr notes are for you:"; its last
  sentences read: "`merge-state --help` lists every condition of `check first`, where each prints
  and how the items are ranked; `safe to merge` is what remains when none holds. `Check by hand`
  holds only what needs Michael: the safety items first (instruction text, boundaries, dependency
  lines, or a measurement of them that could not run), then each `--check` in the order given, at
  most three numbered and the rest on one `- and N more: …` line. A measured fact (a review, a
  suite, a size, the tier) is named after `check first` on the Merge line instead. You add `After
  merge`, `What and why` and `Evidence`."
  C. merge-request, the `--check` definition: "`--check`: each thing that needs Michael's eyes or
  hands before the merge (a parked step, a manual check, the decisions made without him, a ruling
  waiting for him), his hands first; never a fact `Checked` shows, a step due after the merge or a
  generic reminder."
  D. merge-request, "In a run under a mandate": "Pass each decision … names them." becomes "Pass
  the decisions to `merge-state` as one `--check`, `accept or overrule the N decisions under
  Decisions made without you`, and the parked steps due before the merge as one, `do the N steps
  under Parked for you`, so that the state reads `check first` and `Check by hand` names them; each
  entry stays in full in those fields, and a step due after the merge goes under `After merge`
  alone."; "A small change's decisions and parked steps are each passed as a `--check` too."
  becomes "A small change's decisions and parked steps are passed the same way."
  E. autonomous-run, "A small change": "It has no spec, so a decision is recorded in the PR itself
  (the decision, why, and how to reverse it), and the decisions are passed as the one `--check`
  the `merge-request` skill names; there is no `spec` review step for it."
  F. autonomous-run, "Parked.": "in the PR under `After merge` or `Check by hand`" becomes "in the
  PR under `Parked for you` (a step due before the merge) or `After merge` (a step due after it),
  not under `Check by hand`".
  G. cross-review, "Pre-merge.": "For the marked PR the Merge line names `Codex pre-merge none`
  among its facts and stderr the ledger's reason." (Shorter than the spec's sentence, without its
  parenthetical: the skill is at its 304-line cap in `tests/xreview-skill.test.sh`, outside `May
  touch`; "among its facts" covers both `check first:` and `then check first:`. A wording ruling.)

  Every other sentence of those blocks stays. `cross-review/SKILL.md` stays at most 304 lines.

- [ ] **Step 4: Run the pin suite and the suites that own the edited skills**

  Run: `./tests/agent-instructions.test.sh`, `./tests/xreview-skill.test.sh` and
  `./tests/agent-skills.test.sh`. Expected: `failed: 0` in each.

- [ ] **Step 5: Commit**

  `git add` the three skills and `tests/fixtures/agent-instructions/rules.tsv`; commit
  `Skills: Check by hand holds at most three items`.

### Task 4: Full run

**Depends on:** Task 1, Task 2, Task 3

- [ ] **Step 1:** `./tests/run.sh --changed`; expected: every suite passes, reported as
  passed/total, with the heavy-suite lines quoted.
- [ ] **Step 2:** `rg -n 'Check by hand|check first' dot_claude dot_agents .chezmoitemplates`
  and read each hit against the spec. Fix a sentence that still says one item per condition only
  inside `May touch`; outside it, record it as a ruling.
