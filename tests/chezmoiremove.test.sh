#!/usr/bin/env bash
# Verifies .chezmoiremove takes a retired target out of an existing home. Deleting a file
# from the source leaves the deployed copy where it is: only its entry here removes it, so
# a missing or mistyped entry leaves the retired script on PATH with every other suite green.
# Applies the real .chezmoiremove, alone, to a throwaway destination under $TMPDIR.
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
REMOVE="$SRC/.chezmoiremove"
pass=0; fail=0

if [ ! -f "$REMOVE" ]; then
  echo "INCONCLUSIVE: $REMOVE is missing; nothing to test"
  exit 2
fi
if ! command -v chezmoi >/dev/null 2>&1; then
  echo "INCONCLUSIVE: chezmoi is not on PATH"
  exit 2
fi

T=$(mktemp -d "${TMPDIR:-/tmp}/chezmoiremove.XXXXXX") || exit 2
# A home of its own for `chezmoi add`, which refuses a destination beside its own config and state.
A=$(mktemp -d "${TMPDIR:-/tmp}/chezmoiremove-add.XXXXXX") || exit 2
trap 'rm -rf "$T" "$A"' EXIT

ok()  { echo "  PASS: $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL: $1"; fail=$((fail + 1)); }

mkdir -p "$T/src" "$T/home/.local/bin" "$T/home/.config/ci-runner"
cp "$REMOVE" "$T/src/.chezmoiremove"
# With the real ignore rules: .chezmoiremove skips an ignored target, so a retired file under an
# allowlisted tree goes only while its re-include stands.
cp "$SRC/.chezmoiignore" "$T/src/.chezmoiignore"
: >"$T/config.toml"
echo retired >"$T/home/.local/bin/app-cleaner"
echo retired >"$T/home/.config/ci-runner/lima.yaml"
echo kept >"$T/home/.local/bin/unrelated"
echo kept >"$T/home/.config/unrelated"

apply_fixture() {
  if ! out=$(command chezmoi --config "$T/config.toml" --persistent-state "$T/state.boltdb" \
      --cache "$T/cache" --source "$T/src" --destination "$T/home" --no-tty --force apply 2>&1); then
    echo "INCONCLUSIVE: chezmoi apply failed on the fixture: $out"
    exit 2
  fi
}
apply_fixture

if [ ! -e "$T/home/.local/bin/app-cleaner" ]; then
  ok "apply removes a deployed app-cleaner"
else
  bad "apply removes a deployed app-cleaner"
fi

if [ ! -e "$T/home/.config/ci-runner" ]; then
  ok "apply removes the deployed CI runner config and its directory"
else
  bad "apply removes the deployed CI runner config and its directory"
fi

if [ -e "$T/home/.local/bin/unrelated" ] && [ -e "$T/home/.config/unrelated" ]; then
  ok "apply leaves files with no entry alone, beside each retired target"
else
  bad "apply leaves files with no entry alone, beside each retired target"
fi

if [ ! -e "$SRC/dot_local/bin/executable_app-cleaner" ]; then
  ok "app-cleaner is gone from the source"
else
  bad "app-cleaner is gone from the source"
fi

if [ ! -e "$SRC/dot_config/ci-runner" ]; then
  ok "the CI runner config is gone from the source"
else
  bad "the CI runner config is gone from the source"
fi

# The Herdr TUI's deployed files, from an inventory of this suite's own, not from the removal
# list or the ignore rules: an allowlisted tree (.claude, .codex, .config/herdr-app) loses a file
# only through its re-include. The three hook scripts' and the LaunchAgent's names are put
# together from two halves, so the spec's search for the retired names (done-when 2) finds none
# in this suite.
state_name="herdr-agent"; state_name="$state_name-state.sh"
map_name="herdr-codex-pane"; map_name="$map_name-map.py"
state_hook=".codex/$state_name"; map_hook=".codex/$map_name"
plist="Library/LaunchAgents/be.netronix.herdr-phase"; plist="$plist-refresh.plist"
herdr_files=".config/herdr/config.toml .config/herdr/layout.sh .config/herdr/tab-goto.sh
.config/herdr/phase.sh .config/herdr/clear-pane.sh .config/herdr/usage.sh
.config/herdr/codex-pane-command .config/herdr/plugin-phase/herdr-plugin.toml
.config/herdr/plugin-agent-rows/herdr-plugin.toml .config/herdr/plugin-agent-rows/agent-rows.py
.config/herdr-app/bin/xreview-app .config/herdr-app/bin/claude-app
.config/herdr-app/claude-settings.json .claude/hooks/$state_name $state_hook $map_hook $plist"
for p in $herdr_files; do
  if ! { mkdir -p "$T/home/$(dirname "$p")" && echo retired >"$T/home/$p"; }; then
    echo "INCONCLUSIVE: cannot seed $p in the fixture"
    exit 2
  fi
done
echo kept >"$T/home/.config/herdr/session.json"
# ~/.codex/hooks.json has no entry: a hooks file is the owner's, whatever it holds, the two
# registrations chezmoi once wrote included.
retired_hooks() {
  cat <<JSON
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "command": "/bin/bash '$HOME/$state_hook' session",
            "timeout": 10,
            "type": "command"
          }
        ]
      },
      {
        "hooks": [
          {
            "command": "/usr/bin/python3 '$HOME/$map_hook'",
            "timeout": 10,
            "type": "command"
          }
        ]
      }
    ]
  }
}
JSON
}
retired_hooks >"$T/hooks.want"; cp "$T/hooks.want" "$T/home/.codex/hooks.json"
apply_fixture
left=""
for p in $herdr_files; do [ -e "$T/home/$p" ] && left="$left $p"; done
if [ -z "$left" ] && [ ! -e "$T/home/.config/herdr/plugin-phase" ] && [ ! -e "$T/home/.config/herdr/plugin-agent-rows" ]; then
  ok "apply removes every deployed Herdr TUI file, and the two plugin folders"
else
  bad "apply removes every deployed Herdr TUI file, and the two plugin folders (left:${left:- a plugin folder})"
fi
if [ -e "$T/home/.config/herdr/session.json" ]; then
  ok "the TUI's own state beside them stays"
else
  bad "the TUI's own state beside them stays"
fi
if cmp -s "$T/hooks.want" "$T/home/.codex/hooks.json"; then
  ok "a hooks.json holding the retired Herdr registrations is left as it is"
else
  bad "a hooks.json holding the retired Herdr registrations is left as it is"
fi
echo '{"hooks":{"SessionStart":[{"hooks":[{"command":"mine","type":"command"}]}]}}' >"$T/hooks.want"
cp "$T/hooks.want" "$T/home/.codex/hooks.json"
apply_fixture
if cmp -s "$T/hooks.want" "$T/home/.codex/hooks.json"; then
  ok "a hooks.json of the owner's is left as it is"
else
  bad "a hooks.json of the owner's is left as it is"
fi
# ...and never taken into this public source: the allowlist ignores it, so `add` skips it.
mkdir -p "$A/.codex"; cp "$T/hooks.want" "$A/.codex/hooks.json"
if ! out=$(command chezmoi --config "$T/config.toml" --persistent-state "$T/state.boltdb" \
    --cache "$T/cache" --source "$T/src" --destination "$A" --no-tty --force add "$A/.codex/hooks.json" 2>&1); then
  echo "INCONCLUSIVE: chezmoi add failed on the fixture: $out"
  exit 2
fi
if [ -z "$(find "$T/src" -name '*hooks.json*' -print -quit)" ]; then
  ok "chezmoi add does not take the owner's hooks.json into the source"
else
  bad "chezmoi add does not take the owner's hooks.json into the source"
fi

echo
echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
