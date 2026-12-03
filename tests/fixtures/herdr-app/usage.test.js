// What the usage mod shows, run headless under jsc by tests/herdr-app.test.sh (./rows-stubs.js
// stands in for the app's modules). exec is answered per machine and segment; a machine may
// answer, fail, reject or never settle. The fake cx runs a spawn and counts each notify.
import Usage from "./usage.js";
import { setExec, setMachines, setWindow } from "./rows-stubs.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, got === want, got);

const INSET = "⠀";
const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
const NEVER = new Promise(() => {});
const calls = [];

// `world[machine][segment]`: a line usage.sh prints, "fail" (a non-zero exit), "reject" (it
// could not start or timed out) or "hang" (no answer yet). The local machine is "local".
let world = {};
setExec(async (command, args, options) => {
  calls.push([command, args, options]);
  if (command === "/bin/hostname") return world.hostname ?? ok("fenrir\n");
  const got = world[options?.on ?? "local"]?.[args[args.length - 1]];
  if (got === "hang") return NEVER;
  if (got === "reject" || got === undefined) throw new Error("unreachable");
  return got === "fail" ? { code: 1, stdout: "", stderr: "" } : ok(got);
});

const listed = (...names) => setMachines([{ name: null, layout: "ready" }, ...names.map((name) => ({ name, layout: "ready" }))]);
const fakeCx = () => {
  const cx = { notified: 0, running: [], notify() { cx.notified += 1; }, spawn(f) { cx.running.push(f(cx)); }, timer: { every() {} } };
  return cx;
};
const settle = () => new Promise((r) => setTimeout(r, 0));
const shown = (u) => u.render().kids.join("");
const start = async () => {
  const cx = fakeCx();
  const u = new Usage();
  u.init({}, cx);
  await settle();
  return { u, cx };
};
const again = async ({ u, cx }) => { u.refresh(cx); await settle(); };

setWindow({ visible: true });

// --- both machines ------------------------------------------------------------------------------
listed("hercules");
world = { local: { claude: `nx 42% 5h${INSET}\n`, codex: `codex 100% wk ⚠${INSET}\n` }, hercules: { claude: `viu 17% wk${INSET}\n` } };
let s = await start();
is("each machine under its name, this one first, Codex once at the end", shown(s.u), "fenrir nx 42% 5h · hercules viu 17% wk · codex 100% wk ⚠");
const remote = calls.filter((c) => c[2]?.on === "hercules");
check("the other machine is asked for its Claude segment alone, once",
  remote.length === 1 && remote[0][1][remote[0][1].length - 1] === "claude", remote);
check("it is asked through a shell that hands that machine's own usage.sh the segment, with a short timeout",
  remote[0][0] === "/bin/sh" && remote[0][1].length === 4 && remote[0][1][0] === "-c"
    && remote[0][1][1].endsWith('"$HOME/.config/herdr-app/usage.sh" "$@"') && remote[0][1][2] === "sh" && remote[0][2].timeout <= 5000, remote[0]);
check("no call names this computer's home", calls.every((c) => !JSON.stringify(c).includes("/home")), calls);

// --- a machine that does not answer -------------------------------------------------------------
// Each case starts from a shown figure, so one that kept it would fail.
const DASHED = "fenrir nx 42% 5h · hercules — · codex 100% wk ⚠";
for (const [what, answer] of [
  ["a machine that cannot be reached shows a dash, the rest stays", "reject"],
  ["a machine whose script fails shows a dash", "fail"],
  ["a machine with no figure (tagteam needs a login) shows a dash", "\n"],
]) {
  world.hercules.claude = `claude 17% wk${INSET}\n`;
  await again(s);
  is(`${what}: it showed a figure before`, shown(s.u), "fenrir nx 42% 5h · hercules claude 17% wk · codex 100% wk ⚠");
  world.hercules.claude = answer;
  await again(s);
  is(what, shown(s.u), DASHED);
}

world = { local: { claude: `nx 42% 5h${INSET}\n`, codex: `codex 100% wk ⚠${INSET}\n` }, hercules: { claude: "hang" } };
s = await start();
is("a machine not heard from yet shows a dash and holds nothing back", shown(s.u), DASHED);
check("each answer redraws when it arrives, not when the last one does", s.cx.notified >= 2, s.cx.notified);

// --- this computer keeps its last good value ----------------------------------------------------
listed("hercules");
world = { local: { claude: `nx 42% 5h${INSET}\n`, codex: `codex 100% wk ⚠${INSET}\n` }, hercules: { claude: `viu 17% wk${INSET}\n` } };
s = await start();
world.local = { claude: "reject", codex: "fail" };
await again(s);
is("this computer keeps what it showed when its script fails or cannot start", shown(s.u), "fenrir nx 42% 5h · hercules viu 17% wk · codex 100% wk ⚠");
world.local = { claude: "\n", codex: "\n" };
await again(s);
is("this computer with no Claude figure shows a dash, and no Codex figure shows none", shown(s.u), "fenrir — · hercules viu 17% wk");

// --- which machines -----------------------------------------------------------------------------
listed();
world = { local: { claude: `viu 17% wk${INSET}\n`, codex: `codex 3% 5h${INSET}\n` }, hostname: ok("hercules\n") };
s = await start();
is("with no other machine it shows this one alone, under its name", shown(s.u), "hercules viu 17% wk · codex 3% 5h");

listed("hercules");
world = { local: { claude: "nx 42% 5h\n", codex: "\n" }, hercules: { claude: "viu 17% wk\n" } };
s = await start();
listed();
await again(s);
is("a machine Herdr no longer lists is dropped", shown(s.u), "fenrir nx 42% 5h");

listed("hercules");
world = { local: { claude: "nx 42% 5h\n", codex: "\n" }, hercules: { claude: "viu 17% wk\n" }, hostname: { code: 1, stdout: "", stderr: "" } };
s = await start();
is("without a name for this computer its figure still shows", shown(s.u), "nx 42% 5h · hercules viu 17% wk");

listed("constructor");
world = { local: { claude: "nx 42% 5h\n", codex: "\n" }, constructor: { claude: "hang" } };
s = await start();
is("a machine named like an object's own member is a machine like any other", shown(s.u), "fenrir nx 42% 5h · constructor —");
