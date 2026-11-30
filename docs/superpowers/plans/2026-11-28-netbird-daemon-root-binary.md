# NetBird's root-owned daemon binary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Abandoned — never run this plan again. It was executed once, in PR #61, which was closed
without merging (the spec's Status has the reason); none of what it builds is on `main`.

**Goal:** NetBird's root LaunchDaemon runs a root-owned copy at `/usr/local/libexec/netbird`, kept
by one script that never stops the daemon, with a checklist row and a provisioning step.

**Architecture:** A new `.scripts/netbird-daemon-binary.sh` with three modes (refresh, `--undo`,
`--check`) built on one trusted-chain rule and one staged-plist edit. `provision.sh` step 8b calls
it and runs the service commands through the copy. A checklist row runs `--check`.

**Tech Stack:** bash 3.2 (`#!/bin/bash -p`), zsh for `provision.sh`, the repository's shell test
suites.

**Spec:** `docs/superpowers/specs/2026-11-28-netbird-daemon-root-binary-design.md`. Read it
first; this plan does not repeat its reasons.

## Global Constraints

- **No task, test or check runs `sudo`, `launchctl load`/`unload`/`bootout`/`bootstrap`/`kickstart`,
  or `netbird service …` against the real machine**, or writes under `/usr/local` or
  `/Library`. Every run of the new script in a suite passes `--test-root`, except the seam cases the
  argument parser must reject with exit 2, which carry `--check` as their mode; `provision.test.sh`
  runs in its existing sandbox.
- The copy's path is `/usr/local/libexec/netbird`; the plist is
  `/Library/LaunchDaemons/netbird.plist`; the launchd target is `system/netbird`.
- An unsafe path is refused, never repaired. Nothing is written before its step's checks pass.
- The script never stops, starts, loads, unloads, installs or uninstalls the service.
- Suites are executed (`./tests/x.test.sh`), mode 755, exit 2 when their subject is missing;
  read `tests/AGENTS.md` before writing one. Run the suites for what you changed, never the full
  suite. No license headers; comments only where the surrounding code has them.
- Commit messages: imperative mood, no agent attribution. Check `git branch --show-current` is
  `fix/netbird-daemon-root-binary` before each commit.

## Review Focus

1. `/usr/local` missing: the refresh refuses and names it; it does not create it. (Task 1 test.)
2. The daemon is not running or `status --json` fails: `--check` exits 1 with a reason and does
   not hang. (Task 1 test.)
3. The run is interrupted (HUP, INT, TERM) between staging and rename: no staged file remains,
   the old copy and plist are intact. (Task 1 test, with the stage seam below.)
4. `sudo` fails (no cached credential, stdin `/dev/null`): exit 1, nothing changed. Not testable
   under the test root, which uses no sudo; the reviewer reads `priv`'s callers for it.
5. A plist with no `ProgramArguments` array: the staged edit fails, the plist stays
   byte-identical, exit 1. (Task 1 test.)

---

### Task 1: The script and its suite

**Depends on:** none

**Files:**
- Create: `.scripts/netbird-daemon-binary.sh` (mode 755)
- Create: `tests/netbird-daemon-binary.test.sh` (mode 755)
- Create: `tests/subjects/netbird-daemon-binary.tsv`
  (`.scripts/netbird-daemon-binary.sh	bash	own,guard`)
- Modify: `tests/missing-subject.test.sh` only if a `guard` row needs registering there (read it)

**Model on:** `.scripts/install-claude-managed-settings.sh` and its suite: `bash -p`, every tool
by absolute path, one `priv` function holding the only `sudo`, the test-root seam, the
owner/mode/ACL rule (`perm_reasons` there), `trap` cleanup of staged files. One difference: the
model rejects only allow entries; here **any** ACL entry on a chain component fails, a deny-only
one included.

**Interfaces (produces):**
- `netbird-daemon-binary.sh` (no argument): refresh. Exit 0 done or nothing to do, 1 refused or
  failed, 2 usage.
- `netbird-daemon-binary.sh --undo`: exit 0, 1, 2 as above.
- `netbird-daemon-binary.sh --check`: exit 0 all hold, 1 with the first reason on stderr.
- `--test-root <absolute dir>`, accepted only as the first two arguments: prints `test mode:
  <root>` on stderr; every path below is under `<root>`; the expected owner is the invoking
  user; the chain walk stops at `<root>` (which stands for `/`); no sudo. **The script reads no
  environment variable for its test seams** (spec, Rulings): unlike the model script's, they
  cannot be inherited by provisioning, `dotfiles-run` or a pasted README command.
- `--test-stage <name>`, accepted only directly after `--test-root <dir>`: `bad-copy` makes the staged copy
  fail its `version`; `skew-copy` makes it answer a different version with exit 0; `bad-plist`
  corrupts the staged plist before its check; `hup-copy` sends the script HUP after staging the
  copy and before the rename; `hold-copy` makes the script wait, after staging the copy, until
  `<root>/release` exists; `hold-plist` does the same after staging the plist.

**Paths** (prefix `<root>` in test mode):
- source: `$(brew --prefix)/bin/netbird`, `brew` being the first on `PATH` (the active
  Homebrew, as the spec says; machine-check's verify `PATH` and provisioning's both hold it).
  No `brew`, or a failing one: exit 1 with that reason. In test mode the suite puts a fixture
  `brew` first on `PATH`, and a prefix outside `<root>` is refused with exit 2
- chain: `/`, `/usr`, `/usr/local`, `/usr/local/libexec`, `/usr/local/libexec/netbird`
- plist: `/Library/LaunchDaemons/netbird.plist`
- `launchctl`: `/bin/launchctl`; in test mode `<root>/bin/launchctl` (a fixture stub)
- the daemon's version: `<source> status --json`, field `daemonVersion`, read with `/usr/bin/jq`
  under an empty `HOME`
- every run of the source or a staged copy (`version`, `status --json`) and of `brew` goes
  through `/usr/bin/timeout -k 2 10`, stdin `/dev/null`; a timeout is a failure with its reason

**Behaviour:** the spec's Design section, steps 1 to 6, Undo and Check, exactly. Decisions the
spec leaves:
- Staged names: `/usr/bin/mktemp <dir>/.netbird.XXXXXX` for the copy,
  `<plistdir>/netbird.plist.XXXXXX` for the plist.
- The plist edit is one function, `set_plist_program <path>`, used by refresh and undo.
- A source "resolves to a regular executable file" is tested on its real path (`-f`, `-x`);
  `version` runs with stdin `/dev/null`.
- `--check` reads the loaded program from the line `program = <path>` of
  `launchctl print system/netbird`.
- Messages go to stderr, one reason per line, each naming the path. The closing message of a
  refresh is one of: `nothing to do`; `the daemon still runs Homebrew's binary until: sudo
  /usr/local/libexec/netbird service restart (or a reboot)`; `the daemon runs the new copy from
  its next start: sudo /usr/local/libexec/netbird service restart`; both restart lines end with
  `— on hercules at the desktop or over the LAN, never over NetBird`. With no plist: `no service
  installed: provision.sh installs it`.

- [ ] **Step 1: Write the suite**, failing because the script does not exist (exit 2 guard), then
  with the cases below. Fixtures per case under a fresh root: a fixture `brew` first on `PATH` that prints `<root>/opt/homebrew` for `--prefix` (the
  dual-prefix case overrides its answer), `opt/homebrew/bin/netbird` (a script answering `version` and `status --json` from
  fixture files and appending its arguments to a log), `usr/local` (755), `bin/launchctl`
  (prints `program = …` from a fixture file, logs its arguments), a plist the suite builds with `/usr/libexec/PlistBuddy` (Label `netbird`, KeepAlive true,
  RunAtLoad false, ProgramArguments `<root>/opt/homebrew/bin/netbird`, `service`, `run`,
  `--log-level`, `info`), so it is already in PlistBuddy's serialization. Every "same plist"
  comparison where an edit happened is made on `plutil -convert xml1 -o - <file>` output, since
  PlistBuddy may change whitespace (measured on the real plist: the closing `</dict>` line);
  "byte-identical" is asserted only where the script must not have written at all.

  Refresh cases, each asserting exit status, stderr and file state:
  - first run: `usr/local/libexec` created 755; the copy is a regular file, 755, byte-identical
    to the source; the plist's entry is the copy; the plist is mode 644, lints, and its converted
    form differs from the original's only in that line; message "still runs Homebrew's".
  - second run on the same fixture (launchd still loaded with Homebrew's path): exit 0, inodes
    and mtimes of copy and plist unchanged, and the message is again "still runs Homebrew's".
  - a fixture whose loaded program is the copy and whose `daemonVersion` is the copy's: exit 0,
    `nothing to do`, nothing changed.
  - changed source that reports the same version (a rebuilt bottle), with the loaded program
    already the copy and `daemonVersion` equal: the copy is replaced (new inode) and the message
    is "new copy from its next start", never `nothing to do`: a copy replaced in this run
    always asks for the restart.
  - a Mac with both prefixes: fixture `brew` prints `<root>/usr/local`, both
    `<root>/opt/homebrew/bin/netbird` and `<root>/usr/local/bin/netbird` exist and differ: the
    copy is the `/usr/local` one, and `--undo` restores that link's path.
  - refused, with fixture, old copy and plist byte-identical and at their modes and no staged
    file left: a symlink at the copy's path to a byte-identical file elsewhere; a directory at
    the copy's path; `libexec` a symlink; `libexec` group-writable (still 775 afterwards);
    `libexec` with an ACL granting the user write (`chmod +a`); `libexec` with a deny-only ACL;
    the copy with an allow ACL;
    `usr/local` missing; `usr/local` group-writable.
  - source missing, source not executable, source failing `version`: exit 1, nothing created.
  - stages `bad-copy`, `skew-copy` and `hup-copy`, each over an existing older copy: the old
    copy keeps its inode, the plist is byte-identical, no staged file remains, exit not 0.
  - no plist: exit 0, the copy is created, message `no service installed`.
  - stage `bad-plist`, and a plist without `ProgramArguments`: plist byte-identical, no staged
    file, exit 1.
  - per-run staging: two refreshes with stage `hold-copy` against one root; the suite waits
    (bounded) until two staged files exist in `libexec`, asserts their names differ, creates
    `<root>/release`, and both exit 0 leaving a valid copy, a linting plist and no staged file.
    The same with `hold-plist` on a root whose plist still names Homebrew's path: two distinct
    staged plists exist beside the plist before the release.
  - after every case: the `launchctl` log holds only `print system/netbird`, and the netbird log
    holds no `service`.

  Undo cases: after a refresh, `--undo` restores a plist whose converted form equals the original's; with
  the source missing, and with it failing `version`, the plist stays byte-identical and exit 1.
  Undo does not check the copy's chain (spec, Rulings): after a refresh, with `libexec` made
  group-writable, `--undo` still restores the plist and exits 0.

  Check cases: all holding → 0. Each alone → 1 and its reason: plist entry not the copy; chain
  broken (group-writable `libexec`); loaded program still `/opt/homebrew/bin/netbird` after the
  plist edit; a copy differing from the source while both report the same version;
  `daemonVersion` behind the copy's version; `status --json` failing; `status --json` blocking
  (a stub that sleeps 60 s: `--check` returns 1 with a timeout reason inside 20 s, the suite's
  own deadline being longer); no plist.

  Seam cases, each with `--check` as the mode so a regressed guard cannot start a real refresh:
  `--test-stage` without `--test-root` → exit 2; `--test-root` after the mode → exit 2; an
  unknown stage → exit 2; a relative test root → exit 2. And a source check: the script holds
  no reference to an environment test seam (`grep -c 'NETBIRD_DAEMON_BINARY_TEST'` on it is 0);
  a behavioural test would have to run a real refresh to see the fallback.

- [ ] **Step 2: Run it**: `./tests/netbird-daemon-binary.test.sh` → fails (exit 2, subject
  missing).
- [ ] **Step 3: Write the script** to the Behaviour above.
- [ ] **Step 4: `git add` the three files** (`missing-subject` builds its fixture from `git
  ls-files`, so an untracked subject is never hidden), then run `./tests/run.sh
  netbird-daemon-binary missing-subject` → both pass; quote passed/total.
- [ ] **Step 5: Revert check.** Add a line reading `NETBIRD_DAEMON_BINARY_TEST_ROOT` to the
  script, see the source check fail, remove it. Remove the ACL test from the chain rule, see the three ACL cases
  fail, restore. Reduce the staged `version` check to its exit status, see `skew-copy` fail,
  restore.
- [ ] **Step 6: Commit** the three files: `Add the NetBird daemon binary script`.

### Task 2: Provisioning and the checklist row

**Depends on:** Task 1 (calls `netbird-daemon-binary.sh`, exit statuses as its Interfaces say)

**Files:**
- Modify: `.scripts/provision.sh`, step 8b only (lines 481 to 500)
- Modify: `.scripts/machine-checklist.tsv` (one row after `netbird-service`)
- Modify: `tests/provision.test.sh`: the `sudo` stub (line 44), a new `plutil` stub beside the
  other stubs, the sandbox source's `.scripts` fixture, section N, and the stdin cases at lines
  979 to 996 that name the NetBird warnings. `run()` is not changed: every
  fixture switch is a file under `$T` or a stub on the sandbox `PATH`
- Modify: `tests/netbird-daemon-binary.test.sh` (the row assertion) and its subject map
  (`.scripts/machine-checklist.tsv	data	-`)
- Modify: `tests/subjects/provision.tsv` if the suite now loads the new script

**Interfaces:**
- `provision.sh` gains **no** environment seam: the root commands name
  `/usr/local/libexec/netbird` literally, so nothing inherited can make `sudo` run another file
  than the one the refresh validated. The plist is read with `plutil -lint
  /Library/LaunchDaemons/netbird.plist >/dev/null 2>&1 </dev/null` (bare `plutil`, like the
  file's bare `launchctl`, so the suite's `PATH` stub answers). A plist that does not lint
  counts as absent (spec, Rulings).
- The helper is called with no argument; its test seams are arguments only (Task 1), so nothing
  inherited can make the refresh validate a fixture while `sudo` then runs the real copy.
- Step 8b, in order:
  1. `"${SCRIPTS_DIR}/netbird-daemon-binary.sh" </dev/null`; on failure `warn "NetBird daemon
     binary not refreshed — run: dotfiles-run netbird-daemon-binary"` and skip the rest of 8b.
  2. `launchctl print system/netbird` succeeds with `state = running`: log, nothing else.
  3. It succeeds without `state = running`, or it fails and the plist lints:
     `sudo /usr/local/libexec/netbird service start </dev/null`, warning `NetBird daemon installed but
     not started — run: sudo /usr/local/libexec/netbird service start`.
  4. Otherwise: `{ sudo /usr/local/libexec/netbird service install && sudo
     /usr/local/libexec/netbird service start; } </dev/null`, warning `NetBird daemon not installed or started — run: sudo
     /usr/local/libexec/netbird service install && sudo /usr/local/libexec/netbird service
     start`.
  The block's comment says the binary comes from the formula (not "the cask") and that the root
  commands run the copy.
- The row, tab-separated, exactly:
  `netbird-daemon-binary` / `all` / `script` / `NetBird's root daemon runs the root-owned copy
  /usr/local/libexec/netbird, current with Homebrew's (after a brew upgrade of netbird:
  dotfiles-run netbird-daemon-binary, then sudo /usr/local/libexec/netbird service restart; on
  hercules both at the desktop or over the LAN, never over NetBird)` /
  `"$DOTFILES/.scripts/netbird-daemon-binary.sh" --check`

- [ ] **Step 1: Change section N first.** In the suite's sandbox the daemon script is a logging
  stub in `$SBX_SRC/.scripts` (exit 1 when `$T/fail-daemon-binary` exists) that logs its
  arguments. The `sudo` stub,
  which today records and refuses every absolute path outside the sandbox, gains one case: the
  exact word `/usr/local/libexec/netbird` runs the suite's `netbird` stub with the remaining
  arguments (so `fail-netbird` applies) and is still logged as `sudo /usr/local/libexec/netbird
  …`; every other outside path stays refused. The `plutil` stub logs its call, exits 99 with a
  message unless its arguments are exactly `-lint /Library/LaunchDaemons/netbird.plist`, and
  otherwise exits 0 only when `$T/nb-plist` exists.
  Assertions: the daemon script is called with no argument, before
  any service command; no daemon and no plist → `sudo /usr/local/libexec/netbird service
  install` then `… service start`; a
  listed running daemon → no service command; listed, not running → start, no install; not
  listed but the plist exists → start, no install; a failing start and a failing install each
  warn with the new text and the run ends 0; a failing refresh warns, calls no service command
  and the run ends 0; `not_called "sudo netbird service"` over the whole section. Keep the stdin
  cases' intent (each command reads `/dev/null`) with the new warning texts. In
  `tests/netbird-daemon-binary.test.sh`: the checklist has exactly one `netbird-daemon-binary`
  row, and its verify column is exactly `"$DOTFILES/.scripts/netbird-daemon-binary.sh" --check`
  (a row without `--check` would make machine-check run the refresh).
- [ ] **Step 2: Run** `./tests/provision.test.sh` → the new assertions fail.
- [ ] **Step 3: Edit step 8b and add the row.**
- [ ] **Step 4: Run** `./tests/run.sh provision provisioning machine-check netbird-daemon-binary`
  → pass; quote
  passed/total. `provisioning` lints the row, the spec's `**Provisioning:**` line and that the
  script is reachable.
- [ ] **Step 5: Revert check.** Put `sudo netbird service install` back, see section N fail,
  restore. Drop `--check` from the row, see the row assertion fail, restore.
- [ ] **Step 6: Commit**: `Install NetBird's daemon from the root-owned copy`.

### Task 3: Docs

**Depends on:** Task 1 (names), Task 2 (its Step 4 runs `provisioning`, which fails until the
row and the `provision.sh` call exist)

**Files:**
- Modify: `README.md` (manual step 11 at line 203; the upgrade line at 545; provisioning step 8
  at line 52)
- Modify: `dot_config/homebrew/Brewfile.tmpl` (line 89)
- Modify: `AGENTS.md` (the `.scripts/` helper list)

- [ ] **Step 1: README.** Step 11's command becomes
  one `&&` chain, so a refused refresh stops before any `sudo` run of the copy:
  `~/.local/share/chezmoi/.scripts/netbird-daemon-binary.sh && sudo /usr/local/libexec/netbird
  service install && sudo /usr/local/libexec/netbird service start`.
  Step 8's sentence names the root-owned copy. After the upgrade line, one comment line: after
  an upgrade of netbird, `dotfiles-run netbird-daemon-binary && sudo
  /usr/local/libexec/netbird service restart` (hercules: at the desktop or over the LAN).
- [ ] **Step 2: Brewfile comment** line 89: `# daemon: a root-owned copy,
  .scripts/netbird-daemon-binary.sh`, aligned like its neighbours.
- [ ] **Step 3: `AGENTS.md`**: add `netbird-daemon-binary.sh` to the helper list, with: it never
  stops the daemon; its real run (sudo) and every daemon restart are Michael's; agents run only
  its suite.
- [ ] **Step 4: Run** `./tests/run.sh provision provisioning agent-instructions` → pass.
- [ ] **Step 5: Commit**: `Document the NetBird daemon binary script`.

## After the last task

Per the `plan-run` skill: `./tests/run.sh --changed`, the linters the repository runs, a
sandboxed run of the change as its user (`.scripts/netbird-daemon-binary.sh --check` on this
machine: read-only, expected exit 1 naming the plist entry; and `command chezmoi --source
<checkout> cat ~/.config/homebrew/Brewfile`), `change-facts`, the final review, Codex's pre-merge
review, then the PR with the spec's After merge steps and the note that
`fix/pr-review-findings` also edits `provision.sh` and the README.
