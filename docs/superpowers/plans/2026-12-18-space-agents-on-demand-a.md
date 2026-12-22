# Spaces without agents, started on demand (increment A) Implementation Plan

> **For agentic workers:** run with the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Completed (branch `feat/space-agents-on-demand`, PR #118, merged as `dff6415`); do not
run it again.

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
- Produces: `space-agents up <space-id>`; `<space-id>` matches `^sp[[:alnum:]-]+$` (the bare id,
  never `machine/…`). stdout: one line per labeled terminal, `<terminal>: <what>`:
  `started claude` | `started codex` | `label removed, <app> already runs` |
  `kept, <program> is running there` | `not started in <n> s; its label is kept` |
  `label refused (<why>)` | `cannot read it (<why>)`. Exit 0 when every labeled terminal ended
  `started`, `label removed` or there was none; 1 when any other line was printed, the lock could
  not be taken (stderr `space-agents: another run holds the lock`) or the space's terminals could
  not be listed (stderr `space-agents: cannot list the terminals of <id>`); 2 on usage
  (`usage: space-agents up <space-id>` on stderr). Callers judge the exit, never the output alone. No output at all means the space had no label.
- Knobs: `SPACE_AGENTS_WAIT` (seconds to wait for an agent to report, default 20),
  `SPACE_AGENTS_LOCK_WAIT` (default 60). Lock file:
  `${XDG_STATE_HOME:-$HOME/.local/state}/herdr-app/space-agents.lock`, taken with
  `zsystem flock -t` for the whole run.
- Reads: `hc ls --json --label herdr.space=<id>` (`.terminals[].address`), then per terminal
  `hc get <t> --json`: `.labels["michael.agent"]`, `.pid`, `.foreground.pid`, `.foreground.name`,
  `.status.app`. A shell is in front when `.foreground.pid == .pid` and `.foreground.name`, less a
  leading `-`, is one of `zsh bash sh fish dash ksh tcsh` (`exec vim` keeps the shell's pid). A
  missing `pid` or `foreground` is `cannot read it (no process)`. An agent runs when `.status.app`
  is `claude-code` or `codex`, or `.foreground.name` is `claude` or `codex`.
- Types: `hc send <t> "cd ${(q)cwd} && <cmd>"`, `<cmd>` `claude` or the Codex command, into every
  slot first; then waits for all of them together. Removes: `hc label <t> michael.agent=`. Started
  means `hc get` shows `.status.app` `claude-code` (for claude) or `codex` within
  `SPACE_AGENTS_WAIT` in all, polled each second, so a run takes at most the lock wait plus one
  agent wait.

Stub additions in `tests/fixtures/herdr-app/stubs/hc`: `send <t> …` moves
`$STUB_DIR/sent-<t>.json` to `$STUB_DIR/get-<t>.json` when it exists (the program the send started
is now in front); `label <t> <k>=<v>` is logged with `hc-args` like `keys` and `send`, and when
`get-<t>.json` exists it sets `.labels[k]` there, or deletes it for an empty value, so a second run
sees what the first left. Update the stub's header.

- [ ] **Step 1: Write the failing suite.** `tests/space-agents.test.sh`, zsh, with a scratch `HOME`
  and `XDG_STATE_HOME` and the herdr-app stubs linked into `$HOME/.local/bin` (the subject pins
  its `PATH` to that folder first, as `tests/herdr-app.test.sh` arranges), `STUB_DIR`/`STUB_LOG`
  in a scratch dir, `SPACE_AGENTS_WAIT=1`, the subject run from the source tree; exits 2 when
  `dot_config/herdr-app/bin/executable_space-agents` is missing.
  Fixtures: `hc-ls.json` lists the space's terminals; `get-<t>.json` holds `pid`, `foreground`,
  `status`, `labels`. Cases (each asserts on the stub log and the exit):
  - `up` with no label anywhere: no output, exit 0, no `send`, no `label`; the log holds exactly
    `hc ls --json --label herdr.space=sp1` as the listing call (the stub does not filter, so the
    filter is asserted).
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
    exit 1. The same for `exec vim` (`foreground.pid == pid`, name `vim`).
  - no `foreground` in the answer: `t1: cannot read it (no process)`, nothing typed, exit 1.
  - `hc-ls-fail`: exit 1, `space-agents: cannot list the terminals of sp1` on stderr, no stdout.
  - labels `not json`, `{"start":"bash","cwd":"/r"}`, `{"start":"claude","cwd":"r"}`: each
    `label refused (…)`, nothing typed, exit 1.
  - `fail-t1` (get fails) with t2 a good codex slot: `t1: cannot read it (…)`, t2 still started,
    exit 1.
  - every `hc` log line ends `id=unset scope=unset` while the test exports `HC_TERMINAL_ID=t9
    HC_SCOPE=space`.
  - lock: the test creates the lock file (`zsystem flock` opens, never creates, one), then a
    background `zsh -c 'zmodload zsh/system; zsystem flock -f fd <lock> && touch <ready> && sleep 3'`
    holds it; the test waits for `<ready>`, then runs with `SPACE_AGENTS_LOCK_WAIT=1`: exit 1,
    stderr `space-agents: another run holds the lock`, no `send`. The script creates its lock file
    when missing.
  - two `up` runs that overlap, on the same two slots: the hc stub's `send` writes
    `$STUB_DIR/sending-<t>` and, only when its caller has `STUB_HOLD_SEND=1`, waits while
    `$STUB_DIR/hold-send` exists, for at most 10 seconds (add this to the stub). The test's EXIT
    trap removes `hold-send`, and every wait of the test for a marker is bounded too. With
    `hold-send` present, run A in the background with `STUB_HOLD_SEND=1` and wait for `sending-t1`. While A is held
    there, run B in the foreground without `STUB_HOLD_SEND` and with `SPACE_AGENTS_LOCK_WAIT=1`:
    B exits 1 with the lock message and sends nothing (a regression lets B send at once, which fails
    this assertion rather than hanging). Remove `hold-send`, wait for A (exit 0), then run B again: no output, exit
    0, and the log holds exactly one `send` per slot. A script that let go of the lock before its
    sends would let B send while A is held.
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
- An existing local space, without `--bare`: `out=$(space-agents up <id>)` with its status kept
  apart (`|| rc=$?`); `out` goes to stderr when not empty. Unless `--no-focus`, the space is
  selected as today, and when `out` is not empty its first tab named `agents` is selected too
  (`tab.select`). The exit is `space-agents`' status, whatever `out` held: a run that printed
  nothing and failed (the lock, an unreadable core) is a failure. With `--bare`: as today (focus
  only). Under `--no-focus` the existing `finish` trap still gives focus back; nothing new is
  selected.
- The main checkout's space, made for a linked checkout, is made with `--bare`:
  `"${0:A}" --no-focus --bare -- "$main"`.
- The script is found next to `open-space`: `$here/space-agents`.

- [ ] **Step 1: Write the failing cases** in `tests/herdr-app.test.sh`, beside the `open-space`
  ones (line ~417). The bare cases use a fixture space of their own, `sp-bare`, with an `agents`
  tab (`tb-agents`: `tB1`, `tB2`) and a `runtime` tab, and an `hc-ls.json` listing `tB1`, `tB2`;
  the existing `sp-main`/`sp-wt` cases keep their fixtures. `newworld` (line ~51) exports
  `XDG_STATE_HOME` inside the scratch world, so no case reaches the real lock under
  `~/.local/state` (the shell exports one).
  - `open-space --no-focus --bare <fresh>`: `space.new` call has no `"argv"`, `pane.split` right
    has no `"argv"`, the log holds `hc-args [label] [tNEW1] [michael.agent={"start":"claude","cwd":"<fresh>"}]`
    and the same for `tNEW3` with `codex`; the runtime tab is still made; exit 0.
  - `--bare` with a `splitfail-` runtime pane: exit 0 and the incomplete-runtime warning once.
  - `--bare --codex-cmd x`: exit 1, the refusal, no `space.new`.
  - `sp-bare` whose terminals carry start labels (stub `get-*.json` and `sent-*.json`):
    `open-space <its folder>` sends both commands, selects `sp-bare`, then `tab.select
    {"id":"tb-agents"}`; with `--no-focus` it still sends them and selects nothing new.
  - `sp-bare` with `hc-ls-fail`: `open-space <its folder>` exits 1 (empty output, failed status).
  - an existing space without labels: no `tab.select` (as today).
  - `open-space --bare <existing>`: no `send` at all.
  - a linked checkout with no main-checkout space: the recursion makes the main space bare
    (two `label` calls for the main folder) and the line's own space full (`argv` `["claude"]`).
  - the existing `mainspace resume` case (line ~817) changes with it: the main checkout's
    `space.new` has no `argv` (it used to expect `["claude"]`), and the resume commands reach only
    the line's space, as before.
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
- Modify: `tests/dev.test.sh`, `tests/herdr-app.test.sh` (two patterns)

**Interfaces:**
- `dev [--no-focus] [--bare] <arg>`: both options, either order, before the argument; locally
  `open-space ${focus} ${bare} "$repo"` (in that order). The header comment lists `--bare`.
- `_code_dev_handover <nofocus 0|1> <repo> <bare 0|1>`: the script's arguments become `dev
  "$rel" "$_CODE_KEY" "$kind" "${branch-}"` plus `--bare` when bare: the branch is always
  passed, empty for a primary checkout.
- `_code_script dev` refuses a fifth argument other than empty or `--bare` (`dev: unknown option
  <x> from the hand-over`) and ends `dev --no-focus ${5:+--bare} "$p"`.
- New `_code_space_waiting <listing> <machine> <folder>`: from one `herdr-app ls` answer already
  read, the id of the first tab named `agents` of the space on `<machine>` at `<folder>` when any
  terminal of that space, in any tab, has a `michael.agent` label (`hc get <terminal> --json`,
  identity dropped); nothing otherwise, and nothing when the space has no tab named `agents`. `_code_dev_handover`, unless nofocus or bare, reads the listing
  once before the hand-over, passes it, and after `_code_focus` runs `herdr-app do tab.select
  {"id": <tab>}` with what it printed. So the preflight costs exactly one listing.

- [ ] **Step 1: Write the failing cases** in section L of `tests/dev.test.sh` (`run_l`,
  `l_expect`, `l_app`). The loopback `hc` stub ends each call's record in `$CLOG` with a line `.`
  and `l_expect` adds it, so a trailing empty argument shows (a command substitution drops
  trailing newlines). L2's expectation gains the empty branch argument. L14 counts the preflight's
  one listing: the delayed space sets `MOCK_APP_LS_FROM=4` and expects four listings (one
  preflight, three in the wait) and the two one-second waits as before; an already listed space,
  two listings and no wait; a space that never appears, eleven listings. Under `--no-focus` there
  is no preflight and no wait: L14's zero listings there stay. Under `--bare` alone there is no
  preflight, but the wait after the hand-over runs as today: the space is selected, and no
  `tab.select` follows. A labeled terminal outside the agents tab still selects the agents tab. In `tests/herdr-app.test.sh` the two
  `--pick` hand-over patterns (lines ~681, ~694) become `… primary  id=` and `… detached  id=`
  (the empty branch is an empty word in the stub's joined log). New cases:
  `--bare` and `--bare --no-focus` and `--no-focus --bare` hand over with `--bare` last and the
  remote `OS_ARG` `--no-focus\n--bare\n<RR1>`; a local `dev --bare` reaches `open-space` as
  `--bare\n<repo>`, and `--no-focus --bare` as `--no-focus\n--bare\n<repo>`; the remote script
  run on its own (as at line ~458) with a fifth argument `--x` refuses, with `--bare` passes it;
  a remote space whose agents tab terminal answers `hc get` with the label gets
  `do tab.select {"id":"otherbox/tb1"}` after the `space.select`, and one without the label gets
  none. Extend the loopback `hc` stub with `get <address>`: the answer is
  `jq -c --arg a <address> '.[$a] // {}' "$MOCK_HC_GET"` from a JSON file keyed by full address.
- [ ] **Step 2: Run** `./tests/dev.test.sh`; the new cases fail.
- [ ] **Step 3: Implement** the four changes.
- [ ] **Step 4: Run** `./tests/dev.test.sh`, `./tests/run.sh herdr-app` and `./tests/run.sh
  wt-functions` (heavy: it loads the same file; run it by exact name); green.
- [ ] **Step 5: Commit** `Let dev open a bare space, here and on the project's home`.

### Task 4: `alt-a` on a bare space

**Depends on:** Task 1 (runs `space-agents up` through `exec`).

**Files:**
- Create: `dot_config/herdr-app/mods/nav/agents.js`
- Modify: `dot_config/herdr-app/mods/nav/main.js`
- Create: `tests/fixtures/herdr-app/nav.test.js`; Modify: `tests/herdr-app.test.sh` (the jsc block
  at line ~1010: stub `agents.js`, `nvim.js` and `main.js` (as `nav.js`) with `menu-stubs.js` as it
  does `worktree-actions.js` and the popup mod, run `nav.test`), `tests/subjects/herdr-app.tsv`
  (rows for `agents.js` and `nav.test.js`)

**Interfaces:**
- `agents.js` exports, importing only what `menu-stubs.js` provides (`terminals`, `spaces`,
  `exec`, `run`, `notify`, `appHome`):
  - `slots(space, all = terminals())` → `[{ address, label }]`: terminals of `space` whose
    `labels["michael.agent"]` parses to an object with a `start` of `claude` or `codex`.
    Membership: `labels["herdr.space"]` equals the space id without its `<machine>/` prefix, and
    the address carries that prefix exactly when `space.machine` is set.
  - `async startAgents(space)` → `false` when `slots(space)` is empty; else runs
    `exec(appHome() + "/bin/space-agents", ["up", bareId], { on: space.machine ?? null, timeout: 120000 })`
    (the script's lock wait, 60 s, plus one agent wait, 20 s, plus the far machine),
    selects the space's first tab named `agents` (`run("tab.select", { id })`), notifies the
    output lines (`title: "Agents in <space.name>"`, `level` `warning` when the code is not 0,
    `info` otherwise, `timeout: 4000`) and returns `true`. A space with slots but no tab named
    `agents` gets today's warning (`No agents tab in <space.name>`) after the run. An exec that
    rejects is a warning toast with its message, and returns `true`.
- `main.js`: `nav.agents` runs `if (!(await startAgents(active))) this.tab("agents")`, in the same
  serial loop. `init` first: when `props()?.agents` is set (the menu's overlay copy, Task 5) it runs
  `startAgents(spaces().find((s) => s.id === props().agents))` once, then
  `closeOverlay(props().overlay)`, and starts no command loop. Header lines for both.

- [ ] **Step 1: Write the failing `nav.test.js`**, in the style of `popup.test.js`. The entry points
  are driven through the stubbed `Nav` class itself: `commands: ["agents"]` on an active bare space
  execs `space-agents` and selects its agents tab; on an active space with no slot it selects the
  agents tab as today (`tab.select`, no `exec`), and on one with no agents tab it warns as today;
  a space with slots whose agents tab was renamed runs `space-agents` and then warns;
  `props: { agents: "sp1", overlay: "o" }` runs it once for `sp1` and records `closeOverlay("o")`,
  and reads no command. Then `startAgents` itself: a local space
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
- Modify: `tests/fixtures/herdr-app/menu.test.js` (and `menu-stubs.js` only if a stub is missing),
  `tests/herdr-app.test.sh` (two import checks)

**Interfaces:**
- `worktree-actions.js` exports `agentItems(spaceId)` → `[["Start agents", "agents", { space:
  spaceId }]]` when that space has a slot (same membership and label rule as `agents.js`'s
  `slots`, restated in a small local function whose comment names `mods/nav/agents.js` as its twin),
  else `[]`; and `agents(args)` → `openOverlay({ mod: "nav", kind: "window", frame: "none", width:
  2, height: 2, props: { agents: args.space } })` then `run("space.select", { id: args.space })`.
- `patch-mod` menu edits: edit 1's import line also imports `agentItems, agents`. The rows are
  computed once, when the menu opens, so the row chosen is the row shown even if a label goes in
  between (`choose(i)` recomputes `items`): a new edit after `    this.git = null;\n` in `init` sets
  `    this.agentRows = props()?.tab === "space" ? agentItems(props().target?.id) : [];\n`; edit 2's
  signature becomes `function items(p, git, retire, agentRows = []) {` and its two call sites pass
  `this.agentRows` last; a new edit puts `        ...agentRows,\n` after
  `        ["Rename", "space.rename", { id: tg.id }],\n`;
  a new edit turns `    else run(it[1], it[2]);\n` into
  `    else if (it[1] === "agents") agents(it[2]);\n    else run(it[1], it[2]);\n`. Each must
  match exactly once in the shipped menu (`~/.config/herdr-app/mods/menu/main.js` is the shipped
  copy the suite's `STUB_SHIPPED` mirrors; check it there).

- [ ] **Step 1: Write the failing cases** in `menu.test.js`: the patched menu's space items hold
  "Start agents" second when the space's terminal has a start label, and not when none has;
  choosing it records `openOverlay` with `mod: "nav"` and `props: { agents: "s1" }`, then
  `space.select`; with the label removed between opening the menu and choosing, the same index
  still chooses Start agents (no `space.close`, no worktree action). In `tests/herdr-app.test.sh`, the two checks that match the import literally
  (line ~1050, the patched menu; line ~1179, respaces' clone) check instead that the import from
  `./worktree-actions.js` binds `worktree`, `checkoutPlan`, `agentItems` and `agents`, in any
  order. A patch-mod case there already checks every edit matches once: confirm it covers the new
  edits.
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
  <root>'s space: <out>; no review was started`; non-empty `out` goes to stderr. Then, whenever a
  space was found and `codex_pane_ids` is empty, it is polled each second for up to
  `XREVIEW_AGENTS_WAIT` (default 30) seconds, whether or not this run started anything: another
  caller may have started Codex a moment before, and the app lists it a moment after the core.
- `dispatch`, at today's `pane="$(find_pane)"` (line ~1322): `root=$(pane_root)`, `lock_pane "of
  $root" "$root"`, then the round-cap block moved up unchanged, then `start_agents "$root"`, then
  `pane="$(find_pane)"`, then `proc` and `pane_guard` as today. `lock_pane`'s first argument is only
  ever used in its messages, which then read `the Codex pane of <root>`. `_slice_start` keeps
  `lock_pane "$pane" …`, and `pane_guard`'s messages keep the pane id.

- [ ] **Step 1: Write the failing cases.** `xreview-app-pane.test.sh`: `space ids` for a folder
  with one local and one remote space prints the local id only; an unknown folder prints
  nothing, exit 0. `xreview.test.sh` (stub `xreview-app-pane` answers `space ids` from
  `$P/space_ids`; a stub `space-agents` set through `XREVIEW_SPACE_AGENTS` logs its arguments and
  sets `$P/agent` to `codex`): with no Codex pane (`: > $P/agent`) and a space id, dispatch runs
  `space-agents up <id>` and the review goes on (a nonce on stdout); the stub failing: exit 1
  with `could not start the agents`; `XREVIEW_MAX_ROUNDS` reached with a space id: the cap
  refusal and no `space-agents` call; no space id: C3's "no Codex pane" refusal as today; a space
  id, a silent `space-agents` and a Codex pane that the stub lists only from its third `pane list`
  on: the review goes on; the same with a pane that never appears and `XREVIEW_AGENTS_WAIT=2`: the
  "no Codex pane" refusal. Update
  the dispatch lock-message expectations (lines ~1400, ~1496, ~1502, ~1515: contention, the
  helper failing, timing out and the key failing) to `the Codex pane of <root>`; line ~1421's
  prefix match and the `pane_guard` refusals stay as they are.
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
- [ ] **Step 5: The full gate.** On the final commit, `./tests/run.sh --changed`; record passed/total
  and each heavy suite's `needs:` line in the ledger. A red run is fixed before the final review.

## Amendments made in the run

Rulings on task reviews that change this plan's text, inside the spec; each is in the final report.

- **Task 1:** a terminal that closed between `hc ls` and `hc get` (the real hc answers exit 3 with a
  `not_found` error on stderr) is skipped without a line; any other failed get is still named.
- **Task 4:** `alt-a` never holds nav's command loop, and a start selects no tab (the spec's
  decision 1): `startAgents` shows a start toast, runs `space-agents`, then its outcome toast; nav
  starts a bare space in a task of its own, one per space at a time (a press on a space whose start
  runs does nothing).
- **Task 5:** Start agents opens the nav mod's copy and selects nothing, not the space either:
  focus stays where it was, as with `alt-a`.
- **Task 6:** a `space-agents` that fails is a warning on stderr with its exit status and output,
  not a refusal; the dispatch goes on, and `find_pane`'s "no Codex pane" refusal covers a Codex
  slot that did not start. The spec's rule is unchanged.
- **Final review:** `space-agents up` reads the space's labels once before the lock and exits 0,
  printing nothing, when no terminal holds one, so focusing a full space never waits behind another
  run (Done when 3); any doubt takes the lock and reads again. A hand-over that fails after it was
  sent still selects the space, and its agents tab, when one listing shows it, as a local
  `open-space` does. After a failed start the next `alt-a` on that space jumps to its agents tab,
  where the cause shows. `tests/fixtures/herdr-app/twins.test.js` holds `slots` and `agentItems`
  to one rule.
