# Fixes from the review of PRs #46, #47 and #53 to #59

**Status:** Implemented — the pull request from branch `fix/pr-review-findings`
**Date:** 2026-11-28
**Branch:** `fix/pr-review-findings`, in the `wt` checkout
`~/.local/share/chezmoi-fix-pr-review-findings`, from main 1beb83d
**Source:** Michael, 2026-11-28, briefed by the driver (chezmoi-9f): act on the 14 findings of that
day's review of the merged PRs #46, #47 and #53 to #59. The review's report is outside the
repository; each finding is restated below and was checked against the code on 1beb83d first.
**Sign-off:** Michael, 2026-11-28, in the line's own pane: "I follow your recommendation. go", on
three questions: finding 3 leaves this change for a line of its own, D1 yes, D3 yes.
**Review:** Codex's spec review ran three rounds (12, 7 and 5 findings). The last two were mostly
about the previous round's fixes to finding 3's NetBird daemon script, so that finding was put to
Michael and taken out; the rest of rounds 1 and 2 is folded in, and round 3 found nothing outside
finding 3. Codex's plan review (round 1) moved the restore fetch from `--out-file` to a
`noclobber` redirect: the file test came after the write. The task reviews (sp-reviewer) added the FIFO,
hard-link and `jq -e` guards of section 6, the agent-run tagteam effect of finding 4, and moved the
`OP_SIGNIN` unset to cover every path.
**Size:** about 100 lines of non-test code: `provision.sh` about 35, the README's Little Snitch
section about 30, `machine-check.sh` about 8, three checklist rows, three deny-rule lines, and
one-to-three-line edits in `configure.sh`, `reconcile-agents.sh` and the login-apps plist.
Comparable: PR #56 (a provisioning step, its row and its tests). One increment, so no Increments
section. It has a spec because it touches deny rules, a secret's environment and provisioning.
**Provisioning:** `tagteam-accounts`, `claude-login`, `forge-logins`

## What was checked

Six findings were confirmed by the review and match the code. Of the eight it called plausible,
recon settled four by measurement or source:

- **1 (NetBird join never runs): refuted.** NetBird's `client/cmd/status.go` at v0.84.0, the
  installed version, returns the plain-text login help only `if needsAuth && !jsonFlag &&
  !yamlFlag` (line 91, read from the tag). With `--json`, NeedsLogin, LoginFailed and
  SessionExpired print JSON with `daemonStatus`; step 8c joins on the first two and leaves
  SessionExpired to the SSO login, as today. A daemon that cannot be reached still exits 1 with no
  output, which `netbird_state` already reads as unreadable. The guard arrived with NetBird PR
  #5650 (2026-03-22, first seen in v0.67.0); Homebrew installs the current release. No change.
- **9 (`codex plugin add` waits on the remote plugin service): refuted as described.** In Codex's
  `cli/src/plugin_cmd.rs` (0.169.0 to 0.172.0 and main) an add from a configured local or git
  marketplace never reaches the remote service; only the marketplace `openai-curated-remote` does.
  What remains unbounded is the `git clone` of a git-sourced plugin, with `GIT_TERMINAL_PROMPT=0`.
  A comment records this; the add stays unbounded (Rulings).
- **6 (symlink plant in `/tmp`): confirmed, and the suggested fix does not hold.** A private
  `mktemp -d` directory keeps out other users, not other processes of the same user, and every
  agent runs as Michael. zsh's `noclobber` does refuse both a link to a file and a dangling link
  (measured), and `chmod -h` changes the link, not its target (measured).
- **5 (tagteam verify): confirmed, and no read-only source shows login health.** `tagteam list
  --json` has `.accounts[]` rows with `provider`, `alias` and `usageStatus` (`render.rs`), but
  `list` offers every account to the collector, which may fetch usage and refresh a token;
  `statusline`, which only reads the store, covers the live account alone.

## Design

Numbers are the review's.

**2. A failed step ends the run.** `provision.sh` steps 11, 12 (`mise install`) and 15 (`brew
cleanup`) become `cmd || warn "…"`, each warning naming the command to re-run, as the file's own
rule at lines 17 to 18 asks. In step 11 the Oh My Zsh pull is guarded the same way; the first
install fetches the installer into a variable first, warns when the fetch fails or is empty (today
`sh -c "$(curl …)"` runs an empty script and exits 0), and warns once when `oh-my-zsh.sh` is
missing afterwards or the installer exited non-zero. The run then always reaches `configure.sh`, the Codex pin and the closing list.

**3. NetBird's root daemon runs a user-writable binary.** Not in this change (Rulings).

**4. A deny rule for the plain-text Claude Code login.** `Read(~/.claude/.credentials.json)` and
`Edit(~/.claude/.credentials.json)` join the tagteam rules in
`dot_claude/modify_private_settings.json`. `live-credential-boundary` gains a
`CLAUDE_CREDENTIALS` probe: `ABSENT`, `DENIED` (a permission error only), `READABLE`, which
fails, or `ERROR` for any other read error, which fails too and prints an `INCONCLUSIVE:` line. On a machine whose login is in the keychain the file is absent, so the live suite measures
the rule only where the file exists; elsewhere `tests/claude-settings.test.sh` pins that the rule
is rendered. Effect: where that file is the only login (an SSH-login pane on hercules), a `claude`
started by sandboxed Bash is logged out; `review` uses its API key and is unaffected.

**5. `tagteam-accounts` says what it checks.** The verify stays the alias check: a verify is
read-only, and tagteam has no read-only view of every account's login. The step text now says a ✓
means the two aliases are stored, not that each login works, and gives the check Michael runs
himself in the desktop login, with its one passing answer: `tagteam list --json` through a `jq`
filter that prints alias and `usageStatus` for the `claude-code` rows `nx` and `viu`, which must
read `nx ok` and `viu ok`.

**6. Little Snitch files in `/tmp`.** The files stay in `/tmp` (spec 2026-11-25-little-snitch-provisioning
chose it and accepted what can write there). The README's writes stop following a link, and a
check can no longer pass on a file planted before its line ran (a swap while a line runs is not
closed: Rulings):

- the periodic review's build and its check become one line, joined by `&&`: a test that nothing
  is at the path (`[ ! -e <file> ] && [ ! -L <file> ]`), the build with `set -o noclobber` and
  `jq -e`, the test `[ -f <file> ] && [ ! -L <file> ]`, then the check. A link, file or FIFO
  already at the path stops the line before anything is written, a review file that is not one
  array makes the build exit non-zero, so nothing is printed and the stop rule applies;
- after a Save dialog, one `&&` line tests that the file is not a link, is a regular file and has
  no other hard link, then runs `chmod -h 600` and the check, so the chmod never reaches another
  file;
- the restore step's fetch runs after the same test that nothing is at the path and writes through
  a `noclobber` redirect instead of `--out-file`, then the same file test and the check, joined by
  `&&`: it never writes through a link, and a fetch that
  fails prints nothing, whatever was there before.

**7. FileVault.** `configure.sh` reports enabled only on `FileVault is On`, as the `filevault-on`
row does; anything else warns.

**8. The 1Password session variable.** After step 6, the last step that reads 1Password,
`provision.sh` unsets every `OP_SESSION_*` variable and `OP_SIGNIN`, the text it evaluated, so brew, the Oh My Zsh installer, mise, Neovim
and `configure.sh` do not inherit it. The same runs on the already-provisioned path.

**10. Login apps.** The login-apps job and step 15b open the path they tested (`open -g
"/Applications/$a.app"`, `open -g "$APPS/Vorta.app"`), not a name Launch Services resolves.

**11. Keychain rows outside the desktop login.** `machine-check.sh` prints one line when
`launchctl managername` is not `Aqua`: the keychain-backed rows (`claude-login`, `forge-logins`,
`vorta`) give a result that is not reliable from an SSH login; run it from a terminal or Herdr
pane of the desktop login. The rows `claude-login` and `forge-logins` say the same in their step.

**12. herdr-core-desktop.** No change (Rulings).

**13. GitLab warning.** It claims nothing it did not check: "SSH to GitLab not confirmed — the
`gitlab-ssh` row checks it once the native agent is loaded; if it still fails, run ssh -T
git@gitlab.com and check gitlab.com's host key first".

**14. Refresh run twice.** Before the store, the README gives one read-only count of the items
with this machine's title (`op item list --vault Private --categories Document --format json`, the
titles counted with `jq` only when the listing succeeded): 0 means `create`, 1 means `edit`,
anything else or no output means stop.

## tagteam

- **4:** tagteam as Michael runs it is unaffected. It writes `~/.claude/.credentials.json` only
  from an SSH login, from his own shell, outside the sandbox; the rules bind the agents' Read and
  Edit tools and sandboxed Bash. Claude Code reads its own login in-process, outside both. One
  effect, found by the task review after sign-off: `tagteam doctor`, `list` and `history`, which
  agents run in sandboxed Bash, fall back to that file when the keychain item is absent
  (`tagteam-cc/src/live.rs`, `doctor.rs`), so where the file exists an agent's `tagteam list`
  reads the live login as unreadable and its `doctor` cannot report the plain-text login. That is
  the state row `claude-login` already asks Michael to end; switching and the status line run
  outside the sandbox and are not affected.
- **5:** no tagteam call changes; the verify still runs `tagteam alias --json` only.
- **10:** `chezmoi apply` reloads the changed login-apps job, which opens the listed apps that are
  not running; nothing tagteam uses is restarted.
- **11, 12:** no tagteam call, no login change, and the herdr-core-desktop job is not reloaded,
  because its plist does not change.

## What changes for an attacker or a runaway agent

- **4:** sandboxed Bash and the Read and Edit tools lose the plain-text login. Unsandboxed Bash
  keeps it, as with every other deny.
- **6:** a `/tmp` writer can still change the backup's content (accepted in the earlier spec) and
  can still make a step fail. A link, a file or a FIFO it planted before the line runs no longer
  aims Michael's write at another file, and no longer passes the check after a failed build or
  fetch. A process that swaps the path while the line runs is not stopped (Rulings).
- **8:** code that provisioning runs after step 6 no longer inherits a 1Password session.

## Michael's steps after merge

1. Each machine: `git -C ~/.local/share/chezmoi pull --ff-only`, then `chezmoi apply`. The
   login-apps job reloads and opens its apps.
2. Acceptance, on a machine where `~/.claude/.credentials.json` exists (else the probe reads
   `ABSENT` and proves nothing): in a fresh Claude Code session, sandboxed, `./tests/run.sh
   live-credential-boundary`.

Rollback: revert the PR and `chezmoi apply`.

## Tests

- `tests/provision.test.sh`: a failing Oh My Zsh pull, a failing installer fetch (curl exits
  non-zero with no output), `mise install` and `brew cleanup` each still reach `configure.sh` and
  the closing list with their warning; an `op signin` that prints an export leaves no
  `OP_SESSION_*` in a later child's environment (the stubs log theirs); the FileVault stub printing
  nothing, and exiting 1, warns; `open -g <path>` replaces the name form; the reworded GitLab
  warning.
- `tests/claude-settings.test.sh`: the two new deny rules. `tests/live-credential-boundary.test.sh`:
  the new probe.
- `tests/machine-check.test.sh`: the not-Aqua line.
- The README: its changed lines are run in a scratch directory: a planted link and a planted
  regular backup that would pass the check each give no output from the build line; a fetch that
  fails gives none from the restore line, and a link or a backup planted at its output is left
  untouched; `chmod -h` leaves a link's target
  mode alone, and the line prints nothing for a link.

## Rulings

- **1:** refuted at the source for the three login states; no change. The suite's JSON stub
  matches the real client.
- **3:** confirmed, and not fixed here (Michael, 2026-11-28). The fix is a script that keeps a
  root-owned copy of NetBird and moves the root daemon onto it; a mistake in it can leave hercules
  unreachable, and its design did not settle in three review rounds. It goes to a line of its own,
  which the driver opens. Until then the daemon runs Homebrew's binary, as before PR #46.
- **5:** a collecting verify was not taken: it breaks the checklist's read-only rule.
- **6:** the review's private-directory fix was not taken (see What was checked). The guards
  close what is planted before a line runs. They do not close a race: each line names the path
  more than once (the write, the tests, the check, the `chmod`), and a process of the same user
  that swaps the path between two of them can have the check read its own file, have the `chmod`
  reach another file through a hard link, or put a FIFO in place that receives the backup before
  the test rejects it. No check by path in a folder that process can write closes this; it takes
  a folder agents cannot write, which reverses the earlier spec's choice of `/tmp`. Accepted
  (Michael, 2026-11-29): what a racer gains, reading or changing the backup's content, is what
  that spec already accepted. The same holds for a file swapped between two steps, for
  example between a Save dialog and the line that checks the saved file: the checks cannot tell
  whose file it is, and the content was never protected from a `/tmp` writer.
- **9:** the remote-service hang does not reach `plugin add`. Its `git clone` stays unbounded:
  stopping a clone midway would leave a half-installed plugin, and a clone that hangs is visible
  and ends with ctrl-C.
- **12:** the keychain check stays (PR #55's ruling: it catches a stale core, which `managername`
  would not). A locked keychain in a desktop core needs a manual lock or a changed keychain
  password, costs one restart that programs survive, and the unloaded job shows in the
  `launchagents` row. The plist comment's "is never restarted" holds while the keychain is usable
  and is left as it is: any edit of the plist reloads the job at apply.
