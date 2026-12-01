#!/usr/bin/env bash
# Pins the project homes file: the template dot_config/code/private_config.json.tmpl, which renders
# ~/.config/code/config.json from the 1Password note "Project homes", and the machine-checklist
# verifies that follow the file across machines (peer-host-key, herdr-machine). The note is
# replaced by an env lookup, so no 1Password is touched; machine names are invented (alpha, beta,
# otherbox) and the known names come from a scratch .chezmoidata/machines.toml.
#
# Bugs caught: a mistyped note that renders and then misroutes a line; a verify that asks the wrong
# machines, or passes when one of them fails.
#
# Run: ./tests/project-homes-config.test.sh   (sandboxed is fine)

set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TPL="$SRC/dot_config/code/private_config.json.tmpl"
LIST="$SRC/.scripts/machine-checklist.tsv"
[ -f "$TPL" ] || { echo "missing template: $TPL" >&2; exit 2; }
[ -f "$LIST" ] || { echo "missing checklist: $LIST" >&2; exit 2; }
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi absent" >&2; exit 2; }

T="$(mktemp -d "${TMPDIR:-/tmp}/project-homes-config.XXXXXX")"
[ -n "$T" ] && [ -d "$T" ] || { echo "INCONCLUSIVE: mktemp -d made no scratch folder" >&2; exit 2; }
trap 'rm -rf "$T"' EXIT

pass=0; fail=0
_pass() { echo "  PASS: $1"; pass=$((pass + 1)); }
_fail() { echo "  FAIL: $1"; printf '    | got: %s\n' "$2"; fail=$((fail + 1)); }
check() { # check <label> <expected> <actual>
  if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$3"; fi
}

mkdir -p "$T/source/.chezmoidata"
printf 'known_hostnames = ["alpha", "beta"]\n' > "$T/source/.chezmoidata/machines.toml"
sed 's#onepasswordRead "op://Private/Project homes/notes"#env "TV_NOTE"#' "$TPL" > "$T/tpl"

echo "A. template"
check "reads exactly the Project homes note" '1' "$(grep -c 'onepasswordRead "op://Private/Project homes/notes"' "$TPL")"
check "no other 1Password reference" '1' "$(grep -c 'onepasswordRead' "$TPL")"
if grep -q 'onepasswordRead' "$T/tpl"; then
  echo "INCONCLUSIVE: the test copy still calls onepasswordRead; nothing is rendered" >&2; exit 2
fi
_pass "the test copy never calls 1Password"

OUT=""; RC=0
render() { # render <note>: sets OUT and RC
  OUT=$(TV_NOTE="$1" chezmoi execute-template --source "$T/source" < "$T/tpl" 2> "$T/render.err")
  RC=$?
}
renders() { # renders <label> <note>
  render "$2"
  if [ "$RC" = 0 ] && [ "$(printf '%s' "$OUT" | jq -S .)" = "$(printf '%s' "$2" | jq -S .)" ]; then
    _pass "$1"
  else
    _fail "$1" "rc=$RC $(head -c 200 "$T/render.err")"
  fi
}
refuses() { # refuses <label> <note>
  render "$2"
  if [ "$RC" != 0 ] && [ -z "$OUT" ]; then _pass "$1"; else _fail "$1" "rc=$RC out=$(printf '%s' "$OUT" | head -c 100)"; fi
}

echo "B. a valid note renders"
GOOD='{"default_machine":"alpha","projects":{"Org/repo":"beta","Org/other":"alpha"}}'
renders "renders JSON equal to the note" "$GOOD"
check "pretty-printed over several lines" "true" "$([ "$(printf '%s\n' "$OUT" | wc -l)" -gt 1 ] && echo true || echo false)"
renders "an empty projects object is valid" '{"default_machine":"beta","projects":{}}'

echo "C. a malformed note fails the render"
refuses "not JSON" 'default_machine: alpha'
refuses "empty note" ''
refuses "a JSON array" '["alpha"]'
refuses "no default_machine" '{"projects":{"Org/repo":"beta"}}'
refuses "no projects" '{"default_machine":"alpha"}'
refuses "projects a string" '{"default_machine":"alpha","projects":"beta"}'
refuses "projects an array" '{"default_machine":"alpha","projects":[]}'
refuses "projects null" '{"default_machine":"alpha","projects":null}'
refuses "an entry whose value is null" '{"default_machine":"alpha","projects":{"Org/repo":null}}'
refuses "an entry whose value is a number" '{"default_machine":"alpha","projects":{"Org/repo":3}}'
refuses "a third top-level key" '{"default_machine":"alpha","projects":{},"extra":"beta"}'
refuses "default_machine not a known machine" '{"default_machine":"otherbox","projects":{}}'
refuses "an entry naming an unknown machine" '{"default_machine":"alpha","projects":{"Org/repo":"otherbox"}}'
refuses "default_machine not a string" '{"default_machine":1,"projects":{}}'

echo "C2. a project key must be <name> or <Org>/<repo>"
renders "Org/repo is a key" '{"default_machine":"alpha","projects":{"Org/repo":"beta"}}'
renders "a single segment is a key" '{"default_machine":"alpha","projects":{"repo":"beta"}}'
renders "a repository named like a dotfolder is a key" '{"default_machine":"alpha","projects":{"Org/.github":"beta"}}'
refuses "a path under ~" '{"default_machine":"alpha","projects":{"~/Code/Org/repo":"beta"}}'
refuses "an absolute path" '{"default_machine":"alpha","projects":{"/Users/x/Code/Org/repo":"beta"}}'
refuses "a trailing slash" '{"default_machine":"alpha","projects":{"Org/repo/":"beta"}}'
refuses "a single segment with a trailing slash" '{"default_machine":"alpha","projects":{"repo/":"beta"}}'
refuses "three segments" '{"default_machine":"alpha","projects":{"Code/Org/repo":"beta"}}'
refuses "an empty second segment" '{"default_machine":"alpha","projects":{"Org//repo":"beta"}}'
refuses "an empty key" '{"default_machine":"alpha","projects":{"":"beta"}}'
refuses "a key starting with a dot" '{"default_machine":"alpha","projects":{"./Org/repo":"beta"}}'
refuses "a repository named .." '{"default_machine":"alpha","projects":{"Org/..":"beta"}}'
refuses "a repository named ." '{"default_machine":"alpha","projects":{"Org/.":"beta"}}'
renders "a repository named ..." '{"default_machine":"alpha","projects":{"Org/...":"beta"}}'
refuses "one bad key among good ones" '{"default_machine":"alpha","projects":{"Org/repo":"beta","~/Code/Org/other":"alpha"}}'
render '{"default_machine":"alpha","projects":{"~/Code/Org/repo":"beta"}}'
if grep -q '~/Code/Org/repo' "$T/render.err"; then _pass "the refusal names the key"; else _fail "the refusal names the key" "$(head -c 200 "$T/render.err")"; fi

echo "D. the widened verifies"
row_verify() { awk -F'\t' -v id="$1" '$1 == id { print $5 }' "$LIST"; }
mkdir -p "$T/home" "$T/bin" "$T/resp"
cat > "$T/bin/ssh" <<STUB
#!/bin/sh
prev=""; last=""
for a in "\$@"; do prev=\$last; last=\$a; done
echo "\$prev" >> "$T/ssh.log"
if [ -f "$T/resp/\$prev" ]; then cat "$T/resp/\$prev"; else echo "Permission denied (publickey)."; fi
exit 255
STUB
cat > "$T/bin/hc" <<STUB
#!/bin/sh
echo "\$*" >> "$T/hc.log"
cat "$T/hc.json"
STUB
chmod +x "$T/bin/ssh" "$T/bin/hc"

verify() { # verify <id> <machine> <known names>: sets RC; logs are reset first
  : > "$T/ssh.log"; : > "$T/hc.log"
  env -i HOME="$T/home" MACHINE="$2" KNOWN_HOSTNAMES="$3" PATH="$T/bin:/usr/bin:/bin" \
    /bin/zsh -f -c "$(row_verify "$1")" </dev/null >/dev/null 2>&1
  RC=$?
}
asked() { tr '\n' ' ' < "$T/ssh.log" | sed 's/ $//'; }

vh() { mkdir -p "$T/home/.config/code"; rm -f "$T/home/.config/code/config.json"; [ -z "$1" ] || printf '%s\n' "$1" > "$T/home/.config/code/config.json"; verify project-homes alpha "alpha beta"; }
vh '{"default_machine":"alpha","projects":{"Org/repo":"beta"}}'
check "project-homes passes a well-formed file" "0" "$RC"
vh '{"default_machine":"","projects":{}}'
check "project-homes fails an empty machine name" "1" "$RC"
vh '{"default_machine":"alpha","projects":{"Org/repo/":"beta"}}'
check "project-homes fails a key no checkout can have" "1" "$RC"
vh '{"default_machine":"alpha","projects":{},"Org/repo":"beta"}'
check "project-homes fails an entry beside projects" "1" "$RC"
vh ""
check "project-homes fails without the file" "1" "$RC"
mkfifo "$T/home/.config/code/config.json"
verify project-homes alpha "alpha beta"
check "project-homes fails a named pipe at once" "1" "$RC"
rm -f "$T/home/.config/code/config.json"

for id in peer-host-key herdr-machine; do
  if [ -n "$(row_verify "$id")" ]; then _pass "$id has a verify"; else _fail "$id has a verify" "row missing or empty"; fi
done

rm -f "$T/resp"/*
verify peer-host-key alpha "alpha beta"
check "peer-host-key on alpha passes" "0" "$RC"
check "peer-host-key on alpha asks only beta" "beta" "$(asked)"
verify peer-host-key beta "alpha beta"
check "peer-host-key on beta passes" "0" "$RC"
check "peer-host-key on beta asks only alpha" "alpha" "$(asked)"
verify peer-host-key alpha "alpha beta otherbox"
check "peer-host-key with three names asks both others" "beta otherbox" "$(asked)"
check "peer-host-key with three names passes" "0" "$RC"

echo "Host key verification failed." > "$T/resp/beta"
verify peer-host-key alpha "alpha beta"
check "peer-host-key fails on a host-key failure" "1" "$RC"
rm -f "$T/resp"/*
echo "Host key verification failed." > "$T/resp/otherbox"
verify peer-host-key alpha "alpha beta otherbox"
check "peer-host-key fails when the second other fails" "1" "$RC"
check "peer-host-key asked both before failing" "beta otherbox" "$(asked)"
rm -f "$T/resp"/*
echo "Host key verification failed." > "$T/resp/beta"
verify peer-host-key alpha "alpha beta otherbox"
check "peer-host-key fails when the first other fails" "1" "$RC"
rm -f "$T/resp"/*

echo '{"machines":[{"name":"alpha"},{"name":"beta"}]}' > "$T/hc.json"
verify herdr-machine alpha "alpha beta"
check "herdr-machine on alpha passes when beta is listed" "0" "$RC"
echo '{"machines":[{"name":"beta"}]}' > "$T/hc.json"
verify herdr-machine alpha "alpha beta"
check "herdr-machine never needs alpha itself listed" "0" "$RC"
echo '{"machines":[{"name":"alpha"}]}' > "$T/hc.json"
verify herdr-machine alpha "alpha beta"
check "herdr-machine fails when beta is not listed" "1" "$RC"
verify herdr-machine beta "alpha beta"
check "herdr-machine on beta passes when alpha is listed" "0" "$RC"
echo '{"machines":[{"name":"alpha"},{"name":"beta"}]}' > "$T/hc.json"
verify herdr-machine alpha "alpha beta otherbox"
check "herdr-machine with three names fails when one other is missing" "1" "$RC"

echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
