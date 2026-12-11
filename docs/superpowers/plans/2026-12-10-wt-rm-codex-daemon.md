# Plan: wt-rm and the shared Codex daemon

**Spec:** `docs/superpowers/specs/2026-12-10-wt-rm-codex-daemon-design.md` (one increment), signed
at `f42a63f`.
**Checkout:** `~/.local/share/chezmoi-fix-wt-rm-codex-daemon-2`, branch `fix/wt-rm-codex-daemon-2`.
Tasks 1 to 4 come from the first line, `fix/wt-rm-codex-daemon`, by cherry-pick. Task 4b then
replaces how Task 1's restart recognises the old daemon (the spec's decision 2).
**Status:** Complete (on `fix/wt-rm-codex-daemon-2`); do not run again.

The line's own session does Tasks 1 to 4: they are small, and each is one file and its suite. Tests
first, shown failing on the code before the change. Run only the suites for what changed
(`./tests/run.sh <exact suite name>`), executed, never through an interpreter. The real Codex
daemon is never killed, stopped, restarted or updated. Comments only where the surrounding code
has them. Tasks 1 to 3 get a task review: 1 and 2 because Task 4 and the advice rely on them, 3
because `wt-rm` is a safety boundary.

## Task 1: `codex-daemon restart` proves the old daemon is gone

**Depends on:** none. **Files:** `dot_local/bin/executable_codex-daemon`,
`tests/codex-daemon.test.sh`. Spec, part 2, "`codex-daemon restart`".

Interface: `cmd_restart` takes no argument and returns only with a daemon launchd started.

1. `trap '' HUP INT` first.
2. `state_of <pid>` prints `daemon` (its command line matches `*codex*app-server*`), `other`, `gone`
   (`kill -0` fails) or `unreadable` (alive, but `ps` fails or prints nothing), from `inspect`,
   which now reads the command line alone (`ps -o command=`), without the environment `eww` appends
   and which could match by accident. `cmd_check` uses it in place of its own copy of those rules.
3. Before the CLI's stop, collect the pids in `daemon.pid` and `daemon-updater.pid` that are
   `daemon` or `unreadable`. Then the CLI's stop, then TERM to each collected pid that is `daemon`.
4. In place of `sleep 1`: poll each second, up to `CODEX_DAEMON_WAIT` (default 10), until no
   collected pid is `daemon` or `unreadable` and `answering` is false. Past it, `die "the old daemon
   is still running (<pids, or: it still answers>), so nothing was started"`.
5. `cmd_ensure` and `cmd_check`, as today.

Tests, section D. The stub's `app-server daemon stop` also removes both pid files, as the real one
does, and gains three switches: `STOP_IGNORED=1` changes nothing; `STOP_SLOW=<n>` makes the next
`<n>` `version` calls still answer `running`; `STOP_SIGNAL=<name>` signals its parent and then
itself.
- `STOP_IGNORED=1` with no daemon pid file: exit 1, `it still answers`, no `launchctl` call.
- `STOP_SLOW=2`: exit 0, one kickstart.
- The server's pid ignores TERM while nothing answers: exit 1, the pid in the output, no
  `launchctl` call. The same for the updater's pid. The fixture is a background `sh` that sets
  `trap '' TERM`, touches a file the suite waits for, and execs `sleep`; each case ends it with
  KILL and reaps it, and the EXIT trap does too.
- The server's pid stops being a Codex process at the stop (the stub's stop names it in a file the
  `ps` stub reads): exit 0, one kickstart, and that process is still alive. A live pid that cannot
  be read, from the stop on or from before it: exit 1, no `launchctl` call.
- `STOP_SIGNAL=HUP`, then `INT`: exit 0, one kickstart.
- The existing restart cases unchanged. In the recycled pid's, the `ps` stub's `eww` form now adds
  `HINT=codex app-server` to the environment it prints, so reading that again would signal it.

Commit: `codex-daemon restart: fail when the old daemon does not stop`.

## Task 2: `codex-daemon update`

**Depends on:** Task 1. **Files:** as Task 1. Spec, part 2, steps 1 to 3.

Interface: `codex-daemon update [--yes]`; exit 0 only when the package was updated and the daemon
restarted. The usage line names it, and so does the header comment.

1. Any argument but a single `--yes`: the usage error, before anything else.
2. Without `--yes`, print `codex-daemon: updating restarts the daemon, which interrupts any running
   review. Continue? [y/N] ` on standard error and read one line from standard input; only `y` or
   `yes`, in any case, goes on. Otherwise `die "not updated"`.
3. `cd "$HOME"`, then `"$REAL" app-server daemon update --from-cli --yes </dev/null`. If it fails,
   say `codex-daemon: the daemon's package was not updated` on standard error at once, so that a
   restart that fails too cannot hide it. Then `cmd_restart`, then exit 1 if the update failed.

Tests, a new section after D; the stub's `app-server daemon update --from-cli --yes` logs
`codex update in <pwd>` to `$CALLS` and fails when `UPDATE_FAIL=1`:
- `update --yes` run from `$T`, with `HOME=$T/home`: exit 0, and `$CALLS` holds, in this order,
  `codex update in <the real path of $T/home>`, `codex stop`, the kickstart. The question is not
  printed.
- `printf 'y\n'` and `printf 'YES\n'`: both print the question, whole, and update.
  `printf 'n\n'`, `printf '\n'` and `</dev/null`: exit 1, `not updated`, `$CALLS` empty.
- `UPDATE_FAIL=1 update --yes`: exit 1, `package was not updated`, one stop and one kickstart. With
  `KICK_STARTS=0` too: exit 1, that message and `did not start within`.
- `update --bogus` and `update --yes extra`: exit 1, the usage line, `$CALLS` empty.
- With no daemon running and no pid files: exit 0, one kickstart.

Commit: `codex-daemon update: update the package and let launchd start the daemon`.

## Task 3: `wt-rm` leaves Codex out of its kill command

**Depends on:** none. **Files:** `dot_config/zsh/functions` (check 4's refusal),
`tests/wt-functions.test.sh` (after the `grace-stays` cases). Spec, part 1, whose text is exact.

`line` is `<pid> <name>`; a name matching `codex*` puts its pid in `codex_pids`, any other in
`busy_pids`. With `codex_pids` empty the output is byte for byte today's. Otherwise, after the "are
still in it" sentence: when `busy_pids` is not empty, `wt-rm does not stop them. Stop the others
yourself — from .worktreehook teardown if the project starts them:` and the kill line; then the
spec's Codex paragraph, `codex-daemon restart`, and the `wt-rm` line.

Tests, each through `lsof_spec`:
- `46311 codex` and `69785 codex-code-mode-host`: exit 1; no line of spaces and `kill`; both pids
  in the Codex sentence; `codex-daemon restart` directly followed by the `wt-rm` line; the
  directory, its lock reason and the branch survive.
- Those two with `5150 node_repl` and `5151 not-codex`: `        kill 5150 5151`; both Codex pids in
  the paragraph; the retry line once.
- The existing cases unchanged.

Commit: `wt-rm: never suggest killing a Codex process`.

## Task 4: the places that name the update

**Depends on:** Task 2. **Files:** `.scripts/provision.sh`, `.scripts/machine-checklist.tsv`,
`README.md`, `AGENTS.md`, `tests/provision.test.sh`. Spec, "Where it is named".

- `provision.sh` step 17: `"${HOME}/.local/bin/codex-daemon" real-bin` still decides whether there
  is a codex, and the wait stays. The `env -i` call, `PIN_TMPDIR`, `CODEX_PIN_CMD` and `CODEX_BIN`
  go; in their place `"${HOME}/.local/bin/codex-daemon" update --yes </dev/null`. The three warnings
  end in `run: codex-daemon update`, and the comment loses its last sentence.
- `machine-checklist.tsv`, `codex-daemon-pin`, step column: `codex-daemon update` in place of the
  long command. Its verify is unchanged.
- `README.md` step 11: the command, and no plain-terminal condition. `AGENTS.md`: the command.
- `provision.test.sh`: `PIN="codex-daemon update --yes"`; the `codex-daemon` stub takes over what the
  `codex` stub did for an update (fail with `fail-codex`, read stdin with `read-stdin-codex`, fail
  while no package is selected), and the `codex` stub, the `getconf` stub and the `codex-env` cases
  go, since the pin's environment is now launchd's (`codex-daemon` section E pins it). Every other
  case of section P and T keeps its assertion, against the new command.

Check: `./tests/run.sh provision`, `provisioning`, `agent-instructions`, and
`rg 'update --from-cli' README.md AGENTS.md .scripts` prints nothing.

Commit: `Provisioning and docs: the Codex pin is codex-daemon update`.

## Task 4b: `restart` recognises the old daemon by its start time

**Depends on:** Tasks 1 and 2. **Files:** as Task 1. Spec, decision 2. It replaces steps 2 to 4 of
Task 1 where they differ. Task review: `codex-daemon` signals processes.

1. `cmd_check` and `inspect` go back to main's, byte for byte.
2. `state_of <pid>:<start>` prints `gone` when `kill -0` fails or the process started in another
   second, `old` when it started in that second, and `unknown` when there is nothing to compare: an
   empty `<start>`, or no epoch from `TZ=UTC0 LC_ALL=C date -j -f '%a %b %d %T %Y' <it> +%s`, where
   `<it>` is `TZ=UTC0 LC_ALL=C ps -o lstart= -p <pid>`. It reads no command line.
3. Before the CLI's stop, `cmd_restart` collects `<pid>:<start>` from each pid file, `<start>` from
   `"startSeconds":<digits>`, empty if absent, in one read of the file. After it, TERM to each that
   is `old` at that moment.
4. `still_running`, on each poll: what is `old` or `unknown`, then `answering`, as now.

Tests, section D. The `ps` stub's `eww` form goes back to main's, without Task 1's hint, because
`check` reads it again. The stub prints `lstart` as the real one does, from a start in seconds, in
the caller's `TZ`, with trailing spaces; the fixtures' pid files record that start as Codex does,
`FOREIGN_PID` gives a pid another command line, and the recycled pid's file another start.
- The existing cases; the recycled pid's, the stop-recycled pid's and the updater's with another
  start, whose command line is the daemon's: exit 0, one kickstart, the process still alive.
- No start recorded; `ps` failing for that pid; `ps` printing something `date` cannot read: exit 1,
  the pid named, no `launchctl` call, the process still alive.
- A process with the recorded start whose command line is not the daemon's is signalled.
- All of it under `TZ=Europe/Brussels`, with a start in a single-digit day.

Commit: `codex-daemon restart: know the old daemon by its start time`.

## Task 5: finish

**Depends on:** Tasks 1 to 4b.

- Run `codex-daemon update` (answered `y`, then `n`) once as a user would, from a checkout folder,
  with the suite's isolated Codex home, live fixture pid and `codex`, `launchctl` and `ps` stubs;
  record what it showed.
- `./tests/run.sh --changed`; `change-facts`; the `sp-architect` review of the whole range; fixes.
- The spec's `**Status:**` to `Implemented` with its PR, this plan's to `Complete`; Codex's
  pre-merge review; the PR.

## Review focus

Inputs the spec implies that a task's tests pin: an answer in capitals (2), no daemon running (2),
a process whose name only contains `codex` (3), a helper process beside the daemon (3), a daemon
slow to stop (1).
