// What the respaces guard does, run headless under jsc by tests/herdr-app.test.sh (./rows-stubs.js
// stands in for the app's modules). Each start is a fresh copy of the guard (respaces-guard-N.js,
// written by the suite), so the shared values persist across starts and the module's own state
// does not. exec answers the patch hash and respaces from `hash` and `rebuild`.
import { setExec, setUpdates, setChecking, clearShared, shared, setShared, notices, files } from "./rows-stubs.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, JSON.stringify(got) === JSON.stringify(want), got);

const flush = () => new Promise((r) => setTimeout(r, 0));
const settle = async () => { for (let i = 0; i < 20; i++) await flush(); };

// hash: what the hash exec answers (a string, "fail": a non-zero exit, "reject"). rebuild: what
// respaces answers (an exit code, "reject", or "hang": nothing until `release` is called).
let hash, rebuild, runs, hashes, release;
setExec(async (command, args, options) => {
  await flush();
  if (command === "/bin/sh") {
    hashes += 1;
    if (hash === "reject") throw new Error("no shell");
    return hash === "fail" ? { code: 1, stdout: "", stderr: "shasum: no such file\n" } : { code: 0, stdout: `${hash}  -\n`, stderr: "" };
  }
  if (command !== "/app/bin/respaces") throw new Error(`unexpected exec ${command}`);
  runs += 1;
  if (rebuild === "reject") throw new Error("timed out");
  if (rebuild === "hang") await new Promise((r) => { release = r; });
  const code = typeof rebuild === "number" ? rebuild : 0;
  return { code, stdout: "", stderr: code ? "respaces: boom\n" : "" };
});

const reset = () => {
  clearShared(); setChecking(false); setUpdates({ app: { version: "1.0.0" } });
  hash = "h1"; rebuild = 0; runs = 0; hashes = 0; release = null; notices.length = 0;
};
const fakeCx = () => {
  const cx = { ticks: [], spawn(f) { f(cx); }, timer: { after(_ms, f) { setTimeout(f, 0); }, every(_ms, f) { cx.ticks.push(f); } } };
  return cx;
};
let copies = 0;
const start = async () => {
  const { default: Guard } = await import(`./respaces-guard-${++copies}.js`);
  const cx = fakeCx();
  new Guard().init({}, cx);
  await settle();
  return cx;
};
const tick = async (cx) => { for (const f of cx.ticks) f(cx); await settle(); };
const last = () => shared("respaces.patches");

// --- no record at start -----------------------------------------------------------------------------
reset();
setShared("respaces.version", "1.0.0");
{
  await start();
  is("no patch record at start: respaces runs once", runs, 1);
  is("...and records the hash and that it worked", last(), { hash: "h1", ok: true });
  check("...and says the patches caused it", notices.length === 1 && /^Patches changed/.test(notices[0].title) && notices[0].level === "info", notices);
  check("...and writes its log", files["/app/respaces.log"]?.startsWith("exit 0"), files);
}

// --- the same hash ------------------------------------------------------------------------------------
{
  const cx = await start();
  is("the same hash at the next start runs nothing", runs, 1);
  await tick(cx); await tick(cx);
  is("...and nor do later checks", runs, 1);
  check("...which did look at the hash each time", hashes >= 4, hashes);
}

// --- the first start: no version record -----------------------------------------------------------
reset();
{
  await start();
  is("a first start with no version record records the version", shared("respaces.version"), "1.0.0");
  is("...and with no patch record runs once, for the patches", [runs, /^Patches changed/.test(notices[0]?.title)], [1, true]);
}

// --- the version changes ----------------------------------------------------------------------------
reset();
setShared("respaces.version", "0.9.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  await start();
  is("a new version at start runs respaces", runs, 1);
  is("...and a success records the version", shared("respaces.version"), "1.0.0");
  check("...the notice names the version", /^Herdr 1\.0\.0/.test(notices[0]?.title), notices);
}
reset();
setShared("respaces.version", "0.9.0");
setShared("respaces.patches", { hash: "h1", ok: true });
rebuild = 1;
{
  await start();
  is("a failed run for a new version does not record the version", [runs, shared("respaces.version")], [1, "0.9.0"]);
  check("...and warns, naming the version", notices[0]?.level === "warning" && /^Herdr 1\.0\.0: respaces failed/.test(notices[0].title), notices);
  rebuild = 0;
  await start();
  is("...and the next start tries again", [runs, shared("respaces.version")], [2, "1.0.0"]);
}

// --- the hash changes while the app runs -------------------------------------------------------------
reset();
setShared("respaces.version", "1.0.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  const cx = await start();
  is("an unchanged hash at start runs nothing", runs, 0);
  hash = "h2";
  await tick(cx);
  is("a changed hash on a check runs respaces once", [runs, last()], [1, { hash: "h2", ok: true }]);
  check("...saying the patches changed", /^Patches changed/.test(notices[0]?.title), notices);
  await tick(cx); await tick(cx);
  is("...and not again for the same hash", runs, 1);
}

// --- a change while one is running --------------------------------------------------------------------
reset();
setShared("respaces.version", "1.0.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  hash = "h2"; rebuild = "hang";
  const cx = await start();
  is("a changed hash at start starts a run that has not ended", [runs, release !== null, last()], [1, true, { hash: "h1", ok: true }]);
  hash = "h3";
  await tick(cx); await tick(cx); await tick(cx);
  is("checks during that run start no second run", runs, 1);
  rebuild = 0; release(); release = null;
  await settle();
  is("when it ends it records the hash it ran for", last(), { hash: "h2", ok: true });
  await tick(cx);
  is("the next check runs once for the change made meanwhile", [runs, last()], [2, { hash: "h3", ok: true }]);
  await tick(cx);
  is("...and then nothing", runs, 2);
}

// --- a run that never settles ------------------------------------------------------------------------
reset();
setShared("respaces.version", "1.0.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  const cx = await start();
  rebuild = "hang"; hash = "h2";
  await tick(cx);
  for (const h of ["h3", "h4", "h5"]) { hash = h; await tick(cx); }
  is("a run that never settles: later checks start no second run", runs, 1);
}

// --- a failed run --------------------------------------------------------------------------------------
reset();
setShared("respaces.version", "1.0.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  const cx = await start();
  hash = "h2"; rebuild = 1;
  await tick(cx);
  is("a failed run records the hash and that it failed", [runs, last()], [1, { hash: "h2", ok: false }]);
  check("...and warns, the patches first in its title", notices[0]?.level === "warning" && /^Patches changed: respaces failed/.test(notices[0].title), notices);
  await tick(cx); await tick(cx);
  is("...and is not retried on the timer", runs, 1);
  rebuild = 0;
  await start();
  is("...but is retried at the next start", [runs, last()], [2, { hash: "h2", ok: true }]);
  await start();
  is("...once", runs, 2);
}
reset();
setShared("respaces.version", "1.0.0");
setShared("respaces.patches", { hash: "h1", ok: true });
{
  hash = "h2"; rebuild = "reject";
  await start();
  is("a respaces that cannot start counts as a failed run", [runs, last()], [1, { hash: "h2", ok: false }]);
  check("...with the reason in the log", /respaces did not finish: timed out/.test(files["/app/respaces.log"] ?? ""), files);
}

// --- a hash that cannot be taken -----------------------------------------------------------------------
for (const how of ["fail", "reject"]) {
  reset();
  setShared("respaces.version", "1.0.0");
  setShared("respaces.patches", { hash: "h1", ok: true });
  hash = how;
  const cx = await start();
  await tick(cx);
  is(`a hash that ${how === "fail" ? "exits non-zero" : "cannot be taken at all"}: nothing runs`, runs, 0);
  is("...and the record stays", last(), { hash: "h1", ok: true });
  hash = "h2";
  await tick(cx);
  is("...a later check that gets a hash compares it as usual", [runs, last()], [1, { hash: "h2", ok: true }]);
}
reset();
setShared("respaces.version", "0.9.0");
hash = "fail";
{
  await start();
  is("a new version with no hash still rebuilds", runs, 1);
  is("...recording that no hash was seen", last(), { hash: null, ok: true });
}

// --- `herdr-app check` --------------------------------------------------------------------------------------
reset();
setChecking(true);
{
  await start();
  is("while the app is only checking mods nothing is hashed, run or recorded", [hashes, runs, shared("respaces.version"), last()], [0, 0, undefined, undefined]);
}
