// The patched "+" menu's two worktree rows, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): render() once per space, with row() recorded,
// reading each row's fourth argument (its action) and sixth (enabled). Where the spread lands is
// what this pins; the text of the patch does not.
import NewMenu from "./new-menu.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);

const render = (spaces) => {
  globalThis.__herdr = { spaces, calls: [] };
  const menu = new NewMenu();
  const rows = {};
  menu.agents = [];
  menu.row = (...args) => { rows[args[0]] = args; return {}; };
  menu.render();
  return { rows, calls: globalThis.__herdr.calls };
};
const dialogs = (calls) => calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "worktree");

const local = { id: "s1", folder: "/r", active: true };
const away = { id: "s2", folder: "/r", machine: "otherbox", active: true };

let seen = render([local]);
check("both worktree rows are drawn", seen.rows.worktree && seen.rows["worktree-open"], Object.keys(seen.rows));
check("New worktree: the action is a function", typeof seen.rows.worktree[3] === "function", typeof seen.rows.worktree[3]);
check("New worktree: enabled in a local space", seen.rows.worktree[5] === true, seen.rows.worktree[5]);
check("Open worktree: the action is a function", typeof seen.rows["worktree-open"][3] === "function", typeof seen.rows["worktree-open"][3]);
check("Open worktree: enabled in a local space", seen.rows["worktree-open"][5] === true, seen.rows["worktree-open"][5]);

seen.rows.worktree[3]();
let popup = seen.calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "popup");
check("New worktree: the action opens the wt popup for the space's folder", popup.length === 1 && popup[0][1][0].props.wt === "/r", seen.calls);
check("New worktree: and never the worktree dialog", dialogs(seen.calls).length === 0, seen.calls);

seen = render([local]);
seen.rows["worktree-open"][3]();
const tab = seen.calls.filter(([name, args]) => name === "run" && args[0] === "tab.new");
const argv = tab[0]?.[1][1].argv;
check("Open worktree: the action starts open-space --pick in a tab", tab.length === 1 && argv[0].endsWith("/bin/open-space") && argv[1] === "--pick", seen.calls);
check("Open worktree: and never the worktree dialog", dialogs(seen.calls).length === 0, seen.calls);

seen = render([away]);
for (const [id, action] of [["worktree", "new"], ["worktree-open", "open"]]) {
  check(`${id}: enabled in a space on another machine`, seen.rows[id][5] === true, seen.rows[id][5]);
  seen.calls.length = 0;
  seen.rows[id][3]();
  const shown = seen.calls.find(([name]) => name === "openOverlay")?.[1][0];
  check("...its action opens the popup for that machine", shown?.mod === "popup" && shown.props.on === "otherbox" && shown.props.action === action, seen.calls);
}

let rendered;
try { rendered = render([]); } catch (e) { rendered = String(e); }
check("no active space: the menu renders and both rows are off",
  typeof rendered === "object" && rendered.rows.worktree[5] === false && rendered.rows["worktree-open"][5] === false, rendered);
