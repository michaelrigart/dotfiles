// What plusRow gives the "+" menu's worktree rows, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules, and records what the actions do).
import { plusRow } from "./worktree-actions.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);

const world = (spaces) => {
  globalThis.__herdr = { spaces, calls: [] };
  return globalThis.__herdr.calls;
};
const dialogs = (calls) => calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "worktree");

const here = { id: "s1", folder: "/r" };
const away = { id: "s1", folder: "/r", machine: "otherbox" };

check("a local space with a folder enables the row", plusRow("new", here)[2] === true, plusRow("new", here)[2]);
check("a space on another machine does not", plusRow("new", away)[2] === false, plusRow("new", away)[2]);
check("a space without a folder does not", plusRow("new", { id: "s1" })[2] === false, plusRow("new", { id: "s1" })[2]);
let none;
try { none = plusRow("open", undefined); } catch (e) { none = String(e); }
check("no space at all does not throw, and the row is off", Array.isArray(none) && none[2] === false, none);
check("the hint is empty", plusRow("open", here)[1] === "", plusRow("open", here)[1]);
check("the action is a function", typeof plusRow("new", here)[0] === "function", typeof plusRow("new", here)[0]);

let calls = world([here]);
plusRow("new", here)[0]();
const popup = calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "popup");
check("new opens the popup with the space's folder as wt", popup.length === 1 && popup[0][1][0].props.wt === "/r", calls);
check("new selects the space", calls.some(([name, args]) => name === "run" && args[0] === "space.select" && args[1].id === "s1"), calls);
check("new opens no worktree dialog", dialogs(calls).length === 0, calls);

calls = world([here]);
plusRow("open", here)[0]();
const tab = calls.filter(([name, args]) => name === "run" && args[0] === "tab.new");
const opened = tab[0]?.[1][1];
check("open starts a tab in the space, in its folder",
  tab.length === 1 && opened.space === "s1" && opened.folder === "/r", calls);
check("...running open-space --pick",
  opened?.argv.length === 2 && opened.argv[0].endsWith("/bin/open-space") && opened.argv[1] === "--pick", opened);
check("open opens no popup and no worktree dialog", calls.every(([name]) => name !== "openOverlay"), calls);
