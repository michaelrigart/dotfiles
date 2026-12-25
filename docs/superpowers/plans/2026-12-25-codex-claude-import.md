# Codex never keeps an import of the Claude Code setup: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does all four tasks itself: they are small and each reads what the last one made.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `chezmoi apply` undoes an import of the Claude Code setup into Codex and turns its sync
off, and `codex-daemon check` holds reviews while one is present or not yet cleared by a restart.

**Architecture:** one data file, `.chezmoidata/codex.toml`, holds the allowlists. The config
template reads it and removes everything outside it; `dot_config/codex-daemon/allowlist.json.tmpl`
renders it for `codex-daemon`, whose one `look` function serves `check` and `restart`.

**Tech Stack:** chezmoi templates, POSIX `sh`, `/usr/bin/python3 -I` (3.9, JSON only),
`/usr/bin/sqlite3`, `/usr/bin/lockf`, bash suites.

**Spec:** `docs/superpowers/specs/2026-12-25-codex-claude-import-design.md` (Design holds the
rules; this plan holds where each goes and what proves it).

## Global Constraints

- The repository is public: fixtures use invented keys and values, `Org/repo` and `otherbox`.
- `check` prints key names, never a value from `config.toml`.
- The template keeps carrying every key it does not name; the existing suite rows stay green
  unchanged, except a row that asserted a path-keyed hook trust entry survives.
- No time is compared anywhere in `codex-daemon`'s import rule.
- A new or moved file a suite loads gets its row in `tests/subjects/<suite>.tsv` in the same commit.
- No tool named as author in a commit; no comments beyond what the file's style has.

## Review Focus

1. A `config.toml` without `[desktop]`, `[plugins]`, `[hooks]`, `[mcp_servers]` or
   `[shell_environment_policy]`: the template creates only `desktop.external-agent-import-sync-enabled`.
2. A plugin id with a dot or a second `@`: its marketplace is what follows the last `@`.
3. `check` with no allowlist file, an unparsable config, no `chezmoi` on its `PATH`: each fails
   with its cause; none passes.
4. `restart` interrupted between the stop and the start: the existing trap still holds, and the
   lock is released by the kernel.
5. `check` run sandboxed (the suites): the state folder is `CODEX_DAEMON_STATE`, never `$HOME`.

---

### Task 1: the allowlists and the config rules

**Depends on:** nothing.

**Files:** create `.chezmoidata/codex.toml`; modify `dot_codex/modify_private_config.toml`,
`tests/codex-config.test.sh`, `tests/subjects/codex-config.tsv`.

- [ ] **Step 1: the failing rows.** In `tests/codex-config.test.sh` add section "M. an import of
  the Claude Code setup is undone" with one fixture holding: `[desktop]` with the two sync keys
  and `conversationDetailMode`; marketplaces `openai-bundled`, `agent-skills`,
  `claude-plugins-official`, `otherplace`; plugins `visualize@openai-bundled`,
  `agent-skills@agent-skills`, `superpowers@claude-plugins-official`, `x.y@otherplace`; hook trust
  for `agent-skills@agent-skills:hooks/hooks.json:session_start:0:0`,
  `/home/u/.codex/hooks.json:stop:0:0` and `x.y@otherplace:hooks/hooks.json:stop:0:0`;
  `sandbox_mode = "workspace-write"`; `[mcp_servers]` `node_repl` (no `enabled`), `cua_repl`,
  `computer-use`, `imported`; `[shell_environment_policy]` `inherit = "core"` and `set` keys
  `NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S`, `NODE_REPL_OTHER`, `FAKE_TOKEN`, `PATH`. Assert with
  `tq`: the switch is `False`; item-types gone; `conversationDetailMode` kept; exactly the allowed
  marketplaces, plugins and hook trust keys remain; `sandbox_mode` gone; MCP servers are the three,
  `node_repl` disabled; `inherit` gone; `set` holds only the one allowlisted key. Add: an empty
  config yields the switch and no empty `plugins`, `marketplaces`, `hooks`, `mcp_servers` or
  `shell_environment_policy` table; a `set` left empty is deleted with its parent when that is
  empty too.
- [ ] **Step 2:** run `./tests/codex-config.test.sh`; the new rows fail.
- [ ] **Step 3: the data.** `.chezmoidata/codex.toml`:

  ```toml
  [codex]
  marketplaces = ["openai-bundled", "openai-primary-runtime", "agent-skills"]
  mcp_servers = ["node_repl", "cua_repl", "computer-use"]
  shell_env = ["NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S"]
  skills = ["clarity", "design-records", "merge-request", "second-brain"]
  ```

- [ ] **Step 4: the rules**, before the final `toToml`, each with a comment in the file's voice
  that names the spec: set the switch through a list path and delete item-types; loop over
  `marketplaces`, `plugins` (marketplace = text after the last `@`), `hooks.state` (keep keys with
  an allowlisted `<id>@<marketplace>:` prefix), `mcp_servers` and `shell_environment_policy.set`,
  deleting what is not listed; delete `sandbox_mode` and `shell_environment_policy.inherit`; drop
  a table the rule emptied. The MCP rule runs before the existing `node_repl` rule.
- [ ] **Step 5:** run the suite; every row passes. Revert check on one rule.
- [ ] **Step 6:** commit: `Codex config: remove what an import of the Claude Code setup adds`.

### Task 2: the imported files are removed at apply

**Depends on:** nothing.

**Files:** rename `dot_agents/skills` to `dot_agents/exact_skills` and its three skill folders to
`exact_<name>`; modify `.chezmoiremove`, `.chezmoiignore`, every path that names
`dot_agents/skills` (`dot_claude/skills/symlink_*` point at the target, so only tests, scripts,
`tests/subjects/*.tsv`, `.scripts/test-audit/` and docs); create
`tests/codex-import-removal.test.sh` and its `tests/subjects/codex-import-removal.tsv`.

- [ ] **Step 1: the failing suite.** `tests/codex-import-removal.test.sh` (bash, mode 755): copy
  the tracked source into a scratch source with `git ls-files`, replace `.chezmoiexternal.toml`
  with a `file://` archive for `clarity`, build a scratch destination holding `.codex/hooks.json`,
  `.codex/hooks/a.sh`, `.codex/agents/a.toml`, both `external_agent_import` folders, a sibling
  `.codex/memories/extensions/otherbox/keep`, `.codex/memories/MEMORY.md`,
  `.agents/skills/imported-one/SKILL.md`, `.agents/skills/merge-request/extra.md`, and run
  `chezmoi apply --dry-run --verbose` hermetically (own config, state and cache) limited to
  `.codex` and `.agents`. Assert from the diff: each imported path is deleted; the sibling memory
  entries, `clarity` and the managed `SKILL.md` files are not.
- [ ] **Step 2:** run it; it fails.
- [ ] **Step 3:** the renames (`git mv`), the tombstones in `.chezmoiremove` with the replaced
  note, the level-by-level re-includes in `.chezmoiignore`, and the path updates.
- [ ] **Step 4:** run the new suite and `./tests/run.sh agent-skills agent-instructions
  skill-updates test-audit-`; all pass. Revert check: drop one re-include, see its row fail.
- [ ] **Step 5:** commit: `chezmoi removes an import's files and anything unmanaged in the skills folder`.

### Task 3: `codex-daemon` holds reviews

**Depends on:** Task 1 (reads `.chezmoidata/codex.toml` through the rendered allowlist).

**Files:** create `dot_config/codex-daemon/allowlist.json.tmpl`; modify
`dot_local/bin/executable_codex-daemon`, `tests/codex-daemon.test.sh`,
`tests/subjects/codex-daemon.tsv`, `.chezmoiignore` only if the new target needs it.

- [ ] **Step 1: the failing rows**, in a new section of `tests/codex-daemon.test.sh`, with
  `CODEX_DAEMON_STATE` and `CODEX_DAEMON_ALLOWLIST` pointing into `$T`, `AGENTS_SKILLS` at a
  scratch folder, a real `sqlite3` database built per case, and a `chezmoi` stub only where its
  absence is the case: a clean home passes; each sign alone fails and names itself (the three
  paths, each memory folder, an unlisted skill, the switch, a marketplace, a plugin, a hook trust
  key, an MCP server, an env key, `inherit`, `sandbox_mode`, an unparsable config, a missing
  allowlist); the value of an env key never appears in the output; a failing look leaves
  `import-seen` and the next clean `check` still fails; a row not in `imports-cleared` fails; a
  clean `restart` clears both and `check` passes; a dirty `restart` after a clean one removes
  `imports-cleared`; a row added after the restart fails; an unreadable database fails; with the
  daemon answering and the lock held by the suite, `check` and `restart` each neither look nor
  write until release and then do both, and `check` fails past `CODEX_DAEMON_LOCK_WAIT`; a lock file left
  by a killed holder does not block; the rendered allowlist's skill names equal the folders under
  `dot_agents/exact_skills` plus the externals under `.agents/skills`.
- [ ] **Step 2:** run the suite; the new rows fail.
- [ ] **Step 3:** `allowlist.json.tmpl`: `{{ .codex | toJson }}`.
- [ ] **Step 4:** in `codex-daemon`: `look` (prints one line per cause, exit 1 if any): the path
  and skill tests in `sh`; the config through `chezmoi --config /dev/null --persistent-state
  <temp> execute-template --with-stdin '{{ .chezmoi.stdin | fromToml | toJson }}'` piped to an
  embedded `/usr/bin/python3 -I` that reads the allowlist and prints causes. `row_ids` through
  `/usr/bin/sqlite3 -readonly`. `cmd_check` runs its process checks, then under the lock: `look`
  (a failure writes `import-seen`), the flag, the uncleared ids. `cmd_restart`, under the lock,
  between the stop and `cmd_ensure`: ids, `look`, then clear or revoke. The lock re-executes the
  script through `lockf -s -t`.
- [ ] **Step 5:** run `./tests/codex-daemon.test.sh`; every row passes, the existing ones
  included. Revert check on the lock and on the dirty-restart rule.
- [ ] **Step 6:** commit: `codex-daemon: no review while an import is present or not cleared by a restart`.

### Task 4: the docs and the whole run

**Depends on:** Tasks 1 to 3.

**Files:** modify `AGENTS.md` (the `codex` launcher bullet: what `check` now refuses, and the
remedy; within its pinned size), `README.md` (the Codex section: the import, the two commands),
the spec (`**Status:**`).

- [ ] **Step 1:** the two doc edits; `./tests/run.sh agent-instructions` passes.
- [ ] **Step 2:** preview as its user will: `command chezmoi --source <checkout> cat
  ~/.codex/config.toml` and `apply --dry-run --verbose` for `~/.codex` and `~/.agents`; record
  what they show.
- [ ] **Step 3:** `./tests/run.sh --changed`; fix anything red.
- [ ] **Step 4:** commit: `Docs: what codex-daemon check refuses after an import`.
