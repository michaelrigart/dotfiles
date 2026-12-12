# xreview-guard-cli gives a verdict in the sandbox

**Status:** Implemented (the pull request of branch `fix/xreview-guard-cli-az-sandbox`)

**Sign-off:** Michael, 2026-12-12, in the line's own pane: "I follow your recommendations", to
this spec as presented at `74e2032`, after the spec review approved it in its third round
(`xr-1797110639-f1d4dcc1`).

**Size:** about 20 lines of non-test code: `dot_claude/modify_private_settings.json` 4,
`.scripts/provision.sh` 12, `.scripts/machine-checklist.tsv` one row, the suite's message 3. One
increment. Safety boundary: a sandbox read grant inside a hidden credential store.

**Provisioning:** `azure-devops-extension`

## Summary

`xreview-guard-cli` reads `????` (exit 2, no assertion) in every sandboxed `./tests/run.sh
--changed`, because the sandbox hides `~/.azure` and the azure-devops extension lives in
`~/.azure/cliextensions`. Measured on 2026-12-12: with that folder readable the suite passes 7/7
sandboxed, and the denied host `azcliprod.blob.core.windows.net` does not matter.

You sign one sandbox change: `~/.azure/cliextensions` joins `sandbox.filesystem.allowRead`, beside
the `~/.ssh/config` entries. It holds extension code only; every login file in `~/.azure` stays
hidden, and two suites pin that. Provisioning also installs the extension, which no step does
today. The grant works only after your `chezmoi apply`, in sessions started after it.

## Mandate

- **Goal.** `xreview-guard-cli` gives a real verdict in a sandboxed `./tests/run.sh --changed`,
  with az still compared against the pin there, and no login file under `~/.azure` becomes
  readable in the sandbox.
- **Done when.**
  1. The rendered settings hold `~/.azure/cliextensions` in `sandbox.filesystem.allowRead`, and
     `claude-settings` pins that it is the only `~/.azure` entry and the only entry that is not SSH
     metadata or a public key.
  2. `live-credential-boundary` reports `AZURE_DIR=DENIED`, `AZURE_LOGIN` and `AZURE_DEVOPS` not
     `READABLE`, and `AZURE_EXTENSIONS` not `DENIED`; a readable login file, credential store or
     directory listing, or a denied extension folder, is a failure. On a machine that has the
     extension, as both do, the after-merge run requires `AZURE_EXTENSIONS=READABLE`.
  3. When az lists no names and the extension directory cannot be read, the suite's
     `INCONCLUSIVE:` line names that directory and the two causes (a session older than the apply,
     or the extension not installed).
  4. The suite's header and `PIN_VERSIONS` state what was measured: glab 1.138.0, gh 2.107.0, az
     2.94.1 with azure-devops 1.0.8. No pinned name changes.
  5. `provision.sh` installs the azure-devops extension when it is missing, and the checklist row
     `azure-devops-extension` verifies it.
  6. `./tests/run.sh --changed` passes apart from the `xreview-guard-cli` row, which this session
     cannot turn green (After merge); Codex's pre-merge review approves; a PR is open against
     `main`, assigned to Michael, with its merge state declared with `--boundary`.
- **May touch.** This repository only: `dot_claude/modify_private_settings.json`,
  `tests/xreview-guard-cli.test.sh`, `tests/claude-settings.test.sh`,
  `tests/live-credential-boundary.test.sh`, `.scripts/provision.sh`,
  `.scripts/machine-checklist.tsv`, `tests/provision.test.sh`, `tests/provisioning.test.sh`,
  `tests/subjects/`, `tests/fixtures/`, `AGENTS.md`, `tests/AGENTS.md`, `docs/superpowers/`. Not
  `dot_claude/xreview-guard.py`, the forge guard, any other sandbox or permission entry, or
  anything under `~/.azure`.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A review asks for another grant, wider or narrower, or for any other file of `~/.azure`: I
     refuse it. The folder is the minimum (Design, The grant) and anything else would change this
     mandate.
  2. `AGENTS.md` wording: its sentence on the az extension directory stays true, so I leave it
     unless a review shows it misleads; any edit stays inside the pinned size.
  3. A check that needs the applied settings (done-when 2 live, the suite at 7/7) cannot run in
     this session: I list it under After merge and do not claim it.

## Design

### The grant

`sandbox.filesystem.allowRead` gains `"~/.azure/cliextensions"`, with a comment naming this spec
and what the folder holds. Claude Code's credential preset denies `/Users/<user>/.azure` whole;
`allowRead` opens a path inside a denied one, as it does for `~/.ssh/config` today (the running
sandbox lists those under `allowWithinDeny`). Nothing else changes: no write grant, no network
host, no change to the credentials list.

The folder is the narrowest grant that works. az finds its extensions with
`os.listdir(EXTENSIONS_DIR)` (`azure/cli/core/extension/__init__.py`, line 189 in az 2.94.1), so a
grant on the `azure-devops` subfolder alone leaves the listing denied and `az repos` unknown.

What becomes readable: the azure-devops extension's Python package (20 MB, installed 2026-10-01).
az writes its token cache, profile and session files to the top of `~/.azure`, never under
`cliextensions`. The folder stays unwritable in the sandbox, so a sandboxed command cannot plant
code there for an unsandboxed az to load.

### The suite

`tests/xreview-guard-cli.test.sh` keeps its logic. Three edits:

- the header says the suite runs sandboxed because of the grant, and needs a session started after
  the apply;
- `PIN_VERSIONS` records the versions measured on 2026-12-12; the names are equal, so there is
  nothing to weigh in the gate;
- when the az group lists no names and `$AZURE_EXTENSION_DIR` cannot be listed, the note reads
  `az repos pr: the az extension directory <dir> is not readable (a session started before the
  sandbox grant was applied, or the azure-devops extension is not installed)`. Exit 2 as before.

### The pins

`tests/claude-settings.test.sh`: `EXP_ALLOW_READ` gains the entry; the "no private key path"
assertion allows exactly that string beside the SSH ones; a new assertion says the entries
starting with `~/.azure` equal `["~/.azure/cliextensions"]`.

`tests/live-credential-boundary.test.sh` (kv, sandboxed, fresh session) gains four keys, built
like its tagteam probes, reading at most one byte and printing no content:

| Key | Probe | Fails when |
|---|---|---|
| `AZURE_DIR` | `ls -A ~/.azure` | it lists (`READABLE`) |
| `AZURE_LOGIN` | one byte of `msal_token_cache.json`, `msal_http_cache.bin`, `azureProfile.json`, `service_principal_entries.json`, `config`, `clouds.config` | any is `READABLE` |
| `AZURE_DEVOPS` | the extension's own store, `~/.azure/azuredevops`: one byte of `organization_list` and `config` (the names in its `_credentials.py` and `config.py`), read whether or not the folder lists, then `probe_dir` for any other file | any is `READABLE` |
| `AZURE_EXTENSIONS` | `ls -A ~/.azure/cliextensions` | `DENIED`; `ABSENT` (no such folder) is not a failure |

A missing `~/.azure` reads `ABSENT` for all four and fails nothing.

### Provisioning

`provision.sh` gets a step after the Brewfile: when `az` is on `PATH` and
`~/.azure/cliextensions/azure-devops` is missing, run `az extension add --name azure-devops --yes
</dev/null`, warning on failure with that command. Row `azure-devops-extension` (all, script):
verify `[ -d "$HOME/.azure/cliextensions/azure-devops" ]`. Both machines already have it, so no
after-merge command for them.

## Rejected

- **The extension outside `~/.azure`** (`AZURE_EXTENSION_DIR` at an XDG path in `zshenv`): no
  sandbox change, but a manual move on both machines, and every shell that does not read `zshenv`
  loses `az repos`.
- **Only the az group unsandboxed:** the gate gets weaker. az drift would go unseen in every
  agent's pre-merge run, and the runner would need a split verdict.
- **A copy the suite reads:** something has to make and refresh the copy outside the sandbox; a
  stale copy passes while the installed az has drifted.

## Risks

- **The grant does not open a folder inside a preset-denied one** (the `~/.ssh` precedents are
  files). Caught by `live-credential-boundary`'s `AZURE_EXTENSIONS` key and the suite after the
  apply; reversing is removing one line.
- **The grant opens more than the folder.** Caught by `AZURE_DIR`, `AZURE_LOGIN` and
  `AZURE_DEVOPS`.
- **A second extension is installed later.** Its code becomes readable too, since az needs the
  folder listed; code is not a login.
- **A later extension stores a secret under `cliextensions`.** None does today; the comment in the
  settings says to check before adding an extension.

## Tests

- `./tests/run.sh claude-settings provision provisioning` for the pins, the step and the row; each
  new assertion passes the revert check.
- The suite's new message: run it sandboxed in this session (the directory is hidden here) and
  read the line; with `AZURE_EXTENSION_DIR` at the scratchpad copy it passes 7/7.
- `./tests/run.sh --changed` on the final commit.

## After merge

1. Michael: `chezmoi apply`, then start a fresh session.
2. That session, sandboxed, with `AZURE_EXTENSION_DIR` unset (`env -u AZURE_EXTENSION_DIR`), so
   the suite reads the installed folder and no copy: `./tests/run.sh --changed`, whose
   `xreview-guard-cli` row must read 7/7, and `./tests/live-credential-boundary.test.sh` (exit 0,
   `AZURE_EXTENSIONS=READABLE`, the other three Azure keys as in done-when 2).
