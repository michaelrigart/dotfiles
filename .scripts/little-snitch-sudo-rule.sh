#!/bin/bash -p
# Publishes the sudo rule of the Little Snitch agent access. Only install-little-snitch-access.sh
# runs it, as root, in one `sudo` call; sudo gives its command neither the caller's descriptors
# nor its signal dispositions, so everything that reads or changes the rule happens here: the
# lock, the checks, the staging, the one rename, the put-back and the cleanup.
#   /bin/bash -p little-snitch-sudo-rule.sh <sudoers.d> <rule line> <visudo> <whole-check args...>
# The rule file is <sudoers.d>/little-snitch. The whole-check arguments are exactly `-c`, or
# exactly `-c -f <absolute path>`; with them `<visudo>` checks the whole sudo configuration. It
# prints nothing on stdout, and on stderr only what visudo printed when a check failed, last.
# One status:
#    0  the rule was published and the whole configuration passes
#   20  it already was the rule, and the whole configuration passes; the file is untouched
#   75  another run holds the lock; nothing changed
#   22  the folder cannot be opened or locked, or the arguments are unusable; nothing changed
#   23  the whole configuration did not pass before anything changed
#   24  the rule file cannot be examined or is not a regular file (decided before the first
#       check), or is not one rule of this form
#   25  the new rule could not be staged, or did not pass alone; the rule file is as it was
#   27  the new rule was not confirmed after the rename; the previous rule is back and the
#       configuration passes
#   30  the rename reported a failure; nothing was touched after it
#   31  putting the previous rule back reported a failure
#   32  the previous rule is back, but the configuration still does not pass
# It never exits 1 or 2 on purpose: those are sudo's and bash's own.
# Why every state it can be cut in is a configuration that passes: the configuration passed
# before the first change (step 1); the new rule passes alone (step 4); the new rule and any rule
# it replaces are one line of the form, which defines no alias and no Defaults (steps 2 and 3);
# its two dot names are new in this run, so nothing that passed in step 1 names them, and sudo
# ignores them in the folder. Swapping one such line for another keeps the configuration passing,
# wherever the process is cut. The checks after the rename are the proof and the way back, not
# what the safety rests on. A run cut by SIGKILL, and one that ends with status 30 or 31, can
# leave its two dot names: they are harmless and no later run removes them.
# No step acts on "it is not there" or "it did not happen" from a test that also fails on an
# error: whether a rule file exists is asked once, with the errno, and a rename that reports a
# failure is never classified.
# The one fixed line below is the rename that publishes the rule; tests/little-snitch-access.test.sh
# rewrites it in a copy to reach the rename's failures.
# Runs under macOS's bash 3.2 with -p (no BASH_ENV, no imported functions).
trap '' HUP INT QUIT TERM PIPE
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
LC_ALL=C
umask 077
export PATH LC_ALL
unset BASH_ENV ENV

MV=/bin/mv

KEPT=""
NEW=""
STAGED=0
PREV=""
COPIED=0

# The one end of every path. Statuses 30 and 31 remove nothing. Every other status removes the
# staged file while that name is still this run's (STAGED, cleared once the rename succeeded).
# The copy of the previous rule is removed for status 0, and for 25 (nothing was renamed yet);
# every other path that made it renamed it back (27, 32) or keeps it (30, 31).
finish() {
  local st=$1
  if [ "$st" != 30 ] && [ "$st" != 31 ] && [ "$STAGED" = 1 ]; then /bin/rm -f "$NEW" 2>/dev/null; fi
  if { [ "$st" = 0 ] || [ "$st" = 25 ]; } && [ "$COPIED" = 1 ]; then /bin/rm -f "$PREV" 2>/dev/null; fi
  if [ -n "$KEPT" ]; then printf '%s\n' "$KEPT" >&2 || :; fi
  exit "$st"
}

# One rule of the form: a user name, `ALL=(root) NOPASSWD: <path> export, <path> restore`, the
# same path twice, nothing else.
FORM='^([a-z_][a-z0-9_-]*) ALL=\(root\) NOPASSWD: (/[A-Za-z0-9_./+-]+) export, (/[A-Za-z0-9_./+-]+) restore$'
form_ok() {
  case $1 in *$'\n'*) return 1 ;; esac
  [[ $1 =~ $FORM ]] || return 1
  [ "${BASH_REMATCH[2]}" = "${BASH_REMATCH[3]}" ]
}

# Runs visudo with the given arguments; the output of a failing call is the one kept.
run_visudo() {
  local out
  out=$("$VISUDO" "$@" 2>&1 </dev/null) && return 0
  KEPT=$out
  return 1
}

line_matches() { printf '%s\n' "$RULE" | /usr/bin/cmp -s - "$1"; }

# True when `ls -lde` prints one line: no ACL entry. No output counts as an ACL.
acl_free() {
  local out
  out=$(/bin/ls -lde "$1" 2>/dev/null) || return 1
  [ -n "$out" ] || return 1
  case $out in *$'\n'*) return 1 ;; esac
  return 0
}

[ $# -ge 4 ] || finish 22
DIR=$1
RULE=$2
VISUDO=$3
shift 3
case $DIR in /*) ;; *) finish 22 ;; esac
[ -d "$DIR" ] && [ ! -L "$DIR" ] || finish 22
case $VISUDO in /*) ;; *) finish 22 ;; esac
[ -f "$VISUDO" ] && [ -x "$VISUDO" ] || finish 22
ARGS_OK=0
if [ $# -eq 1 ] && [ "$1" = -c ]; then
  ARGS_OK=1
elif [ $# -eq 3 ] && [ "$1" = -c ] && [ "$2" = -f ]; then
  case $3 in /*) ARGS_OK=1 ;; esac
fi
[ "$ARGS_OK" = 1 ] || finish 22
CHECK=("$@")
TARGET=$DIR/little-snitch

{ exec 9<"$DIR"; } 2>/dev/null || finish 22
/usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<&=9") or exit 2; flock($f, LOCK_EX|LOCK_NB) and exit 0; exit(($!{EWOULDBLOCK} || $!{EAGAIN}) ? 75 : 2)' 2>/dev/null
case $? in
  0) ;;
  75) finish 75 ;;
  *) finish 22 ;;
esac

# 0. Whether anything is at the rule path, and that it is a regular file, before the first check:
# visudo never reads a FIFO or follows a link at that path.
/usr/bin/perl -e 'exit 0 if lstat($ARGV[0]); exit($!{ENOENT} ? 3 : 4)' "$TARGET" 2>/dev/null
case $? in
  0) HAVE=1 ;;
  3) HAVE=0 ;;
  *) finish 24 ;;
esac
if [ "$HAVE" = 1 ] && { [ -L "$TARGET" ] || [ ! -f "$TARGET" ]; }; then finish 24; fi

# 1. The whole configuration passes before anything changes.
run_visudo "${CHECK[@]}" || finish 23

# 2. The new rule is one rule of the form.
form_ok "$RULE" || finish 25

# 3. The rule file, when step 0 found one.
if [ "$HAVE" = 1 ]; then
  if line_matches "$TARGET" && [ -O "$TARGET" ] \
     && [ "$(/usr/bin/stat -f %Lp "$TARGET" 2>/dev/null)" = 440 ] && acl_free "$TARGET"; then
    finish 20
  fi
  content=$(/bin/cat "$TARGET" && echo x) || finish 24
  content=${content%x}
  size=$(/usr/bin/wc -c <"$TARGET") || finish 24
  [ $((size)) -eq "${#content}" ] || finish 24
  case $content in *$'\n') ;; *) finish 24 ;; esac
  form_ok "${content%$'\n'}" || finish 24
fi

# 4. Stage the new rule and check it alone.
NEW=$(/usr/bin/mktemp "$DIR/.little-snitch.XXXXXX" 2>/dev/null) && [ -n "$NEW" ] || finish 25
STAGED=1
printf '%s\n' "$RULE" >"$NEW" 2>/dev/null || finish 25
/bin/chmod 0440 "$NEW" 2>/dev/null || finish 25
line_matches "$NEW" || finish 25
run_visudo -c -f "$NEW" || finish 25

# 5. Keep the previous rule under a dot name, which sudo ignores: the bytes checked in step 3,
# in a file this process creates, so nothing that can still write the old file reaches it.
if [ "$HAVE" = 1 ]; then
  PREV=$NEW.previous
  ( set -C; : >"$PREV" ) 2>/dev/null || finish 25
  COPIED=1
  printf '%s' "$content" >"$PREV" 2>/dev/null || finish 25
  /bin/chmod 0440 "$PREV" 2>/dev/null || finish 25
fi

# 6. The one rename. A reported failure is not classified: nothing more is touched.
"$MV" -f "$NEW" "$TARGET" 2>/dev/null || finish 30
STAGED=0

# 7. The whole configuration again, and the rule file is the rule.
if run_visudo "${CHECK[@]}" && line_matches "$TARGET"; then finish 0; fi

# 8. Put back.
if [ "$HAVE" = 1 ]; then
  /bin/mv -f "$PREV" "$TARGET" 2>/dev/null || finish 31
  COPIED=0
else
  /bin/rm -f "$TARGET" 2>/dev/null || finish 31
fi

# 9. The whole configuration a third time.
if run_visudo "${CHECK[@]}"; then finish 27; fi
finish 32
