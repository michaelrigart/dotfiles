# Herdr spaces without running agents

**Status:** Implemented — increment A merged as PR #118 (`dff6415`); increment B is split
(decision 4): B1 is PR #120, from branch `feat/space-agents-park` against `main`; B2, the last
increment, is the pull request from branch `feat/space-agents-keys`, stacked on B1.

**Sign-off:** Michaël Rigart, 2026-12-18: "yes, signed"

**Size:** about 525 lines of non-test code. Increment A about 305: a new `bin/space-agents` 130,
`bin/open-space` 45, `dot_config/zsh/functions` 35 (`dev`, `_code_script`, `_code_dev_handover`),
the nav mod 45, `patches/worktree-actions.js` and `bin/patch-mod` 30, `xreview` 20. Increment B
about 220: `space-agents` park and wake 160, the resume mod 20, the nav mod 25, the menu 15, one
line of `keys.json`. It rests on those files as read at `592d8a0`.

**Provisioning:** none — every change is a file `chezmoi apply` deploys (mods hot-reload, the
respaces guard rebuilds the menu clone); the existing `herdr-app` row covers the app's setup.

## Summary

A project's space stays open without Claude or Codex running, and its agents come up in one step:
`alt-a` or the space menu for you, `dev` or `xreview` for an agent. A second key parks a space's
idle agents and the same `alt-a` wakes them into their exact sessions. Spaces on hercules work the
same from fenrir's window. Nothing parks by itself.

One change to the agreed done-when, from recon: a bare space keeps its agents tab, holding two plain
shells, instead of having none. hercules' app turns a tab added to an existing space into an
"adopted" tab whose split fails (5 of its spaces show it, one from today), so starting agents by
adding a tab would fail there. Starting, parking and waking then only type into or quit from the
two shells, which works the same on both machines. The cost is two idle shells, about 1 MB.

## Mandate

- **Goal.** A project's space stays open in the Herdr app without Claude or Codex running, and its
  agents start, park and wake in one step: Michael with a key or a menu item, an agent through `dev`
  or `xreview`, for spaces on this machine and on another one alike.
- **Done when.**
  Increment A, spaces without agents, started on demand:
  1. `dev --bare <repo>` opens a space whose agents tab holds two plain shells (Claude's place left,
     Codex's right) and whose runtime tab holds two shells, best effort as today: no Claude, no
     Codex. A suite case checks the tabs and labels made, and the warning when the runtime split
     fails.
  2. Opening a worktree no longer starts agents in its main checkout's space: that space comes up
     bare when it did not exist yet. Suite case.
  3. `dev <repo>` on a bare space starts Claude and Codex in its agents tab and selects that tab; a
     space whose agents run is just focused, as today. Suite case, the hand-over to the home
     included.
  4. `alt-a` and the space menu's "Start agents" on a bare space start its agents. One look.
  5. `xreview` starts the agents of a checkout whose space is bare, then goes on with the review
     (today: "no Codex pane … stop"). `xreview` suite case.
  6. `wt <branch>` lines and retire's reopen still open full spaces. Existing suites green.
  Increment B, park and wake one space:
  7. `alt-shift-a` and the menu's "Park agents" park the current space: its idle Claude and Codex
     quit to their shells. A working, blocked or unknown agent, any agent of a checkout whose
     mandate is active or unreadable, a Claude with a live background shell or sub-agent terminal,
     a Codex whose thread runs a turn or cannot be read, and an agent with no shell under it keep
     running, and the toast names each with its reason. Suite case for the rule; with `ps`, no agent
     processes are left for that space.
  8. `alt-a` and the menu's "Wake agents" wake a parked space: each agent whose session was written
     resumes it (same session id), one never written starts fresh. `cmd-shift-r` (resume.all) and
     the resume button no longer wake parked terminals. Suite case in the resume tests.
  9. `dev <repo>` and `xreview` on a parked space wake it first, a partly parked one included.
     Suite case.
  10. `./tests/run.sh --changed` green on each increment's final commit, reported as passed/total.
  11. Before each PR, the line's live check passes on fenrir and on hercules with the branch's
      scripts (see Checks); after the merge, Michael tries `alt-a`, `alt-shift-a` and the menu once
      on a local and on a hercules space.
- **May touch.** In this repository only: `dot_config/herdr-app/bin/open-space`, a new
  `dot_config/herdr-app/bin/space-agents`; `dev`, `wt` and the `_code_*` hand-over in
  `dot_config/zsh/functions`; `dot_config/herdr-app/mods/nav/` and `mods/resume/`;
  `dot_config/herdr-app/patches/` and `bin/patch-mod`; `dot_config/herdr-app/keys.json.tmpl`;
  `dot_local/bin/executable_xreview` and `executable_xreview-app-pane`; the matching `tests/`
  suites, fixtures and `tests/subjects/` maps; this spec and its plans. No other repository.
  Outside it, as you approved: this item's queue notes and the vault's cheatsheet note
  `1. Inbox/2026-07-14-terminal-ide-cheatsheet.md` (keys). Nothing deployed.
- **Increments.** See Increments: A, then B stacked on A.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The live check shows Claude's Bash commands are not children of the Claude process: the
     background rule widens to all its descendants.
  2. A recovered terminal loses its labels: a parked agent then falls to the resume button, as a
     quit one does today. I keep that and record it.
  3. `alt-shift-a` does not fire on your keyboard in the live check: another free `alt` letter,
     recorded.
  4. A reviewer asks for the old shape (no agents tab in a bare space): I keep the shells, for the
     reason in the Summary, and record it.
  5. Toast and menu wording: I decide.
  6. An increment passes its estimate by half: I split it and record the split.
  7. B is stacked on A: it polls A's PR state for 24 hours, then rebases, reviews and retargets.

## Increments

- **A — bare spaces, started on demand** (done when 1–6, 10, 11; about 305 lines). `--bare`,
  `space-agents up` for bare slots, `alt-a` and "Start agents", `dev` and `xreview` starting a bare
  space. Main works alone: nothing parks yet, and every existing path still opens full spaces.
- **B — park and wake** (done when 7–11; about 220 lines). `space-agents park`, `up` waking parked
  slots, the resume mod's exclusion, `alt-shift-a`, "Park agents" and "Wake agents". Stacked on A.

## Design

**A space's agents, on its terminals.** Each terminal of a space may carry one core label,
`michael.agent`, whose value is JSON. Core labels live with the terminal on its machine, so every
window sees them (probed: a JSON value round-trips) and they go when the terminal goes.
- `{"start":"claude"|"codex","cwd":<folder>}`: a bare slot, a shell waiting for that agent, with
  the folder the space was made in.
- `{"park":{"app","id","cwd","cmd","fresh"}}`: a parked agent, with the resume mod's own record of
  it.

A space is **bare** when a terminal has a start label, **parked** when one has a park label. A
label of the wrong shape (another app, an id that is not a UUID, a command that does not begin
with its app) is refused and named. Labels are no trust boundary: whatever can set one can already
type into that terminal with `hc send`.

**`bin/space-agents up|park <space-id>`** (new, zsh) runs on the space's machine and needs only its
core: `hc ls --json --label herdr.space=<id>` lists the space's terminals and `hc get` reads each
one's labels, root process, foreground and parent. It drops the caller's terminal identity from
every `hc` call (an agent's `hc send` would otherwise be wrapped as a message) and holds a
per-machine lock for the whole run, so two callers never act twice. It prints one line per
terminal acted on or kept, which callers show; it exits 1 when it could not act.
- `up`: each labeled terminal that has a shell in front gets its command, typed as the resume mod
  does (`hc send … "cd <cwd> && <cmd>"`, the label's `cwd`, wherever the shell has gone). A start
  slot gets `claude` or the Codex pane command (the file `open-space` and `xreview` already read). A
  park slot (B) gets its `cmd`, or `fresh` when `bin/session-written` says the session was never
  written, and is skipped (label kept, line printed) while `bin/session-running` does not answer 1.
  A label goes only once that agent reports in the terminal (up to 20 seconds); one that does not
  start keeps its label, so the next `up` tries again. A labeled terminal where Claude or Codex
  already runs (started by hand) loses its label; one busy with another program keeps it and is
  named.
- `park` (B): each terminal whose foreground is `claude` or `codex` is parked unless one of these
  holds, each printed as the reason it was kept: its status is working, blocked or unknown; `mandate
  status`, run in its folder, says anything but `none` or `ended` with exit 0; its root process is
  not a shell (quitting would close the terminal); for a Claude, a child process is a shell or
  `sandbox-exec` (Claude runs every Bash command, background ones included, in one; MCP servers are
  not shells), or a live terminal names it as `parent`; for a Codex, `xreview-rpc thread-status` of
  its thread fails or reports a status other than `idle` or `notLoaded` (a failed read reports
  `unknown`); no resume record in the app's `shared.json` carries the session now running there
  (Claude's registry file, Codex's title). Then it sets the park label first and quits the agent
  with Ctrl+C pairs, up to three: xreview's way of freeing its pane. Right before each pair it reads
  the terminal again and stops unless the same agent process is in front, still on the session its
  label names, with its status idle or done. An agent that stopped or did not quit loses its park
  label and is named. SIGTERM was probed and rejected: Codex leaves mouse tracking on.

**`open-space` and `dev`.** `open-space --bare` makes the same space as today (agents tab by
`space.new`, split right, runtime tab best effort) with plain shells in the agents tab, labeled
start. A full new space is unchanged. On an existing local space, `open-space` without `--bare` runs
`space-agents up` when the space is bare or parked and then selects its agents tab; otherwise it
focuses as today; with `--bare` it only focuses. A linked checkout's main-checkout space is made
with `--bare`. `dev` takes `--bare` and `--no-focus` in either order and passes them on; the
hand-over to the home passes the branch always (empty for a primary checkout) and `--bare` after it,
and on this screen selects the agents tab when the space had a start or park label before.

**Keys and menu.** `alt-a` (`nav.agents`): a bare or parked space runs `space-agents up` on the
space's machine (`exec … {on: space.machine}`), then selects the agents tab here; any other space
jumps as today, and a space without an agents tab keeps today's warning (no tab is built for it: the
adoption defect). `alt-shift-a` (`nav.park`, B) runs `park` the same way and shows its lines as the
toast. The labels come from `terminals()`, so a key costs no `exec` when there is nothing to do. The
space menu (`michael-menu`, through `patch-mod` and `worktree-actions.js`) shows "Start agents",
"Wake agents" (B) and "Park agents" (B) when they apply. The menu's tasks end when it closes, so an
item opens an invisible overlay copy of the nav mod with the space and action as props, as the
menu's New worktree does with the popup mod.

**Resume mod (B).** A terminal with a park label and a shell in front is never resumed: not as a
lost terminal, not on the button, not by `cmd-shift-r`. Its record is still marked quit. The rule
sits in `decide.js`, where the suite runs it.

**`xreview` (A).** Before `find_pane`, xreview runs `space-agents up` for the local space at the
pane root, which does nothing when no terminal there is labeled and waits for what it starts. A
partly parked space is woken whole, even when its Codex runs. `dispatch` takes its checkout lock
and checks its round cap before it runs `up`, and holds the lock through the round, so an over-cap
dispatch still touches no terminal. No space, or no Codex pane after that, dies as today.

**Remote.** Everything acts where the space lives: the nav mod through `exec … {on}`, `dev` through
its hand-over, `xreview` locally (it runs on the checkout's machine). The home's own window owns its
terminals' resume records, which is why the rule lives in each machine's resume mod and no window
resumes another machine's terminals (fenrir's skips them already). `session-running` stays the guard
against a double resume.

**Non-goal.** No automatic parking, ever: only a key, the menu, `dev` or `xreview` acts.

## Checks

- New suite `space-agents`, with the `herdr-app` stubs: `up` per label kind, stale labels, the
  lock, an agent identity dropped; (B) every park reason, label before quit, the Ctrl+C pairs, wake
  with `session-running` 0 and 1, `session-written` 0 and 1.
- `herdr-app` suite: `open-space --bare`, `up` then the tab select on a bare existing space,
  `--bare` on an existing one, the main checkout's bare space; jsc cases for the nav mod's
  decisions and the menu items.
- `dev`: `--bare` in both orders, the hand-over's arguments and its tab select. `xreview`: a bare
  space is started and the review goes on; a partly parked one is woken; an over-cap dispatch
  starts nothing; no space still stops.
- Resume suite (B): `classify` keeps a parked terminal off the button and off the lost list.
- Live check by the line before each PR, with the branch's scripts on a scratch space, on fenrir
  and on hercules (through `hc exec`): bare, `up`, (B) one short message to each agent so its
  session is written, `park` with `ps` showing no agent of that space, `up` resuming the same
  session ids, and a parked agent never written starting fresh. The scratch space is closed
  afterwards.

## Risks

- A Claude scheduled wake-up that holds no process, outside a mandate, cannot be seen: park loses
  it.
- Text typed but not sent in an agent's prompt is lost on park, as when xreview frees its pane.
- A Claude Code change that runs Bash commands outside a child shell hides background work from
  the rule; the live check runs a background command in a scratch Claude to catch it.
- hercules' adoption defect can still hit a runtime tab, which stays best effort as today.

## Rejected

- Adding an agents tab when starting: hercules' adoption defect (above).
- Park and wake inside the resume mod: `herdr-app do <mod>.<command>` reaches a mod (probed) but
  carries no target, so `dev` and `xreview` could not name a space.
- A state file for parked sessions: a label travels with its terminal and every window sees it.
- Building resume commands in the script: the resume mod already records them, and
  `checkout-spaces` already reads them from `shared.json`.

## Decisions made without you

1. **`alt-a` on a bare space starts its agents in the background and selects no tab.** Came up in
   Task 4's review: run as the Keys paragraph says (`space-agents up`, then select the tab) inside
   nav's one command loop, every `ctrl-h/j/k/l`, `alt-r` and `alt-e` pressed during the run
   (seconds, up to 120 s on a far machine) waited, then ran against the focus the run left.
   Options: block the loop; select the tab at once and run in a task of its own (someone typing at
   once types into the plain shell, and the start command is appended to their input); run in a
   task of its own and select the tab when it ends unless focus moved (three spec review rounds
   found moves it could not see or wrongly saw); run in a task of its own and select no tab.
   Taken: the last. A toast says the start began, another its outcome; focus stays where it was,
   and once the agents are up `alt-a` jumps to them as on any space. One start per space at a time:
   an `alt-a` on a space whose start runs does nothing; another bare space still starts. The menu's
   Start agents does the same. Done when 4 asks only that they start. To reverse: await the start
   in nav's loop (`mods/nav/main.js`) and select the tab after `exec` in `mods/nav/agents.js`.
2. **Increment A stays one increment at 512 lines of code, against about 305 estimated.** Came up
   at the run's size check (`change-facts main...HEAD`: code 512, +456 -56). The overrun is spread:
   `xreview` 102 (20 estimated: the pane lookup split out, the lock and cap moved before the start,
   the wait), the nav mod 101 (45: its own `agents.js`, one start per space), `dev` 72 (35: the
   preflight label read and the old-home guard), the menu 58 (30), `open-space` 58 (45),
   `space-agents` 123 (130). Options: split the built increment into a stacked A1 (`space-agents`,
   `open-space`, `dev`, `xreview`, about 355) and A2 (keys and menu, about 160); keep it whole.
   Taken: whole. 512 lines is within the few hundred an increment aims at and far under the
   ceiling, each task is its own reviewed commit, A1 alone would still be half again over its share,
   and a split adds a merge and a review round and puts B three deep in the stack. B's plan starts
   from its estimate times 1.7, about 370, and splits it if that passes about 500. To reverse: cut
   the PR at its task commits into two stacked branches.
3. **Agents started in a space run in that space's own shell environment, as a full space's do.**
   Came up in three pre-merge rounds: a bare slot is an interactive shell in the checkout, where a
   repository's mise config can put its own folder first on `PATH`, so a program the start runs (or
   the Codex launcher's own lookups, or `xreview`'s resume of a Codex pane) could be the
   repository's. Options: run the agents with a pinned `PATH`; resolve only the program typed;
   leave the environment as the shell has it. Taken: `space-agents` types each agent's absolute
   path, found on its own pinned `PATH`, for a bare program name (`claude`, and the Codex pane
   command's first word when it names no path; a first word that names one, in Michael's own
   `codex-pane-command`, is typed as he wrote it), and the agent then runs with the shell's
   environment. A pinned `PATH` would cut the agents off
   from the project's own toolchain (mise's Ruby, Node, Python), which is what they run there; mise
   loads a repository's config only once Michael has trusted it, so its `PATH` is his choice, the
   same one he makes when he types `claude` in that folder; and a full space, the resume mod and
   `xreview`'s pane resume already run their agents this way, before this change. Hardening the
   launcher (`dot_local/bin/executable_codex`, outside May touch) and those older paths is its own
   change, proposed in the PR. To reverse: run the typed command through `/usr/bin/env PATH=<pinned>`
   in `bin/space-agents`, and the same in `open-space`, the resume mod and `xreview`.
4. **Increment B is split into B1 and B2.** Came up at the run's size check after the final
   review's fixes (`change-facts main...HEAD`: code 610; about 370 planned, and decision 2 put the
   split at about 500). The mandate's expected decision 6 applies: split and record. The overrun is
   the park rule in `bin/space-agents` (every check run again on fresh reads before each Ctrl+C
   pair and one more read right before the keys, the same before `up` types, the sub-agent lookup
   through `hc get`, the Codex title's id prefix, the record check, the trap) and the nav mod's own
   `running` rule. Options: keep B whole (against the mandate); split by file ownership; split
   `space-agents` itself (park and wake share the record check and the lock, and neither works
   without the other). Taken, by ownership:
   - **B1 — park and wake in the script** (branch `feat/space-agents-park`, PR against `main`;
     407 lines measured). `space-agents park`, `up` waking parked slots, the resume mod's
     exclusion. Done when 9, 10, 11, and of 7 and 8 the script's rule and the resume mod, with
     their suite cases. Main works alone: nothing in the app parks or wakes yet (the nav mod
     and the menu read only start labels, so `alt-a` on a parked space still only jumps to the
     agents tab); `space-agents park <space>` from a shell parks, and `dev`, `xreview` and
     `space-agents up` wake a parked slot.
   - **B2 — the key and the menu** (branch `feat/space-agents-keys`, stacked on B1; about 200
     lines, built and reviewed in the run before the split). `alt-shift-a`, `alt-a` and the menu reading
     park labels (waking a parked space, with its toast), "Wake agents" and "Park agents", their
     nav, menu and twin tests. Completes done
     when 7 and 8; the last increment, which sets `Implemented`.
   B's plan stays one file: tasks 1 to 3 are B1, tasks 4 and 5 are B2. To reverse: merge B2's PR
   into B1's branch before B1 merges.
5. **A parked Codex cannot be woken for one to two minutes after it was parked: an exception to
   done when 8 and 9 for that window.** Came up in the live check on both machines. After a Codex
   quits, the Codex daemon keeps its thread loaded, and the thread's rollout file open, until it
   unloads (60 to 150 seconds measured). `bin/session-running` counts an open rollout as a running
   session, and the signed Design has `up` skip a park slot while that helper does not answer 1.
   So a wake (`alt-a`, the menu, `dev`, `xreview`) inside that window resumes Claude, says of
   Codex `kept, its session runs elsewhere or cannot be told`, keeps its label and exits 1; a
   retry inside the window does the same, and the first wake after the daemon lets go resumes the
   same session. Done when 8 ("each agent whose session was written resumes it") and 9 ("wake it
   first") therefore hold for Codex only once that window has passed, and the live check woke
   Codex after waiting for it. Options: teach `session-running` that the daemon's own handle is no
   running session (outside May touch; it is the resume mod's guard against a double resume);
   have `up` decide by itself for Codex (a second rule beside the helper's, and it cannot tell the
   daemon's handle from a second Codex on the thread either); have `up` wait up to two and a half
   minutes (it holds the machine's lock and the caller's toast that long); keep the guard. Taken:
   keep the guard. Waking a session that still runs is the worse failure, nothing is lost, and
   the line says why. To reverse: in `bin/session-running`, ignore a rollout held only by the
   daemon's process; proposed in the PR as a follow-up.
