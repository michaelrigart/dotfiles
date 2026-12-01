# Dotfiles (chezmoi)

macOS dotfiles managed with chezmoi: XDG layout, secrets rendered from 1Password at apply time,
one-line provisioning. **This repo is public.** Human docs: `README.md`. Canonical agent context for
every agent: Claude Code and Codex both load it natively.

## Rules

- **Never commit a secret.** Every secret is a template —
  `{{ onepasswordRead "op://Private/Item/field" }}` (SSH keys: `…?ssh-format=openssh`). SSH keys
  live in `private_dot_ssh/`, tokens in `dot_config/bundler/private_config.tmpl` and
  `dot_config/private_ha-mcp/private_env{,-remote}.tmpl`. Before committing there:
  `git diff --cached`, and `grep -L onepassword private_dot_ssh/private_*.tmpl` must print nothing.
  Two exceptions: the forge tokens, read at apply by `dot_claude/modify_private_settings.json`, live
  only in the deployed `~/.claude/settings.json` (preview it through
  `jq 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN)'`, never whole, and filter any `apply --dry-run` diff of it, which can show the tokens); and the setup
  items, read by `provision.sh`'s preflight with `op`, passed on stdin or to Vorta in
  `~/.vorta-init.json` (600) until its import (spec 2026-11-25-script-provisioning-rows §1).
- `.chezmoiignore` is an **allowlist** for `~/.claude`, `~/.codex`, `~/.config/herdr-app` and
  Alfred: ignore the directory contents, then re-include one file at a time, one level at a time — a
  re-include cannot reach inside an ignored directory. A new managed file under those trees needs
  its own `!` entry, or `chezmoi add` silently drops it.
- `README.md`, `AGENTS.md`, `CLAUDE.md`, `docs/`, `tests/`, `.scripts/` are ignored, never in `$HOME`.
- Edit the source in a `wt` checkout (never in the main one); it deploys once merged, when Michael
  runs `chezmoi apply`. Never hand-edit a deployed file. Agents preview with `command chezmoi cat
  <target>` and `command chezmoi apply --dry-run --verbose`: sandboxed, so running the working
  tree's scripts is safe. In a `wt` sibling a bare `command chezmoi` renders the main checkout, so
  preview with `command chezmoi --source <checkout> cat <target>` and `command chezmoi --source
  <checkout> apply --dry-run --verbose`. The zsh wrapper reaches agent shells too (Claude Code's
  shell snapshot omits every function whose name starts with a single `_`, so each public function
  in `~/.config/zsh/functions` that uses a helper reloads the file when it is missing): off main it
  refuses previews, and on main its clone into `~/.cache` hits a sandbox denial. Data variables
  (`.name`, `.email`, `.is_arm`) come from `.chezmoi.toml.tmpl`, which `chezmoi apply --init`
  re-renders — not plain `apply`; `.known_hostnames` comes from `.chezmoidata/machines.toml`.
- chezmoi manages only Michael's files in `~/.config/herdr-app` (the allowlist). `settings.json` is
  a `create_` seed (the app writes it): `add --create` brings a live change back; plain `add` (file
  or tree) makes it fully managed, `re-add` skips it. `mods/michael-spaces` and `mods/michael-menu`
  come from `bin/respaces`, never added. Edit `.json.tmpl` files in the source (`add` asks to drop
  the template). Suites: `tests/herdr-app*.test.sh`; `patch-mod` checks skip without the app, fail
  after an update moves a patched line.
- The `chezmoi` wrapper (`dot_config/zsh/functions`): Michael's `apply`, `update` and previews
  (`diff`, `status`, `cat`, …) deploy or render a fresh clone of origin's main, and only from a
  clean main equal to it. `--dirty-ok` is for a deliberate local change. Every `init` is refused;
  use `chezmoi apply --init`.
- The global agent instructions are tracked fragments in `.chezmoitemplates/agents/`. `global.md`
  (shared, tool-agnostic) renders into all three targets (`~/.config/agents/GLOBAL.md`,
  `~/.codex/AGENTS.md`, `~/.claude/CLAUDE.md`); `claude-code.md` (Claude Code only, opening with `##
  Claude Code only`) is appended to `~/.claude/CLAUDE.md` alone; `codex.md` (Codex only, opening
  with `## Codex only`) is appended to `~/.codex/AGENTS.md` alone. Edit a fragment; it deploys once
  merged, when Michael runs `chezmoi apply`. This repo is public: nothing private goes in them.
  `global.md` stays within 150 lines, `claude-code.md` within 50 and `codex.md` within 30;
  `tests/agent-instructions.test.sh` pins all three, and the renders.
- The main checkout `~/.local/share/chezmoi` stays on a clean `main`: never switched, never edited
  in place, because Michael applies from it and the wrapper needs a clean `main`. Every branch is a
  `wt` checkout at `~/.local/share/chezmoi-<branch>`, run by its own session with its own Codex
  pane. The sandbox grants a sibling's writes only to its own session's shell, so another session
  (the driver in the main checkout) writes there only with its Edit/Write tools and git commands
  that touch only the repository (`add`, `commit`). Check `git branch --show-current` before each
  commit, since a session can sit in the wrong checkout.
- A line ends with its branch pushed and a pull request against `main`, or against the lower
  increment when it is stacked, opened with `gh pr create` after the pre-merge review, ready for
  review and assigned to Michael. No agent merges it or pushes `main`: Michael merges from his own
  terminal, pinned to the head's full 40-character id (GitHub refuses a short one): `gh pr merge
  <number> --merge --admin --match-head-commit <sha>`, then `git -C ~/.local/share/chezmoi pull
  --ff-only`, then `chezmoi apply`.
- `.scripts/` are ad-hoc helpers (`provision.sh`, `configure.sh`, `reconcile-agents.sh`,
  `machine-check.sh`, `load-launchagents.sh`, `preflight-ssh-agent.sh`); outside provisioning,
  Michael runs them with `dotfiles-run <name>`, from a fresh clone of origin's main. Those that
  change settings need interaction, so are not `run_once_` scripts, except one: the loader runs at
  apply when a `be.netronix.*` plist changes (`run_onchange_after_load-launchagents.sh`).
  **Lasting machine setup reaches provisioning in the same change:** a `provision.sh` or
  `configure.sh` step where a script can do it, always a row in `machine-checklist.tsv` with a
  verify where one exists. A spec with after-merge steps carries a `**Provisioning:**` line (row
  ids, or `none — <reason>`); after-merge commands are for machines already set up;
  `tests/provisioning.test.sh` holds it. `install-claude-managed-settings.sh` installs the Claude
  Code mods lock into `/Library/Application Support/ClaudeCode/` and refuses a `managed-settings.d`
  beside it; only `configure.sh` runs it, never `chezmoi apply`; running it for real (sudo,
  `--replace`) is Michael's: agents use its suite and `tests/provision.test.sh`.
  `forge-protection.sh check` is read-only, its output (repository names) never committed; agents
  run only its mocked suite. Scripts are mode `755` (not the 644 policy file or an imported module).
- The global pre-push hook and its secret scan live in `dot_config/git/hooks/` and deploy to
  `~/.config/git/hooks` (`core.hooksPath`, which replaces each repository's `.git/hooks`; the hook
  runs the repository's own one after its scan). Edit the source; never the deployed copy.
- `tests/` holds every test suite, one `<subject>.test.sh` per script, mode `755`; the shebang is
  load-bearing (see Testing).
- `layout.sh`, `tab-goto.sh` and `phase.sh` thread `--session` into every herdr call and never call
  `command herdr` bare: inside a Herdr pane `HERDR_SOCKET_PATH` outranks `HERDR_SESSION`, so a bare
  call targets the pane's own session. `layout.sh` starts a server whenever `HERDR_SESSION` is set,
  even inside a pane. History: `tests/AGENTS.md`.
- Third-party skills are pinned archive externals in `.chezmoiexternal.toml`, each with a `symlink_`
  in `dot_claude/skills/` and a `.chezmoiignore` re-include. `.scripts/skill-updates.sh`, run weekly
  by the `skill-updates` workflow, reports new releases as `skill-update` issues. Closing one
  without a bump declines that release; it is never filed again. To bump one, follow the procedure
  at the top of `.chezmoiexternal.toml`.
- Permissions: `~/.ssh` 700, private keys 600, public keys 644, sensitive configs 600.
- Brewfile: only tools actually in use. Edit `dot_config/homebrew/Brewfile.tmpl` in a `wt` checkout;
  once merged, Michael runs `chezmoi apply` and `brew bundle install --file ~/.config/homebrew/Brewfile`.
- `~/.claude/projects/.stignore` is Syncthing's scope for Claude memory, and `codex-memory-share` is
  the only writer into `~/.codex/memories` besides Codex (spec 2026-11-15-hercules-agent-machine).
- `~/.local/bin/codex` is a launcher that shadows Homebrew's `codex`, because `zshenv` puts
  `~/.local/bin` in front of Homebrew after `brew shellenv` (which prepends); `tests/zshenv.test.sh`
  pins the order. Interactive starts attach to the launchd-started daemon or refuse (`--no-daemon`
  is the escape). Anything needing the real binary uses `codex-daemon real-bin`, never `command -v
  codex`. The daemon would update itself outside Homebrew, so it is pinned to the CLI's package with
  `codex app-server daemon update --from-cli`; Michael re-runs that after every `brew upgrade
  codex`, when no review is active, then runs the `live-codex-daemon` canary.
- `weekly-research` (spec 2026-11-21-weekly-research): its LaunchAgent loads at Michael's apply on
  `research_host`; running the job for real is his, never an agent's.
- `~/.config/code/config.json` (`{"default_machine": "<m>", "projects": {"<Org>/<repo>": "<m>"}}`)
  says which machine each project under `~/Code` lives on. chezmoi renders it from the 1Password
  note `Project homes`; edit it with `op-edit ~/.config/code/config.json`, never by hand. On another
  machine `wt`, `dev` and the app's picker hand over to the home with `hc exec`, and refuse naming
  it, never falling back, when it is unreachable. The dotfiles have no home. Fixtures use `Org/repo`
  and `otherbox`, never a real project.

## Layout

```
.chezmoi.toml.tmpl        # chezmoi's own config; must stay at the source root
.chezmoiignore            # what never reaches $HOME (see Rules)
.chezmoiexternal.toml     # pinned third-party skills (archive externals)
.chezmoitemplates/agents/ # the agent instruction fragments: global.md, claude-code.md, codex.md (never deployed)
.scripts/                 # provisioning helpers (ignored)
tests/                    # test suites, `./tests/run.sh` runs them; tests/AGENTS.md (ignored)
dot_config/               # → ~/.config (git, homebrew/Brewfile, mise, zsh, agents, …)
dot_claude/  dot_codex/   # agent harness config: settings/config templates, hooks, guards, agents, skills
private_dot_ssh/          # SSH key templates (1Password)
Library/…/Alfred/         # only the Relay snippet collection
docs/superpowers/         # design records (tracked, ignored by chezmoi)
.github/workflows/        # CI: the weekly skill-update check (ignored)
```

## Testing

**Checks:** strong — ./tests/run.sh --changed; CI required to merge: no

```bash
./tests/run.sh                 # every suite with no special requirement
./tests/run.sh --all           # those too, heavy ones included (at least 15 min) — read each `needs:` tag before believing it
./tests/run.sh --changed       # default suites plus each heavy suite whose subject changed against main; the pre-merge run
./tests/run.sh --changed=<ref> # the same against another base
./tests/run.sh forge worktree  # only suites whose name contains one of these
```

Suites run in parallel (`RUN_JOBS`, default: half the online CPUs, at least 2; an explicit
`RUN_JOBS=1` is honoured and restores sequential order). Output is buffered and printed in name order, so the verdicts are
the same either way; a load-sensitive suite's assertion count can differ (`xreview-packet`
F7 slices a 20,000-file case into 8 or 9). A suite that cannot share the machine carries a
`# test-serial` line and runs alone after the parallel ones (no suite carries it today), and so does
every suite gated on a condition other than `heavy` (a live herdr, a pty, the real daemon).
A `# test-slow` line (optionally followed by a comment) moves a parallel-phase suite (a `heavy` one too, when selected) ahead of the unmarked ones, the marked ones longest first by the first integer in that comment (none counts as 0), ties by name; it orders dispatch only, and serial suites and suites gated on anything but `heavy` are unaffected.
The runner gives its suites the first `jq` on `PATH` that is not a mise shim (about 6 ms a call, against
about 90 ms through the shim), and exits 2 before any suite when there is none or it is older than 1.8.1.

**The runner locks itself:** one per machine (`lockf` on `/tmp/claude-$(id -u)/tests-run.lock`,
`RUN_SH_LOCK` overrides the path). A runner that has to wait prints on stderr who holds the lock
(arguments, checkout, minutes held), again each minute, and once it has the lock how long it waited
(`run.sh: waited 9 min for the test-run lock`). `RUN_SH_LOCK_WAIT=<seconds>` bounds the wait (`0`
does not wait): past it the runner prints `giving up`, runs no suite, prints no totals and exits 75;
a value that is not a non-negative integer exits 2. A nested runner sees `RUN_SH_LOCKED=1` and does
not lock again. Never wrap it in `lockf` yourself.

**Execute suites, never prefix an interpreter.** Every suite carries a correct shebang (most bash;
`chezmoi-wrapper`, `dev`, `dev-integrations`, `dev-topology`, `herdr-app`, `herdr-app-xreview`,
`op-edit`, `wt-functions` and `xreview-app-pane` are zsh). `./tests/x.test.sh` is always right; `bash tests/x.test.sh`
on a zsh suite reports bogus syntax errors that read exactly like a regression.

Suites needing conditions `run.sh` cannot create carry a `# test-requires:` line and are skipped by
default (a `heavy` tag gives only the suite's timing; what the suite loads is in the subject map
alone). A substring filter to `./tests/run.sh` keeps that gate; only an exact suite name lifts it
(so `./tests/run.sh reconcile-agents` runs the suite, while `./tests/run.sh reconcile` does not;
`./tests/run.sh xreview` is the exact name, so it lifts the gate and also selects every `xreview-*`
suite, which run beside it at no extra wall time):

| Suite | Needs | Why |
|---|---|---|
| `xreview`, `git-forge-guard`, `wt-functions`, `test-audit` | `heavy`: 508 s, 142 s, 149 s, 103 s | skipped by default for their length. Before every pre-merge review run `./tests/run.sh --changed`: it runs each one whose subject (its file in `tests/subjects/`, its own file, `tests/run.sh`) changed against main, committed or not, and runs it whenever it cannot tell. An exact name or `--all` runs one regardless. After a tool upgrade that could reach them (`brew upgrade`), run all four by name, since no diff shows that: `./tests/run.sh xreview git-forge-guard wt-functions test-audit` |
| `reconcile-agents` | unsandboxed | writes temp dirs and an XDG config dir; sandboxed, mktemp is denied and it exits 2 |
| `ssh-credential-inventory` | unsandboxed | the `Read(~/.ssh/**)` deny blocks enumeration; it then exits 2 (INCONCLUSIVE) rather than green |
| `zshrc` | unsandboxed | drives a real zsh on a pseudo-terminal (Alt-k and SIGURG), and the sandbox has no pty devices; it then exits 2 (INCONCLUSIVE) |
| `dev-topology` | unsandboxed + live `herdr` | drives the real binary, whose socket the sandbox denies |
| `dev-integrations` | live `herdr` + **interactive** | stops midway for an operator to attach the session and start both agents; it exits 2 with no TTY rather than half-running |
| `live-codex-daemon` | unsandboxed + live `herdr` + clean daemon | drives the real Codex daemon and a scratch tab; the canary for Codex protocol changes. Run from inside a herdr pane after `chezmoi apply` |
| `live-deny-modes` | unsandboxed + model | spends model calls (four modes and a control, each capped by `--max-budget-usd`), and `claude` writes session state under `~/.claude`, which the sandbox denies. Run after each Claude Code upgrade |
| `live-rm-denies` | unsandboxed + model | spends haiku calls (about 24 runs when no retry is needed, each capped by `--max-budget-usd`; a run the model did not send faithfully is retried once) against throwaway copies of the rm deny roots under `~/.cache`, and `claude` writes session state under `~/.claude`, which the sandbox denies. Run after each Claude Code upgrade |
| `live-weekly-research` | unsandboxed + model | spends a few cents of model calls on the weekly research job's `sandbox-exec` profile and network proxy, and a `sandbox-exec` cannot start inside the sandbox; `claude` also writes session state under `~/.claude`, which the sandbox denies. Run after each Claude Code upgrade |
| `live-agent-auth`, `live-agent-signing`, `live-credential-boundary`, `live-write-boundary` | **fresh session after `chezmoi apply`, and SANDBOXED** | they measure the sandbox |

A new or moved file a suite loads gets its map row in the same commit, in that suite's
`tests/subjects/<suite>.tsv`; for a file a heavy suite names, `run`'s drift check fails until it
does. Under `--changed` a skipped heavy suite reads `needs: heavy (no subject changed since
<sha>)`, and one that runs carries `[needs: heavy; changed: …]` or the reason the runner could not
tell; quote those lines in the pre-merge report.

`git-pre-push-hook` needs `gitleaks` and runs sandboxed; its rows are dry-run pushes through a real
git, so none publishes anything. `forge-protection` stubs `gh`, `glab` and `az` on `PATH` and takes
about two minutes (it is not tagged heavy).

`live-write-boundary` also probes a dotfiles `wt` sibling. That probe measures only from a session
started in one (`~/.local/share/chezmoi-<branch>`); from anywhere else it reads FAIL (exit 2) with
an `INCONCLUSIVE: sibling:` line and no `failed_keys`.

**Never run `live-agent-auth`, `live-agent-signing`, `live-credential-boundary` or
`live-write-boundary` with the sandbox disabled.** They measure the sandbox, so disabling it inverts
the result: `live-credential-boundary.test.sh` then reports every private key readable and exits 12
or more. That is the suite working, not a regression.

**Control for sandbox mode before calling anything a regression:** compare only runs made in the
same mode.

**Never invoke suites with brace expansion.** `bash tests/live-{a,b}.test.sh` expands to `bash a b`
— only the first runs, and the skipped suite prints nothing, so the run looks like a clean pass. Use
`run.sh`, or a loop over a glob. (`live-agent-auth.test.sh` is the one that genuinely takes an
argument — the repo path; `git-forge-guard.test.sh` optionally takes a guard path, defaulting to the
source copy so it tests what will be deployed rather than what currently is.)

**Report totals as passed/total, never "N green".** `run.sh` prints `passed/total` per suite, judges
each on its **exit status**, and cross-checks that against the counted assertions: a suite that dies
partway is reported `INCONSISTENT` instead of folded into a total.

While chezmoi's external cache is cold (after adding or bumping an external, before the warm-up),
`codex-config`, `claude-settings`, `live-feedback-skill` and `git-pre-push-hook` exit 2 with an
`INCONCLUSIVE:` line and the warm-up command, and `run.sh` shows it under their `????` row. That is
not a regression. `xreview-guard-cli` does the same after a glab, gh or az upgrade changes the
commands, or the `api` flags, the pre-merge gate was measured against: it exits 2 with an
`INCONCLUSIVE:` line naming what was added or removed. It also exits 2 when a CLI, or the az
extension directory, is missing. That is not a regression either.

**Reading a run.** A `????` row is not a verdict: the suite asserted nothing, or its exit status
contradicts its assertions (`INCONSISTENT`). Read the exit status the row prints and the line
`run.sh` shows under it. On a `????` row, exit 2 is the suite's own guard (a missing subject, an
`INCONCLUSIVE:` condition), never 1: 1 means an assertion failed. A kv suite (the `KEY=VALUE` status
of `live-agent-auth`, `live-agent-signing`, `live-credential-boundary` and `live-write-boundary`)
encodes failures in its values and exits with the count, so it is judged on exit status alone. A kv
suite that fails a probe closes with one `failed_keys=<key>,<key>` line; `run.sh` shows that line
and any `INCONCLUSIVE:` lines under the FAIL row, never a `KEY=VALUE` line, so no value is echoed.

**Before adding or changing a suite, a fixture or the runner, read `tests/AGENTS.md`:** it holds the
suite conventions and the suite-specific gotchas. Claude Code loads it when it reads a file under
`tests/`; a subagent and Codex read it by hand.

## Troubleshooting

- "1Password CLI couldn't connect": the app must be running with Settings → Developer → CLI
  integration on; then `eval $(op signin)`.
- Script permissions wrong: `chmod 755 .scripts/*.sh && git add --chmod=+x .scripts/*.sh`.
