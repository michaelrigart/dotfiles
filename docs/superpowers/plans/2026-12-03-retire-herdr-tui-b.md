# Retire the Herdr TUI, increment b: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `dev` always opens an app space and `xreview` always drives `xreview-app-pane`; the
branches increment a made unreachable, and the code that only they called, are removed with their
tests.

**Architecture:** Deletion only; no new behaviour. Eight tasks, each one script and its suite.
Nothing is deployed by the run: the deployed `xreview` that reviews this branch is the old one
until Michael's apply.

**Tech stack:** chezmoi source tree, zsh, bash and Python scripts, the suites under `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-03-retire-herdr-tui-design.md` (increment b; done-when
items 2, 3, 6 and 8 as tagged `(b)`). Stacked on increment a (`chore/retire-herdr-tui`).

**Split (spec decision 7):** built whole, the increment measured 302 non-test lines against 180,
so it was split at a suite boundary. This plan's tasks 4, 5 and 6, the `zshenv` half of task 7
and the `herdr-usage` rows of task 8 moved to increment b2, which has its own plan; they were
built here first (commit `638e08ee85da1d14a3472e8431c564463f821e3e`) and are not on this branch. Tasks 1, 2, 3, the
`claude-code.md` half of 7 and the rest of 8 are this increment. Done-when 3's search still
prints `statusline.sh`'s three `HERDR_PANE_ID` lines until b2 merges.

## Global constraints

- Touch only this repository. Nothing in `~/.config`, `~/.claude`, `~/.codex`, `~/Library` or
  Homebrew. Never run `herdr`, `hc`, `herdr-app`, `launchctl`, `brew` or `chezmoi apply` without
  `--dry-run`.
- Keep: `tests/fixtures/herdr-app/tui-shapes.json`, Codex's `tui.*` settings, every "Codex TUI"
  mention (the TUI of Codex itself, which xreview quits and resumes), `_wt_herdr_lock_reason`,
  `_wt_ensure_herdr_lock`, `_wt_prepare_for_herdr`, the `HERDR_USAGE_NOW` and `HERDR_USAGE_TRACE`
  variables, `tests/fixtures/test-audit/pins/`, every record under `docs/superpowers/` but this
  plan and its spec. No renames of functions, variables or files.
- Out of this increment (c owns them): `codex-daemon` and its `HERDR_*` scan, xreview's two
  refusals that cite `codex-daemon check`, `tests/live-codex-daemon.test.sh`, `AGENTS.md`,
  `tests/AGENTS.md`, `README.md`, `global.md`, the skills, `dot_codex/modify_private_config.toml`.
  Change one of them only when a suite this plan runs pins it, and say so in the report.
- A safety pin (a case that guards a refusal, a lock, a keystroke that must not be sent, or a
  sandbox rule) is kept against the app stub or replaced, never dropped unless the code it guards
  is deleted in the same commit. A case that only pins which front end is picked, or TUI-only
  behaviour, is deleted. Name every deleted case and why in the report.
- A file a suite loads keeps its row in that suite's `tests/subjects/<suite>.tsv` in the same
  commit. Read `tests/AGENTS.md` before editing under `tests/`.
- Execute suites (`./tests/x.test.sh`), never `bash tests/x.test.sh`, and never through
  `./tests/run.sh` (it takes the machine's one runner lock; the controller runs it). Run the
  suites for what you changed and the linters, never the full suite. Report totals as
  passed/total, with the suite's total before your change.
- Never chain commands after a leading `cd`; use absolute paths or `git -C`. No comments or
  attribution added beyond rewording the ones named. Implementers do not commit; the controller
  commits each task.

## Review focus

1. `xreview dispatch` from any terminal, whatever `HERDR_ENV` or `HERDR_PANE_ID` holds: it never
   runs a program called `herdr` (task 2 pins: a recording `herdr` sentinel is on the suite's
   `PATH` and its log stays empty through the whole suite).
2. Every xreview safety pin still bites after the stub swap: no keystroke once a turn exists,
   the refusals for a pane that cannot be read or freed, the checkout lock (P1 to P3), the
   `XREVIEW_PANE` validation. Task 2's report lists the suite's case count before and after and
   accounts for every case removed.
3. `dev` on a linked checkout still takes the lifecycle lock before `open-space` runs, and
   returns `open-space`'s own status (K2, K7 kept in task 1).
4. `wt` from a terminal that still exports `HERDR_PANE_ID` (an old TUI pane left open): it opens
   an app space, never `layout.sh` (task 1).
5. `usage.sh` with no argument, as a TUI still installed on a machine would call it until
   Michael's cleanup: an empty line and exit 0, never a traceback (task 4).
6. `session-running` still answers 2 for what it cannot tell and never 1 for a running session
   (task 5 keeps every case but the TUI one).

---

### Task 1: `dev` opens an app space, always

**Depends on:** none

**Files:** `dot_config/zsh/functions` (the `dev` function and its header comment only),
`tests/dev.test.sh`, `tests/wt-functions.test.sh`, `tests/subjects/dev.tsv`,
`tests/subjects/wt-functions.tsv` (only if a row names a removed stub).

- [ ] Record both suites' totals first (`./tests/dev.test.sh`, `./tests/wt-functions.test.sh`;
  the second takes about 150 s).
- [ ] In `dev()`: remove the `app` variable, the `HERDR_ENV`/`HERDR_PANE_ID` test and both
  `DEV_LAYOUT` calls. What is left after the handover block: a linked checkout (`$repo/.git` is a
  file) resolves `main` and runs `_wt_prepare_for_herdr "$main" "$repo" || return 1`; then
  `"${DEV_OPEN_SPACE:-$HOME/.config/herdr-app/bin/open-space}" "${focus[@]}" "$repo"` is the
  function's last command. Rewrite the header comment: `dev` opens the project's space in the
  Herdr app through `open-space`; `--no-focus` is `open-space`'s; no mention of `layout.sh`, the
  TUI, a front end or native worktree mode. Reword the comment above the linked-checkout block
  to say only that the lifecycle lock is taken before the checkout is opened, and why (`wt-rm`).
- [ ] `tests/dev.test.sh`: remove the `layout.sh` stub, `LAYOUT_ARG`, `DEV_LAYOUT` and the
  `export HERDR_PANE_ID=w0:p0` default with its comment. Cases that asserted what reached
  `layout.sh` (A6, B3, B4, B5, Z-style snapshot cases) assert the same arguments at the
  `open-space` stub instead: a primary checkout gets `[--no-focus] <repo>`, a linked one gets
  `[--no-focus] <checkout>` after the lock is taken (there is no `--worktree <main>` form;
  assert the lock where the old case relied on the mode). A "layout.sh is never invoked"
  assertion is deleted only where the same case already asserts what `open-space` got (K1, K2,
  K7, L2, L8 and their like). Where it was the case's only proof that nothing is opened (a
  refusal or a cancelled pick: A3, B6 and any other, in both suites) it becomes "open-space is
  never invoked", read from a call log the helper empties before each run (`run_dev`,
  `run_dev_snap`, `run_l`, and `wt-functions`' control after a usage error and Z4).
  Delete the K3 cases (the variable wins); K4 becomes one case that `dev` with
  `HERDR_ENV=1 HERDR_PANE_ID=w1:p2` set still reaches `open-space`. Keep K1, K2, K5 to K7 and
  section L. K2 must see the order, not only the end state: the `open-space` stub writes
  `git -C <its last argument> worktree list --porcelain` to a file when it is entered, and K2
  asserts the checkout already carries the lifecycle lock in that file. Update the header's
  section list.
- [ ] `tests/wt-functions.test.sh`: one existing successful `wt` case (the T `--no-focus` one)
  runs with `HERDR_ENV=1 HERDR_PANE_ID=w1:p2` set and asserts the `open-space` stub got the
  checkout (review focus 4: `wt` itself, not only `dev`). Remove the `layout.sh` stub, `DEV_LAYOUT`, `MOCK_LAYOUT_RC`
  where only the stub read it, and the `HERDR_PANE_ID=w0:p0` default; the cases that read the
  layout log (`$DLOG`: T `--no-focus`, Z1, Z4 and any other) read the `open-space` stub's log for
  the same facts (the flag first, the checkout path, nothing after a usage error). The per-case
  `HERDR_PANE_ID= HC_TERMINAL_ID=t9` prefixes may stay or go; a case that only told the app
  from the TUI is merged into its twin. A case that pins a failed open through
  `MOCK_LAYOUT_RC` pins it through the `open-space` stub's status.
- [ ] Check: both suites pass; `rg 'HERDR_ENV|HERDR_PANE_ID|DEV_LAYOUT|layout\.sh'
  dot_config/zsh/functions` prints nothing; `rg 'DEV_LAYOUT|layout\.sh' tests/dev.test.sh
  tests/wt-functions.test.sh` prints nothing; `rg 'HERDR_ENV|HERDR_PANE_ID'` over the two suites
  prints only the K4 fixture, that one `wt` case, the opening `unset` lines and the `env -u`
  lines of the remote fakes, and the report lists them. Revert check, which must never reach the deployed
  `~/.config/herdr/layout.sh`: write a sentinel script in the scratch directory that appends its
  arguments to a file and exits 1, restore the old `dev()`, run
  `DEV_LAYOUT=<sentinel> ./tests/dev.test.sh`, see K4 fail and the sentinel's file name the
  call, then restore the new `dev()`.

### Task 2: `xreview` drives `xreview-app-pane`, always

**Depends on:** none

**Files:** `dot_local/bin/executable_xreview`, `dot_local/bin/executable_xreview-app-pane`,
`tests/xreview.test.sh`, `tests/xreview-app-pane.test.sh`, their subject maps if a row changes.
Safety boundary (review tooling): this task gets the per-task review.

- [ ] Record the totals first (`./tests/xreview.test.sh`, about 8 minutes;
  `./tests/xreview-app-pane.test.sh`).
- [ ] `xreview`: delete the `FRONT_END`/`PANE_CLI` block (lines 25 to 29) and replace every
  `"$PANE_CLI"` with `xreview-app-pane`, and `$PANE_CLI` inside the three refusal texts with
  `xreview-app-pane`. In `find_pane` keep only the app wording of the three refusals (cannot
  list, cannot read, no Codex pane) with no `FRONT_END` test. Delete `warn_pane_map_untrusted`
  and its call, `report_to_herdr` and its call in the resume wait. Reword the comments that name
  "TUI or app", "herdr reports", "herdr answers", "herdr errored" to the app's driver; a comment
  about Codex's own TUI stays as it is. The header comment keeps its meaning.
- [ ] `xreview-app-pane`: delete the `report-agent-session` case and its line in the header's
  list, so the form falls to `unsupported` (exit 2). Reword header line 3 (it is the only pane
  driver), the "no TUI pane id looks like that" clause, "The TUI's own envelope" (it is the
  envelope xreview takes for a closed pane), and the `terminal_title_stripped` comment so it no
  longer names `herdr-codex-pane-map.py` or the TUI; state the stripping rule itself.
- [ ] `tests/xreview.test.sh`: the pane stub is written as `$STUB/xreview-app-pane` and logs
  `app-pane <args>` with the `DISPATCH_ID` prefix as today; the `sed` copy goes. A second stub
  `$STUB/herdr` only appends its arguments to `$HERDR_SENTINEL`, an absolute path under `$ROOT`
  that the suite exports and creates empty before the first dispatch (`ROOT` itself is not
  exported, so the stub must not read it); the suite's last assertion is that this file exists
  and is empty (review focus 1). Remove the `HERDR_PANE_ID=w0:p0` default. Every `herdr pane …` in an
  assertion on the call log (a `called` pattern, the P3 block regex) becomes `app-pane pane …`,
  and so does every loop that waits on the log before going on (`^a herdr pane send-keys` near
  line 1599, `^B herdr pane list` near line 3423: left as they are they time out); after the
  edit `rg -n 'herdr pane|\^herdr |[aAbBc] herdr ' tests/xreview.test.sh` prints nothing;
  an assertion on a refusal's text names the installed command, as xreview prints it:
  `(xreview-app-pane pane process-info)` in S8 and its like, `(xreview-app-pane pane get)` in
  S20 and its `refusal_msg` key. Pane ids stay
  as they are (`w1:p2`): xreview treats an id as opaque, and `xreview-app-pane.test.sh` owns the
  `app:<terminal>` form. Section FE: FE1 and FE4 merge into one case (a dispatch goes through
  the app's driver); FE2 and FE3 become one case that `HERDR_ENV=1 HERDR_PANE_ID=w1:p2` changes
  nothing (the driver is called, the sentinel is not); FE5 stays; both FE6 cases go. C3 (no
  Codex pane) expects the app's remedy (`open the checkout's space with dev or wt from an app
  terminal, or set XREVIEW_PANE`), keeps its marker and untouched checks and gains FE7's "no
  keystroke" check; FE7 then goes as its duplicate. The
  PM section goes whole, with the stub's `hooks-status` entry and `HOOKS_STATUS*`. D1's "herdr is
  told the pane's thread" goes, and it is replaced by one case that no dispatch calls
  `pane report-agent-session`. P1b (the app shares the lock) merges into P1. Every other case
  runs unchanged against the renamed stub.
- [ ] `tests/xreview-app-pane.test.sh`: the "report-agent-session succeeds" case becomes a
  refusal like the other unsupported forms (exit 2, nothing sent to `hc`); the three malformed
  `report-agent-session` refusals collapse into it. Its drift checks read xreview's source: the
  `pane_screen` one (line 152) looks for `xreview-app-pane pane read "$1" …` in place of
  `"$PANE_CLI" pane read "$1" …`, and "xreview drives the helper by the name it is installed
  under" (line 153, `PANE_CLI=xreview-app-pane`) goes: every drift check now names the helper.
- [ ] Check: both suites pass; `rg 'FRONT_END|PANE_CLI|HERDR_ENV|HERDR_PANE_ID|report_to_herdr|report-agent-session|warn_pane_map|herdr-codex-pane-map|hooks-status'
  dot_local/bin/executable_xreview dot_local/bin/executable_xreview-app-pane` prints nothing;
  `bash -n dot_local/bin/executable_xreview` and `zsh -n dot_local/bin/executable_xreview-app-pane`
  pass. Revert check: restore the old `FRONT_END`/`PANE_CLI` block and make `find_pane`'s
  `pane list` call go through `"$PANE_CLI"` again, see the merged FE2/FE3 case and the closing
  sentinel assertion fail (the `herdr` on the suite's `PATH` is the recording stub, never the
  real one), then restore.

### Task 3: `xreview-rpc` loses `hooks-status`

**Depends on:** 2 (xreview stops calling it there; `xreview.test.sh` loads `xreview-rpc`)

**Files:** `dot_local/bin/executable_xreview-rpc`, `tests/xreview-rpc.test.sh`.

- [ ] Remove the usage lines of `hooks-status`, `PANE_MAP_HOOK`, `HOOKS_STATUS_BUDGET`,
  `HOOKS_STATUS_CALL`, `TRUST_STATUSES`, `hooks_listed`, `pane_map_statuses`, `cmd_hooks_status`,
  the subparser, and the dispatch branch. `Client(...)` is built with no deadline argument at the
  one call site; if the constructor's deadline parameter has no other caller, remove the
  parameter and the code that only it reaches, and say so.
- [ ] `tests/xreview-rpc.test.sh`: section B3 goes whole with its helpers (`PM_CMD`, `hook`,
  `hooks_scenario`, `refused_with` if nothing else uses it). Add one line to the existing
  unknown-subcommand coverage, or one case if there is none: `xreview-rpc hooks-status` exits 2
  with argparse's usage.
- [ ] Check: `./tests/xreview-rpc.test.sh` passes; `rg 'hooks|pane.map|PANE_MAP'
  dot_local/bin/executable_xreview-rpc tests/xreview-rpc.test.sh` prints only the new refusal
  case; `/usr/bin/python3 -I -m py_compile` on a copy of the script passes.

### Task 4: `usage.sh` prints one segment

**Depends on:** 1, 5 (its check runs `herdr-app.test.sh`, which loads `zsh/functions` and
`session-running`)

**Files:** `dot_config/herdr-app/executable_usage.sh`, `dot_config/herdr-app/mods/usage/main.js`,
`tests/herdr-usage.test.sh`, `tests/fixtures/herdr-app/usage.test.js` only if it feeds a line
ending in the inset.

- [ ] `usage.sh`: `INSET` and its comment go; `main()` builds the one segment its first
  argument names and prints it with a newline; no argument, like an unknown one, prints an empty
  line and exits 0 (review focus 5). `SEPARATOR` goes if nothing else uses it. The header
  comment says it is the Herdr app's usage mod that calls it, one segment a call, outside the
  sandbox.
- [ ] `main.js`: `ask` returns `r.stdout.trimEnd()` on exit 0; the Braille comment goes.
- [ ] `tests/herdr-usage.test.sh`: every case asks for its segment (`SEG=claude` or
  `SEG=codex`); a case that asserted the joined line asserts each segment in turn. The cases
  that only pin the tab bar go: the separator between segments, the inset, the width of the
  joined line. Add: no argument prints an empty line, exit 0. `run` no longer strips an inset.
  Header comment reworded.
- [ ] Check: `./tests/herdr-usage.test.sh` passes, and so does the `herdr-app` suite's usage mod
  part (`./tests/herdr-app.test.sh`); `rg -i 'braille|inset|tab.bar|\\u2800|⠀'
  dot_config/herdr-app/executable_usage.sh dot_config/herdr-app/mods/usage/main.js
  tests/herdr-usage.test.sh` prints nothing.

### Task 5: `session-running` stops reading the TUI's session file

**Depends on:** none

**Files:** `dot_config/herdr-app/bin/executable_session-running`,
`tests/herdr-app-resume.test.sh`.

- [ ] Remove the `tui=` block (the read of `~/.config/herdr/session.json`) and the "(or the
  herdr TUI keeps it)" clause of the header.
- [ ] Remove the one case "a session the herdr TUI keeps is running" and the fixture line that
  writes `session.json`, with a `mkdir` that only it needed.
- [ ] Check: `./tests/herdr-app-resume.test.sh` passes with one case fewer;
  `rg 'session\.json|TUI' dot_config/herdr-app/bin/executable_session-running` prints nothing.

### Task 6: the statusline always shows its folder, branch and tagteam segments

**Depends on:** none

**Files:** `dot_claude/executable_statusline.sh`, `tests/statusline.test.sh`.

- [ ] Remove the three `HERDR_PANE_ID` conditions (lines 23, 71, 162): the branch is read
  whenever `$cwd` is a work tree, tagteam is called whenever it is on `PATH`, and the folder and
  branch segments are always built. Reword the two comments that explain the pane exception.
- [ ] `tests/statusline.test.sh`: `run` no longer passes `HERDR_PANE`; the "inside a Herdr pane"
  case and the one at line 319 are deleted when they only pin the hidden segments, or kept
  without the variable when they pin something else (width, byte-identity); say which. Header
  comment follows.
- [ ] Check: `./tests/statusline.test.sh` passes; `rg 'HERDR' dot_claude/executable_statusline.sh
  tests/statusline.test.sh` prints nothing.

### Task 7: the words that named two front ends

**Depends on:** 1 (`wt-functions.test.sh` copies `zshenv`)

**Files:** `.chezmoitemplates/agents/claude-code.md`, `tests/fixtures/agent-instructions/rules.tsv`,
`dot_config/zsh/zshenv` (comment only), `tests/zshenv.test.sh`.

- [ ] `claude-code.md` lines 12 to 13 become one bullet: `xreview` and `wt` act on the Herdr
  app's spaces on this machine; a Codex pane that is not in an app space is not found. The file
  stays within 50 lines. The rule `cc-excluded-front-end` in `rules.tsv` quotes the new sentence
  (same id, same columns; escape `;` as the file does).
- [ ] `zshenv`: the comment above `native_agent` loses the sentence about herdr's proxy and
  keeps the rule (the native agent when its socket exists, else 1Password for a local shell,
  else the shell's own). No code change.
- [ ] `tests/zshenv.test.sh`: the cases keep their assertions; `HERDR_SOCK` becomes
  `PRESET_SOCK` at a path that does not name herdr, and the labels and the regression comment
  say "a preset SSH_AUTH_SOCK" instead of "a herdr SSH_AUTH_SOCK".
- [ ] Check: `./tests/agent-instructions.test.sh` and `./tests/zshenv.test.sh` pass with
  unchanged totals; `command chezmoi --source <checkout> cat ~/.claude/CLAUDE.md` shows the new
  bullet; `rg -i 'herdr' dot_config/zsh/zshenv tests/zshenv.test.sh` prints nothing.

### Task 8: audit metadata and the done-when greps

**Depends on:** 1, 2, 3, 4, 5, 6, 7

**Files:** `.scripts/test-audit/targeted.jsonl`, `.scripts/test-audit/pinned-rules.tsv`,
`.scripts/test-audit/audit.py` (only a list that names something removed), `tests/subjects/*.tsv`.

- [ ] Every `targeted.jsonl` row and `pinned-rules.tsv` row that names a case, a line range or a
  label this increment removed or moved (at least `herdr-usage:346-348`, `herdr-usage:356-357`,
  the `xreview`, `xreview-rpc`, `wt-functions` and `dev` rows) is removed with its case or
  re-pointed to where the case now sits, as increment a's task 7 did.
- [ ] Check: `./tests/test-audit.test.sh` passes (about 100 s), and these print nothing:
  - `rg 'HERDR_ENV|HERDR_PANE_ID' dot_config/zsh dot_local dot_claude` (done-when 3)
  - `git ls-files -z -- . ':!docs' ':!.chezmoiremove' | xargs -0 rg -n
    'herdr-agent-state|herdr-codex-pane-map|herdr-phase-refresh'` prints only `.chezmoiignore`
    lines, and each of those is a `!` re-include under the tombstone comment (done-when 2: every
    tracked file outside `docs/`, `.chezmoiremove` and those tombstones).

## After the last task (controller)

- Batches: tasks 1, 2, 5 and 6 together; then 3, 4 and 7; then 8. After each batch the
  controller runs the suites that load a batch's files without owning them: `herdr-app`,
  `project-home-hook`, `hook-path`, `xreview-skill`, `xreview-packet`, `xreview-apply-guard`,
  `zshrc-reload`, `chezmoi-wrapper`, `dotfiles-run`.
- `./tests/run.sh --changed` passes (the signed gate: against `main`, so it also runs every
  heavy suite increment a's changes select); quote its `needs: heavy` lines.
- Run it as its user will, sandboxed. Never a verbose dry run or a `diff` here: it can print
  the forge tokens of the deployed `settings.json`. `command chezmoi --source <checkout> status`
  lists target paths and their state only: the edited targets are modified and nothing is
  deleted beyond what increment a's `.chezmoiremove` already lists (this increment retires no
  deployed file: done-when 8). `command chezmoi --source <checkout> apply --dry-run` with its
  output sent to `/dev/null` exits 0 (the spec's dry-run apply, without the content).
  `command chezmoi --source <checkout> cat ~/.local/bin/xreview > <scratch file>` exits 0; the
  file holds `xreview-app-pane pane list` and no `PANE_CLI` or `FRONT_END`. `zsh -c 'source dot_config/zsh/functions;
  DEV_OPEN_SPACE=/usr/bin/true dev .'` from this checkout returns 0 with `HERDR_PANE_ID` set.
- `change-facts origin/chore/retire-herdr-tui...HEAD`: the estimate is 180 non-test lines; over
  270 is a split at a suite boundary, recorded in the spec (mandate decision 4).
- Final whole-branch review (`sp-architect`), then Codex's pre-merge review with
  `--diff origin/chore/retire-herdr-tui...chore/retire-herdr-tui-b`; `merge-state` with
  `--boundary` for xreview (review tooling) and
  `--hold "until #74 merges and this PR has a fresh review against the default branch"`.
- The PR says for increment c: `AGENTS.md` and `tests/AGENTS.md` still describe `DEV_LAYOUT`,
  `layout.sh` and the front-end rule; xreview's two `codex-daemon check` refusals are untouched;
  what `xreview.test.sh`'s stub is now called; and `tests/live-codex-daemon.test.sh` line 34 still
  sets `PANE_CLI=herdr` for functions it extracts from xreview, which no longer read it, so the
  canary cannot run until c rebuilds it (the spec already says so for a to c).
