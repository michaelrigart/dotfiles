---
name: autonomous-run
description: Use before brainstorming anything that gets a spec, at spec sign-off, and before asking Michael anything or ending a turn between sign-off and the PR, before performing an action from the stops list, and before any work expected to take over about 15 minutes. Covers the interview, deciding without Michael, stops and parking, child lines, waiting on CI, and how a run ends.
---

# Autonomous runs

From spec sign-off until the PR is written, Michael types nothing: decide, record and go on. Only an
action that not merging cannot undo waits for him. A spec without a `## Mandate` section was signed
before this switch and finishes under the rules it was signed with: nothing in this skill but
Momentum binds a line working from one, which asks Michael as before.

## The interview

- **Three messages.** Brainstorming for anything that gets a spec runs in three messages and
  overrides the one-question-at-a-time flow of `superpowers:brainstorming`. First, draft the goal in
  one or two sentences and a numbered done-when in which each item is checkable by a command, a test
  or one look; Michael corrects it. Second, ask every remaining question whose answer changes what
  gets built, once, in one batch, each with a recommendation and what the other answer costs; always
  include which actions from the stops list the run needs and whether the mandate may pre-authorise
  them, whether the run may add dependencies and which, and which repositories and paths it may
  touch; a question recon can answer is not asked. Third, present the whole spec in one message,
  opening with its summary and mandate, and list the decisions you expect to meet mid-run and how
  you will take each, so he overrules before signing.
- **Sign-off.** Codex's spec review runs before Michael is asked to sign, and his sign-off in the
  line's own pane is then the last thing he types until the PR. Suggest `/clear` only in the final
  report, not at sign-off. In a repository under `~/Code/ViuMore/` the line then starts its Basecamp
  card (the `queue` skill; not a stop).

## Deciding without Michael

From sign-off to the PR never ask Michael and never end a turn on a question, a menu or an offer
("shall I...?"). A trade-off inside the spec is a ruling: decide it and record it in the final
report.

- **A decision that changes what gets built** (a design choice the spec left open, a finding that
  would change the spec, a disagreement with the reviewer that a second round does not settle, a
  size overrun that needs a split, a scope question) is decided for the option that best serves the
  mandate's goal. Write it into the spec under `## Decisions made without you` (what came up, the
  options, the one taken and why, and how to reverse it) and commit that; send the amended spec to a
  `spec` checkpoint review, cold, before any code is built on the decision; list it in the PR's
  `Decisions made without you` field. Michael overrules at merge, as a follow-up commit on the same
  PR. With an `xreview apply` window open the spec is outside it: close the window (`xreview apply
  --done`), write and commit the decision, and reopen the same review's window (`xreview apply
  <nonce>`) before any further fix of that review. A decision its review keeps rejecting is a loop
  that does not converge: the convergence rule applies, and the final report then names the
  disagreement and both positions.
- **A decision never widens the mandate.** `May touch`, `Dependencies`, `Pre-authorised actions` and
  the stops list are limits Michael signed, and no decision, review or child line moves them. The
  `## Mandate` section is not edited after sign-off; `design-records` defines the signed version.
  Work that needs a path, a repository, a dependency or an action outside it is parked as a scope
  question, and the in-scope work continues.
- **A small change** runs the same way from its brief. It has no mandate, so its brief gives it none
  of a mandate's authority: no pre-authorised action and no dependency, and every stop is parked.
  It has no spec, so a decision is recorded in the PR itself (the decision, why, and how to reverse
  it), and the decisions are passed as the one `--check` the `merge-request` skill names; there is
  no `spec` review step for it. One that has outgrown the small-change limits is not restarted: it
  gets a spec, and with it the interview.

## Stops

- **A stop** is an action that takes effect outside the branch at once and that not merging cannot
  undo: deleting data, branches, tags or infrastructure; running a migration or a script against a
  real database or against production; changing forge settings, tokens, accounts or 1Password
  secrets; a message to another person (a comment in a client's tool, a mail, a chat message); a
  force-push over history others have; a deploy to a device or an environment; anything that needs
  his hands (a 1Password consent, `sudo`, a login). A dependency the mandate does not name is
  treated the same way.
- **Pre-authorised.** Where the signed mandate names an action with its exact command and target,
  perform it, once, exactly as written. Never pre-authorisable: anything against production,
  deleting data or infrastructure, secrets and tokens, forge settings, a message to a person.
- **One executor, once.** Only the line whose own signed mandate names an action performs it; a
  child line never does, and a child's mandate lists none. Where a spec has several increments,
  the action belongs to the line that first took up the increment the mandate names for it (the
  first increment when it names none). A line that does not own it, a restart of such a line
  included, never runs it and never parks its command: it records that it waits on the owner's
  outcome. Before running it, commit a line under `## Actions performed` in the spec (the action,
  "started", the time), and after it the outcome. A line that finds "started" without an outcome,
  or cannot tell whether the action ran (an interruption), does not run it again: it parks it. A
  fresh line that restarts the owning line never runs it: it reads the original branch's record
  and parks the action unless that record shows its outcome.
- **Parked.** Park any other stop alone: a queue note in state `waiting-on-michael` (the `queue`
  skill) with the exact command, why it is needed and what waits on it; the same in the final report
  and in the PR under `Parked for you` (a step due before the merge) or `After merge` (a step due
  after it), not under `Check by hand`. The run continues with everything that does not depend on
  it. A run in which everything left depends on parked steps ends there and says so.
- **A parked command holds no secret.** Name a credential by reference (an `op://` path, a login
  Michael performs, a prompt the command itself shows), never by value; only that form reaches the
  queue, the report, `merge-state` and the PR.
- **Everything that lives only in the branch never stops:** a design choice, a change to a guard, a
  permission, a hook or a deny rule, a migration file, a new line with its own spec, plan and PR, a
  push of the feature branch, opening the PR. The exception is a push or a pipeline start that
  itself deploys to a device or an environment: that is a stop. A change that alters, in this
  checkout and at once, what the running agents may do (a `.codex/config.toml`, a settings file an
  agent loads) is not branch-only: park it. Declare a change to a safety boundary to
  `merge-state` with `--boundary`, so its PR reads `check first`.
- **Confirming.** "Every agent confirms first" stands: in a run, parking is how a line confirms, and
  a pre-authorised action was confirmed in the signed mandate, so it is performed, not parked. Guard
  bypasses stay Michael's, asked for in that conversation.

## The stop-guard

- **`mandate start <spec>`.** Run it from the line's checkout as the run's first command: once
  Michael's sign-off is committed for a root spec, after the delegated approval for a child, and in
  a session's first turn when it takes up a later increment, a restart or a run another session
  began, after `/clear` too. It refuses a spec that is not committed, has no `## Mandate` section
  or whose `**Sign-off:**` is `pending`. It writes its marker, `mandate.json`, in the checkout's
  git directory and binds the session that ran it, by its session id, so run it yourself, never in
  a subagent. If it reports that it has no session id, or that the spec lies outside this checkout
  (a cross-repository change whose spec lives in the other repository), this run has no guard and
  the rules above bind as before: say so in the final report. A refusal leaves a marker that is
  already there as it was; `mandate status` shows it. A small change has no mandate and never runs
  it.
- **While it is active** a hook blocks the end of a turn and denies `AskUserQuestion`, each with the
  reason to act on: decide and record, park a stop, go on. A turn may end while background work or
  a scheduled wake-up is in flight, so start the background timer or the poll first when a turn
  ends on a wait. A background process or a recurring wake-up left running lets every turn end, so
  stop it when it is no longer needed. The guard grants nothing and is no safety control: never
  delete the marker or start a timer you do not need to get past it.
- **`mandate end`.** End the mandate this run started or took over, from the same checkout, when the
  run ends (The end of a run), before the final report; a run whose `mandate start` was refused has
  none and runs no `mandate end`, which would end another run's mandate there: `mandate end pr
  <url>` with the PR open, its CI wait over and its watch started (or given up as the `wt-line`
  skill says), for a stacked line only after the retarget, and with a draft PR owed Codex's review
  only once a retried round has approved or its 24 hours are up, unless its own PR merged or closed
  first (the `wt-line` skill, A run still open); `mandate end no-pr <reason>` when the run ends
  without a PR (it moves to a restart line, a restart did not converge, Codex cannot review);
  `mandate end blocked <reason>` when everything left is parked, a review owed on an open PR
  included, or when the lower PR's watch ends without `merged`; `mandate end paused` when Michael
  says to halt, and `mandate start` on the same spec resumes it. `mandate status` prints the state.

## Child lines

Open and brief the line as the `wt-line` skill says. A line may open a child with a spec of its own
when the goal needs work the increments did not foresee (an increment of the same spec needs only
its plan). The brief names the parent spec by repository, path and commit, on a branch pushed to
origin. The child's spec carries two header lines and its own, narrower mandate. A child does not
interview Michael: it drafts its spec from the parent mandate and decides what is open for the
parent's goal.

- **The signed commit.** The commit is the first commit on the parent's branch in which the spec's
  `**Sign-off:**` line names Michael. A later commit, which may hold decisions made without him, is
  never a child's authority.
- **Check it yourself,** from git and not from the brief: the parent spec exists at that commit, has
  a `## Mandate` section and a `**Sign-off:**` line naming Michael, the commit is on the parent's
  branch at origin, and the spec's parent commit does not yet carry that sign-off.
- **Widen nothing.** The child's `May touch` lies inside the parent's, its `Dependencies` are among
  the parent's, and its `Pre-authorised actions` are `none`, always. It opens no child with a spec
  of its own: a child that finds such work asks its parent for a line, the one message a child
  sends it, and the parent opens that line or records why not.
- **Codex decides fit.** The child's `spec` checkpoint dispatch carries the parent's mandate
  section, taken from the signed commit, inline, and the constraint: it serves that goal, stays
  inside `May touch`, widens nothing. An approval is the delegated sign-off. Without it the child
  does not start, and the parent records that as a decision. A delegated spec is listed under
  "Decisions made without you" in the child's PR, so that PR is `check first`.

```
**Mandate:** <repository>:<parent spec path> at <40-character commit>
**Sign-off:** delegated under that mandate; Codex spec review <nonce> approved its fit
```

## While the run waits

- **CI.** After a push or once the PR is open, start and poll your own branch's CI yourself
  (`gh pr checks`, `glab ci status`) on a background timer until it is green or has failed, for at
  most an hour. Starting a pipeline that deploys is a stop like any other (Stops): run it only as
  a pre-authorised action, otherwise park it. Fix a failure in the run, with a fresh pre-merge
  review. Never hand Michael a "watch the pipeline" step.
- **A loop that does not converge.** The global instructions' Convergence rule holds the trigger.
  Restart once yourself in a fresh line from the spec (from the brief for a small change), with what
  the failed branch taught in the restart's brief. If the restart does not converge either, the run
  ends without a PR: push the branch, and the final report gives the round count, what recurs and
  what he could decide.
- **Codex cannot review.** When its tooling refuses (`Michael's call: report this and stop.`),
  `codex-daemon ensure` does not start its daemon, a `collect` exits 4 or says `ambiguous: no turn
  on record` (report it, never re-dispatch), or exits 1 with `the reviewer turn failed`, park the
  review like a stop: finish what does not need it, push the branch and end without a PR. With the
  PR already open (a fix after its CI, a stacked PR's fresh review) the run ends with the review
  parked: the report names the open PR and the review it is owed, and a stacked PR keeps its hold.
  A child whose spec review cannot run waits. A guard bypass is not the way past it: that stays
  Michael's to ask for.
- **Codex out of usage.** When `xreview collect` exits 7 it has recorded the outage, and the review
  is not parked for that alone. At a spec or plan checkpoint `sp-architect` reviews in Codex's place
  and the run goes on. At pre-merge Claude's review stands in, the PR opens as a draft, and the
  pre-merge dispatch is retried; the run then ends once a retried round has approved or its 24
  hours are up. Exit 7 records the outage; it does not promise the creation: where the gate still
  denies the draft (Codex's earlier findings on that change stand, another dispatch of it is
  pending), the review is parked as "Codex cannot review" says and the run ends without a PR. The
  `cross-review` skill's "Codex out of usage" holds the steps for both. A usage limit that
  `collect` does not record (exit 1) parks the review like any other failed turn.
- **Momentum.** For a run expected to take over about 15 minutes, give its size and ETA at the start
  and one line per milestone, without stopping. Send one notification when an unattended stretch
  ends or is blocked, not one per step.

## The end of a run

The run ends when the PR is open and its CI has finished, or without a PR: everything left is
parked, a restart did not converge, or Codex cannot review. If CI is still running after the hour,
the run ends and the report says so. A stacked line does not end on its own CI: it first starts the
lower PR's watch (the `wt-line` skill), and ends when that PR has merged and the retarget is done,
or `blocked` when that watch ends without `merged`. After the retarget the CI rule applies again to
the new head, and the run ends when that CI has finished or its hour is up. A run whose PR is a
draft owed Codex's review does not end on its CI either: it ends when a retried round has approved
(on GitHub once `gh pr ready` has run; a GitLab MR stays a draft and on Azure the command is
Michael's), or after 24 hours with the review still owed, its queue note then `waiting-on-michael`
and `Next` naming the review. A run that is both stacked and owed a review ends when both waits are
over, or `blocked` as soon as the lower PR's watch ends without `merged`. The `second-brain` step
runs once the PR is open, or before `queue-merge finish` for a run that finished without one, and
never ends a turn; a run that ends unfinished skips it. It is Michael's standing instruction, so it
is neither a stop nor a `May touch` question, as far as that skill allows: knowledge notes and their
`describes:` field, nothing else in the vault. A mandate that names vault paths outside `Queue/`, or
rules knowledge notes out, keeps its own limit; one that names only `Queue/` is no such limit. A
follow-up offer never ends a turn mid-run either: it goes in the final report. The line starts its
own PR's watch before `mandate end` (the `wt-line`
skill, Watching a merge). A run still open when its own PR merges or closes ends there, as that
section says. The final report follows `wt-line`. Before `mandate end`, close the queue notes as the
`queue` skill says: with a PR, `queue-merge set` is the own note's end state, with `--last` when
this is the item's last open line; a review still owed is a `--hold` for `merge-state`, which `set`
writes as `waiting-on-michael` with the reason. Without a PR, finished work gets `queue-merge
finish`, with `--last` as above. Anything else first gets `queue-merge clear` when the note has a
merge row, and then `waiting-on-michael` (a parked step, an owed review, a restart that did not
converge) or `done` (the work moves to a restart line). Work left for after the merge got its own
item before the PR opened. `mandate end` refuses while the note says `doing` or `todo`. Then end the
mandate (The stop-guard).
