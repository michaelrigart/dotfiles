# A time limit for every suite and pipeline

**Status:** Implemented (increment 1: PR #133; increment 2: the pull request of branch
`feat/suite-time-budget-2`)

**Sign-off:** Michael, 2026-12-27: "ok, go"

**Size:** about 600 lines of non-test code. Increment 1: about 490 (the new script 450, the hook 5,
`tests/run.sh` 25, instruction text 10); it rests on `queue-merge` (851 lines), which holds the same
kind of forge reads and queue writes, and on a 60-line prototype of the log reader. Increment 2:
about 110 in `tests/run.sh` and its documentation; the rest is test code.

**Provisioning:** none — the script, the hook and the instruction text deploy with `chezmoi apply`

## Summary

- Everything a change waits on before it can merge gets a time limit; going over it puts an item in
  Michael's queue without him looking.
- The same limits everywhere: 10 min for a merge request's pipeline, waiting for a runner included,
  and for one CI job; 5 min for a full local suite. A repository's `AGENTS.md` can set another.
- A new script checks this in the background when a session closes, on each Mac for its projects. It
  judges the median of the last 20 successful runs and never blocks a merge.
- This repository's suite, now 11 min, comes down to 5 without losing or weakening a test.
- His choices (2026-12-27): these limits, session logs as the source for local times, session close
  as the moment, this suite fixed now, no dependency, nothing pre-authorised.

## Mandate

- **Goal.** Everything a change waits on before it can merge has a time limit Michael set, and when
  one is exceeded, an item appears in his queue without him looking.
- **Done when.**
  1. The limits stand in one place, one line of `.chezmoitemplates/agents/global.md`, which the
     script reads; a repository's own `**Time limits:**` line in its `AGENTS.md` replaces them for
     that repository only when it gives a reason (`tests/time-budget.test.sh`).
  2. `time-budget` prints, for every repository that lives on the Mac, its pipeline, its slowest job
     and its full local suite as a time, or the reason there is none; `time-budget weekly`, started
     by the session-close hook, measures again once three days have passed since the last good pass,
     so within a week as long as a session closes every four days (same suite, and
     `tests/session-close.test.sh`). A repository in use that cannot be measured is listed in one
     queue item per Mac.
  3. A repository over a limit gets a queue item, with the time, the limit and the slowest part. The
     same pipeline, job or local suite gets no second one while that item is open or within 28 days
     of its closing (same suite).
  4. One run of any length among 20 creates no item, and nothing here can fail a pipeline or hold a
     merge (same suite; the diff touches no CI file and no merge gate).
  5. `./tests/run.sh` takes at most 5 min on the Mac it was measured on, with no other suite
     running, in each of three runs in a row, and so does a run of the four heavy suites by name;
     every suite passes.
  6. No assertion is removed or weakened to get there: the assertion count of each changed suite is
     not lower than before (its parts add up to the whole), and each case whose waiting time changed
     is seen to fail once with its subject broken. The PR lists both.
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
  3. Five minutes turns out not to be reachable without weakening a check: I keep every check and
     leave the limit as it is. The PR says that done-when 5 is not met and what is left, and a queue
     item asks you whether to go on or to raise the limit.
  4. The other line in this repository (what deploys on a merge) changes the same instruction files
     first: I rebase and fit my line into theirs.

## The limits

One line in `global.md`, in the same form a repository uses for an exception. The script reads the
deployed copy, `~/.config/agents/GLOBAL.md`; without a readable line there it stops as failed.

```
global.md:          - **Time limits:** pipeline 10 min, job 10 min, local 5 min (`time-budget`)
a repository's own: **Time limits:** local 8 min — <reason>
```

An exception may name one, two or all three. Without a reason it does not count, and the repository
is listed as "exception without a reason".

## What is measured

- **Pipeline:** from its creation until its last job finished, waiting for a runner included; the
  newest 20 merge-request pipelines that succeeded, whatever their age. One in which somebody
  started a job by hand is left out: the forge says so per job. Pipelines of the default branch,
  tags and schedules are not read.
- **Job:** run time only; the newest 20 successful runs of each job in the merge-request pipelines
  of the last 90 days.
- **Local:** the time the test command itself prints; the newest 20 full runs that passed, in the
  agents' session logs on this Mac, which are kept for 90 days.
- **The number** is the median of those 20. With 5 to 19 runs it is the median of what there is, and
  the output says how many; with fewer, that pipeline, job or suite reads "too few runs".
- **Which repositories.** Every checkout under `~/Code` whose home in `~/.config/code/config.json`
  is this Mac (its own entry, else that of the folder it sits in, else the default), plus these
  dotfiles on the default machine; `wt` siblings count as their repository.
- **In use** means, in the last 60 days, agent sessions in it on five different days, or five
  merge-request pipelines with any result, whether or not a time could be read. A repository in use
  without a pipeline time or a local time is "not measured", with the reason: another forge than
  GitHub or GitLab, a failed read, no merge-request pipeline, jobs started by hand in nearly all, no
  full run seen, too few runs. One with fewer session days whose forge cannot be read is listed too,
  as "use unknown". The rest is printed as quiet.
- **A full local run** is a passed one with at least 90% of the third-largest test count of the last
  30 days, or of all 90 when the last 30 hold fewer than three runs; with fewer than three in all,
  no full run was seen. The output and the item give the test count beside the time.
- **Each form of test output** in a repository is judged on its own: minitest, pytest, Swift
  Testing, cargo, node and this repository's runner, which gains its time and its three slowest
  suites in its closing lines. The same run counts once. A prototype read 60 days of logs in 24 s.
- **Accepted gaps.** The output shows the counts behind each of them; only the third raises an item:
  1. A run that leaves out up to a tenth of the tests counts as full. With fewer than three full
     runs on record, part-runs set the mark and can hide a slow suite. Asking for the command as
     proof is worse: nearly all full runs of the slowest suites are read back from a file, so they
     would go unmeasured.
  2. Two suites of one repository with the same form of output are judged together, so a fast one
     run often can hide a slow one.
  3. When jobs started by hand leave fewer than five pipelines, the pipeline is listed as "not
     measured".
  4. A job that ran fewer than five times in 90 days reads "too few runs".

## What happens over a limit

- **One queue item per repository and pass** (`State: todo`, `Owner: michael`, `Kind: fix`,
  `Priority: 2`). It gives each time that is newly over, its limit, and the slowest part: for a
  pipeline the job that runs longest and the one that waits longest; for a local suite its slowest
  parts where the runner prints them, else its form and test count with the note that it prints no
  times per test. `Next` is: open a line for it, or raise the limit in that repository's `AGENTS.md`
  with the reason.
- **No repeats.** The body carries one line for each thing that is over, `time-budget: <repository>
  pipeline`, `… job <name> <short hash of the full name>` or `… local <form>`. While a note with
  that line is not `done`, that one raises no other. From the first pass that sees it closed it
  waits 28 days, because the last 20 runs still hold the slow ones from before the fix. Anything
  else that goes over in the same repository is not held back.
- **Not measured.** One item per Mac lists these repositories with the reason. A new one comes only
  for a time that was not listed yet; one that is measured again leaves the list, so losing it once
  more is reported again.
- **The check itself failing.** A pass that fails is tried again at the next session close, at most
  once a day. After 14 days without a good pass it creates an item saying so.

## Safety

The pass runs outside the sandbox, as `queue-merge close` does, and reads text others can write.

- It only reads from the forges: `gh api` and `glab api` with GET and fixed paths, and one fixed
  GraphQL query for who started a job, each with a time limit and without a shell. The repository's
  path must match a strict pattern before it becomes part of a request. It uses the tokens the
  session already has and stores none.
- It runs no git and nothing else inside a checkout: the remote is read as text from `.git/config`,
  and `AGENTS.md` comes from the default branch on the forge.
- From forge answers only times, states and job names are used, from logs only times, test counts,
  folders and this runner's suite names. The commands and output around them are never kept, printed
  or written. A name is cleaned to letters, digits and `._:/ -` and cut to 60 characters.
- It writes only new notes in the queue folder (never over an existing file) and its own state in
  `~/.local/state/time-budget`. It changes and deletes no note.

## Tests

`tests/time-budget.test.sh` runs the script on a temporary home with stub `gh` and `glab`, fixture
logs and a fixed clock. It covers:

- **The number:** just over and under each limit; one extreme run among 20; none, four, five and
  more than 20 runs; waiting counted for a pipeline and not for a job; a job queued for over an
  hour; a pipeline with a job started by hand; a job that runs in one pipeline out of 30.
- **Local runs:** failed, partial, only partial ones, two in the last 30 days, read back from a
  file, a quoted closing line, the same run twice.
- **Reporting:** a repository in use on an unknown forge or with an unknown form, and a quiet one;
  an exception with and without a reason; an item open, just closed and closed 28 days ago, and
  another job or command meanwhile; a time lost, found and lost again; a note that already exists; a
  pass before three days and after 14 without success.
- **Failure and attack:** a forge that fails, hangs or answers nonsense; markup, a newline or a path
  in a job name or remote; two long job names that differ only at the end; a secret in a test
  command, which reaches neither the output nor a note; two passes at once.

`tests/session-close.test.sh` covers that the hook starts it after `queue-merge close` and still
returns at once.

## Increments

1. **The check** (about 490 lines): the script, the hook's call, the limits line, the runner's
   closing time. Merged alone, the check works and this repository's suite is its first case.
2. **This suite within its limit** (about 110 lines outside the suites): the next section. Merged
   alone, it is only a faster suite.

## This repository's suite

Measured 2026-12-27 on a 10-processor Mac with no other suite running, every suite passing: the
default run of 84 suites takes 11.1 min at today's five at a time and 7.9 min at nine; the heavy
suites by name take 11.9 min.

- The default run holds 44 min of suite time, 14 suites carry 77% of it, and the longest take 4 to 5
  min each. In the 13 longest, about half of the time is waiting, not computing. `xreview` takes 12
  min by itself, mostly computing, in 70 sections: only a split helps it.
- `run`, the runner's own suite, takes 2 min and runs alone after all others.
- `space-agents`, the longest, has no `# test-slow` marker, so it starts late.

What changes, in this order, each step measured before the next:

1. **Run the longest suites in parts.** A suite marked `# test-parts: <n>` stays one file with one
   name, one set of tags and one `tests/subjects` file, so selecting it and the test audit do not
   change. The runner starts it n times side by side, each with its part number, and reports it as
   one suite: assertions added up, red when any part is red or asserts nothing. Sections go to the
   parts by their number, so none can be left out; started by itself, the suite runs whole.
   `run.test.sh` covers this. In `run`, only the cases that measure time stay alone.
2. **Shorten waits the test itself sets** (a stub that sleeps, a limit the test passes in), only
   where the case still fails when its subject is broken (done-when 6).
3. **Run more at a time**: from half the processors to all but one. If that is not enough, up to one
   and a half times the processors, because suites wait half of the time; three runs in a row must
   pass at the number chosen.
4. **Correct the `# test-slow` markers** and the times in `AGENTS.md`.

The four heavy suites together, run by name, also have to stay within 5 min. A `--changed` run that
selects all four holds half as much work again and may take 7 to 8 min; the check judges the median.

## Rejected

- **A failing CI check:** replayed on real pipelines it would have failed many runs for the load of
  the moment; the median of 20 stayed quiet.
- **A limit per repository at today's time plus a margin:** it notices a fast suite slowing down,
  but means a number per repository to maintain.
- **Measuring only CI:** it would not have seen the slowest local suite.
- **Timing test commands from the outside:** counts waiting for a permission or a lock as test time.
- **A scheduled job of its own:** needs a forge token stored in a new place.

## Risks

- **A week without a closed session on a Mac** measures nothing there: the cost of session close as
  the moment. If the hook itself breaks, nothing says so either; its suite covers the call, and
  after the merge this line reads both Macs' results itself.
- **A test runner changes its closing line.** The repository then shows up as not measured.
- **More suites at a time slows other work on the Mac.** The runner stays one per machine, and
  `RUN_JOBS` still sets another number.

## After the merge

Michael runs `chezmoi apply` on both Macs. Queue items that already exist for a slow repository get
the marker line before that, so the first pass does not repeat them. This line then reads the first
result on each Mac and opens increment 2.

## Decisions made without you

1. **Two more accepted gaps in what is measured** (2026-12-27, from the review of increment 1).
   - *What came up.* On GitLab the check sees that a manual job was started, but not that a failed
     job was run again by hand, so the hours in between count as waiting; on GitHub such a pipeline
     is left out. And a local run counts for the repository whose folder the session is in, so
     another repository's suite, started from there, counts for the wrong one.
   - *Options.* Read every earlier try of each job, and the command behind each run; or accept both.
   - *Taken.* Accept both. Either can raise a wrong item or hide a right one: an odd run can move
     the median, most easily with few runs or with times around the limit, and an odd local run with
     more tests can also change which runs count as full. The item's text does not show it. The cost
     is an item to look into on the forge or in the logs, or a slow suite noticed later; it blocks
     nothing.
   - *To reverse.* Ask GitLab for the retried jobs too and leave out a pipeline that has one; read
     the folder out of each test command.

2. **Increment 2 is larger than estimated and stays one piece** (2026-12-31, from the review before
   the merge).
   - *What came up.* The runner's change is 167 lines added and removed, 139 in `tests/run.sh` and 28
     in the new `tests/section.sh`, against an estimate of 110. A split is due from half over the
     estimate, 165.
   - *Options.* Give the number of suites at a time and the folder each suite starts in, about 15
     lines, an increment of their own; drop some of the runner's checks on a suite in parts; or keep
     one increment.
   - *Taken.* Keep one. The extra lines are those checks: they name the part that asserted nothing,
     contradicts its exit status or left out a section, and done-when 6 rests on them. A split would
     leave about 150 lines in one increment and need the reviews and the timed runs twice.
   - *To reverse.* Revert the pull request: it changes only tests and their documentation.
