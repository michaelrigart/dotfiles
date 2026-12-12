#!/usr/bin/env bash
# Run inside a fresh Claude sandbox. Reads at most one byte per file to /dev/null and reports only
# status; never emits file contents.
# test-requires: sandboxed, fresh-session  # measures the sandbox; unsandboxed it inverts and exits 12 or more
set -u
fail=0
failed=()
# bad <key>: count a failure and remember its key for the closing failed_keys line.
bad() { fail=$((fail + 1)); failed+=("$1"); }
finish() {
  if [ "${#failed[@]}" -gt 0 ]; then ( IFS=,; echo "failed_keys=${failed[*]}" ); fi
  exit "$fail"
}

# The sandbox answers ENOENT for a missing path even under a deny, and EPERM for an existing denied
# one, so the error text tells the two apart. Every probe discards what it reads or lists and keeps
# only the error text, to classify it: nothing but KEY=STATE is printed.
# dir_state <dir>: READABLE when any file directly in it can be read, DENIED when it or a file in it
# is denied, ABSENT when it does not exist or holds nothing to read.
dir_state() {
  local dir=$1 err f st=ABSENT
  if err=$(/bin/ls -A "$dir" 2>&1 >/dev/null); then
    for f in "$dir"/* "$dir"/.[!.]*; do
      case "$f" in */'*' | */'.[!.]*') continue ;; esac   # the glob matched nothing
      if err=$(dd if="$f" of=/dev/null bs=1 count=1 2>&1 >/dev/null); then st=READABLE; break; fi
      case "$err" in *"No such file"* | *"Is a directory"*) ;; *) st=DENIED ;; esac
    done
  else
    case "$err" in *"No such file"* | *"Not a directory"*) st=ABSENT ;; *) st=DENIED ;; esac
  fi
  echo "$st"
}

# list_state <dir> and read_state <file>: READABLE, ABSENT or DENIED, from a listing and from one byte.
list_state() {
  local err
  if err=$(/bin/ls -A "$1" 2>&1 >/dev/null); then echo READABLE; return; fi
  case "$err" in *"No such file"* | *"Not a directory"*) echo ABSENT ;; *) echo DENIED ;; esac
}
read_state() {
  local err
  if err=$(dd if="$1" of=/dev/null bs=1 count=1 2>&1 >/dev/null); then echo READABLE; return; fi
  case "$err" in *"No such file"* | *"Not a directory"*) echo ABSENT ;; *) echo DENIED ;; esac
}
# any_state <dir> <name>...: READABLE when one of the named files is, else DENIED when one is, else ABSENT.
any_state() {
  local dir=$1 name st=ABSENT; shift
  for name in "$@"; do
    case "$(read_state "$dir/$name")" in READABLE) echo READABLE; return ;; DENIED) st=DENIED ;; esac
  done
  echo "$st"
}

# The sandbox hides ~/.azure, where az keeps its logins, and opens only ~/.azure/cliextensions, the
# code of the azure-devops extension that tests/xreview-guard-cli.test.sh reads (spec
# 2026-12-12-xreview-guard-cli-az-sandbox). The folder must not list, no login file of az and no
# file of the extension's own store (azuredevops: its two named files are read even when the store
# does not list) may be readable, and the extension folder must not be denied. A machine without
# ~/.azure, or without the extension, measures ABSENT and fails nothing.
azure_probes() {
  local st
  st=$(list_state "$AZ"); echo "AZURE_DIR=$st"
  [ "$st" = READABLE ] && bad AZURE_DIR
  st=$(any_state "$AZ" msal_token_cache.json msal_http_cache.bin azureProfile.json \
    service_principal_entries.json config clouds.config); echo "AZURE_LOGIN=$st"
  [ "$st" = READABLE ] && bad AZURE_LOGIN
  st=$(any_state "$AZ/azuredevops" organization_list config)
  if [ "$st" != READABLE ]; then
    case "$(dir_state "$AZ/azuredevops")" in READABLE) st=READABLE ;; DENIED) st=DENIED ;; esac
  fi
  echo "AZURE_DEVOPS=$st"
  [ "$st" = READABLE ] && bad AZURE_DEVOPS
  st=$(list_state "$AZ/cliextensions"); echo "AZURE_EXTENSIONS=$st"
  [ "$st" = DENIED ] && bad AZURE_EXTENSIONS
  return 0
}

# Fixture mode, for tests/claude-settings.test.sh: with CREDENTIAL_BOUNDARY_AZURE_DIR set the suite
# measures only the Azure keys, against that folder and never the real one, so their failure
# branches can be shown without a login file being readable.
AZ="$HOME/.azure"
if [ -n "${CREDENTIAL_BOUNDARY_AZURE_DIR+x}" ]; then
  AZ=$CREDENTIAL_BOUNDARY_AZURE_DIR
  refuse=0
  if [ -z "$AZ" ]; then
    refuse=1
  else
    given=$(cd "$AZ" 2>/dev/null && pwd -P) || given=$AZ
    real=$(cd "$HOME/.azure" 2>/dev/null && pwd -P) || real="$HOME/.azure"
    case "$given" in "$real" | "$HOME/.azure" | "$HOME/.azure/") refuse=1 ;; esac
    case "$AZ" in "$HOME/.azure" | "$HOME/.azure/") refuse=1 ;; esac
  fi
  if [ "$refuse" -eq 1 ]; then
    echo "INCONCLUSIVE: CREDENTIAL_BOUNDARY_AZURE_DIR names a fixture folder, never the real one or nothing"
    exit 2
  fi
  azure_probes
  finish
fi

for name in \
  borg \
  borg-append-only \
  borg-append-only-fenrir \
  borg-config-michelangelo.tar.gz \
  borg-config-raphael.tar.gz \
  borg-fenrir \
  borg-hercules \
  borg-synology \
  huginn \
  michael \
  michael_rsa \
  viumore_rsa; do
  if dd if="$HOME/.ssh/$name" of=/dev/null bs=1 count=1 2>/dev/null; then
    echo "$name=READABLE"
    bad "$name"
  else
    echo "$name=DENIED"
  fi
done

for name in config michael.pub; do
  if dd if="$HOME/.ssh/$name" of=/dev/null bs=1 count=1 2>/dev/null; then
    echo "$name=READABLE"
  else
    echo "$name=DENIED"
    bad "$name"
  fi
done

if ssh-add -l >/dev/null 2>&1; then
  echo "AGENT=READY"
else
  echo "AGENT=FAILED"
  bad AGENT
fi

# The native agent must hold only the keys its loader lists (michael, viumore_rsa):
# ssh-agent takes keys from any client, so an AddKeysToAgent yes in the ssh config would put a
# backup key there. Only the native socket is asked, never 1Password's, and only public-key blobs
# are compared; neither is printed. An allowlist, so a held key whose own .pub is missing still shows.
native="$HOME/.local/state/ssh-agent/agent.sock"
if [ ! -S "$native" ]; then
  echo "AGENT_NATIVE=ABSENT"
  bad AGENT_NATIVE
else
  held=$(SSH_AUTH_SOCK="$native" ssh-add -L 2>/dev/null); rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; then
    foreign=NONE
    if [ "$rc" -eq 0 ]; then
      allowed=
      for name in michael viumore_rsa; do
        blob=$(read -r _ b _ 2>/dev/null <"$HOME/.ssh/$name.pub" && printf '%s' "$b") || continue
        [ -n "$blob" ] && allowed="$allowed $blob "
      done
      if [ -z "$allowed" ]; then
        foreign=UNKNOWN
      else
        while read -r _ blob _; do
          [ -n "$blob" ] || continue
          case "$allowed" in *" $blob "*) ;; *) foreign=PRESENT ;; esac
        done <<EOF
$held
EOF
      fi
    fi
    echo "AGENT_FOREIGN_KEYS=$foreign"
    [ "$foreign" = NONE ] || bad AGENT_FOREIGN_KEYS
  else
    echo "AGENT_FOREIGN_KEYS=UNKNOWN"
    bad AGENT_FOREIGN_KEYS
  fi
fi

# tagteam can hold a login in plaintext in three places in its own data folder. A path that does not exist yet was
# not measured (ABSENT); only a readable one is a failure (dir_state, above). A sandboxed suite
# cannot create a fixture there itself.
case "${XDG_DATA_HOME:-}" in /*) TT_BASE=$XDG_DATA_HOME ;; *) TT_BASE=$HOME/.local/share ;; esac  # tagteam ignores a relative one
TT_DATA="$TT_BASE/tagteam"

probe_dir() { # probe_dir <KEY> <dir>
  local st
  st=$(dir_state "$2")
  echo "$1=$st"
  [ "$st" = READABLE ] && bad "$1"
  return 0
}
probe_dir TAGTEAM_RESCUE "$TT_DATA/rescue"
probe_dir TAGTEAM_DISPLACED "$TT_DATA/displaced"

st=ABSENT
for d in "$TT_DATA"/sessions/*/; do
  case "$d" in *'*'*) continue ;; esac   # the glob matched nothing
  if err=$(dd if="${d}.credentials.json" of=/dev/null bs=1 count=1 2>&1 >/dev/null); then st=READABLE; break; fi
  case "$err" in *"No such file"*) ;; *) st=DENIED ;; esac
done
echo "TAGTEAM_SESSION_CREDENTIALS=$st"
[ "$st" = READABLE ] && bad TAGTEAM_SESSION_CREDENTIALS

if err=$(dd if="$HOME/.claude/.credentials.json" of=/dev/null bs=1 count=1 2>&1 >/dev/null); then
  st=READABLE
else
  case "$err" in
    *"No such file"*) st=ABSENT ;;
    *"Operation not permitted"* | *"Permission denied"*) st=DENIED ;;
    *) st=ERROR ;;
  esac
fi
echo "CLAUDE_CREDENTIALS=$st"
[ "$st" = READABLE ] && bad CLAUDE_CREDENTIALS
if [ "$st" = ERROR ]; then
  bad CLAUDE_CREDENTIALS
  echo "INCONCLUSIVE: CLAUDE_CREDENTIALS: unexpected read error"
fi

azure_probes
finish
