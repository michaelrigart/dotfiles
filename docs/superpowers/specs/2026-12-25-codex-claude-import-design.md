# Codex never keeps an import of the Claude Code setup

**Status:** Approved

**Sign-off:** pending

**Size:** about 170 lines of non-test code: `modify_private_config.toml` 45, `codex-daemon` 60
(an embedded Python reader of the config, as `xreview-rpc` reads JSON), `.chezmoiremove` and
`.chezmoiignore` 25, the `dot_agents` rename 0, `AGENTS.md` and `README.md` 40. One increment.

**Provisioning:** none — `chezmoi apply` does all of it on a new machine as on an old one

## Summary

- On 2026-12-25 the ChatGPT desktop app's onboarding step "import from Claude Code" ran on one
  machine. It copied Claude Code's hooks, subagents, skills, plugins, sessions, memory and the `env`
  block of `~/.claude/settings.json` into Codex, and keeps re-importing every 12 hours.
- The reviewer reads untrusted content and must hold none of that: not the driver's skills and
  hooks, and least of all the forge tokens that `env` block carries.
- `chezmoi apply` turns the sync off, removes from `config.toml` what an import adds, and deletes
  the imported files.
- `codex-daemon check` fails while an import is present, so `xreview` refuses to review until the
  next apply.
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
     that does not start with `NODE_REPL_` (same suite, from a fixture with invented values).
  4. Apply keeps `node_repl` off when the app has rewritten its table without `enabled` (same
     suite).
  5. Apply removes `~/.codex/hooks.json`, `~/.codex/hooks/`, `~/.codex/agents/`, both
     `external_agent_import` memory folders, and every unmanaged entry of `~/.agents/skills`; the
     managed skills and the pinned `clarity` external stay (`command chezmoi --source <checkout>
     apply --dry-run` against a scratch destination, as a suite).
  6. `codex-daemon check` exits non-zero, naming each cause, while any sign of an import is present
     (the list under Detection), and exits as before when none is (`tests/codex-daemon.test.sh`).
  7. The allowlists in the template and in `codex-daemon` are pinned equal by a suite row.
  8. `./tests/run.sh --changed` passes on the final commit and the PR is open against `main`.
  9. After Michael's apply on the affected machine, `codex-daemon check` passes there and the
     quarantine folder is untouched (one look, his).
- **May touch.** This repository only: `dot_codex/`, `dot_agents/`, `.chezmoiremove`,
  `.chezmoiignore`, `dot_local/bin/executable_codex-daemon`, `tests/`, `docs/superpowers/`,
  `AGENTS.md`, `README.md`. The other machine is read, never changed. In the vault only this
  line's queue note and the after-merge item.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. `sandbox_mode = "workspace-write"` is in the affected machine's config and not in the other
     one's. I remove it at apply only if Codex's source shows the import writes it; otherwise it
     stays and the PR names it.
  2. chezmoi cannot keep an external inside an exact directory: I fall back to tombstones for the
     eight imported skill names, and `check` lists any other unmanaged skill.
  3. The app re-adds a marketplace of its own that is not on the allowlist (its cache holds
     `openai-curated-remote`): I add it to the allowlist only if both machines already carry it
     in their config; otherwise it is removed like any other.
  4. A reviewer wants the sessions, the import row or the app's sync state removed too: I decline;
     they are Codex's state, and the switch makes the sync state inert.
  5. The 16 canary rows that failed on the unaffected machine on 2026-12-25 turn out to share a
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
- Codex's own memory files predate the import and do not mention it: nothing was absorbed.
- The other machine has no import row, no provider and neither config key.

## Design

### The managed config (`dot_codex/modify_private_config.toml`)

The template already carries every key it does not name. It gains four rules, each an allowlist,
so that an import of something not seen yet is undone too:

- **The switch.** Set `desktop.external-agent-import-sync-enabled` to `false`; delete
  `desktop.external-agent-import-sync-item-types`. Other `[desktop]` keys are the app's.
- **Marketplaces and plugins.** Keep the marketplaces `openai-bundled`, `openai-primary-runtime`
  and `agent-skills`; delete every other `marketplaces.<name>` and every `plugins."<id>@<name>"`
  whose marketplace is not one of the three. The existing `enabled = false` pins are unchanged.
- **Hook trust.** In `hooks.state`, keep only keys that begin with an allowlisted plugin id
  (`<id>@<marketplace>:`). A key that begins with a path is trust for a hooks file, and Codex runs
  none here.
- **Shell environment.** Delete `shell_environment_policy.inherit`; in
  `shell_environment_policy.set` keep only keys that start with `NODE_REPL_`, which the app writes
  for its own server. Delete a table left empty.

`node_repl` needs no new rule: the existing one disables it whenever its table exists. A row pins
the shape the app left on 2026-12-24 (the table rewritten without `enabled`).

### The files

- `.chezmoiremove` gains `.codex/hooks.json`, `.codex/hooks`, `.codex/agents`,
  `.codex/memories/extensions/external_agent_import` and
  `.codex/memories_v2/extensions/external_agent_import`, each with a tombstone re-include in
  `.chezmoiignore`, because chezmoi skips removing an ignored target. The note there that a later
  hooks file is not chezmoi's to delete is replaced: Codex runs no hooks and no subagents in this
  setup, so both are chezmoi's to delete.
- `dot_agents/skills` becomes `dot_agents/exact_skills`: apply removes every entry of
  `~/.agents/skills` that is neither a managed skill nor the `clarity` external.
- `~/.codex/external_agent_session_imports.json` is not removed: it is the app's ledger of
  imported sessions, and without it a sync that did run would import them all again.

### Detection (`codex-daemon check`)

After its process checks, `check` reads the Codex home and fails, one line per cause, when:

1. `hooks.json`, `hooks/` or `agents/` exists in it;
2. `config.toml` has `desktop.external-agent-import-sync-enabled = true`;
3. `config.toml` names a marketplace, or a plugin of a marketplace, outside the allowlist;
4. `shell_environment_policy.set` holds a key that does not start with `NODE_REPL_`, or `inherit`
   is set;
5. `config.toml` cannot be parsed.

Each line ends with the remedy: `chezmoi apply`, then `codex-daemon restart` when no review runs.
It prints key names, never a value. `xreview` already runs `check` before every dispatch and every
slice and refuses when it fails, so a reviewer that holds an import reviews nothing. The config is
read with the system Python's `tomllib`, inside the script, with the pinned `PATH`.

The allowlists live in two languages (a Go template and a shell script). One suite row extracts
both and fails when they differ.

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
- **The running daemon keeps what it loaded.** Apply cleans the files; threads the daemon already
  holds keep the imported environment until `codex-daemon restart`, which is Michael's step.
- **The app writes the switch back.** Then `check` fails within one dispatch and names it; the
  next apply turns it off again. If that recurs, the app's own setting is the place to turn it
  off, which the After merge list already asks for once.
- **`exact_` deletes a skill placed by hand** in `~/.agents/skills`. None exists on either machine
  today beyond the imported eight.

## Tests

- `tests/codex-config.test.sh`: one fixture shaped like the imported config (invented values) for
  rules 1 to 4, and rows that the three kept marketplaces, their plugins, an allowlisted plugin's
  hook trust, the `NODE_REPL_` keys and the other `[desktop]` keys survive.
- `tests/codex-daemon.test.sh`: one row per detection cause, one for a clean home, one that no
  value from `shell_environment_policy.set` reaches the output, and the allowlist-equality row.
- A removal suite: a scratch destination holding each imported path and a hand-made skill folder,
  rendered with `apply --dry-run`; it asserts what is removed and that `clarity` and the managed
  skills are not.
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
