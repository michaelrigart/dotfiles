# This suite within its limit: implementation plan (increment 2)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Completed; what differs from it is under "How it ended"

**Goal:** `./tests/run.sh`, and a run of the four heavy suites by name, each take at most 5 minutes
three times in a row, with every assertion kept.

**Architecture:** A suite marked `# test-parts: <n>` has n sections and is started n times side by
side; each start runs one of them and the runner reports them as one suite. Then more suites run at a
time. The suites themselves change only where a section begins and ends.

**Tech stack:** bash 3.2 or newer for the runner; the suites are bash and zsh.

**Spec:** `docs/superpowers/specs/2026-12-27-suite-time-budget-design.md`, increment 2 (section "This
repository's suite", done-when 5 and 6). Every rule not repeated here is there.

## Global constraints

- May touch: `tests/**`, `AGENTS.md`, the spec and this plan. Never a script a suite tests.
- About 110 lines of non-test code: `tests/run.sh`, `tests/section.sh` and their documentation.
- No assertion removed or weakened. The assertions of the parts add up to at least the count before.
- The closing lines of the runner keep their form (`time-budget` reads them), one name per suite.
- This repository is public: no other repository's name, host or figure in a commit, record or PR.
- `AGENTS.md` stays within 220 lines and 17,200 bytes; it is at 220 and 17,012 now.

## What was measured

2026-12-30, 5 suites at a time, main at e91fbb05, every suite passing, while another project's job used
about 8 of the 10 processors for part of the time (load 12 to 21), so these times are too long but
their proportions hold. The default run took 814 s (85 suites, 57 min of suite time, 31 min of
computing), the heavy suites by name 834 s (12 suites, 32 min, 25 min of computing).

| Suite | Time | Computing | Parts |
|---|---|---|---|
| `xreview` (heavy) | 832 s | 80% | 8 |
| `xreview-guard` | 337 s | 73% | 4 |
| `space-agents` | 329 s | 25% | 4 |
| `weekly-research` | 314 s | 45% | 4 |
| `little-snitch-rules` | 272 s | 27% | 3 |
| `wt-functions` (heavy) | 248 s | 78% | 3 |
| `provision` | 232 s | 48% | 3 |
| `git-forge-guard` (heavy) | 216 s | 80% | 3 |
| `run` | 180 s | 40% | 3, the last alone |
| `forge-protection`, `herdr-app`, `test-audit` (heavy), `codex-daemon`, `xreview-ledger` | 121 to 139 s | | not split |

After the split no part should take over about 110 s in these conditions, which is below the longest
suite that stays whole. The number of parts is the starting point; Task 3 corrects it by measurement.

## Decisions this plan takes

- **The timing cases of `run` are its last part, which runs alone.** The spec says `run` runs alone
  after all others and that only its cases that measure time stay so. In fact it carries no
  `# test-serial` line and runs beside the others, timing cases included. With more suites at a time
  that is no longer safe, so those cases (the closing lines, with bounds of a few seconds) become the
  last section, and `# test-parts: <n> last-alone` starts the last part after the parallel suites, as a
  serial suite is.
- **One section for each part.** Part k runs section k, and the marker's number is the number of
  sections, cut where the profile puts equal time. Not one per heading: every boundary is a place where
  a later case could have leaned on an earlier one, so each has to be checked, and few is safer. Helpers
  that a later section needs stay outside the sections, where every part runs them.
- **A part is never trusted to have run its section.** Every part ends by printing how many sections it
  counted. A part without that line, or with another number than the marker's, makes the suite `????`:
  a section that no part runs, and a part that has none, cannot go unseen. A section that stops before
  its end (bash and zsh give up a whole `if` on some errors) fails the part.
- **The time of a split suite is that of its longest part,** in the closing line and in its
  `# test-slow` marker: that is what the run waits for.
- **A serial suite, or one gated on something other than `heavy`, runs whole** even with the marker.

## Review focus

1. A section left out by every part, or run by two (Task 1, the count and the once-each cases).
2. A case that passes in its part only because what it checks was never set up there (Task 2, step 3:
   what a section starts from, alone and in a whole run).
3. Two parts of one suite sharing a fixed path, port or lock (Task 2, step 1).
4. A part that fails, dies or asserts nothing while another is green (Task 1).
5. `RUN_PART` reaching a suite that is not split, or a runner nested in a suite (Task 1).

---

### Task 1: The runner starts a suite in parts

**Depends on:** none

**Files:** create `tests/section.sh`; modify `tests/run.sh`, `tests/run.test.sh`, `tests/AGENTS.md`,
`tests/subjects/run.tsv`.

**Interfaces — produces**, for Task 2:

```sh
# tests/section.sh, sourced by bash and zsh suites; RUN_PART comes from the runner.
SECTION_COUNT=0 SECTION_OPEN=0
section_closed() {
  [ "$SECTION_OPEN" = 0 ] || { echo "  FAIL: section $SECTION_COUNT stopped before its end"; exit 1; }
}
section() { # 0 when this part runs the section that starts here
  section_closed
  SECTION_COUNT=$((SECTION_COUNT + 1))
  [ "${RUN_PART:-$SECTION_COUNT}" = "$SECTION_COUNT" ] || return 1
  SECTION_OPEN=1
}
section_end() { SECTION_OPEN=0; }
sections_done() { section_closed; echo "sections: $SECTION_COUNT"; }
```

A suite uses it as `if section; then … section_end; fi`, never nested, and calls `sections_done` once
after its last section. Started by itself it has no `RUN_PART`, so every section runs.

**What the runner does:**

- `--run-one` takes `<suite>` or `<suite>:<k>`. For the second it exports `RUN_PART=k`; for the first
  it unsets it, so an outer part never reaches an inner suite. Its output, exit status and time go to
  files named after the whole key.
- Selection: a suite with `# test-parts: <n>` (n from 2 to 99) that is not serial and not gated on
  anything but `heavy` puts n keys in the list its `# test-slow` marker chooses, each with the
  marker's seconds. With ` last-alone` behind the number the last key goes to the serial suites
  instead. Any other value of the marker counts as 1. The keys go in
  `$RUN_SH_WORK/<suite>.keys`, which the report reads, so both agree even when a suite file changes
  during the run.
- Report: the outputs of the parts joined in order, counted and printed as one suite. The exit status
  is the first that is not 0. The suite is `????` with the part named (`part 2 of 3: …`) when any part
  asserted nothing, contradicts its exit status, left no result, or ended well without having counted
  n sections; the failures of the other parts are still printed under it. When no part asserted
  anything, the row is today's "no assertions" with each different line once.
- Closing lines: unchanged in form, one entry per suite, the time of its longest part.

- [x] **Step 1: Write the cases in `run.test.sh`, failing.** Fixture suites of their own directory and
  runner, as `closing` has:
  1. three sections in three parts: each section leaves its mark exactly once, the code outside them
     runs three times, one `ok` row with the sum, `1 suites run`;
  2. with `RUN_JOBS=3` the parts overlap (markers, as `slowa` and `slowb` do), with `RUN_JOBS=1` they
     do not, and both print the same report;
  3. one part fails: `FAIL`, its line shown, exit 1; two parts fail: both lines shown;
  4. a part that runs its section and counts right but asserts nothing; more parts than sections, the
     last part passing assertions that stand outside the sections; more sections than parts: each
     `????`, naming the part;
  5. a part that exits 0 before `sections_done`; one that exits 1 without a FAIL line; one that ends
     well, with assertions, but meets one `section` call more because the call stands under a
     condition: each `????`, naming the part, and a FAIL line of another part still shown. Each of
     the runner's checks is taken out once, in a copy, to see its own case fail;
  6. every part stopped by its guard (exit 2): one `????` row, the guard's line printed once;
  7. a section without `section_end`: the suite fails, naming the section, in its part and by itself;
  8. started by itself, the suite runs all sections; so does a serial one with the marker, once, and a
     live-gated one under `--all`;
  9. `RUN_PART=2` in the runner's environment does not reach an unmarked suite;
  10. the closing line names the suite once with its longest part's time (among the timing cases);
  11. the order: a split suite with `# test-slow  # 50 s` starts all its parts before a `10 s` suite;
  12. `0`, `1`, `x` and `100` as the marker's value: whole, once;
  13. the same fixture sourced by zsh;
  14. `last-alone`: the last part starts after every parallel suite has ended, overlaps nothing, and
      the suite is still one row.
- [x] **Step 2: Run `./tests/run.test.sh`** in the foreground; expected: these cases fail, the rest pass.
- [x] **Step 3: Implement** in `run.sh` and `section.sh`, with the header text of `run.sh` and a
  section "A suite in parts" in `tests/AGENTS.md` (when to split, the three calls, what may stand
  outside a section, how to check a new boundary). `subjects/run.tsv` gains `tests/section.sh`, role `own`.
- [x] **Step 4: Run `./tests/run.test.sh` and `./tests/time-budget.test.sh`**; expected: all pass.
- [x] **Step 5: Commit.**

### Task 2: The nine longest suites run in parts

**Depends on:** Task 1

**Files:** modify the nine suites of the table and their `tests/subjects/<suite>.tsv` (a row for
`tests/section.sh`, role `guard`: each now loads it, and its absence is exit 2).

For each suite, one commit:

- [x] **Step 1: Read it for what two copies would share:** fixed paths outside its `mktemp` folder,
  ports, locks, process names it counts or kills. Where there is one, make it the suite's own.
- [x] **Step 2: Cut it** at the headings where the profile puts equal time. Add the marker, the file
  in the suite's missing-file guard, the line that sources it, and the calls. Bodies are not
  re-indented. A helper or fixture used by a later section moves in front of the first section that
  needs it, or stays between two sections. A check over everything the suite did (`little-snitch-rules`
  "no rule text in any message" and "nothing left running", `weekly-research` K, `forge-protection`
  style "no write") stays outside the sections, so each part checks what it did itself.
- [x] **Step 3: Compare what each section starts from and does,** alone and in a whole run.
  `RUN_PART=<k>` runs section k alone; the hooks and traces for this are temporary and not committed.
  1. *What it starts from:* at its first line, the files under the suite's temporary folder (path, kind,
     mode, checksum), the shell's variables and functions, and the working directory. What differs was
     handed over by an earlier section. For each difference: the section does not use it (read, with
     the subject's own use of that path in mind), or it is made outside the sections, or the boundary
     moves. A seeded file whose removal is checked shows up here, which a trace cannot show.
  2. *What it does:* the traced commands and values (`-x`), once temporary paths, process ids and times
     are made equal.
  3. *Checks that something is absent, unchanged or not called,* in a section with a difference in 1
     that it could rest on: seen failing with the subject broken in a copy, running that section alone.
- [x] **Step 4: Compare the assertions:** the labels printed by the parts, taken together, hold every
  label of the whole run before the change, each at least as often. Write down before and after.
- [x] **Step 5: Run the suite** through the runner and by itself; both pass.

### Task 3: Measure, then the number at a time

**Depends on:** Task 2

Every measurement is of both runs, the default one and the heavy suites by name, with the load before
and after written down.

- [x] **Step 1: Measure** at 5 at a time. Cut a suite again, by Task 2's steps, where one part is longer
  than the longest whole suite, and measure again when that changed something.
- [x] **Step 2: Shorten waits the tests set,** only when Step 1 shows a suite whose waiting holds up
  the run, and only where the test chooses the time (a stub that sleeps, a limit it passes in). Each
  such case is seen failing once with its subject broken, in a copy, and listed for the PR. Measure
  again at 5 at a time.
- [x] **Step 3: Try more at a time:** processors − 1, then 12, then 15 (one and a half times). Take the
  lowest number at which both runs stay within 5 minutes, and set `run.sh`'s default to that rule.
  Its header and `--help` say it. A suite that fails only at the higher number gets its cause fixed in
  the test (a fixed wait where it should wait for a sign), never a longer limit that hides it, or the
  number goes down.
- [x] **Step 4: `# test-slow` markers:** every suite that takes 20 s or more, or that is split, carries
  one with the time and date measured at that number; the others lose theirs. (60 s when this plan was
  approved: at 15 at a time the run ends on unmarked suites of 20 to 60 s that started last.)
- [x] **Step 5: Commit** each change on its own.

### Task 4: Documents and the deciding runs

**Depends on:** Task 3

- [x] **Step 1: `AGENTS.md`:** the `heavy` row's times and the "at least 15 min" of `--all`, within its
  size limit; `./tests/run.sh agent-instructions` passes.
- [x] **Step 2: `./tests/run.sh --changed`** on the final code: every suite passes; its time is noted.
- [x] **Step 3: The deciding runs:** three in a row of the default run and three in a row of the heavy
  suites by name, on the code that goes to review, with no other suite running: each within 300 s,
  every suite passing. Any later change to the runner, a marker, a number of parts or a suite's waits
  makes them again.
- [x] **Step 4: Records:** this plan `Completed`, the spec's Status, after the reviews.

If 5 minutes is not reached with every check kept, the limit stays as it is: the PR says done-when 5 is
not met and what is left, and a queue item asks Michael (the mandate, decision 3).

## After the tasks

Cold review of the whole branch by `sp-architect`, then Codex's pre-merge review against
`origin/main...feat/suite-time-budget-2`. The PR lists the assertion count of each changed suite before
and after, each case whose wait changed with how it was seen failing, and the six deciding runs with
their load.

## How it ended

At 15 at a time, on a Mac with 10 processors of which other programs used about 3, the default run
took 286 to 288 s and the heavy suites by name 246 to 247 s, three runs of each in a row on
2026-12-31. A `--changed` run that selected all four heavy suites took 468 s, within the 7 to 8 min
the spec expects of it. The deciding runs on the final code, with their load, are in the pull request.

What differs from the tasks above:

- **189 lines of non-test code instead of about 110** (167 before the last reviews); the
  spec's second decision says why it is not split.
- **15 at a time, the highest number the spec allows.** At 12 the default run took 303 s.
- **`run` has four parts and `little-snitch-rules` four, the last one alone.** Its case with 487,000
  rules needs 12 s of the 30 it has, and beside other suites it took 31.
- **`claude-settings` is a tenth suite in parts** (two), so that `agent-skills`, which checks how it
  ends when `chezmoi managed` fails, starts only the part that asks `chezmoi`.
- **Every suite starts in an empty folder outside the checkout.** macOS's bash writes the files of its
  here-documents in the current folder when the sandbox closes `/tmp`; `chezmoi` walks the whole
  checkout and stopped when one vanished under it. More suites at a time showed it more often.
- **Work done twice is gone** from `xreview-guard` (the same question to the guard for each phrase in
  its answer), `xreview-packet` (20,000 object files for one commit), `write-boundary-probe` (two runs
  with the same arguments) and `provisioning` (13,000 greps). Before the first three, the default run
  with the last part above took 302 s.

**After main moved on, 2027-01-02.** The rebase brought 104 more assertions in `weekly-research` and a
new suite, `vault-stale`, of 22 s. The default run was then over the limit again: 322 and 324 s, where
the branch before the rebase took 297 s on the same evening. What changed for that:

- **`weekly-research` has five parts.** Main's new section J2 is the third. A folder that J made and N
  now uses too is made outside the sections.
- **Every suite of 10 s or more carries the `test-slow` marker,** no longer only those of 20 s: the run
  ended on suites of 10 to 18 s that had started last.
- **`space-agents` cuts the script's own pauses short,** with a stand-in `sleep` on the `PATH` where its
  other stand-ins already are. Its four parts take 110 s together instead of 303 s. What changes between
  two looks does so at the stub's Nth call, never with time. Six broken copies of the script failed the
  same cases before and after.
- **`time-budget`'s stub keeps its compiled modules.** The system Python keeps none under `-I`, so each
  of several hundred calls compiled them again: 48 s of computing instead of 73 s.
- **A suite's name has only letters, digits, `_` and `-`.** The runner names a part `<suite>:<k>`, one
  a line, so a colon or a newline in a name would have started another suite, past its requirements, or
  read another suite's result; with a dot, two suites' work files could have the same name. The runner now refuses any other name, exit 2.
- **`claude-settings` reads the log of its 1Password stand-in after the last section.** The section that
  asks chezmoi had moved behind that check, so an unexpected call there went unseen.
- **`TMPDIR` must lie outside the checkout.** The suites' folders go there, and inside it they brought back
  the files that vanish under chezmoi. The runner makes its folder, looks where that really is, and
  refuses one inside the checkout, exit 2. Two checks of the path itself had each let another spelling
  through. With a relative `TMPDIR` no suite could start; the folder's real path cures that too.
- **A part whose exit status was not written counts as dead.** A full disk leaves that file empty, and the
  next part's 0 then hid it.
- **Each of 27 changes to the runner was broken once in a copy.** `run` missed four: a heavy suite in
  parts, the order of a marked suite's parts, ten parts or more, and the reason of an inconclusive part,
  which was also printed twice. It now notices them all, but for a count that the runner never reads.

Main moved on once more, with the `gh signoff` change; that rebase had no conflict, and `provision`,
`provisioning` and `claude-settings` give the same assertions as main's own versions.
