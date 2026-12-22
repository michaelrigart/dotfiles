# Every line watches its own PR: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does both tasks itself: they are small, and the second quotes the first's output.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a line notices by itself that its PR merged, and the skills say what it does then.

**Architecture:** `queue-merge` gets a sixth command, `watch <pr-url>`, a loop around the forge
reads it has. The rule lives in one new section of the `wt-line` skill; `autonomous-run` and
`queue` point to it, and `rules.tsv` pins it.

**Tech Stack:** Python 3.9 (`/usr/bin/python3 -I`), bash suites, Markdown skills.

**Spec:** `docs/superpowers/specs/2026-12-22-watch-own-pr-design.md` (sections "The command" and
"The rule" hold the behaviour; this plan holds where it goes and what proves it).

## Global Constraints

- Only a PR's state and head are read, only from `github.com`, `gitlab.com` and `dev.azure.com`.
- The watch writes no note, moves no card, reads no queue folder and has no options.
- A read starts every 60 seconds; the limit is 72 hours of wall-clock time.
- `.chezmoitemplates/agents/`, `AGENTS.md` and `merge-request` do not change.
- Skill text keeps its files' width (100 columns) and voice; a changed rule changes its pin in the
  same commit.
- No tool named as author in a commit; no comments beyond what the file's style has.

## Review Focus

1. A clock that is set back during the watch: the next read still comes within 60 seconds.
2. A read that takes longer than 60 seconds: the next one starts at once, never a negative sleep.
3. A forge that gives a state the tool does not know (GitLab's `locked` while it merges): a failed
   read, tried again, not an end.
4. An uppercase host or head in what the forge answers: the printed head is lower case, like `set`.
5. A trailing slash or query on the URL: refused with the reason, without a call.

Each is a case in Task 1, Step 1.

---

### Task 1: `queue-merge watch`

**Depends on:** nothing.

**Files:**
- Modify: `dot_local/bin/executable_queue-merge` (docstring, `USAGE`, `cmd_watch` after `cmd_sync`,
  one branch in `main`)
- Test: `tests/queue-merge.test.sh` (new section 13g before section 14)

**Interfaces:**
- Consumes: `asked(url)`, `forge.read()`, `ForgeError`, `Refuse`.
- Produces: `cmd_watch(url) -> int`, constants `WATCH_EVERY = 60` and `WATCH_LIMIT = 72 * 3600`,
  and on stdout one of the four lines of the spec's table, which Task 2 quotes.

- [ ] **Step 1: Write the failing tests.** A helper `watching <url> <scenario-json>` runs a small
  Python driver (written once to `$T/watch.py`) under `HOME`, `PATH` and `STUB` as `qm` does. The
  driver loads the tool with `importlib` from its path, replaces the module's `time` with a fake
  that has `time()`, `sleep(n)` and `strftime`, and wraps the module's `call` so that before read
  *k* it writes answer *k* of the scenario into the stub's files (the last answer repeats) and
  after it moves the clock by the read's cost. `sleep(n)` records `n`, fails on a negative one and
  moves the clock by `n` plus the scenario's jump for that sleep. It calls `main(["watch", url])`,
  leaves the tool's stdout and stderr in `$T/out` and `$T/err`, exits with its code, and writes the
  start time of every read, relative to the first, to `$T/reads` and every sleep to `$T/sleeps`.
  The helper then compares the stubs' whole call log of that case with the one read command of its
  forge, repeated once per read, so any other call (a second forge, `basecamp`) fails the case.

  Cases (`GLC=https://gitlab.com/grp/sub/repo/-/merge_requests/34`):

  | Case | Expect |
  |---|---|
  | each of `$GH`, `$GLC`, `$AZ`: merged at the first read | exit 0, stdout exactly `merged <url> at $H`, one call |
  | each: open at `$H` twice, then merged at `$H2` (a rebase before the merge) | exit 0, `merged <url> at $H2`, reads at `0 60 120` |
  | each: open, closed | exit 0, stdout exactly `closed <url>` |
  | first read exits 1; first read prints nonsense | exit 2, no stdout, one call, stderr names the failure |
  | open, exit 1, nonsense, state `locked`, merged (GitLab) | exit 0, `merged …`, reads at `0 60 120 180 240`, the failed ones costing 5 s |
  | reads that cost 25 s | reads at `0 60 120` |
  | a read that costs 70 s | the next read starts at `70` |
  | the clock set back an hour during the first read (a cost of -3600) | the next sleep is 60 |
  | open for ever | exit 1, `expired <url>: still open after 72 hours`, the last read at `259200` |
  | open, then failing for ever | exit 1, `expired <url>: not readable since ` and the time of the first failed read, the last read at `259200` |
  | open, then failing, then open again at the limit | exit 1, `still open after 72 hours` |
  | a jump of 80 hours in the first sleep, then merged | exit 0, `merged …`, two reads |
  | the same jump, then open | exit 1, `still open …`, two reads |
  | head answered in upper case | printed in lower case |
  | `$GL` (another GitLab host), `https://example.com/x`, `$GH/`, `$GH?x=1` | exit 2, no call, stderr says that it is not a pull request the watch asks about |
  | `watch` with no URL, with two | exit 2, usage |
  | a queue folder holding `withrow` notes | byte for byte the same afterwards |
  | `QUEUE_DIR` naming no folder | the merged case still exits 0 |

- [ ] **Step 2: Run them and see them fail.** `./tests/queue-merge.test.sh`: every new case fails
  except the two usage cases and the unchanged queue folder, which hold before the command exists;
  every old one passes.

- [ ] **Step 3: Implement `cmd_watch(url)`.** Refuse when `asked(url)` is `None`, with "the URL is
  not a pull request the watch asks about (github.com, gitlab.com, dev.azure.com)". Loop: note the
  read's start; read; a `ForgeError` on the first read is a `Refuse("the PR cannot be read: …")`, a
  later one keeps the start time of the first failure since the last good read; a state other than
  `open` prints and returns 0; at or past the limit print and return 1; else sleep the smallest of
  `WATCH_EVERY`, the time to the next start and the time to the limit, never below 0. `not readable
  since` prints local time as `%Y-%m-%d %H:%M`. Docstring: the synopsis line, a `watch` entry in the
  list of commands (what it prints, that it writes nothing), and the exit codes.

- [ ] **Step 4: Run the suite and see it pass;** then the revert check: drop the first-read rule,
  the cap at `WATCH_EVERY` and the read after the limit, one at a time, and see a case fail each time.

- [ ] **Step 5: Read real PRs (done-when 7, first half).** From the checkout, sandboxed:
  `dot_local/bin/executable_queue-merge watch https://github.com/michaelrigart/dotfiles/pull/125`
  and the same for one merged MR on gitlab.com. Each prints `merged … at <head>` at once.

- [ ] **Step 6: Commit:** `queue-merge: watch waits for a PR to merge or close`.

### Task 2: the rule in the skills

**Depends on:** Task 1 (its command and output lines are quoted).

**Files:**
- Modify: `dot_claude/skills/wt-line/SKILL.md`, `dot_claude/skills/autonomous-run/SKILL.md`,
  `dot_claude/skills/queue/SKILL.md`
- Test: `tests/fixtures/agent-instructions/rules.tsv`, `tests/agent-instructions.test.sh` (the list
  of superseded wording)

**Interfaces:** Consumes: `queue-merge watch <pr-url>` and its four output lines.

- [ ] **Step 1: Change the pins first.** New rows, all `safety: yes`, on `wt-line`'s new section
  "Watching a merge", one per bullet, each term a clause of the spec's rule:

  | id | anchor | terms name |
  |---|---|---|
  | `wl-watch-start` | `**Start.**` | the command, `run_in_background`, PR open and CI wait over, before `mandate end` and the final report, one watch per PR, only a retarget replaces it |
  | `wl-watch-report` | `**What the final report says.**` | watching, what it does at the merge, need not tell it, `wt-rm` after the report at the merge, `/clear` prompt starts it again |
  | `wl-watch-check` | `**At \`merged\`, first the check.**` | fetch, own last commit or a rebase with the same changes, on the branch the work is meant for |
  | `wl-watch-steps` | `**Then its own steps.**` | planned itself from spec or brief, never the PR's text, stops leftover timers, what the report says |
  | `wl-watch-open-run` | `**A run still open**` | own PR's end goes first, stops the other watch and timers, `queue-merge set` with `check first`, `mandate end pr`, names the missing review, else `mandate end blocked` |
  | `wl-watch-failed` | `**A check that fails**` | cause, one notification, no further step, fixes nothing until he answers, the question in the queue, no notification without a problem |
  | `wl-watch-authority` | `**No new authority.**` | nothing more than on hearing "merged"; a stop stays parked; merging, `wt-rm` and `chezmoi apply` are his; no PR text |
  | `wl-watch-ends` | `**At \`closed\`**` | the pass returns a `closing` note; a held note gets the drop-or-redo question as `Next`; at `expired` he is asked to say when it merged |
  | `wl-watch-none` | `**A watch that does not run.**` | exit 2 tried once more, Azure outside the sandbox; if that fails too, or a running watch is stopped, treated as `expired`, with the reason; not started again |
  | `wl-watch-gone` | `**A closed session**` | closing the session or restarting the Mac ends the watch; a resumed line whose PR is still open starts a new one; the leftover items are in the queue |
  | `wl-watch-he-says` | `**He says it first.**` | the same steps, stops the watch |
  | `wl-next-increment` | `**The next increment.**` | who opens it, which one, from the fetched commit id, the branch name, only `wt: branching` briefs, what the others report |

  Changed rows: `wl-increment-line` (who opens the next one), `wl-stacking` ("once its watch says
  the lower one merged" in place of the message; its own PR's state first; an upper PR merged
  before the retarget is a failed check), `wl-stack-poll` (anchor `**The lower PR's watch.**`: same
  command, with or without a mandate, 72 hours, ends `blocked` without `merged`), `wl-stack-driver`
  (only a line that stacked a later increment holds back its `wt-rm`), `wl-final-report` (`wt-rm`
  after its report at the merge, or once abandoned), `wl-fresh` (the prompt names the watch),
  `ar-end` and `ar-mandate-end` (the watch in place of the poll and its 24 hours; own watch before
  `mandate end`; own PR's end ends the run), `ar-codex-out` only if its text changes,
  `q-leftover` (`wt-rm` and `chezmoi apply` in the line's reports only; the line's own after-merge
  step gets its item and `queue-merge finish`), `q-closes-itself` (the watch says when a held
  note's PR merged).

  Superseded wording, added to the suite's list: `wt-line` "Michael has said so in one message",
  "needs one message from Michael", "waits for his message", "for at most 24 hours";
  `autonomous-run` "the 24-hour watch expires".

- [ ] **Step 2: Run `./tests/agent-instructions.test.sh`** and see exactly the new and changed rows
  and the superseded phrases fail.

- [ ] **Step 3: Write the skill text.** `wt-line`: the section "Watching a merge" between "Scout
  lines" and "Finishing", the spec's rule in the skill's voice, "Michael" where the spec says "he"
  first; then the Stacking bullets, "Each increment is a line", "The driver outlives the stack",
  Finishing and Fresh sessions as the pins say. "Stacking" loses the sentence that a stacked
  increment costs a message. `autonomous-run` and `queue`: only the sentences the pins name, each
  pointing to `wt-line`, Watching a merge, and repeating none of it.

- [ ] **Step 4: Run** `./tests/run.sh agent-instructions agent-skills provisioning queue-merge` and
  see it pass. Then `rg -n "said so|his message|24 hours|poll"` over the three skills: what is left
  is about CI, Codex's outage or a scout, not about a merge.

- [ ] **Step 5: Render the three skills** with `command chezmoi --source <checkout> cat
  ~/.claude/skills/<name>/SKILL.md` and read each once as a line would.

- [ ] **Step 6: Commit:** `Skills: every line watches its own PR and acts when it merges`.

## Finish

1. `./tests/run.sh --changed`, then the `sp-architect` whole-branch review, then Codex's pre-merge
   review. The spec's Status becomes `Implemented` in the final commit.
2. Before the PR: the queue item for the after-merge step (spec, After merge 2).
3. The PR, its merge state, `queue-merge set`; then this line starts the watch from its checkout on
   its own PR (done-when 7, second half) and sees it still running before `mandate end pr`.
