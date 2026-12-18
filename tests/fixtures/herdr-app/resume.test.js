// What the resume mod does about a parked terminal, run headless under jsc by tests/herdr-app.test.sh
// (./menu-stubs.js stands in for the app's modules): a scan leaves a parked terminal at a shell off
// the button and quits its record, and send types nothing into a terminal that was parked after the
// scan. The decisions themselves are tested in tests/herdr-app-resume.test.sh.
import Resume from "./resume.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, JSON.stringify(got) === JSON.stringify(want), got);
const settle = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setTimeout(r, 0)); };

const ID = "11111111-1111-4111-8111-111111111111";
const rec = { app: "claude", id: ID, cwd: "/w", cmd: `'claude' '--resume' '${ID}'`, fresh: "'claude'", pid: 100 };
const parkLabel = { "michael.agent": JSON.stringify({ park: { app: "claude", id: ID } }) };
const startLabel = { "michael.agent": JSON.stringify({ start: "claude", cwd: "/w" }) };
const shell = (labels, pid = 100) => async () => ({ code: 0, stdout: JSON.stringify({ address: "t1", pid, foreground: { name: "zsh" }, labels }), stderr: "" });
const cx = { spawn: (f) => f(cx), notify: () => {} };
const sends = (app) => app.calls.filter(([n, a]) => n === "hc" && a[0][0] === "send").map(([, a]) => a[0]);

const world = (hc, extra = {}) => {
  globalThis.__herdr = { calls: [], hc, ...extra };
  return globalThis.__herdr;
};
const resume = () => Object.assign(new Resume(), { firstSeen: {}, seen: [], button: [], resuming: 0, sending: new Set() });

let app = world(shell(startLabel));
let r = resume();
r.sending.add("t1");
await r.send(cx, ["t1"], { t1: rec }, true);
is("send types cd and the resume command into a shell under the record's pid", sends(app), [["send", "t1", `cd '/w' && ${rec.cmd}`]]);

app = world(shell(parkLabel));
r = resume();
r.sending.add("t1");
await r.send(cx, ["t1"], { t1: rec }, true);
is("send types nothing into a terminal whose answer carries a park label", sends(app), []);
is("...and is no longer sending to it", r.sending.has("t1"), false);

const scanned = async (labels) => {
  const a = world(shell(labels), { panes: [{ terminal: "t1", program: {} }], shared: { "resume.sessions": { t1: { ...rec } } } });
  const m = resume();
  m.scan(cx);
  await settle();
  return { a, m };
};

let s = await scanned(parkLabel);
is("a scan over a parked terminal at its shell leaves the button empty", s.m.button, []);
is("...and marks its record quit", s.a.calls.filter(([n]) => n === "setShared").map(([, a]) => a[1].t1.quit), [true]);
s = await scanned(startLabel);
is("the same terminal without a park label is on the button", s.m.button, ["t1"]);
