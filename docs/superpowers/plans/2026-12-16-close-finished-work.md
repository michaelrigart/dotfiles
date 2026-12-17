# Closing a session closes its finished work: implementation plan

**Status:** Implemented (the pull request of branch `feat/close-on-merge`). Completed: do not run it
again.

> **For agentic workers:** run this with the `plan-run` skill. Steps use checkbox (`- [ ]`) syntax.

**Goal:** when Michael closes a Claude session, finished work closes by itself: its queue note goes
to `done` and its card moves to Done, once merged when it has an MR.

**Architecture:** `queue-merge` gains the state `closing` (written by `set` and a new `finish`) and
the pass `close`, which reads the queue folder, asks the forges and Basecamp, and closes what is
finished. A `SessionEnd` hook records the ended pane and starts that pass in the background. The
skills say who writes what.

**Tech Stack:** Python 3.9 (`/usr/bin/python3 -I`, standard library), bash, `gh`, `glab`, `az`,
`basecamp`.

**Spec:** `docs/superpowers/specs/2026-12-16-close-finished-work-design.md`. Read both; the spec
holds the table of cases, the reasons and the mandate.

## Global Constraints

- No new dependency; nothing newer than Python 3.9 in `queue-merge`.
- The only Basecamp calls: `basecamp cards show <id> --in <bucket> --no-comments --json` and
  `basecamp cards done <id> --in <bucket> --json`. The only forge calls: the three reads there are.
- Every id and URL taken from a note or a card matches a strict pattern first. No shell. Every
  command runs with `/` as its directory. `close` asks only `github.com`, `gitlab.com` and
  `dev.azure.com`; `set` and `sync` keep their hosts.
- This repository is public: fixtures use `Org/repo`, `grp/sub/repo`, card `789` in bucket `456`.
- Suites run against stubs with `HOME` and `QUEUE_DIR` in a temporary folder; none reaches a real
  queue folder, forge or Basecamp.
- Files outside the mandate's `May touch` stay as they are (`mandate` and `Queue.base` included).

## Review Focus

1. The link in a card's HTML is escaped, or stands in both `content` and `description`: it is
   recognised, and asked once (Task 2, test 12).
2. A note's name holds an accent and its `Item` link is written in the other Unicode form: it still
   counts as that item (Task 2, test 4).
3. The Mac is offline at `/exit`: every note stays as it was, the ended pane is kept, and the next
   close finishes the work (Task 2, test 8).
4. A `PR` that is no URL of a known forge, or a `Card` that is no card link: never put in a command,
   the note stays (Task 2, tests 9 and 11).
5. A run ends without a PR after `clear`: `clear` now says `doing`, so the note's end state is
   written after it, or `mandate end` refuses (Task 4, skill text).

## File Structure

| File | Responsibility |
|---|---|
| `dot_local/bin/executable_queue-merge` | the state `closing`, `finish`, `--last`, the pass `close` |
| `dot_claude/hooks/executable_session-close.sh` | records the ended pane, starts the pass |
| `dot_claude/modify_private_settings.json`, `.chezmoiignore` | register and deploy the hook |
| `dot_claude/skills/{queue,wt-line,autonomous-run}/SKILL.md`, `dot_agents/skills/merge-request/SKILL.md` | who writes what, when |
| `.scripts/machine-checklist.tsv` | the row `basecamp-login` |
| `tests/queue-merge.test.sh`, `tests/session-close.test.sh` (new), `tests/claude-settings.test.sh`, `tests/mandate.test.sh`, `tests/fixtures/agent-instructions/rules.tsv`, `tests/subjects/*.tsv` | the proofs |

---

### Task 1: the state `closing` in `set`, `clear` and `sync`, and `finish`

**Depends on:** nothing.

**Files:** modify `dot_local/bin/executable_queue-merge`; test `tests/queue-merge.test.sh`.

**Interfaces, produced:**
- `CLEARED = {"Merge": "", "Head": "", "MergeCommand": ""}`: `PR` is no longer cleared.
- `Note.render(new, add)` and `settle(path, seen, new, add, own=False)`: `add` is the collection of
  keys that may be added when the note lacks them. `seen` is the four-value row as today, or the
  note's `lines`, in which case any change to the note counts as a change.
- `call(cmd)` runs with `cwd="/"`.
- `link(value) -> str`: the note name a `[[name]]`, `[[name|alias]]` or `[[folder/name#head]]`
  links, `""` for anything else.
- `stamp() -> str`: the epoch time with six decimals, `1797457512.123456`, so two sessions of one
  terminal never share one. `PANE`: matches `<id> <stamp>`, the id of `[A-Za-z0-9._/-]`.
- Command line: `set [--last] <note> <pr-url> <head> <merge-line>`, `finish [--last] <note>`,
  `clear <note>`, `sync`.

**Values:**

| Call | State | Owner | Next | Other |
|---|---|---|---|---|
| `set`, safe line, PR open at that head | `closing` | `michael` | `Merge <url>` | the row, as today |
| `set`, `hold: <reason>[; then check first: …]` | `waiting-on-michael` | `michael` | `Hold: <reason> (<url>)` | row emptied, `PR` |
| `set`, anything else (`check first`, the forge disagrees or cannot be read) | `closing` | `michael` | `Check, then merge <url>` | row emptied, `PR` |
| `finish` | `closing` | `michael` | `Close the session if nothing is left` | `Pane` |
| `clear` | `doing` | `agent` | unchanged | `Merge`, `Head`, `MergeCommand`, `Pane` emptied when present |
| `--last`, the note `Item` links, written first | `closing` | `agent` | `Closes with its last line` | - |

`set`'s exit codes and messages stay. An item note that is `done` is left alone by `--last`; an
empty `Item` makes `--last` do nothing more; an `Item` that links no readable note in the folder is
refused (exit 2) before anything is written. The item note is `agent`'s, so Now shows one entry per
merge. `finish` needs no `Line` (an item worked on without a line has none) and refuses a note with
a `PR`, and a session with neither `HC_TERMINAL_ID` nor `CLAUDE_CODE_SESSION_ID`. `clear` accepts a
note with a `Line` or a `Pane`.

- [x] **Step 1: change the tests that pin the old rule.** `cleared()` checks `Merge`, `Head` and
  `MergeCommand` only. Section 3's "byte for byte unchanged" cases of `set` on a note without the
  keys become: `PR`, `State`, `Owner`, `Next` as in the table, no `Merge`, `Head` or `MergeCommand`
  key added, every other byte kept. The `sync` and `clear` cases also assert that `PR` stays.
  Section 7's `clear` on a note without the keys, and every later byte comparison after a `clear`
  (the comment, CRLF, folded and quoted-key cases), allow exactly `State: doing` and `Owner: agent`.
  The fixtures that use `clear` to build what `sync` should find already written (`m2.md`, `m3.md`)
  empty the three values themselves.
- [x] **Step 2: add a section for the new behaviour.** One case per row of the table, read back with
  `val`: both safe lines; `check first: suite 9/10`; `hold: waiting for "A"; then check first: x`
  from `doing` and from `closing`, its `Next` being `Hold: waiting for "A" (<url>)`; an open PR at
  another head and a forge that fails (exit 2) giving `Check, then merge <url>`; `finish` with
  `HC_TERMINAL_ID=t1` giving `Pane` `<hostname -s>/t1 <stamp>` and, without it,
  `CLAUDE_CODE_SESSION_ID`; with neither: exit 2, unchanged; `finish` on a note with a `PR`: exit
  2, unchanged; `finish` on a note without a `Line`; `clear` after `finish` and after `set`.
  `--last`: the item note becomes `closing` and only its three keys change; the line's own write
  failing (a `gh` hook that replaces the note) leaves the item `closing`, and the same call again
  completes it; an `Item` that links no note: exit 2, nothing written; an empty `Item`: the note
  itself is written; a `done` item note is unchanged.
- [x] **Step 3: run `./tests/queue-merge.test.sh`:** the new cases FAIL, the rest pass.
- [x] **Step 4: implement,** the docstring and `USAGE` included.
- [x] **Step 5: run it again:** `failed: 0`.
- [x] **Step 6: commit:** `queue-merge: keep finished work in closing until its merge`.

### Task 2: the pass, `queue-merge close [--dry-run]`

**Depends on:** Task 1 (`render`, `settle`, `link`, `stamp`, `PANE`, `call`).

**Files:** modify `dot_local/bin/executable_queue-merge`; test `tests/queue-merge.test.sh`.

**Interfaces, produced** (Task 3 relies on these):
- State folder `~/.local/state/queue-merge/`: `lock`, and `ended/<any name>`, each file one line
  `<pane> <stamp>`. `QUEUE_LOCK_WAIT` (seconds, default 120) is for the suite.
- All output goes to stderr, one line per note it decides on, under a first line with the stamp.
  Exit 0; 1 when a note, forge, card or write failed; 2 when there is no queue folder or the lock
  was not free in time.

**How it decides.** The order is the spec's. Where the spec leaves a detail open:
- A note is open unless its `State` is `done`. A note it cannot read (an I/O error, a link, a block
  `Note.odd` names, or an unreadable `State`, `Item`, `PR`, `Card` or `Pane`) is named. While there
  is one, a `closing` note that has a `Card`, or no `Item`, stays, with `Next: Not closed: "<name>"
  cannot be read`: that note might name the same card or be one of its lines.
- A pane has ended when a file in `ended/` has the same id and a stamp after the note's.
- Another open note names a card when the number after `/cards/` in its `Card` is that card's id.
- Only the ended files read when the pass began may go, and only after a second reading of the
  folder in which every note could be read and no `closing` note without a `PR` matches them.
- `status` other than `active`, or `completed` true, means nothing is done to the card. An answer
  whose `id`, `completed`, `status` or `steps` is not of the expected kind is a failure.
- A linked MR is each distinct URL of the three patterns in the unescaped `content` and
  `description`, on the three hosts. One that cannot be read is a failure.
- A reason to stay is written as `Next`, with `Owner: michael`: `Tick the card's open step, or
  close the card: <card url>`; `Waits for <mr url>, linked on its card`; `Card not closed: <what
  failed>; tried again when a session closes`. A forge that fails on the note's own `PR`, or a `PR`
  it may not ask, changes nothing in the note and is only logged.
- **One rule for anything that changes meanwhile.** `standing(root, entry)` is what a decision
  rests on, from one reading of the folder: the note's every byte, the open note that has it as its
  `Item` (or none), whether another open note names its card, and the unreadable note that stops it
  (or none). The pass takes it before it asks a forge or Basecamp, decides on it, and takes it again
  right before its first write or `cards done`. When the two differ in anything, it does nothing
  with that note until the next pass, which starts from the new situation.
- So a card that is shared, before and after, stays where it is and the note closes without a
  Basecamp call; a card that is not shared is checked and moved.
- Closed without merging: `State: waiting-on-michael`, `Owner: michael`, `Next: Not merged: drop it
  or redo it? (<url>)`, row emptied.
- `--dry-run` takes no lock and creates nothing. A note it would close counts as closed for the
  notes after it. Its lines start with `would`.

**Tests,** a new section with `HOME` in the temporary folder, `basecamp` as a fourth copy of the
stub, and a helper that runs a pass and one that writes an ended pane. Each asserts the note's
`State` and `Next` and the calls in the stub's log:

- [x] **Step 1: write them.**
  1. One case per row of the spec's table, for GitHub, GitLab and Azure where it has a `PR`; notes
     in `doing`, `todo`, `waiting-on-michael` and `done` with a merged `PR` stay byte for byte.
  2. Two increments share a card: the first merge closes its note without any Basecamp call, the
     second calls `cards done 789 --in 456` once; both merged before one pass: that pass closes
     both and moves the card once. An open note with card 321 in bucket 789 does not
     hold card 789.
  3. An item note with the card closes in the same pass as its last line; it waits while another
     line with that `Item` is `doing` or `waiting-on-michael`, with and without a merged `PR`.
  4. The same with an accented name, the link in the other Unicode form.
  5. The card is completed, or `trashed`: no `cards done`, the note closes.
  6. An open step: the note stays `closing` and says so; ticked, the next pass closes both. The
     same for a linked MR that is open, then merged. Each with and without a `PR` of the note's own.
  7. The lock is held past `QUEUE_LOCK_WAIT=1`: exit 2, nothing changed, the ended file kept; the
     next pass, from another pane, closes the note.
  8. Each of these fails once, then works for a pass from another pane: the PR read, `cards show`
     (exit 1, no JSON, another id), `cards done` (exit 1, `ok` false), a linked MR's read, the
     note's write (folder mode 555), another note that cannot be read.
  9. A GitLab host other than `gitlab.com` and a `PR` that is not a URL: no call, note unchanged.
  10. Something changes during a read, and that pass writes nothing and calls no `cards done`, while
      the next one does what the new situation asks. During `cards show`: the note itself; a second
      open note that names the card appears. During the PR read: an open note with this one as its
      `Item` appears (no card involved); the only other note that named the card goes to `done`,
      and the next pass moves the card.
  11. `Card` values that are not card links (`;id`, another host, a to-do link, `../`): no Basecamp
      call; the note stays and says so.
  12. A linked open MR escaped in the HTML and present in both fields: found, read once.
  13. A second pass over everything above changes no byte and makes no `cards done`.
  14. Ended panes: a stamp before the note's, or equal to it, does not match; a matched file is
      removed once its note closed, and an unmatched one too; it survives a pass in which the note
      it matches cannot be read, and closes that note at the next one; a malformed file closes
      nothing.
  15. `--dry-run` over a folder with every case: every file byte for byte as it was, `ended/` too,
      no `lock` made, no `cards done`, and it names the item note as one it would close.
  16. Over the suite's whole call log: every `basecamp` line is one of the two calls with digits
      only; no line of a `close` names `gitlab.example.com`; every command ran in `/` (the stub
      logs its directory).
- [x] **Step 2: run the suite:** the new cases FAIL (`usage`).
- [x] **Step 3: implement `cmd_close(qdir, dry) -> int`** and its helpers in `queue-merge`.
- [x] **Step 4: run the suite:** `failed: 0`. Then the revert check on the guards that matter most:
  with the second `standing` removed, test 10 fails; with the host limit removed,
  test 9 fails.
- [x] **Step 5: commit:** `queue-merge: close finished notes and their cards`.

### Task 3: the hook

**Depends on:** Task 2 (`close`, the `ended/` format).

**Files:** create `dot_claude/hooks/executable_session-close.sh` (mode 755),
`tests/session-close.test.sh` (mode 755), `tests/subjects/session-close.tsv`; modify
`dot_claude/modify_private_settings.json`, `.chezmoiignore`, `tests/claude-settings.test.sh`,
`tests/subjects/hook-path.tsv`.

The hook pins `PATH` as the others do, with `umask 077`. To a new file in
`~/.local/state/queue-merge/ended/` it writes `<hostname -s>/$HC_TERMINAL_ID <stamp>` (the stamp is
bash 5's `EPOCHREALTIME`, with a point whatever the locale), or the payload's `session_id` when
there is no `HC_TERMINAL_ID`; an id with a character outside `[A-Za-z0-9._/-]` is not written. Then
it starts, in the background, from `/`, deaf to HUP and with no open descriptor of the session:
`$HOME/.local/bin/queue-merge close`, output appended to `close.log`, then that log cut to its last
500 lines in place. It prints nothing and exits 0 whatever happens.

- [x] **Step 1: write `tests/session-close.test.sh`,** with a `queue-merge` stub in the temporary
  `HOME` that sleeps 2 s, then records its arguments and directory: the hook returns in under a
  second with exit 0 and no output; the stub finishes after it, called with `close`, from `/`; the
  ended file holds the pane and a stamp, with `HC_TERMINAL_ID` and with only `session_id`; a broken
  payload, an empty one and an id with a newline are silent, write no bad pane and still start the
  pass; a missing `queue-merge` is silent; a log of 600 lines ends at 500, the stub's output last;
  the file the hook wrote is one the real `queue-merge close` accepts (the source's tool, an empty
  queue folder: the ended file is gone afterwards).
- [x] **Step 2: pin the registration** in section N of `tests/claude-settings.test.sh`: one
  `SessionEnd` entry, matcher `prompt_input_exit|logout|other`, command `/opt/homebrew/bin/bash
  $HOME/.claude/hooks/session-close.sh`, timeout 10. Add the hook to `tests/subjects/hook-path.tsv`
  (`bash`, `-`) and the new suite's own map (`own,guard`).
- [x] **Step 3: run `./tests/run.sh session-close claude-settings hook-path`:** the new cases FAIL.
- [x] **Step 4: implement** the hook, its settings entry and `!.claude/hooks/session-close.sh`.
- [x] **Step 5: run them again:** every suite passes, and `command chezmoi --source <checkout> cat
  ~/.claude/hooks/session-close.sh` prints the hook.
- [x] **Step 6: commit:** `Close finished work when a session ends`.

### Task 4: the skills, the checklist row and the pins

**Depends on:** Tasks 1 and 2 (the commands the skills name).

**Files:** modify the four skills, `tests/fixtures/agent-instructions/rules.tsv`,
`.scripts/machine-checklist.tsv`, `tests/mandate.test.sh`.

- [x] **Step 1: change the pins first** (`rules.tsv`): `q-prop-state`, `q-prop-pr`,
  `q-merge-writer`, `q-line-note`, `q-queue-merge`, `q-basecamp`, `ar-end`, `wl-check-live`,
  `mr-basecamp-card`, and new rows for `Card`, `Pane`, finished work without an MR, and leftover
  work in `queue`. In `tests/mandate.test.sh`, Q3's loop also covers `closing`.
- [x] **Step 2: run `./tests/run.sh agent-instructions mandate provisioning`:** the changed pins and
  the two `basecamp-login` cases FAIL; `closing` already passes in `mandate`.
- [x] **Step 3: edit the skills** to say what the spec's Skills section lists, and:
  - `queue`: the properties table gains `Card` and `Pane`; `PR` stays once the MR is open; `Merge`,
    `PR`, `Head`, `MergeCommand` and `Pane` are written only by `queue-merge`; `State: closing` and
    `done` are written by `set`, `finish` and the pass; a restart line's predecessor is the one
    exception, set to `done` by hand.
  - `autonomous-run`, The end of a run: with a PR, `queue-merge set` is the note's end state; with
    none, `queue-merge clear` first when the note has a merge row, then the state; leftover work
    gets its own item before the PR opens.
  - `wt-line`, Check before listing: the same, shorter.
- [x] **Step 4: add the row** `basecamp-login` right after `forge-logins` in
  `.scripts/machine-checklist.tsv`: machines `all`, by `you`, step `basecamp auth login, in the
  desktop login`, verify `/usr/bin/timeout 10 basecamp auth status --json 2>/dev/null |
  /usr/bin/jq -e '.data.authenticated == true' >/dev/null`.
- [x] **Step 5: run them again, with `machine-check` and `agent-skills`:** all pass.
- [x] **Step 6: commit:** `Skills: finished work closes by itself`.

### Task 5: the two pre-authorised actions

**Depends on:** Tasks 1 to 4, and their reviews.

- [x] **Step 1: run `./tests/queue-merge.test.sh`** on the commit: `failed: 0`.
- [x] **Step 2: action 2.** Commit "started" under `## Actions performed` in the spec. Check the
  digest as the mandate says. For each listed note, read its current properties and the MR's state
  first, and skip and list it when it no longer fits its line: one of the four that is no longer
  `done`, one of the others that is no longer open, a `PR` or `Card` that holds something else.
  Then add `PR` and `Card`, and for the four also `State`, `Owner` and `Next`, with `settle`'s rule
  (the note is unchanged since it was read). Compare each note before and after: no other line
  differs.
  Write the notes for after-merge steps. Commit the outcome, in counts only: the list is private.
- [x] **Step 3: action 1, the trial,** with "started" committed before it and the outcome after it.
  Read its output against the notes: each line is what the spec's table says for that note.
- [x] **Step 4:** a common shape it cannot read, or a CLI that answers otherwise: a failing test in
  `tests/queue-merge.test.sh` first, then the fix. The action is not run again: the fix is proven
  against a fixture of the same shape.

### Task 6: finish

**Depends on:** Task 5.

- [x] **Step 1:** write the after-merge item of the spec in the queue (no `Item`, no `Card`).
- [x] **Step 2:** run the hook once as it will run, with a scratch `HOME` and `QUEUE_DIR` and the
  stubs, and read `close.log`; run `change-facts origin/main...HEAD` and compare with the estimate.
- [x] **Step 3:** commit the spec's `Status: Implemented` and this plan's ticked steps.
- [x] **Step 4:** on that commit: `./tests/run.sh --changed`, the final whole-branch review
  (`sp-architect`) and the pre-merge review. A fix is a new commit and gets all three again.
- [x] **Step 5:** push and open the PR; its number goes in the PR and the queue, not in a commit
  after the review.
