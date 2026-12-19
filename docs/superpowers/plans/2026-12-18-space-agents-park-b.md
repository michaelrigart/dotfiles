# Park and wake a space's agents (increment B) Implementation Plan

> **For agentic workers:** run with the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Completed; do not run it again. Split by the spec's decision 4: tasks 1 to 3 are on
branch `feat/space-agents-park` (increment B1, PR #120), tasks 4 and 5 on branch
`feat/space-agents-keys` (increment B2, PR #121, opened stacked on B1 and rebased onto `main` once
B1 merged); task 6 (the finish) ran once in each line.

**Goal:** `alt-shift-a` and the menu's Park agents quit a space's idle Claude and Codex to their
shells; `alt-a`, the menu's Wake agents, `dev` and `xreview` bring each back into its exact session.
The resume mod leaves parked terminals alone.

**Architecture:** `bin/space-agents park <space-id>` checks each agent of the space against the
park rule, writes the resume mod's own record of it into the terminal's `michael.agent` label as
`{"park":{…}}`, and quits the agent with Ctrl+C pairs. `space-agents up` learns the park label: it
types the record's resume command, or its fresh one when the session was never written. The nav mod
gains `nav.park`, the menu two rows, and the resume mod's `classify` skips a parked terminal.

**Tech Stack:** zsh (`space-agents`), `hc`, app mods in JS under `jsc -m`
(`tests/fixtures/herdr-app/menu-stubs.js`), `sh` helpers `bin/session-running` and
`bin/session-written`.

**Spec:** `docs/superpowers/specs/2026-12-18-space-agents-on-demand-design.md` (signed `a1dd399`).
Done when 7–11 are this increment's. Increment A merged as PR #118, so this branch starts from
`main`, is reviewed against `main` and its PR targets `main`.

**Size:** the spec's estimate for B, 220 lines, times 1.7 (its decision 2): about 370 lines of
non-test code. `space-agents` about 250, the nav mod 50, the menu 30, the resume mod 30, `keys.json`
1. Past about 500 the controller splits it and records the split in the spec.

## Global Constraints

- Paths stay inside the spec's May touch. No new non-test file. New test files: stubs
  `tests/fixtures/herdr-app/stubs/{ps,mandate,xreview-rpc}`, each with a row in the subject map of
  the suite that loads it, in the same commit. Never `dot_local/bin/executable_codex`.
- Every `hc` call from `space-agents` goes through its `hcall` (identity dropped). Its pinned `PATH`
  stays as it is; `mandate`, `xreview-rpc`, `ps` and `jq` are found on it.
- The label key is `michael.agent`; its value is one JSON object, exactly a start label (as today)
  or `{"park":{"app","id","cwd","cmd","fresh"}}` with exactly those five keys.
- **A park record is valid** when: `app` is `claude` or `codex`; `id` is a lowercase UUID
  (`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`); `cwd` is an absolute path
  without control characters; `cmd` and `fresh` each match `^'<app>'( '([^']|'\\'')*')*$` (the
  resume mod's `quote`: single-quoted words and nothing else, so nothing in them is shell syntax)
  and hold no control character; `cmd` holds the word `'<id>'`. One zsh function judges it; park
  uses it before writing a label and `up` before typing one, so park never writes what `up` refuses.
- What is typed into a shell is `cd ${(qq)cwd} && <program><rest>`: `<program>` is the app's
  absolute path from `whence -p` on the pinned `PATH`, `(qq)`-quoted (the spec's decision 3),
  `<rest>` is the record's `cmd` or `fresh` after its leading `'<app>'`. Ctrl+C goes first, as today.
- Suites are executed, never run through an interpreter. Implementers run only the suites for what
  they changed. No dependency is added. Commit messages are imperative, with no tool attribution.

## Review Focus

1. A park record whose `cmd` holds shell syntax (`'claude'; rm -rf x`, `$(…)`, a newline, an
   unquoted word): refused by both `park` and `up`, nothing typed (T1 and T2 tests).
2. An agent that starts working between the check and a Ctrl+C pair: no key is sent, its park
   label goes (T1 test).
3. A parked terminal is never resumed by the resume mod: not lost, not on the button (T3 test).
4. `park` and `up` at once on one space: whatever types or sends a key holds the lock (the
   existing lock test covers `up`; T1 adds `park` against a held lock, and an `up` on a labeled
   slot against a held `park`). An `up` that finds no label anywhere still returns before the lock
   (increment A's rule, so focusing a full space never waits): beside a `park` that has not yet
   written its label, that is the order "up, then park", a legal one, and nothing is typed twice.
5. A park label never survives a failed park: every exit path after the label is set either
   parked the agent or removed the label, and says which (T1 tests).

---

### Task 1: `space-agents park`

**Depends on:** none.

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_space-agents`
- Modify: `tests/space-agents.test.sh`, `tests/subjects/space-agents.tsv`,
  `tests/fixtures/herdr-app/stubs/hc` (only if a knob is missing; update its header)
- Create: `tests/fixtures/herdr-app/stubs/ps`, `…/stubs/mandate`, `…/stubs/xreview-rpc`

**Interfaces:**
- `space-agents up|park <space-id>`; usage line `usage: space-agents up|park <space-id>`. `park`
  takes the lock first (same file and knob as `up`), then lists the space's terminals as `up` does.
- A terminal is a candidate when `hc get` shows `.foreground.name` `claude` or `codex`; any other
  terminal is skipped without a line. A candidate's existing `michael.agent` label (stale) is
  overwritten by the park label.
- Read per candidate: `.pid`, `.foreground.pid`, `.foreground.cwd`, `.status.app`, `.status.state`,
  `.title`. The checks run in this order and the first that holds prints `<t>: kept, <reason>`:
  1. `.status.app` is not the agent's (`claude-code` / `codex`) or `.status.state` is not `idle` or
     `done`: `it is <state>` (`unknown` when missing).
  2. The root process is not a shell: `ps -o comm= -p <pid>`, its basename less a leading `-`, is
     not one of `zsh bash sh dash ksh`: `no shell under it`.
  3. `mandate status`, run with the working directory `.foreground.cwd`, does not exit 0 printing
     `none` or a line starting `ended `: `its checkout's mandate is active`, or `its checkout's
     mandate cannot be read` for any other answer (a folder that is no checkout included).
  4. Claude only: in a `ps -axo pid=,ppid=,comm=` taken for this candidate, a process whose parent
     is `.foreground.pid` has a `comm` basename (less a leading `-`) of a shell above or
     `sandbox-exec`: `a command is running in it`. Or `hc ls --json` (every terminal, read for this
     candidate) lists a terminal whose `.parent` is `<t>` and whose `.state` is `live`: `a
     sub-agent terminal is open`. A failed `ps` or listing: `its processes cannot be read`.
     Nothing here is read once per run: an earlier candidate's rungs take seconds.
  5. Codex only: the session id is the first lowercase UUID in `.title`; none: `its session cannot
     be read`. `xreview-rpc thread-status --thread <id>` fails, prints no `.status` string, or one
     other than `idle` or `notLoaded`: `its thread is <status>` (`unknown` when unreadable).
  6. The session now running: Claude's is `.sessionId` of `$HOME/.claude/sessions/<foreground
     pid>.json`, Codex's the title's id. The record is `.["resume.sessions"][<t>]` of
     `${HERDR_APP_HOME:-$HOME/.config/herdr-app}/shared.json`, which holds more than a park record
     does (`pid`, `quit`, `sent`): it is first cut down to `{app, id, cwd, cmd, fresh}` (`jq`), and
     that projection is what is judged and written. No record, one of another `app`, one whose `id`
     is not that session, or a projection that is not a valid park record: `no resume record for
     its session`. The suite's `shared.json` records carry a `pid` as the mod writes them.
- Then, per candidate that passed: `hc label <t> 'michael.agent={"park":{…}}'` (the record's five
  keys, `jq -c`); a failed label: `<t>: cannot read it (hc label failed)`, exit 1. Then up to three
  rungs. Before each: `hc get` again. A shell in front under the root pid (`up`'s rule) ends it:
  after a rung, with `<t>: parked <app>`; before the first rung the agent stopped by itself, so the
  label is removed and the line is `<t>: kept, it quit by itself` (it was never parked, and falls
  to the resume button as any quit agent does). Anything else in front than the same
  `.foreground.pid` and name, a session that is no longer the label's, or any of checks 1 to 6
  holding now, removes the label and prints `<t>: kept, it changed while parking`. Neither changes
  the exit status. The checks before a rung are the same function as the first pass, run again on
  fresh reads of everything (`hc get`, `ps`, the listing, `mandate status`, `thread-status`, the
  registry file and `shared.json`), so no rule has one copy for the first look and another for the
  rungs. Otherwise `hc keys <t>
  ctrl+c`, half a second, `hc keys <t> ctrl+c`, then `hc get` each second for up to
  `SPACE_AGENTS_RUNG_WAIT` (default 5) seconds until a shell is in front. After the third rung
  without one: the label is removed, `<t>: did not quit; its park label is removed`, exit 1. A label
  that cannot be removed says so in that line (`…; its park label could not be removed`), exit 1.
- Candidates are parked one after the other. Exit 0 when every candidate was parked or kept by a
  check; 1 on any `cannot read it`, `did not quit`, the lock or the listing; 2 on usage. No
  candidate: no output, exit 0.

Stubs, each logging its arguments to `$STUB_LOG`: `ps` answers `-o comm= -p <pid>` from
`$STUB_DIR/comm-<pid>` (default `zsh`) and `-axo …` from `$STUB_DIR/ps-all` (default empty; exit 1
when `$STUB_DIR/ps-fail` exists); `mandate` prints `$STUB_DIR/mandate-out` (default `none`) and
exits with `$STUB_DIR/mandate-rc` (default 0), logging its working directory; `xreview-rpc` prints
`$STUB_DIR/thread-<id>` (default `{"loaded":true,"status":"idle","running":false}`) and fails when
`$STUB_DIR/thread-fail` exists. The suite links them into the scratch `$HOME/.local/bin` beside
`hc`. For the rungs the `hc` stub needs a swap on `keys`: at the Nth `keys <t>` call, N from
`$STUB_DIR/keyed-<t>.after` (default 2), `$STUB_DIR/keyed-<t>.json` is merged over `get-<t>.json`
(`jq -s '.[0] * .[1]'`) and removed. A keyed fixture holds only `foreground`, `status` and `title`,
never `labels`, so the label a later `up` reads is the one `park` wrote.

- [ ] **Step 1: Write the failing cases** in `tests/space-agents.test.sh` (`SPACE_AGENTS_RUNG_WAIT=1`).
  Fixtures: an idle Claude `t1` (pid 100, foreground pid 101, session file under the scratch
  `HOME`, record in a scratch `shared.json`) and an idle Codex `t2` (title holding its id).
  - both idle, `keyed-*.json` showing zsh under the root pid: lines `t1: parked claude`, `t2: parked
    codex`, exit 0; the log holds each terminal's `label` call before its first `keys` call, the
    label's JSON is exactly the record's five keys, and exactly two `keys … ctrl+c` per terminal.
  - one case per reason of checks 1–6 (working, blocked, no status, a root `comm` of `claude`, an
    active mandate, `mandate` exiting 1, a `zsh` child, a `sandbox-exec` child, a child `node` alone
    (parked), a live terminal with `parent` `t1`, a finished one (parked), `ps-fail`, a title
    without an id, `thread-fail`, a thread `active`, a thread `notLoaded` (parked), no record,
    a record of another id, a record whose `cmd` is `'claude'; rm -rf x`): the line, no `label` and
    no `keys` call for that terminal, exit 0, and the other terminal still parked.
  - `mandate` ran in the agent's folder (the stub's logged working directory).
  - the agent turns `working` after the label (a second `get` fixture): no `keys`, the label
    removed, `kept, it changed while parking`.
  - a sub-agent terminal appears after the first candidate's checks (the stub `hc ls` answers
    `hc-ls-all-2.json` from its second unfiltered listing on): the second Claude is kept with `a
    sub-agent terminal is open`; and one that appears between a candidate's label and its first
    rung: no `keys`, the label removed, `kept, it changed while parking`. The same for a thread
    that turns `active` between a Codex's label and its first rung, and for a mandate that turns
    active between the first rung and the second (the `mandate` stub answers `mandate-out-2` from
    its Nth call on, N in `mandate-after`): two `keys` in all, the label removed.
  - a shell is in front at the read after the label, before any key: no `keys`, the label removed,
    `kept, it quit by itself`, exit 0.
  - `up` on a space with a start slot while a `park` run holds the lock (the stub's `hold-send`
    pattern on `keys`, `STUB_HOLD_KEYS=1`): `up` with `SPACE_AGENTS_LOCK_WAIT=1` exits 1 with the
    lock message and sends nothing.
  - it never quits: six `keys` calls, the label removed, `did not quit; its park label is removed`,
    exit 1. With `labelfail-t1` set after the first label: the other wording, exit 1.
  - it quits after the second rung: four `keys`, `parked claude`.
  - a terminal with a shell or `vim` in front, and a start slot: no line, nothing sent.
  - the lock held by another process: exit 1, the lock message, nothing sent.
  - identity: every `hc` log line of a park run ends `id=unset scope=unset`.
  - usage: `park` without an id, `park hercules/sp1`, a third verb: exit 2.
- [ ] **Step 2: Run it; the new cases fail.** `./tests/space-agents.test.sh`.
- [ ] **Step 3: Implement** `park` to the Interfaces above; the record check is one function Task 2
  reuses. Extend the header comment: the verb, the rule, label before quit, the rungs.
- [ ] **Step 4: Run** `./tests/run.sh space-agents herdr-app` (the `hc` stub is shared); green.
- [ ] **Step 5: Subject map and commit.** Rows for the three stubs (`sh -`). Commit
  `Add space-agents park for a space's idle agents`.

### Task 2: `space-agents up` wakes parked slots

**Depends on:** Task 1 (the park label and the record check).

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_space-agents`
- Modify: `tests/space-agents.test.sh`, `tests/subjects/space-agents.tsv` (rows for
  `bin/executable_session-running` and `executable_session-written`, `sh -`),
  `tests/herdr-app.test.sh` (one `open-space` case; its scratch bin, line ~20, gains
  `session-running` beside the `space-agents` and `session-written` it already stages),
  `tests/subjects/herdr-app.tsv` if that row is missing

**Interfaces:**
- `up` accepts a park label beside a start label. One that is not exactly `{"park":<valid
  record>}`: `<t>: label refused (<why>)`, nothing typed, exit 1.
- A park slot follows the start slot's rules for what is in front (an agent already there: label
  removed; another program: kept and named; no shell: unreadable). With a shell in front:
  `session-running <app> <id>` must exit 1, else `<t>: kept, its session runs elsewhere or cannot
  be told`, label kept, exit 1. Then `session-written <app> <id>`: exit 0 types the record's `cmd`,
  any other exit its `fresh`. Both helpers are found next to the script (`${0:A:h}/session-running`,
  as `open-space` finds `space-agents`).
- The wait and the label's removal are the start slot's. Lines: `<t>: resumed <app>` or
  `<t>: started <app> fresh (its session was never written)`; not started in time keeps the label.
- The suite runs a copy of the script beside copies of the two real helpers, under their deployed
  names, in the scratch `$HOME/.config/herdr-app/bin`; every existing case runs that copy too.

- [ ] **Step 1: Write the failing cases.**
  - a Claude park slot whose transcript exists under the scratch `HOME`
    (`.claude/projects/x/<id>.jsonl`): the typed text is `cd '/r' && '<abs claude>' '--resume'
    '<id>'` (the stub `claude` on the pinned `PATH`), `t1: resumed claude`, the label removed.
  - the same without a transcript: `'<abs claude>'` alone, the `fresh` line.
  - a Codex park slot with flags (`'codex' 'resume' '--sandbox' 'read-only' '<id>'`) and a rollout
    file: typed with the absolute `codex` and the flags as written.
  - a session that runs (a live pid's registry file, as `tests/herdr-app-resume.test.sh` builds
    one): `kept, its session runs elsewhere or cannot be told`, nothing typed, label kept, exit 1.
  - refused labels, nothing typed: `cmd` with `; rm`, with `$(x)`, with a newline, an unquoted
    word, a `cmd` of the other app, a `cmd` without the id, an id in upper case, a relative `cwd`,
    a sixth key, `{"park":{…},"start":"claude"}`.
  - a cwd `/r/a b'c`: typed as `cd '/r/a b'\''c' && …`.
  - a space with one start slot, one park slot and a running agent: both slots get their commands.
  - a park round trip: `park` (Task 1's fixtures), then `up` on what it left: the session id typed
    is the one parked.
  - `tests/herdr-app.test.sh`, beside the bare-space cases: `open-space <folder>` on an existing
    space whose terminal carries a park label sends its resume command and selects the agents tab
    (done when 9; `xreview` and the `dev` hand-over reach `up` through paths A's SA2 and L cases
    already pin).
- [ ] **Step 2: Run** `./tests/space-agents.test.sh`; the new cases fail.
- [ ] **Step 3: Implement.** Header comment: the park label and the two helpers.
- [ ] **Step 4: Run** `./tests/run.sh space-agents herdr-app`; green.
- [ ] **Step 5: Commit** `Wake parked agents into their sessions with space-agents up`.

### Task 3: The resume mod leaves parked terminals alone

**Depends on:** none.

**Files:**
- Modify: `dot_config/herdr-app/mods/resume/decide.js`, `dot_config/herdr-app/mods/resume/main.js`
- Modify: `tests/herdr-app-resume.test.sh`, `tests/herdr-app.test.sh` (the jsc block runs the new
  test), `tests/fixtures/herdr-app/menu-stubs.js` (`machines`, `readTextFile`, and `hc` answering
  from `app().hc` when a test sets it), `tests/subjects/herdr-app.tsv`
- Create: `tests/fixtures/herdr-app/resume.test.js`

**Interfaces:**
- `Seen` gains `parked` (boolean): the terminal's `michael.agent` label parses to an object whose
  `park` is an object. `decide.js` documents it.
- `classify`: a seen terminal with a shell in front, a record and `parked` is neither `button` nor
  `lost` and starts no `firstSeen` entry, whatever its pid; its record is marked `quit` when it was
  not (`changed`). An agent in front is handled as today, parked or not.
- New in `decide.js`: `isParked(labels)` (the label rule above) and `mayType(t, rec, shells)` →
  whether a resume command may be typed into the terminal `hc get` just answered as `t`: a shell of
  `shells` in front, the record's pid when it has one, and not `isParked(t.labels)`. It replaces
  the condition `send` holds inline today.
- `main.js`: `scan` sets `parked` with `isParked` from the `hc get` it already makes; `send` asks
  `mayType`, so a terminal parked between the scan and the send gets nothing typed. Header comment:
  one sentence on parked terminals and `bin/space-agents`.

- [ ] **Step 1: Write the failing cases** in the suite's `classify` block: a parked terminal at a
  shell under its record's pid: not on the button, record marked quit; under another pid, settled
  past `SETTLE`: not lost, no `again`; the same terminal once its label is gone: on the button, as a
  quit one is today; a parked label with the agent still in front: the record is kept as today.
  `mayType`: a shell under the record's pid: yes; the same with a park label: no; another pid: no;
  an agent in front: no; a record without a pid: yes. `isParked`: an object under `park`: yes;
  `{"park":null}`, a start label, bad JSON, no label: no.
  `resume.test.js` (the mod's `main.js` stubbed with `menu-stubs.js`, as `nav.test.js` runs the nav
  mod) drives the wiring: `Resume.prototype.send` with a record the scan found eligible and an
  `hc get` that answers a shell under the record's pid sends `cd … && <cmd>`; the same with a park
  label in that answer records no `hc send`; and a `scan` over a parked terminal at a shell leaves
  `button` empty.
- [ ] **Step 2: Run** `./tests/herdr-app-resume.test.sh`; they fail.
- [ ] **Step 3: Implement** both files.
- [ ] **Step 4: Run** `./tests/run.sh herdr-app-resume herdr-app`; green. Revert check: with
  `send`'s old inline condition back, the `resume.test.js` park case fails.
- [ ] **Step 5: Commit** `Keep the resume mod off parked terminals`.

### Task 4: `alt-shift-a` parks, `alt-a` wakes

**Depends on:** Task 1 (runs `space-agents park`; reads its lines and exit).

**Files:**
- Modify: `dot_config/herdr-app/mods/nav/agents.js`, `dot_config/herdr-app/mods/nav/main.js`,
  `dot_config/herdr-app/keys.json.tmpl`
- Modify: `tests/fixtures/herdr-app/nav.test.js`, and any suite case that pins `keys.json`'s
  bindings

**Interfaces:**
- `agents.js`: `agentOf` also accepts `{park: <object>}`, so `slots` returns parked terminals and
  `alt-a` runs `up` for them; `startAgents`' first toast reads `Waking agents in <name>` when any
  slot is parked. New `running(space, all = terminals())` → the space's terminals (the membership
  rule of `slots`) where an agent runs or may run: `report.app` is `claude-code` or `codex`, or,
  for an agent that never reported, the terminal's `program` names Claude or Codex (read `Program`
  in `~/.config/herdr-app/herdr.d.ts` for its fields; the comment names them). It errs towards
  offering Park: `space-agents park` judges, and names what it keeps. New `async
  parkAgents(space)`: no `running` terminal → toast `No agents running in <name>` and no `exec`;
  else a start toast, `exec(appHome() + "/bin/space-agents", ["park", bareId], { on: space.machine
  ?? null, timeout: 120000 })`, then one toast `Agents in <name>` with the output lines (`Nothing
  was parked` when empty), `warning` when the exit is not 0. A rejected `exec` is a warning toast.
- `main.js`: command `park` runs `parkAgents` for the active space in a task of its own, sharing
  `this.starting` with `agents` (one run per space, whichever kind; a press during it does
  nothing). A wake that fails is a failed start: the next `alt-a` on that space jumps to its
  agents tab, where the cause shows, and the one after tries again (increment A's rule, unchanged;
  the wake itself still selects nothing). A park that fails changes nothing for later presses. The
  overlay copy takes `props.action === "park"` and runs `parkAgents` instead. Header lines for
  `nav.park` and the prop.
- `keys.json.tmpl`: `"alt-shift-a": "nav.park"` beside `alt-a`.

- [ ] **Step 1: Write the failing cases** in `nav.test.js`: `commands: ["park"]` on a space with a
  running agent execs `park sp1` and toasts its lines; on a remote space, `on: "otherbox"` and the
  bare id; on a space whose only agent has no report but a Claude `program`, it still execs `park`
  (the script then says why it was kept); with no running agent, one toast and no `exec`; exit 1 is a warning; a `park` press
  while a start of that space runs does nothing; `alt-a` on a space with only a park label execs
  `up` and its first toast says Waking; a wake that exits 1 selects nothing, the next `alt-a`
  selects the agents tab without an `exec`, and the one after execs `up` again; a park that exits 1
  leaves the next `alt-a` and `park` press as they would be; `props: { agents: "sp1", action:
  "park", overlay: "o" }` parks once and closes the overlay.
- [ ] **Step 2: Run** `./tests/run.sh herdr-app`; they fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `./tests/run.sh herdr-app herdr-app-link`; green.
- [ ] **Step 5: Commit** `Park a space's agents with alt-shift-a and wake them with alt-a`.

### Task 5: "Wake agents" and "Park agents" in the space menu

**Depends on:** Task 4 (the overlay copy's `action` prop; `running`'s rule, whose twin this adds).

**Files:**
- Modify: `dot_config/herdr-app/patches/worktree-actions.js`
- Modify: `tests/fixtures/herdr-app/twins.test.js`, `tests/fixtures/herdr-app/menu.test.js`

**Interfaces:**
- `agentItems(spaceId)` → in this order: `["Wake agents", "agents", { space }]` when a terminal of
  the space carries a park label, else `["Start agents", "agents", { space }]` when one carries a
  start label; then `["Park agents", "agents", { space, action: "park" }]` when an agent runs in
  one (the twin of `running`). `agents(args)` passes `action` on in the overlay's props.
  `bin/patch-mod` needs no change: the menu already spreads the rows it is given.
- `twins.test.js` holds both rules to one table: `slots` against the Start/Wake row, `running`
  against the Park row, with park-label cases added (an object, `{"park":null}`, `{"park":"x"}`)
  and, for the Park row, a reported agent, an agent known only by `program`, and a plain shell.

- [ ] **Step 1: Write the failing cases**: the twin table; in `menu.test.js`, a parked space shows
  Wake agents and no Start agents; a space with one parked and one running agent shows Wake then
  Park; choosing Park records `openOverlay` with `props: { agents: "s1", action: "park" }` and no
  `space.select`; the rows are still the ones worked out when the menu opened.
- [ ] **Step 2: Run** `./tests/run.sh herdr-app`; they fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `./tests/run.sh herdr-app`; green.
- [ ] **Step 5: Commit** `Offer Wake agents and Park agents in the space menu`.

### Task 6: The cheatsheet note, the live check and the gate

**Depends on:** in B1's line, Tasks 1–3; in B2's line, Tasks 4–5 and B1's branch.

The controller of each line does this task itself, once per increment (the spec's decision 4).
Step 1 was done in B1's line. Steps 2 to 5 run in both lines, each with its own branch's scripts
and against its own base: done when 11 asks for the live check before each PR.

- [ ] **Step 1:** In the vault note `1. Inbox/2026-07-14-terminal-ide-cheatsheet.md`: `alt-shift-a`
  parks the space's idle agents, `alt-a` wakes them, and the menu's two items.
- [ ] **Step 2: Live check on fenrir** with the branch's scripts, copied under their deployed names
  into a scratch bin, on a scratch repository under `~/Code/Scratch`: a bare space, `up`, one short
  message to each agent (`hc send`, with no Ctrl+C before it: each is idle at its own prompt), `park`
  → both `parked`, `ps` shows no `claude` or `codex` under the space's root pids; `up` → `hc get`
  and the registry file show the same session ids. Then the never-written case: quit that Claude
  (Ctrl+C pair), type `claude` into its shell so a new session starts, send it no message, read its
  id from the registry file and check `session-written` answers 1 for it; `park`, then `up` → the
  line says it started fresh, and a Claude runs there. Then a Claude running a background Bash command → `park`
  keeps it (`a command is running in it`); if it parks, the rule widens to all descendants (the
  mandate's expected decision 1), recorded in the spec and reviewed before the fix. The mods are
  not part of this check: nothing is deployed, the running app loads the installed mods, and the
  spec's live check is the scripts. Their decisions are held by the jsc cases; `alt-a`,
  `alt-shift-a` and the menu on a real space are Michael's look after the merge (done when 11).
- [ ] **Step 3: The same on hercules** through `hc exec --on hercules`, scripts copied to a scratch
  folder there. Close both scratch spaces (`space.close` with `"confirmed": true`); removing the
  scratch folders waits for the end of the run.
- [ ] **Step 4:** Record both in the ledger; anything unexpected is a finding for the final review.
- [ ] **Step 5: The size check and the full gate.** `change-facts <base>...HEAD` (B1: `main`;
  B2: `feat/space-agents-park`); B was split at this step, and an increment that passes its
  estimate in decision 4 by half is split again and recorded. On the final commit, `./tests/run.sh --changed`; record
  passed/total and each heavy suite's `needs:` line. Only B2, the last increment, sets the spec's
  Status to `Implemented` with its PR, in its final pre-merge commit; B1 leaves it `In progress`.

## Amendments made in the run

Rulings on task reviews that change this plan's text, inside the spec; each is in the final report.

- **Task 1:** `hc ls --json` carries no `parent` (checked on the live core: `address`, `agent`,
  `cwd`, `state`, `status`, `turn`, `where`) and lists live terminals only. Check 4's sub-agent
  rule therefore reads `hc get` of each listed terminal of this machine (the unfiltered listing
  also holds other machines' terminals, as `<machine>/<id>`: those are never read; a sub-agent
  terminal is on its Claude's machine) and keeps the Claude when one answers
  `.parent` equal to its address; one that closed since the listing is skipped, any other failed
  read is `its processes cannot be read`. Check 1 prints `it is unknown` when `.status.app` is not
  the agent's own, whatever the state says. The `ps` stub existed already and is extended; the
  `mandate` and `xreview-rpc` stubs answer per folder and per call where a case needs it. A failed
  `hc keys` or `hc get` after the label removes the label, names it and exits 1.
  A missing `.foreground.cwd` is `its checkout's mandate cannot be read`, with no `mandate` run.
- **Task 1, from the live check:** a Codex's title holds its full session id only until its thread
  has a name; after that it starts with the id's first 29 characters and `...`. A Codex's session
  is therefore named by the id prefix at the start of its title (29 to 36 characters), its record
  is read before the thread check and must hold an id starting with that prefix, and the thread is
  asked by the record's full id.
- **Final review:** the last thing before each Ctrl+C pair is one more `hc get` of the terminal
  (same foreground pid and name, the agent's own status, idle or done, the title's prefix), after
  the checks; the last thing before `up` types into any slot is a fresh read showing a shell in
  front. `session-written` answering anything but 0 or 1 keeps the label (`kept, whether its
  session was written cannot be told`). A `park` that is killed (TERM, INT, HUP) releases the
  label of the terminal it was quitting, unless a shell is already in front there.
- **Split:** the size check read 610 lines, so tasks 4 and 5 moved to increment B2 (the spec's
  decision 4). They were built and reviewed in this run; B2's line takes their commits
  (`a1ce60e`, `9bfcf44`, and the nav and `patch-mod` parts of `8e18868`) onto its branch.
- **Pre-merge review:** a park record's `cmd` must resume its id the way the resume mod writes it (`'claude' … '--resume' '<id>'` last, `'codex' 'resume' … '<id>'` last), not merely contain it; and `up` asks `session-running` after `session-written`, right before the last read.
- **Task 4 and 5, B2's final review:** `running` and its twin read the app's own `program.agent`
  flag, not a program that "names Claude or Codex": the flag is the documented field, it is true
  for any agent, and `space-agents park` skips what is neither. A terminal that carries a park label
  is not running, whatever its report says: the app keeps an agent's last report after it has quit,
  so a just-parked space would otherwise offer Park agents beside Wake agents. An agent started by
  hand in a terminal that still carries a park label is offered Wake first, which removes the label.
