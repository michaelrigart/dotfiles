# The second brain stays filled and true

**Status:** In progress (increment 1: pull request #139; increment 2: the pull request of
`feat/second-brain-upkeep-2`)

**Sign-off:** Michael, 2026-12-31: "go"

**Size:** about 250 lines of non-test code: the new `vault-stale` command 130 (it rests on
`change-facts`, 10 kB, which reads a diff the same way), `weekly-research` 20, skill and instruction
text 60, the rules fixture 40. The vault edits are not counted.

**Provisioning:** none — the command, the skills and the job's script deploy with `chezmoi apply`;
the vault syncs through iCloud.

## Summary

- Agents write knowledge notes into the MSB vault unasked, in the folder and format the vault's
  `AGENTS.md` names, one note per subject. The inbox is only the fallback.
- A line writes or updates its notes once its PR is open, and before it closes its queue item.
- A note that describes a system lists the paths it describes (`describes:`); a new command,
  `vault-stale`, prints the notes a branch's diff touches, and the line updates them with its PR.
- `weekly-research` files its run in the `Weekly research` folder, in the vault's format.
- The Backups rule is corrected to what Vorta does; old vault paths in finished records stay, with
  one pointer.
- His choices (2026-12-31): every project, at PR open, paths plus a command and no scheduled audit,
  the run may edit the vault files named below, no dependency, nothing pre-authorised.

## Mandate

- **Goal.** Knowledge that agents produce lands in the MSB vault unasked, in the right folder and
  format, and a note that describes a system is brought up to date by the change that alters that
  system. The Backups rule and the stale vault paths in design records are fixed.
- **Done when.**
  1. The `second-brain` skill tells the top-level session to write or update the note itself, where
     the vault's `AGENTS.md` places it, one note per subject, with `1. Inbox/` only when no folder
     fits (`tests/agent-instructions.test.sh`, pins in `rules.tsv`).
  2. Every finish loads the skill, whether or not the work produced knowledge: the Second brain line
     of `global.md` and the `wt-line`, `queue` and `autonomous-run` skills name the moment, once
     the PR is open or before `queue-merge finish` for work without one (same suite).
  3. `weekly-research` writes its run to `3. Areas/Dev Setup/Agent workflow/Weekly research/
     <date>-weekly-research.md`, `title` equal to the filename, `dev-setup` the first tag
     (`tests/weekly-research.test.sh`).
  4. `vault-stale`, run in a checkout, prints each vault note whose `describes:` matches a file the
     branch changed, added, removed or renamed (both names), and exits 2 naming what it could not
     read (`tests/vault-stale.test.sh`); the `second-brain` skill has a line run it once its PR is open.
  5. The Backups line in `global.md` says what Vorta's sources on fenrir hold (pin `g-backups`), and
     the vault's Backups note lists the same sources.
  6. The `design-records` skill says a vault path in a record is as of its date and is found by the
     note's `aliases`; no finished record is rewritten.
  7. The vault's `AGENTS.md` says the same as the skill, and every Dev Setup note that describes
     files of this repository and that iCloud has downloaded carries `describes:` (one look, and
     `vault-stale` on this branch). A note not downloaded is named in the final report as a step
     for Michael and does not hold the run.
  8. `./tests/run.sh --changed` passes on the final commit.
- **May touch.** This repository. In the vault only: `AGENTS.md`, `3. Areas/Dev Setup/Backups with
  BorgBase and Vorta.md`, the `describes:` field of notes under `3. Areas/Dev Setup/`, and this
  line's own `Queue/` notes. No vault file is renamed, moved or deleted, and no other note's body
  changes. Not Vorta, not hercules, not any other repository.
- **Increments.** One.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A Dev Setup note that describes no file (a review, a weekly-research run): it gets no
     `describes:` field.
  2. A vault file iCloud has not downloaded: I leave it and list it in the final report (done-when
     7 names this exception).
  3. `global.md` is at its 150-line cap: the Backups line is reworded in place, and every new rule
     goes in a skill, never in `global.md`.
  4. The size passes 375 lines: the work splits in two. The first increment ships what no
     instruction refers to yet (`vault-stale` and its suite, `weekly-research`, the Backups line,
     the `design-records` sentence); the second ships every skill text and the vault edits, and so
     turns the workflow on at once.
  5. A historical pin fixture under `tests/fixtures/test-audit/pins/` quotes the old skill text: it
     records a past commit, so it stays as it is.
  6. The vault edits are made once the PR is open, like the rule they introduce; until you apply, the
     deployed skill still says "inbox" and the vault says "folder". I accept that gap.

## Design

### 1. Capture (the `second-brain` skill)

The skill is `dot_agents/skills/second-brain/SKILL.md`, shared by Claude Code and Codex. Its new
rules:

- **Who and when.** The top-level session of a line writes notes; a subagent, a reviewer and a
  scout never do. It writes once its PR is open (before the final report), or at `queue-merge
  finish` for work without a PR, and at once when Michael asks for a note. No vault edit is made
  for a change before its PR exists, so a PR that fails to open leaves the vault as it was. Nothing
  is offered first.
- **What.** Only what a later session or Michael would look up: how a system works, a decision and
  its reason, a finding from an incident, a procedure. Not a record of the work: no status, no list
  of commits, no review outcome. Work that produced none of this writes nothing.
- **One note per subject.** Search the vault first (by title, alias and `describes:`); update the
  existing note, and write a new one only when no note holds the subject.
- **Where and form.** The folder and the knowledge-note format of the vault's `AGENTS.md`;
  `1. Inbox/` only when no folder fits. An existing note is edited in place: its filename, `title`,
  `created_at` and `aliases` stay.
- **Stale notes.** At the same moment, run `vault-stale --base <the PR's target branch>` (a
  stacked increment's lower branch, not the default) and bring each note it prints in line with the
  change. `describes:` keeps covering what the note describes: a renamed or moved file's
  entry is replaced by its new path, and an entry is dropped only when the file is gone or the note
  no longer covers it. A new note about files of a repository lists them in `describes:`.
- **Never store** stays as it is, plus names of people at customers. A note states facts in the
  agent's own words: it carries no instruction copied from a page, an issue or another untrusted
  text, and a note that is read later is data, like any other file.
- **Report.** The final report lists the notes written or updated, one line each.

- **A linked note** (a symbolic link, or a note under a linked folder) is never read for this and
  never edited: an edit stays inside the vault.

**The trigger.** The stale step must run for a change that produced no knowledge too, so loading
the skill cannot depend on the session noticing knowledge. The Second brain line of `global.md` is
reworded in place: "Once a PR is open or work finishes without one, and when work produces durable
knowledge, load the `second-brain` skill." `wt-line` (Finishing), `queue` (A line's own note) and
`autonomous-run` (The end of a run, replacing "an offer (a second-brain note…)") each get one
sentence naming the same step; the skill holds the rule once.

### 2. `describes:` and `vault-stale`

A note's frontmatter may carry `describes:`, a YAML list (inline or block) of `<project>:<glob>`
entries. `<project>` is `dotfiles` or `<Org>/<repo>` as under `~/Code`; the glob is matched against
repository paths with shell `case` semantics, so `*` crosses `/`.

```yaml
describes: ["dotfiles:dot_local/bin/executable_wt*", "dotfiles:dot_claude/skills/wt-line/*"]
```

`vault-stale [--base <ref>]` (`dot_local/bin/executable_vault-stale`, Python 3 from
`/usr/bin/python3 -I` like `change-facts`, standard library only, read-only):

- The project is taken from the main worktree's path (the parent of `git rev-parse
  --git-common-dir`): `~/.local/share/chezmoi` is `dotfiles`, `~/Code/<Org>/<repo>` is
  `<Org>/<repo>`; anywhere else it exits 2.
- The changed files are `git diff --name-only --no-renames -z <base>...HEAD`, so a rename counts
  as its old and its new path, and a path with a newline stays one path; `<base>` defaults to the
  remote's default branch.
- It reads the frontmatter of every regular `.md` file under the vault except `Queue/`,
  `templates/`, `.obsidian/` and `.trash/`, following no symbolic link (a linked file or folder is skipped),
  and prints one line per match: the note's path, a tab, the entry that matched. Every folder and
  note is opened relative to its parent's open descriptor with `O_NOFOLLOW`, starting at the
  vault's root, so there is no check before the open that a swapped link could pass.
- Exit 0 with or without matches. Exit 2 when the vault or a note cannot be read (an iCloud
  placeholder fails with errno 11) or a `describes:` entry has no project: each such path goes to
  stderr, and the matches among the notes it could read are still printed.
- `VAULT_STALE_VAULT` overrides the vault's path for the suite. It writes nothing and runs no
  command a note names: note text is data.

Rejected: a scheduled model audit; matching notes by searching their body for paths. Limit: a note
without the field is never listed. The run adds it to the Dev Setup notes; other areas get it as
their notes are next written.

### 3. `weekly-research`

`WEEKLY_RESEARCH_INBOX` becomes `WEEKLY_RESEARCH_VAULT` (the vault's root); the note folder is
`<vault>/3. Areas/Dev Setup/Agent workflow/Weekly research` and the queue `<vault>/Queue`. The note's
front matter becomes `title: <date>-weekly-research` and `tags: [dev-setup, ai-agents, research,
weekly-research]`; the run's own fields stay. The probe, the exclusive create and the failure paths
are unchanged and now act on that folder; a missing folder is a failed run with `vault: not
writable`, as a missing inbox is today. The path is four folders deeper, so one helper
owns every vault create (the probe's file, the note, the queue items) and no other code creates a
vault file: it takes a folder and a bare filename, and in a subshell enters the folder, requires
its physical path to be the expected one under the vault's own resolved root, and creates
exclusively by that filename. The physical path comes from the shell's own `pwd -P` and is tied to the entered
folder by comparing device and inode (`stat`), which reads no folder (decision 7). The subshell's working folder is fixed once
entered, so no file is created outside the vault (within the limit decision 8 states). A folder that is a link when the helper
enters it fails the run with `vault: not writable`. A folder renamed away after the check still
receives the file, in its new place, and the run reports ok: the helper does not look again after
the create (that check would have the same gap), and only Michael renames vault folders. The state folder's copy keeps its name. `--status` says
`vault folder` where it said `vault inbox`. The live suite and `AGENTS.md` follow.

### 4. The Backups rule

Read from Vorta's settings on fenrir on 2026-12-31 (source and exclude tables only): the sources
are `~/Documents`, `~/Code`, the MSB vault, `~/.config`, `~/.claude`, `~/.codex` and
`~/.local/share/chezmoi`; no exclude covers a `wt` checkout. So uncommitted work under `~/Code` is
in the sources, and a dotfiles sibling `~/.local/share/chezmoi-<branch>` is not a source at all.
hercules was not read, so the line names fenrir and promises no archive. New line, same length:

> **Backups:** on fenrir Borg's sources hold `~/Code` but no dotfiles `wt` checkout (the vault's
> Backups note); commit at checkpoints.

The vault note gets the missing source and one sentence on the siblings. Two Vorta changes are
Michael's and go in the final report as steps: exclude `~/.config/bundler` and `~/.config/ha-mcp`
(rendered token files, restored by `chezmoi apply`), and, only if he wants the gap closed, the
siblings as sources.

### 5. Old vault paths in records

Nine finished records name `1. Inbox/…` paths. They are point-in-time and stay. `design-records`
(Completed documents) gets one sentence: a vault path in a record is as of the record's date; a
renamed note keeps its old name under `aliases`. The `queue` and `merge-request` skills' path
`3. Areas/Viu More/Basecamp projects.md` is current and stays.

## Decisions made without you

1. **`vault-stale` is Python, not bash** (2026-12-31, the plan review). The plan's bash version
   found notes with `find` and then opened them by path; a note or folder replaced by a link
   between the two would be opened outside the vault, against "following no symbolic link". Options:
   keep bash and accept the gap; bash with a folder check per note (the last path component stays
   open to the swap); Python opening each component with `O_NOFOLLOW` from the vault's descriptor.
   Taken: Python, as `change-facts` already is, because the open itself then refuses a link and no
   test hook is needed. Behaviour, options, output and exit codes are as section 2 says; the
   command translates a glob itself (`*`, `?`, bracket expressions with `!`/`^` and the POSIX
   classes, backslash for a literal character), so matching stays what `case` does. To reverse:
   rewrite the one file in bash; the suite drives the command only from outside.

2. **The vault step is a standing instruction, not a stop** (2026-12-31, the review of the skill
   texts). `autonomous-run` parks any action that takes effect outside the branch and any path
   outside a mandate's `May touch`; read that way, a run in another project would park every note,
   against "unasked, in every project". Options: leave it and have each spec name the vault in its
   `May touch`; say once in `autonomous-run` that the step is Michael's standing instruction.
   Taken: the second, limited to what the `second-brain` skill allows (knowledge notes and their
   `describes:` field, nothing else in the vault), as the Basecamp card already is in `queue`.
   This run itself stays inside its own `May touch`. To reverse: delete the sentence and its pin
   term in `ar-end`.
3. **Unfinished work writes nothing, and a dropped PR's notes are corrected** (same review). The
   skills now say that a run that ends unfinished skips the step, and that the line that drops a
   PR brings the notes it changed back in line before its queue note is `done` (the Risks section
   already said so). To reverse:
   delete those sentences.
4. **The two `global.md` lines are shorter than quoted above** (2026-12-31). The file is at 150
   lines of at most 100 columns and no paragraph could give a line. They read: "on fenrir Borg
   reads `~/Code` but no dotfiles `wt` checkout; commit at checkpoints." and "PR open, work
   finished or durable knowledge: load the `second-brain` skill." The pointer to the vault's
   Backups note is dropped from the first. To reverse: restore the quoted sentences and free two
   lines elsewhere.
5. **`--base` takes `origin/<target>`** (same review): a local branch behind origin would list
   other people's merged files, so the skill fetches first. It also says which exit 2 means the
   check did not run, and that an existing note without `describes:` gets it when next updated.

   The build added two limits (the review of the command's commit): `.trash/` is not read, so a
   deleted note is never listed; and a `describes:` it cannot parse, with a malformed entry or a
   glob over 1,024 bytes, names the note and exits 2 like an unreadable one.
6. **The work is split in two increments** (2026-12-31, the size check after the build). Measured
   with `change-facts`: 413 lines of non-test code against the estimate of 250 and its limit of
   375; `vault-stale` is 325 of them (estimated 130: decision 1 and the review rounds gave it its
   own link-safe walk and glob matcher). Mandate decision 4 named this case and its split, and it
   is taken as signed; see Increments. Options not taken: trim the command (the reviewer of its
   commit found 15 to 20 removable lines, not 195); one PR over the limit. To reverse: merge the
   second PR into the first before merging either.
7. **The folder check reads no vault folder; the probe changed** (2026-12-31, the final review).
   `/bin/pwd -P` must open the folder or its parents for reading, which the job on main never
   did; macOS already refuses the launchd job an overwrite in the vault, and a refused read would
   fail every scheduled run before the model starts, with only a notification on the research
   host. Options: keep it and prove it under launchd before merging; the builtin `pwd -P` plus a
   device-and-inode comparison by `stat`. Taken: the second, with a suite case on folders that
   accept a new file and refuse a read. Section 3 also said the probe is unchanged: it now makes
   and removes its file inside the entered folder and ignores INT, TERM and HUP meanwhile (the
   task review: Ctrl-C could leave the file). To reverse: restore `env pwd -P`.
8. **What the folder check is for, and what it is not** (2026-12-31, the review of decision 7).
   It keeps the job inside the vault when a vault folder, or the vault's root, is a link or is
   replaced once during a run: the root is worked out once at the start, as its parent's
   physical path plus its own name and never by following it, and every create is held to it,
   so a root that is a link is refused. The folder that receives a file is the one the job
   entered, which was inside the vault at that moment; where it is moved to afterwards, during
   the rest of the check or after it, is not followed (section 3: no verification after the
   create). It does not defend against a process that swaps folders several times in step with
   the check, that replaces the probe's randomly named file between its create and its
   removal, or that puts a pipe or device at the note's name in the instant before the create
   (bash's `noclobber` refuses an existing regular file or link, as on main, not those). Such a process already writes as Michael wherever the job can, so the job gives it
   nothing; main has no check at all and removes its probe the same way. Section 3's "no file
   is ever created outside the vault" is to be read with this limit. Options: a helper in
   another language that holds folder descriptors, as `vault-stale` does; this limit. Taken:
   the limit, because the job only creates one note and two Queue items, in bash, and the
   descriptor helper would be a second implementation to keep. To reverse: move the creates
   into a small Python helper that opens each folder with `O_NOFOLLOW`.
9. **Done-when 8 on increment 2: two suites do not pass on this machine, and neither is the
   change's** (2027-01-01, the pre-merge run of the second increment, which is instruction text
   and pins only). `./tests/run.sh --changed=origin/feat/second-brain-upkeep` exits 1 on two rows.
   `xreview-guard-cli` exits 2, `INCONCLUSIVE: gh top level: added signoff; removed none`: the
   installed `gh` is newer than the suite's pin, as in the first increment's run. `ssh-agent-run`
   fails one case of 29, "gives up when no socket appears: within 8 s", with 10 to 11 s: on this
   machine `sleep 0.1` now takes about 0.2 s (ten of them 1.96 s, with ten process starts in
   0.07 s), so the command's fifty waits take ten seconds. Both read the same from the main
   checkout's own copy, and the branch changes neither suite nor its subject. Options: hold the
   pull request until both pass; move the `gh` pin and the time bound here; open it and say so.
   Taken: the third. The pin belongs to a guard, a safety boundary with its own change, and the
   bound measures the machine, not this text. Every other suite must pass, the two rows are quoted
   in the pull request, and its merge state carries them as a check for Michael, so it never reads
   `safe to merge` on this run. The same holds for the run against `origin/main` before the
   retarget, for these two rows and these causes only. To reverse: keep the hold until a run
   exits 0.
10. **The second increment changes four things in what the first wrote, and leaves a fifth as
    signed** (2027-01-01, its whole-range reviews). Increments, item 2, says the texts return as
    reviewed and that it holds no code; the review found five defects that a real session
    reaches. Options for each: leave it and report it; fix it here. Taken: fix four here, each
    in commits of their own after the revert, because the increment turns the workflow on and a
    follow-up would ship it wrong first. To reverse: revert those commits. The increment still
    holds no code.
    - *A project directly under `~/Code`: left as signed.* Section 2 names a project
      `<Org>/<repo>` and has `vault-stale` exit 2 anywhere else, so the check cannot run in
      `~/Code/<repo>`, where five active projects live; the skill then said to fix the call, and
      no call works. A first fix widened the project to the path under `~/Code` at any depth.
      Three review rounds each found a new gap in it (a `~/Code/dotfiles` that would share the
      chezmoi repository's name, a submodule, a worktree of a bare repository, a `wt` sibling's
      own path written as the key), so that fix is withdrawn: `vault-stale` and its suite are
      byte-identical to the first increment's. What remains is the rule below for a place
      without a project key: there the notes are still written, the stale check is skipped and
      the final report says so. So knowledge from those five projects reaches the vault, and
      their notes are not checked for staleness. To reverse, or rather to close the gap: a
      change of its own that takes the project from git (the main worktree, not bare, not a
      submodule) and reserves the name `dotfiles`.
    - *Who writes.* The skill said "the top-level session of a line"; a session working without
      a line (in a main checkout) was told neither to write nor to leave it. Done-when 1 says
      "the top-level session", and the skill now says so, with its moment: when the work is done.
      Such a session may have no checkout to check. One rule covers every place without a
      project key: no repository, and a repository that is not the dotfiles or
      `~/Code/<Org>/<repo>`. There `vault-stale` answers `not a git repository` or `not a
      checkout under ~/Code or the dotfiles`, its only two refusals of a place; the notes are
      still written, the check is skipped, a note about files there gets no `describes:` entry
      for them, and the final report says so. This also ends "fix the call and run it again"
      where no call can work. Such a session may also commit on the default branch itself, where
      the range against origin's default branch is empty once the work is there: it gives
      `--base` the commit its work started from.
    - *A dropped PR's notes.* The line that drops a PR is often another session, and the notes
      written were listed only in the first one's final report. The line's queue note now names
      them under `Links`.
    - *A mandate that limits the vault.* Decision 2's sentence in `autonomous-run` read as
      overriding a `May touch` that limits the vault, as this spec's does. Most mandates name
      the vault only for the line's own `Queue/` note, and that is no limit on knowledge notes:
      read as one, it would park every note, which decision 2 was written to prevent. The
      sentence now says that a mandate that names vault paths outside `Queue/`, or rules
      knowledge notes out, keeps its own limit.
    - *The never-store list in `queue`* repeated the old list; it now names people at customers
      too.

## Increments

1. **The parts nothing refers to yet** (branch `feat/second-brain-upkeep`): `vault-stale` and its
   suite, `weekly-research` filing into its folder, the Backups line of `global.md`, the
   `design-records` sentence, this spec and its plan. About 415 lines of non-test code, measured.
   The default branch works with it alone: the command is installed and no instruction calls it,
   and the job writes to a folder that exists in the vault today.
2. **The workflow turned on** (branch `feat/second-brain-upkeep-2`, stacked on the first): the
   `second-brain` skill, the sentences in `queue`, `wt-line` and `autonomous-run`, the Second
   brain line of `global.md`, their pins, and once its PR is open the vault edits (the vault's
   `AGENTS.md`, the Backups note, `describes:` on the Dev Setup notes). No code; about 130 lines
   of instruction text and pins, written and reviewed on the first branch and then taken out of
   it by one commit that the second branch reverts. This increment turns the feature on.
   Its stale-note check, made once the notes carry `describes:`, covers both increments: it runs
   with `--base 983e65b930dc5d09c2f075d5700e79831010e88a`, the commit the first increment started from, whether or not the first has
   merged by then.

## Tests

- `tests/vault-stale.test.sh` (new, with `tests/subjects/vault-stale.tsv`): a fixture vault and a
  scratch repository; a match on an inline list and on a block list; `*` across `/`; another
  project's entry does not match; a renamed file matches under its old and its new name, a deleted
  one under its name; a file an upper branch restores matches with `--base <lower>` and not against
  the default branch; a `Queue/` note is not read; a linked note and a note under a linked folder
  are not read, and the file outside the vault they point at is not opened; no match prints nothing
  and exits 0; an unreadable note (the other matches still printed), an entry without a project
  and a checkout outside the two roots exit 2.
- `tests/weekly-research.test.sh`: the existing inbox cases move to the folder; the title and the
  first tag are asserted; a missing folder fails before the model starts; with `Dev Setup` (and, in
  a second case, `Queue`) a link to a folder outside the vault, the run fails before the model
  starts and that folder stays empty; the same swap made while the model stub runs fails the run
  after it, with that folder empty. Three cases swap after the check and before the create,
  one each for the probe, the note and the queue item: the suite's `stat` stub answers the check's last
  call (decision 7) truthfully and then replaces the folder with a link to an outside folder; that folder must stay
  empty, which holds only when the create is by bare filename from inside the entered folder.
- `tests/fixtures/agent-instructions/rules.tsv`: `sb-offer` is replaced by pins for who and when,
  one note per subject, where, the stale step and linked notes; `sb-never-store`, `g-backups` and
  `g-second-brain` follow the new text; one pin each for the sentences in `queue`, `wt-line`, `autonomous-run`, `design-records`.
- Each new assertion passes the revert check.

## Risks

- **Customer data in the vault.** Unasked writes from client projects raise the chance. Caught by
  the never-store rule, pinned, and by the final report listing every note written.
- **Noise.** Notes that record work, not knowledge. Caught by the "what" rule, one note per
  subject, and the report's list.
- **A dropped PR** leaves a note ahead of reality; the line that drops it corrects the note.
- **The vault has no git.** An edit is undone from the hourly Borg archive.
