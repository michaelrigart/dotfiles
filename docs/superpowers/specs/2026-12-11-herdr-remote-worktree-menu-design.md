# Remote spaces get the worktree menu

**Status:** Implemented — the pull request from branch `feat/herdr-remote-worktree-menu`; done when 8
is Michael's, after the merge.

**Sign-off:** Michael, 2026-12-11, in the line's own pane: "go", to this spec as presented at `94ff4aa`,
after Codex's spec review `xr-1796947621-d62cab3a` approved it.

**Size:** about 150 lines of non-test code: `dot_config/zsh/functions` 50, `patches/worktree-actions.js`
25, `mods/popup/main.js` 30, `bin/open-space` 15, `bin/patch-mod` 12, `bin/wt-app` 10, `keys.json.tmpl`
and the words in `AGENTS.md` or `README.md` 8. It rests on those files as read at `908d1bc` and on
the "+" menu change (2026-12-03), whose 75 estimated lines became 129. One increment.

**Provisioning:** `herdr-app`

## Summary

A space on another machine gets the worktree items a local one has: New, Open and Retire worktree.
The "+" menu's two rows, Cmd-Shift-G and Cmd-Shift-O get the same.
1. New and Open ask in a popup on your screen, act on that machine, and select the space on your
   screen. Open is a popup there, since a tab of this computer cannot sit in a remote space.
2. Retire runs that machine's own `retire` in a tab there, so every check runs where the checkout is.
3. A machine that is unreachable or lacks our scripts keeps Rename and Close only.
4. Your choice: where a project's home is a different machine than the space's, New and Open create
   and open nothing there; they refuse and name the home. Open still selects a space that is already
   open, and Retire still works, so a left-over line can be finished and removed.
5. While New works, the popup shows one line; the output comes when it is done.

## Mandate

- **Goal.** In herdr-app, a space on another machine offers the worktree items a local space offers.
  Each acts on that machine, and its result shows on the screen Michael is at.
- **Done when.**
  1. The patched menu, run headless, gives a linked checkout's space on another machine Rename, New,
     Open, Retire, Close, and a main checkout's space the same without Retire; a machine whose
     `exec` fails, or that lacks `bin/retire`, gives Rename and Close (`herdr-app` suite).
  2. New worktree on another machine asks for the branch here, runs that machine's `wt` in the
     clicked checkout, and selects the new space here (`wt-functions` suite).
  3. Open worktree lists that machine's checkouts here and selects the chosen one's space, opening it
     there first if it has none (`herdr-app` suite). The exception to 2 and 3, also where 5 repeats
     them: when the project's home is a machine other than the space's, New, and Open of a checkout
     with no space, refuse and name the home instead.
  4. Retire starts `retire` in a tab of that machine's main checkout space, never in a space of
     another machine with the same folder, and brings that tab into view here (`herdr-app` suite).
  5. The "+" menu's two rows, Cmd-Shift-G and Cmd-Shift-O do the same in a remote space with a folder.
  6. Local spaces behave as before: the existing cases pass, except those that pinned the limit.
  7. `./tests/run.sh --changed` passes, Codex's pre-merge review approves, and the PR is open, ready
     for review, assigned to Michael, with its merge state.
  8. After the merge and `chezmoi apply`, Michael tries the menu once on a remote space.
- **May touch.** This repository: `dot_config/herdr-app/`, `dot_config/zsh/functions`, `tests/`,
  `docs/superpowers/`, and the lines of `AGENTS.md` and `README.md` that describe this. This line's
  notes in the vault's `Queue/`. Nothing deployed: `~/.config` is read only.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. `fix/open-main-space` merges first: I rebase, keeping both changes to `open-space`, and run a
     fresh pre-merge round if one had run.
  2. A Herdr update moves a line an edit matches: I bring the edit up to date here.
  3. The code passes 225 lines: I split, the "+" menu and the two keys becoming a second increment.
  4. A review wants live output while New works, or New and Open to follow the project's home instead
     of refusing: declined, as signed in the Summary.

## Why

Michael, 2026-12-11: "When I do the same on a remote machine, I only get: rename, close. Can we get
the same workings on a remote machine as we have on the local one?" Since projects have home
machines (2026-11-30), many of the spaces in the sidebar are remote.

## Measured on 2026-12-11

- The limit is ours: `patch-mod`'s `menu` edit 4 drops the items when `space.machine` is set. Herdr's
  own menu offers them, passing the machine to `exec`'s `on`.
- A tab made from this computer in a remote space, running `close-own-tab`, ran on that machine,
  found itself in that machine's `herdr-app ls` and closed, about a second later. Retire needs both.
- `hc exec --on` answers in 0.08 to 0.19 s, keeps standard output and error apart, exits with the
  program's status, and prints everything only when the program ends.
- `open-space` and `checkout-spaces` see only the spaces of the machine they run on, and
  `space.select` moves only the screen of the app it is sent to.

## Approaches

1. **Ask here, act there, select here (chosen).** The prompt and the picker run on this computer. One
   `hc exec` runs the other machine's own `wt` or `dev`. This computer then selects the space.
2. **Run the prompt on the other machine, in a terminal shown here.** Live output. But `wt` and
   `open-space` there select the space on that machine's screen, and nothing tells this computer
   which space it was, so it needs a second channel back.
3. **Herdr's own worktree dialog,** which handles remote spaces. It makes checkouts outside `wt`
   (no setup hook, lock or agents) and its Remove skips every check of `wt-rm`.

## Design

### The menu (`bin/patch-mod`, `patches/worktree-actions.js`)

Edit 4 stops dropping remote spaces. It passes `space.machine` to `checkout` and to `checkoutPlan`,
which gains the machine as a second parameter. On another machine `checkoutPlan` also requires
`bin/retire` to be executable there (`/bin/test -x`, one `exec`); otherwise it gives null. `$HOME` is
the same on every machine (2026-11-30), so the path is this computer's `appHome()`. Any `exec` that
rejects gives null, and null means no items.

The lookups run together and are stored together, after the last one answers. Remotely they take a
few tenths of a second, so items that came in one by one would move Close away from the pointer and
put Retire under it. They now appear in one step, in which nothing but New takes Close's place.

`worktree()` acts on the space's machine:

- **New and Open:** opens the invisible `popup` copy with `{ wt: plan.top, on: space.machine, action }`
  and selects the clicked space, as New does now. A local Open keeps its tab.
- **Retire:** the target is the space whose folder is the main checkout **and whose machine is the
  clicked space's**; its new tab is shown and the space selected here, as now. Without one,
  `space.new`, which shows what it makes, gets that machine (documented by Herdr; not measured).

`plusRow` is enabled for any active space with a folder.

### The popup (`mods/popup/main.js`, `keys.json.tmpl`)

With a machine, the popup runs, on this computer and from the home folder:

| Action | Command |
|---|---|
| New | `bin/wt-app --prompt --on <machine> <folder>` |
| Open | `bin/open-space --pick --on <machine> <folder>` |

`popup.wt` (Cmd-Shift-G) does this when the active space is remote and has a folder. Cmd-Shift-O in
the `michael` layout becomes `popup.open`, which does the same, and otherwise starts the tab the key
starts today. A remote space without a folder keeps today's behaviour for both keys; the right-click
menu still works there, from its terminal's live folder.

### The scripts (`bin/wt-app`, `bin/open-space`, `dot_config/zsh/functions`)

- `wt-app --prompt [--on <machine> <folder>]` passes the two to `wt-prompt`, which names the machine
  in its prompt and calls `_code_on` instead of `wt`. Any other argument list is still refused.
- `open-space --pick --on <machine> <folder>` reads the checkouts with
  `hc exec --on <machine> --cwd <folder> -- git worktree list --porcelain`. When the chosen
  checkout's space is already in this app's listing it selects it, whatever the project's home: that
  is a click in the sidebar. Otherwise it calls `_code_on`, which checks the home.
  A failure waits for Enter, because the popup would close over its message.
- `_code_on <machine> <folder> <wt|dev> <argument>` prints one line naming the machine, then runs a
  fixed script there in `<folder>`, through `hc exec --timeout 600` and `zsh -ic`, with everything a
  caller passes as positional parameters, never as shell text. The script:
  1. runs `_code_home`; when a rule gives the project another home than that machine, it prints
     `<project> lives on <home>, not on <machine>; nothing was created.` and exits 1;
  2. runs `wt --no-focus <branch>` or `dev --no-focus <path>`, its output on standard error;
  3. prints the opened folder, resolved, and whether `wt` left a notice, as its last line.

  `_code_on` then waits for that machine's space with that folder (`_code_space_wait`) and selects it
  (`_code_focus`). A notice, a failure, or a space that does not appear holds the popup. A time-out
  says that the checkout may exist there unprepared, and to run `wt-prepare <branch>` there.

This covers the dotfiles and any other repository outside `~/Code`, which `_code_wt_handover` does
not: it starts from a project under `~/Code` and in its primary checkout. New here starts in the
clicked checkout, so a new branch starts from that checkout's HEAD, as a local New does.

`_code_space` and `_code_space_wait` take an absolute folder instead of a path under `~/Code`; their
two callers pass `$HOME/Code/…`.

### What can go wrong

| What | What the person sees |
|---|---|
| The machine goes away after the menu opened | New, Open: hc's message, held. Retire: Herdr's error toast |
| The other machine's app window is closed | New: `open-space`'s message, held; the checkout exists. Open: an already listed space is still selected. Retire: refuses before it closes anything |
| The project's home is another machine | New, and Open of a checkout with no space: the refusal above, held |
| Two machines hold the same folder | Every lookup matches machine and folder together |

Retire stays as safe as today: this change only chooses the tab it runs in. `retire`, `wt-rm` and
`checkout-spaces` are not edited.

## Tests

Test first, with `otherbox` and `Org/repo`. Suites: `herdr-app`, `wt-functions`.

- **Menu, headless (new `menu.test.js`):** the patched menu with a scripted `exec`: the item lists of
  done-when 1 and of a local space; `on` is the space's machine in every call; a machine whose `exec`
  rejects; one without `bin/retire`; the list does not change before the last lookup answers.
- **Actions, headless (`plus.test.js`):** for a remote space, New and Open reach the popup with the
  machine; Retire picks the main checkout's space of that machine with a local space on the same
  folder listed first, and selects it; without one, `space.new` carries the machine. The rows are on.
- **Popup, headless (new `popup.test.js`):** the two commands above from the menu's props and from the
  keys; a local Cmd-Shift-O still starts its tab; nothing runs on the other machine.
- **`_code_on` (`wt-functions`, the loopback `hc`):** the branch starts from the folder's HEAD; a
  repository outside `~/Code` works; the remote space is selected and not a local one on the same
  folder; another home is refused with nothing created; a branch name with shell characters stays one
  argument; a notice, a failure and a time-out hold the popup.
- **`open-space --pick --on` (`herdr-app`):** lists the other machine's checkouts; selects a listed
  space without a hand-over, also when the project's home is another machine; hands over otherwise; a failure waits for Enter; a cancelled picker does
  nothing.
- The cases that pinned "off on another machine" now pin the new behaviour. New fixtures get their
  rows in `tests/subjects/`.

## After merge

1. `chezmoi apply` on the machine Michael works at; the respaces guard rebuilds the menus within a
   minute. The other machine needs nothing new: what runs there is already deployed.
2. Done-when 8: right-click a remote worktree space; try New with a throwaway branch, then Open, then
   Retire on that throwaway.
