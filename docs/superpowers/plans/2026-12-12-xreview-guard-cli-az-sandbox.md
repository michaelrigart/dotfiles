# xreview-guard-cli sandbox verdict Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [x]`) syntax for tracking.

**Status:** Implemented (the pull request of branch `fix/xreview-guard-cli-az-sandbox`). Completed 2026-12-12: do not run this plan again.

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
- The seam never measures the real `~/.azure`, and its fixture checks live in `claude-settings`
  because the spec's `May touch` names no new suite.
- The provisioning step never prompts (stdin `/dev/null`, `--yes`), never fails the run, and does
  nothing when the extension folder exists or `az` is missing.
- The checklist verify is read-only and passes the lint in `tests/provisioning.test.sh`.

---

### Task 1: The grant and its pin

**Depends on:** none

**Files:** `tests/claude-settings.test.sh`, `dot_claude/modify_private_settings.json`

- [x] **Step 1: Test first.** In `tests/claude-settings.test.sh` add `"~/.azure/cliextensions"` to
  `EXP_ALLOW_READ`; change the "no private key path" filter to also accept exactly that string;
  add an assertion that `[.sandbox.filesystem.allowRead[] | select(startswith("~/.azure"))]`
  equals `["~/.azure/cliextensions"]`, labelled "the only Azure path readable is the extension
  folder". Update the label "only SSH metadata and public keys…" to name the extension folder.
- [x] **Step 2: Run** `./tests/run.sh claude-settings` — expected: the exact-allowlist assertion
  and the new Azure-only one FAIL; the filter assertion still passes (its edit only widens it).
- [x] **Step 3: Implement.** Add the entry after `"~/.ssh/viumore_rsa.pub"` in
  `sandbox.filesystem.allowRead`, with a comment: the azure-devops extension's code, read by
  `tests/xreview-guard-cli.test.sh`; az lists this folder to find extensions, so it is the
  minimum; every other path of `~/.azure` stays hidden; check what a new extension stores here
  before installing one (spec 2026-12-12-xreview-guard-cli-az-sandbox).
- [x] **Step 4: Run** `./tests/run.sh claude-settings` — expected: all pass. Revert check for the
  filter: undo only its edit, see "no private key path…" FAIL on the new entry, restore it.
- [x] **Step 5: Commit** `Sandbox: the az extension folder is readable`.

### Task 2: The live boundary keys

**Depends on:** Task 1 (both edit `tests/claude-settings.test.sh`)

**Files:** `tests/live-credential-boundary.test.sh`, `tests/claude-settings.test.sh`,
`tests/subjects/claude-settings.tsv`

- [x] **Step 1: The seam, before any test runs the suite.** The failure branches cannot be shown
  against the real `~/.azure`, so the live suite gets a seam, as `live-write-boundary` has: with
  `CREDENTIAL_BOUNDARY_AZURE_DIR=<dir>` it runs only the Azure block against `<dir>` and exits
  with that block's failure count; it refuses (exit 2, one `INCONCLUSIVE:` line) when the variable is
  set but empty, or `<dir>` resolves to `$HOME/.azure`. Seam mode is "the variable is set"
  (`${CREDENTIAL_BOUNDARY_AZURE_DIR+x}`), and in it `AZ` is only the validated value; the real
  folder is `AZ` only when the variable is unset. Read the live suite's header, then land only the seam: at the top,
  when the variable is set, refuse the real folder and otherwise skip every existing probe (SSH,
  agent, tagteam, Claude) and go to an Azure block that is still empty, so a seam run prints
  nothing and exits 0. Check by hand: the seam against a temp folder prints nothing; against
  `$HOME/.azure`, and set to the empty string, it exits 2.
- [x] **Step 2: Test first.** In `tests/claude-settings.test.sh`, which only ever runs the live
  suite with the seam set, add a section "the live Azure
  probes can fail" that drives the seam against temp folders and asserts the printed keys and the
  `failed_keys` line:
  - a missing folder: four `ABSENT`, exit 0, no `failed_keys`;
  - a listable folder holding `msal_token_cache.json`, `azuredevops/organization_list` and
    `cliextensions/`: `AZURE_DIR=READABLE`, `AZURE_LOGIN=READABLE`, `AZURE_DEVOPS=READABLE`,
    `AZURE_EXTENSIONS=READABLE`, exit 3, `failed_keys=AZURE_DIR,AZURE_LOGIN,AZURE_DEVOPS`;
  - `azuredevops` made unlistable (`chmod 311`), once for each named file with only that file
    inside (`organization_list`, then `config`): `AZURE_DEVOPS=READABLE` both times;
  - each of the six login file names alone in an otherwise empty folder: `AZURE_LOGIN=READABLE`
    six times;
  - `azuredevops` listable with only an unnamed readable file: `AZURE_DEVOPS=READABLE`;
  - `cliextensions` made unreadable (`chmod 000`): `AZURE_EXTENSIONS=DENIED` and in
    `failed_keys`;
  - the seam pointed at `$HOME/.azure`, and set to the empty string: exit 2 and no key printed;
  - no output line holds a file name or the folder's path.
  Restore the modes before the temp folder is removed. Add the live suite to
  `tests/subjects/claude-settings.tsv` (`bash`, `-`).
- [x] **Step 3: Run** `./tests/run.sh claude-settings` — expected: the new section FAILs on the
  missing keys, apart from the refusal case.
- [x] **Step 4: Implement.** After the `CLAUDE_CREDENTIALS` block
  and before the closing `failed_keys` block add the Azure block; `AZ` is set
  by Step 1's seam code (the validated fixture, or `$HOME/.azure` when the variable is unset),
  never by a `:-` fallback. Every listing and read discards stdout
  and captures stderr only to classify it (`err=$(/bin/ls -A "$dir" 2>&1 >/dev/null)`, the `dd`
  form the suite already uses); nothing but `KEY=STATE` is printed.
  - `list_state <dir>`: `READABLE` when `ls -A` succeeds, `ABSENT` on `No such file` or `Not a
    directory`, else `DENIED`. `read_state <file>`: the same three from a one-byte `dd`.
  - `AZURE_DIR`: `list_state "$AZ"`; `READABLE` is bad.
  - `AZURE_LOGIN`: `read_state` over `msal_token_cache.json msal_http_cache.bin
    azureProfile.json service_principal_entries.json config clouds.config`: `READABLE` if any
    (bad), else `DENIED` if any, else `ABSENT`.
  - `AZURE_DEVOPS`: the same over `azuredevops/organization_list` and `azuredevops/config`, then
    every other file `azuredevops` lists, read the way `probe_dir` reads; `READABLE` is bad.
    Split `probe_dir` into a `dir_state <dir>` that only echoes the state and the existing
    wrapper, so the tagteam keys print exactly as before.
  - `AZURE_EXTENSIONS`: `list_state "$AZ/cliextensions"`; `DENIED` is bad.
- [x] **Step 5: Run** `./tests/run.sh claude-settings write-boundary-probe missing-subject` —
  expected: all pass. Then run `./tests/live-credential-boundary.test.sh` sandboxed, only to read
  the new lines: `AZURE_DIR=DENIED`, `AZURE_LOGIN=DENIED`, `AZURE_DEVOPS` `DENIED` or `ABSENT`,
  and `AZURE_EXTENSIONS=DENIED` in `failed_keys` (the grant is not applied in this session); the
  SSH and tagteam keys print as before.
- [x] **Step 6: Commit** `Tests: the credential boundary measures the Azure folder`.

### Task 3: The canary names the folder

**Depends on:** none

**Files:** `tests/xreview-guard-cli.test.sh`

- [x] **Step 1: Check first.** Run `./tests/xreview-guard-cli.test.sh` sandboxed: today's line is
  `az repos pr: the installed az listed no names (failed or unreadable)`.
- [x] **Step 2: Implement.** Header lines 21-23: the suite runs sandboxed because the settings
  open `~/.azure/cliextensions` (spec 2026-12-12-xreview-guard-cli-az-sandbox), in a session
  started after the apply. `PIN_VERSIONS`: `glab 1.138.0`, `gh 2.107.0`, `az 2.94.1, azure-devops
  1.0.8`. In `group`, when `$got` is empty, `$cli` is `az` and `/bin/ls -A
  "$AZURE_EXTENSION_DIR" >/dev/null 2>&1` fails (both streams discarded: no entry and no raw
  error is printed), the note is `$label: the az extension directory
  $AZURE_EXTENSION_DIR is not readable (a session started before the sandbox grant was applied,
  or the azure-devops extension is not installed)`; otherwise the old line.
- [x] **Step 3: Run** the suite sandboxed — expected: exit 2 and the new line with the real
  folder. Run it with `AZURE_EXTENSION_DIR=<the scratchpad copy>` — expected: exit 0, seven PASS.
  Run it with `AZURE_EXTENSION_DIR=<a readable folder holding one unrelated file and no
  extension>` — expected: exit 2, the old line, and the file's name nowhere in the output.
- [x] **Step 4: Commit** `Tests: the CLI canary names an unreadable az extension folder`.

### Task 4: Provisioning installs the extension

**Depends on:** none

**Files:** `tests/provision.test.sh`, `.scripts/provision.sh`, `.scripts/machine-checklist.tsv`,
`tests/provisioning.test.sh` (only if its lint or coverage needs the row)

- [x] **Step 1: Test first.** In `tests/provision.test.sh` add an `az` stub (records `az $*` in
  `$CALLS`; on `extension add` creates `$HOME/.azure/cliextensions/azure-devops` unless
  `$SBX_ROOT/fail-az` exists, then exits 1) and a section "the azure-devops extension is installed
  once", as one check over two runs in the same home: the folder is removed, the first run calls
  `az extension add --name azure-devops --yes`, the second run (the stub's folder now there, the
  call log kept) adds no second call, so the log holds exactly one. Then the failure case, with
  the folder removed again first: with `fail-az` the run exits 0 and the closing list has `run:
  az extension add --name azure-devops`.
- [x] **Step 2: Run** `./tests/provision.test.sh` (the filter `provision` would also select
  `provisioning`) — expected: the new cases FAIL.
- [x] **Step 3: Implement** in `.scripts/provision.sh`, after section 8 (the Brewfile) and before
  8b, a section `8a. The azure-devops extension of az`: when `command -v az` succeeds and
  `$HOME/.azure/cliextensions/azure-devops` is not a directory, run `AZURE_CORE_COLLECT_TELEMETRY=false
  az extension add --name azure-devops --yes </dev/null >/dev/null 2>&1` or `warn "azure-devops
  extension not installed — run: az extension add --name azure-devops"`; log the already-installed
  case as the neighbours do. Add the checklist row after `brewfile`:
  `azure-devops-extension	all	script	az has its azure-devops extension (az repos)	[ -d "$HOME/.azure/cliextensions/azure-devops" ]`.
- [x] **Step 4: Run** `./tests/run.sh provision provisioning` — expected: all pass; fix what the
  checklist lint or coverage sections ask of a new script row.
- [x] **Step 5: Commit** `Provisioning: install az's azure-devops extension`.

### Task 5: Records, the pre-merge run and the PR

**Depends on:** Tasks 1-4

**Files:** `AGENTS.md` and `tests/AGENTS.md` only if a sentence is now false; the spec and this
plan.

- [x] **Step 1: Re-read** the root `AGENTS.md` sentence on the az extension directory and
  `tests/AGENTS.md`'s `xreview-guard-cli` line against the new behaviour; leave them when still
  true.
- [x] **Step 2: Records.** Set this plan's Status to completed and the spec's to `Implemented`,
  and commit: this is the head that is checked and reviewed.
- [x] **Step 3: Run** `./tests/run.sh --changed` on that head. Expected: every suite passes except
  `xreview-guard-cli`, `????` exit 2 with the new line (the grant is not applied here). Record
  totals as passed/total and quote each `needs: heavy` line. Preview the settings with `command
  chezmoi --source <checkout> cat ~/.claude/settings.json` through `jq
  '.sandbox.filesystem.allowRead'` only.
- [x] **Step 4: Reviews.** The whole-branch review (`sp-architect`), then Codex's pre-merge review
  of `origin/main...fix/xreview-guard-cli-az-sandbox`. A fix is a new commit, and steps 3 and 4
  run again on the new head.
- [x] **Step 5: Hand off.** Push the branch, run `merge-state` with `--boundary`, open the PR
  against `main` with `gh pr create --head fix/xreview-guard-cli-az-sandbox --base main`, ready
  for review, assigned to Michael, with the after-merge steps of the spec.

## After the final review

Task 2 was built differently from its steps. The `CREDENTIAL_BOUNDARY_AZURE_DIR` seam is gone: a
shell that still exported it would have cut a real measurement down to four keys. Section Z2 of
`claude-settings` runs the live suite against throwaway homes instead, as
`tests/credential-boundary-probe.test.sh` does, and the live suite is a `guard` subject of
`claude-settings`. Task 4 also pins the install's `</dev/null` in the provision suite's stdin
section.
