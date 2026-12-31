#!/usr/bin/env bash
# test-slow  # 127 s on 2026-12-31
# Tests dot_local/bin/executable_codex-daemon and the LaunchAgent that starts the daemon.
#
# `check` passes only a daemon that answers and whose pid is a Codex app-server process;
# `restart` restarts it, which disconnects every open Codex TUI.
# Every external command is stubbed: the real codex, launchctl and ps.
#
# Run: ./tests/run.sh codex-daemon   (sandboxed is fine)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CD="$ROOT/dot_local/bin/executable_codex-daemon"
PLIST="$ROOT/Library/LaunchAgents/be.netronix.codex-app-server.plist.tmpl"
for f in "$CD" "$PLIST"; do
  [ -f "$f" ] || { echo "missing file under test: $f" >&2; exit 2; }
done
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }

T="$(mktemp -d "${TMPDIR:-/tmp}/codex-daemon.XXXXXX")"
trap 'kill -9 $(jobs -pr) 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/localbin" "$T/brew" "$T/cask/bin" "$T/stub" "$T/codexhome/app-server-daemon"
export CALLS="$T/calls" STATE="$T/state" CODEX_HOME="$T/codexhome" CODEX_DAEMON_WAIT=2
# pids the ps stub reports as started later, or refuses to read; and when it says the rest started
# (3 December 2026, 02:08:04 UTC).
export RECYCLED="$T/recycled" UNREADABLE="$T/unreadable" STARTED=1796263684
# The record Codex puts in the server's pid file as soon as it has been read once.
export NEXT_RECORD="$T/next-record"

# The launcher's directory: real-bin must never answer with anything in here.
printf '#!/bin/sh\necho LAUNCHER\n' > "$T/localbin/codex"
# The real binary lives in a versioned cask directory and is linked from brew/, as Homebrew does.
cat > "$T/cask/bin/codex" <<'C'
#!/bin/sh
case "$*" in
  "app-server daemon version")
    st="$(cat "$STATE" 2>/dev/null || echo notRunning)"
    case "$st" in
      "stopping 1") echo notRunning > "$STATE"; st=running ;;
      stopping*) echo "stopping $((${st#stopping } - 1))" > "$STATE"; st=running ;;
    esac
    if [ -n "${PRETTY:-}" ]; then printf '{\n  "status": "%s"\n}\n' "$st"
    else printf '{"status":"%s"}\n' "$st"; fi ;;
  "app-server daemon stop")
    echo "codex stop" >> "$CALLS"
    [ -z "${STOP_IGNORED:-}" ] || exit 0
    rm -f "$CODEX_HOME/app-server-daemon/daemon.pid" "$CODEX_HOME/app-server-daemon/daemon-updater.pid"
    echo "${STOP_SLOW:+stopping }${STOP_SLOW:-notRunning}" > "$STATE"
    [ -z "${STOP_RECYCLES:-}" ] || echo "$STOP_RECYCLES" > "$RECYCLED"
    [ -z "${STOP_HIDES:-}" ] || echo "$STOP_HIDES" > "$UNREADABLE"
    if [ -n "${STOP_SIGNAL:-}" ]; then kill -s "$STOP_SIGNAL" "$PPID"; kill -s "$STOP_SIGNAL" $$; fi ;;
  "app-server daemon update --from-cli --yes")
    echo "codex update in $(pwd -P)" >> "$CALLS"
    if [ -n "${UPDATE_SIGNAL:-}" ]; then kill -s "$UPDATE_SIGNAL" "$PPID"; kill -s "$UPDATE_SIGNAL" $$; fi
    [ -z "${UPDATE_FAIL:-}" ] ;;
  *) echo "REAL $*" ;;
esac
C
ln -s "$T/cask/bin/codex" "$T/brew/codex"
cat > "$T/stub/launchctl" <<'L'
#!/bin/sh
echo "launchctl $*" >> "$CALLS"
[ "${KICK_STARTS:-1}" = 1 ] && echo running > "$STATE"
# A restarted daemon writes a fresh pid file.
[ -n "${NEW_SERVER_PID:-}" ] && printf '{"pid":%s}' "$NEW_SERVER_PID" > "$CODEX_HOME/app-server-daemon/daemon.pid"
exit 0
L
cat > "$T/stub/ps" <<'P'
#!/bin/sh
# `ps eww -o command= -p PID` shows the environment; `ps -o lstart= -p PID` is when it started.
[ -n "${PS_FAIL:-}" ] && exit 1
pid=""; for a in "$@"; do pid="$a"; done
[ "$pid" = "$(cat "$UNREADABLE" 2>/dev/null)" ] && exit 1
case "$*" in
  "-o lstart= -p $pid")
    [ "$pid" = "$(cat "$RECYCLED" 2>/dev/null)" ] && STARTED=$((STARTED + 1))
    if [ -n "${PS_SAYS:-}" ]; then echo "$PS_SAYS"; else date -r "$STARTED" '+%c    '; fi
    exit ;;
  eww*) ;;
  *) exit 1 ;;
esac
cmd="/x/codex app-server --listen unix://"
[ "$pid" = "${FOREIGN_PID:-none}" ] && cmd="/usr/bin/some-other-program"
echo "$cmd HOME=/h"
P
cat > "$T/stub/sed" <<'S'
#!/bin/sh
/usr/bin/sed "$@"; rc=$?
[ ! -e "$NEXT_RECORD" ] || mv "$NEXT_RECORD" "$CODEX_HOME/app-server-daemon/daemon.pid"
exit $rc
S
# The real chezmoi, which `check` reads config.toml with. NO_CHEZMOI makes it unusable, and
# CHEZMOI_HOOK runs first: a moment inside the look.
REAL_CHEZMOI="$(command -v chezmoi)" || { echo "chezmoi not on PATH" >&2; exit 2; }
export REAL_CHEZMOI
cat > "$T/stub/chezmoi" <<'Z'
#!/bin/sh
[ -z "${NO_CHEZMOI:-}" ] || exit 127
[ -z "${CHEZMOI_HOOK:-}" ] || /bin/sh -c "$CHEZMOI_HOOK"
# CHEZMOI_FILES_UNDER=<folder>: refuse a config, state, cache or source anywhere else.
if [ -n "${CHEZMOI_FILES_UNDER:-}" ]; then
  want=""
  for a in "$@"; do
    case "$want" in 1) case "$a" in "$CHEZMOI_FILES_UNDER"/*) ;; *) exit 9 ;; esac ;; esac
    case "$a" in --config|--persistent-state|--cache|--source) want=1 ;; *) want="" ;; esac
  done
fi
exec "$REAL_CHEZMOI" "$@"
Z
chmod +x "$T/localbin/codex" "$T/cask/bin/codex" "$T/stub/launchctl" "$T/stub/ps" "$T/stub/sed" "$T/stub/chezmoi"

# The ground every `check` and `restart` below stands on: a clean Codex home, the rendered
# allowlist, and state and skills folders of the suite's own, so none reaches $HOME.
export CODEX_DAEMON_STATE="$T/daemon-state" CODEX_DAEMON_ALLOWLIST="$T/allowlist.json" AGENTS_SKILLS="$T/skills"
export CODEX_DAEMON_LOCK_WAIT=5
ALLOW_TPL="$ROOT/dot_config/codex-daemon/allowlist.json.tmpl"
[ -f "$ALLOW_TPL" ] || { echo "missing file under test: $ALLOW_TPL" >&2; exit 2; }
: > "$T/chezmoi.toml"
"$REAL_CHEZMOI" --config "$T/chezmoi.toml" --config-format toml --persistent-state "$T/chezmoi.state" \
  --cache "$T/chezmoi.cache" --source "$ROOT" execute-template --file "$ALLOW_TPL" > "$CODEX_DAEMON_ALLOWLIST" \
  || { echo "cannot render the allowlist" >&2; exit 2; }
clean_home() {
  rm -rf "$CODEX_HOME/hooks.json" "$CODEX_HOME/hooks" "$CODEX_HOME/agents" "$CODEX_HOME/memories" \
    "$CODEX_HOME/memories_v2" "$CODEX_HOME"/state_*.sqlite "$AGENTS_SKILLS" "$CODEX_DAEMON_STATE"
  mkdir -p "$AGENTS_SKILLS/merge-request" "$AGENTS_SKILLS/clarity/references" "$CODEX_HOME/memories/extensions/otherbox"
  : > "$AGENTS_SKILLS/merge-request/SKILL.md"; : > "$AGENTS_SKILLS/clarity/references/a.md"
  printf 'model = "m"\n[desktop]\nexternal-agent-import-sync-enabled = false\n[plugins."visualize@openai-bundled"]\nenabled = true\n[shell_environment_policy.set]\nNODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S = "x"\n' > "$CODEX_HOME/config.toml"
}
clean_home

# Neither the time zone nor the language of the caller may change what it makes of a start time.
run() { TZ=Europe/Brussels LC_ALL=nl_BE.UTF-8 PATH="$T/stub:$T/localbin:$T/brew:/usr/bin:/bin" PINNED_PATH="$T/stub:$T/localbin:$T/brew:/usr/bin:/bin" XDG_BIN_HOME="$T/localbin" sh "$CD" "$@"; }
real_path="$(cd "$T/cask/bin" && pwd -P)/codex"

echo "A. real-bin"
is "it skips ~/.local/bin and follows the Homebrew symlink" "$(run real-bin)" "$real_path"
ln -s "$T/localbin" "$T/lb-link"
is "a symlinked alias of ~/.local/bin is skipped too" \
   "$(PATH="$T/lb-link:$T/brew:/usr/bin:/bin" PINNED_PATH="$T/lb-link:$T/brew:/usr/bin:/bin" XDG_BIN_HOME="$T/localbin" sh "$CD" real-bin)" "$real_path"
out="$(PATH="$T/localbin:/usr/bin:/bin" PINNED_PATH="$T/localbin:/usr/bin:/bin" XDG_BIN_HOME="$T/localbin" sh "$CD" real-bin 2>&1)"; rc=$?
is "no real codex is an error" "$rc" 1
is "and it says so" "$(printf '%s' "$out" | grep -c 'no codex on PATH outside')" 1

echo "A2. real-bin under a hostile PATH"
# The script runs outside the sandbox (spec 2026-10-16, sandbox write boundary), so a sandboxed
# command that plants executables in a directory first on the caller's PATH must not get them
# run. No PINNED_PATH and a scratch HOME, so only the script's own pin can keep them out.
hostile="$T/hostile"; mkdir -p "$hostile" "$T/hh"
for n in bash sh jq git python3 readlink sed head grep ps launchctl id sleep cat tr awk dirname mise codex; do
  printf '#!/bin/sh\necho "$0 $*" >> "%s"\necho HOSTILE\n' "$T/marker" > "$hostile/$n"
  chmod +x "$hostile/$n"
done
rm -f "$hostile/sh"   # the suite starts the script with /bin/sh itself
want=""
for d in /usr/bin /bin /usr/sbin /sbin /opt/homebrew/bin; do
  if [ -f "$d/codex" ] && [ -x "$d/codex" ]; then want="$(readlink -f "$d/codex")"; break; fi
done
: > "$T/marker"
out="$(env -i HOME="$T/hh" PATH="$hostile:/usr/bin:/bin" /bin/sh "$CD" real-bin 2>&1)"; rc=$?
is "no hostile stub runs" "$(wc -c < "$T/marker" | tr -d ' ')" 0
if [ -n "$want" ]; then
  is "and real-bin answers from the pinned PATH only" "$rc:$out" "0:$want"
else
  is "and real-bin finds no codex on the pinned PATH" "$rc:$(printf '%s' "$out" | grep -c 'no codex on PATH outside')" "1:1"
fi
# Control: with the pin line removed, the same stubs do run, so the case above can fail.
sed '/^PATH=\${PINNED_PATH/d' "$CD" > "$T/unpinned"
: > "$T/marker"
env -i HOME="$T/hh" PATH="$hostile:/usr/bin:/bin" /bin/sh "$T/unpinned" real-bin >/dev/null 2>&1
is "control: without the pin the hostile stubs run" "$([ -s "$T/marker" ] && echo yes || echo no)" yes

echo "B. ensure"
echo running > "$STATE"; : > "$CALLS"
run ensure; is "a running daemon needs nothing" "$?" 0
is "and launchd is not touched" "$(grep -c launchctl "$CALLS")" 0
echo notRunning > "$STATE"; : > "$CALLS"
run ensure; is "a stopped daemon is started through launchd" "$?" 0
is "by kickstarting the agent" \
   "$(grep -c "launchctl kickstart gui/$(id -u)/be.netronix.codex-app-server" "$CALLS")" 1
echo notRunning > "$STATE"
out="$(KICK_STARTS=0 run ensure 2>&1)"; rc=$?
is "a daemon that will not start is an error" "$rc" 1
is "and names the deliberate escape" "$(printf '%s' "$out" | grep -c -- '--no-daemon')" 1
is "and how to load the agent" "$(printf '%s' "$out" | grep -c 'launchctl bootstrap')" 1
echo running > "$STATE"; : > "$CALLS"
PRETTY=1 run ensure; is "pretty-printed JSON with whitespace around the colon still answers" "$?" 0
is "and launchd is not touched for it either" "$(grep -c launchctl "$CALLS")" 0

echo "C. check"
# Live processes stand in for the daemon: check only trusts a pid it can see running.
sleep 60 & A_PID=$!
sleep 60 & B_PID=$!
echo running > "$STATE"
printf '{"pid":%s,"processStartTime":"x"}' "$A_PID" > "$CODEX_HOME/app-server-daemon/daemon.pid"
printf '{"pid":%s,"processStartTime":"x"}' "$B_PID" > "$CODEX_HOME/app-server-daemon/daemon-updater.pid"
run check; is "a clean running daemon passes" "$?" 0
# A recycled pid is not held against the daemon unless it is still a Codex process: a pid
# file outliving its process can be recycled by something else entirely, and that something else
# says nothing about the daemon.
out="$(FOREIGN_PID=$B_PID run check 2>&1)"; rc=$?
is "a recycled updater pid now held by a non-Codex process does not fail" "$rc" 0
out="$(FOREIGN_PID=$A_PID run check 2>&1)"; rc=$?
is "but a recycled SERVER pid held by a non-Codex process is a hard failure" "$rc" 1
is "and says it is not a Codex process" "$(printf '%s' "$out" | grep -c 'not a Codex process')" 1
# `ps` is exactly what a sandbox denies. Inspection failure must fail the check, never pass it.
out="$(PS_FAIL=1 run check 2>&1)"; rc=$?
is "a process that cannot be inspected fails" "$rc" 1
is "and says it could not inspect" "$(printf '%s' "$out" | grep -c 'cannot inspect')" 1
mv "$CODEX_HOME/app-server-daemon/daemon.pid" "$T/daemon.pid.bak"
out="$(run check 2>&1)"; rc=$?
is "a missing server pid file fails" "$rc" 1
is "and names the file" "$(printf '%s' "$out" | grep -c 'daemon.pid')" 1
mv "$T/daemon.pid.bak" "$CODEX_HOME/app-server-daemon/daemon.pid"
kill "$B_PID" 2>/dev/null; sleep 0.5
run check; is "a supervisor pid whose process is gone is skipped, not a failure" "$?" 0
printf '{"pid":%s}' "$B_PID" > "$CODEX_HOME/app-server-daemon/daemon.pid"
run check 2>/dev/null; is "but a server pid whose process is gone is one" "$?" 1
printf '{"pid":%s}' "$A_PID" > "$CODEX_HOME/app-server-daemon/daemon.pid"
echo notRunning > "$STATE"
out="$(run check 2>&1)"; rc=$?
is "a daemon that does not answer fails" "$rc" 1
is "and says so" "$(printf '%s' "$out" | grep -c 'not answering')" 1

echo "D. restart"
PIDDIR="$CODEX_HOME/app-server-daemon"
# recorded <pid>: what Codex writes in a pid file; UNRECORDED=1: without the start in seconds.
recorded() {
  printf '{"pid":%s,"processStartTime":"x"' "$1"
  [ -n "${UNRECORDED:-}" ] \
    || printf ',"processIdentity":{"bootId":"B","uniqueId":7,"startSeconds":%s,"startMicroseconds":712045}' "$STARTED"
  printf '}'
}
alive() { kill -0 "$1" 2>/dev/null && echo alive || echo gone; }
kill "$A_PID" 2>/dev/null
sleep 60 & A_PID=$!
sleep 60 & B_PID=$!
sleep 60 & C_PID=$!   # the server the restarted daemon reports
recorded "$A_PID" > "$PIDDIR/daemon.pid"
recorded "$B_PID" > "$PIDDIR/daemon-updater.pid"
echo running > "$STATE"; : > "$CALLS"; echo "$B_PID" > "$RECYCLED"
FOREIGN_PID="$A_PID" NEW_SERVER_PID="$C_PID" run restart; rc=$?
is "restart ends with a clean running daemon" "$rc" 0
is "it stops the daemon first" "$(grep -c 'codex stop' "$CALLS")" 1
sleep 0.5   # let bash reap the signalled child, or kill -0 still sees a zombie
is "the old daemon's process is signalled, whatever its command line" "$(alive "$A_PID")" gone
is "a recycled pid is not, even if its command line is a daemon's" "$(alive "$B_PID")" alive
is "and the daemon is started again through launchd" "$(grep -c 'launchctl kickstart' "$CALLS")" 1
is "stop happens before the kickstart, not after" \
   "$([ "$(grep -n 'codex stop' "$CALLS" | head -1 | cut -d: -f1)" \
       -lt "$(grep -n 'launchctl kickstart' "$CALLS" | head -1 | cut -d: -f1)" ] && echo yes || echo no)" yes

sleep 60 & A_PID=$!
sleep 60 & B_PID=$!
recorded "$A_PID" > "$PIDDIR/daemon.pid"
recorded "$B_PID" > "$PIDDIR/daemon-updater.pid"
echo notRunning > "$STATE"; : > "$CALLS"
out="$(KICK_STARTS=0 run restart 2>&1)"; rc=$?
is "restart fails when ensure cannot bring the daemon back" "$rc" 1
is "and says so" "$(printf '%s' "$out" | grep -c 'did not start within')" 1

# restarting <server pid> [<updater pid>]: restart a daemon that runs under these.
sleep 300 & N_PID=$!
restarting() {
  rm -f "$PIDDIR/daemon.pid" "$PIDDIR/daemon-updater.pid" "$RECYCLED"
  [ -z "$1" ] || recorded "$1" > "$PIDDIR/daemon.pid"
  [ -z "${2:-}" ] || recorded "$2" > "$PIDDIR/daemon-updater.pid"
  echo running > "$STATE"; : > "$CALLS"
  out="$(NEW_SERVER_PID="$N_PID" run restart 2>&1)"; rc=$?
}
kicks() { grep -c 'launchctl kickstart' "$CALLS"; }
says() { printf '%s' "$out" | grep -c -- "$1"; }
# A live process that ignores TERM, as $S_PID.
stubborn() {
  rm -f "$T/stubborn"
  sh -c 'trap "" TERM; : > "$1"; exec sleep 60' sh "$T/stubborn" & S_PID=$!
  until [ -e "$T/stubborn" ]; do sleep 0.1; done
}
end_stubborn() { kill -9 "$S_PID"; wait "$S_PID"; S_PID=""; } 2>/dev/null

STOP_IGNORED=1 restarting ""
is "a daemon that still answers after the stop fails the restart" "$rc/$(says 'it still answers')" 1/1
is "and launchd is not asked for another" "$(kicks)" 0
STOP_SLOW=2 restarting ""
is "a daemon that stops answering after a moment is restarted" "$rc/$(kicks)" 0/1
stubborn; restarting "$S_PID"
is "a server that outlives the stop fails the restart, by pid" "$rc/$(says "still running ($S_PID)")" 1/1
is "and launchd is not asked for another" "$(kicks)" 0
end_stubborn
sleep 60 & A_PID=$!
stubborn; restarting "$A_PID" "$S_PID"
is "so does an updater that outlives it" "$rc/$(says "still running ($S_PID)")/$(kicks)" 1/1/0
end_stubborn
sleep 60 & A_PID=$!
STOP_RECYCLES="$A_PID" restarting "$A_PID"
is "a pid recycled at the stop is neither signalled nor waited for" \
   "$rc/$(kicks)/$(alive "$A_PID")" 0/1/alive
STARTED=1 recorded "$A_PID" > "$NEXT_RECORD"; restarting "$A_PID"
is "a pid is never paired with the start of another record" "$rc/$(kicks)/$(alive "$A_PID")" 0/1/gone
sleep 60 & A_PID=$!
unverified() { # unverified <what>: $A_PID may be the old daemon or not
  is "$1 is not signalled, and fails the restart" \
     "$rc/$(says "still running ($A_PID)")/$(kicks)/$(alive "$A_PID")" 1/1/0/alive
}
UNRECORDED=1 restarting "$A_PID"
unverified "a process recorded without its start"
PS_SAYS="some time ago" restarting "$A_PID"
unverified "one whose start makes no sense"
STOP_HIDES="$A_PID" restarting "$A_PID"
unverified "one that ps does not show"
rm -f "$UNREADABLE"
FOREIGN_PID="$N_PID" restarting ""
is "a restart that cannot verify the new daemon fails" "$rc/$(kicks)" 1/1
for sig in HUP INT; do
  STOP_SIGNAL=$sig restarting ""
  is "a SIG$sig during the stop does not leave the daemon stopped" "$rc/$(kicks)" 0/1
done

echo "D2. update"
mkdir -p "$T/home"
question="codex-daemon: updating restarts the daemon, which interrupts any running review. Continue? [y/N] "
# updating [<arg>...]: update a running daemon from a folder that is not ~; answers come on stdin.
updating() {
  rm -f "$PIDDIR/daemon.pid" "$PIDDIR/daemon-updater.pid"
  echo running > "$STATE"; : > "$CALLS"
  out="$(cd "$T/stub" && HOME="$T/home" NEW_SERVER_PID="$N_PID" run update "$@" 2>&1)"; rc=$?
}
asked() { case "$out" in "$question"*) echo asked ;; *) echo "not asked" ;; esac; }
updating --yes </dev/null
is "it updates from ~, then restarts through launchd" "$rc:$(tr '\n' '|' < "$CALLS")" \
   "0:codex update in $(cd "$T/home" && pwd -P)|codex stop|launchctl kickstart gui/$(id -u)/be.netronix.codex-app-server|"
is "--yes asks nothing" "$(asked)" "not asked"
for answer in y YES; do
  echo "$answer" > "$T/answer"; updating < "$T/answer"
  is "'$answer' to the question updates" "$rc/$(asked)/$(grep -c 'codex update' "$CALLS")/$(kicks)" 0/asked/1/1
done
for answer in n "" yesterday; do
  echo "$answer" > "$T/answer"; updating < "$T/answer"
  is "'$answer' changes nothing" "$rc/$(asked)/$(says 'not updated')/$(wc -c < "$CALLS" | tr -d ' ')" 1/asked/1/0
done
updating </dev/null
is "nor does no answer" "$rc/$(asked)/$(says 'not updated')/$(wc -c < "$CALLS" | tr -d ' ')" 1/asked/1/0
UPDATE_FAIL=1 updating --yes
is "a failed update still restarts the daemon, and fails" \
   "$rc/$(says 'package was not updated')/$(grep -c 'codex stop' "$CALLS")/$(kicks)" 1/1/1/1
UPDATE_FAIL=1 KICK_STARTS=0 updating --yes
is "a failed update and a failed restart are both reported" \
   "$rc/$(says 'package was not updated')/$(says 'did not start within')" 1/1/1
# PIPE: a Ctrl-C also ends the `tee` the output may go to.
for sig in HUP INT PIPE; do
  UPDATE_SIGNAL=$sig updating --yes
  is "a SIG$sig during the update still restarts the daemon through launchd, and fails" \
     "$rc/$(grep -c 'codex stop' "$CALLS")/$(kicks)" 1/1/1
done
# A closed terminal also takes the messages' way out.
rm -f "$PIDDIR/daemon.pid"; echo running > "$STATE"; : > "$CALLS"
UPDATE_FAIL=1 HOME="$T/home" NEW_SERVER_PID="$N_PID" run update --yes >/dev/null 2>&-; rc=$?
is "so does a failed update that cannot say so" "$rc/$(grep -c 'codex stop' "$CALLS")/$(kicks)" 1/1/1
for args in --bogus "--yes extra"; do
  echo y > "$T/answer"; updating $args < "$T/answer"
  is "'update $args' is a usage error" "$rc/$(says 'usage:')/$(wc -c < "$CALLS" | tr -d ' ')" 1/1/0
done
echo notRunning > "$STATE"; : > "$CALLS"
rm -f "$PIDDIR/daemon.pid"
NEW_SERVER_PID="$N_PID" HOME="$T/home" run update --yes >/dev/null 2>&1; rc=$?
is "with no daemon running it updates and starts one" "$rc/$(grep -c 'codex update' "$CALLS")/$(kicks)" 0/1/1

echo "F. an import of the Claude Code setup holds reviews (spec 2026-12-25-codex-claude-import)"
sleep 600 & F_PID=$!
# next_server: a restart signals the old server, so each one gets a new process as $G_PID.
next_server() { sleep 600 & G_PID=$!; }
DB="$CODEX_HOME/state_5.sqlite"
# running: a daemon that passes the process checks.
running() { rm -f "$PIDDIR/daemon-updater.pid" "$RECYCLED"; recorded "$F_PID" > "$PIDDIR/daemon.pid"; echo running > "$STATE"; }
rows() { # rows <id>...: Codex's record of imports holds exactly these, in WAL mode as Codex keeps it
  rm -f "$DB" "$DB-wal" "$DB-shm"
  /usr/bin/sqlite3 "$DB" "pragma journal_mode = wal" >/dev/null
  /usr/bin/sqlite3 "$DB" "create table external_agent_config_imports (import_id text primary key, completed_at_ms integer not null, successes text not null, failures text not null, provider_id text)"
  for id in "$@"; do /usr/bin/sqlite3 "$DB" "insert into external_agent_config_imports values ('$id', 1, '[]', '[]', 'claude-code')"; done
  /usr/bin/sqlite3 "$DB" "pragma wal_checkpoint(truncate)" >/dev/null
  rm -f "$DB-wal" "$DB-shm"
}
checking() { running; out="$(run check 2>&1)"; rc=$?; }
clean_restart() { running; next_server; : > "$CALLS"; out="$(NEW_SERVER_PID="$G_PID" run restart 2>&1)"; rc=$?; F_PID="$G_PID"; }
seen() { [ -e "$CODEX_DAEMON_STATE/import-seen" ] && echo seen || echo no; }
cfg() { printf '%s\n' "$1" >> "$CODEX_HOME/config.toml"; }
hold() { mkdir -p "$CODEX_DAEMON_STATE"; /usr/bin/lockf -k "$CODEX_DAEMON_STATE/lock" sleep "$1" & HOLD=$!; sleep 0.5; }

clean_home; checking
is "a clean home with no import on record passes" "$rc/$(seen)" 0/no
is "and says nothing" "$out" ""
clean_home; running; out="$(CHEZMOI_FILES_UNDER="$CODEX_DAEMON_STATE" run check 2>&1)"; rc=$?
is "the look gives chezmoi no file outside the state folder, where a sandbox could write" "$rc/$out" "0/"
is "and leaves none of its own behind" "$(find "$CODEX_DAEMON_STATE" -name 'look.*' | wc -l | tr -d ' ')" 0

# sign <label> <words in the cause> <setup>: one sign of an import, alone
sign() {
  clean_home; eval "$3"; checking
  is "$1 fails the check" "$rc" 1
  is "and it names it" "$(printf '%s' "$out" | grep -c -- "$2")" 1
  is "and the look is remembered" "$(seen)" seen
  is "and the remedy is named" "$(printf '%s' "$out" | grep -c 'chezmoi apply, then codex-daemon restart')" 1
}
sign "a hooks.json" 'hooks.json exists' ': > "$CODEX_HOME/hooks.json"'
sign "a hooks folder" 'hooks exists' 'mkdir "$CODEX_HOME/hooks"'
sign "an agents folder" 'agents exists' 'mkdir "$CODEX_HOME/agents"'
sign "imported memory" 'memories/extensions/external_agent_import exists' 'mkdir -p "$CODEX_HOME/memories/extensions/external_agent_import"'
sign "imported memory under v2" 'memories_v2/extensions/external_agent_import exists' 'mkdir -p "$CODEX_HOME/memories_v2/extensions/external_agent_import"'
sign "an unlisted skill" 'skill imported-one' 'mkdir "$AGENTS_SKILLS/imported-one"'
sign "an extra file in a first-party skill" 'merge-request/extra.md' ': > "$AGENTS_SKILLS/merge-request/extra.md"'
sign "the sync switch" 'external-agent-import-sync-enabled is on' 'printf "external-agent-import-sync-enabled = true\n" > "$T/sw"; sed -i "" "s/external-agent-import-sync-enabled = false/external-agent-import-sync-enabled = true/" "$CODEX_HOME/config.toml"'
sign "a marketplace" 'marketplace otherplace' 'cfg "[marketplaces.otherplace]"; cfg "source_type = \"git\""'
sign "a plugin" 'plugin x.y@otherplace' 'cfg "[plugins.\"x.y@otherplace\"]"; cfg "enabled = true"'
sign "a plugin by its last @" 'plugin a@agent-skills@otherplace' 'cfg "[plugins.\"a@agent-skills@otherplace\"]"; cfg "enabled = true"'
sign "trust for a hooks file" 'hook trust /h/.codex/hooks.json:stop:0:0' 'cfg "[hooks.state.\"/h/.codex/hooks.json:stop:0:0\"]"; cfg "trusted_hash = \"x\""'
sign "trust for another marketplace's plugin" 'hook trust x@otherplace:hooks/hooks.json:stop:0:0' 'cfg "[hooks.state.\"x@otherplace:hooks/hooks.json:stop:0:0\"]"; cfg "trusted_hash = \"x\""'
sign "trust without the colon" 'hook trust x@agent-skills$' 'cfg "[hooks.state.\"x@agent-skills\"]"; cfg "trusted_hash = \"x\""'
sign "trust without a plugin id" 'hook trust @agent-skills:hooks' 'cfg "[hooks.state.\"@agent-skills:hooks/hooks.json:stop:0:0\"]"; cfg "trusted_hash = \"x\""'
sign "a memory folder that cannot be looked into" 'external_agent_import cannot be looked at' 'chmod 000 "$CODEX_HOME/memories/extensions"'
chmod 755 "$CODEX_HOME/memories/extensions"
sign "a skills folder that cannot be read" 'skills cannot be read' 'chmod 000 "$AGENTS_SKILLS"'
chmod 755 "$AGENTS_SKILLS"
sign "an MCP server" 'MCP server imported' 'cfg "[mcp_servers.imported]"; cfg "command = \"x\""; cfg "enabled = false"'
sign "an environment key" 'shell_environment_policy.set.FAKE_TOKEN' 'cfg "FAKE_TOKEN = \"invented-value\""'
is "and never its value" "$(printf '%s' "$out" | grep -c 'invented-value')" 0
sign "inherit" 'shell_environment_policy.inherit' 'cfg "[shell_environment_policy]"; cfg "inherit = \"core\""'
sign "a sandbox mode" 'sandbox_mode' 'printf "sandbox_mode = \"workspace-write\"\n%s\n" "$(cat "$CODEX_HOME/config.toml")" > "$CODEX_HOME/config.toml"'
sign "a config that does not parse" 'config.toml cannot be read' 'echo "= = =" >> "$CODEX_HOME/config.toml"'
sign "a missing config" 'config.toml cannot be read' 'rm "$CODEX_HOME/config.toml"'
sign "a missing allowlist" 'allowlist' 'mv "$CODEX_DAEMON_ALLOWLIST" "$T/allow.off"'
mv "$T/allow.off" "$CODEX_DAEMON_ALLOWLIST"
cp "$CODEX_DAEMON_ALLOWLIST" "$T/allow.off"
sign "an allowlist whose list is a string" 'allowlist' '/usr/bin/python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); d[\"shell_env\"]=d[\"shell_env\"][0]; json.dump(d,open(sys.argv[1],\"w\"))" "$CODEX_DAEMON_ALLOWLIST"; cfg "NODE_REPL = \"x\""'
mv "$T/allow.off" "$CODEX_DAEMON_ALLOWLIST"
clean_home; running; out="$(NO_CHEZMOI=1 run check 2>&1)"; rc=$?
is "a reader that cannot run fails the check" "$rc/$(printf '%s' "$out" | grep -c 'config.toml cannot be read')" 1/1
clean_home; mkdir "$AGENTS_SKILLS/.DS_Store.d"; : > "$AGENTS_SKILLS/.DS_Store"; rmdir "$AGENTS_SKILLS/.DS_Store.d"; checking
is "Finder's .DS_Store in the skills folder is not a skill" "$rc" 0
clean_home; cfg '[marketplaces.agent-skills]'; cfg 'source_type = "git"'; cfg '[plugins."agent-skills@agent-skills"]'; cfg 'enabled = true'
cfg '[hooks.state."agent-skills@agent-skills:hooks/hooks.json:session_start:0:0"]'; cfg 'trusted_hash = "x"'
cfg '[mcp_servers.node_repl]'; cfg 'command = "x"'; cfg 'enabled = false'; checking
is "everything on the allowlist passes" "$rc" 0
clean_home; cfg '[mcp_servers.node_repl]'; cfg 'command = "x"'; cfg 'startup_timeout_sec = 120'; checking
is "the app's own server, rewritten without enabled, is no import" "$rc/$(seen)" 0/no

echo "F2. what a look saw stays until a clean restart"
clean_home; : > "$CODEX_HOME/hooks.json"; checking
rm "$CODEX_HOME/hooks.json"; checking
is "a sign that apply cleaned still fails the next check" "$rc/$(printf '%s' "$out" | grep -c 'an earlier check or restart found an import')" 1/1
clean_restart
is "a restart from a clean home ends well" "$rc" 0
is "and clears what was seen" "$(seen)" no
checking
is "and the check passes after it" "$rc" 0

clean_home; rows imp-1; checking
is "an import on record that no restart cleared fails the check" "$rc/$(printf '%s' "$out" | grep -c 'imp-1')" 1/1
is "though no look found anything" "$(seen)" no
clean_restart; checking
is "apply, restart, check passes" "$rc" 0
is "the cleared ids are kept" "$(cat "$CODEX_DAEMON_STATE/imports-cleared")" imp-1
rows imp-1 imp-2; checking
is "a later import fails it again, by its id alone" "$rc/$(printf '%s' "$out" | grep -c 'imp-2')/$(printf '%s' "$out" | grep -c 'imp-1')" 1/1/0

clean_home; rows imp-1; clean_restart
: > "$CODEX_HOME/hooks.json"; clean_restart
is "a restart with the home dirty still starts the daemon" "$(grep -c 'launchctl kickstart' "$CALLS")" 1
is "but fails, naming what it found" "$rc/$(printf '%s' "$out" | grep -c 'hooks.json exists')" 1/1
is "and revokes what an earlier one cleared" "$(seen)/$([ -e "$CODEX_DAEMON_STATE/imports-cleared" ] && echo kept || echo revoked)" seen/revoked
rm "$CODEX_HOME/hooks.json"; checking
is "so the same rows fail the check once apply has cleaned" "$rc" 1
clean_restart; checking
is "until a clean restart" "$rc" 0

clean_home; rows imp-1
running; next_server; : > "$CALLS"
CHEZMOI_HOOK="/usr/bin/sqlite3 '$DB' \"insert or ignore into external_agent_config_imports values ('imp-late', 1, '[]', '[]', 'claude-code')\"" \
  NEW_SERVER_PID="$G_PID" run restart >/dev/null 2>&1
F_PID="$G_PID"
is "a row that lands during the restart's look is not cleared" "$(grep -c imp-late "$CODEX_DAEMON_STATE/imports-cleared")" 0
checking
is "and the next check refuses it" "$rc/$(printf '%s' "$out" | grep -c 'imp-late')" 1/1

clean_home; rows imp-1
is "the fixture is a WAL database closed cleanly, without its side files" \
   "$(/usr/bin/xxd -s 18 -l 2 -p "$DB")/$(find "$DB-wal" "$DB-shm" 2>/dev/null | wc -l | tr -d ' ')" 0202/0
# The writer keeps the database open, its row in the WAL alone, until the check has ended.
rm -f "$T/wal-in" "$T/wal-done"
( WAL_T="$T" exec /usr/bin/sqlite3 "$DB" <<'Q' >/dev/null 2>&1
insert into external_agent_config_imports values ('imp-wal', 1, '[]', '[]', 'claude-code');
.shell : > "$WAL_T/wal-in"; i=0; until [ -e "$WAL_T/wal-done" ] || [ "$i" -ge 300 ]; do sleep 0.1; i=$((i + 1)); done
Q
) & WALPID=$!
i=0; until [ -e "$T/wal-in" ] || [ "$i" -ge 100 ]; do sleep 0.1; i=$((i + 1)); done
checking
is "rows still in the WAL of a database Codex has open are read too" \
   "$([ -e "$T/wal-in" ] && [ -s "$DB-wal" ] && echo held || echo "not held")/$(printf '%s' "$out" | grep -c 'imp-wal')" held/1
: > "$T/wal-done"; wait "$WALPID" 2>/dev/null

clean_home; ln -s "$T/nowhere/state.sqlite" "$CODEX_HOME/state_7.sqlite"; checking; rm "$CODEX_HOME/state_7.sqlite"
is "a database that is a link to nowhere reachable fails the check" "$rc/$(printf '%s' "$out" | grep -c 'cannot be read')" 1/1
clean_home; rows; mv "$DB" "$T/elsewhere.sqlite"; ln -s "$T/elsewhere.sqlite" "$DB"; checking; rm "$DB" "$T/elsewhere.sqlite"
is "and so does one that is a link to a readable database" "$rc/$(printf '%s' "$out" | grep -c 'cannot be read')" 1/1

clean_home; mkdir "$CODEX_HOME/state_9.sqlite"; running; next_server; : > "$CALLS"
NEW_SERVER_PID="$G_PID" run restart 2>&1 | true
F_PID="$G_PID"
is "a restart whose reader has gone still starts the daemon, also when it has something to say" "$(grep -c 'launchctl kickstart' "$CALLS")" 1
rmdir "$CODEX_HOME/state_9.sqlite"

clean_home; : > "$AGENTS_SKILLS/merge-request/.DS_Store"; checking
is "Finder's .DS_Store inside a first-party skill is not an import" "$rc" 0

clean_home; running; hold 3
(run check >/dev/null 2>&1; echo $? > "$T/held.rc") & W=$!
sleep 1; echo notRunning > "$STATE"
wait "$W"; wait "$HOLD" 2>/dev/null
is "a daemon that stopped while the check waited on the lock fails it" "$(cat "$T/held.rc")" 1

clean_home; rows imp-1; clean_restart; : > "$CODEX_HOME/hooks.json"
running; next_server; : > "$CALLS"; chmod 555 "$CODEX_DAEMON_STATE"
out="$(NEW_SERVER_PID="$G_PID" run restart 2>&1)"; rc=$?
chmod 755 "$CODEX_DAEMON_STATE"
is "a restart that could not record what it finds stops nothing" "$rc/$(grep -c 'codex stop' "$CALLS")/$(printf '%s' "$out" | grep -c 'cannot write')" 1/0/1

clean_home; rows imp-1; running; next_server; : > "$CALLS"; mkdir -p "$CODEX_DAEMON_STATE/imports-cleared.new"
out="$(NEW_SERVER_PID="$G_PID" run restart 2>&1)"; rc=$?; F_PID="$G_PID"
is "a clean restart that cannot store what it cleared fails, with the daemon started and the refusal kept" \
   "$rc/$(grep -c 'launchctl kickstart' "$CALLS")/$(seen)" 1/1/seen
rmdir "$CODEX_DAEMON_STATE/imports-cleared.new"

clean_home; rows imp-1; running; next_server; : > "$CALLS"; mkdir -p "$CODEX_DAEMON_STATE/imports-cleared"
out="$(NEW_SERVER_PID="$G_PID" run restart 2>&1)"; rc=$?; F_PID="$G_PID"
is "nor does one whose stored ids cannot be read back" "$rc/$(seen)" 1/seen

clean_home; running; next_server; : > "$CALLS"; mkdir -p "$CODEX_DAEMON_STATE/imports-cleared"
out="$(NEW_SERVER_PID="$G_PID" run restart 2>&1)"; rc=$?; F_PID="$G_PID"
is "also when there are no ids to store" "$rc/$(seen)" 1/seen

clean_home; checking; : > "$CODEX_HOME/hooks.json"; running
out="$(CHEZMOI_HOOK="chmod 555 '$CODEX_DAEMON_STATE'" run check 2>&1)"; rc=$?
chmod 755 "$CODEX_DAEMON_STATE"; rm "$CODEX_HOME/hooks.json"; checking
is "a state folder that stops taking writes during the look loses no finding" "$rc/$(seen)" 1/seen

clean_home; : > "$CODEX_HOME/hooks.json"; running
# Job control gives the check a process group of its own, so the signal reaches it as a
# Ctrl-C would: the lock's holder, the check under it and the look.
set -m
rm -f "$T/in-look"
CHEZMOI_HOOK=": > '$T/in-look'; sleep 3" run check >/dev/null 2>&1 & W=$!
set +m
# The hook says when the look has begun; the check must then end by the signal, not by itself.
i=0; until [ -e "$T/in-look" ] || [ "$i" -ge 100 ] || ! kill -0 "$W" 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
sent="never looked"
[ ! -e "$T/in-look" ] || { kill -TERM -- "-$W"; sent=$?; }
wait "$W" 2>/dev/null; ended=$?
rm "$CODEX_HOME/hooks.json"; sleep 3; checking
is "a check interrupted during its look keeps the refusal" \
   "$sent/$([ "$ended" -gt 128 ] && echo by-signal || echo "$ended")/$rc/$(seen)" 0/by-signal/1/seen

clean_home; checking; : > "$CODEX_HOME/hooks.json"; chmod 555 "$CODEX_DAEMON_STATE"; checking; chmod 755 "$CODEX_DAEMON_STATE"
is "a check that could not record what it finds fails without looking" \
   "$rc/$(printf '%s' "$out" | grep -c 'cannot write')/$(printf '%s' "$out" | grep -c 'hooks.json exists')" 1/1/0

clean_home; running; : > "$CALLS"
out="$(STOP_IGNORED=1 run restart 2>&1)"; rc=$?
is "a restart that stopped nothing leaves no refusal behind" "$rc/$(seen)" 1/no
next_server; F_PID="$G_PID"   # that restart signalled the server it was given

clean_home; rows imp-1; chmod 311 "$CODEX_HOME"; checking; chmod 755 "$CODEX_HOME"
is "a Codex home that cannot be listed fails the check" "$rc/$(printf '%s' "$out" | grep -c 'cannot be read')" 1/1

clean_home; printf 'not a database' > "$DB"; checking
is "a record of imports that cannot be read fails the check" "$rc/$(printf '%s' "$out" | grep -c 'cannot be read')" 1/1
clean_home; /usr/bin/sqlite3 "$DB" "create table other (x)"; checking
is "a database without the table means no import" "$rc" 0

echo "F3. check and restart share one lock"
clean_home; : > "$CODEX_HOME/hooks.json"; running; hold 3
(run check >"$T/held.out" 2>&1; echo $? > "$T/held.rc") & W=$!
sleep 1
is "a check that waits on the lock has not looked" "$(seen)" no
wait "$W"; wait "$HOLD" 2>/dev/null
is "and looks once it is released" "$(cat "$T/held.rc")/$(seen)" 1/seen
clean_home; : > "$CODEX_HOME/hooks.json"; running; hold 4
out="$(CODEX_DAEMON_LOCK_WAIT=1 run check 2>&1)"; rc=$?
is "a check that cannot take the lock in time fails, without looking" "$rc/$(printf '%s' "$out" | grep -c 'lock')/$(seen)" 1/1/no
wait "$HOLD" 2>/dev/null
clean_home; rows imp-1; running; next_server; : > "$CALLS"; hold 3
(NEW_SERVER_PID="$G_PID" run restart >/dev/null 2>&1; echo $? > "$T/held.rc") & W=$!
sleep 1
is "a restart that waits on the lock has stopped nothing" "$(grep -c 'codex stop' "$CALLS")" 0
wait "$W"; wait "$HOLD" 2>/dev/null
F_PID="$G_PID"
is "and restarts and clears once it is released" "$(cat "$T/held.rc")/$(cat "$CODEX_DAEMON_STATE/imports-cleared" 2>/dev/null)" 0/imp-1
clean_home; running; mkdir -p "$CODEX_DAEMON_STATE"
# pgrep is denied in the sandbox, so the holder's child names itself.
/usr/bin/lockf "$CODEX_DAEMON_STATE/lock" /bin/sh -c 'echo $$ > "$1"; exec sleep 600' sh "$T/holder.pid" & HOLD=$!; sleep 0.5
kill -9 "$HOLD" "$(cat "$T/holder.pid")" 2>/dev/null; wait "$HOLD" 2>/dev/null
out="$(CODEX_DAEMON_LOCK_WAIT=1 run check 2>&1)"; rc=$?
is "a lock whose holder was killed blocks nothing" "$rc" 0

echo "F3b. update takes the lock and the record before the CLI runs"
clean_home; hold 4
CODEX_DAEMON_LOCK_WAIT=1 updating --yes </dev/null; wait "$HOLD" 2>/dev/null
is "an update that cannot take the lock runs nothing, the CLI included" "$rc/$(wc -l < "$CALLS" | tr -d ' ')/$(says 'holds the lock')" 1/0/1
clean_home; mkdir -p "$CODEX_DAEMON_STATE"; : > "$CODEX_DAEMON_STATE/lock"; chmod 555 "$CODEX_DAEMON_STATE"
updating --yes </dev/null; chmod 755 "$CODEX_DAEMON_STATE"
is "nor does one that cannot record what its restart finds" "$rc/$(wc -l < "$CALLS" | tr -d ' ')/$(says 'cannot write')" 1/0/1
clean_home; rows imp-1; updating --yes </dev/null
is "an update from a clean home clears what Codex has on record, as a restart does" \
   "$rc/$(kicks)/$(cat "$CODEX_DAEMON_STATE/imports-cleared" 2>/dev/null)/$(seen)" 0/1/imp-1/no
clean_home; STOP_IGNORED=1 updating --yes </dev/null
is "an update whose stop fails keeps the refusal: the CLI may have restarted the daemon" \
   "$rc/$(grep -c 'codex update' "$CALLS")/$(kicks)/$(seen)" 1/1/0/seen
mkdir -p "$T/ro"; chmod 555 "$T/ro"
is "real-bin writes nothing, so it answers from a folder it cannot write" "$(cd "$T/ro" && TMPDIR="$T/ro" run real-bin)" "$real_path"

echo "F4. the allowlist the check reads is the one the data file holds"
jq_list() { /usr/bin/python3 -I -c 'import json,sys; print(" ".join(sorted(json.load(open(sys.argv[1]))[sys.argv[2]])))' "$CODEX_DAEMON_ALLOWLIST" "$1"; }
is "its first-party skills are the folders under dot_agents/skills" "$(jq_list skills)" "$(cd "$ROOT/dot_agents/skills" && ls -d */ | tr -d / | sort | tr '\n' ' ' | sed 's/ $//')"
is "each of which holds only SKILL.md" "$(cd "$ROOT/dot_agents/skills" && find . -type f ! -name SKILL.md | head -1)" ""
is "its external skills are the externals under .agents/skills" "$(jq_list skills_external)" \
   "$(sed -n 's|^\["\.agents/skills/\([^"]*\)"\]$|\1|p' "$ROOT/.chezmoiexternal.toml" | sort | tr '\n' ' ' | sed 's/ $//')"
clean_home

echo "E. the LaunchAgent"
rendered="$T/agent.plist"
# A decoy default source with broken data: a render that omits --source reads it and fails.
# Every render below runs against it, so each "renders" and "is valid" assertion also pins
# that the template renders from the checkout it runs from, not the default source.
mkdir -p "$T/decoy/chezmoi/.chezmoidata"; echo '= not toml' > "$T/decoy/chezmoi/.chezmoidata/broken.toml"
XDG_DATA_HOME="$T/decoy" chezmoi execute-template --source "$ROOT" --file "$PLIST" > "$rendered" 2>"$T/tpl.err" \
  || { _fail "the plist template renders" "$(head -c 200 "$T/tpl.err")"; }
if plutil -lint "$rendered" >/dev/null 2>&1; then _pass "the rendered plist is valid"; else _fail "the rendered plist is valid" "$(plutil -lint "$rendered" 2>&1)"; fi
rendered_intel="$T/agent-intel.plist"
if XDG_DATA_HOME="$T/decoy" chezmoi execute-template --source "$ROOT" --override-data '{"is_arm":false}' --file "$PLIST" \
     > "$rendered_intel" 2>"$T/tpl-intel.err"; then
  _pass "the plist template also renders for is_arm=false"
else
  _fail "the plist template also renders for is_arm=false" "$(head -c 200 "$T/tpl-intel.err")"
fi
if plutil -lint "$rendered_intel" >/dev/null 2>&1; then _pass "the intel-rendered plist is valid"; else _fail "the intel-rendered plist is valid" "$(plutil -lint "$rendered_intel" 2>&1)"; fi
x() { plutil -extract "$1" raw -o - "$rendered" 2>/dev/null; }
is "the label is the one codex-daemon kickstarts" "$(x Label)" "be.netronix.codex-app-server"
is "it runs through /bin/sh -c" "$(x ProgramArguments.0) $(x ProgramArguments.1)" "/bin/sh -c"
cmd="$(x ProgramArguments.2)"
is "it execs the real Homebrew binary's daemon start" \
   "$(printf '%s' "$cmd" | grep -cE "exec '/opt/homebrew/bin/codex' app-server daemon start ")" 1
is "the program is the real Homebrew binary, not the launcher" \
   "$(printf '%s' "$cmd" | grep -c '/\.local/bin/')" 0
is "launchd opens no log path itself (it cannot create a missing directory)" \
   "$(x StandardOutPath >/dev/null 2>&1 && echo set || echo unset)/$(x StandardErrorPath >/dev/null 2>&1 && echo set || echo unset)" "unset/unset"
# Run the rendered command with HOME and the binary swapped for a scratch dir and a stub: on
# a machine without ~/.local/state it must create it and append both streams to the log.
home_q="$(printf '%s' "$HOME" | sed 's/[][\.*^$/]/\\&/g')"
printf '#!/bin/sh\necho "out $*"; echo err >&2\n' > "$T/fakecodex"; chmod +x "$T/fakecodex"
run_cmd="$(printf '%s' "$cmd" | sed -e "s/$home_q/${T//\//\\/}\/home/g" -e "s#'/opt/homebrew/bin/codex'#'$T/fakecodex'#")"
/bin/sh -c "$run_cmd"; /bin/sh -c "$run_cmd"
is "it creates ~/.local/state when missing" "$([ -d "$T/home/.local/state" ] && echo yes || echo no)" yes
is "it appends stdout and stderr to ~/.local/state/codex-daemon.log" \
   "$(tr '\n' '|' < "$T/home/.local/state/codex-daemon.log")" "out app-server daemon start|err|out app-server daemon start|err|"
is "it runs at load" "$(x RunAtLoad)" true
is "launchd does not reap the daemon when start returns" "$(x AbandonProcessGroup)" true
is "it is not kept alive by launchd (the daemon supervises itself)" "$(x KeepAlive >/dev/null 2>&1 && echo set || echo unset)" unset
for r in "$rendered" "$rendered_intel"; do
  tag="$(basename "$r" .plist)"
  xr() { plutil -extract "EnvironmentVariables.$1" raw -o - "$r" 2>/dev/null; }
  is "$tag: XDG_CONFIG_HOME mirrors the strict XDG layout" "$(xr XDG_CONFIG_HOME)" "$HOME/.config"
  is "$tag: XDG_DATA_HOME mirrors the strict XDG layout" "$(xr XDG_DATA_HOME)" "$HOME/.local/share"
  is "$tag: XDG_STATE_HOME mirrors the strict XDG layout" "$(xr XDG_STATE_HOME)" "$HOME/.local/state"
  is "$tag: XDG_CACHE_HOME mirrors the strict XDG layout" "$(xr XDG_CACHE_HOME)" "$HOME/.cache"
done
is "the PATH covers the mise shims" "$(x EnvironmentVariables.PATH | grep -c '/.local/share/mise/shims')" 1

echo
echo "RESULT: $pass passed, $((pass + fail)) total, $fail failed"
[ "$fail" -eq 0 ]
