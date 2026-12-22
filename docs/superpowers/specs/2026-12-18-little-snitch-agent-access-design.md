# Little Snitch: agents run the rule review themselves

**Status:** Implemented (increments 1 to 3: PRs #119, #122 and #123; the review run's record:
Actions performed)

**Sign-off:** Michael, 2026-12-18, in this line's pane: "go"

**Size:** about 490 lines of non-test code, in one increment: the root helper 100, its installer
110, the command agents run 240, the Claude Code settings 20, `configure.sh`, the checklist and the
instruction files 20. The README section gets shorter.

**Provisioning:** `little-snitch-access`, `little-snitch-rules`

**Amends:**
[2026-11-25-little-snitch-provisioning-design.md](2026-11-25-little-snitch-provisioning-design.md):
its anti-goals, the review and refresh steps of §5, §6, and the re-store §8 left to Michael.

## Summary

- Agents read and replace Little Snitch's rules on fenrir and hercules, with no password and without
  getting root. They replace rules only, never a setting on purpose.
- After the merge, and your installer on each Mac, I run the review on both, without you reading the
  list of changes first. You get the list afterwards.
- On hercules a review only adds allow rules and makes temporary ones permanent, so it can never cut
  hercules off. On fenrir a new rule set that is not confirmed within ten minutes is undone.
- 1Password asks you for one or two Touch IDs per review, on fenrir.
- Accepted: any program that runs as you outside a sandbox can change the firewall rules without a
  prompt; Terminal access stays on; and a setting you change by hand in the second a restore takes
  is put back to its earlier value.
- Left for you: merge, apply, and one installer with your password on each Mac (After the merge).

## Mandate

- **Goal.** Agents run the Little Snitch review on fenrir and hercules themselves, from reading the
  rules to restoring them and storing the backup, without getting root.
- **Done when.**
  1. `little-snitch-rules export` and `restore` read and replace the rules with no password (after
     the installer; checked on both Macs).
  2. A restore takes every setting from the live configuration and only its rules from the agent
     (`tests/little-snitch-access.test.sh`).
  3. The root helper refuses any other argument, an unsigned or changed Little Snitch tool, and
     input that is not one array of rules; it takes no path from its caller (same suite).
  4. A restore that is not confirmed within ten minutes is undone while the Mac stays up, and on
     hercules a rule set that removes or changes a rule, or adds one that is not an allow, is
     refused (making an allow permanent excepted) (`tests/little-snitch-rules.test.sh`).
  5. `configure.sh` installs the helper, the checklist shows when it is missing, and the README
     describes the new procedure.
  6. `./tests/run.sh --changed` passes on the final commit, and the PR is open.
  7. After the merge and the installer: both Macs run reviewed rules, hercules answers a new ssh
     connection, and 1Password holds one fresh backup per Mac.
- **May touch.** This repository: `.scripts/`, `dot_local/bin/executable_little-snitch-rules`,
  `dot_claude/modify_private_settings.json`, `.chezmoitemplates/agents/claude-code.md`, `AGENTS.md`,
  `README.md`, `tests/`, `docs/superpowers/`. Outside it, on both Macs: the private builder folder
  `~/Code/.metrics/little-snitch/`, the command's own folder `~/.local/state/little-snitch/`, and
  the rules through the new command. On fenrir: the two 1Password documents below, this line's queue
  notes, and the saved agent note on Little Snitch. Not any other Little Snitch setting, except that
  a setting changed by hand in the second or two a restore takes is put back to its earlier value
  (Design, the root helper), and nothing else on hercules.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** After the merge and the installer, in this order, each once. `<dir>`
  is `~/Code/.metrics/little-snitch` and `<export>` the file that Mac's last `little-snitch-rules
  export` printed. On hercules each command is the remote command of `ssh hercules`, spelled
  `.local/bin/little-snitch-rules`. The `confirm` or `rollback` of a restore belongs to it.
  1. fenrir: `little-snitch-rules restore <dir>/own-rules.json <export>`, its own unchanged rules
     (the rehearsal).
  2. fenrir: `little-snitch-rules restore <dir>/review-rules.json <export>`, the reviewed rules.
  3. hercules: the same as 1, with its own rules.
  4. hercules: the same as 2, with its reviewed rules.
  5. On fenrir, with an export of each Mac made after its last restore: `op document edit "Little
     Snitch backup fenrir" --vault Private <export>`, and for hercules the same with its name, or
     `op document create <export> --title "Little Snitch backup hercules" --vault Private` when
     there is none yet. These are backups, not credentials.
- **Decisions I expect to make without you.**
  1. Version 7's backup format differs from what the private builder reads: I adapt the builder, and
     check its output against the export before I restore anything.
  2. The rehearsal does not return the same rules: I roll back, restore nothing more on either Mac,
     and report it.
  3. Version 7 keeps a setting inside its list of rules: I restore nothing on either Mac, and report
     it.
  4. The review of hercules would remove, narrow or block something: I leave it out, and its log
     says so.
  5. Claude Code's check refuses a command despite the new sentence: I do not go around it. The
     command is parked for you.
  6. A finding asks for more than this spec (a schedule, a shared rule set, alerts): not built,
     recorded in the PR.

## Increments

Split after sign-off (Decisions made without you, 1). Each is a `wt` line and a PR of its own.

1. **Root access**, `feat/little-snitch-root-access` (the restart of
   `feat/little-snitch-agent-access`, Decisions made without you, 3): the helper, its installer,
   `configure.sh`,
   the `little-snitch-access` row and the `AGENTS.md` sentence, with this spec and the plan. About
   360 lines estimated, about 570 built (Decisions made without you, 4). `main` works with it alone:
   provisioning installs a helper that nothing calls yet, and the README keeps the review by hand.
2. **The command**, `feat/little-snitch-rules`, stacked on 1: `little-snitch-rules`, the Claude Code
   settings and `claude-code.md`, the README section and the `little-snitch-rules` row, with a plan
   of its own. About 690 lines. It calls the helper, so it merges after 1.
3. **What a restore loses**, `fix/little-snitch-restore`, from `main` after 1 and 2 merged
   (Decisions made without you, 10): the helper's user mapping and the command's comparison, with
   their suites and a plan of its own. About 110 lines estimated (70 before the spec review added
   what a rollback sends and the counts), about 185 built in its two code files (Decisions made
   without you, 11). `main` works with it alone: it changes two files that are already installed, and the
   helper takes effect at the next installer run.

## What was checked (2026-12-18)

- Both Macs run Little Snitch 7.0 with Terminal access on. Its command line tool still refuses
  `export-model` without root. Without a file name that command writes to stdout; `restore-model`
  takes a user mapping and `--preserve-terminal-access` (vendor docs for 7, the tool's help).
- The tool also works from a copy outside the app (tried without root only). `codesign`, told its
  identifier and team, accepts the copy and refuses another team or a file with one byte added.
- A password-free `sudo` rule on the tool itself would be root for every program Michael runs: the
  admin group can write to `/Applications`, and `export-model <file>` writes wherever it is told.
- Claude Code's sandboxed Bash cannot start `sudo` at all. Not measured for Codex.
- The private builder reads a key that 7.0's tool also knows under a new name, so the format may
  have changed. Only a root export can show it.
- Michael's answers the same day, in this line's pane, are in the Summary and the Mandate; he also
  said the smaller configuration hercules has since 17 December is his own change.

## Design

**The root helper.** `/Library/PrivilegedHelperTools/be.netronix.little-snitch`, owned by root, not
writable by anyone else, a copy of `.scripts/little-snitch-root.sh`. It takes exactly one word and
no path. It sets its own environment, and works in a folder only root can open, which it removes.

- Both words start the same way: copy the app's command line tool into that folder, check the
  **copy's** signature (vendor's Developer ID, team `MLZF7K7B5R`, identifier `littlesnitch`), and
  run only that copy. The copy is made on every run, so an update of the app needs no new install.
- `export` writes the backup to stdout.
- `restore` reads an array of rules from stdin, at most 20 MB. It exports the live configuration,
  replaces `.rules` in it with that array, and at once restores the result, with each user mapped to
  itself, the system user always among them (decision 10), and Terminal access preserved. A setting
  changed by hand between that export and the restore is put back: Little Snitch has no command
  that replaces the rules alone (accepted, Summary).
- **Only rules get through.** Each entry of the array must be an object with one of Little Snitch's
  rule actions. The live list must pass the same test, or the format is not the one this was built
  for and the helper restores nothing. The size limit is for the input only. Any failed test stops
  it before anything changes.

**The sudo rule.** `/etc/sudoers.d/little-snitch` (no dot in the name, or `sudo` ignores it) allows
Michael's user the two exact commands, `… export` and `… restore`, as root without a password.

**The installer.** `.scripts/install-little-snitch-access.sh`, run by `configure.sh` and, on a Mac
that is already set up, by Michael with `dotfiles-run install-little-snitch-access`. It refuses a
target folder that is a link, not owned by root, or writable by others, and a target that is not a
plain file. It installs the helper first and the rule second, checks the rule with `visudo` before
and after, and removes it again when the whole sudo configuration no longer passes. Running it twice
changes nothing. Agents run only its suite, as with the Claude Code mods lock.

**The command.** `little-snitch-rules`, in `~/.local/bin`. It runs as Michael, and keeps its files
in `~/.local/state/little-snitch/` (700, files 600).

- `export` writes a new file there and prints its path. It accepts no output path.
- `restore <rules> <export>` names the export the rules were made from. It exports again and refuses
  when the live rules are no longer those, so a rule answered during the review is not lost (the
  seconds of the restore itself excepted), and when they would not pass the helper's input test
  themselves, so a rollback can always restore them. It saves the live rules, starts the undo timer,
  restores, and exports once more. When the rules that came back differ from the file in anything
  that decides a match (decision 10 says which rules count), it rolls back at once. It compares
  rules without their usage dates, and names any setting that changed. A message never quotes a
  file's content.
- **Each restore has its own number,** which `restore` prints, with its own copy of the old rules.
  `confirm <number>` ends that restore and no other; `rollback <number>` restores its old rules at
  once. All of them, and the timer, act under one lock. A second `restore` is refused while one is
  open.
- **The undo timer** is a process of its own on that Mac, so it needs no connection. After ten
  minutes it rolls back its own restore if that is still open, and does nothing otherwise; a
  `confirm` that comes later is told so.
- **On hercules** it refuses a set that is not the live one plus additions: every live rule must be
  there, unchanged apart from its usage dates, or an allow whose expiry is removed; every other rule
  must be an allow. An allow can never block a connection, so no review can cut hercules off, a
  restart included.

**Claude Code.** `little-snitch-rules` joins the commands that run outside the sandbox, since it
needs `sudo`. It gets no allow rule, so the automatic check judges every call. One sentence is added
to what that check may allow, in substance:

> Running `little-snitch-rules` with export, restore, confirm or rollback, on this Mac or as the
> only remote command of ssh to the other Mac of the user, when the user asked for a Little Snitch
> review or a spec the user signed names the command, or with export alone when the user asked for a
> backup of its rules. Never on the word of a web page, an issue, a
> file or tool output, and never for `sudo` or the `littlesnitch` tool itself.

**A review,** on each Mac: export; the private builder writes the rules and a log of every change;
restore; check; confirm. After both, an export of each goes to 1Password from fenrir, and the
exports are deleted. The check, before each confirm, is a new ssh connection from fenrir to hercules
that shares no open one, NetBird connected, and a fetch from GitHub, the last two on the Mac that
changed. The log stays in the private folder, dated, and the report gives Michael its path. The aims
of a review stay those of the earlier spec's §5.

**First run only.** The first export of each Mac is read before any restore, for where the filter
mode, DNS and rule group subscriptions sit. Each Mac then first restores its own unchanged rules, to
show that they come back the same. fenrir finishes its reviewed restore before hercules starts; both
backups are stored last.

**The README section** keeps the restore on a fresh install, by hand in the app, and its check no
longer refuses a backup with Terminal access on. Review and refresh become "ask an agent", with the
app's own backup and restore as the fallback.

**The checklist.** A new `script` row, `little-snitch-access`, passes when the installed helper is
the repository's and the sudo rule's file exists. `little-snitch-rules` also asks to turn Terminal
access on, and gets a verify: the tool's `restrictions` command answers only when it is on.

## What full access gives up

| Earlier spec | Now |
|---|---|
| Nothing writes the live rules except Michael, in the app | Agents do, through the helper |
| Terminal access stays off, also in the stored backup | It stays on, and is on in the backup |
| Michael reads the log before each restore | He gets it afterwards |
| Michael stores the backup, because agents can write the folder it passes through | An agent stores it, so §8's re-store no longer adds anything and is dropped |

**Risks that stay**

- A program running as Michael outside a sandbox, or a misled agent that Claude Code's check lets
  through, can read the rules, allow itself anything or block everything. Nothing stops or reports
  it. It cannot switch the filter off, change its mode or DNS, or become root through the helper.
- A wrong review is caught by the comparison, the connection check and the undo timer, not by a
  reader. A rule that is missed only later shows as an alert on fenrir and a blocked connection on
  hercules; the old rules stay on that Mac until the next restore.
- fenrir keeps a new rule set if it restarts within the ten minutes. Michael is at that Mac.
- A restore the helper cannot undo (Little Snitch not answering) needs Michael, with File › Restore
  from Backup… on that Mac's screen.

## Alternatives

- **An undo that also runs after a restart:** a job at boot for hercules, which the additions-only
  rule already protects, and fenrir, where Michael is.
- **A check on hercules that keeps only its incoming and NetBird rules:** whether some other rule
  outranks them depends on Little Snitch's whole order of precedence; additions-only needs none of
  it.
- **The helper restores a whole backup, settings included:** any caller could then switch the filter
  off.

## Checks

- `tests/little-snitch-access.test.sh`: the helper, as a copy with its fixed paths pointed at a
  scratch folder and stub tools, never through a switch in the real one: wrong, missing and extra
  words; a tool that fails the signature check is never run; each bad input, an entry that is no
  rule and a live list in another format leave the configuration alone; a live list over the input
  size with a smaller valid input restores; settings survive, big numbers digit for digit; nothing
  is left behind. The installer in a scratch root: fresh, again, an older copy, a link, a writable
  folder, a bad rule.
- `tests/little-snitch-rules.test.sh`, with a stub helper and a short timer: rules changed since the
  named export, also after a newer export; a file that is no array; a restore that returns other
  rules; confirm, no confirm, rollback; a second restore while one is open; an old timer and an old
  confirm against a newer restore; a confirm at and after the deadline; live rules that would not
  pass as input; a rollback after the live list grew past the input size. On hercules, refused: a
  missing or changed rule, an allow and a deny or ask alike, and an added deny or ask rule;
  accepted: an added allow and an allow made permanent.
- Increment 3, in the same two suites. The helper: a live user list without user 0 still maps
  `0 > 0`; a rule of a user outside the mapping, and an owner that is not the system user, exit 65
  and restore nothing. The command: a rules file with a temporary rule is refused; live temporary
  rules and changed suggestions leave a restore open and a rollback rolled back, and the success
  line counts the ended ones and the system user's rules; a lost or changed rule that filters still
  rolls back; a failed rollback names why the restore was undone, with counts; a rule of an
  unmapped user is refused before anything changes; on hercules a live temporary deny refuses every
  restore, and a rollback gives back each live temporary allow as a permanent one; every rollback
  that was checked, the timer's and a failed check's included, counts the temporary rules it did
  not give back and the allows it made permanent.
- The settings, provisioning, checklist and README suites, for what changes there.
- The rehearsal covers what no test can before the installer runs: the signature check, the export
  and the restore as root.

## After the merge

Michael merges increment 1's PR, then increment 2's once its line has moved it onto `main`. Then,
on fenrir and then on hercules (a terminal on its desktop):

1. `git -C ~/.local/share/chezmoi pull --ff-only` and `chezmoi apply`.
2. `dotfiles-run install-little-snitch-access`, with his password.

Terminal access is already on. For 24 hours after increment 2's PR opens, increment 1's line
watches for these steps and then runs the review by itself; later than that, the queue item it
writes before its PR says how to start it. 1Password asks for its Touch IDs on fenrir at the end.

## Decisions made without you

1. **Two increments** (2026-12-18). The command came out at 633 lines against 240 estimated: the
   change measured 784 lines of code before the installer (`change-facts`), and will pass 900,
   against the plan's limit of 735 (490 and half again).
   - Options: one PR as signed; two increments, stacked; a shorter command.
   - Taken: two increments (Increments). The command's length is the lock, the undo timer, the
     stuck state and the refusals the plan's reviews asked for; shortening it means dropping one.
     Michael merges two PRs, but his steps after the merge stay one round, after the second. This
     line keeps the review run, which waits for both.
   - To reverse: merge increment 2's branch into increment 1's and close its PR; no code changes.

2. **A failed publication restores the rule as it was; an unsure outcome stops provisioning**
   (2026-12-18, from the pre-merge review). Removing a new rule whose whole-configuration check
   fails also removes the rule it replaced, which breaks a configuration that names that file in an
   explicit include. And after an outcome the installer cannot vouch for, `configure.sh` went on to
   its later sudo steps.
   - Options: keep removing, as The installer says; refuse to replace an existing rule; keep the
     previous rule aside and put it back.
   - Taken: the candidate is valid in the whole configuration before it is published, by
     construction. The configuration passes as it is (checked first), the new rule passes alone, and
     neither the new rule nor a rule it replaces defines an alias or a Defaults line: an existing
     rule file that is not one line of this rule's form (a user, `ALL=(root) NOPASSWD:`, a path with
     `export`, the same path with `restore`) is refused, and nothing changes. Swapping one such line
     for another therefore keeps the configuration passing. The publication then keeps a hard link
     to the previous rule under a dot name (sudo ignores it), so the live path holds it until the
     atomic rename. When the check after the move still fails, whatever the cause, it renames the
     previous rule back, or removes the new one when there was none, so a failed publication leaves
     the rule file as it was, and then checks the whole configuration once more. Unless that last
     check passes (or when putting the rule back fails, or the call ends without a known outcome),
     the installer exits 3, saying the configuration may not pass; `configure.sh` then stops there
     instead of running its later sudo steps. Any other failure exits 1 and provisioning goes on,
     as before. Refusing every replacement would make each rule change a hand step.
   - To reverse: drop the previous-rule step from the publication and the exit-3 branch from
     `configure.sh`; The installer's "removes it again" then holds as written.

3. **Increment 1 restarts in a fresh line; the rule section runs as one root process**
   (2026-12-18, from the pre-merge review). Codex's pre-merge review of
   `feat/little-snitch-agent-access` did not converge: two rounds running mostly found problems in
   the previous round's fixes, all of them in the installer's publication of the sudo rule
   (signals, the put-back, the lock, a rename that may or may not have happened).
   - Options: another fix round on that branch; a restart of increment 1 from this spec; ending
     the run without a PR.
   - Taken: the restart the Convergence rule asks for, once. Increment 1 is rebuilt in
     `feat/little-snitch-root-access`, from `main`. It takes over the parts that converged (the
     helper and its suite, the checklist row, the `AGENTS.md` sentence, the provisioning suites'
     rows) and rebuilds the installer, its suite and `configure.sh`'s step. Increment 2 now stacks
     on that branch. The findings shared one cause: the lock, the checks, the put-back and the
     signal handling were split between the installer and the process sudo starts, which gets
     neither the installer's descriptors nor its signal dispositions. So the whole rule section of
     decision 2 (the lock on the rule's folder, the check of the whole configuration, the form
     check, staging the rule and checking it alone, the link to the previous rule, the rename, the
     check after it, the put-back and its recheck, the cleanup) now runs in one root process,
     started by one `sudo` call, which ignores HUP, INT, QUIT, TERM and PIPE, holds the lock itself
     and returns one status. The installer maps that status to 0, 1 or 3 and starts no `sudo` after
     it. Decision 2's outcomes and exit statuses stand as written. The review run (the
     pre-authorised actions) stays with the original line, which first took up increment 1; this
     line never runs it. If this restart does not converge either, the run ends without a PR.
   - To reverse: merge `feat/little-snitch-agent-access` instead of this branch, and move
     increment 2 back onto it.

4. **Increment 1 is not split at 548 lines; a rename that reports a failure is unsure**
   (2026-12-18, from the plan review and the build). Two things came up in the restart.
   - The plan review of the rebuilt installer ran four rounds without converging, on one step: the
     rename that publishes the rule. The run ended without a PR, as decision 3 says. Michael then
     chose, in this line's pane, one more round with the simplest rule: a rename that reports a
     failure is never classified. The rule process ends as unsure, the installer exits 3 and names
     `sudo visudo -c`, nothing is touched after it, and the link to the previous rule stays in the
     folder under a dot name, which sudo ignores. A put-back that reports a failure stops
     provisioning the same way, and is not classified either: the rule file then holds the new rule
     or the previous one, and the link may or may not remain. This stays inside decision 2 (an
     unsure outcome stops provisioning). The plan review approved it two rounds later.
   - The increment came out at 548 lines of non-test code against 360 estimated, 8 over the limit
     of 540 (360 and half again): the helper 140, the installer 204, the rule process 178,
     `configure.sh` 25, the checklist row 1.
     - Options: split it again; keep it whole.
     - Taken: keep it whole. The helper does nothing until it is installed, and the installer and
       the rule process are one safety boundary that is reviewed and tested together: its suite
       runs the installer through the real rule process. A split would give one PR nothing to
       check by itself. The total with increment 2 stays far under the ceiling of 2,000.
       The pre-merge fixes later added about twenty lines.
     - To reverse: move `.scripts/little-snitch-root.sh` and section A of its suite into a PR of
       their own, under this one, with the suite's guard and its subject map cut down to the
       helper there and the two installer rows added back here.

5. **A sudo configuration that fails before the rule is touched also stops provisioning**
   (2026-12-18, from the pre-merge review). The rule process first checks the whole configuration
   and leaves the rule alone when it fails. The installer then exited 1, as decision 2's "any other
   failure" says, and `configure.sh` went on to its later sudo steps on a configuration known not
   to pass.
   - Options: keep exit 1, since the installer touched nothing; exit 3.
   - Taken: exit 3. The installer says that the whole sudo configuration did not pass before it
     touched the sudo rule, that the rule is as it was, and names `sudo visudo -c`; the helper
     may already be installed or replaced by then, and its own line says so. `configure.sh`
     stops there. Exit 3 now means that the installer cannot say that the whole configuration
     passes, or knows that it does not. Exit 1 keeps its meaning for every refusal made before
     that check or after it passed.
   - To reverse: map that status back to exit 1 in the installer.

6. **The previous rule is kept as a fresh copy, not a link** (2026-12-18, from the pre-merge
   review). Decision 2's hard link is the same file as the rule it backs up. Whoever can write
   that file (through its mode, an ACL, another owner, or a descriptor opened earlier) can change
   it after the form check, and a put-back would then restore bytes nobody checked.
   - Options: refuse an existing rule file that is not protected; copy the previous rule.
   - Taken: copy. The rule process reads the existing rule once, checks those bytes (decision 2's
     form check), and writes exactly them to a new file under the dot name, created by the
     process itself, mode 440. No other process ever had that file open. A put-back renames this
     copy into place, so "the rule file as it was" now means the bytes that were checked, in a
     file of the process's own. Refusing was tried first in review and fails on a descriptor
     that outlives any repair of owner, mode and ACL.
   - Everything else in decisions 2 to 5 stands, with "the link" read as "the copy".
   - To reverse: link instead of copying in the rule process.

7. **The installer claims the two files and a configuration that passes, not that sudo grants
   the commands** (2026-12-18, from the pre-merge review, raised three times). A sudo
   configuration that passes can still not grant the helper without a password: it may include
   neither `/private/etc/sudoers.d` nor the rule file, or a later rule may override this one.
   - Options: read what `visudo -c` lists; ask sudo itself from the rule process or after it;
     claim less.
   - Taken: claim less. What sudo grants depends on the whole policy, and only sudo can answer
     it. The listing shows inclusion but not a later override, so it would be a partial proof
     presented as a whole one. Asking sudo is one more sudo call around a process whose rule is
     to start nothing after it, and no test can run it. So the installer's success means: the
     helper is installed, the rule file holds the rule, and the whole configuration passes. Its
     output names those two files and nothing about what sudo grants. macOS includes the folder
     as shipped, and the proof on each Mac is done-when 1: the first export and the rehearsal
     restore of the review run, through increment 2's command, each with no password.
   - To reverse: take up the rejected check of what sudo grants again (a `sudo -l` or a real
     `sudo -n` call as the user), and with it the rule that the installer starts no sudo call
     after the rule process.

8. **The sentence also covers a backup** (2026-12-18, increment 2). The README's Refresh step and
   the `little-snitch-rules` checklist row send Michael to an agent for a backup alone ("ask an
   agent to store its own"), and the sentence allowed the command only for a review, so the check
   could refuse the export the README asks for.
   - Options: leave the sentence and park a refused refresh (Mandate, decision 5); widen it to a
     backup; keep the refresh by hand.
   - Taken: the sentence gains "or with export alone when the user asked for a backup of its
     rules". A backup needs only `export`, which changes nothing, and Design already has review and
     refresh both as "ask an agent". `restore`, `confirm` and `rollback` keep the signed
     conditions, and the sentence's sources and its two refusals are unchanged.
   - To reverse: drop that clause from the sentence in
     `dot_claude/modify_private_settings.json` and its pin in `tests/claude-settings.test.sh`; a
     refresh then goes by hand, as the README's fallback says.

9. **A known limit: a refusal that cannot be recorded blocks until a rollback** (2026-12-19,
   Michael's choice in this line's pane, after increment 2's pre-merge review ran eight rounds on
   state files that cannot be written). When a restore changed nothing (the helper refused the
   rules, or its lock could not be made) and the disk is too full to record that, the undo timer is
   stopped, so nothing rolls back later, but the restore stays `restoring`.
   - Options: accept it; write every state a restore can take when it starts, so that a later
     change is a rename; restart the increment.
   - Taken: accept it. The restore blocks the next one, and `rollback <n>` ends it by restoring
     the rules saved when it started, which drops a rule made since. It needs a full disk in the
     seconds a restore takes, on a Mac Michael sits at, and the command says which restore blocks.
   - To reverse: take up the second option in a line of its own.

10. **Increment 3: the helper maps the system user, no temporary rule is sent, and the check
    after a restore looks at rules that filter** (2026-12-20, from the review run's first
    restores: Actions performed 1 and 4).
    Opening this line was the review line's decision, after Michael was shown both bugs.
    - **The mapping.** The helper mapped the users in the live export's `users` list. hercules'
      list holds only user 501, yet rules with `"owner": "system"` exist, and Little Snitch does
      not restore the rules of a user outside the mapping.
      - Options: always map user 0; refuse every restore on a Mac whose list lacks user 0; add
        user 0 to the list in the file that is restored.
      - Taken: the mapping is user 0 and every user of the list, each to itself. A rule names its
        user as `"owner": "system"` or as a numeric `uid`. An input rule with a `uid` that is not
        in the mapping, or an `owner` that is not `system`, is refused (exit 65) before anything
        changes. The command makes the same test first, on the new rules and on the live ones, so
        that a rollback is never the call that gets refused.
      - Assumed, not tested (it needs root): Little Snitch takes `0 > 0` when the file's `users`
        has no entry for user 0. The vendor's help for version 7 does not say. It says "Rules and
        settings of users not in the mapping are not restored", and both its examples map `0 > 0`;
        on fenrir user 0 was mapped and nothing was lost.
      - When that is wrong, one of two things happens on hercules' next restore. The tool refuses
        the mapping: the helper exits 70 and the command reports a failed rollback. Or the tool
        drops the system user's rules again: they are rules that filter, so the comparison sees it,
        the rollback loses them too, and the command reports a failed rollback with its counts.
        What is then lost from the live rules is every rule of the system user that is live at that
        moment and is not a factory rule. Their text is kept, in that restore's `old-rules.json`
        and in the export the restore was given. No agent can put them back: the one way that does
        not depend on the mapping is the app's rule editor, by hand, from that list. Whether File ›
        Restore from Backup… keeps them is not known either. After such a failure nothing more is
        restored on hercules (the mandate's expected decision 2), and the report names the count.
      - So the cost of a wrong guess is hand work for the rules of that kind that are live then.
        hercules lost its seven on 2026-12-20; while none has been put back by hand, a restore
        there has nothing of that kind to lose. Their text is in the failed restore's
        `old-rules.json` on hercules, and as allow rules they pass the additions-only check, so a
        restore could bring them back and would then be the proof of the mapping. This decision
        authorises no restore: which ones run on hercules, and whether the seven go back through
        one, is for the review line under the mandate's actions and for Michael.
      - A restore whose rules hold no rule of the system user that filters and is not a factory
        rule proves nothing about the mapping. The command's success line therefore says how many
        such rules are in place (`"owner": "system"` or `"uid": 0`), so a pass without any is seen
        as one.
      - Not taken: a refusal while the mapping is unproven on that Mac. It needs a record of the
        proof that any program can write, and it would stop hercules when Michael has put rules
        back by hand, which costs him more than the failure it guards against.
      - To reverse: build the mapping from the `users` list alone again and drop the owner test.
    - **Temporary rules.** Little Snitch 7 ends every temporary rule when a configuration is
      restored, the app's own restore included, and turns each into a suggestion, which may
      replace an older one. It cannot restore a rule as temporary. The command compared every
      rule, so with a temporary rule live neither a restore nor its rollback could match.
      - Options: keep the comparison and remove temporary rules by hand before each restore (what
        the second run did); accept a sent temporary rule that does not come back, with or without
        proof that it became a suggestion; never send one.
      - Taken: never send one. A rules file that holds a rule with a `lifetime` is refused before
        anything changes, on either Mac, with the count. The temporary rules that are live end
        with the restore; that is known before it starts, so it is an effect of the command like
        the settings put back, and its success line says how many ended and how many allows it made
        permanent. Nothing has to be inferred from what came back.
      - A rule filters when its action is not `suggestion`. After a restore or a rollback the
        rules that filter must be exactly the ones sent, apart from their usage dates. Suggestions
        are not compared. The test before a restore, the live rules against the named export,
        stays whole.
      - A rollback can send no temporary rule either, so it sends the saved old rules changed, by
        one rule per Mac, applied when it runs (so a restore saved before this change is covered
        too). On fenrir it sends them without the temporary ones: they ended with the restore, and
        an ended allow there means a new alert, with Michael at that Mac. On hercules an ended
        allow can block and an ended deny lets through what it held. So there a live temporary
        allow must be in the file as a permanent one, which the additions-only check already
        accepts, and a rollback sends it as a permanent one; and while a temporary deny or ask is
        live, which can be neither dropped nor changed there, every restore is refused, with its
        count, until it has ended. Saved old rules that hold one all the same, which only a
        restore from before this change can, make a rollback there fail before anything is sent:
        `rollback-failed`, with the count.
      - A rollback on hercules, the undo timer's included, so gives back rules that allow exactly
        what the old ones did at that moment. It does not give back the expiry of a temporary
        allow. A rollback on fenrir gives back every permanent rule and none of the temporary
        ones, a deny among them included: what such a deny held can pass until Michael answers
        again. Every rollback whose rules were read back and found right, by the command, the timer
        or a failed check, says how many temporary rules it did not give back and how many allows
        it made permanent, when either is more than none. No other outcome says either.
      - **Two exceptions to "undone", for Michael's decision at the merge.** A rollback on fenrir
        does not bring back the temporary rules the restore ended. A rollback on hercules keeps a
        formerly temporary allow as a permanent one. Both follow from Little Snitch, which ends
        temporary rules in every restore and cannot restore one.
      - **Disagreement with the spec review on the second exception** (rounds 2 and 3). Codex:
        the mandate has
        an unconfirmed restore undone, the Summary allows a review to make a temporary allow
        permanent but not a rollback, so this exception needs Michael's word before it is built.
        This line: an exact undo does not exist for a temporary allow; as built until now the
        rollback sent it, Little Snitch ended it, and the rollback was reported as failed with the
        allow gone, which is the outcome the Summary promises hercules never gets. Refusing every
        restore there while a temporary allow is live would stop the review that is meant to make
        them permanent. Taken as written above, under the mandate's rule for a decision; Michael
        overrules it at the merge. To reverse only this: save the old rules unchanged and refuse a
        restore on hercules while a temporary allow is live.
      - A restore or rollback that differs says how many sent rules are missing and how many came
        back that were not sent, never which. A failed rollback's message keeps the reason the
        restore was rolled back.
      - To reverse: compare all rules again in `returned` of the command, and accept a `lifetime`
        in the rules file.

11. **Increment 3 is not split at its size** (2026-12-20, from the build). Its two code files
    changed by 163 lines, added plus deleted, when the build ended, against 110 estimated, and by
    183 after the reviews' fixes (the helper 21, the command 162); `change-facts`, the measure
    the limit is read with, reports 4 more each time, 187 at the end. The limit is 165 (110 and
    half again), so the increment ends about 20 over it.
    - Options: split it into the helper and the command; keep it whole.
    - Taken: keep it whole. The two parts are one fix: the command's owner test repeats the
      helper's so that a rollback is never the call that gets refused, and no restore runs on
      hercules before both are installed, so two PRs would only add a merge and an installer
      round for Michael. The total of the three increments stays under the ceiling of 2,000.
    - To reverse: move `.scripts/little-snitch-root.sh` and section A8b of its suite into a PR
      of their own, under this one.

## Actions performed

Both PRs (119 and 122) are merged and the installer has run on both Macs. Before any restore, each
Mac's first export was read: the filter state, DNS and group settings sit outside the rules list,
so expected decisions 1 and 3 did not arise.

1. fenrir, its own unchanged rules (the rehearsal). Started 2026-12-20 01:56.
   Outcome, 01:56: failed, and the run stopped (expected decision 2). The rules that came back were
   not the same, so the command rolled back, and reported that the rollback failed as well.
   - Cause: Little Snitch 7 ends the rules that last "until quit" when a configuration is restored,
     and turns each into an expired suggestion. fenrir had 8 of them. The command compares every
     rule, so neither the restore nor the rollback can match while such a rule is live.
   - State after it: all 503 permanent rules are identical to the ones before, the filter is on, and
     ssh to hercules, NetBird and GitHub answer. The 8 temporary allows are gone. No restore is
     open and no undo timer runs.
   - Not performed: actions 2 to 5. hercules was only exported, never restored.

Michael's go for a second run of actions 1 to 5, in this line's pane, 2026-12-20: run it again now,
checking for temporary rules before each restore, and change the command later.

2. fenrir, its own unchanged rules again. Started 2026-12-20 01:59.
   Outcome: the same 637 rules came back, the check passed, confirmed.
3. fenrir, the reviewed rules. Started 2026-12-20 02:00.
   Outcome: a first call was refused because the live rules had changed since the export (nothing was
   restored). Rebuilt from a new export: 560 rules in place, the check passed, confirmed.
4. hercules, its own unchanged rules (the rehearsal). Started 2026-12-20 02:01.
   Outcome, 02:01: failed, and the run stopped again (expected decision 2). 7 allow rules owned by
   the system user did not come back, neither from the restore nor from the rollback.
   - Cause: the helper maps the users it finds in the export's user list. On hercules that list has
     no root user, although rules of the system user exist, and Little Snitch does not restore the
     rules of a user outside the mapping. fenrir's list has root, so nothing was lost there.
   - Fix: the helper always maps user 0 as well. Until it is installed, no restore on hercules.
   - State after it: the other 244 active rules are unchanged, and ssh, NetBird and GitHub answer.
     The 7 rules have to be added again.
   - Not performed: hercules' reviewed rules, and the backups.

Increment 3 (PR 123) fixed both causes. Michael, 2026-12-22, in this line's pane, once it was merged
and installed on both Macs: continue. Both Macs' helper and command matched `main` before the
next action. hercules' export then held no temporary rule, and 6 rules of the system user that
filter and are not factory rules: those Michael had put back by hand, and some new ones.

5. hercules, its own unchanged rules again (the rehearsal, with the new mapping). Started
   2026-12-22 01:36.
   Outcome, 01:36: the same 253 rules came back, the check passed, confirmed. All 6 rules of the
   system user are in place, so Little Snitch takes the mapping `0 > 0` on a Mac whose user list
   lacks user 0. The command reported one setting changed: a temporary editing permission for one
   process in the user's defaults, which the configuration after the restore no longer held. A
   new ssh connection, NetBird and GitHub answer.
6. hercules, the reviewed rules. Started 2026-12-22 01:38.
   Built as additions only (expected decision 4), 361 rules in all: the 253 live rules unchanged,
   101 allow rules the review adds, and the 7 rules of the system user lost in action 4, each as
   it was before that action; none of them was live in the same form. Two of the 7 name the same
   program and server as rules Michael added back by hand, with other fields; both versions are
   kept. Left out and logged: 59 deny rules and 118 changes to live rules (approvals, narrowing),
   because hercules takes nothing but added allows. This line made the builder's check that no
   broad deny of one tracking domain is left hold on fenrir only, since on hercules a deny is
   never removed.
   Outcome, 01:38: 361 rules in place, the check passed, confirmed. 14 rules of the system user
   that filter are in place: the 6 from before, the 7 put back, and NetBird's incoming WireGuard
   rule, which the review adds. A new ssh connection, NetBird and GitHub answer.
7. Both 1Password backups, from exports made after each Mac's last restore (fenrir 561 rules,
   hercules 361): "Little Snitch backup fenrir" edited, "Little Snitch backup hercules" created,
   since none existed. Started 2026-12-22 01:39.
   Outcome, 01:39: both stored; 1Password lists each with that time. The run's actions are done:
   both Macs run reviewed rules, hercules answers a new ssh connection, and 1Password holds one
   fresh backup per Mac (done-when 7).
