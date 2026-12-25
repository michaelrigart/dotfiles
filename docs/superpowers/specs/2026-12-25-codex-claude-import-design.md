# Codex never keeps an import of the Claude Code setup

**Status:** Implemented — the pull request from branch `fix/codex-claude-import`

**Sign-off:** Michael, 2026-12-25, in the line's own pane: "I follow your recommendations, but we
need to get this fixed asap", to the question whether he signs this spec with option A (keep the
stale-daemon rule, add a lock, accept the leftover races) as presented at `1c9214c`. The spec
review had not approved after seven rounds; its open finding is
answered by the lock and the first risk below.

**Size:** about 250 lines of non-test code: `modify_private_config.toml` 55, `codex-daemon` 105,
the allowlist data and its rendered copy 20, `.chezmoiremove` and `.chezmoiignore` 30, the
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
  7. After an import, or after any look found one, `check` fails until `codex-daemon restart` has
     run with the home clean; apply, restart, check passes; a restart with the home dirty revokes
     what an earlier one cleared (same suite).
  8. The allowlists have one source, `.chezmoidata`; a row fails when its skill names differ from
     the managed skills and externals in the source tree.
  9. `./tests/run.sh --changed` passes on the final commit and the PR is open against `main`.
  10. After Michael's apply and restart on the affected machine, `codex-daemon check` passes there
     and the quarantine folder is untouched (one look, his).
- **May touch.** This repository only: `dot_codex/`, `dot_agents/`, `.chezmoidata/`,
  `.chezmoiremove`, `.chezmoiignore`, `dot_local/bin/executable_codex-daemon`,
  `dot_config/codex-daemon/`, `tests/`, `docs/superpowers/`,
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
- `.chezmoiremove` also gains `.agents/skills/*`, followed by one `!.agents/skills/<name>`
  exclusion per name on the skills allowlist, rendered from `.chezmoidata`: apply removes every
  entry of `~/.agents/skills` that is neither a managed skill nor the `clarity` external. For
  each first-party skill it adds `.agents/skills/<name>/*` with `!.agents/skills/<name>/SKILL.md`,
  so anything else inside such a folder goes too; the external is exact already (tried in a
  scratch tree: an unlisted folder and an extra file and folder inside a managed skill go, the
  listed files stay). See decision 4.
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
7. an import on record has not been cleared by a restart (below).

The last line names the remedy: `chezmoi apply`, then `codex-daemon restart` when no review runs.
It prints key names, never a value. `xreview` already runs `check` before every dispatch and every
slice and refuses when it fails.

**The daemon is older than the cleanup.** Apply cleans the files, but a running daemon keeps the
environment it loaded. Two records in `~/.local/state/codex-daemon/` hold reviews until a restart
from a clean home; no time is compared anywhere:

- **`import-seen`**, a flag. Any look that finds a cause 1 to 6 writes it: `check`'s, and the one
  `restart` makes. It is the only thing `check` ever writes. `check` fails while it exists.
- **`imports-cleared`**, the ids of the import rows Codex keeps in `external_agent_config_imports`
  (`state_5.sqlite`, never edited here). `check` fails while the table holds an id not in it, so
  an import that apply cleaned before any look saw it still counts.
- **`codex-daemon restart`** is the only thing that clears either. After the old daemon has
  stopped and before the new one starts, it reads the row ids, then makes the same look as
  `check` (one function). Clean: it removes `import-seen` and writes the ids it read. Dirty: it
  writes `import-seen` and removes `imports-cleared`. It starts the daemon either way.

`check`'s look and write, and `restart` from its look to the daemon's start, hold one lock
(`~/.local/state/codex-daemon/lock`, held with `/usr/bin/lockf`, which the kernel releases when
its holder dies), so a `check` cannot write the flag between a restart's look and its clearing. A
`check` that cannot take the lock within its wait fails.

The remedy `check` names is always `chezmoi apply`, then `codex-daemon restart`. An import that
lands during or after the restart's look has an id the file does not hold, or is seen by the next
look. A missing database or table means no import; a database that cannot be read fails.

**Reading.** The system Python is 3.9 and has no `tomllib`. `check` converts the config with
`chezmoi execute-template` (`fromToml | toJson`, an empty config and a throwaway state file, so
nothing of the live chezmoi setup is read or written) and inspects the JSON with `/usr/bin/python3 -I`, as
`xreview` does; the import row is read with `/usr/bin/sqlite3`, read-only (as it is on disk when Codex closed it
cleanly and left no WAL). All three are on the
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
- **Races with an interrupted import are accepted** (Michael, at sign-off). The rule above is
  exact for every import Codex records. An import that writes files but dies before its row, in
  the seconds a restart takes, can still slip in; the lock closes the one interleaving the review
  found, and no further ones are chased.
- **An import nobody looked at.** An import that is interrupted before Codex records its row,
  loaded by a daemon that starts by itself (login, Codex's updater), and cleaned by an apply
  before any `check` or `restart` ran, leaves a daemon holding it with nothing on record.
  `xreview` runs `check` before every dispatch, so the window is the time between two reviews.
  Closing it means routing every daemon start through a look, launchd's and the updater's
  included; not taken.
- **An import under an allowlisted MCP server's name** (a Claude Code server called `node_repl`)
  keeps its table: the allowlist compares names. Every apply sets `enabled = false` on all three
  names, so such a server starts only until the next apply, as the app's own `node_repl` does
  when the app rewrites its table (spec 2026-11-01 §5). Not closed, like the next.
- **An import under a managed skill's name** is not detected between applies: `check` compares
  names, not contents. The importer left the three same-named skills alone on 2026-12-25 (their
  dates did not change), and the next apply restores a managed skill's files whatever happened.
  Hashing the pinned external's files at check time is the cost of closing it; not taken.
- **Apply deletes a skill placed by hand** in `~/.agents/skills`. None exists on either machine
  today beyond the imported eight.

## Tests

- `tests/codex-config.test.sh`: one fixture shaped like the imported config (invented values) for
  all six rules, and rows that the three kept marketplaces, their plugins, an allowlisted plugin's
  hook trust, the allowlisted environment key and the other `[desktop]` keys survive.
- `tests/codex-daemon.test.sh`: one row per detection cause alone (each path, an unlisted skill,
  each config sign), a clean home, a row no restart has cleared, a sign seen by `check` then
  cleaned by apply, a dirty restart after a clean one with the same rows, a clean restart, a row
  that lands after the restart's look, the lock (with the daemon answering and the lock held by the suite, `check`
  and `restart` each neither look nor write until release and then do both; `check` fails past
  its wait; removing either one's acquisition fails a row), a lock whose holder was killed, an unreadable database, no
  value from `shell_environment_policy.set` in the output, the reader resolved through the pinned
  `PATH`, and the skill-names row.
- A removal suite: a scratch destination holding each imported path and a hand-made skill folder,
  and an extra file inside a managed skill, rendered with `apply --dry-run`; it asserts what is
  removed and that `clarity` and the managed skills' own files are not.
- Each row passes the revert check.

## After merge

Michael's, in this order, on the affected machine unless said otherwise:

1. `chezmoi apply` on both machines. If it asks about an import path that changed since chezmoi
   last wrote it, answer `all-overwrite`.
2. In the desktop app's settings, turn off keeping imports in sync (the managed config already
   holds it off; this stops the app from writing it back).
3. `codex-daemon restart`, when no review is active.
4. `codex-daemon check`, which must pass.
5. Decide whether to rotate the two forge tokens: they were in every Codex shell's environment
   there from the import until step 3.
6. The quarantine folder under `~/.local/state` stays until he removes it himself.

## Decisions made without you

1. **The lock is `lockf`, not a `mkdir` directory.** The spec review of the signed spec found that
   a directory lock survives a killed holder and a reboot, after which every `check` and the
   restart itself would wait forever. Options: stale-owner recovery by pid, or a kernel lock.
   Taken: `/usr/bin/lockf`, released by the kernel when the holder dies, with no recovery code.
   To reverse: change the one wrapper in `codex-daemon`.
2. **The sign-off line names no review id.** The spec review asked to drop it from a public
   file; it was kept at first, as earlier signed specs here carry one, and dropped when the
   pre-merge review raised it again: the global rule on published text names no exception.
3. **The spec review ended without an approving round.** Ten rounds: six, three, two, one, two,
   one, one, three, one, one findings; from round eight on only P2s, all on the lock and its test
   wording, each on the previous round's fix. Options: keep iterating on wording, or state the
   lock's test as the property it must have (a revert of either acquisition fails a row) and let
   the plan review, which reads this spec with the plan, judge the result. Taken: the second. To
   reverse: run `xreview dispatch --checkpoint spec` on this branch again.
4. **No `exact_` rename; a removal pattern instead.** The plan review found that renaming
   `dot_agents/skills` moves a path pinned in `.scripts/test-audit/pinned-rules.tsv`, outside May
   touch, and about a hundred pins inside it. Options: park the rename as a scope question, or
   reach the same removal without moving a file. Taken: `.chezmoiremove` removes
   `.agents/skills/*` except the allowlisted names, and everything inside a first-party skill's
   folder except its `SKILL.md`. Nothing is given up; a first-party skill that gains a second file
   needs its exclusion added. To reverse: rename the folders and update the pins, with
   `.scripts/test-audit/` added to the mandate.
5. **The re-includes let `chezmoi add` take the five import paths.** chezmoi removes a target
   only when it is not ignored, and a target that is not ignored can be added. The existing row
   that `add` skips `~/.codex/hooks.json` could no longer hold. Options: no removal of these
   paths, or removal with a guard at the other end. Taken: the removal, and a row in
   `tests/chezmoiremove.test.sh` that fails when any of the five is in the source. Apply deletes
   them from the home first, so there is normally nothing to add. To reverse: drop the three
   re-includes and the five tombstones; `check` then still reports them.
6. **No parent lines in `.chezmoiignore` for the memory paths.** The Files section listed a
   level-by-level opening. Tried in the removal suite: `.codex/*` ignores one level only, so the
   two memory paths were never ignored, and no line for them or their parents passed a revert
   check. Taken: no memory lines at all. To reverse: add them back.
7. **`AGENTS.md` does not change.** The Size line counted a sentence in its launcher bullet. The
   file is at its pinned 220 lines, and that bullet is pinned whole and already sends a reader to
   `codex-daemon`'s header, which now holds the rule. Options: rewrite another pinned bullet to
   free a line, or leave the file. Taken: leave it; the README gets the section. To reverse: add
   the sentence and its pin once a line is free.
8. **The remedy is printed once.** Detection said each cause line ends with it; the code names
   it on the closing line, after the causes, which reads better with several causes. Taken: the
   sentence above now says so. To reverse: append `$REMEDY` to each cause line.
9. **Every allowlisted MCP server is switched off, not `node_repl` alone.** The pre-merge review
   found that the risk "an import under an allowlisted MCP-server name" rested on all three
   being disabled, while the template disabled one. Taken: the template sets `enabled = false`
   on each allowlisted server whose table exists. `check` does not look at `enabled`: the desktop
   app rewrites its `node_repl` table without the key at each start, which a check on it would
   report as an import on a machine that has none. To reverse: restore the `node_repl`-only rule.
11. **An interrupted `check` keeps its refusal.** `check` writes `import-seen` before it looks, and
    a look ended by a signal leaves it, so the next check refuses until a restart. The pre-merge
    review asked for this (what an interrupted look saw is unknown); the whole-branch review
    asked for the opposite (a Ctrl-C at a `codex` start then costs a restart that disconnects
    every window, with nothing found). Taken: the refusal stays, safety before time. To reverse:
    in `import_gate`, drop `settled=1` from the signal trap.
10. **No split at 378 lines.** The estimate was 250, and half again is 375; the reviews' fail-closed
    handling in `codex-daemon` (254 lines against 105) took it three lines past. Options: move
    the `codex-daemon` gate to a second increment, or keep one. Taken: one. The removal without
    the gate leaves done-when 6 and 7 unmet, the whole was reviewed together, and a split now
    would add a review cycle and no smaller risk. To reverse: revert the `codex-daemon` commits
    here and land them as their own line.
