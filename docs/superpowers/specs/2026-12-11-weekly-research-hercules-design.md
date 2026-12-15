# Weekly research on hercules: daily retry, Queue items

**Status:** Implemented

**Sign-off:** Michael, 2026-12-11, in the line's own pane: "go", to this spec as presented at
`78fb00a`. Codex approved it in round 5 (xr-1796947693-a161e878).

**Size:** about 85 lines of non-test code, in one increment: the wrapper 60, the LaunchAgent 15,
the rest one or two lines each (`machines.toml`, the checklist, `AGENTS.md`, `README.md`).

**Provisioning:** `weekly-research`, `launchagents`

**Amends:** [2026-11-21-weekly-research-design.md](2026-11-21-weekly-research-design.md): where the
job runs, its schedule, the failure note, and its non-goal that no run opens a Queue item.

## Summary

- The weekly research moves from fenrir to hercules, and runs on hercules only.
- It tries every morning at 07:30 and stops at once when a run has succeeded since Monday.
- A note with something to review also adds one Queue item, written from fixed text. After two
  failures in a row a Queue item replaces today's inbox note.
- "Review the weekly research", said in a dotfiles session, starts from the note in the vault.
- Little Snitch on hercules allows this one script any connection; you answer its alert once.
- Accepted: while hercules is off, or nobody is logged in at its desktop, nothing runs and nothing
  tells you.
- After the merge you do five steps, about fifteen minutes (After merge).

## Mandate

- **Goal.** The weekly research runs on hercules whether or not the laptop is open, and anything
  worth Michael's attention shows up in his Queue.
- **Done when.**
  1. The rendered LaunchAgent starts `weekly-research --if-due` every day at 07:30 and deploys only
     on hercules (`tests/weekly-research-schedule.test.sh`).
  2. `--if-due` does nothing when a run has succeeded since Monday, and runs otherwise; without it
     a run always starts (`tests/weekly-research.test.sh`).
  3. A run whose note goes to the vault leaves exactly one Queue item, holding no model output; any
     other successful run leaves none. The second failure in a row leaves one (same suite).
  4. `AGENTS.md` says where a review of the weekly research starts.
  5. `./tests/run.sh --changed` passes on the final commit, and the PR is open.
  6. After the merge, by Michael: on hercules `weekly-research --status` says `result: ok` and
     `vault inbox: writable` after a run launchd started; fenrir has no job left.
- **May touch.** This repository: `dot_local/bin/executable_weekly-research`, the
  `be.netronix.weekly-research` LaunchAgent, `.chezmoidata/machines.toml`,
  `.scripts/machine-checklist.tsv`, `AGENTS.md`, `README.md`, `tests/`, `docs/superpowers/`.
  Outside it: this line's own notes in the vault's `Queue/`, and the saved agent note
  `weekly-research-review`, whose path to the research note goes stale. Not the job's sandbox
  profile, its fetch proxy or its prompt, and nothing on hercules.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The exact words of the Queue items and the failure reason: plain, in the shapes below.
  2. `live-weekly-research` must learn the Queue folder, so I run it once, unsandboxed, for a few
     cents: it uses scratch folders, never the real vault.
  3. A review finding that asks for more than this spec (closing old Queue items, a watchdog):
     not built, recorded in the PR.
  4. The PR says `check first`: an unattended job gets a second folder it may write to.

## Why

The job ran on three scheduled Mondays on fenrir and failed on two. On both, the fetch proxy's
connections timed out from the first second while Claude was started normally. The likely cause is
a Little Snitch alert nobody answered (not proven; on 23 November the Mac also slept mid-run).
Each failure cost a whole week, because the next try was the next Monday, and neither reached
Michael, because only a second failure in a row is reported.

hercules never sleeps on power, and its Claude login works in the job's clean environment (checked
2026-12-11 in a desktop-session terminal). Whether a launchd job there may write to the vault shows
only at the first run; the job already fails loudly if it may not.

## Design

### Schedule and machine

- `research_host = "hercules"`. The LaunchAgent keeps its label and its 07:30, loses its `Weekday`
  and passes `--if-due`.
- **`--if-due`** exits 0, after taking the lock and before anything else, when the last successful
  run is on or after the Monday of the current week. It writes nothing. Any other case runs.
- **Last success.** `last-run` gains `last_ok=<date>`: the run's date on success, and on a failure
  the value the run read when it started, so a run that fails at its very last step does not count.
  Without it (a first run, an older file) a run is due. It is its own field because `date` and
  `result` describe the last run only: a failed run by hand later in the week must not make the job
  run again.
- The week starts on Monday, so a run that succeeds on Thursday does not move the next one. Each
  source has its own watermark, so a late run misses nothing.
- Without the flag the command runs as today, for a run by hand and for the suites.

### Queue items

Both are written to the `Queue` folder beside the vault inbox, whose path follows the inbox's, so
a suite that redirects the inbox can never reach the real Queue. They use the function that writes
the vault note: never over an existing file. A missing `Queue` folder fails the run before the
model starts, like an unwritable inbox.

- **Something to review:** `<date> Weekly research.md`, for a run whose note goes to the vault
  inbox (it holds a proposal or a source-upkeep entry), written just before that copy. So no note
  reaches the inbox without an item. A run that fails between the two leaves an item whose note is
  missing: the next try checks the same news again, since a failed run moves no watermark, and the
  review session tells Michael that the note is missing and closes the item. It is `State: todo`,
  `Owner: michael`, `Kind: review`, `Project: dotfiles`, `Machine: none`, `Priority: 2`, `Size: S`,
  so it shows in the Now tab. `Next` reads: In a dotfiles session, say: review the weekly research.
  The body links the vault note and holds the date; no proposal's title or count, so nothing from
  the model.
- **Failing:** `<date> Weekly research is failing.md`, on the second failure in a row, in place of
  the inbox note: `Kind: fix`, otherwise the same properties. The body holds the machine, the
  wrapper's reason and the log's path. The reason there holds only the wrapper's own words and
  numbers, and the Claude program's result code (letters and underscores): the line of Claude's or
  the proxy's error output that two reasons quote today stays in the failure record on the machine.
- A failure to write the first one fails the run; a failure to write the second posts the macOS
  notification, as today.
- **The reason says when the network failed.** When the run's proxy logged connections that failed
  or names that did not resolve, the reason ends with "; N of M connections failed". Only the two
  counts: host names in that log can come from a web page.
- The script never edits or closes a Queue item. The session that reviews or fixes closes it.

### The review

One sentence in `AGENTS.md`: asked to review the weekly research, start from the vault note its
Queue item links (the notes folder is on `research_host`), check each proposal against this
setup, recommend adopt, test or skip, change nothing unasked, and close the item (say so when the
note it links is missing).

### Little Snitch

Michael's ruling, 2026-12-11: on hercules allow only this script, any connection, forever, when the
first run raises the alert. On fenrir Little Snitch has recorded the job as the script
`~/.local/bin/weekly-research`, so it can tell it from other Python. The checklist row and the
README's first-use list name it, for a rebuilt machine. If the alert names Python instead, he denies
it once and the choice comes back to him.

## Approaches

1. **hercules only, retrying daily** (chosen).
2. **On both machines.** Two histories, and two notes for the same news. Rejected.
3. **hercules, with fenrir as fallback.** Needs each to know whether the other ran, to save a few
   days on news that can wait. Rejected.
4. **A plist that renders empty off `research_host`,** so `chezmoi apply` removes the old one. Also
   needs the loader to unload it: code kept forever for two commands typed once. Rejected.

## Testing

Suites, all sandboxed but the last:
- `weekly-research-schedule`: daily, 07:30, the flag, `research_host` is hercules.
- `weekly-research`, `--if-due`: no record; success on this Monday, on last Sunday, and on Monday
  asked on Sunday; a failure after a success this week; a run that fails on moving its state; a
  failure only; no flag.
- `weekly-research`, Queue: a proposal, an upkeep entry, neither; an item already there; the exact
  item, with no text from the model; a folder that is missing; one that stops taking writes, with no
  note in the inbox then; the failing item on the second failure only, without Claude's error line;
  the connection counts, and none when all connections worked.
- `machine-check`, `provisioning`, `load-launchagents` and `agent-instructions` as they are.
- `live-weekly-research`: its Queue folder is scratch, and the real one is untouched.

## Risks

- **A later change to the script may raise the alert again,** because Little Snitch tied the script
  to its contents on fenrir. Runs then fail until it is answered; the failing item says so by the
  second morning.
- **A run that keeps failing costs up to seven tries a week** on hercules' Claude account, each
  within the $5 and 30-minute limits.
- **Cut short mid-write** (power loss, a full disk): a half-written item is left as it is, since the
  script never edits a vault note, and the next morning's try writes a new one. Between a run's last
  two writes, the run counts as done without its new watermarks: the next Monday repeats its news.
- **tagteam:** no effect. The job reads the login tagteam keeps current, as any session does.

## After merge

Steps 1 to 3 on fenrir, 4 and 5 in a terminal on hercules' desktop (Screen Sharing). Nothing here
is urgent: until step 2 fenrir keeps its Monday run.

1. Merge, pull and apply as usual.
2. Remove the old job:
   `launchctl bootout gui/$(id -u)/be.netronix.weekly-research; rm ~/Library/LaunchAgents/be.netronix.weekly-research.plist`
3. Copy the history:
   `rsync -a --exclude lock --exclude 'run.*' ~/.local/state/weekly-research hercules:.local/state/`
4. Pull, apply, and start the first run, without the copied run record so that it really runs.
   Answer Little Snitch as above, and allow access to the vault if macOS asks:
   `rm -f ~/.local/state/weekly-research/last-run; launchctl kickstart gui/$(id -u)/be.netronix.weekly-research`
5. About five minutes later, `weekly-research --status` should say today's date, `result: ok` and
   `vault inbox: writable`. Then refresh hercules' Little Snitch backup (README), which can wait.

Note, 2026-12-14 (branch `fix/weekly-research-launcher`): macOS never asks in step 4. On hercules
(macOS 27.2) it refuses a job launchd started an overwrite of a vault file the job did not create,
with no prompt and no setting, so every scheduled run failed at the vault probe; a run from a
terminal worked, and step 5 passed on one. New files are allowed, and the run only creates them, so
the probe now creates a file of its own in the inbox and in `Queue`, and removes each at once.
`--status` also says whether the schedule started the last run, and the checklist's verify
requires it.
