# Codex never keeps an import of the Claude Code setup: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does all four tasks itself: they are small and each reads what the last one made.
> Steps use checkbox (`- [x]`) syntax for tracking.
>
> **Completed 2026-12-25** on branch `fix/codex-claude-import`; not to be run again.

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
- The template keeps carrying every key it does not name. Existing rows stay as they are except
  where the signed spec reverses what they assert; each such row is named in its task and changed
  test-first.
- Every new rule and every detection cause has its own revert check: remove it, see its rows
  fail, restore it. Rows that one mutation exercises together count once.
- No preview or test output shows a value from a live `config.toml`: previews print key paths only.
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

- [x] **Step 1: the failing rows.** In `tests/codex-config.test.sh` add section "M. an import of
  the Claude Code setup is undone" with one fixture holding: `[desktop]` with the two sync keys
  and `conversationDetailMode`; marketplaces `openai-bundled`, `openai-primary-runtime`,
  `agent-skills`, `claude-plugins-official`, `otherplace`; plugins `visualize@openai-bundled`,
  `pdf@openai-primary-runtime`, `agent-skills@agent-skills`,
  `superpowers@claude-plugins-official`, `x.y@otherplace`, `a@agent-skills@otherplace` (removed:
  its marketplace is what follows the last `@`); hook trust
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
  empty too. Existing rows the spec reverses, changed here first: K.2 "no node_repl table beside
  other servers" and "other servers are untouched" (lines 170 to 172) now use `cua_repl` as the
  kept server and assert that `mcp_servers.other` is removed; section D keeps its rows (its
  entries are all allowlisted).
- [x] **Step 2:** run `./tests/codex-config.test.sh`; the new rows fail.
- [x] **Step 3: the data.** `.chezmoidata/codex.toml`:

  ```toml
  [codex]
  marketplaces = ["openai-bundled", "openai-primary-runtime", "agent-skills"]
  mcp_servers = ["node_repl", "cua_repl", "computer-use"]
  shell_env = ["NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S"]
  skills = ["design-records", "merge-request", "second-brain"]
  skills_external = ["clarity"]
  ```

- [x] **Step 4: the rules**, before the final `toToml`, each with a comment in the file's voice
  that names the spec: set the switch through a list path and delete item-types; loop over
  `marketplaces`, `plugins` (marketplace = text after the last `@`), `hooks.state` (keep keys with
  an allowlisted `<id>@<marketplace>:` prefix), `mcp_servers` and `shell_environment_policy.set`,
  deleting what is not listed; delete `sandbox_mode` and `shell_environment_policy.inherit`; drop
  a table the rule emptied. The MCP rule runs before the existing `node_repl` rule.
- [x] **Step 5:** run the suite; every row passes. Revert check on each of the six rules.
- [x] **Step 6:** commit: `Codex config: remove what an import of the Claude Code setup adds`.

### Task 2: the imported files are removed at apply

**Depends on:** Task 1 (the skills allowlist in `.chezmoidata/codex.toml`).

**Files:** modify `.chezmoiremove`, `.chezmoiignore`, `tests/chezmoiremove.test.sh` (its scratch
source, lines 29 to 32, also gets `.chezmoidata/codex.toml`, which the removal template now
reads), `tests/subjects/chezmoiremove.tsv` (that file's row); create
`tests/codex-import-removal.test.sh` and `tests/subjects/codex-import-removal.tsv`. No file under
`dot_agents/` moves (spec decision 4).

- [x] **Step 1: the rows the spec reverses.** In `tests/chezmoiremove.test.sh` (lines 144 to 167)
  the two rows "a hooks.json ... is left as it is" become "is removed". The `chezmoi add` row
  stays and must still pass: the re-include is for removal only. If the re-include makes `add`
  take the file into the source, that is a decision to record, not a row to drop.
- [x] **Step 2: the new suite.** `tests/codex-import-removal.test.sh` (bash, mode 755): copy the
  tracked source into a scratch source with `git ls-files`, replace `.chezmoiexternal.toml` with a
  `file://` archive for `clarity`, and build a scratch destination that already holds what must
  survive (each managed skill's `SKILL.md`, an installed `clarity` with a `references/` file,
  `.codex/memories/MEMORY.md`, `.codex/memories/extensions/otherbox/keep`,
  `.codex/memories_v2/memory_summary.md`, `.codex/auth.json`) and what must go
  (`.codex/hooks.json`, `.codex/hooks/a.sh`, `.codex/agents/a.toml`, both
  `extensions/external_agent_import` trees, `.agents/skills/imported-one/SKILL.md`,
  `.agents/skills/merge-request/extra.md`, `.agents/skills/merge-request/scripts/x.sh`). First run
  `chezmoi apply --dry-run --verbose` hermetically (own config, state, cache, scratch destination;
  the fixture holds invented content only) for `.codex` and `.agents`, and assert from its diff
  that each path that must go is deleted and that no path that must survive is deleted or
  rewritten. Then run the real `apply --force` there and assert the same from the files.
- [x] **Step 3:** run both suites; the new and changed rows fail.
- [x] **Step 4:** the tombstones and the skills patterns (top level, and inside each first-party
  skill) in `.chezmoiremove` (with the replaced
  hooks note), the level-by-level re-includes in `.chezmoiignore`.
- [x] **Step 5:** run both suites and `./tests/run.sh agent-skills`; all pass. Revert checks: each
  tombstone, each re-include level, the skills pattern, one exclusion.
- [x] **Step 6:** commit: `chezmoi removes an import's files and unlisted skills`.

### Task 3: `codex-daemon` holds reviews

**Depends on:** Task 1 (reads `.chezmoidata/codex.toml` through the rendered allowlist).
Independent of Task 2: the skill names come from the data file and `dot_agents/skills`.

**Files:** create `dot_config/codex-daemon/allowlist.json.tmpl`; modify
`dot_local/bin/executable_codex-daemon`, `tests/codex-daemon.test.sh`,
`tests/subjects/codex-daemon.tsv`, `.chezmoiignore` only if the new target needs it.

- [x] **Step 0: the suite's ground.** Before the first existing `check` (line 160), the suite
  exports `CODEX_DAEMON_STATE`, `CODEX_DAEMON_ALLOWLIST` and `AGENTS_SKILLS` into `$T`, writes a
  valid empty `config.toml` and a rendered allowlist there, and links the real `chezmoi` into
  `$T/stub` so the pinned test `PATH` finds it; no existing `check` or `restart` may reach `$HOME`.
  The existing rows then pass unchanged once Step 4 exists.
- [x] **Step 1: the failing rows**, in a new section of `tests/codex-daemon.test.sh`, with a real
  `sqlite3` database built per case, and `chezmoi` removed from the test `PATH` only where its
  absence is the case: a clean home passes; each sign alone fails and names itself (the three
  paths, each memory folder, an unlisted skill, the switch, a marketplace, a plugin, a hook trust
  key, an MCP server, an env key, `inherit`, `sandbox_mode`, an unparsable config, a missing config (each leaves
  `import-seen`), a missing allowlist); the value of an env key never appears in the output; a failing look leaves
  `import-seen` and the next clean `check` still fails; a row not in `imports-cleared` fails; a
  clean `restart` clears both and `check` passes; a dirty `restart` after a clean one removes
  `imports-cleared`; a row added after the restart fails; a row that lands
  after the restart read the ids but before it clears (a `chezmoi` wrapper on the test `PATH`
  inserts it during the look, then runs the real one) fails the next `check`; `restart`'s own
  closing check passes without waiting on the lock it holds; an unreadable database fails; with the
  daemon answering and the lock held by the suite, `check` and `restart` each neither look nor
  write until release and then do both, and `check` fails past `CODEX_DAEMON_LOCK_WAIT`; a lock file left
  by a killed holder does not block; the rendered allowlist's `skills` equal the folders under
  `dot_agents/skills`, each holding only `SKILL.md`, and its `skills_external` the externals under
  `.agents/skills` in `.chezmoiexternal.toml`; `check` accepts both lists' names.
- [x] **Step 2:** run the suite; the new rows fail.
- [x] **Step 3:** `allowlist.json.tmpl`: `{{ .codex | toJson }}`.
- [x] **Step 4:** in `codex-daemon`: `look` (prints one line per cause, exit 1 if any): the path
  and skill tests in `sh`; the config through `chezmoi --config <empty temp file> --config-format toml
  --persistent-state <temp> --cache <temp> --source <empty temp folder> execute-template
  --with-stdin '{{ .chezmoi.stdin | fromToml | toJson }}'` (tried: `/dev/null` as the config is
  refused without a format) piped to an
  embedded `/usr/bin/python3 -I` that reads the allowlist and prints causes. `row_ids` through
  `/usr/bin/sqlite3 -readonly`. `cmd_check` runs its process checks, then under the lock: `look`
  (a failure writes `import-seen`), the flag, the uncleared ids. `cmd_restart`, under the lock,
  between the stop and `cmd_ensure`: ids, `look`, then clear or revoke. The lock re-executes the
  script through `lockf -s -t`. `cmd_restart` ends, as today, with the process checks, through an
  internal `check_locked` that does not take the lock again.
- [x] **Step 5:** run `./tests/codex-daemon.test.sh`; every row passes, the existing ones
  included. Revert checks: each detection cause, the flag, the id rule, the order of ids and
  look, the dirty-restart rule, and each of the two lock acquisitions.
- [x] **Step 6:** commit: `codex-daemon: no review while an import is present or not cleared by a restart`.

### Task 4: the docs and the whole run

**Depends on:** Tasks 1 to 3.

**Files:** modify `AGENTS.md` (the `codex` launcher bullet: what `check` now refuses, and the
remedy; within its pinned size), `README.md` (the Codex section: the import, the two commands),
the spec (`**Status:**`).

- [x] **Step 1:** run `./tests/run.sh agent-instructions` (it pins `AGENTS.md`'s size) and note
  the headroom; then the two doc edits; run it again.
- [x] **Step 2:** preview as its user will, key paths only, never values: render
  `command chezmoi --source <checkout> cat ~/.codex/config.toml` into a pipe that prints the sorted
  key paths, and compare with the live file's key paths the same way; `apply --dry-run` (not
  `--verbose`) for `~/.codex` and `~/.agents`. Record what they show.
- [x] **Step 3:** commit: `Docs: what codex-daemon check refuses after an import`.
- [x] **Step 4:** `./tests/run.sh --changed` on that commit; a red run is fixed in a new commit
  and the run repeated on it.
