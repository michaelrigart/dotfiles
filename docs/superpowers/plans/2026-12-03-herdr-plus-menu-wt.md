# The "+" menu's worktree rows through `wt`: implementation plan

> **For agentic workers:** run by its controller with the `plan-run` skill. Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** In the `michael` layout the "+" menu's New worktree and Open worktree rows run the `wt`
actions, through two more clones that `bin/respaces` builds.

**Architecture:** `bin/patch-mod` learns two more mods (`new-menu`, three edits; `tabs`, one).
`patches/worktree-actions.js` gains `plusRow`, which the patched menu spreads into its rows.
`bin/respaces` seeds a plain `michael-tabs`, then builds four clones in a fixed order. The layout
shows `michael-tabs`.

**Tech stack:** zsh (`respaces`, the suite), Python 3 (`patch-mod`), JavaScript modules run under
JavaScriptCore `jsc` in tests, `jq`.

**Spec:** `docs/superpowers/specs/2026-12-03-herdr-plus-menu-wt-design.md` (signed at `20731d3`).
Read its Design, Failure and fallback, and Tests sections before a task.

## Global constraints

- Edit only this checkout (`~/.local/share/chezmoi-feat-herdr-plus-menu-wt`). Nothing under
  `~/.config/herdr-app` is written; Herdr's files there are read as data.
- Do not edit `dot_config/herdr-app/bin/executable_open-space` or `executable_wt-app`.
- Each `patch-mod` edit matches exactly once; anchors are the ones in the spec's tables, verbatim.
- Clone names: `michael-new-menu`, `michael-tabs`. Build order: `michael-menu`, `michael-spaces`,
  `michael-new-menu`, `michael-tabs`.
- Read `tests/AGENTS.md` before touching `tests/`. Execute suites (`./tests/run.sh herdr-app`),
  never with an interpreter prefix. Run only the suites for what you changed, never the full
  suite. Report totals as passed/total.
- No explanatory comments beyond the surrounding style; no license headers; no agent attribution.
- Implementers do not commit; the controller commits each task.

## Review focus

1. First run on a machine with only the two old clones and a failing `menu` edit: `michael-tabs`
   must exist afterwards (Task 2, case a).
2. A space on another machine: both rows off, and the action never runs a local script (Task 1).
3. No active space (`space` undefined): `plusRow` must not throw while the menu renders (Task 1).
4. Herdr changes a row's label: `patch-mod` stops and leaves the file as it was (Task 1).
5. `mod.clone` refuses an existing destination: the seed must not run when `michael-tabs` exists,
   and the later rebuild must still move the seeded one aside (Task 2, clean run from two clones).

---

### Task 1: the edits and the row helper

**Depends on:** none

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_patch-mod`
- Modify: `dot_config/herdr-app/patches/worktree-actions.js`
- Modify: `tests/herdr-app.test.sh` (the `respaces` patch-mod block and the `jsc` block)
- Create: `tests/fixtures/herdr-app/menu-stubs.js`, `tests/fixtures/herdr-app/plus.test.js`,
  `tests/fixtures/herdr-app/newmenu.test.js`
- Modify: `tests/subjects/herdr-app.tsv` (a row per new fixture file, as the existing fixture rows)

**Interfaces:**
- Produces: `patch-mod <menu|spaces|new-menu|tabs> <mod folder>`; failure message unchanged in
  shape (`respaces: <mod> edit <n> matches <k> times in Herdr's <mod> mod, not once; …`).
- Produces: `export function plusRow(action, space)` in `worktree-actions.js`, returning
  `[actionFn, "", enabled]`; `enabled` is `Boolean(space && !space.machine && space.folder)`;
  `actionFn` calls `worktree({ space: space.id, action }, { top: space.folder })`. It must not
  read `space.id` until `actionFn` runs.

- [ ] **Step 1: failing tests.** In the patch-mod block of `tests/herdr-app.test.sh`:
  - the condition and the apply loop also cover `new-menu` and `tabs` (`applies`, `changed it`);
  - patched `tabs`: `grep -qF 'mod: "michael-new-menu", kind: "popup"'` and no
    `mod: "new-menu"` left;
  - patched `new-menu`: contains `import { plusRow } from "./worktree-actions.js";`,
    `"New worktree…", ...plusRow("new", space), () => openOverlay(` and
    `"Open worktree…", ...plusRow("open", space), () => openOverlay(` (the six characters
    `…` literally, as in Herdr's file);
  - a `new-menu` copy with `New worktree…` replaced by `New worktree` : exit non-zero, file
    unchanged (`cmp`), output has `new-menu edit 2 matches 0 times`;
  - the skip count for a machine without the app follows the number of checks added.

  In the `jsc` block, two new tests, each printing `  PASS:`/`  FAIL:` lines and counted as the
  existing four are:
  - `plus.test.js` imports `plusRow` from a copy of `worktree-actions.js` whose `"herdr"` import
    points at `menu-stubs.js`. Asserts: enabled true for `{id:"s1", folder:"/r"}`; false for
    `{id:"s1", folder:"/r", machine:"otherbox"}`, for `{id:"s1"}` and for `undefined` (no throw);
    hint is `""`; the `new` action records one `openOverlay` with `mod: "popup"`,
    `props.wt === "/r"` and a `space.select` of `s1`; the `open` action records `tab.new` with
    `space: "s1"`, `folder: "/r"`, `argv` ending `/bin/open-space`, `--pick`; neither records an
    overlay with `mod: "worktree"`.
  - `newmenu.test.js` runs only when the installed `new-menu/main.js` exists (skipped with a
    count otherwise): the suite copies it to scratch, patches it with `patch-mod`, points its
    three imports at `menu-stubs.js`, and puts the stubbed `worktree-actions.js` beside it. The
    test makes the default-exported class's instance without `init`, sets `agents = []`,
    replaces `row` with a recorder, calls `render()` once with a local active space and once
    with one on `otherbox`. Asserts for ids `worktree` and `worktree-open`: argument 4 is a
    function whose call records the popup overlay (`new`) or `tab.new` with `open-space`
    (`open`) and no `mod: "worktree"` overlay; argument 6 is `true` locally and `false` on
    `otherbox`.

  `menu-stubs.js` exports every name the two modules import from `gpui-kit`, `gpui-base` and
  `herdr`: a `View` class, element builders returning one chainable `Proxy` (any method returns
  it; `when(c, f)` calls `f` when `c`), and `herdr` functions reading and recording on
  `globalThis.__herdr` (`spaces`, `panes`, `keys`, `window`, `theme`, `props`, `shared`,
  `appHome` returning `/app`; `run`, `openOverlay`, `closeOverlay`, `setShared`, `exec`,
  `knownAgents` recording their arguments).
- [ ] **Step 2:** run `./tests/run.sh herdr-app`; the new checks fail, the old ones pass.
- [ ] **Step 3: `patch-mod`.** Accept `new-menu` and `tabs`; add their edit lists exactly as the
  spec's two tables, each with a one-line comment in the file's numbered style (the `new-menu`
  row comment says Herdr's own action, hint and flag follow as arguments `row` never reads).
  Update the usage string and the header comment.
- [ ] **Step 4: `plusRow`** in `worktree-actions.js`, with the comment from the spec; the header
  comment names both clones.
- [ ] **Step 5:** `./tests/run.sh herdr-app` passes. Revert check: undo Step 3's `new-menu`
  list, see the new checks fail, restore.

### Task 2: `respaces` builds four clones, seeded

**Depends on:** Task 1 (`patch-mod new-menu|tabs`, `plusRow` in the copied file)

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_respaces`
- Modify: `tests/fixtures/herdr-app/stubs/herdr-app`
- Modify: `tests/herdr-app.test.sh` (the `respaces` cases near the end)

**Interfaces:**
- Consumes: `patch-mod <kind> <folder>` from Task 1.
- Produces: stub behaviour: with `$STUB_SHIPPED` set, `herdr-app do mod.clone '{"name":N,"as":A}'`
  copies `$STUB_SHIPPED/N` to `$HERDR_APP_HOME/mods/A`, and prints `{"error":…}` and exits 1 when
  the destination exists or the source is missing; without `$STUB_SHIPPED` it answers `{}` as now.

- [ ] **Step 1: failing tests.** A helper builds a world for `respaces`: `$HERDR_APP_HOME/patches`
  holds the rendered `patches/*.js`; `$STUB_SHIPPED` holds copies of the installed `menu`,
  `spaces`, `new-menu` and `tabs` folders' `main.js`. The cases need the installed mods and are
  skipped with a count without them. `opens()` reads which menu mod a `michael-tabs/main.js`
  opens (`michael-new-menu` or `new-menu`).
  - clean run from nothing: exit 0; the log's `mod.clone` lines are, in order, `tabs` as
    `michael-tabs` (the seed), then `menu`, `spaces`, `new-menu`, `tabs`; all four clones are
    patched (`michael-tabs` opens `michael-new-menu`; `michael-new-menu/worktree-actions.js`
    exists and its `main.js` holds `plusRow`).
  - clean run with `michael-tabs` already present: no seed (exactly four `mod.clone` lines).
  - failure a: only `michael-menu` and `michael-spaces` present, `$STUB_SHIPPED/menu/main.js`
    with its `function items(p, git) {` line removed: exit non-zero; `michael-tabs/main.js`
    exists and opens `new-menu`.
  - failure b: the same start, the miss in `new-menu` (label changed as in Task 1): exit
    non-zero; `michael-tabs` exists and opens `new-menu`; `michael-new-menu/main.js` exists and
    has no `plusRow`.
  - failure c: all four present from a clean run, then the miss in `new-menu`: exit non-zero;
    `michael-tabs` opens `michael-new-menu`, whose `main.js` exists without `plusRow`.
  - failure d: all four present, the miss in `spaces` (the `} from "herdr";` line removed):
    exit non-zero; `michael-new-menu` still holds `plusRow` and `michael-tabs` still opens it.
  - the two existing cases (app not reachable, lock held) still make no `mod.clone`.
- [ ] **Step 2:** run `./tests/run.sh herdr-app`; the new cases fail.
- [ ] **Step 3: the stub** as in Interfaces.
- [ ] **Step 4: `respaces`.** After the reachability check and before the first clone: when
  `$home/mods/michael-tabs` is not a directory, `clone tabs michael-tabs`. After the
  `michael-spaces` block: `michael-new-menu` (clone `new-menu`, copy
  `patches/worktree-actions.js`, `patch-mod new-menu`, `herdr-app check`), then `michael-tabs`
  (clone `tabs`, `patch-mod tabs`, `herdr-app check`). Rewrite the header comment for four
  clones, the order and the seed.
- [ ] **Step 5:** `./tests/run.sh herdr-app` passes. Revert check: move the seed below the
  `michael-menu` block, see failure a fail, restore.

### Task 3: the layout, the guard, the words

**Depends on:** Task 2 (same suite file; no interface)

**Files:**
- Modify: `dot_config/herdr-app/layouts/michael.json` (the `tabs` block's `content.mod`)
- Modify: `dot_config/herdr-app/mods/respaces-guard/main.js`
- Modify: `dot_config/herdr-app/AGENTS.local.md`, `AGENTS.md`, `README.md` (step 10)
- Modify: `.scripts/machine-checklist.tsv` (row `herdr-app`: text and verify)
- Modify: `.chezmoiignore` only if a comment there names the clones
- Modify: `tests/herdr-app.test.sh`; any suite that pins the changed words or row

- [ ] **Step 1: failing tests** in `tests/herdr-app.test.sh`:
  - `jq -e '[.. | objects | select(.id? == "tabs")][0].content.mod == "michael-tabs"'` on the
    rendered `layouts/michael.json`;
  - every mod the rendered layout names with a `michael-` prefix is one `respaces` builds
    (compare against the `as` names in the clean run's log from Task 2);
  - the checklist row `herdr-app` verify names all four clone folders (`grep` on the row).
- [ ] **Step 2:** run `./tests/run.sh herdr-app`; they fail.
- [ ] **Step 3:** make the edits. Guard: the header comment names four clones; the success
  title reads `Herdr ${version}: the michael-* clones rebuilt`; the plain-version sentence reads
  ` The space menu, sidebar, "+" menu or tab bar are Herdr's plain versions until bin/patch-mod
  is updated; ask Claude to do it.` Words: `AGENTS.md`'s herdr-app rule, `AGENTS.local.md`'s
  clone bullet and README step 10 name `michael-new-menu` and `michael-tabs` with the two
  existing clones, in the files' own style and line width.
- [ ] **Step 4:** find suites that pin what changed: `rg -l 'michael-menu|michael-spaces|herdr-app' tests/*.test.sh tests/fixtures/test-audit`
  and run each by name with `./tests/run.sh <names>` (at least `herdr-app`, `provisioning`,
  `provision`, `agent-instructions`); bring a pinned text up to date, never weaken an assertion.
- [ ] **Step 5:** all of them pass. Preview: `command chezmoi --source <checkout> cat
  ~/.config/herdr-app/layouts/michael.json` shows `michael-tabs`.
