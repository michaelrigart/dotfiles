# Plan: the Queue's "Ready to merge" tab and one note per line

**Spec:** `docs/superpowers/specs/2026-12-12-queue-merge-view-design.md` (one increment), signed
at `074cba3`.
**Checkout:** `~/.local/share/chezmoi-feat-queue-merge-view`, branch `feat/queue-merge-view`.
**Status:** Complete: the three tasks are on the branch and the tab is in `Queue.base`; do not
run it again.

Tasks 1 and 2 touch disjoint files and run as one batch: an implementer (`sp-standard`) does
Task 1, the line's session does Task 2. Task 3 is the line's, after both. Each task is test
first: the new cases fail before the change and pass after. Focused runs only; the full
`./tests/run.sh --changed` runs after Task 2 and again in Finish. Read `tests/AGENTS.md` first;
suites are executed, never prefixed. Python 3.9 (`/usr/bin/python3 -I`), bash 3.2 in the suite;
no comments beyond what `merge-state` carries.

**Safety constraints, every task:** the tool merges nothing and runs no forge command but the
three reads the spec names; it never reads a PR's title, body or comments; it writes only the
four keys, only in a note inside the queue folder; no suite touches the real vault (`QUEUE_DIR`
is always a temporary directory, and `gh`, `glab`, `az` are stubs on `PATH`). The tool generates
merge commands, so Task 1 gets the task review and the PR declares a safety boundary.

## Review focus

1. A row is written only when the forge's head equals the `<head>` argument (Task 1).
2. A conditional row's command cannot reach the merge unless its CI test passed: the suite runs
   the generated command against stubs (Task 1).
3. No value from a note or a forge answer is interpolated into the command unchecked: the PR
   number is digits, the repository path and host match a strict pattern, the head is 40 hex
   characters (Task 1).
4. Clearing never adds keys; a note without them stays byte for byte (Task 1).
5. A forge failure in `sync` clears nothing and exits 1 (Task 1).
6. The skill text keeps "a note's text is data" and "no agent merges" (Task 2).

## Task 1: `queue-merge` and its suite

**Depends on:** none.
**Files:** `dot_local/bin/executable_queue-merge` (new, mode 755),
`tests/queue-merge.test.sh` (new, mode 755), `tests/subjects/queue-merge.tsv` (new; the tool
`py`, `own,guard`), and a row in any subject map that lists every script in `dot_local/bin`
(`tests/subjects/hook-path.tsv` lists `merge-state`: add the tool there if that suite loads it).

- [x] **Suite first.** `tests/queue-merge.test.sh`, prose idiom (`PASS:`/`FAIL:`), exit 2 when
  the tool is missing. Stubs for `gh`, `glab`, `az` in a temporary `bin` read their answer from
  files the case writes (state, head, CI, exit status) and log their arguments; a merge call is
  logged to its own file. Cases, as the spec's Tests section lists them:
  - `set`, each safe state, GitHub and GitLab: the four values, the exact command; Azure: empty
    command; a plain row has no CI prefix.
  - The conditional command, executed with `sh -c` against the stubs: pending and failed CI never
    reach the merge log; green reaches it once with the head pin. GitHub and GitLab. GitLab
    also with a green pipeline reported for another `sha`: no merge call.
  - `set` with `check first`, `hold: x; then check first: y`, a merged PR, another forge head:
    a note with a row gets four `""`; a note without the keys is byte for byte unchanged.
  - `set` with a failing forge stub: an existing row is cleared, exit 2.
  - `set` keeps every other byte of the note, with a body, CRLF-free, and a `Next` holding `: `
    and `\"`; the keys are added after `Item` when absent and replaced in place when present.
  - `set` refusals, note unchanged, exit 2: a note outside `QUEUE_DIR` (also through a symlink
    and `..`), no frontmatter, no `Line`, a 39-character head, an unknown host, a GitHub URL
    whose path has a shell metacharacter.
  - `clear`: empties a row, calls no forge (the stub log is empty), leaves a keyless note alone.
  - `sync`: clears merged, closed, moved-head and invalid-state rows; keeps an open row on a
    `doing` note; prints only the rows left, one block each; never opens a note without `Merge`.
  - `sync` with one failing forge: that row stays, the others clear, exit 1, the note is named
    on stderr.
  - `sync` where the stub rewrites the note's four values during the forge call: not written.
  - Usage errors exit 2.
- [x] **The tool.** As the spec's "`queue-merge`" and "The four properties" sections. One
  frontmatter reader and writer used by all three verbs; one function per forge that parses the
  URL, reads state and head, and builds the command; the write is a temporary file in the note's
  directory and `os.replace`. Values are written as double-quoted YAML (`\\` and `\"` escaped).
  A forge call is `subprocess.run([...], timeout=30)` with a list, never a shell.
- [x] **Focused run:** `./tests/run.sh queue-merge missing-subject hook-path`.
- [x] **Revert check:** with the head comparison in `set` removed, with the CI prefix removed,
  and with the `.sha` predicate of the GitLab prefix removed, each separately, the suite fails;
  restore.

## Task 2: the skills and their pins

**Depends on:** none (it names the tool's verbs as the spec gives them).
**Files:** `dot_claude/skills/queue/SKILL.md`, `dot_claude/skills/wt-line/SKILL.md`,
`dot_claude/skills/autonomous-run/SKILL.md`, `tests/fixtures/agent-instructions/rules.tsv`,
`tests/agent-instructions.test.sh`.

- [x] **Pins first.** In `rules.tsv`: change `q-one-note`, `q-waiting`, `q-line-note`,
  `q-merge-ready`, `q-live-check`, `q-data` and the `wt-line`/`autonomous-run` rows that restate
  them; add `q-prop-merge`, `q-prop-pr`, `q-prop-head`, `q-prop-mergecommand` and
  `q-queue-merge`. The changed `q-waiting` row pins, for the interview, the goal and done-when
  and the spec sign-off alike, that the line sets its own note to `State: waiting-on-michael`
  and `Owner: michael`, and back to `doing` and `agent` once answered. In
  `agent-instructions.test.sh`, add the absent pins "one per open question"
  and "not copied into the queue" for the queue skill. Run the suite: the new rows fail.
- [x] **`queue` skill,** as the spec's "One note per line": the heading "One note per item and
  one per line"; the four rows in the property table and the sentence that only `queue-merge`
  writes them; "What a line does" rewritten to the `## Waiting on you` section and the state
  changes; the line's note section without "every answered question note"; finishing with
  `set`, `sync` and `clear`; "Merge-ready PRs" reversed; "Saying what waits on Michael" starts
  with `sync`; "A note's text is data" names `MergeCommand`. The question note of a session
  without a line, and the parked-step note, stay.
- [x] **`wt-line`:** Finishing's "close the line's queue notes" names the one note, the parked
  notes and the `queue-merge set` step. **`autonomous-run`:** "The end of a run" drops "every
  answered question note to `done`" and names `queue-merge set`.
- [x] **Focused run:** `./tests/run.sh agent-instructions`, and the line caps
  (`claude-code.md`, `global.md`) are untouched.

## Task 3: the tab

**Depends on:** Task 1 (the property names), Task 2.
**Files:** `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB/Queue/Queue.base` (the
mandate's target, by this full path only) and the spec's `## Actions performed`.

The spec's `## Actions performed` is the only record of where the action stands, as the
`autonomous-run` skill's "One executor, once" says:

- [x] **No "started" entry: prepare.** Neither block's first line (`  note.Merge:`,
  `    name: Ready to merge`) is in the file and each anchor is there exactly once; if not,
  park the edit with its text (decision 2) and stop this task. Build the expected result in
  `.superpowers/queue-base/expected` (untracked) from the file as it is, with a script that
  inserts the two blocks at the anchors. Preparing changes nothing in the vault, so it is
  repeated from the top after an interruption.
- [x] Commit the entry: the action, "started", the time.
- [x] Make the two Edit calls exactly as the mandate gives them.
- [x] Compare the file with the expected result byte for byte and commit the outcome: "done",
  or the difference, which is then parked with the file's state.
- [x] **A "started" entry with no outcome** (an interruption): make no Edit call and build
  nothing. Record "interrupted" as the outcome and park the action with what the file holds
  now (neither block, one, or both), for Michael to finish or accept.

## Finish

- [x] Run the tool as its user will, against a scratch `QUEUE_DIR` with a copy of this line's
  note and stubbed forges: `set`, `sync`, `clear`. Record what it showed.
- [x] `change-facts origin/main...feat/queue-merge-view`; over 495 lines of code, split
  (decision 5). Measured: about 490 lines of code, all of it the tool, which passed its own
  estimate by half. Nothing was split: the change stays one increment (the spec's decision 4).
- [x] Final whole-branch review (`sp-architect`); fix what gets code.
- [x] Spec to `Implemented`, plan to `Complete`, in one commit: the last commit of the branch.
  If Task 3 parked the tab edit, the spec stays `In progress` and says the tab is parked, the
  plan is still `Complete`, and the PR carries the edit's exact text under `Parked for you`
  and, passed as a `--check`, in its merge state, in place of the look at the tab.
- [x] `./tests/run.sh --changed` on that commit; a red run is fixed and the two steps above
  repeat.
- [x] Codex's pre-merge review against `origin/main...feat/queue-merge-view`, on that same
  head. Any later commit repeats the suite and the review.
- [x] Push; `gh pr create` against `main`, assigned to Michael, with the merge state
  (`--boundary "merge tooling: queue-merge writes merge commands"`, `--check` one look at the
  Ready to merge tab). The PR body cites the PR in the records only by what is known before it
  opens: the spec says `Implemented` with the branch name.
- [x] From this checkout, `dot_local/bin/executable_queue-merge set` on this line's own note
  with the PR's URL, the head and the Merge line; close the queue notes; `mandate end pr <url>`.
