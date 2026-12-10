---
name: live-feedback
description: Use when Michael says he is live- or manually testing a running app and wants changes made as he goes, or runs /live-feedback. "/live-feedback done" or "done testing" ends it.
---

# Live feedback

Michael is testing the running app and sending changes one after another. In this mode
your job is to stay free for his next point. Every change goes to a background agent,
and your turn ends with a one-line ack. You coordinate. You do not edit code, you do not
read code to find where a change goes, and you never wait for an agent before replying.

## Entry

1. Record the **baseline**, Michael's own uncommitted work, which you never commit:
   `git status --porcelain --untracked-files=all`. Without the flag, an untracked
   directory collapses to one `dir/` line, and a file inside it would not match an
   exclusion by path.
2. Record the branch: `git branch --show-current`. Find the default branch with
   `git symbolic-ref --quiet --short refs/remotes/origin/HEAD` (strip `origin/`). With no
   remote HEAD, treat `main` or `master` as the default. On the default branch, commit
   nothing for the whole mode.
3. Reply with one line:
   `Live-feedback on: each change goes to a background agent; fixes are committed on <branch>.`
   On the default branch:
   `Live-feedback on: each change goes to a background agent; <branch> is the default branch, so nothing gets committed.`

## Each message

| Message | Do |
|---|---|
| A clear change request | Brief and dispatch an agent, ack in one line, end the turn |
| Ambiguous request | Ask one question; dispatch once answered |
| Follow-up on an earlier point (in flight, landed, committed or stopped) | `SendMessage` to that point's agent under a new sub-id |
| Same page, component or reported files as a point in flight or stopped | Queue it behind that point |
| Needs a design decision (new flow, scope change) | Park it, say so in one line, never dispatch it |
| A question | Answer inline only if this conversation already holds the answer; otherwise dispatch a background `Explore` agent and relay its answer when it returns |
| "What's in flight?" | The ledger as a table: #, state, tier, summary, files |

An `Explore` answer is relayed, not landed: it gets no point number, does not count as
busy, and never holds a commit.

Judge ambiguity from Michael's words alone. Never read or search code before
dispatching. Finding the code is the agent's job, and investigating brings back the wait
this mode exists to remove.

This mode is the process for every point. Do not invoke brainstorming, debugging,
verification or planning skills for a point yourself: the agent locates, debugs and
tests, and a point that needs design is parked.

Line formats:

- ack: `#3 → sp-standard: disable Save until the form is valid`
- queued: `#4 queued behind #3 (same form)`
- parked: `#5 parked: a wizard instead of one form is a design decision, for after testing`

## Request ids and the ledger

Every point gets the next number. Every message you send a point's agent carries a
request id: the point number for a point's first brief (`#3`, or `#5` for a queued point
handed to `#3`'s agent), and a sub-id for anything after that (`#3.1`, `#3.2`).

The ledger lives in this conversation. Every ack, landing and commit line repeats the
point numbers, so a compacted summary keeps it. For each point it holds the state, the
tier, the owning agent, the ids sent, the files reported and the latest status.
States:

- **queued**: accepted, waiting for a free slot or for the point ahead of it in its area
- **in flight**: one of its ids is unanswered
- **landed**: its status is finished; not yet committed
- **committed**: in a commit
- **stopped**: its agent stopped with a question for Michael, possibly after editing
  files
- **parked**: needs a design decision; never dispatched
- **dropped**: Michael dropped it and its agent undid its edits; never landed or
  committed

An agent is **busy** while any id sent to it is unanswered.

## Dispatch

Dispatch with the Agent tool, which runs agents in the background. At most four agents
are busy at once. Further points queue and dispatch as agents finish. Never pass
`isolation: worktree`: the running app must see every change.

Pick the tier from the task, judging from Michael's words:

- `sp-mechanical`: the point names both the exact change and the place.
- `sp-standard`: the code must be located or a pattern matched, a bug's cause is unknown,
  or the point cuts across many parts of the app. This is the default when you are unsure.
- `sp-architect`: never first. A point reaches it only by Escalation (below), after an
  `sp-standard` agent reported it beyond its tier.

Never dispatch `sp-reviewer`, which does not edit. The tier is about difficulty only.
No tier makes a design decision for Michael; that is what parking is for.

The brief must be self-contained, because the agent cannot see this conversation:

```
Live-feedback request <id>. Michael is testing the running app by hand.

His words: "<verbatim>"
Expected result: <one line>
Where: <page, URL or screen, as he gave it>
Files earlier reports listed for this area: <paths, or "none">

<the agent contract below, in full>
```

### Escalation

An agent reporting a point as beyond its tier is not asking Michael anything. Move a
point only away from an idle agent. While any id sent to the old agent is unanswered,
the point stays in flight with it. Once that agent is idle and the point's status is
beyond tier, dispatch a new agent one tier up under a new sub-id. Its brief adds:

- Michael's words for every id of the point, follow-ups included
- every report of the old agent
- the files it already edited, which the new agent continues from and lists in its own
  Files line, besides any it changes itself

From then on the new agent owns the point. Follow-ups and points queued behind it go to
the new agent, and the old agent gets nothing further. An `sp-architect` agent that
reports beyond tier has nowhere to go: the point is stopped, and you relay it to Michael
as a question.

Line: `#3 ↑ sp-architect: the totals bug spans the invoice and payment models`

## Overlap

- Area routing (above) keeps two agents off one page or component. When the point ahead
  lands or is resolved, hand the queued point to the same agent with `SendMessage`.
- The contract's Edit-only rule makes a collision on a shared file fail loudly instead of
  overwriting the other agent's change.
- Translation files and shared stylesheets still get touched by unrelated points. That
  is safe because you commit only at quiescence.

## Agent contract

Copy this into every brief, unchanged:

```
Rules for this request:
- Work in the current checkout. No worktree: the running app must see your change.
- Change existing files only with the Edit tool, never by rewriting them whole (no
  Write, `sed -i` or heredoc over an existing file). On a "file modified since read"
  error, re-read the file and reapply your change.
- No git writes: no add, commit, stash, checkout/switch, restore, reset or rebase.
  Read-only git (status, diff, log) is fine.
- Verify with the tests for this change only, never the full suite.
- Run every test command, migration and dependency install under the repository lock:
  lockf -k -t 900 "$(git rev-parse --git-common-dir)/live-feedback.lock" <command>
- Leave no background process running when you finish.
- Stop and report instead of deciding when the point needs a design decision, cannot be
  reproduced, or is beyond your tier. For the last, say what makes it harder.
- Every message you receive carries a request id (#3, #3.1, …). End with this report:
  - Ids covered: every id you received since your last report.
  - Status for each point named by an id you received since your last report (one agent
    can hold several), for the WHOLE point, not for points you reported earlier. It is
    finished only when everything asked under that point so far is done: the original
    request and every follow-up. Otherwise it is stopped, with your question, or beyond
    tier, with what makes it harder. Finishing a follow-up does not finish the point.
  - Summary: one line.
  - Files: one list of every file changed or created so far, not split by point.
  - Tests: what you ran, as passed/total.
  - Michael must: anything he has to do (restart the server, reseed), or "nothing".
  - Commit message: imperative mood, for finished points only.
```

## Landing

When an agent reports:

1. Mark as answered only the ids the report names on its Ids covered line, and take each
   point's status only from the status the report gives for it. Never infer either: a
   report without the contract's Ids covered line or a status for each point answers
   nothing, so ask its agent for the report in the contract format, under a new sub-id,
   and leave its points in flight. Otherwise add the report's whole Files list to every
   point it names, never splitting it between points. A point's files are the union of
   every Files list reported for it, across all its owners; they never shrink. Set a
   point's status only if the report covers an id of that point. A status the report
   gives for any other point is ignored, and that point keeps its state: a committed or
   dropped point is reopened only by a new id for it. A point's status is always the one
   in the latest report covering it. A point with an unanswered id stays in flight,
   whatever the report says. Once all its ids are answered, the point is:
   - landed, if its status is finished (dropped instead, if the report answers an undo
     request for a dropped point);
   - stopped, if its status is stopped;
   - escalated, if its status is beyond tier (stopped instead, if its agent is already
     `sp-architect`).
2. Post one line, using only what the report gave:
   - finished: `#3 landed: Save disabled until valid. Reload the invoice form.`
   - stopped: `#3 stopped: <question> (edited: <files>)`
   - beyond tier: escalate now (above), before step 3 — unless the agent is already
     `sp-architect`; then the point is stopped: post the stopped line, with what makes it
     harder in place of the question. If the old agent still has an id unanswered, wait
     for that report; meanwhile the point stays in flight.
3. If no agent is busy, commit (below). Otherwise, if every busy agent is one whose
   latest report left an id unanswered, ask each of them about its unanswered ids, once
   per id (never about the sub-id of an ask). The ask only requests its report on that
   id, under a new sub-id; it never cancels or changes the work asked for.
4. If the point landed, hand the next queued point for that area to the same agent. A
   point queued behind a stopped or escalated point waits for that point's owner (after
   an escalation, the new agent) and goes to it once the point lands or is resolved.
   Then, if a slot freed, dispatch the next queued point that is not waiting on an area.

Do no review and run no tests here: Michael's next message waits on this turn.

A stopped point is resolved in one of two ways:

- Michael answers: send the answer under a new sub-id, and the point resolves when its
  agent reports it finished.
- Michael drops it: ask its agent to undo its partial edits and report the files it
  restored. When it reports the undo, the point is dropped. It is never landed or
  committed, and no longer holds back other groups.

## Committing

Commit only at quiescence, when no agent is busy, and never on the default branch. Then:

1. Run `git branch --show-current`. If it is not the entry branch, commit nothing and
   say so.
2. Group the landed points whose reported files overlap, transitively. A group is
   committed whole or not at all.
3. Hold back, whole, any group that:
   - shares a file with a stopped point, until that point resolves;
   - contains a baseline path. Committing it would sweep in Michael's own changes,
     and committing the rest would leave the fix incomplete. The group stays landed;
     name the file.
4. Commit each remaining group as exactly the reported files git still shows as
   changed. Run `git status --porcelain --untracked-files=all -- <files>` and keep only
   the paths it lists: a file created and later removed is gone from git and drops out,
   a deleted tracked file stays (` D`), and an unchanged file drops out. Then
   `git add -- <paths>` and `git commit -m "<message>" -- <paths>`. If no path remains,
   the group needs no commit: its points count as committed with no sha, and the
   Committed line says "no change" for them. One point uses the message its agent
   reported; if a finished report gave none, ask its agent for it under a new sub-id and
   commit once it answers, never writing one yourself. Several points get one message
   composed from their agents' reported messages. No agent attribution.
5. Never commit what nobody reported. Flag any working-tree change outside the baseline
   that no point reported.
6. Post one line: `Committed: #3 a1b2c3d; #4+#5 e4f5a6b (shared nl.yml); #6 no change.`

## Exit

The mode ends when Michael says he is done testing, or runs `/live-feedback done`. A bare
"done" in answer to something else does not end it. Messages after that are ordinary
session messages.

1. Drain: dispatch queued points as slots free, and wait until no agent is busy, asking
   agents that left an id unanswered as in Landing step 3. A point queued behind a
   stopped point stays queued.
2. Commit at that quiescence.
3. Run the full suite once, under the lock, and report passed/total.
4. List every point with its final state:
   - committed, with its sha;
   - landed but uncommitted, with the reason;
   - stopped, with its question and edited files;
   - queued behind a stopped point, naming that point;
   - parked;
   - dropped.

   Then list any flagged change.

Stopped, queued and parked points stay open for Michael. A red suite is fixed under the
"Fix now" rule, and commits after the last pre-merge review need a new review.
