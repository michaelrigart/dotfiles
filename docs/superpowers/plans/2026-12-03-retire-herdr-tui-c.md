# Retire the Herdr TUI, increment c: implementation plan

> **Completed 2026-12-04.** Every task below is done and committed on
> `chore/retire-herdr-tui-c`; do not run this plan again. What the run changed against the
> plan as written is under "After the run", at the end. The controller's last step (the
> pre-merge review, `merge-state`, the pull request and the stack watch) comes after this
> record is committed, so its box stays open here: the pull request holds its receipts.

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** The last mentions of the TUI go: the `live-codex-daemon` canary drives a scratch app
terminal, `codex-daemon check` loses its `HERDR_*` scan, and the instructions, README, suites
and vault notes stop describing the TUI. After it, done-when 3's last search prints nothing.

**Architecture:** One gated suite rebuilt on `xreview-app-pane` and `herdr-app`, one check
narrowed, text. No new behaviour. Nothing is deployed by the run: every changed file reaches a
machine only at Michael's apply.

**Tech stack:** chezmoi source tree, sh, bash, zsh, a launchd plist template, the suites under
`tests/`.

**Spec:** `docs/superpowers/specs/2026-12-03-retire-herdr-tui-design.md` ("Increment c: the
canary, then the words", done-when 3, 6, 7 and 8, mandate decisions 5, 7 and 9). Stacked on
increment b2 (`chore/retire-herdr-tui-b2`, at `f1dfef1` when this line started).

**Size:** the spec estimates 60 lines of non-test code, so the half-again limit is 90. Counted
from the regions read for this plan: `codex-daemon` about 20 (added plus deleted), the `codex`
launcher 6, `xreview` 4, the daemon plist 14, the Codex config template 16, `provision.sh` 4,
`machine-checklist.tsv` 2: about 66. `AGENTS.md`, `README.md` and the fragments are docs and
everything under `tests/` is test for `change-facts`. The controller measures again after the
last task; over 90, c is split at a suite boundary (mandate decision 4).

## Global constraints

- Touch only this repository (the controller alone edits the two vault notes, last). Nothing in
  `~/.config`, `~/.claude`, `~/.codex`, `~/Library` or Homebrew. Implementers never run `herdr`,
  `hc`, `herdr-app`, `codex-daemon`, `codex`, `launchctl`, `brew` or `chezmoi apply` without
  `--dry-run`, and never the `live-codex-daemon` suite: the controller runs it.
- "TUI" in this plan is the Herdr TUI. Codex calls its own interface a TUI too (`tui.*`
  settings, "every open Codex TUI"): those words and settings stay as they are.
- Kept names (mandate decision 2): `HERDR_APP_HOME`, `HERDR_USAGE_NOW`, `HERDR_USAGE_TRACE`,
  `HERDR_SENTINEL`, the suite names. Only `HERDR_ENV`, `HERDR_PANE_ID`, `HERDR_SESSION`,
  `HERDR_SOCKET_PATH` and `HERDR_WORKSPACE_ID` must be gone outside `docs/` and
  `tests/fixtures/test-audit/pins/`.
- No `HC_*` scan anywhere (mandate decision 5). No new test that only pins a missing variable, but for task 1's one fail-first case.
- Not edited: `docs/superpowers/` records other than this plan and the spec,
  `tests/fixtures/herdr-app/tui-shapes.json`, `.scripts/test-audit/pinned-rules.tsv` and
  `.scripts/test-audit/targeted.jsonl` (Rulings, below), `.chezmoiremove`, the kept words "Herdr
  pane" where the app has panes too (`machine-checklist.tsv` rows `claude-login`,
  `tagteam-accounts`, `codex-login`, `filevault-on`; `README.md`'s sign-in comment).
- Execute suites (`./tests/x.test.sh`), never `bash tests/x.test.sh`. Implementers never run
  `./tests/run.sh` (it takes the machine's one runner lock; the controller runs it) and do not
  commit. Report totals as passed/total, with the suite's total before the change.
- Never chain commands after a leading `cd`; use absolute paths or `git -C`. No comments or
  attribution beyond rewording the ones named. Read `tests/AGENTS.md` before changing a suite.
- A removed assertion is named in the task's report with the reason; no assertion is weakened.

## Review focus

1. `codex-daemon check` still refuses a daemon that does not answer, whose pid file names no
   pid, whose pid is gone, whose process cannot be read, or whose process is not a Codex
   app-server, by the same match as before (mandate decision 5: it loses only the scan).
2. `xreview` still refuses to dispatch, and to start the next slice, when `codex-daemon check`
   fails, and still says an agent never runs `codex-daemon restart`.
3. The `codex` launcher still refuses an interactive `--remote` with exit 2.
4. The canary keeps every case it had (mandate decision 7): none is dropped for a capability
   `xreview-app-pane`, `hc` or `herdr-app` lacks. It closes its scratch tab and archives its
   scratch threads on every exit, and gives focus back: the tab that was active in its space,
   and the space that was active in the window.
5. Instruction text: nothing but the TUI passages changes; `global.md` stays within 150 lines.

## Rulings (recorded for the PR)

- `.scripts/test-audit/pinned-rules.tsv` and `targeted.jsonl` are the record of the test audit
  as it ran (merged 2026-11-13). Counted on this branch, 40 rows of the first and 27 of the
  second quote text that later changes moved, nearly all unrelated to the TUI (`global.md`
  rewrites, the removed `process_replay`); `test-audit` passes with them. Row `p271`, `p255`
  once `global.md` changes, and the `xreview` and `xreview-skill` rows stay as written: bringing
  one family up to date and not the others would make the record less true, not more.
- `dot_claude/skills/wt-line/SKILL.md` and `dot_config/herdr-app/AGENTS.local.md` hold no TUI
  passage (read for this plan): not edited. The `autonomous-run` skill's notification line and
  rule `ar-notify` went in increment a.
- `codex-daemon.test.sh`'s two plist assertions that no `HERDR_` key is handed to the daemon
  pin a rule that ends with the TUI: deleted with the scan, not replaced.
- `codex-daemon check` tells a Codex process by the match it has (`*codex*app-server*` on what
  `ps eww` prints), unchanged. A stricter identity (the executable and the `app-server` argument
  apart, without the environment) was raised in the plan review: not built here, because
  mandate decision 5 takes only the scan out of the check, and a tighter match that misreads
  the real daemon's command line would refuse every review. A possible follow-up.
- Batches: task 1 alone; then tasks 3 and 4 together; then task 2. Their files are disjoint, but
  suites of 3 and 4 load files task 1 edits, and a suite of 2 loads `tests/run.sh`, which 4
  edits.

### Task 1: `codex-daemon check` without the scan, and the words around the daemon

**Depends on:** none

**Files:** `dot_local/bin/executable_codex-daemon`, `dot_local/bin/executable_codex`,
`dot_local/bin/executable_xreview` (the two `codex-daemon check ||` lines only),
`Library/LaunchAgents/be.netronix.codex-app-server.plist.tmpl`,
`dot_codex/modify_private_config.toml`, `.scripts/provision.sh`, `tests/codex-daemon.test.sh`,
`tests/codex-launcher.test.sh`, `tests/xreview.test.sh`, `tests/provision.test.sh`.

- [x] Record the totals of `./tests/codex-daemon.test.sh`, `./tests/codex-launcher.test.sh`,
  `./tests/provision.test.sh`, `./tests/codex-config.test.sh` and `./tests/xreview.test.sh`
  (about nine minutes) before any change.
- [x] Tests first, `tests/codex-daemon.test.sh`: the `ps` stub stops appending
  `HERDR_PANE_ID=…` and appends `HERDR_LEFTOVER=1` instead (not one of the five names the
  spec's search covers); "a daemon process carrying HERDR_* fails" becomes "a daemon whose
  environment still holds a HERDR_ variable passes" (exit 0), the one case that fails until
  the scan is gone, with both the server's and the updater's pid carrying the variable
  (`DIRTY_PIDS="$A_PID $B_PID"`), so a scan kept on either fails it; the assertion after it,
  that the refusal names `codex-daemon restart`, is deleted with the refusal; the recycled-pid
  case keeps its assertion (a recycled updater pid held by a non-Codex process does not fail)
  with a label that no longer names `HERDR_`; every other `check` case stays as it is (not
  answering, no pid, the pid gone, unreadable, the server's pid not a Codex process). The two
  plist `HERDR_` assertions are deleted. The header comment loses the TUI sentence. Run it:
  that one case fails against the unchanged script and every other one passes.
- [x] `executable_codex-daemon`: in `cmd_check` only the scan goes: the `dirty` variable, the
  `grep -q '^HERDR_'` line, and the closing `[ -z "$dirty" ]` with its message; the function
  returns 0 after the loop. Every `die` before it stays, its words "its environment cannot be
  verified" becoming "it cannot be verified"; `inspect` is unchanged but for its comment. Then the suite passes whole. Header: launchd starts the daemon so that
  it has one known environment and outlives any terminal, where one spawned by a Codex TUI
  keeps the environment of the terminal it happened to start in; `check` is "exit 0 only if it
  answers and its pid is a Codex app-server process"; `restart` is "restart it; disconnects
  every open Codex TUI". `restart` keeps calling `cmd_check` last.
- [x] `executable_xreview`, both lines: `while the daemon carries a pane's environment (see
  above)` becomes `while the daemon fails codex-daemon check (see above)`; the rest of each
  message is unchanged.
- [x] `executable_codex`: the `--remote` refusal reads "codex: refusing --remote for an
  interactive session. xreview finds and drives a session only on this machine's shared
  daemon. Start it on this machine's daemon instead."; the comment above the read-only resume
  says the app's resume mod types the bare `codex resume <id>` (check
  `dot_config/herdr-app/mods/resume/` before writing it; if the mod does not, say only "a bare
  `codex resume <id>`").
- [x] `be.netronix.codex-app-server.plist.tmpl`, comment only: the "Why launchd" paragraph
  gives the reason above (no `HERDR_*`, no hook); "so the hook and the daemon itself resolve"
  becomes "so the daemon itself resolves"; the XDG sentence drops "herdr (whose default socket
  follows XDG_CONFIG_HOME) and".
- [x] `modify_private_config.toml`, comments only: the title is the join between an app
  terminal and its Codex thread, for xreview; the `resume_cwd` comment names the app's resume
  (same check as above) instead of herdr's restore; the `daemon_auto_start` comment gives the
  reason above with no `HERDR_PANE_ID`, `HERDR_*` or hook. No setting changes: render it before
  and after with `./tests/codex-config.test.sh` unchanged in total.
- [x] `provision.sh` line 740, comment only: a daemon restarted from a Herdr terminal keeps
  that terminal's variables, so the pin runs with the LaunchAgent's environment. The three
  "from a shell outside Herdr" warnings stay.
- [x] `tests/codex-launcher.test.sh`: both `check)` stubs print "codex-daemon: the daemon is
  not a Codex process"; "and says herdr cannot map it" becomes "and names the shared daemon"
  (`grep -c 'shared daemon'`).
- [x] `tests/xreview.test.sh`: the `check)` stub's message as above; the two `refusal_msg`
  assertions keep passing unchanged (they read `refusing to … while the daemon` and the restart
  clause); FE2 (the `HERDR_ENV=1 HERDR_PANE_ID=…` dispatch) is deleted; the `unset` at line 46
  drops the two names. The closing "no program called herdr ran" assertion stays.
- [x] `tests/provision.test.sh`: the caller's `HERDR_PANE_ID=pane-test
  HERDR_SOCKET_PATH=…` and the `codex-env HERDR_` assertion go; the `codex-env CALLS=`
  assertion below it already pins that the pin gets nothing of the caller's environment.
- [x] Run the five suites; report each total against its total before, and every removed
  assertion.

Per-task review: yes (`codex-daemon check` guards which daemon reviews run against).

### Task 2: the canary on an app terminal

**Depends on:** 4 (its `test-audit` check loads `tests/run.sh`)

**Files:** `tests/live-codex-daemon.test.sh`, `tests/subjects/live-codex-daemon.tsv`.

- [x] Header: "a scratch app terminal"; the pane-map hook leaves the list of facts;
  `# test-requires: unsandboxed, herdr-app, codex-daemon  # drives the real daemon and a
  scratch app tab`.
- [x] The pane driver is the source copy, as xreview's readers are:
  `PANE="$SRC/dot_local/bin/executable_xreview-app-pane"` joins the first `for f in` loop (the
  missing-file exit 2, before anything live runs), and a function
  `xreview-app-pane() { "$PANE" "$@"; }` is defined before the `eval`, so the extracted
  `pane_proc` calls it too. `PANE_CLI=herdr` goes. The map gets the row
  `dot_local/bin/executable_xreview-app-pane	zsh	guard`: `missing-subject` then hides the
  driver and expects exit 2.
- [x] Preconditions: `herdr-app`, `hc` and `jq` on `PATH`, else `INCONCLUSIVE` and exit 2;
  `codex-daemon check` as now; the space is the one whose terminals hold `$HC_TERMINAL_ID` in
  `herdr-app ls` (`first(.spaces[] | select(.machine == null and any(.tabs[].terminals[];
  .terminal == $t)))`), else `INCONCLUSIVE: run from a terminal of the Herdr app` and exit 2.
  Its active tab's id is noted, and the id of the window's active space
  (`first(.spaces[] | select(.active) | .id)`), which may be another one.
- [x] The scratch tab: `herdr-app do tab.new` with `{name: "live-codex", space, folder: $SRC}`;
  `.tab` and `.terminal` of the answer, `pane="app:<terminal>"`; an answer without both is
  `INCONCLUSIVE` with the answer on stderr. Then focus goes back (the TUI's `--no-focus`), in a function
  `refocus` that runs once: it clears the two noted ids when it has run, and `cleanup` calls it
  only while they are still set (an exit between `tab.new` and the first call), so focus the
  user moved during the run is never taken back at the end:
  `herdr-app do tab.select` on the noted tab, then `herdr-app do space.select` on the noted
  space, each best effort. `cleanup` sends the ctrl+c pair through `xreview-app-pane pane
  send-keys` and closes the tab with `herdr-app do tab.close '{"id": …, "confirmed": true}'`,
  before the thread archives it already does.
- [x] Every `herdr pane …` call becomes the `xreview-app-pane pane …` form its header lists:
  `run <id> <text>`, `get <id>`, `process-info --pane <id>`, `send-keys <id> ctrl+c`, and
  `read <id> --source visible --lines 200 --format text` (the driver takes only that form; C3
  keeps `--lines 12`). `read_screen` keeps returning the driver's status.
- [x] "F22 the pane's TUI is freed before the turn exists" polls `pane_is_free` (the shell back
  in the foreground, which is what xreview's `pane_free` waits for) instead of the TUI's
  `.agent` field; `pane_is_free` and `ladder` move above it unchanged but for the driver.
- [x] `herdr pane wait-output … --match v2-42 --timeout 10000` becomes a ten-second poll of
  `read_screen` for `v2-42`, the read's failure counting as not seen.
- [x] Labels and comments that say "herdr" say "the app" or "the pane driver" ("G1/G3: the
  driver names the pane's Codex process…", "C3 pane read returns text on the Codex pane").
  No assertion is removed; the count of `is`/`_pass`/`_fail` sites is the same before and after
  (report both).
- [x] Check without running it: `bash -n tests/live-codex-daemon.test.sh`; `rg -n 'herdr '
  tests/live-codex-daemon.test.sh` shows only `herdr-app` calls; `rg 'HERDR_'` on it prints
  nothing; `./tests/missing-subject.test.sh` passes with one case more than before (the new
  guard row). Its revert check never reaches the live part: with the driver taken out of
  the `for f in` loop by hand, run `env PATH=/usr/bin:/bin ./tests/missing-subject.test.sh`
  sandboxed (no `herdr-app`, no `hc`, so the canary stops at its first precondition before any
  tab exists); the driver's row fails, since the diagnostic names the tool and not the file;
  then restore the line. `./tests/test-audit.test.sh` total unchanged.

Per-task review: no (controller's check; the controller then runs the suite for real).

### Task 3: the suites that still name a TUI variable

**Depends on:** 1 (`xreview-app-pane.test.sh` loads `executable_xreview`)

**Files:** `tests/dev.test.sh`, `tests/wt-functions.test.sh`, `tests/xreview-app-pane.test.sh`,
`tests/herdr-app.test.sh`, `tests/wt-message.test.sh`.

- [x] Totals before: the five suites (`wt-functions` takes about two and a half minutes).
- [x] Each `unset` and `env -u` drops `HERDR_ENV`, `HERDR_PANE_ID`, `HERDR_WORKSPACE_ID`,
  `HERDR_SOCKET_PATH` and `HERDR_SESSION` and keeps its `HC_*` and other names
  (`dev.test.sh` 24 and 263, `wt-functions.test.sh` 403 and 4524, `xreview-app-pane.test.sh`
  26, `herdr-app.test.sh` 28 with the comment above it, `wt-message.test.sh` 24).
- [x] `dev.test.sh` K4 ("an old TUI pane's HERDR_ENV and HERDR_PANE_ID: open-space"): deleted
  when another case already runs the same `dev` call without the two variables; otherwise the
  prefix and the words go and the case stays. `wt-functions.test.sh` 2172: the `--no-focus` case
  stays, run without the prefix, its comment and label no longer naming an old TUI pane.
- [x] Run the five suites; report totals against before and each removed assertion.
  `rg 'HERDR_ENV|HERDR_PANE_ID|HERDR_SESSION|HERDR_SOCKET_PATH|HERDR_WORKSPACE_ID'` over the
  five files prints nothing.

Per-task review: no (controller's check).

### Task 4: the words

**Depends on:** 1 (`provisioning.test.sh` loads `provision.sh`)

**Files:** `AGENTS.md`, `tests/AGENTS.md`, `README.md`, `.chezmoitemplates/agents/global.md`,
`tests/fixtures/agent-instructions/rules.tsv`, `.scripts/machine-checklist.tsv`,
`tests/run.sh` (two comments).

- [x] Totals before: `./tests/agent-instructions.test.sh`, `./tests/provisioning.test.sh`,
  `./tests/machine-check.test.sh` if it exists, `./tests/run-sh.test.sh` or whichever suite
  loads `tests/run.sh` (find it in `tests/subjects/`).
- [x] `AGENTS.md`: the `layout.sh` bullet (rule `a-herdr-bare`) is deleted, with its row in
  `rules.tsv`; the zsh-suite list loses `dev-integrations`, `dev-topology` and
  `herdr-app-xreview`; the gated table loses the `dev-topology` and `dev-integrations` rows; the
  `live-codex-daemon` row reads `unsandboxed + the Herdr app + clean daemon | drives the real
  Codex daemon and a scratch app tab; the canary for Codex protocol changes. Run from a
  terminal of the app after `chezmoi apply`, when no review is active`; "(a live herdr, a pty,
  the real daemon)" says "a live app". The layout tree is already free of the TUI: unchanged.
- [x] `tests/AGENTS.md`: the `herdr-phase` gotcha goes (from "`herdr-phase` stubs" to "is
  missing."), leaving the `codex-config` gotcha as "One suite-specific gotcha…"; the
  `HERDR_SESSION` history paragraph goes whole.
- [x] `README.md`: step 12 is "Install the Neovim plugins"; the comment of step 11 loses "and
  Herdr's linked" and the `herdr plugin link` loop loses its `~/.config/herdr/plugin-*` glob or
  goes whole if nothing else is linked there (read `provision.sh` section 12b, which increment a
  made Neovim-only, and match it).
- [x] `global.md` line 22: "with its own Herdr workspace" becomes "with its own Herdr app
  space"; the `g-wt` row of `rules.tsv` follows. The fragment stays within 150 lines.
- [x] `machine-checklist.tsv` row `codex-daemon-pin`: ", then, if you use the herdr TUI,
  ./tests/run.sh live-codex-daemon (AGENTS.md)" becomes ", then ./tests/run.sh
  live-codex-daemon from a terminal of the Herdr app (AGENTS.md)". No row is removed or
  renamed, so `RETIRED_IDS` is unchanged.
- [x] `tests/run.sh` lines 32 and 56: "a live herdr" becomes "a live app".
- [x] Run the suites; totals against before. Preview one render:
  `command chezmoi --source <checkout> cat ~/.claude/CLAUDE.md | rg -n 'Herdr'`.

Per-task review: yes (agent instruction text).

## After the last task (controller)

- [x] Commit the tasks one at a time; per-task checks and the two reviews on exactly each
  commit.
- [x] Done-when 3: `rg 'HERDR_ENV|HERDR_PANE_ID|HERDR_SESSION|HERDR_SOCKET_PATH|HERDR_WORKSPACE_ID'`
  over the tracked source outside `docs/` and `tests/fixtures/test-audit/pins/` prints nothing.
  Done-when 2's search still prints nothing.
- [x] `./tests/run.sh --changed`; quote the heavy lines.
- [x] `change-facts origin/chore/retire-herdr-tui-b2...HEAD` in the ledger; over 90 code lines,
  split (mandate decision 4) and tell the driver.
- [x] Run the change as its user will: `command chezmoi --source <checkout> apply --dry-run
  --verbose` filtered to names only (never the diff: it can show tokens), and the canary for
  real from this app terminal, unsandboxed, with no review in flight:
  `./tests/run.sh live-codex-daemon`. If it cannot run here, its command goes under `Check by
  hand` with the reason.
- [x] Final whole-branch review (`sp-architect`), fixes, full suite once.
- [x] The two Terminal IDE notes in the vault (`second-brain` skill; mandate decision 9: a
  passage on TUI behaviour with no app equivalent is removed, not rewritten into a guess).
  Report to the driver which notes and what was removed.
- [x] Final commit: the spec's `**Status:** Implemented`, citing PRs #74, #75, #76 and this
  one; this plan marked complete.
- [ ] (after this commit; its receipts are in the pull request, not here) Codex pre-merge
  review against `origin/chore/retire-herdr-tui-b2...` (or `origin/main...`
  once #76 has merged), `merge-state` with `--boundary` for `codex-daemon check` and the agent
  instruction text, the PR, the stack watch.

## After the run

- **The canary keeps focus with the app's own flag.** Task 2 was built as written (note the
  active tab and space, select them again once); the final review pointed at
  `tab.new {…, focus: false}`, which the app documents as keeping the shown space and the
  selected tab. The canary now passes that flag and holds no focus state.
- **Pre-merge fixes.** The canary closes only its own terminal's pane, by id (its tab goes
  with its last pane), so a terminal split in beside it stays. xreview's two refusals no longer call `codex-daemon restart` the fix of
  every failed check: they say only that an agent never runs it, and the suite pins that
  each names the command once.
- **Measured:** `change-facts`, 87 lines of non-test code against the limit of 90, so no split.
  `./tests/run.sh --changed`: 82/82 suites. The canary, for real against the app and the
  daemon: 62/62.
- **Rulings added by the reviews** (no code):
  - the labels "contaminated daemon" (`codex-launcher`, `xreview` suites) and "clean running
    daemon" with its neighbours (`codex-daemon` suite), and the inert `DIRTY_PIDS` in the
    recycled-pid cases: style;
  - the config template's title comment names xreview only, and its "one known environment that
    outlives any terminal": wording, each one more line of non-test code for no caller;
  - the comments above `excludedCommands` in `dot_claude/modify_private_settings.json` that
    still give `wt` "the layout lock" as a reason: the file is the sandbox's own boundary and
    is not among increment c's, and `wt` keeps valid reasons for its exclusion. A follow-up;
  - "Herdr workspace" and "Herdr's prefix is Ctrl-b" in `dot_claude/executable_worktree-guard.sh`,
    `dot_config/zsh/config`, `dot_config/zsh/functions`, `.scripts/machine-check.sh`, `dot_zshrc`
    and `dot_config/ghostty/config`: outside done-when 7's list (instructions, README,
    fragments, skills) and outside the size left. The same follow-up;
  - AGENTS.md's zsh-suite list has never named `wt-message`: not a TUI passage.
