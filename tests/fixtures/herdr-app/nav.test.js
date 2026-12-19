// What the nav mod does for alt+a, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): on a bare space it starts the space's agents
// with bin/space-agents in a task of its own, never selecting a tab, else it jumps to that tab as
// before; the menu's overlay copy (props.agents) starts them once and closes itself. Then startAgents
// on its own. alt+shift+a parks a space's agents the same way, and alt+a wakes the parked ones.
import Nav from "./nav.js";
import { slots, running, startAgents, parkAgents } from "./agents.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, JSON.stringify(got) === JSON.stringify(want), got);
const settle = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setTimeout(r, 0)); };

const claude = JSON.stringify({ start: "claude", cwd: "/r" });
const tab = { id: "tb-agents", name: "agents" };
const local = (tabs = [tab]) => ({ id: "sp1", name: "r", active: true, tabs });
const remote = { id: "otherbox/sp2", name: "far", machine: "otherbox", active: true, tabs: [{ id: "otherbox/tb-agents", name: "agents" }] };
const slot = { address: "t1", labels: { "herdr.space": "sp1", "michael.agent": claude } };
const done = (stdout = "t1: started claude\n", code = 0) => async () => ({ code, stdout, stderr: "" });

const start = async (world) => {
  globalThis.__herdr = { calls: [], exec: done(), ...world };
  const cx = { spawn: (f) => f(cx), timer: { after: (_ms, f) => f() } };
  new Nav().init({}, cx);
  await settle();
  return globalThis.__herdr;
};
const names = (calls) => calls.map(([name, args]) => (name === "run" ? `run ${args[0]}` : name));
const call = (calls, name) => calls.filter(([n]) => n === name);

const selected = (calls) => calls.filter(([n, a]) => n === "run" && a[0] === "tab.select").map(([, a]) => a[1].id);
const toast = (calls, i) => call(calls, "notify")[i][1][0];

// alt+a on an active space.
let app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [slot, { address: "t2", labels: {} }] });
is("alt+a on a bare space tells it is starting, runs space-agents up and tells the outcome, selecting nothing", names(app.calls), ["notify", "exec", "notify"]);
is("...the first toast", toast(app.calls, 0), { title: "Starting agents in r", level: "info", timeout: 2500 });
is("...exec: the script, the bare id, here, with room for the lock wait and the agents",
  call(app.calls, "exec")[0][1], ["/app/bin/space-agents", ["up", "sp1"], { on: null, timeout: 120000 }]);
is("...the outcome", toast(app.calls, 1), { title: "Agents in r", body: "t1: started claude", level: "info", timeout: 4000 });

app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [{ address: "t2", labels: {} }] });
is("alt+a on a space with no slot selects the agents tab and runs nothing", [names(app.calls), selected(app.calls)], [["run tab.select"], ["tb-agents"]]);
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local([])], terminals: [] });
is("alt+a on a space with no slot and no agents tab warns as before",
  [names(app.calls), app.calls[0]?.[1][0]?.title, app.calls[0]?.[1][0]?.level], [["notify"], "No agents tab in r", "warning"]);
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local([{ id: "tb-x", name: "chat" }])], terminals: [slot] });
is("alt+a on a space with slots and no agents tab starts them, with no warning", names(app.calls), ["notify", "exec", "notify"]);
app = await start({ props: { overlay: null }, commands: ["runtime"], spaces: [local([{ id: "tb-rt", name: "runtime" }])], terminals: [slot] });
is("alt+r is still a plain jump", names(app.calls), ["run tab.select"]);

// A start does not hold the keys. Commands come one at a time, as the person presses them; the
// run is held until the test lets it end.
const live = async (world) => {
  const waiting = [], queued = [];
  const ends = [];
  const commands = { shift: () => new Promise((r) => (queued.length ? r(queued.shift()) : waiting.push(r))) };
  const press = async (c) => { if (waiting.length) waiting.shift()(c); else queued.push(c); await settle(); };
  const exec = () => new Promise((r) => ends.push(() => r({ code: 0, stdout: "t1: started claude\n", stderr: "" })));
  const app = await start({ props: { overlay: null }, commands, exec, ...world });
  return { app, press, finish: async () => { ends.splice(0).forEach((f) => f()); await settle(); } };
};
const execs = (app) => call(app.calls, "exec").length;
const sofar = (app) => names(app.calls).join(", ");

let w = await live({ spaces: [local([tab, { id: "tb-rt", name: "runtime" }])], terminals: [slot], focused: { terminal: "t9" } });
await w.press("agents");
is("alt+a on a bare space tells and starts the run, which has not ended", sofar(w.app), "notify, exec");
await w.press("left");
await w.press("runtime");
is("a move and alt+r pressed while a start runs are handled at once, before it ends",
  [sofar(w.app), call(w.app.calls, "hc").slice(-1)[0]?.[1][0]], ["notify, exec, hc, hc, run tab.select", ["keys", "t9", "ctrl+h"]]);
await w.press("agents");
is("alt+a pressed during its own space's start does nothing: no jump, no second run", sofar(w.app), "notify, exec, hc, hc, run tab.select");
w.app.terminals = [{ address: "t1", labels: { "herdr.space": "sp1" } }];
await w.press("agents");
is("alt+a pressed during the start, after space-agents has removed the labels, still does nothing: no jump, no second run",
  [sofar(w.app), execs(w.app)], ["notify, exec, hc, hc, run tab.select", 1]);
w.app.terminals = [slot];
await w.finish();
is("the run ending tells once and selects no tab", [sofar(w.app), selected(w.app.calls)], ["notify, exec, hc, hc, run tab.select, notify", ["tb-rt"]]);
await w.press("agents");
is("alt+a after the run ended starts again when the space still has a slot (a label stays when its agent did not report)",
  sofar(w.app).split(", ").slice(-2).join(", "), "notify, exec");
await w.finish();
w.app.terminals = [];
await w.press("agents");
is("alt+a after the run ended, on a space with no slot left, only selects the agents tab",
  [sofar(w.app).split(", ").slice(-2).join(", "), selected(w.app.calls)], ["notify, run tab.select", ["tb-rt", "tb-agents"]]);
is("...and runs space-agents no more", call(w.app.calls, "exec").length, 2);

// The labels go as the agents report, before the run ends: the press during it still does nothing, and
// the first one after it jumps.
w = await live({ spaces: [local()], terminals: [slot] });
await w.press("agents");
w.app.terminals = [];
await w.press("agents");
is("alt+a during a start whose labels are all gone does nothing", [sofar(w.app), selected(w.app.calls)], ["notify, exec", []]);
await w.finish();
await w.press("agents");
is("...and once the run ended it selects the agents tab", [execs(w.app), selected(w.app.calls)], [1, ["tb-agents"]]);

// One space's start does not stop another's.
const other = { id: "sp3", name: "b", active: false, tabs: [{ id: "tb-b-agents", name: "agents" }] };
const slotB = { address: "t3", labels: { "herdr.space": "sp3", "michael.agent": claude } };
w = await live({ spaces: [local(), other], terminals: [slot, slotB], focused: { terminal: "t9" } });
await w.press("agents");
w.app.spaces[0].active = false; w.app.spaces[1].active = true;
await w.press("agents");
is("alt+a on another bare space while the first one's start runs starts that one too, both held at once",
  [call(w.app.calls, "exec").map((c) => c[1][1].join(" ")), sofar(w.app)], [["up sp1", "up sp3"], "notify, exec, notify, exec"]);
await w.press("agents");
is("...and a press on that space while its own start runs does nothing", [call(w.app.calls, "exec").length, sofar(w.app)], [2, "notify, exec, notify, exec"]);
await w.finish();
is("...both ending tell, and select nothing", [sofar(w.app), selected(w.app.calls)], ["notify, exec, notify, exec, notify, notify", []]);
w.app.spaces[0].active = true; w.app.spaces[1].active = false;
await w.press("agents");
is("once both starts ended nothing is held: alt+a starts again", call(w.app.calls, "exec").length, 3);

// A start that fails outside its exec (here terminals() throws once, inside startAgents) warns, clears
// its entry, and the next press starts.
w = await live({ spaces: [local()], terminals: [slot] });
let reads = 0;
const all = w.app.terminals;
Object.defineProperty(w.app, "terminals", { get() { if (++reads === 2) throw new Error("terminals gone"); return all; } });
await w.press("agents");
is("alt+a whose start throws warns",
  [names(w.app.calls), toast(w.app.calls, 0).level, toast(w.app.calls, 0).body], [["notify"], "warning", "terminals gone"]);
await w.press("agents");
is("...and the next press jumps to the agents tab, running nothing", [names(w.app.calls), selected(w.app.calls)], [["notify", "run tab.select"], ["tb-agents"]]);
await w.press("agents");
is("...and the one after starts the agents", names(w.app.calls), ["notify", "run tab.select", "notify", "exec"]);

// A start that keeps failing must not trap alt+a: the press after a failure goes to the agents tab,
// where the cause is visible; the press after that tries again. A start that succeeds is forgotten.
const refuse = async () => ({ code: 1, stdout: "t1: kept, nvim is running there\n", stderr: "" });
w = await live({ spaces: [local()], terminals: [slot], exec: refuse });
await w.press("agents");
is("alt+a whose run exits non-zero tells and warns", [sofar(w.app), toast(w.app.calls, 1).level], ["notify, exec, notify", "warning"]);
await w.press("agents");
is("...then alt+a jumps to the agents tab and does not run again", [execs(w.app), selected(w.app.calls)], [1, ["tb-agents"]]);
await w.press("agents");
is("...then alt+a starts again", execs(w.app), 2);
await w.press("agents");
is("...and a failure again is remembered again: the press after it jumps", [execs(w.app), selected(w.app.calls)], [2, ["tb-agents", "tb-agents"]]);

w = await live({ spaces: [local()], terminals: [slot], exec: async () => { throw new Error("no such host"); } });
await w.press("agents");
await w.press("agents");
is("an exec that rejects is a failed start too: the next alt+a jumps", [execs(w.app), selected(w.app.calls)], [1, ["tb-agents"]]);

let outcome = refuse;
w = await live({ spaces: [local()], terminals: [slot], exec: (...a) => outcome(...a) });
await w.press("agents");
await w.press("agents");
outcome = async () => ({ code: 0, stdout: "t1: started claude\n", stderr: "" });
await w.press("agents");
is("a start that succeeds after a failure ran (the jump forgot the failure)", [execs(w.app), selected(w.app.calls)], [2, ["tb-agents"]]);
await w.press("agents");
is("alt+a after a successful start, on a space with a slot left, starts: no jump", [execs(w.app), selected(w.app.calls)], [3, ["tb-agents"]]);

w = await live({ spaces: [local(), other], terminals: [slot, slotB], exec: refuse, focused: { terminal: "t9" } });
await w.press("agents");
w.app.spaces[0].active = false; w.app.spaces[1].active = true;
await w.press("agents");
is("a failed start is remembered for its own space only: another bare space still starts", [execs(w.app), selected(w.app.calls)], [2, []]);

// The menu's overlay copy.
app = await start({ props: { overlay: "o", agents: "sp1" }, commands: ["agents"], spaces: [local()], terminals: [slot] });
is("the overlay copy starts the agents of its space once, selects no tab and closes itself", names(app.calls), ["notify", "exec", "notify", "closeOverlay"]);
is("...closing its own overlay", call(app.calls, "closeOverlay")[0][1], ["o"]);
is("...and reads no command", app.commands, ["agents"]);
app = await start({ props: { overlay: "o", agents: "sp9" }, spaces: [local()], terminals: [slot] });
is("the overlay copy of a space that is gone only closes", names(app.calls), ["closeOverlay"]);
app = await start({ props: { overlay: "o", agents: "sp1" }, spaces: [local()], terminals: [slot], exec: async () => { throw new Error("boom"); } });
is("the overlay copy closes after a run that failed", names(app.calls), ["notify", "exec", "notify", "closeOverlay"]);

// startAgents itself.
const go = async (space, world) => {
  globalThis.__herdr = { calls: [], exec: done(), spaces: [space], ...world };
  const r = await startAgents(space);
  return [r, globalThis.__herdr.calls];
};
let [r, calls] = await go(local(), { terminals: [slot, { address: "t2", labels: {} }] });
is("a local space with a slot: true, and the same calls as alt+a's start (its exec and toasts are pinned above)",
  [r, names(calls)], [true, ["notify", "exec", "notify"]]);

[r, calls] = await go(remote, { terminals: [{ address: "otherbox/t5", labels: { "herdr.space": "sp2", "michael.agent": claude } }] });
is("a remote space: up sp2 on its machine", [r, call(calls, "exec")[0][1]], [true, ["/app/bin/space-agents", ["up", "sp2"], { on: "otherbox", timeout: 120000 }]]);
is("...and no tab", selected(calls), []);
[r, calls] = await go(remote, { terminals: [{ address: "t5", labels: { "herdr.space": "sp2", "michael.agent": claude } }] });
is("a local terminal labeled for the remote space's id does not count", [r, names(calls)], [false, []]);
[r, calls] = await go(local(), { terminals: [{ address: "otherbox/t1", labels: { "herdr.space": "sp1", "michael.agent": claude } }] });
is("a remote terminal labeled for the local space's id does not count", [r, names(calls)], [false, []]);

[r, calls] = await go(local(), { terminals: [{ address: "t2", labels: {} }, { address: "t3", labels: { "herdr.space": "sp1" } }] });
is("a space with no slot: false and nothing called", [r, names(calls)], [false, []]);
for (const [what, label] of [["a start of x", '{"start":"x"}'], ["bad JSON", "{"], ["a list", '["claude"]'], ["null", "null"], ["a number", "3"]]) {
  [r, calls] = await go(local(), { terminals: [{ address: "t1", labels: { "herdr.space": "sp1", "michael.agent": label } }] });
  is(`a label that is ${what} is no slot`, [r, names(calls)], [false, []]);
}
[r, calls] = await go(local(), { terminals: [{ address: "t1", labels: { "herdr.space": "sp1", "michael.agent": '{"start":"codex","cwd":"/r"}' } }] });
is("a codex label is a slot", r, true);
is("slots names the address and the label",
  slots(local(), [slot, { address: "t2", labels: {} }]), [{ address: "t1", label: { start: "claude", cwd: "/r" } }]);

[r, calls] = await go(local(), { terminals: [slot], exec: done("t1: busy with vim\n", 1) });
is("exec answering 1: a warning toast, and false", [r, toast(calls, 1).level, toast(calls, 1).body], [false, "warning", "t1: busy with vim"]);
[r, calls] = await go(local(), { terminals: [slot], exec: async () => ({ code: 1, stdout: "", stderr: "space-agents: lock busy\n" }) });
is("a failure that only wrote to stderr shows it", toast(calls, 1).body, "space-agents: lock busy");
[r, calls] = await go(local(), { terminals: [slot], exec: async () => ({ code: 1, stdout: "", stderr: "" }) });
is("a failure with no output shows its exit code", [toast(calls, 1).body, toast(calls, 1).level], ["exit 1", "warning"]);
[r, calls] = await go(local(), { terminals: [slot], exec: async () => ({ code: 0, stdout: "", stderr: "" }) });
is("a clean run with no output tells only that it started", names(calls), ["notify", "exec"]);
[r, calls] = await go(local(), { terminals: [slot], exec: async () => { throw new Error("no such host"); } });
is("an exec that rejects: a warning with its message, and false",
  [r, names(calls), toast(calls, 1).level, toast(calls, 1).body], [false, ["notify", "exec", "notify"], "warning", "no such host"]);
for (const [what, tabs] of [["no tab", []], ["an agents tab", [tab]], ["a renamed one", [{ id: "tb-x", name: "chat" }]]]) {
  [r, calls] = await go(local(tabs), { terminals: [slot] });
  is(`a space with ${what}: the run, and no tab selected or warned about`, [r, names(calls), toast(calls, 1).level], [true, ["notify", "exec", "notify"], "info"]);
}

// alt+shift+a parks the space's agents; a parked terminal is a slot, so alt+a wakes it.
const parkLabel = JSON.stringify({ park: { app: "claude", id: "0b0c3a52-1111-4222-8333-444455556666", cwd: "/r", cmd: "'claude' '--resume' '0b0c3a52-1111-4222-8333-444455556666'", fresh: "'claude'" } });
const parked = { address: "t1", labels: { "herdr.space": "sp1", "michael.agent": parkLabel } };
const agentOn = (address, report, program) => ({ address, labels: { "herdr.space": "sp1" }, report, program });
const claudeAgent = agentOn("t1", { app: "claude-code" }, { key: "claude", agent: true });
const parkDone = (stdout = "t1: parked claude\n", code = 0) => async () => ({ code, stdout, stderr: "" });
const execArgs = (app) => call(app.calls, "exec").map((c) => c[1][1].join(" "));

app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [claudeAgent, { address: "t2", labels: { "herdr.space": "sp1" } }], exec: parkDone() });
is("alt+shift+a on a space with a running agent tells, runs space-agents park and tells its lines", names(app.calls), ["notify", "exec", "notify"]);
is("...the first toast", toast(app.calls, 0), { title: "Parking agents in r", level: "info", timeout: 2500 });
is("...exec: the script, park and the bare id, here, with the same room as a start",
  call(app.calls, "exec")[0][1], ["/app/bin/space-agents", ["park", "sp1"], { on: null, timeout: 120000 }]);
is("...the outcome", toast(app.calls, 1), { title: "Agents in r", body: "t1: parked claude", level: "info", timeout: 4000 });

app = await start({ props: { overlay: null }, commands: ["park"], spaces: [remote], terminals: [agentOn("otherbox/t5", { app: "codex" }, null)].map((t) => ({ ...t, labels: { "herdr.space": "sp2" } })), exec: parkDone("t5: parked codex\n") });
is("a remote space: park sp2 on its machine", call(app.calls, "exec")[0][1], ["/app/bin/space-agents", ["park", "sp2"], { on: "otherbox", timeout: 120000 }]);

for (const [what, t] of [["a program flagged as an agent and no report", agentOn("t1", null, { key: "claude", agent: true })], ["an agent flag and an undefined report", agentOn("t1", undefined, { agent: true })]]) {
  app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [t], exec: parkDone("t1: kept, not idle\n", 0) });
  is(`a space whose only agent has ${what} still runs park (the script says why it is kept)`, execArgs(app), ["park sp1"]);
}
for (const [what, t] of [["a plain shell", agentOn("t1", null, { key: "shell", shell: true, agent: false })], ["a Neovim", agentOn("t1", null, { key: "nvim", agent: false })], ["a program named claude that is not flagged an agent", agentOn("t1", null, { key: "claude", agent: false })], ["an agent of another app that is not flagged an agent", agentOn("t1", { app: "pi" }, { key: "pi", agent: false })], ["a terminal with no program", agentOn("t1")]]) {
  app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [t] });
  is(`a space with ${what}: one toast and no exec`, [names(app.calls), toast(app.calls, 0)], [["notify"], { title: "No agents running in r", level: "info", timeout: 2500 }]);
}
app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [{ ...claudeAgent, labels: { "herdr.space": "sp9" } }, { ...claudeAgent, address: "otherbox/t7" }] });
is("an agent of another space, or of another machine, does not count", names(app.calls), ["notify"]);

app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [claudeAgent], exec: async () => ({ code: 1, stdout: "t1: parked claude\n", stderr: "t2: did not quit; its park label is removed\n" }) });
is("park exiting 1 warns with its lines, those on stderr after those on stdout", [toast(app.calls, 1).level, toast(app.calls, 1).body], ["warning", "t1: parked claude\nt2: did not quit; its park label is removed"]);
app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [claudeAgent], exec: parkDone("", 0) });
is("park printing nothing says so", [toast(app.calls, 1).body, toast(app.calls, 1).level], ["Nothing was parked", "info"]);
app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [claudeAgent], exec: async () => ({ code: 2, stdout: "", stderr: "space-agents: lock busy\n" }) });
is("park failing on stderr only shows it", [toast(app.calls, 1).body, toast(app.calls, 1).level], ["space-agents: lock busy", "warning"]);
app = await start({ props: { overlay: null }, commands: ["park"], spaces: [local()], terminals: [claudeAgent], exec: async () => { throw new Error("no such host"); } });
is("an exec that rejects is a warning toast", [names(app.calls), toast(app.calls, 1).level, toast(app.calls, 1).body], [["notify", "exec", "notify"], "warning", "no such host"]);

// One run per space, whichever kind.
w = await live({ spaces: [local()], terminals: [slot, claudeAgent] });
await w.press("agents");
await w.press("park");
is("alt+shift+a pressed during a start of its space does nothing", [sofar(w.app), execs(w.app)], ["notify, exec", 1]);
await w.finish();
w = await live({ spaces: [local()], terminals: [claudeAgent] });
await w.press("park");
await w.press("park");
is("alt+shift+a pressed during a park of its space does nothing", [sofar(w.app), execs(w.app)], ["notify, exec", 1]);
w.app.terminals = [slot, claudeAgent];
await w.press("agents");
is("...and neither does alt+a", [sofar(w.app), execs(w.app), selected(w.app.calls)], ["notify, exec", 1, []]);
await w.finish();
is("...the run ending tells once", sofar(w.app), "notify, exec, notify");
await w.press("park");
is("...and the next press parks again", execs(w.app), 2);
await w.finish();

w = await live({ spaces: [local(), other], terminals: [claudeAgent, { ...claudeAgent, address: "t3", labels: { "herdr.space": "sp3" } }], focused: { terminal: "t9" } });
await w.press("park");
w.app.spaces[0].active = false; w.app.spaces[1].active = true;
await w.press("park");
is("a park of another space runs while the first one's is held", execArgs(w.app), ["park sp1", "park sp3"]);
await w.finish();

// A parked terminal is a slot: alt+a wakes it.
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [parked] });
is("alt+a on a space with only a park label runs up", [names(app.calls), execArgs(app), selected(app.calls)], [["notify", "exec", "notify"], ["up sp1"], []]);
is("...and its first toast says Waking", toast(app.calls, 0), { title: "Waking agents in r", level: "info", timeout: 2500 });
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [parked, slot] });
is("a space with a park label and a start label says Waking", toast(app.calls, 0).title, "Waking agents in r");
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [slot] });
is("a space with only a start label still says Starting", toast(app.calls, 0).title, "Starting agents in r");
is("slots returns a park label as it is",
  slots(local(), [parked, { address: "t2", labels: {} }]), [{ address: "t1", label: JSON.parse(parkLabel) }]);
for (const [what, value] of [["null", '{"park":null}'], ["a string", '{"park":"x"}'], ["a list", '{"park":[]}'], ["a number", '{"park":3}'], ["a list of its own", '[{"park":{}}]']]) {
  is(`a label whose park is ${what} is no slot`, slots(local(), [{ address: "t1", labels: { "herdr.space": "sp1", "michael.agent": value } }]), []);
}
is("an empty park object is a slot (up judges it)", slots(local(), [{ address: "t1", labels: { "herdr.space": "sp1", "michael.agent": '{"park":{}}' } }]).length, 1);

// A wake that fails is a failed start; a park that fails is nothing to remember.
const byKind = (park, up) => async (_path, args) => (args[0] === "park" ? park : up);
const fail = { code: 1, stdout: "t1: kept, trouble\n", stderr: "" };
const ok = { code: 0, stdout: "t1: parked claude\n", stderr: "" };
w = await live({ spaces: [local()], terminals: [parked], exec: byKind(ok, fail) });
await w.press("agents");
is("a wake that exits 1 tells, warns and selects nothing", [sofar(w.app), toast(w.app.calls, 1).level, selected(w.app.calls)], ["notify, exec, notify", "warning", []]);
await w.press("agents");
is("...then alt+a selects the agents tab without an exec", [execs(w.app), selected(w.app.calls)], [1, ["tb-agents"]]);
await w.press("agents");
is("...then alt+a wakes again", execArgs(w.app), ["up sp1", "up sp1"]);

w = await live({ spaces: [local()], terminals: [parked, claudeAgent], exec: byKind(fail, ok) });
await w.press("park");
is("a park that exits 1 warns", [sofar(w.app), toast(w.app.calls, 1).level], ["notify, exec, notify", "warning"]);
await w.press("agents");
is("...and the next alt+a wakes, with no jump", [execArgs(w.app), selected(w.app.calls)], [["park sp1", "up sp1"], []]);
await w.press("park");
is("...and the next park runs", execArgs(w.app), ["park sp1", "up sp1", "park sp1"]);

w = await live({ spaces: [local()], terminals: [claudeAgent], exec: byKind(fail, ok) });
await w.press("park");
await w.press("agents");
is("a park that failed leaves a space with no slot as it was: alt+a selects the agents tab", [execs(w.app), selected(w.app.calls)], [1, ["tb-agents"]]);

w = await live({ spaces: [local()], terminals: [slot, claudeAgent], exec: byKind(ok, fail) });
await w.press("agents");
await w.press("park");
await w.press("agents");
is("a failed start is remembered through a park: the next alt+a jumps, with no second up",
  [execArgs(w.app), selected(w.app.calls)], [["up sp1", "park sp1"], ["tb-agents"]]);

// A park that fails outside its exec (here terminals() throws once, inside parkAgents) warns and
// clears its entry, so the next press parks.
w = await live({ spaces: [local()], terminals: [claudeAgent], exec: byKind(ok, ok) });
reads = 0;
const kept = w.app.terminals;
Object.defineProperty(w.app, "terminals", { get() { if (++reads === 1) throw new Error("terminals gone"); return kept; } });
await w.press("park");
is("alt+shift+a whose park throws warns",
  [names(w.app.calls), toast(w.app.calls, 0).level, toast(w.app.calls, 0).body, toast(w.app.calls, 0).title], [["notify"], "warning", "terminals gone", "Agents in r"]);
await w.press("park");
is("...and the next press parks: the space left the held set", [execArgs(w.app), sofar(w.app)], [["park sp1"], "notify, notify, exec, notify"]);

// The overlay copy with action park.
app = await start({ props: { overlay: "o", agents: "sp1", action: "park" }, commands: ["agents"], spaces: [local()], terminals: [claudeAgent], exec: parkDone() });
is("the overlay copy with action park parks once and closes itself", [names(app.calls), execArgs(app)], [["notify", "exec", "notify", "closeOverlay"], ["park sp1"]]);
is("...closing its own overlay and reading no command", [call(app.calls, "closeOverlay")[0][1], app.commands], [["o"], ["agents"]]);
app = await start({ props: { overlay: "o", agents: "sp1", action: "park" }, spaces: [local()], terminals: [{ address: "t2", labels: {} }] });
is("the overlay copy of a park with no agent running only tells and closes", [names(app.calls), toast(app.calls, 0).title], [["notify", "closeOverlay"], "No agents running in r"]);
app = await start({ props: { overlay: "o", agents: "sp1", action: "park" }, spaces: [local()], terminals: [claudeAgent], exec: async () => { throw new Error("boom"); } });
is("the overlay copy closes after a park that failed", names(app.calls), ["notify", "exec", "notify", "closeOverlay"]);
const unreadable = new Proxy([], { get(t, p) { if (p === "filter") throw new Error("terminals gone"); return t[p]; } });
app = await start({ props: { overlay: "o", agents: "sp1", action: "park" }, spaces: [local()], terminals: unreadable });
is("the overlay copy whose park throws warns as a park and closes",
  [names(app.calls), toast(app.calls, 0).title, toast(app.calls, 0).body], [["notify", "closeOverlay"], "Parking agents failed", "terminals gone"]);
app = await start({ props: { overlay: "o", agents: "sp1", action: "wake" }, spaces: [local()], terminals: [slot] });
is("an overlay action that is not park starts", execArgs(app), ["up sp1"]);

// parkAgents and running on their own.
const goPark = async (space, world) => {
  globalThis.__herdr = { calls: [], exec: done(), spaces: [space], ...world };
  const r = await parkAgents(space);
  return [r, globalThis.__herdr.calls];
};
[r, calls] = await goPark(local(), { terminals: [claudeAgent], exec: parkDone("t1: parked claude\n", 0) });
is("parkAgents with a running agent: true", [r, names(calls)], [true, ["notify", "exec", "notify"]]);
[r, calls] = await goPark(local(), { terminals: [claudeAgent], exec: parkDone("t1: kept, busy\n", 1) });
is("parkAgents whose run exits 1: false", r, false);
[r, calls] = await goPark(local(), { terminals: [] });
is("parkAgents with no agent: false, one toast", [r, names(calls)], [false, ["notify"]]);
is("running names the address of each terminal where an agent runs or may run",
  running(local(), [claudeAgent, agentOn("t2", null, { agent: true }), agentOn("t3", null, { key: "shell", shell: true, agent: false }), agentOn("t4", { app: "claude-code" }), agentOn("t5", { app: "codex" }, { agent: false })]).map((t) => t.address), ["t1", "t2", "t4", "t5"]);
