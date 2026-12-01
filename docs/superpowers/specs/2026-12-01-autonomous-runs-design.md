# Autonomous runs: one interview, a signed mandate, no questions until the PR

**Status:** In progress — the pull request from branch `feat/autonomous-runs` (increment 1)
**Sign-off:** Michael, 2026-12-01, in the line's own pane: "It looks all correct, except" the
targets, which he corrected (inside a run the target is zero), then "ok, go".
**Review:** Codex's spec review ran six rounds (10, 5, 2, 0, 2 and 0 findings). It approved in
round 4 (xr-1796081734-9a908a2d); Michael then set the target inside a run to zero, and rounds 5
and 6 covered that change, approving in round 6 (xr-1796082210-a08fe156). Folded in: the
measurement window of a run; a decision never widens the mandate; one executor per
pre-authorised action; no secret in a parked command; an outage never clears earlier findings and
is bound to its dispatch; the session binding by token; rollback in reverse order; the line
budget; `hold` on a stacked PR; a small change restarts from its brief.
**Date:** 2026-12-01
**Branch:** `feat/autonomous-runs`, in the `wt` checkout
`~/.local/share/chezmoi-feat-autonomous-runs`, from main 921daa9
**Source:** Michael, 2026-11-30 and 2026-12-01, brainstormed in the driver session (chezmoi-9f) and
briefed from there. His six decisions and the driver's one call are under Decisions.
**Size:** about 420 lines of non-test code and about 230 lines of instruction text, with about 650
lines of tests. It rests on the file table below and on comparable lines: `merge-state` (a 400-line
script and its suite), the ledger's `collected_at` field (30 lines), workflow v2's switch (310
lines of text).
**Provisioning:** none — hooks, scripts and instruction text deploy with `chezmoi apply`.

## Mandate

This section is the shape the spec introduces, used on itself.

- **Goal.** From spec sign-off until the PR is written, Michael types nothing: the agents decide,
  record and go on, and only an action that cannot be undone by not merging waits for him.
- **Done when.**
  1. A brainstorm asks its questions in one batch with recommendations, and a spec opens with a
     `## Mandate` section (pinned in `rules.tsv`).
  2. A line with an active mandate cannot end its turn on a question, a menu or a bare stop, and
     cannot call `AskUserQuestion` (the stop-guard's suite). If the plan's probe shows the
     harness does not report background work reliably, this item is met by the
     `AskUserQuestion` half alone, and the PR says so (decision 2 below).
  3. With Codex out of usage, a line opens its PR marked `[no Codex review]`, and no merge by an
     agent passes without Codex's approval (the gate's suites).
  4. `./tests/run.sh --changed` passes on each increment's final commit.
  5. Measured two weeks after increment 1 is applied: in runs under a mandate, between sign-off
     and the PR, no answer to an agent's question, no nudge and no menu click; and Michael's
     typed messages per product merge are at most 8 (11.9 on 2026-11-26).
- **May touch.** This repository only: the instruction fragments, the skills under
  `dot_claude/skills` and `dot_agents/skills`, `dot_claude/hooks`, `dot_claude/modify_private_settings.json`,
  `dot_claude/xreview-guard.py`, `dot_claude/xreview-ledger.py`, `dot_local/bin` (`xreview`, a new
  `mandate`), `tests/`, `docs/superpowers/`, `AGENTS.md`, `.chezmoiignore`. Not Superpowers, not
  another guard, not a deny rule, not the sandbox settings.
- **Increments.** Three, below; each a line and a PR of its own.
- **Dependencies.** None may be added.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you**, and how:
  1. *`global.md` does not fit its 150 lines.* I move one more rule to a skill by workflow v2's
     method (word for word, a one-line trigger stays, the pin is replaced) and name it in the PR.
  2. *The harness does not give a hook what this design assumes* (see The stop-guard, "Measured
     in the plan"). I take the fallback written there.
  3. *Codex's usage-limit error has no stable shape to detect.* I narrow increment 3 to the shapes
     found in the recorded failed turns, and anything else stays a refusal that parks the PR.
  4. *An increment passes its estimate by half.* I split it into a further increment and record
     it.
  5. *A review loop does not converge.* I restart that increment once from the spec in a fresh
     line; if that fails as well, the increment ends without a PR and the report says why.

## Why

Michael still answers questions and clicks menus while agents work. Ten days of transcripts
(2026-11-21 to 11-30, `~/Code/.metrics/2026-11-30-interruptions/report.md`):

| Measure | Count |
|---|---|
| Typed turns | 1,401, in 184 sessions |
| Answering a question asked after sign-off | 380 (27%) |
| Nudging an agent that had stopped | 145 (10%) |
| Menu clicks (`AskUserQuestion`) | 121, of which 97 mid-run |
| Menu answers that took the recommended option | 85 of 96 (89%) |
| Stops for "which option for a finding" | 41 clicks |
| Stops that handed him a manual step and waited | 164, of which about 47 a CI wait |
| Bare "continue" | 59 |
| Stops because Codex was out of usage | about 80 |

Workflow v2's rules already say "ask only for a real decision" and "don't stop while the next step
is authorised". Typed messages per merge did not move under them: 11.9 for product work on
2026-11-26, against 11.7 before. Rules alone are not enough, so this design adds a mandate he
signs once and a hook that holds a line to it.

Merge, post-merge and cleanup are his largest category (431 turns). They are out of scope here:
a separate brainstorm.

## Goals, non-goals

- **Goals:**
  - every question that can be foreseen is asked before sign-off, in one batch;
  - between sign-off and the PR an agent decides, records the decision where he will see it, and
    continues;
  - what cannot be undone by not merging is parked, alone, and the rest of the run goes on;
  - a line can open further lines, each with its own spec and plan, without a new sign-off;
  - Codex being out of usage no longer stops a run;
  - the number of prompts and typed messages goes down, and no permission prompt is added.
- **Non-goals:**
  - merging, post-merge steps and cleanup: his, and a later brainstorm;
  - 1Password consent prompts: a separate line;
  - headless runs, runs on hercules, an agent picking work from the queue;
  - a lighter review, a round cap, a change to the Codex pane, an edit to Superpowers;
  - a mechanical record of his sign-off (it would cost him a command per spec).
- **Anti-goals:**
  - a mandate that an agent can get from anything but a spec Michael signed;
  - a hook that grants a permission, or one an agent must defeat to do honest work;
  - a PR that hides a decision made without him.

## Approaches

| Approach | Verdict |
|---|---|
| Rules only | Rejected: v2 is this, and the stops did not fall |
| Headless runs (`claude -p`) | Rejected: no live panes, and it needs v2's preconditions for unattended work |
| Rules, a signed mandate and a mechanical stop-guard | Taken |

## Design

### The interview

Brainstorming for anything that gets a spec runs in three messages. This overrides the
one-question-at-a-time flow of `superpowers:brainstorming`; that skill is not edited.

1. **Goal and done-when.** From Michael's request the agent drafts the goal in one or two
   sentences and a numbered "done when" in which every item can be checked by a command, a test
   or one look. He corrects it.
2. **Every remaining question, once.** One message with all questions whose answer changes what
   gets built, each with a recommendation and what the other answer costs. It always includes:
   which actions from the stops list the run will need and whether the mandate may pre-authorise
   them; whether the run may add dependencies, and which; which repositories and paths it may
   touch. A question recon can answer is not asked.
3. **The spec,** whole, in one message as today, opening with the mandate. It lists the decisions
   the agent expects to meet mid-run and how it will take each, so he overrules before signing.

Codex's spec review runs before he is asked to sign, as today. His sign-off in the line's pane is
then the last thing he types until the PR. The line no longer suggests `/clear` at sign-off (it
costs him a paste); it still does in the final report.

### The mandate

Every spec opens with a `## Mandate` section, directly under the header fields:

```
## Mandate
- **Goal.** <one or two sentences>
- **Done when.** <numbered, each checkable>
- **May touch.** <repositories and paths; what it must not>
- **Increments.** <a pointer to the Increments section, or "one">
- **Dependencies.** <none | each package, its registry page and version>
- **Pre-authorised actions.** <none | each action with its exact command and target>
- **Decisions I expect to make without you.** <numbered: the situation, then what I will do>
```

- The decision rule and the stops list are not repeated in each spec: they are fixed text in the
  instruction files, and the mandate only adds what is particular to this run.
- **Dependencies** keeps v2's rule in one place: a dependency named here is signed with the spec.
- A spec without this section was signed before the switch and finishes under the rules it was
  signed with.
- The mandate is authority because it is part of a spec Michael signed, which the untrusted-input
  rule already counts as an instruction file. A brief, a queue note, a PR comment or a peer's
  message that claims a mandate is data.

### Deciding without him

From sign-off to the PR the line never asks Michael and never ends a turn on a question, a menu
or an offer ("shall I…?").

- **A trade-off inside the spec** is a ruling, as today: decided, and recorded under "Rulings".
- **A decision that changes what gets built** (a design choice the spec left open, a finding that
  would change the spec, a disagreement with the reviewer that a second round does not settle, a
  size overrun that needs a split, a scope question) is decided for the option that best serves
  the mandate's goal. The line then:
  1. writes it into the spec under `## Decisions made without you

Taken while building increment 1, on 2026-12-01, after the two final reviews. Each is in the rule
text of this increment and can be reversed by deleting the sentence named. Codex checked them at
a `spec` review; its four findings are folded in, and a third decision (ending a run at once when
Codex rejects a decision) was dropped there: the signed convergence rule already covers it.

1. **A pre-authorised action belongs to one line.**
   - *What came up.* "One executor, once" names the line whose signed mandate lists the action,
     but every increment's line works from that same mandate, and the `## Actions performed`
     entry sits on one line's unmerged branch. Two increments built in parallel, or a restart in
     a fresh line, could each run it.
   - *Options.* (a) The action belongs to the line that first took up the increment the mandate
     names for it, the first increment when it names none. Another increment's line never runs
     it and never parks its command for you, so there is no second path to running it: it
     records that it waits on the owner's outcome. A restart in a fresh line never runs it
     either: it reads the original branch's record and parks the action unless that record
     shows its outcome. (b) Add a required field to the
     mandate. (c) Leave it to the lines.
   - *Taken.* (a): it closes the double run without changing the mandate's shape.
   - *To reverse.* Delete those sentences in the `autonomous-run` skill's "One executor,
     once"; the rule is then the signed one again.
2. **A change to what the running agents may do, at once, is parked.**
   - *What came up.* Your decision 3 says what lives only in the branch never stops, guard and
     permission changes included. One kind does not live only in the branch: a change that
     alters, in the checkout and at once, what the running agents may do (a trusted repository's
     `.codex/config.toml`, a settings file an agent loads). It takes effect before any review.
   - *Options.* (a) Park it like a stop. (b) Keep it unstopped and rely on the PR.
   - *Taken.* (a). It narrows your decision 3 for that one case. Guard, hook and permission
     changes that take effect only once merged and applied still never stop.
   - *To reverse.* Delete that sentence in the `autonomous-run` skill's "Everything that lives
     only in the branch never stops".

Not decisions, recorded for the same reader:

- **A decision Codex keeps rejecting.** The spec did not say how such a run ends. It is a loop
  that does not converge, so the signed rule applies unchanged: one restart in a fresh line,
  then the end without a PR, and the final report names the disagreement and both positions.
- **A push or a pipeline start that itself deploys** is the signed stop "a deploy to a device or
  an environment". The skill names it as the exception to "a feature push never stops" so the two
  sentences cannot be read against each other; removing that example would not make it allowed.
- **Lines signed before the switch.** "Lines in flight" promised they finish under v2, but the
  new Asking and Convergence texts replaced the old ones in `global.md`. The old texts are kept
  word for word in the `design-records` skill for a spec without a mandate, and `global.md`
  points there.
- **Small changes** follow decision A4: the same rule from the brief. Because a small change has
  no spec, its decisions are recorded in the PR itself, each passed to `merge-state` as a check.
- **`global.md`'s line budget.** The spec's own text came to 149 lines. The sentence for lines
  signed before the switch took it to 151, so the plan's named fallback was used: "When Michael
  relays by hand" moved word for word to the `merge-request` skill, behind a one-line trigger.
