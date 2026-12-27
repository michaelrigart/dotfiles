# The time check: implementation plan (increment 1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Completed: executed on branch `chore/suite-time-budget` on 2026-12-27. Do not run it
again. Added during execution, after review: a forge read that fails is tried once more after the
logs are read, a pass that takes over an hour ends as failed, no single log record can stop a pass,
compressed logs are unpacked one by one and not 200 a call (12 s more, and a damaged one is left out
whole), and a time once listed as not measured stays listed until it is measured. Size at the end:
734 changed lines of non-test code, the runner's and the hook's included, against the 490 estimated;
at more than 735 it would have been split.

**Goal:** A script that compares every pipeline, job and local suite with its time limit when a
session closes, and puts an item in the queue for what is over.

**Architecture:** One Python file, `time-budget`. Without an argument it measures and prints; with
`weekly` it does that at most once in three days, keeps a small state file and writes queue notes.
The session-close hook starts it. The dotfiles runner prints its own time so its suite is readable.

**Tech stack:** Python 3.9 (`/usr/bin/python3 -I`, standard library only), `gh api`, `glab api`, bash
test suites.

**Spec:** `docs/superpowers/specs/2026-12-27-suite-time-budget-design.md` (increment 1). Every rule
not repeated here is there.

## Global constraints

- Nothing newer than Python 3.9 and no dependency. About 490 lines of non-test code in all.
- Limits line: ``- **Time limits:** pipeline 10 min, job 10 min, local 5 min (`time-budget`)``; an
  exception: `**Time limits:** local 8 min — <reason>`.
- Median of the newest 20; at least 5; full run ≥ 90% of the third-largest count (30 days, else 90);
  jobs and logs 90 days; in use = 5 session days or 5 merge-request pipelines in 60 days; due after 3
  days, a failed pass again after 1 day, an item after 14 days without a good one; 28 days of
  silence after an item closes.
- Forge calls: `gh api --hostname github.com` and `glab api --hostname gitlab.com`, GET with fixed
  paths and one fixed GraphQL query, 30 seconds each, no shell, from `/`. No git, and nothing run in
  a checkout.
- Names from outside: only `A-Za-z0-9._:/ -`, at most 60 characters. No command or output text is
  kept, printed or written.
- This repository is public: fixtures use `Org/repo` and `otherbox`.

## Decisions this plan takes

- **GitHub pipeline:** the `pull_request` workflow runs of one commit created within 60 seconds of
  each other. It succeeded when all are completed and each is `success`, `skipped` or `neutral`, with
  at least one `success`. A run with `run_attempt` above 1 was started again by hand, so its pipeline
  is left out. A GitHub job is named `<workflow>/<job>`; its wait is `started_at` − `created_at`.
- **GitLab:** everything comes from the one GraphQL query, 20 pipelines a page. A job's wait is
  `queuedDuration`.
  A manual job counts as started by hand when `manualJob` is true and `startedAt` is set, whatever
  its status; one nobody started changes nothing.
- **How far back:** a forge is read, newest first, until it is past 90 days and holds 20 usable
  pipelines, or ends. There is no other cap. GitHub gives at most 1000 runs for one query, so the
  next request asks for `created=<=<the oldest seen>` and drops the ids it already has. When the
  oldest seen is the time it just asked for, it asks for the next `page` of that same query instead;
  a page after the first that brings nothing new ends the reading. It reads the jobs of every run
  of the last 90 days and of the older usable pipelines among the newest 20.
- **More than 100 jobs** in one pipeline: GitHub's jobs are read page by page; on GitLab the same
  query is asked again for the same pipelines with a cursor for the jobs (`$j`), and the pipeline is
  found by its `iid`. The largest seen today has 19.
- **The exception** is read from the forge's default branch (`contents/AGENTS.md`; `files/AGENTS.md`
  with `ref=HEAD`). A 404 for it means no exception. Any other failure is a failed read of that
  repository: its local time is printed with `limit unknown` and raises nothing in that pass. A
  repository without a forge the script reads has the general limits.
- **Session logs** are Claude Code's (`~/.claude/projects`), where each record has its `cwd`, and
  Codex's (`~/.codex/sessions` and `archived_sessions`), where a record belongs to the last `cwd` a
  record before it in the file gave. Most of Codex's are compressed (`.jsonl.zst`): they are read
  through `zstd -dcq --`, 200 files a call, each file starting with its own `session_meta`. `zstd` is
  in the Brewfile; without it the pass fails and says so. A session day is a date on which any record belongs to a folder
  of that repository, with or without test output; days need no JSON parsing.
- **The same run:** the log shows which sighting was the run itself. When the tool call that printed a
  result took at least as long as the run says it took, it is an execution, and each execution
  counts, equal figures or not. Any other sighting is one read back from a file: it counts only when
  the same repository and form has not shown these figures before. All sightings of all logs are
  collected first and put in order of time, so the order in which the files are read changes nothing. The dotfiles runner prints the
  time of day it ended, which is one of its figures, because it prints whole seconds.
- **The test count** of the dotfiles runner is its number of assertions, not of suites.
- **A forge that is down** is not a repository that cannot be read: when a read fails, `api user` is
  asked once per forge. If that fails too, the pass fails (tried again a day later) and no
  repository is listed.
- **cargo** prints one line per test binary: the lines after one build's `Finished` line, or of an
  output without one, are added up into one run.
- **Two overrides for the tests:** `TIME_BUDGET_NOW` (epoch seconds) and `TIME_BUDGET_TIMEOUT`
  (seconds per call); `QUEUE_DIR` as in `queue-merge`.

## Review focus

1. The Mac is offline when the session closes: no note says that every repository is unmeasured; the
   pass is tried again a day later (Task 3, case "both forges down").
2. A log line from a worktree that is gone, or from `repo-tools` beside `repo`: it counts for the
   repository it belongs to, the longest name first (Task 2, "whose run it is").
3. A test runner that prints in colour: escape codes do not hide the run (Task 2, "in colour").
4. The queue folder is missing (iCloud signed out): the pass fails and says so, and does not count as
   done (Task 3, "no queue folder").
5. A state file that is empty or broken: the pass runs as if it were the first, and open items still
   prevent a second one (Task 3, "broken state").

---

### Task 1: The runner prints its time

**Depends on:** none

**Files:** modify `tests/run.sh` (help text, `--run-one`, closing lines), `tests/run.test.sh`

**Interfaces — produces** the closing lines Task 2 reads, on every run that ran a suite, the second
only when all passed:

```
slowest: <suite> <n> s, <suite> <n> s, <suite> <n> s
all <n> suites passed (<n> assertions) in <n> s, ended <HH:MM:SS>
```

The end tells two runs of the same length apart when they are read back. Whole seconds; the total starts when the runner has the lock; up to three suites, longest first,
ties by name.

- [ ] **Step 1: Failing cases in `tests/run.test.sh`**, on fake suites `zz-a` (sleeps 2 s), `zz-b`
  (1 s), `zz-c` and `zz-d` (0 s) in a directory of their own:
  - the closing lines match `^slowest: zz-a [2-9] s, zz-b [1-9] s, zz-c [0-9] s$` and
    `^all 4 suites passed \(4 assertions\) in [2-9] s, ended [0-2][0-9]:[0-5][0-9]:[0-5][0-9]$`;
  - with a failing suite the `slowest:` line is there and no line starts with `all `;
  - a run that waited 3 s for the lock and ran `zz-d` alone reports under 3 s;
  - no suite matched: no `slowest:` line.
  - The two existing exact comparisons (parallel against `RUN_JOBS=1`, and "without --changed the
    report is exactly today's") pass their output through one helper that replaces the seconds and
    the end by `N` and the suites named in `slowest:` by `S`; the second one's expected text gains the new lines.
- [ ] **Step 2:** `./tests/run.test.sh` — the new cases FAIL, nothing else changes.
- [ ] **Step 3: Implement.** `--run-one` writes the suite's seconds to `$RUN_SH_WORK/<name>.secs`; the
  total is bash's `SECONDS` in the runner that holds the lock. Two help lines say what is printed and
  that `time-budget` reads it.
- [ ] **Step 4:** `./tests/run.test.sh` and `./tests/agent-instructions.test.sh` pass (the second pins
  help lines).
- [ ] **Step 5: Commit** "Print how long a test run took and its slowest suites".

### Task 2: `time-budget` measures and prints

**Depends on:** Task 1 (its closing lines)

**Files:** create `dot_local/bin/executable_time-budget`, `tests/time-budget.test.sh`,
`tests/subjects/time-budget.tsv` (the script `py own,guard`; `tests/run.sh` `bash guard`;
`.chezmoitemplates/agents/global.md` `prose guard`); modify `.chezmoitemplates/agents/global.md` (the
limits line, after "Iterate on focused tests"; the file has room for exactly one line)

**Interfaces — produces** (Task 3 uses these):

```python
class Failed(Exception)            # the pass cannot be done; str() is the reason
def limits(text, own) -> dict      # {"pipeline": 10, "job": 10, "local": 5}; own=True: an exception,
                                   # any of the three, plus {"flaw": "<reason>"} when it does not count
def measure(now) -> (list[Result], list[str])   # the results by name, the forges that are down
class Result:                      # name, machine, used: bool
    over: list[tuple[str, str]]    # (marker, sentence) for each time over its known limit
    lost: list[tuple[str, str]]    # (kind, reason): kind is pipeline | local | exception | use
    lines: list[str]               # what `time-budget` prints for it
def clean(name) -> str             # the allowed characters, at most 60
```

Markers: `time-budget: <name> pipeline`, `time-budget: <name> job <clean name> <first 8 of the
sha256 of the full name>`, `time-budget: <name> local <form>`, form one of `minitest`, `pytest`,
`swift`, `cargo`, `node`, `run.sh`.

- [ ] **Step 1: The failing suite.** A temporary `HOME` with `GLOBAL.md`, `config.json`, checkouts
  whose `.git/config` names a remote, and session logs; `gh` and `glab` stubs on `PATH` that log
  their arguments and answer from files; `TIME_BUDGET_NOW` fixed. It exits 2 when a guarded file is
  missing. Cases, each on the printed line of one repository (`line <repo> <kind>`):
  - **the exception's source,** on both forges: the checkout's `AGENTS.md` says local 30 min and the
    default branch has none → 5 min applies; the other way round → the forge's applies; a 404 → no
    exception; exit 1 without a 404 → `failed read`, and a local time over 5 min prints `limit
    unknown` and is not in `over`.
  - **limits:** the real line of `global.md` gives 10, 10, 5; no line in `GLOBAL.md` → exit 1 and the
    reason; exception `local 8 min — slow browser` moves only local; the same without a reason →
    not used and `exception without a reason`; `local eight min — x` → `exception cannot be read`.
  - **pipelines (GitLab):** 20 at 9.9 min within, at 10.1 min `OVER`; nineteen at 5 min and one at 300
    within; 0 → `no merge-request pipeline`, 4 → `too few runs (4)`, 5 → a time and `5 runs`; the
    newest 20 at 9 min and 21 older ones at 30 → 9.0 min of `20 runs`; 25 failed ones on top of 20
    good ones, over three pages → still 20; created 20 min before its only 1-min job → pipeline 20 min
    `OVER`, job 1.0 min; the same with a job queued for 70 min; one pipeline with a hand-started job
    that has status SUCCESS is left out and counted; one with a manual job nobody started is not;
    a pipeline with a second page of jobs, the last of them started by hand → left out; 20 of 23 with one → `jobs started by hand in nearly all`; the newest
    20 are 200 days old → still measured.
  - **pipelines (GitHub):** two workflows on one commit make one pipeline from the first creation to
    the last job; a `run_attempt` of 2 is left out; one workflow failed → not a success; a second page is asked with the oldest
    creation time and its repeated run counts once; 150 runs created in the same second, then older
    ones → all are read; a forge that repeats one full page for ever → the reading ends; a run with
    101 jobs → its last job counts.
  - **jobs:** one at 10.1 min `OVER` in a pipeline within its limit; a job in 1 of 30 pipelines →
    printed under `too few runs`, not over; five successes in five failed pipelines are
    measured; those older than 90 days are not, though their pipelines are; 21 older slow runs
    behind 20 fast ones change nothing; the slowest job is the one named; two 70-character names that differ in
    the last character give two markers.
  - **repositories:** home by its own entry, by its folder's entry, by the default; one that lives on
    `otherbox` is absent; the dotfiles only when the default machine is this one; a `wt` sibling is
    not a repository of its own; a broken or missing `config.json` → exit 1 with the reason; a remote
    of another forge, none, or with a space, `..` or `;` in it → no forge call for it.
  - **local, one case for each form** with a real closing text (for `run.sh` made by running a copy
    of the real runner on a fake suite): seconds and count are read; failed (`1 failed, 122 passed`,
    `2 failures`, cargo `FAILED`, node `fail 1`) are not; cargo's three lines add up.
  - **full runs:** counts 100×5 and 40×9 → judged on the five; only partial ones, two in all → `no
    full run seen`; two in the last 30 days and ten before → judged on all; 91% counts, 89% does not;
    a pytest run of 301.25 s by a call that took 302 s, then read back twice by quick calls, one on
    the next day → one run, also when the log with the reading comes first in the folder; five calls of over 301 s whose results are 301.25, 301.25, 302.11, 303.12
    and 304.13 → five; a result only ever read back, three times → one; two results of the dotfiles
    runner of 301 s read back with another end → two; five runs of 84 suites with 6000 assertions
    beside five of 80 suites with 3000 → judged on the first five;
    five slow pytest runs of 100 tests beside five fast minitest runs of 3000 → both measured, only
    `local pytest` over; with a line number before it (read back from a file) it
    counts; quoted inside a sentence it does not; in an assistant's text it does not; in colour it
    does.
  - **whose run it is:** from a removed `repo-branch`; from `repo-tools` beside `repo`; from a
    subfolder; from outside every repository.
  - **Codex's logs:** a full run in a `function_call_output`, its folder from the `session_meta` or a
    later `turn_context` record, is measured, from a plain and from a compressed log, also when 201 compressed ones are there and a `zstd` wrapper refuses more than 200 files a call; five days of
    Codex sessions alone make a repository in use; compressed logs and no `zstd` → exit 1 and the
    reason.
  - **in use:** 5 session days without any test output, 4 days, 5 failed pipelines in 60 days; 5 days on an unknown forge →
    `lost`; 1 day there → `use unknown`; quiet → printed `quiet`, nothing lost.
  - **attack:** a job name with markup, a newline, `[[link]]` and an escape code prints only allowed
    characters; `TOKEN=s3cret` in the command and output around a run is nowhere in what is printed;
    the stubs' log holds only the fixed paths.
  - **forges:** one repository's read fails, hangs (`TIME_BUDGET_TIMEOUT=1`) or answers `[]`, `{}`,
    `null` or HTML → `failed read` for it and the others are measured; `api user` failing too →
    `<forge> cannot be read`, exit 1.
- [ ] **Step 2:** `./tests/time-budget.test.sh` exits 2 (missing script).
- [ ] **Step 3: Implement** in this order, running the suite after each: `limits`, repositories, the
  log reader, the two forges, `measure`, the printed form:

```
Limits: pipeline 10 min, job 10 min, local 5 min; the median of the newest 20 runs
Org/repo
  pipeline  12.6 min OVER (20 runs; runs longest: test 9.1 min; waits longest: e2e 2.0 min; 3 left out, started by hand)
  job       9.1 min (test, 20 runs)
  local     14.5 min OVER (minitest, 20 full runs of 3120 tests)
Org/other (quiet)
  pipeline  no merge-request pipeline
  ...
```

  Every job over its limit gets a `job` line, else the slowest one with enough runs; one more line
  names the jobs with fewer than five runs and how many each has (`too few runs: nightly 1`). Closing texts
  match from the start of a line, after an optional line number (`12:`, `12<tab>`) and pytest's `=`
  rule or Swift's and node's symbol; escape codes are removed first. Repositories are read eight at a
  time beside the logs; a line of a log is parsed as JSON only when it holds a closing text and a
  tool result.
- [ ] **Step 4:** the suite passes; `./tests/agent-instructions.test.sh` passes with the new line.
- [ ] **Step 5: Run it for real** in the sandbox: `python3 -I dot_local/bin/executable_time-budget`
  with a scratch `HOME` whose `GLOBAL.md` is the rendered new one and whose other paths link to the
  real ones. Compare with the figures of the finding note; it takes under two minutes.
- [ ] **Step 6: Commit** "Measure pipelines, jobs and local suites against their time limits".

### Task 3: `time-budget weekly` writes the queue items

**Depends on:** Task 2

**Files:** modify `dot_local/bin/executable_time-budget`, `tests/time-budget.test.sh`

**Interfaces — consumes** `measure`, `Result`, `Failed`, `clean`. **Produces** the command Task 4's
hook starts: silent when not due, else one line on stderr; exit 0, or 1 for a failed pass; the
printed result in `~/.local/state/time-budget/last.txt`; the state in `state.json` beside it:

```python
{"good": 0, "tried": 0, "first": 0,   # epoch seconds
 "told": False,                       # the item about failing was written since the last good pass
 "items": {"<marker>": 0},            # 0 while a note with it is open, else when it was first seen closed
 "lost": ["<name> <kind>"]}           # what the last "not measured" items listed
```

- [ ] **Step 1: Failing cases:**
  - **an item:** pipeline and local over → one note `<date> Time limit <Org-repo>.md` with `State:
    todo`, `Owner: michael`, `Kind: fix`, `Priority: 2`, the machine (`none` for `dotfiles`), both
    marker lines, and as `Next` to open a line for it or raise the limit in its `AGENTS.md` with the
    reason. The pipeline's sentence holds the time, the limit, the job that runs longest and another
    one that waits longest; the runner's holds its slowest suites; the minitest one its form, test
    count and that it prints no times per test. Nothing over → no note; `last.txt` is what `time-budget` prints.
  - **no repeats:** a second pass 3 days later writes nothing; with the note `doing`, nothing; `done` →
    nothing on the pass that sees it; from a copy of the state after that pass, nothing 27 days
    later, and from another copy a new note 28 days later; the note deleted
    counts as closed; another job of that repository meanwhile gets its own note, which names only
    that job; a marker in a hand-written note (`- time-budget: …`, or in backticks) counts.
  - **a note with that name exists:** it is unchanged and the new one ends in ` (2).md`.
  - **not measured:** one note for the Mac, `<date> Not measured on <machine>.md`, `Priority: 3`, with
    each repository and reason, a flawed exception among them; the same list again → none; one more →
    a new note; one measured and lost again → a new note.
  - **when:** 2 days 23 hours after a good pass nothing runs (no forge call, no output); at 3 days it
    does; a failed pass is not tried again after 23 hours and is after 24.
  - **failing:** no limits line, both forges down, no queue folder, a queue folder it cannot write →
    exit 1, one line with the reason, no item, not `good`; the first pass that fails 14 days or more
    after the last good one (or after the first try) writes one item `<date> Time check fails on
    <machine>.md` with the reason; the next failing one none; after a good pass it starts again.
  - **state:** broken, empty and missing `state.json`; directory mode 700, file 600; two passes at
    once → the second returns at once, exit 0, and one note exists.
  - **attack:** a job named `x\n---\nState: done` and `[[link]]` leaves the frontmatter as written and
    only allowed characters in the body; the secret of Task 2 is in no note, state or `last.txt`.
- [ ] **Step 2:** the new cases FAIL with the usage line.
- [ ] **Step 3: Implement.** Notes are created with `O_CREAT|O_EXCL`, never opened for writing
  otherwise; the state goes through a temporary file and `os.replace`; the lock is `flock` without
  waiting. Notes first, state after. `tried` is saved before measuring. Body of an item: `## Why`
  (the sentences), `## Done when`, `## Links` (how to see the current times), the marker lines last.
- [ ] **Step 4:** the suite passes.
- [ ] **Step 5: Commit** "Put what is over its time limit in the queue".

### Task 4: The session-close hook starts it

**Depends on:** Task 3

**Files:** modify `dot_claude/hooks/executable_session-close.sh`, `tests/session-close.test.sh`

- [ ] **Step 1: Failing cases:** with a second stub `time-budget` beside `queue-merge`: it runs as
  `weekly` from `/`, after `queue-merge close` has ended; with a `time-budget` that takes 2 s the hook
  returns in under a second; without the file the hook is silent and `queue-merge close` still ran; it
  runs when `queue-merge` fails; a headless session starts neither.
- [ ] **Step 2:** `./tests/session-close.test.sh` — the new cases FAIL.
- [ ] **Step 3: Implement:** `"$HOME/.local/bin/time-budget" weekly` as the last command of the
  background group, after the log is cut; the header says so.
- [ ] **Step 4:** `./tests/run.sh session-close hook-path claude-settings time-budget` passes.
- [ ] **Step 5:** `command chezmoi --source <checkout> apply --dry-run --verbose` with exactly these
  targets, never the whole home (the diff of `settings.json` can show tokens):
  `~/.local/bin/time-budget`, `~/.claude/hooks/session-close.sh`, `~/.config/agents/GLOBAL.md`,
  `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`. It shows the script (755), the hook and the limits line.
- [ ] **Step 6: Commit** "Check the time limits when a session closes".

## After the tasks

`change-facts main...HEAD`, the full run `./tests/run.sh --changed`, the whole-branch review and
Codex's pre-merge review. Before the PR: marker lines on the open item of the slow repository, and an
item with its marker for this repository's suite (increment 2).
