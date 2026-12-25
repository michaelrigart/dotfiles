# Codex never keeps an import of the Claude Code setup

**Status:** Approved

**Sign-off:** pending

**Size:** about 250 lines of non-test code: `modify_private_config.toml` 55, `codex-daemon` 105,
the allowlist data, its rendered copy and the run script 25, `.chezmoiremove` and `.chezmoiignore` 30, the
`dot_agents` rename 0, `AGENTS.md` and `README.md` 35. One increment.

**Provisioning:** none — `chezmoi apply` does all of it on a new machine as on an old one

## Summary

- On 2026-12-25 the ChatGPT desktop app's onboarding step "import from Claude Code" ran on one
  machine. It copied Claude Code's hooks, subagents, skills, plugins, sessions, memory and the `env`
  block of `~/.claude/settings.json` into Codex, and keeps re-importing every 12 hours.
- The reviewer reads untrusted content and must hold none of that: not the driver's skills and
  hooks, and least of all the forge tokens that `env` block carries.
- `chezmoi apply` turns the sync off, removes from `config.toml` what an import adds, and deletes
  the imported files.
- `codex-daemon check` fails while an import is present, and after the cleanup until the daemon
  has been restarted, so `xreview` refuses to review with a reviewer that holds any of it.
- Michael's choices: allowlists, not name lists (marketplaces, shell environment keys, the skills
  folder); `~/.codex/hooks.json` is chezmoi's to delete from now on; `agent-skills` stays.
- Not touched: imported sessions, the import row in Codex's state database, the app's own stored
  sync state.

## Mandate

- **Goal.** No machine's Codex imports the Claude Code setup again, `chezmoi apply` undoes an
  import that did happen, and a present import cannot stay unnoticed.
- **Done when.**
  1. Apply sets `[desktop] external-agent-import-sync-enabled = false` and removes
     `external-agent-import-sync-item-types` (`tests/codex-config.test.sh`).
  2. Apply removes every marketplace outside the allowlist, every plugin of such a marketplace,
     and every hook trust entry that is not an allowlisted plugin's (same suite).
  3. Apply removes `shell_environment_policy.inherit` and every `shell_environment_policy.set` key
     that is not on the allowlist of exact names (same suite, from a fixture with invented values,
     one of them an unlisted `NODE_REPL_` key).
  4. Apply removes `sandbox_mode` and every MCP server outside the allowlist, and keeps `node_repl` off when the app has rewritten its table without `enabled` (same
     suite).
  5. Apply removes `~/.codex/hooks.json`, `~/.codex/hooks/`, `~/.codex/agents/`, both
     `external_agent_import` memory folders, and every unmanaged entry of `~/.agents/skills`; the
     managed skills and the pinned `clarity` external stay (`command chezmoi --source <checkout>
     apply --dry-run` against a scratch destination, as a suite).
  6. `codex-daemon check` exits non-zero, naming each cause, while any sign of an import is present
     (the list under Detection, one row per sign alone), and exits as before when none is
     (`tests/codex-daemon.test.sh`).
  7. After an import, `check` fails until a full apply has recorded the cleanup and the daemon has
     started strictly later than that; apply, restart, check passes with no check in between
     (same suite, and the run script's own rows; equal seconds fail).
  8. The allowlists have one source, `.chezmoidata`; a row fails when its skill names differ from
     the managed skills and externals in the source tree.
  9. `./tests/run.sh --changed` passes on the final commit and the PR is open against `main`.
  10. After Michael's apply and restart on the affected machine, `codex-daemon check` passes there
     and the quarantine folder is untouched (one look, his).
- **May touch.** This repository only: `dot_codex/`, `dot_agents/`, `.chezmoidata/`,
  `.chezmoiremove`, `.chezmoiignore`, `dot_local/bin/executable_codex-daemon`,
  `dot_config/codex-daemon/`, `run_after_codex-import-cleaned.sh`, `tests/`, `docs/superpowers/`,
  `AGENTS.md`, `README.md`. The other machine is read, never changed. In the vault only this
  line's queue note and the after-merge item.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The app re-adds a marketplace of its own that is not on the allowlist (its cache holds
     `openai-curated-remote`): I add it to the allowlist only if both machines already carry it
     in their config; otherwise it is removed like any other.
  2. A reviewer wants the sessions, the import row or the app's sync state removed too: I decline;
     they are Codex's state, and the switch makes the sync state inert.
  3. The 16 canary rows that failed on the unaffected machine on 2026-12-25 turn out to share a
     cause with this change: I fix that cause here if it is inside `May touch`; otherwise the PR
     names it and it gets a queue item.

## What happened

Measured on 2026-12-25, Codex 0.180.0, ChatGPT.app 26.1218.51550.

- The app's onboarding checklist records the import step as completed on the affected machine. The
  import wrote one row in `external_agent_config_imports` (provider `claude-code`) and stored the
  provider in the app's own state.
- The app's sync loop runs every 12 hours. It needs that stored provider, a server-side gate, and
  `[desktop] external-agent-import-sync-enabled`, which defaults to `false` and was `true` there,
  with `external-agent-import-sync-item-types = "all"`. The config key is the one of the three that
  a managed file can hold.
- `external_agent_memory_import`, a stable Codex feature flag, is a different thing and stays as
  it is: without a provider and the switch, nothing calls it.
- What it wrote: `~/.codex/hooks.json` and `~/.codex/hooks/` (all six of Claude Code's hook events,
  commands pointing into `~/.claude`), `~/.codex/agents/` (five subagents), eight skills in
  `~/.agents/skills`, `extensions/external_agent_import` under both memory roots, 18 sessions, and
  in `config.toml`: two marketplaces with four plugins, 13 hook trust entries, and under
  `[shell_environment_policy]` an `inherit` key and eight `set` keys copied from Claude Code's
  `env`, among them `GH_TOKEN` and `GITLAB_TOKEN`.
- Codex's source at tag `rust-v0.180.0` (`codex-rs/external-agent-migration`) shows the config
  step writes exactly `sandbox_mode = "workspace-write"` (when Claude Code's sandbox is on),
  `shell_environment_policy.inherit = "core"` and one `set` key per `env` entry, with no filter on
  key names, and that a separate step copies Claude Code's MCP servers into `mcp_servers`. Every
  step only adds what is missing: a key pinned to a value is never overwritten, a deleted one is
  added again by the next import.
- Codex's own memory files predate the import and do not mention it: nothing was absorbed.
- The other machine has no import row, no provider and neither config key.

## Design

### The managed config (`dot_codex/modify_private_config.toml`)

The template already carries every key it does not name. It gains six rules, each an allowlist,
so that an import of something not seen yet is undone too. The lists live in
`.chezmoidata/codex.toml` (marketplaces, MCP servers, shell environment key names, skill names), which the
template reads directly and which `dot_config/codex-daemon/allowlist.json.tmpl` renders for
`check`: one source, two readers.

- **The switch.** Set `desktop.external-agent-import-sync-enabled` to `false`; delete
  `desktop.external-agent-import-sync-item-types`. Other `[desktop]` keys are the app's.
- **Marketplaces and plugins.** Keep the marketplaces `openai-bundled`, `openai-primary-runtime`
  and `agent-skills`; delete every other `marketplaces.<name>` and every `plugins."<id>@<name>"`
  whose marketplace is not one of the three. The existing `enabled = false` pins are unchanged.
- **Hook trust.** In `hooks.state`, keep only keys that begin with an allowlisted plugin id
  (`<id>@<marketplace>:`). A key that begins with a path is trust for a hooks file, and Codex runs
  none here.
- **Shell environment.** Delete `shell_environment_policy.inherit`; in
  `shell_environment_policy.set` keep only the exact key names on the allowlist. Today that is
  one, `NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S`, the only key the app had written on a machine
  without an import. A prefix would let an imported `NODE_REPL_…` key through. Delete a table left
  empty.

- **Sandbox mode.** Delete `sandbox_mode`. No machine set it before the import, `xreview` gives
  each review its own sandbox, and the import writes the wider `workspace-write`.
- **MCP servers.** Keep `node_repl`, `cua_repl` and `computer-use`, the three the app writes;
  delete every other `mcp_servers.<name>`. The existing rules that turn those three off are
  unchanged.

`node_repl` needs no new rule: the existing one disables it whenever its table exists. A row pins
the shape the app left on 2026-12-24 (the table rewritten without `enabled`).

### The files

- `.chezmoiremove` gains `.codex/hooks.json`, `.codex/hooks`, `.codex/agents`,
  `.codex/memories/extensions/external_agent_import` and
  `.codex/memories_v2/extensions/external_agent_import`. chezmoi skips removing an ignored
  target and a re-include cannot reach inside an ignored directory, so `.chezmoiignore` opens each
  path one level at a time, as it does for `themes`: `!.codex/memories/`, `.codex/memories/*`,
  `!.codex/memories/extensions/`, `.codex/memories/extensions/*`, then the leaf; the same for
  `memories_v2`; and a plain re-include for the three top-level paths. Everything else under
  those folders stays ignored. The note there that a later
  hooks file is not chezmoi's to delete is replaced: Codex runs no hooks and no subagents in this
  setup, so both are chezmoi's to delete.
- `dot_agents/skills` becomes `dot_agents/exact_skills`, and each managed skill folder under it
  `exact_` too: apply removes every entry of `~/.agents/skills` that is neither a managed skill
  nor the `clarity` external, and every file inside a managed skill that is not its own (tried in a
  scratch tree with chezmoi 2: the external stays, a stray folder goes).
- `~/.codex/external_agent_session_imports.json` is not removed: it is the app's ledger of
  imported sessions, and without it a sync that did run would import them all again.

### Detection (`codex-daemon check`)

After its process checks, `check` reads the Codex home and fails, one line per cause, when:

1. `hooks.json`, `hooks/` or `agents/` exists in it, or `extensions/external_agent_import` under
   either memory root;
2. `~/.agents/skills` holds an entry whose name is not on the allowlist (names only: see Risks);
3. `config.toml` has `desktop.external-agent-import-sync-enabled = true`;
4. `config.toml` names a marketplace, a plugin of a marketplace, or a hook trust entry outside the
   allowlist;
5. `shell_environment_policy.set` holds a key outside the allowlist, `inherit` is set,
   `sandbox_mode` is set, or an MCP server outside the allowlist is named;
6. `config.toml` or the allowlist file cannot be read;
7. the daemon is older than the cleanup (below).

Each line ends with the remedy: `chezmoi apply`, then `codex-daemon restart` when no review runs.
It prints key names, never a value. `xreview` already runs `check` before every dispatch and every
slice and refuses when it fails.

**The daemon is older than the cleanup.** Apply cleans the files, but a running daemon keeps the
environment it loaded. Codex records every import in `external_agent_config_imports`
(`state_5.sqlite`), which this change never edits. `check` only reads; the cleanup is recorded at
apply, by `run_after_codex-import-cleaned.sh`, in the stamp
`~/.local/state/codex-daemon/import-cleaned`, a time in whole seconds. One rule orders everything,
and every tie counts as not yet clean: the stamp covers an import row only when the row's time is
strictly earlier than the stamp's second, and the daemon is clean only when its start is strictly
later than the stamp. When a row is not covered, or there are rows and no stamp, the script notes
the time, runs the
same read-only detection as `check` (causes 1 to 6, one function in `codex-daemon`), and only if
that finds nothing writes the stamp with the time it noted before looking. An import that lands
during or after the look, the stamp's own second included, is therefore not covered by it. It
runs after the files are in place, on every full apply, and does nothing on a machine without an
import row. `check` then fails when:

- an import row is not covered by the stamp, or there is a row and no stamp (the import was never
  cleaned by a full apply: the remedy names `chezmoi apply`, not a partial one);
- the daemon's start (`startSeconds` in `daemon.pid`) is not strictly later than the stamp, so a
  start in the stamp's own second fails (the remedy names the restart);
- the database cannot be read, or a stamp exists and the daemon's start cannot be read.

A missing database or table means no import. So the documented order (apply, restart, check)
passes with no check in between, and a check before the restart fails.

**Reading.** The system Python is 3.9 and has no `tomllib`. `check` converts the config with
`chezmoi execute-template` (`fromToml | toJson`, an empty config and a throwaway state file, so
nothing of the live chezmoi setup is read or written) and inspects the JSON with `/usr/bin/python3 -I`, as
`xreview` does; the import row is read with `/usr/bin/sqlite3 -readonly`. All three are on the
script's pinned `PATH`.

## Rejected alternatives

- Name lists of what this import wrote.
- Detection only, with cleanup by hand.
- Detection in `xreview` instead of `codex-daemon check`.
- Deleting the import row, the imported sessions or the app's stored sync state.
- Turning `external_agent_memory_import` off.
- Uninstalling or blocking the desktop app.

## Risks

- **A plugin Michael installs on purpose** from another marketplace is removed at the next apply
  and blocks reviews until then. That is the intent; adding it means adding its marketplace to
  both allowlists in one commit.
- **The running daemon keeps what it loaded.** `check` fails until the restart (Detection), which
  is Michael's step; until then no review starts on that machine.
- **The app writes the switch back.** Then `check` fails within one dispatch and names it; the
  next apply turns it off again. If that recurs, the app's own setting is the place to turn it
  off, which the After merge list already asks for once.
- **An import under a managed skill's name** is not detected between applies: `check` compares
  names, not contents. The importer left the three same-named skills alone on 2026-12-25 (their
  dates did not change), and the next apply restores a managed skill's files whatever happened.
  Hashing the pinned external's files at check time is the cost of closing it; not taken.
- **`exact_` deletes a skill placed by hand** in `~/.agents/skills`. None exists on either machine
  today beyond the imported eight.

## Tests

- `tests/codex-config.test.sh`: one fixture shaped like the imported config (invented values) for
  all six rules, and rows that the three kept marketplaces, their plugins, an allowlisted plugin's
  hook trust, the allowlisted environment key and the other `[desktop]` keys survive.
- `tests/codex-daemon.test.sh`: one row per detection cause alone (each path, an unlisted skill,
  each config sign), a clean home, an import row without a stamp, a row in the stamp's own second, a stamp in the daemon's own
  second, apply then restart then check, an unreadable database, no
  value from `shell_environment_policy.set` in the output, the reader resolved through the pinned
  `PATH`, and the skill-names row.
- The run script: writes the stamp only for a row newer than it, nothing without a row, nothing
  while any cause 1 to 6 is present, and a row that lands after its look, in the stamp's own
  second too, stays uncovered.
- A removal suite: a scratch destination holding each imported path and a hand-made skill folder,
  and an extra file inside a managed skill, rendered with `apply --dry-run`; it asserts what is
  removed and that `clarity` and the managed skills' own files are not.
- Each row passes the revert check.

## After merge

Michael's, in this order, on the affected machine unless said otherwise:

1. `chezmoi apply` on both machines.
2. In the desktop app's settings, turn off keeping imports in sync (the managed config already
   holds it off; this stops the app from writing it back).
3. `codex-daemon restart`, when no review is active.
4. `codex-daemon check`, which must pass.
5. Decide whether to rotate the two forge tokens: they were in every Codex shell's environment
   there from the import until step 3.
6. The quarantine folder under `~/.local/state` stays until he removes it himself.
