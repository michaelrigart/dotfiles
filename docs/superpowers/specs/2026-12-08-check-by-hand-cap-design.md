# `Check by hand` lists at most three items

**Status:** Approved

**Sign-off:** pending

**Size:** about 100 lines of non-test code, all in `dot_local/bin/executable_merge-state`: the
item builder split into facts and items, the Merge line, the cap and the help text. The skill
texts and their pins are docs. The suite changes about 150 lines of `tests/merge-state.test.sh`.
One increment. Merge tooling is a safety boundary, so this has a spec although it is under 150.

**Provisioning:** none — `merge-state` and the skills deploy with `chezmoi apply`; no machine setup.

**Summary:**
1. `Check by hand` keeps only what needs Michael's eyes or hands: safety items and `--check`s.
2. The nine conditions that `Checked` already shows still force `check first`; they are named
   after it on the Merge line (`check first: Codex pre-merge none, tests deleted 6`), with their
   details on stderr for the agent.
3. Safety items come first, one per kind (instruction text, boundaries, dependency lines), so at
   most three and always numbered; `--check`s fill the free slots in the order given.
4. Past three, one `and N more: …` line prints the rest in full; only `--check`s can land there.
5. Runs pass their decisions and their parked steps as one `--check` each, pointing at the PR's
   two fields. The 14 conditions and `safe to merge` are unchanged.

## Mandate

- **Goal.** `merge-state` prints at most three numbered `Check by hand` items, each one that
  needs Michael's eyes or hands, ranked so that no safety item is ever outside them, and the
  `merge-request` and `cross-review` skills say the same.
- **Done when.**
  1. This spec is signed.
  2. `tests/merge-state.test.sh` has a case per condition showing where it prints (item or Merge
     line), and a case that `check first` holds whenever any condition holds.
  3. No output has more than three numbered items: a case per ranking rule (below), one for the
     overflow line, one for each unknown measurement.
  4. A case with every safety kind and four `--check`s prints the three safety items numbered and
     the four `--check`s on the overflow line.
  5. The `merge-request` and `cross-review` skill texts match, with their `rules.tsv` pins, and
     `./tests/run.sh --changed` passes, reported as passed/total.
  6. The PR is open, ready for review, assigned to Michael, its merge state printed by the new
     `merge-state`.
- **May touch.** This repository: `dot_local/bin/executable_merge-state`,
  `tests/merge-state.test.sh`, `dot_agents/skills/merge-request/SKILL.md`,
  `dot_claude/skills/cross-review/SKILL.md`, `tests/fixtures/agent-instructions/rules.tsv`, a
  test-audit pin that names changed text, this spec and its plan. Not the `design-records` skill
  (line `docs/spec-length-cap`), not `change-facts`, not the ledger or any other tool.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The exact words of a fact label or item text: the `Checked` field's own words where one
     exists, otherwise the old item text shortened.
  2. A pin elsewhere (`agent-instructions`, `test-audit`) that names a changed sentence: update it
     in the same commit as the text.
  3. Codex is out of usage until 2026-12-10 13:07: `sp-architect` reviews the spec and the plan in
     its place, and at pre-merge the PR opens `[no Codex review]`; the retry follows the
     `cross-review` skill.

## Why

Workflow review 2026-12-05, finding 4 and decision D7: eight dotfiles PRs merged within five
minutes while listing 1 to 9 `Check by hand` items. Across PRs #74 to #88 most items repeat
`Checked`: the Codex-outage reason (about 300 characters, every PR since 12-05), `N test lines
deleted: look at each`, a stale Claude review. Most of the rest were one `--check` per decision
made without Michael (9 items on #87, 19 on #74). A long list trains him to skip it, including the
item that mattered. Michael decided on 2026-12-08: at most three, only what truly needs him.

## What needs Michael

An item needs Michael when only he can do it before the merge: look at a safety-boundary change
and judge it, accept or overrule a decision made without him or a ruling waiting for him, perform
a parked step, or run a manual check. A measured fact that `Checked` shows (a review, a suite, a
size, a tier) is not a to-do: it explains why the state is `check first`, so it goes beside the
state. A generic reminder is neither and is not passed.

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
  `check first` when only items hold. Each fact also prints its full old item text on stderr as
  `merge-state: <text>`, so the agent still sees the ledger's reason, the commit the review read
  or why the size is unknown. stdout is what is pasted; the exit status stays 0.
- **Safety items**, one per kind:
  - S1 `agent instruction text: <paths>`, sorted and comma-separated; a path whose Checks line the
    change edits reads `<path> (edits its Checks line)`. Row 7's paths are always among row 8's.
  - S2 `safety boundary: <values>`, `; `-separated, as given.
  - S3 `new dependency lines:` with the lines beneath it, as today.
- **An unknown measurement is a safety item,** because it may hide one. When the change cannot be
  read, S1 reads `agent instruction text and Checks lines unknown: the change against
  origin/<dest> cannot be read`. When `change-facts` cannot answer, S3 reads `new dependency
  lines unknown: <why>`, and the fact `size unknown` is on the Merge line.
- **`hold`** keeps `hold: <reason>` as the whole Merge line; facts go to stderr only, and items
  print under the same cap. The run after the retarget, without `--hold`, names the facts.
- **`--ci pending`** with no condition still reads `safe to merge once CI is green`.

## Ranking and the cap

Items in this order: S1, S2, S3 (each when present), then each `--check` in the order given. The
first three print numbered. Any more print on one line, `and <N> more: <text>; <text>`, in full
and with control characters shown as `?` like every other line. Safety kinds number at most
three and come first, so a safety item is never on that line; the state is `check first` (or
`hold`) whenever any item exists, so the cap never changes the state.

## Skill text

- **`merge-request`.** The block's template reads `check first[: <the facts that hold>]` and
  `Check by hand: nothing | at most three numbered items, safety first, then "and N more: …"`.
  `--check`: each thing that needs Michael's eyes or hands before the merge (a parked step, a
  manual check, the decisions made without him, a ruling waiting for him), most urgent first: his
  hands before the merge, then decisions and rulings, then checks after the merge; never a fact
  `Checked` shows or a generic reminder. Under a mandate, and for a small change: the decisions
  are one `--check`, `accept or overrule the N decisions under Decisions made without you`, and
  the parked steps one, `do the N steps under Parked for you`; each entry stays in full in those
  fields. Paste stdout; stderr is for the author.
- **`cross-review`.** For the marked PR `merge-state` reads `check first: Codex pre-merge none`
  and names the ledger's reason on stderr.

## Test cases

Each in `tests/merge-state.test.sh`, test-first, each passing the revert check.

1. All clear: the three lines exactly as today, stderr empty.
2. Each fact row (1–6, 11, 12, 14) alone: `check first: <label>`, `Check by hand: nothing`, and
   its old item text on stderr.
3. Two facts: both on the Merge line, in table order. Facts and items: both, each in its place.
   Items only: a bare `check first`.
4. S1: two instruction paths in one item; an AGENTS.md whose Checks line changes is marked.
5. S2: two `--boundary` values in one item, in the order given.
6. S3: the dependency lines beneath the item.
7. Ranking: S1, S2, S3 and four `--check`s print the three safety items and `and 4 more: …`.
8. Two safety kinds and two `--check`s: the first `--check` third, `and 1 more: <second>`.
9. Exactly three items: no overflow line. Five `--check`s only: three and `and 2 more`.
10. Unknowns: no `change-facts` beside it, and no `origin/<dest>`, each print their safety item
    numbered and their fact on the Merge line.
11. `--hold` with facts and four items: the Merge line is the hold, facts only on stderr, the cap
    holds.
12. `--ci pending` alone is `safe to merge once CI is green`; with a fact it is `check first: …`.
13. A control character in a `--check` on the overflow line prints as `?`.
14. `--help` names each of the 14 conditions, where each prints, the ranking and the cap.

## Rejected

- **Dropping the facts outright.** `check first` with `Check by hand: nothing` would give no reason.
- **One safety item for all kinds.** It frees a slot but grows long and mixes kinds.
- **A strict three with safety on the tail.** A fourth safety item would be unnumbered.
- **Test deletions as an item.** `Checked` shows the count, and the reviews read each deletion.
