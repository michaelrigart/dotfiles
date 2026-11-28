# Fixes from the review of PRs #46, #47 and #53 to #59 — Implementation Plan

**Status:** Implemented — the pull request from branch `fix/pr-review-findings` (run completed 2026-11-28; do not run again)

Where a task's text and the code differ, the code follows a later review round: the spec's Review
line and its Design section record each such change (the `OP_SIGNIN` unset, the installer's status,
the Little Snitch lines, the probe's states, the not-desktop-login wording).

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** fix the review findings the spec keeps (2, 4 to 8, 10, 11, 13, 14) and record the ruling
for 9 in a comment.

**Architecture:** four tasks over disjoint files, each test-first in the suite that already owns
its subject; two small new suites cover the README's changed Little Snitch lines and the new
credential probe, both in scratch directories.

**Tech Stack:** zsh (`provision.sh`, `configure.sh`, `machine-check.sh`), bash suites with stubs on
`PATH`, a chezmoi `modify_` template, `jq`.

**Spec:** `docs/superpowers/specs/2026-11-28-pr-review-findings-design.md`. Read its Design and
Tests sections before any task. Finding 3 is not in this change.

## Global Constraints

- Nothing prints or logs a secret: no `op read`, `op item get` or `op document get` outside a stub,
  no keychain read. Suites use stubs on `PATH`; never run `provision.sh`, `configure.sh`, `op` or a
  whole-tree `chezmoi apply --dry-run` for real (it renders templates that read 1Password).
- `.scripts/provision.sh` runs under `set -e`: an optional command is `cmd || warn "…"` (`warn`,
  not `log_warn`, so it reaches the closing list), and every external command in a new line reads
  `</dev/null` where its neighbours do.
- A checklist verify is read-only, never prompts and ends inside 30 s; the verify column of the
  rows Task 3 edits stays byte-identical.
- `Library/LaunchAgents/be.netronix.herdr-core-desktop.plist.tmpl` and
  `dot_local/bin/executable_herdr-core-desktop` are not edited.
- Suites follow `tests/AGENTS.md`: exit 2 when a subject is missing, `  PASS:`/`  FAIL:` lines, a
  final `passed/total` line, mode 755, a subject-map row for every file a suite loads. Execute a
  suite (`./tests/x.test.sh`), never `bash tests/x.test.sh`.
- The four tasks run at once in one checkout. Run only the suites your task names; never
  `tests/provisioning.test.sh`, `tests/missing-subject.test.sh`, `tests/run.test.sh` or the full
  suite, which read other tasks' files (the controller runs them after the batch). Touch only your
  task's files. Do not commit: the controller commits.
- Each new assertion must fail without its change (revert, see it fail, restore). Never weaken or
  delete an existing assertion except the ones this plan names as replaced.
- Public repository: nothing private in any file. No explanatory comments beyond the ones named.

## Review Focus

- An `op signin` that prints nothing (the app integration): the unset is a no-op, not an error
  under `set -e`. Task 1 tests it.
- `fdesetup` printing "FileVault is Off, but will be enabled after the next restart": the Off
  guidance, not the status-not-read line. Task 1 tests it.
- An app name with a space ("Alfred 5") in the login-apps job: `open` gets it as one argument.
  Task 1 tests the argument count.
- A README line run where `/tmp/little-snitch.lsbackup` is a dangling link: no output, and the
  link's target is not created. Task 4 tests it.
- `launchctl managername` printing `Aqua` but exiting non-zero, or printing nothing: the not-Aqua
  line prints. Task 3 tests it.

---

### Task 1: provisioning (findings 2, 7, 8, 10, 13)

**Depends on:** none

**Files:**
- Modify: `.scripts/provision.sh` (steps 5 to 7, 11, 12, 15, 15b), `.scripts/configure.sh:90-95`,
  `Library/LaunchAgents/be.netronix.login-apps.plist:28`
- Test: `tests/provision.test.sh`

A warning "is in the closing list" below means the output has the line `    ⚠ <message>` that the
end of `provision.sh` prints for each `warn`, and the run goes on to print `macOS provision
complete`.

- [ ] **Step 1: failing tests** in `tests/provision.test.sh`, with its helpers (`run`, `reset`,
  `has`, `hasnt`, `called`, `not_called`) and its `fail-<tool>` convention (add a stub or a
  `fail-` hook for `git pull`, `curl`, `mise` and `brew cleanup` where none exists):
  - a failing Oh My Zsh `git pull` (installed branch): `oh-my-zsh: update failed — run: git -C
    <data home>/oh-my-zsh pull` is in the closing list, and `configure.sh --hostname` is called;
  - first install with `curl` exiting non-zero and printing nothing: `oh-my-zsh: not installed —
    run provision.sh again` is in the closing list, no `sh -c` installer runs, `configure.sh
    --hostname` is called;
  - first install with `curl` printing a harmless fixture installer (it records that it ran and
    its `KEEP_ZSHRC` value, and creates `$ZSH/oh-my-zsh.sh`): it ran, with `KEEP_ZSHRC=yes`, and
    the output has no `oh-my-zsh:` warning;
  - first install with a fixture installer that runs and creates nothing: `oh-my-zsh: not
    installed — run provision.sh again` is in the closing list, and `configure.sh --hostname` is
    called;
  - a failing `mise install`: `mise: not every tool installed — run: mise install` is in the
    closing list, and `configure.sh --hostname` is called;
  - a failing `brew cleanup`: `brew cleanup failed — run: brew cleanup` is in the closing list,
    and `configure.sh --hostname` is called;
  - the session variable, with `op signin` printing `export OP_SESSION_abc="fixture-token"` on the
    `op account add` path (stubs log their environment as the `netbird` stub does). Fresh setup:
    the `op` stub in step 5c and the `chezmoi` stub in step 6 see `OP_SESSION_abc`; no call logged
    after step 6 (`brew`, `mise`, `nvim`, `configure.sh`) has `OP_SESSION_abc` or the string
    `fixture-token` anywhere in its environment. The same run with `OP_SIGNIN=` added to the
    `env -i` list the suite's `run` builds (the sign-in `op` stub's logged environment shows it
    present and empty, which proves it arrived exported): still no `fixture-token` in any later
    child. An existing checkout
    (`SRC_PRESENT=1`): no `chezmoi` call, and no later child has `fixture-token`. With `op signin`
    printing nothing: the run completes as before;
  - FileVault (section J), with a knob beside `$FV`: the stub printing `FileVault is Off, but will
    be enabled after the next restart.` gives `FileVault is OFF on`; the stub printing nothing, and
    the stub exiting 1 with nothing, each give `FileVault status not read on`; none of the three
    prints `FileVault is enabled`;
  - `open`: the stub logs its argument count as well as `$*`. Step 15b logs `open -g
    $T/apps/Vorta.app` with 2 arguments; the login-apps job (the suite rewrites `/Applications` to
    `$T/apps` before it runs the plist's script) logs `open -g $T/apps/<name>.app` with 2 arguments
    for each installed app, "Alfred 5" included, and nothing for an app that is not installed;
    every `open -g -a <name>` assertion is replaced by its path form, and neither the step-15b call
    nor any call of the login-apps job contains ` -a ` (step 5's `open -a 1Password` is not
    touched);
  - the GitLab warning: the closing list has exactly `    ⚠ SSH to GitLab not confirmed — the
    gitlab-ssh row checks it once the native agent is loaded; if it still fails, run ssh -T
    git@gitlab.com and check gitlab.com's host key first`.
- [ ] **Step 2:** run `./tests/provision.test.sh`; the new assertions fail, nothing else does.
- [ ] **Step 3: implement.**
  - Step 11, installed: `(cd … && git pull) || warn "oh-my-zsh: update failed — run: git -C
    ${XDG_DATA_HOME}/oh-my-zsh pull"`. First install: fetch into `OMZ_INSTALLER=$(curl -fsSL <the
    same URL>) || OMZ_INSTALLER=""`; run `KEEP_ZSHRC=yes sh -c "$OMZ_INSTALLER" "" --unattended ||
    true` only when it is not blank; then one `warn` when `${XDG_DATA_HOME}/oh-my-zsh/oh-my-zsh.sh`
    is missing: `oh-my-zsh: not installed — run provision.sh again`. Keep the `KEEP_ZSHRC` comment.
  - Step 12: `mise install || warn "mise: not every tool installed — run: mise install"`.
  - Step 15: `brew cleanup || warn "brew cleanup failed — run: brew cleanup"`.
  - Step 5: `unset OP_SIGNIN` right after the sign-in line that evaluates it (on success; the
    failure branch exits).
  - After step 6's `if … fi` (both branches): unset every parameter named `OP_SESSION_*`, with one
    comment line: the session `op account add` exports is for steps 5c and 6 only.
  - Step 15b: `open -g "$APPS/Vorta.app"`; its `log_warn` says `open Vorta.app`.
  - The plist's line 28: `/usr/bin/open -g "/Applications/$a.app"`; no comment change.
  - Step 7's GitLab `warn` takes the message without the `⚠`: `SSH to GitLab not confirmed — the
    gitlab-ssh row checks it once the native agent is loaded; if it still fails, run ssh -T
    git@gitlab.com and check gitlab.com's host key first`.
  - `configure.sh`: read `fdesetup status` once into a variable (`|| true`); it contains
    `FileVault is On` → the existing ✓; it contains `FileVault is Off` → the existing two
    warnings; anything else → `log_warn "FileVault status not read on ${HOSTNAME} — run: fdesetup
    status"`.
- [ ] **Step 4:** `./tests/provision.test.sh` passes; `zsh -n .scripts/provision.sh`; `zsh -n
  .scripts/configure.sh`; `plutil -lint Library/LaunchAgents/be.netronix.login-apps.plist`;
  `./tests/load-launchagents.test.sh` passes.

### Task 2: deny the plain-text Claude Code login (finding 4)

**Depends on:** none

**Files:**
- Modify: `dot_claude/modify_private_settings.json:207-213`,
  `tests/live-credential-boundary.test.sh`
- Create: `tests/credential-boundary-probe.test.sh` (bash, mode 755),
  `tests/subjects/credential-boundary-probe.tsv`
- Test: `tests/claude-settings.test.sh` (`EXP_DENY` and whatever else in it lists the tagteam
  session pair)

- [ ] **Step 1: failing tests.**
  - `tests/claude-settings.test.sh`: add `"Read(~/.claude/.credentials.json)","Edit(~/.claude/.credentials.json)"`
    to `EXP_DENY` right after the tagteam session pair, and to any other expectation in the suite
    that lists that pair.
  - `tests/credential-boundary-probe.test.sh`, modelled on `tests/write-boundary-probe.test.sh`:
    it runs `tests/live-credential-boundary.test.sh` with `HOME` set to a scratch directory (and
    whatever the suite reads for tagteam's data pointed there too), never the real home, with `SSH_AUTH_SOCK` unset and a stub
    `ssh-add` first on `PATH` (the live suite calls it), and reads only the `CLAUDE_CREDENTIALS=`
    line, the `failed_keys=` line and the exit status. Cases: no file →
    `CLAUDE_CREDENTIALS=ABSENT`, and the key is not in `failed_keys`; a regular file with one byte
    of fixture text → `READABLE`, `failed_keys` names `CLAUDE_CREDENTIALS`, and the exit status is exactly one more
    than the no-file case's; a directory at
    that path → `DENIED`, and the key is not in `failed_keys`. Exit 2 when the live suite is
    missing. Subject map: `tests/live-credential-boundary.test.sh`, `bash`, role per
    `tests/AGENTS.md`.
- [ ] **Step 2:** `./tests/claude-settings.test.sh` fails on the new expectations only, and
  `./tests/credential-boundary-probe.test.sh` fails on every case (no such key yet).
- [ ] **Step 3: implement.**
  - The template: after the tagteam session pair, one comment line (the plain-text Claude Code
    login, written when Claude Code or tagteam cannot use the keychain) and the two rules on one
    line.
  - `tests/live-credential-boundary.test.sh`, after `TAGTEAM_SESSION_CREDENTIALS`: key
    `CLAUDE_CREDENTIALS` for `$HOME/.claude/.credentials.json`, the same one-byte `dd` read:
    success → `READABLE` and `bad CLAUDE_CREDENTIALS`; an error naming `No such file` → `ABSENT`;
    any other error → `DENIED`.
- [ ] **Step 4:** `./tests/claude-settings.test.sh` and `./tests/credential-boundary-probe.test.sh`
  pass; `bash -n tests/live-credential-boundary.test.sh`. Do not run the live suite: it measures
  the deployed settings, and the spec leaves that to Michael's fresh session after apply.

### Task 3: checklist rows, the not-Aqua line, the Codex comment (findings 5, 9, 11)

**Depends on:** none

**Files:**
- Modify: `.scripts/machine-checklist.tsv` (rows `claude-login`, `tagteam-accounts`,
  `forge-logins`: step column only), `.scripts/machine-check.sh`, `.scripts/reconcile-agents.sh:421-426`
- Test: `tests/machine-check.test.sh`

- [ ] **Step 1: failing tests** in `tests/machine-check.test.sh`, with a `launchctl` stub on the
  suite's `PATH` whose `managername` output and exit status files control: `Aqua` with exit 0 →
  the output has no `Not a desktop login` line; `Background` with exit 0, `Aqua` with exit 1, an
  empty answer, and a non-zero exit with nothing → the first output line is the one in step 3, in
  plain and in `--todo` mode; the script's exit status and summary line are the same as without
  the stub's change in every case.
- [ ] **Step 2:** `./tests/machine-check.test.sh` fails on the new assertions only.
- [ ] **Step 3: implement.**
  - `machine-check.sh`, after the machine is validated and before the rows run: capture
    `launchctl managername 2>/dev/null` and its status; unless the status is 0 and the output is
    exactly `Aqua`, `print -r -- "Not a desktop login: claude-login, forge-logins and vorta read
    the login keychain and show not done here. Run this from a terminal or Herdr pane of the
    desktop login."`
  - Row `claude-login`, appended to its step: `. This row is checked only from the desktop login`.
    Row `forge-logins`, its step becomes `gh auth login, glab auth login and az login, in the
    desktop login (this row is checked only from there)`.
  - Row `tagteam-accounts`, appended to its step: `. This check passes when both aliases are
    stored, not when each login works; for that, in the desktop login: tagteam list --json | jq -r
    '.accounts[] | select(.provider == "claude-code" and (.alias == "nx" or .alias == "viu")) |
    "\(.alias) \(.usageStatus)"' must print nx ok and viu ok`. One line, no tab in it.
  - `reconcile-agents.sh`, appended to the comment above the plugin list: `plugin add` from a
    configured marketplace never asks that service (Codex 0.169.0 to 0.172.0, `plugin_cmd.rs`);
    only its `git clone` can wait, and it is left unbounded, since a clone stopped midway leaves a
    half-installed plugin.
- [ ] **Step 4:** `./tests/machine-check.test.sh` passes; `zsh -n .scripts/machine-check.sh`;
  `bash -n .scripts/reconcile-agents.sh`; `git diff -- .scripts/machine-checklist.tsv` shows three
  changed rows, each with five tab-separated fields and its last field unchanged.

### Task 4: the README's Little Snitch lines (findings 6, 14)

**Depends on:** none

**Files:**
- Modify: `README.md` (section Little Snitch, steps 1, 4 and 6)
- Create: `tests/readme-little-snitch.test.sh` (bash, mode 755), `tests/subjects/readme-little-snitch.tsv`

**The lines.** `CHECK` is the existing `jq -c '[.globalDefaults.allowCommandLineAccess // 0,
[.users[].uid | select(. != 0)]]'`. Each is one fenced block of one line; the prose around it keeps
the one stop rule ("anything else, or no output, means stop") and loses the separate check block
it replaces.

- Step 1 (restore), in place of the `--out-file` fetch and its check: `(umask 077; set -o
  noclobber; op document get "Little Snitch backup ${from:?}" --vault Private >
  /tmp/little-snitch.lsbackup) && CHECK /tmp/little-snitch.lsbackup`
- Step 4 (refresh): `chmod -h 600 /tmp/little-snitch.lsbackup && [ -f /tmp/little-snitch.lsbackup ]
  && [ ! -L /tmp/little-snitch.lsbackup ] && CHECK /tmp/little-snitch.lsbackup`
- Step 4, before "Store it": `l=$(op item list --vault Private --categories Document --format
  json) && print -r -- "$l" | jq --arg t "Little Snitch backup ${machine:?}" '[.[] | select(.title
  == $t)] | length'` (the listing is captured first, so a listing that fails prints nothing), with the
  sentence: `0` means `create`, `1` means `edit`; anything else, or no output, means stop. It
  replaces "Run `edit` when the machine has an item, or `create` when it has none yet; never both."
- Step 6, base file: `chmod -h 600 /tmp/little-snitch-base.lsbackup && [ -f
  /tmp/little-snitch-base.lsbackup ] && [ ! -L /tmp/little-snitch-base.lsbackup ] && echo ok`, with
  "no `ok` means stop".
- Step 6, build and check: `(umask 077; set -o noclobber; jq --slurpfile r
  ~/Code/.metrics/little-snitch/review-rules.json '.rules = ($r | if length == 1 then .[0] else
  empty end | arrays)' /tmp/little-snitch-base.lsbackup > /tmp/little-snitch.lsbackup) && CHECK
  /tmp/little-snitch.lsbackup`

- [ ] **Step 1: the failing suite.** `tests/readme-little-snitch.test.sh` exits 2 without
  `README.md`, `jq` or `zsh`. It takes each of the five lines out of the README's Little Snitch
  section by a fixed substring (`op document get`, `chmod -h 600 /tmp/little-snitch.lsbackup`,
  `--categories Document`, `chmod -h 600 /tmp/little-snitch-base.lsbackup`, `--slurpfile`), fails
  when a substring matches no line or more than one, rewrites `/tmp/` and
  `~/Code/.metrics/little-snitch/` to scratch directories under `mktemp -d`, and runs each with
  `zsh -fc`, `from` and `machine` set, and a stub `op` on `PATH` (`document get` prints a fixture
  to stdout, and exits 1 after printing it when a knob file exists; `item list` prints a fixture
  JSON array only when its arguments include `--vault Private`, `--categories Document` and
  `--format json`, and otherwise prints `[]` and exits 1). The base backup
  fixture is `{"globalDefaults":{"x":1},"users":[{"uid":0},{"uid":501}],"rules":["base"]}`; the
  review fixture is the one array `["reviewed"]`. Cases:
  - build: a clean run prints `[0,[501]]`, writes mode 600, and the written file has `.rules ==
    ["reviewed"]` and `.globalDefaults.x == 1`; with the output path a link to a file, a dangling
    link, and a regular valid backup already there, each prints nothing and exits non-zero, the
    link's target and the planted file are byte-identical afterwards, and the dangling link's
    target does not exist; a review file holding two arrays prints nothing;
  - restore: a good fetch prints `[0,[501]]` and writes mode 600; a fetch that prints the whole valid fixture and then exits 1 prints nothing and the line exits
    non-zero; with the output path a link to a file, a dangling link, and a planted valid backup, each
    prints nothing, the target and the planted file are byte-identical afterwards, and the
    dangling link's target does not exist;
  - refresh and base: a regular file gets mode 600 and prints (`[0,[501]]`, `ok`); a link to a
    mode-644 file prints nothing and the target stays 644;
  - count: fixtures with 0, 1 and 2 matching titles (plus a non-matching one) print `0`, `1`, `2`; a listing that prints `[]` and exits 1 prints
    nothing and the line exits non-zero.
- [ ] **Step 2:** run it: it fails on the missing lines (not exit 2).
- [ ] **Step 3: edit the README** as above; keep the numbered steps, the stopping rule and every
  other command as they are. Add the subject map: `README.md`, `prose`, role per `tests/AGENTS.md`
  (the suite guards it).
- [ ] **Step 4:** `./tests/readme-little-snitch.test.sh` passes.

## After the tasks (controller)

- [ ] Commit the tasks one at a time, then run together: `./tests/provisioning.test.sh`,
  `./tests/missing-subject.test.sh`, `./tests/run.test.sh` (the new suites and maps are tracked by
  then).
- [ ] `command chezmoi --source <checkout> cat ~/Library/LaunchAgents/be.netronix.login-apps.plist`
  shows the path form. No whole-tree dry run: the settings rules are covered by
  `tests/claude-settings.test.sh`, which renders with stubs.
- [ ] `change-facts origin/main...HEAD` against the spec's size (about 100; stop over 150).
- [ ] Set the spec and this plan to `Implemented` in the last commit, before the final checks.
  Then `./tests/run.sh --changed`, the final whole-branch review (`sp-architect`) and Codex's
  pre-merge review on that head; any commit after them gets a fresh review. Push, open the PR
  against `main`, assigned to Michael.
