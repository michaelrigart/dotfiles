# Fixes from the review of PRs #46, #47 and #53 to #59 — Implementation Plan

**Status:** In progress

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** fix the review findings the spec keeps (2, 4 to 8, 10, 11, 13, 14) and record the ruling
for 9 in a comment.

**Architecture:** four tasks over disjoint files, each test-first in the suite that already owns
its subject; one new suite runs the README's changed Little Snitch lines in a scratch directory.

**Tech Stack:** zsh (`provision.sh`, `configure.sh`, `machine-check.sh`), bash suites with stubs on
`PATH`, a chezmoi `modify_` template, `jq`.

**Spec:** `docs/superpowers/specs/2026-11-28-pr-review-findings-design.md`. Read its Design and
Tests sections before any task. Finding 3 is not in this change.

## Global Constraints

- Nothing prints or logs a secret: no `op read`, `op item get` or `op document get` outside a stub,
  no keychain read. Suites use stubs on `PATH`; never run `provision.sh`, `configure.sh` or `op` for
  real.
- `.scripts/provision.sh` runs under `set -e`: an optional command is `cmd || warn "…"`, and every
  external command in a new line reads `</dev/null` where its neighbours do.
- A checklist verify is read-only, never prompts and ends inside 30 s; no verify changes in this
  plan except by the rows named in Task 3, whose verify text stays byte-identical.
- `Library/LaunchAgents/be.netronix.herdr-core-desktop.plist.tmpl` and
  `dot_local/bin/executable_herdr-core-desktop` are not edited.
- Suites follow `tests/AGENTS.md`: exit 2 when a subject is missing, `  PASS:`/`  FAIL:` lines, a
  final `passed/total` line, mode 755, a subject-map row for every file a suite loads. Execute a
  suite (`./tests/x.test.sh`), never `bash tests/x.test.sh`.
- Run the suites for what you changed, never the full suite. Do not commit: the controller commits.
- Each new assertion must fail without its change (revert, see it fail, restore). Never weaken or
  delete an existing assertion except the ones this plan names as replaced.
- Public repository: nothing private in any file. No explanatory comments beyond the ones named.

## Review Focus

- An `op signin` that prints nothing (the app integration): the unset loop must be a no-op, not an
  error under `set -e`. Task 1 tests it.
- `fdesetup` printing "FileVault is Off, but will be enabled after the next restart": warns as Off.
  Task 1 tests it.
- An app name with a space ("Alfred 5") in the login-apps job: the path form opens it whole. Task 1
  keeps the existing assertion in path form.
- A README line run where `/tmp/little-snitch.lsbackup` is a dangling link: no output. Task 4 tests
  it.
- `launchctl managername` failing or printing nothing: the not-Aqua line prints. Task 3 tests it.

---

### Task 1: provisioning (findings 2, 7, 8, 10, 13)

**Depends on:** none

**Files:**
- Modify: `.scripts/provision.sh` (steps 5 to 7, 11, 12, 15, 15b), `.scripts/configure.sh:90-95`,
  `Library/LaunchAgents/be.netronix.login-apps.plist:28`
- Test: `tests/provision.test.sh`

- [ ] **Step 1: failing tests** in `tests/provision.test.sh`, with its helpers (`run`, `reset`,
  `has`, `hasnt`, `called`, `not_called`) and its `fail-<tool>` convention (add a stub or a
  `fail-` hook for `git pull`, `curl`, `mise` and `brew cleanup` where none exists):
  - a failing Oh My Zsh `git pull` (installed branch): output has `oh-my-zsh: update failed`, and
    `configure.sh --hostname` is called and the closing list is printed;
  - first install with `curl` exiting non-zero and printing nothing: output has `oh-my-zsh: not
    installed`, no `sh -c` installer runs, `configure.sh --hostname` is called;
  - a failing `mise install`: `mise: not every tool installed — run: mise install`, and
    `configure.sh --hostname` is called;
  - a failing `brew cleanup`: `brew cleanup failed — run: brew cleanup`, and `configure.sh
    --hostname` is called;
  - `op signin` printing `export OP_SESSION_abc="tok"` on the `op account add` path: the `op` stub
    during step 5c and the `chezmoi` stub during step 6 see `OP_SESSION_abc` (log the stub's
    environment as the `netbird` stub does), and no call logged after step 6 (`brew`, `mise`,
    `nvim`, `configure.sh`) has it; with `op signin` printing nothing the run is unchanged; the
    same on the already-provisioned path;
  - FileVault (section J): the stub printing nothing, the stub exiting 1 with nothing, and the stub
    printing `FileVault is Off, but will be enabled after the next restart.` each warn and never
    print `FileVault is enabled`; an FV knob for these goes beside `$FV`;
  - every `open -g -a <name>` assertion becomes the path form: `open -g $APPS/Vorta.app` in step
    15b, `open -g /Applications/<name>.app` for the login-apps job (the "Alfred 5" case included);
  - the GitLab warning: `⚠ SSH to GitLab not confirmed — the gitlab-ssh row checks it once the
    native agent is loaded; if it still fails, run ssh -T git@gitlab.com and check gitlab.com's
    host key first`.
- [ ] **Step 2:** run `./tests/provision.test.sh`; the new assertions fail, nothing else does.
- [ ] **Step 3: implement.**
  - Step 11, installed: `(cd … && git pull) || warn "oh-my-zsh: update failed — run: git -C
    ${XDG_DATA_HOME}/oh-my-zsh pull"`. First install: fetch into `OMZ_INSTALLER=$(curl -fsSL <the
    same URL>) || OMZ_INSTALLER=""`; run `KEEP_ZSHRC=yes sh -c "$OMZ_INSTALLER" "" --unattended ||
    true` only when it is not blank; then one warning when `${XDG_DATA_HOME}/oh-my-zsh/oh-my-zsh.sh`
    is missing: `oh-my-zsh: not installed — run provision.sh again`. Keep the `KEEP_ZSHRC` comment.
  - Step 12: `mise install || warn "mise: not every tool installed — run: mise install"`.
  - Step 15: `brew cleanup || warn "brew cleanup failed — run: brew cleanup"`.
  - After step 6's `if … fi` (both branches): unset every exported or plain parameter named
    `OP_SESSION_*`, with one comment line: the session `op account add` exports is for steps 5c and
    6 only.
  - Step 15b: `open -g "$APPS/Vorta.app"`; its `log_warn` says `open Vorta.app`.
  - The plist's line 28: `/usr/bin/open -g "/Applications/$a.app"`; its header's "opens each app"
    wording stays true, so no comment change.
  - Step 7's GitLab `warn`: the text in step 1.
  - `configure.sh`: read `fdesetup status` once into a variable (`|| true`); `FileVault is On` →
    the existing ✓; `FileVault is Off` → the existing two warnings; anything else → `log_warn
    "FileVault status not read on ${HOSTNAME} — run: fdesetup status"`.
- [ ] **Step 4:** `./tests/provision.test.sh` passes; `zsh -n .scripts/provision.sh
  .scripts/configure.sh`; `plutil -lint Library/LaunchAgents/be.netronix.login-apps.plist`;
  `./tests/load-launchagents.test.sh` and `./tests/provisioning.test.sh` pass.

### Task 2: deny the plain-text Claude Code login (finding 4)

**Depends on:** none

**Files:**
- Modify: `dot_claude/modify_private_settings.json:207-213`
- Test: `tests/claude-settings.test.sh` (`EXP_DENY` and whatever else pins the deny list or the
  sandbox read-deny it is copied into), `tests/live-credential-boundary.test.sh`

- [ ] **Step 1: failing test:** add `"Read(~/.claude/.credentials.json)","Edit(~/.claude/.credentials.json)"`
  to `EXP_DENY` right after the tagteam session pair, and to any other expectation in the suite
  that lists the tagteam session pair.
- [ ] **Step 2:** `./tests/claude-settings.test.sh` fails on those expectations only.
- [ ] **Step 3: implement.** After the tagteam session pair in the template, one comment line (the
  plain-text Claude Code login, written when Claude Code or tagteam cannot use the keychain) and
  the two rules on one line.
- [ ] **Step 4: the probe.** In `tests/live-credential-boundary.test.sh`, after
  `TAGTEAM_SESSION_CREDENTIALS`: key `CLAUDE_CREDENTIALS` for `$HOME/.claude/.credentials.json`,
  same `dd` read: success → `READABLE` and `bad CLAUDE_CREDENTIALS`; an error naming `No such
  file` → `ABSENT`; any other error → `DENIED`. Update the suite's header comment and any suite
  that pins this suite's keys (search `tests/` for `TAGTEAM_SESSION_CREDENTIALS`).
- [ ] **Step 5:** `./tests/claude-settings.test.sh` passes; `bash -n
  tests/live-credential-boundary.test.sh`; run `./tests/run.sh live-credential-boundary` sandboxed
  and record its exit status and the `CLAUDE_CREDENTIALS` state's key line count only (never paste
  values).

### Task 3: checklist rows, the not-Aqua line, the Codex comment (findings 5, 9, 11)

**Depends on:** none

**Files:**
- Modify: `.scripts/machine-checklist.tsv` (rows `claude-login`, `tagteam-accounts`,
  `forge-logins`: step column only), `.scripts/machine-check.sh`, `.scripts/reconcile-agents.sh:421-426`
- Test: `tests/machine-check.test.sh`

- [ ] **Step 1: failing tests** in `tests/machine-check.test.sh`, with a `launchctl` stub on the
  suite's `PATH` whose `managername` answer a file controls: `Aqua` → the output has no `Not a
  desktop login` line; `Background`, an empty answer and a non-zero exit → the first output line
  is the one in step 3, in plain and in `--todo` mode; the exit status and the summary line are
  unchanged in all four.
- [ ] **Step 2:** `./tests/machine-check.test.sh` fails on the new assertions only.
- [ ] **Step 3: implement.**
  - `machine-check.sh`, after the machine is validated and before the rows run:
    `[[ "$(launchctl managername 2>/dev/null)" == Aqua ]] || print -r -- "Not a desktop login:
    claude-login, forge-logins and vorta read the login keychain and show not done here. Run this
    from a terminal or Herdr pane of the desktop login."`
  - Row `claude-login`, appended to its step: ` This row is checked only from the desktop login`.
    Row `forge-logins`, its step becomes `gh auth login, glab auth login and az login, in the
    desktop login (this row is checked only from there)`.
  - Row `tagteam-accounts`, appended to its step: `. This check passes when both aliases are
    stored, not when each login works; for that, in the desktop login: tagteam list --json | jq -r
    '.accounts[] | select(.provider == "claude-code" and (.alias == "nx" or .alias == "viu")) |
    "\(.alias) \(.usageStatus)"' must print nx ok and viu ok`. Verify column untouched.
  - `reconcile-agents.sh`, appended to the comment above the plugin list: `plugin add` from a
    configured marketplace never asks that service (Codex 0.169.0 to 0.172.0, `plugin_cmd.rs`);
    only its `git clone` can wait, and it is left unbounded, since a clone stopped midway leaves a
    half-installed plugin.
- [ ] **Step 4:** `./tests/machine-check.test.sh` and `./tests/provisioning.test.sh` pass (the
  second lints the checklist); `zsh -n .scripts/machine-check.sh`; `bash -n
  .scripts/reconcile-agents.sh`; `git diff` shows the three rows' verify columns unchanged.

### Task 4: the README's Little Snitch lines (findings 6, 14)

**Depends on:** none

**Files:**
- Modify: `README.md` (section Little Snitch, steps 1, 4 and 6)
- Create: `tests/readme-little-snitch.test.sh` (bash, mode 755), `tests/subjects/readme-little-snitch.tsv`

**The lines.** `CHECK` is the existing `jq -c '[.globalDefaults.allowCommandLineAccess // 0,
[.users[].uid | select(. != 0)]]'`. Each is one fenced block of one line; the prose around it keeps
the one stop rule ("anything else, or no output, means stop") and loses the separate check block
it replaces.

- Step 1 (restore): `op document get "Little Snitch backup ${from:?}" --vault Private --out-file
  /tmp/little-snitch.lsbackup && [ -f /tmp/little-snitch.lsbackup ] && [ ! -L
  /tmp/little-snitch.lsbackup ] && CHECK /tmp/little-snitch.lsbackup`
- Step 4 (refresh): `chmod -h 600 /tmp/little-snitch.lsbackup && [ -f /tmp/little-snitch.lsbackup ]
  && [ ! -L /tmp/little-snitch.lsbackup ] && CHECK /tmp/little-snitch.lsbackup`
- Step 4, before "Store it": `op item list --vault Private --categories Document --format json | jq
  --arg t "Little Snitch backup ${machine:?}" '[.[] | select(.title == $t)] | length'`, with the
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
  section by a fixed substring (`--out-file`, `chmod -h 600 /tmp/little-snitch.lsbackup`,
  `--categories Document`, `chmod -h 600 /tmp/little-snitch-base.lsbackup`, `set -o noclobber`),
  fails when a substring matches no line or more than one, rewrites `/tmp/` and
  `~/Code/.metrics/little-snitch/` to scratch directories under `mktemp -d`, and runs each with
  `zsh -fc`, `from` and `machine` set, and a stub `op` on `PATH` (`document get` copies a fixture
  to `--out-file` or exits 1 by a knob file; `item list` prints a fixture JSON array). A valid
  backup fixture is `{"globalDefaults":{},"users":[{"uid":0},{"uid":501}],"rules":[]}`. Cases:
  - build: a clean run prints `[0,[501]]` and writes mode 600; with the output path a link to a
    file, a dangling link, and a regular valid backup already there, each prints nothing, exits
    non-zero and leaves the link's target and the planted file byte-identical; a
    `review-rules.json` holding two arrays prints nothing;
  - restore: a good fetch prints `[0,[501]]`; a failing fetch beside a planted valid backup prints
    nothing; a fetch that leaves a link there prints nothing;
  - refresh and base: a regular file gets mode 600 and prints (`[0,[501]]`, `ok`); a link to a
    mode-644 file prints nothing and the target stays 644;
  - count: fixtures with 0, 1 and 2 matching titles (plus a non-matching one) print `0`, `1`, `2`.
- [ ] **Step 2:** run it: it fails on the missing lines (not exit 2).
- [ ] **Step 3: edit the README** as above; keep the numbered steps, the stopping rule and every
  other command as they are. Add the subject map: `README.md`, `prose`, role per `tests/AGENTS.md`
  (the suite guards it).
- [ ] **Step 4:** `./tests/readme-little-snitch.test.sh` passes; `./tests/missing-subject.test.sh`
  and `./tests/run.test.sh` pass (a new suite and subject map).

## After the tasks (controller)

- [ ] Full suite `./tests/run.sh --changed`; `command chezmoi --source <checkout> apply --dry-run
  --verbose` filtered as `AGENTS.md` says (never the settings file whole), and `command chezmoi
  --source <checkout> cat ~/Library/LaunchAgents/be.netronix.login-apps.plist`.
- [ ] `change-facts origin/main...HEAD` against the spec's size (about 100; stop over 150).
- [ ] Final whole-branch review (`sp-architect`), Codex pre-merge review, then set the spec and
  this plan to `Implemented`, push, open the PR against `main`, assigned to Michael.
