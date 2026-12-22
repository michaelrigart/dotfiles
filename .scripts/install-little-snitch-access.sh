#!/bin/bash -p
# Installs the Little Snitch agent access: the root helper (little-snitch-root.sh, beside this
# script) as /Library/PrivilegedHelperTools/be.netronix.little-snitch, then the sudo rule that
# lets the invoking user run its two words, as /private/etc/sudoers.d/little-snitch.
#   install-little-snitch-access.sh        (no argument)
# It refuses a directory above either target that is a link, not owned by root or writable by
# others, and a helper target that is not a plain file (the rule path is the rule process's).
# It installs the helper (staged, checked, moved), then starts ONE `sudo` call:
# little-snitch-sudo-rule.sh, which holds the lock, checks the whole sudo configuration,
# publishes the rule and puts the previous one back when it cannot confirm it. Nothing
# privileged runs after that call; its status is mapped here.
# Exit 0: both pieces are in place. 1: it refused or failed and the whole sudo configuration is
# known to pass, or was not checked and not touched. 2: an argument or an unusable test root.
# 3: it cannot say that the whole configuration passes, or knows that it does not.
# Lines start with installed: unchanged: refused: unsafe directory: rule left as it was:
# staged copy failed: or unsure:. Running it twice changes nothing.
# Tests: LITTLE_SNITCH_ACCESS_TEST_ROOT=<absolute directory> redirects the helper to
# <root>/PrivilegedHelperTools/be.netronix.little-snitch, the rule to <root>/sudoers.d/little-snitch
# and the whole-configuration check to `visudo -c -f <root>/sudoers`, expects the invoking user as
# owner, stops the directory walk at <root> and uses no sudo. There is no other test variable:
# tests/little-snitch-access.test.sh rewrites the four fixed lines below, and priv, in copies.
# Runs under macOS's bash 3.2 with -p (no BASH_ENV, no imported functions), and calls every tool
# by absolute path so PATH cannot fake a check.
set -u
trap '' PIPE
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

if [ $# -ne 0 ]; then echo "usage: install-little-snitch-access.sh (no argument)" >&2; exit 2; fi

SUDO=/usr/bin/sudo
HELPER_DIR=/Library/PrivilegedHelperTools
SUDOERS_DIR=/private/etc/sudoers.d
VISUDO=/usr/sbin/visudo

case $0 in */*) d=${0%/*}; [ -n "$d" ] || d=/ ;; *) d=. ;; esac
SCRIPT_DIR=$(CDPATH= cd -P -- "$d" && pwd -P) || exit 2
HELPER_SRC="$SCRIPT_DIR/little-snitch-root.sh"
RULE_SCRIPT="$SCRIPT_DIR/little-snitch-sudo-rule.sh"
USER_RE='^[a-z_][a-z0-9_-]*$'
PATH_RE='^/[A-Za-z0-9_./+-]+$'

TEST_MODE=0
if [ "${LITTLE_SNITCH_ACCESS_TEST_ROOT+set}" = set ]; then
  TEST_MODE=1
  ROOT=$LITTLE_SNITCH_ACCESS_TEST_ROOT
  case "$ROOT" in /*) ;; *) echo "test root must be absolute: $ROOT" >&2; exit 2 ;; esac
  while [ "$ROOT" != / ] && [ "${ROOT%/}" != "$ROOT" ]; do ROOT=${ROOT%/}; done
  [[ $ROOT =~ $PATH_RE ]] || { echo "test root has a character a rule cannot: $ROOT" >&2; exit 2; }
  [ -d "$ROOT" ] || { echo "test root is not a directory: $ROOT" >&2; exit 2; }
  HELPER_DIR="$ROOT/PrivilegedHelperTools"
  SUDOERS_DIR="$ROOT/sudoers.d"
  CHECK_ARGS=(-c -f "$ROOT/sudoers")
  EXPECT_UID=$(/usr/bin/id -u)
else
  ROOT=/
  CHECK_ARGS=(-c)
  EXPECT_UID=0
fi

if [ "$(/usr/bin/id -u)" = 0 ]; then
  echo "refused: run it as your own user; it uses sudo itself"; exit 1
fi
ME=$(/usr/bin/id -un)
if ! [[ $ME =~ $USER_RE ]]; then
  echo "refused: the user name '$ME' cannot be written in a sudo rule"; exit 1
fi
HELPER="$HELPER_DIR/be.netronix.little-snitch"
RULE_FILE="$SUDOERS_DIR/little-snitch"
RULE="$ME ALL=(root) NOPASSWD: $HELPER export, $HELPER restore"
if ! [[ $HELPER =~ $PATH_RE ]]; then
  echo "refused: the helper path holds a character a sudo rule cannot: $HELPER"; exit 1
fi

# The only place sudo appears: every privileged command goes through here.
priv() { if [ "$TEST_MODE" = 1 ]; then "$@"; else "$SUDO" "$@"; fi; }

STAGED=""
cleanup() { if [ -n "$STAGED" ]; then priv /bin/rm -f "$STAGED"; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT QUIT TERM

ACL_LINE='^[[:space:]]*[0-9]+:'
# True when `ls -lde` lists an ACL entry that allows anything. The first line is the file itself;
# entry lines look like " 0: group:everyone allow write". An ls failure, or no output, counts as
# allow: erring towards "allow" is the safe direction. No temp file is needed to read it.
has_allow_acl() {
  local out rest line
  out=$(/bin/ls -lde "$1" 2>/dev/null) || return 0
  [ -n "$out" ] || return 0
  case $out in *$'\n'*) rest=${out#*$'\n'} ;; *) return 1 ;; esac
  while [ -n "$rest" ]; do
    line=${rest%%$'\n'*}
    if [[ $line =~ $ACL_LINE ]] && [[ " $line " == *" allow "* ]]; then return 0; fi
    case $rest in *$'\n'*) rest=${rest#*$'\n'} ;; *) rest="" ;; esac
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

# Walks from $1 (its parent when it does not exist yet) up to the root. Sets BAD_DIR and
# DIR_REASON on the first unsafe one.
walk_dirs() {
  local d=$1
  if [ ! -e "$d" ] && [ ! -L "$d" ]; then d=${d%/*}; [ -n "$d" ] || d=/; fi
  while :; do
    if ! check_dir "$d"; then BAD_DIR=$d; return 1; fi
    if [ "$d" = "$ROOT" ] || [ "$d" = / ]; then return 0; fi
    d=${d%/*}; [ -n "$d" ] || d=/
  done
}

# Sets HELPER_WHY and returns 1 when $1 is not exactly the helper: a regular file that is no
# link, safely owned, mode 755, the source's content. Decides "unchanged" and "the staged copy
# is good" alike.
helper_ok() {
  if [ -L "$1" ] || [ ! -f "$1" ]; then HELPER_WHY="not a regular file"; return 1; fi
  check_perms "$1" || { HELPER_WHY=${PERMS%%$'\n'*}; return 1; }
  if [ "$PERM_MODE" != 755 ]; then HELPER_WHY="mode $PERM_MODE, expected 755"; return 1; fi
  if ! /usr/bin/cmp -s "$1" "$HELPER_SRC"; then HELPER_WHY="content differs from the source"; return 1; fi
  return 0
}

for f in "$HELPER_SRC" "$RULE_SCRIPT"; do
  [ -f "$f" ] || { echo "refused: $f: the source file is missing"; exit 1; }
done

if ! walk_dirs "$HELPER_DIR"; then echo "unsafe directory: $BAD_DIR: $DIR_REASON"; exit 1; fi
if [ ! -d "$SUDOERS_DIR" ] && [ ! -L "$SUDOERS_DIR" ]; then
  echo "unsafe directory: $SUDOERS_DIR: not a directory"; exit 1
fi
if ! walk_dirs "$SUDOERS_DIR"; then echo "unsafe directory: $BAD_DIR: $DIR_REASON"; exit 1; fi
# The rule path is not looked at here: the rule process decides everything about it, under its lock.
if { [ -e "$HELPER" ] || [ -L "$HELPER" ]; } && { [ -L "$HELPER" ] || [ ! -f "$HELPER" ]; }; then
  echo "refused: $HELPER: not a regular file"; exit 1
fi

if helper_ok "$HELPER"; then
  echo "unchanged: $HELPER"
else
  if [ ! -d "$HELPER_DIR" ]; then
    if ! priv /bin/mkdir -m 0755 "$HELPER_DIR"; then
      echo "staged copy failed: cannot create $HELPER_DIR; nothing installed"; exit 1
    fi
    if ! walk_dirs "$HELPER_DIR"; then echo "unsafe directory: $BAD_DIR: $DIR_REASON"; exit 1; fi
  fi
  if ! STAGED=$(priv /usr/bin/mktemp "$HELPER_DIR/.be.netronix.little-snitch.XXXXXX"); then
    STAGED=""; echo "staged copy failed: cannot create a temporary file; nothing installed"; exit 1
  fi
  if ! priv /bin/cp "$HELPER_SRC" "$STAGED" || ! priv /bin/chmod 0755 "$STAGED"; then
    echo "staged copy failed: cannot write $STAGED; nothing installed"; exit 1
  fi
  if ! helper_ok "$STAGED"; then
    echo "staged copy failed: $HELPER_WHY; nothing installed"; exit 1
  fi
  if ! priv /bin/mv -f "$STAGED" "$HELPER"; then
    echo "staged copy failed: cannot move it into place; nothing installed"; exit 1
  fi
  STAGED=""
  echo "installed: $HELPER"
fi

# From here on a signal changes nothing: the one call below ends by itself, and nothing runs
# after it.
trap '' HUP INT QUIT TERM
priv /bin/bash -p "$RULE_SCRIPT" "$SUDOERS_DIR" "$RULE" "$VISUDO" "${CHECK_ARGS[@]}"
ST=$?

CLOSING="Little Snitch access in place: the helper and its sudo rule."
case $ST in
  0) echo "installed: $RULE_FILE"; echo "$CLOSING"; exit 0 ;;
  20) echo "unchanged: $RULE_FILE"; echo "$CLOSING"; exit 0 ;;
  75) echo "refused: $SUDOERS_DIR: another run holds the lock on it; the rule is as it was"; exit 1 ;;
  22) echo "refused: $SUDOERS_DIR: the folder cannot be opened or locked, or the arguments were unusable; the rule is as it was"; exit 1 ;;
  23) echo "refused: status 23: the whole sudo configuration did not pass before the sudo rule was touched; the rule is as it was; run: sudo visudo -c"; exit 3 ;;
  24) echo "refused: $RULE_FILE: it could not be examined, or holds something other than one rule of this form; the rule is as it was"; exit 1 ;;
  25) echo "staged copy failed: the new rule could not be staged or did not pass alone; the rule is as it was"; exit 1 ;;
  27) echo "rule left as it was: the new rule was not confirmed after the move; the previous rule is back and the configuration passes"; exit 1 ;;
  30) echo "unsure: status 30: the rename of the new rule reported a failure and nothing was touched after it; $RULE_FILE is as it was or holds the new rule, and a .little-snitch.*.previous name in $SUDOERS_DIR holds the earlier rule when there was one; run: sudo visudo -c"; exit 3 ;;
  31) echo "unsure: status 31: undoing the new rule (putting the previous one back, or removing the new one when there was none) reported a failure; the state of $RULE_FILE is not known, and a .little-snitch.*.previous name may still be in $SUDOERS_DIR; run: sudo visudo -c"; exit 3 ;;
  32) echo "unsure: status 32: the previous rule is back, but the whole sudo configuration still does not pass; run: sudo visudo -c"; exit 3 ;;
  *) echo "unsure: status $ST: the rule step ended with it: it did not finish, or sudo did not run it; run: sudo visudo -c"; exit 3 ;;
esac
