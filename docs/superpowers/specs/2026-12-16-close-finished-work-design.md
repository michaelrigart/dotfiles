# Closing a session closes its finished work: queue notes and cards

**Status:** In progress

**Sign-off:** pending

**Size:** about 260 lines of non-test code: `queue-merge` 160, the hook 25, settings and
`.chezmoiignore` 15, skill text 55, one checklist row. One increment. The hook runs outside the
sandbox on notes a sandboxed agent can write, so it is a safety boundary.

**Provisioning:** `basecamp-login`

## Summary

- When Michael closes a Claude session, finished work closes by itself: its queue note goes to
  `done` and its Basecamp card moves to Done. Work with an MR is finished once that MR has merged.
- A note gets a new state, `closing`: nothing is left to do in it but the merge or the session's
  close. Only `closing` notes ever close by themselves. `done` then means merged, not "PR open".
- `queue-merge set`, which every line already runs at its PR, writes that state, so no agent has
  to remember it. Work left after the merge gets a note of its own before the PR opens.
- A card closes with the last open note that names it, so shared cards wait for every increment.
- An MR closed without merging, a card with unticked steps and a card that still links another
  open MR close nothing: the note comes back to Michael with the reason.
- Michael's choices: `/clear` is not a close; a session closed before its merge leaves the note
  open; merges waiting on him show in Now; colleagues' cards close too when a queue note names them.

## Mandate

- **Goal.** When Michael closes a session, the work it finished is done: its queue note closes and
  its Basecamp card moves to Done, without him asking. If that work has an MR, it counts as
  finished once the MR has merged. Leftover work has a note of its own.
- **Done when.**
  1. A pass run at session close sets to `done` each `closing` note whose MR has merged, whichever
     session or Mac it came from, and each `closing` note without an MR that belongs to the closed
     session (`tests/queue-merge.test.sh`).
  2. The pass starts on `/exit`, logout and other ends, not on `/clear` or a resume, returns at
     once and finishes after the session is gone (`tests/session-close.test.sh`,
     `tests/claude-settings.test.sh`).
  3. A note's card moves to Done when the pass closes the last open note naming it, and stays
     while another open note names it (`tests/queue-merge.test.sh`).
  4. An MR closed without merging, a card with an unticked step and a card linking another open MR
     close nothing and set the note to `waiting-on-michael` with the reason (same suite).
  5. The only Basecamp calls are `cards show` and `cards done`, each with ids taken by a strict
     pattern: asserted over the stubs' whole call log (same suite).
  6. A forge, login or write that fails leaves the note open and is tried at the next close; a
     second pass changes nothing (same suite).
  7. `queue-merge set` leaves a line's note `closing`, owned by Michael, `Next` naming the merge;
     the `queue`, `wt-line`, `autonomous-run` and `merge-request` skills say the same, and that
     leftover work gets its own note before the PR opens (`tests/agent-instructions.test.sh`).
  8. The trial and the note update under Pre-authorised actions are done, `./tests/run.sh
     --changed` passes on the final commit, and the PR is open against `main`.
- **May touch.** This repository only: `dot_local/bin/executable_queue-merge`,
  `dot_claude/hooks/`, `dot_claude/modify_private_settings.json`, `.chezmoiignore`,
  `dot_claude/skills/{queue,wt-line,autonomous-run}/`, `dot_agents/skills/merge-request/`,
  `.scripts/machine-checklist.tsv`, `.scripts/test-audit/`, `tests/`, `docs/superpowers/`. In the
  vault only `MSB/Queue`: this line's own notes, and the notes of action 2. Not `Queue.base`, not
  other repositories. Nothing is written to Basecamp or a forge but this PR.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.**
  1. The trial, which reads notes, MRs and cards and writes nothing, outside the sandbox:
     `/Users/michael/.local/share/chezmoi-feat-close-on-merge/dot_local/bin/executable_queue-merge
     close --dry-run`
  2. Right before the PR opens, in the notes listed by name under `## Notes to update` in this
     line's own queue note (they are private, so not here): add `PR`, and `Card` where the work has
     a card. A listed note that is `done` while its own MR is still open also gets `State:
     closing`, `Owner: michael` and `Next: "Merge <url>"`. A note that changed since it was listed
     is checked again first; nothing else in a note changes.
- **Decisions I expect to make without you.**
  1. A CLI prints a field or wants a flag other than assumed: I adapt the tool, within the same
     two Basecamp calls.
  2. The trial names a note it cannot read: I fix the tool when the shape is common, else I list
     that note in the final report.
  3. A pinned sentence (`rules.tsv`, `test-audit`) changes: updated in the same commit.
  4. Another branch that touches the settings merges first: I rebase and review again.
  5. A listed note's MR merges before the update: it goes to `done` by hand if nothing else is
     open in it, and its card goes in the final report, since this run moves no card.

## Design

**The state `closing`.** `State` is `todo`, `doing`, `waiting-on-michael`, `closing` or `done`.
`Queue.base` needs no change: its tabs show every note that is not `done`, and Now lists those
Michael owns. `mandate end` needs none either: it refuses only `doing` and `todo`.

**Properties.** `PR` stays on a note once its MR is open, with or without a merge row. New:
`Card`, the Basecamp card's URL, on every note of that piece of work (the item note, each line's
note, the next increment's note), written by the line that creates or takes up the card. Leftover
work gets no `Card`, so it never holds one open.

**`queue-merge set`** (existing call, same arguments). It always records `PR`. The merge row is
written for a safe state as today. Unless the merge line says `hold`, it also writes `State:
closing`, `Owner: michael` and `Next: "Merge <url>"` (`"Check, then merge <url>"` for `check
first`). `sync` clears `Merge`, `Head` and `MergeCommand` and leaves `PR`; `clear` empties all
four, and the line sets `doing` itself when it takes up work again.

**`queue-merge close [--from <dir>] [--dry-run]`** is the pass. One runs at a time per machine (a
file lock, waiting up to two minutes). It reads every note in the queue folder and handles only
those in `closing`, notes with an `Item` first, then the others:

| The note | What happens |
|---|---|
| `PR` is open | nothing |
| `PR` merged | closes |
| `PR` closed without merging | back to Michael: "closed without merging: drop it or redo it?" |
| no `PR`, `Line` empty | closes |
| no `PR`, `Line` is the checkout `--from` lies in, or is gone from this note's machine | closes |
| no `PR`, any other `Line` | nothing: its own session is still open |
| an item note linked by an open note that is `closing` or has a `PR` | nothing yet |

*Closing* a note: when `Card` is set and no other open note names that card, the card is read. If
it is already completed or no longer active, nothing is done to it. An unticked step, or a link in
its description to another MR that is still open, sends the note back to Michael with that reason.
Otherwise `basecamp cards done <id> --in <bucket>` runs. Only then is the note written: `State:
done`, `Next: "Merged <url>"` or `"Done"`, and an emptied merge row. A card step that fails leaves
the note `closing`, with a `Next` that says the MR merged and what failed. A note is read again
before each write and left alone if it changed. The order makes a repeat harmless: a pass that
stopped half way, or one on the other Mac, finds the card completed and closes the note.

`--dry-run` makes the same reads and prints what it would do to each note, writing nothing.

**The hook.** `dot_claude/hooks/executable_session-close.sh`, registered for `SessionEnd` with
matcher `prompt_input_exit|logout|other`. It pins `PATH`, takes `cwd` from the payload, starts
`queue-merge close --from <cwd>` in the background from `/`, and exits 0 at once, silently. The
pass logs to `~/.local/state/queue-merge/close.log`, kept to its last 500 lines.

**Skills.**
- `queue`: the new state and `Card`; a line's note is `closing` from its PR to the merge; work
  that ends without an MR is set to `closing` at the final report, `Next: "Close the session if
  nothing is left"`; the item's last line sets the item note to `closing`. No agent sets a note
  with a `PR` or `Card` to `done`, except when its work moves to a restart line. No agent moves a
  card to Done.
- `queue`, `wt-line`, `autonomous-run`: before the PR opens, each thing someone must still do
  after the merge (a deploy, a hand check, a decision) gets a note of its own, `Item` linking the
  item. `wt-rm` and `chezmoi apply` stay in the final report only. The next increment of shared
  work gets a note with the `Card`, unless the item note already names it.
- `merge-request`: "no move to Done" becomes "it moves to Done by itself".

**Safety.** The hook's pass has Michael's logins and no sandbox, and reads text any agent can
write. So: every id and URL must match a strict pattern; commands run without a shell, from `/`,
so no repository's configuration is read; and `close` asks only `github.com`, `gitlab.com` and
`dev.azure.com`, because `glab` sends its token to whichever host it is given. The worst a forged
note can do is move a card to Done, which an agent can already do directly.

## What was measured (fenrir, 2026-12-01 to 2026-12-16)

- 235 `/exit`s across 239 sessions with a prompt. After each of 50 dotfiles merges, the next
  `/exit` in any session came within 6 minutes (median) and 61 minutes (90%). In all 48 dotfiles
  lines with a merged PR and an exit, the last exit came after the merge.
- 31 of 180 `/exit`s in a line's checkout were followed by more work there, which is why an exit
  closes only what was reported finished.
- A process a `SessionEnd` hook started in the background outlived the session, replaced an
  existing vault note and had working `gh`, `glab`, `az` and `basecamp` logins. Not yet tried on
  hercules.

## Tests

`queue-merge` against stubs of the four CLIs, one case per row of the table above, and: two
increments sharing a card (first merge keeps it, second closes it); an item note closing in the
same pass as its last line; a returned line holding its item note; a card already completed; each
read and write failing; a note changed mid-pass; a second pass that changes nothing; a GitLab host
other than `gitlab.com` never asked; a malformed card URL never used; `--dry-run` leaving every
file byte for byte and calling no `cards done`; `set` on safe, `check first` and `hold` states.
`session-close`: returns under a second with a slow stub, the stub still finishes, the payload's
directory is passed, a broken payload is silent. `hook-path` covers the new hook by itself.
`mandate`: a `closing` note lets `end pr` through.

## After merge

1. Merge, pull and apply on fenrir, then on hercules. Sessions started after that use the hook.
2. Leftover note: after the first Viu More merge, check that its card moved to Done and its note
   closed, once per Mac (`close.log` says what the pass did).

## Risks

- **iCloud lag:** a note written on the other Mac may not have arrived, so a card could close
  early. The card's own MR links catch the case where that MR is open. Moving a card back is one
  step.
- **A session that dies without its hook** (a crash): the next close of any session handles its
  MR work; work without an MR closes once the checkout is gone, or stays visible in Now.
- **An expired Basecamp login** closes nothing with a card: each such note says so in Now.
- **Lines already running** finish under the old rules and may still set `done` at their PR.

## Rejected

- Passing at session start (next one 39 minutes after a merge, median; 194 at 90%) or at every
  prompt (faster, but a session's close is what Michael calls done).
- A LaunchAgent: macOS refuses it overwriting vault notes it did not create.
- Closing every note whose MR merged, whatever its state: it would hide work still open there.
- Closing on every `/exit`, finished or not: one in six would be too early.
- Scanning the Basecamp projects for cards no note names: those are colleagues' own work.
- A separate tool: it would repeat `queue-merge`'s note and forge code.
