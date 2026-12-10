// Where each worktree space sits between "I'm working on this" and "this is merged":
// active, draft, review or merged, with the pipeline result beside an open MR or PR.
// Only linked worktrees get a badge: a main checkout is nearly always dirty and would
// read permanently active.
// A space whose checkout folder no longer exists (wt-rm ran in a terminal, or somebody
// deleted it) shows "gone" instead, whatever it is: a click closes the space through the
// app's own close, which asks first. Nothing closes by itself.
//
// Source of truth: ~/.config/herdr-app/patches/phases.js. bin/respaces copies it into the
// michael-spaces clone of Herdr's `spaces` mod; edit it here: respaces-guard rebuilds the clones
// within a minute, so no manual run is needed. How the rows are drawn from this data (labels,
// folding, the tail) is rows.js.
//
// When it looks:
//   - at once when a repository's .git changes (a commit, a checkout, a push, a fetch);
//   - the forge again right after a remote ref moves, and every 15 s while a pipeline runs
//     or for two minutes after a push, otherwise every 60 s;
//   - local state at least every 60 s, for edits that touch nothing under .git;
//   - a space on another machine: that machine is read by one program run there every 30 s, at
//     once when its spaces change, and again from what it last said when a forge answer its
//     badges came from falls due or is replaced; glab and gh run here, never there. A machine
//     that does not answer keeps its last badges, and "gone" only ever comes from its own answer.
// None of it while the window is hidden: what fell due then is looked at on the first tick
// after it shows again.
// The local look works on six spaces at a time. A space whose look fails (a git call that times
// out, a checkout git cannot locate) keeps the badge it had; one that has nothing to show (the
// main checkout, a detached HEAD) loses it.

import { div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { spaces, panes, run, exec, home, appHome, notify, nextCommand, watchFolder, window } from "herdr";

const TICK = 2000; // how often it checks whether anything is due; runs nothing unless it is
const LOCAL = 60000; // local git state is read at least this often
const FORGE = 60000; // a forge answer stands this long
const HOT = 15000; // ...or this long while a pipeline runs or just after a push
const AFTER_PUSH = 120000; // how long a moved remote ref keeps its repository hot
const CALL = 20000; // one git, glab or gh call
const DEFAULT = 600000; // a repository's default branch is read again after this long
const REMOTE = 30000; // another machine is read at least this often
const AT_ONCE = 6; // spaces looked at together by the local look (two git runs each, then more): the spaces mod's own limit
const FAILED = Symbol("failed"); // what a row's look answers when it did not work out: the space keeps its badge

const GH_FAIL = ["FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE"];
const GH_PEND = ["QUEUED", "IN_PROGRESS", "PENDING", "EXPECTED", "REQUESTED", "WAITING"];
const GH_GOOD = ["SUCCESS", "SKIPPED", "NEUTRAL"];
const GL_RUN = ["running", "pending", "created", "preparing", "waiting_for_resource", "scheduled"];

// One call per repository: open MRs with draft and their pipelines, and merged MRs with their
// last commit (see settle), newest first. An open MR's mark is its `headPipeline`'s, the newest
// commit's; when that commit has none of its own, the newest pipeline's: the highest id (an iid
// counts per project, and a fork MR's pipelines run in the fork). In a list of MRs GitLab returns
// each MR's pipelines in no fixed order, so `first: 1` can be an old one and a short page can leave
// the newest out; 500 is this field's most. The whole query scored 87 of gitlab.com's 250 before
// diffHeadSha, one plain field, joined it.
const GL_QUERY = `query($p: ID!) { project(fullPath: $p) {
  open: mergeRequests(state: opened, first: 100) { nodes { iid sourceBranch draft
    headPipeline { status } pipelines(first: 500) { nodes { id status } } } }
  merged: mergeRequests(state: merged, first: 100) { nodes { iid sourceBranch diffHeadSha } } } }`;

// What one call reads on another machine: arguments are pairs, <space folder> <git folder>,
// and each prints at most one line, then "end". No field can hold a tab or a newline: a URL or a
// worktree folder (the checkout's identity) that does is printed empty. The tip is HEAD's commit when
// origin has no such branch, git status ran and found nothing, and the only work is commits beyond the
// default branch (see settle), else "-".
// A scheme URL is printed without its userinfo (https://user:token@host/... never leaves the machine).
export const FACTS = `n=0
while [ $# -ge 2 ]; do
  n=$((n + 1)); made=$1; at=$2; shift 2
  if [ -n "$made" ] && "$HOME/.config/herdr-app/bin/folder-gone" "$made" 2>/dev/null; then printf '%s\\tgone\\n' "$n"; continue; fi
  [ -n "$at" ] && cd "$at" 2>/dev/null || continue
  top=$(git rev-parse --path-format=absolute --show-toplevel 2>/dev/null) || continue
  dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || continue
  [ "$dir" = "$top/.git" ] && continue
  case $top in "$HOME/.herdr/worktrees/"*) printf '%s\\tnot wt\\n' "$n"; continue ;; esac
  branch=$(git symbolic-ref --short -q HEAD) || continue
  raw=$(git remote get-url origin 2>/dev/null; echo .)
  url=; [ "$(printf '%s\\n' "$raw" | wc -l)" -eq 2 ] && url=$(printf '%s\\n' "$raw" | sed -n 1p)
  case $url in *"$(printf '\\t')"*) url= ;; esac
  url=$(printf '%s\\n' "$url" | sed 's|^\\([A-Za-z][A-Za-z0-9+.-]*://\\)[^/]*@|\\1|')
  tp=$top; [ "$(printf '%s\\n' "$top" | wc -l)" -eq 1 ] || tp=
  case $tp in *"$(printf '\\t')"*) tp= ;; esac
  pushed=$(git rev-parse --verify --quiet "origin/$branch")
  work=0 tip=- known=
  st=$(git --no-optional-locks status --porcelain 2>/dev/null) && known=1
  if [ -n "$st" ]; then work=1
  else
    from=$(git symbolic-ref --short -q refs/remotes/origin/HEAD) || from=origin/main
    [ -n "$pushed" ] && from=origin/$branch
    if [ "$(git rev-list --count "$from..HEAD" 2>/dev/null || echo 0)" -gt 0 ]; then
      work=1
      [ -n "$pushed" ] || [ -z "$known" ] || tip=$(git rev-parse --verify --quiet HEAD) || tip=-
    fi
  fi
  [ -n "$pushed" ] || pushed=-
  printf '%s\\twt\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' "$n" "$work" "$pushed" "$branch" "$url" "$tp" "$tip"
done
echo end`;

const out = (r) => (r.code === 0 ? r.stdout.replace(/\n$/, "") : null);
const json = (r) => {
  if (r.code !== 0) return null;
  try { return JSON.parse(r.stdout); } catch { return null; }
};

// "git@host:group/repo.git" or "https://host/group/repo(.git)" -> { host, slug, forge }.
// Only GitHub and GitLab have badges; another host (Azure DevOps) is never asked.
function remote(url) {
  const m = /^(?:[a-z+]+:\/\/)?(?:[^@/]+@)?([^:/]+)[:/](.+?)(?:\.git)?\/?$/.exec(url ?? "");
  if (!m) return null;
  const forge = m[1] === "github.com" ? "github" : /gitlab/.test(m[1]) ? "gitlab" : null;
  return forge ? { host: m[1], slug: m[2], forge, key: `${m[1]}/${m[2]}` } : null;
}

// A CheckRun's state is its conclusion once COMPLETED and its status before; a
// StatusContext's is its state. Fail beats pending, pending beats success.
function ghCi(rollup) {
  if (!Array.isArray(rollup) || !rollup.length) return "";
  const states = rollup.map((c) => (c?.state ?? (c?.status === "COMPLETED" ? c?.conclusion : c?.status)) ?? "");
  if (states.some((s) => GH_FAIL.includes(s))) return "fail";
  if (states.some((s) => GH_PEND.includes(s))) return "run";
  return states.every((s) => GH_GOOD.includes(s)) ? "ok" : "";
}

function glCi(mr) {
  const id = (p) => Number(String(p.id).split("/").pop()); // gid://gitlab/Ci::Pipeline/<n>
  const newest = (mr.pipelines?.nodes ?? []).reduce((a, p) => (p && (!a || id(p) > id(a)) ? p : a), null);
  const s = String((mr.headPipeline ?? newest)?.status ?? "").toLowerCase();
  return s === "success" ? "ok" : s === "failed" ? "fail" : GL_RUN.includes(s) ? "run" : "";
}

// Where a space's git state is read: its first terminal's live folder, else the folder it was made at.
const cwdOf = (s, ps) => {
  const tabs = new Set((s.tabs ?? []).map((t) => t.id));
  return ps.find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder;
};

// How a badge reads, on a row and in a folded repository's summary of the rows it hides.
// The colour says whether you have to act: red needs you (CI failed; "not wt", made outside
// wt), blue waits on others (review), yellow is in progress (CI running), green is passed;
// draft and merged are quiet. No other badge uses red, blue or yellow.
export const tones = (t) => ({ draft: t.muted, review: t.ansi4, merged: t.dim, "not wt": t.blocked });
export const marks = (t) => ({ ok: ["✓", t.ansi2], fail: ["✕", t.ansi1], run: ["◐", t.ansi3] });

export class Phases {
  // `cx`: the view's, for its timer; every later callback gets its own.
  constructor(cx) {
    this.by = {}; // space id -> { phase, ref, ci }
    this.forge = {}; // "host/slug" -> { at, n, mrs, running }: `n` is the answer's serial
    this.moved = {}; // "host/slug" -> { at, n }: when its remote ref was last seen to move, and that move's serial (kept apart: the move outlives, and may come before, an answer)
    this.n = 0; // serials of moves and stored forge answers: events are ordered by it, never by the clock
    this.asking = {}; // "host/slug" -> the lookup in flight
    this.watching = new Set(); // git common dirs with a watch
    this.forgeOf = {}; // git common dir -> "host/slug"
    this.warned = new Set(); // spaces already reported as made outside wt
    this.dirty = false;
    this.seen = "";
    this.far = Object.create(null); // machine -> { at, busy, drawing, gen, ok, facts, applied, keys, seen, forced, ids }: its last read and the rows drawn from it (`busy`: its call is out; `drawing`: a redraw from its current facts is in flight; `gen`: counts the facts)
    this.applied = {}; // "host/slug" -> the serial of the forge answer the local rows were worked out from
    this.at = 0;
    this.defaults = {}; // git common dir -> { at, branch }: origin's default branch, null when unknown
    cx.timer.every(TICK, (cx) => this.tick(cx));
    this.tick(cx);
    // "michael-spaces.refresh" in keys.json: look everything up now, whatever the TTL. For
    // right after merging in the browser.
    cx.spawn(async (cx) => {
      for (;;) {
        if ((await nextCommand()) !== "refresh") continue;
        this.forced = true;
        for (const m of Object.values(this.far)) m.forced = true;
        this.tick(cx);
      }
    });
  }

  places() {
    const ps = panes();
    return spaces().filter((s) => !s.machine).map((s) => ({ id: s.id, name: s.name, folder: s.folder, cwd: cwdOf(s, ps), branch: s.branch })).filter((p) => p.cwd);
  }

  ttl(key, f, now) {
    return f.running || now < (this.moved?.[key]?.at ?? 0) + AFTER_PUSH ? HOT : FORGE;
  }

  serial() {
    return (this.n = (this.n ?? 0) + 1);
  }

  // A remote ref moved: the cached answer is due, and a lookup already in flight is too once it ends (see lookup).
  moves(key, at) {
    (this.moved ??= {})[key] = { at, n: this.serial() };
    const f = this.forge[key];
    if (f) f.at = 0;
  }

  // Whether a forge answer that badges were worked out from (`applied`: key -> its serial) has
  // fallen due or been replaced since. A key with no answer at all is not due here: only a row's own lookup asks for it.
  stale(applied, now) {
    return Object.entries(applied).some(([key, n]) => {
      const f = this.forge[key];
      return f && (f.n !== n || now - f.at >= this.ttl(key, f, now));
    });
  }

  tick(cx) {
    // The app keeps timers running while the window is hidden; null is no window (`herdr-app check`).
    if (window()?.visible === false) return;
    this.lookHere(cx);
    this.lookThere(cx);
  }

  lookHere(cx) {
    if (this.busy) return;
    const now = Date.now();
    const places = this.places();
    const seen = JSON.stringify(places);
    const forgeDue = this.stale(this.applied ?? {}, now);
    if (!this.forced && !this.dirty && !forgeDue && seen === this.seen && now - this.at < LOCAL) return;
    const forced = this.forced;
    this.forced = false;
    // Cleared before the look, so a change during it is looked at again.
    this.dirty = false;
    if (forced) for (const f of Object.values(this.forge)) f.at = 0;
    this.busy = true;
    this.seen = seen;
    cx.spawn(async (cx) => {
      try {
        this.used = { dirs: new Set(), keys: new Set(), took: {} };
        const rows = [];
        let next = 0;
        await Promise.all(Array.from({ length: Math.min(AT_ONCE, places.length) }, async () => {
          while (next < places.length) { const i = next++; rows[i] = await this.look(places[i], cx); }
        }));
        // The rows of spaces on other machines are theirs: carried over as they are now.
        const far = Object.values(this.far ?? {});
        const theirs = new Set(far.flatMap((m) => m.ids));
        const mine = places.map((p, i) => (rows[i] === FAILED ? this.by[p.id] : rows[i])).filter(Boolean);
        this.by = { ...Object.fromEntries(Object.entries(this.by).filter(([id]) => theirs.has(id))), ...Object.fromEntries(mine.map((r) => [r.id, r])) };
        this.applied = this.used.took;
        // Repositories no space shows any more: no watch, no forge lookups. A machine's last answer still uses its own.
        for (const dir of this.watching) if (!this.used.dirs.has(dir)) this.watching.delete(dir);
        for (const key of Object.keys(this.forge)) if (!this.used.keys.has(key) && !far.some((m) => key in m.applied || m.keys.has(key))) { delete this.forge[key]; delete this.moved?.[key]; }
        if (forced) notify({ title: "Phases refreshed", timeout: 1500 });
      } finally {
        this.at = Date.now();
        this.busy = false;
        cx.notify();
      }
    });
  }

  // One step per other machine with spaces: read it when due, or work its rows out again from what
  // it last said when a forge answer they came from has moved. Each machine has its own `busy`, for its
  // call only, so a read never waits for the forge, nor a due forge refresh for a read. A redraw, after a read or alone, is `drawing`; one
  // that a newer answer of the machine has outdated draws nothing (`gen`).
  lookThere(cx) {
    this.far ??= Object.create(null);
    const now = Date.now();
    const ps = panes();
    const by = Object.create(null); // machine names are keys: none may hit an Object member
    for (const s of spaces()) {
      const at = s.machine && cwdOf(s, ps);
      if (at) (by[s.machine] ??= []).push({ id: s.id, made: s.folder ?? "", at });
    }
    // A machine being read keeps its state, or its spaces coming back would start a second read.
    // Its rows go with its state: nothing else would clear them if the machine comes back answering less.
    for (const m of Object.keys(this.far)) if (!by[m] && !this.far[m].busy && !this.far[m].drawing) { for (const id of this.far[m].ids) delete this.by[id]; delete this.far[m]; }
    for (const [m, items] of Object.entries(by)) {
      const st = (this.far[m] ??= { at: 0, busy: false, drawing: false, gen: 0, ok: false, facts: {}, applied: {}, keys: new Set(), seen: null, forced: false, ids: [] });
      const seen = JSON.stringify(items);
      const read = !st.busy && (st.forced || seen !== st.seen || now - st.at >= REMOTE);
      // A read in flight does not hold back a due forge refresh: what the last settled read said (`ok`) is drawn again.
      if (!read && !(st.ok && !st.drawing && this.stale(st.applied, now))) continue;
      // The 30 s count from when the read was sent, however long the call then takes.
      if (read) { st.busy = true; st.seen = seen; st.forced = false; st.at = now; } else st.drawing = true;
      cx.spawn(async (cx) => {
        try {
          if (!read || (await this.read(m, st, items).finally(() => { st.busy = false; }))) await this.redraw(m, st);
        } finally { cx.notify(); }
      });
    }
  }

  // One program run on the machine for all its spaces. It answered when it exits 0 and ends on
  // "end"; anything else changes nothing, and never says "gone".
  async read(m, st, items) {
    const r = await exec("/bin/sh", ["-c", FACTS, "sh", ...items.flatMap((i) => [i.made, i.at])], { on: m, timeout: CALL }).catch(() => null);
    const arrived = Date.now();
    const lines = r?.code === 0 ? r.stdout.replace(/\n$/, "").split("\n") : [];
    st.ok = lines.pop() === "end";
    if (!st.ok) return false;
    const facts = {};
    for (const line of lines) {
      const f = line.split("\t");
      const i = items[Number(f[0]) - 1];
      if (!i) continue;
      if (f.length === 2 && (f[1] === "gone" || f[1] === "not wt")) facts[i.id] = f[1];
      else if (f.length === 8 && f[1] === "wt") {
        facts[i.id] = { work: f[2] === "1", pushed: f[3], branch: f[4], url: f[5], top: f[6], tip: f[7] === "-" ? "" : f[7] };
        // A moved remote ref, a first push too, as watch() sees it for a local repository. A space new to this read has no
        // before, and another worktree (git's `top`; empty when unknown), branch or repository is a checkout, not a push.
        const before = st.facts[i.id];
        const key = remote(f[5])?.key;
        if (key && f[6] && before?.pushed !== undefined && before.top === f[6] && before.branch === f[4] && remote(before.url)?.key === key && before.pushed !== f[3]) this.moves(key, arrived);
      }
    }
    st.facts = facts;
    st.gen++; // a redraw still waiting on the forge was drawn from the facts before these
    // Kept so the local look does not prune an answer this machine's redraw has used but not yet published in `applied`.
    st.keys = new Set(Object.values(facts).map((f) => remote(f.url)?.key).filter(Boolean));
    return true;
  }

  // The machine's rows from its facts; the forge is asked from here, from the home folder.
  async redraw(m, st) {
    const gen = st.gen;
    st.drawing = true;
    try {
      const took = {};
      const rows = await Promise.all(spaces().filter((s) => s.machine === m && st.facts[s.id]).map(async (s) => {
        const f = st.facts[s.id];
        if (f === "gone") return { id: s.id, phase: "gone", ref: "", ci: "" };
        if (f === "not wt") return this.outside(s);
        const where = remote(f.url);
        return this.settle(s.id, where ? (await this.mrs(where, home(), took))[f.branch] : null, f.work, f.tip);
      }).map((row) => row.catch(() => null)));
      if (gen !== st.gen || !st.ok) return; // outdated, or the machine stopped answering meanwhile: its badges stay
      st.applied = took; // also unpublished, so the next tick does not take the same answer for news
      if (st.busy) return; // a read is out: its answer draws, its failure leaves the badges as they were
      for (const id of st.ids) delete this.by[id];
      st.ids = rows.filter(Boolean).map((r) => r.id);
      for (const r of rows) if (r) this.by[r.id] = r;
    } finally {
      if (gen === st.gen) st.drawing = false; // an outdated redraw leaves the flag to the one that outdated it
    }
  }

  // A space's row: the row, null when there is nothing to show (its badge goes), or FAILED when the
  // look did not work out (its badge stays).
  async look(p, cx) {
    try {
      return (await this.vanished(p.folder)) ? { id: p.id, phase: "gone", ref: "", ci: "" } : await this.row(p, cx);
    } catch {
      return FAILED;
    }
  }

  // The folder the space was made at is positively gone (bin/folder-gone: ENOENT). A folder
  // that cannot be checked (no permission, an unmounted volume), or a check that cannot run,
  // says nothing: never "gone".
  async vanished(folder) {
    if (!folder) return false;
    try { return (await exec(`${appHome()}/bin/folder-gone`, [folder], { timeout: CALL })).code === 0; } catch { return false; }
  }

  // Origin's default branch (refs/remotes/origin/HEAD), read from refs only, at most once per
  // repository per DEFAULT however many of its spaces ask. A failed read keeps what was known.
  async defaultOf(dir, git) {
    const known = this.defaults[dir];
    const now = Date.now();
    if (known && now - known.at < DEFAULT) return;
    this.defaults[dir] = { at: now, branch: known?.branch ?? null };
    const b = out(await git("symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD"));
    if (b) this.defaults[dir].branch = b.replace(/^origin\//, "");
  }

  // One watch per repository (every worktree's refs and HEAD live under the common dir).
  watch(dir, cx) {
    if (this.watching.has(dir)) return;
    this.watching.add(dir);
    cx.spawn(async () => {
      try {
        while (this.watching.has(dir)) {
          const paths = await watchFolder(dir);
          if (!this.watching.has(dir)) return;
          // A remote ref moving is a push or a fetch: the forge has news too, soon.
          if (paths.some((p) => p === dir || p.includes("/refs/remotes/") || p.endsWith("/packed-refs"))) {
            if (this.forgeOf[dir]) this.moves(this.forgeOf[dir], Date.now());
          }
          // Objects and reflogs move on their own (gc, fetch); refs, HEAD and the index
          // are what a row reads.
          if (paths.some((p) => !p.includes("/objects/") && !p.includes("/logs/"))) this.dirty = true;
        }
      } catch {
        this.watching.delete(dir);
      }
    });
  }

  async row(p, cx) {
    const git = (...args) => exec("git", args, { cwd: p.cwd, timeout: CALL });
    // Both settle before the row goes on or fails, so a row frees its slot only once its git runs are done.
    const both = await Promise.allSettled([
      git("rev-parse", "--path-format=absolute", "--show-toplevel"),
      git("rev-parse", "--path-format=absolute", "--git-common-dir"),
    ]);
    const [top, common] = both.map((r) => { if (r.status === "rejected") throw r.reason; return r.value; });
    if (top.code !== 0 || common.code !== 0) return FAILED;
    const dir = out(common);
    await this.defaultOf(dir, git);
    if (dir === `${out(top)}/.git`) return null;
    this.used.dirs.add(dir);
    this.watch(dir, cx);
    // The app's own New worktree puts checkouts here, past everything wt does (the sibling
    // folder, .worktreehook, .worktreeinclude, the lock), and nothing can redirect it.
    if (out(top).startsWith(`${home()}/.herdr/worktrees/`)) return this.outside(p);
    const branch = out(await git("symbolic-ref", "--short", "-q", "HEAD"));
    if (!branch) return null;

    const where = remote(out(await git("remote", "get-url", "origin")));
    if (where) { this.forgeOf[dir] = where.key; this.used.keys.add(where.key); }
    const mr = where ? (await this.mrs(where, p.cwd, this.used.took))[branch] : null;
    let work = false;
    let tip = "";
    if (mr?.state !== "open") {
      // --no-optional-locks: a status that refreshed the index would wake the watch above.
      const status = await git("--no-optional-locks", "status", "--porcelain");
      work = Boolean(out(status));
      if (!work) {
        const base = out(await git("symbolic-ref", "--short", "refs/remotes/origin/HEAD")) || "origin/main";
        const pushed = (await git("rev-parse", "--verify", "--quiet", `origin/${branch}`)).code === 0;
        work = Number(out(await git("rev-list", "--count", `${pushed ? `origin/${branch}` : base}..HEAD`)) ?? 0) > 0;
        // A status that failed (an unreadable index) says nothing about edits: no tip from it.
        if (work && !pushed && status.code === 0 && mr?.state === "merged") tip = out(await git("rev-parse", "--verify", "--quiet", "HEAD")) ?? "";
      }
    }
    return this.settle(p.id, mr, work, tip);
  }

  // What a row says from its MR and whether the checkout has local work; shared with the rows of
  // other machines. An open MR outranks everything git can see locally: somebody else is waiting
  // on it. Local work outranks a merged MR: once landed, new work in that worktree is new work.
  // Only a merged MR is evidence that something landed: a new worktree is contained in the base
  // too, and a squash merge is never an ancestor. When origin no longer has the branch (the merge
  // deleted it, a fetch pruned it), work is counted against the default branch, which never holds
  // a squash-merged branch's own commits: `tip`, HEAD's commit in a clean checkout, then tells
  // landed work from new work. A checkout whose HEAD is the merged MR's last commit has none.
  settle(id, mr, work, tip = "") {
    const row = { id, phase: "active", ref: "", ci: "" };
    if (mr?.state === "open") return { ...row, phase: mr.draft ? "draft" : "review", ref: mr.ref, ci: mr.ci };
    const landed = mr?.state === "merged" && (!work || (Boolean(tip) && tip === mr.head));
    return landed ? { ...row, phase: "merged", ref: mr.ref } : row;
  }

  // A checkout the app's own New worktree made: reported once per space.
  outside(p) {
    if (!this.warned.has(p.id)) {
      this.warned.add(p.id);
      notify({ title: "Worktree made outside wt", body: `${p.name} was created by the app's New worktree, not by wt.`, level: "warning" });
    }
    return { id: p.id, phase: "not wt", ref: "", ci: "" };
  }

  // The repo's open and merged MRs or PRs by branch, once per repository however many of
  // its worktrees ask at the same time. `took` collects, per repository, the serial of the oldest
  // answer that its caller's rows were worked out from.
  async mrs(where, cwd, took) {
    const hit = this.forge[where.key];
    const now = Date.now();
    const give = (f) => {
      if (took) took[where.key] = Math.min(took[where.key] ?? f?.n ?? 0, f?.n ?? 0);
      return f?.mrs ?? {};
    };
    if (hit && now - hit.at < this.ttl(where.key, hit, now)) return give(hit);
    this.asking[where.key] ??= this.lookup(where, cwd).finally(() => delete this.asking[where.key]);
    await this.asking[where.key];
    return give(this.forge[where.key]);
  }

  // Kept before the lookup counts as finished, so nobody who comes after it asks again. A failed
  // lookup that had an earlier answer keeps it, and is tried again on the next tick. An answer
  // whose lookup began before the remote ref moved (a move's serial changed meanwhile) may predate
  // it: stored as due, asked once more.
  async lookup(where, cwd) {
    const moved = this.moved?.[where.key]?.n;
    const mrs = await this.ask(where, cwd);
    if (mrs) this.forge[where.key] = { at: this.moved?.[where.key]?.n === moved ? Date.now() : 0, n: this.serial(), mrs, running: Object.values(mrs).some((m) => m.ci === "run") };
  }

  // An open one beats a merged one on the same branch; the newest of each state counts.
  async ask({ host, slug, forge }, cwd) {
    const mrs = {};
    const call = (cmd, args) => exec(cmd, args, { cwd, timeout: CALL }).then(json).catch(() => null);
    if (forge === "github") {
      const fields = "headRefName,number,isDraft,isCrossRepository";
      const ask = (state, extra) => call("gh", ["pr", "list", "-R", `${host}/${slug}`, "--state", state, "--limit", "100", "--json", fields + extra]);
      const [open, merged] = await Promise.all([ask("open", ",statusCheckRollup"), ask("merged", ",headRefOid")]);
      if (!Array.isArray(open)) return null;
      for (const pr of (Array.isArray(merged) ? merged : []).filter((pr) => !pr.isCrossRepository)) mrs[pr.headRefName] ??= { state: "merged", ref: `#${pr.number}`, head: pr.headRefOid };
      for (const pr of open.filter((pr) => !pr.isCrossRepository).reverse()) mrs[pr.headRefName] = { state: "open", ref: `#${pr.number}`, draft: pr.isDraft === true, ci: ghCi(pr.statusCheckRollup) };
      return mrs;
    }
    const r = await call("glab", ["api", "graphql", "--hostname", host, "-f", `query=${GL_QUERY}`, "-f", `p=${slug}`]);
    const project = r?.data?.project;
    if (!project || r.errors) return null;
    for (const m of project.merged?.nodes ?? []) mrs[m.sourceBranch] ??= { state: "merged", ref: `!${m.iid}`, head: m.diffHeadSha };
    for (const m of (project.open?.nodes ?? []).slice().reverse()) {
      mrs[m.sourceBranch] = { state: "open", ref: `!${m.iid}`, draft: m.draft === true, ci: glCi(m) };
    }
    return mrs;
  }

  // What a space's row ends on: nothing, or one element.
  badge(id, t) {
    const r = this.by[id];
    if (!r) return [];
    if (r.phase === "gone") {
      return [div().id(`gone-${id}`).flex_none().px(5).rounded(4).text_size(11.5).text_color(t.blocked)
        .cursor_pointer().hover((s) => s.bg(t.hover)).tooltip("The checkout folder is gone: click to close this space")
        // space.close asks first. The row's own press would also select the space.
        .on_click((_e, cx) => { cx.stop_propagation(); run("space.close", { id }); })
        .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
        .child("gone")];
    }
    // Active (no MR yet) says nothing: nearly every worktree is, and ● is the machine status's.
    if (r.phase === "active") return [];
    const tone = tones(t);
    const ci = marks(t)[r.ci];
    const text = r.ref ? `${r.phase} ${r.ref}` : r.phase;
    return [h_flex().flex_none().gap(5).items_center().text_size(11.5)
      .child(div().text_color(tone[r.phase]).child(text))
      .when(Boolean(ci), (el) => el.child(div().text_color(ci[1]).child(ci[0])))];
  }
}
