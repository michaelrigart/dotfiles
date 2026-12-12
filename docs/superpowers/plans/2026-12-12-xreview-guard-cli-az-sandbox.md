# xreview-guard-cli sandbox verdict Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** In progress (branch `fix/xreview-guard-cli-az-sandbox`)

**Goal:** `xreview-guard-cli` gives a real verdict in a sandboxed `./tests/run.sh --changed`, and
no login file under `~/.azure` becomes readable in the sandbox.

**Architecture:** One `allowRead` entry in the settings template opens `~/.azure/cliextensions`.
Two suites pin the boundary (`claude-settings` on the rendered settings, `live-credential-boundary`
on the live sandbox). The canary suite names the unreadable folder. Provisioning installs the
extension.

**Tech Stack:** bash suites, jq, the chezmoi `modify_` template, `./tests/run.sh`.

**Spec:** `docs/superpowers/specs/2026-12-12-xreview-guard-cli-az-sandbox-design.md`

## Global Constraints

- Touch only the paths in the spec's `May touch`. Not `dot_claude/xreview-guard.py`, the forge
  guard, any other sandbox or permission entry, or anything under `~/.azure`.
- Read `tests/AGENTS.md` before editing a suite. Execute suites (`./tests/x.test.sh`), never
  `bash tests/x.test.sh`.
- Never run `live-credential-boundary` with the sandbox disabled, and never run a gated forge verb.
- Each new assertion passes the revert check: revert the change, see it fail, restore it.
- Public repository: nothing private. No agent attribution. Check `git branch --show-current`
  before each commit.
- The tasks are small and coupled through two files, so the line's own session runs them in order.

## Review Focus

- The grant is exactly the string `~/.azure/cliextensions`; no other `allowRead`, credential,
  write or network entry changes.
- The live probes read at most one byte, print no content and no path beyond the key names, and
  a missing `~/.azure` fails nothing.
- `AZURE_DEVOPS` reads its two named files even when the folder does not list.
- The provisioning step never prompts (stdin `/dev/null`, `--yes`), never fails the run, and does
  nothing when the extension folder exists or `az` is missing.
- The checklist verify is read-only and passes the lint in `tests/provisioning.test.sh`.

---

### Task 1: The grant and its pin

**Depends on:** none

**Files:** `tests/claude-settings.test.sh`, `dot_claude/modify_private_settings.json`

- [ ] **Step 1: Test first.** In `tests/claude-settings.test.sh` add `"~/.azure/cliextensions"` to
  `EXP_ALLOW_READ`; change the "no private key path" filter to also accept exactly that string;
  add an assertion that `[.sandbox.filesystem.allowRead[] | select(startswith("~/.azure"))]`
  equals `["~/.azure/cliextensions"]`, labelled "the only Azure path readable is the extension
  folder". Update the label "only SSH metadata and public keys…" to name the extension folder.
- [ ] **Step 2: Run** `./tests/run.sh claude-settings` — expected: the two changed assertions and
  the new one FAIL.
- [ ] **Step 3: Implement.** Add the entry after `"~/.ssh/viumore_rsa.pub"` in
  `sandbox.filesystem.allowRead`, with a comment: the azure-devops extension's code, read by
  `tests/xreview-guard-cli.test.sh`; az lists this folder to find extensions, so it is the
  minimum; every other path of `~/.azure` stays hidden; check what a new extension stores here
  before installing one (spec 2026-12-12-xreview-guard-cli-az-sandbox).
- [ ] **Step 4: Run** `./tests/run.sh claude-settings` — expected: all pass.
- [ ] **Step 5: Commit** `Sandbox: the az extension folder is readable`.

### Task 2: The live boundary keys

**Depends on:** none

**Files:** `tests/live-credential-boundary.test.sh`

- [ ] **Step 1: Read the suite's header**, then add, before the closing `failed_keys` block and
  after the `CLAUDE_CREDENTIALS` block, four keys. `AZ="$HOME/.azure"`. A helper `read_state
  <file>` prints `READABLE`, `ABSENT` (error text has `No such file` or `Not a directory`) or
  `DENIED` from a one-byte `dd`, as the `CLAUDE_CREDENTIALS` block does.
  - `AZURE_DIR`: `/bin/ls -A "$AZ"` succeeds → `READABLE` (bad); error with `No such file` →
    `ABSENT`; else `DENIED`.
  - `AZURE_LOGIN`: over `msal_token_cache.json msal_http_cache.bin azureProfile.json
    service_principal_entries.json config clouds.config`: any `READABLE` → `READABLE` (bad); else
    `DENIED` if any was denied; else `ABSENT`.
  - `AZURE_DEVOPS`: the same over `azuredevops/organization_list` and `azuredevops/config`; when
    neither is `READABLE`, run the existing `probe_dir` logic on `$AZ/azuredevops` and take
    `READABLE` from it too. Print the key once.
  - `AZURE_EXTENSIONS`: `/bin/ls -A "$AZ/cliextensions"` succeeds → `READABLE`; `No such file` →
    `ABSENT`; else `DENIED` (bad).
  `probe_dir` prints and counts by itself, so split it: a `dir_state <dir>` that only prints the
  state, with `probe_dir` calling it, so the tagteam keys keep their output.
- [ ] **Step 2: Check.** The suite needs a fresh sandboxed session after the apply, so here run it
  sandboxed only to read the four new lines: expected `AZURE_DIR=DENIED`, `AZURE_LOGIN=DENIED`,
  `AZURE_DEVOPS` `DENIED` or `ABSENT`, `AZURE_EXTENSIONS=DENIED` with `AZURE_EXTENSIONS` in
  `failed_keys` (the grant is not applied in this session: that failure is the revert check for
  the key). The tagteam and SSH keys print as before. Confirm the `ABSENT`
  branch by running the suite once with a temporary edit that points `AZ` at a missing folder
  (all four keys `ABSENT`, none in `failed_keys`), then revert the edit.
- [ ] **Step 3: Run** `./tests/run.sh write-boundary-probe missing-subject` (the suites that
  drive or map the live suites) — expected: all pass.
- [ ] **Step 4: Commit** `Tests: the credential boundary measures the Azure folder`.

### Task 3: The canary names the folder

**Depends on:** none

**Files:** `tests/xreview-guard-cli.test.sh`

- [ ] **Step 1: Check first.** Run `./tests/xreview-guard-cli.test.sh` sandboxed: today's line is
  `az repos pr: the installed az listed no names (failed or unreadable)`.
- [ ] **Step 2: Implement.** Header lines 21-23: the suite runs sandboxed because the settings
  open `~/.azure/cliextensions` (spec 2026-12-12-xreview-guard-cli-az-sandbox), in a session
  started after the apply. `PIN_VERSIONS`: `glab 1.138.0`, `gh 2.107.0`, `az 2.94.1, azure-devops
  1.0.8`. In `group`, when `$got` is empty, `$cli` is `az` and `/bin/ls -A
  "$AZURE_EXTENSION_DIR"` fails, the note is `$label: the az extension directory
  $AZURE_EXTENSION_DIR is not readable (a session started before the sandbox grant was applied,
  or the azure-devops extension is not installed)`; otherwise the old line.
- [ ] **Step 3: Run** the suite sandboxed — expected: exit 2 and the new line with the real
  folder. Run it with `AZURE_EXTENSION_DIR=<the scratchpad copy>` — expected: exit 0, seven PASS.
  Run it with `AZURE_EXTENSION_DIR=<an empty readable folder>` — expected: exit 2 and the old
  line.
- [ ] **Step 4: Commit** `Tests: the CLI canary names an unreadable az extension folder`.

### Task 4: Provisioning installs the extension

**Depends on:** none

**Files:** `tests/provision.test.sh`, `.scripts/provision.sh`, `.scripts/machine-checklist.tsv`,
`tests/provisioning.test.sh` (only if its lint or coverage needs the row)

- [ ] **Step 1: Test first.** In `tests/provision.test.sh` add an `az` stub (records `az $*` in
  `$CALLS`; on `extension add` creates `$HOME/.azure/cliextensions/azure-devops` unless
  `$SBX_ROOT/fail-az` exists, then exits 1) and a section "the azure-devops extension is installed
  once": a run without the folder calls `az extension add --name azure-devops --yes`; a run with
  the folder does not call `az extension`; with `fail-az` the run exits 0 and the closing list
  has `run: az extension add --name azure-devops`.
- [ ] **Step 2: Run** `./tests/run.sh provision` — expected: the new cases FAIL.
- [ ] **Step 3: Implement** in `.scripts/provision.sh`, after section 8 (the Brewfile) and before
  8b, a section `8a. The azure-devops extension of az`: when `command -v az` succeeds and
  `$HOME/.azure/cliextensions/azure-devops` is not a directory, run `AZURE_CORE_COLLECT_TELEMETRY=false
  az extension add --name azure-devops --yes </dev/null >/dev/null 2>&1` or `warn "azure-devops
  extension not installed — run: az extension add --name azure-devops"`; log the already-installed
  case as the neighbours do. Add the checklist row after `brewfile`:
  `azure-devops-extension	all	script	az has its azure-devops extension (az repos)	[ -d "$HOME/.azure/cliextensions/azure-devops" ]`.
- [ ] **Step 4: Run** `./tests/run.sh provision provisioning` — expected: all pass; fix what the
  checklist lint or coverage sections ask of a new script row.
- [ ] **Step 5: Commit** `Provisioning: install az's azure-devops extension`.

### Task 5: Records and the pre-merge run

**Depends on:** Tasks 1-4

**Files:** `AGENTS.md` and `tests/AGENTS.md` only if a sentence is now false; the spec and this
plan.

- [ ] **Step 1: Re-read** the root `AGENTS.md` sentence on the az extension directory and
  `tests/AGENTS.md`'s `xreview-guard-cli` line against the new behaviour; leave them when still
  true.
- [ ] **Step 2: Run** `./tests/run.sh --changed` on the final commit. Expected: every suite
  passes except `xreview-guard-cli`, `????` exit 2 with the new line (the grant is not applied
  here). Record totals as passed/total and quote each `needs: heavy` line.
- [ ] **Step 3:** Set this plan's Status to completed and the spec's to `Implemented`, in the
  final pre-merge commit, after the pre-merge review approves.
