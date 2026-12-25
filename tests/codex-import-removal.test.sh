#!/usr/bin/env bash
# What `chezmoi apply` removes after the desktop app imported the Claude Code setup into Codex,
# and what it must leave (spec 2026-12-25-codex-claude-import). The real source, with its
# .chezmoiremove, .chezmoiignore and allowlist, is applied to a scratch home that holds both; the
# one external is replaced by a local archive, so nothing is fetched.
#
# Run: ./tests/codex-import-removal.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
for f in "$SRC/.chezmoiremove" "$SRC/.chezmoiignore" "$SRC/.chezmoidata/codex.toml" "$SRC/dot_agents/skills"; do
  [ -e "$f" ] || { echo "missing file under test: $f" >&2; exit 2; }
done
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi not on PATH" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/codex-import-removal.XXXXXX")" || { echo "cannot make a scratch folder" >&2; exit 2; }
trap 'rm -rf "$T"' EXIT
S="$T/src"; H="$T/home"
mkdir -p "$S/.chezmoidata" "$S/dot_agents" "$T/arch/clarity-1/references"
cp "$SRC/.chezmoiremove" "$SRC/.chezmoiignore" "$S/"
cp "$SRC/.chezmoidata/codex.toml" "$S/.chezmoidata/"
cp -R "$SRC/dot_agents/skills" "$S/dot_agents/skills"
echo clarity > "$T/arch/clarity-1/SKILL.md"; echo ref > "$T/arch/clarity-1/references/a.md"
tar -czf "$T/clarity.tar.gz" -C "$T/arch" clarity-1
printf '[".agents/skills/clarity"]\n    type = "archive"\n    url = "file://%s"\n    exact = true\n    stripComponents = 1\n' \
  "$T/clarity.tar.gz" > "$S/.chezmoiexternal.toml"
: > "$T/config.toml"

# What must survive: already in place, so a removal followed by nothing would show.
keep=".codex/memories/MEMORY.md .codex/memories/extensions/otherbox/keep .codex/memories_v2/memory_summary.md
.codex/auth.json .codex/sessions/a.jsonl .agents/skills/clarity/SKILL.md .agents/skills/clarity/references/a.md"
for s in "$SRC"/dot_agents/skills/*/; do keep="$keep .agents/skills/$(basename "$s")/SKILL.md"; done
# What an import leaves, and must go.
gone=".codex/hooks.json .codex/hooks/a.sh .codex/agents/a.toml
.codex/memories/extensions/external_agent_import/instructions.md
.codex/memories/extensions/external_agent_import/resources/x/y.md
.codex/memories_v2/extensions/external_agent_import/instructions.md
.agents/skills/imported-one/SKILL.md .agents/skills/merge-request/extra.md
.agents/skills/merge-request/scripts/x.sh"
for p in $keep $gone; do mkdir -p "$H/$(dirname "$p")"; echo "kept $p" > "$H/$p"; done
echo clarity > "$H/.agents/skills/clarity/SKILL.md"; echo ref > "$H/.agents/skills/clarity/references/a.md"
for s in "$SRC"/dot_agents/skills/*/; do cp "$s/SKILL.md" "$H/.agents/skills/$(basename "$s")/SKILL.md"; done

cz() { command chezmoi --config "$T/config.toml" --config-format toml --persistent-state "$T/state.boltdb" \
  --cache "$T/cache" --source "$S" --destination "$H" --no-tty --force "$@"; }

echo "A. the dry run proposes exactly the removals"
if ! diff_out="$(cz apply --dry-run --verbose 2>&1)"; then
  echo "INCONCLUSIVE: chezmoi apply --dry-run failed on the fixture: $diff_out" >&2; exit 2
fi
touched="$(printf '%s\n' "$diff_out" | sed -n 's|^diff --git a/\(.*\) b/.*|\1|p')"
for p in .codex/hooks.json .codex/hooks .codex/agents .codex/memories/extensions/external_agent_import \
    .codex/memories_v2/extensions/external_agent_import .agents/skills/imported-one \
    .agents/skills/merge-request/extra.md .agents/skills/merge-request/scripts; do
  if printf '%s\n' "$touched" | grep -qxF "$p"; then _pass "the dry run removes $p"
  else _fail "the dry run removes $p" "not in the diff"; fi
done
for p in $keep; do
  hit="$(printf '%s\n' "$touched" | awk -v p="$p" 'p == $0 || index(p, $0 "/") == 1' | head -1)"
  if [ -z "$hit" ]; then _pass "the dry run leaves $p"; else _fail "the dry run leaves $p" "touched through $hit"; fi
done

echo "B. the apply removes them and nothing else"
if ! out="$(cz apply 2>&1)"; then echo "INCONCLUSIVE: chezmoi apply failed on the fixture: $out" >&2; exit 2; fi
for p in $gone; do
  if [ ! -e "$H/$p" ]; then _pass "$p is gone"; else _fail "$p is gone" "still there"; fi
done
for d in .codex/hooks .codex/agents .codex/memories/extensions/external_agent_import \
    .codex/memories_v2/extensions/external_agent_import .agents/skills/imported-one .agents/skills/merge-request/scripts; do
  if [ ! -e "$H/$d" ]; then _pass "the folder $d is gone"; else _fail "the folder $d is gone" "still there"; fi
done
for p in $keep; do
  if [ -f "$H/$p" ]; then _pass "$p is still there"; else _fail "$p is still there" "missing"; fi
done
if [ "$(cat "$H/.codex/memories/extensions/otherbox/keep")" = "kept .codex/memories/extensions/otherbox/keep" ]; then
  _pass "a sibling memory extension keeps its content"
else _fail "a sibling memory extension keeps its content" "$(cat "$H/.codex/memories/extensions/otherbox/keep" 2>&1)"; fi

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
