#!/usr/bin/env bash
# Tests for the Little Snitch agent access: the root helper (.scripts/little-snitch-root.sh) and
# its installer (.scripts/install-little-snitch-access.sh).
# The helper has no test switch. Each run uses a copy whose four fixed-path lines (TOOL,
# WORK_PARENT, CODESIGN, JQ) are rewritten to a scratch root with stub tools: no sudo, no real
# Little Snitch tool, nothing under /Library, /private/etc or the real state folder. The installer
# runs in a scratch root (its test mode, no sudo), and outside test mode only as a copy whose four
# fixed lines (SUDO, HELPER_DIR, SUDOERS_DIR, VISUDO) point at traps.
# Fixtures hold invented rules only. Run: ./tests/little-snitch-access.test.sh
# Sections: A helper, B installer. Further sections go above the "end of sections" marker.
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$SRC/.scripts/little-snitch-root.sh"
pass=0; fail=0; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
ok(){ if "${@:2}"; then _pass "$1"; else _fail "$1"; fi; }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC)"; }

INSTALLER="$SRC/.scripts/install-little-snitch-access.sh"
for f in "$HELPER" "$INSTALLER" /usr/sbin/visudo; do
  [ -f "$f" ] || { echo "missing script under test: $f"; exit 2; }
done

T=$(mktemp -d "${TMPDIR:-/tmp}/lsaccess.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
T=$(cd "$T" && pwd -P)                       # /tmp is a symlink to /private/tmp on macOS
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$T" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; rmdir "$T"; exit 2;; esac
cleanup(){
  [ -f "$T/k/pid" ] && kill -9 "$(cat "$T/k/pid")" 2>/dev/null
  [ -n "${HOLDER_PID:-}" ] && kill "$HOLDER_PID" 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT

J(){ HOME=/var/empty /usr/bin/jq "$@"; }
BIG_LIVE=123456789012345678901234567890   # the live setting globalDefaults.big
BIG_RULE=987654321098765432109876543210   # a rule's serial: a different number, so each is checked at its own field
REQ='=identifier littlesnitch and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = MLZF7K7B5R'
LIMIT=20971520
PREFIX='be.netronix.little-snitch: '
SENTINEL=SENTINEL-RULE-TEXT

# --- the stub tools and the helper copy -----------------------------------------------------
K="$T/k"; FX="$T/fx"; WORKD="$T/work"; APP="$T/app"
mkdir -m 700 "$K" "$FX" "$WORKD" "$APP" "$T/bin" "$T/home"

cat > "$APP/littlesnitch" <<EOF
#!/bin/bash
{ echo "CALL \$0"; printf '%s\n' "\$@"; } >> "$T/calls"
echo "pwd=\$(pwd -P) PATH=\$PATH HOME=\$HOME LC_ALL=\${LC_ALL-unset} umask=\$(umask)" >> "$T/toolenv"
echo $SENTINEL >&2
if [ -e "$K/hang" ] && [ "\$(cat "$K/hang")" = "\$1" ]; then
  echo \$\$ > "$K/pid"
  [ -e "$K/ignoreterm" ] && trap '' TERM
  exec /bin/sleep 300
fi
case "\$1" in
  export-model)
    [ -e "$K/export-fail" ] && exit 1
    /bin/cat "$FX/live.json" ;;
  restore-model)
    [ -e "$K/restore-fail" ] && exit 1
    for a in "\$@"; do last=\$a; done
    /bin/cp "\$last" "$T/restored.json" ;;
esac
EOF
chmod 755 "$APP/littlesnitch"

cat > "$T/bin/codesign" <<EOF
#!/bin/bash
printf '%s\n' "\$@" >> "$T/codesign-calls"
echo $SENTINEL >&2
[ -e "$K/codesign-fail" ] && exit 1
exit 0
EOF
chmod 755 "$T/bin/codesign"

# mkhelper <dest> <tool path>: copy the helper, rewriting its four fixed-path lines; exit 2
# unless each matched exactly one line.
mkhelper(){
  local dest=$1 tool=$2 counts
  counts=$(/usr/bin/awk -v tool="$tool" -v work="$WORKD" -v cs="$T/bin/codesign" -v out="$dest" '
    BEGIN {
      pat[1] = "TOOL=\047/Applications/Little Snitch.app/Contents/Components/littlesnitch\047"
      rep[1] = "TOOL=\047" tool "\047"
      pat[2] = "WORK_PARENT=/private/var/root"; rep[2] = "WORK_PARENT=" work
      pat[3] = "CODESIGN=/usr/bin/codesign";    rep[3] = "CODESIGN=" cs
      pat[4] = "JQ=/usr/bin/jq";                rep[4] = "JQ=/usr/bin/jq"
    }
    { line = $0
      for (i = 1; i <= 4; i++) if ($0 == pat[i]) { n[i]++; line = rep[i] }
      print line > out }
    END { print n[1] + 0, n[2] + 0, n[3] + 0, n[4] + 0 }' "$HELPER")
  [ "$counts" = "1 1 1 1" ] || { echo "the four fixed-path lines did not each match once ($counts)"; exit 2; }
  chmod 755 "$dest"
}
H="$T/helper"
mkhelper "$H" "$APP/littlesnitch"
# inject <file> <exact line> <replacement text>: rewrite one line of a helper copy (to put a
# self-signal where a real one cannot be timed); exit 2 unless it matched exactly once.
inject(){
  local n
  n=$(PAT="$2" REP="$3" /usr/bin/awk 'BEGIN { pat = ENVIRON["PAT"]; rep = ENVIRON["REP"] }
    $0 == pat { c++; print rep; next } { print } END { print c + 0 > "/dev/stderr" }' "$1" 2>&1 >"$1.new")
  [ "$n" = 1 ] || { echo "inject: the line did not match exactly once ($n): $2"; exit 2; }
  mv "$1.new" "$1"; chmod 755 "$1"
}

# --- fixtures ---------------------------------------------------------------------------------
LIVE="$FX/live.json"; LIVE_GOOD="$FX/live-good.json"
printf '%s\n' '{"globalDefaults":{"big":123456789012345678901234567890,"f":0.1,"mode":"example"},"users":[{"uid":0,"name":"root"},{"uid":501,"name":"example"}],"rules":[{"action":"allow","process":"/usr/bin/example","remote":{"domains":"example.com"},"lastUsed":1,"useCount":3},{"action":"deny","process":"/usr/bin/example-two","remote":{"domains":"example.org"}}]}' > "$LIVE_GOOD"
GOODIN="$T/good-in.json"
printf '%s\n' '[{"action":"allow","process":"/usr/bin/example","remote":{"domains":"example.com"},"serial":987654321098765432109876543210},{"action":"ask","process":"/usr/bin/example-three"},{"action":"suggestion","process":"/usr/bin/example-four"}]' > "$GOODIN"

IN=/dev/null; HX_ENV=""; HX_CWD="$T"
kn_clear(){ rm -f "$K"/*; }
set_live(){ if [ $# -eq 0 ]; then cp "$LIVE_GOOD" "$LIVE"; else J "$1" "$LIVE_GOOD" > "$LIVE"; fi; }
set_in(){ IN="$T/in.json"; printf '%s' "$1" > "$IN"; }

# Every run: the helper's stderr is one line or empty, starts with the prefix and holds no
# rule text; the work parent is empty; the tool that ran is the copy codesign verified.
hygiene(){
  local why="" n first path
  n=$(wc -l < "$T/err" | tr -d ' ')
  [ "$n" -le 1 ] || why="$why stderr has $n lines;"
  [ ! -s "$T/err" ] || case "$(cat "$T/err")" in "$PREFIX"*) ;; *) why="$why stderr lacks the prefix;" ;; esac
  /usr/bin/grep -q "$SENTINEL" "$T/err" && why="$why stderr holds the sentinel;"
  /usr/bin/grep -q "$SENTINEL" "$T/out" && why="$why stdout holds the sentinel;"
  if [ -n "$(/bin/ls -A "$WORKD")" ]; then
    why="$why work parent not empty;"
    /bin/rm -rf "$WORKD"/.be.netronix.little-snitch.*   # a failure stays in its own case
  fi
  if [ -s "$T/calls" ] && [ ! -s "$T/codesign-calls" ]; then why="$why tool ran without codesign;"; fi
  if [ -s "$T/codesign-calls" ]; then
    [ "$(wc -l < "$T/codesign-calls" | tr -d ' ')" = 5 ] || why="$why codesign not called once with five arguments;"
    [ "$(sed -n 1p "$T/codesign-calls")" = --verify ] || why="$why codesign arg 1;"
    [ "$(sed -n 2p "$T/codesign-calls")" = --strict ] || why="$why codesign arg 2;"
    [ "$(sed -n 3p "$T/codesign-calls")" = -R ] || why="$why codesign arg 3;"
    [ "$(sed -n 4p "$T/codesign-calls")" = "$REQ" ] || why="$why codesign requirement;"
    path=$(sed -n 5p "$T/codesign-calls")
    case "$path" in "$WORKD"/*) ;; *) why="$why codesign path outside the work parent;" ;; esac
    [ "$path" != "$APP/littlesnitch" ] || why="$why codesign verified TOOL itself;"
    if [ -s "$T/calls" ]; then
      /usr/bin/grep '^CALL ' "$T/calls" | while IFS= read -r first; do
        [ "$first" = "CALL $path" ] || exit 1
      done || why="$why a tool ran that codesign did not verify;"
    fi
  fi
  [ -z "$why" ] || echo "    hygiene:$why"
  [ -z "$why" ]
}

# hx <label> <args...>: run the helper copy on stdin $IN; sets RC; asserts the hygiene.
hx(){
  local label=$1; shift
  rm -f "$T/calls" "$T/codesign-calls" "$T/restored.json" "$T/out" "$T/err" "$T/toolenv"
  ( cd "$HX_CWD" && exec /usr/bin/env $HX_ENV "$H" "$@" ) <"$IN" >"$T/out" 2>"$T/err"; RC=$?
  if hygiene; then _pass "$label: hygiene"; else _fail "$label: hygiene"; fi
}
calls_empty(){ [ ! -s "$T/calls" ]; }
cs_empty(){ [ ! -s "$T/codesign-calls" ]; }
out_empty(){ [ ! -s "$T/out" ]; }
no_restore(){ ! /usr/bin/grep -qx restore-model "$T/calls" 2>/dev/null && [ ! -e "$T/restored.json" ]; }
stdout_is_live(){ cmp -s "$T/out" "$LIVE"; }

echo "A. helper"

echo "A1. the file"
ok "the helper is a payload, not executable (git mode 644)" test ! -x "$HELPER"
ok "the helper starts with #!/bin/bash -p" test "$(head -n 1 "$HELPER")" = '#!/bin/bash -p'
ok "bash -n accepts the helper" /bin/bash -n "$HELPER"

echo "A2. words"
set_live; kn_clear
for words in "" "export export" "restore x" "Export" "--help" "/tmp/x" "export restore" "-"; do
  IN=/dev/null
  # shellcheck disable=SC2086
  hx "words '$words'" $words
  rc_is 64 "words '$words' exit 64"
  ok "words '$words': the tool was never run" calls_empty
  ok "words '$words': codesign was never run" cs_empty
done
hx "empty argument" ""
rc_is 64 "an empty argument exits 64"
ok "an empty argument: no tool, no codesign" test ! -s "$T/calls" -a ! -s "$T/codesign-calls"

echo "A3. export"
set_live; kn_clear; IN=/dev/null
hx "export" export
rc_is 0 "export exits 0"
ok "export prints the configuration byte for byte" stdout_is_live
ok "the tool got export-model only" test "$(/usr/bin/grep -v '^CALL ' "$T/calls")" = export-model
kn_clear; : > "$K/export-fail"
hx "export-model fails" export
rc_is 70 "a failing export-model exits 70"
ok "a failing export-model prints nothing" out_empty
kn_clear
for bad in '[]' '{"a":1} {"b":2}' '' '"x"' 'not json'; do
  printf '%s' "$bad" > "$LIVE"
  hx "export of '$bad'" export
  rc_is 66 "an export of '$bad' exits 66"
  ok "an export of '$bad' prints nothing on stdout" out_empty
done
set_live

echo "A4. signature"
set_live; kn_clear; IN="$GOODIN"; : > "$K/codesign-fail"
for w in export restore; do
  hx "codesign fails ($w)" "$w"
  rc_is 67 "$w: a failing codesign exits 67"
  ok "$w: a failing codesign: the tool was never run" calls_empty
  ok "$w: a failing codesign: nothing printed" out_empty
done
kn_clear
hx "codesign arguments" export
rc_is 0 "a passing codesign lets export through"
ok "codesign ran once" test "$(wc -l < "$T/codesign-calls" | tr -d ' ')" = 5
echo "  (arguments, requirement string and the verified path are asserted in every run above)"
mkhelper "$T/helper-missing" "$T/app/not-there"
HOLD=$H; H="$T/helper-missing"
for w in export restore; do
  hx "missing tool ($w)" "$w"
  rc_is 67 "$w: a missing tool exits 67"
  ok "$w: a missing tool: no codesign" cs_empty
done
mkdir "$T/app/dir-tool"; mkhelper "$T/helper-dir" "$T/app/dir-tool"; H="$T/helper-dir"
hx "tool is a directory" export
rc_is 67 "a tool that is not a regular file exits 67"
mkfifo "$T/app/fifo-tool"; mkhelper "$T/helper-fifo" "$T/app/fifo-tool"
rm -f "$T/out" "$T/err" "$T/calls" "$T/codesign-calls"
"$T/helper-fifo" export </dev/null >"$T/out" 2>"$T/err" & fp=$!
i=0; while kill -0 "$fp" 2>/dev/null && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
if kill -0 "$fp" 2>/dev/null; then
  _fail "a FIFO as the tool: the helper is still running after 5 s"
  /usr/bin/pkill -KILL -P "$fp" 2>/dev/null; kill -9 "$fp" 2>/dev/null
  /bin/rm -rf "$WORKD"/.be.netronix.little-snitch.*
fi
wait "$fp" 2>/dev/null; RC=$?
rc_is 67 "a FIFO as the tool exits 67 and does not hang"
ok "a FIFO as the tool: no codesign" cs_empty
ok "a FIFO as the tool: the work parent is empty" test -z "$(/bin/ls -A "$WORKD")"
H=$HOLD

echo "A5. input refused (exit 65)"
set_live; kn_clear
inputs=('' '{}' '[] []' '["x"]' '[{"action":"block"}]' '[{"process":"/usr/bin/example"}]' '[{"action":"Allow"}]' '[{"action":["allow"]}]' '[1]' 'null' '[{"action":"allow"}' 'allow')
for i in 0 1 2 3 4 5 6 7 8 9 10 11; do
  set_in "${inputs[$i]}"
  hx "input '${inputs[$i]}'" restore
  rc_is 65 "input '${inputs[$i]}' exits 65"
  ok "input '${inputs[$i]}': restore-model never called, nothing restored" no_restore
done
base='[{"action":"allow","process":"/usr/bin/example"}]'
pad=$((LIMIT + 1 - ${#base}))
IN="$T/in.json"; { printf '%s' "$base"; /usr/bin/head -c "$pad" /dev/zero | /usr/bin/tr '\0' ' '; } > "$IN"
ok "the oversized input is 20971521 bytes" test "$(wc -c < "$IN" | tr -d ' ')" = $((LIMIT + 1))
hx "oversized input" restore
rc_is 65 "an input of 20971521 bytes exits 65"
ok "the oversized input restored nothing" no_restore
pad=$((LIMIT - ${#base}))
{ printf '%s' "$base"; /usr/bin/head -c "$pad" /dev/zero | /usr/bin/tr '\0' ' '; } > "$IN"
ok "the boundary input is 20971520 bytes" test "$(wc -c < "$IN" | tr -d ' ')" = "$LIMIT"
hx "input at the limit" restore
rc_is 0 "an input of exactly 20971520 bytes restores"

echo "A6. live configuration refused (exit 66)"
kn_clear; IN="$GOODIN"
set_live '.rules[0].action = "xyz"'
hx "live rule action xyz" restore
rc_is 66 "a live rule with action xyz exits 66"
ok "a live rule with action xyz restores nothing" no_restore
set_live '.rules = {"a": {"action":"allow"}}'
hx "live rules is an object" restore
rc_is 66 "live .rules that is an object exits 66"
ok "live .rules that is an object restores nothing" no_restore
set_live '.users[1].uid = "abc"'
hx "live uid abc" restore
rc_is 66 "a live uid \"abc\" exits 66"
ok "a live uid \"abc\" restores nothing" no_restore
set_live '.users[1].uid = -1'
hx "live uid -1" restore
rc_is 66 "a live uid of -1 exits 66"
ok "a live uid of -1 restores nothing" no_restore
set_live '.users[1].uid = 1.5'
hx "live uid 1.5" restore
rc_is 66 "a live uid of 1.5 exits 66"
ok "a live uid of 1.5 restores nothing" no_restore
set_live 'del(.users)'
hx "live without users" restore
rc_is 66 "a live configuration without users exits 66"
ok "a live configuration without users restores nothing" no_restore
set_live 'del(.rules)'
hx "live without rules" restore
rc_is 66 "a live configuration without rules exits 66"
ok "a live configuration without rules restores nothing" no_restore
printf '%s' '[]' > "$LIVE"
hx "live is an array" restore
rc_is 66 "a live configuration that is an array exits 66"
ok "a live configuration that is an array restores nothing" no_restore
set_live

echo "A7. good restore"
set_live; kn_clear; IN="$GOODIN"
hx "good restore" restore
rc_is 0 "a good restore exits 0"
ok "stdout is empty" out_empty
ok "restored.json minus .rules equals the live configuration minus .rules" \
  test "$(J -c 'del(.rules)' "$T/restored.json")" = "$(J -c 'del(.rules)' "$LIVE")"
ok "the live setting keeps its big number digit for digit" /usr/bin/grep -q "\"big\": *$BIG_LIVE[,}]*\$" "$T/restored.json"
ok "the rule keeps its own big serial digit for digit" /usr/bin/grep -q "\"serial\": *$BIG_RULE[,}]*\$" "$T/restored.json"
ok "each big number appears once: neither replaced the other" test "$(/usr/bin/grep -c "$BIG_LIVE" "$T/restored.json")$(/usr/bin/grep -c "$BIG_RULE" "$T/restored.json")" = 11
ok "the 0.1 setting is kept" /usr/bin/grep -q '"f": *0.1' "$T/restored.json"
ok ".rules equals the input" test "$(J -c .rules "$T/restored.json")" = "$(J -c . "$GOODIN")"
# The whole ordered argument vector of the last tool call: restore-model, the map as one
# argument, the terminal access flag, then exactly one path inside the work folder, nothing more.
last_call_args(){ /usr/bin/awk '/^CALL /{buf = ""; next} { buf = buf $0 "|" } END { print buf }' "$T/calls"; }
restore_args_ok(){
  local v rest
  v=$(last_call_args); rest=${v#'restore-model|--map-users|0 > 0, 501 > 501|--preserve-terminal-access|'}
  [ "$rest" != "$v" ] || return 1
  rest=${rest%'|'}
  case "$rest" in *'|'*|'') return 1 ;; "$WORKD"/*) return 0 ;; *) return 1 ;; esac
}
ok "the restore call is restore-model, the map as one argument, the flag, one path in the work folder, nothing more" restore_args_ok
ok "the tool was run for export-model then restore-model" \
  test "$(/usr/bin/grep -c -x -e export-model -e restore-model "$T/calls" | tr -d ' ')" = 2

echo "A8. large live list"
{ printf '%s' '{"globalDefaults":{"big":123456789012345678901234567890},"users":[{"uid":0},{"uid":501}],"rules":[{"action":"allow","process":"/usr/bin/example","notes":"'
  /usr/bin/head -c $((LIMIT + 10)) /dev/zero | /usr/bin/tr '\0' x
  printf '%s\n' '"}]}'; } > "$LIVE"
ok "the live list is over 20971520 bytes" test "$(wc -c < "$LIVE" | tr -d ' ')" -gt "$LIMIT"
hx "large live list" restore
rc_is 0 "a live list over the input limit restores a small valid input"
ok "the large live case restored the input rules" test "$(J -c .rules "$T/restored.json")" = "$(J -c . "$GOODIN")"
hx "large live list export" export
rc_is 0 "a live list over the input limit exports"
ok "the large export is byte for byte" stdout_is_live
set_live

echo "A9. the tool fails"
set_live; kn_clear; IN="$GOODIN"; : > "$K/restore-fail"
hx "restore-model fails" restore
rc_is 70 "a failing restore-model exits 70"
ok "a failing restore-model prints nothing on stdout" out_empty
kn_clear; : > "$K/export-fail"
hx "restore with a failing export-model" restore
rc_is 70 "restore with a failing export-model exits 70"
ok "restore with a failing export-model restores nothing" no_restore
kn_clear

echo "A10. stopped while the tool hangs"
# stop_case <label> <word> <hanging subcommand> <ignore TERM: 0|1> <limit in tenths of a second> [signal]
# The helper is started through python so that SIGINT and SIGPIPE are at their defaults, as
# under sudo: a shell starts background jobs with SIGINT ignored, python ignores SIGPIPE.
stop_case(){
  local label=$1 word=$2 sub=$3 ign=$4 lim=$5 sig=${6:-TERM} i=0 tp hp
  kn_clear; set_live; IN="$GOODIN"
  printf '%s' "$sub" > "$K/hang"; [ "$ign" = 1 ] && : > "$K/ignoreterm"
  rm -f "$T/calls" "$T/codesign-calls" "$T/out" "$T/err"
  /usr/bin/python3 -I -c 'import os, signal, sys
for n in (signal.SIGINT, signal.SIGPIPE, signal.SIGQUIT): signal.signal(n, signal.SIG_DFL)
os.execv(sys.argv[1], sys.argv[1:])' "$H" "$word" <"$IN" >"$T/out" 2>"$T/err" & hp=$!
  while [ ! -s "$K/pid" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
  if [ ! -s "$K/pid" ]; then _fail "$label: the tool never started"; kill -9 "$hp" 2>/dev/null; wait "$hp" 2>/dev/null; return; fi
  tp=$(cat "$K/pid")
  kill -"$sig" "$hp"; i=0
  while kill -0 "$hp" 2>/dev/null && [ $i -lt "$lim" ]; do /bin/sleep 0.1; i=$((i+1)); done
  if kill -0 "$hp" 2>/dev/null; then
    _fail "$label: the helper is still running $((lim / 10)) s after SIG$sig"; kill -9 "$hp" 2>/dev/null
  else
    _pass "$label: the helper ended within $((lim / 10)) s"
  fi
  wait "$hp" 2>/dev/null; RC=$?
  rc_is 70 "$label: exit 70"
  if kill -0 "$tp" 2>/dev/null; then _fail "$label: the tool is still running"; kill -9 "$tp" 2>/dev/null
  else _pass "$label: the tool is gone"; fi
  if hygiene; then _pass "$label: hygiene (work folder removed)"; else _fail "$label: hygiene"; fi
  ok "$label: stderr is the fixed line" test "$(cat "$T/err")" = "${PREFIX}stopped by a signal"
  rm -f "$K/pid"
}
stop_case "export, hung export-model" export export-model 0 50
stop_case "restore, hung restore-model" restore restore-model 0 50
stop_case "restore, hung export-model" restore export-model 0 50

echo "A11. a tool that ignores SIGTERM"
stop_case "export, TERM ignored" export export-model 1 100
stop_case "restore, TERM ignored" restore restore-model 1 100

echo "A11b. other signals sudo can relay"
for sig in HUP INT QUIT USR1 USR2 ALRM PIPE; do
  stop_case "export, SIG$sig" export export-model 0 50 "$sig"
  stop_case "restore, SIG$sig" restore restore-model 0 50 "$sig"
done
kn_clear

echo "A11c. a signal between starting the tool and recording its pid (the tool has started by then)"
set_live; kn_clear; IN="$GOODIN"
cp "$H" "$T/helper-gap"; inject "$T/helper-gap" '  "$WORK/littlesnitch" "$@" >"$out" 2>/dev/null &' '  "$WORK/littlesnitch" "$@" >"$out" 2>/dev/null &
  /bin/sleep 0.5
  kill -TERM $$'
HOLD=$H; H="$T/helper-gap"
printf '%s' export-model > "$K/hang"; rm -f "$K/pid"
hx "signal in the gap" export
rc_is 70 "a signal between '&' and TOOLPID=\$! exits 70"
ok "a signal in the gap: stderr is the fixed line" test "$(cat "$T/err")" = "${PREFIX}stopped by a signal"
/bin/sleep 1
ok "a signal in the gap: the tool had started" test -s "$K/pid"
if [ -s "$K/pid" ] && kill -0 "$(cat "$K/pid")" 2>/dev/null; then
  _fail "a signal in the gap: the tool is still running"; kill -9 "$(cat "$K/pid")" 2>/dev/null
else _pass "a signal in the gap: the tool is gone"; fi
H=$HOLD; kn_clear; rm -f "$K/pid"

echo "A11d. a signal during the cleanup"
set_live; kn_clear; set_in '{}'
cp "$H" "$T/helper-cleanup"; inject "$T/helper-cleanup" '  [ -n "$WORK" ] && /bin/rm -rf -- "$WORK"' '  kill -TERM $$
  [ -n "$WORK" ] && /bin/rm -rf -- "$WORK"'
HOLD=$H; H="$T/helper-cleanup"
hx "signal in the cleanup" restore
rc_is 65 "a signal during the cleanup keeps the exit code of a refused input"
ok "a signal during the cleanup leaves one stderr line, the refusal" test "$(cat "$T/err")" = "${PREFIX}the input is not one array of rules"
H=$HOLD; IN=/dev/null

echo "A12. environment"
set_live; kn_clear
printf '%s\n' '/usr/bin/touch '"$T"'/marker-bash-env' > "$T/bashenv.sh"
# a PATH whose first entry holds fakes
mkdir "$T/fakebin"
for t in jq cp cat head mktemp rm wc chmod sleep awk; do
  printf '%s\n' '#!/bin/sh' '/usr/bin/touch '"$T"'/marker-path-'"$t" 'exit 1' > "$T/fakebin/$t"
  chmod 755 "$T/fakebin/$t"
done
printf '%s\n' ')(' > "$T/home/.jq"
HX_ENV="BASH_ENV=$T/bashenv.sh PATH=$T/fakebin:/usr/bin:/bin HOME=$T/home LC_ALL=de_DE.UTF-8"
HX_CWD="$T/home"; OLDU=$(umask); umask 000
EXPECT_ENV='pwd=/ PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/var/empty LC_ALL=C umask=0077'
IN=/dev/null
hx "hostile environment, export" export
rc_is 0 "export under a hostile environment exits 0"
ok "export under a hostile environment is byte for byte" stdout_is_live
ok "the tool saw / , a fixed PATH, HOME=/var/empty, LC_ALL=C and umask 077 (export)" \
  test "$(sort -u "$T/toolenv")" = "$EXPECT_ENV"
IN="$GOODIN"
hx "hostile environment, restore" restore
rc_is 0 "restore under a hostile environment exits 0"
ok "restore under a hostile environment restored the input" test "$(J -c .rules "$T/restored.json")" = "$(J -c . "$GOODIN")"
ok "the tool saw / , a fixed PATH, HOME=/var/empty, LC_ALL=C and umask 077 (restore)" \
  test "$(sort -u "$T/toolenv")" = "$EXPECT_ENV" -a "$(wc -l < "$T/toolenv" | tr -d ' ')" = 2
ok "BASH_ENV was not run" test ! -e "$T/marker-bash-env"
ok "no fake tool on PATH was run" test -z "$(/bin/ls "$T" | /usr/bin/grep '^marker-path-')"
umask "$OLDU"; HX_ENV=""; HX_CWD="$T"; IN=/dev/null

echo
echo "B. installer"
ID=$(/usr/bin/id -un)
mode_of(){ /usr/bin/stat -f %Lp "$1"; }
ident_of(){ /usr/bin/stat -f '%i %m' "$1"; }
# mkroot: a fresh scratch root R, as the real directories would be: 755, with a main sudoers file
# that includes sudoers.d.
mkroot(){
  R=$(mktemp -d "$T/root.XXXXXX") || { echo "cannot create a scratch root"; exit 2; }; chmod 755 "$R"
  mkdir -m 755 "$R/PrivilegedHelperTools" "$R/sudoers.d"
  printf 'root ALL=(ALL) ALL\n#includedir %s/sudoers.d\n' "$R" > "$R/sudoers"; chmod 440 "$R/sudoers"
  HT="$R/PrivilegedHelperTools/be.netronix.little-snitch"; RT="$R/sudoers.d/little-snitch"
}
expected_rule(){ printf '%s ALL=(root) NOPASSWD: %s export, %s restore\n' "$ID" "$HT" "$HT"; }
# inst [NAME=value ...]: the installer in test mode on $R; sets RC; output in $T/iout.
inst(){ env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$@" "$INSTALLER" >"$T/iout" 2>&1; RC=$?; }
iout_has(){ /usr/bin/grep -qF -- "$1" "$T/iout"; }
iout_hasnt(){ ! /usr/bin/grep -qF -- "$1" "$T/iout"; }
leftovers_gone(){ [ -z "$(/bin/ls -A "$R/PrivilegedHelperTools" "$R/sudoers.d" | /usr/bin/grep -E '^\.(be\.netronix\.)?little-snitch\.')" ]; }
rule_is_expected(){ expected_rule | /usr/bin/cmp -s - "$RT"; }
visudo_passes(){ /usr/sbin/visudo -c -f "$R/sudoers" >/dev/null 2>&1; }
visudo_fails(){ ! /usr/sbin/visudo -c -f "$R/sudoers" >/dev/null 2>&1; }

echo "B1. the file"
ok "the installer is executable" test -x "$INSTALLER"
ok "the installer starts with #!/bin/bash -p" test "$(head -n 1 "$INSTALLER")" = '#!/bin/bash -p'
ok "bash -n accepts the installer" /bin/bash -n "$INSTALLER"
for line in 'SUDO=/usr/bin/sudo' 'HELPER_DIR=/Library/PrivilegedHelperTools' 'SUDOERS_DIR=/private/etc/sudoers.d' 'VISUDO=/usr/sbin/visudo' \
            'priv() { if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }'; do
  ok "the installer has the line '$line' once" test "$(/usr/bin/grep -cxF -- "$line" "$INSTALLER")" = 1
done
ok "sudo is named only by the SUDO line" test -z "$(/usr/bin/grep -v '^#' "$INSTALLER" | /usr/bin/grep -F /usr/bin/sudo | /usr/bin/grep -vx 'SUDO=/usr/bin/sudo')"

echo "B2. fresh"
mkroot; inst
rc_is 0 "fresh: exit 0"
ok "fresh: installed: the helper" iout_has "installed: $HT"
ok "fresh: installed: the rule" iout_has "installed: $RT"
ok "fresh: the helper is the payload byte for byte" /usr/bin/cmp -s "$HELPER" "$HT"
ok "fresh: the helper is mode 755" test "$(mode_of "$HT")" = 755
ok "fresh: the rule is the expected line and a newline" rule_is_expected
ok "fresh: the rule is mode 440" test "$(mode_of "$RT")" = 440
ok "fresh: the whole sudo configuration passes" visudo_passes
ok "fresh: no staged file is left" leftovers_gone
ok "fresh: it closes with the helper and its sudo rule" iout_has "Little Snitch access in place: the helper and its sudo rule."
mkroot; rmdir "$R/PrivilegedHelperTools"; inst
rc_is 0 "fresh, no helper folder yet: exit 0"
ok "fresh, no helper folder yet: the folder is created at 755" test "$(mode_of "$R/PrivilegedHelperTools")" = 755
ok "fresh, no helper folder yet: the helper is the payload" /usr/bin/cmp -s "$HELPER" "$HT"
ok "fresh, no helper folder yet: the rule is in place" rule_is_expected
ok "fresh, no helper folder yet: the whole sudo configuration passes" visudo_passes

echo "B3. again"
I1=$(ident_of "$HT"); I2=$(ident_of "$RT"); inst
rc_is 0 "again: exit 0"
ok "again: unchanged: the helper" iout_has "unchanged: $HT"
ok "again: unchanged: the rule" iout_has "unchanged: $RT"
ok "again: nothing says installed" iout_hasnt "installed: "
ok "again: the helper's inode and mtime are the same" test "$(ident_of "$HT")" = "$I1"
ok "again: the rule's inode and mtime are the same" test "$(ident_of "$RT")" = "$I2"
ok "again: no staged file is left" leftovers_gone

echo "B4. an older copy"
mkroot; inst; printf '#!/bin/bash\n:\n' > "$HT"; inst
rc_is 0 "an older helper: exit 0"
ok "an older helper: installed: it" iout_has "installed: $HT"
ok "an older helper: unchanged: the rule" iout_has "unchanged: $RT"
ok "an older helper: replaced by the payload" /usr/bin/cmp -s "$HELPER" "$HT"
chmod 775 "$HT"; inst
rc_is 0 "a helper with a writable mode: exit 0"
ok "a helper with a writable mode: installed: it" iout_has "installed: $HT"
ok "a helper with a writable mode: back to 755" test "$(mode_of "$HT")" = 755
rm -f "$RT"; printf '%s ALL=(root) NOPASSWD: /usr/bin/example export, /usr/bin/example restore\n' "$ID" > "$RT"; chmod 440 "$RT"; inst
rc_is 0 "an older rule: exit 0"
ok "an older rule: installed: it" iout_has "installed: $RT"
ok "an older rule: replaced by the expected line" rule_is_expected
ok "an older rule: unchanged: the helper" iout_has "unchanged: $HT"
chmod 444 "$RT"; inst
ok "a rule with another mode: installed: it" iout_has "installed: $RT"
ok "a rule with another mode: back to 440" test "$(mode_of "$RT")" = 440

echo "B5. a link"
mkroot; printf 'victim\n' > "$R/victim"; ln -s "$R/victim" "$HT"; inst
rc_is 1 "a helper that is a link: exit 1"
ok "a helper that is a link: refused:" iout_has "refused: $HT"
ok "a helper that is a link: the link is still there" test -L "$HT"
ok "a helper that is a link: its target is untouched" test "$(cat "$R/victim")" = victim
ok "a helper that is a link: no rule file" test ! -e "$RT"
mkroot; printf 'victim\n' > "$R/victim"; ln -s "$R/victim" "$RT"; inst
rc_is 1 "a rule that is a link: exit 1"
ok "a rule that is a link: refused:" iout_has "refused: $RT"
ok "a rule that is a link: the link is still there" test -L "$RT"
ok "a rule that is a link: its target is untouched" test "$(cat "$R/victim")" = victim
ok "a rule that is a link: no staged file is left" leftovers_gone
mkroot; mkdir "$HT"; inst
rc_is 1 "a helper that is a directory: exit 1"
ok "a helper that is a directory: refused:" iout_has "refused: $HT"
mkroot; rmdir "$R/PrivilegedHelperTools"; mkdir "$R/real"; ln -s "$R/real" "$R/PrivilegedHelperTools"; inst
rc_is 1 "PrivilegedHelperTools as a link: exit 1"
ok "PrivilegedHelperTools as a link: unsafe directory:" iout_has "unsafe directory: $R/PrivilegedHelperTools"
ok "PrivilegedHelperTools as a link: nothing written through it" test -z "$(/bin/ls -A "$R/real")"
mkroot; rmdir "$R/sudoers.d"; mkdir "$R/real"; ln -s "$R/real" "$R/sudoers.d"; inst
rc_is 1 "sudoers.d as a link: exit 1"
ok "sudoers.d as a link: unsafe directory:" iout_has "unsafe directory: $R/sudoers.d"
ok "sudoers.d as a link: nothing written through it" test -z "$(/bin/ls -A "$R/real")"
mkroot; rmdir "$R/sudoers.d"; inst
rc_is 1 "a missing sudoers.d: exit 1"
ok "a missing sudoers.d: unsafe directory:" iout_has "unsafe directory: $R/sudoers.d"
ok "a missing sudoers.d: the helper is not installed either" test ! -e "$HT"

echo "B6. a writable folder"
mkroot; chmod 777 "$R/sudoers.d"; inst
rc_is 1 "sudoers.d at 777: exit 1"
ok "sudoers.d at 777: unsafe directory:" iout_has "unsafe directory: $R/sudoers.d"
ok "sudoers.d at 777: the helper is not installed either" test ! -e "$HT"
ok "sudoers.d at 777: no rule" test ! -e "$RT"
mkroot; chmod 777 "$R/PrivilegedHelperTools"; inst
rc_is 1 "PrivilegedHelperTools at 777: exit 1"
ok "PrivilegedHelperTools at 777: unsafe directory:" iout_has "unsafe directory: $R/PrivilegedHelperTools"
ok "PrivilegedHelperTools at 777: no rule" test ! -e "$RT"
mkroot; chmod 777 "$R"; inst
rc_is 1 "a writable root: exit 1"
ok "a writable root: unsafe directory:" iout_has "unsafe directory: $R"
chmod 755 "$R"

echo "B6b. ACLs and the owner rule"
# An allow ACL entry makes a directory in the walk, or a target, unsafe; a deny entry does not.
mkroot; chmod +a "user:$ID allow add_file,delete_child" "$R/sudoers.d"; inst
rc_is 1 "sudoers.d with an allow ACL: exit 1"
ok "sudoers.d with an allow ACL: unsafe directory: ... allow ACL entry" iout_has "unsafe directory: $R/sudoers.d: allow ACL entry"
ok "sudoers.d with an allow ACL: the helper is not installed either" test ! -e "$HT"
chmod -N "$R/sudoers.d"
mkroot; chmod +a "user:$ID allow add_file,delete_child" "$R/PrivilegedHelperTools"; inst
rc_is 1 "PrivilegedHelperTools with an allow ACL: exit 1"
ok "PrivilegedHelperTools with an allow ACL: unsafe directory: ... allow ACL entry" iout_has "unsafe directory: $R/PrivilegedHelperTools: allow ACL entry"
ok "PrivilegedHelperTools with an allow ACL: no rule" test ! -e "$RT"
chmod -N "$R/PrivilegedHelperTools"
mkroot; chmod +a "user:$ID allow add_file,delete_child" "$R"; inst
rc_is 1 "the root with an allow ACL: exit 1"
ok "the root with an allow ACL: unsafe directory: ... allow ACL entry" iout_has "unsafe directory: $R: allow ACL entry"
chmod -N "$R"
one_line(){ [ "$(/bin/ls -lde "$1" | /usr/bin/wc -l | tr -d ' ')" = 1 ]; }
mkroot; inst
chmod +a "group:everyone allow write" "$HT"; inst
rc_is 0 "a helper with an allow ACL: exit 0 (it is replaced)"
ok "a helper with an allow ACL: installed: it" iout_has "installed: $HT"
ok "a helper with an allow ACL: no ACL is left" one_line "$HT"
ok "a helper with an allow ACL: the rule is unchanged" iout_has "unchanged: $RT"
chmod +a "group:everyone allow write" "$RT"; inst
rc_is 0 "a rule with an allow ACL: exit 0 (it is replaced)"
ok "a rule with an allow ACL: installed: it" iout_has "installed: $RT"
ok "a rule with an allow ACL: no ACL is left" one_line "$RT"
ok "a rule with an allow ACL: unchanged: the helper" iout_has "unchanged: $HT"
mkroot; inst
chmod +a "group:everyone deny delete" "$HT" "$RT" "$R/sudoers.d" "$R/PrivilegedHelperTools"; inst
rc_is 0 "deny-only ACLs on the targets and directories: exit 0"
ok "deny-only ACLs: unchanged: the helper" iout_has "unchanged: $HT"
ok "deny-only ACLs: unchanged: the rule" iout_has "unchanged: $RT"
chmod -N "$HT" "$RT" "$R/sudoers.d" "$R/PrivilegedHelperTools"
# The ACL check reads `ls -lde` without a here-string: bash 3.2 that cannot make the temp file
# runs no loop, which read as "no ACL". Here the temp file cannot be written (file size limit 0,
# SIGXFSZ ignored), the function is the installer's own, and a directory with an allow ACL must
# still count as allowing.
mkroot; chmod +a "user:$ID allow add_file,delete_child" "$R/sudoers.d"
awk '/^has_allow_acl\(\) \{/,/^}/' "$INSTALLER" > "$T/acl-fn.sh"
ok "the ACL function was cut out of the installer" test -s "$T/acl-fn.sh"
/bin/bash -c "source '$T/acl-fn.sh'; has_allow_acl '$R/sudoers.d'"; ACLRC=$?
ok "an allow ACL is seen with room for a temp file" test "$ACLRC" = 0
/bin/bash -c "source '$T/acl-fn.sh'; trap '' XFSZ; ulimit -f 0; has_allow_acl '$R/sudoers.d'" 2>/dev/null; ACLRC=$?
ok "an allow ACL is still seen when no temp file can be written" test "$ACLRC" = 0
chmod -N "$R/sudoers.d"
/bin/bash -c "source '$T/acl-fn.sh'; trap '' XFSZ; ulimit -f 0; has_allow_acl '$R/sudoers.d'" 2>/dev/null; ACLRC=$?
ok "no ACL, no temp file to be had: the answer is still right (no ACL)" test "$ACLRC" = 1
/bin/bash -c "source '$T/acl-fn.sh'; has_allow_acl '$R/sudoers.d'"; ACLRC=$?
ok "no ACL is seen when there is none" test "$ACLRC" = 1
ok "the installer has no here-string or here-document" test "$(/usr/bin/grep -cE '<<' "$INSTALLER")" = 0
# /usr/share is root-owned: the invoking user is not its owner.
env LITTLE_SNITCH_ACCESS_TEST_ROOT=/usr/share "$INSTALLER" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a root-owned test root: exit 1"
ok "a root-owned test root: refused by owner" iout_has "unsafe directory: /usr/share: owner uid 0, expected $(/usr/bin/id -u)"
ok "a root-owned test root: nothing written" test ! -e /usr/share/PrivilegedHelperTools

echo "B7. a bad rule"
# The stage makes the rule line itself carry an invalid line, so the content check passes and
# visudo on the staged file is what refuses.
mkroot; inst LITTLE_SNITCH_ACCESS_TEST_STAGE=bad-rule
rc_is 1 "a bad rule: exit 1"
ok "a bad rule: the check of the rule alone refuses it" iout_has "staged copy failed: the check of the rule alone did not pass, or sudo did not run it; rule left as it was"
ok "a bad rule: nothing says removed" iout_hasnt "removed:"
ok "a bad rule: no rule file" test ! -e "$RT"
ok "a bad rule: no staged file is left" leftovers_gone
ok "a bad rule: the whole configuration still passes" visudo_passes
ok "a bad rule: no success line" iout_hasnt "Little Snitch access in place"
mkroot; inst LITTLE_SNITCH_ACCESS_TEST_STAGE=nonsense
rc_is 2 "an unknown stage in test mode: exit 2"
ok "an unknown stage in test mode: nothing written" test -z "$(/bin/ls -A "$R/PrivilegedHelperTools")$(/bin/ls -A "$R/sudoers.d")"

echo "B8. the whole configuration fails before anything changes"
REFUSED="refused: the whole sudo configuration check did not pass, or sudo did not run it; nothing changed; run: sudo visudo -c"
mkroot; printf 'garbage\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
ok "the planted garbage breaks the whole configuration" visudo_fails
inst
rc_is 1 "a broken whole configuration: exit 1"
ok "a broken whole configuration: refused, nothing changed" iout_has "$REFUSED"
ok "a broken whole configuration: visudo's output follows" iout_has "other"
ok "a broken whole configuration: no helper" test ! -e "$HT"
ok "a broken whole configuration: no rule file" test ! -e "$RT"
ok "a broken whole configuration: no staged file is left" leftovers_gone
ok "a broken whole configuration: nothing says removed" iout_hasnt "removed:"
ok "a broken whole configuration: no success line" iout_hasnt "Little Snitch access in place"
ok "a broken whole configuration: the other file is untouched" test "$(cat "$R/sudoers.d/other")" = garbage
# The unchanged path checks it too.
mkroot; inst
rc_is 0 "a good install first: exit 0"
printf 'garbage\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
inst
rc_is 1 "unchanged files, a broken whole configuration: exit 1"
ok "unchanged files, a broken whole configuration: refused, nothing changed" iout_has "$REFUSED"
ok "unchanged files, a broken whole configuration: no success line" iout_hasnt "Little Snitch access in place"
ok "unchanged files, a broken whole configuration: nothing says unchanged" iout_hasnt "unchanged:"

echo "B8b. an existing rule file that is not one rule of the form"
# Refused before anything changes: the file stays byte for byte, no helper is installed.
FORMREF="holds something other than one rule of this form; nothing changed"
form_case(){   # form_case <label> <content>: a rule file with that content, then a run
  mkroot; printf '%s' "$2" > "$RT"; chmod 440 "$RT"; rm -f "$T/rule-before"; cp "$RT" "$T/rule-before"
  inst
  rc_is 1 "$1: exit 1"
  ok "$1: refused, nothing changed" iout_has "refused: $RT could not be read, or $FORMREF"
  ok "$1: the file is byte for byte as it was" /usr/bin/cmp -s "$RT" "$T/rule-before"
  ok "$1: no helper is installed" test ! -e "$HT"
  ok "$1: no staged file and no previous rule is left" test -z "$(/bin/ls -A "$R/PrivilegedHelperTools")$(/bin/ls -A "$R/sudoers.d" | /usr/bin/grep -v '^little-snitch$')"
  ok "$1: no success line" iout_hasnt "Little Snitch access in place"
}
mkroot
form_case "a Defaults line" $'Defaults !requiretty\n'
form_case "an alias line" $'User_Alias EXAMPLE = root\n'
mkroot; GOODL=$(expected_rule)
form_case "two rule lines" "$GOODL"$'\n'"$GOODL"$'\n'
form_case "a rule and a Defaults line" "$GOODL"$'\nDefaults !requiretty\n'
form_case "no newline at the end" "${GOODL%$'\n'}"
form_case "two paths that differ" "$ID ALL=(root) NOPASSWD: /usr/bin/example export, /usr/bin/example-two restore"$'\n'
form_case "a comma in the path" "$ID ALL=(root) NOPASSWD: /usr/bin/a\\,b export, /usr/bin/a\\,b restore"$'\n'
form_case "a space in the path" "$ID ALL=(root) NOPASSWD: /usr/bin/a b export, /usr/bin/a b restore"$'\n'
form_case "ALL as the user" "ALL ALL=(root) NOPASSWD: /usr/bin/example export, /usr/bin/example restore"$'\n'
form_case "a password-needing rule" "$ID ALL=(root) /usr/bin/example export, /usr/bin/example restore"$'\n'
form_case "an empty file" ""
# A replacement: another path or another user, still one rule of the form, is replaced.
replace_case(){
  mkroot; printf '%s\n' "$2" > "$RT"; chmod 440 "$RT"
  inst
  rc_is 0 "$1: exit 0"
  ok "$1: installed: the rule" iout_has "installed: $RT"
  ok "$1: the new rule is in place" rule_is_expected
  ok "$1: no staged or previous file is left" leftovers_gone
  ok "$1: the whole configuration passes" visudo_passes
}
mkroot
replace_case "a rule with another path" "$ID ALL=(root) NOPASSWD: /usr/bin/example export, /usr/bin/example restore"
replace_case "a rule with another user" "otheruser ALL=(root) NOPASSWD: $HT export, $HT restore"

echo "B9. outside test mode (a copy with traps for the fixed lines)"
CP="$T/icopy"; mkdir -m 755 "$CP"; cp "$HELPER" "$CP/little-snitch-root.sh"
TRAPD="$T/trapdir"; mkdir -m 755 "$TRAPD"; TRAPC="$T/trap-calls"
cat > "$T/trapsudo" <<TS
#!/bin/bash
echo "SUDO \$*" >> "$TRAPC"
exit 1
TS
chmod 755 "$T/trapsudo"
# mkinst <dest> trap|record|privrep <priv record file | priv line>: copy the installer, rewriting its
# fixed lines (trap: the four paths; record: the priv line, recording each call to the file;
# privrep: the priv line, replaced by the text given); exit 2 unless each pattern matched once.
mkinst(){
  local dest=$1 kind=$2 rec=${3:-} counts
  counts=$(KIND=$kind REC=$rec REPL=$rec TS="$T/trapsudo" TD="$TRAPD" /usr/bin/awk -v out="$dest" '
    BEGIN {
      kind = ENVIRON["KIND"]
      if (kind == "trap") {
        pat[1] = "SUDO=/usr/bin/sudo";                            rep[1] = "SUDO=" ENVIRON["TS"]
        pat[2] = "HELPER_DIR=/Library/PrivilegedHelperTools";     rep[2] = "HELPER_DIR=" ENVIRON["TD"] "/helper"
        pat[3] = "SUDOERS_DIR=/private/etc/sudoers.d";            rep[3] = "SUDOERS_DIR=" ENVIRON["TD"] "/sudoers.d"
        pat[4] = "VISUDO=/usr/sbin/visudo";                       rep[4] = "VISUDO=" ENVIRON["TD"] "/visudo"
        want = 4
      } else {
        pat[1] = "priv() { if [ \"$TEST_MODE\" = 1 ]; then \"$@\"; else \"$SUDO\" \"$@\"; fi; }"
        if (kind == "record")
          rep[1] = "priv() { { printf CALL; printf \" [%s]\" \"$@\"; printf \"\\n\"; } >> " ENVIRON["REC"] "; \"$@\"; }"
        else
          rep[1] = ENVIRON["REPL"]
        want = 1
      }
    }
    { line = $0
      for (i = 1; i <= want; i++) if ($0 == pat[i]) { n[i]++; line = rep[i] }
      print line > out }
    END { s = ""; for (i = 1; i <= want; i++) s = s n[i] + 0 " "; print s }' "$INSTALLER")
  case "$counts" in "1 1 1 1 "|"1 ") ;; *) echo "the fixed lines did not each match once ($counts)"; exit 2 ;; esac
  chmod 755 "$dest"
}
CPI="$CP/install-little-snitch-access.sh"; mkinst "$CPI" trap
trap_clean(){ [ ! -s "$TRAPC" ] && [ -z "$(/bin/ls -A "$TRAPD")" ]; }
rm -f "$TRAPC"
env LITTLE_SNITCH_ACCESS_TEST_STAGE=bad-rule "$CPI" >"$T/iout" 2>&1; RC=$?
rc_is 2 "the stage variable without a test root: exit 2"
ok "the stage variable without a test root: sudo and the trap folder untouched" trap_clean
env -u LITTLE_SNITCH_ACCESS_TEST_ROOT "$CPI" extra >"$T/iout" 2>&1; RC=$?
rc_is 2 "an argument: exit 2"
ok "an argument: sudo and the trap folder untouched" trap_clean
env LITTLE_SNITCH_ACCESS_TEST_ROOT=relative/root "$CPI" >"$T/iout" 2>&1; RC=$?
rc_is 2 "a relative test root: exit 2"
ok "a relative test root: sudo and the trap folder untouched" trap_clean
env LITTLE_SNITCH_ACCESS_TEST_ROOT=relative/root LITTLE_SNITCH_ACCESS_TEST_STAGE=bad-rule "$CPI" >"$T/iout" 2>&1; RC=$?
rc_is 2 "a relative test root with a stage: exit 2"
ok "a relative test root with a stage: sudo and the trap folder untouched" trap_clean
env -u LITTLE_SNITCH_ACCESS_TEST_ROOT -u LITTLE_SNITCH_ACCESS_TEST_STAGE "$CPI" >"$T/iout" 2>&1; RC=$?
rc_is 1 "no variables, scratch directories owned by the user: exit 1"
ok "no variables: refused by owner, expecting root" iout_has ": owner uid $(/usr/bin/id -u), expected 0"
ok "no variables: sudo and the trap folder untouched" trap_clean

echo "B10. the publication is one privileged call"
REC="$T/privcalls"; CPR="$CP/record/install-little-snitch-access.sh"; mkdir -m 755 "$CP/record"; cp "$HELPER" "$CP/record/little-snitch-root.sh"
mkinst "$CPR" record "$REC"
mkroot; rm -f "$REC"
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CPR" >"$T/iout" 2>&1; RC=$?
rc_is 0 "recorded fresh run: exit 0"
ok "recorded fresh run: the rule was installed" rule_is_expected
ok "recorded fresh run: the calls were recorded" test -s "$REC"
ok "recorded fresh run: two calls name the whole-configuration check, the check and the publication" test "$(/usr/bin/grep -cF "[$R/sudoers]" "$REC")" = 2
ok "recorded fresh run: one of them is the publication" test "$(/usr/bin/grep -F "[$R/sudoers]" "$REC" | /usr/bin/grep -c "/bin/bash")" = 1
ok "recorded fresh run: the publication holds the check arguments and the rule's place" \
  test "$(/usr/bin/grep -F "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash" | /usr/bin/grep -F -e "[-c] [-f] [$R/sudoers]" | /usr/bin/grep -cF "[$RT]")" = 1
ok "recorded fresh run: the publication runs the move" test "$(/usr/bin/grep -F "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash" | /usr/bin/grep -c '/bin/mv')" = 1
ok "recorded fresh run: no other call moves the rule into place" test "$(/usr/bin/grep -F "[$RT]" "$REC" | /usr/bin/grep -cF '/bin/mv')" = 1
prev_name_ok(){   # the publication record: publish, <staged>, <target>, <prev>
  local line staged rest prev
  line=$(/usr/bin/grep -F "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash")
  staged=${line#*\[publish\] \[}; staged=${staged%%\]*}
  rest=${line#*\[publish\] \[$staged\] \[$RT\] \[}; prev=${rest%%\]*}
  case "$staged" in "$R/sudoers.d/.little-snitch."?*) ;; *) return 1 ;; esac
  [ "$prev" = "$staged.previous" ]
}
ok "recorded fresh run: the previous-rule name is the staged name plus .previous, a dot name" prev_name_ok
ok "recorded fresh run: every call is one record" test "$(/usr/bin/grep -vc '^CALL ' "$REC")" = 0
ok "recorded fresh run: the first call is the whole-configuration check before anything changes" \
  test "$(/usr/bin/sed -n 1p "$REC")" = "CALL [/usr/sbin/visudo] [-c] [-f] [$R/sudoers]"
mkroot; printf 'garbage\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"; rm -f "$REC"
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CPR" >"$T/iout" 2>&1; RC=$?
rc_is 1 "recorded broken run: exit 1"
ok "recorded broken run: refused" iout_has "$REFUSED"
ok "recorded broken run: the check is the only privileged call" test "$(cat "$REC")" = "CALL [/usr/sbin/visudo] [-c] [-f] [$R/sudoers]"
ok "recorded broken run: no helper and no rule file" test ! -e "$HT" -a ! -e "$RT"

# A staged copy that is not the rule (the write did nothing), and a rule that is not there after
# a publication that reported success: the messages say sudo may not have read it.
mkdir -m 755 "$CP/nowrite"; cp "$HELPER" "$CP/nowrite/little-snitch-root.sh"
mkinst "$CP/nowrite/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /usr/bin/tee ]; then /bin/cat >/dev/null; return 0; fi; "$@"; }'
mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/nowrite/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a staged copy that is not the rule: exit 1"
ok "a staged copy that is not the rule: says so, or that sudo did not read it" iout_has ", or sudo did not read it; rule left as it was"
ok "a staged copy that is not the rule: it names the staged copy" iout_has "staged copy failed: $R/sudoers.d/.little-snitch."
ok "a staged copy that is not the rule: no rule file" test ! -e "$RT"
mkdir -m 755 "$CP/nopub"; cp "$HELPER" "$CP/nopub/little-snitch-root.sh"
mkinst "$CP/nopub/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then return 0; fi; "$@"; }'
mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/nopub/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a publication that reports success but leaves no rule: exit 1"
ok "a publication that reports success but leaves no rule: verify failed, or sudo did not read it" iout_has "verify failed: $RT is not the rule, or sudo did not read it"

# A bad rule never reaches the publication call.
mkroot; rm -f "$REC"
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" LITTLE_SNITCH_ACCESS_TEST_STAGE=bad-rule "$CPR" >"$T/iout" 2>&1; RC=$?
rc_is 1 "recorded bad rule: exit 1"
ok "recorded bad rule: the check of the rule alone refused the staged rule" iout_has "staged copy failed: the check of the rule alone did not pass, or sudo did not run it; rule left as it was"
ok "recorded bad rule: no publication call" test "$(/usr/bin/grep -F "[$R/sudoers]" "$REC" | /usr/bin/grep -c "/bin/bash")" = 0
ok "recorded bad rule: no call names the rule's place" test "$(/usr/bin/grep -cF "[$RT]" "$REC")" = 0

# A form refusal, recorded: the publication is never called.
mkroot; printf 'Defaults !requiretty\n' > "$RT"; chmod 440 "$RT"; rm -f "$REC"
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CPR" >"$T/iout" 2>&1; RC=$?
rc_is 1 "recorded form refusal: exit 1"
ok "recorded form refusal: refused" iout_has "holds something other than one rule of this form"
ok "recorded form refusal: no publication call" test "$(/usr/bin/grep -c '/bin/bash' "$REC")" = 0
ok "recorded form refusal: no call writes anything" test "$(/usr/bin/grep -cE '/bin/(mv|cp|chmod|mkdir)|/usr/bin/(tee|mktemp)' "$REC")" = 0

echo "B11. a publication call that does not end in 0, 3 or 4"
mkdir -m 755 "$CP/move" "$CP/signal"; cp "$HELPER" "$CP/move/little-snitch-root.sh"; cp "$HELPER" "$CP/signal/little-snitch-root.sh"
# The move fails (exit 3): nothing was published.
mkinst "$CP/move/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then return 3; fi; "$@"; }'
mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/move/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a failed move: exit 1"
ok "a failed move: the rule is left as it was" iout_has "staged copy failed: cannot put the rule in place; rule left as it was"
ok "a failed move: not called unfinished" iout_hasnt "did not finish cleanly"
ok "a failed move: no rule file" test ! -e "$RT"
ok "a failed move: no staged file is left" leftovers_gone
# The call ran and was then cut short (a signal): the rule may be in place without the check.
mkinst "$CP/signal/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then "$@"; return 130; fi; "$@"; }'
mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/signal/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 3 "an interrupted publication: exit 3"
ok "an interrupted publication: says so" iout_has "publication did not finish cleanly (exit 130): $RT may hold the new rule, the previous one or none"
ok "an interrupted publication: says the configuration may not pass" iout_has "and the sudo configuration may not pass; run: sudo visudo -c"
ok "an interrupted publication: names the rule's path" iout_has "$RT"
ok "an interrupted publication: tells Michael to run sudo visudo -c" iout_has "sudo visudo -c"
ok "an interrupted publication: does not say the rule was left as it was" iout_hasnt "left as it was"
ok "an interrupted publication: no success line" iout_hasnt "Little Snitch access in place"

# The same cut-short call, recorded: nothing follows the publication call, so the staged name is
# no longer cleaned up through sudo after a possibly broken configuration.
mkdir -m 755 "$CP/signalrec"; cp "$HELPER" "$CP/signalrec/little-snitch-root.sh"
SIGREC_PRIV='priv() { { printf CALL; printf " [%s]" "$@"; printf "\n"; } >> '"$REC"'; if [ "$1" = /bin/bash ]; then "$@"; return 130; fi; "$@"; }'
mkinst "$CP/signalrec/install-little-snitch-access.sh" privrep "$SIGREC_PRIV"
mkroot; rm -f "$REC"; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/signalrec/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 3 "a recorded interrupted publication: exit 3"
ok "a recorded interrupted publication: says so" iout_has "publication did not finish cleanly"
PUBN=$(/usr/bin/grep -nF "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash" | /usr/bin/cut -d: -f1)
ok "a recorded interrupted publication: one publication call" test "$(printf '%s\n' "$PUBN" | /usr/bin/grep -c .)" = 1
ok "a recorded interrupted publication: no call follows it" test "$(wc -l < "$REC" | tr -d ' ')" = "$PUBN"

# The check after the move fails once (a stub swapped in for the visudo argument), recorded: the
# same call puts the rule back (here there was none, so removes the new one), the second check
# passes (exit 4), and no privileged call follows the publication call.
cat > "$T/failonce.sh" <<STUB
#!/bin/bash
if [ ! -e "$T/failed-once" ]; then : > "$T/failed-once"; echo "simulated failure"; exit 1; fi
exec /usr/sbin/visudo "\$@"
STUB
chmod 755 "$T/failonce.sh"
mkdir -m 755 "$CP/plantrec"; cp "$HELPER" "$CP/plantrec/little-snitch-root.sh"
PLANTREC_PRIV='priv() { { printf CALL; printf " [%s]" "$@"; printf "\n"; } >> '"$REC"'; if [ "$1" = /bin/bash ]; then set -- "${@:1:8}" '"$T"'/failonce.sh "${@:10}"; fi; "$@"; }'
mkinst "$CP/plantrec/install-little-snitch-access.sh" privrep "$PLANTREC_PRIV"
mkroot; rm -f "$REC" "$T/failed-once"; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/plantrec/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a recorded put-back: exit 1"
ok "a recorded put-back: the first check failed" test -e "$T/failed-once"
ok "a recorded put-back: rule left as it was" iout_has "rule left as it was: $RT: the whole-configuration check failed with the new rule in place"
ok "a recorded put-back: no rule file" test ! -e "$RT"
PUBN=$(/usr/bin/grep -nF "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash" | /usr/bin/cut -d: -f1)
ok "a recorded put-back: one publication call" test "$(printf '%s\n' "$PUBN" | /usr/bin/grep -c .)" = 1
ok "a recorded put-back: that call also puts the rule back" test "$(/usr/bin/sed -n "${PUBN}p" "$REC" | /usr/bin/grep -c 'rm -f "$target"')" = 1
ok "a recorded put-back: no call follows it" test "$(wc -l < "$REC" | tr -d ' ')" = "$PUBN"

# sudo starts the command with HUP, INT, QUIT and TERM at their defaults, so the copy's priv puts
# the publication behind a perl that resets them (bash cannot un-ignore a signal), and swaps the
# visudo argument for a stub that sends INT, QUIT, HUP and TERM to the publication shell before
# running the real visudo. Only the command's own trap can keep the call whole.
PIDF="$T/pubpid"
cat > "$T/sigstub.sh" <<STUB
#!/bin/bash
echo ran > "$T/stubran"
pid=\$(cat "$PIDF")
for s in INT QUIT HUP TERM; do kill -\$s "\$pid"; /bin/sleep 0.1; done
d=\$(dirname "\${@: -1}")/sudoers.d
case "\$(cat "$T/plant" 2>/dev/null)" in
  plant|lock) printf 'garbage\\n' > "\$d/other"; chmod 440 "\$d/other" ;;
  failonce) if [ ! -e "$T/failed-once" ]; then : > "$T/failed-once"; echo "simulated failure"; exit 1; fi ;;
esac
[ "\$(cat "$T/plant" 2>/dev/null)" = lock ] && chmod 555 "\$d"
exec /usr/sbin/visudo "\$@"
STUB
chmod 755 "$T/sigstub.sh"
read -r -d '' SIGPUB_PRIV <<'EOS'
priv() { if [ "$1" = /bin/bash ]; then set -- "${@:1:8}" @STUB@ "${@:10}"; /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM); open(F, ">", shift) or exit 99; print F $$; close F; exec @ARGV' @PIDFILE@ "$@"; return $?; fi; "$@"; }
EOS
SIGPUB_PRIV=${SIGPUB_PRIV%$'\n'}; SIGPUB_PRIV=${SIGPUB_PRIV//@STUB@/$T/sigstub.sh}; SIGPUB_PRIV=${SIGPUB_PRIV//@PIDFILE@/$PIDF}
mkdir -m 755 "$CP/sigpub"; cp "$HELPER" "$CP/sigpub/little-snitch-root.sh"
mkinst "$CP/sigpub/install-little-snitch-access.sh" privrep "$SIGPUB_PRIV"
rm -f "$T/plant"; mkroot; rm -f "$PIDF" "$T/stubran"; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/sigpub/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
ok "signals to the publication shell: the stub ran" test -s "$T/stubran"
rc_is 0 "signals to the publication shell: exit 0"
ok "signals to the publication shell: installed: the rule" iout_has "installed: $RT"
ok "signals to the publication shell: the rule is in place" rule_is_expected
ok "signals to the publication shell: the whole configuration passes" visudo_passes
ok "signals to the publication shell: no staged file is left" leftovers_gone
# A configuration broken before the run is refused whole.
mkroot; printf 'garbage\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/sigpub/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "signals to the publication shell, broken configuration: exit 1"
ok "signals to the publication shell, broken configuration: refused, nothing changed" iout_has "$REFUSED"
ok "signals to the publication shell, broken configuration: no helper and no rule file" test ! -e "$HT" -a ! -e "$RT"
# A previous rule of the form (another path), which a run replaces.
PREV_RULE() { printf '%s ALL=(root) NOPASSWD: /usr/bin/example export, /usr/bin/example restore\n' "$ID"; }
mkprev(){ PREV_RULE > "$RT"; chmod 440 "$RT"; rm -f "$T/prev-before"; cp "$RT" "$T/prev-before"; PREV_INO=$(/usr/bin/stat -f %i "$RT"); }
only_other_fails(){ test "$(rm -f "$R/sudoers.d/other"; /usr/sbin/visudo -c -f "$R/sudoers" >/dev/null 2>&1; echo $?)" = 0; }
sigpub_run(){ env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/sigpub/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?; }
LINE6="but the whole sudo configuration still does not pass; run: sudo visudo -c"
line5(){ echo "and putting the rule back failed: $RT may hold the new rule; run: sudo visudo -c"; }
# A configuration broken during the call (the stub plants garbage after the move, then runs the
# real visudo): the check fails, the rule goes back, the second check still fails: exit 3.
echo plant > "$T/plant"; mkroot; sigpub_run
rc_is 3 "broken during the call, no previous rule: exit 3"
ok "broken during the call, no previous rule: the 6-line" iout_has "rule left as it was: $RT, $LINE6"
ok "broken during the call, no previous rule: no rule file" test ! -e "$RT"
ok "broken during the call, no previous rule: no staged or previous file is left" leftovers_gone
ok "broken during the call, no previous rule: the planted file is the only failure" only_other_fails
echo plant > "$T/plant"; mkroot; mkprev; sigpub_run
rc_is 3 "broken during the call, a previous rule: exit 3"
ok "broken during the call, a previous rule: the 6-line" iout_has "rule left as it was: $RT, $LINE6"
ok "broken during the call, a previous rule: back byte for byte" /usr/bin/cmp -s "$RT" "$T/prev-before"
ok "broken during the call, a previous rule: the same inode" test "$(/usr/bin/stat -f %i "$RT")" = "$PREV_INO"
ok "broken during the call, a previous rule: no staged or previous file is left" leftovers_gone
ok "broken during the call, a previous rule: the planted file is the only failure" only_other_fails
# The put-back itself fails (sudoers.d made unwritable): exit 3, the 5-line, never "removed:" or "rule left as it was".
echo lock > "$T/plant"; mkroot; mkprev; sigpub_run
chmod 755 "$R/sudoers.d"
rc_is 3 "the put-back fails: exit 3"
ok "the put-back fails: the 5-line" iout_has "the whole-configuration check failed with the new rule in place, $(line5)"
ok "the put-back fails: nothing says removed" iout_hasnt "removed:"
ok "the put-back fails: nothing says the rule was left as it was" iout_hasnt "rule left as it was"
echo lock > "$T/plant"; mkroot; sigpub_run
chmod 755 "$R/sudoers.d"
rc_is 3 "the removal fails, no previous rule: exit 3"
ok "the removal fails, no previous rule: the 5-line" iout_has "$(line5)"
# The first check fails (failonce) and the second passes: exit 1, the rule as it was.
echo failonce > "$T/plant"; rm -f "$T/failed-once"; mkroot; mkprev; sigpub_run
rc_is 1 "the check fails once, a previous rule: exit 1"
ok "the check fails once, a previous rule: the 4-line" iout_has "rule left as it was: $RT: the whole-configuration check failed with the new rule in place"
ok "the check fails once, a previous rule: back byte for byte" /usr/bin/cmp -s "$RT" "$T/prev-before"
ok "the check fails once, a previous rule: the same inode" test "$(/usr/bin/stat -f %i "$RT")" = "$PREV_INO"
ok "the check fails once, a previous rule: the whole configuration passes" visudo_passes
ok "the check fails once, a previous rule: no staged or previous file is left" leftovers_gone
echo failonce > "$T/plant"; rm -f "$T/failed-once"; mkroot; sigpub_run
rc_is 1 "the check fails once, no previous rule: exit 1"
ok "the check fails once, no previous rule: the 4-line" iout_has "rule left as it was: $RT: the whole-configuration check failed with the new rule in place"
ok "the check fails once, no previous rule: no rule file" test ! -e "$RT"
ok "the check fails once, no previous rule: the whole configuration passes" visudo_passes
ok "the check fails once, no previous rule: no staged or previous file is left" leftovers_gone
# A replacement under the signal stub: the previous rule is gone after a good publication.
echo none > "$T/plant"; mkroot; mkprev; sigpub_run
rc_is 0 "a replacement under signals: exit 0"
ok "a replacement under signals: the new rule is in place" rule_is_expected
ok "a replacement under signals: no previous rule is left" leftovers_gone
rm -f "$T/plant"

# A closed stderr pipe: the publication prints the failed check's output only after the rule is
# back, and ignores PIPE. The call gets a stderr pipe whose reader is already closed (a perl makes it). The first check fails slowly (so the reader has gone), the second passes.
cat > "$T/failslow.sh" <<STUB
#!/bin/bash
if [ ! -e "$T/failed-once" ]; then : > "$T/failed-once"; /bin/sleep 0.5; echo "simulated failure"; exit 1; fi
exec /usr/sbin/visudo "\$@"
STUB
chmod 755 "$T/failslow.sh"
mkdir -m 755 "$CP/pipe"; cp "$HELPER" "$CP/pipe/little-snitch-root.sh"
PIPE_PRIV='priv() { if [ "$1" = /bin/bash ]; then set -- "${@:1:8}" '"$T"'/failslow.sh "${@:10}"; /usr/bin/perl -e '"'"'pipe(R, W) or exit 99; close R; open(STDERR, ">&", \*W) or exit 98; close W; exec @ARGV'"'"' "$@"; return $?; fi; "$@"; }'
mkinst "$CP/pipe/install-little-snitch-access.sh" privrep "$PIPE_PRIV"
rm -f "$T/failed-once"; mkroot; mkprev
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/pipe/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
ok "a closed stderr pipe: the first check failed" test -e "$T/failed-once"
rc_is 1 "a closed stderr pipe: exit 1 (the publication ended with its own code 4)"
ok "a closed stderr pipe: the 4-line" iout_has "rule left as it was: $RT: the whole-configuration check failed with the new rule in place"
ok "a closed stderr pipe: the previous rule is back byte for byte" /usr/bin/cmp -s "$RT" "$T/prev-before"
ok "a closed stderr pipe: the same inode" test "$(/usr/bin/stat -f %i "$RT")" = "$PREV_INO"
ok "a closed stderr pipe: the whole configuration passes" visudo_passes
ok "a closed stderr pipe: no staged or previous file is left" leftovers_gone
# The rename of the staged rule fails after the previous rule was linked: the link goes again.
mkdir -m 755 "$CP/nomv"; cp "$HELPER" "$CP/nomv/little-snitch-root.sh"
mkinst "$CP/nomv/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then /bin/rm -f "$6"; fi; "$@"; }'
mkroot; mkprev
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/nomv/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a failed rename after the link: exit 1"
ok "a failed rename after the link: the 3-line" iout_has "staged copy failed: cannot put the rule in place; rule left as it was"
ok "a failed rename after the link: the rule is unchanged byte for byte" /usr/bin/cmp -s "$RT" "$T/prev-before"
ok "a failed rename after the link: no previous-rule link is left" leftovers_gone

echo "B13b. two runs at once"
# A run holds a flock on the rule folder; the installer must refuse, change nothing, and work once
# the holder has let go. The holder is a perl that waits for a file, or for the folder to go.
hold_start(){   # hold_start <dir>
  rm -f "$T/held" "$T/release"
  /usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<", $ARGV[0]) or exit 2; flock($f, LOCK_EX|LOCK_NB) or exit 75; open(my $o, ">", $ARGV[1]); close $o; sleep 1 until -e $ARGV[2] or !-d $ARGV[0]' "$1" "$T/held" "$T/release" &
  HOLDER_PID=$!
  local n=0; while [ ! -e "$T/held" ] && [ $n -lt 100 ]; do /bin/sleep 0.1; n=$((n + 1)); done
  [ -e "$T/held" ]
}
hold_stop(){ : > "$T/release"; [ -n "${HOLDER_PID:-}" ] && wait "$HOLDER_PID" 2>/dev/null; HOLDER_PID=""; }
mkroot
ok "the holder has the lock" hold_start "$R/sudoers.d"
inst
rc_is 1 "a lock held by another run: exit 1"
ok "a lock held by another run: refused with the 75 line" iout_has "refused: another run of this installer holds the lock on $R/sudoers.d; nothing changed"
ok "a lock held by another run: no helper and no rule" test ! -e "$HT" -a ! -e "$RT"
ok "a lock held by another run: no staged file is left" leftovers_gone
ok "a lock held by another run: no success line" iout_hasnt "Little Snitch access in place"
hold_stop
inst
rc_is 0 "the lock let go: a run succeeds"
ok "the lock let go: the rule is in place" rule_is_expected
inst
rc_is 0 "a second run after the first: the lock is not left behind"
# A lock the installer cannot take for another reason is refused as such.
mkdir -m 755 "$CP/nolock"; cp "$HELPER" "$CP/nolock/little-snitch-root.sh"
/usr/bin/sed 's|/usr/bin/perl -MFcntl|/usr/bin/false -MFcntl|' "$INSTALLER" > "$CP/nolock/install-little-snitch-access.sh"; chmod 755 "$CP/nolock/install-little-snitch-access.sh"
ok "the lock command was swapped in the copy" /usr/bin/grep -q '/usr/bin/false -MFcntl' "$CP/nolock/install-little-snitch-access.sh"
mkroot
env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CP/nolock/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "a lock that fails otherwise: exit 1"
ok "a lock that fails otherwise: refused, cannot lock" iout_has "refused: cannot lock $R/sudoers.d; nothing changed"
ok "a lock that fails otherwise: nothing installed" test ! -e "$HT" -a ! -e "$RT"

echo "B14. a signal right after the call, and QUIT before any privileged call"
# The exit trap comes back only after the staged name is settled: a TERM right after the restore
# line runs the exit trap, which must not call sudo on the staged name once the call has started.
mkdir -m 755 "$CP/settle"; cp "$HELPER" "$CP/settle/little-snitch-root.sh"
mkinst "$CP/settle/install-little-snitch-access.sh" record "$REC"
SETTLE_ANCHOR="  case \"\$prc\" in 0|3|4) trap 'exit 1' HUP INT QUIT TERM ;; esac"
inject "$CP/settle/install-little-snitch-access.sh" "$SETTLE_ANCHOR" "$SETTLE_ANCHOR
  kill -TERM \$\$"
mkroot; rm -f "$REC"; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM); exec @ARGV' "$CP/settle/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "TERM right after the call: exit 1 through the trap"
PUBN=$(/usr/bin/grep -nF "[$R/sudoers]" "$REC" | /usr/bin/grep "/bin/bash" | /usr/bin/cut -d: -f1)
ok "TERM right after the call: one publication call" test "$(printf '%s\n' "$PUBN" | /usr/bin/grep -c .)" = 1
ok "TERM right after the call: no call follows it" test "$(wc -l < "$REC" | tr -d ' ')" = "$PUBN"
# A signal right after the restore, with the publication cut short or the configuration unsure:
# the restored trap must say exit 3 (cannot say the configuration passes), not exit 1. A copy
# whose publication call returns a chosen status stands in for the real one.
for pst in 6 130; do
  mkdir -m 755 "$CP/settle$pst"; cp "$HELPER" "$CP/settle$pst/little-snitch-root.sh"
  mkinst "$CP/settle$pst/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then return '"$pst"'; fi; "$@"; }'
  inject "$CP/settle$pst/install-little-snitch-access.sh" "$SETTLE_ANCHOR" "$SETTLE_ANCHOR
  kill -TERM \$\$"
  mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM); exec @ARGV' "$CP/settle$pst/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
  rc_is 3 "TERM right after a publication that returned $pst: exit 3 through the trap"
done
# The same for the outcome that leaves everything as it was: the trap says exit 1.
mkdir -m 755 "$CP/settle4"; cp "$HELPER" "$CP/settle4/little-snitch-root.sh"
mkinst "$CP/settle4/install-little-snitch-access.sh" privrep 'priv() { if [ "$1" = /bin/bash ]; then return 4; fi; "$@"; }'
inject "$CP/settle4/install-little-snitch-access.sh" "$SETTLE_ANCHOR" "$SETTLE_ANCHOR
  kill -TERM \$\$"
mkroot; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM); exec @ARGV' "$CP/settle4/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "TERM right after a publication that returned 4: exit 1 through the trap"
# QUIT before any privileged call: bash would die with 131 and skip the EXIT trap, unless the
# top-level trap covers QUIT. The cleanup is made visible with a marker.
mkdir -m 755 "$CP/quit"; cp "$HELPER" "$CP/quit/little-snitch-root.sh"; cp "$INSTALLER" "$CP/quit/install-little-snitch-access.sh"
inject "$CP/quit/install-little-snitch-access.sh" '[ -f "$SOURCE" ] || { echo "missing helper source: $SOURCE"; exit 1; }' 'kill -QUIT $$
[ -f "$SOURCE" ] || { echo "missing helper source: $SOURCE"; exit 1; }'
inject "$CP/quit/install-little-snitch-access.sh" "cleanup() {" "cleanup() { echo ran > \"$T/cleanup-ran\""
mkroot; rm -f "$T/cleanup-ran"; env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM); exec @ARGV' "$CP/quit/install-little-snitch-access.sh" >"$T/iout" 2>&1; RC=$?
rc_is 1 "QUIT before any privileged call: exit 1 through the trap"
ok "QUIT before any privileged call: the EXIT cleanup ran" test -s "$T/cleanup-ran"
ok "QUIT before any privileged call: nothing written" test -z "$(/bin/ls -A "$R/PrivilegedHelperTools")$(/bin/ls -A "$R/sudoers.d")"

# --- end of sections ---------------------------------------------------------------------------
echo
echo "RESULT: $pass passed, $fail failed ($pass/$((pass+fail)))"
[ "$fail" -eq 0 ]
