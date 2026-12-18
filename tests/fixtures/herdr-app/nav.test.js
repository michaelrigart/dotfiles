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
is("alt+a on a bare space runs space-agents up, selects the agents tab and tells", names(app.calls), ["exec", "run tab.select", "notify"]);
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
app = await start({ props: { overlay: null }, commands: ["agents", "agents"], spaces: [local()], terminals: [slot] });
is("two presses start twice, one after the other", names(app.calls), ["exec", "run tab.select", "notify", "exec", "run tab.select", "notify"]);
app = await start({ props: { overlay: null }, commands: ["runtime"], spaces: [local([{ id: "tb-rt", name: "runtime" }])], terminals: [slot] });
is("alt+r is still a plain jump", names(app.calls), ["run tab.select"]);

// The menu's overlay copy.
app = await start({ props: { overlay: "o", agents: "sp1" }, commands: ["agents"], spaces: [local()], terminals: [slot] });
is("the overlay copy starts the agents of its space once and closes itself", names(app.calls), ["exec", "run tab.select", "notify", "closeOverlay"]);
is("...closing its own overlay", call(app.calls, "closeOverlay")[0][1], ["o"]);
is("...and reads no command", app.commands, ["agents"]);
app = await start({ props: { overlay: "o", agents: "sp9" }, spaces: [local()], terminals: [slot] });
is("the overlay copy of a space that is gone only closes", names(app.calls), ["closeOverlay"]);
app = await start({ props: { overlay: "o", agents: "sp1" }, spaces: [local()], terminals: [slot], exec: async () => { throw new Error("boom"); } });
is("the overlay copy closes after a run that failed", names(app.calls), ["exec", "notify", "closeOverlay"]);

// startAgents itself.
const go = async (space, world) => {
  globalThis.__herdr = { calls: [], exec: done(), spaces: [space], ...world };
  const r = await startAgents(space);
  return [r, globalThis.__herdr.calls];
};
let [r, calls] = await go(local(), { terminals: [slot, { address: "t2", labels: {} }] });
is("a local space with a slot: true, exec, tab.select, one notify", [r, names(calls)], [true, ["exec", "run tab.select", "notify"]]);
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
is("...and the tab is still selected", names(calls), ["exec", "run tab.select", "notify"]);
[r, calls] = await go(local(), { terminals: [slot], exec: async () => ({ code: 1, stdout: "", stderr: "space-agents: lock busy\n" }) });
is("a failure that only wrote to stderr shows it", call(calls, "notify")[0][1][0].body, "space-agents: lock busy");
[r, calls] = await go(local(), { terminals: [slot], exec: async () => { throw new Error("no such host"); } });
is("an exec that rejects: a warning with its message, true, no tab selected",
  [r, names(calls), call(calls, "notify")[0][1][0].level, call(calls, "notify")[0][1][0].body], [true, ["exec", "notify"], "warning", "no such host"]);
[r, calls] = await go(local([]), { terminals: [slot] });
is("a space with a slot and no agents tab: the run, then today's warning",
  [r, names(calls), call(calls, "notify")[1][1][0].title, call(calls, "notify")[1][1][0].level], [true, ["exec", "notify", "notify"], "No agents tab in r", "warning"]);
