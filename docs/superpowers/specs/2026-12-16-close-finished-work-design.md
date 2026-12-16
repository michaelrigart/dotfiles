# Closing a session closes its finished work: queue notes and cards

**Status:** Implemented — the pull request from branch `feat/close-on-merge`

**Sign-off:** Michael, 2026-12-16, in the line's own pane: "I follow your recommendations", to the
question whether he signs this spec, the update of the 13 notes and the read-only trial included,
as presented at `7abbc91`, after the spec review approved it in its sixth round.

**Size:** about 290 lines of non-test code: `queue-merge` 190, the hook 25, settings and
`.chezmoiignore` 15, skill text 55, one checklist row. One increment. The hook runs outside the
sandbox on notes a sandboxed agent can write, so it is a safety boundary.

**Provisioning:** `basecamp-login`

## Summary

- When Michael closes a Claude session, finished work closes by itself: its queue note goes to
  `done` and its Basecamp card moves to Done. Work with an MR is finished once that MR has merged.
- A note gets a new state, `closing`: nothing is left to do in it but the merge or the session's
  close. Only `closing` notes ever close by themselves. `done` then means merged, not "PR open".
- `queue-merge` writes that state when a line's PR opens or work without an MR is reported
  finished, so no agent has to remember it. Work left after the merge becomes a queue item of its
  own before the PR opens.
- A card closes with the last open note that names it, so shared cards wait for every increment.
- An MR closed without merging closes nothing: the note comes back to Michael. A card with an
  unticked step, or linking another open MR, waits; its note says why and closes once that clears.
- Michael's choices: `/clear` is not a close; a session closed before its merge leaves the note
  open; merges waiting on him show in Now; colleagues' cards close too when a queue note names them.

## Mandate

- **Goal.** When Michael closes a session, the work it finished is done: its queue note closes and
  its Basecamp card moves to Done, without him asking. If that work has an MR, it counts as
  finished once the MR has merged. Leftover work is a queue item of its own.
- **Done when.**
  1. A pass run at session close sets to `done` each `closing` note whose MR has merged, whichever
     session or Mac it came from, and each `closing` note without an MR that the closed session
     reported finished (`tests/queue-merge.test.sh`).
  2. The pass starts on `/exit`, logout and other ends, not on `/clear` or a resume, returns at
     once and finishes after the session is gone (`tests/session-close.test.sh`,
     `tests/claude-settings.test.sh`).
  3. A note's card moves to Done when the pass closes the last open note naming it, and stays
     while another open note names it (`tests/queue-merge.test.sh`).
  4. An MR closed without merging sets the note to `waiting-on-michael`. A card with an unticked
     step or another open MR stays, its note stays `closing` with the reason, and both close at
     the first pass after that clears (same suite).
  5. The only Basecamp calls are `cards show` and `cards done`, each with ids taken by a strict
     pattern: asserted over the stubs' whole call log (same suite).
  6. A forge, login or write that fails leaves the note open and is tried at the next close; a
     second pass changes nothing (same suite).
  7. `queue-merge set` leaves a line's note `closing`, owned by Michael, `Next` naming the merge, a
     later `hold` or `clear` takes it out of `closing` in the same write, and the `queue`,
     `wt-line`, `autonomous-run` and `merge-request` skills say the same, and that leftover work
     becomes its own item before the PR opens (same suite, `tests/agent-instructions.test.sh`).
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
  1. After action 2, the trial: it reads notes, MRs and cards and writes nothing, unsandboxed:
     `/Users/michael/.local/share/chezmoi-feat-close-on-merge/dot_local/bin/executable_queue-merge
     close --dry-run`
  2. Once the tool passes its suite, in the 13 notes under `## Notes to update` in this line's own
     queue note (private, so not named here; the sha256 of that section's `- ` lines, each ending in
     a newline, is `71209a8d7516e9f20dbf87b64bfb08f00175639dfe3cbe9b3a6fe623c3b3cca0`):
     add `PR` and `Card` as listed. The four listed as done while their MR was still open also get
     `State: closing`, `Owner: michael` and `Next: "Merge <url>"`, merged by then or not, and an
     after-merge step such a note names gets a note of its own. Nothing else in a note changes.
- **Decisions I expect to make without you.**
  1. A CLI prints a field or wants a flag other than assumed: I adapt the tool, within the same
     two Basecamp calls.
  2. The trial names a note it cannot read: I fix the tool when the shape is common, else I list
     that note in the final report.
  3. A pinned sentence (`rules.tsv`, `test-audit`) changes: updated in the same commit.
  4. Another branch that touches the settings merges first: I rebase and review again.
  5. The digest does not match: I update no listed note and say so in the final report. It matches
     but a listed note no longer fits its line: I skip that note and list it there.

## Design

**The state `closing`.** `State` is `todo`, `doing`, `waiting-on-michael`, `closing` or `done`.
`Queue.base` needs no change: its tabs show every note that is not `done`, and Now lists those
Michael owns. `mandate end` needs none either: it refuses only `doing` and `todo`.

**Properties.** `PR` stays on a note once its MR is open, with or without a merge row. New:
`Card`, the Basecamp card's URL, on every note of that piece of work (the item note, each line's
note, the next increment's note), written by the line that creates or takes up the card. Leftover
work gets no `Card`, so it never holds one open. New: `Pane`, `<machine>/<terminal>` of the session
that reported work without an MR finished (its session id outside the Herdr app) and the time it
did; a terminal outlives `/clear`. Only `queue-merge` writes `PR` and `Pane`. `Item` marks a note
as part of that item; leftover work is an item itself, so its `Item` is empty and its body links
where it came from.

**Entering and leaving `closing`.** Each is one write of all the properties it changes.
- `set` (same arguments) always records `PR`, and writes the merge row for a safe state as today.
  It also writes `State: closing`, `Owner: michael` and `Next: "Merge <url>"` (`"Check, then merge
  <url>"` for `check first`); for a `hold`, whatever the state was, `State: waiting-on-michael` and
  `Next: "Hold: <reason> (<url>)"`, so a parked stacked line can end its mandate.
- `finish <note>`, new, for work without an MR: `closing`, `Owner: michael`, `Pane`, and `Next:
  "Close the session if nothing is left"`. It refuses a note with a `PR`.
- `--last` on either says this was the item's last line: the note `Item` links is set to `closing`
  first, then the line's own, so a run that stops between the two is repeated without loss.
- `clear`, for taking work up again: `State: doing`, `Owner: agent`, and `Merge`, `Head`,
  `MergeCommand` and `Pane` emptied. `PR` stays. `sync` empties the first three only.

**`queue-merge close [--dry-run]`** is the pass. One runs at a time per machine (a file lock,
waiting up to two minutes). It reads every note in the queue folder and handles only those in
`closing`, notes with an `Item` first. A note that any open note has as its `Item` waits, whatever
its row says:

| The note | What happens |
|---|---|
| `PR` is open | nothing |
| `PR` merged | closes |
| `PR` closed without merging | `waiting-on-michael`: "not merged: drop it or redo it?" |
| no `PR`, its `Pane` ended after the time in it | closes |
| no `PR`, any other `Pane` | nothing: its own session is still open |
| neither | closes |

An ended pane is a file of its own in `~/.local/state/queue-merge/ended/`, holding the pane and the
time. The hook writes it before it starts the pass, and the pass removes it once it has read every
note and no `closing` one matches. So a pass that failed, or gave up on the lock, loses nothing: the
next one on that Mac finds the file. A later session in the same terminal does not match it: it
finishes later.

*Closing* a note: when `Card` is set and no other open note names that card, the card is read. If
it is already completed or no longer active, nothing is done to it. If it has an unticked step, or
its description links another MR that is still open, the note stays `closing` and its `Next` says
so. Otherwise the note and the folder are read again, and if the note is unchanged and still no
open note names the card, `basecamp cards done <id> --in <bucket>` runs. Only then is the note
written: `State: done`, `Next: "Merged <url>"` or `"Done"`, and an emptied merge row. A card step
that fails leaves the note `closing`, with a `Next` that says what failed. The order makes a repeat
harmless: a pass that stopped half way, or one on the other Mac, finds the card completed and
closes the note. `--dry-run` makes the same reads and prints what it would do, writing nothing.

**The hook.** `dot_claude/hooks/executable_session-close.sh`, registered for `SessionEnd` with
matcher `prompt_input_exit|logout|other`. It pins `PATH`, writes the ended pane (`HC_TERMINAL_ID`,
else the payload's session id), starts `queue-merge close` in the background from `/`, and exits 0
at once, silently. The pass logs to `close.log` beside `ended/`, kept to its last 500 lines. A
headless session (`claude -p`, as `review` runs it) inherits the terminal of the session that
started it, so the hook leaves it alone.

**Skills.**
- `queue`: the new state, `Card` and `Pane`; a line's note is `closing` from its PR to the merge;
  work that ends without an MR runs `queue-merge finish` at the final report; the item's last line
  passes `--last`. No agent sets a note with a `PR` or `Card` to `done`, except when its work moves
  to a restart line. No agent moves a card to Done.
- `queue`, `wt-line`, `autonomous-run`: before the PR opens, each thing someone must still do
  after the merge (a deploy, a hand check, a decision) becomes a queue item of its own, without
  `Item` or `Card`. `wt-rm` and `chezmoi apply` stay in the final report only. The next increment
  of shared work gets a note with the `Card`, unless the item note already names it.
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
- 31 of 180 `/exit`s in a line's checkout were followed by more work there.
- A process a `SessionEnd` hook started in the background outlived the session, replaced an
  existing vault note and had all four logins. Not yet tried on hercules.

## Tests

`queue-merge` against stubs of the four CLIs, one case per row of the table above, and:
- two increments sharing a card (first merge keeps it, second closes it); an item note closing in
  the same pass as its last line, and waiting for a line that was returned or taken up again,
  with and without a merged `PR` of its own; a card already completed;
- a step ticked, and a linked MR merged, between two passes, with and without an MR of its own;
- each read and write failing (a note that cannot be read too), and the lock held past its wait,
  each followed by a pass from another pane that closes the note; the note, or a second note naming
  the card, changed while the card is read (no `cards done`); a second pass that changes nothing; a
  new session finishing in a pane whose earlier exit is still pending;
- a GitLab host other than `gitlab.com` never asked; a malformed card URL never used; `--dry-run`
  leaving every file byte for byte and calling no `cards done`;
- `set` on safe and `check first`, and on `hold` from `doing` and from `closing`; `clear`; `finish`;
  `--last` with the line's own write failing, then repeated.

`session-close`: returns under a second with a slow stub, the stub still finishes, the pane is
recorded with and without `HC_TERMINAL_ID`, a broken payload is silent. `hook-path` covers the new
hook by itself. `mandate`: a `closing` note lets `end pr` through.

## After merge

1. Merge, pull and apply on fenrir, then on hercules. Sessions started after that use the hook.
2. An item of its own: after the first merge with a card on each Mac, check that the card and its
   note closed (`close.log` says what the pass did).

## Risks

- **iCloud lag:** a note written on the other Mac may not have arrived, so a card could close
  early. The next increment's note is written before the PR opens, so the sync has from there to
  the merge; the card's own MR links are a second check. Moving a card back is one step.
- **Two Macs at once**, or a line reopening between the last read and the end of the move, up to
  30 seconds while Basecamp answers (the same as reopening right after it): not locked across
  Macs. The same card is moved to Done twice, or has to be moved back. On one Mac `queue-merge`
  locks the folder around each write; a note saved in Obsidian in that same instant is not held
  back, as with `set` and `sync` today.
- **A session that dies without its hook** (a crash): the next close of any session handles its
  MR work. Its work without an MR stays in Now until `finish` runs again in another session.
- **An expired Basecamp login** closes nothing with a card: each such note says so in Now.
- **Lines already running** finish under the old rules and may still set `done` at their PR.

## Rejected

- A pass at session start (39 minutes after a merge, median; 194 at 90%) or at every prompt
  (faster, but a session's close is what Michael calls done).
- A LaunchAgent: macOS refuses it overwriting vault notes it did not create.
- Closing whatever its state, at the merge or at `/exit`: it hides work still open, and one exit
  in six came too early.
- Scanning Basecamp for cards no note names (colleagues' own work); a lock shared by both Macs.
- A separate tool: it would repeat `queue-merge`'s note and forge code.

## Decisions made without you

1. **One pull request, although the change outgrew its estimate.** Counted as the estimate was,
   skill text included, it is about 560 lines against about 290 (`queue-merge` about 390 against
   190, skill text about 120 against 55, the hook 40 against 25), past the half again at which a
   run splits. Options: (a) split it, the tool first, then the hook, the settings and the skills;
   (b) keep one. Taken: (b). The state, the pass and the hook are only useful together; split, the
   first part would change nothing Michael sees, and he would merge and apply twice on both Macs,
   with a second review in between. The whole is still near the few hundred lines an increment
   aims for. To reverse: close the pull request and say so; `queue-merge` and its suite then go
   first, the rest in a second one.
2. **A headless session is not a close.** `claude -p`, as `review` runs it, ends with the same
   event and inherits the terminal of the session that started it, so it would close that
   session's notes while it is still open. Options: (a) unset the terminal in `review`, outside
   `May touch`; (b) have the hook skip headless sessions. Taken: (b), because it keeps the rule in
   one place, for every headless session. It was built first (`dce6811`, in a review round) and
   recorded here only afterwards. To reverse: remove that line from the hook and its case from
   `tests/session-close.test.sh`.
3. **Held, owed, dropped and restarted work.** The signed design has no way out for a note that a
   `hold` left `waiting-on-michael` while its PR merged, or for an item note that `--last` set to
   `closing` when the work is then dropped: the pass would move its card. Options: (a) leave both
   to Michael; (b) a command for each. Taken: (b), with the commands there are: `set` with `check
   first` on the held note, and `clear`, which now also takes back a `closing` item note. A review
   still owed counts as a `hold`, so its note waits too. `done` is also set by hand for dropped
   work, and a restart line's note exists before the old one goes to `done`. What becomes of the
   item of a dropped line is Michael's answer, and its note waits on him until then, which
   `--last` leaves alone: two review rounds each found a case that rules for the agent had missed.
   Built in review rounds (from `248314e` and `7faa04f` on) and recorded here afterwards. To
   reverse, all together: everything the `queue`, `autonomous-run`, `wt-line` and `merge-request`
   skills say about held, owed, dropped, restarted and unfinished work, with its pins; and in
   `queue-merge` the `closing` case of `clear` and the `waiting-on-michael` case of `--last`, with
   their help text and tests.

## Actions performed

- Action 2, the update of the 13 notes: started 2026-12-16 23:26. Done: the digest matched, 13 of 13
  notes still fitted their line and were written, none skipped, and only the planned properties
  differ. One of the four had merged meanwhile. Three notes hold what the four left for after their
  merge.
- Action 1, the trial: started 2026-12-16 23:26. Done, exit 0: it read every note, and of the four
  `closing` ones it would close the one whose PR has merged, left two whose MR is open and one that
  waits for its next increment, as the table says. The merged one's card was already done or
  inactive, so it moved none. It wrote nothing.
