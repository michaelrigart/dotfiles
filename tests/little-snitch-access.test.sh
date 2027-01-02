#!/usr/bin/env bash
# test-slow  # 74 s on 2026-12-31
# Tests for the Little Snitch agent access: the root helper (.scripts/little-snitch-root.sh), the
# sudo rule script (.scripts/little-snitch-sudo-rule.sh) and the installer
# (.scripts/install-little-snitch-access.sh).
# The helper has no test switch. Each run uses a copy whose four fixed-path lines (TOOL,
# WORK_PARENT, CODESIGN, JQ) are rewritten to a scratch root with stub tools: no sudo, no real
# Little Snitch tool, nothing under /Library, /private/etc or the real state folder. The installer
# runs in a scratch root (its test mode, no sudo), and outside test mode only as a copy whose four
# fixed lines (SUDO, HELPER_DIR, SUDOERS_DIR, VISUDO) point at traps. The rule script runs in a
# scratch root too, with a stub visudo and, in copies, a stub mv.
# Fixtures hold invented rules only. Run: ./tests/little-snitch-access.test.sh
# Sections: A helper, B rule script, C installer. Further sections go above the "end of sections"
# marker.
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$SRC/.scripts/little-snitch-root.sh"
pass=0; fail=0; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
ok(){ if "${@:2}"; then _pass "$1"; else _fail "$1"; fi; }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC)"; }

INSTALLER="$SRC/.scripts/install-little-snitch-access.sh"
RS="$SRC/.scripts/little-snitch-sudo-rule.sh"
for f in "$HELPER" "$INSTALLER" "$RS" /usr/sbin/visudo; do
  [ -f "$f" ] || { echo "missing script under test: $f"; exit 2; }
done

T=$(mktemp -d "${TMPDIR:-/tmp}/lsaccess.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
T=$(cd "$T" && pwd -P)                       # /tmp is a symlink to /private/tmp on macOS
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$T" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; rmdir "$T"; exit 2;; esac
cleanup(){
  [ -f "$T/k/pid" ] && kill -9 "$(cat "$T/k/pid")" 2>/dev/null
  [ -n "${HOLDER_PID:-}" ] && kill "$HOLDER_PID" 2>/dev/null
  [ -n "${BG_PID:-}" ] && kill -9 "$BG_PID" 2>/dev/null
  /bin/chmod -R u+rwx "$T" 2>/dev/null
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
printf '%s\n' '[{"action":"allow","process":"/usr/bin/example","remote":{"domains":"example.com"},"serial":987654321098765432109876543210},{"action":"ask","process":"/usr/bin/example-three","extra":{"n":[0,-5,1.5,1700000000]}},{"action":"suggestion","process":"/usr/bin/example-four"}]' > "$GOODIN"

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

echo "A5b. input holding a NUL byte (exit 65)"
set_live; kn_clear; IN="$T/in.json"; base='[{"action":"allow","process":"/usr/bin/example"}]'
{ printf '%s' "$base"; printf '\0'; printf '%s' '[{"action":"deny"}]'; } > "$IN"
hx "input with a NUL and a second value" restore
rc_is 65 "a valid array, a NUL and a second JSON value exits 65"
ok "a NUL and a second value: restore-model never called, nothing restored" no_restore
ok "a NUL and a second value: the refusal is the one for input that is not rules" test "$(cat "$T/err")" = "${PREFIX}the input is not one array of rules"
{ printf '%s' "$base"; printf '\0'; } > "$IN"
hx "input with a trailing NUL" restore
rc_is 65 "a valid array and a trailing NUL exits 65"
ok "a trailing NUL: restore-model never called, nothing restored" no_restore
ok "a trailing NUL: the refusal is the one for input that is not rules" test "$(cat "$T/err")" = "${PREFIX}the input is not one array of rules"

echo "A5c. numbers jq would change (exit 65)"
set_live; kn_clear; IN="$T/in.json"
for tok in NaN nan Infinity -Infinity 1e999; do
  printf '%s' '[{"action":"allow","process":"/usr/bin/example","extra":'"$tok"'}]' > "$IN"
  hx "number $tok" restore
  rc_is 65 "the number $tok as a value of an extra key exits 65"
  ok "the number $tok: restore-model never called, nothing restored" no_restore
  ok "the number $tok: the refusal is the one for input that is not rules" test "$(cat "$T/err")" = "${PREFIX}the input is not one array of rules"
  printf '%s' '[{"action":"allow","process":"/usr/bin/example","extra":{"a":[1,[{"b":'"$tok"'}]]}}]' > "$IN"
  hx "nested number $tok" restore
  rc_is 65 "the number $tok nested in an array in a rule exits 65"
  ok "the nested number $tok: restore-model never called, nothing restored" no_restore
done
printf '%s' '[{"action":"allow","process":"/usr/bin/example","extra":{"n":[0,-5,1.5,1700000000,123456789012345678901234567890]}}]' > "$IN"
hx "ordinary numbers" restore
rc_is 0 "a rule with ordinary numbers (0, a negative, a float, large integers) is accepted"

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

echo "A8b. the user mapping"
# map_is <map>: the map argument of the last restore-model call
map_is(){ local v; v=$(last_call_args); case "$v" in "restore-model|--map-users|$1|--preserve-terminal-access|"*) return 0 ;; *) return 1 ;; esac; }
kn_clear; IN="$GOODIN"
set_live '.users = [{"uid":501}]'
hx "users without user 0" restore
rc_is 0 "a live user list without user 0 restores"
ok "a live user list without user 0 still maps 0 > 0" map_is '0 > 0, 501 > 501'
set_live '.users = [{"uid":501},{"uid":0}]'
hx "users 501 and 0" restore
ok "user 0 in the list is mapped once" map_is '0 > 0, 501 > 501'
set_live '.users = [{"uid":502},{"uid":501}]'
hx "users 502 and 501" restore
ok "two users and user 0 are each mapped to themselves" map_is '0 > 0, 501 > 501, 502 > 502'
set_live '.users = [{"uid":501}]'
for entry in 'a uid outside the user list|"uid":502' 'a uid that is a string|"uid":"501"' 'a uid that is null|"uid":null' 'a uid that is an array|"uid":[501]' \
  'a uid with a fraction|"uid":501.5' 'a negative uid|"uid":-1' 'an owner that is another word|"owner":"other"' \
  'an owner that is a number|"owner":0' 'an owner that is null|"owner":null' 'an unmapped uid beside the system owner|"owner":"system","uid":502'; do
  set_in '[{"action":"allow","process":"/usr/bin/example"},{"action":"allow","process":"/usr/bin/example-two",'"${entry#*|}"'}]'
  hx "owner: ${entry%%|*}" restore
  rc_is 65 "a rule with ${entry%%|*} exits 65"
  ok "a rule with ${entry%%|*} restores nothing" no_restore
done
set_in '[{"action":"allow","process":"/usr/bin/a","owner":"system"},{"action":"deny","process":"/usr/bin/b","uid":501},{"action":"allow","process":"/usr/bin/c","uid":0},{"action":"ask","process":"/usr/bin/d"}]'
hx "owners in the mapping" restore
rc_is 0 "rules of the system owner, of a listed uid, of uid 0 and of nobody are accepted"
ok "those rules are what is restored" test "$(J -c .rules "$T/restored.json")" = "$(J -c . "$IN")"
set_live; IN="$GOODIN"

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

echo "A11e. a signal while the helper reads stdin"
# stdin is a pipe whose writer stays open (the python parent holds it), so the read never ends.
set_live; kn_clear
rm -f "$T/calls" "$T/codesign-calls" "$T/out" "$T/err" "$T/rpid" "$T/rrc" "$T/headpid"
# The reader's pid comes from a stub in front of head (a sandboxed ps cannot list processes).
printf '#!/bin/bash\necho $$ > "%s"\nexec /usr/bin/head "$@"\n' "$T/headpid" > "$T/headstub"; chmod 755 "$T/headstub"
/usr/bin/sed "s|/usr/bin/head|$T/headstub|g" "$H" > "$T/helper-head"; chmod 755 "$T/helper-head"
ok "the helper copy reads through the head stub" /usr/bin/grep -q "$T/headstub" "$T/helper-head"
/usr/bin/python3 -I -c 'import os, signal, sys
r, w = os.pipe()
pid = os.fork()
if pid == 0:
    os.close(w); os.dup2(r, 0); os.close(r)
    for n in (signal.SIGINT, signal.SIGPIPE, signal.SIGQUIT): signal.signal(n, signal.SIG_DFL)
    os.execv(sys.argv[1], [sys.argv[1], "restore"])
open(sys.argv[2], "w").write(str(pid))
st = os.waitpid(pid, 0)[1]
open(sys.argv[3], "w").write(str(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st)))' \
  "$T/helper-head" "$T/rpid" "$T/rrc" >"$T/out" 2>"$T/err" </dev/null & PYPID=$!
i=0; while [ ! -s "$T/rpid" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
hp=$(cat "$T/rpid" 2>/dev/null); i=0
while [ ! -s "$T/headpid" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
rp=$(cat "$T/headpid" 2>/dev/null)
if [ -z "$rp" ]; then
  _fail "the helper never started reading stdin"; [ -n "$hp" ] && kill -9 "$hp" 2>/dev/null
  /bin/rm -rf "$WORKD"/.be.netronix.little-snitch.*
else
  kill -TERM "$hp"; i=0
  while kill -0 "$hp" 2>/dev/null && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
  if kill -0 "$hp" 2>/dev/null; then _fail "the helper is still running 5 s after TERM while reading"; kill -9 "$hp" "$rp" 2>/dev/null
  else _pass "the helper ended within 5 s of TERM while reading"; fi
  i=0; while [ ! -s "$T/rrc" ] && [ $i -lt 30 ]; do /bin/sleep 0.1; i=$((i+1)); done
  RC=$(cat "$T/rrc" 2>/dev/null || echo none)
  rc_is 70 "TERM while reading stdin: exit 70"
  if kill -0 "$rp" 2>/dev/null; then _fail "the reader process is still running"; kill -9 "$rp" 2>/dev/null
  else _pass "the reader process is gone"; fi
  if hygiene; then _pass "TERM while reading: hygiene (work folder removed)"; else _fail "TERM while reading: hygiene"; fi
  ok "TERM while reading: stderr is the fixed line" test "$(cat "$T/err")" = "${PREFIX}stopped by a signal"
fi
kill -9 "$PYPID" 2>/dev/null; wait "$PYPID" 2>/dev/null
IN=/dev/null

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
echo "B. rule script"
ME=$(id -un)
NR=0
inode(){ /usr/bin/stat -f %i "$1"; }
fmode(){ /usr/bin/stat -f %Lp "$1"; }
isig(){ /usr/bin/stat -f '%i %m' "$1"; }
# subst <src> <dest> <literal> <replacement>: copy a script, replacing every occurrence of the
# literal; exit 2 unless it occurred at least once.
subst(){
  local n
  n=$(PAT="$3" REP="$4" /usr/bin/awk 'BEGIN { pat = ENVIRON["PAT"]; rep = ENVIRON["REP"] }
    { line = $0; out = ""
      while ((i = index(line, pat)) > 0) { out = out substr(line, 1, i - 1) rep; line = substr(line, i + length(pat)); c++ }
      print out line } END { print c + 0 > "/dev/stderr" }' "$1" 2>&1 >"$2")
  [ "${n:-0}" -ge 1 ] || { echo "subst: no match for: $3"; exit 2; }
  chmod 755 "$2"
}
# mkroot: a fresh root R (mode 755) holding PrivilegedHelperTools/, sudoers.d/ and sudoers.
mkroot(){
  NR=$((NR+1)); R="$T/r$NR"
  mkdir "$R" && chmod 755 "$R" && mkdir -m 755 "$R/PrivilegedHelperTools" "$R/sudoers.d" \
    || { echo "mkroot failed"; exit 2; }
  printf 'root ALL=(ALL) ALL\n#includedir %s/sudoers.d\n' "$R" > "$R/sudoers"; chmod 440 "$R/sudoers"
  HT="$R/PrivilegedHelperTools/be.netronix.little-snitch"; RT="$R/sudoers.d/little-snitch"
  LINE="$ME ALL=(root) NOPASSWD: $HT export, $HT restore"
}

# The real visudo, only ever with -f and a path under the scratch root: anything else is
# recorded and refused, so a regression that drops -f never reads the machine's sudo configuration.
VREAL="$T/visudo-real"; BREACH="$T/visudo-breach"
cat > "$VREAL" <<EOF
#!/bin/bash
prev=""; for a in "\$@"; do
  if [ "\$prev" = -f ]; then case \$a in "$T"/*) exec /usr/sbin/visudo "\$@" ;; esac; fi
  prev=\$a
done
echo "\$*" >> "$BREACH"; echo "guard: visudo without -f under the scratch root"; exit 97
EOF
chmod 755 "$VREAL"

# The stub visudo: records its arguments, counts its whole-configuration calls (those without a
# .little-snitch. name), and runs the real visudo unless a knob in $KD says otherwise.
VS="$T/vs"; KD="$T/kd"; mkdir "$VS" "$KD"
VC="$VS/calls"; VN="$VS/n"; VR="$VS/rc"
cat > "$VS/visudo" <<EOF
#!/bin/bash
echo "\$*" >> "$VC"
whole=1; for a in "\$@"; do case \$a in *.little-snitch.*) whole=0 ;; esac; done
n=0
if [ \$whole = 1 ]; then n=\$(( \$(/bin/cat "$VN" 2>/dev/null || echo 0) + 1 )); echo \$n > "$VN"; fi
if [ \$whole = 1 ] && [ -e "$KD/before-whole-\$n" ]; then eval "\$(/bin/cat "$KD/before-whole-\$n")"; fi
if [ \$whole = 0 ] && [ -e "$KD/fail-alone" ]; then echo "stub: refused alone"; rc=1
elif [ \$whole = 1 ] && [ -e "$KD/fail-whole-\$n" ]; then echo "stub: refused whole \$n"; rc=1
else "$VREAL" "\$@"; rc=\$?; fi
if [ \$whole = 1 ]; then echo "whole \$n \$rc" >> "$VR"; else echo "alone \$rc" >> "$VR"; fi
exit \$rc
EOF
chmod 755 "$VS/visudo"
vreset(){ rm -f "$VC" "$VN" "$VR" "$KD"/*; : > "$VC"; : > "$VR"; }
knob(){ : > "$KD/$1"; }
before(){ printf '%s\n' "$2" > "$KD/before-whole-$1"; }   # before <N> <shell snippet>
ncalls(){ wc -l < "$VC" | tr -d ' '; }
nwhole(){ /bin/cat "$VN" 2>/dev/null || echo 0; }

# Stub mv, for copies of the rule script whose MV= line is rewritten.
mkmvstub(){ printf '#!/bin/bash\n%s\n' "$2" > "$T/mv-$1"; chmod 755 "$T/mv-$1"
  cp "$RS" "$T/rs-mv-$1"; inject "$T/rs-mv-$1" 'MV=/bin/mv' "MV=$T/mv-$1"; }
mkmvstub fail 'exit 1'
mkmvstub lose '/bin/rm -f "$2"; exit 1'
mkmvstub then-fail '/bin/mv "$@"; exit 1'
mkmvstub other '/bin/mv "$@"; d=${3%/*}/.other.$$
printf "%s\n" "other ALL=(root) NOPASSWD: /opt/example/other export, /opt/example/other restore" > "$d"
/bin/chmod 440 "$d"; /bin/mv -f "$d" "$3"; exit 0'

RSBIN="$RS"
# rsx <args...>: run the rule script; keeps RC, $T/o (stdout) and $T/e (stderr).
rsx(){ /bin/bash -p "$RSBIN" "$@" >"$T/o" 2>"$T/e"; RC=$?; }
# rs [visudo]: the normal call.
rs(){ rsx "$R/sudoers.d" "$LINE" "${1:-$VREAL}" -c -f "$R/sudoers"; }
stdout_empty(){ [ ! -s "$T/o" ]; }
dot_names(){ /bin/ls -A "$R/sudoers.d" | /usr/bin/grep '^\.little-snitch\.'; }
no_dots(){ [ -z "$(dot_names)" ]; }
rule_is_line(){ printf '%s\n' "$LINE" | /usr/bin/cmp -s - "$RT"; }
no_rule(){ [ ! -e "$RT" ] && [ ! -L "$RT" ]; }
acl_free(){ [ "$(/bin/ls -lde "$1" | wc -l | tr -d ' ')" = 1 ]; }
no_acl(){ acl_free "$RT"; }
lacks(){ ! /usr/bin/grep -q "$1" "$2"; }
whole_passes(){ /usr/sbin/visudo -c -f "$R/sudoers" >/dev/null 2>&1; }
post(){ ok "$1: stdout is empty" stdout_empty; ok "$1: no staged or previous name is left" no_dots; }
post_keep(){ ok "$1: stdout is empty" stdout_empty; }
EARLIER_LINE='exampleuser ALL=(root) NOPASSWD: /opt/example/prev export, /opt/example/prev restore'
earlier(){ printf '%s\n' "$EARLIER_LINE" > "$RT"; chmod 440 "$RT"; cp -f "$RT" "$T/earlier.copy"; EI=$(inode "$RT"); }
earlier_back(){ /usr/bin/cmp -s "$RT" "$T/earlier.copy" && [ "$(inode "$RT")" = "$EI" ]; }
# After a put-back: the bytes that were checked, in a file the rule process made itself.
earlier_restored(){ /usr/bin/cmp -s "$RT" "$T/earlier.copy" && [ "$(inode "$RT")" != "$EI" ] \
  && [ "$(/usr/bin/stat -f %Lp "$RT")" = 440 ] && acl_free "$RT"; }
prev_name(){ dot_names | /usr/bin/grep '\.previous$'; }
staged_name(){ dot_names | /usr/bin/grep -v '\.previous$'; }
prev_holds_earlier(){ local p; p=$(prev_name); [ -n "$p" ] && /usr/bin/cmp -s "$R/sudoers.d/$p" "$T/earlier.copy"; }
prev_is_own_file(){ local p; p=$(prev_name); [ -n "$p" ] && [ "$(inode "$R/sudoers.d/$p")" != "$(inode "$RT")" ] \
  && [ "$(/usr/bin/stat -f %Lp "$R/sudoers.d/$p")" = 440 ]; }
rc_has(){ /usr/bin/grep -qx "$1" "$VR"; }
only_first_whole(){ [ "$(ncalls)" = 1 ] && ! /usr/bin/grep -q '\.little-snitch\.' "$VC"; }

echo "B1. the file"
ok "the rule script is a payload, not executable (git mode 644)" test ! -x "$RS"
ok "the rule script starts with #!/bin/bash -p" test "$(head -n 1 "$RS")" = '#!/bin/bash -p'
ok "bash -n accepts the rule script" /bin/bash -n "$RS"
ok "the rule script holds no here-document or here-string" lacks '<<' "$RS"
ok "the rule script has the MV= line, alone on its line" test "$(/usr/bin/grep -c -x 'MV=/bin/mv' "$RS")" = 1

echo "B2. fresh"
mkroot; vreset
rs "$VS/visudo"
rc_is 0 "a fresh run publishes the rule (status 0)"
ok "fresh: the rule file is the expected line" rule_is_line
ok "fresh: the rule file is mode 440" test "$(fmode "$RT")" = 440
ok "fresh: the whole configuration passes" whole_passes
ok "fresh: the stub saw the whole check, the staged name alone, the whole check" \
  test "$(awk '{ print ($0 ~ /\.little-snitch\./) ? "alone" : "whole" }' "$VC" | tr '\n' ' ')" = "whole alone whole "
post "fresh"

echo "B3. again"
vreset; sg=$(isig "$RT")
rs "$VS/visudo"
rc_is 20 "the same rule again is status 20"
ok "again: inode and mtime are the same" test "$(isig "$RT")" = "$sg"
ok "again: one whole check and nothing else" test "$(ncalls)" = 1 -a "$(nwhole)" = 1
post "again"

echo "B4. same content, wrong mode or an ACL; another rule of the form"
mkroot; vreset
printf '%s\n' "$LINE" > "$RT"; chmod 644 "$RT"
rs
rc_is 0 "the rule at mode 644 is replaced (status 0)"
ok "wrong mode: mode 440 afterwards" test "$(fmode "$RT")" = 440
ok "wrong mode: the rule is the line" rule_is_line
post "wrong mode"
mkroot; vreset
printf '%s\n' "$LINE" > "$RT"; chmod 440 "$RT"; chmod +a "everyone allow write" "$RT"; ai=$(inode "$RT")
ok "the ACL entry is in place before the run" test "$(/bin/ls -lde "$RT" | wc -l | tr -d ' ')" = 2
rs
rc_is 0 "the rule with an allow ACL entry is replaced (status 0)"
ok "ACL: a new inode" test "$(inode "$RT")" != "$ai"
ok "ACL: no ACL entry afterwards" no_acl
ok "ACL: the rule is the line" rule_is_line
post "ACL"
mkroot; vreset; earlier
rs
rc_is 0 "another rule of the form is replaced (status 0)"
ok "another rule: the expected rule is in place" rule_is_line
post "another rule"

echo "B5. not of the form"
NFPASS=""
# nf <label> <printf %b content>: a rule file that is not one rule of this form stays as it is.
nf(){
  local label=$1 pre want
  mkroot; vreset
  printf '%b' "$2" > "$RT"; chmod 440 "$RT"; cp -f "$RT" "$T/nf.copy"; ni=$(inode "$RT")
  pre=0; whole_passes || pre=1
  [ $pre = 0 ] && NFPASS="$NFPASS|$label|"
  want=24; [ $pre = 1 ] && want=23
  rs "$VS/visudo"
  rc_is $want "not of the form ($label): status $want"
  ok "not of the form ($label): byte for byte" /usr/bin/cmp -s "$RT" "$T/nf.copy"
  ok "not of the form ($label): the same inode" test "$(inode "$RT")" = "$ni"
  ok "not of the form ($label): the stub's only call is the first whole check" only_first_whole
  post "not of the form ($label)"
}
nf defaults 'Defaults !lecture\n'
nf two-lines 'u1 ALL=(root) NOPASSWD: /opt/x/h export, /opt/x/h restore\nu2 ALL=(root) NOPASSWD: /opt/y/h export, /opt/y/h restore\n'
nf two-paths 'u1 ALL=(root) NOPASSWD: /opt/x/h export, /opt/y/h restore\n'
nf comma 'u1 ALL=(root) NOPASSWD: /opt/x,h export, /opt/x,h restore\n'
nf space 'u1 ALL=(root) NOPASSWD: /opt/x h export, /opt/x h restore\n'
nf star 'u1 ALL=(root) NOPASSWD: /opt/x* export, /opt/x* restore\n'
nf no-newline 'u1 ALL=(root) NOPASSWD: /opt/x/h export, /opt/x/h restore'
nf nul 'u1 ALL=(root) NOPASSWD: /opt/x/h\0 export, /opt/x/h restore\n'
nf empty ''
for must in defaults two-lines two-paths empty; do
  case "$NFPASS" in *"|$must|"*) _pass "the whole configuration passes with the '$must' file, so it is refused by the form check" ;;
    *) _fail "the whole configuration did not pass with the '$must' file" ;; esac
done

echo "B5b. not a regular file"
# rs_bounded: rs, in the background for at most 5 s (a FIFO must not make it hang).
rs_bounded(){
  local i=0
  ( /bin/bash -p "$RSBIN" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" ) >"$T/o" 2>"$T/e" </dev/null & BG_PID=$!
  while kill -0 "$BG_PID" 2>/dev/null && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
  if kill -0 "$BG_PID" 2>/dev/null; then kill -9 "$BG_PID" 2>/dev/null; wait "$BG_PID" 2>/dev/null; RC=999
  else wait "$BG_PID" 2>/dev/null; RC=$?; fi
  BG_PID=""
}
mkroot; vreset
printf '%s\n' "$EARLIER_LINE" > "$R/real-rule"; chmod 440 "$R/real-rule"; cp -f "$R/real-rule" "$T/nf.copy"
ln -s "$R/real-rule" "$RT"
rs "$VS/visudo"
rc_is 24 "a rule path that is a symlink to a rule of the form: status 24"
ok "symlink: the link is untouched" test "$(readlink "$RT")" = "$R/real-rule"
ok "symlink: its target is untouched" /usr/bin/cmp -s "$R/real-rule" "$T/nf.copy"
ok "symlink: the stub visudo was never called" test ! -s "$VC"
post "symlink"
mkroot; vreset; mkdir "$RT"
rs "$VS/visudo"
rc_is 24 "a rule path that is a directory: status 24"
ok "directory: still a directory" test -d "$RT" -a ! -L "$RT"
ok "directory: the stub visudo was never called" test ! -s "$VC"
post "directory"
mkroot; vreset; mkfifo "$RT"
rs_bounded
rc_is 24 "a rule path that is a FIFO: status 24, and no hang"
ok "FIFO: still a FIFO" test -p "$RT"
ok "FIFO: the stub visudo was never called" test ! -s "$VC"
post "FIFO"

echo "B6. a new rule that is not of the form"
for badrule in "$LINE"$'\n'"second line" 'Defaults !lecture' "$LINE"$'\n'"Defaults !lecture"; do
  mkroot; vreset
  rsx "$R/sudoers.d" "$badrule" "$VS/visudo" -c -f "$R/sudoers"
  rc_is 25 "a new rule that is not of the form is status 25"
  ok "new rule not of the form: no rule file" no_rule
  ok "new rule not of the form: the stub's only call is the first whole check" only_first_whole
  post "new rule not of the form"
done

echo "B7. the whole configuration fails first"
mkroot; vreset
printf 'not a sudoers line !!!\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
rs "$VS/visudo"
rc_is 23 "a failing configuration is status 23"
ok "whole fails first: no rule file" no_rule
ok "whole fails first: stderr holds visudo's own message" /usr/bin/grep -q 'syntax error' "$T/e"
ok "whole fails first: the stub's only call is the first whole check" only_first_whole
post "whole fails first"
mkroot; vreset; earlier
printf 'not a sudoers line !!!\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
rs "$VS/visudo"
rc_is 23 "a failing configuration with the rule in place is status 23"
ok "whole fails first: the earlier rule is untouched" earlier_back
ok "whole fails first (earlier rule): the stub's only call is the first whole check" only_first_whole
post "whole fails first (earlier rule)"

echo "B8. the staged rule fails alone"
mkroot; vreset; knob fail-alone
rs "$VS/visudo"
rc_is 25 "a staged rule that fails alone is status 25"
ok "fails alone: no rule file" no_rule
post "fails alone"
mkroot; vreset; earlier; knob fail-alone
rs "$VS/visudo"
rc_is 25 "a staged rule that fails alone, with an earlier rule, is status 25"
ok "fails alone: the earlier rule is untouched, same inode" earlier_back
post "fails alone (earlier rule)"

echo "B9. the check after the rename fails"
mkroot; vreset; knob fail-whole-2
rs "$VS/visudo"
rc_is 27 "a failing check after the rename (no earlier rule) is status 27"
ok "check fails once: no rule file" no_rule
ok "check fails once: the whole configuration passes" whole_passes
ok "check fails once: stderr holds the stub's message" /usr/bin/grep -q 'stub: refused whole' "$T/e"
post "check fails once"
mkroot; vreset; earlier; knob fail-whole-2
rs "$VS/visudo"
rc_is 27 "a failing check after the rename (earlier rule) is status 27"
ok "check fails once: the earlier rule is back, byte for byte, in a new file" earlier_restored
ok "check fails once: the whole configuration passes" whole_passes
post "check fails once (earlier rule)"

echo "B9b. the earlier rule's file is written to after it was checked"
# A descriptor opened before the run outlives every check of owner, mode and ACL.
mkroot; vreset; printf '%s\n' "$EARLIER_LINE" > "$RT"; exec 7>>"$RT"; chmod 440 "$RT"
cp -f "$RT" "$T/earlier.copy"; EI=$(inode "$RT"); knob fail-whole-2
before 2 "echo 'not a sudoers line !!!' >&7"
rs "$VS/visudo"; exec 7>&-
rc_is 27 "a write to the old file after its check: status 27"
ok "late write: the rule that was checked is back, in a new file" earlier_restored
ok "late write: the whole configuration passes" whole_passes
post "late write"

echo "B10. it still fails after the put-back"
mkroot; vreset; earlier
before 2 "printf 'not a sudoers line !!!\\n' > \"$R/sudoers.d/other\"; chmod 440 \"$R/sudoers.d/other\""
rs "$VS/visudo"
rc_is 32 "a configuration that still fails after the put-back is status 32"
ok "still fails: the earlier rule is back, in a new file" earlier_restored
post "still fails"

echo "B11. the put-back fails"
mkroot; vreset; earlier; knob fail-whole-2
before 2 "chmod 555 \"$R/sudoers.d\""
rs "$VS/visudo"
chmod 755 "$R/sudoers.d"
rc_is 31 "a put-back that fails is status 31 (earlier rule)"
ok "put-back fails: the rule file holds the new rule" rule_is_line
ok "put-back fails: the previous name holds the earlier rule" prev_holds_earlier
post_keep "put-back fails"
mkroot; vreset; knob fail-whole-2
before 2 "chmod 555 \"$R/sudoers.d\""
rs "$VS/visudo"
chmod 755 "$R/sudoers.d"
rc_is 31 "a put-back that fails is status 31 (no earlier rule)"
ok "put-back fails: the rule file holds the new rule" rule_is_line
post_keep "put-back fails (no earlier rule)"

echo "B11b. statuses 31 and 27 remove nothing that is not this run's"
# The staged name was consumed by the rename. A file that appears under that name later is not
# this run's: status 31 and status 27 must leave it. (The previous name tells the old staged name.)
mkroot; vreset; earlier; knob fail-whole-2
REUSE='sd="'"$R"'/sudoers.d"; pn=$(/bin/ls -A "$sd" | /usr/bin/grep "[.]previous$"); echo keep > "$sd/${pn%.previous}"; /bin/rm -f "$sd/$pn"'
before 2 "$REUSE"
rs "$VS/visudo"
rc_is 31 "a put-back that cannot find the previous name is status 31"
ok "status 31: the rule file holds the new rule" rule_is_line
ok "status 31: the file under the old staged name is still there" test "$(/bin/cat "$R/sudoers.d/$(dot_names | /usr/bin/head -n 1)" 2>/dev/null)" = keep
ok "status 31: nothing else was removed" test "$(dot_names | wc -l | tr -d ' ')" = 1
post_keep "status 31 (reused name)"
mkroot; vreset; earlier; knob fail-whole-2
REUSE='sd="'"$R"'/sudoers.d"; pn=$(/bin/ls -A "$sd" | /usr/bin/grep "[.]previous$"); echo keep > "$sd/${pn%.previous}"'
before 2 "$REUSE"
rs "$VS/visudo"
rc_is 27 "a put-back that works is status 27"
ok "status 27: the earlier rule is back, in a new file" earlier_restored
ok "status 27: the file under the old staged name is still there" test "$(/bin/cat "$R/sudoers.d/$(dot_names | /usr/bin/head -n 1)" 2>/dev/null)" = keep
ok "status 27: nothing else was removed" test "$(dot_names | wc -l | tr -d ' ')" = 1
post_keep "status 27 (reused name)"

echo "B12. the rename reports a failure"
for mode in fail lose then-fail; do
  for have in none earlier; do
    case "$mode:$have" in lose:none|then-fail:none) continue ;; esac
    mkroot; vreset; [ $have = earlier ] && earlier
    knob fail-whole-2
    RSBIN="$T/rs-mv-$mode"; rs "$VS/visudo"; RSBIN="$RS"
    rc_is 30 "mv-$mode ($have): status 30"
    ok "mv-$mode ($have): the stub saw the first whole check and the staged name, nothing after" \
      test "$(ncalls)" = 2 -a "$(nwhole)" = 1
    ok "mv-$mode ($have): the check after them was never made" test "$(/usr/bin/grep -c . "$VR")" = 2
    case "$mode:$have" in
      fail:none)
        ok "mv-fail (none): no rule file" no_rule
        ok "mv-fail (none): the staged name is still there" test -n "$(staged_name)" ;;
      fail:earlier)
        ok "mv-fail (earlier): the rule file is as it was" earlier_back
        ok "mv-fail (earlier): the staged name is still there" test -n "$(staged_name)"
        ok "mv-fail (earlier): the previous name is a file of its own, mode 440" prev_is_own_file
        ok "mv-fail (earlier): the previous name holds the earlier rule" prev_holds_earlier ;;
      lose:earlier)
        ok "mv-lose (earlier): the earlier rule is untouched, same inode" earlier_back
        ok "mv-lose (earlier): the previous name holds the earlier rule" prev_holds_earlier ;;
      then-fail:earlier)
        ok "mv-then-fail (earlier): the expected rule is in place" rule_is_line
        ok "mv-then-fail (earlier): the whole configuration passes" whole_passes
        ok "mv-then-fail (earlier): the previous name holds the earlier rule" prev_holds_earlier
        vreset; rs "$VS/visudo"
        rc_is 20 "a plain run after mv-then-fail is status 20"
        ok "a plain run after mv-then-fail leaves the previous name" test -n "$(prev_name)" ;;
    esac
    post_keep "mv-$mode ($have)"
  done
done

echo "B13. the rename succeeded but the rule file is not the rule"
mkroot; vreset
RSBIN="$T/rs-mv-other"; rs "$VS/visudo"; RSBIN="$RS"
rc_is 27 "mv-other (none): status 27"
ok "mv-other (none): three whole checks" test "$(nwhole)" = 3
ok "mv-other (none): the second whole check passed" rc_has 'whole 2 0'
ok "mv-other (none): no rule file" no_rule
post "mv-other (none)"
mkroot; vreset; earlier
RSBIN="$T/rs-mv-other"; rs "$VS/visudo"; RSBIN="$RS"
rc_is 27 "mv-other (earlier): status 27"
ok "mv-other (earlier): three whole checks" test "$(nwhole)" = 3
ok "mv-other (earlier): the second whole check passed" rc_has 'whole 2 0'
ok "mv-other (earlier): the earlier rule is back, byte for byte, in a new file" earlier_restored
post "mv-other (earlier)"

echo "B14. the rule path cannot be examined"
# A lookup that fails (here: the probe is killed) is never read as "no rule file". The probe comes
# before the first check, so the stub visudo is never called.
mkroot; vreset
subst "$RS" "$T/rs-noprobe" 'exit 0 if lstat($ARGV[0]);' 'kill 9, $$;'
RSBIN="$T/rs-noprobe"; rs "$VS/visudo"; RSBIN="$RS"
rc_is 24 "a rule path whose lookup fails is status 24"
ok "cannot be examined: nothing was created" test -z "$(/bin/ls -A "$R/sudoers.d")"
ok "cannot be examined: the stub visudo was never called" test ! -s "$VC"

echo "B15. dot names that are not this run's"
plant(){ printf 'one\n' > "$R/sudoers.d/.little-snitch.old1"; printf 'two\n' > "$R/sudoers.d/.little-snitch.x.previous"; }
planted(){ [ "$(/bin/cat "$R/sudoers.d/.little-snitch.old1" 2>/dev/null)" = one ] \
  && [ "$(/bin/cat "$R/sudoers.d/.little-snitch.x.previous" 2>/dev/null)" = two ] \
  && [ "$(dot_names | wc -l | tr -d ' ')" = 2 ]; }
mkroot; vreset; plant
rs "$VS/visudo"; rc_is 0 "planted names: a fresh run is status 0"; ok "planted names survive status 0" planted
vreset; rs "$VS/visudo"; rc_is 20 "planted names: a repeated run is status 20"; ok "planted names survive status 20" planted
mkroot; vreset; earlier; plant; knob fail-whole-2
rs "$VS/visudo"; rc_is 27 "planted names: a put-back run is status 27"; ok "planted names survive status 27" planted

echo "B16. arguments"
mkroot; vreset
argcase(){ local label=$1; shift
  vreset; ( cd "$R" && /bin/bash -p "$RS" "$@" >"$T/o" 2>"$T/e" ); RC=$?
  rc_is 22 "arguments ($label): status 22"
  ok "arguments ($label): the stub visudo was never called" test ! -s "$VC"
  ok "arguments ($label): nothing was created" test -z "$(/bin/ls -A "$R/sudoers.d")"
  ok "arguments ($label): stdout is empty" stdout_empty; }
argcase "none"
argcase "relative folder" sudoers.d "$LINE" "$VS/visudo" -c -f "$R/sudoers"
argcase "missing folder" "$R/nowhere" "$LINE" "$VS/visudo" -c -f "$R/sudoers"
argcase "a file as the folder" "$R/sudoers" "$LINE" "$VS/visudo" -c -f "$R/sudoers"
ln -s "$R/sudoers.d" "$R/linkdir"
argcase "a link as the folder" "$R/linkdir" "$LINE" "$VS/visudo" -c -f "$R/sudoers"
argcase "no check argument" "$R/sudoers.d" "$LINE" "$VS/visudo"
argcase "-f alone" "$R/sudoers.d" "$LINE" "$VS/visudo" -f x
argcase "-c -f relative" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f relative
argcase "-c -x" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -x
argcase "-c -f without a path" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f
argcase "a fourth check argument" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" extra
argcase "a visudo that is not a file" "$R/sudoers.d" "$LINE" "$R/nowhere" -c -f "$R/sudoers"

echo "B17. two runs at once"
mkroot; vreset
rm -f "$T/held" "$T/release"
/usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<", $ARGV[0]) or exit 2; flock($f, LOCK_EX) or exit 3;
  open(my $g, ">", $ARGV[1]); close $g;
  for (1 .. 300) { last if -e $ARGV[2]; select(undef, undef, undef, 0.1) }' "$R/sudoers.d" "$T/held" "$T/release" &
HOLDER_PID=$!
i=0; while [ ! -e "$T/held" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
ok "the suite holds the lock" test -e "$T/held"
rs "$VS/visudo"
rc_is 75 "a lock held by another run is status 75"
ok "lock held: no rule file" no_rule
ok "lock held: the stub was never called" test ! -s "$VC"
ok "lock held: no dot name was made" no_dots
: > "$T/release"; wait "$HOLDER_PID" 2>/dev/null; HOLDER_PID=""
rs "$VS/visudo"
rc_is 0 "after the release the run is status 0"
post "after the release"
mkroot; vreset
subst "$RS" "$T/rs-noperl" '/usr/bin/perl' '/usr/bin/false'
RSBIN="$T/rs-noperl"; rs "$VS/visudo"; RSBIN="$RS"
rc_is 22 "a lock that cannot be taken (no perl) is status 22"
ok "no perl: no rule file and the stub was never called" test ! -s "$VC" -a ! -e "$RT"

echo "B18. the process holds the lock itself"
mkroot; vreset
before 2 "/usr/bin/perl -MFcntl=:flock -e 'open(my \$f, \"<\", \$ARGV[0]) or exit 2; if (flock(\$f, LOCK_EX|LOCK_NB)) { print \"free\\n\" } else { print((\$!{EWOULDBLOCK} || \$!{EAGAIN}) ? \"held\\n\" : \"error\\n\") }' \"$R/sudoers.d\" > \"$T/lockprobe\""
rs "$VS/visudo"
rc_is 0 "the lock probe run is status 0"
ok "while visudo runs, the lock on the folder is held" test "$(/bin/cat "$T/lockprobe" 2>/dev/null)" = held

echo "B19. signals"
mkroot; vreset; earlier; knob fail-whole-2
before 2 "echo \$\$ > \"$T/stubpid\"; i=0; while [ ! -e \"$T/sigrelease\" ] && [ \$i -lt 200 ]; do /bin/sleep 0.1; i=\$((i+1)); done"
rm -f "$T/stubpid" "$T/sigrelease"
/usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM PIPE); exec @ARGV' \
  /bin/bash -p "$RS" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" >"$T/o" 2>"$T/e" &
BG_PID=$!
i=0; while [ ! -s "$T/stubpid" ] && [ $i -lt 100 ]; do /bin/sleep 0.1; i=$((i+1)); done
if [ -s "$T/stubpid" ]; then
  SP=$(cat "$T/stubpid")
  for s in HUP INT QUIT TERM; do kill -"$s" "$BG_PID" "$SP" 2>/dev/null; done
  /bin/sleep 0.3
  ok "after HUP, INT, QUIT and TERM the rule script is still alive" kill -0 "$BG_PID"
  ok "after HUP, INT, QUIT and TERM the stub visudo is still alive" kill -0 "$SP"
else _fail "the stub visudo never started"; fi
: > "$T/sigrelease"
wait "$BG_PID" 2>/dev/null; RC=$?; BG_PID=""
rc_is 27 "signals during the check: status 27"
ok "signals: the earlier rule is back, in a new file" earlier_restored
post "signals"

echo "B20. a closed stderr"
mkroot; vreset; earlier; knob fail-whole-2
/usr/bin/perl -e 'pipe(my $r, my $w); close $r; open(STDERR, ">&", $w) or exit 2; exec @ARGV' \
  /bin/bash -p "$RS" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" >"$T/o" 2>/dev/null; RC=$?
rc_is 27 "a stderr whose reader has exited: status 27"
ok "broken stderr: the earlier rule is back, in a new file" earlier_restored
mkroot; vreset; earlier; knob fail-whole-2
/bin/bash -p "$RS" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" >&- 2>&-; RC=$?
rc_is 27 "stdout and stderr closed: status 27"
ok "closed streams: the earlier rule is back, in a new file" earlier_restored
ok "closed streams: no dot name is left" no_dots

echo "B21. no temp file"
mkroot; vreset
printf 'Defaults !lecture\n' > "$RT"; chmod 440 "$RT"
/usr/bin/perl -e '$SIG{XFSZ} = "IGNORE"; exec @ARGV' /bin/bash -c 'ulimit -f 0; exec "$@"' x \
  /bin/bash -p "$RS" "$R/sudoers.d" "$LINE" "$VS/visudo" -c -f "$R/sudoers" >"$T/o" 2>/dev/null; RC=$?
rc_is 24 "with no room for a temp file a Defaults rule file is still refused (status 24)"
ok "no temp file: the rule file is as it was" test "$(/bin/cat "$RT")" = 'Defaults !lecture'

echo
echo "C. installer"
CLOSING='Little Snitch access in place: the helper and its sudo rule.'
CI=""
# inst: run the installer (or the copy named by CI) in the scratch root R; keeps RC and OUT.
inst(){ OUT=$(LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "${CI:-$GI}" 2>&1); RC=$?; }
out_has(){ case "$OUT" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
last_line(){ printf '%s\n' "$OUT" | tail -n 1; }
last_ends(){ case "$(last_line)" in *"$1") return 0 ;; *) return 1 ;; esac; }
last_starts(){ case "$(last_line)" in "$1"*) return 0 ;; *) return 1 ;; esac; }
ins_clean(){ [ -z "$(/bin/ls -A "$R/PrivilegedHelperTools" | /usr/bin/grep '^\.be\.netronix\.little-snitch\.')" ] && no_dots; }
NC=0
# mkcopy <rule script>: CI is a copy of the installer with the helper source and that rule script
# beside it.
mkcopy(){
  NC=$((NC+1)); CD="$T/c$NC"; mkdir "$CD" || exit 2
  cp "$INSTALLER" "$CD/install-little-snitch-access.sh"; cp "$HELPER" "$CD/little-snitch-root.sh"
  cp "$1" "$CD/little-snitch-sudo-rule.sh"
  chmod 755 "$CD/install-little-snitch-access.sh"; CI="$CD/install-little-snitch-access.sh"
  [ "${2:-}" = raw ] || inject "$CI" 'VISUDO=/usr/sbin/visudo' "VISUDO=$VREAL"
}
# Every installer run of this section goes through a copy whose visudo is the scratch-only
# wrapper: GI is the plain one (the real helper and rule script beside it).
mkcopy "$RS"; GI=$CI; CI=""
# mkstubrule <shell body>: a stub rule script.
mkstubrule(){ printf '#!/bin/bash -p\n%s\n' "$1" > "$T/stubrule"; }
PRIV_LINE='priv() { if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }'
# bounded <seconds*10>: run the installer in the background, at most that long; keeps RC, OUT.
bounded(){
  local lim=$1 i=0
  ( LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" exec "${CI:-$GI}" ) >"$T/bo" 2>&1 </dev/null & BG_PID=$!
  while kill -0 "$BG_PID" 2>/dev/null && [ $i -lt "$lim" ]; do /bin/sleep 0.1; i=$((i+1)); done
  if kill -0 "$BG_PID" 2>/dev/null; then kill -9 "$BG_PID" 2>/dev/null; wait "$BG_PID" 2>/dev/null; RC=999
  else wait "$BG_PID" 2>/dev/null; RC=$?; fi
  BG_PID=""; OUT=$(/bin/cat "$T/bo")
}
# sigrun <release file> <args...>: start a command through the perl wrapper that restores the
# default HUP, INT, QUIT, TERM and PIPE (a background job of a non-interactive bash starts with
# INT and QUIT ignored); sets BG_PID.
sigstart(){
  /usr/bin/perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT TERM PIPE); exec @ARGV' "$@" >"$T/bo" 2>&1 </dev/null &
  BG_PID=$!
}
waitfile(){ local i=0; while [ ! -s "$1" ] && [ $i -lt 100 ]; do /bin/sleep 0.1; i=$((i+1)); done; [ -s "$1" ]; }

echo "C1. the file"
ok "the installer is executable (mode 755)" test "$(fmode "$INSTALLER")" = 755
ok "bash -n accepts the installer" /bin/bash -n "$INSTALLER"
ok "the installer holds no here-document or here-string" lacks '<<' "$INSTALLER"
ok "the installer has its four fixed lines, each alone" \
  test "$(/usr/bin/grep -c -x -e 'SUDO=/usr/bin/sudo' -e 'HELPER_DIR=/Library/PrivilegedHelperTools' -e 'SUDOERS_DIR=/private/etc/sudoers.d' -e 'VISUDO=/usr/sbin/visudo' "$INSTALLER")" = 4
ok "the installer has its priv line, alone" test "$(/usr/bin/grep -c -x -F "$PRIV_LINE" "$INSTALLER")" = 1

echo "C2. fresh"
mkroot; CI=""; inst
rc_is 0 "a fresh run exits 0"
ok "fresh: installed: the helper" out_has "installed: $HT"
ok "fresh: installed: the rule" out_has "installed: $RT"
ok "fresh: the closing line" test "$(last_line)" = "$CLOSING"
ok "fresh: the helper is the repository's" /usr/bin/cmp -s "$HT" "$HELPER"
ok "fresh: the helper is mode 755" test "$(fmode "$HT")" = 755
ok "fresh: the rule file is the expected line" rule_is_line
ok "fresh: the rule file is mode 440" test "$(fmode "$RT")" = 440
ok "fresh: the whole configuration passes" whole_passes
ok "fresh: no staged name is left" ins_clean

echo "C3. again"
hs=$(isig "$HT"); rsg=$(isig "$RT")
inst
rc_is 0 "a second run exits 0"
ok "again: unchanged: the helper" out_has "unchanged: $HT"
ok "again: unchanged: the rule" out_has "unchanged: $RT"
ok "again: the closing line" test "$(last_line)" = "$CLOSING"
ok "again: the helper's inode and mtime are the same" test "$(isig "$HT")" = "$hs"
ok "again: the rule's inode and mtime are the same" test "$(isig "$RT")" = "$rsg"
ok "again: no staged name is left" ins_clean

echo "C4. an older copy"
printf 'old helper\n' > "$HT"; chmod 755 "$HT"
inst
rc_is 0 "an older helper is replaced (exit 0)"
ok "older helper: installed: the helper" out_has "installed: $HT"
ok "older helper: unchanged: the rule" out_has "unchanged: $RT"
ok "older helper: the helper is the repository's" /usr/bin/cmp -s "$HT" "$HELPER"
chmod +a "everyone allow write" "$HT"; hi=$(inode "$HT")
ok "the ACL entry is in place before the run" test ! "$(/bin/ls -lde "$HT" | wc -l | tr -d ' ')" = 1
inst
rc_is 0 "a helper with an allow ACL entry is replaced (exit 0)"
ok "ACL helper: installed: the helper" out_has "installed: $HT"
ok "ACL helper: no ACL entry afterwards" acl_free "$HT"
ok "ACL helper: a new inode" test "$(inode "$HT")" != "$hi"
chmod 775 "$HT"; inst
ok "a helper at mode 775 is replaced" out_has "installed: $HT"
ok "mode 775: mode 755 afterwards" test "$(fmode "$HT")" = 755

echo "C5. a missing helper folder"
mkroot; rmdir "$R/PrivilegedHelperTools"
inst
rc_is 0 "a missing helper folder is created (exit 0)"
ok "missing folder: it is mode 755" test "$(fmode "$R/PrivilegedHelperTools")" = 755
ok "missing folder: the helper is installed" out_has "installed: $HT"

echo "C6. a link, a FIFO"
mkroot; printf 'elsewhere\n' > "$R/elsewhere"; ln -s "$R/elsewhere" "$HT"
rm -f "$T/stub-ran"; mkstubrule ": > \"$T/stub-ran\"; exit 0"; mkcopy "$T/stubrule"
inst; CI=""
rc_is 1 "a helper target that is a link exits 1"
ok "link helper: refused:" out_has "refused: "
ok "link helper: the link is untouched" test "$(readlink "$HT")" = "$R/elsewhere"
ok "link helper: its target is untouched" test "$(/bin/cat "$R/elsewhere")" = elsewhere
ok "link helper: the rule process never started" test ! -e "$T/stub-ran"
ok "link helper: no rule file" no_rule
ok "link helper: no closing line" test "$(last_line)" != "$CLOSING"
mkroot; printf 'elsewhere\n' > "$R/elsewhere"; ln -s "$R/elsewhere" "$RT"
inst
rc_is 1 "a rule target that is a link exits 1"
ok "link rule: refused:" out_has "refused: "
ok "link rule: the link is untouched" test "$(readlink "$RT")" = "$R/elsewhere"
ok "link rule: its target is untouched" test "$(/bin/cat "$R/elsewhere")" = elsewhere
ok "link rule: the helper is installed by then" /usr/bin/cmp -s "$HT" "$HELPER"
ok "link rule: no closing line" test "$(last_line)" != "$CLOSING"
mkroot; mkfifo "$RT"
bounded 50
rc_is 1 "a rule target that is a FIFO exits 1 and does not hang"
ok "FIFO rule: refused:" out_has "refused: "
ok "FIFO rule: still a FIFO" test -p "$RT"
ok "FIFO rule: the helper is installed by then" /usr/bin/cmp -s "$HT" "$HELPER"
mkroot; mkdir "$R/realtools"; rmdir "$R/PrivilegedHelperTools"; ln -s "$R/realtools" "$R/PrivilegedHelperTools"
inst
rc_is 1 "a helper folder that is a link exits 1"
ok "link folder: unsafe directory:" out_has "unsafe directory: "
ok "link folder: nothing was installed in the target" test -z "$(/bin/ls -A "$R/realtools")"

echo "C7. a writable folder"
for m in 777 775; do
  mkroot; chmod $m "$R/sudoers.d"
  inst
  rc_is 1 "a sudoers.d at $m exits 1"
  ok "sudoers.d $m: unsafe directory:" out_has "unsafe directory: $R/sudoers.d"
  ok "sudoers.d $m: the helper is not installed" test ! -e "$HT"
  chmod 755 "$R/sudoers.d"
done
mkroot; chmod +a "everyone allow write" "$R/sudoers.d"
inst
rc_is 1 "a sudoers.d with an allow ACL entry exits 1"
ok "sudoers.d ACL: unsafe directory:" out_has "unsafe directory: $R/sudoers.d"
ok "sudoers.d ACL: the helper is not installed" test ! -e "$HT"
OUT=$(LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e '$SIG{XFSZ} = "IGNORE"; exec @ARGV' \
  /bin/bash -c 'ulimit -f 0; exec "$@"' x "$GI" 2>&1); RC=$?
rc_is 1 "with no room for a temp file the ACL on sudoers.d is still found (exit 1)"
ok "no temp file: unsafe directory:" out_has "unsafe directory: $R/sudoers.d"
ok "no temp file: the helper is not installed" test ! -e "$HT"

echo "C8. through the real rule script"
mkroot; printf 'not a sudoers line !!!\n' > "$R/sudoers.d/other"; chmod 440 "$R/sudoers.d/other"
inst
rc_is 3 "a failing configuration exits 3"
ok "garbage: refused:" out_has "refused: "
ok "garbage: it names sudo visudo -c" out_has "sudo visudo -c"
ok "garbage: no rule file" no_rule
ok "garbage: no closing line" test "$(last_line)" != "$CLOSING"
mkroot; printf 'Defaults !lecture\n' > "$RT"; chmod 440 "$RT"; cp -f "$RT" "$T/rulefile.copy"; ri=$(inode "$RT")
inst
rc_is 1 "a rule file with a Defaults line exits 1"
ok "Defaults: refused:" out_has "refused: "
ok "Defaults: the rule file is as it was" /usr/bin/cmp -s "$RT" "$T/rulefile.copy"
ok "Defaults: the same inode" test "$(inode "$RT")" = "$ri"
mkroot; rm -f "$T/held" "$T/release"
/usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<", $ARGV[0]) or exit 2; flock($f, LOCK_EX) or exit 3;
  open(my $g, ">", $ARGV[1]); close $g;
  for (1 .. 300) { last if -e $ARGV[2]; select(undef, undef, undef, 0.1) }' "$R/sudoers.d" "$T/held" "$T/release" &
HOLDER_PID=$!
i=0; while [ ! -e "$T/held" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
inst
rc_is 1 "a lock held by another run exits 1"
ok "lock: refused:" out_has "refused: "
ok "lock: it names the lock" out_has "lock"
ok "lock: no rule file" no_rule
: > "$T/release"; wait "$HOLDER_PID" 2>/dev/null; HOLDER_PID=""

echo "C9. the status map"
for st in 0 20 75 22 23 24 25 27 30 31 32 1 2 99 kill; do
  mkroot
  if [ "$st" = kill ]; then mkstubrule 'kill -KILL $$'; else mkstubrule "exit $st"; fi
  mkcopy "$T/stubrule"; inst; CI=""
  case "$st" in
    0) wrc=0; pfx='Little Snitch access in place'; ok "status $st: installed: the rule" out_has "installed: $RT" ;;
    20) wrc=0; pfx='Little Snitch access in place'; ok "status $st: unchanged: the rule" out_has "unchanged: $RT" ;;
    75|22|24) wrc=1; pfx='refused: ' ;;
    23) wrc=3; pfx='refused: ' ;;
    25) wrc=1; pfx='staged copy failed: ' ;;
    27) wrc=1; pfx='rule left as it was: ' ;;
    *) wrc=3; pfx='unsure: ' ;;
  esac
  rc_is $wrc "rule script status $st: the installer exits $wrc"
  ok "rule script status $st: the last line starts with '$pfx'" last_starts "$pfx"
  case "$st" in
    0|20) ok "rule script status $st: the closing line" test "$(last_line)" = "$CLOSING" ;;
    *) case "$OUT" in *'Little Snitch access in place'*) _fail "rule script status $st: no closing line" ;; *) _pass "rule script status $st: no closing line" ;; esac ;;
  esac
  case "$pfx" in
    'unsure: ')
      want=$st; [ "$st" = kill ] && want=137
      ok "rule script status $st: the unsure line names the status" out_has "status $want"
      ok "rule script status $st: the unsure line ends with run: sudo visudo -c" last_ends 'run: sudo visudo -c' ;;
  esac
  [ "$st" = 1 ] && ok "rule script status 1: the line says sudo may not have run it" out_has 'sudo did not run it'
  [ "$st" = 23 ] && ok "rule script status 23: it names sudo visudo -c" out_has 'sudo visudo -c'
done

echo "C10. one privileged call, and none after it"
privcheck(){ # <label> <rule script> <expected last-line check>
  mkroot; rm -f "$T/privcalls"
  mkcopy "$2"
  inject "$CI" "$PRIV_LINE" 'priv() { printf "%s\n" "$*" >> '"$T/privcalls"'; if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }'
  inst; CI=""
  ok "$1: exactly one call names the rule script" test "$(/usr/bin/grep -c 'little-snitch-sudo-rule.sh' "$T/privcalls")" = 1
  ok "$1: it is the last record" test "$(tail -n 1 "$T/privcalls")" = "/bin/bash -p $CD/little-snitch-sudo-rule.sh $R/sudoers.d $LINE $VREAL -c -f $R/sudoers"
}
privcheck "real rule script" "$RS"
rc_is 0 "real rule script: exit 0"
mkstubrule 'exit 27'; privcheck "stub 27" "$T/stubrule"
rc_is 1 "stub 27: exit 1"
mkstubrule 'exit 32'; privcheck "stub 32" "$T/stubrule"
rc_is 3 "stub 32: exit 3"

echo "C11. signals during the call"
sigcall(){ # <label> <status> <expected rc> <expected prefix>
  mkroot; rm -f "$T/rulepid" "$T/rrelease"
  mkstubrule "echo \$\$ > \"$T/rulepid\"; i=0; while [ ! -e \"$T/rrelease\" ] && [ \$i -lt 200 ]; do /bin/sleep 0.1; i=\$((i+1)); done; exit $2"
  mkcopy "$T/stubrule"
  sigstart env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CI"
  if waitfile "$T/rulepid"; then
    for s in HUP INT QUIT TERM; do kill -"$s" "$BG_PID" 2>/dev/null; done
    /bin/sleep 0.3
    ok "$1: the installer is still alive after HUP, INT, QUIT and TERM" kill -0 "$BG_PID"
  else _fail "$1: the rule script never started"; fi
  : > "$T/rrelease"
  wait "$BG_PID" 2>/dev/null; RC=$?; BG_PID=""; OUT=$(/bin/cat "$T/bo"); CI=""
  rc_is "$3" "$1: the installer exits $3"
  ok "$1: the last line starts with '$4'" last_starts "$4"
}
sigcall "signals, status 32" 32 3 'unsure: '
sigcall "signals, status 27" 27 1 'rule left as it was: '

echo "C12. a signal before the call"
mkroot; rm -f "$T/first" "$T/prelease" "$T/stub-ran"
mkstubrule ": > \"$T/stub-ran\"; exit 0"
mkcopy "$T/stubrule"
inject "$CI" "$PRIV_LINE" 'priv() { if [ ! -e "'"$T/first"'" ]; then echo x > "'"$T/first"'"; i=0; while [ ! -e "'"$T/prelease"'" ] && [ $i -lt 200 ]; do /bin/sleep 0.1; i=$((i+1)); done; fi; if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }'
sigstart env LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" "$CI"
if waitfile "$T/first"; then
  kill -QUIT "$BG_PID" 2>/dev/null
  : > "$T/prelease"
else _fail "the first privileged call never started"; fi
wait "$BG_PID" 2>/dev/null; RC=$?; BG_PID=""; CI=""
rc_is 1 "QUIT before the call: the installer exits 1"
ok "QUIT before the call: the rule script never started" test ! -e "$T/stub-ran"
ok "QUIT before the call: no staged helper is left" ins_clean

echo "C13. a closed stdout"
for have in fresh installed; do
  mkroot; mkstubrule 'exit 32'; mkcopy "$T/stubrule"
  if [ $have = installed ]; then cp "$HELPER" "$HT"; chmod 755 "$HT"; fi
  LITTLE_SNITCH_ACCESS_TEST_ROOT="$R" /usr/bin/perl -e 'pipe(my $r, my $w); close $r; open(STDOUT, ">&", $w) or exit 2; open(STDERR, ">&", $w) or exit 2; exec @ARGV' "$CI"; RC=$?
  CI=""
  rc_is 3 "stdout and stderr with no reader ($have helper): exit 3, never 141"
done

echo "C14. outside test mode"
TR="$T/trap"; mkdir "$TR" "$TR/h" "$TR/s"; chmod 755 "$TR" "$TR/h" "$TR/s"
printf '#!/bin/bash\necho called >> "%s/sudo-calls"\nexit 1\n' "$TR" > "$TR/sudo"; chmod 755 "$TR/sudo"
printf '#!/bin/bash\necho called >> "%s/visudo-calls"\nexit 1\n' "$TR" > "$TR/visudo"; chmod 755 "$TR/visudo"
mkstubrule 'exit 0'; mkcopy "$T/stubrule" raw
inject "$CI" 'SUDO=/usr/bin/sudo' "SUDO=$TR/sudo"
inject "$CI" 'HELPER_DIR=/Library/PrivilegedHelperTools' "HELPER_DIR=$TR/h"
inject "$CI" 'SUDOERS_DIR=/private/etc/sudoers.d' "SUDOERS_DIR=$TR/s"
inject "$CI" 'VISUDO=/usr/sbin/visudo' "VISUDO=$TR/visudo"
untouched(){ [ ! -e "$TR/sudo-calls" ] && [ ! -e "$TR/visudo-calls" ] && [ -z "$(/bin/ls -A "$TR/h")" ] && [ -z "$(/bin/ls -A "$TR/s")" ]; }
OUT=$(env -u LITTLE_SNITCH_ACCESS_TEST_ROOT "$CI" x 2>&1); RC=$?
rc_is 2 "an argument exits 2"
ok "an argument: the trap sudo and the trap folders are untouched" untouched
OUT=$(LITTLE_SNITCH_ACCESS_TEST_ROOT=relative/root "$CI" 2>&1); RC=$?
rc_is 2 "a relative test root exits 2"
ok "a relative test root: the trap sudo and the trap folders are untouched" untouched
OUT=$(env -u LITTLE_SNITCH_ACCESS_TEST_ROOT "$CI" 2>&1); RC=$?
rc_is 1 "a plain run with folders that are not root's exits 1"
ok "a plain run: unsafe directory:" out_has "unsafe directory: "
ok "a plain run: the trap sudo and the trap folders are untouched" untouched
CI=""

echo
ok "the real visudo only ever ran on a scratch configuration" test ! -e "$BREACH"

# --- end of sections ---------------------------------------------------------------------------
echo
echo "RESULT: $pass passed, $fail failed ($pass/$((pass+fail)))"
[ "$fail" -eq 0 ]
