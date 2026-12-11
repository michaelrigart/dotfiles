# Plan: weekly research on hercules

**Spec:** `docs/superpowers/specs/2026-12-11-weekly-research-hercules-design.md` (one increment),
signed at `d2b57b2`.
**Checkout:** `~/.local/share/chezmoi-feat-weekly-research-hercules`, branch
`feat/weekly-research-hercules`.
**Status:** Complete: both tasks are on the branch; do not run it again.

The line's own session does both tasks (small, one script). Each is test first: the new cases fail
on the code before the change and pass after. Focused runs only
(`./tests/run.sh weekly-research weekly-research-schedule`, plus the suites a task names); the full
`./tests/run.sh --changed` runs after Task 2 and again in Finish. Read `tests/AGENTS.md` first; suites are
executed, never prefixed. bash 3.2; match the surrounding comments' density.

**Safety constraints, both tasks:** nothing from the model, a web page or another program's error
output reaches a Queue item; no existing vault note is overwritten or unlinked; the sandbox
profile, the proxy, the prompt and the init check stay as they are.

## Review focus

Each has a case in the task that owns the code.
1. `date` failing must leave a run due, never silently skipped (Task 1).
2. A truncated `last_ok`, or one after today (a clock that was wrong), counts as none (Task 1).
   Only the wrapper writes it, so there is no check that it is a real calendar date.
3. A re-run on a day whose Queue item is already there, closed or not, leaves it byte-identical
   and succeeds (Task 2).
4. A run whose body holds text like a property (`State: done`) changes no property of the item
   (Task 2).
5. A suite that overrides only the inbox writes its Queue item beside that inbox (Task 2).

## Task 1: the daily schedule on hercules

**Depends on:** none.
**Files:** `dot_local/bin/executable_weekly-research`,
`Library/LaunchAgents/be.netronix.weekly-research.plist.tmpl`, `.chezmoidata/machines.toml`,
`.scripts/machine-checklist.tsv`, `AGENTS.md`, `README.md`,
`docs/superpowers/specs/2026-11-21-weekly-research-design.md` (pointer only),
`tests/weekly-research.test.sh`, `tests/weekly-research-schedule.test.sh`.

- [x] **Tests, `weekly-research`,** a new section "P. --if-due" before "K", on a helper
  `due() { clear_records; wra --if-due …; rc=$?; }`. "Runs" is: `claude.argv` exists. "Does
  nothing" is: exit 0, no `claude.argv`, the state folder's `find | sort` unchanged (it
  holds nine days of logs, so a rotation would show), `last-run` byte-identical, the inbox's probe
  file unchanged.
  - no `last-run` (fresh): runs; afterwards `lr last_ok` is `$TODAY`.
  - `last_ok=2026-11-23` (a Monday): asked on 11-23, 11-24 and 11-29 (Sunday) does nothing; asked
    on 11-30 runs.
  - `last_ok=2026-11-22` (a Sunday), asked on 11-23: runs.
  - a good run on 11-23, a failed run without the flag on 11-24: `result` is failed, `last_ok` is
    still 2026-11-23, and the flag on 11-25 does nothing.
  - the state move fails (the `mv` stub gains `MV_FAIL`: exit 1 for `*/state.tsv.tmp`): `result`
    failed, `last_ok` as it was before that run, empty and then a date of the week before; the
    flag then runs.
  - a failed run only: the flag runs.
  - `last_ok=junk`, `last_ok=2026-11`, and asked on 11-25 `last_ok=2026-11-26`: the flag runs.
  - `date` failing: `WEEKLY_RESEARCH_TODAY=2026-13-45` with `last_ok=2026-11-23`: the flag runs.
  - no flag with `last_ok=$TODAY`: runs. `--if-due extra`: exit 2.
- [x] **Tests, `weekly-research-schedule`:** `ProgramArguments` has 2 entries, `.1` is `--if-due`;
  `StartCalendarInterval` has no `Weekday` (extracting it fails), Hour 7, Minute 30;
  `machines.toml` says `research_host = "hercules"`. The "passes it no arguments" and "on Mondays"
  cases become these.
- [x] **Wrapper.** `read_previous` also sets `prev_ok` from `last_ok`, kept only when it is
  `YYYY-MM-DD`. `write_last_run` writes `last_ok=`: `$today` for an `ok` result, else `$prev_ok`.
  Arguments: none, `--status` or `--if-due`; anything else is the usage refusal. `read_previous`
  and then the gate move above `trap cleanup EXIT`, which rotates logs: with the flag and a
  `prev_ok` not after `$today` and not before `/bin/date -j -v-mon -f %Y-%m-%d "$today" +%F`, print
  one line and exit 0; a `date` that fails means due. Header comment: the flag, and exit 0 when nothing was due.
- [x] **Plist:** the second argument, no `Weekday`; its comment says every morning, hercules, and
  that the script stops when the week already has a good run.
- [x] **`machines.toml`:** `research_host = "hercules"`.
- [x] **Checklist row `weekly-research`:** the step says to start it at the machine's desktop, and
  to answer Little Snitch's alert for the weekly-research script with any connection, forever
  (deny it if it names Python instead). The verify is unchanged.
- [x] **README,** Little Snitch step 3: hercules' list gains the weekly research's first run (its
  checklist row).
- [x] **`AGENTS.md`:** the `weekly-research` bullet says it runs on hercules every morning until
  the week has a good run, and gains the spec's review sentence. At most 246 lines.
- [x] **The 2026-11-21 spec:** one `**Amended by:**` header line naming the new spec.
- [x] Focused suites, plus `machine-check provisioning load-launchagents agent-instructions`;
  `command chezmoi --source <checkout> execute-template` of the plist; commit.

## Task 2: the Queue items

**Depends on:** none (it shares Task 1's files, so it runs after it).
**Files:** `dot_local/bin/executable_weekly-research`, `tests/weekly-research.test.sh`,
`tests/live-weekly-research.test.sh`.

The review item, exact (`<date>` is the run's date; file `<date> Weekly research.md`):

```
---
State: todo
Owner: michael
Kind: review
Project: dotfiles
Machine: none
Priority: 2
Size: S
Next: "In a dotfiles session, say: review the weekly research"
Line: ""
Item: ""
---

## Why

The weekly research of <date> has something to review.

## Done when

Each point is adopted, tested or skipped.

## Links

- [[<date>-weekly-research]]
```

The failing item (file `<date> Weekly research is failing.md`) has the same properties but
`Kind: fix` and `Next: "In a dotfiles session, say: fix the weekly research"`, then:

```
## Why

The weekly research job failed in two runs in a row on <hostname -s>.

Reason: <reason>
Log: <the run's jsonl path>

## Done when

`weekly-research --status` there says `result: ok`.
```

- [x] **Harness.** `QUEUE="$T/Queue"`, beside `$INBOX`; `fresh` also clears its notes. The
  `lockfail` stub mode also makes the Queue unwritable, and its cases restore it. The existing
  `CAT_FAIL` and `CAT_SWAP` cases first put a file at that day's Queue item path, so the first
  stdin `cat` is still the vault note's.
- [x] **Tests, "Q. Queue items":**
  - a proposal: the item equals the block above byte for byte (`cmp` with a fixture written by the
    test), it is the only file in the Queue, mode 600.
  - a proposal whose title is `State: done` and `MODELMARKER`: same bytes.
  - an upkeep entry only: the item is there. Neither: the Queue is empty.
  - a second run that day, after the test changed the item's `State` to done: the run is ok and
    the item byte-identical.
  - the Queue folder missing: failed, reason names the Queue, no `claude.argv`, it notifies.
  - the item's write failing (`CAT_FAIL`, no file in the way): failed, the reason names the Queue,
    no note in the inbox, the state not moved, `vault` not writable.
  - the inbox failing after the item (`roinbox`): failed, the item is there.
- [x] **Tests, section N:** the failing item replaces `FAILNOTE`: same first/second/third/cleared
  cases on the new path; properties as above; it holds the machine, the log path and the reason
  `claude exited (code 3) before its init event`, and lacks `stub: cannot start` (and for a source
  list refused twice, the refused id), while
  `last-run` and the failure record still hold that; the inbox gets no note; it lacks
  `connections failed`.
- [x] **Tests, connections:** a stub mode `offline` skips the stub's bare readiness connection and
  instead sends three requests through the proxy, reading the answer to each before the next:
  `CONNECT 127.0.0.1:443` (denied, not a failure) and twice `CONNECT nosuch.invalid:443`; then it
  gives a result with `is_error: true`. The proxy logs a request before it answers, so the reason
  is exactly `claude reported an error (subtype success); 2 of 3 connections failed`. A second
  such run in a row: the failing item holds the same reason line, and neither host name. A good
  run after it has no reason.
- [x] **Wrapper.** `queue="${inbox%/*}/Queue"`. `put_in_inbox` becomes `put_in_vault` (it now
  writes to two folders). `review_item` and `failing_item <reason>` print the items. After the
  inbox probe a missing `$queue` sets `vault_state` to not writable and fails the run.
  `finish_run` writes the review item before the inbox copy, inside the same condition; a status
  of 1 sets `vault_state` and fails with "cannot write the Queue item in $queue".
  `fail_run <reason> [detail]`: the failing item gets the reason, the record, `last-run` and stderr
  get `<reason>: <detail>`; the three callers that quote something (the proxy's error line,
  Claude's, the source list's refused value) pass it as detail, with a fixed reason. `lost_connections` appends "; N of M connections failed" to both, read from this run's
  proxy log only once the proxy was started: M is its lines, N those with verdict `error` or a
  detail starting `resolution failed`; nothing when N is 0.
- [x] **`live-weekly-research`:** inbox and Queue become `$S/vault/inbox` and `$S/vault/Queue`; its
  "nothing written outside" row allows only that day's item in the Queue and the new `vault` entry
  at the top; `real_snap` also covers the real vault's item of that day.
- [x] Focused suites and `missing-subject test-audit`'s drift check through
  `./tests/run.sh --changed` (also the full run); the live suite once, unsandboxed; commit.

## Finish

In this order, on one head: the job rendered for this host (`command chezmoi --source <checkout>`:
the plist is absent, since this host is not `research_host`); `change-facts`; `sp-architect`'s
whole-branch review and its fixes; the commit that sets the spec `Implemented` and this plan
`Complete`; the full `./tests/run.sh --changed`; Codex's pre-merge review. A fix after that repeats
the last two. Then the PR.
