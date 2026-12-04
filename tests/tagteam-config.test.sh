#!/usr/bin/env bash
# Checks the chezmoi-managed tagteam settings with tagteam itself. A copy of the source file
# is read through XDG_CONFIG_HOME; it must yield threshold 95, ceiling 98, strategy
# consume-first and keychain.file_fallback false, all from the file (source "global": a
# ceiling that is not above the threshold is ignored and reads "default"), and leave every other key at its default. `config list` does not show the login browsers, so the suite reads the
# table from the file: exactly nx and viu (the aliases of the machine checklist's
# tagteam-accounts row, never an email: this repository is public), each with its whole
# command; and `tagteam doctor` must use both entries, on copies whose programs exist
# everywhere and nowhere. The
# source path carries private_ on the directory and the file, so chezmoi deploys them
# 0700/0600 as `tagteam doctor` requires; a rename away from that fails the existence check.
#
#   ./tests/tagteam-config.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
CFG="$SRC/dot_config/private_tagteam/private_config.toml"
[ -f "$CFG" ] || { echo "missing file under test: $CFG" >&2; exit 2; }
command -v tagteam >/dev/null 2>&1 || { echo "tagteam is not installed (Brewfile)" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 2; }
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi is required" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/tagteam-config.XXXXXX")"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tagteam"
cp "$CFG" "$T/tagteam/config.toml"
chmod 700 "$T/tagteam"
chmod 600 "$T/tagteam/config.toml"
json=$(XDG_CONFIG_HOME="$T" tagteam config list --json 2>"$T/err") || { _fail "tagteam config list" "$json $(cat "$T/err")"; json='{}'; }
err=$(cat "$T/err")

if printf '%s' "$json" | jq -e '.keys[] | select(.key == "autoswitch.threshold") | .value == 95 and .source == "global"' >/dev/null; then
  _pass "autoswitch.threshold is 95, from the file"
else _fail "autoswitch.threshold" "$(printf '%s' "$json" | jq -c '.keys[]? | select(.key == "autoswitch.threshold")') stderr: $err"; fi

if printf '%s' "$json" | jq -e '.keys[] | select(.key == "autoswitch.ceiling") | .value == 98 and .source == "global"' >/dev/null; then
  _pass "autoswitch.ceiling is 98, from the file"
else _fail "autoswitch.ceiling" "$(printf '%s' "$json" | jq -c '.keys[]? | select(.key == "autoswitch.ceiling")') stderr: $err"; fi

if printf '%s' "$json" | jq -e '.keys[] | select(.key == "autoswitch.strategy") | .value == "consume-first" and .source == "global"' >/dev/null; then
  _pass "autoswitch.strategy is consume-first, from the file"
else _fail "autoswitch.strategy" "$(printf '%s' "$json" | jq -c '.keys[]? | select(.key == "autoswitch.strategy")') stderr: $err"; fi

if printf '%s' "$json" | jq -e '.keys[] | select(.key == "keychain.file_fallback") | .value == false and .source == "global"' >/dev/null; then
  _pass "keychain.file_fallback is false, from the file"
else _fail "keychain.file_fallback" "$(printf '%s' "$json" | jq -c '.keys[]? | select(.key == "keychain.file_fallback")') stderr: $err"; fi

others=$(printf '%s' "$json" | jq -c '[.keys[]? | select(.source != "default") | .key] | sort')
if [ "$others" = '["autoswitch.ceiling","autoswitch.strategy","autoswitch.threshold","keychain.file_fallback"]' ]; then
  _pass "no other key leaves its default"
else _fail "only the three autoswitch keys and keychain.file_fallback may be set" "$others stderr: $err"; fi

# The table as the file holds it, at the path tagteam reads: each alias and its whole command.
toml=$(command chezmoi --source "$SRC" execute-template '{{ include "dot_config/private_tagteam/private_config.toml" | fromToml | toJson }}' 2>"$T/toml-err")
browsers=$(printf '%s' "$toml" | jq -cS '.provider["claude-code"].login.browsers')
if [ "$browsers" = '{"nx":["/Applications/Zen.app/Contents/MacOS/zen"],"viu":["/Applications/Zen.app/Contents/MacOS/zen","--private-window"]}' ]; then
  _pass "nx logs in through a regular Zen window, viu through a private one, and no other account has a browser"
else _fail "login browsers: nx a regular Zen window, viu a private one" "$browsers stderr: $(cat "$T/toml-err")"; fi

# The table as parsed, with the program of every entry replaced, and an empty data directory.
# doctor reports a login.browser check for each entry it cannot use: none when the program
# exists on any machine, so every entry is a command; one per entry when it exists nowhere,
# so tagteam reads the table.
_browser_checks() {  # <name> <program> -> the number of login.browser checks, or doctor's failure
  mkdir -p "$T/$1/tagteam" "$T/$1/data"
  printf '%s' "$toml" | jq -r --arg program "$2" '"[provider.claude-code.login.browsers]",
    (.provider["claude-code"].login.browsers | to_entries[] | "\(.key | tojson) = \([$program] + .value[1:] | tojson)")' \
    > "$T/$1/tagteam/config.toml" 2>"$T/$1/err"
  chmod 700 "$T/$1/tagteam"
  chmod 600 "$T/$1/tagteam/config.toml"
  XDG_CONFIG_HOME="$T/$1" XDG_DATA_HOME="$T/$1/data" tagteam doctor --json 2>>"$T/$1/err" |
    jq -c '[.checks[] | select(.id == "login.browser")] | length' 2>>"$T/$1/err" || cat "$T/$1/err"
}
n=$(_browser_checks any /usr/bin/true)
if [ "$n" = 0 ]; then
  _pass "tagteam reads every login browser as a command"
else _fail "login.browser checks with a program that exists (want 0)" "$n $(cat "$T/any/err")"; fi
n=$(_browser_checks gone /nonexistent/browser)
if [ "$n" = 2 ]; then
  _pass "tagteam checks the program of both login browsers"
else _fail "login.browser checks with a program that does not exist (want 2)" "$n $(cat "$T/gone/err")"; fi

echo "tagteam-config: $pass passed, $fail failed"
exit "$fail"
