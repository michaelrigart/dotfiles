# Herdr spaces without running agents

**Status:** In progress — branch `feat/space-agents-on-demand` (increment A), then
`feat/space-agents-park` (increment B, stacked on A).

**Sign-off:** pending

**Size:** about 500 lines of non-test code. Increment A about 295: a new `bin/space-agents` 110,
`bin/open-space` 45, `dot_config/zsh/functions` 35 (`dev`, `_code_script`, `_code_dev_handover`),
the nav mod 45, `patches/worktree-actions.js` and `bin/patch-mod` 30, `xreview` 30. Increment B
about 200: `space-agents` park and wake 140, the resume mod 20, the nav mod 25, the menu 15, one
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
     Codex's right) and whose runtime tab holds two shells: no Claude, no Codex. A suite case checks
     the tabs and labels made.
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
     quit to their shells. A working, blocked or unknown agent, any agent of a checkout with an
     active mandate, and a Claude with a live background shell or sub-agent terminal keep running,
     and the toast names each with its reason. Suite case for the rule; with `ps`, no agent
     processes are left for that space.
  8. `alt-a` and the menu's "Wake agents" wake a parked space: each agent resumes its exact session
     (same session id). `cmd-shift-r` (resume.all) and the resume button no longer wake parked
     terminals. Suite case in the resume tests.
  9. `dev <repo>` and `xreview` on a parked space wake it first. Suite case.
  10. `./tests/run.sh --changed` green on each increment's final commit, reported as passed/total.
  11. Before each PR, the line's live check passes on fenrir and on hercules with the branch's
      scripts (see Checks); after the merge, Michael tries `alt-a`, `alt-shift-a` and the menu once
      on a local and on a hercules space.
- **May touch.** This repository only: `dot_config/herdr-app/bin/open-space`, a new
  `dot_config/herdr-app/bin/space-agents`; `dev`, `wt` and the `_code_*` hand-over in
  `dot_config/zsh/functions`; `dot_config/herdr-app/mods/nav/` and `mods/resume/`;
  `dot_config/herdr-app/patches/` and `bin/patch-mod`; `dot_config/herdr-app/keys.json.tmpl`;
  `dot_local/bin/executable_xreview` and `executable_xreview-app-pane`; the matching `tests/`
  suites, fixtures and `tests/subjects/` maps; this spec and its plans. The vault: this item's queue
  notes and the cheatsheet note `1. Inbox/2026-07-14-terminal-ide-cheatsheet.md` (keys). Nothing
  deployed.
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

- **A — bare spaces, started on demand** (done when 1–6, 10, 11; about 295 lines). `--bare`,
  `space-agents up` for bare slots, `alt-a` and "Start agents", `dev` and `xreview` starting a bare
  space. Main works alone: nothing parks yet, and every existing path still opens full spaces.
- **B — park and wake** (done when 7–11; about 200 lines). `space-agents park`, `up` waking parked
  slots, the resume mod's exclusion, `alt-shift-a`, "Park agents" and "Wake agents". Stacked on A.

## Design

**A space's agents, on its terminals.** Each terminal of a space may carry one core label,
`michael.agent`, whose value is JSON. Core labels live with the terminal on its machine, so every
window sees them (probed: a JSON value round-trips) and they go when the terminal goes.
- `{"start":"claude"}` or `{"start":"codex"}`: a bare slot, a shell waiting for that agent.
- `{"park":{"app","id","cwd","cmd","fresh"}}`: a parked agent, with the resume mod's own record of
  it.

A space is **bare** when a terminal has a start label, **parked** when one has a park label.

**`bin/space-agents up|park <space-id>`** (new, zsh) runs on the space's machine and needs only its
core: it lists the space's terminals with `hc ls --json` (label `herdr.space`), drops the caller's
terminal identity from every `hc` call (an agent's `hc send` would otherwise be wrapped as a
message), and takes a per-machine lock so two callers never act twice. It prints one line per
terminal acted on or kept, which callers show; it exits 1 when it could not act.
- `up`: each labeled terminal that has a shell in front gets its command, typed as the resume mod
  does (`hc send … "cd <cwd> && <cmd>"`), and loses its label once the send succeeds. A start slot
  gets `claude` or the Codex pane command (the file `open-space` and `xreview` already read). A park
  slot (B) gets its `cmd`, or `fresh` when `bin/session-written` says the session was never written,
  and is skipped (label kept, line printed) while `bin/session-running` does not answer 1. A labeled
  terminal with something other than a shell in front loses its stale label.
- `park` (B): each terminal whose foreground is `claude` or `codex` is parked unless one of these
  holds, each printed as the reason it was kept: its status is working, blocked or unknown; `mandate
  status`, run in its folder, prints `active`; for a Claude, a child process is a shell or
  `sandbox-exec` (Claude runs every Bash command, background ones included, in one; MCP servers are
  not shells), or a live terminal names it as `parent`; no resume record in the app's `shared.json`
  carries the session now running there (Claude's registry file, Codex's title). Then it sets the
  park label first and quits the agent with Ctrl+C pairs, up to three, until a shell is in front:
  xreview's way of freeing its pane. SIGTERM was probed and rejected: Codex leaves mouse tracking
  on.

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

**`xreview` (A).** When `find_pane` finds no Codex pane and a local space at the pane root is bare
or parked, it runs `space-agents up` and waits up to 30 seconds for the Codex pane to report; a
space that is neither, or no space, dies as today.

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
  space is started and the review goes on; no space still stops.
- Resume suite (B): `classify` keeps a parked terminal off the button and off the lost list.
- Live check by the line before each PR, with the branch's scripts on a scratch space, on fenrir
  and on hercules (through `hc exec`): bare, `up`, (B) `park` with `ps` showing no agent of that
  space, `up` resuming the same session ids. The scratch space is closed afterwards.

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
