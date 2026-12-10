// What phases.js's look at this computer's own spaces does, run headless under jsc by
// tests/herdr-app.test.sh (./rows-stubs.js stands in for the app's modules): how many rows it works on
// at once, and what a row whose look failed (an exec that rejects, a checkout git cannot locate) does to
// the badge an earlier look gave it. exec is answered per folder from `world`; every folder is a linked
// worktree of /main.
import { Phases } from "./phases.js";
import { setExec, setSpaces, setPanes, setWindow } from "./rows-stubs.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, JSON.stringify(got) === JSON.stringify(want), got);

Date.now = () => 1_000_000;
const GH = "git@github.com:Org/repo.git";
const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
const exits = (code) => ({ code, stdout: "", stderr: "" });
const flush = () => new Promise((r) => setTimeout(r, 0));

// world[folder]: { branch (null: a detached HEAD), url, pushed (default true), ahead, dirty, head,
// fail(key): a call's own answer, "reject" or an exec result, else the world's }. forge: what gh lists.
let world, forge, calls, trace;
setExec(async (command, args, options) => {
  calls.push({ command, args, options });
  await flush();
  if (command.endsWith("/folder-gone")) { trace.start?.(args[0]); return exits(1); }
  if (command === "gh") {
    const open = args[args.indexOf("--state") + 1] === "open";
    return ok(JSON.stringify((open ? forge.open : forge.merged).map((m) => ({
      headRefName: m.branch, number: m.number, isDraft: false, isCrossRepository: false, statusCheckRollup: [], headRefOid: m.head }))));
  }
  const w = world[options.cwd];
  const key = args.join(" ");
  const own = w?.fail?.(key);
  if (own === "reject") throw new Error("timed out");
  if (own) return own;
  if (!w) return exits(128);
  if (key.endsWith("--show-toplevel")) return ok(`${options.cwd}\n`);
  if (key.endsWith("--git-common-dir")) return ok("/main/.git\n");
  if (key.endsWith("-q refs/remotes/origin/HEAD")) return ok("origin/main\n");
  if (key.endsWith("-q HEAD")) return w.branch ? ok(`${w.branch}\n`) : exits(1);
  if (key === "remote get-url origin") return ok(`${w.url ?? ""}\n`);
  if (key.includes("status")) return ok(w.dirty ? " M file\n" : "");
  if (key === `rev-parse --verify --quiet origin/${w.branch}`) return w.pushed === false ? exits(1) : ok("aaa\n");
  if (key === "rev-parse --verify --quiet HEAD") return ok(`${w.head ?? "aaa"}\n`);
  if (key.startsWith("rev-list")) { trace.end?.(options.cwd); return ok(`${w.ahead ?? 0}\n`); }
  return exits(0);
});

const fakeCx = () => {
  const cx = { notify() {}, spawn(f) { f(cx); }, timer: { every() {} } };
  return cx;
};
const reset = () => {
  world = {}; forge = { open: [], merged: [] }; calls = []; trace = {};
  setSpaces([]); setPanes([]); setWindow({ visible: true });
};
const folders = (n) => Array.from({ length: n }, (_, i) => `/w/${i + 1}`);
const live = (list) => setSpaces(list.map((f, i) => ({ id: `s${i + 1}`, name: `s${i + 1}`, folder: f, machine: null, tabs: [] })));
// A Phases that has looked once, with no spaces yet.
const boot = async () => { const cx = fakeCx(); const p = new Phases(cx); await flush(); return { p, cx }; };
// Looks at this computer's spaces again now, and waits for it to end.
const look = async ({ p, cx }) => {
  p.dirty = true;
  p.tick(cx);
  while (p.busy) await flush();
};
const show = (p, id) => { const r = p.by[id]; return r ? [r.phase, r.ref, r.ci].filter(Boolean).join(" ") : "none"; };

// --- six rows at a time --------------------------------------------------------------------------
reset();
{
  const all = folders(40);
  for (const f of all) world[f] = { branch: "b", url: "", ahead: 1 };
  live(all);
  const inFlight = new Set();
  let most = 0;
  trace.start = (f) => { inFlight.add(f); most = Math.max(most, inFlight.size); };
  trace.end = (f) => { inFlight.delete(f); };
  const s = await boot();
  await look(s);
  check("40 spaces: never more than six rows are in flight", most <= 6, most);
  check("...and six are: the rows do run together", most === 6, most);
  is("...and every one is drawn", Object.keys(s.p.by).length, 40);
  check("...each from its own look", all.every((f, i) => show(s.p, `s${i + 1}`) === "active"), s.p.by);
}
// A row whose first git call rejects while its second is still out keeps its slot until both are done:
// /w/1's two rev-parse calls start together, /w/2 to /w/6 hold the other five slots, and /w/7 waits.
reset();
{
  const all = folders(7);
  for (const f of all) world[f] = { branch: "b", url: "", ahead: 1 };
  let release;
  const held = new Promise((r) => { release = r; });
  world["/w/1"].fail = (k) => (k.endsWith("--show-toplevel") ? "reject" : k.endsWith("--git-common-dir") ? held : null);
  for (const f of all.slice(1, 6)) world[f].fail = (k) => (k.endsWith("--show-toplevel") ? held : null);
  live(all);
  const s = await boot();
  for (let i = 0; i < 20; i++) await flush();
  check("a failed row whose other git call is still out keeps its slot: no seventh row starts",
    !calls.some((c) => c.command.endsWith("/folder-gone") && c.args[0] === "/w/7"), calls.map((c) => c.args[0]));
  release(exits(128));
  while (s.p.busy) await flush();
  is("...and once it is done the seventh row is drawn", show(s.p, "s7"), "active");
}

// --- a look that fails keeps the badge -------------------------------------------------------------
const REVIEW = { open: [{ branch: "b", number: 9 }], merged: [] };
const reviewing = async (extra = {}) => {
  reset();
  forge = REVIEW;
  world["/w/1"] = { branch: "b", url: GH, ...extra };
  live(["/w/1"]);
  const s = await boot();
  await look(s);
  return s;
};
for (const [what, key] of [["its first git call", "rev-parse --path-format=absolute --show-toplevel"], ["a later one", "remote get-url origin"]]) {
  const s = await reviewing();
  is(`an earlier look gave the badge (${what})`, show(s.p, "s1"), "review #9");
  world["/w/1"].fail = (k) => (k.includes(key) ? "reject" : null);
  await look(s);
  is(`a git exec that rejects (${what}) keeps the badge`, show(s.p, "s1"), "review #9");
  await look(s);
  is("...look after look", show(s.p, "s1"), "review #9");
  world["/w/1"].fail = null;
  await look(s);
  is("...and a look that works draws it again", show(s.p, "s1"), "review #9");
  world["/w/1"].branch = null;
  await look(s);
  is("...and a later look that clears it clears it", show(s.p, "s1"), "none");
}
{
  const s = await reviewing();
  world["/w/1"].fail = (k) => (k.includes("rev-parse") ? exits(128) : null);
  calls = [];
  await look(s);
  is("both rev-parse calls exiting 128, the folder not gone: the earlier badge stays", show(s.p, "s1"), "review #9");
  check("...and the folder was asked about", calls.some((c) => c.command.endsWith("/folder-gone") && c.args[0] === "/w/1"), calls);
  world["/w/1"].fail = null;
  world["/w/1"].branch = null;
  await look(s);
  is("a detached checkout clears its badge", show(s.p, "s1"), "none");
}
{
  const s = await reviewing();
  live(["/w/1", "/w/2"]);
  world["/w/2"] = { fail: () => "reject" };
  await look(s);
  is("a space nothing was known about before shows nothing after a failed look", [show(s.p, "s1"), show(s.p, "s2")], ["review #9", "none"]);
}

// --- local work against a merged MR --------------------------------------------------------------
{
  reset();
  forge = { open: [], merged: [{ branch: "b", number: 5, head: "xxx" }] };
  world["/w/1"] = { branch: "b", url: GH, pushed: false, ahead: 2, head: "yyy" };
  world["/w/2"] = { branch: "b", url: GH, pushed: false, ahead: 0, head: "xxx" };
  live(["/w/1", "/w/2"]);
  const s = await boot();
  await look(s);
  is("a clean branch with commits origin lacks, and a merged MR, shows active", show(s.p, "s1"), "active");
  is("...a clean branch with none is merged", show(s.p, "s2"), "merged #5");
}

