# Project homes: every workspace and `wt` line opens on the project's machine

**Status:** Implemented — the pull request from branch `feat/project-homes`

**Size:** about 260 lines of non-test code (about 370 as built, after the review fixes): `dot_config/zsh/functions` about 130 (the lookup, the
hand-over in `wt` and `dev`), `open-space` about 10, the
`wt-message` helper about 40, the SessionStart hook and its settings entry about 35, the template
about 10, four checklist rows, the `wt-line` skill about 15, `AGENTS.md` and `README.md` about 15.
It rests on the files read for this spec and on PR #55, a comparable hercules change of 90 lines.
One increment.

**Provisioning:** `project-homes`, `fenrir-remote-login`, `peer-host-key`, `herdr-machine`

## Why

fenrir has 24 GB and ran into memory pressure, so since 2026-11-29 Michael works some projects on
hercules (32 GB) and opens them from Herdr on fenrir. Nothing records where a project lives.
`wt` and `dev` open a checkout and its space on the machine they run on, so an agent on the wrong
machine opens the same project a second time and the work is split over two copies.

Michael wants every workspace and `wt` line opened on the machine he chose for the project,
without stepping in, and one easy place to change that choice when a project moves.

## Goals

- One file says where each project lives. It is identical on every machine.
- `wt` and `dev`, run on any machine, open the line or space on the project's home machine.
- When that cannot be done they stop with an error that names the home machine and create nothing.
- A Claude Code session started in a copy that is not the home copy is told so at once.
- A driver can brief a line that was opened on the other machine.

## Not in scope

- Splitting one project's lines over two machines.
- Transferring, comparing or deleting copies. Moving a project's content is a `git pull`, Michael's.
- A command to edit the file. The file is edited through its 1Password note.
- Codex hooks. Codex runs in the same space as its Claude session, so it is on the same machine.
- `wt-rm` and `wt-prepare`. They stay local, so an old copy's lines remain removable where they are.
- A project that exists on one machine only and is asked for from the other by name: `dev` resolves
  names from the local `~/Code`, as today.

## Anti-goals

- Falling back to the local machine, or to the default machine, when the home machine cannot be
  reached. That is the split this change exists to stop.
- A project name in a tracked file, fixture, spec or pull request. The repository is public.

## Measured on 2026-11-30

- Each machine lists the other in `hc machine ls`, state `connected`, version 0.1.22 on both.
  `hc exec --on` works in both directions.
- `herdr-app ls` on a machine answers from that machine's core and lists its own spaces with
  `machine: null`. A space made there appears in the other machine's app under that machine's name.
- `hc exec` starts a program with `PATH=/usr/bin:/bin:/usr/sbin:/sbin`. `zshenv` is sourced only
  from `~/.zshrc`, so only an interactive zsh gets Homebrew, mise and `~/.local/bin`.
- Probe: a throwaway repository `~/Code/Scratch/wt-probe` on hercules. From fenrir,
  `hc exec --on hercules --cwd <repo> -- /bin/zsh -ic '~/.config/herdr-app/bin/wt-app --no-focus "$1"' wt probe`
  exited 0 in 1.6 s with mise and Homebrew on `PATH`. The checkout exists on hercules, locked, and
  its space (Claude, Codex, two shells) shows in fenrir's app as `hercules/<id>`. Standard error
  carries two harmless `can't change option: zle` lines from the interactive shell without a tty.
- `hc exec --timeout` is at most 600 seconds; the default is 60.
- A session's own terminal address is `HC_TERMINAL_ID`. `hc send <machine>/<terminal> <text>`
  pastes text into a terminal on another machine and submits it.
- `scutil --get ComputerName` prints `fenrir` and `hercules`. It is the name
  `.scripts/machine-check.sh` already uses. `$HOME` is `/Users/michael` on both.
- Measured during the run, after sign-off: inside Claude Code's sandbox `scutil --get
  ComputerName` answers `MacBook Pro`, because it cannot reach the configuration daemon.
  `/bin/hostname -s` answers `fenrir` and `hercules` in and out of the sandbox, and equals the
  computer name and `HostName` on both. The lookup therefore reads `/bin/hostname -s`.
- `wt` is already in `sandbox.excludedCommands`, so the `hc` calls inside it need no new escape.
- Measured during the run, 2026-12-01:
  - `hc exec` exits with the remote program's status (3 for `exit 3`), 124 after its timeout,
    and 1 when the working directory does not exist there.
  - A hand-over's `--env WT_DELEGATED=1` does not reach the terminals of the space it opens: a
    second probe line opened with it set, and neither its Claude nor its shell has the variable.
  - `wt-message`, run from this checkout, delivered a brief to that probe line's Claude on
    hercules: the file landed under `~/.local/state/wt-messages/`, and Claude read and followed
    it. Herdr shows an agent the notification wrapped as `<hc from="fenrir/<terminal>">…</hc>`;
    a plain shell receives the bare line.
  - `--env WT_DELEGATED=1` does reach the remote `zsh -ic` (measured with a remote `print` of the
    variable), so the disagreement refusal works across machines.

## Approaches

1. **`wt` and `dev` hand the whole command to the home machine (chosen).** The home machine runs
   the same `wt` it would run for a local caller: checkout, hooks, space, agents and, later,
   `xreview` all work there on today's code. The caller adds a lookup and one remote call.
2. **The calling machine orchestrates.** Only the checkout is made remotely; the caller's
   `open-space` builds the space with `space.new {machine}`. `open-space`, `checkout-spaces` and
   `xreview-app-pane` all select `machine == null` today and would each need remote ids. Far more
   code for the same result.
3. **Refuse only.** Safe and small, but every line for a project on the other machine would need
   Michael, which he ruled out: the line must be created on the right machine without him.

## Decisions Michael made

- The file is `~/.config/code/config.json`:
  `{"default_machine": "<machine>", "projects": {"<Org>/<repo>": "<machine>"}}`.
  `default_machine` names a machine; it never means "this computer". A project without an entry
  lives on the default machine.
- Its only source is a 1Password note, rendered by chezmoi at apply. The rendered file is never
  edited by hand. A move is: edit the note, `chezmoi apply` on both machines.
- No management command. No file transfer. An old copy stays in place after a move.
- On the wrong machine the line opens on the home machine; an error only when that is impossible.

## Design

### The file

`dot_config/code/private_config.json.tmpl` reads the note `op://Private/Project homes/notes`,
parses it as JSON and writes it back pretty-printed, mode 600. The template fails the apply when
the note is not one JSON object with exactly this shape: `default_machine` a string, `projects`
an object whose values are all strings, and every machine named in `.known_hostnames`. Every key
of `projects` must be `<name>` or `<Org>/<repo>`: one or two non-empty segments separated by one
`/`, with no leading `/`, `~` or `.`; a path, a trailing slash or an empty key fails the render and
the message names the key. A typing mistake therefore stops at the apply that
follows the edit and never reaches `wt`. `op-edit ~/.config/code/config.json` finds the note
through the existing `op://…/notes` scan.

### The lookup

One private helper in `dot_config/zsh/functions`, `_code_home <checkout>`:

- The project key is the primary checkout's path under `~/Code` (`_wt_primary`), so a `wt`
  sibling maps to its repository. Both paths are resolved before the comparison, because
  `~/Code` may sit behind a symlink and git reports real paths.
- No rule applies, and everything behaves as today, when the primary checkout is outside `~/Code`
  (the dotfiles included) or the file does not exist (a machine not applied yet). A path that
  exists only as a symlink pointing at nothing is a broken file, not an absent one: the helper
  prints an error and the caller stops.
- Otherwise the whole document is checked first, in one `jq` expression: `default_machine` a
  string, exactly the keys `default_machine` and `projects`, read only from a regular file, `projects` an object, every value a string, every machine name of the form
  `[a-z0-9][a-z0-9-]*`, every key `<name>` or `<Org>/<repo>` as the template requires (pre-merge
  review, round 5: a key no checkout can have must not fall through to the default). A file that fails this, or cannot be parsed, is an error: the helper
  prints it and the caller stops. A broken entry for one project therefore never falls back to
  the default for that project, or for any other.
- The home is the project's entry when the key is present, else `default_machine`.
- This machine's name is `/bin/hostname -s`, by its full path. An empty answer is an error and
  the caller stops.
- The lookup and the hand-over find `git` on a fixed `PATH` (`/usr/bin` first), not the
  caller's, because the answer decides where an unsandboxed `wt` runs. The file is read once:
  one `jq` call checks its shape and yields the home. A dangling link is reported only for a project
  the rule covers: a repository outside `~/Code`, the dotfiles included, is still left alone.
- The lookup checks names by form, not against the known machines: only the validated render
  writes the file, and a name is checked against `hc machine ls` before anything is sent to it.

The file path is fixed at `$HOME/.config/code/config.json`. It does not follow `XDG_CONFIG_HOME`,
which a repository's environment can redirect.

### `wt` on a machine that is not the home

Checked before anything is created, in this order; each refusal names the project's home and
this machine, creates nothing and returns 1.

1. `WT_DELEGATED` is set: this call was itself handed over, so the two machines disagree about the
   home. Refuse and say to run `chezmoi apply` on both.
2. The home machine is not `connected` in `hc machine ls`. Refuse.

A checkout of the same line that already exists here, in the old copy, does not stop the
hand-over: the home machine's own `wt` decides whether it creates or reopens, exactly as it would
for a caller sitting there. The caller prints a notice naming the old checkout and both machines,
because work may sit in it; nothing touches it.

Then hand over:

```
hc exec --on <home> --cwd "$HOME/Code/<key>" --timeout 600 --env WT_DELEGATED=1 -- \
  /bin/zsh -ic '"$HOME/.config/herdr-app/bin/wt-app" --no-focus "$@"' wt <branch> [<start-point>]
```

- Branch and start point travel as arguments, never inside the shell string. The machine name is
  checked against the pattern above and against `hc machine ls` before use.
- The command runs in the home machine's primary checkout. The remote script first requires
  the primary checkout git resolves from its working directory (`_wt_primary`), resolved, to be
  the home machine's resolved `~/Code` followed by the project key as written (the caller passes
  the key as the first argument), and exits 1 otherwise. It asks git, not the file system: an
  empty `.git` folder inside an enclosing repository is refused, a project folder that is a link
  to another project is refused (pre-merge review, round 4), and `wt` never acts on another
  project. A primary checkout made with `--separate-git-dir` is refused too (corrected during
  the run): for it `_wt_primary` answers the git directory, on today's code as well, so a local
  `wt` there already misplaces its checkout; accepting it remotely would repeat that. A start point is
  resolved there; with none, the branch starts from that checkout's HEAD.
- The remote call always passes `--no-focus`: focus belongs to a screen. Unless the caller passed
  `--no-focus`, the caller then selects the new space on its own screen, finding it in
  `herdr-app ls` by machine and exact folder, `$HOME/Code/<key>-<slug>` (`$HOME` is the same on both
  machines; a peer whose `~/Code` is a symlink therefore yields "its space is not in `herdr-app ls`";
  measured 2026-12-01: `~/Code` is a plain folder on both).
- On success it prints one line with the home machine, the checkout path and the address of the
  new Claude terminal (`<home>/<terminal>`), which a driver needs for the brief.
- A non-zero exit, a timeout or a missing remote checkout is reported with the remote output and
  returns 1. A timeout (`hc exec` exit 124) or a remote shell ended by a signal (a status over
  128) may leave the checkout unprepared on the home machine, and only then does the message
  give the existing recovery, `wt-prepare <branch>` run there; any other status is reported as a
  failed hand-over with that status, and nothing more: a remote `wt` that fails prints its own
  recovery.
- A `hc machine ls` that exits non-zero or prints anything but a machine list is refused as `hc machine ls failed`,
  followed by hc's own output (standard error included) and `nothing was created.`; only a
  successful listing that lacks the home, or lists it in another state, is refused as not listed as
  connected.
- After the remote call returns, the caller reads `herdr-app ls` up to ten times, one second apart,
  until the new space is listed with a Claude terminal (`dev` needs only the space); if the space is
  listed without one it is used and `wt` says there is no Claude terminal in it, and if it never
  appears `wt` says its space is not in `herdr-app ls`.
- `hc`, `herdr-app` and `jq` are called by pinned paths (`$HOME/.local/bin/hc`,
  `$HOME/.local/bin/herdr-app`, `/usr/bin/jq`), with no environment override: `wt` runs outside
  the sandbox, and a repository's environment must not choose what it executes. The suites run
  with a temporary `HOME` that holds a fake `hc`.
- A hand-over always sets `_WT_NOTICE`, so `wt-prompt` holds its popup open: the remote `wt`'s
  own notices (an untrusted mise config, a never-prepared checkout) come back only as text.

`wt` run on the home machine is unchanged, and so is `wt-prompt`, which calls `wt`.

### `dev` on a machine that is not the home

After resolving the repository, `dev` does the same lookup and the checks 1 and 2. It passes the
checkout's path relative to its own resolved `~/Code`; the remote script resolves that against
the home machine's `~/Code`, which may sit elsewhere on disk, and first requires git's top
level for `<path>` to be `<path>` itself (so an enclosing repository is never opened), the primary
checkout git resolves for it to be `~/Code/<key>` (the caller passes its project key as an
argument; both comparisons take the resolved `~/Code` followed by the name as written, so a folder
that is a link to another checkout is refused) and, for a linked checkout, its branch to be the one the caller's checkout is on, compared as full refs (two branch names can flatten to the same folder name, and a short name's spelling depends on each copy's other refs). It
exits 1 otherwise, so the remote `dev` never falls through to its name matching and picker, and
never opens another line under the same path; only then does it run
`dev --no-focus <path>`. The caller selects the space on its own screen unless `--no-focus` was
given; when the space never appears in `herdr-app ls`, `dev` says so, naming the home, and still
exits 0.

`open-space --pick` (the app's worktree picker) opens a space without `dev` today, and unlike
`dev` it can open a detached checkout. It keeps that path whenever no rule applies or this
machine is the home. Only when the lookup names another machine does it hand its selection to
`dev`, which hands over; a broken file stops it with the lookup's error. One case is given up
knowingly: a detached checkout picked on a machine that is not the home is refused by the home
machine's `dev` with its existing message, and nothing opens. It opens from the picker on the
home machine as today. A second remote path only for detached checkouts in an old copy is not
built.

### Agents

- **SessionStart hook** `dot_claude/hooks/executable_project-home.sh`. It calls the same
  `_code_home` through zsh, so the rule lives in one place. In a copy that is not the home copy
  it adds context: this project lives on `<home>` and this copy is not the working copy; do not
  edit or commit here; `wt` and `dev` run from here open on `<home>`, so a line is still opened
  with `wt`; report to Michael if that hand-over fails. A broken file gets a one-line warning. Otherwise
  it prints nothing. It never blocks a session.
- **`wt-line` skill.** Opening: `wt` may open the line on another machine and prints where.
  Briefing: a line on another machine is not in `ListAgents`; the driver sends the brief with
  `wt-message`, and the line reports back with it.
- **`wt-message <machine>/<terminal> brief|report <file>`** (`dot_local/bin`, zsh started without
  startup files (`#!/bin/zsh -f`), pinned `hc` and `jq`). It holds the delivery rules in one place, where a suite can hold them:
  1. For a brief it first builds the return address from this machine's name (`/bin/hostname -s`) and
     `HC_TERMINAL_ID`, and stops when either is empty or not of the form `[a-z0-9][a-z0-9-]*`: a
     driver outside a Herdr terminal cannot be reported to.
  2. It copies the file with `hc file write --on <machine>` to
     `~/.local/state/wt-messages/<id>.md` on the recipient's machine, outside every checkout, so
     a message is never staged and never blocks `wt-rm`. `<id>` is new for each message: the
     date, a name and a random suffix, from `[a-z0-9-]` only.
  3. It builds the notification:
     `: driver brief <id> is in the file <absolute path> - read it and follow it - report to <machine>/<HC_TERMINAL_ID>`,
     or `: line report <id> is in the file <absolute path> - read it`.
  4. It checks the whole expanded notification: after the leading `:`, only letters, digits,
     spaces, `/`, `.` and `-`. Anything else, a malformed `HC_TERMINAL_ID` included, stops it
     before any send.
  5. It checks the recipient terminal with `hc get`: its `app` must be an agent and its state
     `idle` or `working`. It stops otherwise. An agent waiting at a prompt (`blocked`) is
     refused, because the Enter that follows a paste could answer its dialog; the script never
     passes `--force` to `hc send`. (Added during the run, after the task review.)
  6. It sends the notification with `hc send`.
  Any stop prints why and exits 1; the sender then tells Michael.
- **Why that shape.** Herdr cannot bind a send to an agent session: a terminal whose Claude has
  exited holds a shell. For the moment between step 5 and step 6 the notification is inert in a
  shell: `:` is the builtin that does nothing, and nothing after it expands or runs. The
  message's own text never travels through `hc send`.
- `wt` prints a Claude terminal address only when the space has a terminal whose `app` is
  `claude-code`; otherwise it says there is none.
- `.chezmoiignore` re-includes `.claude/hooks/project-home.sh`.
- `global.md` is at its 150-line limit and is not changed: the rule reaches every session through
  `wt` itself and the hook.

### Provisioning

Rows in `.scripts/machine-checklist.tsv`, each with a verify:

| Row | Machines | By | What |
|---|---|---|---|
| `project-homes` | all | script | chezmoi renders `~/.config/code/config.json` from the note |
| `fenrir-remote-login` | fenrir | you | Remote Login on (new); `hercules-sharing` keeps hercules' own check |
| `peer-host-key` | all | you | `ssh <other> true` once, host key compared; replaces `hercules-host-key` |
| `herdr-machine` | all | you | the existing row, widened from fenrir: each machine lists the other |

`tests/provisioning.test.sh` holds the `**Provisioning:**` line against these ids.

### Documents

`AGENTS.md` gains the rule (the file, its source, what `wt` and `dev` do, the dotfiles exempt).
`README.md` gains the procedure for moving a project, with one stop rule up front.

## Risks and limits

- **`hc send` text is indistinguishable from typing.** The notification arrives as typed text
  in the other session and declares where it came from; nothing authenticates it or the file. This is not new: any unsandboxed agent can already call `hc send`. A sign-off
  still counts only when Michael types it.
- **600 seconds.** A setup hook that runs longer is ended with the hand-over. The probe had no
  hook. If a real project hits the limit, the fallback is `hc run --on` with `hc wait`, a spec
  change.
- **The note must exist before the merge.** A missing 1Password item fails every `chezmoi apply`.
- **Both machines must be applied after a move, the losing machine first.** Once the old home is
  applied it hands over to the new home, which until its own apply still names the old one:
  check 1 turns that into a refusal. Applied in the other order, both machines consider
  themselves home until the second apply and either would create a line. The README procedure
  fixes the order; an edit that moves projects in both directions has no safe order, so no line
  is opened between its two applies. Detecting the state would cost a remote call on every
  local `wt`; not built.
- **Existing sessions on hercules.** Nothing here touches panes, logins or the core on hercules; the hand-over opens a
  space the way a local `wt` does.

## Testing

- `wt-functions` (heavy, zsh): the lookup (no file, outside `~/Code`, default, entry, broken
  file, an entry that is not a string, no `projects`), each refusal, a line that only the old
  machine has (the hand-over happens, the old checkout is untouched, the notice names it), a symlinked `~/Code`, the notice held by `wt-prompt`, a missing remote path and a branch mismatch for `dev`
  exiting 1 without the picker, and the hand-over's exact argv against a fake `hc`, a remote
  directory with an empty `.git` inside an enclosing repository exiting 1 and a primary checkout
  whose `.git` is a file refused, and a branch name with shell metacharacters handed over intact. `dev` (and `dev-topology`'s subject map) likewise.
- `wt-message`, against a fake `hc`: the file lands under the unique path; the notification
  starts with `:` and carries the kind, that path and, for a brief, the return address (its
  wording is not pinned); a second message gets another id; a missing or malformed
  `HC_TERMINAL_ID`, a recipient that is not an agent and a failed write each send nothing, and
  the first of those writes nothing either. Each built notification is also run
  in an interactive zsh: exit 0, no output, nothing changed.
- `herdr-app`: `open-space --pick` with a checkout whose home is elsewhere hands the selection to
  `dev` and neither creates nor selects a local space; with no file, a detached checkout still
  opens locally as today, and with a home elsewhere a detached checkout is refused and no local
  space is made.
- A suite for the hook: home copy silent, other copy warns and names the home, broken file warns.
- `claude-settings` for the hook entry; `agent-instructions` if the skill is pinned there.
- The template: rendered against a stub note in a suite, good and bad JSON, unknown machine, a mistyped key.
- Acceptance, live: from fenrir, `wt` in the probe repository opens on hercules and prints the
  terminal; from hercules, a repository whose home is fenrir opens on fenrir; with the peer
  disconnected, the refusal. Fixtures use invented names only.

## After merge

For machines already set up, in this order:

1. Before merging: create the note "Project homes" in the Private vault with the JSON above.
2. Merge, then `git -C ~/.local/share/chezmoi pull --ff-only` and `chezmoi apply` on one
   machine. Until the other is applied it has no file and behaves as today.
3. The same pull and `chezmoi apply` on the other machine, before opening any line.
4. Remove the probe on hercules: `wt-rm probe` in `~/Code/Scratch/wt-probe`, then delete the folder.
