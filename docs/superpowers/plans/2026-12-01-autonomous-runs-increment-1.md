# Autonomous runs, increment 1 (the switch) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this repository the `plan-run` skill overrides both.

**Goal:** Put the interview, the mandate, deciding without Michael, stops and parking, child lines and the run mechanics into the instruction fragments and skills, pinned in `rules.tsv`.

**Architecture:** Instruction text only. The always-loaded `global.md` carries three rules and one trigger; a new Claude-only skill `autonomous-run` carries the procedures; the shared `design-records` skill carries the spec shapes Codex must also see; five existing skills each gain an "in a run under a mandate" passage. Every new or moved rule gets a row in `tests/fixtures/agent-instructions/rules.tsv`.

**Tech Stack:** Markdown, the `rules.tsv` pin fixture, bash suites (`tests/agent-instructions.test.sh`, `tests/agent-skills.test.sh`, `tests/xreview-skill.test.sh`), chezmoi.

**Spec:** `docs/superpowers/specs/2026-12-01-autonomous-runs-design.md` (signed 2026-12-01, commit 0436665). Read it whole before any task; section names below are its headings.

## Global Constraints

- `global.md` at most 150 lines and no line wider than 100 columns; `claude-code.md` at most 50 (unchanged); `codex.md` at most 30; `AGENTS.md` at most 240 (unchanged).
- No clause is cut to make a number. A sentence that leaves `global.md` is kept word for word in its skill, and its pin in `rules.tsv` is replaced at the new place, never dropped.
- The spec's "The rule text" is the meaning Michael signed: line breaks and trimmed words may change, no clause may.
- This repository is public: nothing private in any fragment or skill.
- No mention of the `mandate` command, the stop-guard or the `[no Codex review]` title marker: those are increments 2 and 3. Where the spec says "until increment 3 merges", write the interim rule (a Codex outage parks PR creation).
- Superpowers is not edited. No guard, hook, setting, script or deny rule changes.
- `rules.tsv` rows: six tab-separated fields `id`, `file`, `anchor`, `safety` (`yes`/`no`), `terms` (`;`-separated, `\;` for a literal semicolon), `note`. A `yes` row's terms keep every clause of the rule; a `no` row's keep its shortest identifying phrases. Terms must match the text after whitespace is collapsed.
- **A pin sees one block.** The checker looks for every term of a row inside the single block that holds its anchor: a bullet with its continuation lines (a nested bullet is a block of its own), a paragraph, a heading, or a table row. So every rule below is written as ONE bullet or ONE paragraph, with a list inside it written as a sentence with semicolons, never as nested bullets; and a fenced example is pinned only where a row says so: the checker reads a `- ` bullet inside a fence as a block of its own and consecutive non-bullet lines inside a fence as one paragraph, so a template may be pinned bullet by bullet (the mandate's seven fields) or as one paragraph (the two PR fields). An anchor must occur in exactly one block of its file: never repeat a template's opening words in the prose around it. If a row's terms cannot sit in one block, split the row, one per block, ids suffixed `-a`, `-b`.
- **Terms are case-sensitive substrings** (`awk index`) of the block after whitespace collapses. Copy each term from the sentence as it is written, capitals and punctuation included; an existing term that stays must still be found, so an existing pinned sentence is never edited in the middle: what is new follows it as a sentence of its own.
- Execute suites directly (`./tests/agent-instructions.test.sh`), never with an interpreter prefix. Each new pin passes the revert check: remove the clause, see the row fail, restore it.
- Commits: imperative mood, no attribution, one per task. Check `git branch --show-current` reads `feat/autonomous-runs` before each.

## Review Focus

1. A session that loads only `global.md` (a small change, no skill yet) must still learn: never ask after sign-off, what a stop is, park and continue. Pinned in Task 2 (`g-asking`, `g-stops`).
2. Codex, which cannot load `autonomous-run`, must find the child-spec fit rule and the mandate's shape. Pinned in Task 2 (`x-child-specs`, `dr-mandate-*`).
3. A line outside a run (a spec signed before the switch, no `## Mandate`) must read every "Michael decides" text as still in force. Each changed skill scopes its new passage with the words "under a mandate"; pinned per passage in Task 3.
4. A parked command must never carry a secret, in the queue note as much as in the PR. Pinned in Tasks 1 and 3 (`ar-parked-no-secret`, `q-parked`).
5. A stacked PR must keep `--hold`. Pinned in Task 3 (`mr-run-fields`, existing `wl-stacking`).

---

### Task 1: The `autonomous-run` skill

**Depends on:** none

**Files:**
- Create: `dot_claude/skills/autonomous-run/SKILL.md`
- Modify: `.chezmoiignore` (after the `queue` block, lines 112-114: the same three-line re-include for `autonomous-run`)
- Modify: `tests/subjects/agent-instructions.tsv` (row `dot_claude/skills/autonomous-run/SKILL.md	prose	own`), `tests/subjects/agent-skills.tsv`, `tests/agent-skills.test.sh`
- Modify: `tests/fixtures/agent-instructions/rules.tsv`
- Test: `tests/agent-instructions.test.sh`, `tests/agent-skills.test.sh`

**Interfaces:**
- Produces: the skill name `autonomous-run`, and these section headings other tasks cite: `## The interview`, `## Deciding without Michael`, `## Stops`, `## Child lines`, `## While the run waits`, `## The end of a run`.

- [ ] **Step 1: Add the pin rows first** (they fail: the file does not exist). All `file` = `dot_claude/skills/autonomous-run/SKILL.md`.

| id | anchor | safety | terms must cover |
|---|---|---|---|
| `ar-frontmatter` | `description: Use` | no | `name: autonomous-run`; "before brainstorming"; "asking Michael"; "ending a turn"; "between sign-off and the PR" |
| `ar-interview` | `**Three messages.**` | yes | goal and done-when drafted, each item checkable; every remaining question in one batch with a recommendation and what the other answer costs; the three always-asked questions (stop-class actions, dependencies, repositories and paths); a question recon can answer is not asked; the spec opens with its mandate and lists expected decisions; overrides one-question-at-a-time brainstorming |
| `ar-no-clear` | `no longer suggests` | no | no `/clear` suggestion at sign-off; still in the final report |
| `ar-decide` | `**A decision that changes what gets built**` | yes | decided for the mandate's goal; written under `## Decisions made without you` with options, choice, why, how to reverse; committed; the amended spec goes to a `spec` checkpoint review before code is built on it; listed at the top of the PR |
| `ar-never-widen` | `**A decision never widens the mandate.**` | yes | `May touch`, `Dependencies`, `Pre-authorised actions`, the stops list; the `## Mandate` section is not edited after sign-off; work outside is parked as a scope question; in-scope work continues |
| `ar-stops-list` | `**A stop** is` | yes | one bullet: the definition sentence, then all seven stops of the spec's "Stops, and parking them" as one semicolon-separated sentence, then the dependency the mandate does not name; one term per stop, so removing any one fails the row |
| `ar-preauthorised` | `**Pre-authorised.**` | yes | exact command and target, once, as written; the never-list (production, deleting data or infrastructure, secrets and tokens, forge settings, a message to a person) |
| `ar-one-executor` | `**One executor, once.**` | yes | only the line whose own signed mandate names it; a child never; `## Actions performed` committed "started" before and the outcome after; uncertain means park |
| `ar-parked` | `**Parked.**` | yes | parked alone; queue note `waiting-on-michael` with the exact command, why, what waits on it; final report and PR; the run continues; a run where everything left depends on parked steps ends and says so |
| `ar-parked-no-secret` | `**A parked command holds no secret.**` | yes | credential by reference, never by value; only that form reaches the queue, the report, `merge-state` and the PR |
| `ar-branch-never-stops` | `**Everything that lives only in the branch never stops:**` | yes | the spec's list; a safety-boundary change is declared with `--boundary` |
| `ar-child-commit` | `**The signed commit.**` | yes | the first commit on the parent's branch in which the spec's `**Sign-off:**` line names Michael; a later commit is never a child's authority |
| `ar-child-checks` | `**Check it yourself,**` | yes | from git and not from the brief; the parent spec exists at that commit; has a `## Mandate` section and a `**Sign-off:**` line naming Michael; the commit is on the parent's branch at origin; the spec's parent commit does not yet carry that sign-off |
| `ar-child-limits` | `**Widen nothing.**` | yes | `May touch` inside the parent's; `Dependencies` among the parent's; `Pre-authorised actions` are `none`, always; opens no child with a spec of its own, reports such work to its parent |
| `ar-child-fit` | `**Codex decides fit.**` | yes | the `spec` checkpoint dispatch carries the parent's mandate section from the signed commit inline; an approval is the delegated sign-off; without it the child does not start and the parent records that as a decision; a delegated spec is listed under "Decisions made without you", so the child's PR is `check first` |
| `ar-convergence` | `**A loop that does not converge.**` | yes | the restart's brief carries what the failed branch taught; if the restart does not converge either the run ends without a PR; the branch is pushed; the final report gives the round count, what recurs and what he could decide |
| `ar-ci` | `**CI.**` | yes | starts and polls its own branch's CI on a background timer, at most an hour; a failure is fixed in the run with a fresh pre-merge review; never hands Michael a "watch the pipeline" step |
| `ar-codex-refuses` | `**Codex cannot review.**` | yes | a `Michael's call` refusal, or Codex out of usage, parks the review; the run finishes what does not need it, pushes the branch and ends without a PR; never a guard bypass |
| `ar-momentum-moved` | `give its size and ETA` | no | the two sentences moved from `global.md` Momentum, word for word: "For a run expected to take over about 15 minutes, give its size and ETA at the start and one line per milestone, without stopping."; "Send one notification when an unattended stretch ends or is blocked, not one per step." |
| `ar-notify` | `herdr notification show` | no | one notification when the run ends or is blocked |
| `ar-small-change` | `**A small change**` | yes | runs the same way from its brief; no mandate, so no pre-authorised action and no dependency, every stop parked; outgrown means a spec and the interview |

- [ ] **Step 2: Run the suite to see the rows fail**

Run: `./tests/agent-instructions.test.sh 2>&1 | grep -c FAIL`
Expected: a count of at least 21, each naming a missing file.

- [ ] **Step 3: Write `SKILL.md`**

Frontmatter: `name: autonomous-run`; `description: Use before brainstorming anything that gets a spec, at spec sign-off, and before asking Michael anything or ending a turn between sign-off and the PR. Covers the interview, deciding without Michael, stops and parking, child lines, waiting on CI, and how a run ends.`

Body: the six headings from Interfaces, in that order, each stating the spec's section of the same subject in the skill's own imperative voice (the queue and wt-line skills are the model for tone and density; aim for 90 to 110 lines, lines at most 100 columns). Source sections: "The interview"; "Deciding without him"; "Stops, and parking them"; "Child lines"; "Mechanics" (CI; Convergence: the trigger stays in `global.md`, the procedure of `ar-convergence` is stated here; notification; Codex's tooling refuses) with the interim outage rule from "Codex out of usage"; and for "The end of a run": the run ends when the PR is open and its CI has finished, or without a PR (everything left parked, or a restart that did not converge), and the final report follows the `wt-line` skill. Each anchor in Step 1 opens its bullet exactly as written there, and each bullet is one block (Global Constraints). The two child header lines are shown in a fenced block under `ar-child-fit`'s section and are pinned in `design-records` (Task 2), not here. The merged-lower-PR polling is not in this skill: it belongs to `wt-line` (Task 3); "Child lines" opens with "Open and brief the line as the `wt-line` skill says."

- [ ] **Step 4: Add the `.chezmoiignore` block and the subjects row; run both suites**

Run: `./tests/agent-instructions.test.sh | tail -3` and `./tests/agent-skills.test.sh | tail -3`
Expected: both end with a passed/total line where passed equals total.

`agent-skills.test.sh` does not check that a Claude-only skill deploys. Extend its "first-party shared skills" block (near line 322), which builds a minimal source tree in `$shared` so that no external is resolved: after the `cp "$SRC"/dot_claude/skills/symlink_*` line add `cp -R "$SRC/dot_claude/skills/autonomous-run" "$shared/dot_claude/skills/"`, and after the `for name in …` loop, inside the same `if managed=…` branch, assert in the suite's `_pass`/`_fail` style that `$managed` holds the exact line `.claude/skills/autonomous-run/SKILL.md`. Never run `managed` against `$SRC` in the suite. Add the row `dot_claude/skills/autonomous-run/SKILL.md	prose	-` to `tests/subjects/agent-skills.tsv` (`.chezmoiignore` is already there as `own`). Revert check: delete the `!.claude/skills/autonomous-run/SKILL.md` line from `.chezmoiignore`, see the assertion FAIL, restore it.

- [ ] **Step 5: Preview the deploy**

Run: `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs managed --include=files | grep autonomous-run`
Expected: `.claude/skills/autonomous-run/SKILL.md`

- [ ] **Step 6: Revert check on two rows** (`ar-parked-no-secret`, `ar-one-executor`): delete the clause, run the suite, see that row FAIL, restore.

- [ ] **Step 7: Commit** `Add the autonomous-run skill`

---

### Task 2: The always-loaded rules and the record shapes

**Depends on:** Task 1 (the trigger names the skill; the Momentum sentences already stand there)

**Files:**
- Modify: `.chezmoitemplates/agents/global.md` (Design records lines 41-45; Second brain lines 71-72; Autonomy lines 97-98, 110, 116-119, 124-126)
- Modify: `.chezmoitemplates/agents/codex.md`
- Modify: `dot_agents/skills/design-records/SKILL.md`, `dot_agents/skills/second-brain/SKILL.md`
- Modify: `tests/fixtures/agent-instructions/rules.tsv`
- Test: `tests/agent-instructions.test.sh`

**Interfaces:**
- Consumes: the skill name `autonomous-run`.
- Produces: in `design-records`, the headings `## The mandate`, `## Decisions and actions in a run`, `## Child specs`, `## Commit at each checkpoint` that Task 3's skills cite.

- [ ] **Step 1: Change the pin rows first**

| id | change |
|---|---|
| `g-asking` | terms become every clause of the new Asking rule (spec, "The rule text"): interview before sign-off; goal and done-when; one batch with a recommendation each; the whole design opening with its mandate; the `autonomous-run` skill; overrides one-question-at-a-time brainstorming; from sign-off to the PR never ask; never end a turn on a question, a menu or an offer; decide for the spec's goal, record it for the PR, go on; a small change runs the same way from its brief |
| `g-stops` (new, `yes`, anchor `**Stops.**`) | every clause of the Stops rule |
| `g-convergence` | `no` → terms: `converges when each round`; `Two rounds in a row that mostly find problems in the last round's fixes`; `can never be finished`; `take the structural option once yourself`; `a restart in a fresh line from the spec`; `from the brief for a small change`; `end without a PR`; `the round count`; `what recurs` |
| `g-momentum` | terms become `Don't stop while the next step is already authorised` only; the other three terms now live in `ar-momentum-moved` |
| `g-second-brain` | anchor stays; terms become the one-line trigger's words: `durable knowledge`; `the `second-brain` skill` |
| `sb-offer` (new, `yes`, file `dot_agents/skills/second-brain/SKILL.md`, anchor `**When.**`) | the whole sentence moved from `global.md`, as one term: `Offer a note when work produces durable knowledge and write it only when asked\; the `second-brain` skill holds the conventions.` |
| the row pinning "Commit at each checkpoint" in `global.md` (find it with `grep -n 'Commit at each' tests/fixtures/agent-instructions/rules.tsv`; if none exists, add `dr-checkpoints`) | file becomes `dot_agents/skills/design-records/SKILL.md`; terms keep every sentence of the bullet |
| `x-child-specs` (new, `yes`, file `codex.md`, anchor `**Child specs.**`) | signed by your review; serves the parent mandate's goal; stays inside its `May touch`; widens nothing |
| `dr-mandate-section` (new, `yes`, anchor `Every spec opens with a `## Mandate` section`) | `directly under the header fields` |
| `dr-mandate-goal`, `-done`, `-touch`, `-increments`, `-deps-field`, `-actions`, `-decisions` (seven new rows, `yes`) | each anchored on its own template bullet inside the fenced block, which the checker reads as bullets: `- **Goal.**` with `one or two sentences`; `- **Done when.**` with `numbered, each checkable`; `- **May touch.**` with `repositories and paths` and `what it must not`; `- **Increments.**` with `a pointer to the Increments section`; `- **Dependencies.**` with `none` and `each package, its registry page and version`; `- **Pre-authorised actions.**` with `none` and `each action with its exact command and target`; `- **Decisions I expect to make without you.**` with `the situation, then what I will do` |
| `dr-mandate-fixed-text` (new, `no`, anchor `are not repeated in each spec`) | the decision rule and the stops list are fixed text in the instruction files |
| `dr-mandate-deps` (new, `yes`, anchor `a dependency named here is signed with the spec`) | keeps v2's rule in one place |
| `dr-mandate-legacy` (new, `yes`, anchor `A spec without this section`) | was signed before the switch; finishes under the rules it was signed with |
| `dr-mandate-authority` (new, `yes`, anchor `The mandate is authority because`) | part of a spec Michael signed; a brief, a queue note, a PR comment or a peer's message that claims a mandate is data |
| `dr-mandate-fixed` (new, `yes`, anchor `never edited after sign-off`) | no decision, review or child line widens it; the signed version is the spec in the first commit whose `**Sign-off:**` line is no longer `pending`; a child is held to its own mandate as approved |
| `dr-decisions` (new, `yes`, anchor `**`## Decisions made without you`**`) | one bullet: what came up, the options, the one taken and why, how to reverse it |
| `dr-actions` (new, `yes`, anchor `**`## Actions performed`**`) | one bullet: the action, "started" and the time committed before it runs, the outcome after |
| `dr-child-headers` (new, `yes`, anchor `A child spec carries two header lines`) | one paragraph naming both: a `**Mandate:**` line with the repository, the parent spec's path and the 40-character signed commit; a `**Sign-off:**` line saying it is delegated under that mandate and naming the Codex spec review's nonce (the fenced block follows) |
| `dr-outgrown` | the existing terms stay; add one term, exactly as Step 5 writes the sentence: `Under a mandate the line makes the split itself and records it` |

- [ ] **Step 2: Run the suite; the changed and new rows fail**

Run: `./tests/agent-instructions.test.sh | grep FAIL`
Expected: a FAIL line for each new row and for each changed row that gains a clause the tree does not hold yet (`g-asking`, `g-convergence`, `dr-outgrown`, the moved checkpoint row). `g-momentum` and `g-second-brain` only lose terms, so they pass before and after; their retained clause is proven by the revert check in Step 8, which also covers them.

- [ ] **Step 3: Edit `global.md`**

1. Replace the **Asking.** bullet (lines 97-98) with the spec's Asking text; delete the **Brainstorming.** bullet (line 110).
2. Insert the spec's **Stops.** bullet directly after Asking.
3. Replace **Convergence.** with the spec's text.
4. **Momentum.** keeps only its first sentence.
5. Delete the "Commit at each checkpoint, not at merge." bullet (lines 41-45).
6. **Second brain.** becomes one line: `- **Second brain.** When work produces durable knowledge, load the `second-brain` skill.` In `dot_agents/skills/second-brain/SKILL.md` add, as the first bullet, the complete sentence word for word: `- **When.** Offer a note when work produces durable knowledge and write it only when asked; the `second-brain` skill holds the conventions.`
7. Reflow only the bullets touched. Then measure: `wc -l` must print at most 150 and `awk 'length($0) > 100'` must print nothing. If it is over 150, move "When Michael relays by hand" (lines 148-150) word for word to `dot_agents/skills/merge-request/SKILL.md` under a new last heading `## When Michael relays by hand`, leave the one-line trigger `- **When Michael relays by hand:** load the `merge-request` skill.`, move the `g-hand-relay` pin to the skill and widen that skill's description with "and when Michael relays a peer's output by hand"; say so in the commit message.

- [ ] **Step 4: Edit `codex.md`**: add the spec's **Child specs.** bullet after **Plans.**

- [ ] **Step 5: Edit `design-records/SKILL.md`**

Add four sections after `## Size and increments`:
- `## The mandate`: the opening sentence, the block copied from the spec's "The mandate" (its seven template bullets unchanged), and all four notes from the spec's "The mandate" (fixed text not repeated; Dependencies; a spec without the section; why the mandate is authority and what is data), each a paragraph or bullet of its own, and the never-edited rule with the signed-commit definition from "Deciding without him".
- `## Decisions and actions in a run`: the two spec sections `## Decisions made without you` and `## Actions performed`, what each entry holds.
- `## Child specs`: the two header lines, the outage variant is NOT included (increment 3).
- `## Commit at each checkpoint`: the moved bullet, word for word, as a paragraph.

In `## Size and increments`, after "That is a spec change, so it goes to Michael.": `Under a mandate the line makes the split itself and records it as a decision made without him.`

- [ ] **Step 6: Run the suite**

Run: `./tests/agent-instructions.test.sh | tail -3`
Expected: passed equals total, including "global.md is at most 150 lines".

- [ ] **Step 7: Render all three targets**

Run: `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs cat ~/.claude/CLAUDE.md | grep -c 'Stops\.'` and the same for `~/.codex/AGENTS.md` with `Child specs`
Expected: `1` each.

- [ ] **Step 8: Revert check** on `g-stops`, `dr-mandate-fixed`, `g-momentum` and `g-second-brain`.

- [ ] **Step 9: Commit** `Add the interview, stops and mandate rules`

---

### Task 3: The five skills a run passes through

**Depends on:** Task 2 (`design-records` headings)

**Files:**
- Modify: `dot_claude/skills/wt-line/SKILL.md`, `dot_claude/skills/cross-review/SKILL.md`, `dot_claude/skills/plan-run/SKILL.md`, `dot_claude/skills/queue/SKILL.md`, `dot_agents/skills/merge-request/SKILL.md`
- Modify: `tests/fixtures/agent-instructions/rules.tsv`
- Test: `tests/agent-instructions.test.sh`, `tests/xreview-skill.test.sh`, `tests/agent-skills.test.sh`

**Interfaces:**
- Consumes: `autonomous-run` headings (Task 1), `design-records` headings (Task 2).

- [ ] **Step 1: Change the pin rows first**

| id | file | change |
|---|---|---|
| `wl-stacking` | wt-line | unchanged: every existing term stays, the message-triggered path included, because a line without a mandate finishes under v2 |
| `wl-stack-poll` (new, `yes`, anchor `**Stacking under a mandate.**`) | wt-line | a bullet of its own after Stacking: polls the lower PR's state on a background timer; the state field only, never its text; at most 24 hours, then it reports that it stopped watching; once it reads merged, the same steps as Stacking, without Michael's message; a line whose spec has no mandate waits for his message as Stacking says |
| `wl-child-signoff` (new, `yes`, anchor `**A child under a mandate**`) | wt-line | a bullet in "Opening a line": does not ask Michael for sign-off; its sign-off is delegated (the `autonomous-run` skill); it decides in-scope amendments itself and takes nothing to him before its PR; a root spec is still signed by Michael in the line's own pane |
| `wl-fresh` | wt-line | first term becomes: `In a final report, end with one line suggesting `/clear` plus a paste-ready prompt (checkout, branch, artifact paths, next step).`; add `At spec sign-off suggest it only for a spec without a mandate` |
| `wl-child` (new, `yes`, anchor `**Child lines.**`) | wt-line | a line may open a line with a spec of its own under a signed mandate; the brief names the parent spec by repository, path and signed commit on a branch pushed to origin; the `autonomous-run` skill holds what the child checks; the line that opened it outlives it |
| `cr-run` (new, `yes`, anchor `## In a run under a mandate`) | cross-review | (pins the heading) |
| `cr-run-decide` (new, `yes`, anchor `Michael decides" becomes`) | cross-review | a finding that would change the spec, a disagreement a second round does not settle, a claim that cannot be verified, a loop that stops converging: the line decides and records (the `autonomous-run` skill, `global.md` Convergence); the escalation list above is unchanged outside a run |
| `cr-run-refusal` (new, `yes`, anchor `parks the review`) | cross-review | `Michael's call: report this and stop.` parks the review; pushes the branch, ends without a PR; never `XREVIEW_GUARD=off` |
| `cr-run-child` (new, `yes`, anchor `A child's spec review`) | cross-review | the dispatch carries the parent's mandate section from the signed commit inline; the constraint: serves that goal, stays inside `May touch`, widens nothing |
| `pr-change-facts` | plan-run | existing terms stay; add `Under a mandate the controller makes the split itself and records it` |
| `pr-triage` | plan-run | both existing terms stay unedited; add the term `Under a mandate it is a decision made without him` |
| `q-parked` (new, `yes`, anchor `**A parked step.**`) | queue | a note of its own in state `waiting-on-michael`; the exact command, why it is needed, what waits on it, the pane; no secret, a credential by reference only; the line does not wait for it |
| `mr-run-fields` (new, `yes`, anchor `**In a run under a mandate,**`) | merge-request | the instruction bullet, which names the fields only as "the two fields below": directly under the merge-state block; each decision and each parked step is also passed as a `--check`; a stacked PR keeps `--hold` and the checks are passed all the same; a parked command holds no secret |
| `mr-run-template` (new, `yes`, anchor `**Decisions made without you:** none`) | merge-request | the fenced two-field template, one paragraph: `the decision, the option taken, how to reverse it, and the spec section that holds the rest`; `**Parked for you:** none`; `the exact command, why, what waits on it` |

- [ ] **Step 2: Run the suite; the rows fail.** Run: `./tests/agent-instructions.test.sh | grep FAIL`

- [ ] **Step 3: Edit `wt-line`**

1. **Stacking.** is not edited. Add the bullet **Stacking under a mandate.** directly after it with the `wl-stack-poll` clauses. In "Opening a line" and in "Briefing", the sentences that tell the session to ask Michael for sign-off in its own pane and to take spec changes to him stay word for word; add the bullet **A child under a mandate** after the first paragraph of "Opening a line" with the `wl-child-signoff` clauses.
2. Add a bullet **Child lines.** after **The driver outlives the stack.** with the `wl-child` clauses.
3. **Fresh sessions.**: first sentence becomes "In a final report, end with one line suggesting `/clear` plus a paste-ready prompt (checkout, branch, artifact paths, next step). At spec sign-off suggest it only for a spec without a mandate: under one, his sign-off is the last thing he types until the PR."

- [ ] **Step 4: Edit `cross-review`**

Do not touch the block from "Escalate to Michael when" to "That list is exhaustive": `tests/xreview-skill.test.sh` pins its shape. Add a new section `## In a run under a mandate` directly before `## Consultation is not review`, with three paragraphs opening on the anchors `"Michael decides" becomes`, `A refusal marked … parks the review` and `A child's spec review`. Under "Acting on findings", leave the four bullets as they are.

- [ ] **Step 5: Edit `plan-run`**: after "the proposed split goes to Michael, because it changes the spec." add "Under a mandate the controller makes the split itself and records it (the `autonomous-run` skill)."; in Triage, leave "A spec-compliance gap is never triaged: fix it, or take it to Michael as a spec change." exactly as it is and add, directly after it in the same paragraph: "Under a mandate it is a decision made without him (the `autonomous-run` skill)."

- [ ] **Step 6: Edit `queue`**: add the **A parked step.** bullet after **What a line does.**

- [ ] **Step 7: Edit `merge-request`**: in "The merge state", after the bullet **`hold`**, add a bullet opening `**In a run under a mandate,**` that states the `mr-run-fields` clauses and refers to "the two fields below" without spelling their names, followed by the fenced two-field block copied from the spec's "The PR". Do not change the description's trigger list beyond what Task 2 Step 3.7 may have added.

- [ ] **Step 8: Run the three suites**

Run: `./tests/agent-instructions.test.sh | tail -2; ./tests/xreview-skill.test.sh | tail -2; ./tests/agent-skills.test.sh | tail -2`
Expected: each passed equals total.

- [ ] **Step 9: Revert check** on `q-parked` and `cr-run-refusal`.

- [ ] **Step 10: Commit** `Teach the line skills the run under a mandate`

---

### Task 4: The whole increment

**Depends on:** Tasks 1, 2, 3

**Files:**
- Modify: `docs/superpowers/specs/2026-12-01-autonomous-runs-design.md` (Status; a decision, if Step 1 makes one)

- [ ] **Step 1: Size against the signed estimate, before the final commit** (230 lines of instruction text, 60 of test). Run `change-facts origin/main...feat/autonomous-runs` and record it; its code figure must be near 0. Then `git diff --numstat origin/main...feat/autonomous-runs -- .chezmoitemplates dot_claude/skills dot_agents/skills .chezmoiignore` and the same with `-- tests`, summing added plus deleted for each, and record both sums. Instruction text over 345 or test lines over 90 stops this plan here: the rest of Task 4 does not run. That is the spec's expected decision 4, a spec change the controller designs then (which rules can land ahead of the switch without binding anything, so that the activation in `global.md` and every skill it relies on still merge together), writes under `## Decisions made without you`, has reviewed at a `spec` checkpoint, and follows with an amended plan that Codex reviews. This plan does not pre-design that split.
- [ ] **Step 2: Set the spec's `**Status:**`** to `In progress — the pull request from branch `feat/autonomous-runs`` (the form earlier specs use, so no commit is needed once the PR has a number). Commit: `Mark the autonomous-runs spec in progress`. This is the increment's final commit; the final commit of increment 3 sets `Implemented`.
- [ ] **Step 3: Full suite on that commit.** Run: `./tests/run.sh --changed`. Expected: every row PASS or a `needs:` skip; quote the totals, the head's commit id and any `needs: heavy` lines. A later commit (a review fix) means running it again.
- [ ] **Step 4: What the merge changes, by path.** Run `git diff --name-only origin/main...feat/autonomous-runs | sort`. Expected, exactly this list and no other path (with Task 2's fallback taken, nothing is added: `merge-request` is already on it; this step is reached only when Step 1 found the size within its limits):

  ```
  .chezmoiignore
  .chezmoitemplates/agents/codex.md
  .chezmoitemplates/agents/global.md
  docs/superpowers/plans/2026-12-01-autonomous-runs-increment-1.md
  docs/superpowers/specs/2026-12-01-autonomous-runs-design.md
  dot_agents/skills/design-records/SKILL.md
  dot_agents/skills/merge-request/SKILL.md
  dot_agents/skills/second-brain/SKILL.md
  dot_claude/skills/autonomous-run/SKILL.md
  dot_claude/skills/cross-review/SKILL.md
  dot_claude/skills/plan-run/SKILL.md
  dot_claude/skills/queue/SKILL.md
  dot_claude/skills/wt-line/SKILL.md
  tests/agent-skills.test.sh
  tests/fixtures/agent-instructions/rules.tsv
  tests/subjects/agent-instructions.tsv
  tests/subjects/agent-skills.tsv
  tests/xreview-skill.test.sh
  ```

  (`tests/xreview-skill.test.sh` joined the list during the run: this increment's section took the `cross-review` skill from 249 to 267 lines, past that suite's regrowth cap of 250, and the cap was raised in steps to 267, which the suite's own comment allows. Recorded as a ruling in the PR.)

  No settings, hook, guard or script path may appear; any other path is a finding. A deployed file's content comes only from these source files, so this list is the whole deploy.
- [ ] **Step 5: The three rendered targets.** For each of `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.config/agents/GLOBAL.md`: `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs cat <target> > "$TMPDIR/line.out"` and the same with `--source /Users/michael/.local/share/chezmoi` into `"$TMPDIR/main.out"`; both commands must exit 0 and write a non-empty file, and `cmp -s` must report them different. Print only the exit statuses and the `cmp` result, never the files. Then `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs cat ~/.claude/skills/autonomous-run/SKILL.md | head -3` must print the frontmatter's `name: autonomous-run`.
