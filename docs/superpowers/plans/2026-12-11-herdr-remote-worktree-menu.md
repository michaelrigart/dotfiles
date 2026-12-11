# Plan: remote spaces get the worktree menu

**Spec:** `docs/superpowers/specs/2026-12-11-herdr-remote-worktree-menu-design.md` (one increment),
signed at `db9bbfa`.
**Checkout:** `~/.local/share/chezmoi-feat-herdr-remote-worktree-menu`, branch
`feat/herdr-remote-worktree-menu`.
**Status:** Complete: both tasks are on the branch; do not run it again.

**Goal:** a space on another machine offers New, Open and Retire worktree, from the right-click menu,
the "+" menu and the two keys.
**Architecture:** the prompt and the picker run here, in the popup; `_code_on` runs the other
machine's own `wt` or `dev` over `hc exec`, then selects the space here. Retire is a tab there.

**Rules for every task:** test first (the case fails before the change and passes after; show both);
run only the suites named; execute suites, never prefix an interpreter; read `tests/AGENTS.md` first;
a new file a suite loads gets its `tests/subjects/<suite>.tsv` row in the same commit. Fixtures use
`otherbox` and `Org/repo`. `retire`, `wt-rm` and `checkout-spaces` are not edited. Comments only where
the surrounding code has them.

The line's own session does both tasks: they are small, and Task 2 builds on Task 1's command lines.

## Review focus

Inputs the spec implies but names no test for; each has one in the task given.

1. The other machine's shell prints a line of its own on standard output (a `.zshrc` message): the
   folder is still read from the last line. Task 1.
2. A checkout whose folder has a space or a letter outside ASCII: it travels as one argument, through
   the picker too (`git worktree list --porcelain` prints such a path raw; measured on git 2.56.1 and
   Apple's 2.54.0). Task 1.
3. A checkout the other machine still lists but whose folder is gone: hc's message, held. Task 1.
4. The app can no longer select the space (it closed meanwhile): the message is held. Task 1.
5. A remote space with no folder: the "+" rows stay off and the keys behave as today. Task 2.

## Task 1: the scripts

**Depends on:** none.
**Files:** `dot_config/zsh/functions`, `dot_config/herdr-app/bin/executable_wt-app`,
`dot_config/herdr-app/bin/executable_open-space`; `tests/wt-functions.test.sh`,
`tests/herdr-app.test.sh`, `tests/fixtures/herdr-app/stubs/hc`.

**Produces**, for Task 2 (`<machine>` is the app's name for it, `<folder>` a checkout there):

- `wt-app --prompt --on <machine> <folder>`
- `open-space --pick --on <machine> <folder>`

Steps:

- [ ] **`_code_space` and `_code_space_wait` take an absolute folder** as their second argument. The two
  callers pass `"$HOME/Code/$key-$slug"` and `"$HOME/Code/$rel"`. Section AA and `dev` stay green.
- [ ] **`_code_script on`**, the fixed script for a space's own machine; `$1` is `wt` or `dev`, `$2` the
  branch or path. It sources `~/.config/zsh/functions`; runs `_code_home "$PWD"`, exiting 1 when that
  fails; when `_CODE_HOME` is set and differs from `_CODE_THIS` prints on standard error
  `<$1>: <_CODE_KEY> lives on <_CODE_HOME>, not on <_CODE_THIS>; nothing was created.` and exits 1;
  runs `"$1" --no-focus "$2"` with its standard output sent to standard error, exiting 1 when it
  fails; prints as its last line `notice:<folder>` when `_WT_NOTICE` is set, else `:<folder>`, where
  the folder is `_WT_DEST`, or `$2` when that is unset, resolved (`:A`).
- [ ] **`_code_on <machine> <folder> <wt|dev> <argument>`.** Empties `_WT_NOTICE`; prints
  `<verb>: working on <machine>; its output comes when it is done.`; runs `$HOME/.local/bin/hc exec
  --on <machine> --cwd <folder> --timeout 600 -- /bin/zsh -ic <script> <verb> <verb> <argument>` with
  no input, keeping its standard output. On failure: `<verb>: failed on <machine> (hc exec exit <n>).`
  on standard error, for `wt` with status 124 also that the checkout may exist there unprepared and
  `wt-prepare <branch>`, quoted with `_wt_q`, finishes it there; returns 1. Otherwise it reads the last
  line, sets `_WT_NOTICE=1` on a notice, waits with `_code_space_wait <machine> <folder> 0` and calls
  `_code_focus`. A space that never appears prints the folder, the machine and that it was not
  selected here, sets `_WT_NOTICE=1` and returns 0.
- [ ] **`_code_focus`** also sets `_WT_NOTICE=1` when the app refuses the selection.
- [ ] **`wt-prompt [<machine> <folder>]`:** the prompt reads `Branch on <machine>: `; the branch goes to
  `_code_on <machine> <folder> wt`. Without arguments nothing changes.
- [ ] **`wt-app`** accepts exactly `--prompt` or `--prompt --on <machine> <folder>`, both non-empty; the
  usage line shows both; every other list is refused before anything is sourced.
- [ ] **`open-space --pick --on <machine> <folder>`.** `--on` without `--pick` is refused. The rows come
  from `hc exec --on <machine> --cwd <folder> -- git worktree list --porcelain` through the `awk`
  already there, with hc's standard error shown; none dies with `cannot list the checkouts of
  <folder> on <machine>`. The picker's prompt names the machine. The chosen checkout's space is
  looked up with `_code_space <machine> <path>`: found, `_code_focus`; else
  `_code_on <machine> <path> dev <path>`. It never reaches the local folder checks. On a non-zero
  exit, or with `_WT_NOTICE` set, it prints `Press Enter to close.` and waits: an EXIT trap set before
  the listing, so `die` is covered too. A cancelled picker exits 0 at once.

Tests. `wt-functions`, section AA, new cases AA24 on, over the loopback `hc` (`MOCK_APP_LS` written
with the remote home's folder):

- `wt-prompt otherbox <remote repo-feat>` with branch `feature/a`: rc 0; the checkout is made beside
  the remote primary, its HEAD is `repo-feat`'s commit and not the primary's; hc got exactly the
  `exec` record above; `space.select` names otherbox's space with a local space on the same folder
  listed first; it does not wait for Enter.
- A repository outside `~/Code` in the remote home: rc 0, checkout made, space selected.
- The remote config gives `Org/repo` to `thirdbox`: rc 1, `lives on thirdbox, not on`, no checkout, no
  branch, and it waits for Enter.
- The same for Open: `_code_on otherbox <remote repo-feat> dev <remote repo-feat>` with that config: rc
  1, the same refusal, exactly one `hc exec` (the remote `dev` hands nothing over to thirdbox), no
  `open-space` call on either side, nothing selected. The picker holds on that status (below).
- The branch `$META` of AA6 arrives as one argument and no file `x` is made.
- The remote `.zshrc` prints `noise` on standard output: the space is still selected.
- `_WT_NOTICE` from the remote `wt` (a reopen whose mise config is untrusted, as Y does): held.
- A space that never appears, and `MOCK_APP_RC=1` for the selection: rc 0, held.
- `MOCK_HC_EXEC_AFTER_RC=124`: rc 1, `wt-prepare feature/a` in the output, held.
- `_code_on otherbox "<remote>/Code/Org/my repo" dev …`: the space of that folder is selected.

`herdr-app`, after the `--pick` home cases; the stub `hc` gains `exec`, keyed on the program after
`--` (`git`, or `zsh` for a hand-over): it prints `$STUB_DIR/exec-<program>` when that exists (else
`{}`, as now), exits with the number in `$STUB_DIR/exec-<program>-rc` when that exists, and for `zsh`
first moves `$STUB_DIR/ls-after.json`, when that exists, over `$STUB_LS`, so the space appears only
after the hand-over:

- A listed otherbox space on the first row's path: `space.select` names it, only one `hc exec` was
  made, no `space.new`, and a local space on that path is not selected; the same with a config that
  gives the project to this computer.
- No listed space: a second `hc exec --on otherbox --cwd <path>` carrying `dev`, and then
  `space.select` of the otherbox space that appeared after it; not held. The path is
  `…/Org/my répo-feat`, a space and an é in it.
- `hc exec` failing on the listing (and, separately, on the hand-over): non-zero, held
  (`run_held`), hc's own message on screen, nothing selected.
- A picker that exits 130: exit 0, nothing sent after the listing, not held.
- `--on` without `--pick`: refused.
- `wt-app --prompt --on otherbox`, `--prompt --on otherbox ""`, `--on otherbox /r` join the refused
  lists; `wt-app --prompt --on otherbox /r` sends `hc exec --on otherbox --cwd /r` with the branch.

Run: `./tests/run.sh wt-functions herdr-app dev`.

## Task 2: the app

**Depends on:** Task 1 (its two command lines).
**Files:** `dot_config/herdr-app/patches/worktree-actions.js`,
`dot_config/herdr-app/bin/executable_patch-mod`, `dot_config/herdr-app/bin/executable_respaces`
(header comment), `dot_config/herdr-app/mods/popup/main.js`, `dot_config/herdr-app/keys.json.tmpl`;
`tests/herdr-app.test.sh`, `tests/subjects/herdr-app.tsv`,
`tests/fixtures/herdr-app/{menu-stubs,plus.test,newmenu.test}.js`, new
`tests/fixtures/herdr-app/{menu.test,popup.test}.js`.

- [ ] **`checkoutPlan(folder, on)`:** both `git` calls get `{ cwd: folder, on }`. With a machine it also
  needs `exec("/bin/test", ["-x", bin("retire")], { on })` to give 0, else null.
- [ ] **`patch-mod` `menu` edit 4:** one `Promise.all` over the live folder and the space's own (none
  when empty), each the pair `checkout(folder, space.machine)` and `checkoutPlan(folder,
  space.machine)`, a rejection giving nulls. Only after it are the three fields set, together:
  `this.git` and `this.plan` (both, or both null) from the live folder; `this.retirePlan` from the own
  folder when its checkout is `linked`. The comment above the edit says why they are set together.
- [ ] **`worktree()`:** New, and Open when `space.machine`, open the popup copy with
  `props: { wt: plan.top, on: space.machine ?? null, action: args.action }`, then select the space.
  A local Open keeps its tab.
- [ ] **`retire()`:** the target's machine equals the clicked space's (`?? null` on both) and its folder
  is `main`; `space.new` gets `machine: space.machine ?? ""`.
- [ ] **`plusRow`:** on for any space with a folder.
- [ ] **`mods/popup/main.js`:** the overlay copy reads `{ wt, on, action }`. With `on` it shows, from
  `home()`, `bin/wt-app --prompt --on <on> <wt>` for `new` and `bin/open-space --pick --on <on> <wt>`
  for `open`; without, what it shows today. `popup.wt` passes the active space's machine when that
  space has a folder. New command `popup.open`: remote with a folder, the picker popup; otherwise
  `run("terminal.open", { argv: [bin/open-space, "--pick"], name: "open worktree" })`, the key's
  present action.
- [ ] **`keys.json.tmpl`:** `"cmd-shift-o": "popup.open"` under `layout:michael`; `global` unchanged.
- [ ] The header comments of `worktree-actions.js`, `popup/main.js`, `patch-mod` edit 4 and `respaces`
  say what now holds on another machine.

Tests, headless under jsc; `menu-stubs.js` gains `terminals`, `home`, `focused`, `notify`, `hc`,
`nextCommand` and an `exec` a test can script through `globalThis.__herdr.exec`:

- `menu.test.js` (needs the installed app's `menu`; skipped and counted like `newmenu`): the patched
  menu with `export { items };` appended. Over a scripted `exec`: linked remote space → `Rename, New
  worktree, Open worktree, Retire worktree, Close`; main → the same without Retire; local linked → the
  same five; every recorded `exec` of a remote space has `on: "otherbox"`, of a local one none; a
  rejecting `exec`, and `/bin/test` giving 1 → `Rename, Close`; with the last answer withheld the
  list is still `Rename, Close`, and choosing Retire after it runs the tab below.
- `plus.test.js`: the "off" pins become on; `worktree()` on a remote space: New and Open → popup props
  with `on: "otherbox"` and the action, no `tab.new`; Retire with a local space on the main folder
  listed first → `tab.new` in otherbox's, then `space.select` of it; with only the local one →
  `space.new` with `machine: "otherbox"`; Retire on a local space with a remote twin listed first →
  the local one. Off without a folder.
- `newmenu.test.js`: both rows on in a remote space; the action reaches the popup with `on`.
- `popup.test.js`: overlay props → the `hc run` argv of the two commands with `--cwd` home, and
  today's argv with `--cwd` the folder for a local New; `wt` and `open` as commands with a remote, a
  local and a folderless remote active space; no `hc` call carries `--on` before its `--`.
- `keys.json`: `layout:michael` binds `cmd-shift-o` to `popup.open`, and `global` still runs
  `open-space --pick`.

Run: `./tests/run.sh herdr-app`, then `herdr-app check` on the popup mod in a scratch copy if the
sandbox lets it.

## Finish

Run the change as its user will, as far as the sandbox allows (`command chezmoi --source <checkout>
apply --dry-run --verbose`; `patch-mod` on copies of the installed mods); `change-facts`; the full
`./tests/run.sh --changed`; the `sp-architect` whole-branch review; Codex's pre-merge review; the
spec's status; the PR.
