# The tab bar's "+" menu opens worktrees through `wt`

**Status:** Implemented — the pull request from branch `feat/herdr-plus-menu-wt`; done when 6 is a
look at the deployed app, after the merge

**Sign-off:** Michael, 2026-12-03, in the line's own pane: "I follow your recommendations. go", to the
spec as presented at `81afe4e`, after Codex's spec review `xr-1796331035-9657aec1` approved it.

**Size:** about 75 lines of non-test code: `bin/patch-mod` about 20 (two new edit lists, the
usage line), `bin/respaces` about 17, `patches/worktree-actions.js` about 15,
`mods/respaces-guard/main.js` about 6, `layouts/michael.json` 1, the checklist row 1, and the
words in `AGENTS.md`, `AGENTS.local.md` and `README.md` about 12. It rests on those files as read
at `bb41080` and on PR #72, which changed the same two scripts. One increment. By line count this
is a small change; it has a spec because how the "+" button reaches a changed menu was an open
design choice.

**Provisioning:** `herdr-app`

## Mandate

- **Goal.** In the `michael` layout, the "+" menu's "New worktree…" and "Open worktree…" go
  through `wt`, as the space menu's rows do: New opens the `wt` branch prompt in a popup, Open
  runs `open-space --pick` in a tab. Herdr's own worktree dialog is no longer reachable from the
  "+" menu.
- **Done when.**
  1. `patch-mod` applies its new edits to the installed Herdr 0.1.20 `tabs` and `new-menu` mods,
     each edit matching exactly once, and stops with the usual message when one does not
     (`tests/herdr-app.test.sh`).
  2. `respaces` builds `michael-new-menu` and then `michael-tabs`, after the two existing clones.
     After a run in which any edit fails, the first run on a machine that has only the two old
     clones included, `mods/michael-tabs` exists and opens a menu mod that exists, so the tab
     bar and the "+" menu keep working: with the `wt` rows where the "+" clones were not
     reached, with Herdr's own where the table under "Failure and fallback" says so (same
     suite: the stub makes the clones, an edit is made to fail, the resulting files are read).
  3. The patched menu's two rows call the `wt` actions, and both are greyed out in a space on
     another machine (same suite: the patched menu's `render` run headless with `row` recorded,
     reading each row's fourth and sixth argument).
  4. `michael.json` shows `michael-tabs`; the respaces guard's notices, `AGENTS.md`,
     `AGENTS.local.md`, the README's provisioning step and the `herdr-app` checklist row name the
     new clones.
  5. `./tests/run.sh --changed` passes.
  6. One look, by Michael after the merge, `chezmoi apply` and `respaces`: "+" then "New
     worktree…" shows the `wt` prompt; "+" then "Open worktree…" opens the picker tab.
- **May touch.** This repository: `dot_config/herdr-app/` (not `bin/executable_open-space` or
  `bin/executable_wt-app`, which `chore/retire-herdr-tui` changes), `tests/`, `AGENTS.md`,
  `README.md`, `.chezmoiignore`, `.scripts/machine-checklist.tsv` (the `herdr-app` row only) and
  `docs/superpowers/`; and the queue folder in the vault. Nothing in `~/.config/herdr-app`, which
  is read only: deployed files change at Michael's apply, and running `respaces` for real is his.
- **Increments.** one
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. `feat/herdr-sheet-pane-agents` merges first (it is ahead): I rebase onto main, resolve
     `michael.json` keeping both changes, and run a fresh pre-merge round if one had run.
  2. `chore/retire-herdr-tui` increment a merges first: I rebase; nothing here calls what it
     removes. If its tests moved the lines mine touch in `herdr-app.test.sh`, mine follow.
  3. Herdr updates during the run and moves a line an edit matches: the edit is brought up to
     date on this branch, anchored as narrowly as PR #72 did.
  4. A review asks for the guard to run `respaces` when a clone is missing, or for `respaces` to
     go on after a failed edit: declined, you chose against the first and the second is outside
     the goal; recorded as a possible follow-up.
  5. A review prefers replacing each row's whole line over the narrow edit below: declined, a
     whole-line anchor breaks on any change Herdr makes to that line.
  6. The suite cannot run the row helper headless with the stubs it has: the stub file gains the
     missing names; no new test runner.

## Decisions made without you

1. **The Open row's anchor, as written.** The table under "The edits" showed the Open row's
   label with a literal ellipsis; Herdr's source spells it with the escape `\u2026`, which the
   sentence beside it already said. Options: leave the table and let the plan carry the right
   spelling, or correct the table. Taken: the table is corrected (2026-12-03, found by Codex's
   plan review `xr-1796335912-64cbfeaf`), because the spec is what a later fix line reads. It
   changes nothing that is built. To reverse: nothing to reverse.
2. **Subject-map rows.** The Tests section said the subject map needs no new row. The tests the
   same section asks for load three new fixture files and read the machine checklist, and
   `tests/AGENTS.md` requires a row for each. Options: fold the tests into existing fixture
   files to keep the sentence true, or add the rows. Taken: the rows are added and the
   sentence corrected (2026-12-03), because the repository rule outranks the sentence and
   separate fixtures keep the tests readable. To reverse: nothing to reverse.
3. **A fourth `new-menu` entry that changes nothing.** The final review showed that the two row
   edits rely on Herdr's `row(id, icon, name, action, hint = "", enabled = true)` reading six
   arguments in that order, and that no edit would stop if Herdr changed that line: the rows
   would break with `respaces` reporting success. Options: accept it; or add an entry to the
   `new-menu` list that matches that signature line once and replaces it with itself, as the
   `gitTail` digest guards the sidebar. Taken: the entry is added as edit 4 (2026-12-03), so a
   changed signature stops `patch-mod` with the usual message and the "+" menu falls back to
   Herdr's. It is one more line a Herdr update can break, loudly. To reverse: delete the entry
   and its test.
4. **`respaces` puts a clone back when its replacement is not made.** Codex's pre-merge review
   (`xr-1796339088-bc800cc3`) showed that `clone` moves the earlier clone aside before
   `mod.clone`, so an app that closes mid-run leaves the layout naming a tab bar that is gone.
   That was already so for the sidebar. Options: leave it and reword the comment; or restore
   the earlier clone when the new one is not there. Taken: the restore (2026-12-03), for all
   four clones, because the spec's promise is a tab bar that never disappears. The run still
   ends non-zero. A clone counts as made only when its `main.js` is there: what a failed
   attempt left is set aside, the seed asks for `main.js` too, and the failure names the clone
   on stderr, so the guard's notice says which one (Codex `xr-1796340544-2ed8ef90` and the
   second whole-branch review). To reverse: drop the restore in `clone` and its test cases.
5. **A missing `new-menu` or `tabs` mod fails the suite.** With the app installed, the patch
   checks ran only when all four shipped mods were present, so a Herdr update that renamed one
   would have skipped them. Taken: the checks are gated on the two mods that mean "the app is
   installed" (`menu`, `spaces`), as before this change (2026-12-03). To reverse: gate on four.
6. **Size: 129 lines against 75 estimated, not split.** `change-facts` on the final branch counts
   129 lines of non-test code, 72% over the estimate, where half again over calls for a split.
   The growth is decisions 3 and 4 (the signature entry, `clone`'s restore and its message) and
   comments brought up to date. Options: (a) a first pull request with `clone`'s restore for the
   two clones `main` already has, and this one stacked on it; (b) this one first and the restore
   after it, which would leave done-when 2 untrue in between; (c) one pull request. Taken: (c)
   (2026-12-04). The split exists to keep each merge small enough to read, and the whole is
   under the 150 lines of a small change; (a) is possible, and costs a second line, a held
   stacked pull request, a second merge and a further review round for about 40 lines.
   To reverse: before merging, ask for (a); the restore is the `clone` function of
   `bin/respaces` with its cases in the suite, and moves out as one commit.

## Why

Michael, 2026-12-03, on the improvements proposed after Herdr 0.1.20: "I sometimes use the "+"
tab menu so do that as well." The space menu's worktree rows already go through `wt`
(`michael-menu`); the "+" menu's still open Herdr's own dialog, which makes a checkout under
`~/.herdr/worktrees` with none of what `wt` sets up.

## What recon settled

- The "+" button is in Herdr's `tabs` mod (`main.js` line 150), which opens the mod `new-menu` by
  name. `new-menu`'s last two rows open the `worktree` mod as a dialog.
- Nothing reroutes that button without a clone: the layout root has `terminal_menu` and `toast`
  and no field for this menu, `keys.json` binds keys only, and a shipped mod that is edited is
  restored at the next start (Herdr's `AGENTS.md`, "Herdr's own layouts and mods are read-only").
  So `tabs` is cloned with one edit, and `michael.json` shows the clone.
- The `tabs` file has not changed since 2026-11-15; `new-menu` changed in 0.1.20.
- In the "+" menu the space is always the active one. So the rows need no git lookup before they
  run, unlike the space menu, which can act on a space that is not shown: the folder is the
  space's own, as it is for `popup.wt` (Cmd-Shift-G).
- `mod.clone` rewrites a mod's own asset paths, so the clone of `tabs` keeps its window-button
  icons.
- The `herdr-app` checklist row verifies that the two existing clones exist.

## Design

### Two more clones

`bin/respaces` builds four clones, in this order: `michael-menu`, `michael-spaces`,
`michael-new-menu` (of `new-menu`), `michael-tabs` (of `tabs`). The new ones come last, so a "+"
menu edit that no longer matches never keeps the sidebar's clones from being rebuilt, and the
menu comes before the tab bar that opens it. `respaces` still stops at the first failure. Each
new clone gets the same steps as the old ones: clone, copy what it imports, `patch-mod`,
`herdr-app check`. `michael-new-menu` gets a copy of `patches/worktree-actions.js`, as
`michael-menu` does.

Before the first clone or edit, `respaces` seeds the tab bar: when `mods/michael-tabs` does not
exist, it clones `tabs` to it, unpatched. The layout names that mod, so it must exist whatever
fails later; a plain one opens Herdr's `new-menu`. This matters on the first run after this
change, where an earlier failure would otherwise end the run before the clone is ever made.
The seed comes after the check that the app is reachable, like every clone.

The clones are generated, never added to chezmoi, and already covered by the ignore rule for
`mods/`; only the comment in `.chezmoiignore` that lists them changes, if it names them.

### The edits (`bin/patch-mod`)

`patch-mod` takes `new-menu` and `tabs` as well as `menu` and `spaces`. Each edit must match
exactly once, as now.

`tabs`, one edit:

| Match | Becomes |
|---|---|
| `openOverlay({ mod: "new-menu", kind: "popup"` | `openOverlay({ mod: "michael-new-menu", kind: "popup"` |

`new-menu`, three edits:

| Match | Becomes |
|---|---|
| `} from "herdr";\n` | the same, then `import { plusRow } from "./worktree-actions.js";\n` |
| `"New worktree…", () => openOverlay(` | `"New worktree…", ...plusRow("new", space), () => openOverlay(` |
| `"Open worktree\u2026", () => openOverlay(` (the six-character escape, as Herdr writes it) | `"Open worktree\u2026", ...plusRow("open", space), () => openOverlay(` |

The menu's `row(id, icon, name, action, hint, enabled)` reads six arguments. `plusRow` returns
the last three, so Herdr's own action, hint and enabled flag follow as a seventh to ninth
argument that `row` never reads. This keeps each match to the row's label and the call it
opens: a change to the dialog's size or props, as 0.1.20 made elsewhere, does not break it. The
edit's comment in `patch-mod` says so.

### The row helper (`patches/worktree-actions.js`)

```js
// A "+" menu row: [action, hint, enabled] for row(). The space is the active one, so its own
// folder is the checkout and nothing is looked up. Off on another machine: the scripts are not there.
export function plusRow(action, space) {
  const here = Boolean(space && !space.machine && space.folder);
  return [() => worktree({ space: space.id, action }, { top: space.folder }), "", here];
}
```

It reuses `worktree()`, so New and Open do exactly what the space menu's rows do: New opens the
invisible `popup` copy with `props.wt` (which runs `wt-app --prompt` in a dialog), Open runs
`bin/open-space --pick` in a tab named "open worktree". Nothing waits: the menu closes itself
before the action runs, and an overlay's unfinished tasks end with it. In a folder that is not a
repository the rows stay enabled and `wt` or `open-space` says so, as their keys do today. The
file's header comment names both clones.

### The layout, the guard, the words

- `layouts/michael.json`: the `tabs` block's `"mod": "tabs"` becomes `"mod": "michael-tabs"`.
- `mods/respaces-guard/main.js`: the success notice and the plain-version sentence name the "+"
  menu and tab bar with the sidebar and space menu; the header comment names four clones.
- `AGENTS.md`, `dot_config/herdr-app/AGENTS.local.md`, `README.md` step 10 and the comments at the
  top of `respaces` and `patch-mod` name the four clones.
- `.scripts/machine-checklist.tsv`, row `herdr-app`: the verify also requires
  `mods/michael-new-menu` and `mods/michael-tabs`.

### Failure and fallback

| What fails | What the person sees |
|---|---|
| A `menu` or `spaces` edit no longer matches | As today for the sidebar. The run ends before the new clones: an earlier `michael-tabs` and `michael-new-menu` stay; on the first run the seeded plain `michael-tabs` opens Herdr's `new-menu`. |
| A `new-menu` edit no longer matches | The guard's notice; `michael-new-menu` is a plain clone, so the "+" menu shows Herdr's rows and dialog. `michael-tabs` is not rebuilt: the earlier one stays and opens that plain clone, or on the first run the seeded plain one opens Herdr's `new-menu`. |
| The `tabs` edit no longer matches | The guard's notice; `michael-tabs` is a plain clone and opens Herdr's `new-menu`. |
| `chezmoi apply` ran and `respaces` has not | The layout names `michael-tabs`, which does not exist yet: the tab bar is empty until `respaces` runs. Accepted by Michael (2026-12-03); the PR gives the two commands together. |

### Other lines

- `chore/retire-herdr-tui` (spec `docs/superpowers/specs/2026-12-03-retire-herdr-tui-design.md`
  on its branch): it moves `codex-pane-command` under `herdr-app/`, changes `bin/open-space` and
  reduces `bin/wt-app` to `--prompt`. This change calls `open-space --pick` and, through
  `mods/popup`, `wt-app --prompt`, both of which that spec keeps; it edits neither script.
- `feat/herdr-sheet-pane-agents` changes the pane header and agents blocks of `michael.json`;
  this change edits one line in the `tabs` block. Whichever merges second rebases; the driver
  expects it to be this line.

## Tests

In `tests/herdr-app.test.sh`, test first:

- The loop that applies `patch-mod` to the shipped mods also covers `new-menu` and `tabs`, and
  the skip count for a machine without the app follows.
- The patched `tabs` names `michael-new-menu` and no longer opens `new-menu`; the patched
  `new-menu` holds both `plusRow` calls and the import.
- A `new-menu` copy with a row's label changed stops `patch-mod`, unpatched, with `matches 0
  times`.
- `plusRow`, run headless as `rows.js` is: enabled for a local space with a folder, off for a
  space on another machine and for none; the action reaches the popup overlay for `new` and
  `tab.new` with `open-space --pick` for `open`.
- The patched `new-menu`, run headless with its imports pointed at stubs and `row` recorded: for
  the rows `worktree` and `worktree-open`, the fourth argument is `plusRow`'s action (running it
  reaches the popup overlay, or `tab.new` with `open-space --pick`, and never the `worktree`
  dialog) and the sixth is false in a space on another machine and true in a local one. This
  pins where the spread lands, which the text alone does not. It needs the installed app's mod
  and is skipped with the other patch checks without it.
- `respaces` against the stub, which now makes a clone's folder from the shipped mod: four
  patched clones in the order above after a clean run, and no clone when the app is not
  reachable (the existing cases, extended).
- A failed rebuild, with one of the stub's shipped mods changed so an edit misses: `respaces`
  exits non-zero, and afterwards `mods/michael-tabs/main.js` exists and the menu mod it opens exists.
  Three cases. From only the two old clones, with the miss in `menu`, the first edit of the
  run: the seeded plain `michael-tabs` exists and opens `new-menu`, which pins the seed before
  every edit. From only the two old clones, with the miss in `new-menu`: the same result. With
  all four present from an earlier run and the miss in `new-menu`: the earlier `michael-tabs`
  opens the now plain `michael-new-menu`. A fourth, with all four present and the miss in
  `spaces`: both "+" clones are untouched and still patched.
- The deployed layout fixture names `michael-tabs`.

The subject map `tests/subjects/herdr-app.tsv` gains a row for each file the suite newly loads:
the three test fixtures and `.scripts/machine-checklist.tsv` (decision 2 under "Decisions made
without you").

## After merge

1. `chezmoi apply`
2. `~/.config/herdr-app/bin/respaces` with the app's window open, straight after: the tab bar is
   empty between the two.
3. Done-when 6: one look at both rows.

On another machine already set up, the same two commands. A new machine gets the clones from the
README's step 10.
