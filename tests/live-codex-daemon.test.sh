#!/usr/bin/env bash
# Live canary for xreview's Codex daemon path: the real daemon, a scratch app terminal and one
# small real turn. Re-checks facts F11, F21 and F14-F17 after a Codex
# update, when the experimental app-server protocol may have moved (spec section 9). The title
# only ever carries a thread-id PREFIX (F11/F21); this asserts both that the title carries one
# and that it resolves to exactly one loaded thread. Needs everything deployed
# (`chezmoi apply`) and a clean daemon (`codex-daemon check`).
# test-requires: unsandboxed, herdr-app, codex-daemon  # drives the real daemon and a scratch app tab
set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1
SRC="$(cd "$(dirname "$0")/.." && pwd)"
RPCF="$SRC/dot_local/bin/executable_xreview-rpc"
SCHEMA="$SRC/dot_config/xreview/findings.schema.json"
PCMD="$SRC/dot_config/herdr-app/codex-pane-command"
PANE="$SRC/dot_local/bin/executable_xreview-app-pane"
for f in "$RPCF" "$SCHEMA" "$PCMD" "$PANE"; do
  [ -f "$f" ] || { echo "missing file under test: $f" >&2; exit 2; }
done
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }
rpc() { python3 "$RPCF" "$@"; }
xreview-app-pane() { "$PANE" "$@"; }
# The visible screen of the scratch pane into $screen. The status is the pane driver's own, so
# callers check it: a failed read must never be taken for an empty or chooser-free screen. Callers
# use a here-string, never a pipe, so grep -q's early exit cannot SIGPIPE the reader under pipefail.
read_screen() { screen="$(xreview-app-pane pane read "$pane" --source visible --lines 200 --format text 2>/dev/null)"; }

# xreview's own readers of the pane, extracted from the deployed-source script so the live
# facts are checked against the code that will run, never against a reimplementation (the unit
# suite does the same for epoch_now). `die` is the one collaborator they may call.
XREVIEW="$SRC/dot_local/bin/executable_xreview"
[ -f "$XREVIEW" ] || { echo "missing file under test: $XREVIEW" >&2; exit 2; }
CODEX_HOME_DIR="${CODEX_HOME:-$HOME/.codex}"
die() { printf 'xreview: %s\n' "$1" >&2; return 1; }
xr_src="$(sed -n '/^pane_proc() {/,/^}/p;/^proc_codex() {/,/^}/p;/^resume_target() {/,/^}/p;/^daemon_pid() {/,/^}/p;/^connected_to_daemon() {/,/^}/p' "$XREVIEW")"
for fn in pane_proc proc_codex resume_target daemon_pid connected_to_daemon; do
  printf '%s\n' "$xr_src" | grep -q "^$fn() {" || { echo "xreview no longer defines $fn" >&2; exit 2; }
done
eval "$xr_src"

command -v herdr-app >/dev/null || { echo "INCONCLUSIVE: herdr-app not on PATH" >&2; exit 2; }
command -v hc >/dev/null || { echo "INCONCLUSIVE: hc not on PATH" >&2; exit 2; }
command -v jq >/dev/null || { echo "INCONCLUSIVE: jq not on PATH" >&2; exit 2; }
codex-daemon check || { echo "INCONCLUSIVE: the Codex daemon is not running clean" >&2; exit 2; }
# The space this terminal is in: the scratch tab is made there.
listing="$(herdr-app ls 2>/dev/null)"
my_space="$(printf '%s' "$listing" | jq -c --arg t "${HC_TERMINAL_ID:-}" \
  'first(.spaces[] | select(.machine == null and any(.tabs[].terminals[]; .terminal == $t))) // empty' 2>/dev/null)"
space="$(printf '%s' "$my_space" | jq -r '.id // empty' 2>/dev/null)"
[ -n "$space" ] || { echo "INCONCLUSIVE: run from a terminal of the Herdr app" >&2; exit 2; }

T="$(mktemp -d "${TMPDIR:-/tmp}/live-codex.XXXXXX")"
tab=""; term=""; pane=""; thread=""; prefix=""; wait_pid=""; f22_thread=""; rel_thread=""; cl_thread=""
cleanup() {
  # A turn-wait backgrounded for F16/F17 must never outlive an early exit above it.
  if [ -n "$wait_pid" ] && kill -0 "$wait_pid" 2>/dev/null; then
    kill "$wait_pid" 2>/dev/null
  fi
  if [ -n "$pane" ]; then
    xreview-app-pane pane send-keys "$pane" ctrl+c >/dev/null 2>&1; sleep 0.5
    xreview-app-pane pane send-keys "$pane" ctrl+c >/dev/null 2>&1; sleep 1
  fi
  # Only the scratch terminal's own pane is closed, by its id, and its tab goes with it when
  # that was the tab's last pane: a terminal somebody split in beside it is theirs and stays.
  if [ -n "$term" ]; then
    # Looked up only in this machine's space and the scratch tab, and only when exactly one
    # pane there shows the scratch terminal: a terminal id is unique per machine, not across them.
    mine="$(herdr-app ls 2>/dev/null | jq -r --arg s "$space" --arg id "$tab" --arg t "$term" \
      '[.spaces[] | select(.machine == null and .id == $s) | .tabs[] | select(.id == $id) | .terminals[] | select(.terminal == $t) | .pane]
       | if length == 1 then .[0] // empty else empty end' 2>/dev/null)"
    if [ -n "$mine" ]; then
      herdr-app do pane.close "$(jq -nc --arg p "$mine" '{pane: $p}')" >/dev/null 2>&1
    else
      echo "live-codex-daemon: cannot find the scratch terminal $term's pane; its tab $tab stays open" >&2
    fi
  fi
  # thread is only set once F11/F21/F14 resolves it; an earlier exit leaves it empty even
  # though a title prefix was already seen. Resolve it here too, so the scratch thread this
  # run actually started still gets archived instead of leaking.
  if [ -z "$thread" ] && [ -n "$prefix" ]; then
    thread="$(rpc thread-resolve --prefix "$prefix" 2>/dev/null)" || thread=""
  fi
  [ -n "$thread" ] && rpc thread-archive --thread "$thread" >/dev/null 2>&1
  [ -n "$f22_thread" ] && rpc thread-archive --thread "$f22_thread" >/dev/null 2>&1
  [ -n "$rel_thread" ] && rpc thread-archive --thread "$rel_thread" >/dev/null 2>&1
  [ -n "$cl_thread" ] && rpc thread-archive --thread "$cl_thread" >/dev/null 2>&1
  rm -rf "$T"
}
trap cleanup EXIT

out="$(herdr-app do tab.new "$(jq -nc --arg s "$space" --arg f "$SRC" '{name: "live-codex", space: $s, folder: $f, focus: false}')")"
tab="$(printf '%s' "$out" | jq -r '.tab // empty' 2>/dev/null)"
term="$(printf '%s' "$out" | jq -r '.terminal // empty' 2>/dev/null)"
if [ -z "$tab" ] || [ -z "$term" ]; then
  echo "INCONCLUSIVE: herdr-app do tab.new returned no usable tab/terminal id" >&2
  printf '%s\n' "$out" >&2
  exit 2
fi
pane="app:$term"
xreview-app-pane pane run "$pane" "$(grep -v '^[[:space:]]*#' "$PCMD" | grep . | head -1)" >/dev/null

echo "F11/F21/F14: the title carries a thread-id prefix at launch, and it resolves to one loaded thread"
t=""; prefix=""
for _ in $(seq 20); do
  t="$(xreview-app-pane pane get "$pane" | jq -r '.result.pane.terminal_title_stripped // .result.pane.terminal_title // ""')"
  prefix="$(printf '%s' "$t" | grep -oE '^[[:space:]]*[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{5,12}' | tr -d ' ' || true)"
  [ -n "$prefix" ] && break; sleep 1
done
if [ -n "$prefix" ]; then _pass "the pane title carries a thread-id prefix"; else _fail "the pane title carries a thread-id prefix" "$t"; fi
thread="$(rpc thread-resolve --prefix "$prefix")"; rc=$?
is "it resolves to one loaded thread" "$rc" 0
is "the daemon has the resolved thread loaded" "$(rpc thread-status --thread "$thread" | jq -r .loaded)" true

echo "F15: a turn from another client renders in the pane"
printf 'Live canary. Reply with verdict "approve" and no findings.\n' > "$T/in"
turn="$(rpc turn-start --thread "$thread" --input "$T/in" --schema "$SCHEMA")"
# turn-wait starts right after turn-start, in the background, so it subscribes and
# waits on the turn/completed NOTIFICATION (F5) rather than only finding an
# already-finished turn later via thread/turns/list.
rpc turn-wait --thread "$thread" --turn "$turn" --budget 180 --schema "$SCHEMA" \
  > "$T/wait.out" 2> "$T/wait.err" &
wait_pid=$!
seen=0
for _ in $(seq 10); do
  read_screen && grep -q 'Live canary' <<<"$screen" && { seen=1; break; }; sleep 1
done
is "the pane shows the turn another client started" "$seen" 1

echo "F16/F17: waiting from a fresh connection returns schema-valid JSON"
wait "$wait_pid"; rc=$?
res="$(cat "$T/wait.out")"
is "turn-wait completes" "$rc" 0
# rc 0 already proves schema validity; a model answering "changes" is not protocol
# drift, so either verdict the schema allows is accepted here.
verdict="$(printf '%s' "$res" | jq -r .verdict 2>/dev/null)"
case "$verdict" in
  approve|changes) _pass "with a schema-valid verdict ($verdict)" ;;
  *) _fail "with a schema-valid verdict" "$verdict" ;;
esac

# A ctrl+c ladder as xreview runs it (spec 2026-10-01 §4.4): up to three pairs, each followed
# by up to 5 s for the shell to return to the foreground (G1).
pane_is_free() {
  xreview-app-pane pane process-info --pane "$1" 2>/dev/null \
    | jq -e '.result.process_info | (.shell_pid | type == "number") and (.foreground_process_group_id | type == "number") and (.foreground_process_group_id == .shell_pid)' >/dev/null 2>&1
}
ladder() {
  local p="$1" _i _j
  for _i in 1 2 3; do
    xreview-app-pane pane send-keys "$p" ctrl+c >/dev/null 2>&1; sleep 0.5
    xreview-app-pane pane send-keys "$p" ctrl+c >/dev/null 2>&1
    for _j in $(seq 10); do pane_is_free "$p" && return 0; sleep 0.5; done
  done
  return 1
}

echo "F22: codex resume on a thread with a turn already running replays it, then streams live"
# The exact scenario xreview dispatch now relies on (spec 7.3 steps 3-5): quit the pane's
# current TUI first, exactly as pane_free does, THEN create a thread and start a real (if
# small) review turn on it BEFORE any TUI is attached, then resume the pane onto it while the
# turn is still running. The probe (2026-09-28) found the TUI renders the whole turn from its
# start, prompt included, then streams the rest live.
xreview-app-pane pane send-keys "$pane" ctrl+c >/dev/null 2>&1; sleep 0.5
xreview-app-pane pane send-keys "$pane" ctrl+c >/dev/null 2>&1
freed=0
for _ in $(seq 15); do
  pane_is_free "$pane" && { freed=1; break; }
  sleep 1
done
is "F22 the pane's TUI is freed before the turn exists" "$freed" 1

f22_thread="$(rpc thread-start --cwd "$SRC")"; rc=$?
is "F22 thread-start creates a thread" "$rc/$([ -n "$f22_thread" ] && echo yes || echo no)" "0/yes"

# token1 is in the PROMPT only, so seeing it proves the pane replayed the turn from its start
# (F22 itself). The answer token is split into two fragments given SEPARATELY, asked to be
# concatenated with NO separator - the joined string is never written anywhere in the prompt
# itself, only its two halves, so seeing the JOINED string in the pane is proof the final
# answer actually landed, not just a replay of the prompt (fix round 2/B: the previous version
# asked for the whole token verbatim, so the instruction line itself satisfied the check). A
# short but real review (not "just say approve") makes the turn take long enough to be caught
# genuinely running, not just read after the fact.
token1="f22-token-$$-$RANDOM"
frag_a="f22frag-a-$$"
frag_b="b-$RANDOM-f22frag"
joined="${frag_a}${frag_b}"
cat > "$T/scratch22.py" <<PY
def add(a, b):
    return a - b  # intentional bug for a live canary review
PY
{
  printf 'Live canary F22 (%s). Review the Python function below for a correctness bug and\n' "$token1"
  printf 'answer in the findings schema. Include exactly one finding, severity P2, whose\n'
  printf '"summary" field is exactly two fragments concatenated with NO separator and nothing\n'
  printf 'else: first "%s", then "%s".\n\n' "$frag_a" "$frag_b"
  cat "$T/scratch22.py"
} > "$T/in22"
is "F22 the prompt carries no literal schema field (so prompt and answer stay distinguishable)" \
   "$(grep -cF '"verdict":' "$T/in22")" 0
is "F22 the joined answer token never appears literally in the prompt" \
   "$(grep -cF "$joined" "$T/in22")" 0

# --known, exactly as xreview dispatch itself calls turn-start: exercises thread/turns/list on
# a zero-turn thread from a fresh connection, whose thread/turns/list refuses as "not
# materialized" until it has a first turn (item A) - turn-start must still succeed here.
f22_turn="$(rpc turn-start --thread "$f22_thread" --input "$T/in22" --schema "$SCHEMA" --known "$T/known22")"; rc=$?
is "F22 turn-start exits 0 on a thread with no turns yet (item A's live check)" "$rc" 0
is "F22 and the --known baseline is the empty list, not an error" "$(cat "$T/known22" 2>/dev/null)" '[]'
# turn-wait starts before the pane is even resumed, in the background, so it subscribes and
# catches turn/completed (F5) regardless of how long the resume itself takes.
rpc turn-wait --thread "$f22_thread" --turn "$f22_turn" --budget 180 --schema "$SCHEMA" \
  > "$T/wait22.out" 2> "$T/wait22.err" &
wait_pid=$!
pane_cmd="$(grep -v '^[[:space:]]*#' "$PCMD" | grep . | head -1)"
xreview-app-pane pane run "$pane" "$pane_cmd resume $f22_thread" >/dev/null
seen22=0
for _ in $(seq 20); do
  out22="$(xreview-app-pane pane read "$pane" --source visible --lines 200 --format text 2>/dev/null)"
  if printf '%s' "$out22" | grep -qF "$token1"; then
    seen22=1; break
  fi
  sleep 1
done
is "F22 the resumed pane shows the prompt's own token" "$seen22" 1
# Mid-turn: right after the pane first shows the token, the daemon must still report the
# turn running - proof this was caught genuinely mid-flight, not read after it finished. A
# real review of even a small file (the probe: ~40s) should still be running at this point;
# if this ever goes red, the turn may simply have finished faster than that, not a bug.
is "F22 the turn is still running right after the pane first shows it (a fail here may just mean it finished very fast, not a bug)" \
   "$(rpc thread-status --thread "$f22_thread" 2>/dev/null | jq -r .running)" true

wait "$wait_pid"; rc=$?
res22="$(cat "$T/wait22.out")"
is "F22 turn-wait completes" "$rc" 0
verdict22="$(printf '%s' "$res22" | jq -r .verdict 2>/dev/null)"
case "$verdict22" in
  approve|changes) _pass "F22 with a schema-valid verdict ($verdict22)" ;;
  *) _fail "F22 with a schema-valid verdict" "$verdict22" ;;
esac
summary22="$(printf '%s' "$res22" | jq -r '.findings[0].summary // empty' 2>/dev/null)"
is "F22 the reviewer's answer carries the joined token it was asked to concatenate" \
   "$(printf '%s' "$summary22" | grep -cF "$joined")" 1

# The final-answer check: the JOINED token appears ONLY once the answer has actually landed -
# never during the prompt replay, since the prompt never writes the two fragments joined
# (asserted above, before the turn even started). Guard against an empty pattern before
# grepping for it: an empty grep pattern matches every line.
seen22final=0
if [ -n "$joined" ]; then
  for _ in $(seq 20); do
    out22f="$(xreview-app-pane pane read "$pane" --source visible --lines 200 --format text 2>/dev/null)"
    printf '%s' "$out22f" | grep -qF "$joined" && { seen22final=1; break; }
    sleep 1
  done
fi
is "F22 the pane shows the joined answer token once the turn completes (never from the prompt)" "$seen22final" 1

echo "G1/G3: the pane driver names the pane's Codex process, and it holds a daemon connection"
pi="$(xreview-app-pane pane process-info --pane "$pane")"
cpid="$(printf '%s' "$pi" | jq -r '.result.process_info as $i
  | [$i.foreground_processes[]? | select(.name == "codex")]
  | (map(select(.pid == $i.foreground_process_group_id)) + .) | .[0].pid // empty')"
is "G1 process-info names the pane's Codex process" "$([ -n "$cpid" ] && echo yes || echo no)" yes
dpid="$(sed -n 's/.*"pid":\([0-9][0-9]*\).*/\1/p' "${CODEX_HOME:-$HOME/.codex}/app-server-daemon/daemon.pid" | head -1)"
mine="$(lsof -a -U -p "$dpid" -F d 2>/dev/null | sed -n 's/^d//p' | sort -u)"
peers="$(lsof -a -U -p "$cpid" -F n 2>/dev/null | sed -n 's/^n->//p' | sort -u)"
is "G3 the pane's TUI holds a socket whose peer is one of the daemon's" \
   "$([ -n "$(comm -12 <(printf '%s\n' "$mine") <(printf '%s\n' "$peers") | grep .)" ] && echo yes || echo no)" yes

is "C3 pane read returns text on the Codex pane" \
   "$([ -n "$(xreview-app-pane pane read "$pane" --source visible --lines 12 --format text 2>/dev/null | tr -d '[:space:]')" ] && echo yes || echo no)" yes
xp="$(pane_proc "$pane")"; rc=$?
xcpid="$(proc_codex "$xp" | jq -r '.pid // empty' 2>/dev/null)"
is "C2a xreview's pane_proc reads the Codex pane, and proc_codex finds a pid" \
   "$rc/$([ -n "$xcpid" ] && echo yes || echo no)" "0/yes"

ladder "$pane"; is "V the pane frees before the probes" "$?" 0
xp="$(pane_proc "$pane")"; rc=$?
is "C2c on the freed shell xreview's pane_proc succeeds and proc_codex is empty" \
   "$rc/$([ -z "$(proc_codex "$xp")" ] && echo empty || echo codex)" "0/empty"
other="$T/elsewhere"; mkdir -p "$other"

# A failed read, or an envelope that is not a pane, fails (an empty title from a successful
# read is a valid answer): a stale probe that reads nothing must never pass for "no stale title".
pane_title() {
  local o
  o="$(xreview-app-pane pane get "$pane" 2>/dev/null)" || return 1
  printf '%s' "$o" | jq -er '.result.pane | objects | (.terminal_title_stripped // .terminal_title // "")' 2>/dev/null
}

# The thread's real cwd as the daemon reports it (thread/read), or "error: <type>: <message>"
# on any failure, so the FAIL line says why. -B keeps a __pycache__ out of the source tree; the
# module is loaded as the unit suite loads it; the short deadline stops a daemon that accepts
# but never answers from holding the suite.
thread_cwd() {
  /usr/bin/python3 -B - "$RPCF" "$1" 2>&1 <<'PY'
import importlib.machinery, importlib.util, os, sys, time
try:
    loader = importlib.machinery.SourceFileLoader("xreview_rpc", sys.argv[1])
    spec = importlib.util.spec_from_loader("xreview_rpc", loader)
    m = importlib.util.module_from_spec(spec); loader.exec_module(m)
    r = m.Client(deadline=time.monotonic() + 10).call("thread/read", {"threadId": sys.argv[2], "includeTurns": False})
    print(os.path.realpath(r["result"]["thread"]["cwd"]))
except Exception as e:
    print("error: %s: %s" % (type(e).__name__, e))
PY
}

# Codex shows the resume directory chooser only while tui.resume_cwd is unset. Choosing
# "Always use current directory" saves "current" (resume in the shell's directory); the other
# value is "session" (resume in the session's own directory). Either way no chooser appears, so
# the chooser is checked only while the setting is unset, and otherwise the directory the
# setting names. The managed config sets "current", so the unset branch runs only where it has
# not been applied. xreview is unaffected: it always resumes with -C (V1).
echo "V2: a resume from another directory without -C, per tui.resume_cwd; the ladder frees the pane"
resume_cwd="$(python3 - "$CODEX_HOME_DIR/config.toml" <<'PY'
import sys, tomllib
try:
    with open(sys.argv[1], "rb") as f:
        c = tomllib.load(f)
except FileNotFoundError:
    c = {}
print((c.get("tui") or {}).get("resume_cwd") or "")
PY
)"; rc=$?
is "V2 the Codex config's tui.resume_cwd is readable" "$rc" 0
printf '  (tui.resume_cwd=%s)\n' "${resume_cwd:-unset}"
# The pane's previous session was on this thread (the F22 resume): a stale title must not pass
# for this resume, so the title is read first and must not already show the thread.
v2want="$(printf '%s' "$f22_thread" | cut -c1-29)"
t="$(pane_title)"; read_rc=$?; stale=0
case "$t" in "$v2want"*) stale=1 ;; esac
[ -n "$v2want" ] || stale=1
is "V2 the pre-resume title read succeeded" "$read_rc" 0
is "V2 the title does not already show the thread before the resume" "$stale" 0
xreview-app-pane pane run "$pane" "cd $(printf '%q' "$other") && $pane_cmd resume $f22_thread" >/dev/null
case "$resume_cwd" in
  "")
    chooser=0
    for _ in $(seq 15); do
      read_screen && grep -q 'session directory' <<<"$screen" && { chooser=1; break; }
      sleep 1
    done
    # Not a note: V2 is evidence the spec requires (§3). A chooser that never appears fails here,
    # and the controller stops at Task 1 (the plan's gate) rather than proceeding unverified.
    is "V2 the directory chooser appears without -C" "$chooser" 1
    # The guard refuses a pane whose agent_status is working or blocked as mid-turn, so a chooser
    # reported that way would block the ladder. A live finding if it fails; never weaken it.
    chooser_obj="$(xreview-app-pane pane get "$pane" 2>/dev/null | jq -ce '.result.pane | objects' 2>/dev/null)"; rc=$?
    chooser_status="$(printf '%s' "$chooser_obj" | jq -r '.agent_status // empty' 2>/dev/null)"
    case "$chooser_status" in
      working|blocked) chooser_idle="$chooser_status" ;;
      *) chooser_idle=ok ;;
    esac
    is "V2 the chooser's pane read succeeds, and agent_status is not working or blocked (was '$chooser_status')" \
       "$rc/$chooser_idle" "0/ok"
    ;;
  current|session)
    # The resume opens straight away. Wait for a Codex process, then for its title to carry
    # this thread (proof it opened THIS thread: the thread was created in $SRC, so its cwd alone
    # proves nothing for "session"), then for the daemon to report the directory the setting
    # names (real paths on both sides: the temp dir may sit behind a symlink).
    started=0
    for _ in $(seq 15); do
      [ -n "$(proc_codex "$(pane_proc "$pane")")" ] && { started=1; break; }
      sleep 1
    done
    is "V2 the resume starts a Codex TUI" "$started" 1
    titled=0; end=$((SECONDS + 15))
    while [ "$SECONDS" -lt "$end" ]; do
      t="$(pane_title)" && case "$t" in "$v2want"*) [ -n "$v2want" ] && { titled=1; break; } ;; esac
      sleep 1
    done
    is "V2 the resumed TUI shows this thread in its title" "$titled" 1
    if [ "$resume_cwd" = current ]; then want_cwd="$(cd "$other" && pwd -P)"; else want_cwd="$(cd "$SRC" && pwd -P)"; fi
    is "V2 the expected directory is known" "$([ -n "$want_cwd" ] && echo yes || echo no)" yes
    got_cwd=""; end=$((SECONDS + 20))
    while [ "$SECONDS" -lt "$end" ]; do
      got_cwd="$(thread_cwd "$f22_thread")"
      [ "$got_cwd" = "$want_cwd" ] && break; sleep 1
    done
    is "V2 with tui.resume_cwd=$resume_cwd the resumed thread's cwd is that directory" "${got_cwd:-<none>}" "$want_cwd"
    # One read of the settled screen, proven successful and non-empty, so a failed or empty read
    # cannot pass for "no chooser".
    read_screen; rc=$?
    is "V2 the screen read succeeds and returns text" \
       "$rc/$([ -n "$(printf '%s' "$screen" | tr -d '[:space:]')" ] && echo yes || echo no)" "0/yes"
    is "V2 and no chooser appears" "$(grep -c 'session directory' <<<"$screen")" 0
    echo "  NOTE: the chooser itself is not exercised while tui.resume_cwd is set"
    ;;
  *) _fail "V2 tui.resume_cwd has a known value (unset, current, session)" "$resume_cwd" ;;
esac
ladder "$pane"; is "V2 the ladder frees the pane" "$?" 0
xp="$(pane_proc "$pane")"; rc=$?
is "C2c after the V2 ladder xreview's pane_proc succeeds and proc_codex is empty" \
   "$rc/$([ -z "$(proc_codex "$xp")" ] && echo empty || echo codex)" "0/empty"
xreview-app-pane pane run "$pane" 'echo v2-$((6*7))' >/dev/null
v2next=1
for _ in $(seq 10); do
  read_screen && grep -q 'v2-42' <<<"$screen" && { v2next=0; break; }
  sleep 1
done
is "V2 the shell then runs the next command" "$v2next" 0

echo "V1: a -C resume from another directory opens the thread with no chooser"
want="$(printf '%s' "$f22_thread" | cut -c1-29)"
v1=0
if [ -z "$want" ]; then
  _fail "V1 the title shows the thread" "no f22 thread to resume"
else
  # The pane's previous session was on this thread: a stale title must not pass for the resume.
  t="$(pane_title)"; read_rc=$?; stale=0
  case "$t" in "$want"*) stale=1 ;; esac
  is "V1 the pre-resume title read succeeded" "$read_rc" 0
  is "V1 the title does not already show the thread before the resume" "$stale" 0
  xreview-app-pane pane run "$pane" "$pane_cmd -C $(printf '%q' "$SRC") resume $f22_thread" >/dev/null
  for _ in $(seq 20); do
    t="$(pane_title)" || t=""
    case "$t" in "$want"*) v1=1; break ;; esac
    sleep 1
  done
  is "V1 the title shows the thread" "$v1" 1
  read_screen; rc=$?
  is "V1 the screen read succeeds and returns text" \
     "$rc/$([ -n "$(printf '%s' "$screen" | tr -d '[:space:]')" ] && echo yes || echo no)" "0/yes"
  is "V1 and no chooser is on screen" "$(grep -c 'session directory' <<<"$screen")" 0
fi
# xreview's own readers on the resumed pane: the thread its argv resumes, and whether its TUI
# holds a daemon connection (retried: the connection may trail the title by a moment).
if [ "$v1" = 1 ]; then
  xp="$(pane_proc "$pane")"; xcpid="$(proc_codex "$xp" | jq -r '.pid // empty' 2>/dev/null)"
  is "C2b after the -C resume xreview's resume_target gives the thread" \
     "$(resume_target "$(proc_codex "$xp")" 2>/dev/null)" "$f22_thread"
  conn=no
  for _ in $(seq 10); do
    [ -n "$xcpid" ] && connected_to_daemon "$xcpid" && { conn=yes; break; }
    sleep 1
  done
  is "C2b and connected_to_daemon is true for its TUI" "$conn" yes
fi

# release --dir (spec 2026-10-15, C4/C5/C9): archive unloads a thread with saved history at
# once and its helpers, if it has any, exit; unarchive restores it; the archived listing tells
# the two apart.
echo "R1: release --dir unloads a scratch thread at once and restores it"
rel_archived() { python3 - "$RPCF" "$1" "$2" <<'PY'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("xreview_rpc", sys.argv[1])
spec = importlib.util.spec_from_loader("xreview_rpc", loader)
m = importlib.util.module_from_spec(spec); loader.exec_module(m)
print({True: "true", False: "false", None: "unknown"}[m.archived(m.Client(), sys.argv[2], sys.argv[3])])
PY
}
RELD="$(mkdir -p "$T/rel/scratch" && cd "$T/rel/scratch" && pwd -P)"
rel_thread="$(rpc thread-start --cwd "$RELD")"
printf 'Live canary. Reply with verdict "approve" and no findings.\n' > "$T/rel-in"
rel_turn="$(rpc turn-start --thread "$rel_thread" --input "$T/rel-in" --schema "$SCHEMA")"
rpc turn-wait --thread "$rel_thread" --turn "$rel_turn" --budget 180 --schema "$SCHEMA" >/dev/null
is "R1 the scratch thread is loaded before the release" \
   "$(rpc thread-status --thread "$rel_thread" | jq -r .loaded)" true
# thread_cwd, as in V2. $RELD is a real path (pwd -P), so the real path is the cwd the daemon
# recorded, which the archived listing (C9) needs as its key.
rel_cwd="$(thread_cwd "$rel_thread")"
is "R1 thread/read reports the scratch directory as the thread's cwd" "$rel_cwd" "$RELD"
# Same scan as below. Whether a loaded thread has helpers in its cwd (C1) depends on which MCP
# servers run per thread: the managed config turns node_repl and cua_repl off (2026-10-24), and
# with only those configured there are none, so "none left" below is a real observation of C4
# only when this reads present. The unload itself is pinned by loaded/notLoaded either way.
# What must hold here is that the scan can see the daemon's processes at all: lsof always
# prints the pid field, so the daemon's own pid in the listing is the positive control.
scan="$(lsof -a -d cwd -Fn 2>/dev/null)"
if [ -z "$scan" ]; then before=unknown
elif grep -qxF "n$RELD" <<< "$scan"; then before=present
else before=absent; fi
rel_dpid="$(daemon_pid)"
if [ -n "$rel_dpid" ] && grep -qxF "p$rel_dpid" <<< "$scan"; then sees=yes; else sees=no; fi
is "R1 the cwd scan sees the daemon before the release" "$sees" yes
# Not an assertion, and run.sh shows it only on a failing run: run the suite directly to read it.
echo "  note: helpers in the scratch directory before the release (C1): $before"
out="$(XDG_STATE_HOME="$T/rel/state" rpc release --dir "$RELD")"; rc=$?
is "R1 release exits 0" "$rc" 0
is "R1 release names the thread" "$out" "released $rel_thread"
is "R1 the thread is notLoaded after the release" "$(rpc thread-status --thread "$rel_thread" | jq -r .status)" notLoaded
# No pipe into grep -q: under pipefail an early-exiting grep can SIGPIPE lsof and read as
# "absent". An empty listing is a failed scan (this shell's own cwd is always in a real one),
# so it never counts as absence either.
procs=unknown
deadline=$((SECONDS + 2))
while [ "$SECONDS" -le "$deadline" ]; do
  scan="$(lsof -a -d cwd -Fn 2>/dev/null)"
  if [ -z "$scan" ]; then
    procs=unknown
  elif grep -qxF "n$RELD" <<< "$scan"; then
    procs=present
  else
    procs=gone; break
  fi
  sleep 0.2
done
is "R1 no process is left in the scratch directory within 2 s" "$procs" gone
is "R1 the archived listing does not show the restored thread" "$(rel_archived "$rel_thread" "$rel_cwd")" false
is "R1 the release used the overridden state directory" "$([ -d "$T/rel/state/xreview-rpc" ] && echo yes || echo no)" yes
is "R1 no pending record is left" \
   "$(ls "$T/rel/state/xreview-rpc/release-pending" 2>/dev/null | wc -l | tr -d ' ')" 0
rpc thread-archive --thread "$rel_thread"
is "R1 the archived listing does show it once archived (C9 is not vacuous)" \
   "$(rel_archived "$rel_thread" "$rel_cwd")" true

# xreview's dispatch on a thread the daemon has NOT loaded: turn-start resumes it and sends
# turn/start while its MCP servers are still starting, and a TUI resumed onto that turn keeps a
# stale "turn running" state after the turn completes - every ctrl+c becomes an interrupt, so the
# next dispatch's ladder cannot free the pane. F22 never reaches this: its thread is freshly
# created (already loaded) and its turn-wait subscribes before the pane resumes.
echo "CL: a TUI resumed onto a turn started on a cold thread still quits"
ladder "$pane"; is "CL the pane is free before the cold-start case" "$?" 0
CLD="$(mkdir -p "$T/cl/scratch" && cd "$T/cl/scratch" && pwd -P)"
cl_thread="$(rpc thread-start --cwd "$CLD")"
# A thread needs a completed turn before it can be unloaded and resumed.
printf 'Live canary. Reply with verdict "approve" and no findings.\n' > "$T/cl-in1"
cl_turn1="$(rpc turn-start --thread "$cl_thread" --input "$T/cl-in1" --schema "$SCHEMA")"
rpc turn-wait --thread "$cl_thread" --turn "$cl_turn1" --budget 180 --schema "$SCHEMA" >/dev/null
XDG_STATE_HOME="$T/cl/state" rpc release --dir "$CLD" >/dev/null
cl_status="$(rpc thread-status --thread "$cl_thread" 2>/dev/null | jq -r .status 2>/dev/null)"
# Still loaded means the next turn-start would not take the cold path: the case proves nothing.
is "CL the release leaves the thread notLoaded (else the case is inconclusive, not a pass)" "$cl_status" notLoaded
if [ "$cl_status" = notLoaded ]; then
  # The turn runs a shell command and takes a few seconds, so the TUI attaches while it is live.
  printf 'Live canary. Run `ls` and then `sleep 10` in the shell, then reply with verdict "approve" and no findings.\n' > "$T/cl-in2"
  cl_turn2="$(rpc turn-start --thread "$cl_thread" --input "$T/cl-in2" --schema "$SCHEMA" --known "$T/cl-known")"; rc=$?
  is "CL the cold turn-start exits 0" "$rc" 0
  # The resume follows turn-start at once, as xreview's dispatch types it.
  xreview-app-pane pane run "$pane" "$pane_cmd -C $(printf '%q' "$CLD") resume $cl_thread" >/dev/null
  cl_want="$(printf '%s' "$cl_thread" | cut -c1-29)"
  cl_titled=0; end=$((SECONDS + 20))
  while [ "$SECONDS" -lt "$end" ]; do
    t="$(pane_title)" && case "$t" in "$cl_want"*) [ -n "$cl_want" ] && { cl_titled=1; break; } ;; esac
    sleep 1
  done
  is "CL the resumed TUI shows the thread in its title" "$cl_titled" 1
  # The turn must still be running now, else the TUI attached after it finished and the case
  # proves nothing about a turn that was live when the pane resumed.
  is "CL the turn is still running right after the TUI shows the thread (a fail here may just mean it finished very fast, not a bug)" \
     "$(rpc thread-status --thread "$cl_thread" 2>/dev/null | jq -r .running)" true
  # The late subscriber, as xreview collect runs it: the pane is attached before turn-wait is.
  rpc turn-wait --thread "$cl_thread" --turn "$cl_turn2" --budget 180 --schema "$SCHEMA" >/dev/null; rc=$?
  is "CL turn-wait completes on the cold-started turn" "$rc" 0
  ladder "$pane"; is "CL the ladder frees a TUI resumed onto a turn started on a cold thread" "$?" 0
  xp="$(pane_proc "$pane")"; rc=$?
  is "CL no Codex process is left in the pane" \
     "$rc/$([ -z "$(proc_codex "$xp")" ] && echo empty || echo codex)" "0/empty"
fi

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
