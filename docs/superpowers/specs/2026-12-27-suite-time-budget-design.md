# A time limit for every suite and pipeline

**Status:** In progress — branch `chore/suite-time-budget`

**Sign-off:** pending

**Size:** about 480 lines of non-test code. Increment 1: about 420 (the new script 380, the hook 5,
`tests/run.sh` 25, instruction text 10); it rests on `queue-merge` (851 lines), which holds the same
kind of forge reads and queue writes, and on a 60-line prototype of the log reader. Increment 2:
about 60 in `tests/run.sh` and its documentation; the rest is test code.

**Provisioning:** none — the script, the hook and the instruction text deploy with `chezmoi apply`

## Summary

- Goal: everything a change waits on before it can merge has a time limit Michael set, and when one
  is exceeded an item appears in his queue without him looking.
- Limits, the same for every repository: 10 min for a merge request's pipeline, 10 min for one CI
  job, 5 min for a full local suite. A repository that needs another says so in its `AGENTS.md`.
- A new script, `time-budget`, runs once a week when a session closes, on each Mac for the projects
  that live there. It judges the median of the last 20 successful runs, so one slow run or a busy
  machine raises nothing, and it never blocks a merge.
- This repository's own suite is over the limit (11 min). Increment 2 brings it to 5 min without
  removing or weakening a test.
- His choices, made 2026-12-27: the limits, queue time counts, session logs as the source for local
  suites, session close as the moment, this suite fixed now, no dependency and nothing
  pre-authorised.

## Mandate

- **Goal.** Everything a change waits on before it can merge has a time limit Michael set, and when
  one is exceeded, an item appears in his queue without him looking.
- **Done when.**
  1. The limits stand in one place, one line of `.chezmoitemplates/agents/global.md`, which the
     script reads; a repository's own `**Time limits:**` line in its `AGENTS.md` replaces them for
     that repository only when it gives a reason (`tests/time-budget.test.sh`).
  2. `time-budget` prints, for every repository that lives on the Mac, its pipeline, its slowest job
     and its full local suite as a time, or the reason there is none; `time-budget weekly`, started
     by the session-close hook, measures again once seven days have passed (same suite, and
     `tests/session-close.test.sh`). A repository in use that cannot be measured is listed in one
     queue item per Mac.
  3. A repository over a limit gets one queue item, with the time, the limit and the slowest part,
     and no second one while that item is open or within 28 days of its closing (same suite).
  4. One run of any length among 20 creates no item, and nothing here can fail a pipeline or hold a
     merge (same suite; the diff touches no CI file and no merge gate).
  5. `./tests/run.sh` takes at most 5 min on the Mac it was measured on, with no other suite
     running, in each of three runs in a row, and so does a run of the four heavy suites by name;
     every suite passes.
  6. No assertion is removed or weakened to get there: the assertion count of each changed suite is
     not lower than before (a split suite: the sum of its parts), and each case whose waiting time
     changed is seen to fail once with its subject broken. The PR lists both.
  7. After the merge, once both Macs have applied it, every repository over a limit in the first
     result has an open queue item (this line reads both results and says so in its report).
- **May touch.** This repository only:
  - `dot_local/bin/executable_time-budget` (new), `dot_claude/hooks/executable_session-close.sh`,
    one line in `.chezmoitemplates/agents/global.md`;
  - `tests/**`, `AGENTS.md`, and this spec and its plans under `docs/superpowers/`.
  - Outside it only notes in the vault's `Queue/` and the finding note in `1. Inbox/`.
  - Not: CI files, guards, permissions, settings, the merge tooling, any other repository.
- **Increments.** Two, see Increments.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A test runner prints its time in a form the reader does not know: I add the form when an active
     repository uses it, otherwise the repository stays in the "not measured" item.
  2. A suite can only be made faster by changing the script it tests: I leave that suite as it is
     and take the time elsewhere, because shipped scripts are outside May touch.
  3. Five minutes turns out not to be reachable without weakening a check: I stop at the time
     reached, keep every check, and write the measured limit with its reason in `AGENTS.md`, which
     you see in the PR.
  4. The other line in this repository (what deploys on a merge) changes the same instruction files
     first: I rebase and fit my line into theirs.

## The limits

One line in `global.md`, in the same form a repository uses for an exception. The script reads the
deployed copy, `~/.config/agents/GLOBAL.md`; without a readable line there it stops as failed.

```
- **Time limits:** pipeline 10 min, job 10 min, local 5 min; `time-budget` checks them weekly.
```

An exception may name one, two or all three. Without a reason it does not count, and the repository
is listed as "exception without a reason".

## What is measured

- **Pipeline:** from its creation until its last job finished, waiting for a runner included, for
  merge-request pipelines that succeeded. **Job:** run time only, per job name, in the same kind of
  pipeline. Both come from the forge. **Local:** the time the test command itself prints, for full
  runs that passed, from the agents' session logs on this Mac.
- **Which repositories.** Every checkout under `~/Code` whose home in `~/.config/code/config.json`
  is this Mac (its own entry, else that of the folder it sits in, else the default), plus these
  dotfiles on the default machine; `wt` siblings count as their repository. In use means at least
  five runs of either kind in 60 days; a quiet one is printed as quiet and raises nothing. Only
  GitHub and GitLab are read; a repository in use on another forge is listed as not measured.
- **The number.** The median of the newest 20 successful runs of the last 60 days, and at least
  five.
- **Left out.** Jobs that start more than an hour after their pipeline are left out: those were
  started by hand. Pipelines of the default branch, tags and schedules (release and image builds)
  are not read.
- **A full local run** is one whose test count is at least 90% of the third-largest count seen in
  the 60 days, so a single odd number cannot define "full". Each test command of a repository is
  judged on its own. Known forms: minitest, pytest, Swift Testing, cargo, node and this repository's
  runner, which gains the time in its closing line. Only the output of a command counts, not a file
  or a message that quotes one, as far as the log tells them apart; the same run is counted once.
- **Cost.** A prototype read 5 GB of logs in under 20 s; the forge reads are a few hundred small
  requests. The pass runs in the background at low priority.

## What happens over a limit

- **One queue item per repository**, `State: todo`, `Owner: michael`, `Kind: fix`, priority 2. It
  gives each time that is over, its limit, and the slowest part: for a pipeline the job that runs
  longest and the one that waits longest, for a local suite the test command. `Next` is: open a line
  for it, or raise the limit in that repository's `AGENTS.md` with the reason.
- **No repeats.** The item's body carries the line `time-budget: <repository>`. While a note with
  that line is not `done`, no other is made. From the first pass that sees it closed the check waits
  28 days, because the last 20 runs still hold the slow ones from before the fix.
- **Not measured.** One item per Mac lists the repositories in use of which a time is missing, each
  with its reason. It comes back only for a name that was not in the last one.
- **The check itself failing.** A pass that fails is tried again at the next session close, at most
  once a day. After 14 days without a good pass it creates an item saying so.

## Safety

The pass runs outside the sandbox, as `queue-merge close` does, and reads text others can write.

- It only reads from the forges: `gh api` and `glab api` with GET, fixed paths, a time limit, no
  shell. The repository's path must match a strict pattern before it becomes part of a request. It
  uses the tokens the session already has and stores none.
- It runs no git and nothing else inside a checkout: the remote is read as text from `.git/config`,
  and `AGENTS.md` comes from the default branch on the forge.
- From logs and forge answers only numbers, dates and job names are used. A job name is cut to 60
  characters of letters, digits and `._:/ -` before it is printed or written.
- It writes only new notes in the queue folder (never over an existing file) and its own state in
  `~/.local/state/time-budget`. It changes and deletes no note.
- Neither the script nor its tests name a client or product repository: tests use `Org/repo`.

## Tests

`tests/time-budget.test.sh` runs the script on a temporary home with stub `gh` and `glab`, fixture
logs and a fixed clock. It covers: a median at, just over and under each limit; one extreme run
among 20; four runs, five and none; a run that failed, a partial run, a quoted closing line and the
same run twice; queue time counted for a pipeline and not for a job; a job started by hand; an
exception with and without a reason; an item that is open, just closed and closed 28 days ago; a
forge that fails, times out or answers nonsense; a job name or remote with markup, a newline or a
path in it; a note that already exists; two passes at once; a pass before seven days and after 14
without success. `tests/session-close.test.sh` covers that the hook starts it after `queue-merge
close` and still returns at once.

## Increments

1. **The check** (about 420 lines): the script, the hook's call, the limits line, the runner's
   closing time. Merged alone, the check works and this repository's suite is its first case.
2. **This suite within its limit** (about 60 lines outside the suites): the next section. Merged
   alone, it is only a faster suite.

## This repository's suite

Measured 2026-12-27 on a 10-processor Mac with no other suite running, every suite passing:

| | five at a time (today) | nine at a time |
|---|---|---|
| default run, 84 suites | 11.1 min | 7.9 min |
| the heavy suites, `xreview` the longest | 11.9 min | not run |

- The default run holds 44 min of suite time, 14 suites carry 77% of it, and the longest take 4 to 5
  min each. In the 13 longest, about half of the time is waiting, not computing. `xreview` takes 12
  min by itself, mostly computing, in 70 sections: only a split helps it.
- `run`, the runner's own suite, takes 2 min and runs alone after all others.
- `space-agents`, the longest, has no `# test-slow` marker, so it starts late.

What changes, in this order, each step measured before the next:

1. **Split the longest suites** along the sections they already have, into suites that run beside
   each other and share one fixture file. Nothing in a case changes. For `run`, only the cases that
   measure time stay alone.
2. **Shorten waits the test itself sets** (a stub that sleeps, a limit the test passes in), only
   where the case still fails when its subject is broken (done-when 6).
3. **Run more at a time**: from half the processors to all but one. If that is not enough, up to one
   and a half times the processors, because suites wait half of the time; three runs in a row must
   pass at the number chosen.
4. **Correct the `# test-slow` markers** and the times in `AGENTS.md`, and let the runner print its
   three slowest suites, so the next slow one is seen.

The four heavy suites together, run by name, also have to stay within 5 min. A `--changed` run that
selects all four holds half as much work again and may take 7 to 8 min; the check judges the median.

## Rejected

- **A failing CI check.** Replayed on real pipelines it would have failed many runs for the load of
  the moment rather than for the change; the median of 20 stayed quiet.
- **A limit per repository at today's time plus a margin.** It notices a fast suite slowing down,
  but means a number per repository to maintain.
- **Measuring only CI.** Simpler, but the slowest local suite would not have been seen.
- **Timing the agents' test commands from the outside.** Needs no known output form, but counts
  waiting for a permission or for another run's lock as test time.
- **A scheduled job of its own.** It would need a forge token stored in a new place.

## Risks

- **The pass never starts** (the hook breaks, or a Mac has no sessions). Then nothing says so. The
  hook's suite covers the call, and after the merge this line reads both Macs' results itself.
- **A test runner changes its closing line.** The repository then shows up as not measured.
- **More suites at a time slows other work on the Mac.** The runner stays one per machine, leaves
  one processor free, and `RUN_JOBS` still sets another number.

## After the merge

Michael runs `chezmoi apply` on both Macs. Queue items that already exist for a slow repository get
the marker line before that, so the first pass does not repeat them. This line then reads the first
result on each Mac and opens increment 2.
