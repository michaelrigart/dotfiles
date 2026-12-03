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
trap 'rm -rf "$T"' EXIT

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

if ! out=$(command chezmoi --config "$T/config.toml" --persistent-state "$T/state.boltdb" \
    --cache "$T/cache" --source "$T/src" --destination "$T/home" --no-tty --force apply 2>&1); then
  echo "INCONCLUSIVE: chezmoi apply failed on the fixture: $out"
  exit 2
fi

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

# ~/.codex/hooks.json goes only while it holds exactly the two Herdr registrations chezmoi wrote:
# a hook registered after the retirement is not chezmoi's to delete.
# The two retired scripts are named by their own entries, so this suite adds no mention of them.
state_hook=$(grep -m1 '^\.codex/.*-state\.sh$' "$REMOVE")
map_hook=$(grep -m1 '^\.codex/.*-pane-map\.py$' "$REMOVE")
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
# hooks_case <label> <gone|kept> — applies to $T/home with the hooks.json the caller wrote
hooks_case() {
  local out
  if ! out=$(command chezmoi --config "$T/config.toml" --persistent-state "$T/state.boltdb" \
      --cache "$T/cache" --source "$T/src" --destination "$T/home" --no-tty --force apply 2>&1); then
    bad "$1 (apply failed: $out)"; return
  fi
  case "$2:$([ -e "$T/home/.codex/hooks.json" ] && echo kept || echo gone)" in
    gone:gone|kept:kept) ok "$1" ;;
    *) bad "$1" ;;
  esac
}
# Every path of the Herdr TUI block, seeded beside the hooks file: the allowlisted trees
# (.claude, .codex, .config/herdr-app) lose theirs only through their re-includes.
herdr_paths=$(grep -E '^[.A-Za-z][^ {}]*herdr[^ {}]*$' "$REMOVE")
for p in $herdr_paths; do
  mkdir -p "$T/home/$(dirname "$p")"; echo retired >"$T/home/$p"
done
echo kept >"$T/home/.config/herdr/session.json"
mkdir -p "$T/home/.codex"
retired_hooks >"$T/home/.codex/hooks.json"
hooks_case "apply removes a hooks.json holding the retired Herdr registrations" gone
left=""
for p in $herdr_paths; do [ -e "$T/home/$p" ] && left="$left $p"; done
if [ -n "$herdr_paths" ] && [ -z "$left" ]; then
  ok "apply removes every path of the Herdr TUI block"
else
  bad "apply removes every path of the Herdr TUI block (left:${left:- none seeded})"
fi
if [ -e "$T/home/.config/herdr/session.json" ]; then
  ok "the TUI's own state beside them stays"
else
  bad "the TUI's own state beside them stays"
fi
{ retired_hooks; echo; } >"$T/home/.codex/hooks.json"
hooks_case "...also with the trailing blank line the deployed file carries" gone
retired_hooks | sed 's/"timeout": 10/"timeout": 11/' >"$T/home/.codex/hooks.json"
hooks_case "a hooks.json that differs in one value stays" kept
retired_hooks | sed "s|$HOME|~|g" >"$T/home/.codex/hooks.json"
hooks_case "a hooks.json whose commands name a literal ~ stays" kept
printf '{"hooks":{"SessionStart":[{"hooks":[{"command":"mine","type":"command"}]}]}}\n' >"$T/home/.codex/hooks.json"
hooks_case "a hook registered after the retirement stays" kept
printf 'not json\n' >"$T/home/.codex/hooks.json"
hooks_case "a hooks.json that is not JSON stays, and the apply does not fail" kept
rm -f "$T/home/.codex/hooks.json"; mkdir "$T/home/.codex/hooks.json"
hooks_case "a directory of that name stays, and the apply does not fail" kept
rmdir "$T/home/.codex/hooks.json"; retired_hooks >"$T/hooks.backup"
ln -s "$T/hooks.backup" "$T/home/.codex/hooks.json"
hooks_case "a link to a copy of the retired registrations stays" kept

echo
echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
