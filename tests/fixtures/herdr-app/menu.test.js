// The patched right-click menu's worktree items, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): which items a space gets, here and on another
// machine, and that they come in one step. exec is answered as two checkouts would: /r, a main one,
// and /r-feat, linked to it.
import Menu, { items } from "./menu.js";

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

// The menu opened on space s1, once everything that can answer has.
const open = async (space, exec = git, rest = {}) => {
  globalThis.__herdr = { spaces: [{ id: "s1", ...space }], calls: [], props: { overlay: "o", ...target }, exec, ...rest };
  const cx = { notify() {}, focus_handle: () => ({ focus() {} }), spawn: (f) => f(cx) };
  const menu = new Menu();
  menu.init({}, cx);
  await settle();
  return menu;
};
const labels = (menu) => items(target, menu.git, menu.retirePlan).map(([label]) => label).join(", ");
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
