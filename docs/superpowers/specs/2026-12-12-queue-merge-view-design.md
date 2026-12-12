# Queue: a "Ready to merge" tab, and one note per line

**Status:** Implemented (branch `feat/queue-merge-view`)

**Sign-off:** Michael, 2026-12-12, in the line's own pane: "go", to this spec as presented at
`b754210`. Codex approved it in round 7 (xr-1797095721-12f7eada).

**Size:** about 330 lines of non-test code, in one increment: the `queue-merge` tool 230, the
`queue`, `wt-line` and `autonomous-run` skills 80, `rules.tsv` and a subject map 20.

**Provisioning:** none — the tab lives in the synced vault and the tool deploys with `chezmoi apply`

## Summary

- The Queue gets a "Ready to merge" tab: every open PR/MR whose merge state is `safe to merge` or
  `safe to merge once CI is green`, with project, link, head and a paste-ready merge command. It
  replaces the rule that merge-ready PRs are not copied into the queue.
- The data is four properties on the line's own note, written only by a new tool, `queue-merge`.
  `queue-merge sync` asks the forges and clears rows that merged, closed or moved.
- A line keeps one note: its interview, goal and sign-off requests set that note to
  `waiting-on-michael` instead of adding notes. Parked steps stay notes of their own.
- Your choices: a ready row alone never puts a note in Now; `check first` and `hold` PRs are not listed; an Azure
  row has no command; no backfill; I add the tab to `Queue.base` myself, once.
- After the merge: `chezmoi apply`. Lines already running finish under the old rules.

## Mandate

- **Goal.** Michael has one Queue tab that lists every PR/MR that is safe to merge, with its
  merge command, so he merges a batch in one sitting; each line keeps one queue note.
- **Done when.**
  1. `Queue.base` has a "Ready to merge" tab whose rows are the notes with a safe merge state,
     showing project, link, head and merge command (one look, after a line has finished).
  2. `queue-merge sync` clears a row whose `Merge` is not a safe state, whose PR merged or
     closed, or whose head moved; it keeps every row none of these holds for,
     and clears nothing on a forge it cannot reach (`tests/queue-merge.test.sh`).
  3. `queue-merge set` writes a row only for a safe state, an open PR and a forge head equal to the head `merge-state` measured, and clears the row otherwise; a conditional
     row's command checks CI itself before it merges (same suite).
  4. The `queue` skill has a line write one note from its start to its PR, and an interview, goal
     or sign-off request set that note to `waiting-on-michael` with `Owner: michael`
     (`tests/agent-instructions.test.sh`).
  5. The Now and Running tabs are unchanged: the edit of `Queue.base` is exactly the additions
     under "The tab" (its diff). The tool leaves a note without the properties byte for byte as
     it was (`tests/queue-merge.test.sh`).
  6. `mandate end` still refuses while the line's note says `doing` or `todo`
     (`tests/mandate.test.sh`, unchanged).
  7. `./tests/run.sh --changed` passes on the final commit, and the PR is open against `main`.
- **May touch.** This checkout. In the vault, only `MSB/Queue`: this line's own notes, by hand
  and with `queue-merge set` run from this checkout, and `Queue.base` for the one action below.
  This run never runs `queue-merge sync` against the real folder, and touches no other note.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** One action on
  `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB/Queue/Queue.base`: two Edit-tool
  calls, each a pure insertion. The first replaces `  note.Item:\n    displayName: Belongs to\n`
  with itself followed by the `properties` block under "The tab". The second replaces
  `  - type: table\n    name: Waiting on me\n` with the view block under "The tab" followed by
  itself. Nothing else in the file changes.
- **Decisions I expect to make without you.**
  1. A forge CLI names a field differently than assumed (state, head): I adapt the tool.
  2. An anchor of the action is not in `Queue.base` exactly once: I park the edit with its text.
  3. A reviewer wants a lock between writers of a note: I keep the re-read before the replace
     and no lock, because the other writer is an editor tool that would take no lock.
  4. A reviewer wants the `merge-request` skill to call the tool: I keep the call in `wt-line`'s
     finish and the `queue` skill, because only lines keep queue notes.
  5. The tool passes its estimate by half: I split it out as a second increment after the text.

## The four properties

On a line's own note, after `Item`. Each is a double-quoted string, `""` when there is nothing
to merge. Only `queue-merge` writes them. A note without them reads as not ready.

| Property | Value |
|---|---|
| `Merge` | `safe to merge` or `safe to merge once CI is green`, else `""` |
| `PR` | the PR/MR's URL |
| `Head` | the 40-character head `merge-state` measured, which the forge confirmed |
| `MergeCommand` | the command Michael pastes; `""` on Azure |

The command, by the host in the URL:

- `github.com`: `gh pr merge <n> -R <owner>/<repo> --merge --admin --match-head-commit <head>`
- a GitLab host (`/-/merge_requests/<n>`): `glab mr merge <n> -R <host>/<path> --sha <head>
  --auto-merge=false`
- `dev.azure.com`: none; the row carries the link and the head.

**The CI condition is checked when the command is pasted,** never by the tool. With `safe to
merge once CI is green` the command above is prefixed, so it merges only if CI is green for the
PR's head at that moment, and the pin then refuses any head but the measured one:

- GitHub: `gh pr checks <n> -R <owner>/<repo> && ` (exit 0 only when every check passed)
- GitLab: `glab mr view <n> -R <host>/<path> --output json | jq -e '.head_pipeline.status ==
  "success" and .sha == "<head>"' && ` (as signed; decision 5 below adds a test of the
  pipeline's own commit, and its text is the one in force)

On Azure Michael reads the PR's own checks; the row has no command.

## `queue-merge`

`dot_local/bin/executable_queue-merge`, Python on `/usr/bin/python3 -I` like `merge-state`. The
queue folder is `QUEUE_DIR`, defaulting to the vault's `MSB/Queue` as in `mandate`. It merges
nothing and changes only the four keys of a note's first frontmatter block. It never reads a
PR's title, body or comments: only its state and head.

- **`queue-merge set <note> <pr-url> <head> <merge-line>`.** `<head>` is the commit given to
  `merge-state` and `<merge-line>` the `**Merge:**` line of its stdout, as printed. The tool asks
  the forge for the PR. It writes the row when the state after `**Merge:**` is exactly a safe
  state, the PR is open and the forge's head equals `<head>`. In every other case it sets all
  four to `""` and says why on stderr. It refuses (exit 2, nothing written) a note outside the queue folder, a
  note with no frontmatter or no `Line`, a `<head>` that is not 40 hex characters and a URL of
  no known forge. A forge it cannot reach also exits 2, after clearing any row the note had.
- **`queue-merge clear <note>`.** Sets all four to `""`, with no forge call and the same
  refusals for the note.
- **`queue-merge sync`.** For each note in the folder whose `Merge` is not empty: a `Merge` that
  is not a safe state clears the row without a forge call. Otherwise it asks the forge for the PR in `PR`. Merged, closed, or a head other than
  `Head`: all four become `""`. Open with the same head: the row stays. A forge it cannot reach, or an answer it cannot read: the row stays as it
  is, a line on stderr names it, and the exit status is 1. It then prints the rows left, one
  block each: project, URL, head, command. Exit 0 when every row was checked.
- **Writing a note.** The forge is asked first. The tool then reads the note again, and writes
  only if its four values are still the ones the forge was asked about (`sync`); it changes
  those four lines in what it just read, writes a temporary file beside the note and renames it.
  A note that changed in between is left for the next run. Only a row that `set` writes adds
  the keys: clearing, in `set`, `clear` or `sync`, never writes a note that has none of them.
- **Forge reads.** `gh pr view <url> --json state,headRefOid`; `glab mr view <n> -R
  <host>/<path> --output json` (`state`, `sha`); `az repos pr show --id <n> --org https://dev.azure.com/<org>`
  (`status`, `lastMergeSourceCommit.commitId`). Each runs with a 30-second timeout.

## The tab

Added under `properties`:

```yaml
  note.Merge:
    displayName: Merge
  note.PR:
    displayName: PR
  note.Head:
    displayName: Head
  note.MergeCommand:
    displayName: Merge command
```

Added under `views`, between `Running` and `Waiting on me`:

```yaml
  - type: table
    name: Ready to merge
    filters:
      or:
        - Merge == "safe to merge"
        - Merge == "safe to merge once CI is green"
    order:
      - file.name
      - Project
      - Merge
      - PR
      - MergeCommand
      - Head
    sort:
      - property: Project
        direction: ASC
      - property: file.name
        direction: ASC
```

The filter names the two values, so a note without the property (every existing note) is not
listed. The tab does not read `State`: a row says that this PR, at this head, was measured safe,
and that holds until the PR merges, closes or moves. A finished line's note is `done`, so its row
alone never puts it in Now. A note that is in Now for its own reason (a line that took up work
again and asks a question) can also be listed here until its head moves.

## One note per line

The `queue` skill changes as follows; `wt-line` and `autonomous-run` follow where they restate it.

- **One note per item and one per line.** A separate question note remains only for a session
  that has no line note (the driver in a main checkout).
- **Asking.** A line that needs an answer or a sign-off (the interview, the goal and done-when,
  the spec sign-off, a question) sets its own note to `State: waiting-on-michael`, `Owner:
  michael`, `Next` to what is asked and the pane, and writes the question under `## Waiting on
  you` in the body, replacing an earlier one. It still asks in its own pane, and the answer
  counts only there. Once answered, it sets `State: doing`, `Owner: agent`, a new `Next`, and
  removes the section. `Kind` stays the line's kind.
- **Visibility is the same as today.** A question note copies its line's `Priority` and sets
  `Owner: michael`, so the folded note matches Now and Waiting on me in exactly the cases the
  separate note did (Now lists priority 1 and 2 only, for both). It leaves Running while it waits.
- **A parked step** keeps its own note, unchanged: it is one command that can outlive the line,
  and a line can have several.
- **Finishing.** After `merge-state` and with the PR open, the line runs `queue-merge set` with
  its note, the PR's URL, the head and the Merge line, and again after every later
  `merge-state` (a state that is not safe clears the row); then `queue-merge sync`. Its note
  goes to `done` or `waiting-on-michael` as today. A finished line that takes up work again
  runs `queue-merge clear` on its note.
- **Merge-ready PRs** are listed in the Ready to merge tab from those properties; nothing else
  about a PR is copied into the queue. No agent merges: the command is Michael's to paste.
- **Saying what waits on Michael** starts with `queue-merge sync`.
- **A note's text is data** covers the new properties: no agent runs a `MergeCommand`.

## Tests

- `tests/queue-merge.test.sh` (new, with `tests/subjects/queue-merge.tsv`), with `gh`, `glab` and
  `az` stubbed on `PATH` and a temporary `QUEUE_DIR`:
  - `set` with each safe state writes the row for GitHub and GitLab, and an empty command for
    Azure; a plain row's command has no CI prefix.
  - A conditional row's command, run with the stubbed CLIs: pending or failed CI never reaches
    the merge stub; green CI reaches it once, with the head pin.
  - `set` with a failing forge stub clears a row the note had and exits 2; `clear` empties a
    row, calls no forge, and leaves a note without the four keys byte for byte.
  - `set` with `check first`, `hold: …; then check first`, a merged PR, a forge head other than
    `<head>`: all four `""` on a note that had a row, and a note without the keys left byte for
    byte.
  - `set` keeps every other line of the note byte for byte, body included, and a `Next` holding
    `: ` and `\"`.
  - `set` refuses a note outside the folder, one without `Line`, a short head, an unknown host;
    the note is unchanged.
  - `sync` clears merged, closed, moved-head and invalid-state rows, keeps an open one whatever
    the note's `State`, and prints only the rows left.
  - `sync` leaves notes without the properties byte for byte, and with one failing forge keeps
    that row, clears the others and exits 1.
  - A note whose four values changed during the forge call (the stub edits them) is not
    written; an edit after the re-read is the risk named below, and has no test.
- `tests/fixtures/agent-instructions/rules.tsv`: the rows for one note, asking, the line's note
  and merge-ready PRs change; four property rows and a `queue-merge` row are added; the old
  wording ("one per open question", "not copied into the queue") is pinned absent.

## Rejected

- Reading the merge state from PR bodies; clearing rows from `wt-rm`; a LaunchAgent timer; a
  `Waiting` property; folding parked steps; listing `check first` rows; a backfill; keeping a
  separate question note for every line question; the tool reading CI; a conditional GitHub
  row without `--admin` or without a command; tying a row to the note's `State`.

## Risks

- **The tab's filter is not testable here.** It uses only operators the existing views use;
  the PR lists one look at the tab under Check by hand.
- **A stale row** until someone runs `sync`: every finishing line runs it, and the command pins
  the head, so a stale row's command fails instead of merging something else.
- **A check rerun between the CI test and the merge** of a conditional GitHub row, on the same
  head, would be bypassed by `--admin`. The window is the moment between two chained commands;
  dropping `--admin` would instead block every repository that requires a review.
- **Two writers of one note.** The re-read leaves a window of milliseconds in which a line's
  edit could be overwritten; `set` and `clear` are run by the note's own line, and `sync` writes
  only a row's four keys.
- **Old and new notes coexist.** Lines started before the apply write separate question notes;
  every view treats both shapes alike.

## Decisions made without you

Decisions 1 to 3 settle cases the task review of `queue-merge` showed and the sections above
do not; none adds a condition under which a row is cleared. Decision 4 is about the size of
the increment, decision 5 tightens one generated command, decision 6 keeps another, decision 7 settles which lines a write may delete. None changes May touch, Dependencies or the pre-authorised action.

1. **A `MergeCommand` the tool did not build.** `sync` kept and printed whatever command a note
   held, so a note written by anything else could list a command without its CI check, or any
   shell text. Options: keep it as stored; clear the row; rebuild the command. Taken: `sync`
   writes `MergeCommand` again as what the tool builds from `PR`, `Head` and `Merge` whenever
   the stored value differs, before it asks the forge and whether or not the forge answers, so
   a wrong command does not outlast one `sync`; with a `Merge`, `PR` or `Head` it cannot build
   from, the command becomes `""`. The row stays, as the signed rule says. To reverse: drop the comparison in `sync`.
2. **`sync` prints only rows it checked in this run.** A row whose forge could not be reached,
   or whose note changed or could not be written, stays in the note as before but is named on
   stderr (exit 1) instead of being printed among the checked rows. Options: print every row
   left; mark unchecked rows; leave them out. Taken: leave them out, so the printed batch holds
   only commands checked a moment ago. Printed values have control characters removed. To
   reverse: print every row whose `Merge` is not empty.
3. **Values not in the tool's own form.** An editor can rewrite a note's frontmatter: plain or
   single-quoted values, a value folded over lines, a key given twice, CRLF line ends.
   Rewriting only the key's own line could then break the note. Options: refuse the note;
   rewrite one line anyway; read and replace whole values. Taken: the tool reads a one-line
   value in any of YAML's three forms (double-quoted, single-quoted, plain) by its decoded
   value, so reformatting a row clears nothing; it writes double-quoted. A write replaces a
   key's whole value, continuation lines and repeats of the key included, and keeps the note's
   line ends, so every row can be rewritten or cleared. A value over several lines is not
   decoded: the tool has no YAML parser and takes no dependency for one. For a row
   whose `Merge`, `PR` or `Head` is such a value, `sync` keeps those three as they are, sets
   `MergeCommand` to `""` because it cannot build one (decision 1), names the row on stderr
   (exit 1) and does not print it (decision 2); `set` and `clear` on that note replace the values as always. A
   `MergeCommand` over several lines is rebuilt (decision 1). Two more shapes are
   treated exactly like a value over several lines, because the tool cannot say which value a
   reader sees: a double-quoted value with an escape the tool cannot decode, and a key of the
   four that occurs more than once in the block (a key in quotes, read with its escapes, or
   with a space before its colon is the same key). The tool reads the block as the lines an
   editor of properties writes, a key and its value; it does not follow YAML's other ways of
   spelling a mapping, which no writer of these notes produces. A block that is not such
   lines from the first column (every property indented, a flow mapping, a `?` key, a tag or
   an anchor at the start of a line) is not read at all: `set` and `clear` refuse the note,
   `sync` names it (exit 1) and leaves it. A write never deletes a
   comment-only line, inside a value or after it, nor a blank line after a value; a value
   whose quote does not close on its own line is one the tool cannot read. List items from
   the first column under a key are part of its value. So a repeated `Merge`, `PR` or `Head` keeps
   every occurrence, loses its command and is named; a repeated `MergeCommand` is rebuilt as
   one value; `set` and `clear` leave one occurrence of each key. `set` prints its clearing
   message only when it cleared a row; an error (a forge it cannot read, a refusal) is always
   reported. To
   reverse: return to one-line double-quoted reading and one-line replacement.

4. **The tool outgrew its estimate, and I did not split the increment: this departs from
   expected decision 5.** The Size line put the tool at 230 lines; with decisions 1 to 3 it is
   about 470, past the 345 at which decision 5 said I would split it out as a second increment
   after the text. It is the change's only non-test code (`change-facts` counts the skill text
   as documentation); the whole increment was estimated at 330 and the ceiling is 2,000.
   Options: (a) split as signed, text first: `main` would then tell every line to run a tool
   that is not there; (b) split tool first, the text stacked on it: both halves work alone, at
   the price of a second line, a second pre-merge review and a second PR waiting on Michael's
   merge; (c) keep one increment. Taken: (c). The
   mandate's goal is fewer things waiting on his merge, a split exists to keep a review
   readable, and 470 lines in one new file with its own suite is within what an increment
   aims for. To reverse, before the merge: take option (b). Increment 1 keeps
   `dot_local/bin/executable_queue-merge`, `tests/queue-merge.test.sh`,
   `tests/subjects/queue-merge.tsv`, this spec and a plan cut down to Task 1, and merges first:
   the tool is on `PATH`, nothing calls it, and its line writes no merge row. Increment 2, a
   line stacked on it with a plan of its own (Task 2 and the plan's last Finish step), holds
   the three skills, `rules.tsv` and `agent-instructions.test.sh`; from its merge the skills
   call the tool. Its line is the first to write a row, for its own PR once that PR is safe to
   merge, so that row can show in the tab before increment 2 has merged; until that row the
   tab, which is already in `Queue.base`, lists nothing.

5. **The GitLab CI test also names the pipeline's commit.** The signed GitLab prefix tests
   `.head_pipeline.status == "success" and .sha == "<head>"`. GitLab can still report the
   pipeline of an earlier commit as the head pipeline when none has started for the new head
   (just after a push, or a push that skips CI), so that test could pass on another commit's
   green pipeline. Options: keep the signed text; also test the pipeline's own commit. Taken:
   the prefix is `glab mr view <n> -R <host>/<path> --output json | jq -e
   '.head_pipeline.status == "success" and .head_pipeline.sha == "<head>" and .sha ==
   "<head>"' && `. It is stricter than what was signed and changes nothing else; a row
   written before this is rebuilt by the next `sync` (decision 1). To reverse: drop the middle
   test.

6. **The GitHub CI test stays on the PR.** The reviewer asked twice for the GitHub prefix to
   test CI for the pinned commit, not for the PR's current head: the head could move to a
   green commit, pass `gh pr checks`, and move back to the pinned one before `gh pr merge`
   runs. Options: keep `gh pr checks <n> -R <owner>/<repo> &&`; replace it with a query of the
   pinned commit's check runs and statuses through `gh api`. Taken: keep it. The case needs
   the branch to move on to a green commit (an ordinary push) and then be forced back to the
   pinned one in the moment between two chained commands, by someone who can already push to
   that branch; the pin still merges only the reviewed commit. Risks covers a rerun of the
   checks on an unchanged head, not this case, which is accepted here. The replacement would put a hand-built
   reading of two APIs into every pasted command. The reviewer's position: bind the test to
   the commit. To reverse: generate the prefix from the commit's check runs and statuses.

7. **No comment-only line is deleted, so the tool need not know where a value ends.** Four
   review rounds went into which comment-only lines belong to a value over several lines
   (a block value's depth, a quote closing on a later line, a comment between list items);
   each rule had a case that deleted a comment outside the value. Options: follow YAML's
   rules for each form, which is the parser decision 3 declined; never delete a comment-only
   line. Taken: never delete one. A line of a block or quoted value that starts with `#` then
   stays behind as a comment when that value is replaced; the value was being replaced
   anyway and the note stays valid. A comment on the key's own line (`Merge: x # why`) is
   different: the tool writes that line, and the comment goes with it. The reviewer's
   position: keep such a comment or leave the note alone. Not taken: the comment explains a
   value that is no longer there, and the four keys are the tool's to write. To reverse:
   delete every line of a replaced value; or carry a trailing comment over to the new line.

## Actions performed

- The pre-authorised edit of `Queue.base` (two Edit-tool insertions): started 2026-12-12 18:52. Done 2026-12-12 18:52: the file is byte for byte
  the expected result, the two blocks added and nothing else changed.
