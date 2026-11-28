#!/usr/bin/env bash
# Test for the README's Little Snitch lines (steps 1, 4 and 6): the lines are taken out of the
# README itself, their /tmp and ~/Code/.metrics paths rewritten to a scratch directory, and each is
# run with `zsh -fc` against a stub `op`. Covers the restore and build lines refusing a link or a
# planted file, a failed fetch printing nothing, `chmod -h` leaving a link's target alone, and the
# count of the machine's items. Run: ./tests/readme-little-snitch.test.sh
set -u
umask 022
SRC="$(cd "$(dirname "$0")/.." && pwd)"
README="$SRC/README.md"
pass=0; fail=0; OUT=""; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
out_is(){ [ "$OUT" = "$1" ] && _pass "$2" || _fail "$2 (printed: ${OUT:-nothing})"; }
silent(){ [ -z "$OUT" ] && _pass "$1" || _fail "$1 (printed: $OUT)"; }
rc_zero(){ [ "$RC" -eq 0 ] && _pass "$1" || _fail "$1 (rc=$RC)"; }
rc_nonzero(){ [ "$RC" -ne 0 ] && _pass "$1" || _fail "$1 (rc=0)"; }
mode_is(){ m=$(stat -f %Lp "$1" 2>/dev/null || stat -c %a "$1" 2>/dev/null); [ "$m" = "$2" ] && _pass "$3" || _fail "$3 (mode ${m:-unreadable})"; }
same_as(){ cmp -s "$1" "$2" && _pass "$3" || _fail "$3"; }

[ -f "$README" ] || { echo "MISSING SUBJECT: README.md"; exit 2; }
JQ=""
IFS=: read -ra dirs <<< "$PATH"
for d in "${dirs[@]}"; do
  case "$d" in */mise/shims*) continue;; esac
  [ -x "$d/jq" ] && { JQ="$d/jq"; break; }
done
[ -n "$JQ" ] || { echo "MISSING TOOL: a jq that is not a mise shim"; exit 2; }
command -v zsh >/dev/null 2>&1 || { echo "MISSING TOOL: zsh"; exit 2; }

T=$(mktemp -d "${TMPDIR:-/tmp}/readme-ls-test.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$T" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; exit 2;; esac
mkdir -p "$T/bin" "$T/home" "$T/fx"
ln -s "$JQ" "$T/bin/jq"
S="$T/s"

cat > "$T/bin/op" <<'S'
#!/usr/bin/env bash
args=" $* "
case "$1 $2" in
  "document get")
    if [ "$3" != "$OP_EXPECT_TITLE" ] || [[ $args != *" --vault Private "* ]]; then exit 1; fi
    cat "$OP_FIXTURE_DOC"
    [ -e "$OP_DOC_FAIL" ] && exit 1
    exit 0;;
  "item list")
    if [ ! -e "$OP_LIST_FAIL" ] && [[ $args == *" --vault Private "* ]] \
       && [[ $args == *" --categories Document "* ]] && [[ $args == *" --format json "* ]]; then
      cat "$OP_FIXTURE_LIST"; exit 0
    fi
    echo '[]'; exit 1;;
esac
exit 64
S
chmod 755 "$T/bin/op"
[ "$(PATH="$T/bin:$PATH" command -v op)" = "$T/bin/op" ] || { echo "REFUSING: the stub op is not first on PATH"; exit 2; }

BASE_JSON='{"globalDefaults":{"x":1},"users":[{"uid":0},{"uid":501}],"rules":["base"]}'
printf '%s\n' "$BASE_JSON" > "$T/fx/doc.json"
printf '%s\n' '["reviewed"]' > "$T/fx/review.json"
export OP_FIXTURE_DOC="$T/fx/doc.json" OP_FIXTURE_LIST="$T/fx/list.json"
FROM=src
export OP_EXPECT_TITLE="Little Snitch backup $FROM"
export OP_DOC_FAIL="$T/knob-doc-fail" OP_LIST_FAIL="$T/knob-list-fail"

# section: the README's Little Snitch section, without its leading indentation.
section=$(awk '/^### Little Snitch/{on=1; next} on && /^---$/{exit} on' "$README" | sed 's/^[[:space:]]*//')

# pick VAR SUBSTRING: the one section line holding the substring, its paths rewritten to the
# scratch directory; empty when it matches no line or more than one.
pick(){
  local n l a='~/Code/.metrics/little-snitch/'
  n=$(printf '%s\n' "$section" | grep -cF -- "$2")
  if [ "$n" -ne 1 ]; then _fail "the section has exactly one line with: $2 ($n found)"; printf -v "$1" '%s' ""; return; fi
  l=$(printf '%s\n' "$section" | grep -F -- "$2")
  l=${l//"$a"/@@METRICS@@}
  l=${l//"/tmp/"/@@TMP@@}
  l=${l//@@METRICS@@/$S/metrics/}
  l=${l//@@TMP@@/$S/tmp/}
  case "${l//"$S/"/}" in *"/tmp/"*|*".metrics"*|*"~/"*) echo "REFUSING: a path in the line was not rewritten: $l"; exit 2;; esac
  _pass "the section has exactly one line with: $2"
  printf -v "$1" '%s' "$l"
}
pick L_RESTORE 'op document get'
pick L_REFRESH 'chmod -h 600 /tmp/little-snitch.lsbackup'
pick L_COUNT '--categories Document'
pick L_BASE 'chmod -h 600 /tmp/little-snitch-base.lsbackup'
pick L_BUILD '--slurpfile'

reset(){ rm -rf "$S"; mkdir -p "$S/tmp" "$S/metrics"; rm -f "$OP_DOC_FAIL" "$OP_LIST_FAIL"; }
# runl LINE: the line in zsh with the stub op first on PATH and a scratch HOME; stdout only.
runl(){ OUT=$(env PATH="$T/bin:$PATH" HOME="$T/home" from="$FROM" machine=m zsh -fc "$1" 2>/dev/null </dev/null); RC=$?; }
# runl_fifo LINE FIFO: the same with a reader on the FIFO and a bound of 5 s. FIFO_GOT is empty only
# when the reader recorded the end mark and not one byte more. RC is 124 past the bound, or when
# the reader did not prove it read the FIFO to its end. Nothing is stopped through pkill, which
# cannot list processes in the sandbox.
FIFO_END='@@end-of-fifo@@'
runl_fifo(){
  local line=$1 f=$2 rd pid i=0
  : > "$T/fifo-got"; printf '%s\n' "$FIFO_END" > "$T/fifo-end"; FIFO_GOT=unknown
  cat "$f" > "$T/fifo-got" 2>/dev/null </dev/null & rd=$!
  env PATH="$T/bin:$PATH" HOME="$T/home" from="$FROM" machine=m zsh -fc "$line" >"$T/fifo-out" 2>/dev/null </dev/null & pid=$!
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i+1)); done
  if kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; RC=124
  else wait "$pid"; RC=$?; fi
  # Open the FIFO for reading and writing (that never blocks), send an end mark after whatever the
  # line wrote, and hold the FIFO until the reader has recorded the mark; then let go, so the reader
  # and anything else waiting on the FIFO see an end of file.
  if exec 9<>"$f"; then
    printf '%s\n' "$FIFO_END" >&9
    i=0; while ! grep -qxF "$FIFO_END" "$T/fifo-got" && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i+1)); done
    exec 9>&-
  fi
  i=0; while kill -0 "$rd" 2>/dev/null && [ "$i" -lt 30 ]; do sleep 0.1; i=$((i+1)); done
  if kill -0 "$rd" 2>/dev/null; then kill "$rd" 2>/dev/null; RC=124; fi
  wait "$rd" 2>/dev/null
  if cmp -s "$T/fifo-got" "$T/fifo-end"; then FIFO_GOT=""
  elif grep -qxF "$FIFO_END" "$T/fifo-got"; then FIFO_GOT=bytes
  else RC=124; fi
  OUT=$(cat "$T/fifo-out")
}

OUTF="$S/tmp/little-snitch.lsbackup"
BASEF="$S/tmp/little-snitch-base.lsbackup"
PLANT="$T/fx/planted.json"
printf '%s\n' '{"globalDefaults":{"allowCommandLineAccess":0},"users":[{"uid":0},{"uid":501}],"rules":["planted"]}' > "$PLANT"

# refuses_planted LINE LABEL: the line with a link to a file, a dangling link and a regular valid
# backup at its output path prints nothing, exits non-zero and leaves what was there alone.
refuses_planted(){
  local line=$1 label=$2
  reset; [ "$label" = build ] && { printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"; }
  cp "$PLANT" "$S/tmp/target"; ln -s "$S/tmp/target" "$OUTF"
  runl "$line"
  silent "$label: a link to a file at the output prints nothing"
  rc_nonzero "$label: a link to a file at the output exits non-zero"
  same_as "$S/tmp/target" "$PLANT" "$label: the link's target is byte-identical"
  reset; [ "$label" = build ] && { printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"; }
  ln -s "$S/tmp/nowhere" "$OUTF"
  runl "$line"
  silent "$label: a dangling link at the output prints nothing"
  rc_nonzero "$label: a dangling link at the output exits non-zero"
  [ ! -e "$S/tmp/nowhere" ] && _pass "$label: the dangling link's target is not created" || _fail "$label: the dangling link's target is not created"
  reset; [ "$label" = build ] && { printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"; }
  cp "$PLANT" "$OUTF"
  runl "$line"
  silent "$label: a planted valid backup at the output prints nothing"
  rc_nonzero "$label: a planted valid backup at the output exits non-zero"
  same_as "$OUTF" "$PLANT" "$label: the planted backup is byte-identical"
  reset; [ "$label" = build ] && { printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"; }
  mkfifo "$OUTF"
  runl_fifo "$line" "$OUTF"
  silent "$label: a FIFO at the output prints nothing"
  rc_nonzero "$label: a FIFO at the output exits non-zero"
  [ "$RC" -ne 124 ] && _pass "$label: a FIFO at the output does not hang" || _fail "$label: a FIFO at the output does not hang"
  [ -z "$FIFO_GOT" ] && _pass "$label: a FIFO at the output receives nothing" || _fail "$label: a FIFO at the output receives nothing"
  reset; [ "$label" = build ] && { printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"; }
  mkfifo "$S/tmp/fifo"; ln -s "$S/tmp/fifo" "$OUTF"
  runl_fifo "$line" "$S/tmp/fifo"
  silent "$label: a link to a FIFO at the output prints nothing"
  rc_nonzero "$label: a link to a FIFO at the output exits non-zero"
  [ "$RC" -ne 124 ] && _pass "$label: a link to a FIFO at the output does not hang" || _fail "$label: a link to a FIFO at the output does not hang"
  [ -z "$FIFO_GOT" ] && _pass "$label: a link to a FIFO at the output receives nothing" || _fail "$label: a link to a FIFO at the output receives nothing"
}

echo "== step 6: build and check"
if [ -n "$L_BUILD" ]; then
  reset; printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["reviewed"]' > "$S/metrics/review-rules.json"
  runl "$L_BUILD"
  out_is '[0,[501]]' "build: a clean run prints the check's answer"
  rc_zero "build: a clean run exits 0"
  mode_is "$OUTF" 600 "build: the file is mode 600"
  "$JQ" -e '.rules == ["reviewed"] and .globalDefaults.x == 1' "$OUTF" >/dev/null 2>&1 \
    && _pass "build: the file has the reviewed rules and the base settings" || _fail "build: the file has the reviewed rules and the base settings"
  refuses_planted "$L_BUILD" build
  reset; printf '%s\n' "$BASE_JSON" > "$BASEF"; printf '%s\n' '["a"]' '["b"]' > "$S/metrics/review-rules.json"
  runl "$L_BUILD"
  silent "build: a review file holding two arrays prints nothing"
  rc_nonzero "build: a review file holding two arrays exits non-zero"
fi

echo "== step 1: restore"
if [ -n "$L_RESTORE" ]; then
  reset
  runl "$L_RESTORE"
  out_is '[0,[501]]' "restore: a good fetch prints the check's answer"
  rc_zero "restore: a good fetch exits 0"
  mode_is "$OUTF" 600 "restore: the file is mode 600"
  reset; : > "$OP_DOC_FAIL"
  runl "$L_RESTORE"
  silent "restore: a fetch that prints the backup and then fails prints nothing"
  rc_nonzero "restore: a fetch that prints the backup and then fails exits non-zero"
  reset
  refuses_planted "$L_RESTORE" restore
fi

echo "== step 4: refresh"
if [ -n "$L_REFRESH" ]; then
  reset; cp "$PLANT" "$OUTF"; chmod 644 "$OUTF"
  runl "$L_REFRESH"
  out_is '[0,[501]]' "refresh: a regular file prints the check's answer"
  mode_is "$OUTF" 600 "refresh: a regular file gets mode 600"
  reset; cp "$PLANT" "$S/tmp/target"; chmod 644 "$S/tmp/target"; ln -s "$S/tmp/target" "$OUTF"
  runl "$L_REFRESH"
  silent "refresh: a link prints nothing"
  rc_nonzero "refresh: a link exits non-zero"
  mode_is "$S/tmp/target" 644 "refresh: a link's target stays mode 644"
  reset
  runl "$L_REFRESH"
  silent "refresh: no file prints nothing"
  reset; cp "$PLANT" "$S/tmp/target"; chmod 755 "$S/tmp/target"; ln "$S/tmp/target" "$OUTF"
  runl "$L_REFRESH"
  silent "refresh: a hard link prints nothing"
  rc_nonzero "refresh: a hard link exits non-zero"
  mode_is "$S/tmp/target" 755 "refresh: a hard link's other name stays mode 755"
  reset; mkfifo "$OUTF"
  runl_fifo "$L_REFRESH" "$OUTF"
  silent "refresh: a FIFO prints nothing"
  [ "$RC" -ne 124 ] && _pass "refresh: a FIFO does not hang" || _fail "refresh: a FIFO does not hang"
fi

echo "== step 6: base file"
if [ -n "$L_BASE" ]; then
  reset; cp "$PLANT" "$BASEF"; chmod 644 "$BASEF"
  runl "$L_BASE"
  out_is 'ok' "base: a regular file prints ok"
  mode_is "$BASEF" 600 "base: a regular file gets mode 600"
  reset; cp "$PLANT" "$S/tmp/target"; chmod 644 "$S/tmp/target"; ln -s "$S/tmp/target" "$BASEF"
  runl "$L_BASE"
  silent "base: a link prints nothing"
  rc_nonzero "base: a link exits non-zero"
  mode_is "$S/tmp/target" 644 "base: a link's target stays mode 644"
  reset; cp "$PLANT" "$S/tmp/target"; chmod 755 "$S/tmp/target"; ln "$S/tmp/target" "$BASEF"
  runl "$L_BASE"
  silent "base: a hard link prints nothing"
  rc_nonzero "base: a hard link exits non-zero"
  mode_is "$S/tmp/target" 755 "base: a hard link's other name stays mode 755"
  reset; mkdir "$BASEF"
  runl "$L_BASE"
  silent "base: a directory prints nothing"
  reset; mkfifo "$BASEF"
  runl_fifo "$L_BASE" "$BASEF"
  silent "base: a FIFO prints nothing"
  [ "$RC" -ne 124 ] && _pass "base: a FIFO does not hang" || _fail "base: a FIFO does not hang"
fi

echo "== step 4: count the machine's items"
if [ -n "$L_COUNT" ]; then
  other='{"title":"Little Snitch backup other"}'
  mine='{"title":"Little Snitch backup m"}'
  reset; printf '[%s]\n' "$other" > "$T/fx/list.json"
  runl "$L_COUNT"; out_is 0 "count: no item with the machine's title prints 0"
  printf '[%s,%s]\n' "$other" "$mine" > "$T/fx/list.json"
  runl "$L_COUNT"; out_is 1 "count: one item prints 1"
  printf '[%s,%s,%s]\n' "$mine" "$other" "$mine" > "$T/fx/list.json"
  runl "$L_COUNT"; out_is 2 "count: two items print 2"
  : > "$OP_LIST_FAIL"
  runl "$L_COUNT"
  silent "count: a listing that prints [] and fails prints nothing"
  rc_nonzero "count: a listing that prints [] and fails exits non-zero"
fi

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
