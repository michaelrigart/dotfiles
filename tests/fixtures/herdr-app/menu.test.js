// The patched right-click menu's worktree items, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): which items a space gets, here and on another
// machine, and that they come in one step. exec is answered as two checkouts would: /r, a main one,
// and /r-feat, linked to it.
import Menu from "./menu.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, got === want, got);

const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
const git = async (command, args, options) => {
  if (command === "/bin/test") return ok("");
  if (options.cwd === "/tmp") return { code: 128, stdout: "", stderr: "not a git repository" };
  if (args.includes("--show-toplevel")) return ok(`${options.cwd}\n`);
  if (args.includes("--git-common-dir")) return ok("/r/.git\n");
  return ok("worktree /r\nHEAD 0\n\nworktree /r-feat\nHEAD 0\n");
};
const settle = () => new Promise((r) => setTimeout(r, 0));
const target = { tab: "space", target: { id: "s1" } };

const cx = { notify() {}, focus_handle: () => ({ focus() {} }), spawn: (f) => f(cx) };

// The menu opened on space s1, once everything that can answer has.
const open = async (space, exec = git, rest = {}) => {
  globalThis.__herdr = { spaces: [{ id: "s1", ...space }], calls: [], props: { overlay: "o", ...target }, exec, ...rest };
  const menu = new Menu();
  menu.init({}, cx);
  await settle();
  return menu;
};
// The rows the menu draws as it renders itself, as the app does: their labels, and a click on the row drawn for a label,
// by the index it was drawn at. Nothing here passes the menu its rows, so a render that drops one shows it.
const rendered = (menu) => {
  globalThis.__herdr.drawn = [];
  globalThis.__herdr.clicks = [];
  menu.render(cx);
  const { drawn, clicks } = globalThis.__herdr;
  return { drawn, click: (label) => clicks[drawn.indexOf(label)]?.({}, cx) };
};
const labels = (menu) => rendered(menu).drawn.join(", ");
const execs = () => globalThis.__herdr.calls.filter(([name]) => name === "exec").map(([, args]) => args);

const ALL = "Rename, New worktree, Open worktree, Retire worktree, Close";
const MAIN = "Rename, New worktree, Open worktree, Close";
const NONE = "Rename, Close";
const away = { folder: "/r-feat", machine: "otherbox" };

is("a linked checkout's space here has every item", labels(await open({ folder: "/r-feat" })), ALL);
check("...and asks no other machine", execs().length > 0 && execs().every(([, , options]) => !options.on), execs());
is("a main checkout's space here has no Retire", labels(await open({ folder: "/r" })), MAIN);
is("a linked checkout's space on another machine has every item", labels(await open(away)), ALL);
check("...and asks only that machine", execs().length > 0 && execs().every(([, , options]) => options.on === "otherbox"), execs());
is("a main checkout's space on another machine has no Retire", labels(await open({ ...away, folder: "/r" })), MAIN);
is("a machine that does not answer gives neither", labels(await open(away, async () => { throw new Error("unreachable"); })), NONE);
is("a machine without bin/retire gives neither",
  labels(await open(away, (...args) => (args[0] === "/bin/test" ? { code: 1, stdout: "", stderr: "" } : git(...args)))), NONE);

// The live folder decides New and Open, the space's own folder Retire.
const apart = [{ ...away, tabs: [{ id: "t" }] }, git, { panes: [{ tab: "t", cwd: "/r" }] }];
const wandered = await open(...apart);
check("New runs where the terminal is, Retire where the space is", wandered.plan?.top === "/r" && wandered.retirePlan?.top === "/r-feat",
  [wandered.plan, wandered.retirePlan]);

// A terminal outside any checkout: Retire alone would take Close's place under the pointer.
const strayed = await open(apart[0], git, { panes: [{ tab: "t", cwd: "/tmp" }] });
is("a terminal outside any checkout leaves another machine's space every item", labels(strayed), ALL);
check("...on the space's own checkout", strayed.plan?.top === "/r-feat", strayed.plan);

const spaced = await open({ ...away, folder: "/r-feat " });
check("a checkout whose name ends in a space is retired by that name", spaced.retirePlan?.top === "/r-feat ", spaced.retirePlan);

// Whichever answer comes last, nothing moves before it.
await open(...apart);
const count = execs().length;
const early = [];
for (let held = 0; held < count; held += 1) {
  let n = 0, release;
  const menu = await open(apart[0], (...args) => (n++ === held ? new Promise((r) => { release = () => r(git(...args)); }) : git(...args)), apart[2]);
  if (labels(menu) !== NONE) early.push(`${held} held: ${labels(menu)}`);
  release();
  await settle();
  if (labels(menu) !== ALL) early.push(`${held} released: ${labels(menu)}`);
}
check(`the items appear in one step, whichever of the ${count} answers is last`, count > 0 && early.length === 0, early);

const chosen = await open(away);
globalThis.__herdr.spaces.push({ id: "s0", folder: "/r" }, { id: "s2", folder: "/r", machine: "otherbox" });
globalThis.__herdr.calls = [];
chosen.choose(3, {});
const tab = globalThis.__herdr.calls.find(([name, args]) => name === "run" && args[0] === "tab.new")?.[1][1];
check("choosing Retire runs it in that machine's main checkout's space",
  tab?.space === "s2" && tab.argv.join(" ") === "/app/bin/retire /r-feat", globalThis.__herdr.calls);

// Start agents: second, when the space has a bare slot; the row is the one shown when it was opened.
const slot = (address, space, start = "claude") =>
  ({ address, labels: { "herdr.space": space, "michael.agent": JSON.stringify({ start, cwd: "/r-feat" }) } });
const starting = async (space, terminals, exec = git) => open(space, exec, { terminals });
// A space on another machine has the machine in its id; its terminals' labels carry the bare id.
const far = { ...away, id: "otherbox/s1" };
const farProps = { overlay: "o", tab: "space", target: { id: "otherbox/s1" } };
const startingFar = async (terminals) => { const m = await open(far, git, { terminals, props: farProps }); return m; };
const WITH = "Rename, Start agents, New worktree, Open worktree, Retire worktree, Close";
is("a space with a bare slot offers Start agents second", labels(await starting({ folder: "/r-feat" }, [slot("t1", "s1")])), WITH);
is("...also when git has no answer, on another machine", labels(await open(far, async () => { throw new Error("unreachable"); }, { terminals: [slot("otherbox/t1", "s1")], props: farProps })), "Rename, Start agents, Close");
is("a space whose terminals have no start label has none", labels(await starting({ folder: "/r-feat" }, [{ address: "t1", labels: { "herdr.space": "s1" } }])), ALL);
is("a start label of another space does not count", labels(await starting({ folder: "/r-feat" }, [slot("t1", "s2")])), ALL);
is("a local terminal does not count for a remote space", labels(await startingFar([slot("t1", "s1")])), ALL);
is("a remote space has it for its machine's terminals", labels(await startingFar([slot("otherbox/t1", "s1")])), WITH);

const bare = await starting({ folder: "/r-feat" }, [slot("t1", "s1")]);
const bareView = rendered(bare);
globalThis.__herdr.calls = [];
bareView.click("Start agents");
const names = globalThis.__herdr.calls.map(([name, args]) => (name === "run" ? `run ${args[0]}` : name));
is("choosing Start agents closes the menu and opens the nav mod's copy, selecting nothing (focus stays put)",
  names.join(", "), "closeOverlay, openOverlay");
const copy = globalThis.__herdr.calls.find(([name]) => name === "openOverlay")?.[1][0];
check("...as an invisible window carrying the space", copy?.mod === "nav" && copy.kind === "window" && copy.frame === "none" && copy.props?.agents === "s1", copy);

const gone = await starting({ folder: "/r-feat" }, [slot("t1", "s1")]);
const goneView = rendered(gone);
globalThis.__herdr.terminals = [];
globalThis.__herdr.calls = [];
goneView.click("Start agents");
const after = globalThis.__herdr.calls.find(([name]) => name === "openOverlay")?.[1][0];
check("a label that went before the choice still chooses Start agents, not another row",
  after?.props?.agents === "s1" && !globalThis.__herdr.calls.some(([name, args]) => name === "run" && args[0] === "space.close"), globalThis.__herdr.calls);

// Wake agents and Park agents: a park label makes the Start row a Wake row, and an agent that runs adds
// a Park row after it; the rows are the ones worked out when the menu opened.
const parkLabel = JSON.stringify({ park: { app: "claude", id: "0b0c3a52-1111-4222-8333-444455556666", cwd: "/r-feat", cmd: "'claude'", fresh: "'claude'" } });
const parkedSlot = (address, space) => ({ address, labels: { "herdr.space": space, "michael.agent": parkLabel } });
const running = (address, space, extra = { report: { app: "claude-code" } }) => ({ address, labels: { "herdr.space": space }, ...extra });
const REST = "New worktree, Open worktree, Retire worktree, Close";
is("a space with a parked terminal offers Wake agents, not Start agents", labels(await starting({ folder: "/r-feat" }, [parkedSlot("t1", "s1")])), `Rename, Wake agents, ${REST}`);
is("a parked terminal beside a bare slot still offers only Wake agents", labels(await starting({ folder: "/r-feat" }, [parkedSlot("t1", "s1"), slot("t2", "s1")])), `Rename, Wake agents, ${REST}`);
is("a space with one parked and one running agent offers Wake agents then Park agents",
  labels(await starting({ folder: "/r-feat" }, [parkedSlot("t1", "s1"), running("t2", "s1")])), `Rename, Wake agents, Park agents, ${REST}`);
is("a space with a bare slot and a running agent offers Start agents then Park agents",
  labels(await starting({ folder: "/r-feat" }, [slot("t1", "s1"), running("t2", "s1")])), `Rename, Start agents, Park agents, ${REST}`);
is("a running agent alone offers Park agents second", labels(await starting({ folder: "/r-feat" }, [running("t1", "s1")])), `Rename, Park agents, ${REST}`);
is("an agent known only by its program flag offers Park agents", labels(await starting({ folder: "/r-feat" }, [running("t1", "s1", { program: { agent: true } })])), `Rename, Park agents, ${REST}`);
is("a plain shell offers neither", labels(await starting({ folder: "/r-feat" }, [running("t1", "s1", { program: { shell: true, agent: false } })])), ALL);
is("a running agent of another space does not count", labels(await starting({ folder: "/r-feat" }, [running("t1", "s2")])), ALL);
is("a local agent does not count for a remote space", labels(await startingFar([running("t1", "s1")])), ALL);
is("a remote space has Park agents for its machine's agents", labels(await startingFar([running("otherbox/t1", "s1")])), `Rename, Park agents, ${REST}`);

const wakeView = rendered(await starting({ folder: "/r-feat" }, [parkedSlot("t1", "s1"), running("t2", "s1")]));
globalThis.__herdr.calls = [];
wakeView.click("Wake agents");
const woke = globalThis.__herdr.calls.find(([name]) => name === "openOverlay")?.[1][0];
is("choosing Wake agents opens the nav mod's copy with the space alone, selecting nothing", JSON.stringify([woke?.mod, woke?.props, globalThis.__herdr.calls.some(([name, args]) => name === "run" && args[0] === "space.select")]), JSON.stringify(["nav", { agents: "s1" }, false]));

const parkView = rendered(await starting({ folder: "/r-feat" }, [parkedSlot("t1", "s1"), running("t2", "s1")]));
globalThis.__herdr.terminals = [];
globalThis.__herdr.calls = [];
parkView.click("Park agents");
const parking = globalThis.__herdr.calls.find(([name]) => name === "openOverlay")?.[1][0];
is("choosing Park agents closes the menu and opens the nav mod's copy with the park action, selecting nothing, from the rows worked out at the open",
  JSON.stringify([globalThis.__herdr.calls.map(([name, args]) => (name === "run" ? `run ${args[0]}` : name)), parking?.mod, parking?.kind, parking?.props]),
  JSON.stringify([["closeOverlay", "openOverlay"], "nav", "window", { agents: "s1", action: "park" }]));
