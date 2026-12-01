#!/usr/bin/env bash
# Tests for dot_claude/hooks/executable_project-home.sh, the SessionStart hook that warns an
# agent started in a copy of a project that lives on another machine (spec
# 2026-11-30-project-homes, Agents). It asks zsh's _code_home, so the fixtures are real
# repositories under a scratch HOME/Code and a config file built from this machine's own name
# ("here", what /bin/hostname -s prints) and the invented machine "otherbox". Everything else is
# silent, and the hook never writes to stderr or fails the session.
#
#   ./tests/project-home-hook.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$SRC/dot_claude/hooks/executable_project-home.sh"
FUNCS="$SRC/dot_config/zsh/functions"
[ -f "$HOOK" ] || { echo "missing script under test: $HOOK" >&2; exit 2; }
[ -f "$FUNCS" ] || { echo "missing functions file: $FUNCS" >&2; exit 2; }
HERE=$(/bin/hostname -s 2>/dev/null)
[ -n "$HERE" ] || { echo "INCONCLUSIVE: /bin/hostname -s prints nothing" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }
has() { case "$2" in *"$3"*) _pass "$1" ;; *) _fail "$1" "$2" ;; esac; }

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/project-home.XXXXXX")"
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { echo "INCONCLUSIVE: mktemp -d made no scratch folder" >&2; exit 2; }
ROOT="$(cd "$ROOT" && pwd -P)" || { echo "INCONCLUSIVE: the scratch folder cannot be entered" >&2; exit 2; }
trap 'rm -rf "$ROOT"' EXIT

# git isolated from the real configuration, as tests/wt-functions.test.sh does
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# The scratch home: Code/Org/repo with a linked checkout of it, a repository outside Code and a
# directory in Code that is not a repository. Its zsh/functions is the source file.
H="$ROOT/home"
mkdir -p "$H/Code/Org" "$H/Code/plain" "$H/.config/zsh" "$H/.config/code" "$ROOT/outside"
ln -s "$FUNCS" "$H/.config/zsh/functions"
git init -q -b main "$H/Code/Org/repo" && git -C "$H/Code/Org/repo" commit -q --allow-empty -m init \
  && git -C "$H/Code/Org/repo" worktree add -q -b feat "$H/Code/Org/repo-feat" \
  && git init -q -b main "$ROOT/outside" && git -C "$ROOT/outside" commit -q --allow-empty -m init \
  || { echo "fixture repositories were not built" >&2; exit 2; }
REPO="$H/Code/Org/repo" LINKED="$H/Code/Org/repo-feat" OUTSIDE="$ROOT/outside" PLAIN="$H/Code/plain"

# cfg <default machine> [<project machine>]: the config file, "Org/repo" overridden when given
cfg() {
  if [ -n "${2:-}" ]; then
    jq -n --arg d "$1" --arg p "$2" '{default_machine:$d, projects:{"Org/repo":$p}}' > "$H/.config/code/config.json"
  else
    jq -n --arg d "$1" '{default_machine:$d, projects:{}}' > "$H/.config/code/config.json"
  fi
}
# run <home> <payload> [PATH for the hook]: sets OUT, ERR and RC; the hook runs as configured, bash
# with PINNED_PATH, in a scratch home
run() {
  HOME="$1" PINNED_PATH="${3:-$PATH}" bash "$HOOK" <<<"$2" >"$ROOT/out" 2>"$ROOT/err"; RC=$?
  OUT=$(cat "$ROOT/out"); ERR=$(cat "$ROOT/err")
}
payload() { jq -cn --arg d "$1" '{hook_event_name:"SessionStart",source:"startup",session_id:"s",cwd:$d}'; }
fire() { run "$H" "$(payload "$1")" "${2:-}"; }
ctx() { printf '%s' "$OUT" | jq -r '.hookSpecificOutput.additionalContext // empty'; }
silent() { # silent <label>: no stdout, no stderr, exit 0
  if [ -z "$OUT" ] && [ -z "$ERR" ] && [ "$RC" = 0 ]; then _pass "$1"
  else _fail "$1" "rc=$RC stdout=[$OUT] stderr=[$ERR]"; fi
}
# nobin <name>: a directory of links to every executable of the system directories but <name>
nobin() {
  local d="$ROOT/no-$1" p t
  mkdir -p "$d"
  for p in /usr/bin /bin /usr/sbin /sbin /opt/homebrew/bin; do
    for t in "$p"/*; do
      [ -x "$t" ] && [ ! -d "$t" ] || continue
      [ "${t##*/}" = "$1" ] || [ -e "$d/${t##*/}" ] || ln -s "$t" "$d/${t##*/}"
    done
  done
  printf '%s' "$d"
}

echo "A. the home copy and the cases with no rule are silent"
cfg "$HERE"
fire "$REPO"; silent "the home copy prints nothing"
cfg otherbox "$HERE"
fire "$REPO"; silent "a project of its own entry that names this machine prints nothing"
rm -f "$H/.config/code/config.json"
fire "$REPO"; silent "no config file prints nothing"
cfg otherbox
fire "$OUTSIDE"; silent "a repository outside ~/Code prints nothing"
fire "$PLAIN"; silent "a directory in ~/Code that is not a repository prints nothing"

echo "B. a copy whose home is elsewhere warns"
cfg otherbox
fire "$REPO"
is "the hook exits 0 and keeps stderr empty" "$RC/$ERR" "0/"
is "the output is a SessionStart context" "$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.hookEventName // empty')" SessionStart
c=$(ctx)
has "the context names the home machine" "$c" "otherbox"
has "and this machine" "$c" "on $HERE is not the working copy"
has "and says not to edit or commit here" "$c" "do not edit or commit here"
has "and that wt still opens the line" "$c" "open a line with wt"
fire "$LINKED"
c=$(ctx)
has "a linked checkout of that repository warns as well" "$c" "otherbox"
has "and says not to edit or commit here" "$c" "do not edit or commit here"
cfg "$HERE" otherbox
fire "$REPO"
has "an entry of its own naming another machine warns" "$(ctx)" "otherbox"
fire "$LINKED/.."; silent "a directory above the repository prints nothing"

echo "C. a broken file is reported"
printf '{"default_machine": 5, "projects": {}}\n' > "$H/.config/code/config.json"
fire "$REPO"
c=$(ctx)
has "the context names the file" "$c" "config.json"
has "and says it is broken" "$c" "broken"
is "stderr stays empty and the exit is 0" "$RC/$ERR" "0/"
printf 'not json\n' > "$H/.config/code/config.json"
fire "$REPO"
has "a file that is not JSON is reported the same way" "$(ctx)" "broken"
fire "$OUTSIDE"; silent "a broken file is not reported outside ~/Code"

echo "D. every failure is silent"
cfg otherbox
fire "$REPO"; has "control: the same fixture warns" "$(ctx)" "otherbox"
run "$H" "" ; silent "empty stdin"
run "$H" "not json at all"; silent "stdin that is not JSON"
run "$H" '[1,2]'; silent "stdin that is JSON without a cwd"
run "$H" '{"cwd":"/nonexistent/dir"}'; silent "a cwd that does not exist"
fire "$REPO" "$(nobin jq)"; silent "no jq on the path"
fire "$REPO" "$(nobin git)"; has "no git on the hook's path: the lookup finds git on its own fixed PATH and still warns" "$(ctx)" "otherbox"
H2="$ROOT/home2"; mkdir -p "$H2/.config/code"
cp "$H/.config/code/config.json" "$H2/.config/code/config.json"
run "$H2" "$(payload "$REPO")"; silent "no functions file"
H3="$ROOT/home3"; mkdir -p "$H3/.config/zsh" "$H3/.config/code"
sed 's|/bin/hostname|/usr/bin/true|' "$FUNCS" > "$H3/.config/zsh/functions"
[ "$(grep -c '/usr/bin/true' "$H3/.config/zsh/functions")" -ge 1 ] || { echo "hostname substitution did not apply" >&2; exit 2; }
cp "$H/.config/code/config.json" "$H3/.config/code/config.json"
ln -s "$H/Code" "$H3/Code"
run "$H3" "$(payload "$H3/Code/Org/repo")"; silent "a computer name that cannot be read"

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
