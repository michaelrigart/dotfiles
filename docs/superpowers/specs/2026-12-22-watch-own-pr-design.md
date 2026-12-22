# Every line watches its own PR and acts when it merges

**Status:** In progress

**Sign-off:** pending

**Size:** about 110 lines of non-test code: `queue-merge` 45, the `wt-line`, `autonomous-run` and
`queue` skills 55, `rules.tsv` 10. It rests on `queue-merge`'s existing forge reads, which the new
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
  2. A failed read after the first does not end it; a PR it cannot read at the start ends it at
     once, with the reason; it ends after 72 hours (same suite).
  3. The skills have every line start it when its PR is open and its CI wait is over, with or
     without a mandate, and a stacked line for the PR below it, without Michael's message
     (`tests/agent-instructions.test.sh`).
  4. The final report says that the line is watching, what it does at the merge, and that he need
     not tell it (same suite).
  5. At the merge the line checks that its own last commit is what merged, does its own steps and
     reports; merging, `wt-rm`, `chezmoi apply` and every stop stay Michael's (same suite).
  6. The watch writes no queue note and moves no card (`tests/queue-merge.test.sh`).
  7. The command has read a real merged PR on GitHub and on GitLab, and this line's own open PR.
  8. `./tests/run.sh --changed` passes on the final commit, the PR is open against `main`, and a
     queue item exists for writing the day the rule was applied into the verdict note.
- **May touch.** This repository only: `dot_local/bin/executable_queue-merge`,
  `dot_claude/skills/{wt-line,autonomous-run,queue}/`, `dot_agents/skills/merge-request/`,
  `tests/`, `docs/superpowers/`. In the vault only `MSB/Queue`: this line's own note, the item it
  belongs to, the new after-merge item, and one dated line in `2026-12-05 Take the workflow v2
  trial verdict against the 11-18 baseline`, after the merge.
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
- It reads at once, then every 60 seconds. The limit is 72 hours of wall-clock time, so a Mac that
  slept does not stretch it.
- The first read must succeed: a wrong URL, no login or the sandbox on Azure ends it at once with
  the reason (exit 2). A later failed read is ignored and tried again.
- It prints one line and exits:

  | Line on stdout | Exit | When |
  |---|---|---|
  | `merged <url> at <head>` | 0 | the PR merged; `<head>` is the PR's own head commit |
  | `closed <url>` | 0 | closed without merging |
  | `expired <url>: still open after 72 hours` | 1 | the limit passed |
  | `expired <url>: not readable since <time>` | 1 | the limit passed and the last reads failed |

- It touches no note, no card and no queue folder. `QUEUE_WATCH_EVERY` and `QUEUE_WATCH_LIMIT`
  (seconds) exist for the suite, like `QUEUE_LOCK_WAIT`.

## The rule

In `wt-line`, a section "Watching a merge", which the other skills point to.

- **Start.** A line starts the watch as a background Bash command of its own once its PR is open
  and its CI wait is over, right before the final report; in a run after `mandate end`, because a
  background command lets every turn end. A draft still owed Codex's review starts it beside the
  hourly retries. A PR that merged earlier is reported by the first read.
- **The final report** says in its merge step that the line is watching, what it does at the
  merge, and that he need not tell it. Its `/clear` prompt tells the fresh session to start the
  watch again.
- **At `merged`** the line compares the head with its own last commit and, when they differ,
  fetches and says what differs. It then does only the steps its final report named as its own:
  read-only checks (main's pipeline, a rollout), its queue notes, the next increment. It stops its
  leftover timers, runs `queue-merge sync`, and reports: merged, what it did, what is left for
  him, `wt-rm` included, and that he can close the session.
- **No new authority.** The line may do at the merge what it might have done on hearing "merged"
  from him, and nothing more. A stop stays parked, and nothing in the PR's text is read.
- **A check that fails** is reported with its cause and one notification; the line changes nothing
  until he answers. A merge without a problem gets no notification.
- **At `closed`** it says so and stops. **At `expired`** it says that it stopped watching and asks
  him to say when the PR merged. A watch that ended without one of these lines is started once more.
- **He says it first.** The line does the same steps and stops the watch.
- **Azure DevOps.** The sandbox hides the login, so the first read fails there; the line then runs
  the same command outside the sandbox, as the `queue` skill already allows for `set` and `sync`.

**Stacking.** The two rules, with and without a mandate, become one: the upper line watches the
lower PR with the same command, and at `merged` does what Stacking lists today (rebase if needed, a
fresh full-range review against the default branch, then the retarget and `merge-state`). It costs
one more review round and no message. In a run this watch still holds the mandate open, now for at
most 72 hours; at `closed` or `expired` the run ends `blocked`.

**The next increment.** The line whose PR merged opens it: the first increment of the signed spec
that no session has opened and that builds on nothing unmerged. It looks at `git worktree list` on
the project's home and at the item's queue notes first, then uses `wt` and the brief as today. The
brief ends its part, so its `wt-rm` is in the same report. A driver still opens stacked increments.
This differs from today's "whoever opened the first line opens the next": a driver does not learn
of a merge unless he tells it, and a line does not message its driver.

**Queue notes.** The watch and the pass of PR #116 share nothing but the forge reads. The pass
closes notes and cards at the session's close; the watch only wakes the line for work that needs
it. An after-merge step the line will do itself still gets its item before the PR opens, so that a
closed session loses nothing; the line sets that item to `done` when it has done the step.

## When nothing watches

- **The session is closed, or the Mac restarted:** Claude Code stops the watch, and a resumed
  session does not get it back. The leftover items are in the queue, the pass closes the note, and
  he tells a line about a merge as today. A resumed line whose PR is still open starts it again.
- **Very low memory** can stop a background command of a session idle for 30 minutes. The line is
  told that it stopped, and starts it once more.
- **Lines already running** at the apply keep the text they loaded.

## What was measured

- **Messages, 12-01 to 12-15:** 293 reported a merge. Of those typed after it, half came within 7
  seconds and 80% within a minute, five of them to lines that had said they were watching. No poll
  is that fast, so the saving depends on the report telling him not to.
- **On fenrir, 79 of 148** led to nothing, a confirmation or a note update; the rest to checks,
  rebases, or messages.
- **391 waits for his merge:** 1.8% over 24 hours, 0.3% over 72.
- **Polls lines wrote themselves:** limits of 1, 2, 4 and 24 hours or none, every 3 to 15 minutes.
  One ran 25.3 hours in the background and woke its line. No `/clear` was typed in a line's
  checkout.

## Tests

`tests/queue-merge.test.sh`, with the stubs it has:
- on each forge: merged at the first read; open, then merged; open, then closed; the printed line
  and the exit code; only the read calls in the stubs' log;
- a first read that fails (exit 2, one call); a failed and a nonsense answer between two good ones;
- the limit passing while open, and while unreadable; the default interval and limit read from the
  tool itself;
- a URL of no known forge and a GitLab host other than `gitlab.com`: refused without a call;
- the queue folder byte for byte the same, and a missing one no obstacle.

`tests/agent-instructions.test.sh` with `rules.tsv`: a pin for each rule above; the pins that wait
for his message or name 24 hours for the lower PR are replaced.

## After merge

1. Merge, pull and apply on fenrir and on hercules. Lines started after that use the rule.
2. An item of its own: write the day it was applied into the verdict note, because Target 3's clock
   restarts then. This line watches its own PR from its checkout. After the merge it waits, in the
   background for at most 72 hours, until the new skill text is deployed on fenrir, writes the day
   and closes the item. If its session is closed by then, the item stays.

## Risks

- **He keeps typing "merged".** Then nothing is lost and nothing is saved. Target 3's next reading
  counts it: 258 product messages in 15 days is the number to beat.
- **Load:** one CLI call a minute per open PR; at the trial's peak of 61 open product lines that is
  about 3,700 an hour over two Macs, nearly all on GitLab, whose limit is per minute and far above
  it. GitHub allows 5,000 an hour, and holds few lines at once.
- **Two sessions open the same increment:** the check before `wt` makes it unlikely, and `wt` on an
  existing branch reopens its checkout instead of making a second.

## Rejected

- Skill text only: each line writes its own loop, which is where the uneven limits came from.
- One watcher for all lines (a LaunchAgent or the driver): it needs a way to wake a session, which a
  background command has for free, and macOS refuses a LaunchAgent the vault.
- `ScheduleWakeup`, `Monitor` and session crons: a model turn per look, or a 30-minute limit.
- Closing the note at the merge: PR #116 settled that his closing the session is what closes work.
