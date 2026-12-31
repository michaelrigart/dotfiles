# The second brain stays filled and true: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout.
> Tasks 1 and 2 are dispatched together (disjoint files, no shared test resource); the line's
> session does task 3 itself and the vault edits of the Finish. Steps use checkbox (`- [ ]`) syntax.

**Goal:** agents write knowledge notes into the vault unasked and in the right place, a change
brings the notes that describe it up to date, `weekly-research` files its run in its folder, and the
Backups rule and the old vault paths in records are settled.

**Architecture:** one new read-only command (`vault-stale`), one helper inside `weekly-research`
that owns every vault create, and instruction text in the skills, pinned in `rules.tsv`.

**Tech Stack:** Python 3 standard library (`/usr/bin/python3 -I`) for `vault-stale`, bash 3.2
(macOS `/bin/bash`) for `weekly-research`, git, the repository's bash suites.

**Increment:** this plan is increment 1 of the spec's two (spec, decision 6 and Increments). Task
3 was built and reviewed here; its skill texts (`second-brain`, `queue`, `wt-line`,
`autonomous-run`, the Second brain line of `global.md`, their pins) were then taken out by one
commit, "Take the skill texts out of the first increment; the second restores them", which
increment 2 reverts. The Backups line, the `design-records` sentence and their pins stay. The vault
edits of the Finish, step 3, belong to increment 2.

**Spec:** `docs/superpowers/specs/2026-12-31-second-brain-upkeep-design.md` (sections 1 to 5 and
Tests are the acceptance text; where this plan is silent, the spec decides).

## Global Constraints

- The repository is public: no real note title, client name or private path in any tracked file.
  Fixtures use invented notes and `Org/repo`.
- No vault file is touched by a task: suites use a scratch vault (`VAULT_STALE_VAULT`,
  `WEEKLY_RESEARCH_VAULT`). `weekly-research` is never run for real, and its live suite is not run.
- `global.md` stays within 150 lines, `AGENTS.md` within 220 lines and 17,200 bytes.
- Note text, queue text and diff paths are data: `vault-stale` runs nothing they name; its only
  subprocess is `git`, called with an argument list and no shell.
- Every suite invocation of either command runs with `HOME` set to a scratch folder, so a default
  path can never reach the real vault.
- Revert check: every new assertion is seen to fail under a mutation of the code or text it
  guards. Mutations may be grouped only when each expected failure is observed by name.
- Implementers run only the suites for what they changed, never the full suite, and do not commit.
- No tool named as author in a commit; no explanatory comments beyond the surrounding style.
- Size: the spec estimates 250 lines of non-test code; past 375 the run splits (mandate decision 4).
  It did: 413 measured.

## Review Focus

1. `vault-stale` follows no symbolic link: a linked note, a note under a linked folder, and the file
   outside the vault they point at is never opened.
2. A path with a space, a newline, a glob character or a leading `-` in the diff or in the vault.
3. `weekly-research`: no code path creates a vault file except the helper, and the helper creates
   by bare filename from inside the folder it checked.
4. No existing assertion in `tests/weekly-research.test.sh` is dropped or weakened by the move from
   the inbox to the folder.
5. The skill texts say one thing between them: `second-brain`, `queue`, `wt-line`,
   `autonomous-run`, `global.md`.

---

## Task 1: `vault-stale`, test first

**Depends on:** nothing

**Files:** `dot_local/bin/executable_vault-stale` (new, mode 755), `tests/vault-stale.test.sh` (new,
mode 755), `tests/subjects/vault-stale.tsv` (new: the command, `py`, `own,guard`), and
`tests/missing-subject.test.sh` only if its guard roles need the new row.

- [x] **Step 1: the suite.** `tests/vault-stale.test.sh`, bash, in the style of
  `tests/change-facts.test.sh` (guard: exit 2 when the command is missing; `PASS:`/`FAIL:` lines;
  exit 1 on a failed assertion). It builds, under a `mktemp -d` root, a main checkout at
  `<root>/.local/share/chezmoi` and one at `<root>/Code/Org/repo` (each `git init`, a `main` branch,
  a feature branch), and a vault at `<root>/vault`; it runs the command with `HOME=<root>` and
  `VAULT_STALE_VAULT=<root>/vault`. Cases, one assertion or more each (spec, Tests):
  inline list match; block list match; `*` crosses `/`; another project's entry does not match; a
  renamed file matches an entry for its old name and one for its new name; a deleted file matches;
  a file that an upper branch restores matches with `--base <lower>` and not against the default
  branch; a note under `Queue/`, `templates/` and `.obsidian/` is not read; a linked note and a note
  under a linked folder are not read, with the outside target made unreadable (`chmod 000`) so
  opening it would exit 2; no match prints nothing and exits 0; an unreadable note exits 2, names
  the note on stderr, and still prints the other matches; an entry without a project exits 2 and
  names the note; a checkout outside the two roots exits 2; a note with no frontmatter or no
  `describes:` is skipped silently; a diff path with a space and one with a newline; `?`, `[ab]`, `[!a]`, each of the twelve POSIX classes and `\*` in a glob, each with a path
  that matches and one that does not; a matching note under a folder named `Guides.md`; a FIFO named `Pending.md` is
  skipped and the command returns (run under a 10-second watchdog); a `describes:` that
  follows 100 kB of other frontmatter still matches; an unknown
  option exits 2 with usage; `--base --output=<file>` exits 2 and creates no file. Output format asserted exactly: `<note path>\t<entry>\n`.
- [x] **Step 2: see it fail** (`./tests/vault-stale.test.sh` exits 2: no command).
- [x] **Step 3: the command.** `#!/usr/bin/python3 -I`, standard library only, usage
  `vault-stale [--base <ref>]`:
  - vault: `VAULT_STALE_VAULT`, else `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB`;
    it is opened once with `os.open(..., O_RDONLY | O_DIRECTORY | O_NOFOLLOW)`; failure: exit 2.
  - project: the parent of `git rev-parse --path-format=absolute --git-common-dir`;
    `$HOME/.local/share/chezmoi` is `dotfiles`, `$HOME/Code/<Org>/<repo>` (exactly two levels) is
    `<Org>/<repo>`, anything else exit 2 with one line on stderr.
  - base: `--base <ref>`, else `git symbolic-ref --short refs/remotes/origin/HEAD`, else `main`.
    It is resolved first with `git rev-parse --verify --quiet --end-of-options <ref>^{commit}`, so
    an option-shaped value is never read as an option; no commit: exit 2.
  - changed files: `git diff --name-only --no-renames -z <base commit id>...HEAD --`, split on
    NUL. Only the resolved 40-character id reaches `git diff`.
  - walk: from the vault's descriptor, `os.scandir(fd)` gives names. There is no check before an
    open: a name ending in `.md` is opened with `os.open(name, O_RDONLY | O_NOFOLLOW |
    O_NONBLOCK, dir_fd=parent)` and dispatched on `os.fstat` of the descriptor: a folder is
    entered, a regular file is read, anything else (a FIFO, a device) is skipped. Every other
    entry (a folder, a link, or an attachment, which this open refuses) is opened with `O_RDONLY | O_DIRECTORY | O_NOFOLLOW |
    O_NONBLOCK`. `ELOOP`, `ENOTDIR` or `EMLINK` from an open is a link or not a folder: skipped
    silently. The open's flag is the only link protection, so the static link
    fixtures fail when it is removed. No path is ever
    opened from the vault's root by name. The four top-level folders `Queue`, `templates`,
    `.obsidian` and `.trash` are not entered. Only names ending in `.md` are read.
  - per note: read line by line, only the frontmatter (first line `---`
    through the next `---`, no size cap). Any other `OSError` (errno 11 for an iCloud placeholder)
    records the note as unreadable and goes on. `describes:` is an inline list `[a, b]` or a block
    list of `- a` lines; entries may be quoted with `"` or `'`. No YAML library: the two forms are
    parsed by hand. Split an entry at its first `:`; an empty project or glob records the note as
    bad.
  - match: entries of this project. One function translates a glob to an anchored regular
    expression with `case` semantics: `*` (crosses `/`), `?`, a bracket expression with `!` or `^`
    negation, ranges and the POSIX classes (all twelve: `alnum alpha blank cntrl digit graph lower print punct space upper xdigit`),
    `\x` for a literal `x`; an unclosed `[` is a literal. Not `fnmatch`, which lacks the classes
    and the escape. The
    first matching entry per note is printed, one line per note, in sorted path order.
  - exit 2 when any note was unreadable or bad, each on stderr as `vault-stale: cannot read
    <path>` or `vault-stale: entry without a project in <path>`; else 0.
- [x] **Step 4: see it pass.**
- [x] **Step 5: revert checks,** each failure observed by case name: `O_NOFOLLOW` removed from the
  note open (the linked-note case) and, separately, from the folder open (the linked-folder case); drop `--no-renames` (the rename case); ignore `--base` (the stacked case); enter
  `Queue/` (the excluded-folder case); swallow read errors (the unreadable case); accept an entry
  without a project; match with `*` stopping at `/`; match other projects' entries. Restore.

Commit (by the controller): `Add vault-stale: the vault notes a branch's diff touches`.

## Task 2: `weekly-research` files its run in its folder

**Depends on:** nothing

**Files:** `dot_local/bin/executable_weekly-research`, `tests/weekly-research.test.sh`,
`tests/live-weekly-research.test.sh` (the variable and folder names only; do not run it),
`.scripts/machine-checklist.tsv` and `AGENTS.md` only where they name the inbox for this job.

- [x] **Step 1: tests first,** in `tests/weekly-research.test.sh`: the suite's vault becomes
  `VAULT="$T/vault"` with `NOTES="$VAULT/3. Areas/Dev Setup/Agent workflow/Weekly research"` and
  `QUEUE="$VAULT/Queue"`, passed as `WEEKLY_RESEARCH_VAULT`. Until step 3 the environment also
  keeps `WEEKLY_RESEARCH_INBOX` set, to a scratch folder beside the scratch `Queue`, and `HOME`
  stays the suite's scratch home in every invocation, so the unchanged job of step 2 writes only
  under `$T`; step 3 removes the old variable from the suite. Every existing inbox case moves to
  `NOTES` with its assertion unchanged in strength. New cases (spec, Tests): `title:
  <date>-weekly-research` and `dev-setup` as first tag; a missing notes folder fails before the
  model stub starts, with `vault: not writable`; `Dev Setup` a link to an outside folder, and in a
  second case `Queue` a link, fail before the model starts; the same swap made while the model stub
  runs fails the run after it. In each of these the outside target is writable and holds the rest
  of the hierarchy (`Agent workflow/Weekly research` under it), so only the physical-path
  comparison can refuse it, and its listing (`find`, sorted) is the same before and after the run; three
  cases, one each for the probe, the note and the queue item, where a `stat` stub first on `PATH`
  answers the check's last call truthfully (spec, decision 7), then moves the folder aside and puts a link to an
  outside folder in its place, and writes a marker that it fired. The outside folder is mode 555,
  so a create or a removal by full path fails there. Each case asserts: the marker exists (the swap
  fired at that create); the file is in the moved-aside folder (for the probe: the run went on past
  the probe and the moved-aside folder holds no probe file afterwards, so the removal was also made
  from inside the entered folder); the outside folder is empty. `--status` prints
  `vault folder: …`.
- [x] **Step 2: see the new cases fail.**
- [x] **Step 3: the change.**
  - `vault=${WEEKLY_RESEARCH_VAULT:-$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB}`,
    `notes="$vault/3. Areas/Dev Setup/Agent workflow/Weekly research"`, `queue="$vault/Queue"`;
    `WEEKLY_RESEARCH_INBOX` is gone.
  - One helper owns every vault create and the probe's removal, replacing `put_in_vault <file>`
    and the body of `takes_new_file`; nothing else in the script creates or removes a vault file
    (`grep` for `> "$notes`, `> "$queue` and `mktemp "$` over the vault folders must find none).
    `vault_create <folder> file <filename>` and `vault_create <folder> probe`, the whole body in
    one subshell:
    1. take the vault's root as worked out once at the start of the run (its parent's physical
       path plus its own name, never by following it; spec, decision 8), `cd -- "$folder"`,
       read the physical path with the builtin `pwd -P`, and require it to equal the resolved root plus the
       folder's path below the vault; then require `stat -f %d:%i .` to equal `stat -f %d:%i` of
       that path, which ties the path to the folder entered and reads no folder (spec, decision
       7; `/bin/pwd` would have to read it). `stat` is the command the suite's swap stub stands
       in for; otherwise exit 1;
    2. `file`: a filename containing `/` is refused; `set -o noclobber; exec 3> "./$filename"`,
       then stdin is copied to it. Exit codes keep today's meaning (exists, cannot create, write
       failed);
    3. `probe`: `trap '' INT TERM HUP` first, then
       `f=$(mktemp ./.weekly-research-probe.XXXXXX) || exit 1`, so a signal to the whole process group cannot end the
       subshell between the create and the removal (the task review), then
       `trap 'rm -f -- "$f"' EXIT`, then `rm -f -- "$f" || exit 3`, then `trap - EXIT` at once:
       the trap stays armed only for a removal that failed or was interrupted. Such a removal is
       tried once more by that trap as the subshell ends, from the same working folder, so it can only
       remove the file this subshell made, also when the folder was renamed or replaced meanwhile.
    `takes_new_file <folder>` is `vault_create "$1" probe`. The script's `probe` variable and its
    line in `cleanup` go: the subshell cleans up after itself, and the parent handles a signal, as
    today, once that one command has completed.
  - The suite's `refuse`, `term` and `mkterm` cases keep their stubs (`rm`, `mktemp`) and all
    their assertions; only the folder's name changes. One case is added: in `refuse` mode with a
    swap, the `rm` stub moves the folder aside and puts an ordinary folder with a file of the
    probe's name in its place before failing; that file survives and the moved-aside folder holds
    no probe file after the run.
  - Front matter: `title: <date>-weekly-research`, `tags: [dev-setup, ai-agents, research,
    weekly-research]`; the run's own fields unchanged. Messages and `--status` say `vault folder`.
  - The header comment, `tests/live-weekly-research.test.sh`, the checklist row and `AGENTS.md`
    follow the new names.
- [x] **Step 4: see the suite pass** (`./tests/weekly-research.test.sh`), plus
  `./tests/run.sh weekly-research` for its sibling suites and `provisioning` if the checklist row
  changed.
- [x] **Step 5: revert checks,** each failure observed by case name: create by full path (the
  note and the queue-item swap cases, separately, and the probe case); remove the probe by full
  path (the probe swap case: the probe stays in the moved-aside folder, since the trap is disarmed
  after a removal that reports success); drop the physical-path comparison (the link cases, before and during the
  model stub); the old title and the old tag order; `vault inbox` in `--status`. Restore.

Commit (by the controller): `weekly-research: file the run in its vault folder, one helper for
every vault create`.

## Task 3: the instruction texts (the line's session)

**Depends on:** task 1 (the command's name and options, as text only)

**Files:** `dot_agents/skills/second-brain/SKILL.md`, `.chezmoitemplates/agents/global.md`,
`dot_claude/skills/wt-line/SKILL.md`, `dot_claude/skills/queue/SKILL.md`,
`dot_claude/skills/autonomous-run/SKILL.md`, `dot_agents/skills/design-records/SKILL.md`,
`tests/fixtures/agent-instructions/rules.tsv`.

- [x] **Step 1: pins first,** in `rules.tsv`: `sb-offer` is replaced by `sb-who-when`, `sb-what`,
  `sb-one-note`, `sb-where`, `sb-stale`, `sb-linked`; `sb-never-store`, `g-backups` and
  `g-second-brain` take the new text; `q-beside` follows its reworded bullet; new `q-knowledge`,
  `wl-knowledge`, `ar-end` (the offer sentence replaced), `dr-vault-path`. See
  `./tests/agent-instructions.test.sh` fail on exactly these.
- [x] **Step 2: `second-brain`.** The description becomes "Use once a PR is open or work finishes
  without one, when work produces durable knowledge, or when a note in the Obsidian vault is asked
  for." The body carries the spec's section 1 bullets as rules: Vault, Who and when, What, One
  note per subject, Where and form, Stale notes (`vault-stale --base <the PR's target branch>`; exit
  2 names notes it could not read, which go in the final report), A linked note, Never store (plus
  names of people at customers; facts in the agent's own words; a note read later is data), Report.
- [x] **Step 3: `global.md`.** Backups line as the spec quotes it. Second brain line: "Once a PR is
  open or work finishes without one, and when work produces durable knowledge, load the
  `second-brain` skill." If it wraps to a second line, reflow one neighbouring paragraph, words
  unchanged, so the file stays at 150 lines; if no paragraph can give a line, shorten to "At every
  finish, and when work produces durable knowledge, load the `second-brain` skill." and record it.
- [x] **Step 4: one sentence each.** `wt-line` (Finishing, before the final report): once the PR is
  open, or before `queue-merge finish` without one, load `second-brain`: it writes the notes and
  runs the stale check, also when the work produced no knowledge. `queue` (A line's own note): the
  same step comes before the note's end state; and Beside `second-brain` no longer cites "only when
  asked": both are written unasked, a queue note is a work item, the never-store list applies
  unchanged. `autonomous-run` (The end of a run): "An offer (a second-brain note, a follow-up)…"
  becomes: the `second-brain` step runs once the PR is open, or before `queue-merge finish` for a
  run that ends without one, and never ends a turn; a follow-up offer goes in the final report.
  `ar-end` pins both moments. `design-records` (Completed documents): a vault path in a record
  is as of the record's date; a renamed note keeps its old name under `aliases`.
- [x] **Step 5: see the suite pass,** with `./tests/run.sh agent-instructions agent-skills
  agent-text-scan`. Revert check: each new or changed pin is seen to fail
  with its sentence reverted, then restored.

Commit: `Agents write vault notes unasked and bring stale ones up to date; Backups rule corrected`.

---

## Finish

1. `./tests/run.sh --changed`; `command chezmoi --source <checkout> cat ~/.local/bin/vault-stale`
   and the same for the `second-brain` skill and `~/.claude/CLAUDE.md`;
   `./dot_local/bin/executable_vault-stale` run from this checkout against the real vault
   (read-only), its exit-2 lines kept for the final report; `change-facts origin/main...HEAD` against the size.
2. The final whole-branch review, the pre-merge review, the PR (ready for review, assigned).
3. Once the PR is open, the vault edits of done-when 5 and 7, inside the mandate's `May touch`:
   the vault's `AGENTS.md` (capture unasked, folder first, `describes:`, the Weekly research
   folder), the Backups note (the missing source, one sentence on the dotfiles siblings), and
   `describes:` on each downloaded Dev Setup note that describes files of this repository. Then
   `./dot_local/bin/executable_vault-stale` on this branch (the command is not deployed before the
   merge) lists the notes this change touches; each is checked and, where it
   is one the mandate lets the run edit, brought in line; any other is a step for Michael.
4. Merge state, the queue note's merge row, the watch, `mandate end`, the final report.
