# Autonomous runs: one interview, a signed mandate, no questions until the PR

**Status:** Implemented — increment 1 merged as PR #65 and was applied on 2026-12-01 (its
`autonomous-run` skill was deployed at 08:54); increment 2 merged as PR #67 and was applied on
2026-12-01 (its `mandate-stop-guard.sh` hook was deployed at 14:17); increment 3, the last, merged
as PR #68 and was applied on 2026-12-02 (its `xreview-guard.py` was deployed at 09:28)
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
  1. writes it into the spec under `## Decisions made without you`: what came up, the options,
     the one taken and why, and how to reverse it; and commits that;
  2. has Codex check it: the amended spec goes to a `spec` checkpoint review, cold, before code
     is built on the decision;
  3. lists it at the top of the PR (below).
- **A decision never widens the mandate.** `May touch`, `Dependencies`, `Pre-authorised actions`
  and the stops list are limits Michael signed, and no decision, review or child line moves
  them. The `## Mandate` section is not edited after sign-off. Work that needs a path, a
  repository, a dependency or an action outside it is parked like a stop, as a scope question
  for him, and the in-scope work continues. Codex's review of an amended spec checks the section
  against the signed one: the spec as it is in the first commit on the branch whose
  `**Sign-off:**` line is no longer `pending`. For a root spec that line names Michael; for a
  child it names the delegation, so a child's amendments are held to the child's own, narrower
  mandate as it was approved, and its `**Mandate:**` line keeps pointing at the signed root.
- **He overrules at merge.** Each entry says how to reverse it, so an overruled decision is a
  follow-up commit on the same PR.
- This replaces "Michael decides" in the `cross-review` skill's list for findings that would
  change the spec and for disagreements, "take it to Michael as a spec change" in `plan-run`, and
  "the proposed split goes to Michael" in `plan-run` and `design-records`, for a run under a
  mandate only. Outside one, those texts stand.

### Stops, and parking them

**A stop** is an action that takes effect outside the branch at once and that not merging cannot
undo:

- deleting data, branches, tags or infrastructure;
- running a migration or a script against a real database or against production;
- changing forge settings, tokens, accounts or 1Password secrets;
- a message to another person: a comment in a client's tool, a mail, a chat message;
- a force-push over history others have;
- a deploy to a device or an environment;
- anything that needs his hands: a 1Password consent, `sudo`, a login.

A dependency the mandate does not name is treated the same way (Decisions, the driver's call).

- **Pre-authorised.** Where the mandate names an action with its exact command and target, the
  run performs it, once, exactly as written. Never pre-authorisable: anything against production,
  deleting data or infrastructure, secrets and tokens, forge settings, a message to a person.
- **One executor, once.** Only the line whose own signed mandate names an action performs it; a
  child line never does, and a child's mandate lists none. Before running it the line commits a
  line under `## Actions performed` in the spec (the action, "started", the time), and after it
  the outcome. A line that finds "started" without an outcome, or cannot tell whether the action
  ran (an interruption, a restart from the spec), does not run it again: it parks it.
- **Parked.** Any other stop is parked alone: a queue note in state `waiting-on-michael` with the
  exact command, why it is needed and what waits on it; the same in the final report and in the
  PR under `After merge` or `Check by hand`. The run continues with everything that does not
  depend on it. A run in which everything left depends on parked steps ends there and says so.
- **A parked command holds no secret.** It names a credential by reference (an `op://` path, a
  login he performs, a prompt the command itself shows), never by value, and only that form
  reaches the queue, the report, `merge-state` and the PR. The Secrets rule is unchanged; this
  repository is public.
- **Everything that lives only in the branch never stops:** a design choice, a change to a guard,
  a permission, a hook or a deny rule, a migration file, a new line with its own spec, plan and
  PR, a push of the feature branch, opening the PR. A change to a safety boundary is declared to
  `merge-state` with `--boundary`, as today, so its PR reads `check first`.
- "Every agent confirms first" in `global.md` stays as it is. In a run, parking is how a line
  confirms, and a pre-authorised action was confirmed in the signed mandate.
- Guard bypasses stay as they are: only when Michael asks in that conversation.

### The PR

The merge state still opens every PR. Directly under its block:

```
**Decisions made without you:** none | a numbered list: the decision, the option taken, how to
  reverse it, and the spec section that holds the rest
**Parked for you:** none | a numbered list: the exact command, why, what waits on it
```

Every decision and every parked step is also passed to `merge-state` as a `--check`, so a PR
that would otherwise read `safe to merge` reads `check first`, and `Check by hand` names them. A
stacked PR keeps its `--hold` exactly as the `wt-line` skill requires: `hold` outranks `check
first` in `merge-state`, the checks are passed all the same, and when the line runs `merge-state`
again after the fresh review and the retarget, without `--hold`, they make the state `check
first`. The two fields under the block list the decisions and parked steps in either state.
`merge-state` does not change.

### Child lines

A line may open a further line when the goal needs work the increments did not foresee. An
increment of the same spec needs only its plan, as today. A child with a spec of its own:

- **Opening.** The parent runs `wt --no-focus` and briefs the session as the `wt-line` skill
  says. The brief names the parent spec by repository, path and commit, on a branch pushed to
  origin.
- **The child's spec** carries two header lines and its own, narrower mandate:

  ```
  **Mandate:** <repository>:<parent spec path> at <40-character commit>
  **Sign-off:** delegated under that mandate; Codex spec review <nonce> approved its fit
  ```

- **The commit is the signed one:** the first commit on the parent's branch in which the spec's
  `**Sign-off:**` line names Michael. A later commit, which may hold decisions made without him,
  is never a child's authority.
- **What the child checks itself,** from git and not from the brief: the parent spec exists at
  that commit, has a `## Mandate` section and a `**Sign-off:**` line naming Michael, the commit
  is on the parent's branch at origin, and the spec's parent commit does not yet carry that
  sign-off.
- **What the child may not widen.** Its `May touch` lies inside the parent's; its `Dependencies`
  are among the parent's; its `Pre-authorised actions` are `none`, always; it opens no child
  with a spec of its own: only a spec Michael signed delegates, so a child that finds such
  work reports it to its parent, which opens that line or records why not.
- **Codex decides fit.** The child's `spec` checkpoint dispatch carries the parent's mandate
  section, taken from the signed commit, inline, and the constraint: it serves that goal, stays
  inside `May touch`, widens nothing. An approval is the delegated sign-off. Without it the
  child does not start, and the parent records that as a decision.
- **It is always visible.** A delegated spec is listed under "Decisions made without you" in the
  child's PR, so that PR is `check first`.
- **Why this is honest.** Today a line refuses a sign-off a peer relays, because a peer cannot
  carry Michael's approval. Here nobody relays one. The authority is two things he signed: the
  parent spec, and the rule in his instruction files that a child spec under a signed mandate
  needs no sign-off of its own.
- The stack stays at most two deep, and a line that opened a child still outlives it, as the
  `wt-line` skill says.

### The stop-guard

Increment 2. Two hook entries and one small command. Amended by entries 3 and 4 under
"Decisions made without you": the session is bound by its id and there is no token; and
the marker lies in the checkout's git directory, not in `.superpowers/`. Entry 5 says what
the two scripts defend against.

- **`mandate`** (`~/.local/bin/mandate`), run by the line:
  - `mandate start <spec-path>`: refuses unless the spec is committed, has a `## Mandate` section
    and a `**Sign-off:**` line that is not `pending`. It writes `.superpowers/mandate.json` in
    the checkout (execution state, already ignored by git): the spec's path and commit and the
    start time, and a random token, which it also prints.
  - `mandate end pr <url> | no-pr <reason> | blocked <reason> | paused`: ends the run.
  - `mandate status`: prints the state.
- **A `Stop` hook,** `hooks/mandate-stop-guard.sh`. While the checkout has an active mandate it
  blocks the end of a turn (`decision: block`) and gives the reason the agent acts on:

  > A mandate is active (`<spec>`). Do not end the turn on a question or a stop. Decide for the
  > goal and record it under "Decisions made without you"; park a stop in the queue and go on.
  > Waiting: start the background timer or poll first. The run is over: `mandate end …`.

  It lets the turn end when the run has ended, or when the hook's input lists background work in
  flight or a scheduled wake-up (`background_tasks`, `session_crons`): the harness then wakes
  the line by itself, so a turn that ends on a review being collected, a subagent or a CI poll
  is not a stop. It cannot loop: Claude Code itself overrides a stop hook after eight blocks in
  a row without a tool call, and the guard keeps no counter of its own.
- **A `PreToolUse` entry for `AskUserQuestion`,** the same script: denied while a mandate is
  active, with the same reason.
- **It adds no permission prompt.** Both entries deny or pass; neither asks.
- **Michael stays in control.** A message he types is answered as always; when that turn ends the
  guard sends the line back to the run. To halt a run he says so, and the line runs `mandate end
  paused`; Esc interrupts as always.
- **What it is not.** It is not a safety control and grants nothing. A line that deletes the
  marker, or starts a timer it does not need, gets today's behaviour: it stops and waits for
  him. A forged marker gains an agent no permission, no bypass and no sign-off.
- **A second session in the same checkout** (Michael opens one to ask something) is not held.
  The session id reaches hooks only, on their input, so the guard holds a session only when that
  session's own transcript (`transcript_path`, on the hook's input) contains the token `mandate
  start` printed: the session that ran the command has it in its tool output, and no other does,
  whichever reaches a hook first. Once matched, the session id is written to the marker.
- **What the documentation says** (code.claude.com/docs/en/hooks, read 2026-12-01): a `Stop`
  hook receives `session_id`, `stop_hook_active`, `last_assistant_message`, `background_tasks`
  and `session_crons`; it does not run on a user interrupt; a `PreToolUse` matcher can name
  `AskUserQuestion`; no environment variable gives a command the session id.
- **Measured in the plan,** in a scratch session, before any code, because the documentation is
  silent: the shape of a `background_tasks` entry, and that a background Bash command, a
  background subagent and a `ScheduleWakeup` each appear; whether `/clear` or a resume changes
  the session id; that the token is in the transcript by the time a hook runs, also after a
  compaction; that the deny reason on `AskUserQuestion` reaches the model; that the harness
  releases a blocked stop after eight blocks without a tool call. Fallbacks: if the token cannot
  be found reliably, the same script also runs before Bash calls and binds the session whose
  call is `mandate start`; if `/clear` changes the id, `mandate start` in the new session binds
  it. If background work is not reported reliably there is no fallback: a guard that cannot
  tell a wait from a stop would hold a line that is rightly waiting, so increment 2 then ships
  the `AskUserQuestion` entry alone and records the `Stop` hook as dropped. Its acceptance is
  then: `AskUserQuestion` is denied while a mandate is active; one hook entry renders; the
  `Stop` cases of the suite are not written; a bare stop or a question in plain text is held
  by the rule text only, and the PR lists that under "Decisions made without you".

### Mechanics

Rule text in increment 1, except the gate path.

- **CI.** After a push or once the PR is open, the line starts and polls its own branch's CI
  itself (`gh pr checks`, `glab ci status`) on a background timer, until it is green or has
  failed, for at most an hour. A failure is fixed in the run, with a fresh pre-merge review as the
  rules already require. It never hands Michael a "watch the pipeline" step.
- **A merged lower PR.** A stacked line polls the lower PR's state (the state field only, never
  its text) on a background timer, for at most 24 hours. When it reads `merged`, the line does
  what the `wt-line` skill lists today after his message: rebase if needed, a fresh full-range
  pre-merge round against the default branch, then the retarget and `merge-state`. His message is
  no longer needed. After 24 hours the line reports that it stopped watching.
- **Convergence.** A line whose review loop stops converging takes the structural option once,
  itself: a restart in a fresh line from the spec (a small change: from its brief), with what
  the failed branch taught in its brief. If the restart does not converge either, the run ends without a PR: the branch is
  pushed, and the final report gives the round count, what recurs and what he could decide.
- **One notification** when a run ends or is blocked, with `herdr notification show`, never one
  per step.
- **Codex's tooling refuses** (`Michael's call: report this and stop.`: no pane, a daemon that
  `codex-daemon ensure` does not start). The review is parked like a stop. The run finishes what
  does not need it, pushes the branch and ends without a PR.

### Codex out of usage

Increment 3. Today `xreview` cannot tell "out of usage" from any other failed turn, and the
pre-merge gate has no path without Codex's approval except `XREVIEW_GUARD=off`, which is
Michael's to ask for.

- **`xreview` records it.** When a dispatch or a collect fails because Codex reports its usage
  limit, `xreview` writes an entry of kind `unavailable` to the ledger: the dispatch's nonce, the
  checkpoint, the branch, the targets with their fingerprints, the time, and Codex's own error
  class. It is the final state of that nonce: it closes the pending entry the dispatch wrote, as
  a receipt does. A dispatch with no diff (a spec review of an uncommitted spec) has no targets;
  its entry goes to the ledger of the repository `xreview` was run in. Only `xreview` writes an
  entry, and only from Codex's error. The plan takes the error's shape from the failed turns
  recorded between 2026-11-24 and 11-28; a failure it does not recognise stays a failed turn.
- **The gate opens for creation only.** `xreview-ledger.py decide` answers "unavailable" when the
  latest full-range pre-merge state for exactly this change and destination is such an entry, at
  most 24 hours old, and no review of that same change and destination is open against it: the
  latest receipt for it, if there is one, is not `changes`, and no other dispatch is pending
  (the outage's own nonce is closed by its entry). An outage never clears findings Codex already
  gave on the identical change. `xreview-guard.py` then lets through `gh pr create`, `glab mr create` and `az
  repos pr create` in their CLI forms when the title starts with `[no Codex review]`. It still
  denies every merge (`gh pr merge`, `glab mr merge`, the REST forms, a local `git merge` into
  the default branch) and every REST create, exactly as now.
- **Why that is as strong as today's gate.** What the gate protects is that nothing lands without
  Codex's approval unless Michael says so. That is unchanged: no agent merge passes. What changes
  is that an unreviewed change may be *shown* to him, marked in its title, with a merge state
  that reads `check first` and names the ledger's reason. He decided this (Decisions, 4).
- **Claude's review stands in.** The `sp-architect` whole-range review runs as always and is
  declared to `merge-state`.
- **When Codex is back.** The line retries the pre-merge dispatch on a background timer, hourly,
  for at most 24 hours. When a round approves, it removes the title marker and runs `merge-state`
  again. After 24 hours it stops, and the PR's title and merge state still say what is owed.
- **A spec or plan checkpoint without Codex.** Only when the line's own dispatch for that
  checkpoint ended in an `unavailable` entry, `sp-architect` reviews in its place, cold. The
  substitute is bound to that dispatch: the line names its nonce, and `xreview receipts` shows
  the entry with that nonce, checkpoint and branch. Another line's outage is not this line's.
  That is recorded as a decision made without him, so the PR is `check first`. A child's spec
  then carries, in place of the approval:

  ```
  **Sign-off:** delegated under that mandate; Codex out of usage (xreview <nonce>, unavailable);
    sp-architect review of <40-character commit> approved its fit
  ```

  and the child's PR says so. Any other Codex failure does not open this route: the child waits.
- **Until increment 3 merges,** a run that meets a Codex outage parks PR creation: it pushes the
  branch and ends without a PR; a child whose spec review cannot run waits.

## Where each change lands

| File | Change | Increment |
|---|---|---|
| `.chezmoitemplates/agents/global.md` | Asking and Brainstorming become one interview rule; a Stops rule; Convergence takes the structural option itself; Momentum's two procedural sentences move to the new skill; "Commit at each checkpoint" moves to `design-records`, and "Second brain" to its skill behind a one-line trigger | 1 |
| `dot_agents/skills/second-brain/SKILL.md` | takes the moved sentence | 1 |
| `.chezmoitemplates/agents/codex.md` | at the spec review of a child spec, check its fit with the parent mandate (2 lines) | 1 |
| `dot_claude/skills/autonomous-run/SKILL.md` | new: the interview, deciding without him, stops and parking, child lines, CI and merge polling, the end of a run | 1 |
| `dot_agents/skills/design-records/SKILL.md` | the `## Mandate` section, the child spec's two header lines, `## Decisions made without you`, `## Actions performed`, the mandate is never edited after sign-off; a size overrun in a run is split by the line | 1 |
| `dot_claude/skills/wt-line/SKILL.md` | child lines; a merged lower PR is detected, not announced; no `/clear` suggestion at sign-off | 1 |
| `dot_claude/skills/cross-review/SKILL.md` | in a run, the escalation list becomes decide-and-record; a `Michael's call` refusal parks the review | 1 |
| `dot_claude/skills/plan-run/SKILL.md` | in a run, a spec gap and a size overrun are decisions | 1 |
| `dot_claude/skills/queue/SKILL.md` | the parked-step note: exact command, why, what waits | 1 |
| `dot_agents/skills/merge-request/SKILL.md` | the two PR fields; each is a `--check` | 1 |
| `tests/fixtures/agent-instructions/rules.tsv`, `.chezmoiignore` | pins for every new and changed rule; the new skill's re-include | 1 |
| `dot_local/bin/executable_mandate`, `tests/mandate.test.sh` | new | 2 |
| `dot_claude/hooks/executable_mandate-stop-guard.sh`, its suite | new | 2 |
| `.chezmoiignore` | the re-include `!.claude/hooks/mandate-stop-guard.sh`; without it the settings name a script that never deploys | 2 |
| `dot_claude/modify_private_settings.json` | the `Stop` entry and the `AskUserQuestion` matcher | 2 |
| `dot_claude/skills/autonomous-run/SKILL.md` | the `mandate` commands | 2 |
| `dot_local/bin/executable_xreview` | the `unavailable` entry | 3 |
| `dot_claude/xreview-ledger.py`, `dot_claude/xreview-guard.py` | the creation-only opening | 3 |
| `dot_claude/skills/cross-review/SKILL.md`, `dot_agents/skills/merge-request/SKILL.md` | the Codex-out path and the title marker | 3 |

### The line budget

`global.md` is at its cap of 150 with no headroom; `claude-code.md` is at 45 of 50 and does not
change; `codex.md` goes from 16 to 18 of 30.

| `global.md` | Lines |
|---|---|
| Out: Asking (2), Brainstorming (1) | 3 |
| Out: Momentum's ETA and notification sentences, word for word to the `autonomous-run` skill; its first sentence stays | 2 |
| Out: "Commit at each checkpoint, not at merge" (lines 41 to 45), word for word to the shared `design-records` skill | 5 |
| In: Asking as written below, with the trigger for `autonomous-run` inside it | 6 |
| In: Stops | 4 |
| Convergence | 4 before, 5 after |
| Out: "Second brain" (2 lines) becomes a one-line trigger; its sentence goes word for word to the `second-brain` skill | 1 |
| Total | 150 before, 150 after |

The checkpoint rule can move without a new trigger line: the line under it already loads
`design-records` "when creating, updating, reviewing, completing … a spec or plan, setting its
Status", which are the moments the rule binds, and Codex loads that skill too. Its pin in
`rules.tsv` is replaced at the new place. The counts are of the text as wrapped below; the plan
measures the real file, and if it is still over, moves "When Michael relays by hand" to the
shared `merge-request` skill the same way, leaving a one-line trigger, and says so. No clause is
cut to make the number.

### The rule text

The meaning below is what Michael signs. The plan may change line breaks and trim words to fit,
and never drops a clause.

> - **Asking.** Before sign-off, interview: draft the goal and its done-when, ask everything left
>   in one batch with a recommendation each, then present the whole design, opening with its
>   mandate (the `autonomous-run` skill; it overrides one-question-at-a-time brainstorming). From
>   sign-off to the PR never ask, and never end a turn on a question, a menu or an offer: decide
>   for the spec's goal, record it for the PR, and go on. A small change runs the same way from
>   its brief.
> - **Stops.** Only an action that takes effect outside the branch at once and that not merging
>   cannot undo waits for Michael (the skill lists them), unless the signed mandate names it. Park
>   it alone, with its exact command, in the queue and the final report, and continue with
>   everything that does not depend on it.
> - **Convergence.** A loop converges when each round leaves less to fix. Two rounds in a row that
>   mostly find problems in the last round's fixes, or a goal that can never be finished, mean it
>   does not: take the structural option once yourself, a restart in a fresh line from the spec,
>   or from the brief for a small change. If that does not converge either, end without a PR and
>   report the round count and what recurs.

A small change has no mandate, so its brief gives it none of a mandate's authority: no
pre-authorised action and no dependency, and every stop is parked. One that has outgrown the
small-change limits is not restarted: Sizing already says it is not small, so it gets a spec, and
with it the interview.

`codex.md`:

> - **Child specs.** A spec with a `**Mandate:**` line is signed by your review: approve only if
>   it serves the parent mandate's goal, stays inside its `May touch` and widens nothing.

## Increments

| # | Increment | Estimate | Why the default branch works after it alone |
|---|---|---|---|
| 1 | The switch: interview, mandate, deciding, stops, child lines, mechanics | 230 text, 60 test | Rules only, as v2 was; a Codex outage parks the PR |
| 2 | The stop-guard and `mandate` | 220 code, 320 test | Without a marker the hooks pass everything; the skill gains the commands in the same merge |
| 3 | Codex out of usage | 200 code, 270 test | No `unavailable` entry exists until `xreview` writes one; the gate's other decisions are untouched |

- This branch is increment 1 and the spec merges with it. 2 and 3 are independent of each other
  and start from main once 1 has merged, or stack on it.
- **The way back** is in reverse order, each a revert of one merge followed by `chezmoi apply`:
  3 first, which removes the `unavailable` entry and the gate's creation-only decision, so the
  gate is exactly today's; then 2, which removes both hook entries, so a marker left in a
  checkout holds nothing; then 1, which brings v2's rules back whole. Reverting 1 alone is not a
  way back: the gate path and the hooks would stay. A run that is active when 1 is reverted
  finishes under the spec it was signed with, as any line in flight does.
- **Lines in flight.** A spec signed before increment 1 is applied has no mandate and finishes
  under v2.

## Safety

- **Less of his attention is on a run.** That is the point, and it is the risk: a decision he
  would have caught mid-run now reaches him at the PR. What bounds it: nothing in the stops list
  runs unless he named it; every decision is at the top of the PR with its reversal; the PR is
  `check first` whenever there is one; he merges.
- **Workflow v2 said nothing runs unattended** until five things are enforced outside the model.
  This spec amends that sentence (Decisions, A1): a run in his live panes, on his machine, under
  today's sandbox, deny rules and guards, ending at a PR he merges, is not unattended in that
  sense. The five preconditions keep binding work nobody is present for: hercules, an agent
  picking from the queue, headless runs.
- **Untrusted input is unchanged.** A mandate is authority only inside a spec he signed. A child
  line reads the parent spec from git and trusts no brief for it. CI output, review findings and
  forge state stay data; the polling reads state fields. In a public repository the by-author
  rule holds as written.
- **His sign-off is still an agent-written line in the spec,** as it is today: nothing mechanical
  records it. A child's check of the parent's `**Sign-off:**` line is therefore as strong as
  today's trust in a spec header, and no stronger. Making it mechanical would cost him a command
  per spec; it is a non-goal here and named so he can overrule that.
- **The stop-guard grants nothing.** Its worst failures: it holds a line that should stop (the
  harness lets go after eight blocks in a row without a tool call, `mandate end` always works,
  Esc always works), or it fails to
  hold one (today's behaviour).
- **The gate.** One new decision, reachable only through an entry `xreview` writes from Codex's
  own error, for creation only, for exactly the fingerprinted change, for 24 hours, with a forced
  title marker. No merge path changes. The suites pin each of those.
- **Pre-authorised actions** are the one place a run acts outside its branch. They are exact
  commands he read in the mandate, run once; the never-list keeps production, deletion, secrets
  and messages to people out of reach.
- **Unchanged:** the sandbox, every deny rule, credential isolation, forge protection, the secret
  scan on push, the managed settings, guard bypasses, and no agent pushing a default branch or
  merging.

## Testing

- `tests/agent-instructions.test.sh` and `rules.tsv`: the caps; a pin for each new rule and each
  moved rule at its new place; the renders. `tests/agent-skills.test.sh`: the new skill loads
  for Claude Code and the shared skills for both.
- `tests/mandate.test.sh`: `start` refuses an uncommitted spec, one without a mandate, one with
  `Sign-off: pending`; each `end` form; the file's shape.
- The stop-guard's suite, with hook input as fixtures: no marker passes; an active marker blocks
  with the reason; an ended run passes; a non-empty `background_tasks` or `session_crons`
  passes; a session whose transcript holds the token is bound, and one without it passes even
  when it reaches the hook first; `AskUserQuestion` is denied while active and
  passes otherwise; a corrupt marker passes and says so on stderr.
  The binding rows follow entries 3 and 4 under "Decisions made without you": the session id in
  the marker, and the marker in the git directory.
- `tests/claude-settings.test.sh` and `tests/hook-path.test.sh`: the two entries render and
  point at a deployed script.
- `tests/xreview-ledger.test.sh`: `decide` answers "unavailable" only for the latest full-range
  pre-merge entry of that fingerprint and destination, within 24 hours; a newer pending entry or
  a verdict of `changes` closes it, and so does an earlier `changes` on the same fingerprint
  followed by the outage; the real sequence, a pending entry then `unavailable` for the same
  nonce, opens it, and a second dispatch still pending beside it closes it; a targetless entry
  lands in the ledger of the repository `xreview` ran in, and `receipts` shows its nonce and
  branch, so one line's outage cannot be shown for another's dispatch. `tests/xreview-guard.test.sh`: creation passes only with the
  title marker and only in the CLI forms; every merge form and every REST create is still denied.
  `tests/xreview.test.sh` (heavy): the entry is written for the recognised error and for nothing
  else.
- Each increment's pre-merge run is `./tests/run.sh --changed`; increment 3 names heavy suites.
- What cannot be tested here: whether agents stop asking. That is the measurement.

## Measurement

- The switch lands inside workflow v2's trial (to about 2026-12-19); Michael accepted that. The
  date he applies each increment is recorded in this spec's header by the next commit that
  touches it, and the trial's verdict reports this change beside its numbers as a version change.
- Two weeks after increment 1 is applied, the scripts of `~/Code/.metrics/2026-11-30-interruptions`
  run again, unchanged:

  | Measure | Before | Target |
  |---|---|---|
  | In a run under a mandate, sign-off to PR: answers to an agent's question, nudges, menu clicks | - | 0 |
  | Typed messages per product merge | 11.9 | at most 8 |
  | Mid-run answers and nudges, all sessions, per day | 52 | reported |
  | Mid-run menu clicks, all sessions, per day | 10 | reported |
  | Decisions made without him that he overruled at merge | - | reported; over a quarter means the interview misses questions |
  | A severe bug from a decision made without him | - | none |

- **The target inside a run is zero** (Michael, 2026-12-01). A run under a mandate is a session
  working from a spec that has a `## Mandate` section. Its window opens right after his sign-off
  turn for a root spec, after the delegated approval for a child, and with the session's first
  turn for a later increment or a restart, which take up a mandate already signed. It closes
  when the PR is opened, when the run ends without one (`no-pr`, `blocked`, `paused`), or at the
  measurement's cutoff for a run still going. The comparison reports the number of runs
  observed, and with none observed the target is not met, only unmeasured. Each answer, nudge or click found there is a defect, not a rate: the comparison lists every
  one with the agent's last message, so the rule or the guard that let it through can be fixed.
  Not counted: a message he starts himself (a question of his own, a correction, "pause"), and
  doing a parked step, which waits until after the PR.
- **The all-sessions rows are reported without a target,** because they also hold what this spec
  leaves alone: lines signed before the switch, small changes (rule text only, no guard), driver
  and ad-hoc sessions, and manual steps after the PR. Typed messages per merge stays above zero
  for the same reason: merge and cleanup, 31% of his typing, are out of scope.

### Result (2026-12-15)

Measured from 2026-12-01 00:00 to 2026-12-15 18:30 on both Macs, over the main-session transcripts of
Claude Code, as on 2026-11-30: what he typed to Codex, in a replay or to a subagent is not in them.
The report, its scripts and what differs from the 2026-11-30 run are in
`~/Code/.metrics/2026-12-15-interruptions`. **Done-when 5 is not met: both targets are missed.**

| Measure | Before | Result | Target |
|---|---|---|---|
| In a run under a mandate, sign-off to PR: answers, nudges, menu clicks | - | 12 in 8 of 141 run windows (1 answer, 6 nudges, 5 messages for parked steps, 0 clicks); 24 in 17 with 12 status questions | 0 |
| Typed messages per product merge | 11.9 | 9.0 (1,747 / 195); 9.7 as the scripts count | at most 8 |
| Mid-run answers and nudges, all sessions, per day | 52 | 45 (662 in 14.8 days); same Mac 33 | reported |
| Mid-run menu clicks, all sessions, per day | 10 | 1.5 (22); same Mac 1.0 | reported |
| Decisions made without him that he overruled at merge | - | 3 found among 268 recorded (1%) | reported |
| A severe bug from a decision made without him | - | none found | none |

- **Status questions** ("how long do you need?") came while the agent worked or waited. The
  2026-11-30 labels count them as nudges; the window's rule leaves out "a question of his own".
  Both counts are given, and neither is zero.
- **Inside a run.** Four nudges resumed runs that a model usage limit had stopped, one a restarted
  session, and one a run that had not yet acted on a merge it waited for. The answer followed a
  permission prompt he had refused by mistake. The five parked-step messages came before the PR,
  four of them in one run that could not open it without the step; the rule leaves out only a
  parked step that waits until after the PR.
- **Not in those counts.** Eight messages typed between a run's end as `blocked` or `no-pr` and its
  restart in the same checkout, because such a run's window has closed. Four answered a question.
- **Per merge.** The scripts also count messages that one session sends another across machines,
  which nobody typed; 9.0 leaves them out.
- **The "before" figures cover one Mac.** For the 11.9 that is inferred: its report names no
  machine, and one Mac's transcripts give 249 of its 250 turns. With the other Mac's it would be
  13.3, and the whole week from 2026-11-23 reads 13.2.
- **The window** opens nine hours before increment 1 was applied. Exactly two weeks from then give
  the same counts inside runs, over 130 run windows, and 8.9 per merge.
- **How sure.** Clicks are `AskUserQuestion` calls: a click on a permission prompt leaves no trace.
  Overruled decisions come from the specs and his messages in the runs' checkouts, so one given
  elsewhere is missed. "None found" rests on reading the nine PRs that fixed a bug a run let in.
  Whether a message belongs in the all-sessions row was judged as on 2026-11-30 for 84% of 150
  control messages.

## Decisions

Michael, in the driver session, 2026-11-30 and 2026-12-01:

1. An unforeseen decision that changes what gets built is taken for the spec's goal, checked by
   Codex and recorded at the top of the PR; he overrules at merge.
2. The only stops are actions that take effect outside the branch at once and cannot be undone by
   not merging; each is parked alone and the run continues.
3. What lives only in the branch never stops; the risky ones are recorded and the PR is `check
   first`.
4. With Codex unavailable the run finishes on Claude's cold review and opens the PR marked "no
   Codex review"; Codex runs when it is back.
5. Merge and cleanup are out of scope.
6. It lands mid-trial; it is logged as a version change and typed messages per merge are compared.

The driver's call, his to correct: a dependency is asked in the interview, and one not named in
the mandate is parked like a stop.

Michael, in this line's pane, 2026-12-01, each as recommended ("I follow your recommendations.
They sound good at the moment. Perhaps we change opinion once we start using it."):

- **A1.** A run in his live panes is not "unattended" in v2's sense; v2's sentence is amended.
- **A2.** It applies in every repository; a `weak` one is `check first` already.
- **A3.** A mandate may pre-authorise an exactly named action, with the never-list above.
- **A4.** A small change runs by the same rule from its brief, without the stop-guard.
- **A5.** The driver's dependency call is confirmed.
- **A6.** With Codex out at a spec or plan checkpoint, `sp-architect` stands in and the PR says so.

## Decisions made without you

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
     names for it, the first increment when it names none. A line that does not own it, a
     restart of such a line included, never runs it and never parks its command for you, so
     there is no second path to running it: it records that it waits on the owner's outcome. A
     fresh line that restarts the owning line never runs it either: it reads the original
     branch's record and parks the action unless that record shows its outcome. (b) Add a
     required field to the mandate. (c) Leave it to the lines.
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

Taken while planning increment 2, on 2026-12-01, by its line (`feat/autonomous-runs-stop-guard`):

3. **The stop-guard only reads the marker; `mandate start` binds the session by its id.**
   - *What came up.* "The stop-guard" binds a session by a token in its transcript and says
     that once a transcript matches, the guard writes the session id to the marker. The guard
     is a hook, and hooks run outside the sandbox; the marker lies in the checkout, which
     every sandboxed command can write. A hook that writes there follows a planted link
     (`.superpowers` pointing anywhere) and puts a file outside the sandbox's write roots: the
     kind of write the hooks were hardened against (spec 2026-10-16, sandbox write boundary).
     Without that write the token alone would bind, and a token binds too much: any session
     that reads a marker holding it, and a fork of the line's conversation, which inherits
     the transcript under a new id. The spec chose the token because the documentation names
     no way for a command to learn its session id. The plan's measurement found one: in the
     scratch `claude -p` sessions of Claude Code 2.1.332, the Bash commands had
     `CLAUDE_CODE_SESSION_ID`, equal to the `session_id` on that session's hook input. In an
     interactive session (this line's own) a Bash command has the variable too; that it
     equals the hook's `session_id` there was not measured.
   - *Options.* (a) No token. `mandate start` writes `CLAUDE_CODE_SESSION_ID` to the marker,
     and the guard, which never writes, holds exactly the session with that id. Where the
     variable is absent, `mandate start` says so and writes a marker without an id, which
     holds nobody: the run then relies on the rule text, as before this increment. A new
     session takes the run over with `mandate start` on the same spec, which writes its own
     id. (b) The token, with only its hash in the marker. (c) The binding kept in a state
     directory outside the sandbox's write roots. (d) As signed.
   - *Taken.* (a): no unsandboxed write, no search of the transcript, and exactly the session
     that ran `mandate start` is held: not a second session, not a fork, not one that read the
     marker. Its limit: the variable is not in the documentation, so a Claude Code release
     may drop it; the guard then holds nobody, which is the failure Safety already accepts
     ("it fails to hold one"), and `mandate start` reports it on every run.
   - *To reverse.* In `mandate`, mint a random token, print it and store it in the marker with
     no session id; in `mandate-stop-guard.sh`, compare the marker's `session_id` ahead of a
     search of the input's `transcript_path` for that token, and write the id after the first
     match.

4. **The marker lies in the checkout's git directory, not in `.superpowers/`.**
   - *What came up.* "The stop-guard" puts the marker at `.superpowers/mandate.json` and calls
     it "execution state, already ignored by git". That holds in this repository, whose
     `.gitignore` names `.superpowers/`, and not in general: the global ignore file does not
     name it, and 23 checkouts under `~/Code` do not ignore it. Decision A2 applies runs in
     every repository, so there a line's `git add -A` would commit an active marker, with its
     session id, into a client's merge request. The final review found this after the code
     was written. A first answer, built during the pre-merge review, had `mandate` add the
     marker to the repository's local exclude file; two review rounds and a spec review kept
     finding ways a file in the working tree can still be staged (its temporary file, a rule
     that re-includes it, a tracked copy, a rule that changes after `start`). No rule makes a
     working-tree file unstageable for good, so that answer was dropped.
   - *Options.* (a) The marker is `mandate.json` in the checkout's own git directory: what
     `git rev-parse --absolute-git-dir` prints, which for a linked worktree is its own
     directory under `worktrees/`, so each checkout still has its own marker. Git never
     stages what lies there, whatever the ignore rules say or become, and nothing in the
     working tree is written. The guard, which runs no git, finds it by reading the
     checkout's `.git` entry: a directory is the git directory, and a file names it on its
     `gitdir:` line. `mandate` finds it by the same rule and not through git's own
     discovery: it walks up from its directory to the first `.git` entry, reads the git
     directory from that entry, and runs its git commands from that root with the inherited
     git location variables dropped (`GIT_DIR`, `GIT_WORK_TREE` and the others `git rev-parse
     --local-env-vars` lists), so no variable makes the command and the guard name different
     directories for one checkout. (b) Keep `.superpowers/` and have `start` refuse wherever git does not
     ignore the marker; the guard then holds nobody in those repositories, and a rule that
     changes later still exposes the file. (c) A `.superpowers/` line in the global ignore
     file: outside this mandate's `May touch`, and a repository's own rules still outrank it.
   - *Taken.* (a): run data cannot reach a commit by construction, the guard works in every
     repository from the day it is applied, and `mandate` needs no rule about ignore files at
     all. The guard reads one more thing a sandboxed command can write, the `gitdir:` line;
     it only reads there, as it only reads the marker, and it still passes nothing on but the
     `spec` of a marker of the exact shape. Removing a worktree removes its marker with it.
     Its limit, accepted: "git never stages it" holds for a git directory in its usual place.
     A checkout made with `--separate-git-dir` whose git directory was put inside another
     repository's working tree has its marker in that tree, as it has every other file of
     that git directory; `mandate` does not look for that layout.
   - *To reverse.* In `mandate` and in `mandate-stop-guard.sh`, take the marker's path as
     `<checkout root>/.superpowers/mandate.json` again, and decide then how it is kept out of
     git.

5. **What `mandate` and the guard defend against, and what they do not.**
   - *What came up.* The pre-merge review did not converge. On the working-tree marker it
     ran three rounds (5, 4 and 3 findings), the last two on the fixes before them; entry 4
     was the structural answer. On the git-directory marker it ran nine more (4, 3, 2, 1, 2,
     2, 1, 3 and 3 findings). Each fix was sound and tested, and each round then found the
     next damaged or hand-made state of a checkout: a git directory inside its own tree, a
     stale or two-line gitfile, a dangling `.git` link, a FIFO in the git directory, a file
     name that ends in a newline. Nothing in the signed spec says how far that goes, and the
     set of such states has no end. The driver's convergence check said the same.
   - *Options.* (a) State the boundary once, and judge the code against it: what is supported
     is what git and `wt` write, and for everything else only two properties are promised.
     (b) Keep fixing each state as it is found. (c) Restart the increment from the spec in a
     fresh line; the same review would meet the same unstated boundary.
   - *Taken.* (a), in four parts.
     **A supported checkout** is defined by what is on disk now, whoever wrote it: its `.git`
     entry is a directory that holds `HEAD`, or a regular file that is exactly one `gitdir:`
     line naming a directory that holds `HEAD` and lies outside the working tree (a linked
     worktree, a separate git directory); neither its physical path nor its git
     directory's holds a control character; git reads the repository without error; and no
     other working tree names the same git directory (two that share one share its marker,
     and are outside full support). Where `mandate start` or `mandate end` has to create
     or replace the marker and cannot, for whatever reason (a git directory it may not write,
     a directory at the marker's path), the command says so, exits non-zero and leaves what
     is there as it was.
     There, for a spec path without control characters, everything "The stop-guard" and
     entries 3 and 4 promise holds in full. `start` judges the spec as committed: it compares
     the working file with `HEAD` as git reports it, so a working copy hidden from git by an
     index flag (`assume-unchanged`, `skip-worktree`) is not looked at, and the committed
     text is what counts.
     **What holds in every state,** supported or not: the guard only reads, never writes and
     runs no git; it blocks or denies only for the session named by a valid active marker in
     a directory that holds `HEAD`, and passes whenever it cannot judge; `mandate` writes
     nothing but its marker, in such a directory; and `mandate start` keeps every refusal the
     spec signs for its input (a spec that is not committed, has no `## Mandate` section or
     is not signed), so no marker is written for such a spec anywhere.
     **In any other checkout** (a `.git` entry or git directory of another shape, stale or
     damaged; a checkout or spec path with a control character; a repository git itself
     cannot read) nothing more is promised: `mandate` may refuse, the guard may hold nobody, and `mandate start`
     may wait as long as git itself waits. A state that keeps the properties of the previous
     paragraph is an accepted limit.
     **Not defended against:** a process that can already write the checkout's git
     directory. It can forge a marker and hold the session it names, which Safety already
     accepts ("a forged marker gains an agent no permission, no bypass and no sign-off"), and
     Esc, the harness's release and `mandate end` remain. This is the "it is not a safety
     control" of "The stop-guard", made checkable.
   - *To reverse.* This entry changes no code. To ask for more, name the state and the
     property it must keep; it is then a finding like any other.

Measured for increment 2 in scratch `claude -p` sessions (Claude Code 2.1.332, 2026-12-01), as
"Measured in the plan" asks; the plan holds the shapes. Background work is reported: a
background Bash command and a background subagent each appear in `background_tasks`, and a
`ScheduleWakeup` and a `CronCreate` wake-up each appear as an entry of `session_crons`. A
resume keeps the session id; a token printed by a command was in the transcript when the hook
ran and still after a compaction, which entry 3 no longer needs. A stop blocked on every
attempt was released by the harness after nine hook runs. So the `Stop` hook ships, and no
fallback of the mandate's expected decision 2 is taken. Two points could not be
measured, because a headless session cannot show them, and they rest on the documentation:
`AskUserQuestion` does not exist in `-p` mode, so its deny reason was not seen reaching the
model (the PR lists one look for it under `Check by hand`); and `/clear` cannot be sent, so the
design does not depend on it: `mandate start` in the new session binds it either way. An
interactive session was not measured.

Taken for increment 3, on 2026-12-01, by its restart line
(`feat/autonomous-runs-codex-outage-2`), before any code. Codex checked entry 7 at a `spec`
review, which approved in its fourth round (4, 1, 1 and 0 findings, `xr-1796145209-62bdd0aa`);
the findings are folded in. The plan review that followed did not converge on one point, how
the guard treats a title the shell may expand (9, 4, 2 and 2 findings); Michael then decided
that point himself (entry 7, Accepted limits), and the line went on from there:

6. **Increment 3 was restarted once from the spec** (your expected decision 5).
   - *What came up.* Its first line (`feat/autonomous-runs-codex-outage`, pushed, head
     `0e89eadd9201efebcd1e47244a5542db64bd782b`) ran twelve Codex rounds, nine of them
     pre-merge (6, 3, 2, 1 and 1 findings; a structural option; then 3, 2, 1 and 1), was never
     approved, and reached 335 lines of code against 200 estimated. Each round found one more
     lost, damaged or substituted input of the outage entry: the ledger line, the targets
     file, the state of a sliced round.
   - *Taken.* The driver restarted it in this line. None of the first line's code is used;
     entry 7 is what it taught.
   - *To reverse.* Nothing to undo: the first branch stays at origin, unmerged.

7. **An outage is recorded only for a plain, intact dispatch, by one rule in the ledger.
   Everything else behaves as it did before this increment: the PR creation parks.**
   - *What came up.* "Codex out of usage" says `xreview` writes the entry when Codex reports
     its usage limit, with "the targets with their fingerprints". It does not say what happens
     when the state the entry would be built from is lost, damaged or partial, when the round
     is sliced, or when it spans repositories. Answering those one by one is what did not
     converge.
   - *Options.* (a) A repair path and a test per input, as the first line built. (b) One rule
     that fails closed: an outage is recorded only for the simplest kind of dispatch with
     everything as `xreview` wrote it; in every other case nothing is recorded and the run
     ends as it does today, with the branch pushed and no PR. (c) Drop the increment.
   - *Taken.* (b). Failing closed to today's behaviour is always safe here, so no input needs
     a repair path. The rule is one function, `outage`, in `xreview-ledger.py`, the only
     writer of an `unavailable` entry (the `append` command refuses that kind). `xreview
     collect` calls it when its wait for the turn exits 1, and exits 7 when it recorded the
     outage. It records only when all of this holds:
     1. *The error.* The wait's error output holds exactly one line `xreview-rpc: reviewer
        turn failed: …`, and the rest of that line is one JSON object whose `codexErrorInfo`
        is exactly the string `usageLimitExceeded`. That is the shape of all 170 usage-limit
        failures in the session transcripts from 2026-11-04 to 12-01; the 4 other failed
        turns there carry `serverOverloaded`. The message's wording is never read.
     2. *The turn record.* `turns/<nonce>` is one line of four fields (thread, turn,
        checkpoint, branch) and its checkpoint is `spec`, `plan` or `pre-merge`. The turn's
        id is the one `turn/start` answered at dispatch: `turns/<nonce>.answered`, a file
        dispatch writes only then (new in this increment), holds that same thread and turn.
        Without it the id was found later, as the first turn new on the thread, and that turn
        may be another dispatch's.
     3. *Not sliced.* Neither `turns/<nonce>.slices` nor `turns/<nonce>.merged` exists, and
        `turns/<nonce>.targets` is one JSON object that names this nonce and checkpoint,
        whose targets each record the packet `full` or `delta`, and whose targets name at
        most one repository (none, for a dispatch with no diff). A sliced round never records
        an outage: the answers of its earlier slices reach the ledger only when the round
        ends, so the ledger cannot know that none of them held findings.
     4. *The ledger.* For a `pre-merge` dispatch: the targets name one repository, and its
        ledger holds exactly one `pending` entry of this nonce, with the checkpoint
        `pre-merge` and the packet `full` or `delta` on every target, and no receipt of the
        nonce. For a `spec` or `plan` dispatch: the ledger is that of the repository `xreview`
        runs in, where `xreview receipts` reads, and it holds no `pending` entry and no
        receipt of the nonce.
   - *The entry holds no targets.* It is `{v, kind: "unavailable", nonce, checkpoint, branch,
     unavailable_at, error_class}` and names its dispatch by nonce alone. This departs from
     the signed sentence ("the targets with their fingerprints"): for a `pre-merge` dispatch
     the gate reads the targets, the fingerprints and the dispatch time from the `pending`
     entry of the same nonce, which `xreview` wrote at dispatch. Nothing is rebuilt at collect,
     and no second copy exists that could differ from the first.
   - *The gate.* `decide` gains one field, `unavailable`: the nonce when the creation-only
     opening applies, else `null`. It applies only when every line of the ledger file reads
     as a JSON object: for an approval a damaged line is skipped, as today, but for an outage
     it may be the receipt that held findings, so one such line keeps creation closed. Then
     it applies when the latest full-range `pre-merge` state of
     exactly this change and destination is a `pending` entry that has an `unavailable` entry;
     that dispatch is at most 24 hours old and not in the future; no other dispatch of the
     change is pending without an `unavailable` entry of its own; and the latest receipt of
     the change, if there is one, is `approve`. Two points are stricter than the signed text:
     the 24 hours count from the dispatch, not from the entry (the dispatch comes first, and a
     collect run late cannot start a new 24 hours), and the latest receipt must be `approve`,
     not merely "not `changes`". `allow` stays `false` for an outage, so every caller that
     reads only `allow` (each merge form, each REST create, `merge-state`) is untouched.
   - *The guard.* `gh pr create`, `glab mr create` and `az repos pr create` pass on that
     field when the `--title` value the guard reads from the command (`-t` too, for gh and
     glab) is literal and starts with `[no Codex review]`, and never with gh's `--editor`,
     whose editor session writes the title anew. The guard checks that value and nothing
     about how the shell will expand it (Accepted limits). No other command reads the field.
   - *Accepted limits.*
     - A sliced round, a dispatch across repositories, a dispatch whose `turn/start` went
       unanswered, and a refusal at dispatch time (no turn started) record nothing. The transcripts hold no usage-limit refusal at
       `turn/start`, so `dispatch` itself never records an outage (your expected decision 3).
     - A `spec` or `plan` dispatch leaves no `pending` entry, so its `unavailable` entry
       rests on the turn's own files. It never opens the gate; it only lets `sp-architect`
       stand in at that checkpoint, which the PR then lists.
     - A targets file that lost a repository of a multi-repository dispatch reads as a
       single-repository one. The outage is then recorded for the repository it still names,
       where it is true; the other keeps its `pending` entry and stays closed.
     - The marker is read from the command's `--title`. glab's `--draft` publishes the title
       as `Draft: [no Codex review] …`, and a draft cannot be merged on GitLab either.
       Nothing gates a later title edit, before this increment or after it. The marker makes
       the missing review visible when the PR is created, provided the line quotes the title
       as the skills say (the next limit); what keeps the change from landing
       is that every merge by an agent is still denied.
     - The guard reads the command's words after the shell's quoting is gone. An unquoted
       title is a shell pattern, because of its brackets, and where a path matches it the
       shell hands the CLI that path in place of the title: the PR then opens without the
       marker. The guard does not check for that; the skills tell the line to quote the
       title. Michael chose this on 2026-12-01, in the line's pane, after three ways of
       checking it were each found wanting at the plan review (its rounds 2 to 4): it is the
       same limit as a later title edit, and no merge by an agent passes either way.
     - A round dispatched before this increment is applied has no `.answered` file and
       records nothing.
     - The rule defends against loss and damage, not against a writer. The turn records,
       the targets files and the ledgers all lie in one directory, `xreview`'s state under
       `$XDG_STATE_HOME/xreview`; the error output of the wait is a private temporary file of
       that collect, in `TMPDIR`. A process that writes a usage-limit line into that file in
       the moment between a turn failing for another reason and the rule reading it gets the
       creation-only opening and nothing more: the marked title, and no merge. Whoever can put one dispatch's turn record in place of
       another's, so that a collect waits on the other's turn, can as easily write an
       approving receipt, which opens more than an outage does. Nothing in a failed turn
       names the nonce it was dispatched under, so the turn record is the only link between
       the two, as it is for every receipt today. That is the gate's limit today, and this
       increment does not move it.
   - *To reverse.* Each narrowing is one condition: to record sliced or multi-repository
     outages, extend `outage`; to count the 24 hours from the entry, compare `unavailable_at`
     in `decide`; to keep the targets in the entry, copy them from the `pending` entry there.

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
