# Spaces without agents, started on demand (increment A) Implementation Plan

> **For agentic workers:** run with the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A project's space can be opened bare (two plain shells where Claude and Codex go) and
its agents started in one step by `alt-a`, the space menu, `dev` or `xreview`, on this machine
and on another.

**Architecture:** A bare slot is a shell carrying the core label `michael.agent` =
`{"start":"claude"|"codex","cwd":<folder>}`. One new script, `bin/space-agents up <space-id>`,
runs on the space's machine, types each slot's command into its shell and removes the label once
the agent reports. `open-space --bare` makes such spaces; `open-space`, `dev`, the nav mod, the
space menu and `xreview` call `space-agents up`.

**Tech Stack:** zsh scripts, `hc` (herdr-core CLI), `herdr-app` CLI, app mods in JS (tested under
`jsc -m` with `tests/fixtures/herdr-app/menu-stubs.js`), bash (`xreview`).

**Spec:** `docs/superpowers/specs/2026-12-18-space-agents-on-demand-design.md` (signed `a1dd399`).
Done when 1–6, 10 and 11 are this increment's.

## Global Constraints

- Paths stay inside the spec's May touch; the only new files are
  `dot_config/herdr-app/bin/executable_space-agents`, `dot_config/herdr-app/mods/nav/agents.js`,
  `tests/space-agents.test.sh`, `tests/subjects/space-agents.tsv` and
  `tests/fixtures/herdr-app/nav.test.js`. `.chezmoiignore` already re-includes
  `.config/herdr-app/bin` and `.config/herdr-app/mods/nav` whole: no change there.
- Every `hc` call from a script drops the caller's identity: `env -u HC_TERMINAL_ID -u HC_SCOPE`.
- Scripts that `open-space` or the app run unsandboxed pin `PATH` first, as `open-space` does:
  `PATH=$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin`.
- The label key is `michael.agent`, its value JSON, exactly `{"start":"claude","cwd":"/abs"}` or
  `{"start":"codex","cwd":"/abs"}` in this increment.
- The Codex command is the first line of `${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app/codex-pane-command`
  that is neither a comment nor empty (the rule `open-space` and `xreview` use).
- A suite whose subject is missing exits 2 (tests/AGENTS.md). Every file a suite loads has its row
  in `tests/subjects/<suite>.tsv` in the same commit. Suites are executed, never run through an
  interpreter. Implementers run only the suites for what they changed.
- No dependency is added. Commit messages are imperative, with no tool attribution.

## Review Focus

1. A space folder with a space or a quote in it: the typed `cd` must still land there (T1 test).
2. `alt-a` pressed twice, or `xreview` and `alt-a` together: each slot gets exactly one command
   (T1 lock test).
3. A label that is not one of the two shapes (bad JSON, another app, a relative cwd): refused and
   named, nothing typed (T1 test).
4. An agent started by hand in a bare slot: its label goes, nothing is typed (T1 test).
5. `hc get` failing for one terminal: that terminal is named and the exit is 1, the others are
   still started (T1 test).

---

### Task 1: `bin/space-agents up`

**Depends on:** none.

**Files:**
- Create: `dot_config/herdr-app/bin/executable_space-agents` (zsh, mode 755 through the prefix)
- Create: `tests/space-agents.test.sh` (zsh, mode 755), `tests/subjects/space-agents.tsv`
- Modify: `tests/fixtures/herdr-app/stubs/hc` (two additions, below)

**Interfaces:**
- Produces: `space-agents up <space-id>`; `<space-id>` matches `^sp[0-9a-f]+$` (the bare id, never
  `machine/…`). stdout: one line per labeled terminal, `<terminal>: <what>`:
  `started claude` | `started codex` | `label removed, <app> already runs` |
  `kept, <program> is running there` | `not started in <n> s; its label is kept` |
  `label refused (<why>)` | `cannot read it (<why>)`. Exit 0 when every labeled terminal ended
  `started`, `label removed` or there was none; 1 when any other line was printed or the lock could
  not be taken (stderr `space-agents: another run holds the lock`); 2 on usage
  (`usage: space-agents up <space-id>` on stderr). No output at all means the space had no label.
- Knobs: `SPACE_AGENTS_WAIT` (seconds to wait for an agent to report, default 20),
  `SPACE_AGENTS_LOCK_WAIT` (default 60). Lock file:
  `${XDG_STATE_HOME:-$HOME/.local/state}/herdr-app/space-agents.lock`, taken with
  `zsystem flock -t` for the whole run.
- Reads: `hc ls --json --label herdr.space=<id>` (`.terminals[].address`), then per terminal
  `hc get <t> --json`: `.labels["michael.agent"]`, `.pid`, `.foreground.pid`, `.foreground.name`,
  `.status.app`. A shell is in front when `.foreground.pid == .pid`. An agent runs when
  `.status.app` is `claude-code` or `codex`, or `.foreground.name` is `claude` or `codex`.
- Types: `hc send <t> "cd ${(q)cwd} && <cmd>"`, `<cmd>` `claude` or the Codex command. Removes:
  `hc label <t> michael.agent=`. Started means `hc get` shows `.status.app` `claude-code` (for
  claude) or `codex` within `SPACE_AGENTS_WAIT`, polled each second.

Stub additions in `tests/fixtures/herdr-app/stubs/hc`: `send <t> …` moves
`$STUB_DIR/sent-<t>.json` to `$STUB_DIR/get-<t>.json` when it exists (the program the send started
is now in front); `label` is logged with `hc-args` like `keys` and `send`. Update the stub's header.

- [ ] **Step 1: Write the failing suite.** `tests/space-agents.test.sh`, zsh, the herdr-app stubs on
  `PATH`, `STUB_DIR`/`STUB_LOG` in a scratch dir, `SPACE_AGENTS_WAIT=1`, the subject linked from
  the source tree; exits 2 when `dot_config/herdr-app/bin/executable_space-agents` is missing.
  Fixtures: `hc-ls.json` lists the space's terminals; `get-<t>.json` holds `pid`, `foreground`,
  `status`, `labels`. Cases (each asserts on the stub log and the exit):
  - `up` with no label anywhere: no output, exit 0, no `send`, no `label`.
  - a claude slot and a codex slot, shells in front, `sent-*.json` showing each agent: two
    `send`s, `cd /r && claude` and `cd /r && <first codex-pane-command line>` (the test writes
    that file under a scratch `XDG_CONFIG_HOME` with a comment line first), two
    `label <t> michael.agent=`, lines `t1: started claude`, `t2: started codex`, exit 0.
  - cwd `/r/a b'c`: the typed text is `cd /r/a\ b\'c && claude` (zsh `(q)` quoting).
  - no `sent-*.json`: the agent never reports: `t1: not started in 1 s; its label is kept`, no
    `label … michael.agent=` call, exit 1.
  - Claude already in front (`status.app` `claude-code`): `t1: label removed, claude already runs`,
    no `send`, exit 0.
  - `vim` in front (`foreground.pid` ≠ `pid`): `t1: kept, vim is running there`, label kept,
    exit 1.
  - labels `not json`, `{"start":"bash","cwd":"/r"}`, `{"start":"claude","cwd":"r"}`: each
    `label refused (…)`, nothing typed, exit 1.
  - `fail-t1` (get fails) with t2 a good codex slot: `t1: cannot read it (…)`, t2 still started,
    exit 1.
  - every `hc` log line ends `id=unset scope=unset` while the test exports `HC_TERMINAL_ID=t9
    HC_SCOPE=space`.
  - lock: a background `zsh -c 'zmodload zsh/system; zsystem flock -f fd <lock>; sleep 3'` holds
    it, `SPACE_AGENTS_LOCK_WAIT=1`: exit 1, stderr `space-agents: another run holds the lock`, no
    `send`.
  - usage: no argument, `park` (until B), `up hercules/sp1`: exit 2.
- [ ] **Step 2: Run it; it fails.** `./tests/space-agents.test.sh` → exit 2 (subject missing).
- [ ] **Step 3: Write the script** to the Interfaces above. Header comment in the style of
  `open-space`: what it does, the label, why identity is dropped, the lock.
- [ ] **Step 4: Run the suite; every case passes.** `./tests/space-agents.test.sh`.
- [ ] **Step 5: Subject map and commit.** `tests/subjects/space-agents.tsv`: the script `zsh
  own,guard`, the codex-pane-command `data -`, the hc stub `sh -`. `./tests/run.sh space-agents
  herdr-app` green (the hc stub is shared). Commit `Add space-agents up for bare space slots`.

### Task 2: `open-space --bare`, and an existing bare space started

**Depends on:** Task 1 (calls `space-agents up <space-id>`, reads its output and exit).

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_open-space`
- Modify: `tests/herdr-app.test.sh` (link `space-agents` into the scratch bin as line 20 does;
  new cases), `tests/subjects/herdr-app.tsv` (row for the script, `zsh -`)

**Interfaces:**
- Produces: `open-space [--no-focus] [--bare] [--] <repo>`. `--bare` with `--claude-cmd` or
  `--codex-cmd` is refused (`open-space: --bare starts no agents, so it takes no agent
  command`). A new bare space: `space.new` without `argv`, `pane.split` right without `argv`,
  then `hc label <t> 'michael.agent={"start":"claude","cwd":<repo>}'` on `space.new`'s
  `.terminal` and the `codex` label on `pane.split`'s `.terminal` (the real app answers
  `{"pane","terminal"}`; the stub's `pane.split` must answer `{"pane":"pNEW","terminal":"tNEW3"}`).
  A label that fails: exit 1, `open-space: <repo> is open, but its agents cannot be started
  (labeling <t> failed)`. The runtime tab is unchanged.
- An existing local space, without `--bare`: `out=$(space-agents up <id>)`; when `out` is not
  empty it goes to stderr and, unless `--no-focus`, the space is selected and then its first tab
  named `agents` (`tab.select`); the exit is `space-agents`' own. Empty `out`: as today. With
  `--bare`: as today (focus only).
- The main checkout's space, made for a linked checkout, is made with `--bare`:
  `"${0:A}" --no-focus --bare -- "$main"`.
- The script is found next to `open-space`: `$here/space-agents`.

- [ ] **Step 1: Write the failing cases** in `tests/herdr-app.test.sh`, beside the `open-space`
  ones (line ~417):
  - `open-space --no-focus --bare <fresh>`: `space.new` call has no `"argv"`, `pane.split` right
    has no `"argv"`, the log holds `hc-args [label] [tNEW1] [michael.agent={"start":"claude","cwd":"<fresh>"}]`
    and the same for `tNEW3` with `codex`; the runtime tab is still made; exit 0.
  - `--bare` with a `splitfail-` runtime pane: exit 0 and the incomplete-runtime warning once.
  - `--bare --codex-cmd x`: exit 1, the refusal, no `space.new`.
  - an existing space (fixture `sp-main`) whose terminals carry a start label (stub `get-*.json`
    and `sent-*.json`): `open-space <its folder>` runs `space-agents`, selects `sp-main`, then
    `tab.select` the agents tab id; with `--no-focus` it still starts them and selects nothing.
  - an existing space without labels: no `tab.select` (as today).
  - `open-space --bare <existing>`: no `send` at all.
  - a linked checkout with no main-checkout space: the recursion makes the main space bare
    (two `label` calls for the main folder) and the line's own space full (`argv` `["claude"]`).
- [ ] **Step 2: Run** `./tests/run.sh herdr-app` (substring filter keeps the gates); the new cases fail.
- [ ] **Step 3: Implement** in `open-space`: the option, the refusal, the bare build, the labels,
  the existing-space branch, the recursion flag; header comment lines for `--bare` and the bare
  space.
- [ ] **Step 4: Run** `./tests/run.sh herdr-app space-agents`; green.
- [ ] **Step 5: Commit** `Open bare spaces and start a bare space's agents from open-space`.

### Task 3: `dev --bare` and the hand-over

**Depends on:** Task 2 (passes `--bare` to `open-space`).

**Files:**
- Modify: `dot_config/zsh/functions` (`dev`, `_code_script` dev, `_code_dev_handover`, one new
  helper)
- Modify: `tests/dev.test.sh`

**Interfaces:**
- `dev [--no-focus] [--bare] <arg>`: both options, either order, before the argument; locally
  `open-space ${focus} ${bare} "$repo"` (in that order). The header comment lists `--bare`.
- `_code_dev_handover <nofocus 0|1> <repo> <bare 0|1>`: the script's arguments become `dev
  "$rel" "$_CODE_KEY" "$kind" "${branch-}"` plus `--bare` when bare: the branch is always
  passed, empty for a primary checkout.
- `_code_script dev` refuses a fifth argument other than empty or `--bare` (`dev: unknown option
  <x> from the hand-over`) and ends `dev --no-focus ${5:+--bare} "$p"`.
- New `_code_space_waiting <space-id>`: the id of that space's first tab named `agents` when one of
  its terminals (from `herdr-app ls`) has a `michael.agent` label (`hc get <terminal> --json`, with
  identity dropped); nothing otherwise. `_code_dev_handover`, unless nofocus or bare, calls it
  before the hand-over on the existing remote space (`_code_space`) and after `_code_focus` runs
  `herdr-app do tab.select {"id": <tab>}` with what it printed.

- [ ] **Step 1: Write the failing cases** in section L of `tests/dev.test.sh` (`run_l`,
  `l_expect`, `l_app`): L2's expectation gains the empty branch argument; new cases:
  `--bare` and `--bare --no-focus` and `--no-focus --bare` hand over with `--bare` last and the
  remote `OS_ARG` `--no-focus\n--bare\n<RR1>`; a local `dev --bare` reaches `open-space` as
  `--bare\n<repo>`, and `--no-focus --bare` as `--no-focus\n--bare\n<repo>`; the remote script
  run on its own (as at line ~458) with a fifth argument `--x` refuses, with `--bare` passes it;
  a remote space whose agents tab terminal answers `hc get` with the label gets
  `do tab.select {"id":"otherbox/tb1"}` after the `space.select`, and one without the label gets
  none. Extend the loopback `hc` stub with `get` from `$MOCK_HC_GET_<terminal>` (a JSON string),
  `{}` otherwise.
- [ ] **Step 2: Run** `./tests/dev.test.sh`; the new cases fail.
- [ ] **Step 3: Implement** the four changes.
- [ ] **Step 4: Run** `./tests/dev.test.sh` and `./tests/run.sh wt-functions` (heavy: it loads the
  same file; run it by exact name); green.
- [ ] **Step 5: Commit** `Let dev open a bare space, here and on the project's home`.

### Task 4: `alt-a` on a bare space

**Depends on:** Task 1 (runs `space-agents up` through `exec`).

**Files:**
- Create: `dot_config/herdr-app/mods/nav/agents.js`
- Modify: `dot_config/herdr-app/mods/nav/main.js`
- Create: `tests/fixtures/herdr-app/nav.test.js`; Modify: `tests/herdr-app.test.sh` (the jsc block
  at line ~1010: stub `agents.js` with `menu-stubs.js` as it does `worktree-actions.js`, run
  `nav.test`), `tests/subjects/herdr-app.tsv` (rows for `agents.js` and `nav.test.js`)

**Interfaces:**
- `agents.js` exports, importing only what `menu-stubs.js` provides (`terminals`, `spaces`,
  `exec`, `run`, `notify`, `appHome`):
  - `slots(space, all = terminals())` → `[{ address, label }]`: terminals of `space` whose
    `labels["michael.agent"]` parses to an object with a `start` of `claude` or `codex`.
    Membership: `labels["herdr.space"]` equals the space id without its `<machine>/` prefix, and
    the address carries that prefix exactly when `space.machine` is set.
  - `async startAgents(space)` → `false` when `slots(space)` is empty; else runs
    `exec(appHome() + "/bin/space-agents", ["up", bareId], { on: space.machine ?? null, timeout: 90000 })`,
    selects the space's first tab named `agents` (`run("tab.select", { id })`), notifies the
    output lines (`title: "Agents in <space.name>"`, `level` `warning` when the code is not 0,
    `info` otherwise, `timeout: 4000`) and returns `true`. An exec that rejects is a warning toast
    with its message, and returns `true`.
- `main.js`: `nav.agents` runs `if (!(await startAgents(active))) this.tab("agents")`, in the same
  serial loop. `init` first: when `props()?.agents` is set (the menu's overlay copy, Task 5) it runs
  `startAgents(spaces().find((s) => s.id === props().agents))` once, then
  `closeOverlay(props().overlay)`, and starts no command loop. Header lines for both.

- [ ] **Step 1: Write the failing `nav.test.js`**, in the style of `popup.test.js`: a local space
  `sp1` with terminals `t1` (start claude) and `t2` (no label): `startAgents` execs
  `/app/bin/space-agents up sp1` with `on: null`, then `run tab.select {id: "tb-agents"}`, then one
  `notify`; a remote space `otherbox/sp2` whose terminal `otherbox/t5` has `herdr.space` `sp2`:
  `up sp2` with `on: "otherbox"`; a local terminal labeled for `sp2` does not count for the remote
  space; a space with no slot: `startAgents` returns false and calls nothing; a label `{"start":
  "x"}` is no slot; exec answering code 1: the toast is a warning.
- [ ] **Step 2: Run** `./tests/run.sh herdr-app`; `nav.test` fails.
- [ ] **Step 3: Implement** `agents.js` and the `main.js` changes.
- [ ] **Step 4: Run** `./tests/run.sh herdr-app herdr-app-link` (link.js shares the mod); green.
- [ ] **Step 5: Commit** `Start a bare space's agents with alt-a`.

### Task 5: "Start agents" in the space menu

**Depends on:** Task 4 (opens the nav mod's overlay copy with `props.agents`).

**Files:**
- Modify: `dot_config/herdr-app/patches/worktree-actions.js`, `dot_config/herdr-app/bin/executable_patch-mod`
- Modify: `tests/fixtures/herdr-app/menu.test.js` (and `menu-stubs.js` only if a stub is missing)

**Interfaces:**
- `worktree-actions.js` exports `agentItems(spaceId)` → `[["Start agents", "agents", { space:
  spaceId }]]` when that space has a slot (same membership and label rule as `agents.js`'s
  `slots`, restated in a small local function whose comment names `mods/nav/agents.js` as its twin),
  else `[]`; and `agents(args)` → `openOverlay({ mod: "nav", kind: "window", frame: "none", width:
  2, height: 2, props: { agents: args.space } })` then `run("space.select", { id: args.space })`.
- `patch-mod` menu edits: edit 1's import line also imports `agentItems, agents`; a new edit puts
  `        ...agentItems(tg.id),\n` after `        ["Rename", "space.rename", { id: tg.id }],\n`;
  a new edit turns `    else run(it[1], it[2]);\n` into
  `    else if (it[1] === "agents") agents(it[2]);\n    else run(it[1], it[2]);\n`. Each must
  match exactly once in the shipped menu (`~/.config/herdr-app/mods/menu/main.js` is the shipped
  copy the suite's `STUB_SHIPPED` mirrors; check it there).

- [ ] **Step 1: Write the failing cases** in `menu.test.js`: the patched menu's space items hold
  "Start agents" second when the space's terminal has a start label, and not when none has;
  choosing it records `openOverlay` with `mod: "nav"` and `props: { agents: "s1" }`, then
  `space.select`. A patch-mod case in `herdr-app.test.sh` already checks every edit matches once:
  confirm it covers the new edits.
- [ ] **Step 2: Run** `./tests/run.sh herdr-app`; they fail.
- [ ] **Step 3: Implement** both files.
- [ ] **Step 4: Run** `./tests/run.sh herdr-app`; green.
- [ ] **Step 5: Commit** `Offer Start agents in a bare space's menu`.

### Task 6: `xreview` starts a bare space

**Depends on:** Task 1 (runs `space-agents up`). Touches review tooling's lock and cap: task
review.

**Files:**
- Modify: `dot_local/bin/executable_xreview`, `dot_local/bin/executable_xreview-app-pane`
- Modify: `tests/xreview.test.sh`, `tests/xreview-app-pane.test.sh`, `tests/subjects/xreview.tsv`
  if a new file is loaded

**Interfaces:**
- `xreview-app-pane space ids <folder>`: the ids of the local spaces (`machine == null`) whose
  `folder` is exactly `<folder>`, one per line, nothing when none; a listing that fails exits 1
  as `pane list` does. Header line added.
- `xreview`: `codex_pane_ids <root>` (the jq of `find_pane`, factored out; `find_pane` uses it).
  `start_agents <root>`: the script is `${XREVIEW_SPACE_AGENTS:-$HOME/.config/herdr-app/bin/space-agents}`,
  skipped when not executable; for each id from `xreview-app-pane space ids <root>` (a failed
  listing skips), `out=$(<script> up <id> 2>&1)`; a failure dies `could not start the agents of
  <root>'s space: <out>; no review was started`; non-empty `out` goes to stderr and then
  `codex_pane_ids` is polled each second for up to `XREVIEW_AGENTS_WAIT` (default 30) seconds.
- `dispatch`, at today's `pane="$(find_pane)"` (line ~1322): `root=$(pane_root)`, `lock_pane "for
  $root" "$root"`, then the round-cap block moved up unchanged, then `start_agents "$root"`, then
  `pane="$(find_pane)"`, then `proc` and `pane_guard` as today. `lock_pane`'s first argument is only
  ever used in its messages. `_slice_start` keeps `lock_pane "$pane" …`.

- [ ] **Step 1: Write the failing cases.** `xreview-app-pane.test.sh`: `space ids` for a folder
  with one local and one remote space prints the local id only; an unknown folder prints
  nothing, exit 0. `xreview.test.sh` (stub `xreview-app-pane` answers `space ids` from
  `$P/space_ids`; a stub `space-agents` set through `XREVIEW_SPACE_AGENTS` logs its arguments and
  sets `$P/agent` to `codex`): with no Codex pane (`: > $P/agent`) and a space id, dispatch runs
  `space-agents up <id>` and the review goes on (a nonce on stdout); the stub failing: exit 1
  with `could not start the agents`; `XREVIEW_MAX_ROUNDS` reached with a space id: the cap
  refusal and no `space-agents` call; no space id: C3's "no Codex pane" refusal as today. Update
  the three lock-message expectations (lines ~1400, ~1421, ~1496) to `the Codex pane for <root>`.
- [ ] **Step 2: Run** `./tests/xreview-app-pane.test.sh` and `./tests/run.sh xreview` (exact name:
  heavy, about 8½ minutes); the new cases fail.
- [ ] **Step 3: Implement** both files.
- [ ] **Step 4: Run** both again; green.
- [ ] **Step 5: Commit** `Let xreview start the agents of a bare space`.

### Task 7: The cheatsheet note and the live check

**Depends on:** Tasks 1–6.

The controller does this task itself.

- [ ] **Step 1:** In the vault note `1. Inbox/2026-07-14-terminal-ide-cheatsheet.md`, the `alt-a`
  line says it starts a bare space's agents, and a line names `dev --bare` and the menu's Start
  agents.
- [ ] **Step 2: Live check on fenrir**, with the branch's scripts and a scratch folder in
  `$TMPDIR`: `<checkout>/dot_config/herdr-app/bin/executable_open-space --no-focus --bare <dir>`
  (the script's `$here/space-agents` must resolve: run it from a scratch bin holding both under
  their deployed names); `hc get` shows the two labels; `space-agents up <id>` starts Claude and
  Codex (`hc get` `status.app`), the labels are gone. Close the space.
- [ ] **Step 3: The same on hercules** through `hc exec --on hercules`, with the scripts copied to
  a scratch folder there. Close the space.
- [ ] **Step 4:** Record both in the ledger; anything unexpected is a finding for the final review.
