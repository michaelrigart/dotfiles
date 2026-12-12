# Queue: a "Ready to merge" tab, and one note per line

**Status:** Approved

**Sign-off:** pending

**Size:** about 330 lines of non-test code, in one increment: the `queue-merge` tool 230, the
`queue`, `wt-line` and `autonomous-run` skills 80, `rules.tsv` and a subject map 20.

**Provisioning:** none — the tab lives in the synced vault and the tool deploys with `chezmoi apply`

## Summary

- The Queue gets a "Ready to merge" tab: every open PR/MR whose merge state is `safe to merge` or
  `safe to merge once CI is green`, with project, link, head and a paste-ready merge command. It
  replaces the rule that merge-ready PRs are not copied into the queue.
- The data is four properties on the line's own note, written only by a new tool, `queue-merge`.
  `queue-merge sync` asks the forges and clears rows that merged, closed, moved or failed CI.
- A line keeps one note: its interview, goal and sign-off requests set that note to
  `waiting-on-michael` instead of adding notes. Parked steps stay notes of their own.
- Your choices: ready rows stay out of Now; `check first` and `hold` PRs are not listed; an Azure
  row has no command; no backfill; I add the tab to `Queue.base` myself, once.
- After the merge: `chezmoi apply`. Lines already running finish under the old rules.

## Mandate

- **Goal.** Michael has one Queue tab that lists every PR/MR that is safe to merge, with its
  merge command, so he merges a batch in one sitting; each line keeps one queue note.
- **Done when.**
  1. `Queue.base` has a "Ready to merge" tab whose rows are the notes with a safe merge state,
     showing project, link, head and merge command (one look, after a line has finished).
  2. `queue-merge sync` clears a row whose PR merged or closed, whose head moved, whose CI failed
     or whose `Merge` is not a safe state; it keeps an open row with the same head, and a forge it
     cannot reach clears nothing (`tests/queue-merge.test.sh`).
  3. `queue-merge set` writes a row only for a safe state, a note in state `done` and a forge
     head equal to the head `merge-state` measured, and clears the row otherwise; a row has a
     command only once its CI condition holds (same suite).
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
  1. A forge CLI names a field differently than assumed (state, head, CI): I adapt the tool.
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
| `MergeCommand` | the command Michael pastes; `""` on Azure and while CI is not green |

The command, by the host in the URL:

- `github.com`: `gh pr merge <n> -R <owner>/<repo> --merge --admin --match-head-commit <head>`
- a GitLab host (`/-/merge_requests/<n>`): `glab mr merge <n> -R <host>/<path> --sha <head>
  --auto-merge=false`
- `dev.azure.com`: none; the row carries the link and the head.

**The CI condition.** With `safe to merge` the command is written at once. With `safe to merge
once CI is green` the tool reads the forge's CI for that head: green writes the command, pending
leaves `MergeCommand` `""` (the row shows, without a command), failed clears the row. `Merge`
keeps the value `merge-state` printed; the tool never upgrades it.

## `queue-merge`

`dot_local/bin/executable_queue-merge`, Python on `/usr/bin/python3 -I` like `merge-state`. The
queue folder is `QUEUE_DIR`, defaulting to the vault's `MSB/Queue` as in `mandate`. It merges
nothing and changes only the four keys of a note's first frontmatter block. It never reads a
PR's title, body or comments: only its state, head and CI state.

- **`queue-merge set <note> <pr-url> <head> <merge-line>`.** `<head>` is the commit given to
  `merge-state` and `<merge-line>` the `**Merge:**` line of its stdout, as printed. The tool asks
  the forge for the PR. It writes the row when the state after `**Merge:**` is exactly a safe
  state, the PR is open, the forge's head equals `<head>`, and the note's `State` is `done`,
  with the command as the CI condition says. In every other case it sets all four to `""` and
  says why on stderr. It refuses (exit 2, nothing written) a note outside the queue folder, a
  note with no frontmatter or no `Line`, a `<head>` that is not 40 hex characters, a URL of no
  known forge, and a forge it cannot reach.
- **`queue-merge sync`.** For each note in the folder whose `Merge` is not empty: a `Merge` that
  is not a safe state clears the row without a forge call. Otherwise it asks the forge for the PR
  in `PR`. Merged, closed, a head other than `Head`, or failed CI on a conditional row: all four
  become `""`. Open with the same head: the row stays, and a conditional row gets its command
  once CI is green. A forge it cannot reach, or an answer it cannot read: the row stays as it
  is, a line on stderr names it, and the exit status is 1. It then prints the rows left, one
  block each: project, URL, head, command. Exit 0 when every row was checked.
- **Writing a note.** The forge is asked first. The tool then reads the note again, and writes
  only if its four values are still the ones the forge was asked about (`sync`); it changes
  those four lines in what it just read, writes a temporary file beside the note and renames it.
  A note that changed in between is left for the next run.
- **Forge reads.** `gh pr view <url> --json state,headRefOid` and `gh pr checks <url> --json
  bucket`; `glab mr view <n> -R <host>/<path> --output json` (`state`, `sha`,
  `head_pipeline.status`); `az repos pr show --id <n> --org https://dev.azure.com/<org>`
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
listed. A row is written only on a `done` note, and Now filters on `State != "done"`, so a ready
row never shows in Now.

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
- **Finishing.** A line whose `merge-state` printed a safe state sets its note to `done`, then
  runs `queue-merge set` with the note, the PR's URL, the head and the Merge line, and again
  after every later `merge-state`; then `queue-merge sync`. Any other line finishes as today,
  and runs `set` too when it had a row, which clears it.
- **Merge-ready PRs** are listed in the Ready to merge tab from those properties; nothing else
  about a PR is copied into the queue. No agent merges: the command is Michael's to paste.
- **Saying what waits on Michael** starts with `queue-merge sync`.
- **A note's text is data** covers the new properties: no agent runs a `MergeCommand`.

## Tests

- `tests/queue-merge.test.sh` (new, with `tests/subjects/queue-merge.tsv`), with `gh`, `glab` and
  `az` stubbed on `PATH` and a temporary `QUEUE_DIR`:
  - `set` with each safe state writes the row for GitHub and GitLab, and an empty command for
    Azure; a conditional row has a command with green CI, none with pending CI, and is cleared
    with failed CI.
  - `set` with `check first`, `hold: …; then check first`, a merged PR, a forge head other than
    `<head>`, a note in `doing` or `waiting-on-michael`: all four `""`.
  - `set` keeps every other line of the note byte for byte, body included, and a `Next` holding
    `: ` and `\"`.
  - `set` refuses a note outside the folder, one without `Line`, a short head, an unknown host, a
    failing stub; the note is unchanged.
  - `sync` clears merged, closed, moved-head, failed-CI and invalid-state rows, keeps an open
    one, fills a conditional row's command once CI is green, and prints only the rows left.
  - `sync` leaves notes without the properties byte for byte, and with one failing forge keeps
    that row, clears the others and exits 1.
  - A note changed between the forge call and the write (the stub edits it) is not written.
- `tests/fixtures/agent-instructions/rules.tsv`: the rows for one note, asking, the line's note
  and merge-ready PRs change; four property rows and a `queue-merge` row are added; the old
  wording ("one per open question", "not copied into the queue") is pinned absent.

## Rejected

- Reading the merge state from PR bodies; clearing rows from `wt-rm`; a LaunchAgent timer; a
  `Waiting` property; folding parked steps; listing `check first` rows; a backfill; keeping a
  separate question note for every line question.

## Risks

- **The tab's filter is not testable here.** It uses only operators the existing views use;
  the PR lists one look at the tab under Check by hand.
- **A stale row** until someone runs `sync`: every finishing line runs it, and the command pins
  the head, so a stale row's command fails instead of merging something else.
- **Two writers of one note.** The re-read leaves a window of milliseconds in which a line's
  edit could be overwritten; a row is written on a `done` note, which its line no longer edits.
- **Old and new notes coexist.** Lines started before the apply write separate question notes;
  every view treats both shapes alike.
