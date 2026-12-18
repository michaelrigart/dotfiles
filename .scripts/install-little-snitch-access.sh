#!/bin/bash -p
# Installs the Little Snitch root helper (little-snitch-root.sh, beside this script) as
# /Library/PrivilegedHelperTools/be.netronix.little-snitch, and the sudo rule that lets the
# invoking user run its two words without a password, as /private/etc/sudoers.d/little-snitch.
#   install-little-snitch-access.sh
# It takes no argument. Exit 0: done. Exit 1: it refused or failed, and the whole sudo
# configuration is known to pass, or was never touched. Exit 3: it cannot say that the whole
# configuration passes after what it did (run sudo visudo -c). Exit 2: a usage error.
# Both directories are checked before anything is written: a link, a directory not owned by root
# or writable by others, or a target that is not a regular file is refused and never fixed. The
# whole sudo configuration is checked before anything changes. The helper goes first, the rule
# second; a copy that already matches is left alone. The rule is checked alone before it is
# published, and published in one privileged call together with the check of the whole sudo
# configuration, which puts the previous rule back when that check fails, so no sudo has to start
# once the configuration may be broken. Writes use sudo.
# Tests: LITTLE_SNITCH_ACCESS_TEST_ROOT=<absolute directory> redirects the helper to
# <root>/PrivilegedHelperTools/be.netronix.little-snitch, the rule to <root>/sudoers.d/little-snitch
# and the whole-configuration check to `visudo -c -f <root>/sudoers`, expects the invoking user as
# owner, stops the directory walk at <root> and uses no sudo; LITTLE_SNITCH_ACCESS_TEST_STAGE=bad-rule
# (test mode only) puts an invalid line in the staged rule. Outside test mode either variable is
# refused. The suite runs outside test mode only on a copy whose four fixed lines are rewritten.
# Runs under macOS's bash 3.2 with -p (no BASH_ENV, no imported functions), and calls every tool
# by absolute path so PATH cannot fake a check.
set -u

SUDO=/usr/bin/sudo
HELPER_DIR=/Library/PrivilegedHelperTools
SUDOERS_DIR=/private/etc/sudoers.d
VISUDO=/usr/sbin/visudo

if [ $# -ne 0 ]; then echo "unknown argument: $1" >&2; exit 2; fi

case $0 in */*) d=${0%/*}; [ -n "$d" ] || d=/ ;; *) d=. ;; esac
SCRIPT_DIR=$(CDPATH= cd -P -- "$d" && pwd -P) || exit 2
SOURCE="$SCRIPT_DIR/little-snitch-root.sh"

TEST_MODE=0
CHECK_ARGS=(-c)
if [ "${LITTLE_SNITCH_ACCESS_TEST_ROOT+set}" = set ]; then
  TEST_MODE=1
  ROOT=$LITTLE_SNITCH_ACCESS_TEST_ROOT
  case "$ROOT" in /*) ;; *) echo "test root must be an absolute directory: $ROOT" >&2; exit 2 ;; esac
  while [ "$ROOT" != / ] && [ "${ROOT%/}" != "$ROOT" ]; do ROOT=${ROOT%/}; done
  [ -d "$ROOT" ] || { echo "test root is not a directory: $ROOT" >&2; exit 2; }
  PATH_CHARS='^[A-Za-z0-9_./+-]+$'
  [[ $ROOT =~ $PATH_CHARS ]] || { echo "test root has a character a sudoers rule cannot name: $ROOT" >&2; exit 2; }
  if [ "${LITTLE_SNITCH_ACCESS_TEST_STAGE+set}" = set ] && [ "$LITTLE_SNITCH_ACCESS_TEST_STAGE" != bad-rule ]; then
    echo "unknown LITTLE_SNITCH_ACCESS_TEST_STAGE: $LITTLE_SNITCH_ACCESS_TEST_STAGE" >&2; exit 2
  fi
  echo "test mode: $ROOT" >&2
  HELPER_DIR="$ROOT/PrivilegedHelperTools"
  SUDOERS_DIR="$ROOT/sudoers.d"
  CHECK_ARGS=(-c -f "$ROOT/sudoers")
  EXPECT_UID=$(/usr/bin/id -u)
else
  if [ "${LITTLE_SNITCH_ACCESS_TEST_STAGE+set}" = set ]; then
    echo "test variable set outside test mode" >&2; exit 2
  fi
  ROOT=/
  EXPECT_UID=0
fi
HELPER_TARGET="$HELPER_DIR/be.netronix.little-snitch"
RULE_TARGET="$SUDOERS_DIR/little-snitch"

if [ "$(/usr/bin/id -u)" = 0 ]; then
  echo "run it as your own user; it uses sudo itself"; exit 1
fi
USER_NAME=$(/usr/bin/id -un)
USER_RE='^[a-z_][a-z0-9_-]*$'
[[ $USER_NAME =~ $USER_RE ]] || { echo "user name not usable in a sudoers rule: $USER_NAME"; exit 1; }
RULE="$USER_NAME ALL=(root) NOPASSWD: $HELPER_TARGET export, $HELPER_TARGET restore"
if [ "$TEST_MODE" = 1 ] && [ "${LITTLE_SNITCH_ACCESS_TEST_STAGE:-}" = bad-rule ]; then
  RULE="$RULE
this is not a sudoers line ("
fi

# The only place sudo appears: every privileged command goes through here.
priv() { if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }

STAGED_HELPER=""; STAGED_RULE=""
cleanup() {
  [ -n "$STAGED_HELPER" ] && priv /bin/rm -f "$STAGED_HELPER"
  [ -n "$STAGED_RULE" ] && priv /bin/rm -f "$STAGED_RULE"
  return 0
}
trap cleanup EXIT
trap 'exit 1' HUP INT QUIT TERM

# True when `ls -lde` lists an ACL entry that allows anything. The first line is the file
# itself; entry lines look like " 0: group:everyone inherited allow write". An ls failure, or
# no output, counts as allow: erring towards "allow" is the safe direction. The lines are walked
# with parameter expansion: a here-string needs a temp file, and bash 3.2 that cannot make one
# runs no loop at all, which would read as "no ACL".
has_allow_acl() {
  local out rest line first=1
  out=$(/bin/ls -lde "$1" 2>/dev/null) || return 0
  [ -n "$out" ] || return 0
  rest=$out
  while :; do
    case $rest in
      *$'\n'*) line=${rest%%$'\n'*}; rest=${rest#*$'\n'} ;;
      *) line=$rest; rest="" ;;
    esac
    if [ "$first" = 1 ]; then first=0
    elif [[ $line =~ ^[[:space:]]*[0-9]+: ]] && [[ " $line " == *" allow "* ]]; then return 0; fi
    [ -n "$rest" ] || break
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
  if has_allow_acl "$1"; then PERMS="$PERMS${PERMS:+
}allow ACL entry"; fi
  [ -z "$PERMS" ]
}

# Sets DIR_REASON and returns 1 when $1 is not a safe directory.
check_dir() {
  if [ -L "$1" ]; then DIR_REASON="symbolic link"; return 1; fi
  if [ ! -d "$1" ]; then DIR_REASON="not a directory"; return 1; fi
  check_perms "$1" || { DIR_REASON=${PERMS%%$'\n'*}; return 1; }
  return 0
}

# Walks from $1 (its parent when it does not exist yet and $2 is 1) up to the root. Sets BAD_DIR
# and DIR_REASON on the first unsafe one.
walk_dirs() {
  local d=$1
  if [ "$2" = 1 ] && [ ! -e "$d" ] && [ ! -L "$d" ]; then d=${d%/*}; [ -n "$d" ] || d=/; fi
  while :; do
    if ! check_dir "$d"; then BAD_DIR=$d; return 1; fi
    if [ "$d" = "$ROOT" ] || [ "$d" = / ]; then return 0; fi
    d=${d%/*}; [ -n "$d" ] || d=/
  done
}

# Both directories: the helper's may be missing (it is created), the rule's must exist.
walk_both() {
  walk_dirs "$HELPER_DIR" 1 || return 1
  walk_dirs "$SUDOERS_DIR" 0
}

# Sets REASON and returns 1 when the target exists and is not a regular file.
check_kind() {
  if [ -L "$1" ] || { [ -e "$1" ] && [ ! -f "$1" ]; }; then REASON="not a regular file"; return 1; fi
  return 0
}

# True when $1 is the helper as it should be installed.
helper_ok() {
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  check_perms "$1" || return 1
  [ "$PERM_MODE" = 755 ] || return 1
  /usr/bin/cmp -s "$1" "$SOURCE"
}

# True when $1 is the rule as it should be installed (read through priv: a real one is mode 440).
rule_ok() {
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  check_perms "$1" || return 1
  [ "$PERM_MODE" = 440 ] || return 1
  printf '%s\n' "$RULE" | priv /usr/bin/cmp -s - "$1"
}

[ -f "$SOURCE" ] || { echo "missing helper source: $SOURCE"; exit 1; }

if ! walk_both; then
  echo "unsafe directory: $BAD_DIR: $DIR_REASON"; exit 1
fi
# One run at a time. A run whose check fails puts the previous rule back; if another run had
# replaced that rule in the meantime, the put-back would undo the other run's success. The lock
# is a flock on the open file description of fd 9 (the directory, known to be root-owned and not a
# link after the walk): it outlives the perl that takes it and the kernel drops it when this
# process ends, however it ends, so it cannot go stale. It is taken before the first check, so the
# checks, the publication and the final verify all run under it.
if ! exec 9<"$SUDOERS_DIR"; then echo "refused: cannot lock $SUDOERS_DIR; nothing changed"; exit 1; fi
/usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<&=9") or exit 2; flock($f, LOCK_EX|LOCK_NB) or exit 75'
LOCKRC=$?
if [ "$LOCKRC" = 75 ]; then
  echo "refused: another run of this installer holds the lock on $SUDOERS_DIR; nothing changed"; exit 1
elif [ "$LOCKRC" != 0 ]; then
  echo "refused: cannot lock $SUDOERS_DIR; nothing changed"; exit 1
fi
for t in "$HELPER_TARGET" "$RULE_TARGET"; do
  if ! check_kind "$t"; then echo "refused: $t: $REASON"; exit 1; fi
done

# Nothing changes while the whole sudo configuration is already broken: every state the
# publication passes through must be a configuration that passes. Run on every path.
if ! CHECK_OUT=$(priv "$VISUDO" "${CHECK_ARGS[@]}" 2>&1); then
  echo "refused: the whole sudo configuration check did not pass, or sudo did not run it; nothing changed; run: sudo visudo -c"
  printf '%s\n' "$CHECK_OUT"
  exit 1
fi

# An existing rule file that is not exactly one rule of this form (a user, ALL=(root) NOPASSWD:,
# a path with export, the same path with restore) is refused, and nothing changes: neither it nor
# its replacement defines an alias or a Defaults line, which is what lets the publication swap one
# for the other and still have a configuration that passes.
rule_form_ok() {
  local content body user rest p1 after p2 path_re
  content=$(priv /bin/cat "$1" && echo x) || return 1
  content=${content%x}
  body=${content%$'\n'}
  [ "$body"$'\n' = "$content" ] || return 1
  case $body in *$'\n'*) return 1 ;; esac
  user=${body%% *}
  [[ $user =~ $USER_RE ]] || return 1
  rest=${body#* }
  case $rest in 'ALL=(root) NOPASSWD: '*) ;; *) return 1 ;; esac
  rest=${rest#'ALL=(root) NOPASSWD: '}
  case $rest in *' export, '*) ;; *) return 1 ;; esac
  p1=${rest%%' export, '*}
  after=${rest#*' export, '}
  p2=${after%' restore'}
  [ "$p2 restore" = "$after" ] || return 1
  [ "$p1" = "$p2" ] || return 1
  path_re='^/[^[:space:],]*$'
  [[ $p1 =~ $path_re ]]
}
if [ -e "$RULE_TARGET" ] && ! rule_ok "$RULE_TARGET" && ! rule_form_ok "$RULE_TARGET"; then
  echo "refused: $RULE_TARGET could not be read, or holds something other than one rule of this form; nothing changed"
  exit 1
fi

# The helper first.
HELPER_STATE=unchanged
if ! helper_ok "$HELPER_TARGET"; then
  HELPER_STATE=installed
  if [ ! -d "$HELPER_DIR" ]; then
    if ! priv /bin/mkdir -m 0755 "$HELPER_DIR"; then
      echo "staged copy failed: cannot create $HELPER_DIR; target left as it was"; exit 1
    fi
    if ! walk_both; then echo "unsafe directory: $BAD_DIR: $DIR_REASON"; exit 1; fi
  fi
  if ! STAGED_HELPER=$(priv /usr/bin/mktemp "$HELPER_DIR/.be.netronix.little-snitch.XXXXXX"); then
    STAGED_HELPER=""; echo "staged copy failed: cannot create a temporary file in $HELPER_DIR; target left as it was"; exit 1
  fi
  if ! priv /bin/cp "$SOURCE" "$STAGED_HELPER" || ! priv /bin/chmod 0755 "$STAGED_HELPER"; then
    echo "staged copy failed: cannot write $STAGED_HELPER; target left as it was"; exit 1
  fi
  if ! helper_ok "$STAGED_HELPER"; then
    echo "staged copy failed: $STAGED_HELPER is not the helper; target left as it was"; exit 1
  fi
  if ! priv /bin/mv -f "$STAGED_HELPER" "$HELPER_TARGET"; then
    echo "staged copy failed: cannot move it into place; target left as it was"; exit 1
  fi
  STAGED_HELPER=""
fi

# The rule second.
RULE_STATE=unchanged
if ! rule_ok "$RULE_TARGET"; then
  RULE_STATE=installed
  if ! STAGED_RULE=$(priv /usr/bin/mktemp "$SUDOERS_DIR/.little-snitch.XXXXXX"); then
    STAGED_RULE=""; echo "staged copy failed: cannot create a temporary file in $SUDOERS_DIR; target left as it was"; exit 1
  fi
  if ! printf '%s\n' "$RULE" | priv /usr/bin/tee "$STAGED_RULE" >/dev/null || ! priv /bin/chmod 0440 "$STAGED_RULE"; then
    echo "staged copy failed: cannot write $STAGED_RULE; rule left as it was"; exit 1
  fi
  if ! rule_ok "$STAGED_RULE"; then
    echo "staged copy failed: $STAGED_RULE is not the rule, or sudo did not read it; rule left as it was"; exit 1
  fi
  if ! VISUDO_OUT=$(priv "$VISUDO" -c -f "$STAGED_RULE" 2>&1); then
    echo "staged copy failed: the check of the rule alone did not pass, or sudo did not run it; rule left as it was"
    printf '%s\n' "$VISUDO_OUT"
    exit 1
  fi
  # One privileged call: keep the previous rule aside, move the new one into place, check the
  # whole configuration, and put the previous rule back when that fails. The configuration
  # passed before the call (the pre-check), the new rule passed alone, and both it and the rule
  # it replaces are one line that defines nothing (the form check), so swapping one for the
  # other keeps the configuration passing: every state the call can be cut in is a passing
  # configuration, even after a SIGKILL or a power loss. The previous rule is a hard link under
  # a dot name (sudo ignores it), so the live path holds it until the atomic rename. The check
  # after the move stays as the proof, and another one follows a put-back. The command also
  # ignores HUP, INT, QUIT, TERM and PIPE itself (its children inherit that), whatever sudo does
  # with signals, so a Ctrl-C, a closed terminal or a closed stderr pipe cannot stop it halfway.
  # The check outputs are kept in variables and printed only at the end, after the rule is back,
  # so no write can come between the move and the put-back. Exit 3: the rule could not be put in
  # place, nothing moved (a link made to the previous rule is removed again). Exit 4: the new
  # rule failed the check, the rule is back as it was and the configuration passes. Exit 5:
  # putting the rule back failed. Exit 6: the rule is back as it was, but the configuration
  # still does not pass.
  PUBLISH='trap "" HUP INT QUIT TERM PIPE; staged=$1; target=$2; prev=$3; visudo=$4; shift 4; /bin/rm -f "$prev" || exit 3; if [ -e "$target" ]; then /bin/ln "$target" "$prev" || exit 3; fi; /bin/mv -f "$staged" "$target" || { /bin/rm -f "$prev"; exit 3; }; out=$("$visudo" "$@" 2>&1) && { /bin/rm -f "$prev"; exit 0; }; if [ -e "$prev" ]; then /bin/mv -f "$prev" "$target" || { printf "%s\n" "$out" >&2; exit 5; }; else /bin/rm -f "$target" || { printf "%s\n" "$out" >&2; exit 5; }; fi; out2=$("$visudo" "$@" 2>&1) && { printf "%s\n" "$out" >&2; exit 4; }; printf "%s\n%s\n" "$out" "$out2" >&2; exit 6'
  # The installer ignores the same signals for the call, so none of them runs the exit trap's
  # sudo cleanup while the configuration may be broken.
  trap '' HUP INT QUIT TERM
  priv /bin/bash -p -c "$PUBLISH" publish "$STAGED_RULE" "$RULE_TARGET" "$STAGED_RULE.previous" "$VISUDO" "${CHECK_ARGS[@]}"
  prc=$?
  # Settle the staged name before the exit trap comes back: after the call started nothing may
  # run sudo on it, except when the move itself failed (exit 3) and it is still there.
  STAGED_PATH=$STAGED_RULE
  [ "$prc" = 3 ] || STAGED_RULE=""
  # A signal after an outcome that leaves the configuration unsure must not read as exit 1,
  # which says the configuration is known to pass or was never touched.
  trap 'exit 3' HUP INT QUIT TERM
  case "$prc" in 0|3|4) trap 'exit 1' HUP INT QUIT TERM ;; esac
  if [ "$prc" = 4 ]; then
    echo "rule left as it was: $RULE_TARGET: the whole-configuration check failed with the new rule in place"
    exit 1
  elif [ "$prc" = 3 ]; then
    echo "staged copy failed: cannot put the rule in place; rule left as it was"; exit 1
  elif [ "$prc" = 5 ]; then
    echo "the whole-configuration check failed with the new rule in place, and putting the rule back failed: $RULE_TARGET may hold the new rule; run: sudo visudo -c"
    exit 3
  elif [ "$prc" = 6 ]; then
    echo "rule left as it was: $RULE_TARGET, but the whole sudo configuration still does not pass; run: sudo visudo -c"
    exit 3
  elif [ "$prc" != 0 ]; then
    # Cut short, or sudo's own exit 1 (a cancelled password prompt): say neither more nor less
    # than what is known.
    echo "publication did not finish cleanly (exit $prc): $RULE_TARGET may hold the new rule, the previous one or none, the staged copy $STAGED_PATH may remain (sudo ignores it), and the sudo configuration may not pass; run: sudo visudo -c"
    exit 3
  fi
  STAGED_RULE=""
fi

if ! walk_both; then
  echo "verify failed: unsafe directory $BAD_DIR: $DIR_REASON"; exit 1
fi
if ! helper_ok "$HELPER_TARGET"; then echo "verify failed: $HELPER_TARGET is not the helper"; exit 1; fi
if ! rule_ok "$RULE_TARGET"; then echo "verify failed: $RULE_TARGET is not the rule, or sudo did not read it"; exit 1; fi

echo "$HELPER_STATE: $HELPER_TARGET"
echo "$RULE_STATE: $RULE_TARGET"
echo "Little Snitch access in place: the helper and its sudo rule."
