# NetBird's root daemon runs a root-owned binary

**Status:** Abandoned — Michael, 2026-12-01, in the line's own pane: the root-owned copy needs a
manual refresh and restart after every netbird upgrade, and no route avoids that step (Homebrew's
binary is ad-hoc signed, so an automatic refresh cannot verify what it copies; NetBird's own pkg
installs under the admin-writable `/Applications`). Finding 3 is accepted as it stands. The built
change is PR #61, closed without merging; nothing below is on `main`.
**Date:** 2026-11-28
**Branch:** `fix/netbird-daemon-root-binary`, in the `wt` checkout
`~/.local/share/chezmoi-fix-netbird-daemon-root-binary`, from main 1beb83d
**Source:** Michael, 2026-11-28, briefed by the driver (chezmoi-9f): finding 3 of that day's review
of the merged PRs, taken out of `fix/pr-review-findings` (its spec's Rulings, commit 1a3fbd4)
after a first design did not settle in three review rounds. The brief asked to start from the
problem, not from that draft.
**Decision:** Michael, 2026-11-28, in the line's own pane, on "fix with a root-owned copy (A) or
accept the risk (B)": "I follow your recommendations. go" (A).
**Sign-off:** Michael, 2026-11-28, in the line's own pane: "I follow your recommendations. go".
**Review:** Codex's spec review ran three rounds (10, 3 and 0 findings); all are folded in.
**Size:** about 330 lines of non-test code: `.scripts/netbird-daemon-binary.sh` about 290 as
built (265 before the pre-merge review's fixes), `provision.sh` step 8b about 12, one checklist row, the README about 10, one Brewfile
comment line, one line in `AGENTS.md`. The first estimate was about 180, with the script at 150;
the script came out larger (the chain checks, the staged copy and plist, the argument-only test
seams), and Michael kept it as one increment on 2026-11-29, in the line's own pane: "I follow your
recommendations. go". One increment, so no Increments section. It has a spec because it touches a
root daemon, sudo and the remote access to hercules.
**Provisioning:** none — abandoned before merge, so no machine was set up and no checklist row exists

## Problem

`/Library/LaunchDaemons/netbird.plist` runs `/opt/homebrew/bin/netbird` as root with KeepAlive.
That path is a symlink Michael owns, in a directory he owns, into a Cellar he owns. Any process
running as him can replace what launchd starts as root at the next daemon start (a reboot, a
restart), with no password and no action of his. `provision.sh` step 8b installs the daemon that
way on every machine.

## What was checked

On fenrir, 2026-11-28, and in NetBird's source at v0.84.0 (the installed version) with
kardianos/service v1.3.0 (its `go.mod`):

- The loaded job (`launchctl print system/netbird`) has `program = /opt/homebrew/bin/netbird`;
  the link, `/opt/homebrew/bin` and `Cellar/netbird/0.84.0/bin/netbird` are Michael's. hercules
  was not inspected; its plist was installed the same way.
- NetBird never sets kardianos' `Config.Executable`, so `service install` writes
  `os.Executable()`, the path it was started from, symlink unresolved. No flag or variable
  changes it.
- `service install` refuses an existing plist ("Init already exists"). `service reconfigure`
  stops, uninstalls, installs and starts. `service start`, `stop` and `restart` never write the
  plist; on macOS they run `launchctl load` and `unload` on the plist file, so a restart reads an
  edited plist.
- NetBird's auto-update treats a binary with no `io.netbird.client` pkg receipt as a Homebrew
  install and does not update it on macOS. A copy outside Homebrew has no receipt either.
- The CLI and the daemon do not compare versions: `netbird status` prints both, and `netbird up`
  degrades for an older daemon. Today's daemon already keeps running its old binary after a
  `brew upgrade` until it restarts: fenrir's reports `daemonVersion` 0.83.1 beside `cliVersion`
  0.84.0 in `netbird status --json`.
- Measured in a scratch directory: `install` replaces a symlink at its destination instead of
  following it; `install -d -m 755` resets the mode of an existing directory (so the script never
  runs it on one); `PlistBuddy Set`
  rewrites the plist in place (same inode), and the result passes `plutil -lint` and differs from
  the original in the path line and in the indentation of the closing `</dict>`.
- `/`, `/usr` and `/usr/local` are root-owned 755 directories with no ACL; `/usr/local/libexec`
  does not exist.

## Design

One script, `.scripts/netbird-daemon-binary.sh`, keeps a root-owned copy of Homebrew's binary at
`/usr/local/libexec/netbird` and points the service definition at it. **It never stops, starts,
loads, unloads, installs or uninstalls the service, and never logs NetBird out.**

**When a change takes effect.** launchd keeps the definition it loaded. Until the job is reloaded
(Michael's `service restart`, or a reboot) a KeepAlive respawn still starts Homebrew's binary, so
**the hole stays open until the reload**, and the row reads as not done until then. After the
migration, a respawn starts whatever file is at the copy's path: a refreshed copy runs from the
daemon's next start of any kind, a respawn included.

**The trusted chain.** One rule, used by every mode: `/`, `/usr`, `/usr/local` and
`/usr/local/libexec` are each a directory, and `/usr/local/libexec/netbird` is a regular
executable file; each is tested itself, never through a symlink (a symlink at any of the five
fails); each is owned by root, not writable by group or other, and carries no ACL.

**Refresh** (no argument; run by Michael with `dotfiles-run netbird-daemon-binary`, and by
`provision.sh`). Nothing is written before the checks of its step pass, and an unsafe path is
refused, never repaired:

1. The source is Homebrew's `netbird` (`$(brew --prefix)/bin/netbird`); it must resolve to a
   regular executable file whose `version` command succeeds. Otherwise the script stops.
2. Every chain component that exists must satisfy the rule; `/usr/local/libexec` may be absent,
   and so may the copy. Otherwise the script stops and names the path.
3. When the copy exists and is byte-identical to the source, the copy step is skipped. Otherwise,
   under sudo: create `/usr/local/libexec` (root:wheel 755) only when it is absent; stage the
   source in a file of this run's own (`mktemp` in that directory), root:wheel 755; run the
   staged file's `version` as Michael and require the source's answer; rename it over the copy
   (so a daemon starting at that moment sees the old or the new file, never a partial one, and
   the running daemon keeps its own). A failure removes the staged file and leaves the old copy.
4. The whole chain is checked again; when it does not hold the script stops before the plist.
5. When `/Library/LaunchDaemons/netbird.plist` exists and its `ProgramArguments[0]` is not the
   copy: under sudo, copy the plist to a staged file of this run's own beside it (its name starts
   with a dot and does not end in `.plist`, so launchd never reads it), set the entry there,
   give it root:wheel 644 (a `mktemp` file starts at 600, which `--check` could not read), check it with `plutil -lint`
   and by reading the entry back, then rename it over the plist. A plist that also carries a
   `Program` key (launchd executes that key first; NetBird writes none today) has it set and
   checked the same way, here, in undo and in `--check`; the key is never added. A failed check removes
   the staged file and leaves the plist alone. When there is no plist the script says so, names
   the install and start commands for a run by hand, and exits 0: installing the service is
   `provision.sh`'s.
6. It ends by saying what is left. The loaded job's program is not the copy: the daemon still
   runs Homebrew's binary, also after a respawn, until `sudo /usr/local/libexec/netbird service
   restart` or a reboot. The loaded program is the copy but the running daemon's version is not
   the copy's: it runs the new copy from its next start. Both name the hercules rule (Effects).

Two refreshes at once each stage their own files and each rename a checked one, so the last
rename wins with a valid file. A run with nothing to do uses no sudo and changes nothing. Every
tool is called by absolute path; sudo appears in one function.

**Undo** (`--undo`): Homebrew's `netbird` must pass step 1 (a missing link or a binary that does
not run stops the undo, plist untouched); then the plist's entry goes back to that link through
the same staged edit as step 5. The copy stays. It takes effect at the reload, like the
migration; the closing line names the restart through Homebrew's path, never through the copy,
whose chain undo does not check. A repeated undo writes nothing, and still names that restart
while launchd's loaded job is not Homebrew's binary or cannot be read.

**Check** (`--check`; read-only, no sudo, for the checklist row). Exit 0 only when all hold, else
1 with the first reason on stderr: the plist's `ProgramArguments[0]` is the copy; the chain holds;
the loaded job's `program` is the copy (a plist edited but not yet loaded reads as not done); the
copy is byte-identical to Homebrew's `netbird`, the comparison the refresh uses (a copy behind an
upgrade reads as not done, a rebuilt bottle of the same version included); the running daemon's
version (`daemonVersion` in `netbird status --json`) is the copy's (a daemon not yet restarted on
a refreshed copy reads as not done). A daemon still running the old build of a same-version
rebuild is the one state the row cannot see; the refresh's closing message asks for the restart
whenever the copy changed.

**Test root.** As in `install-claude-managed-settings.sh`, but as an argument: `--test-root
<absolute directory>`, first on the command line, puts every path under that directory, expects
the invoking user as owner, stops the chain walk at the root, uses no sudo, and prints `test
mode: <root>` on stderr. It refuses to write a plist that is a symbolic link or whose
directory resolves outside the root. The suite does not rely on that alone: it starts every run
of the script without a controlling terminal and under `sandbox-exec`, with writes only under
the fixture, no network and no exec of sudo or launchctl. Inside an outer sandbox, where a
second one cannot be applied, the suite runs nothing and exits 2 (INCONCLUSIVE): it is tagged
`unsandboxed`, so a default run skips it and the pre-merge run names it
(`./tests/run.sh netbird-daemon-binary`, Michael's decision of 2026-11-29). The script reads no
environment variable for it (Rulings), so nothing inherited reaches the row, provisioning or a
documented command.

**`provision.sh` step 8b.** It runs the refresh first. Then: a daemon launchd lists and that runs
is left alone (provisioning does not restart it; the closing checklist shows the row as to do
until the restart); one launchd lists but that does not run, and one it does not list although
the plist exists (today that case runs `service install`, which refuses the plist, and never
reaches the start), is started; with no plist the service is installed and started, and a start
that fails after the install warns with the start alone, since a second install would refuse the
plist the first one wrote. The install
and start commands become `sudo /usr/local/libexec/netbird
service …`, so the plist gets the copy's path and no root command runs Homebrew's binary. When the
refresh failed, the step warns with the command to re-run and installs nothing: it never falls
back to Homebrew's path. This is the only block of `provision.sh` this change touches, besides the
comment that lists the steps whose scripts run from the run's own clone.

**Checklist.** A new row after `netbird-service`: `netbird-daemon-binary`, all machines, by
script, verify `"$DOTFILES/.scripts/netbird-daemon-binary.sh" --check`. Its text names the two
fixes: `dotfiles-run netbird-daemon-binary` after a `brew upgrade` of netbird, then a daemon
restart.

**Docs.** README manual step 11 runs the script and installs from the copy; the README's upgrade
line gains the refresh; the Brewfile comment names the copy; `AGENTS.md` lists the script.

## What this does not close

The copy is taken from a binary Michael owns, by a script he owns, through his `sudo`. A process
that persists as him can plant the source before a refresh, or shim `sudo` and wait for any use
of it. No design on a single-admin Mac closes that. This change removes the path that needs
nothing from him: root at the next daemon start.

The refresh therefore checks only that the source is a file that runs, not where it came from,
and nothing re-checks the copy before a `sudo` run of it: once the chain holds, only root can
change the copy.

## Why the first draft's requirements fall away

The first draft moved the service by stopping, uninstalling and reinstalling it. Its review
findings were about that window. Here the service definition always exists and nothing stops the
daemon, so there is no stop to ask about, no hang-up between stop and start, no poll after a
start, and no re-login (NetBird's config and state are untouched, so `netbird-session-expiry` is
unaffected). That the running daemon is the copy is read from launchd's own `program` line, not
from a version string.

## Options not taken

- **NetBird's pkg.** Its daemon path is `/usr/local/bin/netbird`, a symlink into
  `/Applications/NetBird.app`; `/Applications` is admin-writable, so the bundle can be swapped by
  Michael's processes. It always installs the menu-bar app, refuses while the Homebrew formula is
  installed, and moves upgrades out of Homebrew.
- **`netbird service reconfigure` run from the copy.** It rewrites the plist in one command, but
  between its uninstall and install no service definition exists; a failure there leaves hercules
  without NetBird.
- **Editing the plist in place.** `PlistBuddy` rewrites the same inode; the staged copy and rename
  cost three more commands and never leave a half-written plist.
- **Accepting the risk.** Put to Michael with the evidence (fenrir runs two other root daemons out
  of `/Applications`; a persistent process gets root at his next `sudo`); he chose the fix.

## Effects

- **The property the plist was pointed at Homebrew's link for** (a `brew upgrade` does not break
  the daemon) is kept: the copy's path never changes. What changes: after an upgrade the daemon
  stays on the old version, also across a reboot, until the refresh; the row shows it.
- **hercules.** The refresh, the restart and Little Snitch's answer are done in one sitting, at
  the desktop or by Screen Sharing from the LAN, never over NetBird and not over ssh alone
  (Little Snitch's alert needs the desktop):
  once migrated, a refreshed copy runs at the daemon's next start, a KeepAlive respawn included,
  and waits for Little Snitch. That is today's rule for a `brew upgrade` of netbird there (spec
  2026-11-15, Unattended hercules). What gets safer: a `brew upgrade` on hercules from away no
  longer changes what the daemon runs; the row shows the copy as behind until the next sitting.
- **tagteam and Herdr on hercules:** none. Neither reads NetBird's binary path; the network
  path, peer and IP are unchanged.
- **Little Snitch.** It asks once about `/usr/local/libexec/netbird`, at the daemon's first start
  from it, and again after each refresh (the binary is ad-hoc signed, as today after each
  upgrade). Until Michael answers, the daemon's connections wait. Afterwards the rules backup is
  refreshed (README, Little Snitch, step 4).
- **`fix/pr-review-findings`** edits `provision.sh` steps 11, 12 and 15 and the README's Little
  Snitch section, not step 8b; the PR says so, and the second to merge rebases.

## Tests

- A new suite `tests/netbird-daemon-binary.test.sh`, every run under the test root. Refresh: a
  first run creates the directory and the copy with mode 755 and edits the plist; a second run
  changes nothing; a changed source replaces the copy. Each unsafe state is refused with the
  fixture, the old copy and the plist left byte-identical and at their modes, and no staged file
  left: a symlink at the copy's path to a byte-identical file elsewhere (the fast path must not
  take it), a directory there, a symlinked `libexec`, a group-writable one, one with an ACL
  granting a user write, a copy with such an ACL. A source that is missing, or executable but
  failing `version`, changes nothing; a staged copy whose `version` fails keeps the old copy and
  the plist. No plist exits 0 and creates the copy; a plist whose staged edit fails its check is
  left byte-identical; the edited plist differs from the original only in the path (compared as `plutil -convert xml1`
  output, since PlistBuddy may change whitespace), is mode 644 and `--check` reads it; `--undo`
  restores the original (compared the same way), and with a missing or
  non-running Homebrew binary leaves the plist byte-identical. Staged files carry per-run names. The closing message
  distinguishes "still Homebrew's until the reload" from "new copy at the next start". No run
  calls `launchctl load`, `unload`, `bootout`, `bootstrap` or `kickstart`, or `netbird service`
  (a logging stub). Check: each condition failing alone gives exit 1 and its reason, among them a
  loaded program still Homebrew's after the plist edit, a copy that differs from the source while
  reporting the same version, and a daemon version behind a refreshed copy; all holding gives 0.
- `tests/provision.test.sh`, section N: the refresh runs before the service commands; install and
  start go through the copy's path; no `sudo netbird service` remains; a running daemon is neither
  restarted nor reinstalled; a plist launchd does not list is started and not installed; a failed
  refresh warns and installs nothing.
- `tests/provisioning.test.sh` already lints the new row, the `**Provisioning:**` line and that
  the script is reachable from `provision.sh`.
- The suite's subject map gets its rows in the same commit.

## After merge

For fenrir and hercules, both already set up. Michael runs these; no agent does.

1. Pull and `chezmoi apply`, as after any merge.
On hercules, steps 2 to 5 are one sitting at the desktop or by Screen Sharing from the LAN,
never over NetBird; ssh alone is not enough, because step 4's alert needs the desktop.

2. `dotfiles-run netbird-daemon-binary`. It asks for the sudo password, makes the copy and edits
   the plist. The daemon keeps running, still from Homebrew's binary.
3. Restart the daemon: `sudo /usr/local/libexec/netbird service restart`.
4. Answer Little Snitch's alert for `/usr/local/libexec/netbird`, then check `netbird status`.
   Store a fresh rules backup afterwards (README, Little Snitch, step 4); that part can wait.
5. `dotfiles-run machine-check`: `netbird-daemon-binary` and `netbird-service` are done. On
   hercules, also log in over NetBird once from the hotspot before leaving the LAN.

Undo: `dotfiles-run netbird-daemon-binary --undo`, then the restart it prints (`sudo
/opt/homebrew/bin/netbird service restart`, not step 3's: undo does not check the copy), under
the same hercules rule.

After each later `brew upgrade` that moves netbird: steps 2 to 5 again, on hercules in one
sitting as above. Step 2 then only replaces the copy: the plist already names it, and the daemon
runs the old copy until its next start, which a KeepAlive respawn can bring before step 3.

## Rulings

- **Undo and the chain** (plan review, 2026-11-28): "used by every mode" means refresh and check.
  `--undo` does not check the copy's chain: it leaves the copy, and refusing it on a broken chain
  would hold the daemon on a copy known to be unsafe.
- **The test seams are arguments, not environment variables** (plan review, 2026-11-28): two
  rounds found an inherited test variable making a refresh validate a fixture before `sudo` ran
  the real copy (from provisioning, then from the README's commands). An argument cannot be
  inherited, so no caller has to strip anything.
- **A plist that does not lint counts as absent in step 8b** (plan review, 2026-11-28): the step
  reads the plist with `plutil -lint`, which the suite can stub without an environment seam.
  In a real run a plist that exists but is corrupt never reaches that test: the refresh
  fails on it first, so the step warns that the binary was not refreshed and runs no root
  command. The test therefore only tells a present plist from an absent one.
