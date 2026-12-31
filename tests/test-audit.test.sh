#!/usr/bin/env bash
# test-slow  # 207 s on 2026-12-31
# Suite for .scripts/test-audit/audit.py, the mutation-audit harness. Every case runs the
# harness against a throwaway git repository built from tests/fixtures/test-audit, with its
# own state, copy root, run lock and a read-only probe directory standing in for $HOME.
# Run: ./tests/test-audit.test.sh
# test-requires: heavy  # 103 s on 2026-11-14
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
AUDIT="$SRC/.scripts/test-audit/audit.py"
FIX="$SRC/tests/fixtures/test-audit"
[ -f "$AUDIT" ] || { echo "missing script under test: $AUDIT"; exit 2; }
[ -d "$FIX" ] || { echo "missing fixture repository: $FIX"; exit 2; }
pass=0; fail=0; OUT=""; ERR=""; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC: $(printf '%s' "$ERR" | tail -c 900))"; }
has(){ case "$3" in *"$1"*) _pass "$2";; *) _fail "$2 (got: $3)";; esac; }
lacks(){ case "$3" in *"$1"*) _fail "$2 (found: $1)";; *) _pass "$2";; esac; }
eq(){ [ "$1" = "$2" ] && _pass "$3" || _fail "$3 (got: $1, want: $2)"; }

ROOT=$(mktemp -d "${TMPDIR:-/tmp}/test-audit-suite.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
ROOT=$(cd "$ROOT" && pwd -P)
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$ROOT" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; exit 2;; esac
cleanup(){
  jobs -p | xargs kill 2>/dev/null
  chmod -R u+w "$ROOT" 2>/dev/null
  rm -rf "$ROOT"
}
trap cleanup EXIT

GIT=(git -c user.name=fixture -c user.email=fixture@localhost -c commit.gpgsign=false)
# mk <case>: a fresh fixture repository with run.sh beside the fixture suites, plus its own
# state, copies, lock and run markers. $T/ro is the unwritable probe directory.
mk(){
  T="$ROOT/$1"; mkdir -p "$T/markers" "$T/ro"; chmod 555 "$T/ro"
  cp -R "$FIX" "$T/repo"; cp "$SRC/tests/run.sh" "$T/repo/tests/run.sh"
  "${GIT[@]}" -C "$T/repo" init -q -b main
  "${GIT[@]}" -C "$T/repo" add -A
  "${GIT[@]}" -C "$T/repo" commit -q -m fixture
  export AUDIT_MARKERS="$T/markers"
}
aud(){
  "$AUDIT" --repo "$T/repo" --state "$T/state" --copy-root "$T/copies" --lock "$T/lock" \
    --probe-dir "$T/ro" --subjects "$T/repo/subjects" "$@"
}
run(){ OUT=$(aud "$@" 2>"$T/err"); RC=$?; ERR=$(<"$T/err"); }
jget(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$OUT" "$1"; }
runs(){ [ -f "$T/markers/$1.ran" ] && wc -l <"$T/markers/$1.ran" | tr -d ' ' || echo 0; }
# E: no case may leave the checkout dirty.
clean(){
  local s; s=$("${GIT[@]}" -C "$T/repo" status --porcelain)
  [ -z "$s" ] && _pass "$1: the checkout is untouched" || _fail "$1: the checkout is dirty ($s)"
}
# The hang mutants record the pids of their shell and sleep in $T/markers/hang.pids. Sandboxed,
# pgrep and ps cannot list processes, so a pgrep-only check would pass vacuously; kill -0 works.
hung(){ # hung: a recorded pid is still running
  local p
  for p in $(cat "$T/markers/hang.pids" 2>/dev/null); do kill -0 "$p" 2>/dev/null && return 0; done
  pgrep -f audit-hang-marker >/dev/null 2>&1
}
started(){ [ -s "$T/markers/hang.pids" ]; }
gone(){ # gone: nothing of the hang runs, allowing the reaper a moment; it must have started
  local i
  started || return 1
  for i in $(seq 1 20); do
    hung || return 0
    sleep 0.1
  done
  return 1
}

ADD='$(( $1 + $2 ))'; SUB='$(( $1 - $2 ))'
FLAGCHK='check "flag is set" "$FLAG" on'
HANGCMD=$(cat <<'X'
sh -c 'sleep 30 & echo "$$ $!" >> "$AUDIT_MARKERS/hang.pids"; wait # audit-hang-marker'
X
)
HANG="while :; do $HANGCMD; done; FLAG=on"

echo "A. refusals"
mk A
run --probe-dir "$T" inventory s
rc_is 2 "a writable probe directory is refused"
has "refusing: $T is writable, so this shell is not sandboxed" "the refusal says why" "$ERR"
eq "$(runs s)" 0 "the suite never ran after the refusal"
run --copy-root "$T/repo/x" inventory s
rc_is 2 "a copy root inside the repository is refused"
has "refusing: copy root $T/repo/x is inside the repository" "the refusal names the copy root" "$ERR"
[ ! -e "$T/repo/x" ] && _pass "nothing was created inside the repository" || _fail "nothing was created inside the repository"
clean A

echo "B. attribution"
mk B
run try bin/s.sh "$ADD" "$SUB" s
eq "$(jget verdict)" killed "B1: breaking add is killed"
eq "$(jget killers)" '["add returns the sum"]' "B1: exactly the add assertion is the killer"
eq "$(jget via_detail)" '[]' "B1: an exact-label kill is not attributed through failure detail"
run try bin/s.sh '&& echo "$d"' '&& rmdir "$d" && echo "$d"' s
eq "$(jget verdict)" killed "B2: a kill whose label holds a temp path is still a kill"
eq "$(jget killers)" '["scratch dir exists at <tmp>"]' "B2: the killer label carries <tmp>, not the path"
run try tests/s.test.sh "$FLAGCHK" "bad \"brand new label\"; $FLAGCHK" s
eq "$(jget verdict)" killed "B2: a FAIL label absent from the baseline is a kill"
eq "$(jget killers)" '[]' "B2: it is no killer"
eq "$(jget unmatched)" '["brand new label"]' "B2: it is listed as unmatched"
run try bin/s.sh 'echo never-called' 'echo changed' s
eq "$(jget verdict)" survived "B3: a mutant on an uncovered line survives"
run try bin/s.sh 'not in the file' x s
rc_is 2 "a FIND that is absent exits 2"
run try tests/s.test.sh 'check "' 'check  "' s
rc_is 2 "a FIND that occurs several times exits 2"
run try tests/s.test.sh "$FLAGCHK" 'bad "flag is set (want 1, got 2)"' s
eq "$(jget verdict)" killed "B4: a FAIL label with a (want, got) detail is a kill"
eq "$(jget killers)" '["flag is set"]' "B4: the killer is the baseline label it extends"
eq "$(jget via_detail)" '["flag is set"]' "B4: and it is listed in via_detail"
eq "$(jget unmatched)" '[]' "B4: nothing is unmatched"
run try tests/s.test.sh "$FLAGCHK" "bad \"y (z)\"; $FLAGCHK" s
eq "$(jget killers)" '[]' "B4: a detail on a label the baseline lacks is no killer"
eq "$(jget unmatched)" '["y (z)"]' "B4: it is unmatched"
sum=$(cksum <"$T/repo/bin/s.sh")
run try "$T/repo/bin/s.sh" "$ADD" "$SUB" s
rc_is 2 "B5: an absolute FILE is refused"
has "outside the copy" "B5: the refusal says why" "$ERR"
run try ../../repo/bin/s.sh "$ADD" "$SUB" s
rc_is 2 "B5: a ../ FILE is refused"
eq "$(cksum <"$T/repo/bin/s.sh")" "$sum" "B5: the checkout's file is byte-identical"
run try bin/s.sh "$ADD" "$SUB" ../../repo/tests/s
rc_is 2 "B5: a ../ suite is refused"
clean B

echo "C. hangs and crashes"
mk C
t0=$SECONDS
run --timeout-floor 2 try bin/s.sh 'FLAG=on' "$HANG" s
t1=$((SECONDS - t0))
eq "$(jget verdict)" inconclusive "C1: a hanging mutant is inconclusive"
eq "$(jget timed_out)" true "C1: it reports the timeout"
[ "$t1" -lt 10 ] && _pass "C1: it took ${t1}s" || _fail "C1: it took ${t1}s, want under 10"
gone && _pass "C1: nothing of the hang is left running" || _fail "C1: the hang left a process behind"
run try tests/s.test.sh "$FLAGCHK" 'exit 3' s
eq "$(jget verdict)" inconclusive "C2: exit 3 with no FAIL line is inconclusive"
run try tests/s.test.sh "$FLAGCHK" 'exit 0' s
eq "$(jget verdict)" inconclusive "C2: exit 0 after fewer PASS lines is inconclusive"
run try tests/s.test.sh '[ "$fail" -eq 0 ]' 'exit 3' s
eq "$(jget verdict)" inconclusive "C2: exit 3 after every assertion, with no FAIL line, is inconclusive"
: > "$T/markers/hang.pids"
run --timeout-floor 2 try tests/s.test.sh "$FLAGCHK" "bad \"flag is set\"; $HANGCMD" s
eq "$(jget verdict)" inconclusive "C2: a FAIL and then a hang is inconclusive"
eq "$(jget timed_out)" true "C2: the hang is reported as a timeout"
gone && _pass "C2: that hang left nothing running" || _fail "C2: that hang left a process behind"
run try tests/s.test.sh "$FLAGCHK" 'bad "flag is set"; exit 1' s
eq "$(jget verdict)" inconclusive "C2: a FAIL and then an exit before the remaining cases is inconclusive"
clean C

echo "D. red baseline"
mk D
run try bin/s.sh "$ADD" "$SUB" red
eq "$(jget verdict)" baseline-red "D: a failing suite is baseline-red"
eq "$(runs red)" 1 "D: only the baseline ran, not the mutant"
clean D

echo "F. interrupted"
for sig in TERM HUP; do
  mk "F-$sig"
  # Not through aud(): a backgrounded function is a subshell, and the signal must reach the harness itself.
  "$AUDIT" --repo "$T/repo" --state "$T/state" --copy-root "$T/copies" --lock "$T/lock" --probe-dir "$T/ro" \
    --timeout-floor 60 try bin/s.sh 'FLAG=on' "$HANG" s >"$T/out" 2>"$T/err" &
  pid=$!
  for i in $(seq 1 100); do started && break; sleep 0.1; done
  kill -"$sig" "$pid"
  wait "$pid"; RC=$?
  [ "$RC" -ne 0 ] && _pass "F: the harness exits on SIG$sig (rc=$RC)" || _fail "F: the harness exits on SIG$sig (rc=0)"
  gone && _pass "F: the hanging suite is killed on SIG$sig" || _fail "F: the hanging suite survived SIG$sig"
  eq "$(ls "$T/copies" 2>/dev/null | wc -l | tr -d ' ')" 0 "F: its copy directory is gone after SIG$sig"
  lockf -t 0 "$T/lock" true; RC=$?
  rc_is 0 "F: the lock is free after SIG$sig"
  clean "F-$sig"
  run try bin/s.sh "$ADD" "$SUB" s
  eq "$(jget verdict)" killed "F: the next run after SIG$sig starts from a clean baseline"
done

echo "G. the run lock"
mk G
run try bin/s.sh "$ADD" "$SUB" lock
eq "$(jget verdict)" survived "G1: the lock suite sees the lock held, baseline and mutant"
eq "$(runs lock)" 2 "G1: it ran twice"
lockf -t 0 "$T/lock" true; RC=$?
rc_is 0 "G1: the lock is released after the harness exits"
lockf -k "$T/lock" sleep 4 &
for i in $(seq 1 50); do lockf -k -t 0 "$T/lock" true 2>/dev/null; [ $? -eq 75 ] && break; sleep 0.1; done
run --timeout-floor 2 try bin/s.sh "$ADD" "$SUB" s
eq "$(jget verdict)" killed "G2: waiting for the lock does not trip the timeout"
has "waiting for the test-run lock $T/lock" "G2: it says it is waiting" "$ERR"
wait
lockf -k "$T/lock" sleep 4 &
for i in $(seq 1 50); do lockf -k -t 0 "$T/lock" true 2>/dev/null; [ $? -eq 75 ] && break; sleep 0.1; done
run try bin/s.sh "$ADD" "$SUB" red
eq "$(jget verdict)" baseline-red "G2: a lock wait before a red baseline still reports it"
awk -v s="$(jget seconds)" 'BEGIN{exit !(s < 2)}' && _pass "G2: the 4 s lock wait is not in the run's seconds" || _fail "G2: the run's seconds include the lock wait ($(jget seconds))"
wait
clean G

echo "H. inventory"
mk H
run inventory
rc_is 0 "inventory succeeds"
rows="$T/state/inventory.jsonl"
q(){ python3 -c 'import json,sys
rows={}
for l in open(sys.argv[1]):
    r=json.loads(l); rows[r["suite"]]=r
r=rows.get(sys.argv[2])
v=r[sys.argv[3]] if r else "NO-ROW"
print(v if isinstance(v,str) else json.dumps(v))' "$rows" "$1" "$2"; }
eq "$(wc -l <"$rows" | tr -d ' ')" 7 "H: one row per fixture suite"
want=$(RUN_SH_LOCK="$T/lock" AUDIT_MARKERS= "$T/repo/tests/run.sh" s 2>&1 | awk '$2=="s"{split($3,a,"/"); print a[2]}')
eq "$(q s assertions)" "$want" "H: s has the assertion count run.sh reports"
eq "$(q s passed)" 4 "H: s passed count"
eq "$(q s failed)" 0 "H: s failed count"
eq "$(q red failed)" 1 "H: a red suite keeps its failure"
eq "$(q red rc)" 1 "H: and its exit status"
eq "$(q gated seconds)" null "H: a gated suite has no seconds"
eq "$(q gated requires)" unsandboxed "H: and records its requirement"
eq "$(runs gated)" 0 "H: a gated suite is not run"
eq "$(q lock passed)" 1 "H: the lock suite passes under the inventory"
case "$(q s labels)" in *'"add returns the sum"'*) _pass "H: labels list the passed assertions";; *) _fail "H: labels list the passed assertions";; esac
case "$(q s2 labels)" in *'"p.py doubles #2"'*) _pass "H: a repeated label gets #2";; *) _fail "H: a repeated label gets #2 (got: $(q s2 labels))";; esac
run report --section inventory
has "| s |" "H: the report has a row for s" "$OUT"
has "bin/s.sh" "H: and lists the files s loads" "$OUT"
clean H

echo "I. state binding"
"${GIT[@]}" -C "$T/repo" commit -q --allow-empty -m second
second=$("${GIT[@]}" -C "$T/repo" rev-parse HEAD)
run --ref "$second" inventory s
rc_is 2 "a second commit into the same state is refused"
has "state is bound to" "I: the refusal names the binding" "$ERR"

echo "J. hardening"
mk J
run --probe-dir "$T/nope" inventory s
rc_is 2 "J: a probe directory that cannot be probed is refused"
has "refusing: cannot probe $T/nope" "J: the refusal names the error" "$ERR"
eq "$(runs s)" 0 "J: nothing ran after it"
run try tests/s.test.sh "$FLAGCHK" "mkdir -p \"\$here/../rodir/sub\"; touch \"\$here/../rodir/sub/f\"; chmod 555 \"\$here/../rodir/sub\"; $FLAGCHK" s
eq "$(jget verdict)" survived "J: a suite that leaves a read-only tree still finishes"
eq "$(ls "$T/copies" 2>/dev/null | wc -l | tr -d ' ')" 0 "J: its copy is removed anyway"
case "$ERR" in *"copy left behind"*) _fail "J: no leftover warning when the retry works";; *) _pass "J: no leftover warning when the retry works";; esac
run try tests/s.test.sh "$FLAGCHK" "trap 'bad \"term reaches the suite\"' TERM; kill -TERM \$\$; sleep 0.3; $FLAGCHK" s
eq "$(jget unmatched)" '["term reaches the suite"]' "J: a suite starts with SIGTERM unblocked"
clean J
echo "K. ambiguous and failure-detail attributions (R8)"
mk K
AMBX='echo "  PASS: w"'
run try tests/amb.test.sh "$AMBX" 'echo "  FAIL: x (a) (b)"; echo "  PASS: w"' amb
eq "$(jget verdict)" inconclusive "K: a run whose only failure is ambiguous is inconclusive"
eq "$(jget ambiguous)" '["x (a) (b)"]' "K: the label is listed as ambiguous"
eq "$(jget killers)$(jget unmatched)" '[][]' "K: it is neither a killer nor unmatched"
run try tests/amb.test.sh "$AMBX" 'echo "  FAIL: x (a) (b)"; echo "  FAIL: w"' amb
eq "$(jget verdict)" killed "K: a real killer next to an ambiguous label keeps the kill"
eq "$(jget killers)" '["w"]' "K: the exact label is the killer"
eq "$(jget ambiguous)" '["x (a) (b)"]' "K: the ambiguous label is still listed"
eq "$(jget via_detail)" '[]' "K: an exact kill is not via_detail"
run try tests/amb.test.sh "$AMBX" 'echo "  FAIL: x (a) (b)"; echo "  FAIL: brand new"' amb
eq "$(jget verdict)" killed "K: an unmatched label next to an ambiguous one keeps the kill"
run try tests/amb.test.sh "$AMBX" 'echo "  FAIL: w (why)"' amb
eq "$(jget killers)" '["w"]' "K: a single prefix match is the killer"
eq "$(jget via_detail)" '["w"]' "K: and is listed in via_detail"
run try tests/amb.test.sh "$AMBX" 'echo "  FAIL: w"; echo "  FAIL: w (why)"' amb
eq "$(jget killers)" '["w"]' "K: two failed lines that map to one killer list it once"
eq "$(jget via_detail)" '[]' "K: an exact match beats the prefix rule for via_detail"
clean K

echo "M. code mutants, sample, targeted, reports"
mk M
ops_of(){ python3 -c 'import json,sys
print(",".join(sorted({json.loads(l)["op"] for l in sys.stdin if l.strip()})))'; }
run mutants bin/s.sh; rc_is 0 "M1: mutants bin/s.sh succeeds"; printf '%s\n' "$OUT" > "$T/m-s.jsonl"
run mutants bin/p.py; rc_is 0 "M1: mutants bin/p.py succeeds"; printf '%s\n' "$OUT" > "$T/m-p.jsonl"
eq "$(ops_of <"$T/m-s.jsonl")" andor,compare,delete,exit,negate "M1: bin/s.sh has every operator"
eq "$(ops_of <"$T/m-p.jsonl")" andor,compare,delete,exit,negate "M1: bin/p.py has every operator"
M1=$(python3 - "$SRC/.scripts/test-audit" "$T" <<'PY'
import json, subprocess, sys
sys.path.insert(0, sys.argv[1])
import mutators
t, res = sys.argv[2], {}
for name, lang, path in (("s", "bash", "bin/s.sh"), ("p", "py", "bin/p.py")):
    text = open(f"{t}/repo/{path}").read()
    ms = [json.loads(l) for l in open(f"{t}/m-{name}.jsonl") if l.strip()]
    ok = len(ms) > 0
    for m in ms:
        new = mutators.apply(text, m)
        if new is None:
            ok = False
        elif lang == "py":
            try:
                compile(new, path, "exec")
            except SyntaxError:
                ok = False
        else:
            ok = ok and subprocess.run(["bash", "-n"], input=new.encode(), capture_output=True).returncode == 0
    res[name + "_valid"] = ok
    res[name + "_inert"] = [m["context"] for m in ms if m["context"].lstrip().startswith("#") or m["context"] == "exit 0"]
print(json.dumps(res))
PY
)
mget(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$M1" "$1"; }
eq "$(mget s_valid)" true "M1: every bin/s.sh mutant, applied, passes bash -n"
eq "$(mget p_valid)" true "M1: every bin/p.py mutant, applied, compiles"
eq "$(mget s_inert)" '[]' "M1: none sits on the comment line or inside the heredoc"
run mutants bin/loop.sh
run mutants bin/esc.py
rc_is 0 "M1: mutants on a file with an invalid escape sequence succeeds"
eq "$ERR" "" "M1: and prints nothing on stderr (no SyntaxWarning per mutant)"
[ -n "$OUT" ] && _pass "M1: and still lists its mutants" || _fail "M1: and still lists its mutants"
run mutants bin/loop.sh
eq "$(printf '%s\n' "$OUT" | python3 -c 'import json,sys
print(json.dumps([json.loads(l)["context"] for l in sys.stdin if l.strip() and json.loads(l)["op"]=="negate"]))')" '["while [ \"$count\" -lt 3 ]; do"]' "M1: while and until over read get no negate mutant, another while still does"

run plan
rc_is 2 "M2: plan without an inventory exits 2"
has "run inventory first" "M2: and says so" "$ERR"
run inventory s s2
rc_is 0 "M2: inventory s s2 succeeds"
mkdir -p "$T/state2"; cp "$T/state/meta.json" "$T/state/inventory.jsonl" "$T/state2/"
run plan
rc_is 0 "M2: plan succeeds"
has "| bin/s.sh | s | 13 | 13 |" "M2: bin/s.sh has 13 valid mutants, all sampled" "$OUT"
has "| bin/p.py | s2 | 9 | 9 |" "M2: bin/p.py has 9 valid mutants, all sampled" "$OUT"
has "total: 22 mutants, ~" "M2: the output has a total line" "$OUT"
before=$(cksum <"$T/state/sample.jsonl")
run plan
eq "$(cksum <"$T/state/sample.jsonl")" "$before" "M2: a second plan keeps the frozen sample"
run --state "$T/state2" plan
cmp -s "$T/state/sample.jsonl" "$T/state2/sample.jsonl" && _pass "M2: the same seed in a fresh state writes an identical sample" || _fail "M2: the same seed in a fresh state writes an identical sample"
eq "$(python3 -c 'import json,sys
print(",".join(sorted({json.loads(l)["op"] for l in open(sys.argv[1]) if json.loads(l)["file"]=="bin/s.sh"})))' "$T/state/sample.jsonl")" andor,compare,delete,exit,negate "M2: every operator of bin/s.sh is in its sample"
head -1 "$T/state2/sample.jsonl" > "$T/one.jsonl" && cp "$T/one.jsonl" "$T/state2/sample.jsonl"
run --state "$T/state2" plan
eq "$(wc -l <"$T/state2/sample.jsonl" | tr -d ' ')" 1 "M2: plan never rewrites a frozen sample"

run sample
rc_is 0 "M4: sample succeeds"
has "[sample] bin/s.sh: 13/13 (killed 6, survived 7, inconclusive 0, baseline-red 0)" "M4: bin/s.sh progress line" "$OUT"
has "[sample] bin/p.py: 9/9 (killed 6, survived 3, inconclusive 0, baseline-red 0)" "M4: bin/p.py progress line" "$OUT"
has "remaining: 0" "M4: nothing remains" "$OUT"
M4=$(python3 - "$T/state" <<'PY'
import json, sys
st = sys.argv[1]
rows = [json.loads(l) for l in open(st + "/sample.jsonl")]
recs = [json.loads(l) for l in open(st + "/runs-sample.jsonl")]
print(json.dumps({"n": len(recs), "covered": sorted(r["id"] for r in recs) == sorted(r["id"] for r in rows),
                  "survivor_attempts": sorted({r["attempts"] for r in recs if r["verdict"] == "survived"}),
                  "killed_attempts": sorted({r["attempts"] for r in recs if r["verdict"] == "killed"})}))
PY
)
m4get(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$M4" "$1"; }
eq "$(m4get n)" 22 "M4: one record per sampled mutant"
eq "$(m4get covered)" true "M4: every sampled mutant has a final record"
eq "$(m4get survivor_attempts)" '[2]' "M4: every survivor ran a second time"
eq "$(m4get killed_attempts)" '[1]' "M4: a first-run kill does not rerun"
lines=$(wc -l <"$T/state/runs-sample.jsonl" | tr -d ' ')
run sample
has "remaining: 0" "M4: a second sample has nothing remaining" "$OUT"
eq "$(wc -l <"$T/state/runs-sample.jsonl" | tr -d ' ')" "$lines" "M4: and adds no record"
lockf -k "$T/state/sample.lock" sleep 4 &
for i in $(seq 1 50); do lockf -k -t 0 "$T/state/sample.lock" true 2>/dev/null; [ $? -eq 75 ] && break; sleep 0.1; done
run sample
rc_is 2 "M4: a second sample on the same state is refused"
has "another sample run holds $T/state" "M4: the refusal names the state" "$ERR"
wait
run --state "$T/state0" sample --sample-from "$T/state" --max-minutes 0
has "remaining: 22" "M4: --max-minutes 0 reports everything as remaining" "$OUT"
[ ! -e "$T/state0/runs-sample.jsonl" ] && _pass "M4: and runs nothing" || _fail "M4: and runs nothing"

run report --section kills
has "| bin/s.sh | 13 | 6 | 0 | 7 | 0 | 0 | 0 | 0 | 46.2% |" "M5: the bin/s.sh row has the exact counts and rate" "$OUT"
has "| bin/p.py | 9 | 6 | 0 | 3 | 0 | 0 | 0 | 0 | 66.7% |" "M5: the bin/p.py row has the exact counts and rate" "$OUT"
has "| s | greet says hello | 3 |" "M5: greet's assertion killed three mutants" "$OUT"
has "| s | scratch dir exists at <tmp> | 0 | - |" "M5: an assertion that killed nothing is listed" "$OUT"
has "| s2 | p.py doubles #2 | 6 |" "M5: the repeated label kills as its own row" "$OUT"
run report --section gaps
uncov=$(grep -n 'echo never-called' "$T/repo/bin/s.sh" | cut -d: -f1)
has "| bin/s.sh:$uncov | delete | echo never-called → : |" "M5: the uncovered line's mutant is a gap" "$OUT"
has "| compare | -n → -z |" "M5: the uncovered comparison is a gap" "$OUT"
lacks "echo hello" "M5: a killed mutant is not a gap" "$OUT"

python3 - "$T/targeted.jsonl" "$T/bad.jsonl" <<'PY'
import json, sys
ADD = '$(( $1 + $2 ))'
def c(name, suite, labels, claim, dup, muts):
    return {"candidate": name, "suite": suite, "labels": labels, "claim": claim, "duplicate_of": dup,
            "safety": False, "mutants": muts}
def m(file, find, replace):
    return {"file": file, "find": find, "replace": replace}
rows = [
    c("s:11-11", "s", ["add returns the sum"], "duplicate", ["s2::add handles a one"], [m("bin/s.sh", ADD, '$(( $1 - $2 ))')]),
    c("s2:11-11", "s2", ["add handles a one"], "duplicate", ["s::add returns the sum"], [m("bin/s.sh", ADD, '$(( $1 + $2 + ($1 < 2) ))')]),
    c("s2:13-13", "s2", ["p.py doubles #2"], "duplicate", ["s2::p.py doubles"], [m("bin/p.py", "x * 2", "x * 3")]),
    c("s:15-15", "s", ["greet says hello"], "other", [], [m("bin/s.sh", "echo hello", "echo goodbye")]),
    c("s:14-14", "s", ["flag is set"], "other", [], [m("bin/s.sh", "echo hello", "echo hallo")]),
    c("solo", "s", ["add returns the sum"], "other", [], [m("bin/s.sh", ADD, '$(( $1 - $2 ))')]),
]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
open(sys.argv[2], "w").write(json.dumps(c("bad:ambig", "s", [], "other", [], [m("bin/s.sh", "echo", "echo x")])) + "\n")
PY
run targeted "$T/bad.jsonl"
rc_is 2 "M6: a find that occurs several times exits 2"
has "candidate bad:ambig" "M6: naming its candidate" "$ERR"
run targeted "$T/targeted.jsonl"
rc_is 0 "M6: targeted succeeds"
has "remaining: 0" "M6: nothing remains" "$OUT"
tl=$(wc -l <"$T/state/runs-targeted.jsonl" | tr -d ' ')
run targeted "$T/targeted.jsonl"
eq "$(wc -l <"$T/state/runs-targeted.jsonl" | tr -d ' ')" "$tl" "M6: a second targeted run repeats nothing"
run report --section targeted
row(){ printf '%s\n' "$OUT" | grep -F "$1"; }
has "| evidenced |" "M6: a candidate with another killer in its suite is evidenced" "$(row '| s2:13-13 |')"
has "| unique |" "M6: a candidate that alone kills its mutant is unique" "$(row '| s:15-15 |')"
has "| mis-targeted |" "M6: a candidate that does not kill its mutant is mis-targeted" "$(row '| s:14-14 |')"
has "| evidenced |" "M6: a cross-suite duplicate is evidenced by the other suite" "$(row '| s:11-11 |')"
has "s2::add handles a one" "M6: and the second killer is s2's" "$(row '| s:11-11 |')"
has "| unique |" "M6: the same mutant without the duplicate claim is unique" "$(row '| solo |')"
lacks "s2::" "M6: s2 runs only because of the duplicate claim" "$(row '| solo |')"
has "* attributed through failure detail (R8)" "M6: the report carries the R8 footnote" "$OUT"

first=$("${GIT[@]}" -C "$T/repo" rev-parse HEAD)
# The second commit does three things: inserts a line under the shebang of s.sh, deletes the
# covered `return 0` line of flag(), and drops the greet check from s.test.sh (so the mutants
# only that check killed are lost).
python3 - "$T/repo" <<'PY'
import sys
r = sys.argv[1]
p = r + "/bin/s.sh"
lines = open(p).read().split("\n")
lines.insert(1, "# touched")
open(p, "w").write("\n".join(l for l in lines if l != "  return 0"))
p = r + "/tests/s.test.sh"
kept = [l for l in open(p).read().split("\n") if not l.startswith('check "greet says hello"')]
open(p, "w").write("\n".join(kept))
PY
"${GIT[@]}" -C "$T/repo" commit -q -am "second"
second=$("${GIT[@]}" -C "$T/repo" rev-parse HEAD)
run --ref "$second" mutants bin/s.sh
printf '%s\n' "$OUT" > "$T/m2-s.jsonl"
M3=$(python3 - "$T/m-s.jsonl" "$T/m2-s.jsonl" <<'PY'
import json, sys
a = {m["id"]: m for m in map(json.loads, filter(str.strip, open(sys.argv[1])))}
b = {m["id"]: m for m in map(json.loads, filter(str.strip, open(sys.argv[2])))}
print(json.dumps({"gone": sorted(a[i]["op"] + ":" + a[i]["before"] for i in set(a) - set(b)),
                  "new": sorted(set(b) - set(a)), "kept": len(set(a) & set(b))}))
PY
)
m3get(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$M3" "$1"; }
eq "$(m3get gone)" '["delete:return 0", "exit:return 0"]' "M3: only the mutants on the deleted line are gone"
eq "$(m3get new)" '[]' "M3: the line inserted at the top adds no mutant and renames none"
eq "$(m3get kept)" 11 "M3: every mutant on an unchanged line keeps its id"
run --state "$T/state3" --ref "$second" sample --sample-from "$T/state" --only bin/s.sh
rc_is 0 "M3: sample from the first state on the second commit succeeds"
has "[sample] bin/s.sh: 13/13 (killed 3, survived 8, inconclusive 0, baseline-red 0)" "M3: the progress line" "$OUT"
eq "$(python3 -c 'import json,sys
print(sorted(r["before"] for r in map(json.loads, open(sys.argv[1])) if r["verdict"]=="stale"))' "$T/state3/runs-sample.jsonl")" "['return 0', 'return 0']" "M3: the deleted line's mutants are stale, not survived"

run --state "$T/state3" report --section kills --compare "$T/state" --kind code
lostids=$(python3 - "$T/state" <<'PY'
import json, sys
recs = [json.loads(l) for l in open(sys.argv[1] + "/runs-sample.jsonl")]
print(" ".join(r["id"] for r in recs if r["verdict"] == "killed" and r["file"] == "bin/s.sh" and r["killers"] == ["s::greet says hello"]))
PY
)
rc_is 1 "M7: a comparison with lost kills exits 1 after printing both lists"
has "lost: 3" "M7: the three mutants only the removed check killed are lost" "$OUT"
for id in $lostids; do has "- $id bin/s.sh" "M7: $id is listed as lost" "$OUT"; done
has "not run: 0" "M7: nothing the first state killed is unrun on the selected files" "$OUT"
lacks "bin/p.py" "M7: bin/p.py, never rerun here, is not listed" "$OUT"
tids=$(python3 -c 'import json,sys
print(" ".join(json.loads(l)["id"] for l in open(sys.argv[1])))' "$T/state/runs-targeted.jsonl")
for id in $tids; do lacks "$id" "M7: targeted mutant $id is not in a code comparison" "$OUT"; done
run --state "$T/state3" report --section kills --compare "$T/state" --kind code --only bin/s.sh bin/p.py
rc_is 1 "M7: a comparison with unrun kills exits 1"
has "not run: 6" "M7: --only adds bin/p.py, whose six kills were not run" "$OUT"
eq "$(printf '%s\n' "$OUT" | grep -c 'bin/p.py')" 6 "M7: all six are listed"
run --state "$T/state3" report --section kills --compare "$T/state" --kind targeted
rc_is 0 "M7: a comparison with nothing lost or unrun exits 0"
has "lost: 0" "M7: a targeted comparison selects no files here" "$OUT"
run --state "$T/state3" report --section kills --compare "$T/state"
rc_is 2 "M7: --compare without --kind exits 2"

# M9: --killed-in re-runs only what the before state killed (R33 d). $first is the commit that
# state measured; $second dropped the greet check.
# stateK disagrees with $T/state, the sample source, on two mutants of bin/s.sh: one it killed is
# inconclusive here, and one it left alive is killed here. The selection must follow stateK.
mkdir -p "$T/stateK"; cp "$T/state/runs-sample.jsonl" "$T/stateK/"
python3 - "$T/stateK/runs-sample.jsonl" <<'PY'
import json, sys
p = sys.argv[1]
recs = [json.loads(l) for l in open(p)]
s = [r for r in recs if r["file"] == "bin/s.sh"]
next(r for r in s if r["verdict"] == "killed")["verdict"] = "inconclusive"
g = next(r for r in s if r["verdict"] == "survived")
g["verdict"], g["killers"] = "killed", ["s::x"]
open(p, "w").write("".join(json.dumps(r) + "\n" for r in recs))
PY
run --state "$T/state9" --ref "$first" sample --sample-from "$T/state" --killed-in "$T/stateK" --only bin/s.sh
rc_is 0 "M9: sample --killed-in succeeds"
has "[sample] bin/s.sh: 6/6 (killed 5, survived 1, inconclusive 0, baseline-red 0)" "M9: the six bin/s.sh mutants stateK killed ran, one of them no longer dies" "$OUT"
has "remaining: 0" "M9: remaining counts only the selected mutants" "$OUT"
eq "$(python3 - "$T/stateK" "$T/state9" <<'PY'
import json, sys
k = {}
for l in open(sys.argv[1] + "/runs-sample.jsonl"):
    r = json.loads(l); k[r["id"]] = r
ran = [json.loads(l)["id"] for l in open(sys.argv[2] + "/runs-sample.jsonl")]
want = sorted(i for i, r in k.items() if r["verdict"] == "killed" and r["file"] == "bin/s.sh")
print(sorted(ran) == want, len(ran))
PY
)" "True 6" "M9: the selection follows --killed-in, not --sample-from; survived, inconclusive and bin/p.py mutants are neither run nor recorded"
run --state "$T/state9" --ref "$first" sample --sample-from "$T/state" --killed-in "$T/stateK" --only bin/s.sh
has "remaining: 0" "M9: a second run has nothing remaining" "$OUT"
eq "$(wc -l <"$T/state9/runs-sample.jsonl" | tr -d ' ')" 6 "M9: and adds no record"

run --state "$T/state10" --ref "$second" sample --sample-from "$T/state" --killed-in "$T/state" --only bin/s.sh
rc_is 0 "M9: the killed mutants re-run on the commit that dropped the greet check"
run --state "$T/state10" report --section kills --compare "$T/state" --kind code
has "lost: 3" "M9: the three mutants only the removed check killed still fail the compare" "$OUT"
for id in $lostids; do has "- $id bin/s.sh" "M9: $id is listed as lost" "$OUT"; done
has "not run: 0" "M9: and every killed mutant of the selection was run" "$OUT"

run --state "$T/state11" --ref "$first" sample --sample-from "$T/state" --killed-in "$T/state"
rc_is 0 "M9: the killed mutants re-run on the unchanged commit"
has "remaining: 0" "M9: nothing remains" "$OUT"
eq "$(wc -l <"$T/state11/runs-sample.jsonl" | tr -d ' ')" 12 "M9: exactly the twelve killed mutants of both files ran"
run --state "$T/state11" report --section kills --compare "$T/state" --kind code
rc_is 0 "M9: a clean comparison exits 0"
has "lost: 0" "M9: a mutant still killed after the commit is not lost" "$OUT"
has "not run: 0" "M9: and none is unrun" "$OUT"

run --state "$T/state12" --ref "$first" sample --sample-from "$T/state" --killed-in "$T/state0"
rc_is 2 "M9: --killed-in on a state without sample runs exits 2"
has "$T/state0 has no sample runs" "M9: the refusal names the state" "$ERR"
[ ! -e "$T/state12/runs-sample.jsonl" ] && [ ! -e "$T/state12/meta.json" ] && _pass "M9: and writes nothing, not even meta.json" || _fail "M9: and writes nothing, not even meta.json"

# M8: the targeted records of the M6 run, with a hand-written inventory that fixes the ranking.
mkdir -p "$T/state8"; cp "$T/state/meta.json" "$T/state/runs-targeted.jsonl" "$T/state8/"
python3 - "$T/state8/inventory.jsonl" <<'PY'
import json, sys
rows = [{"suite": "s", "seconds": 100, "assertions": 4,
         "labels": ["add returns the sum", "flag is set", "greet says hello", "scratch dir exists at <tmp>"]},
        {"suite": "s2", "seconds": 80, "assertions": 4,
         "labels": ["add handles a one", "p.py doubles", "p.py doubles #2", "add handles zero"]}]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
TAB=$(printf '\t')
{
  echo "suite${TAB}test${TAB}labels${TAB}kind${TAB}duplicate_of${TAB}verdict${TAB}merge_with${TAB}evidence${TAB}safety${TAB}note"
  echo "s${TAB}11-11${TAB}add returns the sum${TAB}duplicate${TAB}s2:11-11${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}A"
  echo "s${TAB}14-14${TAB}flag is set${TAB}wording${TAB}-${TAB}delete${TAB}-${TAB}class${TAB}yes${TAB}class evidence on a safety rule"
  echo "s${TAB}15-15${TAB}greet says hello${TAB}duplicate${TAB}-${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}unique, not evidenced"
  echo "s${TAB}16-17${TAB}scratch dir exists at <tmp>${TAB}behaviour${TAB}-${TAB}keep${TAB}-${TAB}class${TAB}no${TAB}kept"
  echo "s2${TAB}11-11${TAB}add handles a one${TAB}duplicate${TAB}s:11-11${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}B"
  echo "s2${TAB}12-12${TAB}p.py doubles${TAB}wording${TAB}-${TAB}delete${TAB}-${TAB}class${TAB}no${TAB}W"
  echo "s2${TAB}13-13${TAB}p.py doubles #2${TAB}duplicate${TAB}s2:12-12${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}D"
  echo "s2${TAB}14-14${TAB}add handles zero${TAB}duplicate${TAB}s:11-11${TAB}delete${TAB}-${TAB}class${TAB}no${TAB}a duplicate with class evidence"
} > "$T/classification.tsv"
mid(){ python3 -c 'import json,sys
print(next(r["id"] for r in map(json.loads, open(sys.argv[1])) if r["candidate"]==sys.argv[2]))' "$T/state8/runs-targeted.jsonl" "$1"; }
run --state "$T/state8" accept "$T/classification.tsv" "$T/targeted.jsonl"
rc_is 0 "M8: accept succeeds"
printf '%s\n' "$OUT" | grep '^| s' | sed 's/ | [0-9.]* | / | /' > "$T/accept.out"
want=$(cat <<EOF
| s:11-11 | accepted |
| s:14-14 | rejected: class evidence in a safety suite |
| s:15-15 | rejected: not evidenced |
| s2:11-11 | rejected: would leave $(mid s:11-11) without a killer |
| s2:12-12 | accepted |
| s2:13-13 | rejected: would leave $(mid s2:13-13) without a killer |
| s2:14-14 | rejected: duplicate needs targeted evidence |
EOF
)
eq "$(cat "$T/accept.out")" "$want" "M8: A is accepted, B rejected over A's mutant, W accepted, D rejected over its own"
clean M

echo "N. survivor rerun, R8 in the reports and in acceptance"
mk N
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
row = {"id": "flaky0000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on",
       "after": 'FLAG=on; [ "$(wc -l < "$AUDIT_MARKERS/s.ran")" -ge 3 ] && FLAG=off',
       "suite": "s", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
PY
run sample --sample-from "$T/crafted"
rc_is 0 "N: a hand-written sample runs"
has "[sample] bin/s.sh: 1/1 (killed 1, survived 0, inconclusive 0, baseline-red 0)" "N: a mutant only its second run kills is a kill" "$OUT"
eq "$(python3 -c 'import json,sys
r=json.loads(open(sys.argv[1]).read().strip()); print(r["verdict"], r["flaky"], r["attempts"])' "$T/state/runs-sample.jsonl")" "killed True 2" "N: it is recorded killed, flaky, after two attempts"
run report --section kills
has "| bin/s.sh | 1 | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 100.0% |" "N: the kills report counts it under flaky as well" "$OUT"
run --state "$T/stateN2" sample --sample-from "$T/crafted" --killed-in "$T/state"
has "[sample] bin/s.sh: 1/1 (killed 1, survived 0, inconclusive 0, baseline-red 0)" "N: --killed-in selects a flaky kill" "$OUT"
clean N

mk O
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
row = {"id": "redmut000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on", "after": ":",
       "suite": "red", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
PY
run sample --sample-from "$T/crafted"
has "[sample] bin/s.sh: 0/1 (killed 0, survived 0, inconclusive 0, baseline-red 1)" "O: a mutant of a red suite is neither killed nor survived" "$OUT"
eq "$(runs red)" 1 "O: only the red baseline ran"
run report --section kills
has "| bin/s.sh | 1 | 0 | 0 | 0 | 0 | 1 | 0 | 0 | - |" "O: it is counted as baseline-red, with no kill rate" "$OUT"
clean O

mk P
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
row = {"id": "retry0000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on", "after": ":",
       "suite": "s", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
PY
: > "$T/markers/red-now"
run sample --sample-from "$T/crafted"
has "remaining: 1" "P: a mutant of a red suite stays remaining after the session" "$OUT"
rm "$T/markers/red-now"
run sample --sample-from "$T/crafted"
has "[sample] bin/s.sh: 1/1 (killed 1, survived 0, inconclusive 0, baseline-red 0)" "P: the next session runs it once the suite is green" "$OUT"
has "remaining: 0" "P: and nothing remains" "$OUT"
eq "$(python3 -c 'import json,sys
print([r["verdict"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "['baseline-red', 'killed']" "P: the red record is kept and the later record wins"
run report --section kills
has "| bin/s.sh | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 100.0% |" "P: baseline-red counts only while no other record exists" "$OUT"
clean P

mkdir -p "$T/stateR"
python3 - "$T/stateR" "$T/repo" "$SRC/.scripts/test-audit" "$T/r-manifest.jsonl" <<'PY'
import json, sys
st, repo, mod, manifest = sys.argv[1:5]
sys.path.insert(0, mod)
import mutators
text = open(repo + "/bin/s.sh").read()
def rec(kind, cand, labels, killers, via, amb, find, replace):
    m = mutators.targeted_mutant("bin/s.sh", text, find, replace)[0]
    r = {"id": m["id"], "kind": kind, "file": "bin/s.sh", "op": m["op"], "line": m["line"], "before": m["before"],
         "after": m["after"], "suite": "s", "verdict": "killed", "killers": killers, "unmatched": [],
         "ambiguous": amb, "via_detail": via, "suites": {"s": "killed"}, "flaky": False, "attempts": 1, "seconds": 0.1}
    if cand:
        r.update(candidate=cand, claim="other", labels=labels)
    return r
t = [rec("targeted", "s:1-1", ["s::t1"], ["s::t1"], [], ["s::t2"], "echo hello", "echo a"),
     rec("targeted", "s:2-2", ["s::t3"], ["s::t3", "s::t4"], ["s::t4"], [], "echo hello", "echo b")]
open(st + "/runs-targeted.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in t))
c = [rec("code", None, [], ["s::t1"], ["s::t1"], [], "echo hello", "echo c"),
     rec("code", None, [], ["s::t1"], [], [], "echo hello", "echo d")]
open(st + "/runs-sample.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in c))
entries = [{"candidate": "s:1-1", "suite": "s", "labels": ["t1"], "claim": "other", "mutants": [{"file": "bin/s.sh", "find": "echo hello", "replace": "echo a"}]},
           {"candidate": "s:2-2", "suite": "s", "labels": ["t3"], "claim": "other", "mutants": [{"file": "bin/s.sh", "find": "echo hello", "replace": "echo b"}]}]
open(manifest, "w").write("".join(json.dumps(e) + "\n" for e in entries))
open(st + "/inventory.jsonl", "w").write(json.dumps({"suite": "s", "seconds": None, "assertions": None, "labels": ["t1", "t3"]}) + "\n")
PY
run --state "$T/stateR" report --section targeted
has "| s::t3; s::t4* |" "N: a killer attributed through failure detail is starred" "$OUT"
lacks "s::t1*" "N: an exact killer is not starred" "$OUT"
has "* attributed through failure detail (R8)" "N: the footnote is printed" "$OUT"
run --state "$T/stateR" report --section kills
has "| bin/s.sh | 2 | 2 | 0 | 0 | 0 | 0 | 0 | 1 | 100.0% |" "N: the kills report counts kills that have a via_detail killer" "$OUT"
{
  echo "suite${TAB}test${TAB}labels${TAB}kind${TAB}duplicate_of${TAB}verdict${TAB}merge_with${TAB}evidence${TAB}safety${TAB}note"
  echo "s${TAB}1-1${TAB}t1${TAB}duplicate${TAB}-${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}other killer is ambiguous"
  echo "s${TAB}2-2${TAB}t3${TAB}duplicate${TAB}-${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}other killer is via detail"
} > "$T/r-class.tsv"
run --state "$T/stateR" accept "$T/r-class.tsv" "$T/r-manifest.jsonl"
has "| s:1-1 | 0.0 | rejected: not evidenced |" "N: an ambiguous label never counts as another killer" "$OUT"
has "| s:2-2 | 0.0 | accepted |" "N: a killer attributed through failure detail counts" "$OUT"
echo "Q. fix round 1: compare, loaders, accept inputs, plan inventory, targeted pre-flight, dirty copy"
mk Q
TAB=$(printf '\t')
mkrec(){ python3 - "$@" <<'PY'
import json, sys
st, name, rid, file, verdict = sys.argv[1:6]
r = {"id": rid, "kind": "code", "file": file, "op": "delete", "line": 3, "before": "b", "after": ":", "suite": "s",
     "verdict": verdict, "killers": ["s::x"] if verdict == "killed" else [], "unmatched": [], "ambiguous": [],
     "via_detail": [], "suites": {"s": verdict}, "flaky": False, "attempts": 1, "seconds": 0.1}
import os
os.makedirs(st, exist_ok=True)
open(st + "/runs-sample.jsonl", "a").write(json.dumps(r) + "\n")
PY
}
mkrec "$T/cmpA" a xxxxxxxxxxx1 f.sh killed
mkrec "$T/cmpB" b xxxxxxxxxxx1 f.sh baseline-red
mkrec "$T/cmpB" b yyyyyyyyyyy1 g.sh survived
run --state "$T/cmpB" report --section kills --compare "$T/cmpA" --kind code --only f.sh
has "lost: 0" "Q1: a baseline-red record is not a lost kill" "$OUT"
rc_is 1 "Q1: a comparison with an unrun kill exits 1"
has "not run: 1" "Q1: it counts as not run" "$OUT"
run --state "$T/cmpB" report --section kills --compare "$T/cmpA" --kind code
has "not run: 0" "Q1: a baseline-red record does not add its file to the selection" "$OUT"

# Q2: a duplicate claim whose loader suite (s) is red in the first session
python3 - "$T/dup.jsonl" <<'PY'
import json, sys
e = {"candidate": "s2:11-11", "suite": "s2", "labels": ["add handles a one"], "claim": "duplicate",
     "duplicate_of": ["s::add returns the sum"], "safety": False,
     "mutants": [{"file": "bin/s.sh", "find": "$(( $1 + $2 ))", "replace": "$(( $1 - $2 ))"}]}
open(sys.argv[1], "w").write(json.dumps(e) + "\n")
PY
: > "$T/markers/red-now"
run targeted "$T/dup.jsonl"
has "remaining: 1" "Q2: a record with a red loader suite is not final" "$OUT"
run report --section targeted
has "| s2:11-11 | inconclusive |" "Q2: its own-label kill is not enough while a loader suite had no verdict" "$OUT"
rm "$T/markers/red-now"
run targeted "$T/dup.jsonl"
has "remaining: 0" "Q2: the next run retries it" "$OUT"
run report --section targeted
has "| s2:11-11 | evidenced |" "Q2: and the loader suite's kill then makes it evidenced" "$OUT"
eq "$(wc -l <"$T/state/runs-targeted.jsonl" | tr -d ' ')" 2 "Q2: both records are kept"

# Q3 and Q6: accept refuses bad classification input
mkdir -p "$T/stateA"; cp "$T/state8/inventory.jsonl" "$T/stateA/inventory.jsonl" 2>/dev/null
python3 - "$T/stateA/inventory.jsonl" <<'PY'
import json, sys
rows = [{"suite": "s", "seconds": 100, "assertions": 4, "labels": ["add returns the sum", "t2"]},
        {"suite": "s2", "seconds": 80, "assertions": 4, "labels": ["add handles a one"]}]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
: > "$T/empty.jsonl"
HDR="suite${TAB}test${TAB}labels${TAB}kind${TAB}duplicate_of${TAB}verdict${TAB}merge_with${TAB}evidence${TAB}safety${TAB}note"
{ echo "$HDR"; echo "s${TAB}1-1${TAB}t 2${TAB}wording${TAB}-${TAB}delete${TAB}-${TAB}class${TAB}no${TAB}x"; } > "$T/c1.tsv"
run --state "$T/stateA" accept "$T/c1.tsv" "$T/empty.jsonl"
rc_is 2 "Q3: a label the suite does not have exits 2"
has "row s:1-1" "Q3: naming the row" "$ERR"
has "'t 2'" "Q3: and the label" "$ERR"
{ echo "$HDR"; echo "s${TAB}1-1${TAB}t2${TAB}duplicate${TAB}s2::no such${TAB}delete${TAB}-${TAB}targeted${TAB}no${TAB}x"; } > "$T/c2.tsv"
run --state "$T/stateA" accept "$T/c2.tsv" "$T/empty.jsonl"
rc_is 2 "Q3: a duplicate_of label the suite does not have exits 2"
has "'no such'" "Q3: naming it" "$ERR"
{ echo "$HDR"; echo "s${TAB}1-1${TAB}t2${TAB}wording${TAB}-${TAB}delete${TAB}-${TAB}maybe${TAB}no${TAB}x"; } > "$T/c3.tsv"
run --state "$T/stateA" accept "$T/c3.tsv" "$T/empty.jsonl"
rc_is 2 "Q6: an evidence value other than class or targeted exits 2"
has "row s:1-1" "Q6: naming the row" "$ERR"

# Q4: plan and the inventory
mk QP
run inventory s
run plan
rc_is 2 "Q4: a partial inventory is refused"
has "inventory incomplete: s2" "Q4: naming the missing suite" "$ERR"
[ ! -e "$T/state/sample.jsonl" ] && _pass "Q4: and nothing is frozen" || _fail "Q4: and nothing is frozen"
mkdir "$T/subj"
printf 'bin/s.sh\tbash\town\n' > "$T/subj/s.tsv"
printf 'bin/s.sh\tbash\t-\nbin/esc.py\tpy\t-\n' > "$T/subj/s2.tsv"
printf 'bin/loop.sh\tbash\town\n' > "$T/subj/gated.tsv"
printf 'bin/p.py\tpy\town\n' > "$T/subj/red.tsv"
run inventory gated red
run --subjects "$T/subj" plan
rc_is 0 "Q4: a complete inventory plans"
has "| bin/loop.sh | gated | - | 0 |" "Q4: a gated suite keeps its dash row" "$OUT"
has "| bin/esc.py | - | - | 0 |" "Q4: a file no suite owns keeps its dash row" "$OUT"
has "copy-red: bin/p.py" "Q4: a red suite's file is listed as copy-red" "$OUT"
has "total: 13 mutants" "Q4: only the green suite's file is sampled" "$OUT"
eq "$(grep -c 'bin/p.py' "$T/state/sample.jsonl")" 0 "Q4: the copy-red file has no sample rows"

# Q4b: a subjects directory that contradicts itself, or is not there, is refused
mk QS
bad_subjects(){ # bad_subjects <name> <file>:<row>...  builds $T/<name> and reads it
  local d="$T/$1"; shift; mkdir "$d"
  local spec; for spec in "$@"; do printf "${spec#*:}\n" >> "$d/${spec%%:*}.tsv"; done
  run --subjects "$d" mutants bin/s.sh
}
bad_subjects bad-lang 'a:bin/s.sh\tbash\town' 'b:bin/s.sh\tzsh\t-'
rc_is 2 "Q4: two suite files giving one file two langs are refused"
has "b.tsv:1: bin/s.sh is zsh here and bash in another subject file" "Q4: naming the file and both langs" "$ERR"
bad_subjects bad-own 'a:bin/s.sh\tbash\town' 'b:bin/s.sh\tbash\town'
rc_is 2 "Q4: two suite files both owning one file are refused"
has "b.tsv:1: bin/s.sh is owned by a and b" "Q4: naming the file and both owners" "$ERR"
bad_subjects bad-role 'a:bin/s.sh\tbash\tmine'
rc_is 2 "Q4: a role outside the four is refused"
has "a.tsv:1: want file, lang, role" "Q4: naming the row" "$ERR"
bad_subjects bad-cols 'a:# a comment' 'a:bin/s.sh\tbash'
rc_is 2 "Q4: a row without three fields is refused"
has "a.tsv:2: want file, lang, role" "Q4: naming its line" "$ERR"
run --subjects "$T/no-such-dir" mutants bin/s.sh
rc_is 2 "Q4: an explicit subjects directory that does not exist is refused"
has "missing subjects directory: $T/no-such-dir" "Q4: naming it" "$ERR"

# Q7: targeted checks every candidate before the first run
mk QT
python3 - "$T" <<'PY'
import json, sys
t = sys.argv[1]
def c(name, suite):
    return json.dumps({"candidate": name, "suite": suite, "labels": [], "claim": "other",
                       "mutants": [{"file": "bin/s.sh", "find": "echo hello", "replace": "echo hallo"}]}) + "\n"
open(t + "/t-gated.jsonl", "w").write(c("good", "s") + c("bad:gated", "gated"))
open(t + "/t-none.jsonl", "w").write(c("good", "s") + c("bad:none", "nosuch"))
open(t + "/t-red.jsonl", "w").write(c("good", "s") + c("bad:red", "red"))
PY
run targeted "$T/t-gated.jsonl"
rc_is 2 "Q7: a gated own suite exits 2 before the first run"
has "candidate bad:gated" "Q7: naming its candidate" "$ERR"
eq "$(runs s)" 0 "Q7: the earlier good candidate did not run"
run targeted "$T/t-none.jsonl"
rc_is 2 "Q7: a missing own suite exits 2"
has "candidate bad:none" "Q7: naming its candidate" "$ERR"
run inventory red
run targeted "$T/t-red.jsonl"
rc_is 2 "Q7: a copy-red own suite exits 2"
has "candidate bad:red" "Q7: naming its candidate" "$ERR"
eq "$(runs s)" 0 "Q7: nothing ran"

# Q8: a mutant whose run writes into the copy
mk Q8
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
def row(i, after):
    return {"id": i, "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7, "context": "  FLAG=on",
            "occurrence": 0, "col": 2, "before": "FLAG=on", "after": after, "suite": "s", "valid": 2}
rows = [row("dirty000001", 'FLAG=on; touch "$here/../stray"'),
        row("dirty000002", 'FLAG=on; [ -e "$here/../stray" ] && FLAG=off')]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
run sample --sample-from "$T/crafted"
eq "$(python3 -c 'import json,sys
print([r["verdict"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "['survived', 'survived']" "Q8: the next mutant runs in a clean copy and its baseline still holds"
clean Q8

# Q9: a duplicate candidate whose loader suite is red in the inventory is refused before it runs
mk Q9
: > "$T/markers/red-now"
run inventory s s2
rm "$T/markers/red-now"
before=$(runs s)
run targeted "$ROOT/Q/dup.jsonl"
rc_is 2 "Q9: a duplicate candidate with a red loader suite exits 2"
has "candidate s2:11-11" "Q9: naming its candidate" "$ERR"
has "loader suite s" "Q9: and the red loader suite" "$ERR"
eq "$(runs s)" "$before" "Q9: nothing ran after the inventory"

# Q10: a mutant whose run deletes the copy's .git, then the copy itself
mk Q10
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
def row(i, after):
    return {"id": i, "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7, "context": "  FLAG=on",
            "occurrence": 0, "col": 2, "before": "FLAG=on", "after": after, "suite": "s", "valid": 3}
rows = [row("nogit0000001", 'FLAG=on; mv "$here/../.git" "$here/../.gitaway"'),
        row("nocopy000001", 'FLAG=on; mv "$(dirname "$here")" "$(dirname "$here")-gone"'),
        row("after0000001", 'FLAG=on; :')]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
run sample --sample-from "$T/crafted"
rc_is 0 "Q10: a mutant that deletes the copy does not stop the run"
eq "$(python3 -c 'import json,sys
print([r["verdict"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "['survived', 'survived', 'survived']" "Q10: the mutants after the damage run in a clean copy, none is stale"
eq "$(python3 -c 'import json,sys
print([r["attempts"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "[2, 2, 2]" "Q10: a survivor whose copy was deleted still gets its second run, in a fresh copy"

# Q11: a suite run under a mutant leaves a stray file in the copy; the next suite must not meet it
mk Q11
mkdir -p "$T/repo/bin"
printf '#!/usr/bin/env bash\nres_on() { RES=on; }\nres_off() { RES=off; }\n' > "$T/repo/bin/res.sh"
for n in a b; do
  {
    printf '#!/usr/bin/env bash\nset -u\nhere=$(cd "$(dirname "$0")" && pwd)\n. "$here/../bin/res.sh"\n'
    printf 'pass=0; fail=0\nok(){ echo "  PASS: $1"; pass=$((pass+1)); }\nbad(){ echo "  FAIL: $1"; fail=$((fail+1)); }\n'
    printf 'check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; fi; }\n'
    if [ "$n" = a ]; then
      printf 'res_on\ncheck "res is on" "$RES" on\n'
    else
      printf 'check "no stray file" "$([ -e "$here/../stray" ] && echo stray || echo none)" none\nres_off\ncheck "res is off" "$RES" off\n'
    fi
    printf 'echo "RESULT: $pass passed, $fail failed"\n[ "$fail" -eq 0 ]\n'
  } > "$T/repo/tests/res-$n.test.sh"
  chmod 755 "$T/repo/tests/res-$n.test.sh"
done
printf 'bin/res.sh\tbash\town\n' > "$T/repo/subjects/res-a.tsv"
printf 'bin/res.sh\tbash\t-\n' > "$T/repo/subjects/res-b.tsv"
"${GIT[@]}" -C "$T/repo" add -A
"${GIT[@]}" -C "$T/repo" commit -q -m residue
python3 - "$T/res.jsonl" <<'PY'
import json, sys
e = {"candidate": "res-a:1-1", "suite": "res-a", "labels": ["res is on"], "claim": "duplicate",
     "duplicate_of": ["res-b::res is off"], "safety": False,
     "mutants": [{"file": "bin/res.sh", "find": "RES=on", "replace": 'RES=on; touch "$here/../stray"'}]}
open(sys.argv[1], "w").write(json.dumps(e) + "\n")
PY
run targeted "$T/res.jsonl"
rc_is 0 "Q11: a mutant that makes its own suite write into the copy runs"
eq "$(python3 -c 'import json,sys
print([r["suites"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-targeted.jsonl")" "[{'res-a': 'survived', 'res-b': 'survived'}]" "Q11: the next suite runs in a clean copy: it survives the mutant instead of failing on the stray file"
clean Q11

# Q12: a baseline that leaves a stray file in the copy does not reach the mutated run of its suite
mk Q12
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" "$T/repo/tests/s.test.sh" <<'PY'
import json, sys
row = {"id": "base00000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on", "after": "FLAG=on; :",
       "suite": "s", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
t = open(sys.argv[2]).read()
t = t.replace('bad "forced red"\n', 'bad "forced red"\n[ -e "$here/../stray" ] && bad "stray present at start"\n', 1)
t = t.replace('echo "RESULT:', 'echo residue > "$here/../stray"\necho "RESULT:', 1)
open(sys.argv[2], "w").write(t)
PY
"${GIT[@]}" -C "$T/repo" add -A
"${GIT[@]}" -C "$T/repo" commit -q -m residue
run sample --sample-from "$T/crafted"
eq "$(python3 -c 'import json,sys
print([r["verdict"] for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "['survived']" "Q12: the mutated run starts clean, so a behaviour-neutral mutant survives"

# Q13: inventory runs every suite in a fresh copy: s leaves a stray file that would fail s2
mk Q13
python3 - "$T/repo/tests/s.test.sh" "$T/repo/tests/s2.test.sh" <<'PY'
import sys
s, s2 = sys.argv[1:]
t = open(s).read()
open(s, "w").write(t.replace('echo "RESULT:', 'echo residue > "$here/../stray"\necho "RESULT:', 1))
t = open(s2).read()
open(s2, "w").write(t.replace('\ncheck "add handles a one"', '\n[ -e "$here/../stray" ] && bad "stray present at start"\ncheck "add handles a one"', 1))
PY
"${GIT[@]}" -C "$T/repo" add -A
"${GIT[@]}" -C "$T/repo" commit -q -m residue
run inventory s s2
rc_is 0 "Q13: inventory runs"
eq "$(python3 -c 'import json,sys
print({r["suite"]: (r["rc"], r["failed"]) for r in map(json.loads, open(sys.argv[1]))})' "$T/state/inventory.jsonl")" "{'s': (0, 0), 's2': (0, 0)}" "Q13: the second suite is green, not failed by the first one's residue"
clean Q13

# Q14-Q27: a run never sees what an earlier run left in its copy, wherever the residue lives, and a
# suite that tampers with its copy cannot hang or escape the harness. Every run gets a copy built
# for it. residue <s> <s2> makes suite s run the first snippet and s2 the second, both just before
# their RESULT line, and commits. The harness runs under perl's alarm, so a regression that blocks
# fails the case instead of hanging the suite.
audb(){
  perl -e 'alarm 90; exec @ARGV' "$AUDIT" --repo "$T/repo" --state "$T/state" --copy-root "$T/copies" --lock "$T/lock" \
    --probe-dir "$T/ro" --subjects "$T/repo/subjects" "$@"
}
runb(){ OUT=$(audb "$@" 2>"$T/err"); RC=$?; ERR=$(<"$T/err"); }
residue(){
  python3 - "$T/repo/tests/s.test.sh" "$T/repo/tests/s2.test.sh" "$1" "$2" <<'PY'
import sys
s, s2, first, second = sys.argv[1:]
for path, snippet in ((s, first), (s2, second)):
    t = open(path).read()
    open(path, "w").write(t.replace('echo "RESULT:', snippet + '\necho "RESULT:', 1))
PY
  "${GIT[@]}" -C "$T/repo" add -A
  "${GIT[@]}" -C "$T/repo" commit -q -m residue
}
suite_failed(){ python3 -c 'import json,sys
print({r["suite"]: (r["rc"], r["failed"]) for r in map(json.loads, open(sys.argv[1]))})' "$T/state/inventory.jsonl"; }
# residue_case <case> <what> <s plants> <s2 checks>: s2 must find none of it
residue_case(){
  mk "$1"
  residue "$3" "$4"
  runb inventory s s2
  rc_is 0 "$1: the run finishes after $2"
  eq "$(suite_failed)" "{'s': (0, 0), 's2': (0, 0)}" "$1: the next run does not meet $2"
}
G='git -C "$here/.."'
residue_case Q14 "a branch" "$G branch residue" "[ -n \"\$($G branch --list residue)\" ] && bad 'branch present at start'"
residue_case Q15 "a tag" "$G tag residue" "[ -n \"\$($G tag --list residue)\" ] && bad 'tag present at start'"
residue_case Q16 "a stash" 'echo change >> "$here/../docs/rules.md"; git -C "$here/.." -c user.name=x -c user.email=x@x stash push -q' \
  "[ -n \"\$($G stash list)\" ] && bad 'stash present at start'"
residue_case Q17 "an empty directory" 'mkdir "$here/../emptydir"' '[ -d "$here/../emptydir" ] && bad "empty directory present at start"'
residue_case Q18 "an executable pre-commit hook" \
  'mkdir -p "$here/../.git/hooks"; printf "#!/bin/sh\nexit 1\n" > "$here/../.git/hooks/pre-commit"; chmod +x "$here/../.git/hooks/pre-commit"' \
  '[ -e "$here/../.git/hooks/pre-commit" ] && bad "pre-commit hook present at start"'
residue_case Q19 "an exclude rule" 'mkdir -p "$here/../.git/info"; echo "bin/" >> "$here/../.git/info/exclude"' \
  '[ -e "$here/../.git/info/exclude" ] && bad "exclude rule present at start"'
residue_case Q20 "an assume-unchanged flag, which only changes .git/index" "$G update-index --assume-unchanged bin/s.sh" \
  "[ \"\$($G ls-files -v bin/s.sh | cut -c1)\" = h ] && bad 'assume-unchanged flag present at start'"
residue_case Q21 "a skip-worktree flag" "$G update-index --skip-worktree docs/rules.md" \
  "[ \"\$($G ls-files -v docs/rules.md | cut -c1)\" = S ] && bad 'skip-worktree flag present at start'"
residue_case Q22 "a changed directory mode" 'chmod 750 "$here/../bin"' \
  '[ "$(stat -f %Lp "$here/../bin" 2>/dev/null || stat -c %a "$here/../bin")" = 750 ] && bad "bin mode changed at start"'
residue_case Q23 "a fifo in place of .git/config" 'rm -f "$here/../.git/config"; mkfifo "$here/../.git/config"' \
  "[ -p \"\$here/../.git/config\" ] && bad 'config fifo present at start'; $G status >/dev/null 2>&1 || bad 'git does not work at start'"
residue_case Q24 "a fifo in place of .git/index" 'rm -f "$here/../.git/index"; mkfifo "$here/../.git/index"' \
  "[ -p \"\$here/../.git/index\" ] && bad 'index fifo present at start'; $G status >/dev/null 2>&1 || bad 'git does not work at start'"

# Q25: a mutant's run replaces the mutated file with a fifo, with a symlink to a file outside the copy,
# and a copy's directory with a symlink to a directory outside: no write goes through any of them,
# the harness neither blocks nor fails, and the next run starts clean
mk Q25
mkdir -p "$T/crafted" "$T/markers/outdir"
printf 'outside\n' > "$T/markers/outside"
printf 'kept\n' > "$T/markers/outdir/keep"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
def row(i, after):
    return {"id": i, "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7, "context": "  FLAG=on",
            "occurrence": 0, "col": 2, "before": "FLAG=on", "after": after, "suite": "s", "valid": 4}
rows = [row("symlnk000001", 'FLAG=on; rm -f "$here/../bin/s.sh"; ln -s "$AUDIT_MARKERS/outside" "$here/../bin/s.sh"'),
        row("fifo00000001", 'FLAG=on; rm -f "$here/../bin/s.sh"; mkfifo "$here/../bin/s.sh"'),
        row("dirlnk000001", 'FLAG=on; mv "$(dirname "$here")" "$(dirname "$here")-gone"; ln -s "$AUDIT_MARKERS/outdir" "$(dirname "$here")"'),
        row("after0000001", 'FLAG=on; :')]
open(sys.argv[1], "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
runb sample --sample-from "$T/crafted"
rc_is 0 "Q25: a run that replaces the mutated file with a fifo, or a copy directory with a symlink, does not block or fail the harness"
eq "$(<"$T/markers/outside")" "outside" "Q25: a mutated file replaced by a symlink is never written through to its target"
eq "$(<"$T/markers/outdir/keep")" "kept" "Q25: a copy directory replaced by a symlink leaves its target alone"
lacks "copy left behind" "Q25: and is replaced by a real copy: the symlink is unlinked, not reported as a copy that cannot be removed" "$ERR"
eq "$(python3 -c 'import json,sys
print([(r["verdict"], r["attempts"]) for r in map(json.loads, open(sys.argv[1]))])' "$T/state/runs-sample.jsonl")" "[('survived', 2), ('survived', 2), ('survived', 2), ('survived', 2)]" "Q25: every mutant, and its second run, ran in a clean copy"

# Q26: the copy a run gets is the same copy at the same path, with the same HEAD, for the baseline
# and for each mutant run, so nothing a suite prints about its root tells the runs apart
mk Q26
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
row = {"id": "same00000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on", "after": "FLAG=on; :",
       "suite": "s", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
PY
residue 'pwd -P >> "$AUDIT_MARKERS/roots"; git -C "$here/.." rev-parse HEAD >> "$AUDIT_MARKERS/heads"' ''
runb sample --sample-from "$T/crafted"
rc_is 0 "Q26: the sample runs"
eq "$(wc -l < "$T/markers/roots" | tr -d ' ')" 3 "Q26: the baseline, the mutant run and its second run all ran"
eq "$(sort -u "$T/markers/roots" | wc -l | tr -d ' ')" 1 "Q26: every run's copy is at the same path"
eq "$(sort -u "$T/markers/heads" | wc -l | tr -d ' ')" 1 "Q26: and has the same HEAD, which a copy built at another second would not without pinned dates"
eq "$(python3 - "$SRC/.scripts/test-audit" "$T/repo" "$T/copies2" <<'PY'
import subprocess, sys, time
sys.path.insert(0, sys.argv[1])
import audit
sha = subprocess.check_output(["git", "-C", sys.argv[2], "rev-parse", "HEAD"], text=True).strip()
head = lambda c: subprocess.check_output(["git", "-C", str(c), "rev-parse", "HEAD"], text=True).strip()
first = audit.build_copy(sys.argv[2], sha, sys.argv[3], "x")
a = head(first)
time.sleep(1.2)
second = audit.build_copy(sys.argv[2], sha, sys.argv[3], "x")
print(first == second and a == head(second))
audit.SESSION.cleanup()
PY
)" True "Q26: a copy built a second later at the same path has the same HEAD: the commit dates are pinned"

# Q27: a try run starts its mutated run from a fresh copy, not from the copy its baseline wrote into
mk Q27
python3 - "$T/repo/tests/s.test.sh" <<'PY'
import sys
path = sys.argv[1]
t = open(path).read()
t = t.replace('bad "forced red"\n', 'bad "forced red"\n[ -e "$here/../stray" ] && bad "stray present at start"\n', 1)
t = t.replace('echo "RESULT:', 'echo residue > "$here/../stray"\necho "RESULT:', 1)
open(path, "w").write(t)
PY
"${GIT[@]}" -C "$T/repo" add -A
"${GIT[@]}" -C "$T/repo" commit -q -m residue
run try bin/s.sh 'FLAG=on' 'FLAG=on; :' s
rc_is 0 "Q27: try runs"
eq "$(jget verdict)" survived "Q27: a behaviour-neutral mutant survives, so the baseline's stray file did not reach the mutated run"

# Q28: make_writable never follows a link, even where a check made before the chmod would say the
# path is a directory: the link under the copy points at a directory outside it, whose modes stay
mk Q28
eq "$(python3 - "$SRC/.scripts/test-audit" "$T/mw" <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
import audit
base = sys.argv[2]
os.makedirs(base + "/out/sub")
os.makedirs(base + "/copy/a/b")
os.symlink(base + "/out", base + "/copy/a/link")
os.chmod(base + "/out", 0o751)
os.chmod(base + "/out/sub", 0o750)
os.chmod(base + "/copy/a/b", 0)
os.path.islink = lambda path: False
audit.make_writable(base + "/copy")
print(oct(os.stat(base + "/out").st_mode & 0o777), oct(os.stat(base + "/out/sub").st_mode & 0o777), oct(os.stat(base + "/copy/a/b").st_mode & 0o777))
PY
)" "0o751 0o750 0o700" "Q28: make_writable opens the directories below the copy and leaves a directory a link points to alone"

# Q29: a previous copy that cannot be removed or replaced stops the session with a message, not a traceback
mk Q29
mkdir -p "$T/crafted"
python3 - "$T/crafted/sample.jsonl" <<'PY'
import json, sys
row = {"id": "stuck0000001", "kind": "code", "file": "bin/s.sh", "op": "delete", "line": 7,
       "context": "  FLAG=on", "occurrence": 0, "col": 2, "before": "FLAG=on",
       "after": 'FLAG=on; chmod 600 "$(dirname "$(dirname "$here")")"', "suite": "s", "valid": 1}
open(sys.argv[1], "w").write(json.dumps(row) + "\n")
PY
runb sample --sample-from "$T/crafted"
chmod 755 "$T/copies"
rc_is 2 "Q29: a copy root a mutant made unsearchable ends the run with the harness's exit 2"
has "cannot replace the previous copy at" "Q29: and says so" "$ERR"
lacks "Traceback" "Q29: instead of a traceback" "$ERR"

# Q30: tar stops reading two records past the end-of-archive marker, before the padding git archive
# writes after it. Piped, a git that tar outran (the machine under load) wrote that padding into a
# closed pipe and exited 141 without a word, and the session died with "cannot archive". The stub
# git writes through what tar reads, waits, then writes the rest; every other command is git's. It adds a
# record of padding, since git writes none when the content happens to end where a record does.
mk Q30
mkdir -p "$T/gitstub"
cat > "$T/gitstub/git" <<'STUB'
#!/usr/bin/env bash
[ "${3:-}" = archive ] || exec "$REAL_GIT" "$@"
"$REAL_GIT" "$@" | python3 -c '
import os, sys, time
data = sys.stdin.buffer.read() + bytes(10240)
cut = -(-len(data.rstrip(b"\0")) // 512) * 512 + 1024
out = sys.stdout.buffer
out.write(data[:cut]); out.flush()
time.sleep(1)
if data[cut:]:
    open(os.environ["AUDIT_MARKERS"] + "/split", "w").close()
try:
    out.write(data[cut:]); out.flush()
except BrokenPipeError:
    os._exit(141)
'
STUB
chmod 755 "$T/gitstub/git"
REAL_GIT=$(command -v git); export REAL_GIT
oldpath=$PATH; PATH="$T/gitstub:$PATH"
run inventory s
PATH=$oldpath
rc_is 0 "Q30: a git archive still writing its padding after tar has stopped reading builds the copy"
[ -e "$T/markers/split" ] && _pass "Q30: the stub held back padding past what tar reads" || _fail "Q30: the stub held back padding past what tar reads"
eq "$(suite_failed)" "{'s': (0, 0)}" "Q30: and the suite runs green in that copy"

echo "R. rule mutants"
mk R
TAB=$(printf '\t')
cat > "$T/pinsuite.sh" <<'EOS'
#!/usr/bin/env bash
X=docs/other.md
need claude-code.md 'don'"'"'t stop' "label one"
need_flat global.md 'wrapped text' \
  "continued label"
need_in "$X" 'in another file' "label \`three\`"
EOS
run pins "$T/pinsuite.sh"
rc_is 0 "R1: pins succeeds"
want=$(printf 'p3\t.chezmoitemplates/agents/claude-code.md\tdon'"'"'t stop\t?\t-\tlabel one\np4\t.chezmoitemplates/agents/global.md\twrapped text\t?\t-\tcontinued label\np6\tdocs/other.md\tin another file\t?\t-\tlabel `three`')
eq "$OUT" "$want" "R1: one row per call, with the files, anchors and labels resolved"
printf '#!/bin/sh\n\nneed_in "$UNSET" %s %s\n' "'x'" '"y"' > "$T/unset.sh"
run pins "$T/unset.sh"
rc_is 1 "R1: an argument that cannot be resolved exits 1"
has "line 3" "R1: naming the line" "$ERR"
printf '#!/bin/sh\n\n[ -f x ] && need_in "$R" %s %s\n' "'y'" '"z"' > "$T/stray.sh"
run pins "$T/stray.sh"
rc_is 1 "R1: a call that is not at the start of its line exits 1"
has "line 3" "R1: naming the line" "$ERR"
printf 'if need claude-code.md %s %s; then :; fi\n' "'x'" '"y"' > "$T/stray2.sh"
run pins "$T/stray2.sh"
rc_is 1 "R1: a call after if exits 1"
printf 'echo "need claude-code.md" # need_flat x\nneed claude-code.md %s %s\n' "'x'" '"y"' > "$T/quoted.sh"
run pins "$T/quoted.sh"
eq "$OUT" "p2${TAB}.chezmoitemplates/agents/claude-code.md${TAB}x${TAB}?${TAB}-${TAB}y" "R1: the helper names in a quoted string or a comment are not calls"
run pins "$T/repo/tests/pins.test.sh"
eq "$OUT" "p$(grep -n '^need_in "\$R"' "$T/repo/tests/pins.test.sh" | cut -d: -f1)${TAB}docs/rules.md${TAB}Never push, delete or merge without asking.${TAB}?${TAB}-${TAB}the confirm rule asks first" "R1: the helper definitions are not calls"
# The suite that was measured: Task 13 replaced the live file's pins with rule checks. Its text at
# 523a95d is the fixture pins/agent-instructions-523a95d.txt, so no git history is needed.
PHASE1="$FIX/pins/agent-instructions-523a95d.txt"
run pins "$PHASE1"
rc_is 0 "R1: the phase 1 suite's pins all resolve"
eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" "$(grep -cE '^(need|need_flat|need_in) ' "$PHASE1")" "R1: and none is dropped"

RU=$(python3 - "$SRC/.scripts/test-audit" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
import mutators, rules
flat = lambda t: " ".join(t.split())
text = "# Rules\n\n- **Confirm.** Never push, delete or merge\n  without asking. Keep notes.\n"
ms = rules.rule_mutants("docs/rules.md", text, "R1", "Never push")
out = {"ops": sorted(m["op"] for m in ms)}
by = lambda op, item=None: [m for m in ms if m["op"] == op and (item is None or m["item"] == item)][0]
res = lambda m: flat(mutators.apply(text, m))
out["delete"] = res(by("delete-sentence"))
out["weaken"] = res(by("weaken"))
out["drop"] = {m["item"]: res(m) for m in ms if m["op"] == "drop-item"}
out["wrapped"] = mutators.apply(text, by("drop-item", "merge")).split("\n")[2:4]
shifted = rules.rule_mutants("docs/rules.md", "intro\n\n" + text, "R1", "Never push")
out["ids"] = [m["id"] for m in ms] == [m["id"] for m in shifted] and [m["line"] for m in shifted] == [m["line"] + 2 for m in ms]
out["rules_differ"] = {m["id"] for m in ms}.isdisjoint(m["id"] for m in rules.rule_mutants("docs/rules.md", text, "R2", "Never push"))
out["missing"] = [rules.rule_mutants("f", text, "R1", "absent"), rules.anchor_found(text, "absent"), rules.anchor_found(text, "Never   push,\ndelete")]
label = rules.rule_mutants("f", "- **Sizing.** Size it. Never skip.\n", "R3", "**Sizing.**")
out["label"] = [(m["op"], m["item"], flat(mutators.apply("- **Sizing.** Size it. Never skip.\n", m))) for m in label]
only = "- **Sizing.** Size it.\n"
out["prefix"] = [flat(mutators.apply(only, m)) for m in rules.rule_mutants("f", only, "R4", "Size it") if m["op"] == "delete-sentence"]
many = "- Use a, b, c, d, e and f without fuss.\n"
out["cap"] = [m["item"] for m in rules.rule_mutants("f", many, "R5", "Use a") if m["op"] == "drop-item"]
three = "- Keep `x. y`, `z`, or `w`; must stay.\n"
out["three"] = [(m["op"], m["item"]) for m in rules.rule_mutants("f", three, "R6", "Keep")]
words = "Every case must hold, only once, and never twice, not `must`. Always check.\n"
out["words"] = [(m["item"], flat(mutators.apply(words, m))) for m in rules.rule_mutants("f", words, "R7", "Every case") if m["op"] == "weaken"]
def flatten_all(text, anchor, op, rid="X"):
    return [flat(mutators.apply(text, m)) for m in rules.rule_mutants("f", text, rid, anchor) if m["op"] == op]
def drops(text, anchor):
    ms, info = rules.rule_plan("f", text, "X", anchor)
    return {m["item"]: flat(mutators.apply(text, m)) for m in ms if m["op"] == "drop-item"}, info["unparsed"]
p224 = "- Specs and plans are never deleted, pruned or gitignored, except material that must go on security or legal grounds (secrets, PII, customer data; rotate anything exposed).\n"
out["p224"] = drops(p224, "Specs and plans")
out["p271"] = drops("- `a`, `b`, `c` and `d` are declared unsandboxed in `x`.\n", "`a`")
tab = "| `sp-standard` | integration, debugging, scoped review, fix rounds, plan-run controllers, merges |\n"
d, _ = drops(tab, "integration, debugging")
out["table"] = [list(d), [v.count("|") for v in d.values()]]
out["sub"] = drops("- Skip `x`, `y` and `z` (red, green, blue), never twice.\n", "Skip")
out["unparsed"] = drops("- Keep one canonical spec, referenced by repository and path, preferably as a forge link and never as a bare path.\n", "Keep one canonical spec")
out["para"] = flatten_all("**Roles.** A. B.\n", "**Roles.**", "delete-sentence")
out["lead"] = flatten_all("- **Lead** before x. Y.\n", "before x", "delete-sentence")
out["lead_last"] = flatten_all("- **Lead** before x.\n", "before x", "delete-sentence")
bs = "- **Never store** secrets, keys, tokens.\n"
out["bold_weaken"] = flatten_all(bs, "secrets", "weaken")
out["bold_drop"] = list(drops(bs, "secrets")[0])
out["fronted"] = [drops("- It dispatches the work; if `wt` fails, it stops and tells Michael.\n", "It dispatches"),
                  drops("- When it rains, we stay and read.\n", "When it rains"),
                  drops("- Before you push, run the tests and lint.\n", "Before you push")]
out["fronted_list"] = drops("- If it fails, drop `a`, `b` and `c`.\n", "If it fails")
out["walk_when"] = drops("- It sends work at the checkpoints and when genuinely stuck, sending the artifact and its constraints, never its reasoning.\n", "It sends work")
out["colon_later"] = drops("- Needs the escape: `op`, and writes: `init`, `clone`, `config`, or a new branch.\n", "Needs the escape")
out["bold_period"] = flatten_all("- **Lead**. A. B.\n", "**Lead**.", "delete-sentence")
out["interior_bad"] = drops("- Keep a, b is c, d.\n", "Keep")
out["walk_stop"] = list(drops("- Specs are never old files, tmp old dirs, caches.\n", "Specs")[0])
out["bt_tail"] = list(drops("- Keep `a`, `b` and `c` files here.\n", "Keep")[0])
out["bracket_tail"] = drops("- Use (red, green, blue), `x`, `y`.\n", "Use")
out["label_weaken"] = flatten_all("- **Never push.** Keep notes.\n", "Keep notes", "weaken")
two = "- **A.** Keep notes.\n- **B.** Keep notes too.\n"
out["ambiguous"] = [rules.rule_mutants("f", two, "X", "Keep notes"), rules.rule_plan("f", two, "X", "Keep notes")[1]["ambiguous"], len(rules.rule_mutants("f", two, "X", "Keep notes too"))]
print(json.dumps(out))
PY
)
ruget(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$RU" "$1"; }
eq "$(ruget ops)" '["delete-sentence", "drop-item", "drop-item", "drop-item", "weaken"]' "R2: the anchor yields one deletion, one weakening and three item drops"
eq "$(ruget delete)" '# Rules - **Confirm.** Keep notes.' "R2: the deleted sentence leaves the label and the next sentence"
eq "$(ruget weaken)" '# Rules - **Confirm.** Prefer not to push, delete or merge without asking. Keep notes.' "R2: Never becomes Prefer not to"
eq "$(ruget drop)" '{"push": "# Rules - **Confirm.** Never delete or merge without asking. Keep notes.", "delete": "# Rules - **Confirm.** Never push or merge without asking. Keep notes.", "merge": "# Rules - **Confirm.** Never push, delete without asking. Keep notes."}' "R2: each item drop reads as the list without it, across the wrapped line"
eq "$(ruget wrapped)" '["- **Confirm.** Never push, delete", "  without asking. Keep notes."]' "R2: a drop keeps the block's wrapped layout"
eq "$(ruget ids)" true "R2: ids and lines survive text added above the block"
eq "$(ruget rules_differ)" true "R2: the same change under another rule id has another id"
eq "$(ruget missing)" '[[], false, true]' "R2: a missing anchor yields no mutants, a re-wrapped one is found"
eq "$(ruget label)" '[["delete-sentence", "Size it.", "- **Sizing.** Never skip."], ["delete-sentence", "Never skip.", "- **Sizing.** Size it."], ["weaken", "Never", "- **Sizing.** Size it. Prefer not to skip."]]' "R2: an anchor on the label covers every sentence of the block"
eq "$(ruget prefix)" '["- **Sizing.**"]' "R2: deleting the only sentence keeps the bullet marker and label"
eq "$(ruget cap)" '["a", "c", "d", "f"]' "R2: a six-item list gives four drops, spread over it"
eq "$(ruget three)" '[["delete-sentence", "Keep `x. y`, `z`, or `w`; must stay."], ["weaken", "must"], ["drop-item", "`x. y`"], ["drop-item", "`z`"], ["drop-item", "`w`"]]' "R2: a Keep ... list of backtick items drops each item; clauses split at semicolons"
eq "$(ruget words)" '[["Every", "Most case must hold, only once, and never twice, not `must`. Always check."], ["must", "Every case should hold, only once, and never twice, not `must`. Always check."], ["only", "Every case must hold, mostly once, and never twice, not `must`. Always check."], ["never", "Every case must hold, only once, and preferably not twice, not `must`. Always check."]]' "R2: weakening takes the table's words one occurrence each, skipping code"
eq "$(ruget p224)" '[{"deleted": "- Specs and plans are never pruned or gitignored, except material that must go on security or legal grounds (secrets, PII, customer data; rotate anything exposed).", "pruned": "- Specs and plans are never deleted or gitignored, except material that must go on security or legal grounds (secrets, PII, customer data; rotate anything exposed).", "gitignored": "- Specs and plans are never deleted, pruned, except material that must go on security or legal grounds (secrets, PII, customer data; rotate anything exposed)."}, 0]' "R2: a predicate and a negation are not list items: deleted, pruned and gitignored are dropped one by one, the brackets stay balanced"
eq "$(ruget p271)" '[{"`a`": "- `b`, `c` and `d` are declared unsandboxed in `x`.", "`b`": "- `a`, `c` and `d` are declared unsandboxed in `x`.", "`c`": "- `a`, `b` and `d` are declared unsandboxed in `x`.", "`d`": "- `a`, `b`, `c` are declared unsandboxed in `x`."}, 0]' "R2: a list of backticked names ending in a verb drops only the names"
eq "$(ruget table)" '[["integration", "scoped review", "fix rounds", "merges"], [3, 3, 3, 3]]' "R2: a table row keeps its pipes, and the four picks are real items"
eq "$(ruget sub)" '[{"`x`": "- Skip `y` and `z` (red, green, blue), never twice.", "`y`": "- Skip `x` and `z` (red, green, blue), never twice.", "`z`": "- Skip `x`, `y` (red, green, blue), never twice."}, 0]' "R2: a parenthesised sub-list is skipped, never one item of the outer list"
eq "$(ruget unparsed)" '[{}, 1]' "R2: a list that cannot be read gives no drop-item mutant and is counted as unparsed"
eq "$(ruget para)" '["**Roles.** B.", "**Roles.** A."]' "R2: a paragraph's bold label stays when a sentence is deleted"
eq "$(ruget lead)" '["- **Lead** Y."]' "R2: a bold lead phrase stays, the rest of its sentence goes"
eq "$(ruget lead_last)" '["- **Lead**"]' "R2: and when it is the last sentence"
eq "$(ruget bold_weaken)" '["- **Prefer not to store** secrets, keys, tokens."]' "R2: a strength word inside a bold lead phrase is still weakened"
eq "$(ruget bold_drop)" '["secrets", "keys", "tokens"]' "R2: and its list is still read"
eq "$(ruget fronted)" '[[{}, 0], [{}, 0], [{}, 0]]' "R2: a fronted if, when or before clause is not the first item of a list (the p248 shape and its repros)"
eq "$(ruget fronted_list)" '[{"`a`": "- If it fails, drop `b` and `c`.", "`b`": "- If it fails, drop `a` and `c`.", "`c`": "- If it fails, drop `a`, `b`."}, 0]' "R2: a real list after a fronted clause is still dropped item by item"
eq "$(ruget walk_when)" '[{}, 1]' "R2: a first item that would start at a subordinator makes the list unparsed"
eq "$(ruget colon_later)" '[{"`init`": "- Needs the escape: `op`, and writes: `clone`, `config`, or a new branch.", "`clone`": "- Needs the escape: `op`, and writes: `init`, `config`, or a new branch.", "`config`": "- Needs the escape: `op`, and writes: `init`, `clone`, or a new branch.", "a new branch": "- Needs the escape: `op`, and writes: `init`, `clone`, `config`."}, 0]' "R2: a list introduced by a colon in a later segment is read from the colon"
eq "$(ruget bold_period)" '["- **Lead**. B.", "- **Lead**. A."]' "R2: a bold lead followed by a period outside the asterisks stays"
eq "$(ruget interior_bad)" '[{}, 1]' "R2: an item that holds a copula makes the list unparsed"
eq "$(ruget walk_stop)" '["old files", "tmp old dirs", "caches"]' "R2: the first item stops at a negation however many words the next item has"
eq "$(ruget bt_tail)" '["`a`", "`b`", "`c`"]' "R2: a backticked name ends the last item, the words after it are not part of it"
eq "$(ruget bracket_tail)" '[{}, 1]' "R2: an item that would cut a bracket in half makes the list unparsed"
eq "$(ruget label_weaken)" '[]' "R2: the words of a bold label are never weakened"
eq "$(ruget ambiguous)" '[[], true, 1]' "R2: an anchor in two blocks gives no mutants and is ambiguous"
run rules --help
helptext=$(printf '%s' "$OUT" | tr '\n' ' ' | tr -s ' ')
has "paths inside the copy must use {copy}" "R3: the usage of --check-cmd says that file arguments are resolved against the harness's cwd" "$helptext"
printf 'R1\tdocs/rules.md\tNever push\tyes\t-\tconfirm\n' > "$T/rules.tsv"
run rules "$T/rules.tsv"
rc_is 0 "R3: rules with the exact pin succeeds"
run report --section rules
has "| R1 | yes | 5 | 5 | - |" "R3: the exact pin kills all five mutants" "$OUT"
cp -R "$T/state" "$T/stateP"
cat > "$T/check.sh" <<'EOS'
#!/usr/bin/env bash
grep -qF '**Confirm.**' "$1/docs/rules.md"
EOS
chmod 755 "$T/check.sh"
run --state "$T/stateC" rules --check-cmd "$T/check.sh {copy}" "$T/rules.tsv"
rc_is 0 "R3: rules with a check command succeeds"
run --state "$T/stateC" report --section rules
has "| R1 | yes | 5 | 0 |" "R3: a checker that only greps the label kills none" "$OUT"
eq "$(printf '%s\n' "$OUT" | grep -o 'drop-item:' | wc -l | tr -d ' ')" 3 "R3: and the report lists the three item drops" 
has "weaken:Never" "R3: and the weakening" "$OUT"
has "delete-sentence:Never push, delete or merge without asking." "R3: and the deletion" "$OUT"
run --state "$T/stateC" report --section rules --compare "$T/stateP" --kind rule
rc_is 1 "R3: a rule comparison with lost kills exits 1"
has "lost: 5" "R3: the checks state lost the five kills the pins made" "$OUT"
run --state "$T/stateC" report --section rules --compare "$T/stateP" --kind rule --only docs/rules.md
has "lost: 5" "R3: --only on the rule's file selects the same five" "$OUT"
has "not run: 0" "R3: and none is unrun" "$OUT"

cp "$T/check.sh" "$T/check2.sh"
run --state "$T/stateS" rules --check-cmd "$T/check2.sh {copy}" "$T/rules.tsv"
run --state "$T/stateS" rules --check-cmd "$T/check2.sh {copy} extra" "$T/rules.tsv"
rc_is 2 "R4: another check command string on the same state exits 2, the script unchanged"
echo '# changed' >> "$T/check.sh"
run --state "$T/stateC" rules --check-cmd "$T/check.sh {copy}" "$T/rules.tsv"
rc_is 2 "R4: an edited check script on the same state exits 2"
has "state is bound to another rule set or check; use another --state" "R4: naming the binding" "$ERR"
cp "$T/rules.tsv" "$T/rules2.tsv"; printf 'R2\tdocs/rules.md\tKeep notes\tno\t-\tnotes\n' >> "$T/rules2.tsv"
run rules "$T/rules2.tsv"
rc_is 2 "R4: another rule set on the same state exits 2"
has "state is bound to another rule set or check" "R4: naming the binding" "$ERR"
run --state "$T/stateN" rules "$T/rules.tsv"
run --state "$T/stateN" rules --check-cmd "$T/check.sh {copy}" "$T/rules.tsv"
rc_is 2 "R4: a state first used without a checker is bound to that"
printf 'R1\tdocs/rules.md\tNever push\tyes\t-\tconfirm\nR9\tdocs/rules.md\tabsent anchor\t?\t-\tnot there\n' > "$T/rules3.tsv"
run --state "$T/stateM" rules "$T/rules3.tsv"
rc_is 1 "R4: a rule whose anchor is absent exits 1"
has "missing: R9" "R4: naming it" "$OUT"
has "remaining: 0" "R4: after running the other rule" "$OUT"
run --state "$T/stateM" report --section rules
has "| R1 | yes | 5 | 5 | - |" "R4: the report keeps the found rule" "$OUT"
has "missing: R9" "R4: and lists the missing rule after it" "$OUT"
lacks "| R9 |" "R4: a missing rule has no row" "$OUT"

printf 'R7\tdocs/rules.md\tKeep notes\tno\t-\tin two blocks\nR8\tdocs/rules.md\tKeep one canonical spec\tno\t-\ta list that cannot be read\n' > "$T/rules4.tsv"
run --state "$T/stateA" rules "$T/rules4.tsv"
rc_is 1 "R4: an anchor in two blocks exits 1"
has "ambiguous: R7" "R4: naming it" "$OUT"
has "unparsed-list: R8" "R1: a list that cannot be read is named on stderr" "$ERR"
run --state "$T/stateA" report --section rules
has "ambiguous: R7" "R4: the report lists the ambiguous rule" "$OUT"
lacks "| R7 |" "R4: and gives it no row" "$OUT"
has "| R8 | no | 2 | 0 | " "R1: the unparsed rule still has its other mutants" "$OUT"
lacks "drop-item" "R1: but no drop-item mutant" "$OUT"
has "unparsed lists: 1 in 1 rules" "R1: the report counts the unparsed lists" "$OUT"
has "unparsed-list: R8 (1)" "R1: and names the rule" "$OUT"
printf 'G1\tdocs/gated.md\tNever x\tno\t-\tgated loader\n' > "$T/rules5.tsv"
run --state "$T/stateG" rules "$T/rules5.tsv"
rc_is 2 "R3: a rule whose only loader suite is gated exits 2"
has "no runnable suite loads docs/gated.md" "R3: naming the file" "$ERR"

# A rule whose anchor is found but whose block is only a label has no mutant: the gate fails closed.
printf '\n- **Empty.**\n' >> "$T/repo/docs/rules.md"
"${GIT[@]}" -C "$T/repo" add -A
"${GIT[@]}" -C "$T/repo" commit -q -m empty-rule
printf 'E1\tdocs/rules.md\tEmpty.\tno\t-\tonly a label\n' > "$T/rules6.tsv"
run --state "$T/stateE" --ref HEAD rules "$T/rules6.tsv"
rc_is 1 "R4: a rule whose anchor is found but yields no mutant exits 1"
has "no-mutants: E1" "R4: naming it" "$OUT"
lacks "missing: E1" "R4: it is not reported as missing" "$OUT"

cat > "$T/check3.sh" <<'EOS'
#!/usr/bin/env bash
grep -qF 'Never push, delete or merge' "$1/docs/rules.md" && echo "  PASS: rule R1"
EOS
chmod 755 "$T/check3.sh"
printf 'R1\tdocs/rules.md\tNever push\tyes\t-\tconfirm\n' > "$T/rules.tsv"
run --state "$T/stateI" rules --check-cmd "$T/check3.sh {copy}" "$T/rules.tsv"
has "[rules] R1: 5/5 (killed 0, survived 0, inconclusive 5, baseline-red 0)" "R3: a checker that printed assertions and then prints none is inconclusive, not killed" "$OUT"
OUT=$(cd "$T" && aud --state "$T/stateRel" rules --check-cmd "./check2.sh {copy}" "$T/rules.tsv" 2>"$T/err"); RC=$?; ERR=$(<"$T/err")
rc_is 0 "R3: a relative checker path runs"
has "[rules] R1: 5/5 (killed 0, survived 5, inconclusive 0, baseline-red 0)" "R3: as the file, not as a baseline failure" "$OUT"
run --state "$T/stateRel" rules --check-cmd "$T/check2.sh {copy}" "$T/rules.tsv"
rc_is 0 "R3: the same file by its absolute path binds to the same state"
has "remaining: 0" "R3: with nothing left to run" "$OUT"
run --state "$T/stateX" rules --check-cmd "no-such-checker {copy}" "$T/rules.tsv"
rc_is 2 "R3: a checker that is neither a file nor on PATH exits 2"

mk R5
printf 'R1\tdocs/rules.md\tNever push\tyes\t-\tconfirm\n' > "$T/rules.tsv"
: > "$T/markers/red-now"
run rules "$T/rules.tsv"
has "remaining: 5" "R5: mutants of a red suite stay remaining" "$OUT"
rm "$T/markers/red-now"
run rules "$T/rules.tsv"
has "remaining: 0" "R5: the next session runs them" "$OUT"
eq "$(python3 -c 'import json,sys
print(sorted({r["verdict"] for r in map(json.loads, open(sys.argv[1]))}), sum(1 for _ in open(sys.argv[1])))' "$T/state/runs-rules.jsonl")" "['baseline-red', 'killed'] 10" "R5: the red records are kept and the later records win"
run report --section rules
has "| R1 | yes | 5 | 5 | - |" "R5: the report counts the later kills" "$OUT"
clean R

U=$(python3 - "$AUDIT" "$ROOT/unit" "$FIX" <<'PY'
import contextlib, importlib.util, io, json, os, subprocess, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("audit", sys.argv[1])
a = importlib.util.module_from_spec(spec); spec.loader.exec_module(a)
root = Path(sys.argv[2]); root.mkdir()
out = {}
R = lambda passed, failed, rc=1: a.Run(rc, 0.1, False, passed, failed, "")
out["longest"] = list(a.attribute(R(["x", "x (a)", "w"], [], 0), R(["w", "q"], ["x (a) (b)"]))[1:])
out["unique_prefix"] = list(a.attribute(R(["x", "w"], [], 0), R(["w"], ["x (a) (b)"]))[1:])
st = a.Store(root / "state"); st.state.mkdir()
(st.state / "runs-k.jsonl").write_text('{"a": 1}\n{"a": 2')
out["torn"] = st.records("k")
(st.state / "runs-m.jsonl").write_text('{"a": \n{"a": 2}\n')
try:
    st.records("m"); out["middle"] = "parsed"
except ValueError:
    out["middle"] = "raised"
src = root / "src"; src.mkdir()
def vcs(*x, cwd=src):
    return subprocess.run(["git", "-c", "user.name=u", "-c", "user.email=u@l", "-c", "commit.gpgsign=false", *x],
                          cwd=cwd, check=True, capture_output=True)
vcs("init", "-q"); (src / "f").write_text("x"); vcs("add", "-A"); vcs("commit", "-q", "-m", "m")
sha = subprocess.run(["git", "rev-parse", "HEAD"], cwd=src, capture_output=True, text=True).stdout.strip()
tpl = root / "tpl"; (tpl / "hooks").mkdir(parents=True)
(tpl / "TEMPLATE_MARKER").write_text("t")
hook = tpl / "hooks" / "pre-commit"; hook.write_text("#!/bin/sh\nexit 1\n"); hook.chmod(0o755)
cfg = root / "gitconfig"
cfg.write_text("[init]\n\tdefaultBranch = trunk\n\ttemplateDir = %s\n[core]\n\thooksPath = %s\n" % (tpl, tpl / "hooks"))
os.environ["GIT_CONFIG_GLOBAL"] = str(cfg)
try:
    copy = a.build_copy(src, sha, root / "copies", "unit")
    out["copy"] = "built"
    out["template"] = "leaked" if (copy / ".git" / "TEMPLATE_MARKER").exists() else "clean"
    out["branch"] = subprocess.run(["git", "-C", str(copy), "symbolic-ref", "HEAD"], capture_output=True, text=True).stdout.strip()
except Exception as e:
    out["copy"] = "failed: %s" % e
a.SESSION.cleanup()
d = root / "stuck"; d.mkdir()
a.SESSION.copies.append(d)
a.shutil.rmtree = lambda *x, **k: None
err = io.StringIO()
with contextlib.redirect_stderr(err):
    a.SESSION.cleanup()
out["left"] = err.getvalue().strip()
(st.state / "runs-t.jsonl").write_text('{"a": 1}\n{"a":')
st.append("t", {"b": 2}); out["append_torn"] = st.records("t")
(st.state / "runs-v.jsonl").write_text('{"a": 1}')
st.append("v", {"b": 2}); out["append_whole"] = st.records("v")
out["longest_verdict"] = a.attribute(R(["x", "x (a)", "w"], [], 0), R(["w", "q"], ["x (a) (b)"]))[0]
mu = a.mutators
snip = "\n".join(['x=1', 'if [ "$a" = b ] && echo "a && b"; then # note && here', '  exit 0', 'fi',
                  'echo "exit 0"', 'while (( n < 3 )); do n=$((n + 1)); done'])
ms = mu.code_mutants("f.sh", snip, "bash")
out["snip"] = sorted("%d:%s:%s>%s" % (m["line"], m["op"], m["before"], m["after"]) for m in ms if m["op"] in ("andor", "exit", "compare"))
out["readloop"] = [m["line"] for m in mu.code_mutants("l.sh", "while read a; do :; done </dev/null\nuntil IFS= read -r b; do :; done </dev/null\nwhile [ -z \"$z\" ]; do :; done\n", "bash") if m["op"] == "negate"]
def vrec(suites, killers):
    return {"suites": suites, "killers": killers}
out["verdicts"] = [
    a.candidate_verdict("s", ["s::a"], [vrec({"s": "killed", "s2": "inconclusive"}, ["s::a"])]),
    a.candidate_verdict("s", ["s::a"], [vrec({"s": "killed", "s2": "baseline-red"}, ["s::a"])]),
    a.candidate_verdict("s", ["s::a"], [vrec({"s": "killed", "s2": "inconclusive"}, ["s::a", "s2::b"])]),
    a.candidate_verdict("s", ["s::a"], [vrec({"s": "killed", "s2": "killed"}, ["s::a"])]),
]
out["final"] = [a.is_final({"k": {"verdict": "killed", "suites": {"s": "killed", "s2": "baseline-red"}}}, "k"),
                a.is_final({"k": {"verdict": "killed", "suites": {"s": "killed"}}}, "k")]
out["multiline"] = [m["line"] for m in mu.code_mutants("m.sh", "x='a\nexit 0\nb'\ny=1\n", "bash")]
two = mu.code_mutants("d.sh", "echo a\necho a\n", "bash")
out["occurrence"] = [mu.apply("echo a\necho a\n", m) for m in two]
first = ms[0]
out["stale"] = [mu.apply(snip, first) is None, mu.apply(snip.replace(first["context"], first["context"] + " # edit"), first) is None]
text = open(sys.argv[3] + "/bin/s.sh").read()
sm = mu.code_mutants("bin/s.sh", text, "bash")
p1, p2 = a.pick("bin/s.sh", sm, 6, 20261111), a.pick("bin/s.sh", sm, 6, 20261111)
out["pick"] = [[m["id"] for m in p1] == [m["id"] for m in p2], len(p1), sorted({m["op"] for m in a.pick("bin/s.sh", sm, 5, 1)})]
out["sizes"] = [a.sample_size("xreview", 700, 100), a.sample_size("x", 300, 100), a.sample_size("x", 1, 10),
                a.sample_size("x", 100, 100), a.sample_size("x", 100, 5), a.sample_size("wt-functions", 1, 100),
                a.sample_size("wt-functions", 1, 1)]
tx = "a b\nb a\n"
_, n_all = mu.targeted_mutant("f", tx, "a", "x")
one, n_one = mu.targeted_mutant("f", tx, "a", "x", 1)
_, n_none = mu.targeted_mutant("f", tx, "a", "x", 3)
out["targeted"] = [n_all, n_one, mu.apply(tx, one), n_none]
print(json.dumps(out))
PY
)
uget(){ python3 -c 'import json,sys
v=json.loads(sys.argv[1])[sys.argv[2]]
print(v if isinstance(v,str) else json.dumps(v))' "$U" "$1"; }
eq "$(uget longest)" '[[], [], ["x (a) (b)"], []]' "J: a failed label two baseline labels extend is ambiguous, with no killer"
eq "$(uget unique_prefix)" '[["x"], [], [], ["x"]]' "J: a failed label one baseline label extends is that label's kill, via detail"
eq "$(uget torn)" '[{"a": 1}]' "J: a torn last line of a run file is skipped"
eq "$(uget middle)" raised "J: a bad line that is not the last still raises"
eq "$(uget copy)" built "J: the copy builds despite a global hook and template"
eq "$(uget template)" clean "J: the user's init template never reaches the copy"
eq "$(uget branch)" refs/heads/main "J: the copy's branch is main, not the user's default"
eq "$(uget left)" "copy left behind: $ROOT/unit/stuck" "J: an unremovable copy is reported"
eq "$(uget append_torn)" '[{"a": 1}, {"b": 2}]' "J: an append after a torn last line does not fuse with it"
eq "$(uget append_whole)" '[{"a": 1}, {"b": 2}]' "J: an append after a last line missing only its newline keeps both"
eq "$(uget longest_verdict)" inconclusive "J: an ambiguous-only failure gives an inconclusive verdict"
eq "$(uget snip)" '["2:andor:&&>||", "2:compare:=>!=", "3:exit:exit 0>exit 1", "6:compare:<>>="]' "J: operators skip quotes, comments and arithmetic expansions"
eq "$(uget readloop)" '[3]' "J: bare and env-prefixed read loops get no negate mutant"
eq "$(uget verdicts)" '["inconclusive", "inconclusive", "evidenced", "unique"]' "J: an undecided loader suite leaves a candidate inconclusive unless another killer already decided it"
eq "$(uget final)" '[false, true]' "J: a record with a baseline-red suite is not final"
eq "$(uget multiline)" '[4]' "J: a line inside a multi-line string gets no mutant"
eq "$(uget occurrence)" '[":\necho a\n", "echo a\n:\n"]' "J: identical lines are told apart by occurrence"
eq "$(uget stale)" '[false, true]' "J: apply returns None once the context line changed"
eq "$(uget pick)" '[true, 6, ["andor", "compare", "delete", "exit", "negate"]]' "J: a sample is reproducible and covers every operator first"
eq "$(uget sizes)" '[3, 4, 10, 9, 5, 8, 1]' "J: sample sizes follow the clamp, the heavy table and the valid cap"
eq "$(uget targeted)" '[2, 1, "x b\nb a\n", 0]' "J: a find is unique in the file or on the given line"

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
