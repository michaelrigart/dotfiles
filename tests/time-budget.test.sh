#!/usr/bin/env bash
# test-slow  # 67 s on 2027-01-02
# Tests for dot_local/bin/executable_time-budget: the times it measures from stub forges and fixture
# session logs, what it judges over its limit or not measured, and the queue notes `weekly` writes.
#
# The body is Python: it builds temporary homes, with `gh` and `glab` stubs first on PATH that answer
# as the forges do (pages, cursors, a 404) from a file the case writes, and log every call. No case
# reaches a forge, the real logs or the real queue folder. The clock is fixed by TIME_BUDGET_NOW.
#
#   ./tests/time-budget.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
for f in dot_local/bin/executable_time-budget tests/run.sh .chezmoitemplates/agents/global.md; do
  [ -f "$SRC/$f" ] || { echo "missing file under test: $f" >&2; exit 2; }
done
command -v zstd >/dev/null 2>&1 || { echo "no zstd on PATH" >&2; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/time-budget.XXXXXX")" && T="$(cd "$T" && pwd -P)" && [ -d "$T" ] || exit 2
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/run" || exit 2

cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/python3 -IS
import sys
# The system Python keeps no compiled modules under -I, and compiling them is most of what a call costs.
sys.pycache_prefix, sys.dont_write_bytecode = sys.argv[0].rpartition("/")[0] + "/../pyc", False
import json, os, re, resource, time
resource.setrlimit(resource.RLIMIT_FSIZE, (resource.getrlimit(resource.RLIMIT_FSIZE)[1],) * 2)
tool, args, here = os.path.basename(sys.argv[0]), sys.argv[1:], os.environ["STUB"]
with open(here + "/calls.log", "a") as log:
    log.write(json.dumps([tool, os.getcwd()] + args) + "\n")
world = json.load(open(here + "/world.json"))
def missing():
    sys.stderr.write("%s: Not Found (HTTP 404)\n" % tool); sys.exit(1)
def give(data):
    print(json.dumps(data)); sys.exit(0)
if args[-1] == "user":
    if tool in world["down"]: sys.exit(1)
    give({"login": "x"})
fields = dict(arg.split("=", 1) for arg in args if re.match(r"[paj]=", arg))
path = fields.get("p") or re.sub("%2F", "/", re.search(r"(?:repos|projects)/([^/]+/[^/]+?|[^/]+)/(?:actions|contents|repository)", args[-1]).group(1))
repo = world[tool].get(path)
if tool in world["down"]: sys.exit(1)
if repo is None: give({"data": {"project": None}}) if fields else missing()
mode = repo.get("mode")
if mode == "hang": time.sleep(20)
if mode == "slow": time.sleep(0.8)
if mode == "once" and not os.path.exists(here + "/" + tool): open(here + "/" + tool, "w"); sys.exit(1)
if mode == "fail" or mode == "agents-fail" and "AGENTS.md" in args[-1]: sys.stderr.write("HTTP 403: limit for user 14041\n"); sys.exit(1)
if mode and mode.startswith("say "): print(mode[4:]); sys.exit(0)
if "AGENTS.md" in args[-1]:
    import base64
    give({"content": base64.encodebytes(repo["agents"].encode()).decode()}) if repo.get("agents") is not None else missing()
if fields:
    start = int(fields.get("a", 0)); j = int(fields.get("j", 0)); nodes = []
    for node in repo["pipelines"][start:start + 20]:
        jobs = node["jobs"]
        nodes.append(dict(node, jobs={"pageInfo": {"endCursor": str(j + 100), "hasNextPage": len(jobs) > j + 100}, "nodes": jobs[j:j + 100]}))
    give({"data": {"project": {"pipelines": {"nodes": nodes, "pageInfo": {
        "endCursor": str(start + 20), "hasNextPage": mode == "endless" or len(repo["pipelines"]) > start + 20}}}}})
query = dict(part.split("=", 1) for part in args[-1].split("?")[1].split("&"))
number, size = int(query.get("page", 1)), int(query["per_page"])
if "/jobs" in args[-1]:
    found = repo["jobs"][re.search(r"runs/(\d+)/jobs", args[-1]).group(1)]
    give({"total_count": len(found), "jobs": found[(number - 1) * size:number * size]})
until = re.sub("%3A", ":", re.sub("^%3C%3D", "", query.get("created", "%3C%3D9999")))
found = [run for run in repo["runs"] if run["created_at"] <= until][:1000]
if repo.get("mode") is None and repo.get("stuck"): number = 1
give({"total_count": len(found), "workflow_runs": found[(number - 1) * size:number * size]})
EOF
cp "$T/bin/gh" "$T/bin/glab"; chmod 755 "$T/bin/gh" "$T/bin/glab"

# The closing lines of the real runner, on one fake suite with 3000 assertions.
cp "$SRC/tests/run.sh" "$T/run/run.sh"
printf '#!/bin/sh\nyes "  ok  x" | head -3000\n' > "$T/run/many.test.sh"; chmod 755 "$T/run/many.test.sh"
env -u RUN_SH_LOCKED RUN_SH_LOCK="$T/run.lock" "$T/run/run.sh" > "$T/run.out" 2>&1 || { echo "the real runner failed on a fake suite" >&2; cat "$T/run.out" >&2; exit 2; }

SRC="$SRC" T="$T" /usr/bin/python3 -I - <<'EOF'
import calendar, ctypes, json, os, re, resource, subprocess, sys, time

SRC, T = os.environ["SRC"], os.environ["T"]
SCRIPT = SRC + "/dot_local/bin/executable_time-budget"
HOST = os.uname().nodename.split(".")[0].lower()
NOW, HOUR, DAY = 1796126400, 3600, 86400  # 2026-12-01T12:00:00Z
LINE = "- **Time limits:** pipeline 10 min, job 10 min, local 5 min (`time-budget`)"
passed = failed = 0


def check(label, got, want=True):
    global passed, failed
    if got == want:
        passed += 1
        print("  PASS: " + label)
    else:
        failed += 1
        print("  FAIL: %s\n    | got: %s" % (label, ascii(got)[:600]))


def section(title):
    print(title, flush=True)


def iso(when, ms=False):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(when)) + (".%03dZ" % (when % 1 * 1000) if ms else "Z")


class World:
    count = 0

    def __init__(self, line=LINE, **homes):
        World.count += 1
        self.home = "%s/home%d" % (T, World.count)
        self.queue, self.stub = self.home + "/queue", self.home + "/stub"
        for folder in ("Code", ".config/agents", ".config/code", ".claude/projects", "queue", "stub"):
            os.makedirs(self.home + "/" + folder)
        self.put(".config/agents/GLOBAL.md", "# Rules\n\n- **Other:** x\n%s\n" % line)
        self.put(".config/code/config.json", json.dumps({"default_machine": HOST, "projects": homes}))
        self.data = {"gh": {}, "glab": {}, "down": []}
        self.logs = 0

    def put(self, path, text):
        path = self.home + "/" + path
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as out:
            out.write(text)

    def repo(self, name, url=None, folder=None):
        slug = "org/" + name.split("/")[-1].lower()
        url = "git@gitlab.com:%s.git" % slug if url is None else url
        self.put((folder or "Code/" + name) + "/.git/config",
                 '[core]\n\tbare = false\n[remote "origin"]\n\turl = %s\n\tfetch = x\n[branch "main"]\n\tremote = origin\n' % url
                 if url else "[core]\n\tbare = false\n")
        return slug

    def gitlab(self, name, pipelines, **more):
        slug = self.repo(name)
        self.data["glab"][slug] = dict({"pipelines": pipelines}, **more)

    def github(self, name, runs, jobs, **more):
        slug = "org/" + name.split("/")[-1].lower()
        self.repo(name, "https://github.com/%s.git" % slug)
        self.data["gh"][slug] = dict({"runs": runs, "jobs": jobs}, **more)

    def log(self, folder, runs, codex=False, pack=False, name=None, root=None):
        """One session log; `runs` holds (when, output, how long its call took)."""
        self.logs += 1
        folder, lines = folder if folder[0] == "/" else "%s/Code/%s" % (self.home, folder), []
        if codex:
            lines.append({"timestamp": iso(runs[0][0] - 9999, True), "type": "session_meta", "payload": {"cwd": folder}})
        for n, (when, text, took) in enumerate(runs):
            key = "%s_%d%d" % ("call" if codex else "toolu", self.logs, n)
            if codex:
                lines += [{"timestamp": iso(when - took, True), "type": "response_item", "payload": {"type": "custom_tool_call", "call_id": key}},
                          {"timestamp": iso(when, True), "type": "response_item",
                           "payload": {"type": "custom_tool_call_output", "call_id": key, "output": [{"type": "input_text", "text": text}]}}]
            else:
                lines += [{"type": "assistant", "message": {"role": "assistant", "content": [
                              {"type": "tool_use", "id": key, "name": "Bash", "input": {"command": "TOKEN=s3cret rails test"}}]},
                           "timestamp": iso(when - took, True), "cwd": folder},
                          {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": key, "content": text}]},
                           "timestamp": iso(when, True), "cwd": folder}]
        root = root or (".codex/sessions/2026/11/30/" if codex else ".claude/projects/p/")
        path = root + (name or "%04d" % self.logs) + ".jsonl"
        self.put(path, "".join(json.dumps(line, separators=(",", ":"), ensure_ascii=False) + "\n" for line in lines))
        if pack:
            subprocess.run(["zstd", "-q", "--rm", self.home + "/" + path], check=True)

    def run(self, *args, now=NOW, before=None, **env):
        with open(self.stub + "/world.json", "w") as out:
            json.dump(self.data, out)
        try:
            done = subprocess.run([SCRIPT, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=60, preexec_fn=before, env=dict({
                "HOME": self.home, "PATH": T + "/bin:" + os.environ["PATH"], "QUEUE_DIR": self.queue, "STUB": self.stub,
                "TIME_BUDGET_NOW": str(now)}, **env))
            self.rc, self.out, self.err = done.returncode, done.stdout, done.stderr
        except subprocess.TimeoutExpired:
            self.rc, self.out, self.err = None, "", "still running after 60 s"
        self.blocks = {}
        for line in self.out.splitlines()[1:]:
            if line[:1] != " ":
                name = line
                self.blocks[name.replace(" (quiet)", "")] = []
            else:
                self.blocks[name.replace(" (quiet)", "")].append(line.strip())
        return self

    def line(self, name, kind):
        """What is printed for that kind, without the kind; several lines joined by ` | `."""
        return " | ".join(line[len(kind):].strip() for line in self.blocks.get(name, ["%s (no block)" % kind]) if line.startswith(kind))

    def calls(self):
        path = self.stub + "/calls.log"
        return [json.loads(line) for line in open(path)] if os.path.exists(path) else []

    def notes(self):
        """{name: text} of the notes in the queue folder."""
        return {name: open(self.queue + "/" + name).read() for name in sorted(os.listdir(self.queue)) if os.path.isfile(self.queue + "/" + name)}


def job(name, start, mins, status="SUCCESS", manual=False, wait=0):
    return {"name": name, "status": status, "manualJob": manual, "startedAt": start and iso(start), "finishedAt": start and iso(start + mins * 60),
            "queuedDuration": wait * 60}


def pipes(n, mins, first=NOW - HOUR, step=HOUR, status="SUCCESS", lead=0, name="test", wait=0, more=()):
    """`n` pipelines, newest first, of one job of `mins` that starts `lead` minutes after the creation."""
    out = []
    for i in range(n):
        at = first - i * step
        out.append({"iid": "%d" % (at // 60), "createdAt": iso(at), "status": status,
                    "jobs": [job(name, at + lead * 60, mins, "SUCCESS" if status == "SUCCESS" else status, wait=wait)] + [make(at) for make in more]})
    return out


def actions(n, mins, first=NOW - HOUR, step=HOUR, ident=0, **more):
    """`n` GitHub workflow runs and their jobs: {"runs": [...], "jobs": {...}}."""
    runs, jobs = [], {}
    for i in range(n):
        at = first - i * step
        runs.append(dict({"id": ident + i + 1, "head_sha": "%040x" % (ident + i), "created_at": iso(at), "conclusion": "success", "run_attempt": 1}, **more))
        jobs[str(ident + i + 1)] = [{"workflow_name": "CI", "name": "test", "conclusion": "success", "created_at": iso(at),
                                     "started_at": iso(at + 30), "completed_at": iso(at + mins * 60)}]
    return {"runs": runs, "jobs": jobs}


def minitest(secs, count=100, bad=0):
    return "Run options: --seed 1\n\nFinished in %.6fs, 1.2 runs/s, 3.4 assertions/s.\n%d runs, 400 assertions, %d failures, 0 errors, 2 skips\n" % (secs, count, bad)


def pytest(secs, count=100, lead=""):
    return "%s%d passed, 1 skipped in %.2fs\n" % (lead, count, secs)


def daily(n, make, first=NOW - HOUR, step=DAY, took=999):
    """`n` runs on `n` days, each a little shorter than the one after it."""
    return [(first - i * step, make(i), took) for i in range(n)]


section("A. the limits")
with open(SRC + "/.chezmoitemplates/agents/global.md") as source:
    real = [line for line in source.read().splitlines() if "**Time limits:**" in line]
check("global.md holds one limits line, the one the fixtures use", real, [LINE])
w = World().run()
check("they are read from GLOBAL.md", (w.rc, w.out.split(";")[0]), (0, "Limits: pipeline 10 min, job 10 min, local 5 min"))
for text, what in (("- **Limits:** none", "no limits line"), (LINE.replace(", local 5 min", ""), "a line without all three")):
    w = World(text).run()
    check(what + ": exit 1 with the reason, nothing printed", (w.rc, w.out, "no readable Time limits line" in w.err), (1, "", True))

OK, SLOW = pipes(20, 9.9), daily(6, lambda i: minitest(420 + i))
w = World()
exceptions = {"moved": ("**Time limits:** local 8 min — slow browser", "7.0 min (minitest"), "bare": ("**Time limits:** local 8 min", "7.0 min OVER"),
              "words": ("**Time limits:** local eight min — x", "7.0 min OVER"), "none": (None, "7.0 min OVER"), "other": ("# Rules\n", "7.0 min OVER"),
              "all": ("- **Time limits:** pipeline 9 min, job 20 min, local 8 min — the build", "7.0 min (minitest")}
for name, (text, _) in exceptions.items():
    w.gitlab("Org/" + name, OK, agents=text)
    w.github("Hub/" + name, **actions(20, 9.9), agents=text)
    for org in ("Org/", "Hub/"):
        w.log(org + name, SLOW)
        w.put("Code/%s%s/AGENTS.md" % (org, name), "**Time limits:** local 30 min — the checkout's own branch\n")
w.run()
for name, (text, want) in exceptions.items():
    for org in ("Org/", "Hub/"):
        check("%s%s, whose default branch says %r: %s" % (org, name, text, want), w.line(org + name, "local").startswith(want))
check("an exception replaces only what it names", w.line("Org/moved", "pipeline")[:9], "9.9 min (")
check("and can be lower", w.line("Org/all", "pipeline")[:12], "9.9 min OVER")
check("one without a reason is named", w.line("Org/bare", "limits"), "exception without a reason")
check("one that is not in the form is named", w.line("Hub/words", "limits"), "exception cannot be read")
check("a repository without one has no such line", w.line("Org/none", "limits") + w.line("Org/other", "limits"), "")

section("B. pipelines and jobs")
w = World()
w.gitlab("Org/under", pipes(20, 9.9))
w.gitlab("Org/over", pipes(20, 10.1))
w.gitlab("Org/hair", pipes(20, 10.02))
w.gitlab("Org/delayed", pipes(10, 12) + pipes(10, 9, first=NOW - 11 * HOUR) + pipes(1, 12, first=NOW - 40 * HOUR, lead=39 * 60))
w.gitlab("Org/matrix", [dict(one, jobs=[dict(one["jobs"][0], name="build %d" % n)]) for n, one in enumerate(pipes(6, 11, wait=1))])
w.gitlab("Org/outlier", pipes(1, 300) + pipes(19, 5, first=NOW - 9 * HOUR))
w.gitlab("Org/nothing", [])
w.gitlab("Org/four", pipes(4, 3))
w.gitlab("Org/five", pipes(5, 3))
w.gitlab("Org/newest", pipes(20, 9) + pipes(21, 30, first=NOW - DAY))
w.gitlab("Org/failing", pipes(25, 50, status="FAILED") + pipes(20, 9, first=NOW - 2 * DAY))
w.gitlab("Org/waits", pipes(20, 1, lead=19))
w.gitlab("Org/queued", pipes(20, 1, lead=70, step=3 * HOUR, wait=70))
w.gitlab("Org/hand", pipes(1, 200, more=[lambda at: job("deploy", at, 1, manual=True)]) + pipes(9, 4, first=NOW - DAY))
w.gitlab("Org/onehand", pipes(1, 4, more=[lambda at: job("deploy", at, 1, manual=True)]) + pipes(4, 4, first=NOW - DAY))
w.gitlab("Org/deep", pipes(20, 1) + pipes(5, 1, more=[lambda at: job("monthly", at, 11)], first=NOW - 80 * DAY))
w.gitlab("Org/unplayed", pipes(6, 4, more=[lambda at: job("deploy", None, 0, "MANUAL", manual=True)]))
w.gitlab("Org/byhand", pipes(20, 4, more=[lambda at: job("deploy", at, 1, manual=True)]) + pipes(3, 4, first=NOW - 3 * DAY))
w.gitlab("Org/old", pipes(20, 4, first=NOW - 200 * DAY))
crowd = [lambda at, i=i: job("part %d" % i, at, 1) for i in range(120)]
w.gitlab("Org/crowd", pipes(6, 4, more=crowd + [lambda at: job("deploy", at, 1, manual=True)]) + pipes(5, 6, more=crowd, first=NOW - DAY))
w.gitlab("Org/slowjob", pipes(20, 1, more=[lambda at: job("e2e", at, 10.1)], status="FAILED"))
w.gitlab("Org/rare", pipes(1, 1, more=[lambda at: job("nightly", at, 99)]) + pipes(29, 1, first=NOW - 3 * HOUR))
w.gitlab("Org/agedjob", pipes(5, 2, status="FAILED", name="unit") + pipes(20, 9, first=NOW - 91 * DAY, name="unit"))
for node in w.data["glab"]["org/agedjob"]["pipelines"][:5]:
    node["jobs"][0]["status"] = "SUCCESS"
w.gitlab("Org/newjobs", pipes(20, 2) + pipes(21, 9, first=NOW - DAY))
w.gitlab("Org/two", pipes(6, 1, more=[lambda at: job("x" * 69 + "1", at, 11), lambda at: job("x" * 69 + "2", at, 12)]))
w.gitlab("Org/leaders", pipes(6, 1, more=[lambda at: job("long", at, 8), lambda at: job("last in line", at, 2, wait=6)]))
w.run()
P = lambda name: w.line("Org/" + name, "pipeline")
J = lambda name: w.line("Org/" + name, "job")
check("it exits 0", w.rc, 0)
check("9.9 min is within 10", P("under")[:9], "9.9 min (")
check("10.1 min is over", P("over")[:13], "10.1 min OVER")
check("10.02 min is over too, and does not read as 10.0", (P("hair")[:14], J("hair")[:14]), ("10.02 min OVER", "10.02 min OVER"))
check("jobs that each ran once are named when there are no others", bool(re.search("6 runs; runs longest: build [0-5] 11.0 min; waits longest: build [0-5] 1.0 min", P("matrix"))))
check("one of 300 min among 20 changes nothing", P("outlier")[:18], "5.0 min (20 runs; ")
check("no pipeline", P("nothing"), "no merge-request pipeline")
check("four are too few", P("four"), "too few runs (4)")
check("five are enough", P("five")[:15], "3.0 min (5 runs")
check("only the newest 20 count", P("newest")[:16], "9.0 min (20 runs")
check("failed ones are passed over, also across pages", P("failing")[:16], "9.0 min (20 runs")
check("a pipeline counts from its creation, waiting included", P("waits")[:13], "20.0 min OVER")
check("a job counts its run time only", J("waits")[:14], "1.0 min (test,")
check("a job queued for 70 minutes: the pipeline is over", P("queued")[:13], "71.0 min OVER")
check("and the job is not", J("queued")[:9], "1.0 min (")
check("a pipeline with a job started by hand is left out and counted", (P("hand")[:15], P("hand").endswith("; 1 left out, started by hand)")), ("4.0 min (9 runs", True))
check("a manual job nobody started changes nothing", P("unplayed")[:15], "4.0 min (6 runs")
check("nearly all started by hand", P("byhand"), "jobs started by hand in nearly all (20 of 23)")
check("one of five started by hand is not nearly all", P("onehand"), "too few runs (4)")
check("pipelines of 200 days ago are measured", P("old")[:16], "4.0 min (20 runs")
check("jobs beyond the first hundred are read", P("crowd")[:15], "6.0 min (5 runs")
check("a job over its limit in failed pipelines", J("slowjob").split(" | ")[0], "10.1 min OVER (e2e, 20 runs)")
check("a job that ran once has too few runs, and is not judged", J("rare"), "1.0 min (test, 20 runs) | too few runs: nightly 1")
check("nor is it named as the pipeline's longest", P("rare"), "1.0 min (30 runs; runs longest: test 1.0 min; waits longest: test 0.0 min)".replace("30 runs", "20 runs"))
check("a job of 80 days ago counts, with 20 newer pipelines", J("deep").split(" | ")[0], "11.0 min OVER (monthly, 5 runs)")
check("a job is measured in failed pipelines, for 90 days", J("agedjob"), "2.0 min (unit, 5 runs)")
check("whose older pipelines are measured themselves", P("agedjob")[:16], "9.0 min (20 runs")
check("newest by when the job ran, not by its pipeline", J("delayed"), "12.0 min OVER (test, 20 runs)")
check("only the newest 20 of a job count", J("newjobs"), "2.0 min (test, 20 runs)")
check("both long names over the limit are printed", J("two").count(" OVER ("), 2)
check("the longest and the longest waiting job are named", "; runs longest: long 8.0 min; waits longest: last in line 6.0 min)" in P("leaders"))

w = World()
two = actions(6, 4)
later = actions(6, 9, ident=100)
for run, twin in zip(later["runs"], two["runs"]):
    run["head_sha"] = twin["head_sha"]
two["runs"] = sorted(two["runs"] + later["runs"], key=lambda run: run["created_at"], reverse=True)
two["jobs"].update(later["jobs"])
w.github("Hub/two", **two)
apart = actions(3, 4)
apart["runs"] += [dict(run, id=run["id"] + 700, created_at=iso(NOW - HOUR * (n + 1) - 600)) for n, run in enumerate(apart["runs"])]
apart["jobs"].update({str(int(key) + 700): [dict(jobs[0], completed_at=iso(NOW - HOUR * int(key)))] for key, jobs in apart["jobs"].items()})
apart["runs"].sort(key=lambda run: run["created_at"], reverse=True)
w.github("Hub/apart", **apart)
slash = actions(6, 1)
for jobs in slash["jobs"].values():
    slow = dict(jobs[0], workflow_name="CI/build", completed_at=iso(calendar.timegm(time.strptime(jobs[0]["started_at"], "%Y-%m-%dT%H:%M:%SZ")) + 900))
    jobs[:] = [slow, dict(jobs[0], name="build/test")]
w.github("Hub/slash", **slash)
w.github("Hub/again", **{k: (v + actions(6, 5, ident=50, first=NOW - DAY)["runs"] if k == "runs" else dict(v, **actions(6, 5, ident=50, first=NOW - DAY)["jobs"]))
                         for k, v in actions(6, 90, run_attempt=2).items()})
red = actions(5, 4)
red["runs"] += [dict(run, id=run["id"] + 700, conclusion="failure") for run in red["runs"]]
red["jobs"].update({str(run["id"]): [] for run in red["runs"][5:]})
w.github("Hub/red", **red)
paged = actions(110, 4, step=4 * DAY)
paged["runs"] = [dict(run, conclusion="success" if n < 5 or n > 98 else "failure") for n, run in enumerate(paged["runs"])]
w.github("Hub/pages", **paged)
older = actions(20, 6, ident=500, first=NOW - 100 * DAY)
w.github("Hub/second", runs=actions(101, 4, step=0, first=NOW - 95 * DAY, conclusion="failure")["runs"] + older["runs"], jobs=older["jobs"])
w.github("Hub/stuck", runs=actions(100, 4, step=0, first=NOW - 95 * DAY, conclusion="failure")["runs"][:100], jobs={str(n): [] for n in range(1, 101)}, stuck=True)
big = actions(5, 4)
for jobs in big["jobs"].values():
    jobs[:] = [dict(jobs[0], name="part %d" % i) for i in range(100)] + [dict(jobs[0], name="last", completed_at=iso(NOW))]
w.github("Hub/big", **big)
w.run()
H = lambda name: w.line("Hub/" + name, "pipeline")
check("GitHub: two workflows on one commit are one pipeline, to the last job", H("two")[:15], "9.0 min (6 runs")
check("GitHub: two runs of one commit ten minutes apart are two pipelines", H("apart")[:15], "7.0 min (6 runs")
check("GitHub: a job is its workflow and its own name, whatever slashes they hold", w.line("Hub/slash", "job"), "15.0 min OVER (CI/build/test, 6 runs)")
check("GitHub: one started again is left out", (H("again")[:15], H("again").endswith("6 left out, started by hand)")), ("5.0 min (6 runs", True))
check("GitHub: one failed workflow fails the pipeline", H("red"), "too few runs (0)")
asked = [call[-1] for call in w.calls() if "/pages/actions/runs?" in call[-1]]
check("GitHub: the second page is asked from the oldest seen", [bool(re.search("&created=%3C%3D20[0-9-]+T", url)) for url in asked], [False, True])
check("GitHub: a run on two pages counts once", (H("pages")[:16], w.line("Hub/pages", "job")), ("4.0 min (16 runs", "3.5 min (CI/test, 20 runs)"))
check("GitHub: 101 runs of one second, then the older ones", H("second")[:16], "6.0 min (20 runs")
check("GitHub: a forge that repeats a page for ever ends the reading", (w.rc, H("stuck")), (0, "too few runs (0)"))
check("GitHub: the 101st job counts", float(H("big").split()[0]) > 50)

section("C. which repositories")
w = World(**{"Org/mine": HOST, "Org/theirs": "otherbox", "Away": "otherbox", "Away/back": HOST, "single": HOST})
for name in ("Org/mine", "Org/theirs", "Away/gone", "Away/back", "Plain/default", "single"):
    w.gitlab(name, pipes(5, 1))
w.put("Code/Org/mine-branch/.git", "gitdir: %s/Code/Org/mine/.git/worktrees/b\n" % w.home)
w.put("Code/Org/notes/readme", "x")
for name, url in (("azure", "git@ssh.dev.azure.com:v3/org/p/r"), ("none", ""), ("space", "git@gitlab.com:org/a b.git"), ("dots", "git@gitlab.com:org/../x.git"),
                  ("shell", "git@github.com:org/x;id.git"), ("flag", "git@gitlab.com:-R/x.git"), ("host", "https://gitlab.com.evil.example/org/x.git")):
    w.repo("Odd/" + name, url)
w.repo("dotfiles", "git@github.com:org/dotfiles.git", folder=".local/share/chezmoi")
w.data["gh"]["org/dotfiles"] = actions(5, 1)
w.run()
check("its own entry, its folder's or the default says where one lives; a worktree and a plain folder are none", sorted(w.blocks),
      sorted(["Org/mine", "Away/back", "Plain/default", "single", "dotfiles"] + ["Odd/" + n for n in ("azure", "none", "space", "dots", "shell", "flag", "host")]))
check("the forge is never asked about a remote it cannot read", [call for call in w.calls() if "evil" in str(call) or ".." in str(call) or ";" in str(call) or "a b" in str(call)
                                                                or "R/x" in str(call) or "azure" in str(call)], [])
check("such a one is another forge", {w.line("Odd/" + n, "pipeline") for n in ("azure", "space", "dots", "shell", "flag", "host")}, {"another forge than GitHub or GitLab"})
check("one without a remote says so", w.line("Odd/none", "pipeline"), "no remote")
w.put(".config/code/config.json", json.dumps({"default_machine": "otherbox", "projects": {"Org/mine": HOST}}))
check("the dotfiles live on the default machine only", sorted(w.run().blocks), ["Org/mine"])
for text in ("{", "[]", '{"default_machine": 1, "projects": {}}', None):
    os.unlink(w.home + "/.config/code/config.json") if text is None else w.put(".config/code/config.json", text)
    w.run()
    check("config.json is %s: exit 1 with the reason" % (text or "missing"), (w.rc, w.out, "config.json cannot be read" in w.err), (1, "", True))

section("D. local runs")
runner = open(T + "/run.out").read()
swift = lambda i: "\u2714 Test run with 45 tests in 3 suites passed after %.3f seconds.\n" % (90 + i)
node = lambda i, bad=0: "\u2139 tests 45\n\u2139 suites 3\n\u2139 pass 45\n\u2139 fail %d\n\u2139 cancelled 0\n\u2139 skipped 0\n\u2139 todo 0\n\u2139 duration_ms %.3f\n" % (bad, 90000 + i)
crate = lambda n, secs, state="ok": "test result: %s. %d passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in %.2fs\n" % (state, n, secs)
cargo = lambda i, state="ok": "running 3 tests\n" + crate(10, 60 + i) + "\n" + crate(20, 25) + crate(15, 5, state)
ansi = lambda i: "\x1b[32m\x1b[1m45 passed\x1b[0m\x1b[32m in %.2fs\x1b[0m\n" % (90 + i)
w = World(**{"Org/near-tools": "otherbox"})
local = {
    "minitest": (daily(5, lambda i: minitest(90 + i, 45)), "1.5 min (minitest, 5 full runs of 45 tests; it prints no times per test)"),
    "pytest": (daily(5, lambda i: "=" * 9 + " 45 passed, 2 warnings in %.2fs (0:01:30) " % (90 + i) + "=" * 9 + "\n"), "1.5 min (pytest, 5 full"),
    "swift": (daily(5, swift), "1.5 min (swift, 5 full"),
    "node": (daily(5, node), "1.5 min (node, 5 full"),
    "cargo": (daily(5, cargo), "1.5 min (cargo, 5 full runs of 45 tests"),
    "colour": (daily(5, ansi), "1.5 min (pytest, 5 full"),
    "numbered": (daily(5, lambda i: "    41\t%s" % minitest(90 + i, 45).splitlines()[2] + "\n    42\t45 runs, 400 assertions, 0 failures, 0 errors, 0 skips\n"), "1.5 min (minitest, 5 full"),
    "grepped": (daily(5, lambda i: "12:" + pytest(90 + i, 45)), "1.5 min (pytest, 5 full"),
    "badmini": (daily(5, lambda i: minitest(90 + i, 45, bad=2)), "no full run seen"),
    "badpy": (daily(5, lambda i: "1 failed, 122 passed in %.2fs\n122 passed, 3 errors in %.2fs\n" % (90 + i, 80 + i)), "no full run seen"),
    "cargos": (daily(5, lambda i: "".join("    Finished `test` profile [unoptimized + debuginfo] target(s) in 0.05s\n" + one for one in (cargo(i, "FAILED"), cargo(i), cargo(9 + i)))), "1.6 min (cargo, 10 full runs of 45 tests"),
    "badcargo": (daily(5, lambda i: cargo(i, "FAILED")), "no full run seen"),
    "badnode": (daily(5, lambda i: node(i, 1)), "no full run seen"),
    "quoted": (daily(5, lambda i: "it said: %s and `45 passed in %.2fs`\n" % (minitest(90 + i).splitlines()[2], 90 + i)), "no full run seen"),
    "partial": (daily(5, lambda i: pytest(400 + i, 100)) + daily(9, lambda i: pytest(5 + i, 40), first=NOW - 2 * HOUR), "6.7 min OVER (pytest, 5 full runs of 100 tests"),
    "larger": (daily(2, lambda i: pytest(9 + i, 200)) + daily(5, lambda i: pytest(400 + i, 100), first=NOW - 2 * HOUR), "6.7 min OVER (pytest, 7 full"),
    "copied": (daily(3, lambda i: pytest(400 + i)), "too few runs: pytest 3"),
    "doubled": (daily(4, lambda i: pytest(400 + i) * 2), "too few runs: pytest 4"),
    "damaged": (daily(5, lambda i: pytest(90 + i)) + [(NOW - HOUR, node(0).replace("90000.000", "9.0.0") + cargo(0).replace("5.00s", "5.0.0s"), 99)], "1.5 min (pytest, 5 full"),
    "shrunk": (daily(5, lambda i: pytest(400 + i, 100)) + daily(5, lambda i: pytest(900 + i, 200), first=NOW - 40 * DAY), "10.9 min OVER (pytest, 10 full runs of 100 tests"),
    "two": (daily(2, lambda i: pytest(400 + i)), "no full run seen"),
    "three": (daily(3, lambda i: pytest(400 + i)), "too few runs: pytest 3"),
    "both": (daily(4, lambda i: pytest(90 + i)) + daily(3, node), "too few runs: node 3, pytest 4"),
    "sparse": (daily(2, lambda i: pytest(10 + i, 9)) + daily(10, lambda i: pytest(400 + i), first=NOW - 40 * DAY), "6.7 min OVER (pytest, 10 full"),
    "ninety": (daily(4, lambda i: pytest(400 + i, 100)) + daily(2, lambda i: pytest(400 + i, 90), first=NOW - 2 * HOUR)
               + daily(9, lambda i: pytest(9 + i, 89), first=NOW - 3 * HOUR), "6.7 min OVER (pytest, 6 full"),
    "newest": (daily(20, lambda i: pytest(200 + i)) + daily(21, lambda i: pytest(900 + i), first=NOW - 30 * DAY), "3.5 min (pytest, 20 full"),
    "burst": ([(NOW - HOUR, "".join(pytest(secs) for secs in [*range(400, 411), *range(100, 110)]), 999)], "4.2 min (pytest, 20 full"),
    "coming": (daily(4, lambda i: pytest(400 + i)) + [(NOW + HOUR, pytest(500), 999)], "too few runs: pytest 4"),
    "aged": (daily(9, lambda i: pytest(400 + i), first=NOW - 91 * DAY), "no full run seen"),
    "reread": ([(NOW - 5 * DAY, pytest(301.25), 302), (NOW - 5 * DAY + 60, pytest(301.25), 1), (NOW - 4 * DAY, pytest(301.25), 1)]
               + daily(3, lambda i: pytest(310 + i), first=NOW - 6 * DAY), "too few runs: pytest 4"),
    "equal": ([(NOW - n * 600, pytest(secs), secs + 1) for n, secs in enumerate((301.25, 301.25, 302.11, 303.12, 304.13))], "5.04 min OVER (pytest, 5 full"),
    "hair": (daily(5, lambda i: pytest(300.1)), "5.002 min OVER (pytest, 5 full"),
    "onlyread": ([(NOW - n * DAY, pytest(301.25), 1) for n in range(3)] + daily(4, lambda i: pytest(310 + i), took=1), "5.2 min OVER (pytest, 5 full"),
    "short": (daily(6, lambda i: pytest(0.5), took=0.7), "0.0 min (pytest, 6 full"),
    "ends": ([(NOW - n * HOUR, "all 84 suites passed (6000 assertions) in 301 s, ended 1%d:00:00\n" % n, 1) for n in range(5)], "5.02 min OVER (run.sh, 5 full runs of 6000 tests; it"),
    "asserts": ([(NOW - n * HOUR, "all %d suites passed (%d assertions) in %d s, ended 1%d:00:00\n" % ((84, 6000, 400, n) if n < 5 else (80, 3000, 9, n)), 1) for n in range(10)],
                "6.7 min OVER (run.sh, 5 full runs of 6000 tests"),
    "parts": ([(NOW - n * HOUR, "slowest: a-b %d s, c 9 s, d 8 s\nall 84 suites passed (6000 assertions) in 400 s, ended 1%d:00:00\n" % (99 - n, n), 1) for n in range(5)],
              "6.7 min OVER (run.sh, 5 full runs of 6000 tests; slowest: a-b 99 s, c 9 s, d 8 s)"),
    "leak": ([(NOW - n * HOUR, "slowest: TOKEN=samplevalue 42 s\nall 84 suites passed (6000 assertions) in 400 s, ended 1%d:00:00\n" % n, 1) for n in range(5)],
             "6.7 min OVER (run.sh, 5 full runs of 6000 tests; it prints"),
    "real": ([(NOW - n * HOUR, re.sub(r"ended [0-9:]{8}", "ended 1%d:00:00" % n, runner), 99) for n in range(5)], "%.1f min (run.sh, 5 full runs of 3000 tests; %s)" % (int(re.search("in ([0-9]+) s, ended", runner).group(1)) / 60, re.search("slowest: .*", runner).group())),
}
for name, (runs, _) in local.items():
    w.repo("Org/" + name, "")
    w.log("Org/" + name, runs)
w.log("Org/copied", local["copied"][0])
for name in ("mixed", "backwards", "codex", "packed", "archived", "beside", "beside-tools", "said", "near", "near-tools"):
    w.repo("Org/" + name, "")
w.log("Org/mixed", daily(5, lambda i: pytest(400 + i, 100)) + daily(5, lambda i: minitest(60 + i, 3000)))
w.log("Org/mixed", daily(4, node))
w.log("Org/backwards", [(NOW - DAY, pytest(301.25), 1)], name="0000-first")
w.log("Org/backwards", [(NOW - 2 * DAY, pytest(301.25), 302)] + daily(3, lambda i: pytest(310 + i)), name="zzzz-last")
w.log("Org/codex", daily(5, lambda i: pytest(90 + i)), codex=True)
w.log("Org/packed", daily(5, lambda i: pytest(90 + i)), codex=True, pack=True)
w.log("Org/archived", daily(5, lambda i: pytest(90 + i)), codex=True, root=".codex/archived_sessions/")
w.log("Org/near", daily(5, lambda i: pytest(90 + i)))
w.log("Org/near-tools", daily(5, lambda i: pytest(400 + i)))
w.log("Org/beside-gone", daily(5, lambda i: pytest(90 + i)))
w.log("Org/beside/lib/x", daily(1, lambda i: pytest(95 + i)))
w.log("Org/besides", daily(5, lambda i: pytest(180 + i)))
w.log("Org/beside-tools", daily(5, lambda i: pytest(180 + i)))
w.log("/elsewhere", daily(5, lambda i: pytest(180 + i)))
w.put(".claude/projects/p/said.jsonl", "".join(json.dumps({"type": "assistant", "timestamp": iso(NOW - n * DAY, True), "cwd": w.home + "/Code/Org/said",
      "message": {"content": [{"type": "text", "text": pytest(400 + n)}]}}, separators=(",", ":")) + "\n{broken\n" for n in range(6)))
w.run()
L = lambda name: w.line("Org/" + name, "local")
for name, (_, want) in local.items():
    check("%s: %s" % (name, want), L(name)[:len(want)], want)
check("two forms in one repository are judged each on its own", [part.split(";")[0] for part in L("mixed").split(" | ")],
      ["1.0 min (minitest, 5 full runs of 3000 tests", "6.7 min OVER (pytest, 5 full runs of 100 tests", "too few runs: node 4"])
check("a run and its reading in a log that comes first are one run", L("backwards"), "too few runs: pytest 4")
check("Codex's log", L("codex")[:22], "1.5 min (pytest, 5 ful")
check("Codex's compressed log", L("packed")[:22], "1.5 min (pytest, 5 ful")
check("Codex's archived log", L("archived")[:22], "1.5 min (pytest, 5 ful")
check("nor do the runs of one that lives on another Mac count for the shorter name here", L("near")[:22], "1.5 min (pytest, 5 ful")
check("a removed worktree and a subfolder count for their repository", L("beside")[:23], "1.5 min (pytest, 6 full")
check("not for the one whose name begins alike", L("beside-tools")[:23], "3.0 min (pytest, 5 full")
check("what an assistant says is not a run", L("said"), "no full run seen")
check("nothing of a command or an output is printed", [word for word in ("s3cret", "samplevalue", "TOKEN", "Run options", "seed") if word in w.out + w.err], [])

w = World()
w.repo("Org/one", "")
w.log("Org/one", daily(4, lambda i: pytest(90 + i)))
w.log("Org/one", daily(5, lambda i: pytest(400 + i)), codex=True, name="nameless")
nameless = w.home + "/.codex/sessions/2026/11/30/nameless.jsonl"
kept = open(nameless).readlines()[1:]
open(nameless, "w").writelines(kept)
path = w.home + "/.claude/projects/p/broken.jsonl"
w.log("Org/one", [(NOW - DAY, pytest(77), 99)], name="broken")
text = open(path).read()
with open(path, "w") as out:
    out.write(re.sub('"timestamp":"2026-[0-9]{2}', '"timestamp":"2026-13', text, count=1))
w.log("Org/one", [(NOW - DAY, pytest(66), 99), (NOW - HOUR, os.urandom(1 << 20).hex(), 99)], codex=True, name="damaged", pack=True)
os.truncate(w.home + "/.codex/sessions/2026/11/30/damaged.jsonl.zst", 1 << 19)
w.run()
check("a call with an impossible time counts as a reading, and stops nothing", (w.rc, w.line("Org/one", "local")), (0, "1.5 min (pytest, 5 full runs of 100 tests; it prints no times per test)"))
check("a damaged compressed log is left out and said", w.err.strip(), "time-budget: a compressed log is damaged and left out")
for name in ("claude/projects/p/broken.jsonl", "codex/sessions/2026/11/30/damaged.jsonl.zst"):
    os.unlink(w.home + "/." + name)
check("a log that names no folder counts for none", w.run().line("Org/one", "local"), "too few runs: pytest 4")
w = World()
w.repo("Org/many", "")
w.log("Org/many", daily(5, lambda i: pytest(90 + i)), codex=True, pack=True)
w.run(PATH=T + "/bin:/usr/bin:/bin")
check("compressed logs and no zstd: exit 1 with the reason", (w.rc, w.out, "zstd does not run" in w.err), (1, "", True))

section("E. in use, quiet and not measured")
w = World()
days = lambda n: [(NOW - i * DAY, "hello", 1) for i in range(n)]
for name, n in (("five", 5), ("four", 4), ("idle", 0)):
    w.gitlab("Org/" + name, [])
    if n:
        w.log("Org/" + name, days(n))
w.gitlab("Org/red", pipes(5, 1, status="FAILED"))
w.gitlab("Org/longago", pipes(5, 1, first=NOW - 61 * DAY))
w.gitlab("Org/before", [])
w.log("Org/before", days(4) + [(NOW - 70 * DAY, "hello", 1)])
w.repo("Org/codex", "")
w.log("Org/codex", days(5), codex=True)
w.gitlab("Org/odd", [])
w.log("Org/odd", days(4) + [(NOW + DAY - HOUR, "hello", 1)])
w.log("Org/odd", [(NOW - DAY, "hello", 1)], name="odd")
path = w.home + "/.claude/projects/p/odd.jsonl"
text = open(path).read()
with open(path, "w") as out:
    out.write(re.sub('"timestamp":"2026-[0-9]{2}', '"timestamp":"2026-13', text))
w.run()
quiet = [line[:-8] for line in w.out.splitlines() if line.endswith(" (quiet)")]
check("five session days or five pipelines of any result are use; four days, none, older, coming and impossible ones are not", quiet, ["Org/before", "Org/four", "Org/idle", "Org/longago", "Org/odd"])

section("F. forges that fail and names that attack")
w = World()
for name, mode in (("fail", "fail"), ("hang", "hang"), ("list", "say []"), ("empty", "say {}"), ("null", "say null"), ("html", "say <html>"), ("rules", "agents-fail"),
                   ("shape", 'say {"data": {"project": {"pipelines": {"nodes": [{"iid": 1}], "pageInfo": {}}}}}')):
    w.gitlab("Org/" + name, pipes(6, 1), mode=mode)
    w.log("Org/" + name, SLOW)
w.github("Hub/fail", **actions(6, 1), mode="fail")
w.github("Hub/fine", **actions(6, 1))
w.github("Hub/once", **actions(6, 1), mode="once")
w.gitlab("Org/once", pipes(6, 1), mode="once")
w.repo("Org/private")
w.gitlab("Org/fine", pipes(6, 1))
w.gitlab("Org/attack", pipes(6, 1, more=[lambda at: job("<b>x</b>\n---\n[[link]] \x1b[31m`id` $(id) \u202e", at, 11)]))
w.run(TIME_BUDGET_TIMEOUT="5")
check("each repository that cannot be read says so", {w.line("Org/" + n, "pipeline") for n in ("fail", "hang", "list", "empty", "null", "html", "rules", "shape", "private")}
      | {w.line("Hub/fail", "pipeline")}, {"failed read"})
check("the others are measured, and it exits 0", (w.rc, P("fine")[:7], w.line("Hub/fine", "pipeline")[:7]), (0, "1.0 min", "1.0 min"))
check("one that fails once is read again", (P("once")[:7], w.line("Hub/once", "pipeline")[:7]), ("1.0 min", "1.0 min"))
check("a local time whose exception could not be read is not judged", {L(n)[:23] for n in ("fail", "rules")}, {"7.0 min (limit unknown)"})
check("a job's name is cut down to safe characters", J("attack").split(" | ")[0], "11.0 min OVER (bx/b --- link 31mid id, 6 runs)")
allowed = (r'\["(gh|glab)", "/", "api", "--hostname", "(github|gitlab)\.com", ("graphql", "-f", "query=query[^"]*(\\"[^"]*)*", "-f", "p=org/[a-z]+"(, "-f", "a=\d+")?(, "-f", "j=\d+")?'
           r'|"repos/org/[a-z]+/(actions/runs\?event=pull_request&per_page=100&page=\d+(&created=%3C%3D[0-9TZ%A-]+)?|actions/runs/\d+/jobs\?per_page=100&page=\d+|contents/AGENTS\.md)"'
           r'|"projects/org%2F[a-z]+/repository/files/AGENTS\.md\?ref=HEAD"|"user")\]')
asked = {call[-1] if call[5] != "graphql" else call[7] for call in w.calls()}
check("GitLab is asked for merge requests' pipelines and each job's last try", [all(word in query for word in ('source: "merge_request_event"', "retried: false"))
                                                                                for query in asked if query.startswith("query=")], [True])
check("every call is one of the fixed reads, from /", [call for call in w.calls() if not re.fullmatch(allowed, json.dumps(call))], [])
w.data["down"] = ["glab"]
w.run()
check("a forge that is down: exit 1, named once", (w.rc, w.err.strip()), (1, "time-budget: gitlab.com cannot be read"))
check("any other argument is refused", (w.run("daily").rc, w.out), (2, ""))

section("G. weekly: the items")
NEXT = "Open a line for it, or raise the limit in that repository's AGENTS.md with the reason"


def field(text, key):
    found = re.search(r"(?m)^%s: (.*)$" % key, text.split("\n---", 1)[0])
    return found and found.group(1)


def body(text):
    return text.split("\n---\n", 1)[1]


def state(world, **new):
    path = world.home + "/.local/state/time-budget/state.json"
    got = json.load(open(path))
    if new:
        world.put(".local/state/time-budget/state.json", json.dumps(dict(got, **new)))
    return got


def over_world():
    """One repository over its limits three times, one within them, one that is quiet."""
    w = World()
    w.gitlab("Org/slow", pipes(20, 1, more=[lambda at: job("long", at, 12), lambda at: job("late", at, 1, wait=7)]))
    w.log("Org/slow", daily(6, lambda i: minitest(420 + i)))
    w.gitlab("Org/fine", pipes(20, 1))
    w.log("Org/fine", daily(6, lambda i: minitest(42 + i)))
    w.repo("dotfiles", "", folder=".local/share/chezmoi")
    w.log(w.home + "/.local/share/chezmoi", [(NOW - n * DAY, "slowest: a-b 99 s, c 9 s\nall 84 suites passed (6000 assertions) in 400 s, ended 1%d:00:00\n" % n, 1) for n in range(6)])
    return w


w = over_world()
printed = w.run().out
check("without an argument nothing is written", (w.notes(), os.path.exists(w.home + "/.local/state")), ({}, False))
w.run("weekly")
notes = w.notes()
SLOWNOTE, DOTNOTE, LOSTNOTE = "2026-12-01 Time limit Org-slow.md", "2026-12-01 Time limit dotfiles.md", "2026-12-01 Not measured on %s.md" % HOST
check("weekly: exit 0, nothing on stdout, one line on stderr", (w.rc, w.out, w.err.count("\n"), "measured 3 repositories, 3 new items" in w.err), (0, "", 1, True))
check("one note for each repository over a limit, and one for what is not measured", sorted(notes), sorted([SLOWNOTE, DOTNOTE, LOSTNOTE]))
slow = notes.get(SLOWNOTE, "---\n---\n")
want = {"State": "todo", "Owner": "michael", "Kind": "fix", "Project": '"Org/slow"', "Machine": HOST, "Priority": "2", "Next": json.dumps(NEXT), "Line": '""', "Item": '""'}
check("its properties", {key: field(slow, key) for key in want}, want)
check("the pipeline's sentence: time, limit, the job that runs and the one that waits longest",
      "- Pipeline: 12.0 min, limit 10 min (20 runs; runs longest: long 12.0 min; waits longest: late 7.0 min)\n" in body(slow))
check("the job's sentence", "- Job long: 12.0 min, limit 10 min (long, 20 runs)\n" in body(slow))
check("the local suite's sentence", "- Local suite: 7.0 min, limit 5 min (minitest, 6 full runs of 100 tests; it prints no times per test)\n" in body(slow))
marks = [line for line in slow.splitlines() if line.startswith("time-budget: ")]
check("one marker line for each", [re.sub("[0-9a-f]{8}$", "HASH", line) for line in marks],
      ["time-budget: Org/slow pipeline", "time-budget: Org/slow job long HASH", "time-budget: Org/slow local minitest"])
dot = notes.get(DOTNOTE, "---\n---\n")
check("the dotfiles have no machine, and the runner's slowest suites are named", (field(dot, "Machine"), "(run.sh, 6 full runs of 6000 tests; slowest: a-b 99 s, c 9 s)" in dot), ("none", True))
check("last.txt holds what is printed", open(w.home + "/.local/state/time-budget/last.txt").read(), printed)
check("the state is private", [oct(os.stat(w.home + "/.local/state/time-budget" + p).st_mode & 0o777) for p in ("", "/state.json")], ["0o700", "0o600"])

section("H. no repeats")
before = w.notes()
calls = len(w.calls())
w.run("weekly", now=NOW + 3 * DAY - HOUR)
check("three days less an hour later: silent, no call", (w.rc, w.out, w.err, len(w.calls())), (0, "", "", calls))
w.run("weekly", now=NOW + 3 * DAY)
check("three days later it measures again and writes nothing", (w.rc, len(w.calls()) > calls, w.notes() == before), (0, True, True))


def rewrite(world, name, old, new):
    text = world.notes()[name]
    assert old in text
    world.put("queue/" + name, text.replace(old, new))


def at_day(world, day):
    """The notes a pass on that day adds, from the state as it is, which is put back afterwards."""
    keep, had = state(world), world.notes()
    state(world, good=0, tried=0)
    world.run("weekly", now=NOW + day * DAY)
    new = {name: text for name, text in world.notes().items() if name not in had}
    for name in new:
        os.unlink(world.queue + "/" + name)
    world.put(".local/state/time-budget/state.json", json.dumps(keep))
    return new


rewrite(w, SLOWNOTE, "State: todo", "State: doing")
state(w, good=0, tried=0)
w.run("weekly", now=NOW + 3 * DAY)
check("a note somebody works on holds it back for as long as that takes", [text for text in at_day(w, 40).values() if "Pipeline:" in text], [])
rewrite(w, SLOWNOTE, "State: doing", "State: done")
w.run("weekly", now=NOW + 6 * DAY)
check("a last good pass in the future does not hold it back", len(state(w, good=NOW + 99 * DAY, tried=0)) and w.run("weekly", now=NOW + 6 * DAY).rc == 0 and state(w)["good"], NOW + 6 * DAY)
check("the pass that sees it closed writes nothing", w.notes().keys(), before.keys())
check("nor 27 days after that pass", at_day(w, 33), {})
new = at_day(w, 34)
check("28 days after it there is a new one", (len(new), "time-budget: Org/slow pipeline" in "".join(new.values())), (1, True))
w.gitlab("Org/slow", pipes(20, 1, more=[lambda at: job("long", at, 12), lambda at: job("late", at, 1, wait=7), lambda at: job("fresh", at, 11)]))
new = "".join(at_day(w, 9).values())
check("another job meanwhile gets a note that names only that job", (re.findall("(?m)^time-budget: .* job (\\w+) ", new), new.count("time-budget: Org"), "Pipeline:" in new), (["fresh"], 1, False))
rewrite(w, SLOWNOTE, "State: done", "State: todo")
w.run("weekly", now=NOW + 9 * DAY)
check("a closed note that is opened again holds it back for as long as it is open",
      [text for text in at_day(w, 44).values() if "Pipeline:" in text], [])
w = over_world()
w.run("weekly")
os.unlink(w.queue + "/" + SLOWNOTE)
w.run("weekly", now=NOW + 3 * DAY)
check("a note that is gone counts as closed", (sorted(w.notes()), len(at_day(w, 30)), len(at_day(w, 31))), (sorted([DOTNOTE, LOSTNOTE]), 0, 1))
w = over_world()
w.put("queue/2026-11-01 By hand.md", "---\nState: waiting-on-michael\n---\n\nState: done\n\n- time-budget: Org/slow pipeline\n- `%s`\n\ntime-budget: Org/slow local minitest\n" % marks[1])
os.mkfifo(w.queue + "/pipe.md")  # not a note: it would hang the pass
w.put("queue/2026-11-02 Closed.md", "---\nState: done\n---\n\ntime-budget: Org/slow pipeline\n")
w.put("queue/" + DOTNOTE, "somebody's own note\n" * 2 + "\n" * 150000)
os.mkdir(w.queue + "/folder.md")
w.run("weekly")
check("a marker in a note written by hand holds it back", (w.rc, [name for name in w.notes() if "Org-slow" in name]), (0, []))
check("also 40 days later, beside a closed note with the same one", [name for name in at_day(w, 40) if "Org-slow" in name], [])
check("a note with the name it wants stays as it is, and the new one gets a number",
      (w.notes()[DOTNOTE][:20], "time-budget: dotfiles local run.sh" in w.notes().get(DOTNOTE[:-3] + " (2).md", "")), ("somebody's own note\n", True))

section("I. not measured")


def lost_world():
    w = World()
    for name in ("alpha", "beta"):
        w.gitlab("Org/" + name, [])
        w.log("Org/" + name, days(5))
    w.gitlab("Org/flawed", pipes(6, 1), agents="**Time limits:** job 9 min\n")
    w.log("Org/flawed", daily(6, lambda i: minitest(60 + i)))
    w.repo("Org/azure", "git@ssh.dev.azure.com:v3/org/p/r")
    w.log("Org/azure", days(1))
    w.repo("Org/used", "git@ssh.dev.azure.com:v3/org/p/r")
    w.log("Org/used", days(5))
    w.repo("Org/local", "")
    w.log("Org/local", days(1))
    return w


w = lost_world()
w.run("weekly")
lost = w.notes().get(LOSTNOTE, "---\n---\n")
check("one item for the Mac, of priority 3", (len(w.notes()), field(lost, "Priority"), field(lost, "Project"), field(lost, "Machine")), (1, "3", '"dotfiles"', "none"))
check("it lists each repository with the reasons", [line for line in lost.splitlines() if line.startswith("- ")],
      ["- Org/alpha: pipeline: no merge-request pipeline; local: no full run seen", "- Org/azure: use unknown: another forge than GitHub or GitLab",
       "- Org/beta: pipeline: no merge-request pipeline; local: no full run seen", "- Org/flawed: exception without a reason",
       "- Org/used: pipeline: another forge than GitHub or GitLab; local: no full run seen"])
check("the same ones again: nothing new", at_day(w, 3), {})
w.gitlab("Org/gamma", pipes(6, 1))
w.log("Org/gamma", days(5))
new = at_day(w, 3)
check("one more: a new item with all of them", (len(new), "- Org/gamma: local: " in "".join(new.values()), "- Org/alpha: " in "".join(new.values())), (1, True, True))
w = lost_world()
w.run("weekly")
w.gitlab("Org/alpha", pipes(6, 1))
w.gitlab("Org/flawed", pipes(6, 1))
w.run("weekly", now=NOW + 3 * DAY)
check("one that is measured again leaves the list without an item", len(w.notes()), 1)
w.gitlab("Org/alpha", [])
check("and lost once more it is an item again", len(at_day(w, 6)), 1)
w.gitlab("Org/alpha", pipes(6, 1))
w.gitlab("Org/flawed", pipes(6, 1), agents="**Time limits:** job 9 min\n")
check("so is an exception that was right for a while", len(at_day(w, 6)), 1)

w = World()
w.repo("Org/edge", "git@ssh.dev.azure.com:v3/org/p/r")
seen = []
for n in (5, 4, 5, 0, 5):
    w.log("Org/edge", days(n) or [(NOW - 80 * DAY, "hello", 1)], name="edge")
    w.run("weekly")
    state(w, good=0, tried=0)
    seen.append(len(w.notes()))
check("one that goes quiet and comes back was not measured in between: no new item", seen, [1, 1, 1, 1, 1])

section("J. when it fails")


def failing(what):
    w = over_world()
    w.run("weekly")
    for name in list(w.notes()):
        os.unlink(w.queue + "/" + name)
    if what == "limits":
        w.put(".config/agents/GLOBAL.md", "none\n")
    elif what == "forge":
        w.data["down"] = ["glab"]
    elif what == "folder":
        os.rename(w.queue, w.queue + ".away")
    elif what == "note it cannot read":
        w.put("queue/shut [[x]].md", "x")
        os.chmod(w.queue + "/shut [[x]].md", 0)
    elif what == "note it cannot look at":
        os.makedirs(w.home + "/closed")
        os.symlink(w.home + "/closed/x", w.queue + "/shut.md")
        os.chmod(w.home + "/closed", 0)
    elif what == "folder it cannot write":
        w.gitlab("Org/worse", pipes(20, 30))
        os.chmod(w.queue, 0o500)
    return w


for what, why in (("limits", "no readable Time limits line"), ("forge", "gitlab.com cannot be read"), ("folder", "the queue folder cannot be read"),
                  ("note it cannot read", "PermissionError shut x.md"),
                  ("note it cannot look at", "PermissionError shut.md"), ("folder it cannot write", "the queue folder cannot be written")):
    w = failing(what)
    w.run("weekly", now=NOW + 3 * DAY)
    check("%s: exit 1, one line with the reason, not counted as done" % what, (w.rc, w.err.count("\n"), why in w.err, state(w)["good"], state(w)["tried"]), (1, 1, True, NOW, NOW + 3 * DAY))
    if what == "folder":
        check("and the folder is not made", os.path.exists(w.queue), False)
        os.rename(w.queue + ".away", w.queue)
    os.chmod(w.queue, 0o700)
    check("and no item", [name for name in os.listdir(w.queue) if "shut" not in name], [])
w = over_world()
w.run("weekly", before=lambda: resource.setrlimit(resource.RLIMIT_FSIZE, (600, resource.RLIM_INFINITY)))
check("a disk that is full halfway a note: no half note stays", (w.rc, "cannot be written" in w.err, w.notes()), (1, True, {}))
w.run("weekly", now=NOW + DAY)
state(w, good=0, tried=0, items={"time-budget: Org/slow pipeline": "x"})
os.unlink(w.queue + "/" + SLOWNOTE.replace("12-01", "12-02"))
w.run("weekly", now=NOW + 2 * DAY)
check("a fault nobody thought of: exit 1 and one line that names it", (w.rc, w.err.count("\n"), "failed: TypeError" in w.err), (1, 1, True))
w = failing("nothing")
os.mkfifo(w.home + "/pipe")
w.put("Code/Org/hangs/.git/HEAD", "x")
os.symlink(w.home + "/pipe", w.home + "/Code/Org/hangs/.git/config")
w.run("weekly", now=NOW + 3 * DAY, TIME_BUDGET_LONGEST="1")
check("a pass that hangs ends as failed", (w.rc, w.err.count("\n"), "it took too long" in w.err), (1, 1, True))
w = failing("nothing")
w.gitlab("Org/fine", pipes(6, 1), mode="endless")
w.run("weekly", now=NOW + 3 * DAY, TIME_BUDGET_LONGEST="2")
check("so does one whose forge always has another page", (w.rc, w.err.count("\n"), "it took too long" in w.err), (1, 1, True))
# By default macOS refuses to read a note that is only in iCloud. No case can make such a note, so this one reads
# the policy the tool's own children inherit: 1 is off, 2 is on.
w = over_world()
w.put("bin/glab", "#!/bin/sh\n/usr/bin/python3 -Ic 'import ctypes; print(ctypes.CDLL(None).getiopolicy_np(3, 0))' >> \"$STUB/policy\"\n"
      "exec '%s/bin/glab' \"$@\"\n" % T)
os.chmod(w.home + "/bin/glab", 0o755)
w.run("weekly", before=lambda: ctypes.CDLL(None).setiopolicy_np(3, 0, 1), PATH="%s/bin:%s/bin:%s" % (w.home, T, os.environ["PATH"]))
check("started with iCloud downloads off, it turns them on", (w.rc, set(open(w.stub + "/policy").read().split())), (0, {"2"}))
w = failing("limits")
w.run("weekly", now=NOW + 3 * DAY)
w.run("weekly", now=NOW + 4 * DAY - HOUR)
check("23 hours later it is not tried again", (w.rc, w.err), (0, ""))
w.run("weekly", now=NOW + 4 * DAY)
check("24 hours later it is", (w.rc, w.err.count("\n")), (1, 1))
w.run("weekly", now=NOW + 14 * DAY - HOUR)
check("no item before 14 days", w.notes(), {})
w.run("weekly", now=NOW + 15 * DAY)
FAILNOTE = "2026-12-16 Time check fails on %s.md" % HOST
check("after 14 days one item with the reason", ([*w.notes()], "The last reason: no readable Time limits line in ~/.config/agents/GLOBAL.md.\n" in w.notes().get(FAILNOTE, "")), ([FAILNOTE], True))
w.run("weekly", now=NOW + 16 * DAY)
check("and no second one", (w.rc, len(w.notes())), (1, 1))
w.put(".config/agents/GLOBAL.md", LINE + "\n")
w.run("weekly", now=NOW + 17 * DAY)
check("a good pass ends it", (w.rc, state(w)["told"], state(w)["good"]), (0, False, NOW + 17 * DAY))
w = World("none")
had = len(w.run("weekly").notes())
check("a check that never worked counts from its first try", (had, len(w.run("weekly", now=NOW + 14 * DAY).notes())), (0, 1))
w = failing("folder")
w.run("weekly", now=NOW + 14 * DAY)
check("14 days without a queue folder: still one line, and not marked as told", (w.rc, w.err.count("\n"), state(w)["told"]), (1, 1, False))

section("K. the state")
w = over_world()
w.run("weekly")
before = w.notes()
for text in ("{", "[]", "", '{"good": "x", "items": [], "tried": null, "lost": {}}'):
    w.put(".local/state/time-budget/state.json", text)
    w.run("weekly", now=NOW + DAY)
    check("state.json is %r: a pass as if the first, and the open items hold" % text, (w.rc, "measured" in w.err, [name for name in w.notes() if name not in before]),
          (0, True, ["2026-12-02 Not measured on %s.md" % HOST]))
    os.unlink(w.queue + "/2026-12-02 Not measured on %s.md" % HOST)
w = over_world()
w.data["glab"]["org/slow"]["mode"] = "slow"
env = {"HOME": w.home, "PATH": T + "/bin:" + os.environ["PATH"], "QUEUE_DIR": w.queue, "STUB": w.stub, "TIME_BUDGET_NOW": str(NOW)}
w.put("stub/world.json", json.dumps(w.data))
first = subprocess.Popen([SCRIPT, "weekly"], env=env, stderr=subprocess.DEVNULL)
while not w.calls() and first.poll() is None:
    time.sleep(0.05)
w.run("weekly", now=NOW + 2 * DAY)  # due by then, were it not for the lock
check("a second pass at the same time returns at once", (w.rc, w.err, first.poll()), (0, "", None))
check("and the first one writes its items once", (first.wait(), len(w.notes())), (0, 3))
w = over_world()
w.data["glab"]["org/slow"]["mode"] = "slow"
w.put("stub/world.json", json.dumps(w.data))
first = subprocess.Popen([SCRIPT, "weekly"], env=dict(env, HOME=w.home, QUEUE_DIR=w.queue, STUB=w.stub), stderr=subprocess.DEVNULL)
while not w.calls() and first.poll() is None:
    time.sleep(0.05)
first.kill()
first.wait()
w.run("weekly", now=NOW + HOUR)
check("a pass that was killed counts as tried", (w.rc, w.err), (0, ""))

section("L. weekly under attack")
w = World()
w.gitlab("Org/attack", pipes(20, 1, more=[lambda at: job("x\n---\nState: done\n[[link]] `id` " + "y" * 90, at, 11)]))
w.log("Org/attack", daily(6, lambda i: minitest(420 + i)))
twins = ["Org/" + "r" * 70 + end for end in "ab"]
for n, name in enumerate(twins):
    w.gitlab(name, pipes(6, 11))
    w.data["glab"]["org/twin%d" % n] = w.data["glab"].pop(name.lower())
    w.repo(name, "git@gitlab.com:org/twin%d.git" % n)
w.gitlab("Org/names", pipes(6, 1, more=[lambda at: job("x" * 69 + "1", at, 11), lambda at: job("x" * 69 + "2", at, 12)]))
w.gitlab("Org/State: done", pipes(6, 11))
w.data["glab"]["org/state"] = w.data["glab"].pop("org/state: done")
w.repo("Org/State: done", "git@gitlab.com:org/state.git")
w.run("weekly")
check("nor do two repositories whose long names begin alike", len(set(re.findall("(?m)^time-budget: Org/r{56} [0-9a-f]{8} pipeline$", "".join(w.notes().values())))), 2)
text = "".join(text for name, text in w.notes().items() if "State- done" in name)
check("a folder's name cannot break the note's properties", field(text, "Project"), '"Org/State: done"')
text = "".join(text for name, text in w.notes().items() if "names" in name)
check("two long names that begin alike get two markers", len(set(re.findall("(?m)^time-budget: Org/names job x{60} [0-9a-f]{8}$", text))), 2)
text = "".join(text for name, text in w.notes().items() if "attack" in name)
check("a job's name changes no property and opens no block", (field(text, "State"), text.count("\n---\n"), len(re.findall("(?m)^State:", text))), ("todo", 1, 1))
check("nor adds a link, a quote or a line", (body(text).count("[["), re.findall("(?m)^time-budget: .* job (.*) [0-9a-f]{8}$", text)),
      (0, ["x --- State: done link id " + "y" * 34]))
kept = "".join(open(os.path.join(at, name)).read() for at, _, names in os.walk(w.home + "/.local") for name in names)
check("nothing of a command or an output is kept", [word for word in ("s3cret", "TOKEN", "Run options") if word in text + kept + w.err], [])

print("\npassed: %d  failed: %d" % (passed, failed))
sys.exit(1 if failed else 0)
EOF
