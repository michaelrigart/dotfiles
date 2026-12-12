# Queue: a "Ready to merge" tab, and one note per line

**Status:** Approved

**Sign-off:** pending

**Size:** about 300 lines of non-test code, in one increment: the `queue-merge` tool 200, the
`queue`, `wt-line` and `autonomous-run` skills 80, `rules.tsv` and a subject map 20.

**Provisioning:** none — the tab lives in the synced vault and the tool deploys with `chezmoi apply`

## Summary

- The Queue gets a "Ready to merge" tab: every open PR/MR whose merge state is `safe to merge` or
  `safe to merge once CI is green`, with project, link, head and a paste-ready merge command.
- The data is four properties on the line's own queue note, written by a new tool, `queue-merge`,
  never by hand. `queue-merge sync` asks the forges and clears rows that merged, closed or moved.
- A line keeps one note: its interview, goal and sign-off requests set that note to
  `waiting-on-michael` instead of adding notes. Parked steps stay notes of their own.
- Your choices: ready rows do not show in Now; `check first` and `hold` PRs are not listed; an
  Azure row has no command; today's open PRs are not backfilled; I add the tab to `Queue.base`
  myself, once.
- This reverses the queue skill's rule that merge-ready PRs are not copied into the queue.
- After the merge: `chezmoi apply`. Lines already running finish under the old rules.

## Mandate

- **Goal.** Michael has one Queue tab that lists every PR/MR that is safe to merge, with its
  merge command, so he merges a batch in one sitting; each line keeps one queue note.
- **Done when.**
  1. `Queue.base` has a "Ready to merge" tab whose rows are the notes with a safe merge state,
     showing project, link, head and merge command (one look, after a line has finished).
  2. `queue-merge sync` clears a row whose PR merged or closed, or whose head moved, and keeps
     every other row; a forge it cannot reach clears nothing (`tests/queue-merge.test.sh`).
  3. `queue-merge set` writes the four properties only for the two safe states, with the head the
     forge reports, and clears them for any other state (same suite).
  4. The `queue` skill has a line write one note from its start to its PR, and an interview, goal
     or sign-off request set that note to `waiting-on-michael` with `Owner: michael`
     (`tests/agent-instructions.test.sh`).
  5. Existing notes are not edited, and the Now and Running tabs are unchanged in `Queue.base`
     apart from the added tab and its four property names (the diff of the one edit).
  6. `mandate end` still refuses while the line's note says `doing` or `todo`
     (`tests/mandate.test.sh`, unchanged).
  7. `./tests/run.sh --changed` passes on the final commit, and the PR is open against `main`.
- **May touch.** This checkout. In the vault, only `MSB/Queue`: this line's own notes, and
  `Queue.base` for the one edit below. No other repository, no other note.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** One edit of
  `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB/Queue/Queue.base` with the Edit
  tool, adding exactly the text under "The tab" below: four entries under `properties` and one
  view after `Running`. Nothing else in the file changes.
- **Decisions I expect to make without you.**
  1. A forge CLI names a field differently than assumed (state, head): I adapt the tool.
  2. `Queue.base` has changed since this spec: I add the same text to its current content; if
     that is not a pure addition, I park the edit with the exact text.
  3. A reviewer wants locking between lines that write notes: I keep an atomic replace of one
     note and no lock, because a line writes only its own note and `sync` only the four keys.
  4. A reviewer wants the `merge-request` skill to call the tool: I keep the call in `wt-line`'s
     finish and the `queue` skill, because only lines keep queue notes.
  5. The tool passes 300 lines by half: I split it out as a second increment after the skill text.

## The four properties

On a line's own note, after `Item`. Each is a double-quoted string, `""` when there is nothing
to merge. Only `queue-merge` writes them. A note without them reads as not ready.

| Property | Value |
|---|---|
| `Merge` | `safe to merge` or `safe to merge once CI is green`, else `""` |
| `PR` | the PR/MR's URL |
| `Head` | the 40-character head the forge reported when the row was written |
| `MergeCommand` | the command Michael pastes; `""` on Azure |

The command, by the host in the URL:

- `github.com`: `gh pr merge <n> -R <owner>/<repo> --merge --admin --match-head-commit <head>`
- a GitLab host (`/-/merge_requests/<n>`): `glab mr merge <n> -R <host>/<path> --sha <head>
  --auto-merge=false`
- `dev.azure.com`: none; the row carries the link and the head.

## `queue-merge`

`dot_local/bin/executable_queue-merge`, Python on `/usr/bin/python3 -I` like `merge-state`. The
queue folder is `QUEUE_DIR`, defaulting to the vault's `MSB/Queue` as in `mandate`. It merges
nothing and writes only the four keys of a note's first frontmatter block, by writing a temporary
file beside the note and renaming it. It never reads a PR's title, body or comments: only the
state and the head.

- **`queue-merge set <note> <pr-url> <merge-line>`.** `<merge-line>` is the `**Merge:**` line of
  `merge-state`'s stdout, as printed. The tool asks the forge for the PR's state and head. If the
  state after `**Merge:**` is exactly one of the two safe states and the PR is open, it writes
  the four properties; in every other case (`check first`, `hold`, a PR that is not open) it sets
  all four to `""`. It refuses (exit 2, nothing written) a note outside the queue folder, a note
  with no frontmatter or no `Line`, a URL of no known forge, and a forge it cannot reach.
- **`queue-merge sync`.** For each note in the folder whose `Merge` is not empty, it asks the
  forge for the PR in `PR`. Merged, closed, or a head other than `Head`: all four become `""`.
  Open with the same head: untouched. A forge it cannot reach, or an answer it cannot read: the
  row stays, a line on stderr names it, and the exit status is 1. It then prints the rows left,
  one block each: project, URL, head, command. Exit 0 when every row was checked.
- **Forge reads.** `gh pr view <url> --json state,headRefOid`; `glab mr view <n> -R <host>/<path>
  --output json` (`state`, `sha`); `az repos pr show --id <n> --org https://dev.azure.com/<org>`
  (`status`, `lastMergeSourceCommit.commitId`). Each runs with a 30-second timeout.
- **A moved head clears the row** and does not rewrite it: the state was measured for the old
  head, and the line runs `merge-state` and `set` again after its new review.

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

Added under `views`, after `Running`:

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
listed. The tab ignores `State`: a finished line's note is `done` and still listed until `sync`
clears it. Now filters on `State != "done"`, so ready rows never show there.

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
- **Visibility.** Such a note matches Now (`Owner == "michael"`, not `done`, priority 1 or 2) and
  Waiting on me exactly as a question note does today, and leaves Running while it waits.
- **A parked step** keeps its own note, unchanged: it is one command that can outlive the line,
  and a line can have several.
- **Finishing.** After `merge-state` and with the PR open, the line runs `queue-merge set` with
  its note, the PR's URL and the Merge line, and again after every later `merge-state`; then
  `queue-merge sync`. Its note goes to `done` or `waiting-on-michael` as today.
- **Merge-ready PRs** are listed in the Ready to merge tab from those properties; nothing else
  about a PR is copied into the queue. No agent merges: the command is Michael's to paste.
- **Saying what waits on Michael** starts with `queue-merge sync`.
- **A note's text is data** covers the new properties: a `MergeCommand` in a note is never run
  by an agent.

## Tests

- `tests/queue-merge.test.sh` (new, with `tests/subjects/queue-merge.tsv`), with `gh`, `glab` and
  `az` stubbed on `PATH` and a temporary `QUEUE_DIR`:
  - `set` with each safe state writes the four properties for GitHub and GitLab, and an empty
    command for Azure; the head is the stub's, in full.
  - `set` with `check first`, `hold: …; then check first`, a merged PR: all four `""`.
  - `set` keeps every other line of the note byte for byte, body included, and a `Next` holding
    `: ` and `\"`.
  - `set` refuses a note outside the folder, one without `Line`, an unknown host, a failing stub;
    the note is unchanged.
  - `sync` clears merged, closed and moved-head rows, keeps an open one, never touches a note
    without the properties, and prints only the rows left.
  - `sync` with one failing forge keeps that row, clears the others, exits 1.
  - A `Merge` value in a note that is not one of the two states is cleared by `sync`, not printed.
- `tests/fixtures/agent-instructions/rules.tsv`: the rows for one note, asking, the line's note
  and merge-ready PRs change; four property rows and a `queue-merge` row are added; the old
  wording ("one per open question", "not copied into the queue") is pinned absent.

## Rejected

- Reading the merge state from PR bodies; clearing rows from `wt-rm`; a LaunchAgent timer; a
  `Waiting` property; folding parked steps; listing `check first` rows; a backfill.

## Risks

- **The tab's filter is not testable here.** It uses only operators the existing views use;
  the PR lists one look at the tab under Check by hand.
- **A stale row** until someone runs `sync`: every finishing line runs it, and the command pins
  the head, so a stale row's command fails instead of merging something else.
- **Old and new notes coexist.** Lines started before the apply write separate question notes;
  every view treats both shapes alike.
