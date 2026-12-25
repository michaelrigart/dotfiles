#!/usr/bin/env bash
# Feeds fixtures through dot_codex/modify_private_config.toml and asserts the emitted
# config. Unlike the Claude settings script this one is a chezmoi *template*, not a
# plain filter, so it is exercised with `chezmoi execute-template` and the fixture piped
# in as stdin. That runs hermetically, with the suite's own config, state and source and
# never the live ones: the live chezmoi.toml, persistent state and shared main checkout
# change under the suite (`chezmoi init`, branch switches), and the template reads only
# .chezmoi.homeDir and .chezmoi.stdin, so it needs none of them.
#
# The split this pins: Codex writes this file at runtime (model, effort, plugins,
# marketplaces, project trust), so anything the template does NOT enforce must survive
# untouched, and anything it DOES enforce must win over whatever is on disk.
#
# Run: ./tests/codex-config.test.sh   (sandboxed is fine)

set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TPL="$SRC/dot_codex/modify_private_config.toml"
[ -f "$TPL" ] || { echo "missing template: $TPL" >&2; exit 2; }
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi not on PATH" >&2; exit 2; }

T="$(mktemp -d "${TMPDIR:-/tmp}/codex-config.XXXXXX")"
trap 'rm -rf "$T"' EXIT
CFG="$T/chezmoi.toml"
STATE="$T/chezmoistate.boltdb"
printf '[template]\n  options = ["missingkey=error"]\n' > "$CFG"

pass=0; fail=0; OUT=""

_pass() { echo "  PASS: $1"; pass=$((pass + 1)); }
_fail() { echo "  FAIL: $1"; printf '    | got: %s\n' "$2"; fail=$((fail + 1)); }

# --with-stdin is what populates .chezmoi.stdin, the live file the modify_ template parses.
emit() {
  OUT=$(printf '%s' "$1" | chezmoi --config "$CFG" --config-format toml \
    --persistent-state "$STATE" --source "$SRC" --destination "$HOME" \
    execute-template --with-stdin --file "$TPL" 2>&1)
}

# has <regex> <label> — the emitted TOML must contain it
has() {
  if printf '%s' "$OUT" | grep -Eq "$1"; then _pass "$2"
  else _fail "$2" "$(printf '%s' "$OUT" | head -c 200)"; fi
}
hasnt() {
  if printf '%s' "$OUT" | grep -Eq "$1"; then _fail "$2" "$(printf '%s' "$OUT" | grep -E "$1" | head -2)"
  else _pass "$2"; fi
}

# tq <python expr over d> <expected repr> <label> — query the emitted TOML
tq() {
  local got
  got=$(printf '%s' "$OUT" | python3 -c 'import sys,tomllib; d=tomllib.loads(sys.stdin.read()); print(repr(eval(sys.argv[1])))' "$1" 2>&1)
  if [ "$got" = "$2" ]; then _pass "$3"; else _fail "$3" "$got"; fi
}

echo "A. enforced feature flags win over whatever is on disk"
# memories was added by Codex itself; it must be pinned by us, not left to the tool.
emit '[features]
js_repl = true
memories = false
prevent_idle_sleep = false
'
hasnt '^\s*js_repl'                 "js_repl deleted even when the live file sets it"
has '^\s*memories = true'           "memories forced on even when the live file says false"
tq "d['memories']['version']" "'v1'" "the Codex memory pipeline is pinned to v1 (spec 2026-11-15-hercules-agent-machine)"
has '^\s*prevent_idle_sleep = true' "prevent_idle_sleep forced on"
emit '[features]
hooks = true
'
tq "'hooks' in d['features']" 'False' "features.hooks is removed even when the live file sets it"

echo "A2. the shared app-server daemon stays off"
# A daemon spawned by a Codex TUI keeps the environment of the terminal it happened to
# start in; launchd starts the shared one. See the template comment.
emit '[features]
daemon_auto_start = true
'
has '^\s*daemon_auto_start = false' "daemon_auto_start forced off even when the live file says true"
emit ''
has '^\s*daemon_auto_start = false' "daemon_auto_start emitted even when absent from the input"

top_level_update_off() {
  if printf '%s' "$OUT" | awk '/^\[/{exit} /^check_for_update_on_startup = false$/{f=1} END{exit !f}'; then _pass "$1"
  else _fail "$1" "$(printf '%s' "$OUT" | head -c 200)"; fi
}

echo "A2b. the in-TUI update prompt stays off (spec 2026-10-01 §4.1)"
emit 'check_for_update_on_startup = true
'
has '^\s*check_for_update_on_startup = false' "the update prompt is forced off over a live 'true'"
top_level_update_off "and it is a top-level key, not nested under a table"
emit ''
has '^\s*check_for_update_on_startup = false' "and pinned off on an empty live file"
top_level_update_off "and it is top-level on an empty live file too"

echo "A3. every TUI puts its thread id first in its title"
# xreview and the app's resume mod join a pane to its thread through the title. Codex
# truncates long titles, so thread-id must be FIRST or it is the part that gets cut.
emit 'tui.terminal_title = ["current-dir"]'
has '^\s*terminal_title = \["thread-id", "thread-title", "current-dir"\]' "terminal_title pinned with thread-id first"

echo "C. the reviewer's model and effort are enforced; tier and plan-mode effort are seeded"
# The Codex panes are reviewers: a /model or /effort change must not survive an apply.
# Fast-mode and plan-mode effort changes still persist.
emit 'model = "gpt-5.9-custom"
model_reasoning_effort = "xhigh"
service_tier = "flex"
plan_mode_reasoning_effort = "low"
'
tq 'd["model"]' "'gpt-6.3-astra'"              "model forced over a runtime value"
tq 'd["model_reasoning_effort"]' "'medium'"    "effort forced over a runtime value"
tq 'd["service_tier"]' "'flex'"                "runtime service_tier kept"
tq 'd["plan_mode_reasoning_effort"]' "'low'"   "runtime plan-mode effort kept"

emit ''
tq 'd["model"]' "'gpt-6.3-astra'"              "model set when absent"
tq 'd["model_reasoning_effort"]' "'medium'"    "effort set when absent"
tq 'd["service_tier"]' "'default'"             "service_tier seeded when absent"
tq 'd["plan_mode_reasoning_effort"]' "'high'"  "plan-mode effort seeded when absent"

echo "D. Codex-written state survives untouched"
# These are written by the tool at runtime and must never be reverted by an apply:
# plugin enablement, marketplace revisions, per-project trust, and the hook trust
# hashes that gate third-party session_start hooks.
emit '[plugins."agent-skills@agent-skills"]
enabled = true

[marketplaces.agent-skills]
source = "https://github.com/addyosmani/agent-skills.git"
source_type = "git"

[projects."/Users/michael/Code/Netronix/curato"]
trust_level = "trusted"

[hooks.state."agent-skills@agent-skills:hooks/hooks.json:session_start:0:0"]
trusted_hash = "sha256:deadbeef"
'
has 'agent-skills@agent-skills'      "plugin enablement carried through"
has 'addyosmani/agent-skills'        "marketplace source carried through"
has 'trust_level = "trusted"'        "per-project trust carried through"
has 'sha256:deadbeef'                "hook trusted_hash carried through"

echo "E. enforced UI settings"
emit $'tui.theme = "gruvbox"\ntui.resume_cwd = "session"\n'
has 'theme = "tokyo-night"'          "theme forced to tokyo-night"
has 'open_transcript = "ctrl-t"'     "transcript keybinding enforced"
has 'interrupt_turn = "f12"'         "interrupt keybinding enforced"
has 'notification_condition = "unfocused"' "notification condition enforced"
tq 'd["tui"]["resume_cwd"]' "'current'" "resume_cwd forced to current over a live 'session'"
emit ''
tq 'd["tui"]["resume_cwd"]' "'current'" "resume_cwd set on an empty live file"

echo "F. notify path is derived from \$HOME, never hardcoded"
emit ''
has "$HOME/.codex/computer-use"      "notify hook points at this machine's home"
hasnt '/Users/[a-z]+/\.codex/computer-use.*/Users/' "no doubled or foreign home path"

echo "K. REPL MCP servers stay off (spec 2026-10-24 §1)"
repl=$'[mcp_servers.node_repl]\ncommand = "/x/node_repl"\nenabled = true\nenv_vars = ["A"]\n[mcp_servers.node_repl.env]\nFOO = "bar"\n'
emit "$repl"
tq 'd["mcp_servers"]["node_repl"]["enabled"]' 'False' "K.1 node_repl is disabled"
tq 'd["mcp_servers"]["node_repl"]["command"]' "'/x/node_repl'" "K.1 node_repl command is kept"
tq 'd["mcp_servers"]["node_repl"]["env_vars"]' "['A']" "K.1 node_repl env_vars are kept"
tq 'd["mcp_servers"]["node_repl"]["env"]["FOO"]' "'bar'" "K.1 node_repl env is kept"
first="$OUT"
emit ''
tq "'mcp_servers' in d" 'False' "K.2 no node_repl table is created from nothing"
emit $'[mcp_servers.cua_repl]\ncommand = "x"\n[mcp_servers.other]\ncommand = "y"\n'
tq "'node_repl' in d[\"mcp_servers\"]" 'False' "K.2 no node_repl table beside other servers"
tq 'd["mcp_servers"]["cua_repl"]["command"]' "'x'" "K.2 the app's other servers are untouched"
tq "'other' in d[\"mcp_servers\"]" 'False' "K.2 a server that is not the app's is removed"
# A table without a command is already invalid to Codex and no `enabled` value fixes it.
emit $'[mcp_servers.node_repl]\n'
tq 'd["mcp_servers"]["node_repl"]' '{}' "K.2 a bare node_repl header is left alone"
emit ''
tq 'd["plugins"]["unified-computer-use@openai-bundled"]["enabled"]' 'False' "K.3 unified-computer-use is disabled from nothing"
emit $'[plugins."unified-computer-use@openai-bundled"]\nenabled = true\n[plugins."documents@openai-primary-runtime"]\nenabled = true\n'
tq 'd["plugins"]["unified-computer-use@openai-bundled"]["enabled"]' 'False' "K.3 unified-computer-use is disabled over true"
tq 'd["plugins"]["documents@openai-primary-runtime"]["enabled"]' 'True' "K.3 other plugins are untouched"
emit "$first"
if [ "$first" = "$OUT" ]; then _pass "K.4 re-rendering is idempotent"; else _fail "K.4 re-rendering is idempotent" "$(diff <(printf '%s' "$first") <(printf '%s' "$OUT") | head -5)"; fi

echo "L. the reviewer has no outward tools (spec 2026-11-01 §5)"
emit $'web_search = "live"\n[plugins."browser@openai-bundled"]\nenabled = true\nextra = "kept"\n[plugins."computer-use@openai-bundled"]\nenabled = true\n'
tq 'd["web_search"]' "'disabled'" "L.1 web_search is disabled over live"
tq 'd["plugins"]["browser@openai-bundled"]["enabled"]' 'False' "L.1 browser is disabled over true"
tq 'd["plugins"]["computer-use@openai-bundled"]["enabled"]' 'False' "L.1 computer-use is disabled over true"
tq 'd["plugins"]["browser@openai-bundled"]["extra"]' "'kept'" "L.1 the browser table keeps its other keys"
emit ''
tq 'd["web_search"]' "'disabled'" "L.2 web_search is disabled from nothing"
tq 'd["plugins"]["browser@openai-bundled"]["enabled"]' 'False' "L.2 browser is disabled from nothing"
tq 'd["plugins"]["computer-use@openai-bundled"]["enabled"]' 'False' "L.2 computer-use is disabled from nothing"

echo "M. an import of the Claude Code setup is undone (spec 2026-12-25-codex-claude-import)"
# Shaped like what the desktop app's import leaves behind; every value is invented.
emit 'sandbox_mode = "workspace-write"

[desktop]
external-agent-import-sync-enabled = true
external-agent-import-sync-item-types = "all"
conversationDetailMode = "STEPS_PROSE"

[marketplaces.openai-bundled]
source_type = "local"
[marketplaces.openai-primary-runtime]
source_type = "local"
[marketplaces.agent-skills]
source_type = "git"
[marketplaces.claude-plugins-official]
source_type = "git"
[marketplaces.otherplace]
source_type = "git"

[plugins."visualize@openai-bundled"]
enabled = true
[plugins."pdf@openai-primary-runtime"]
enabled = true
[plugins."agent-skills@agent-skills"]
enabled = true
[plugins."superpowers@claude-plugins-official"]
enabled = true
[plugins."x.y@otherplace"]
enabled = true
[plugins."a@agent-skills@otherplace"]
enabled = true

[hooks.state."agent-skills@agent-skills:hooks/hooks.json:session_start:0:0"]
trusted_hash = "sha256:aa"
[hooks.state."/home/u/.codex/hooks.json:stop:0:0"]
trusted_hash = "sha256:bb"
[hooks.state."x.y@otherplace:hooks/hooks.json:stop:0:0"]
trusted_hash = "sha256:cc"
[hooks.state."x@agent-skills"]
trusted_hash = "sha256:dd"
[hooks.state."@agent-skills:hooks/hooks.json:stop:0:0"]
trusted_hash = "sha256:ee"

[mcp_servers.node_repl]
command = "/x/node_repl"
[mcp_servers.cua_repl]
command = "/x/app"
[mcp_servers.computer-use]
command = "/x/cu"
[mcp_servers.imported]
command = "/x/imported"

[shell_environment_policy]
inherit = "core"
[shell_environment_policy.set]
NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S = "abc"
NODE_REPL_OTHER = "invented"
FAKE_TOKEN = "invented"
PATH = "/invented"
'
tq 'd["desktop"]["external-agent-import-sync-enabled"]' 'False' "M.1 the import sync is switched off"
tq "'external-agent-import-sync-item-types' in d['desktop']" 'False' "M.1 its item types are removed"
tq 'd["desktop"]["conversationDetailMode"]' "'STEPS_PROSE'" "M.1 the app's other desktop keys are kept"
tq 'sorted(d["marketplaces"])' "['agent-skills', 'openai-bundled', 'openai-primary-runtime']" "M.2 only the three marketplaces remain"
tq 'sorted(k for k in d["plugins"] if "enabled" in d["plugins"][k] and d["plugins"][k]["enabled"])' "['agent-skills@agent-skills', 'pdf@openai-primary-runtime', 'visualize@openai-bundled']" "M.2 only their plugins remain enabled"
tq 'any(k.endswith(("@claude-plugins-official", "@otherplace")) for k in d["plugins"])' 'False' "M.2 a plugin goes by what follows its last @"
tq 'sorted(d["hooks"]["state"])' "['agent-skills@agent-skills:hooks/hooks.json:session_start:0:0']" "M.2 hook trust remains only for a kept plugin"
tq "'sandbox_mode' in d" 'False' "M.4 sandbox_mode is removed"
tq 'sorted(d["mcp_servers"])' "['computer-use', 'cua_repl', 'node_repl']" "M.4 only the app's MCP servers remain"
tq '[d["mcp_servers"][n]["enabled"] for n in sorted(d["mcp_servers"])]' '[False, False, False]' "M.4 and each of them is switched off"
tq 'sorted(d["hooks"]["state"])' "['agent-skills@agent-skills:hooks/hooks.json:session_start:0:0']" "M.3 hook trust stays only under a kept plugin's id and its colon"
tq 'd["mcp_servers"]["node_repl"]["enabled"]' 'False' "M.4 node_repl is off when the app rewrote its table without enabled"
tq "'inherit' in d['shell_environment_policy']" 'False' "M.3 shell_environment_policy.inherit is removed"
tq 'sorted(d["shell_environment_policy"]["set"])' "['NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S']" "M.3 only the listed environment key remains"
hasnt 'invented' "M.3 no removed value is left anywhere in the file"

emit ''
tq 'd["desktop"]' "{'external-agent-import-sync-enabled': False}" "M.5 an empty file gains the switch and nothing else under desktop"
tq 'sorted(k for k in ("marketplaces", "hooks", "mcp_servers", "shell_environment_policy") if k in d)' '[]' "M.5 and no empty table"
emit '[shell_environment_policy.set]
FAKE_TOKEN = "invented"
'
tq "'shell_environment_policy' in d" 'False' "M.5 a policy the rule emptied is removed whole"
emit '[shell_environment_policy]
experimental_use_profile = true
[shell_environment_policy.set]
FAKE_TOKEN = "invented"
'
tq 'd["shell_environment_policy"]' "{'experimental_use_profile': True}" "M.5 a policy with another key keeps it"
emit '[hooks.state."/home/u/.codex/hooks.json:stop:0:0"]
trusted_hash = "sha256:bb"
'
tq "'hooks' in d" 'False' "M.5 a hooks table the rule emptied is removed whole"

echo "J. every Codex integration target is managed by chezmoi"
if ! managed=$(chezmoi --config "$CFG" --config-format toml --persistent-state "$STATE" --source "$SRC" --destination "$HOME" managed 2>"$T/managed.err"); then
  printf 'INCONCLUSIVE: chezmoi managed failed: %s\n  a cold external cache does this; warm it outside the sandbox: command chezmoi --source %s managed >/dev/null\n' "$(awk 'NF { print; exit }' "$T/managed.err" | grep . || echo '(no stderr)')" "$SRC" >&2
  exit 2
fi
for target in .codex/config.toml; do
  case "$managed" in
    *"$target"*) _pass "$target is chezmoi-managed" ;;
    *) _fail "$target is chezmoi-managed" "not in \`chezmoi managed\`" ;;
  esac
done

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
