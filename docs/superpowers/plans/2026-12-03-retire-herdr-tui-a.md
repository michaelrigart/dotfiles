# Retire the Herdr TUI, increment a: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the TUI's files, hooks, LaunchAgent, shims, provisioning and `wt-rm`'s TUI close,
with their suites, and move the two files the app still reads under `herdr-app/`.

**Architecture:** Deletion and re-pointing only; no new behaviour. Seven tasks, each one area and
its suites. Deployed copies are removed by `.chezmoiremove` at Michael's apply, never by the run.

**Tech stack:** chezmoi source tree, zsh and bash scripts, the suites under `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-03-retire-herdr-tui-design.md` (increment a; done-when
items 1, 2, 3, 4, 5, 6 and 8 as tagged `(a)`).

## Global constraints

- Touch only this repository. Nothing in `~/.config`, `~/.claude`, `~/.codex`, `~/Library` or
  Homebrew. Never run `herdr`, `launchctl`, `brew` or `chezmoi apply` without `--dry-run`.
- Keep: `tests/fixtures/herdr-app/tui-shapes.json`, Codex's `tui.*` settings, every "Codex TUI"
  mention, `_wt_herdr_lock_reason`, `_wt_ensure_herdr_lock`, `_wt_prepare_for_herdr`, `wt-prompt`,
  `tests/fixtures/test-audit/pins/` (point-in-time snapshots), every record under
  `docs/superpowers/` but this plan and its spec. No renames.
- Out of this increment (b and c own them): `dev()`'s front-end rule and `layout.sh` calls,
  xreview's `FRONT_END`/`PANE_CLI`/`warn_pane_map_untrusted`/`report_to_herdr`, `xreview-rpc`
  `hooks-status`, `usage.sh`'s tab-bar mode, `session-running`, `statusline.sh`, `codex-daemon`,
  `AGENTS.md`, `tests/AGENTS.md`, `README.md`, `global.md`, the canary's rebuild.
- A safety pin (a case that guards deletion, a refusal or a sandbox rule) is kept or moved, never
  dropped unless the code it guards is deleted in the same commit. Say which in the report.
- A file a suite loads keeps its row in that suite's `tests/subjects/<suite>.tsv` in the same
  commit (moved path, removed row). Read `tests/AGENTS.md` before editing under `tests/`.
- Execute suites (`./tests/x.test.sh` or `./tests/run.sh <name>`), never `bash tests/x.test.sh`.
  Run the suites for what you changed, never the full suite. Report totals as passed/total.
- Never chain commands after a leading `cd`; use absolute paths or `git -C`. No comments or
  attribution added. Implementers do not commit; the controller commits each task.
- Never print the deployed or rendered `settings.json` whole: filter through
  `jq 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN)'`.

## Review focus

1. `wt-rm` from an app terminal with `herdr` installed and a stopped TUI session that remembers
   the checkout: it must not run `herdr` at all (task 5 pins: a recording `herdr` sentinel is on
   `PATH` and its log stays empty through a successful teardown).
2. `wt-rm` when `checkout-spaces check` or `close` fails: nothing is removed (U4c, U4d kept, task 5).
3. An apply on a machine where `~/.codex/hooks.json` or a `~/.claude` hook is ignored by the
   allowlist: the file must still be removed (task 7's seeded dry run).
4. An apply on a clean machine: `.chezmoiremove` lists nothing (task 7's empty dry run).
5. `wt-app` called in a retired form by an old recorded session: usage and exit 1, no space
   opened (task 4).
6. `wt` for a project homed on another machine: the remote command no longer goes through
   `wt-app --no-focus`, and still opens without focus (task 5).

---

### Task 1: Move `codex-pane-command` and `usage.sh` under `herdr-app/`

**Depends on:** 2 (`layout.sh` and `dev.test.sh` read the pane command by a path relative to
`layout.sh`; task 2 removes both readers first)

**Files:**
- Move (`git mv`): `dot_config/herdr/codex-pane-command` → `dot_config/herdr-app/codex-pane-command`;
  `dot_config/herdr/executable_usage.sh` → `dot_config/herdr-app/executable_usage.sh`
- Modify: `.chezmoiignore` (two `!` re-includes, `.config/herdr-app/codex-pane-command` and
  `.config/herdr-app/usage.sh`, beside the other `herdr-app` lines);
  `dot_local/bin/executable_xreview` (`PANE_CMD_FILE` and messages naming the path);
  `dot_config/herdr-app/bin/executable_open-space`; `dot_config/herdr-app/mods/usage/main.js`;
  path comments inside the two moved files
- Tests: `tests/xreview.test.sh` (its copy and the missing-file case), `tests/herdr-usage.test.sh`
  (`SCRIPT`), `tests/live-codex-daemon.test.sh` (`PCMD` only), `tests/herdr-app.test.sh`
  (pane-command fixtures), `tests/fixtures/herdr-app/usage.test.js`; subject maps
  `xreview.tsv`, `live-codex-daemon.tsv`, `herdr-usage.tsv`, and any other map that names
  either file; `herdr-app.tsv` and `herdr-app-xreview.tsv` each gain a row for both new paths,
  because `tests/fixtures/herdr-app/render.zsh` copies the whole `dot_config/herdr-app` tree (
`dev.tsv`: the row follows only if `dev.test.sh` still loads the file after
  task 2, otherwise it is already gone)

- [ ] Step 1: `git mv` both; edit every caller and test to `~/.config/herdr-app/…`
      (`dot_config/herdr-app/…` in the source).
- [ ] Step 2: `rg -n 'config/herdr/(codex-pane-command|usage\.sh)|dot_config/herdr/(codex-pane-command|executable_usage)' dot_config dot_local dot_claude dot_codex tests .scripts`
      prints nothing outside `tests/fixtures/test-audit/pins/` and `.scripts/test-audit/` (task 7).
      Also `rg -n 'codex-pane-command|usage\.sh' dot_config dot_local tests` and read every hit
      that builds the path relatively (`${0:A:h}`, `${LAYOUT:h}`, `dirname`): none points at
      `dot_config/herdr`.
- [ ] Step 3: `command chezmoi --source <checkout> cat ~/.config/herdr-app/usage.sh` and
      `… cat ~/.config/herdr-app/codex-pane-command` both render; `git ls-files dot_config/herdr`
      prints nothing.
- [ ] Step 4: `./tests/run.sh herdr-usage herdr-app xreview-app-pane dev` passes. (The controller
      runs `xreview`, heavy, at the batch end.)

### Task 2: Delete the TUI's config, scripts, plugins and LaunchAgent

**Depends on:** none

**Files:**
- Delete: in `dot_config/herdr/`, `config.toml`, `executable_layout.sh`,
  `executable_tab-goto.sh`, `executable_phase.sh`, `executable_clear-pane.sh`, `plugin-phase/`,
  `plugin-agent-rows/` (`codex-pane-command` and `executable_usage.sh` stay for task 1); `Library/LaunchAgents/be.netronix.herdr-phase-refresh.plist.tmpl`
- Delete suites and maps: `tests/herdr-phase.test.sh`, `herdr-config`, `herdr-clear-pane`,
  `herdr-agent-rows`, `dev-topology`, `dev-integrations`, each with `tests/subjects/<suite>.tsv`
  and any fixture directory only they load
- Modify: `dot_zshrc` (`TRAPURG` and its comment go; the Alt-k widget stays);
  `dot_config/ghostty/config` (the comment loses `clear-pane.sh`);
  `dot_config/nvim/lua/plugins/smart-splits.lua` (the tag pin and its comment go; nothing else);
  `tests/subjects/dev.tsv` (it lists exactly what `dev.test.sh` still loads);
  `tests/dev.test.sh`: every case that executes or sources `$LAYOUT` or `$TABGOTO` or reads
  `$CONFIG` goes, with the helpers and mocks only those cases use: the startup guard's three
  entries, sections C, D, E, F0, F1, G, J, the first L (native worktree), N, Q and P, and section
  M's TUI bindings and tag pin (M's checks of the Neovim maps that still ship stay). Sections A,
  B, K and the second L (project homes) stay: they test `dev()` against stubs they write
  themselves (`DEV_LAYOUT`, `DEV_OPEN_SPACE`), and b owns them; `tests/zshrc.test.sh` (the SIGURG half);
  `tests/load-launchagents.test.sh` and `tests/subjects/load-launchagents.tsv` (the phase-refresh
  row and cases); `tests/run.sh`, `tests/run.test.sh` only where they name a deleted suite as a
  gated or zsh suite
- Not here: `.chezmoiignore`, `.chezmoiremove`, test-audit metadata (task 7); provisioning (task 6)

- [ ] Step 1: delete and edit as listed. `dev.test.sh` must not lose a case that tests `dev()`
      without loading a deleted file. Report each removed section with its case count, and the
      suite's totals before and after.
- [ ] Step 2: `git ls-files dot_config/herdr` prints only `codex-pane-command` and
      `executable_usage.sh`; `rg -n 'LAYOUT"|TABGOTO|\$CONFIG' tests/dev.test.sh` shows no read
      of a deleted file.
- [ ] Step 3: `./tests/run.sh dev zshrc-reload load-launchagents run` passes; report `zshrc`
      (unsandboxed, gated) as the controller's to run.

### Task 3: Remove the Herdr hooks and the `herdr *` sandbox exclusion

**Depends on:** 1 (shares `tests/live-codex-daemon.test.sh`)

Safety boundary: hook registration, `sandbox.excludedCommands`. Gets a per-task review.

**Files:**
- Delete: `dot_claude/hooks/executable_herdr-agent-state.sh`;
  `dot_codex/executable_herdr-agent-state.sh`, `dot_codex/executable_herdr-codex-pane-map.py`,
  `dot_codex/modify_private_hooks.json`; `tests/herdr-codex-pane-map.test.sh` and its map
- Modify: `dot_claude/modify_private_settings.json` (the `herdr_hook` argument and its
  SessionStart entry go; `"herdr *"` leaves `excludedCommands`; the comments above it stop naming
  herdr; `wt *`, `xreview *`, `review *`, `docker *`, `basecamp *` stay);
  `dot_codex/modify_private_config.toml` (the `features.hooks` pin becomes
  `deleteValueAtPath "features.hooks"` in the template's own idiom, its comment says why in one
  line or goes); `.chezmoitemplates/agents/claude-code.md` (`herdr` leaves the excluded-tools
  list on line 8; lines 12-13 stay for b; stay within 50 lines);
  `dot_claude/skills/autonomous-run/SKILL.md` (the sentence "Send it with `herdr notification
  show`." goes, no replacement)
- Tests: `tests/claude-settings.test.sh` (three SessionStart hooks, and a new assertion that no
  SessionStart command in the rendered settings names `herdr`; `excludedCommands` without
  `herdr *`), `tests/codex-config.test.sh` and `codex-config.tsv` (the hooks cases go; one case
  pins that the rendered config has no `features.hooks` when the input has `hooks = true`),
  `tests/hook-path.test.sh` and `hook-path.tsv` (the three Herdr rows and their cases),
  `tests/live-codex-daemon.test.sh` (only the assertion "herdr knows the scratch pane's thread"),
  `tests/fixtures/agent-instructions/rules.tsv` (rows `ar-notify` and the excluded-tools rule
  follow the text; a rule whose text is gone is removed), `tests/agent-instructions.test.sh` and
  `tests/agent-skills.test.sh` where they pin those lines
- Not here: `.chezmoiignore` (the `!` lines of the deleted files stay; task 7 labels them)

- [ ] Step 0 (controller, before dispatch): compute and record the `hooks.json` digest described
      under "After the last task".
- [ ] Step 1: write the two new assertions (no `herdr` SessionStart command; no `features.hooks`
      after render) and see them fail.
- [ ] Step 2: delete and edit as listed; see them pass.
- [ ] Step 3: `rg -n 'herdr-agent-state|herdr-codex-pane-map|herdr_hook' dot_claude dot_codex`
      prints nothing.
- [ ] Step 4: `./tests/run.sh claude-settings codex-config hook-path agent-instructions agent-skills`
      passes. An `INCONCLUSIVE:` cold-cache row is reported, not fixed.

### Task 4: Retire the app shims

**Depends on:** 1 (shares `tests/herdr-app.test.sh`), 5 (the remote `wt` command must stop
calling `wt-app --no-focus` before that form goes)

**Files:**
- Delete: `dot_config/herdr-app/bin/executable_xreview-app`, `executable_claude-app`,
  `dot_config/herdr-app/claude-settings.json.tmpl`; `tests/herdr-app-xreview.test.sh` and
  `tests/subjects/herdr-app-xreview.tsv`
- Modify: `dot_config/herdr-app/bin/executable_wt-app` (only `wt-app --prompt …` is left; any
  other argument list, none included, prints the usage on stderr and exits 1; the header comment
  follows); comments naming a retired shim in `dot_local/bin/executable_xreview-app-pane`,
  `dot_config/herdr-app/bin/executable_open-space`, `mods/nav/*.js` only if they name one as
  live; `tests/herdr-app.test.sh` and `herdr-app.tsv` (the shim cases and rows go; one case pins
  `wt-app` with no argument and with `--no-focus x`: exit 1, usage, `hc` stub not called),
  `tests/xreview-app-pane.test.sh` and its map where they name a retired shim
- Before deleting `herdr-app-xreview.test.sh`: list its cases that exercise `xreview-app-pane`
  or `xreview` on the app and not the shim. Each one that no kept suite covers moves to
  `tests/xreview-app-pane.test.sh`. Report the list with where each went.
- Not here: `.chezmoiignore`, `.chezmoiremove` (task 7)

- [ ] Step 1: write the `wt-app` refusal case; see it fail.
- [ ] Step 2: delete and edit; see it pass.
- [ ] Step 3: `./tests/run.sh herdr-app xreview-app-pane herdr-app-link herdr-app-resume` passes.

### Task 5: `wt-rm` closes app spaces only

**Depends on:** none

Safety boundary: deletion tooling. Gets a per-task review.

**Files:**
- Modify: `dot_config/zsh/functions`: delete `_wt_herdr_read`, `_wt_herdr_label`,
  `_wt_herdr_classify`, `_wt_stopped_herdr_has_checkout`, `_wt_stop_herdr_workspaces` whole;
  `_wt_close_front_ends` keeps its two-phase shape (check, then close) on `checkout-spaces`
  alone, with the same return codes and the same refusal on a failed check or close; `wt-rm`'s
  messages and comments say "app spaces", not "Herdr workspaces and app spaces". `dev()` is not
  touched. The remote command `_code_*` builds for `wt` (line 305) ends in `wt --no-focus "$@"`
  instead of `"$HOME/.config/herdr-app/bin/wt-app" --no-focus "$@"`: the snippet has already
  sourced the functions file, and its guard above stays word for word.
- Tests: `tests/wt-functions.test.sh`: the TUI cases of sections T and U and the `herdr` stub go.
  U4c and U4d stay with their TUI setup removed. Every case elsewhere that reads a logged
  `herdr workspace close` to pin teardown order (around lines 650, 1604, 1791, 2029; the
  interrupted-run control included) reads the `checkout-spaces` stub's log instead, in both
  directions. Section X's `xr_herdr`: a case that pins app behaviour moves to the app stub, a
  TUI-only one goes. `tests/subjects/wt-functions.tsv` follows. The cases that pin the remote
  `wt` command (`rg -n 'wt-app' tests`) expect `wt --no-focus` and still pin the primary-checkout
  guard. In place of the `herdr` stub, a recording sentinel named `herdr` is on the suite's
  `PATH` for every `wt-rm` case; one assertion after a successful app teardown, and one after
  U4c, reads its log as empty.

- [ ] Step 1: re-point the ordering assertions to the `checkout-spaces` log first; they pass
      before any deletion (both front ends still close).
- [ ] Step 2: revert check: with `_wt_close_front_ends`'s app close commented out, the "closed
      before teardown" assertions fail; restore.
- [ ] Step 3: add the sentinel assertion and see it fail (the TUI close still calls `herdr`);
      delete the five functions and the TUI cases and stub; see it pass. Change the remote
      command and its cases.
- [ ] Step 4: `rg -n '_wt_herdr_(read|label|classify)|_wt_stopped_herdr|_wt_stop_herdr|command herdr|herdr workspace' dot_config/zsh/functions`
      prints only what `dev()` still holds (report the lines).
- [ ] Step 5: `./tests/run.sh wt-functions wt-teardown` passes (not `dev`: task 2 rewrites it in
      the same batch, and the controller runs it at the batch end) (exact names lift the heavy gate).
      Report each removed case as TUI-only, moved or re-pointed.

### Task 6: Provisioning no longer installs the TUI

**Depends on:** 2 (`provisioning.test.sh` names paths task 2 deletes)

**Files:**
- Modify: `dot_config/homebrew/Brewfile.tmpl` (`brew "herdr"` goes; `cask "herdr-app"` stays;
  the font comment stops citing `phase.sh`); `.scripts/provision.sh` (the plugin-link step goes,
  section 12b is Neovim only; shared code with TUI wording is left for c);
  `.scripts/machine-checklist.tsv` (the `herdr-plugins` row goes; the `acceptance` row loses its
  TUI clause; rows `herdr-app`, `herdr-core-desktop`, `herdr-machine` stay)
- Tests: `tests/provision.test.sh`, `tests/provisioning.test.sh` and their maps: the plugin-link
  and `herdr-plugins` cases go, the rest follow the text

- [ ] Step 1: edit as listed.
- [ ] Step 2: `rg -n 'herdr-plugins|plugin-phase|plugin-agent-rows|brew "herdr"' .scripts dot_config/homebrew tests/provision.test.sh tests/provisioning.test.sh`
      prints nothing.
- [ ] Step 3: `./tests/run.sh provision provisioning machine-check` passes.

### Task 7: Undeploy: tombstones, `.chezmoiremove`, audit metadata

**Depends on:** 1, 2, 3, 4, 5, 6

Safety boundary: `.chezmoiremove` deletes files in `$HOME` at apply. Gets a per-task review.

**Files:**
- Modify: `.chezmoiignore`: the `!` lines of `.claude/hooks/herdr-agent-state.sh`,
  `.codex/herdr-agent-state.sh`, `.codex/herdr-codex-pane-map.py`, `.codex/hooks.json`,
  `.config/herdr-app/bin/xreview-app`, `.config/herdr-app/bin/claude-app` and
  `.config/herdr-app/claude-settings.json` stay, grouped under one comment in the wording of the
  existing `.claude/subagent-statusline.sh` tombstone
- Modify: `.chezmoiremove`: add by name `.config/herdr/config.toml`, `.config/herdr/layout.sh`,
  `.config/herdr/tab-goto.sh`, `.config/herdr/phase.sh`, `.config/herdr/clear-pane.sh`,
  `.config/herdr/usage.sh`, `.config/herdr/codex-pane-command`, `.config/herdr/plugin-phase`,
  `.config/herdr/plugin-agent-rows`,
  `Library/LaunchAgents/be.netronix.herdr-phase-refresh.plist`,
  `.claude/hooks/herdr-agent-state.sh`, `.codex/herdr-agent-state.sh`,
  `.codex/herdr-codex-pane-map.py`, `.codex/hooks.json`, `.config/herdr-app/bin/xreview-app`,
  `.config/herdr-app/bin/claude-app`, `.config/herdr-app/claude-settings.json`. Never
  `.config/herdr` itself.
- Modify: `.scripts/test-audit/audit.py` (`herdr-clear-pane` leaves `SAFETY_SUITES`),
  `.scripts/test-audit/targeted.jsonl` and `pinned-rules.tsv` (rows of deleted suites and files
  go; moved paths follow), `tests/test-audit.test.sh` and `test-audit.tsv` where they count them
- Any suite that pins `.chezmoiremove` or the allowlist (`rg -l 'chezmoiremove|chezmoiignore' tests`)

- [ ] Step 1: edit as listed.
- [ ] Step 2: seeded check. The whole source cannot render in the sandbox (measured: the first
      `onepasswordRead` template stops the dry run), so the check runs on a fixture source,
      `$TMPDIR/undeploy/src`, holding copies of this checkout's `.chezmoiremove` and
      `.chezmoiignore` and nothing else: those two files alone decide a removal. In
      `$TMPDIR/undeploy/seeded`, create each of the seventeen paths (a file, or a folder with one
      file for the two plugins) and one bystander, `.config/herdr/session.json`. Run
      `command chezmoi --source $TMPDIR/undeploy/src --config $TMPDIR/undeploy/c.toml --cache $TMPDIR/undeploy/cache --persistent-state $TMPDIR/undeploy/state.boltdb --destination $TMPDIR/undeploy/seeded apply --dry-run --verbose`
      (`c.toml` empty). Both runs must exit 0. Seeded: exactly the seventeen paths are listed as
      removed, the bystander is not. Against `$TMPDIR/undeploy/empty`: nothing is listed. Paste
      both commands, exit codes and path lists in the report.
- [ ] Step 3: revert check: drop one tombstone `!` line, see its path missing from the seeded
      list, restore.
- [ ] Step 4: `./tests/run.sh test-audit` passes (exact name lifts the heavy gate), with any suite
      from the last Files line.

## After the last task (controller)

- `./tests/run.sh --changed` once; quote the heavy rows.
- Done-when greps of the spec, items 1, 2 (the `git ls-files` half), 4, 5.
- As the user-path run: `command chezmoi --source <checkout> cat <target>` for the moved files,
  `~/.claude/settings.json` (through the `jq` filter) and `~/.codex/config.toml`; task 7's
  fixture check stands for the whole-source dry run, which needs 1Password and is Michael's
  (`Check by hand` in the PR, before the apply, the paths and operations only, since a verbose
  diff of `~/.claude/settings.json` can show the forge tokens:
  `chezmoi apply --dry-run --verbose 2>&1 | rg '^(diff --git|deleted file mode|chezmoi:)'; print "chezmoi exit: $pipestatus[1]"`,
  which must end on `chezmoi exit: 0`; any other status means the preview is partial and the
  apply waits).
- `change-facts origin/main...chore/retire-herdr-tui`; the ceiling does not stop a (signed
  exception), half again over 3,170 does.
- Final review on `sp-architect`, Codex pre-merge review, `merge-state` with `--boundary` for
  `excludedCommands`, the hook registrations and `.chezmoiremove`, then the PR with the
  after-merge commands for fenrir and hercules.
- The PR's `Check by hand` also carries, for hercules before its apply, the read-only command
  that shows `~/.codex/hooks.json` is exactly what the deleted template wrote, whole file:
  `jq -S -s --arg h "$HOME" 'if length == 1 then .[0] | walk(if type == "string" then gsub($h; "~") else . end) else error("not exactly one JSON document") end' ~/.codex/hooks.json | shasum -a 256; print "jq exit: $pipestatus[1]"`
  must print the digest the PR quotes and end on `jq exit: 0`. `-s` reads the whole file before
  it emits anything, so a file that does not parse to its end, or holds a second document,
  gives a non-zero status and never the expected digest. The controller computes that digest before task 3 deletes
  the template: `modify_private_hooks.json` rendered on empty input the way
  `codex-config.test.sh` renders it, through the same `jq` filter, and checked against fenrir's
  deployed file (same digest, or the run records the difference and the PR tells Michael to
  read both files instead). Any other digest on hercules: do not apply there; the file holds
  something of his. The PR also says remote `wt` between the two machines needs both applied.
  Superseded during the pre-merge review: this digest normalises the home path, so a command
  naming a literal `~` would match. The spec's After merge section holds the command to use,
  which compares the file with the registrations for the actual home path (decision 6).
