# wt-rm and the shared Codex daemon

**Status:** In progress (branch `fix/wt-rm-codex-daemon-2`)

**Sign-off:** Michael, 2026-12-10, in the line's own pane: "yes go", to this spec as presented at
`99e7dfc`, after the spec review approved it in its sixth round.

**Size:** about 75 lines of non-test code: `dot_config/zsh/functions` 15, `codex-daemon` 40,
`provision.sh` 20 (mostly deleted), `machine-checklist.tsv` one row. One increment. Safety
boundary: `wt-rm` is deletion tooling; when it refuses does not change, only what it then advises.

**Provisioning:** `codex-daemon-pin`

## Summary

On 2026-12-10 `wt-rm` refused because processes were still in a checkout, and the kill command it
printed stopped the shared Codex daemon while another line's review ran. The daemon was in that
checkout because the update command had been run there.

1. `wt-rm` never puts a Codex process in its kill command. It says why, and gives `codex-daemon
   restart` for when no review is running.
2. A new command, `codex-daemon update`, asks, updates the daemon's package, and leaves the daemon
   started by launchd: from `~`, without the terminal's environment. It replaces the long command.
3. `codex-daemon restart` fails when the old daemon does not stop; today it reports success. Both
   other parts rely on it.

Yours to know: the update restarts the daemon twice, a few seconds apart.

One change from the goal you accepted: item 2 there ("if `wt-rm` can't tell, no kill command") is
gone. With this rule there is nothing to tell: any Codex process is left out, daemon or not.

## Mandate

- **Goal.** `wt-rm` never leads Michael to kill the shared Codex daemon, and updating Codex never
  leaves the daemon running inside a checkout.
- **Done when.**
  1. No process whose name starts with `codex` is ever in `wt-rm`'s kill command. The refusal
     names them, says that one may be the shared daemon, and gives `codex-daemon restart`, for when
     no review is running, then the same `wt-rm`: `wt-functions` cases.
  2. `wt-rm` still refuses whenever it does today, and the other processes still get their kill
     command: the existing `wt-functions` cases pass unchanged, and a mixed case passes.
  3. `codex-daemon update`, run from any folder, updates the package and leaves the daemon started
     by launchd; it asks first, and `--yes` skips the question: `codex-daemon` cases.
  4. `codex-daemon restart` exits 1 when the old daemon is still running or answering after it was
     told to stop, so it succeeds only with a daemon launchd started: `codex-daemon` cases.
  5. `README.md`, `AGENTS.md`, `.scripts/provision.sh` and the `codex-daemon-pin` row name
     `codex-daemon update`, and `rg 'update --from-cli' README.md AGENTS.md .scripts` prints
     nothing.
  6. `./tests/run.sh --changed` is green, Codex's pre-merge review approves, and the PR is open,
     ready for review, assigned to Michael, with its merge state.
- **May touch.** This repository only: `dot_config/zsh/functions`,
  `dot_local/bin/executable_codex-daemon`, `.scripts/provision.sh`,
  `.scripts/machine-checklist.tsv`, `README.md`, `AGENTS.md`; `tests/wt-functions.test.sh`,
  `tests/codex-daemon.test.sh`, `tests/provision.test.sh` and their maps under `tests/subjects/`;
  `docs/superpowers/`. Outside it: this line's notes in the vault's `Queue/`. Not the real Codex
  daemon: never killed, stopped, restarted or updated.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The wording of the refusal, within Design, part 1: I keep it to the lines shown there.
  2. Another test or document turns out to pin the old update command: I update it if it is under
     `tests/` or is one of the files above, and otherwise leave it and name it in the PR.
  3. The suite shows that a case cannot be tested in the sandbox: I test the nearest observable
     behaviour and say so in the PR.

## What was measured (2026-12-10, fenrir, Codex 0.175.0)

With a throwaway daemon in its own `CODEX_HOME`; the real one was only read.

- `daemon start` and `daemon update` leave the daemon with the working directory and the
  environment of the process that called them.
- `daemon update` on a running daemon restarts it itself; on a stopped one it swaps the package and
  starts nothing. It takes about 3 s.
- Answering `n` to its own question exits 0, so its status cannot tell a refusal from an update.
- `wt-teardown scan` reads a process's name from `lsof`: the real daemon is `codex`, its helper
  `codex-code-mode-host`, and every open Codex session `codex` too. The helper had the daemon's
  working directory.

## Design

### Part 1: what `wt-rm` advises

The scan, the polling and the refusal stay as they are. Once check 4 has decided to refuse, the
pids it lists are split by name: those starting with `codex`, and the others. The list of processes
and the sentence after it are unchanged. What follows depends on the split:

- **No Codex process:** today's text, unchanged.
- **Some are Codex's:** the kill command, with today's hint about `.worktreehook`, holds only the
  others, and is left out when there are none. Then:

  ```
      46311 69785: Codex. Do not kill these: one may be the shared daemon, which every Codex
      session and every running review uses. Quit any Codex session still open in this checkout.
      If that is not enough, restart the daemon once no review is running, then retry:
          codex-daemon restart
          wt-rm fix/some-branch
  ```

Every command stays on a line of its own, because Michael pastes them.

### Part 2: `codex-daemon update`

```
codex-daemon update [--yes]
```

1. Without `--yes` it asks on standard input: `codex-daemon: updating restarts the daemon, which
   interrupts any running review. Continue? [y/N]`. Anything but `y` or `yes`, end of input
   included, changes nothing and exits 1.
2. From `~` it runs `<real codex> app-server daemon update --from-cli --yes`, which restarts the
   daemon itself: in `~`, but with this terminal's environment.
3. It then does what `codex-daemon restart` does, whether the update worked or not, and exits 1
   saying so if it did not: the LaunchAgent starts the daemon from `~` with its own environment.

The daemon keeps running while the package is copied, so a failed or interrupted copy leaves it
running, and another line cannot start the old one halfway. The cost is the second restart: open
Codex sessions reconnect twice. Any argument other than `--yes` is a usage error.

**`codex-daemon restart`** ignores a failed stop today: one second later it finds the old daemon
answering, so it never asks launchd for a new one, and reports success. It also looks for the old
processes only after the CLI's stop, which removes their pid file. It now notes first the server's
and the updater's recorded pids, each with its recorded start time, so that a recycled pid is
neither signalled nor waited for (decision 2). Then it stops and signals them, and waits until they
have exited and nothing answers, for as long as `ensure` waits (10 s). Otherwise
it exits 1 saying that the old daemon is still running. Past that point only launchd starts a
daemon. From the stop on it ignores Ctrl-C and a closed terminal, which would leave every session
without a daemon.

**Where it is named.**
- `provision.sh` step 17 runs `codex-daemon update --yes` in place of its `env -i` block, whose
  copy of the LaunchAgent's environment goes away. It still pins only a fresh machine, still probes
  `real-bin`, still waits for the daemon to select a package, and still only warns on a failure.
- `machine-checklist.tsv`, row `codex-daemon-pin`: the step text; its verify is unchanged.
- `README.md` step 11, which no longer asks for a plain terminal, and `AGENTS.md`'s `codex` bullet.

## Test cases

`codex-daemon` (the Codex binary, `launchctl` and `ps` are stubs, as today):
1. `update --yes` from a folder that is not `~`: the CLI's update with `~` as its working
   directory, then the stop and the LaunchAgent's kickstart, in that order.
2. `update` answered `y` updates; answered `n`, or with no input, it calls neither the CLI nor
   `launchctl`, and exits 1.
3. A failing CLI update exits 1 and says so, and the daemon was still restarted through launchd.
4. `update --bogus` is a usage error and changes nothing.
5. `restart` exits 1, says so and never calls `launchctl` when the old daemon keeps answering, and
   when its server or updater process stays alive though nothing answers. One that goes only after
   a moment is restarted.
6. `restart` interrupted during the stop still kickstarts the LaunchAgent.

`wt-functions`:
1. `codex` and `codex-code-mode-host` only: no `kill` line; both pids in the Codex sentence;
   `codex-daemon restart` directly followed by the `wt-rm` line; the checkout, its registration and
   the branch survive.
2. The same with another process: the kill line names only that one.
3. The existing cases, unchanged.

`provision`: the fresh machine calls `codex-daemon update --yes` after `configure.sh` and after the
wait; a machine with a package does not; a failure warns and names `codex-daemon update`.

## Rejected

- **Only adding `cd ~ &&` to the documented command:** a command recalled from history skips it, and
  the terminal's environment still reaches the daemon.
- **Letting check 4 pass when the daemon is the only process left:** it would weaken the last check
  before a deletion.
- **`wt-rm` restarting the daemon itself:** it would interrupt another line's review.
- **Telling the daemon from a Codex session,** by `daemon.pid`, its executable's path or its
  parents: each can be stale, moved by a Codex release or pointed elsewhere by `CODEX_HOME`, and a
  miss prints the kill command again.
- **Restarting only once,** by stopping the daemon before the update: an interrupted update then
  leaves it stopped. By copying the LaunchAgent's environment into the update: a third list to keep
  in step.
- **Making the `codex` launcher catch `app-server daemon update`:** the command Michael ran calls
  the real binary, not the launcher.

## Risks

- **The old long command, from shell history,** still starts the daemon in the current folder. Part
  1 is what catches it.
- **A Codex process that a restart does not clear,** a session in a plain terminal or a helper that
  outlived its daemon, gets the same advice. `wt-rm` keeps refusing, so nothing is lost.
- **A shell that sets `CODEX_HOME`** makes `codex-daemon` act on that home, as it does today;
  nothing on these machines sets it.
- **The check for running reviews is Michael's,** as it is today for `codex-daemon restart`.

## After the merge

`chezmoi apply` on both Macs. The new command first runs for real at the next `brew upgrade codex`,
followed by the `live-codex-daemon` canary, as today.

## Decisions made without you

1. **One increment at 160 lines.** The change measures 160 lines of non-test code (`change-facts`:
   +105 −55) against the `**Size:**` estimate of about 75, past half again (113), which calls for a
   split. Options: split it (say `codex-daemon` first and `wt-rm` after it), or keep one increment.
   Taken: one. The overrun is in `codex-daemon`: the old way of inspecting a process is replaced
   for `check` and `restart` alike, and a third of the count is lines removed. A split would put
   `wt-rm`'s advice and the `restart` it relies on in two PRs, and 160 lines is under the few
   hundred an increment aims for. Reverse: move the `wt-rm` commit to a PR of its own.
2. **`restart` recognises the old daemon by its start time, not its command line.** A first attempt
   kept today's guard, a command line containing `codex` and `app-server`, and did not converge in
   six pre-merge rounds: an editor's arguments or a Codex session's prompt can contain both words,
   and a pid checked once can belong to another process by the time it is signalled. Codex 0.175.0
   records a process's start in its pid file (`processIdentity.startSeconds`, in seconds since
   1970). Options: keep the guard; compare start times; or rely on the CLI's stop alone, with
   nothing signalled or waited for. Taken: start times. `restart` compares the recorded start with
   the one `ps` reports, both in UTC, each time before it signals a process or waits for one:
   - the same second: it is the old daemon, signalled and waited for;
   - another second, or no such process: neither;
   - not comparable (no start recorded, or `ps` does not say): never signalled, but waited for, so
     a process that stays makes the restart fail.

   Two gaps remain, and are accepted: a pid reused in the milliseconds between the comparison and
   the signal, which `sh` can only send by pid, and one reused within the second both processes
   started in. macOS hands out pids in order up to 99,999, so either needs close to 100,000 new
   processes in that time; starting them as fast as fenrir could made about 2,000 a second.

   A restart that fails leaves no pid file, so the next one goes by whether a daemon answers, and
   starts one beside an old process that no longer does. Accepted too: the new one is launchd's, and
   `wt-rm` still lists the old one if it is in a checkout.

   `check` keeps its guard, which signals nothing. The cost: if a Codex release stops recording the
   start, a process that outlives the CLI's stop fails the restart, where today it is killed.
   Reverse: match the command line again in `restart`.

   Test cases, in place of the recycled pid's in `codex-daemon` case 5: a process with another start
   is neither signalled nor waited for, also when it takes the pid at the stop and whatever its
   command line; one that cannot be compared, for each reason, is not signalled and fails the
   restart without a call to `launchctl`; and the comparison holds in another time zone.
