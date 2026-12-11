// What plusRow gives the "+" menu's worktree rows and what the items do, run headless under jsc by
// tests/herdr-app.test.sh (./menu-stubs.js stands in for the app's modules, and records what the
// actions do).
import { plusRow, worktree } from "./worktree-actions.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);

const world = (spaces) => {
  globalThis.__herdr = { spaces, calls: [] };
  return globalThis.__herdr.calls;
};
const dialogs = (calls) => calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "worktree");

const here = { id: "s1", folder: "/r" };
const away = { id: "s1", folder: "/r", machine: "otherbox" };

check("a local space with a folder enables the row", plusRow("new", here)[2] === true, plusRow("new", here)[2]);
check("so does one on another machine", plusRow("new", away)[2] === true, plusRow("new", away)[2]);
for (const machine of [null, "otherbox"]) {
  const row = plusRow("new", { id: "s1", folder: "", machine });
  check(`a space without a folder does not (machine ${machine})`, row[2] === false, row[2]);
}
let none;
try { none = plusRow("open", undefined); } catch (e) { none = String(e); }
check("no space at all does not throw, and the row is off", Array.isArray(none) && none[2] === false, none);
check("the hint is empty", plusRow("open", here)[1] === "", plusRow("open", here)[1]);
check("the action is a function", typeof plusRow("new", here)[0] === "function", typeof plusRow("new", here)[0]);

let calls = world([here]);
plusRow("new", here)[0]();
const popup = calls.filter(([name, args]) => name === "openOverlay" && args[0].mod === "popup");
check("new opens the popup with the space's folder as wt", popup.length === 1 && popup[0][1][0].props.wt === "/r", calls);
check("...and no machine", popup[0]?.[1][0].props.on === null, calls);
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

// On another machine both New and Open ask in the popup, for that machine.
for (const action of ["new", "open"]) {
  calls = world([away]);
  plusRow(action, away)[0]();
  const [name, [shown]] = calls[0] ?? [null, [null]];
  check(`${action} on another machine opens the popup for it`,
    name === "openOverlay" && shown.mod === "popup" && JSON.stringify(shown.props) === JSON.stringify({ wt: "/r", on: "otherbox", action }), calls);
  check("...then selects the space, and does nothing else",
    calls.length === 2 && calls[1][0] === "run" && calls[1][1][0] === "space.select" && calls[1][1][1].id === "s1", calls);
}

// Retire's tab goes in the main checkout's space on the same machine, whatever else has that folder.
const plan = { top: "/r-feat", main: "/r" };
const retired = (spaces) => {
  const seen = world(spaces);
  worktree({ space: "s1", action: "retire" }, plan);
  return seen.map(([, [command, args]]) => `${command} ${args.space ?? args.id ?? `${args.folder}@${args.machine}`} ${args.argv?.join(" ") ?? ""}`.trim()).join("; ");
};
const linked = (machine) => ({ id: "s1", folder: "/r-feat", machine });
const main = (id, machine) => ({ id, folder: "/r", machine });
const RETIRE = "/app/bin/retire /r-feat";
for (const [what, spaces, want] of [
  ["on another machine: its tab is in that machine's space, brought into view", [main("here", null), linked("otherbox"), main("there", "otherbox")], `tab.new there ${RETIRE}; space.select there`],
  ["on another machine whose main checkout has no space: in a new one there", [main("here", null), linked("otherbox")], `space.new /r@otherbox ${RETIRE}`],
  ["here: its tab is in this computer's space, brought into view", [main("there", "otherbox"), linked(null), main("here", null)], `tab.new here ${RETIRE}; space.select here`],
  ["here, with no space on the main checkout: in a new one here", [main("there", "otherbox"), linked(null)], `space.new /r@ ${RETIRE}`],
]) {
  const got = retired(spaces);
  check(`retire ${what}`, got === want, got);
}
