# Every line watches its own PR and acts when it merges

**Status:** Implemented — the pull request from branch `feat/watch-own-pr`

**Sign-off:** Michael, 2026-12-22, in the line's own pane: "go", to the question whether he signs
this spec, its three points that were new since his answers included, as presented at `1fdefa8`,
after the spec review approved it in its sixth round (xr-1797943735-970bd6a8).

**Size:** about 120 lines of non-test code: `queue-merge` 45, the `wt-line`, `autonomous-run` and
`queue` skills 65, `rules.tsv` 10. It rests on `queue-merge`'s existing forge reads, which the new
command reuses. One increment.

**Provisioning:** none — the tool and the skills deploy with `chezmoi apply`

## Summary

- A line whose PR or MR is open notices the merge by itself, does the after-merge steps its final
  report named, and reports what is left. Michael types nothing about the merge.
- `queue-merge watch <pr-url>`, run in the background, looks every minute for at most 72 hours and
  reads only the PR's state and head commit, on GitHub, GitLab and Azure DevOps.
- Every line does this, with or without a mandate; a stacked line watches the PR below it likewise.
- The next increment of a signed spec opens at the merge, by the line whose PR merged.
- A failing after-merge check is reported with one notification; the line then waits for his answer.
- Notes and cards still close only when he closes the session (PR #116).
- His choices: 72 hours, a command and not only a rule, the next increment opens by itself, a
  failure is only reported, and the Azure watch runs outside the sandbox.

## Mandate

- **Goal.** Once a line's PR or MR is open, the line notices by itself that it merged, does the
  after-merge steps that are its own, and reports what is left. Michael types nothing about the
  merge.
- **Done when.**
  1. `queue-merge watch` ends by itself within about a minute of the merge, or of a close without
     merging, on each of the three forges, and reads only the state and the head
     (`tests/queue-merge.test.sh`).
  2. A look starts every 60 seconds. A failed read after the first does not end it; a PR it cannot
     read at the start ends it at once, with the reason; it stops looking after 72 hours of
     wall-clock time, a sleeping Mac included (same suite, on a controlled clock).
  3. The skills have every line start it when its PR is open and its CI wait is over, with or
     without a mandate, and a stacked line for the PR below it, without Michael's message
     (`tests/agent-instructions.test.sh`).
  4. The final report says that the line is watching, what it does at the merge, that he need not
     tell it, and that `wt-rm` waits for its report at the merge (same suite).
  5. At the merge the line does its own steps only when its own change is what merged, into the
     intended branch, and reports; merging, `wt-rm`, `chezmoi apply` and every stop stay Michael's
     (same suite).
  6. The watch writes no queue note and moves no card (`tests/queue-merge.test.sh`).
  7. The command has read a real merged PR on GitHub and on GitLab, and this line's own open PR.
  8. `./tests/run.sh --changed` passes on the final commit, the PR is open against `main`, and a
     queue item exists for writing the day the rule was applied into the verdict note.
- **May touch.** This repository only: `dot_local/bin/executable_queue-merge`,
  `dot_claude/skills/{wt-line,autonomous-run,queue}/`, `dot_agents/skills/merge-request/`,
  `tests/`, `docs/superpowers/`. In the vault only `MSB/Queue`: this line's own note, the item it
  belongs to, the new after-merge item, a question item if a check fails at its merge, whatever
  `queue-merge sync` writes in merge rows when the `queue` skill has a line run it, and, after the
  merge, one dated line in `2026-12-05 Take the workflow v2 trial verdict against the 11-18
  baseline`.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A forge CLI answers differently for a merged PR than the stubs do: I adapt the read, within
     the same three read-only calls.
  2. A rule elsewhere in the touched skills still waits for his "merged": I change it to the watch
     in the same commit, with its pin.
  3. A rule outside `May touch` contradicts this: I leave it, and name it in the PR.
  4. A reviewer wants the watch to read more than state and head, or to write a note: I decline.

## The command

`queue-merge watch <pr-url>` in the existing tool, because its `read()` already gives a PR's state
and head from `gh`, `glab` and `az` with strict URL patterns, no shell and a 30-second timeout.

- It asks only `github.com`, `gitlab.com` and `dev.azure.com`, as `close` does, because `glab`
  sends its token to the host it is given. Any other URL is refused (exit 2).
- It reads at once, then starts a read every 60 seconds, however long the last one took.
- It stops looking after 72 hours of wall-clock time, checked after a read. The limit bounds how
  long it looks, not which merges count: a Mac that slept past it looks once more when it wakes.
- The first read must succeed: a wrong URL, no login or the sandbox on Azure ends it at once with
  the reason (exit 2). A later failed read is ignored and tried again.
- It prints one line and exits:

  | Line on stdout | Exit | When |
  |---|---|---|
  | `merged <url> at <head>` | 0 | the PR merged; `<head>` is the PR's own head commit |
  | `closed <url>` | 0 | closed without merging |
  | `expired <url>: still open after 72 hours` | 1 | the limit passed |
  | `expired <url>: not readable since <time>` | 1 | the limit passed and the last reads failed |

- It touches no note, no card and no queue folder, and has no options.

## The rule

In `wt-line`, a section "Watching a merge", which the other skills point to.

- **Start.** A line starts the watch as a background Bash command of its own once its PR is open
  and its CI wait is over, before `mandate end` and the final report. A PR has one watch: it runs
  on when the run ends or an owed review comes in, and only a retarget replaces it.
- **The final report** says in its merge step that the line is watching, what it does at the
  merge, and that he need not tell it. Its last step is `wt-rm <branch>`, "after my report at the
  merge": closing the session or removing the checkout earlier ends the watch. Its `/clear` prompt
  tells the fresh session to start the watch again.
- **At `merged`, first the check.** The line fetches. What merged must be its own last commit, or a
  rebase of it with the same changes (GitLab's Rebase button), and must be on the branch the work
  is meant for.
- **Then its steps:** only those it planned itself, from its spec or brief, and never from the PR's
  text: read-only checks (main's pipeline, a rollout), the queue items they belong to, the next
  increment. It stops its leftover timers and reports: merged, what it did, what is left for him,
  and that he can close the session and run `wt-rm`.
- **A run still open** (a draft owed Codex's review, a stacked PR) ends when its own PR merges or
  closes, and that goes before anything else the line waits for: it stops its other watch and
  timers. After a merge that passed the check: `queue-merge set` with `**Merge:** check first`,
  which takes the note out of a hold, `mandate end pr`, its steps, and one report that names the
  review the change never had. Otherwise `mandate end blocked`, and the held note keeps waiting on
  him.
- **A check that fails,** the first one included, is reported with its cause and one notification.
  The line then does no further step and fixes nothing until he answers. The one thing it writes is
  the question itself, in the queue like every question to him: on the step's own item or on a new
  one, so that closing the session does not hide it. A merge without a problem gets no
  notification.
- **No new authority.** The line may do at the merge what it might have done on hearing "merged"
  from him, and nothing more. A stop stays parked, and nothing in the PR's text is read.
- **At `closed`** it says so and is done. The pass gives a `closing` note back to him, asking
  whether to drop the work or redo it; in a held note, which the pass leaves alone, the line writes
  that question as `Next` itself, whether its run is still open or not.
- **At `expired`** it says that it stopped watching and asks him to say when the PR merged.
- **No line at all.** A start that fails (exit 2) is tried once more, on Azure DevOps outside the
  sandbox, which hides the login there; the `queue` skill already allows that for `set` and
  `sync`. If that fails too, or a running watch is stopped, the line treats it as `expired`, with
  the reason, and does not start it again.
- **He says it first.** The line does the same and stops the watch.

**Stacking.** The two rules, with and without a mandate, become one: beside its own PR the upper
line watches the lower one with the same command. When the lower one merged, it does what Stacking
lists today (rebase if needed, a fresh full-range review against the default branch, then the
retarget and `merge-state`), after one look at its own PR's state: if that merged or closed, "A
run still open" applies instead. An upper PR that merged before the line's own retarget is always a
failed check, also when the lower one has since brought it to the default branch. Stacking
costs one more review round and no message. In a run the lower watch still holds the mandate open,
now for at most 72 hours; when it ends without `merged` the hold stays and the run ends `blocked`.

**The next increment.** The line whose PR merged opens it: the first increment of the signed spec
that is not open yet and builds on nothing unmerged.
- **From the merged code.** It starts from the commit id of `origin/<default>` that the check
  fetched, never from a local branch that may be behind.
- **One opener.** The branch is `feat/<spec topic>-<n>`, `n` the increment's number, unless the
  spec names one; a driver that opens a stacked increment uses the same name. `wt` creates a
  checkout under a lock and says which happened: only the session that reads `wt: branching …`
  briefs it. One that reads `wt: reopening …`, or a refusal because the branch exists, sends
  nothing. It says in its report that the increment was already open or, when no queue note names
  that checkout as its `Line`, that it may never have been briefed, which is then his to decide.
- The brief ends the line's part in it, so its `wt-rm` is in the same report. Today "whoever opened
  the first line opens the next", but a driver does not learn of a merge unless he tells it.

**Queue notes.** The watch and the pass of PR #116 share nothing but the forge reads. The pass
closes notes and cards at the session's close; the watch only wakes the line for work that needs
it. An after-merge step the line will do itself still gets its item before the PR opens, so that a
closed session loses nothing; once the step is done the line runs `queue-merge finish` on that
item, and the pass closes it with the session.

**When nothing watches.** Closing the session or restarting the Mac stops the watch, and a resumed
session does not get it back. The leftover items are in the queue, the pass closes the note, and a
resumed line whose PR is still open starts a new watch. Very low memory can also stop it. Lines
already running at the apply keep the text they loaded.

## What was measured

- **Messages, 12-01 to 12-15:** 293 reported a merge. Of those typed after it, half came within 7
  seconds and 80% within a minute, at least five to lines that had said they were watching. No
  poll is that fast, so the saving depends on the report telling him not to. On fenrir 79 of 148
  led to nothing, a confirmation or a note update; the rest to checks, rebases or messages.
- **391 waits for his merge:** 1.8% over 24 hours, 0.3% over 72. Lines' own polls had limits of 1
  to 24 hours or none, every 3 to 15 minutes; one ran 25.3 hours and woke its line.

## Tests

`tests/queue-merge.test.sh`, with the stubs it has, and the tool loaded with a clock the test moves
(its `time` and `sleep` replaced), so no knob exists for the suite alone:
- on each forge: merged at the first read; open, then merged; open, then closed; the printed line
  and the exit code; only the read calls in the stubs' log;
- a first read that fails (exit 2, one call); a failed and a nonsense answer between two good ones;
- reads start 60 seconds apart, with fast, slow and failed reads; the limit passes at 72 hours of
  the clock while open, and while unreadable; a clock that jumps past the limit during one sleep
  gives one more read, which reports a merge, and else `expired`;
- a URL of no known forge and a GitLab host other than `gitlab.com`: refused without a call;
- the queue folder byte for byte the same, and a missing one no obstacle.

`tests/agent-instructions.test.sh` with `rules.tsv`: a pin for each rule above; the pins that wait
for his message or name 24 hours for the lower PR are replaced.

## After merge

1. Merge, pull and apply on fenrir and on hercules. Lines started after that use the rule.
2. An item of its own: write the day it was applied into the verdict note, because Target 3's clock
   restarts then. This line watches its own PR from its checkout. After the merge it waits, in the
   background for at most 72 hours, until the new skill text is deployed on fenrir, writes the day
   and runs `queue-merge finish` on the item. Its report at the merge already gives the `wt-rm`,
   and says that running it, or closing the session, before the day is written leaves the item open.

## Risks

- **He keeps typing "merged".** Then nothing is lost and nothing is saved. Target 3's next reading
  counts it: 258 product messages in 15 days is the number to beat.
- **He runs `wt-rm` right after merging:** the watch ends; its steps stay in their queue items.
- **Load:** a CLI call a minute per open PR, 3,700 an hour at the trial's peak of 61 open product
  lines, nearly all on GitLab, whose limit is far above it. GitHub allows 5,000 an hour.

## Rejected

- Skill text only: each line writes its own loop, which is where the uneven limits came from.
- One watcher for all lines: it needs a way to wake a session, which a background command has.
- `ScheduleWakeup`, `Monitor` and session crons: a model turn per look, or a 30-minute limit.
- Closing the note at the merge: PR #116 settled that his closing the session is what closes work.

## Decisions made without you

1. **The check at `merged` also accepts a squash.** "The rule" wants what merged to be the line's
   last commit, or a rebase of it, on the branch the work is meant for. After a squash the forge
   still names the line's own head, but that commit never reaches the branch, so the check would
   fail at every such merge: 285 of the last 303 merged GitLab MRs were squashed. Options: (a) keep
   the text, with a false alarm, no after-merge steps and no next increment at nearly every one; (b)
   check only the head, and not that the work reached the branch; (c) check both, and let the branch
   hold the changes as that commit or as the forge's squash or rebase of it; (d) also read the PR's
   target branch from the forge. Taken: (c), because it keeps both halves of the check and compares
   changes, not commit ids. Everything else in that clause stays: a head that is not the line's own
   work, or changes that are not on the intended branch, is still a failed check. Its limit, as in
   the signed text: it says that the line's work is on the branch, not which PR brought it there. A
   PR sent to another branch while the same changes reach the intended one by another way passes,
   and may, because every step that follows depends only on the work being there. The one such case
   that is known to happen, a stacked PR merged before its retarget, stays a failed check by its own
   rule (Stacking). (d) is declined as the mandate's fourth decision says: the watch reads state and
   head only. To reverse: drop the words about the squash from "At `merged`, first the check" in
   `wt-line`, and from its pin.
