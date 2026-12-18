// What the nav mod does for alt+a, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): on a bare space it starts the space's agents
// with bin/space-agents and selects the agents tab, else it jumps to that tab as before; the menu's
// overlay copy (props.agents) does the same once and closes itself. Then startAgents on its own.
import Nav from "./nav.js";
import { slots, startAgents } from "./agents.js";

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

// alt+a on an active space.
let app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [slot, { address: "t2", labels: {} }] });
is("alt+a on a bare space selects the agents tab, then runs space-agents up and tells", names(app.calls), ["run tab.select", "exec", "notify"]);
is("...exec: the script, the bare id, here, with room for the lock wait and the agents",
  call(app.calls, "exec")[0][1], ["/app/bin/space-agents", ["up", "sp1"], { on: null, timeout: 120000 }]);
is("...the tab", call(app.calls, "run")[0][1], ["tab.select", { id: "tb-agents" }]);

app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [{ address: "t2", labels: {} }] });
is("alt+a on a space with no slot selects the agents tab and runs nothing", names(app.calls), ["run tab.select"]);
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local([])], terminals: [] });
is("alt+a on a space with no slot and no agents tab warns as before",
  [names(app.calls), app.calls[0]?.[1][0]?.title, app.calls[0]?.[1][0]?.level], [["notify"], "No agents tab in r", "warning"]);
app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local([{ id: "tb-x", name: "chat" }])], terminals: [slot] });
is("alt+a on a space with slots whose agents tab was renamed runs space-agents, then warns",
  [names(app.calls), app.calls.at(-1)[1][0].title], [["exec", "notify", "notify"], "No agents tab in r"]);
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
const sofar = (app) => names(app.calls).join(", ");
const typed = { focused: { terminal: "t9" } };

let w = await live({ spaces: [local([tab, { id: "tb-rt", name: "runtime" }])], terminals: [slot], ...typed });
await w.press("agents");
is("alt+a on a bare space selects the tab and starts the run, which has not ended", sofar(w.app), "run tab.select, exec");
await w.press("left");
await w.press("runtime");
is("a move and alt+r pressed while a start runs are handled at once, before it ends",
  [sofar(w.app), call(w.app.calls, "hc").slice(-1)[0]?.[1][0]], ["run tab.select, exec, hc, hc, run tab.select", ["keys", "t9", "ctrl+h"]]);
await w.press("agents");
is("alt+a pressed during a start only selects the agents tab, no second run", sofar(w.app), "run tab.select, exec, hc, hc, run tab.select, run tab.select");
is("...the tab it selects", call(w.app.calls, "run").slice(-1)[0][1], ["tab.select", { id: "tb-agents" }]);
await w.finish();
is("the run ending tells once", sofar(w.app), "run tab.select, exec, hc, hc, run tab.select, run tab.select, notify");
await w.press("agents");
is("alt+a after the run ended starts again when the space still has a slot (a label stays when its agent did not report)",
  sofar(w.app), "run tab.select, exec, hc, hc, run tab.select, run tab.select, notify, run tab.select, exec");
await w.finish();
w.app.terminals = [];
await w.press("agents");
is("alt+a after the run ended, on a space with no slot left, only selects the agents tab",
  sofar(w.app).split(", ").slice(-3).join(", "), "exec, notify, run tab.select");
is("...and runs space-agents no more", call(w.app.calls, "exec").length, 2);

app = await start({ props: { overlay: null }, commands: ["agents"], spaces: [local()], terminals: [slot], exec: async () => { throw new Error("boom"); } });
is("alt+a whose run fails warns and can start again", [names(app.calls), call(app.calls, "notify")[0][1][0].level], [["run tab.select", "exec", "notify"], "warning"]);

// The menu's overlay copy.
app = await start({ props: { overlay: "o", agents: "sp1" }, commands: ["agents"], spaces: [local()], terminals: [slot] });
is("the overlay copy starts the agents of its space once and closes itself", names(app.calls), ["run tab.select", "exec", "notify", "closeOverlay"]);
is("...closing its own overlay", call(app.calls, "closeOverlay")[0][1], ["o"]);
is("...and reads no command", app.commands, ["agents"]);
app = await start({ props: { overlay: "o", agents: "sp9" }, spaces: [local()], terminals: [slot] });
is("the overlay copy of a space that is gone only closes", names(app.calls), ["closeOverlay"]);
app = await start({ props: { overlay: "o", agents: "sp1" }, spaces: [local()], terminals: [slot], exec: async () => { throw new Error("boom"); } });
is("the overlay copy closes after a run that failed", names(app.calls), ["run tab.select", "exec", "notify", "closeOverlay"]);

// startAgents itself.
const go = async (space, world) => {
  globalThis.__herdr = { calls: [], exec: done(), spaces: [space], ...world };
  const r = await startAgents(space);
  return [r, globalThis.__herdr.calls];
};
let [r, calls] = await go(local(), { terminals: [slot, { address: "t2", labels: {} }] });
is("a local space with a slot: true, tab.select, then exec, one notify", [r, names(calls)], [true, ["run tab.select", "exec", "notify"]]);
is("...exec", call(calls, "exec")[0][1], ["/app/bin/space-agents", ["up", "sp1"], { on: null, timeout: 120000 }]);
is("...select", call(calls, "run")[0][1], ["tab.select", { id: "tb-agents" }]);
is("...the toast: its title, the script's lines, info", [call(calls, "notify")[0][1][0]],
  [{ title: "Agents in r", body: "t1: started claude", level: "info", timeout: 4000 }]);

[r, calls] = await go(remote, { terminals: [{ address: "otherbox/t5", labels: { "herdr.space": "sp2", "michael.agent": claude } }] });
is("a remote space: up sp2 on its machine", [r, call(calls, "exec")[0][1]], [true, ["/app/bin/space-agents", ["up", "sp2"], { on: "otherbox", timeout: 120000 }]]);
is("...and its tab", call(calls, "run")[0][1], ["tab.select", { id: "otherbox/tb-agents" }]);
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
is("exec answering 1: a warning toast, still true", [r, call(calls, "notify")[0][1][0].level, call(calls, "notify")[0][1][0].body], [true, "warning", "t1: busy with vim"]);
is("...the tab was selected before the run", names(calls), ["run tab.select", "exec", "notify"]);
[r, calls] = await go(local(), { terminals: [slot], exec: async () => ({ code: 1, stdout: "", stderr: "space-agents: lock busy\n" }) });
is("a failure that only wrote to stderr shows it", call(calls, "notify")[0][1][0].body, "space-agents: lock busy");
[r, calls] = await go(local(), { terminals: [slot], exec: async () => { throw new Error("no such host"); } });
is("an exec that rejects: a warning with its message, true",
  [r, names(calls), call(calls, "notify")[0][1][0].level, call(calls, "notify")[0][1][0].body], [true, ["run tab.select", "exec", "notify"], "warning", "no such host"]);
[r, calls] = await go(local([]), { terminals: [slot] });
is("a space with a slot and no agents tab: the run, then today's warning",
  [r, names(calls), call(calls, "notify")[1][1][0].title, call(calls, "notify")[1][1][0].level], [true, ["exec", "notify", "notify"], "No agents tab in r", "warning"]);
