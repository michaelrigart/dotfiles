#!/bin/bash -p
# Keeps a root-owned copy of Homebrew's netbird at /usr/local/libexec/netbird for the root
# LaunchDaemon and points /Library/LaunchDaemons/netbird.plist at it.
#   netbird-daemon-binary.sh            refresh the copy, then the plist's entry
#   netbird-daemon-binary.sh --undo     point the plist back at Homebrew's netbird
#   netbird-daemon-binary.sh --check    read-only: exit 0 only when every part holds
# It never stops, starts, loads, unloads, installs or uninstalls the service: the daemon keeps
# its definition until the next reload. An unsafe path is refused, never repaired. Writes use sudo.
# Tests: --test-root <absolute directory>, first on the command line, puts every path under that
# directory, expects the invoking user as owner, stops the chain walk at it, uses no sudo and
# refuses to write a plist that is a symbolic link or sits in a directory resolving outside it.
# --test-stage <name>, directly after it, injects one failure (bad-copy, skew-copy, bad-plist,
# hup-copy) or waits until <root>/release exists (hold-copy, hold-plist). They are arguments,
# never environment variables, so nothing inherited can reach a real run.
# Runs under macOS's bash 3.2 with -p (no BASH_ENV, no imported functions), and calls every tool
# by absolute path so PATH cannot fake a check, brew excepted: it is the active Homebrew's.
set -u

usage() { echo "usage: ${0##*/} [--undo | --check]" >&2; exit 2; }

TEST_MODE=0; STAGE=""; MODE=refresh
if [ "${1:-}" = --test-root ]; then
  [ $# -ge 2 ] || usage
  ROOT=$2; shift 2
  case "$ROOT" in /*) ;; *) echo "test root must be an absolute directory: $ROOT" >&2; exit 2 ;; esac
  while [ "$ROOT" != / ] && [ "${ROOT%/}" != "$ROOT" ]; do ROOT=${ROOT%/}; done
  [ "$ROOT" != / ] || { echo "test root must not be /" >&2; exit 2; }
  [ -d "$ROOT" ] || { echo "test root is not a directory: $ROOT" >&2; exit 2; }
  TEST_MODE=1
  if [ "${1:-}" = --test-stage ]; then
    [ $# -ge 2 ] || usage
    STAGE=$2; shift 2
    case "$STAGE" in
      bad-copy|skew-copy|bad-plist|hup-copy|hold-copy|hold-plist) ;;
      *) echo "unknown test stage: $STAGE" >&2; exit 2 ;;
    esac
  fi
fi
case $# in
  0) ;;
  1) case "$1" in --undo) MODE=undo ;; --check) MODE=check ;; *) usage ;; esac ;;
  *) usage ;;
esac

if [ "$TEST_MODE" = 1 ]; then
  echo "test mode: $ROOT" >&2
  PFX=$ROOT; TOP=$ROOT; EXPECT_UID=$(/usr/bin/id -u); LAUNCHCTL="$ROOT/bin/launchctl"
else
  PFX=""; TOP=/; EXPECT_UID=0; LAUNCHCTL=/bin/launchctl
fi
LIBEXEC="$PFX/usr/local/libexec"; COPY="$LIBEXEC/netbird"
PLISTDIR="$PFX/Library/LaunchDaemons"; PLIST="$PLISTDIR/netbird.plist"
PLISTBUDDY=/usr/libexec/PlistBuddy
RESTART_RULE="on hercules at the desktop or by Screen Sharing from the LAN, never over NetBird"

# The only place sudo appears: every write goes through here.
priv() { if [ "$TEST_MODE" = 1 ]; then "$@"; else /usr/bin/sudo "$@"; fi; }
own() { if [ "$TEST_MODE" = 1 ]; then return 0; fi; priv /usr/sbin/chown root:wheel "$1"; }

STAGED_COPY=""; STAGED_PLIST=""
cleanup() {
  [ -z "$STAGED_COPY" ] || priv /bin/rm -f "$STAGED_COPY"
  [ -z "$STAGED_PLIST" ] || priv /bin/rm -f "$STAGED_PLIST"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

die() { echo "$1" >&2; exit 1; }
note() { echo "$1" >&2; }

# Every run of the source, a staged copy, brew or launchctl: no stdin, ten seconds.
tmo() { /usr/bin/timeout -k 2 10 "$@" </dev/null; }
timed_out() { [ "$1" -eq 124 ] || [ "$1" -eq 137 ]; }

# Moves the first line of $REST into $LINE; returns 1 when nothing is left. A loop over a here-string
# would need a temporary file, which the suite's sandbox does not allow.
pop_line() {
  [ -n "$REST" ] || return 1
  case "$REST" in
    *$'\n'*) LINE=${REST%%$'\n'*}; REST=${REST#*$'\n'} ;;
    *) LINE=$REST; REST="" ;;
  esac
}

# True when `ls -lde` lists any ACL entry (allow or deny). The first line is the path itself;
# entry lines look like " 0: group:everyone deny delete". An ls failure counts as an ACL.
has_acl() {
  REST=$(/bin/ls -lde "$1" 2>/dev/null) || return 0
  pop_line
  while pop_line; do
    if [[ $LINE =~ ^[[:space:]]*[0-9]+: ]]; then return 0; fi
  done
  return 1
}

# The one owner, write-mode and ACL rule for every path this script trusts. Sets PERMS (one
# reason per line, owner first) and PERM_MODE (empty when stat failed); returns 1 on any reason.
check_perms() {
  local st uid
  PERMS=""; PERM_MODE=""
  st=$(/usr/bin/stat -f '%u %Lp' "$1") || { PERMS="unreadable"; return 1; }
  uid=${st% *}; PERM_MODE=${st#* }
  [ "$uid" = "$EXPECT_UID" ] || PERMS="owner uid $uid, expected $EXPECT_UID"
  if [ $(( 8#$PERM_MODE & 8#022 )) -ne 0 ]; then PERMS="$PERMS${PERMS:+
}writable by group or others"; fi
  if has_acl "$1"; then PERMS="$PERMS${PERMS:+
}ACL entry"; fi
  [ -z "$PERMS" ]
}

# Each is tested itself, never through a symlink. They set DIR_REASON and COPY_REASON.
check_dir() {
  if [ -L "$1" ]; then DIR_REASON="symbolic link"; return 1; fi
  if [ ! -d "$1" ]; then DIR_REASON="not a directory"; return 1; fi
  check_perms "$1" || { DIR_REASON=${PERMS%%$'\n'*}; return 1; }
  return 0
}
check_copy() {
  if [ -L "$COPY" ]; then COPY_REASON="symbolic link"; return 1; fi
  if [ ! -f "$COPY" ]; then COPY_REASON="not a regular file"; return 1; fi
  check_perms "$COPY" || { COPY_REASON=${PERMS%%$'\n'*}; return 1; }
  if [ ! -x "$COPY" ]; then COPY_REASON="not executable"; return 1; fi
  return 0
}

# The trusted chain: /, /usr, /usr/local, /usr/local/libexec and the copy. With $1 = 0 the
# libexec directory (and so the copy) may be absent; with 1 everything must exist. Sets
# CHAIN_REASON, naming the path, on the first one that fails.
chain_check() {
  local p
  for p in "$TOP" "$PFX/usr" "$PFX/usr/local" "$LIBEXEC"; do
    if [ ! -e "$p" ] && [ ! -L "$p" ]; then
      if [ "$p" = "$LIBEXEC" ] && [ "$1" = 0 ]; then return 0; fi
      CHAIN_REASON="$p: missing"; return 1
    fi
    check_dir "$p" || { CHAIN_REASON="$p: $DIR_REASON"; return 1; }
  done
  if [ -e "$COPY" ] || [ -L "$COPY" ]; then
    check_copy || { CHAIN_REASON="$COPY: $COPY_REASON"; return 1; }
  elif [ "$1" = 1 ]; then
    CHAIN_REASON="$COPY: missing"; return 1
  fi
  return 0
}

# Homebrew's netbird: $(brew --prefix)/bin/netbird, brew being the first on PATH. Sets SRC; on
# failure sets SRC_REASON and returns 1.
resolve_source() {
  local brew prefix rc
  brew=$(command -v brew) || { SRC_REASON="brew: not found on PATH"; return 1; }
  prefix=$(tmo "$brew" --prefix 2>/dev/null); rc=$?
  if timed_out "$rc"; then SRC_REASON="$brew: --prefix timed out"; return 1; fi
  if [ "$rc" -ne 0 ] || [ -z "$prefix" ]; then SRC_REASON="$brew: --prefix failed (exit $rc)"; return 1; fi
  if [ "$TEST_MODE" = 1 ]; then
    case "$prefix" in
      "$ROOT"/*) ;;
      *) echo "brew prefix outside the test root: $prefix" >&2; exit 2 ;;
    esac
  fi
  SRC="$prefix/bin/netbird"
  if [ ! -f "$SRC" ] || [ ! -x "$SRC" ]; then
    SRC_REASON="$SRC: not a regular executable file"; return 1
  fi
  return 0
}

# Sets SRC_VER from the source's version command; on failure sets SRC_REASON.
source_runs() {
  local rc
  SRC_VER=$(tmo "$SRC" version 2>/dev/null); rc=$?
  if timed_out "$rc"; then SRC_REASON="$SRC: version timed out"; return 1; fi
  if [ "$rc" -ne 0 ] || [ -z "$SRC_VER" ]; then SRC_REASON="$SRC: version failed (exit $rc)"; return 1; fi
  return 0
}

plist_get() { "$PLISTBUDDY" -c "Print :$2" "$1" 2>/dev/null; }

# Returns 0 when plist $1 runs program $2: ProgramArguments[0] and, when the key exists, Program
# (launchd executes Program first). Otherwise sets PLIST_REASON, naming the key, and returns 1.
plist_runs() {
  local v
  v=$(plist_get "$1" ProgramArguments:0)
  if [ "$v" != "$2" ]; then PLIST_REASON="ProgramArguments[0] is '${v:-none}', not $2"; return 1; fi
  if v=$(plist_get "$1" Program) && [ "$v" != "$2" ]; then PLIST_REASON="Program is '$v', not $2"; return 1; fi
  return 0
}

# Test mode only: the plist is never a symbolic link, and its directory resolves, physically, to
# somewhere under the test root, so nothing is staged or renamed outside it. No plist, no check.
test_plist_guard() {
  local root dir
  [ "$TEST_MODE" = 1 ] || return 0
  [ -e "$PLIST" ] || [ -L "$PLIST" ] || return 0
  [ ! -L "$PLIST" ] || die "test mode: $PLIST is a symbolic link; refusing to write"
  root=$(cd "$ROOT" 2>/dev/null && pwd -P) || die "test mode: cannot resolve $ROOT"
  dir=$(cd "$PLISTDIR" 2>/dev/null && pwd -P) || die "test mode: cannot resolve $PLISTDIR"
  case "$dir" in
    "$root"/*) ;;
    *) die "test mode: $PLISTDIR resolves to $dir, outside the test root $root; refusing to write" ;;
  esac
}

# Sets LOADED to the program of the loaded system/netbird job and returns 0. Returns 2 when
# launchctl says there is no such job (exit 113), 1 when the program could not be read for any
# other reason; both set LOADED_REASON.
read_loaded() {
  local out rc re='^[[:space:]]*program = (.+)$'
  LOADED=""
  out=$(tmo "$LAUNCHCTL" print system/netbird 2>/dev/null); rc=$?
  if timed_out "$rc"; then LOADED_REASON="system/netbird: the loaded program could not be read: launchctl print timed out"; return 1; fi
  if [ "$rc" -eq 113 ]; then LOADED_REASON="system/netbird: not loaded"; return 2; fi
  if [ "$rc" -ne 0 ]; then LOADED_REASON="system/netbird: the loaded program could not be read: launchctl print failed (exit $rc)"; return 1; fi
  REST=$out
  while pop_line; do
    if [[ $LINE =~ $re ]]; then LOADED=${BASH_REMATCH[1]}; return 0; fi
  done
  LOADED_REASON="system/netbird: the loaded program could not be read: no program line in launchctl print"; return 1
}

# Sets DAEMON_VER from the source's status --json; on failure sets DAEMON_REASON.
daemon_version() {
  local out rc
  out=$(tmo "$SRC" status --json 2>/dev/null); rc=$?
  if timed_out "$rc"; then DAEMON_REASON="$SRC: status --json timed out"; return 1; fi
  if [ "$rc" -ne 0 ]; then DAEMON_REASON="$SRC: status --json failed (exit $rc)"; return 1; fi
  DAEMON_VER=$(printf '%s' "$out" | HOME=/var/empty /usr/bin/jq -r '.daemonVersion // empty' 2>/dev/null)
  if [ -z "$DAEMON_VER" ]; then DAEMON_REASON="$SRC: status --json has no daemonVersion"; return 1; fi
  return 0
}

# Test stages that wait for the suite: bounded, so a forgotten release cannot hang a run.
hold() {
  local i=0
  while [ ! -e "$ROOT/release" ]; do
    i=$((i + 1))
    [ "$i" -le 600 ] || die "test stage: no $ROOT/release after 60 s"
    /bin/sleep 0.1
  done
}

# Stages the source in a file of this run's own beside the copy, checks it, and renames it over
# the copy. A failure leaves the old copy; the trap removes the staged file.
install_copy() {
  local v rc
  if [ ! -d "$LIBEXEC" ]; then
    priv /bin/mkdir -m 0755 "$LIBEXEC" || [ -d "$LIBEXEC" ] \
      || die "staged copy failed: cannot create $LIBEXEC; copy left as it was"
    own "$LIBEXEC" || die "staged copy failed: cannot set the owner of $LIBEXEC; copy left as it was"
  fi
  STAGED_COPY=$(priv /usr/bin/mktemp "$LIBEXEC/.netbird.XXXXXX") \
    || { STAGED_COPY=""; die "staged copy failed: cannot create a temporary file in $LIBEXEC; copy left as it was"; }
  if ! priv /bin/cp "$SRC" "$STAGED_COPY" || ! priv /bin/chmod 0755 "$STAGED_COPY" || ! own "$STAGED_COPY"; then
    die "staged copy failed: cannot write $STAGED_COPY; copy left as it was"
  fi
  case "$STAGE" in
    bad-copy) printf '#!/bin/sh\nexit 1\n' > "$STAGED_COPY" ;;
    skew-copy) printf '#!/bin/sh\necho skewed\n' > "$STAGED_COPY" ;;
    hup-copy) kill -HUP $$ ;;
    hold-copy) hold ;;
  esac
  check_perms "$STAGED_COPY" || die "staged copy failed: $STAGED_COPY: ${PERMS%%$'\n'*}; copy left as it was"
  [ "$PERM_MODE" = 755 ] || die "staged copy failed: $STAGED_COPY: mode $PERM_MODE, expected 755; copy left as it was"
  v=$(tmo "$STAGED_COPY" version 2>/dev/null); rc=$?
  if timed_out "$rc"; then die "staged copy failed: $STAGED_COPY: version timed out; copy left as it was"; fi
  if [ "$rc" -ne 0 ] || [ "$v" != "$SRC_VER" ]; then
    die "staged copy failed: $STAGED_COPY: version answered '$v' (exit $rc), the source's is '$SRC_VER'; copy left as it was"
  fi
  priv /bin/mv -f "$STAGED_COPY" "$COPY" || die "staged copy failed: cannot move it into place; copy left as it was"
  STAGED_COPY=""
}

# Root's mktemp makes the staged plist 0600 root, which the unprivileged reads could not open: it
# gets its final mode and owner right after the copy, and again after the edits.
finish_staged_plist() {
  { priv /bin/chmod 0644 "$STAGED_PLIST" && own "$STAGED_PLIST"; } \
    || die "staged plist failed: cannot set the mode of $STAGED_PLIST; $PLIST left as it was"
}

# Sets ProgramArguments[0] of the plist, and Program when the key exists (never adding it), to $1
# through a staged file of this run's own beside it (its name does not end in .plist, so launchd
# never reads it), checked before the rename.
set_plist_program() {
  local has_program=0
  STAGED_PLIST=$(priv /usr/bin/mktemp "$PLISTDIR/.netbird.plist.XXXXXX") \
    || { STAGED_PLIST=""; die "staged plist failed: cannot create a temporary file in $PLISTDIR; $PLIST left as it was"; }
  priv /bin/cp "$PLIST" "$STAGED_PLIST" || die "staged plist failed: cannot copy $PLIST; it was left as it was"
  finish_staged_plist
  if [ "$STAGE" = hold-plist ]; then hold; fi
  if plist_get "$STAGED_PLIST" Program >/dev/null; then has_program=1; fi
  priv "$PLISTBUDDY" -c "Set :ProgramArguments:0 $1" "$STAGED_PLIST" >/dev/null 2>&1 \
    || die "staged plist failed: $PLIST: cannot set ProgramArguments[0]; it was left as it was"
  if [ "$has_program" = 1 ]; then
    priv "$PLISTBUDDY" -c "Set :Program $1" "$STAGED_PLIST" >/dev/null 2>&1 \
      || die "staged plist failed: $PLIST: cannot set Program; it was left as it was"
  fi
  if [ "$STAGE" = bad-plist ]; then printf 'not a plist' > "$STAGED_PLIST"; fi
  finish_staged_plist
  /usr/bin/plutil -lint "$STAGED_PLIST" >/dev/null 2>&1 \
    || die "staged plist failed: $STAGED_PLIST does not lint; $PLIST left as it was"
  plist_runs "$STAGED_PLIST" "$1" || die "staged plist failed: $STAGED_PLIST: $PLIST_REASON; $PLIST left as it was"
  priv /bin/mv -f "$STAGED_PLIST" "$PLIST" || die "staged plist failed: cannot move it into place; $PLIST left as it was"
  STAGED_PLIST=""
}

do_refresh() {
  local copy_changed=0 loaded_rc
  resolve_source || die "$SRC_REASON"
  source_runs || die "$SRC_REASON"
  chain_check 0 || die "unsafe path: $CHAIN_REASON"
  test_plist_guard
  if [ -e "$COPY" ] && /usr/bin/cmp -s "$COPY" "$SRC"; then
    :
  else
    install_copy
    copy_changed=1
    note "updated: $COPY"
  fi
  chain_check 1 || die "verify failed: $CHAIN_REASON"
  if [ ! -e "$PLIST" ]; then
    note "no service installed: provision.sh installs it; by hand: sudo $COPY service install && sudo $COPY service start"
    return 0
  fi
  if ! plist_runs "$PLIST" "$COPY"; then
    set_plist_program "$COPY"
    note "updated: $PLIST runs $COPY"
  fi
  read_loaded; loaded_rc=$?
  if [ "$loaded_rc" = 1 ]; then
    note "$LOADED_REASON"
    note "the daemon may still run Homebrew's binary until: sudo $COPY service restart (or a reboot) — $RESTART_RULE"
  elif [ "$loaded_rc" = 0 ] && [ "$LOADED" != "$COPY" ]; then
    note "the daemon still runs Homebrew's binary until: sudo $COPY service restart (or a reboot) — $RESTART_RULE"
  elif [ "$copy_changed" = 0 ] && [ "$loaded_rc" = 0 ] && daemon_version && [ "$DAEMON_VER" = "$SRC_VER" ]; then
    note "nothing to do"
  else
    note "the daemon runs the new copy from its next start: sudo $COPY service restart — $RESTART_RULE"
  fi
}

do_undo() {
  local loaded_rc
  resolve_source || die "$SRC_REASON"
  source_runs || die "$SRC_REASON"
  test_plist_guard
  if [ ! -e "$PLIST" ]; then note "no service installed: $PLIST does not exist, nothing to undo"; return 0; fi
  if plist_runs "$PLIST" "$SRC"; then
    read_loaded; loaded_rc=$?
    if [ "$loaded_rc" = 2 ] || { [ "$loaded_rc" = 0 ] && [ "$LOADED" = "$SRC" ]; }; then
      note "nothing to do: $PLIST already runs $SRC"
      return 0
    fi
    if [ "$loaded_rc" = 1 ]; then note "$LOADED_REASON"; fi
    note "$PLIST already runs $SRC, but the daemon has not reloaded it: sudo $SRC service restart (or a reboot) — $RESTART_RULE"
    return 0
  fi
  set_plist_program "$SRC"
  note "updated: $PLIST runs $SRC; the copy stays at $COPY"
  note "the change takes effect at the reload: sudo $SRC service restart (or a reboot) — $RESTART_RULE"
}

do_check() {
  local copy_ver rc
  [ -e "$PLIST" ] || die "plist: $PLIST: no such file"
  plist_runs "$PLIST" "$COPY" || die "plist: $PLIST: $PLIST_REASON"
  chain_check 1 || die "chain: $CHAIN_REASON"
  read_loaded || die "launchd: $LOADED_REASON"
  [ "$LOADED" = "$COPY" ] || die "launchd: loaded program is $LOADED, not $COPY: restart the service"
  resolve_source || die "$SRC_REASON"
  /usr/bin/cmp -s "$COPY" "$SRC" || die "copy: $COPY differs from $SRC: run dotfiles-run netbird-daemon-binary"
  copy_ver=$(tmo "$COPY" version 2>/dev/null); rc=$?
  if timed_out "$rc"; then die "copy: $COPY: version timed out"; fi
  if [ "$rc" -ne 0 ] || [ -z "$copy_ver" ]; then die "copy: $COPY: version failed (exit $rc)"; fi
  daemon_version || die "daemon: $DAEMON_REASON"
  [ "$DAEMON_VER" = "$copy_ver" ] \
    || die "daemon: daemonVersion $DAEMON_VER is not the copy's version $copy_ver: restart the service"
}

case "$MODE" in
  refresh) do_refresh ;;
  undo) do_undo ;;
  check) do_check ;;
esac
exit 0
