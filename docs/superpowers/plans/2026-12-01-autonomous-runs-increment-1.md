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
- Modify: `tests/subjects/agent-instructions.tsv` (row `dot_claude/skills/autonomous-run/SKILL.md	prose	own`)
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
| `ar-stops-list` | `**A stop** is` | yes | the definition sentence and all seven bullets of the spec's "Stops, and parking them", plus the unnamed dependency |
| `ar-preauthorised` | `**Pre-authorised.**` | yes | exact command and target, once, as written; the never-list (production, deleting data or infrastructure, secrets and tokens, forge settings, a message to a person) |
| `ar-one-executor` | `**One executor, once.**` | yes | only the line whose own signed mandate names it; a child never; `## Actions performed` committed "started" before and the outcome after; uncertain means park |
| `ar-parked` | `**Parked.**` | yes | parked alone; queue note `waiting-on-michael` with the exact command, why, what waits on it; final report and PR; the run continues; a run where everything left depends on parked steps ends and says so |
| `ar-parked-no-secret` | `**A parked command holds no secret.**` | yes | credential by reference, never by value; only that form reaches the queue, the report, `merge-state` and the PR |
| `ar-branch-never-stops` | `**Everything that lives only in the branch never stops:**` | yes | the spec's list; a safety-boundary change is declared with `--boundary` |
| `ar-child` | `**A child with a spec of its own**` | yes | the two header lines; the signed commit (first commit whose `**Sign-off:**` names Michael); the four things the child checks from git; `May touch` inside the parent's, dependencies among the parent's, `Pre-authorised actions` none, no child with a spec of its own; Codex's `spec` review with the parent mandate inline is the delegated sign-off; without approval the child does not start; listed under "Decisions made without you" |
| `ar-ci` | `**CI.**` | yes | starts and polls its own branch's CI on a background timer, at most an hour; a failure is fixed in the run with a fresh pre-merge review; never hands Michael a "watch the pipeline" step |
| `ar-codex-refuses` | `**Codex cannot review.**` | yes | a `Michael's call` refusal, or Codex out of usage, parks the review; the run finishes what does not need it, pushes the branch and ends without a PR; never a guard bypass |
| `ar-momentum-moved` | `give its size and ETA` | no | the two sentences moved from `global.md` Momentum, word for word: "For a run expected to take over about 15 minutes, give its size and ETA at the start and one line per milestone, without stopping."; "Send one notification when an unattended stretch ends or is blocked, not one per step." |
| `ar-notify` | `herdr notification show` | no | one notification when the run ends or is blocked |
| `ar-small-change` | `**A small change**` | yes | runs the same way from its brief; no mandate, so no pre-authorised action and no dependency, every stop parked; outgrown means a spec and the interview |

- [ ] **Step 2: Run the suite to see the rows fail**

Run: `./tests/agent-instructions.test.sh 2>&1 | grep -c FAIL`
Expected: a count of at least 17, each naming a missing file.

- [ ] **Step 3: Write `SKILL.md`**

Frontmatter: `name: autonomous-run`; `description: Use before brainstorming anything that gets a spec, at spec sign-off, and before asking Michael anything or ending a turn between sign-off and the PR. Covers the interview, deciding without Michael, stops and parking, child lines, waiting on CI, and how a run ends.`

Body: the six headings from Interfaces, in that order, each stating the spec's section of the same subject in the skill's own imperative voice (the queue and wt-line skills are the model for tone and density; aim for 90 to 110 lines, lines at most 100 columns). Source sections: "The interview"; "Deciding without him"; "Stops, and parking them"; "Child lines"; "Mechanics" (CI, Convergence is in `global.md` and is not repeated, notification, Codex's tooling refuses) with the interim outage rule from "Codex out of usage"; and for "The end of a run": the run ends when the PR is open and its CI has finished, or without a PR (everything left parked, or a restart that did not converge), and the final report follows the `wt-line` skill. Each anchor in Step 1 opens its bullet exactly as written there. The merged-lower-PR polling is not in this skill: it belongs to `wt-line` (Task 3); "Child lines" opens with "Open and brief the line as the `wt-line` skill says."

- [ ] **Step 4: Add the `.chezmoiignore` block and the subjects row; run both suites**

Run: `./tests/agent-instructions.test.sh | tail -3` and `./tests/agent-skills.test.sh | tail -3`
Expected: both end with a passed/total line where passed equals total. If `agent-skills` enumerates Claude-only skills by name (read lines 300-340), add `autonomous-run` where `queue` and `wt-line` are named; if it does not name them, change nothing there.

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
- Modify: `dot_agents/skills/design-records/SKILL.md`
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
| `g-convergence` | `no` → terms: `converges when each round`; `can never be finished`; `take the structural option once yourself`; `a restart in a fresh line from the spec`; `from the brief for a small change`; `end without a PR`; `the round count`; `what recurs` |
| `g-momentum` | terms become `Don't stop while the next step is already authorised` only; the other three terms now live in `ar-momentum-moved` |
| `g-second-brain` | anchor stays; terms become the one-line trigger's words: `durable knowledge`; `the `second-brain` skill` |
| `sb-capture` (new, `yes`, file `dot_agents/skills/second-brain/SKILL.md`, anchor `**Capturing notes:**`) | `offer a concise note, and write it only when asked` (the skill already holds the rule; this row replaces the clause the global pin no longer carries; the skill file itself does not change) |
| the row pinning "Commit at each checkpoint" in `global.md` (find it with `grep -n 'Commit at each' tests/fixtures/agent-instructions/rules.tsv`; if none exists, add `dr-checkpoints`) | file becomes `dot_agents/skills/design-records/SKILL.md`; terms keep every sentence of the bullet |
| `x-child-specs` (new, `yes`, file `codex.md`, anchor `**Child specs.**`) | signed by your review; serves the parent mandate's goal; stays inside its `May touch`; widens nothing |
| `dr-mandate-section` (new, `yes`, anchor `Every spec opens with a `## Mandate` section`) | the seven field names; a spec without the section was signed before the switch and finishes under the rules it was signed with |
| `dr-mandate-fixed` (new, `yes`, anchor `never edited after sign-off`) | no decision, review or child line widens it; the signed version is the spec in the first commit whose `**Sign-off:**` line is no longer `pending`; a child is held to its own mandate as approved |
| `dr-decisions` (new, `yes`, anchor ``## Decisions made without you``) | what came up, the options, the one taken and why, how to reverse it; `## Actions performed` with "started" before and the outcome after |
| `dr-child-headers` (new, `yes`, anchor `**Mandate:** <repository>`) | both header lines as the spec's "Child lines" gives them |
| `dr-outgrown` | add terms: `under a mandate`; `the line makes the split itself and records it` — the existing terms stay |

- [ ] **Step 2: Run the suite; the changed and new rows fail**

Run: `./tests/agent-instructions.test.sh | grep FAIL`
Expected: one FAIL line per row above.

- [ ] **Step 3: Edit `global.md`**

1. Replace the **Asking.** bullet (lines 97-98) with the spec's Asking text; delete the **Brainstorming.** bullet (line 110).
2. Insert the spec's **Stops.** bullet directly after Asking.
3. Replace **Convergence.** with the spec's text.
4. **Momentum.** keeps only its first sentence.
5. Delete the "Commit at each checkpoint, not at merge." bullet (lines 41-45).
6. **Second brain.** becomes one line: `- **Second brain.** When work produces durable knowledge, load the `second-brain` skill.`
7. Reflow only the bullets touched. Then measure: `wc -l` must print at most 150 and `awk 'length($0) > 100'` must print nothing. If it is over 150, move "When Michael relays by hand" (lines 148-150) word for word to `dot_agents/skills/merge-request/SKILL.md` under a new last heading `## When Michael relays by hand`, leave the one-line trigger `- **When Michael relays by hand:** load the `merge-request` skill.`, move the `g-hand-relay` pin to the skill and widen that skill's description with "and when Michael relays a peer's output by hand"; say so in the commit message.

- [ ] **Step 4: Edit `codex.md`**: add the spec's **Child specs.** bullet after **Plans.**

- [ ] **Step 5: Edit `design-records/SKILL.md`**

Add four sections after `## Size and increments`:
- `## The mandate`: the block and its three notes from the spec's "The mandate", and the never-edited rule with the signed-commit definition from "Deciding without him".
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

- [ ] **Step 8: Revert check** on `g-stops` and `dr-mandate-fixed`.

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
| `wl-stacking` | wt-line | the term `once the lower one has merged and Michael has said so in one message` becomes `once the lower one has merged`; add terms: `polls the lower PR's state`; `the state field only, never its text`; `at most 24 hours`; `reports that it stopped watching`; `every stacked increment needs one extra review round` replaces the "one message from Michael and one extra review round" clause |
| `wl-fresh` | wt-line | first term becomes: `In a final report, end with one line suggesting `/clear` plus a paste-ready prompt (checkout, branch, artifact paths, next step).`; add `At spec sign-off suggest it only for a spec without a mandate` |
| `wl-child` (new, `yes`, anchor `**Child lines.**`) | wt-line | a line may open a line with a spec of its own under a signed mandate; the brief names the parent spec by repository, path and signed commit on a branch pushed to origin; the `autonomous-run` skill holds what the child checks; the line that opened it outlives it |
| `cr-run` (new, `yes`, anchor `## In a run under a mandate`) | cross-review | (pins the heading) |
| `cr-run-decide` (new, `yes`, anchor `Michael decides" becomes`) | cross-review | a finding that would change the spec, a disagreement a second round does not settle, a claim that cannot be verified, a loop that stops converging: the line decides and records (the `autonomous-run` skill, `global.md` Convergence); the escalation list above is unchanged outside a run |
| `cr-run-refusal` (new, `yes`, anchor `parks the review`) | cross-review | `Michael's call: report this and stop.` parks the review; pushes the branch, ends without a PR; never `XREVIEW_GUARD=off` |
| `cr-run-child` (new, `yes`, anchor `A child's spec review`) | cross-review | the dispatch carries the parent's mandate section from the signed commit inline; the constraint: serves that goal, stays inside `May touch`, widens nothing |
| `pr-change-facts` | plan-run | existing terms stay; add `Under a mandate the controller makes the split itself and records it` |
| `pr-triage` | plan-run | existing terms stay; add `under a mandate, as a decision made without him` |
| `q-parked` (new, `yes`, anchor `**A parked step.**`) | queue | a note of its own in state `waiting-on-michael`; the exact command, why it is needed, what waits on it, the pane; no secret, a credential by reference only; the line does not wait for it |
| `mr-run-fields` (new, `yes`, anchor `**Decisions made without you:**`) | merge-request | both fields directly under the merge-state block; each decision and parked step also a `--check`; a stacked PR keeps `--hold` and the checks are passed all the same; a parked command holds no secret |

- [ ] **Step 2: Run the suite; the rows fail.** Run: `./tests/agent-instructions.test.sh | grep FAIL`

- [ ] **Step 3: Edit `wt-line`**

1. **Stacking.**: replace "So once the lower one has merged and Michael has said so in one message, the line rebases…" with "So the line polls the lower PR's state on a background timer (the state field only, never its text; at most 24 hours, then it reports that it stopped watching). Once the lower one has merged, the line rebases…"; the rest of the sentence is unchanged. Replace the cost sentence with "The cost is named: every stacked increment needs one extra review round, so a line stacks only when waiting for the merge would leave it idle."
2. Add a bullet **Child lines.** after **The driver outlives the stack.** with the `wl-child` clauses.
3. **Fresh sessions.**: first sentence becomes "In a final report, end with one line suggesting `/clear` plus a paste-ready prompt (checkout, branch, artifact paths, next step). At spec sign-off suggest it only for a spec without a mandate: under one, his sign-off is the last thing he types until the PR."

- [ ] **Step 4: Edit `cross-review`**

Do not touch the block from "Escalate to Michael when" to "That list is exhaustive": `tests/xreview-skill.test.sh` pins its shape. Add a new section `## In a run under a mandate` directly before `## Consultation is not review`, with three paragraphs opening on the anchors `"Michael decides" becomes`, `A refusal marked … parks the review` and `A child's spec review`. Under "Acting on findings", leave the four bullets as they are.

- [ ] **Step 5: Edit `plan-run`**: after "the proposed split goes to Michael, because it changes the spec." add "Under a mandate the controller makes the split itself and records it (the `autonomous-run` skill)."; in Triage, after "or take it to Michael as a spec change" add ", or under a mandate, as a decision made without him".

- [ ] **Step 6: Edit `queue`**: add the **A parked step.** bullet after **What a line does.**

- [ ] **Step 7: Edit `merge-request`**: in "The merge state", after the bullet **`hold`**, add a bullet opening `**Decisions made without you:**` that shows the two-field block from the spec's "The PR" and states the `--check`, `--hold` and no-secret clauses. Do not change the description's trigger list beyond what Task 2 Step 3.7 may have added.

- [ ] **Step 8: Run the three suites**

Run: `./tests/agent-instructions.test.sh | tail -2; ./tests/xreview-skill.test.sh | tail -2; ./tests/agent-skills.test.sh | tail -2`
Expected: each passed equals total.

- [ ] **Step 9: Revert check** on `q-parked` and `cr-run-refusal`.

- [ ] **Step 10: Commit** `Teach the line skills the run under a mandate`

---

### Task 4: The whole increment

**Depends on:** Tasks 1, 2, 3

**Files:**
- Modify: `docs/superpowers/specs/2026-12-01-autonomous-runs-design.md` (Status only)

- [ ] **Step 1: Full suite.** Run: `./tests/run.sh --changed`. Expected: every row PASS or a `needs:` skip; quote the totals and any `needs: heavy` lines.
- [ ] **Step 2: The change as its user meets it.** Run `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs apply --dry-run --verbose 2>&1 | grep '^diff' | grep -v settings.json`. Expected: diffs for `.claude/CLAUDE.md`, `.codex/AGENTS.md`, `.config/agents/GLOBAL.md`, the six Claude skills and the shared skills, and nothing else. Never print a diff of `settings.json`.
- [ ] **Step 3: `change-facts origin/main...feat/autonomous-runs`**; record the output. Code lines must be 0 or near it; text is not counted against the ceiling.
- [ ] **Step 4: Set the spec's `**Status:**` to `In progress`** with the PR reference once it exists; the final commit of increment 3 sets `Implemented`.
- [ ] **Step 5: Commit** `Mark the autonomous-runs spec in progress`
