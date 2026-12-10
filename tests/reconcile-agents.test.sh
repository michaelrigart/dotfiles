#!/usr/bin/env bash
# Mocked test for reconcile-agents.sh: stubs claude/codex on PATH with crafted JSON and
# asserts the review-fix behaviour — exact field matching, explicit JSON-schema validation
# (empty stdout / {} / [{}] rejected), disabled/failed-install handling, and Codex source
# normalization + reconciliation. Run: ./tests/reconcile-agents.test.sh
# test-requires: unsandboxed  # writes temp dirs and an XDG config dir; sandboxed, mktemp is denied (exit 2)
set -u
RECON="$(cd "$(dirname "$0")/.." && pwd)/.scripts/reconcile-agents.sh"
[ -f "$RECON" ] || { echo "missing script under test: $RECON" >&2; exit 2; }
BIN=$(mktemp -d) && CFG=$(mktemp -d) || { echo "mktemp -d failed (this suite needs: unsandboxed)" >&2; exit 2; }
CALLS="$BIN/calls.log"; MCPCWD="$BIN/mcp-cwd.log"
CX_LIST_ARGS="$BIN/cx-list-args"
mkdir -p "$CFG/agents"
trap 'rm -rf "$BIN" "$CFG"' EXIT   # clean temp dirs even on interrupt
pass=0; fail=0; OUT=""; RC=0

# Both CLIs are stubbed on PATH. The claude stub serves `plugin list --json` and
# `plugin marketplace list --json` from MOCK_CL_PLUGINS / MOCK_CL_MKT (exit codes from
# MOCK_CL_PLUGINS_RC / MOCK_CL_MKT_RC) and appends every add/install call to $CALLS, so
# "no installs" is asserted on what was actually invoked, not just on log text.
cat > "$BIN/claude" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "plugin marketplace list --json") printf '%s' "$MOCK_CL_MKT"; exit "$MOCK_CL_MKT_RC" ;;
  "plugin list --json")             printf '%s' "$MOCK_CL_PLUGINS"; exit "$MOCK_CL_PLUGINS_RC" ;;
  "plugin install"*)                echo "$*" >> "$CALLS"; exit "$MOCK_CL_INSTALL_RC" ;;
  "plugin marketplace add"*)        echo "$*" >> "$CALLS"; exit 0 ;;
  "mcp "*)                          echo "$*" >> "$CALLS"; printf '%s\t%s\n' "$(pwd -P)" "$*" >> "$MCPCWD"; exit "${MOCK_CL_MCP_RC:-0}" ;;
  *) exit 0 ;;
esac
STUB
# The codex stub models Codex's remote plugin service: with MOCK_CX_REMOTE_HANG set, a
# `plugin list` that leaves the remote_plugin feature on waits that many seconds without
# answering, as the real one does unsandboxed; MOCK_CX_LIST_HANG makes every `plugin list`
# wait, for a stall the flag cannot prevent; MOCK_CX_LIST_FAIL_ONCE (a path) makes the first
# `plugin list` fail with a line on stderr, leaving that file, and every later one wait. It
# records each plugin list call's arguments in $CX_LIST_ARGS, which section I replays against
# the real codex, and one line per call in $CX_LIST_ARGS.calls.
cat > "$BIN/codex" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "plugin marketplace list --json") printf '%s' "$MOCK_CX_MKT" ;;
  "plugin list --json"*)
    printf '%s\n' "${*:3}" > "$CX_LIST_ARGS"; echo call >> "$CX_LIST_ARGS.calls"
    if [ -n "${MOCK_CX_LIST_FAIL_ONCE:-}" ]; then
      [ -e "$MOCK_CX_LIST_FAIL_ONCE" ] && exec sleep 30
      : > "$MOCK_CX_LIST_FAIL_ONCE"; echo "plugin service answered 503" >&2; exit 1
    fi
    [ -n "${MOCK_CX_LIST_HANG:-}" ] && { echo "plugin catalog: still connecting" >&2; exec sleep "$MOCK_CX_LIST_HANG"; }
    case " $* " in
      *" --disable remote_plugin "*|*" -c features.remote_plugin=false "*) ;;
      *) [ -n "${MOCK_CX_REMOTE_HANG:-}" ] && exec sleep "$MOCK_CX_REMOTE_HANG" ;;
    esac
    printf '%s' "$MOCK_CX_PLUGINS" ;;
  "plugin marketplace add"*)        echo "codex $*" >> "$CALLS"; exit 0 ;;
  "plugin add"*)                    echo "codex $*" >> "$CALLS"; exit 0 ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$BIN/claude" "$BIN/codex"

reset_mocks() {  # sane valid-empty defaults; scenarios override specific ones
  export MOCK_CL_MKT='[]' MOCK_CL_PLUGINS='[]' MOCK_CL_INSTALL_RC=0
  export MOCK_CL_MKT_RC=0 MOCK_CL_PLUGINS_RC=0
  export MOCK_CX_MKT='{"marketplaces":[]}' MOCK_CX_PLUGINS='{"installed":[]}'
  export MOCK_CL_MCP_RC=0 MOCK_CX_REMOTE_HANG='' MOCK_CX_LIST_HANG='' MOCK_CX_LIST_FAIL_ONCE=''
  rm -rf "$CFG/.claude.json" "$CFG/.local"   # HOME is $CFG: no MCP state leaks between scenarios
}
run() {  # run <manifest> (\n allowed) ; sets $OUT and $RC; resets the call log
  # RUN_TIMEOUT (seconds), when set, bounds the run; a run it stops exits 124.
  printf '%b\n' "$1" > "$CFG/agents/plugins.conf"
  : > "$CALLS"; : > "$MCPCWD"
  # shellcheck disable=SC2086  # RECON_ARGS is empty or one option; RUN_TIMEOUT empty or a number
  OUT=$(CALLS="$CALLS" MCPCWD="$MCPCWD" CX_LIST_ARGS="$CX_LIST_ARGS" PATH="$BIN:$PATH" HOME="$CFG" XDG_CONFIG_HOME="$CFG" ${RUN_TIMEOUT:+/usr/bin/timeout $RUN_TIMEOUT} /bin/bash "$RECON" ${RECON_ARGS:-} 2>&1); RC=$?
}
_pass() { echo "  PASS: $1"; pass=$((pass + 1)); }
_fail() { echo "  FAIL: $1"; printf '%s\n' "$OUT" | sed 's/^/    | /'; fail=$((fail + 1)); }
# Live assertions (section I) do not run the reconciler, so $OUT holds unrelated output
# from the last mocked scenario — dumping it there misdirects whoever is debugging.
_fail_live() { echo "  FAIL: $1"; fail=$((fail + 1)); }
has()   { case "$OUT" in *"$1"*) _pass "$2" ;; *) _fail "$2" ;; esac; }
hasnt() { case "$OUT" in *"$1"*) _fail "$2" ;; *) _pass "$2" ;; esac; }
# called/not_called look at the add/install calls the claude stub recorded
called()     { if grep -qF -- "$1" "$CALLS"; then _pass "$2"; else _fail "$2"; fi; }
not_called() { if grep -qF -- "$1" "$CALLS"; then _fail "$2"; else _pass "$2"; fi; }
# called_in <dir> <args> <label> — an mcp call with exactly these args ran in <dir>
called_in() { if grep -qxF -- "$1	$2" "$MCPCWD"; then _pass "$3"; else _fail "$3"; fi; }
rc_is() { if [ "$RC" -eq "$1" ]; then _pass "$2"; else _fail "$2"; fi; }

echo "A. substring collision — declared code-review, installed only xcode-review"
reset_mocks; export MOCK_CL_PLUGINS='[{"id":"xcode-review@m","scope":"user","enabled":true}]'
run "claude_plugin code-review@m"
has "install: code-review@m" "code-review treated as MISSING (would install), not falsely present"
has "drift"                  "xcode-review reported as drift"
called "plugin install code-review@m --scope user" "install reached the CLI"

echo "B. malformed JSON from plugin list"
reset_mocks; export MOCK_CL_PLUGINS='not json {{{'
run "claude_plugin foo@m"
has   "claude plugin list: unexpected JSON shape" "block skipped on malformed JSON"
hasnt "install: foo@m"                            "no spurious install attempted"
not_called "plugin install"                       "no install call reached the CLI"
rc_is 1                                           "exit status 1"

echo "C. schema drift — valid JSON, wrong top-level shape"
reset_mocks; export MOCK_CL_PLUGINS='{"unexpected":"shape"}'
run "claude_plugin foo@m"
has   "unexpected JSON shape" "block skipped on schema drift"
rc_is 1                       "exit status 1"

echo "D. disabled plugin left as-is, not reinstalled"
reset_mocks; export MOCK_CL_PLUGINS='[{"id":"foo@m","scope":"user","enabled":false}]'
run "claude_plugin foo@m"
has   "disabled (left as-is): foo@m" "disabled reported"
hasnt "install: foo@m"               "not reinstalled"
not_called "plugin install"          "no install call reached the CLI"

echo "E. failed install sets status=1"
reset_mocks; export MOCK_CL_INSTALL_RC=1
run "claude_plugin foo@m"
has   "failed to install claude plugin: foo@m" "failure surfaced"
rc_is 1                                        "exit status 1"
called "plugin install foo@m --scope user"     "install was attempted at user scope"

echo "F. schema gap — empty stdout / {} / [{}] rejected (jq exit status alone misses these)"
reject_case() {  # reject_case <name> <json>
  reset_mocks; export MOCK_CL_PLUGINS="$2"
  run "claude_plugin foo@m"
  has   "unexpected JSON shape" "$1: block skipped"
  hasnt "install: foo@m"        "$1: no spurious install"
  not_called "plugin install"   "$1: no install call reached the CLI"
  rc_is 1                       "$1: exit 1"
}
reject_case "empty-stdout"          ''
reject_case "empty-object"          '{}'
reject_case "array-of-empty-object" '[{}]'
reject_case "scope-null"            '[{"id":"foo@m","scope":null,"enabled":false}]'
reject_case "enabled-string"        '[{"id":"foo@m","scope":"user","enabled":"yes"}]'
reject_case "non-object-element"    '["foo@m"]'

echo "F0. more than one top-level JSON value is rejected (jq -e judges only the last)"
reset_mocks; export MOCK_CL_PLUGINS=$'{}\n[]'
run "claude_plugin foo@m"
has   "claude plugin list: unexpected JSON shape" "claude plugin list {} then []: shape warning"
not_called "plugin install"                       "claude plugin list {} then []: nothing installed"
rc_is 1                                           "claude plugin list {} then []: exit 1"
reset_mocks; export MOCK_CL_MKT=$'[]\n[]'
run "claude_marketplace owner/repo"
has   "claude marketplace list: unexpected JSON shape" "claude marketplace list [] then []: shape warning"
not_called "marketplace add"                           "claude marketplace list [] then []: nothing added"
rc_is 1                                                "claude marketplace list [] then []: exit 1"
reset_mocks; export MOCK_CX_PLUGINS=$'{}\n{"installed":[]}'
run "codex_plugin foo@bar"
has   "codex plugin list: unexpected JSON shape" "codex plugin list with two documents: shape warning"
not_called "codex plugin add"                    "codex plugin list with two documents: nothing added"
rc_is 1                                          "codex plugin list with two documents: exit 1"
reset_mocks; export MOCK_CX_MKT=$'{}\n{"marketplaces":[]}'
run "codex_marketplace owner/repo"
has   "codex marketplace list: unexpected JSON shape" "codex marketplace list with two documents: shape warning"
not_called "codex plugin marketplace add"             "codex marketplace list with two documents: nothing added"
rc_is 1                                               "codex marketplace list with two documents: exit 1"

echo "F1. marketplace .repo must be a string when present; null counts as absent"
reset_mocks; export MOCK_CL_MKT='[{"name":"m","source":"github","repo":42}]'
run "claude_marketplace owner/repo"
has   "claude marketplace list: unexpected JSON shape" "repo:42 rejected"
not_called "marketplace add"                           "repo:42: nothing added"
rc_is 1                                                "repo:42: exit 1"
reset_mocks; export MOCK_CL_MKT='[{"name":"m","source":"git","repo":null}]'
run "# nothing declared"
hasnt "unexpected JSON shape"        "repo:null tolerated"
not_called "marketplace add"         "repo:null with nothing declared: nothing added"
rc_is 0                              "repo:null: exit 0"
run "claude_marketplace owner/repo"
called "marketplace add owner/repo"  "repo:null counts as absent: a declared marketplace is still added"

echo "F2. a failing or garbage CLI response is never read as none installed"
reset_mocks; export MOCK_CL_PLUGINS='[]' MOCK_CL_PLUGINS_RC=1
run "claude_plugin foo@m"
has   "claude plugin list failed" "plugin list exit 1 surfaced (even with a valid-looking body)"
not_called "plugin install"       "plugin list exit 1: nothing installed"
rc_is 1                           "plugin list exit 1: exit status 1"
reset_mocks; export MOCK_CL_MKT='<html>oops</html>'
run "claude_marketplace owner/repo"
has   "claude marketplace list: unexpected JSON shape" "garbage marketplace list rejected"
not_called "marketplace add"                           "garbage marketplace list: nothing added"
rc_is 1                                                "garbage marketplace list: exit status 1"
reset_mocks; export MOCK_CL_MKT='[]' MOCK_CL_MKT_RC=1
run "claude_marketplace owner/repo"
has   "claude plugin marketplace list failed" "marketplace list exit 1 surfaced"
not_called "marketplace add"                  "marketplace list exit 1: nothing added"
rc_is 1                                       "marketplace list exit 1: exit status 1"
reset_mocks; export MOCK_CL_MKT='{"name":"x"}'
run "claude_marketplace owner/repo"
has   "claude marketplace list: unexpected JSON shape" "marketplace object (not array) rejected"
not_called "marketplace add"                           "marketplace object: nothing added"

echo "F3. marketplaces — present ones are not re-added, missing ones are, non-GitHub entries tolerated"
reset_mocks; export MOCK_CL_MKT='[{"name":"a","source":"github","repo":"owner/have"},{"name":"b","source":"git","url":"https://example.com/x.git"}]'
run "claude_marketplace owner/have\nclaude_marketplace owner/missing"
has   "marketplace present: owner/have"  "installed marketplace reported present"
not_called "marketplace add owner/have"  "present marketplace not re-added"
called "marketplace add owner/missing"   "missing marketplace added"
rc_is 0                                  "entry without .repo does not fail the run"

echo "F4. marketplaces are added before plugins are installed"
reset_mocks
run "claude_marketplace owner/repo\nclaude_plugin foo@mkt"
if [ "$(sed -n 1p "$CALLS")" = "plugin marketplace add owner/repo" ] && [ "$(sed -n 2p "$CALLS")" = "plugin install foo@mkt --scope user" ]; then
  _pass "marketplace add precedes plugin install"
else _fail "marketplace add precedes plugin install"; fi

echo "F5. present plugin is not reinstalled; missing one is"
reset_mocks; export MOCK_CL_PLUGINS='[{"id":"have@m","version":"1","scope":"user","enabled":true,"projectEnabled":false}]'
run "claude_plugin have@m\nclaude_plugin missing@m"
has   "plugin present: have@m"          "installed plugin reported present"
not_called "plugin install have@m"      "present plugin not reinstalled"
called "plugin install missing@m"       "missing plugin installed"
rc_is 0                                 "exit status 0"

echo "G. codex marketplace — normalized exact match on the git source"
reset_mocks; export MOCK_CX_MKT='{"marketplaces":[{"name":"agent-skills","marketplaceSource":{"source":"https://github.com/addyosmani/agent-skills.git"}}]}'
run "codex_marketplace addyosmani/agent-skills"
has "codex marketplace present: addyosmani/agent-skills" "exact git source matches (present, no add)"

echo "G2. codex marketplace — a fork must NOT satisfy the declaration"
reset_mocks; export MOCK_CX_MKT='{"marketplaces":[{"name":"fork","marketplaceSource":{"source":"https://github.com/addyosmani/agent-skills-fork.git"}}]}'
run "codex_marketplace addyosmani/agent-skills"
has "codex marketplace add: addyosmani/agent-skills" "fork does not match → add attempted"

echo "H. codex plugin present + schema-drift rejection"
reset_mocks; export MOCK_CX_PLUGINS='{"installed":[{"pluginId":"agent-skills@agent-skills","enabled":true,"marketplaceName":"agent-skills"}]}'
run "codex_plugin agent-skills@agent-skills"
has "codex plugin present: agent-skills@agent-skills" "codex plugin present"
reset_mocks; export MOCK_CX_PLUGINS='{"installed":[{}]}'
run "codex_plugin foo@bar"
has   "codex plugin list: unexpected JSON shape" "codex [{}]-in-installed rejected"
rc_is 1                                          "codex schema drift exit 1"

echo "H2. claude_mcp — registered in user scope, replaced on drift, content never printed"
L="$CFG/.local/bin/ha-mcp"
J='{"type":"stdio","command":"'"$L"'","args":[],"env":{}}'
mk_launcher() { mkdir -p "$CFG/.local/bin"; printf '#!/bin/sh\n' > "$L"; chmod +x "$L"; }

reset_mocks
run "claude_mcp ha-mcp"
called "mcp add-json ha-mcp $J --scope user" "no ~/.claude.json: server registered at user scope"
not_called "mcp remove"                      "no ~/.claude.json: nothing removed"
rc_is 0                                      "no ~/.claude.json: exit 0"

reset_mocks; printf '%s' '{"mcpServers":{"other":{"command":"x"}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp"
called "mcp add-json ha-mcp $J --scope user" "absent from mcpServers: registered"
not_called "other"                           "absent from mcpServers: other servers never touched"
rc_is 0                                      "absent from mcpServers: exit 0"

reset_mocks; printf '%s' '{"mcpServers":{"ha-mcp":'"$J"'}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp"
has "claude mcp present: ha-mcp"             "matching entry reported present"
not_called "mcp "                            "matching entry: no mcp call"
rc_is 0                                      "matching entry: exit 0"

reset_mocks
printf '%s' '{"mcpServers":{"ha-mcp":{"type":"stdio","command":"uvx","args":["ha-mcp"],"env":{"HOMEASSISTANT_TOKEN":"SECRET-TOKEN-123"}}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp"
has "claude mcp replace: ha-mcp"             "stale entry: replacement announced"
if [ "$(sed -n 1p "$CALLS")" = "mcp remove ha-mcp --scope user" ] \
   && [ "$(sed -n 2p "$CALLS")" = "mcp add-json ha-mcp $J --scope user" ] \
   && [ "$(wc -l < "$CALLS" | tr -d ' ')" = "2" ]; then
  _pass "stale entry: removed, then added"
else _fail "stale entry: removed, then added"; fi
hasnt "SECRET-TOKEN-123"                     "stale entry: token absent from output"
not_called "SECRET-TOKEN-123"                "stale entry: token absent from every CLI call"
rc_is 0                                      "stale entry: exit 0"

reset_mocks; export MOCK_CL_MCP_RC=1
printf '%s' '{"mcpServers":{"ha-mcp":{"type":"stdio","command":"uvx","args":["ha-mcp"],"env":{"HOMEASSISTANT_TOKEN":"SECRET-TOKEN-123"}}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp"
called "mcp remove ha-mcp --scope user"      "remove fails: removal attempted"
not_called "mcp add-json"                    "remove fails: no add after a failed remove"
hasnt "SECRET-TOKEN-123"                     "remove fails: token absent from output"
rc_is 1                                      "remove fails: exit 1"

reset_mocks; printf '%s' 'not json' > "$CFG/.claude.json"
run "claude_mcp ha-mcp"
not_called "mcp "                            "invalid ~/.claude.json: no mcp call"
has "$CFG/.claude.json"                      "invalid ~/.claude.json: warning names the file"
rc_is 1                                      "invalid ~/.claude.json: exit 1"

reset_mocks
run "claude_mcp ../x"
has "../x"                                   "bad name: warned"
has "skipped"                                "bad name: skipped"
not_called "mcp "                            "bad name: no mcp call"
rc_is 1                                      "bad name: exit 1"
run "claude_mcp .hidden"
not_called "mcp "                            "leading-dot name: no mcp call"
rc_is 1                                      "leading-dot name: exit 1"

LC_ALL=en_US.UTF-8 run "claude_mcp é"
has "invalid claude_mcp name"                "non-ASCII name (UTF-8 locale): warned"
not_called "mcp "                            "non-ASCII name: no mcp call"
rc_is 1                                      "non-ASCII name: exit 1"
run "claude_mcp -x"
has "invalid claude_mcp name"                "leading-dash name: warned"
not_called "mcp "                            "leading-dash name: no mcp call"
rc_is 1                                      "leading-dash name: exit 1"

reset_mocks; export MOCK_CL_MCP_RC=1
run "claude_mcp ha-mcp"
called "mcp add-json ha-mcp"                 "add fails, no ~/.claude.json: add attempted"
has "failed to add claude mcp"               "add fails: warned"
rc_is 1                                      "add fails: exit 1"

reset_mocks
run "claude_mcp ha-mcp"
has "launcher not found: $L"               "launcher missing: warned"
called "mcp add-json ha-mcp"                 "launcher missing: registration still called"
reset_mocks; mk_launcher
run "claude_mcp ha-mcp"
hasnt "launcher not found"                   "launcher present: no warning"
called "mcp add-json ha-mcp"                 "launcher present: registered"

reset_mocks
run "claude_mcp ha-mcp\nclaude_mcp ha-mcp"
has "duplicate: claude_mcp ha-mcp"           "duplicate declaration warned"
if [ "$(grep -c 'mcp add-json' "$CALLS")" = "1" ]; then _pass "duplicate declaration: registered once"
else _fail "duplicate declaration: registered once"; fi

echo "H3. claude_mcp with a directory — local scope there, user entry removed"
CFGP=$(cd "$CFG" && pwd -P)
TOK='{"type":"stdio","command":"uvx","args":["ha-mcp"],"env":{"HOMEASSISTANT_TOKEN":"SECRET-TOKEN-123"}}'
LOC() { jq -nc --arg d "$1" --argjson j "$J" '{projects:{($d):{mcpServers:{"ha-mcp":$j}}}}'; }
USR() { jq -nc --argjson t "$TOK" '{mcpServers:{"ha-mcp":$t}}'; }
two_calls() {  # two_calls <line1> <line2> <label> — the call log is exactly these two lines
  if [ "$(sed -n 1p "$CALLS")" = "$1" ] && [ "$(sed -n 2p "$CALLS")" = "$2" ] \
     && [ "$(wc -l < "$CALLS" | tr -d ' ')" = "2" ]; then _pass "$3"; else _fail "$3"; fi
}

reset_mocks
run "claude_mcp ha-mcp ~"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "scoped, no .claude.json: local add runs in the directory"
not_called "--scope user"                                "scoped, no .claude.json: nothing at user scope"
has "claude mcp add: ha-mcp (local: $CFGP)"              "scoped, no .claude.json: add announced"
rc_is 0                                                  "scoped, no .claude.json: exit 0"

reset_mocks; USR > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
two_calls "mcp add-json ha-mcp $J --scope local" "mcp remove ha-mcp --scope user" "scoped, user entry: local add, then user remove"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "scoped, user entry: add ran in the directory"
has "claude mcp remove: ha-mcp (user scope)"             "scoped, user entry: removal announced"
hasnt "SECRET-TOKEN-123"                                 "scoped, user entry: token absent from output"
not_called "SECRET-TOKEN-123"                            "scoped, user entry: token absent from every CLI call"
rc_is 0                                                  "scoped, user entry: exit 0"

reset_mocks; jq -nc --arg d "$CFGP" '{projects:{($d):{allowedTools:[]}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "project without mcpServers: local add called"
rc_is 0                                                  "project without mcpServers: exit 0"

reset_mocks; LOC "$CFGP" > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
has "claude mcp present: ha-mcp (local: $CFGP)"          "local entry matches: reported present"
not_called "mcp "                                        "local entry matches, no user entry: no mcp call"
rc_is 0                                                  "local entry matches, no user entry: exit 0"

reset_mocks; jq -c --argjson t "$TOK" '. + {mcpServers:{"ha-mcp":$t}}' <<< "$(LOC "$CFGP")" > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
if [ "$(cat "$CALLS")" = "mcp remove ha-mcp --scope user" ]; then _pass "local matches, user entry: the only call removes the user entry"
else _fail "local matches, user entry: the only call removes the user entry"; fi
rc_is 0                                                  "local matches, user entry: exit 0"

reset_mocks; export MOCK_CL_MCP_RC=1
jq -c --argjson t "$TOK" '. + {mcpServers:{"ha-mcp":$t}}' <<< "$(LOC "$CFGP")" > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
if [ "$(cat "$CALLS")" = "mcp remove ha-mcp --scope user" ]; then _pass "user remove fails: it was the only call"
else _fail "user remove fails: it was the only call"; fi
has "failed to remove claude mcp: ha-mcp"                "user remove fails: warned"
hasnt "SECRET-TOKEN-123"                                 "user remove fails: token absent from output"
not_called "SECRET-TOKEN-123"                            "user remove fails: token absent from every CLI call"
rc_is 1                                                  "user remove fails: exit 1"

reset_mocks; export MOCK_CL_MCP_RC=1; USR > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "local add fails: add attempted in the directory"
not_called "mcp remove ha-mcp --scope user"              "local add fails: user entry kept"
has "failed to add claude mcp: ha-mcp"                   "local add fails: warned"
hasnt "SECRET-TOKEN-123"                                 "local add fails: token absent from output"
not_called "SECRET-TOKEN-123"                            "local add fails: token absent from every CLI call"
rc_is 1                                                  "local add fails: exit 1"

reset_mocks
jq -nc --arg d "$CFGP" '{projects:{($d):{mcpServers:{"ha-mcp":{type:"stdio",command:"uvx",args:[],env:{}}}}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
two_calls "mcp remove ha-mcp --scope local" "mcp add-json ha-mcp $J --scope local" "local differs: removed, then added"
called_in "$CFGP" "mcp remove ha-mcp --scope local"      "local differs: remove ran in the directory"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "local differs: add ran in the directory"
has "claude mcp replace: ha-mcp (local: $CFGP)"          "local differs: replacement announced"
rc_is 0                                                  "local differs: exit 0"

reset_mocks; USR > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~/nope"
has "claude mcp: directory not found for ha-mcp: $CFG/nope" "missing directory: warned"
not_called "mcp "                                        "missing directory: nothing changed, user entry included"
rc_is 1                                                  "missing directory: exit 1"

reset_mocks
run "claude_mcp ha-mcp sub"
has "claude_mcp directory must be"                       "relative directory: manifest error"
not_called "mcp "                                        "relative directory: no mcp call"
rc_is 1                                                  "relative directory: exit 1"
run "claude_mcp ha-mcp ~other"
has "claude_mcp directory must be"                       "~user directory: manifest error"
not_called "mcp "                                        "~user directory: no mcp call"
rc_is 1                                                  "~user directory: exit 1"
run "claude_plugin foo@m extra"
has "expected 2 fields, got 3"                           "three fields on another kind: manifest error"
not_called "mcp "                                        "three fields on another kind: no mcp call"
rc_is 1                                                  "three fields on another kind: exit 1"
run "claude_mcp ha-mcp ~ extra"
has "expected 2 or 3 fields, got 4"                      "four fields on claude_mcp: manifest error"
not_called "mcp "                                        "four fields on claude_mcp: no mcp call"
rc_is 1                                                  "four fields on claude_mcp: exit 1"

reset_mocks; mkdir -p "$CFG/sub"
run "claude_mcp ha-mcp ~/sub"
called_in "$CFGP/sub" "mcp add-json ha-mcp $J --scope local" "home-relative path: add runs in the subdirectory"
rc_is 0                                                  "home-relative path: exit 0"
run "claude_mcp ha-mcp $CFG/sub"
called_in "$CFGP/sub" "mcp add-json ha-mcp $J --scope local" "absolute path: add runs in the directory"
rc_is 0                                                  "absolute path: exit 0"
run "claude_mcp ha-mcp ~ # home"
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "inline comment after the directory: add runs in ~"
rc_is 0                                                  "inline comment after the directory: exit 0"

reset_mocks; mkdir -p "$CFG/sub"; ln -s "$CFG/sub" "$CFG/link"; LOC "$CFGP/sub" > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~/link"
has "claude mcp present: ha-mcp (local: $CFGP/sub)"      "symlinked directory: resolved to the physical path"
not_called "mcp "                                        "symlinked directory: no mcp call"

reset_mocks; jq -c --argjson j "$J" '.projects["/elsewhere"].mcpServers["ha-mcp"] = $j' <<< "$(LOC "$CFGP")" > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
has "claude mcp: ha-mcp is also registered for /elsewhere (local scope) — left as-is" "stale local elsewhere: warned"
not_called "mcp "                                        "stale local elsewhere: no mcp call"
rc_is 0                                                  "stale local elsewhere: exit 0"

reset_mocks; export MOCK_CL_MCP_RC=1
jq -nc --argjson j "$J" '{projects:{"/elsewhere":{mcpServers:{"ha-mcp":$j}}}}' > "$CFG/.claude.json"
run "claude_mcp ha-mcp ~"
has "claude mcp: ha-mcp is also registered for /elsewhere (local scope) — left as-is" "stale local elsewhere, local add fails: still warned"
has "failed to add claude mcp: ha-mcp"                   "stale local elsewhere, local add fails: add failure warned"
rc_is 1                                                  "stale local elsewhere, local add fails: exit 1"

reset_mocks; USR > "$CFG/.claude.json"; git init -q "$CFG/repo"
run "claude_mcp ha-mcp ~/repo"
has "claude mcp: $CFGP/repo for ha-mcp is inside a git repository (Claude Code keys local scope by the repository root) — skipped" "directory in a git repository: warned"
not_called "mcp "                                        "directory in a git repository: nothing changed, user entry included"
hasnt "SECRET-TOKEN-123"                                 "directory in a git repository: token absent from output"
rc_is 1                                                  "directory in a git repository: exit 1"

reset_mocks
run "claude_mcp ha-mcp ~\nclaude_mcp ha-mcp ~/other"
has "manifest line 2: claude_mcp ha-mcp declared for '~/other' conflicts with an earlier declaration — skipped" "conflicting directories: conflict warned"
hasnt "duplicate: claude_mcp"                            "conflicting directories: not reported as a plain duplicate"
if [ "$(grep -c 'mcp add-json' "$CALLS")" = "1" ]; then _pass "conflicting directories: registered once"
else _fail "conflicting directories: registered once"; fi
called_in "$CFGP" "mcp add-json ha-mcp $J --scope local" "conflicting directories: the first declaration wins"
rc_is 1                                                  "conflicting directories: exit 1"
run "claude_mcp ha-mcp\nclaude_mcp ha-mcp ~"
has "manifest line 2: claude_mcp ha-mcp declared for '~' conflicts with an earlier declaration — skipped" "user scope then scoped: conflict warned"
called "mcp add-json ha-mcp $J --scope user"             "user scope then scoped: the first declaration wins"
rc_is 1                                                  "user scope then scoped: exit 1"
run "claude_mcp ha-mcp ~\nclaude_mcp ha-mcp"
has "manifest line 2: claude_mcp ha-mcp declared for '(user scope)' conflicts with an earlier declaration — skipped" "scoped then user scope: conflict warned"
rc_is 1                                                  "scoped then user scope: exit 1"
run "claude_mcp ha-mcp ~\nclaude_mcp ha-mcp ~"
has "duplicate: claude_mcp ha-mcp"                       "identical scoped pair: duplicate warned"
hasnt "conflicts with an earlier declaration"            "identical scoped pair: no conflict"
if [ "$(grep -c 'mcp add-json' "$CALLS")" = "1" ]; then _pass "identical scoped pair: registered once"
else _fail "identical scoped pair: registered once"; fi
rc_is 0                                                  "identical scoped pair: exit 0"

echo "I. LIVE contract — the real CLI surface"
# Everything above this line is mocked, so it agrees with itself no matter what Claude Code
# actually does. That is how `claude plugin list --json` stayed green in this suite long
# after the subcommand was removed, while the reconciler silently reconciled nothing.
# These assertions call the real `claude` (read-only list/help commands), so a CLI or
# schema change goes RED here. Absent tooling SKIPS loudly rather than passing.
_skip() { echo "  SKIP: $1"; }
if command -v claude >/dev/null 2>&1; then
  if live=$(claude plugin list --json 2>/dev/null) \
     && printf '%s' "$live" | jq -e 'type == "array" and all(.[]; has("id") and has("scope") and has("enabled"))' >/dev/null 2>&1; then
    _pass "claude plugin list --json is an array of {id, scope, enabled} (the reconciler's schema)"
  else _fail_live "claude plugin list --json failed or changed shape"; fi
  if live=$(claude plugin marketplace list --json 2>/dev/null) \
     && printf '%s' "$live" | jq -e 'type == "array" and all(.[]; type == "object" and has("name"))' >/dev/null 2>&1; then
    _pass "claude plugin marketplace list --json is an array of named objects (the reconciler's schema)"
  else _fail_live "claude plugin marketplace list --json failed or changed shape"; fi
  cl_help=$(claude plugin --help 2>&1)
  case "$cl_help" in
    *install*) _pass "claude plugin install still exists (used to add missing plugins)" ;;
    *)         _fail_live "claude plugin install is gone — reconciler cannot install" ;;
  esac
  case "$cl_help" in
    *marketplace*) _pass "claude plugin marketplace still exists" ;;
    *)             _fail_live "claude plugin marketplace is gone" ;;
  esac
  case "$(claude plugin marketplace --help 2>&1)" in
    *add*) _pass "claude plugin marketplace add still exists (used to add marketplaces)" ;;
    *)     _fail_live "claude plugin marketplace add is gone — reconciler cannot add marketplaces" ;;
  esac
else
  _skip "claude not on PATH — live CLI surface unverified"
fi
# The reconciler's own plugin list call, as the stub recorded it, against the real codex: it
# must answer at once (unsandboxed, Codex 0.169.0 and 0.172.0 held the remote catalog request
# open for over 90 s) with the schema the reconciler reads; an unknown feature name fails here.
if command -v codex >/dev/null 2>&1 && [ -s "$CX_LIST_ARGS" ]; then
  read -r -a cx_args < "$CX_LIST_ARGS"
  if live=$(/usr/bin/timeout -k 5 20 codex plugin list "${cx_args[@]}" 2>/dev/null </dev/null) \
     && printf '%s' "$live" | jq -e 'type == "object" and (.installed | type == "array") and all(.installed[]; has("pluginId") and has("enabled") and has("marketplaceName"))' >/dev/null 2>&1; then
    _pass "codex plugin list ${cx_args[*]} answers within 20 s with the reconciler's schema"
  else _fail_live "codex plugin list ${cx_args[*]} failed, changed shape or ran past 20 s"; fi
else
  _skip "codex not on PATH or no plugin list call recorded — live codex call unverified"
fi

echo "J. fresh machine — an empty [] from both queries means nothing installed"
reset_mocks
run "claude_marketplace owner/repo\nclaude_plugin foo@mkt"
has   "marketplace add: owner/repo" "a declared marketplace is added on a fresh machine"
has   "install: foo@mkt"            "a declared plugin is installed on a fresh machine"
called "plugin marketplace add owner/repo"   "marketplace add reached the CLI"
called "plugin install foo@mkt --scope user" "plugin install reached the CLI"
rc_is 0                             "a fresh machine reconciles cleanly"

echo "K. --check reports what reconcile would change and changes nothing"
reset_mocks
printf '%s' '{"mcpServers":{"stale":{"type":"stdio","command":"uvx","args":["x"],"env":{}}}}' > "$CFG/.claude.json"
RECON_ARGS=--check run "claude_marketplace owner/repo\nclaude_plugin foo@m\nclaude_mcp absent-mcp\nclaude_mcp stale\ncodex_marketplace owner/cx\ncodex_plugin bar@cx"
has "missing: claude marketplace owner/repo"  "--check: missing claude marketplace reported"
has "missing: claude plugin foo@m"            "--check: missing claude plugin reported"
has "missing: claude mcp absent-mcp"          "--check: missing claude mcp server reported"
has "differs: claude mcp stale"               "--check: differing claude mcp entry reported"
has "missing: codex marketplace owner/cx"     "--check: missing codex marketplace reported"
has "missing: codex plugin bar@cx"            "--check: missing codex plugin reported"
rc_is 1                                       "--check with items missing: exit 1"
if [ ! -s "$CALLS" ]; then _pass "--check with items missing: no state-changing call"; else _fail "--check with items missing: no state-changing call"; fi
hasnt "claude plugin install: foo@m"          "--check: no action announced as if taken"
hasnt "claude mcp add: absent-mcp"            "--check: no mcp action announced as if taken"
has "check: 6 item(s) missing or different"   "--check: summary counts the items"
hasnt "see warnings above"                    "--check: summary does not blame warnings"

reset_mocks
USR > "$CFG/.claude.json"
RECON_ARGS=--check run "claude_mcp ha-mcp ~"
has "missing: claude mcp ha-mcp (local: $CFGP)"   "--check scoped: missing local entry reported"
has "differs: claude mcp ha-mcp (user-scope entry beside the local one)" "--check scoped: user-scope entry reported"
rc_is 1                                           "--check scoped: exit 1"
if [ ! -s "$CALLS" ] && [ ! -s "$MCPCWD" ]; then _pass "--check scoped: no mcp call in any directory"; else _fail "--check scoped: no mcp call in any directory"; fi

reset_mocks
jq -c --argjson t "$TOK" '. + {mcpServers:{"ha-mcp":$t}}' <<< "$(jq -nc --arg d "$CFGP" '{projects:{($d):{mcpServers:{"ha-mcp":{type:"stdio",command:"uvx",args:[],env:{}}}}}}')" > "$CFG/.claude.json"
RECON_ARGS=--check run "claude_mcp ha-mcp ~"
has "differs: claude mcp ha-mcp (local: $CFGP)"   "--check scoped: differing local entry reported"
has "differs: claude mcp ha-mcp (user-scope entry beside the local one)" "--check scoped: user-scope entry reported beside a differing local one"
hasnt "missing: claude mcp ha-mcp"                "--check scoped: a differing local entry is not also missing"
rc_is 1                                           "--check scoped, differing: exit 1"
if [ ! -s "$CALLS" ] && [ ! -s "$MCPCWD" ]; then _pass "--check scoped, differing: no mcp call in any directory"; else _fail "--check scoped, differing: no mcp call in any directory"; fi

reset_mocks; export MOCK_CL_MKT='[{"name":"a","source":"github","repo":"owner/repo"}]'
export MOCK_CL_PLUGINS='[{"id":"foo@m","scope":"user","enabled":true}]'
export MOCK_CX_MKT='{"marketplaces":[{"name":"a","marketplaceSource":{"source":"https://github.com/owner/cx.git"}}]}'
export MOCK_CX_PLUGINS='{"installed":[{"pluginId":"bar@cx","enabled":true,"marketplaceName":"cx"}]}'
printf '%s' '{"mcpServers":{"ha-mcp":'"$J"'}}' > "$CFG/.claude.json"
# Codex's remote plugin catalog never answers here (as on fenrir, unsandboxed): the verify and
# provisioning must still finish, from the installed list alone.
export MOCK_CX_REMOTE_HANG=30
RUN_TIMEOUT=10 RECON_ARGS=--check run "claude_marketplace owner/repo\nclaude_plugin foo@m\nclaude_mcp ha-mcp\ncodex_marketplace owner/cx\ncodex_plugin bar@cx"
if printf '%s\n' "$OUT" | grep -q '^\(missing\|differs\):'; then _fail "--check with everything present: no missing/differs line"; else _pass "--check with everything present: no missing/differs line"; fi
rc_is 0                                       "--check with everything present: exit 0, without waiting on the remote catalog"
RUN_TIMEOUT=10 run "codex_marketplace owner/cx\ncodex_plugin bar@cx"
has "codex plugin present: bar@cx"            "reconcile: the installed codex plugin is found without waiting on the remote catalog"
rc_is 0                                       "reconcile with everything present: exit 0"

reset_mocks; export MOCK_CX_LIST_HANG=30
RECONCILE_CODEX_TIMEOUT=2 RUN_TIMEOUT=10 run "codex_plugin bar@cx"
has "codex plugin list: no answer within 2 s" "a codex plugin list that never answers is cut off and named"
has "no answer within 2 s (exit 124): plugin catalog: still connecting" "...with its exit and its own stderr"
not_called "codex plugin add"                 "a codex plugin list that never answers is not read as none installed"
rc_is 1                                       "a codex plugin list that never answers: exit 1"

# A failed query says why from its own run: a second run would take a second time window, and
# its timeout would be lost.
reset_mocks; export MOCK_CX_LIST_FAIL_ONCE="$BIN/cx-list-failed"; rm -f "$MOCK_CX_LIST_FAIL_ONCE" "$CX_LIST_ARGS.calls"
RECONCILE_CODEX_TIMEOUT=2 RUN_TIMEOUT=10 run "codex_plugin bar@cx"
has "codex plugin list failed (exit 1): plugin service answered 503" "a failed codex plugin list is named with its exit and its own stderr"
if [ "$(wc -l < "$CX_LIST_ARGS.calls")" -eq 1 ]; then _pass "...from its one run"; else _fail "...from its one run"; fi
not_called "codex plugin add"                 "a failed codex plugin list is not read as none installed"
rc_is 1                                       "a failed codex plugin list: exit 1"

reset_mocks; export MOCK_CL_PLUGINS='[]' MOCK_CL_PLUGINS_RC=1
RECON_ARGS=--check run "claude_plugin foo@m\ncodex_plugin bar@cx"
has "claude plugin list failed"               "--check: a failed query is surfaced"
has "missing: codex plugin bar@cx"            "--check: a failed query does not hide a pending item"
has "check: 1 item(s) missing or different; some queries failed (see warnings above)" "--check: summary names both the pending item and the failed query"
rc_is 1                                       "--check: a failed query still exits 1"

reset_mocks
RECON_ARGS=--bogus run "claude_plugin foo@m"
rc_is 2                                       "unknown option: exit 2"
not_called "plugin"                           "unknown option: nothing ran"
RECON_ARGS=
RECONCILE_CODEX_TIMEOUT=0 run "claude_plugin foo@m"
rc_is 2                                       "a time bound that is not a positive integer: exit 2"
not_called "plugin"                           "a time bound that is not a positive integer: nothing ran"

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
