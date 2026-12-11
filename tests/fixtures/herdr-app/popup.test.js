// What the popup mod runs for New and Open worktree, run headless under jsc by
// tests/herdr-app.test.sh (./menu-stubs.js stands in for the app's modules): from the menus' props
// and from the keys, in a space here and on another machine. `hc run` starts every popup's program,
// on this computer.
import Popup from "./popup.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const settle = () => new Promise((r) => setTimeout(r, 0));

const start = async (world) => {
  globalThis.__herdr = { calls: [], ...world };
  const cx = { spawn: (f) => f(cx), timer: { after: (_ms, f) => f() } };
  new Popup().init({}, cx);
  await settle();
  return globalThis.__herdr.calls;
};
const menu = (props) => start({ props: { overlay: "o", ...props } });
const key = (command, space) => start({ props: { overlay: null }, commands: [command], spaces: [{ id: "s1", active: true, ...space }] });

// The one program started, as "<folder>: <command line>"; every flag hc gets before it is pinned.
const started = (calls) => {
  const runs = calls.filter(([name]) => name === "hc").map(([, [args]]) => args);
  if (runs.length !== 1 || runs[0].slice(0, 7).join(" ") !== "run --bg --rm --json --no-parent --no-notify --cwd" || runs[0][8] !== "--") return runs;
  return `${runs[0][7]}: ${runs[0].slice(runs[0].indexOf("sh", 9) + 1).join(" ")}`;
};
const runs = (what, calls, want) => check(what, started(calls) === want, started(calls));

const NEW = "/home: /app/bin/wt-app --prompt --on otherbox /r";
const OPEN = "/home: /app/bin/open-space --pick --on otherbox /r";
const HERE = "/r: /app/bin/wt-app --prompt";

let calls = await menu({ wt: "/r", on: "otherbox", action: "new" });
runs("the menu's New on another machine asks here, for that machine", calls, NEW);
check("...and the invisible copy closes itself", calls.some(([name, args]) => name === "closeOverlay" && args[0] === "o"), calls);
runs("the menu's Open on another machine picks here, for that machine", await menu({ wt: "/r", on: "otherbox", action: "open" }), OPEN);
runs("the menu's New here runs wt in the folder", await menu({ wt: "/r", on: null, action: "new" }), HERE);

runs("the New key in a space on another machine does as its menu", await key("wt", { folder: "/r", machine: "otherbox" }), NEW);
runs("the Open key in a space on another machine does as its menu", await key("open", { folder: "/r", machine: "otherbox" }), OPEN);
runs("the New key in a space here runs wt in its folder", await key("wt", { folder: "/r" }), HERE);
runs("the New key in a remote space without a folder runs wt at home", await key("wt", { machine: "otherbox" }), "/home: /app/bin/wt-app --prompt");
for (const [what, space] of [["a space here", { folder: "/r" }], ["a remote space without a folder", { machine: "otherbox" }]]) {
  calls = await key("open", space);
  const tab = calls.filter(([name, args]) => name === "run" && args[0] === "terminal.open");
  check(`the Open key in ${what} starts its tab`, tab.length === 1 && tab[0][1][1].argv.join(" ") === "/app/bin/open-space --pick", calls);
  check("...and no popup", calls.every(([name]) => name !== "hc" && name !== "openOverlay"), calls);
}
