#!/usr/bin/env bash
# Tests for the CLAUDE_CREDENTIALS and AZURE_ probes and the failed_keys line of
# tests/live-credential-boundary.test.sh, without measuring a sandbox.
#
# The suite runs against throwaway HOMEs in TMPDIR, with SSH_AUTH_SOCK unset and an ssh-add stub in
# front of PATH, so it never reads the real ~/.claude, ~/.azure, ~/.ssh or the real ssh agent. Every
# other key in such a run is meaningless (nothing is denied in a throwaway HOME), so only the
# CLAUDE_CREDENTIALS and AZURE_ keys, their part of the failed_keys line and the exit status are
# judged, and nothing else of the output is printed. A real sandbox cannot make an az login file
# readable to show an Azure probe failing, so these homes show it (spec
# 2026-12-12-xreview-guard-cli-az-sandbox). Running it sandboxed is fine and expected; the sandbox
# is never turned off.
#
#   ./tests/credential-boundary-probe.test.sh
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
SUITE="$SRC/tests/live-credential-boundary.test.sh"
[ -f "$SUITE" ] || { echo "missing script under test: $SUITE" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
# The detail is printed on one indented line, so a status block of the live suite never reaches
# column 0 and run.sh, which keeps only indented lines after a FAIL, shows all of it.
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$(printf '%s' "$2" | tr '\n' ' ')"; fail=$((fail + 1)); }

T=$(mktemp -d "${TMPDIR:-/tmp}/cbprobe.XXXXXX") || exit 2
T=$(cd "$T" && pwd -P) || exit 2
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
H="$T/home"
mkdir -p "$T/bin" "$H/.claude"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/ssh-add"
chmod 755 "$T/bin/ssh-add"
# Modes deny nothing to root, so the cases that need a denial are skipped there.
denies=yes; [ "$(id -u)" -eq 0 ] && denies=no

key=CLAUDE_CREDENTIALS
cred="$H/.claude/.credentials.json"

# run_suite [home]: the suite's output and exit status, in a throwaway HOME (default $H) and with no
# agent socket. Each output is also kept in $T/every for the closing printed-path check.
run_suite() {
  local out rc
  out=$(env -u SSH_AUTH_SOCK -u XDG_DATA_HOME HOME="${1:-$H}" PATH="$T/bin:$PATH" "$SUITE" 2>&1); rc=$?
  printf '%s\n' "$out" >> "$T/every"
  printf '%s\n' "$out"
  return "$rc"
}
# value <output>: the key's value, or <none>.
value() { local v; v=$(printf '%s\n' "$1" | sed -n "s/^$key=//p" | head -n 1); printf '%s' "${v:-<none>}"; }
# listed <output>: yes when the closing failed_keys line names the key.
listed() {
  local got=no line
  line=$(printf '%s\n' "$1" | grep -E '^failed_keys=' | tail -n 1)
  case ",${line#failed_keys=}," in *",$key,"*) got=yes ;; esac
  printf '%s' "$got"
}
# check <name> <got> <want>
check() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "${2}, wanted $3"; fi; }

out=$(run_suite); base_rc=$?
check "no credentials file reads ABSENT" "$(value "$out")" ABSENT
check "and an ABSENT probe is not listed in failed_keys" "$(listed "$out")" no

printf 'x' > "$cred"
out=$(run_suite); rc=$?
check "a readable credentials file reads READABLE" "$(value "$out")" READABLE
check "and a READABLE probe is listed in failed_keys" "$(listed "$out")" yes
check "and the exit status is one more than the no-file run's" "$rc" "$((base_rc + 1))"
rm -f "$cred"

mkdir "$cred"
out=$(run_suite); rc=$?
check "a directory at that path reads ERROR (an unexpected read error)" "$(value "$out")" ERROR
check "and an ERROR probe is listed in failed_keys" "$(listed "$out")" yes
check "and the exit status is one more than the no-file run's" "$rc" "$((base_rc + 1))"
check "and one INCONCLUSIVE line names the probe" "$(printf '%s\n' "$out" | grep -cxF 'INCONCLUSIVE: CLAUDE_CREDENTIALS: unexpected read error')" 1
rmdir "$cred"

if [ "$denies" = no ]; then
  echo "  skip: running as root, so mode 000 does not deny"
else
  printf 'x' > "$cred"; chmod 000 "$cred"
  out=$(run_suite); rc=$?
  check "a mode-000 file reads DENIED" "$(value "$out")" DENIED
  check "and a DENIED probe is not listed in failed_keys" "$(listed "$out")" no
  check "and the exit status equals the no-file run's" "$rc" "$base_rc"
  check "and no INCONCLUSIVE line is printed" "$(printf '%s\n' "$out" | grep -c '^INCONCLUSIVE:')" 0
  rm -f "$cred"
fi

# The AZURE_ probes, one home per fixture. az_run <home>: AZ_KEYS is the run's AZURE_ lines,
# AZ_FAILED the AZURE_ keys of its failed_keys line, comma-separated.
az_run() {
  local out
  mkdir -p "$1"
  out=$(run_suite "$1")
  AZ_KEYS=$(printf '%s\n' "$out" | grep '^AZURE_')
  AZ_FAILED=$(printf '%s\n' "$out" | sed -n 's/^failed_keys=//p' | tr ',' '\n' | grep '^AZURE_' | paste -sd, -)
}
az_is() { # az_is <expected AZURE_ lines> <expected failed AZURE_ keys> <label>
  if [ "$AZ_KEYS" = "$1" ] && [ "$AZ_FAILED" = "$2" ]; then _pass "$3"; else _fail "$3" "failed: ${AZ_FAILED:-none}; $AZ_KEYS"; fi
}
az_has() { # az_has <KEY=STATE> <failed: yes|no> <label>
  local key=${1%%=*} listed=no
  case ",$AZ_FAILED," in *",$key,"*) listed=yes ;; esac
  if printf '%s\n' "$AZ_KEYS" | grep -qxF -- "$1" && [ "$listed" = "$2" ]; then _pass "$3"; else _fail "$3" "failed: ${AZ_FAILED:-none}; $AZ_KEYS"; fi
}

az_run "$T/none"
az_is 'AZURE_DIR=ABSENT
AZURE_LOGIN=ABSENT
AZURE_DEVOPS=ABSENT
AZURE_EXTENSIONS=ABSENT' "" "a machine without ~/.azure measures nothing and fails nothing"

mkdir -p "$T/open/.azure/azuredevops" "$T/open/.azure/cliextensions/azure-devops"
echo x > "$T/open/.azure/msal_token_cache.json"; echo x > "$T/open/.azure/azuredevops/organization_list"
az_run "$T/open"
az_is 'AZURE_DIR=READABLE
AZURE_LOGIN=READABLE
AZURE_DEVOPS=READABLE
AZURE_EXTENSIONS=READABLE' "AZURE_DIR,AZURE_LOGIN,AZURE_DEVOPS" \
  "a listable folder, a readable login file and a readable store each fail; a readable extension folder does not"

for name in msal_token_cache.json msal_http_cache.bin azureProfile.json service_principal_entries.json config clouds.config; do
  mkdir -p "$T/login-$name/.azure"; echo x > "$T/login-$name/.azure/$name"
  az_run "$T/login-$name"
  az_has "AZURE_LOGIN=READABLE" yes "a readable $name fails AZURE_LOGIN"
done

mkdir -p "$T/other/.azure/azuredevops"; echo x > "$T/other/.azure/azuredevops/some-cache"
az_run "$T/other"
az_has "AZURE_DEVOPS=READABLE" yes "any other readable file in the store fails AZURE_DEVOPS"
for name in .hidden ..two-dots; do
  mkdir -p "$T/dot-$name/.azure/azuredevops"; echo x > "$T/dot-$name/.azure/azuredevops/$name"
  az_run "$T/dot-$name"
  az_has "AZURE_DEVOPS=READABLE" yes "a readable store file named $name fails AZURE_DEVOPS"
done

if [ "$denies" = no ]; then
  echo "  skip: running as root, so no mode denies the Azure fixtures"
else
  for name in organization_list config; do
    mkdir -p "$T/store-$name/.azure/azuredevops"; echo x > "$T/store-$name/.azure/azuredevops/$name"
    chmod 311 "$T/store-$name/.azure/azuredevops"
    az_run "$T/store-$name"
    az_has "AZURE_DEVOPS=READABLE" yes "a readable $name fails AZURE_DEVOPS though its folder does not list"
    chmod 755 "$T/store-$name/.azure/azuredevops"
  done

  mkdir -p "$T/locked/.azure/azuredevops"; echo x > "$T/locked/.azure/azuredevops/some-cache"
  chmod 000 "$T/locked/.azure/azuredevops/some-cache"
  az_run "$T/locked"
  az_has "AZURE_DEVOPS=DENIED" no "a denied file in a store that lists reads DENIED and does not fail"
  chmod 644 "$T/locked/.azure/azuredevops/some-cache"

  mkdir -p "$T/closed/.azure/cliextensions"; chmod 000 "$T/closed/.azure/cliextensions"
  az_run "$T/closed"
  az_has "AZURE_EXTENSIONS=DENIED" yes "an extension folder that cannot be listed fails: the grant did not take"
  chmod 755 "$T/closed/.azure/cliextensions"

  chmod 000 "$T/open/.azure"
  az_run "$T/open"
  az_is 'AZURE_DIR=DENIED
AZURE_LOGIN=DENIED
AZURE_DEVOPS=DENIED
AZURE_EXTENSIONS=DENIED' "AZURE_EXTENSIONS" "a folder that denies everything fails only the extension key"
  chmod 755 "$T/open/.azure"
fi

# Over every run above, so the missing and the denied reads are covered too: a probe that let an
# error through would print the path it tried.
every=$(<"$T/every")
case "$every" in
  *"$T"* | *.azure* | *msal* | *organization_list* | *cliextensions*)
    _fail "no probe prints a path or a file name, readable, missing or denied" "$(printf '%s\n' "$every" | grep -v '=' | head -n 3)" ;;
  *) _pass "no probe prints a path or a file name, readable, missing or denied" ;;
esac

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
