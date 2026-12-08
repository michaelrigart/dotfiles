# `Check by hand` lists at most three items

**Status:** Implemented — the pull request from branch `feat/check-by-hand-cap`

**Sign-off:** Michael, 2026-12-08, in the line's own pane: "I follow your recommendations", to
the spec as presented at `4791ab6`, after `sp-architect`'s spec review (standing in for Codex,
whose dispatch `xr-1796741039-b26cd17c` is recorded unavailable) approved it in round 2.

**Size:** about 110 lines of non-test code, all in `dot_local/bin/executable_merge-state`: the
item builder split into facts and items, the Merge line, the cap, the stderr notes and the help
text. The skill texts and their pins are docs. The suite changes about 180 lines of
`tests/merge-state.test.sh`. One increment. Merge tooling is a safety boundary, so this has a
spec although it is under 150.

**Provisioning:** none — `merge-state` and the skills deploy with `chezmoi apply`; no machine setup.

**Summary:**
1. `Check by hand` keeps only what needs Michael's eyes or hands: safety items and `--check`s.
2. Nine conditions are measured facts (a review, a suite, a size, a tier); they still force
   `check first` and are named after it on the Merge line (`check first: Codex pre-merge none,
   tests deleted 6`), with their details on stderr for the agent.
3. Safety items come first, one per kind (instruction text, boundaries, dependency lines), so at
   most three and always numbered; `--check`s fill the free slots in the order given.
4. Past three, one `- and N more: …` line prints the rest in full; only `--check`s can land there.
5. Runs pass their decisions, and their parked steps due before the merge, as one `--check` each,
   pointing at the PR's two fields. The 14 conditions and `safe to merge` are unchanged.

## Mandate

- **Goal.** `merge-state` prints at most three numbered `Check by hand` items, each one that
  needs Michael's eyes or hands, ranked so that no safety item is ever outside them, and the
  `merge-request`, `autonomous-run` and `cross-review` skills say the same.
- **Done when.**
  1. This spec is signed.
  2. `tests/merge-state.test.sh` has a case per condition showing where it prints (item or Merge
     line), and a case that `check first` holds whenever any condition holds.
  3. No output has more than three numbered items: a case for each of the rules R1 to R4 (Ranking
     and the cap), and one for each unknown measurement.
  4. A case with every safety kind and four `--check`s prints the three safety items numbered and
     the four `--check`s on the overflow line.
  5. The `merge-request`, `autonomous-run` and `cross-review` skill texts say what this spec says,
     with their `rules.tsv` pins, and `./tests/run.sh --changed` passes, reported as passed/total.
  6. The PR is open, ready for review, assigned to Michael, its merge state printed by the new
     `merge-state`.
- **May touch.** This repository: `dot_local/bin/executable_merge-state`,
  `tests/merge-state.test.sh`, `dot_agents/skills/merge-request/SKILL.md`,
  `dot_claude/skills/autonomous-run/SKILL.md`, `dot_claude/skills/cross-review/SKILL.md`,
  `tests/fixtures/agent-instructions/rules.tsv`, a test-audit pin that names changed text, this
  spec and its plan. Not the `design-records` skill (line `docs/spec-length-cap`), not
  `change-facts`, not the ledger or any other tool.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The exact words of a fact label or item text: the `Checked` field's own words where one
     exists, otherwise the old item text shortened.
  2. A pin elsewhere (`agent-instructions`, `test-audit`) that names a changed sentence: update it
     in the same commit as the text.
  3. Where this line's own Codex dispatch for a checkpoint is recorded `unavailable`,
     `sp-architect` stands in, as the `cross-review` skill says; where Codex answers (it is
     reported back on 2026-12-10 13:07), Codex reviews as usual.

## Why

Workflow review 2026-12-05, finding 4 and decision D7: eight dotfiles PRs merged within five
minutes while listing 1 to 9 `Check by hand` items. Across PRs #73 to #88 most items were measured
facts: the Codex-outage reason (about 300 characters, every PR since 12-05), `N test lines
deleted: look at each`, a stale Claude review. Most of the rest were one `--check` per decision
made without Michael (9 items on #87, 19 on #74). A long list trains him to skip it, including the
item that mattered. Michael decided on 2026-12-08: at most three, only what truly needs him.

## What needs Michael

An item needs Michael when only he can do it before the merge: look at a safety-boundary change
and judge it, accept or overrule a decision made without him or a ruling waiting for him, perform
a parked step due before the merge, or run a manual check. A measured fact (a review, a suite, a
size, a tier) is not a to-do: it explains why the state is `check first`, so it goes beside the
state. A step or check due after the merge goes under `After merge` alone. A generic reminder is
not passed.

## Where each condition prints

The 14 conditions of `merge-state --help` are unchanged, and any one of them makes the state
`check first` exactly as today; `safe to merge` is still what remains when none holds.

| Row | Condition | Prints |
|---|---|---|
| 1 | the ledger does not approve | fact `Codex pre-merge none` |
| 2 | Claude review none, or not of the head | fact `Claude review none` or `Claude review not of the head` |
| 3 | suite | fact `suite <value>` |
| 4 | lint | fact `lint <value>` |
| 5 | CI | fact `CI <value>` |
| 6 | tier weak | fact `Checks weak` |
| 7 | a Checks line edited | safety item S1, marking that path |
| 8 | instruction text | safety item S1 |
| 9 | `--boundary` | safety item S2 |
| 10 | dependency lines | safety item S3 |
| 11 | size over the limit, or unknown | fact `size <code> over <limit>` or `size unknown` |
| 12 | test lines deleted | fact `tests deleted <n>` |
| 13 | `--check` | one item each, as given |
| 14 | destination not the default branch, no `--hold` | fact `destination <dest> is not the default branch <default>`, or `default branch unknown` |

- **Facts.** The Merge line reads `check first: <fact>, <fact>` in table order, or a bare
  `check first` when only items hold. Under `--hold` it reads `hold: <reason>` and, when facts
  hold, `hold: <reason>; then check first: <fact>, <fact>`, because a hold that ends without a
  retarget (his manual test, another repository's MR) gets no later run.
- **stderr.** Each fact also prints one `merge-state: <detail>` line on stderr, carrying what the
  label leaves out: the ledger's reason, the commit the review read, why the size is unknown.
  stdout is written and flushed first; a failure writing stderr is ignored, so a printed block
  still exits 0. Only stdout is pasted.
- **Safety items**, one per kind:
  - S1 `agent instruction text: <paths>`, comma-separated: first each path whose Checks line the
    change edits, as `<path> (edits its Checks line)`, then the others, each group sorted. Row 7's
    paths are always among row 8's.
  - S2 `safety boundary: <values>`, `; `-separated, as given.
  - S3 `new dependency lines:` with the lines beneath it, as today.
- **An unknown measurement is a safety item,** because it may hide one. When the change cannot be
  read, S1 reads `agent instruction text and Checks lines unknown: the change against
  origin/<dest> cannot be read`. When `change-facts` cannot answer, S3 reads `new dependency
  lines unknown: <why>`, and the fact `size unknown` is on the Merge line.
- **`--ci pending`** with no condition still reads `safe to merge once CI is green`.

## Ranking and the cap

- **R1.** Safety items come before every `--check`.
- **R2.** Safety items in the order S1, S2, S3, each when present; there are at most three.
- **R3.** `--check`s in the order given.
- **R4.** The first three items print numbered; any more print on one line after them,
  `- and <N> more: <text>; <text>`, in full. The leading `- ` makes Markdown end the numbered list,
  so the line never reads as part of item 3.

By R1 and R2 a safety item is never on the overflow line. The state is `check first` (or `hold`)
whenever any item exists, so the cap never changes the state. Every line shows a control
character as `?`, as today.

## Skill text

- **`merge-request`.** The template reads `check first[: <the facts that hold>]`,
  `hold: <reason>[; then check first: <the facts>]` and `Check by hand: nothing | at most three
  numbered items, safety first, then "- and N more: …"`. "Paste what it prints unchanged" becomes
  "paste its stdout unchanged; its stderr notes are for you". `--check`: each thing that needs
  Michael's eyes or hands before the merge (a parked step, a manual check, the decisions made
  without him, a ruling waiting for him), his hands first; never a fact `Checked` shows, a step
  due after the merge or a generic reminder. Under a mandate, and for a small change: the
  decisions are one `--check`, `accept or overrule the N decisions under Decisions made without
  you`, and the parked steps due before the merge one, `do the N steps under Parked for you`;
  each entry stays in full in those fields, and a step due after the merge goes under `After
  merge` alone.
- **`autonomous-run`.** A small change's decisions are recorded in the PR and passed as the one
  `--check` the `merge-request` skill names. A parked step goes in the PR under `Parked for you`
  (due before the merge) or `After merge` (due after it), not under `Check by hand`.
- **`cross-review`.** For the marked PR `merge-state`'s Merge line names `Codex pre-merge none`
  among its facts (after `check first:`, or after `then check first:` on a stacked PR's hold),
  and its stderr names the ledger's reason.

## Test cases

Each in `tests/merge-state.test.sh`, test-first, each passing the revert check.

1. All clear: the three lines exactly as today, stderr empty.
2. Each fact row alone (1–6, 11 over the limit, 12, 14): `check first: <label>`, `Check by hand:
   nothing`, and a stderr line carrying its detail (the ledger's reason, the commit read).
3. Two facts: both on the Merge line, in table order. Facts and items: both, each in its place.
   Items only: a bare `check first`.
4. S1: two instruction paths in one item; an AGENTS.md whose Checks line changes is marked and
   listed before a path that sorts earlier.
5. S2: two `--boundary` values in one item, in the order given.
6. S3: the dependency lines beneath the item.
7. R1, R2 and R4: S1, S2, S3 and four `--check`s print S1, S2 and S3 as items 1, 2 and 3,
   asserted by position, and `- and 4 more: …`.
8. R1 and R3: two safety kinds and two `--check`s: the first `--check` third, `- and 1 more:
   <second>`.
9. R4: exactly three items print no overflow line; five `--check`s only print three and
   `- and 2 more`.
10. Unknowns: no `change-facts` beside it, and no `origin/<dest>`, each print their safety item
    numbered and their fact on the Merge line.
11. `--hold` with facts and four items: `hold: <reason>; then check first: <facts>`, the cap holds.
    `--hold` with no fact: `hold: <reason>` alone.
12. `--ci pending` alone is `safe to merge once CI is green`; with a fact it is `check first: …`.
13. A control character in a `--check` on the overflow line prints as `?`.
14. stderr closed: the block still prints on stdout and the exit is 0.
15. `--help` names each of the 14 conditions, where each prints, the unknown measurements as
    safety items, R1 to R4.

## Rejected

- **Dropping the facts outright.** `check first` with `Check by hand: nothing` would give no reason.
- **One safety item for all kinds.** It frees a slot but grows long and mixes kinds.
- **A strict three with safety on the tail.** A fourth safety item would be unnumbered.
- **Test deletions as an item.** `Checked` shows the count, and the reviews read each deletion.
- **Why Codex is `none` on the Merge line.** An outage already marks the PR's title; the reason
  stays on stderr.

## Decisions made without you

1. **The spec review.** Codex's spec dispatch `xr-1796741039-b26cd17c` is recorded `unavailable`
   (out of usage until 2026-12-10 13:07), so `sp-architect` reviewed the spec in its place, cold:
   round 1 asked for changes (nine findings, eight fixed, one ruled under Rejected), round 2
   approved `57c6c34` with two minor findings, folded in after it. Reverse: have Codex review the
   spec once it is back.
2. **The plan review.** Codex's plan dispatch `xr-1796742007-e470f063` is recorded `unavailable`,
   so `sp-architect` reviewed the plan in its place, cold: rounds 1 and 2 asked for changes, round
   3 approved `a4671b8`. Reverse: have Codex review the plan once it is back.
