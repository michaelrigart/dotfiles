# wt-rm and the shared Codex daemon

**Status:** In progress (branch `fix/wt-rm-codex-daemon`)

**Sign-off:** pending

**Size:** about 80 lines of non-test code: `dot_config/zsh/functions` 25, `codex-daemon` 30,
`provision.sh` 20 (mostly deleted), `machine-checklist.tsv` one row. One increment. Safety
boundary: `wt-rm` is deletion tooling; when it refuses does not change, only what it then advises.

**Provisioning:** `codex-daemon-pin`

## Summary

On 2026-12-10 `wt-rm` refused because processes were still in a checkout, and the kill command it
printed stopped the shared Codex daemon while another line's review ran. The daemon was in that
checkout because the update command had been run there.

1. When the daemon is in the checkout, `wt-rm` leaves it out of the kill command and says to run
   `codex-daemon restart` once no review is running. If it cannot tell, it prints no kill command.
2. A new command, `codex-daemon update`, asks, updates the daemon's package, and leaves the daemon
   started by launchd: from `~`, without the terminal's environment. It replaces the long command.

Yours to know: the update restarts the daemon twice in a few seconds (Design, part 2 says why).

## Mandate

- **Goal.** `wt-rm` never leads Michael to kill the shared Codex daemon, and updating Codex never
  leaves the daemon running inside a checkout.
- **Done when.**
  1. With the daemon or its helper among the processes check 4 found, `wt-rm`'s kill command names
     neither, and the refusal names them as the shared Codex daemon and gives `codex-daemon
     restart`, for when no review is running, then the same `wt-rm`: `wt-functions` cases.
  2. When `wt-rm` cannot tell whether the daemon is among them, it prints no kill command:
     `wt-functions` case.
  3. `wt-rm` still refuses whenever it does today, and the other processes still get their kill
     command: the existing `wt-functions` cases pass unchanged, and a mixed case passes.
  4. `codex-daemon update`, run from any folder, updates the package and leaves the daemon started
     by launchd; it asks first, and `--yes` skips the question: `codex-daemon` cases.
  5. `README.md`, `AGENTS.md`, `.scripts/provision.sh` and the `codex-daemon-pin` row name
     `codex-daemon update`, and none of them names `daemon update --from-cli`: a `provisioning`
     or `provision` case for the two under `.scripts/`, and one look for the two documents.
  6. `./tests/run.sh --changed` is green, Codex's pre-merge review approves, and the PR is open,
     ready for review, assigned to Michael, with its merge state.
- **May touch.** This repository only: `dot_config/zsh/functions`,
  `dot_local/bin/executable_codex-daemon`, `.scripts/provision.sh`,
  `.scripts/machine-checklist.tsv`, `README.md`, `AGENTS.md`; `tests/wt-functions.test.sh`,
  `tests/codex-daemon.test.sh`, `tests/provision.test.sh`, `tests/provisioning.test.sh` and their
  maps under `tests/subjects/`; `docs/superpowers/`. Outside it: this line's notes in the vault's
  `Queue/`. Not the real Codex daemon: never killed, stopped, restarted or updated.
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
- `daemon update` on a running daemon restarts it; on a stopped one it swaps the package and starts
  nothing. It takes about 3 s.
- Answering `n` to its own question exits 0, so its status cannot tell a refusal from an update.
- The real daemon and its `codex-code-mode-host` child both run from
  `~/.codex/packages/app-server-daemon/releases/…/bin/`, and the child had the daemon's working
  directory. A TUI and any other `codex` run from Homebrew's directory. In `wt-rm`'s list a TUI and
  the daemon are both called `codex`.

## Design

### Part 1: what `wt-rm` advises

**`codex-daemon pids`** prints, one per line, the pid of every process whose executable lies under
`$CODEX_HOME/packages/app-server-daemon/` (`ps -axww -o pid=,comm=`), and nothing when none does.
It exits 1 with a message when `ps` fails or lists nothing. It does not need the real Codex binary.

**`wt-rm`, at check 4.** The scan, the polling and the refusal stay as they are. Once it has decided
to refuse, it calls `codex-daemon pids` and splits the pids it lists into the daemon's and the
others. The list of processes and its first two sentences are unchanged. What follows depends on
the split:

- **No daemon pid among them:** today's text, unchanged.
- **Some are the daemon's:** the kill command, with today's hint about `.worktreehook`, holds only
  the others, and is left out when there are none. Then, in place of the bare retry:

  ```
      46311 69785: the shared Codex daemon. Do not kill it: every Codex session and every running
      review uses it. Once no review is running, restart it outside the checkout, then retry:
          codex-daemon restart
          wt-rm fix/some-branch
  ```

- **`codex-daemon pids` failed** (a missing command included): no kill command, and in its place:

  ```
      No kill command: wt-rm cannot tell whether one of these is the shared Codex daemon, and
      killing that ends every running review. Stop the others yourself, then retry:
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
2. From `~` it runs `<real codex> app-server daemon update --from-cli --yes`.
3. It then does what `codex-daemon restart` does: stop, start through launchd, check.

Step 3 is what makes the folder and the environment right whatever step 2 does: the LaunchAgent
starts the daemon from `~` with its own environment. Step 2 runs from `~` too, so the daemon is
never in a checkout even between the two. The cost is two restarts a few seconds apart; open Codex
sessions reconnect twice.

If step 2 fails, it makes sure a daemon is running (`ensure`), says that the package was not
updated, and exits 1. Any argument other than `--yes` is a usage error.

**Where it is named.**
- `provision.sh` step 17 runs `codex-daemon update --yes` in place of its `env -i` block, whose
  copy of the LaunchAgent's environment goes away. It still pins only a fresh machine, still probes
  `real-bin`, still waits for the daemon to select a package, and still only warns on a failure.
- `machine-checklist.tsv`, row `codex-daemon-pin`: the step text; its verify is unchanged.
- `README.md` step 11, which no longer asks for a plain terminal, and `AGENTS.md`'s `codex` bullet.

## Test cases

`codex-daemon` (real Codex, `launchctl` and `ps` stubbed, as today):
1. `pids` prints the server's and the helper's pid, and not those of a Homebrew `codex`, of another
   program, or of a path that only starts with the same letters (`…/app-server-daemon-old/`).
2. `pids` prints nothing and exits 0 when none runs; it exits 1 when `ps` fails or prints nothing.
3. `update --yes` from a folder that is not `~` calls the CLI's update with `~` as its working
   directory, then stops the daemon and kickstarts the LaunchAgent, in that order.
4. `update` answered `y` updates; answered `n`, or with no input, calls neither the CLI's update nor
   `launchctl`, and exits 1.
5. A failing CLI update exits 1, says so, does not stop the daemon, and leaves one running.
6. `update --bogus` is a usage error and changes nothing.

`wt-functions` (`codex-daemon` stubbed):
1. Daemon and helper only: no `kill` line; both pids in the daemon sentence; `codex-daemon restart`
   directly followed by the `wt-rm` line; the checkout, its registration and the branch survive.
2. Daemon plus another process: the kill line names only the other.
3. `codex-daemon pids` exits 1, and is missing: no `kill` line, and the refusal says why.
4. The existing cases, unchanged, with the stub printing nothing.
5. `codex-daemon pids` is not called when check 4 finds nothing.

`provision`: the fresh machine calls `codex-daemon update --yes` after `configure.sh` and after the
wait; a machine with a package does not; a failure warns and names `codex-daemon update`.

## Rejected

- **Only adding `cd ~ &&` to the documented command:** a command recalled from history skips it, and
  the terminal's environment still reaches the daemon.
- **Letting check 4 pass when the daemon is the only process left:** it would weaken the last check
  before a deletion.
- **`wt-rm` restarting the daemon itself:** it would interrupt another line's review.
- **Finding the daemon through `daemon.pid`:** it misses the helper, and it can be stale.
- **Restarting only once,** by stopping the daemon before the update: a failed update has then
  interrupted everyone for nothing, and another line can start the daemon halfway through. By copying
  the LaunchAgent's environment instead: a third list to keep in step.
- **Making the `codex` launcher catch `app-server daemon update`:** the command Michael ran calls the
  real binary, not the launcher.

## Risks

- **The old long command, from shell history,** still starts the daemon in the current folder. Part
  1 is what catches it.
- **Codex moves its package folder.** `pids` then finds nothing and the kill command would name the
  daemon again. The `codex-daemon-pin` row's verify reads the same folder and fails, as does
  provisioning's wait.
- **A helper that outlives its daemon** would be called the daemon, and the restart would not clear
  it. `wt-rm` keeps refusing, so nothing is lost.
- **The check for running reviews is Michael's,** as it is today for `codex-daemon restart`.

## After the merge

`chezmoi apply` on both Macs. The new command first runs for real at the next `brew upgrade codex`,
followed by the `live-codex-daemon` canary, as today.
