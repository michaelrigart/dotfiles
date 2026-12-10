// What phases.js shows for spaces on another machine, run headless under jsc by tests/herdr-app.test.sh
// (./rows-stubs.js stands in for the app's modules). The test owns the clock (Date.now is a counter it
// moves) and a fake cx whose spawn keeps the promise. exec is answered per machine (options.on): the
// remote read script's answer is a canned text or fails, rejects or hangs; glab and gh answer canned
// lists; this computer's git answers for the local linked worktrees a case lists. Every call is recorded.
import { Phases, FACTS } from "./phases.js";
import { setExec, setSpaces, setPanes, setWindow, sendCommand, fireWatch, theme } from "./rows-stubs.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);
const is = (what, got, want) => check(what, JSON.stringify(got) === JSON.stringify(want), got);

const T = "\t";
const GL = "git@gitlab.com:Org/repo.git";
const GH = "git@github.com:Org/other.git";
const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
const NEVER = new Promise(() => {});
const P = (...l) => l.map((p) => { const [n, status] = p.split(" "); return { id: `gid://gitlab/Ci::Pipeline/${n}`, status }; });

const clock = { now: 1_000_000 };
Date.now = () => clock.now;

// A case's world: what the other machine answers, what each forge lists, what this computer's git says.
let calls, reads, gl, gh, locals, gate;
// reads[machine]: the script's stdout; a raw exec result; "reject"; "hang"; or a function of the arguments.
// gl["Org/repo"] and gh["github.com/Org/other"]: { open: [{ iid|number, branch, draft?, status? }], merged: [...] };
// a GitLab MR's `status` is its one pipeline's, the head one, or it lists `pipelines` (P("<id> <status>", ...),
// in the order GitLab returns them) and names the head pipeline's id in `head`, absent when it has none.
// A merged one's `head` is its last commit, given only when the query or --json names that field.
// locals[cwd]: { branch, url, pushed?, ahead?, unpushed?, dirty?, statusFails?, head? } for a local linked worktree: origin has
// the branch unless `pushed` is false; `ahead` and `unpushed` count the commits beyond the default branch and beyond
// origin's branch (0 when absent); `dirty` is an uncommitted change; `statusFails` makes `git status` exit 128 with no
// output (an unreadable index); `head` is HEAD's commit. `gate.git` holds all its git calls and
// `gate.url[cwd]` holds one worktree's `remote get-url`, which is just before its forge lookup;
// `gate.gh` holds every gh call and `gate.gl` every glab call.
setExec(async (command, args, options) => {
  calls.push({ command, args, options });
  if (options?.on) {
    const got = reads[options.on];
    if (got === "reject" || got === undefined) throw new Error("unreachable");
    if (got === "hang") return NEVER;
    return typeof got === "function" ? got(args) : typeof got === "string" ? ok(got) : got;
  }
  if (command.endsWith("/folder-gone")) return { code: 1, stdout: "", stderr: "" };
  if (command === "glab") {
    if (gate.gl) await gate.gl;
    const g = gl[args[args.length - 1].slice(2)];
    if (!g) return { code: 1, stdout: "", stderr: "" };
    // Like GitLab in a list of MRs: an MR's pipelines come in the case's order, which is not
    // newest first, cut to the query's `first`; a pipeline has only the fields the query names.
    const query = args.find((a) => a.startsWith("query=")) ?? "";
    const names = (s = "") => s.split(/\s+/).filter(Boolean);
    const pick = (o, fields) => Object.fromEntries(fields.map((f) => [f, o[f]]));
    const [, first = "0", each] = /pipelines\(first: (\d+)\) \{ nodes \{ ([^}]*) \} \}/.exec(query) ?? [];
    const head = names(/headPipeline \{ ([^}]*) \}/.exec(query)?.[1]);
    const mergedFields = names(/merged: mergeRequests\([^)]*\) \{ nodes \{ ([^}]*) \} \}/.exec(query)?.[1]);
    const nodes = (l, f) => ({ nodes: l.map((m) => ({ iid: m.iid, sourceBranch: m.branch, ...f(m) })) });
    return ok(JSON.stringify({ data: { project: {
      open: nodes(g.open, (m) => {
        const all = m.pipelines ?? (m.status ? P(`1 ${m.status}`) : []);
        const top = all.find((p) => p.id === `gid://gitlab/Ci::Pipeline/${m.pipelines ? m.head : "1"}`);
        return { draft: m.draft === true, ...(head.length ? { headPipeline: top ? pick(top, head) : null } : {}),
          pipelines: { nodes: all.slice(0, Number(first)).map((p) => pick(p, names(each))) } };
      }),
      merged: nodes(g.merged ?? [], (m) => (mergedFields.includes("diffHeadSha") ? { diffHeadSha: m.head ?? null } : {})) } } }));
  }
  if (command === "gh") {
    if (gate.gh) await gate.gh;
    const g = gh[args[args.indexOf("-R") + 1]];
    if (!g) return { code: 1, stdout: "", stderr: "" };
    const open = args[args.indexOf("--state") + 1] === "open";
    const fields = args[args.indexOf("--json") + 1].split(",");
    return ok(JSON.stringify((open ? g.open : g.merged ?? []).map((m) => ({
      headRefName: m.branch, number: m.number, isDraft: m.draft === true, isCrossRepository: false, statusCheckRollup: [],
      ...(fields.includes("headRefOid") ? { headRefOid: m.head ?? "" } : {}) }))));
  }
  // This computer's git, for a local linked worktree.
  const l = locals[options.cwd];
  const key = args.join(" ");
  if (!l) return { code: 1, stdout: "", stderr: "" };
  if (gate.git) await gate.git;
  if (key === "remote get-url origin" && gate.url?.[options.cwd]) await gate.url[options.cwd];
  if (key.includes("status")) return l.statusFails ? { code: 128, stdout: "", stderr: "" } : ok(l.dirty ? " M file\n" : "");
  if (key.endsWith("--show-toplevel")) return ok(`${options.cwd}\n`);
  if (key.endsWith("--git-common-dir")) return ok("/main/.git\n");
  if (key.endsWith("-q refs/remotes/origin/HEAD")) return ok("origin/main\n");
  if (key.endsWith("-q HEAD")) return ok(`${l.branch}\n`);
  if (key === "remote get-url origin") return ok(`${l.url}\n`);
  if (key === `rev-parse --verify --quiet origin/${l.branch}`) return l.pushed === false ? { code: 1, stdout: "", stderr: "" } : ok(`${l.head ?? "aaa"}\n`);
  if (/^rev-parse( --verify --quiet)? HEAD$/.test(key)) return l.head ? ok(`${l.head}\n`) : { code: 128, stdout: "", stderr: "" };
  if (key.startsWith("rev-list")) return ok(`${(key.includes(`origin/${l.branch}..`) ? l.unpushed : l.ahead) ?? 0}\n`);
  return { code: 0, stdout: "", stderr: "" };
});

// `top` is the worktree's top-level folder, which git says: the identity of a checkout. `tip` is HEAD's commit
// when origin has no such branch and the only work is commits beyond the default branch, else "-".
const wt = (n, branch, o = {}) => [n, "wt", o.work ? 1 : 0, o.pushed ?? "aaa", branch, o.url ?? GL, o.top ?? "/checkout", o.tip ?? "-"].join(T);
const says = (...lines) => `${[...lines, "end"].join("\n")}\n`;
const far = (n, folder = "/checkout", tabs = []) => ({ id: `otherbox/${n}`, name: `r${n}`, folder, machine: "otherbox", tabs });
const here = (n, folder) => ({ id: `s${n}`, name: `s${n}`, folder, machine: null, tabs: [] });
const farOn = (machine, n) => ({ id: `${machine}/${n}`, name: `r${n}`, folder: "/checkout", machine, tabs: [] });
const R = (n) => `otherbox/${n}`;

const reset = () => {
  calls = []; reads = Object.create(null); gl = {}; gh = {}; locals = {}; gate = {};
  clock.now = 1_000_000;
  setSpaces([]); setPanes([]); setWindow({ visible: true });
};
const fakeCx = () => {
  const cx = { notified: 0, notify() { cx.notified += 1; }, spawn(f) { f(cx); }, timer: { every() {} } };
  return cx;
};
const flush = () => new Promise((r) => setTimeout(r, 0));
const boot = async () => { const cx = fakeCx(); const p = new Phases(cx); await flush(); return { p, cx }; };
const tick = async ({ p, cx }, ms = 0) => { clock.now += ms; p.tick(cx); await flush(); };
const show = (p, id) => { const r = p.by[id]; return r ? [r.phase, r.ref, r.ci].filter(Boolean).join(" ") : "none"; };
const badges = (p, id) => p.badge(id, theme()).length;
const readsOf = (m = "otherbox") => calls.filter((c) => c.options?.on === m && c.command === "/bin/sh");
const forgeCalls = (cmd) => calls.filter((c) => c.command === cmd);

// --- what a machine's lines show (done when 1 and 2) ----------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }, { iid: 8, branch: "b-draft", draft: true },
  { iid: 9, branch: "b-head", pipelines: P("1032 FAILED", "1052 SUCCESS", "1036 FAILED"), head: "1052" },
  { iid: 10, branch: "b-head-failed", pipelines: P("1040 SUCCESS", "1060 FAILED", "1065 SUCCESS"), head: "1060" },
  { iid: 11, branch: "b-no-head", pipelines: P(...Array.from({ length: 499 }, (_, i) => `${i + 1} SUCCESS`), "2000 FAILED") }],
  merged: [{ iid: 6, branch: "b-merged" }, { iid: 5, branch: "b-work" }] };
setSpaces([1, 2, 3, 4, 5, 6, 7, 8].map((n) => far(n)));
reads.otherbox = says(wt(1, "b-review"), wt(2, "b-draft"), wt(3, "b-merged"), wt(4, "b-work", { work: true }), wt(5, "b-none"),
  wt(6, "b-head"), wt(7, "b-head-failed"), wt(8, "b-no-head"));
let s = await boot();
is("1: an open MR gives review with its ref and pipeline mark", show(s.p, R(1)), "review !7 ok");
is("1: the mark is the head pipeline's, wherever the MR list puts it among older ones", show(s.p, R(6)), "review !9 ok");
is("1: ...a failed head pipeline marks a failure although a newer pipeline passed", show(s.p, R(7)), "review !10 fail");
is("1: with no head pipeline, the mark is the newest pipeline's: the highest id, as a number", show(s.p, R(8)), "review !11 fail");
is("1: a draft gives draft with its ref", show(s.p, R(2)), "draft !8");
is("1: a merged MR with no local work gives merged with its ref", show(s.p, R(3)), "merged !6");
is("1: a merged MR with local work gives no badge", [show(s.p, R(4)), badges(s.p, R(4))], ["active", 0]);
is("1: no MR gives no badge", [show(s.p, R(5)), badges(s.p, R(5))], ["active", 0]);
is("1: an open and a merged MR each give a badge element", [badges(s.p, R(1)), badges(s.p, R(3))], [1, 1]);

// --- the calls --------------------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-gl" }] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
setSpaces([far(1, "/checkout", [{ id: "otherbox/t1" }]), far(2, "/gh"), far(3, "")]);
setPanes([{ tab: "otherbox/t1", cwd: "/other" }]);
reads.otherbox = says(wt(1, "b-gl"), wt(2, "b-gh", { url: GH }));
s = await boot();
is("2: one exec on the machine for all its spaces", readsOf().length, 1);
is("2: it runs the script with each space's folder and its terminal's folder, a space with neither left out",
  readsOf()[0].args, ["-c", FACTS, "sh", "/checkout", "/other", "/gh", "/gh"]);
is("2: the read has the 20 s call timeout", readsOf()[0].options.timeout, 20000);
check("2: glab and both gh pr list calls ran, none with on, all from the home folder",
  forgeCalls("glab").length === 1 && forgeCalls("gh").length === 2
    && [...forgeCalls("glab"), ...forgeCalls("gh")].every((c) => c.options.on === undefined && c.options.cwd === "/home"),
  [...forgeCalls("glab"), ...forgeCalls("gh")].map((c) => c.options));
is("2: a GitHub space shows review with its # ref", show(s.p, R(2)), "review #9");

// --- a machine that does not answer (done when 3) -----------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
setSpaces([far(1), far(2), far(3)]);
reads.otherbox = says(wt(1, "b-review"), "2\tgone", wt(3, "b-x"));
s = await boot();
const kept = () => [show(s.p, R(1)), show(s.p, R(2)), show(s.p, R(3))];
is("3: it showed its badges, a gone one included, before", kept(), ["review !7 ok", "gone", "active"]);
for (const [what, answer] of [
  ["rejects", "reject"],
  ["exits non-zero", { code: 3, stdout: says("1\tgone", "2\tgone", "3\tgone"), stderr: "" }],
  ["answers without end", ok("1\tgone\n2\tgone\n3\tgone\n")],
]) {
  reads.otherbox = answer;
  const before = readsOf().length;
  await tick(s, 30000);
  check(`3: a machine whose call ${what} was asked`, readsOf().length === before + 1, readsOf().length);
  is(`3: ...and keeps every badge, gone included, gaining no gone`, kept(), ["review !7 ok", "gone", "active"]);
  check(`3: ...and its badges were not worked out again`, forgeCalls("glab").length === 1, forgeCalls("glab").length);
}

// --- a machine that hangs holds nothing back (done when 3) ---------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1" }, { iid: 7, branch: "b-review" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1"), far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
is("4: both showed their badge before", [show(s.p, "s1"), show(s.p, R(1))], ["review !3", "review !7"]);
const atBefore = s.p.at;
reads.otherbox = "hang";
await tick(s, 60000);
check("4: the machine's call is in flight", s.p.far.otherbox.busy === true, s.p.far.otherbox);
check("4: the local look started and finished", s.p.busy === false && s.p.at > atBefore, [s.p.busy, s.p.at, atBefore]);
is("4: its result keeps the machine's rows and the local row", [show(s.p, R(1)), show(s.p, "s1")], ["review !7", "review !3"]);

// --- gone only from a gone line (done when 4) ----------------------------------------------------------
reset();
gl["Org/repo"] = { open: [] };
setSpaces([1, 2, 3, 4].map((n) => far(n, `/checkout-${n}`)));
reads.otherbox = says("1\tgone", "2\tnot wt", wt(4, "b-x"));
s = await boot();
is("5: a gone line gives gone, not wt gives not wt, no line gives no row, a wt line gives its row",
  [1, 2, 3, 4].map((n) => show(s.p, R(n))), ["gone", "not wt", "none", "active"]);
check("5: this computer's folder-gone is never asked about a remote folder",
  calls.every((c) => !c.command.endsWith("/folder-gone")), calls.filter((c) => c.command.endsWith("/folder-gone")));

// --- the forge is asked on its own clock, the machine on its own ---------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
is("6: with a pipeline running the first look shows it running", show(s.p, R(1)), "review !7 run");
gl["Org/repo"].open[0].status = "success";
await tick(s, 15000);
is("6: at 15 s the forge is asked again and the machine is not", [forgeCalls("glab").length, readsOf().length], [2, 1]);
is("6: ...and the mark follows the new answer", show(s.p, R(1)), "review !7 ok");
await tick(s, 15000);
is("6: at 30 s the machine is read", readsOf().length, 2);

// --- a machine that stopped answering is frozen --------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
const localAt = s.p.at;
reads.otherbox = "reject";
await tick(s, 30000);
const rejected = readsOf().length;
gl["Org/repo"].open[0].status = "success";
for (let i = 0; i < 5; i++) await tick(s, 4000);
is("7: a machine whose read was rejected is not asked again in the 20 s that follow", readsOf().length, rejected);
is("7: a forge answer falling due changes none of the frozen machine's badges, and nothing asks the forge",
  [show(s.p, R(1)), forgeCalls("glab").length], ["review !7 run", 1]);
check("7: across several ticks no local look starts for a repository only that machine uses", s.p.at === localAt, [s.p.at, localAt]);
reads.otherbox = says(wt(1, "b-review"));
await tick(s, 10000);
is("7: ...but 30 s after the rejected read it is asked once more", readsOf().length, rejected + 1);
is("7: when it answers again its badges follow the forge", show(s.p, R(1)), "review !7 ok");

// --- a local and a remote space on one repository --------------------------------------------------------
const both = async () => {
  reset();
  gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "running" }, { iid: 7, branch: "b-review", status: "running" }] };
  locals["/work/l1"] = { branch: "f1", url: GL };
  setSpaces([here(1, "/work/l1"), far(1)]);
  reads.otherbox = says(wt(1, "b-review"));
  const b = await boot();
  gl["Org/repo"].open.forEach((m) => { m.status = "success"; });
  return b;
};
s = await both();
is("8: both showed the pipeline running", [show(s.p, "s1"), show(s.p, R(1))], ["review !3 run", "review !7 run"]);
s.p.dirty = true;
await tick(s, 16000);
is("8: a local look and a machine's look due together: both badges show the new mark in one tick, from one ask",
  [show(s.p, "s1"), show(s.p, R(1)), forgeCalls("glab").length], ["review !3 ok", "review !7 ok", 2]);

s = await both();
let release;
gate.git = new Promise((r) => { release = r; });
s.p.dirty = true;
await tick(s, 16000);
is("8: the machine asks the forge first, while the local look waits: its badge is new, the local one not yet",
  [show(s.p, "s1"), show(s.p, R(1)), forgeCalls("glab").length], ["review !3 run", "review !7 ok", 2]);
release();
await flush();
is("8: the local look then ends on the answer the machine got, without asking again",
  [show(s.p, "s1"), forgeCalls("glab").length], ["review !3 ok", 2]);

s = await both();
reads.otherbox = "reject";
await tick(s, 30000);
is("8: a frozen machine's badge does not follow while the local one does",
  [show(s.p, "s1"), show(s.p, R(1)), forgeCalls("glab").length], ["review !3 ok", "review !7 run", 2]);

// --- a push -----------------------------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
is("9: the first look asks the forge once", forgeCalls("glab").length, 1);
reads.otherbox = says(wt(1, "b-review", { pushed: "bbb" }));
const asks = [];
let seenAsks = 1;
for (const ms of [30000, ...Array(10).fill(15000)]) {
  await tick(s, ms);
  asks.push(forgeCalls("glab").length - seenAsks);
  seenAsks = forgeCalls("glab").length;
}
// The read at +30 s (the push) and each 15 s step while the repository is hot for two minutes (+0 to +105 s).
is("9: the changed pushed commit makes the next look ask at once although the answer was fresh, then every 15 s for two minutes",
  asks.slice(0, 8), [1, 1, 1, 1, 1, 1, 1, 1]);
is("9: from two minutes after the push it is asked only every 60 s", asks.slice(8), [0, 0, 0]);
is("9: ...while the machine is read every 30 s, not for the forge's 15 s: the first look and six more in 180 s", readsOf().length, 7);
await tick(s, 15000);
is("9: ...and the forge is asked again 60 s after its last ask", forgeCalls("glab").length - seenAsks, 1);

// --- an empty origin ----------------------------------------------------------------------------------------
reset();
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review", { url: "" }));
s = await boot();
is("10: a wt line with an empty origin gives no badge and asks no forge", [show(s.p, R(1)), badges(s.p, R(1)), calls.filter((c) => c.command === "glab" || c.command === "gh").length], ["active", 0, 0]);

// --- a hidden window -----------------------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
setWindow({ visible: false });
s = await boot();
await tick(s, 60000);
is("11: with the window hidden no machine is read and nothing is run", calls.length, 0);
setWindow({ visible: true });
await tick(s);
is("11: the first tick after it shows reads the machine", readsOf().length, 1);

// --- a repository two local rows share, one of them pending -----------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "running" }, { iid: 7, branch: "b-review", status: "running" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
locals["/work/l2"] = { branch: "f2", url: GL };
setSpaces([here(1, "/work/l1"), here(2, "/work/l2"), far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
gl["Org/repo"].open.forEach((m) => { m.status = "success"; });
gate.url = { "/work/l2": new Promise((r) => { release = r; }) };
s.p.dirty = true;
await tick(s, 10000);
await tick(s, 6000);
is("12: the machine refreshed the repository while the second local row waited before its forge lookup", [show(s.p, R(1)), forgeCalls("glab").length], ["review !7 ok", 2]);
release();
await flush();
is("12: the local look ended on the oldest answer its rows were worked out from, not the last one it took", show(s.p, "s1"), "review !3 run");
await tick(s, 2000);
is("12: the next tick works the local rows out again from the newer answer", [show(s.p, "s1"), show(s.p, "s2")], ["review !3 ok", "active"]);

// --- a space closed and reopened --------------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
setSpaces([far(9)]);
reads.otherbox = () => new Promise((r) => { release = r; });
await tick(s);
is("13: a space reopened at the same folder under a new id is read at the next tick", readsOf().length, 2);
is("13: until the machine answers, the old id's fact gives the new one no badge", show(s.p, R(9)), "none");
release(ok(says(wt(1, "b-review"))));
await flush();
is("13: its own answer then gives it its badge, and the closed space's row is dropped", [show(s.p, R(9)), show(s.p, R(1))], ["review !7", "none"]);

// --- the refresh key while a read is in flight ----------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
setSpaces([far(1)]);
reads.otherbox = () => new Promise((r) => { release = r; });
s = await boot();
sendCommand("refresh");
await flush();
is("14: a refresh pressed while the read is in flight starts nothing yet", readsOf().length, 1);
release(ok(says(wt(1, "b-review"))));
await flush();
await tick(s);
is("14: when the read ends the next tick starts one more read", readsOf().length, 2);
release(ok(says(wt(1, "b-review"))));
await flush();
await tick(s);
await tick(s);
is("14: ...and exactly one", readsOf().length, 2);

// --- a first push counts as a moved remote ref -------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "-" }));
s = await boot();
is("15: the first look asks the forge once", forgeCalls("glab").length, 1);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
await tick(s, 30000);
is("15: a first push makes the next look ask the forge again although its answer was fresh", forgeCalls("glab").length, 2);
await tick(s, 15000);
is("15: ...and the repository is hot: it is asked again 15 s later", forgeCalls("glab").length, 3);

reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
setSpaces([far(1), far(2)]);
reads.otherbox = says(wt(1, "b-review"), wt(2, "b-two", { pushed: "ccc" }));
await tick(s, 10000);
is("15: a space's very first read is not a move: the machine was read and the forge not asked again", [readsOf().length, forgeCalls("glab").length], [2, 1]);
await tick(s, 6000);
is("15: ...nor does it make the repository hot", forgeCalls("glab").length, 1);

// --- a machine named like an object's own member ------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
const odd = ["constructor", "__proto__", "toString", "hasOwnProperty"];
setSpaces(odd.map((m) => farOn(m, 1)));
for (const m of odd) reads[m] = says(wt(1, "b-review"));
s = await boot();
is("16: a machine named like an object's own member is read and badged like any other",
  [odd.map((m) => readsOf(m).length), odd.map((m) => show(s.p, `${m}/1`))], [[1, 1, 1, 1], odd.map(() => "review !7 ok")]);
await tick(s, 2000);
is("16: ...and the next tick does not break", odd.map((m) => readsOf(m).length), [1, 1, 1, 1]);

// --- a forge answer replaced is seen by the machines that did not read it -------------------------------------------------
for (const watcherFirst of [false, true]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
  setSpaces([farOn("otherbox", 1)]);
  reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
  reads.thirdbox = says(wt(1, "b-review"));
  s = await boot();
  setSpaces(watcherFirst ? [farOn("thirdbox", 1), farOn("otherbox", 1)] : [farOn("otherbox", 1), farOn("thirdbox", 1)]);
  await tick(s, 10000);
  const order = watcherFirst ? "the machine that is not read comes first" : "the machine that is not read comes last";
  is(`18: (${order}) both machines showed the pipeline passing, from one ask`,
    [show(s.p, "otherbox/1"), show(s.p, "thirdbox/1"), forgeCalls("glab").length], ["review !7 ok", "review !7 ok", 1]);
  gl["Org/repo"].open[0].status = "failed";
  reads.otherbox = says(wt(1, "b-review", { pushed: "bbb" }));
  await tick(s, 20000);
  is(`18: (${order}) the machine whose push moved is read and the forge asked again`, [readsOf("otherbox").length, forgeCalls("glab").length, show(s.p, "otherbox/1")], [2, 2, "review !7 fail"]);
  await tick(s, 2000);
  is(`18: (${order}) the other machine redraws from the new answer without being read, its own answer still inside its time`,
    [readsOf("thirdbox").length, show(s.p, "thirdbox/1"), forgeCalls("glab").length], [1, "review !7 fail", 2]);
}

// --- spaces that disappear for a tick while the machine is being read ---------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
setSpaces([far(1)]);
reads.otherbox = () => new Promise((r) => { release = r; });
s = await boot();
setSpaces([]);
await tick(s, 2000);
setSpaces([far(1)]);
await tick(s, 2000);
is("17: the spaces gone for a tick and back start no second read while the first is in flight", readsOf().length, 1);
release(ok(says(wt(1, "b-review"))));
await flush();
await tick(s, 2000);
is("17: when the read ends the machine has been read once and its space has its badge", [readsOf().length, show(s.p, R(1))], [1, "review !7"]);

// --- the interval counts from when a read was sent, not from when it ended ---------------------------------------------------
for (const [what, settle] of [["answers", (r) => r(ok(says(wt(1, "b-review"))))], ["is rejected", (r, j) => j(new Error("unreachable"))]]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
  setSpaces([far(1)]);
  let fail;
  reads.otherbox = () => new Promise((r, j) => { release = r; fail = j; });
  s = await boot();
  clock.now += 20000;
  settle(release, fail);
  await flush();
  await tick(s, 9000);
  is(`19: a read sent at 0 s that ${what} at 20 s: at 29 s the machine is not read`, readsOf().length, 1);
  await tick(s, 1000);
  is(`19: ...and at 30 s, 30 s after it was sent, it is read again`, readsOf().length, 2);
}

reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "success" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
reads.otherbox = () => new Promise((r) => { release = r; });
await tick(s, 30000);
clock.now += 20000;
reads.otherbox = says(wt(1, "b-review", { pushed: "bbb" }));
release(ok(says(wt(1, "b-review", { pushed: "bbb" }))));
await flush();
for (let i = 0; i < 7; i++) await tick(s, 15000);
is("20: a push seen in an answer that arrived at 50 s keeps the repository hot for two minutes from then, to 170 s", forgeCalls("glab").length, 9);
await tick(s, 15000);
is("20: ...and from 170 s it is asked only every 60 s", forgeCalls("glab").length, 9);

// --- a repository another look consumed is not pruned while the machine's redraw is still waiting -----------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-one", status: "running" }] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-two" }] };
setSpaces([far(1), far(2)]);
reads.otherbox = says(wt(1, "b-one"), wt(2, "b-two", { url: GH }));
gate.gh = new Promise((r) => { release = r; });
s = await boot();
is("21: the first repository answered while the second lookup hangs, the machine's redraw not ended", [forgeCalls("glab").length, s.p.far.otherbox.drawing], [1, true]);
gl["Org/repo"].open[0].status = "success";
s.p.dirty = true;
await tick(s, 1000);
check("21: a local look started and finished in between", s.p.busy === false && s.p.at === clock.now, [s.p.busy, s.p.at, clock.now]);
release();
await flush();
is("21: the second answer ends the redraw", [show(s.p, R(1)), show(s.p, R(2))], ["review !7 run", "review #9"]);
await tick(s, 15000);
is("21: 16 s after the first answer that repository is asked again and its mark follows", [forgeCalls("glab").length, show(s.p, R(1))], [2, "review !7 ok"]);

// --- a machine whose spaces vanish for a tick takes its rows with it -----------------------------------------------------------
reset();
setSpaces([far(1)]);
reads.otherbox = says("1\tgone");
s = await boot();
is("22: the space shows gone before", show(s.p, R(1)), "gone");
setSpaces([]);
await tick(s, 2000);
setSpaces([far(1)]);
reads.otherbox = says();
await tick(s, 2000);
is("22: the machine's spaces gone for a tick and back before any local look, its answer naming none: no badge", [show(s.p, R(1)), badges(s.p, R(1))], ["none", 0]);

// --- a push seen while the forge has no answer to carry it ----------------------------------------------------------------------
reset();
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
is("23: the first forge lookup fails: no answer is kept", [forgeCalls("glab").length, Object.keys(s.p.forge).length], [1, 0]);
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
reads.otherbox = says(wt(1, "b-review", { pushed: "bbb" }));
await tick(s, 30000);
is("23: the push seen at 30 s is badged from the answer that recovered", [forgeCalls("glab").length, show(s.p, R(1))], [2, "review !7"]);
const hotAsks = [];
let seen23 = 2;
for (let i = 0; i < 10; i++) {
  await tick(s, 15000);
  hotAsks.push(forgeCalls("glab").length - seen23);
  seen23 = forgeCalls("glab").length;
}
is("23: the repository is hot although no answer existed when the push was seen: asked every 15 s for two minutes (45 s to 135 s)", hotAsks.slice(0, 7), [1, 1, 1, 1, 1, 1, 1]);
is("23: ...and not at 150, 165 and 180 s", hotAsks.slice(7), [0, 0, 0]);
await tick(s, 15000);
is("23: ...then every 60 s: asked again at 195 s", forgeCalls("glab").length - seen23, 1);

// --- a push seen while a forge lookup is in flight -----------------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "success" }, { iid: 7, branch: "b-review", status: "success" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1"), far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
is("24: the first look asks the forge once", forgeCalls("glab").length, 1);
let letRead, letForge;
reads.otherbox = () => new Promise((r) => { letRead = r; });
gate.gl = new Promise((r) => { letForge = r; });
await tick(s, 60000);
is("24: at 60 s the local look's lookup and the machine's read are both in flight", [forgeCalls("glab").length, readsOf().length], [2, 2]);
clock.now += 5000;
letRead(ok(says(wt(1, "b-review", { pushed: "bbb" }))));
await flush();
letForge();
await flush();
is("24: the lookup that began before the push answers with the pre-push mark", show(s.p, R(1)), "review !7 ok");
gl["Org/repo"].open.forEach((m) => { m.status = "running"; });
await tick(s, 2000);
is("24: the next tick asks the forge once more, and the badges follow that answer", [forgeCalls("glab").length, show(s.p, R(1)), show(s.p, "s1")], [3, "review !7 run", "review !3 run"]);
await tick(s, 2000);
is("24: ...and only that once", forgeCalls("glab").length, 3);

// --- a forge-only redraw waiting on the forge does not hold the machine's read back ------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
is("25: the machine answered with a running pipeline", show(s.p, R(1)), "review !7 run");
gl["Org/repo"].open[0].status = "success";
gate.gl = new Promise((r) => { release = r; });
await tick(s, 15000);
is("25: at 15 s a redraw alone starts and waits on the forge: the machine is not read", [forgeCalls("glab").length, readsOf().length, s.p.far.otherbox.drawing], [2, 1, true]);
reads.otherbox = says(wt(1, "b-gh", { url: GH }));
await tick(s, 15000);
is("25: at 30 s the machine is read although that redraw is still waiting", readsOf().length, 2);
is("25: ...and its rows are drawn from the new facts", show(s.p, R(1)), "review #9");
await tick(s, 2000);
is("25: while that redraw waits no second one starts for the same machine", forgeCalls("glab").length, 2);
release();
await flush();
is("25: the older redraw ending later leaves the newer rows as they are", [show(s.p, R(1)), Object.keys(s.p.far.otherbox.applied)], ["review #9", ["github.com/Org/other"]]);
is("25: ...and nothing is left in flight", [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, false]);

// --- a machine's read never waits for the forge lookup of the redraw before it ----------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
setSpaces([far(1)]);
reads.otherbox = () => new Promise((r) => { release = r; });
s = await boot();
let letForge26;
gate.gl = new Promise((r) => { letForge26 = r; });
clock.now += 18000;
release(ok(says(wt(1, "b-review"))));
await flush();
is("26: a read sent at 0 s answered at 18 s: its call is over although the redraw waits on the forge", [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, true]);
reads.otherbox = says(wt(1, "b-gh", { url: GH }));
await tick(s, 12000);
is("26: at 30 s, the redraw still waiting on the forge, the machine is read again", readsOf().length, 2);
is("26: ...and its rows are drawn from the new facts", show(s.p, R(1)), "review #9");
letForge26();
await flush();
is("26: the forge answering at last leaves the rows of the newest facts", [show(s.p, R(1)), Object.keys(s.p.far.otherbox.applied), s.p.far.otherbox.drawing], ["review #9", ["github.com/Org/other"], false]);

// --- a machine is not retired while its redraw is in flight ---------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
gate.gl = new Promise((r) => { release = r; });
s = await boot();
is("27: the machine answered and its redraw waits on the forge", [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, true]);
setSpaces([]);
await tick(s, 2000);
check("27: its spaces gone for a tick, its state is kept while the redraw is in flight", "otherbox" in s.p.far, Object.keys(s.p.far));
release();
await flush();
await tick(s, 2000);
check("27: ...and retired at the next tick once nothing of it is in flight", !("otherbox" in s.p.far), Object.keys(s.p.far));

// --- the order of a lookup and a ref move does not rest on the clock -------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "success" }, { iid: 7, branch: "b-review", status: "success" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1"), far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
is("28: the first look asks the forge once", forgeCalls("glab").length, 1);
reads.otherbox = () => new Promise((r) => { letRead = r; });
gate.gl = new Promise((r) => { letForge = r; });
sendCommand("refresh");
await flush();
is("28: the clock not moving, the local look's lookup and the machine's read are both in flight", [forgeCalls("glab").length, readsOf().length], [2, 2]);
letRead(ok(says(wt(1, "b-review", { pushed: "bbb" }))));
await flush();
letForge();
await flush();
is("28: the lookup that began before the push, in the same millisecond, answers with the pre-push mark", show(s.p, R(1)), "review !7 ok");
gl["Org/repo"].open.forEach((m) => { m.status = "running"; });
await tick(s);
is("28: the next tick asks the forge once more, and the badges follow that answer", [forgeCalls("glab").length, show(s.p, R(1)), show(s.p, "s1")], [3, "review !7 run", "review !3 run"]);
await tick(s);
is("28: ...and only that once", forgeCalls("glab").length, 3);

// --- two forge answers stored in one millisecond are two answers ------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "success" }, { iid: 7, branch: "b-review", status: "success" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1"), far(1)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "aaa" }));
s = await boot();
gl["Org/repo"].open.forEach((m) => { m.status = "failed"; });
setSpaces([here(1, "/work/l1"), far(1), far(2)]);
reads.otherbox = says(wt(1, "b-review", { pushed: "bbb" }), wt(2, "b-two"));
await tick(s);
is("29: the machine's read of a push asks again in the same millisecond: its badge is new, the local one is not yet",
  [forgeCalls("glab").length, show(s.p, R(1)), show(s.p, "s1")], [2, "review !7 fail", "review !3 ok"]);
await tick(s);
is("29: the local look that consumed the older answer redraws on the next tick, from the newer one, without asking", [forgeCalls("glab").length, show(s.p, "s1")], [2, "review !3 fail"]);
await tick(s);
is("29: ...and only that once", [forgeCalls("glab").length, readsOf().length], [2, 2]);

// --- one redraw of a machine's current facts at a time -----------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
gl["Org/repo"].open[0].status = "success";
gate.gl = new Promise((r) => { release = r; });
await tick(s, 15000);
const notified30 = s.cx.notified;
await tick(s, 2000);
await tick(s, 2000);
release();
await flush();
is("30: ticks while a redraw waits on the forge start no second one: it alone ended", [s.cx.notified - notified30, show(s.p, R(1))], [1, "review !7 ok"]);

// --- a redraw in flight does not change the badges of a machine that stopped answering ------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "b-review"));
s = await boot();
gl["Org/repo"].open[0].status = "success";
gate.gl = new Promise((r) => { release = r; });
await tick(s, 15000);
reads.otherbox = "reject";
await tick(s, 15000);
release();
await flush();
is("31: the machine's read rejected while a redraw waited on the forge: the forge answering leaves its badge as it was", show(s.p, R(1)), "review !7 run");
is("31: ...and the dropped redraw leaves the machine free", [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, false]);
reads.otherbox = says(wt(1, "b-gh", { url: GH }));
await tick(s, 30000);
is("31: when the machine answers again its badge follows the new facts", show(s.p, R(1)), "review #9");

// --- a space that changed branch is not a moved remote ref ----------------------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "a", status: "success" }] };
setSpaces([far(1)]);
reads.otherbox = says(wt(1, "a", { pushed: "aaa" }));
s = await boot();
is("32: the first look asks the forge once", forgeCalls("glab").length, 1);
reads.otherbox = says(wt(1, "b", { pushed: "bbb" }));
await tick(s, 30000);
is("32: the space switched to another pushed branch: the machine was read and the forge not asked again", [readsOf().length, forgeCalls("glab").length], [2, 1]);
await tick(s, 15000);
is("32: ...nor 15 s later: the repository is not hot", forgeCalls("glab").length, 1);
await tick(s, 15000);
is("32: ...it is asked 60 s after the first look", forgeCalls("glab").length, 2);
await tick(s, 15000);
is("32: ...and then not at 15 s", forgeCalls("glab").length, 2);

// --- a space whose terminal moves to another repository is not a moved remote ref ------------------------------------------------
reset();
gl["Org/repo"] = { open: [] };
gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-other", status: "success" }] };
setSpaces([far(1), far(2)]);
reads.otherbox = says(wt(1, "feature", { pushed: "aaa" }), wt(2, "b-other", { url: GH }));
s = await boot();
is("33: the first look asks each forge once", [forgeCalls("glab").length, forgeCalls("gh").length], [1, 2]);
reads.otherbox = says(wt(1, "feature", { pushed: "bbb", url: GH }), wt(2, "b-other", { url: GH }));
await tick(s, 30000);
is("33: the space moved to another repository on the same branch name: the machine was read and its forge not asked again", [readsOf().length, forgeCalls("gh").length], [2, 2]);
await tick(s, 15000);
is("33: ...nor 15 s later: that repository is not hot", forgeCalls("gh").length, 2);

// --- the local watch: a remote ref moving ------------------------------------------------------------------------------------------
reset();
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1")]);
s = await boot();
is("34: the first forge lookup fails: no answer is kept", [forgeCalls("glab").length, Object.keys(s.p.forge).length], [1, 0]);
fireWatch("/main/.git", ["/main/.git/refs/remotes/origin/f1"]);
await flush();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "success" }] };
await tick(s, 2000);
is("34: a remote ref that moved before any answer existed: the forge, recovered, is asked and the row is badged", [forgeCalls("glab").length, show(s.p, "s1")], [2, "review !3 ok"]);
const hotLocal = [];
let seen34 = 2;
for (let i = 0; i < 11; i++) {
  await tick(s, 15000);
  hotLocal.push(forgeCalls("glab").length - seen34);
  seen34 = forgeCalls("glab").length;
}
is("34: the repository is hot: asked every 15 s for two minutes, then every 60 s", hotLocal, [1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 1]);

reset();
gl["Org/repo"] = { open: [{ iid: 3, branch: "f1", status: "success" }] };
locals["/work/l1"] = { branch: "f1", url: GL };
setSpaces([here(1, "/work/l1")]);
s = await boot();
is("35: the first look asks the forge once", forgeCalls("glab").length, 1);
gate.gl = new Promise((r) => { letForge = r; });
sendCommand("refresh");
await flush();
is("35: the refresh puts a lookup in flight", forgeCalls("glab").length, 2);
fireWatch("/main/.git", ["/main/.git/refs/remotes/origin/f1"]);
await flush();
letForge();
await flush();
gl["Org/repo"].open[0].status = "running";
await tick(s, 2000);
is("35: a remote ref moved during the lookup, which answered with the older data: the next tick asks once more and the badge follows", [forgeCalls("glab").length, show(s.p, "s1")], [3, "review !3 run"]);
await tick(s, 2000);
is("35: ...and only that once", forgeCalls("glab").length, 3);

// --- a terminal that moves to another clone of the repository is not a moved remote ref -----------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "feature", status: "success" }] };
setSpaces([far(1, "/checkout", [{ id: "otherbox/t1" }])]);
setPanes([{ tab: "otherbox/t1", cwd: "/clone-one" }]);
reads.otherbox = says(wt(1, "feature", { pushed: "aaa", top: "/clone-one" }));
s = await boot();
is("36: the first look asks the forge once", forgeCalls("glab").length, 1);
setPanes([{ tab: "otherbox/t1", cwd: "/clone-two" }]);
reads.otherbox = says(wt(1, "feature", { pushed: "bbb", top: "/clone-two" }));
await tick(s, 2000);
is("36: the terminal moved to another clone on the same branch: the machine was read and the forge not asked again", [readsOf().length, forgeCalls("glab").length], [2, 1]);
await tick(s, 15000);
is("36: ...nor 15 s later: the repository is not hot", forgeCalls("glab").length, 1);

// --- a push seen from another folder of the same worktree is a moved remote ref ------------------------------------------------------
reset();
gl["Org/repo"] = { open: [{ iid: 7, branch: "feature", status: "success" }] };
setSpaces([far(1, "/checkout", [{ id: "otherbox/t1" }])]);
setPanes([{ tab: "otherbox/t1", cwd: "/checkout" }]);
reads.otherbox = says(wt(1, "feature", { pushed: "aaa" }));
s = await boot();
is("37: the first look asks the forge once", forgeCalls("glab").length, 1);
setPanes([{ tab: "otherbox/t1", cwd: "/checkout/src" }]);
reads.otherbox = says(wt(1, "feature", { pushed: "bbb" }));
await tick(s, 2000);
is("37: pushed and cd src in one worktree: the machine was read and the forge asked again although its answer was fresh", [readsOf().length, forgeCalls("glab").length], [2, 2]);
await tick(s, 15000);
is("37: ...and the repository is hot: it is asked again 15 s later", forgeCalls("glab").length, 3);

// --- a worktree git did not name is no identity: never a moved remote ref ----------------------------------------------------------
for (const [before, after] of [["", ""], ["/checkout", ""], ["", "/checkout"]]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "feature", status: "success" }] };
  setSpaces([far(1)]);
  reads.otherbox = says(wt(1, "feature", { pushed: "aaa", top: before }));
  s = await boot();
  reads.otherbox = says(wt(1, "feature", { pushed: "bbb", top: after }));
  await tick(s, 30000);
  is(`38: top ${JSON.stringify(before)} then ${JSON.stringify(after)}: the machine was read and the forge not asked again`, [readsOf().length, forgeCalls("glab").length], [2, 1]);
  await tick(s, 15000);
  is(`38: (top ${JSON.stringify(before)} then ${JSON.stringify(after)}) ...nor 15 s later: the repository is not hot`, forgeCalls("glab").length, 1);
}

// --- the old six- and seven-field wt lines give no fact ------------------------------------------------------------------------------
for (const old of [[1, "wt", 0, "aaa", "feature", GL], [1, "wt", 0, "aaa", "feature", GL, "/checkout"]]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "feature", status: "success" }] };
  setSpaces([far(1)]);
  reads.otherbox = says(old.join(T));
  s = await boot();
  is(`39: a ${old.length}-field wt line gives no badge and asks no forge`, [show(s.p, R(1)), forgeCalls("glab").length], ["none", 0]);
}

// --- a due forge refresh does not wait for a machine's read that is still out, but publishes nothing before it ends ------------------------
for (const [what, answer, mark] of [["from the same facts", wt(1, "b-review"), "review !7 ok"], ["from new facts", wt(1, "b-gh", { url: GH }), "review #9"]]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
  gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
  setSpaces([far(1)]);
  reads.otherbox = says(wt(1, "b-review"));
  s = await boot();
  await tick(s, 15000);
  is("40: at 15 s the pipeline is still running and the forge is asked again", [forgeCalls("glab").length, show(s.p, R(1))], [2, "review !7 run"]);
  gl["Org/repo"].open[0].status = "success";
  reads.otherbox = () => new Promise((r) => { release = r; });
  await tick(s, 15000);
  is("40: at 30 s the machine is read: the read is out", [readsOf().length, s.p.far.otherbox.busy], [2, true]);
  await tick(s, 2000);
  is("40: at the next tick, the read still out, the forge due since 30 s is asked", [readsOf().length, forgeCalls("glab").length], [2, 3]);
  is("40: ...but the mark shown is still the one the read was sent with", show(s.p, R(1)), "review !7 run");
  const asked = calls.length, drawn = s.cx.notified;
  await tick(s, 2000);
  await tick(s, 2000);
  is("40: ticks while the read is out start nothing more, ask nothing more and redraw nothing", [calls.length, s.cx.notified, s.p.far.otherbox.drawing], [asked, drawn, false]);
  release(ok(says(answer)));
  await flush();
  is(`40: the read answering (${what}) draws from its facts and the forge answer already fetched`, [show(s.p, R(1)), forgeCalls("glab").length], [mark, 3]);
  is("40: ...and nothing is left in flight", [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, false]);
}

// --- a read that fails while the forge was asked: its badges stay exactly as they were when it was sent ---------------------------------
for (const mode of ["answered", "held", "in flight before the read"]) {
  reset();
  gl["Org/repo"] = { open: [{ iid: 7, branch: "b-review", status: "running" }] };
  gh["github.com/Org/other"] = { open: [{ number: 9, branch: "b-gh" }] };
  setSpaces([far(1)]);
  reads.otherbox = says(wt(1, "b-review"));
  s = await boot();
  let fail;
  const early = mode === "in flight before the read";
  gl["Org/repo"].open[0].status = "success";
  if (early) { gate.gl = new Promise((r) => { release = r; }); await tick(s, 15000); } else { gl["Org/repo"].open[0].status = "running"; await tick(s, 15000); gl["Org/repo"].open[0].status = "success"; }
  reads.otherbox = () => new Promise((r, j) => { fail = j; });
  if (mode === "held") gate.gl = new Promise((r) => { release = r; });
  await tick(s, 15000);
  await tick(s, 2000);
  is(`41: (${mode}) the read is out and the forge asked`, [readsOf().length, forgeCalls("glab").length, show(s.p, R(1))], [2, early ? 2 : 3, "review !7 run"]);
  if (early) { release(); await flush(); is("41: (in flight before the read) the redraw ending while the read is out publishes nothing", show(s.p, R(1)), "review !7 run"); }
  fail(new Error("unreachable"));
  await flush();
  if (mode === "held") { release(); await flush(); }
  is(`41: (${mode}) the read failing leaves the badge as it was`, show(s.p, R(1)), "review !7 run");
  is(`41: (${mode}) ...and the machine free, not redrawn on later ticks`, [s.p.far.otherbox.busy, s.p.far.otherbox.drawing], [false, false]);
  const quiet = calls.length;
  await tick(s, 2000);
  is(`41: (${mode}) ...and asks nothing while it is frozen`, calls.length, quiet);
  reads.otherbox = says(wt(1, "b-gh", { url: GH }));
  await tick(s, 30000);
  is(`41: (${mode}) when the machine answers again its badge follows the new facts`, show(s.p, R(1)), "review #9");
}

// --- a squash merge whose source branch a fetch pruned ---------------------------------------------------------------------------------
// GitLab squashes the MR and deletes its source branch; a pruning fetch then drops origin/<branch>, so the count runs against
// the default branch, which never holds the branch's own commits. The MR's last commit tells landed work from new work.
const pruned = (branch, o = {}) => ({ branch, url: GL, pushed: false, ahead: 23, head: "c9", ...o });
reset();
gl["Org/repo"] = { open: [{ iid: 4, branch: "l-open" }],
  merged: [{ iid: 9, branch: "l-squashed", head: "c9" }, { iid: 8, branch: "l-new", head: "c9" }, { iid: 7, branch: "l-dirty", head: "c9" },
    { iid: 6, branch: "l-kept", head: "c9" }, { iid: 5, branch: "l-ahead", head: "c9" }, { iid: 3, branch: "l-broken", head: "c9" }] };
gh["github.com/Org/other"] = { open: [], merged: [{ number: 12, branch: "h-merge", head: "d12" }, { number: 13, branch: "h-squash", head: "d13" }, { number: 14, branch: "h-unknown" }] };
locals["/w/1"] = pruned("l-squashed");
locals["/w/2"] = pruned("l-new", { ahead: 24, head: "c10" });
locals["/w/3"] = pruned("l-dirty", { dirty: true });
locals["/w/4"] = pruned("l-open", { ahead: 3, head: "c4" });
locals["/w/5"] = { branch: "h-merge", url: GH, head: "d12" };
locals["/w/6"] = pruned("h-merge", { url: GH, ahead: 0, head: "d12" });
locals["/w/7"] = pruned("h-squash", { url: GH, head: "d13" });
locals["/w/8"] = { branch: "l-kept", url: GL, ahead: 23, head: "c9" };
locals["/w/9"] = pruned("h-unknown", { url: GH, head: "" });
locals["/w/10"] = { branch: "l-ahead", url: GL, ahead: 23, unpushed: 1, head: "c9" };
locals["/w/11"] = pruned("l-broken", { statusFails: true });
reads.otherbox = says(wt(1, "l-squashed", { work: true, pushed: "-", tip: "c9" }), wt(2, "l-new", { work: true, pushed: "-", tip: "c10" }),
  wt(3, "l-dirty", { work: true, pushed: "-" }), wt(4, "l-open", { work: true, pushed: "-", tip: "c4" }), wt(5, "h-merge", { url: GH }),
  wt(6, "h-merge", { url: GH, pushed: "-" }), wt(7, "h-squash", { url: GH, work: true, pushed: "-", tip: "d13" }),
  wt(8, "l-kept", { pushed: "c9" }), wt(9, "h-unknown", { url: GH, work: true, pushed: "-" }),
  wt(10, "l-ahead", { work: true, pushed: "c9" }), wt(11, "l-broken", { work: true, pushed: "-" }));
setSpaces([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11].flatMap((n) => [here(n, `/w/${n}`), far(n)]));
s = await boot();
for (const [where, id] of [["here", (n) => `s${n}`], ["on another machine", R]]) {
  is(`42: (${where}) a squash-merged MR, its branch pruned, a clean checkout at its last commit gives merged with its ref`, show(s.p, id(1)), "merged !9");
  is(`42: (${where}) ...one commit after that commit gives no badge`, [show(s.p, id(2)), badges(s.p, id(2))], ["active", 0]);
  is(`42: (${where}) ...an uncommitted change at that commit gives no badge`, [show(s.p, id(3)), badges(s.p, id(3))], ["active", 0]);
  is(`42: (${where}) an open MR on a pruned branch still gives review`, show(s.p, id(4)), "review !4");
  is(`42: (${where}) a GitHub merge-commit PR, its branch kept or pruned, gives merged as before`, [show(s.p, id(5)), show(s.p, id(6))], ["merged #12", "merged #12"]);
  is(`42: (${where}) a squash-merged GitHub PR, its branch pruned, gives merged`, show(s.p, id(7)), "merged #13");
  is(`42: (${where}) a merged MR whose branch origin still has gives merged as before`, show(s.p, id(8)), "merged !6");
  is(`42: (${where}) a pruned branch whose HEAD and whose PR's last commit are both unknown (empty) gives no badge`, show(s.p, id(9)), "active");
  is(`42: (${where}) a clean checkout at the merged MR's last commit but ahead of origin's kept branch gives no badge`, [show(s.p, id(10)), badges(s.p, id(10))], ["active", 0]);
  is(`42: (${where}) ...a pruned branch at that commit whose git status fails gives no badge`, [show(s.p, id(11)), badges(s.p, id(11))], ["active", 0]);
}
