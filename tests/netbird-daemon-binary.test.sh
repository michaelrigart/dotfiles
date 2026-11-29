#!/usr/bin/env bash
# test-requires: unsandboxed  # runs the script under its own sandbox-exec, which cannot start inside the sandbox
# Tests for .scripts/netbird-daemon-binary.sh. Every run points the script at a scratch root
# with --test-root: no sudo, nothing under /usr/local or /Library, no real daemon. The one
# exception is the argument-parser cases that must exit 2, which carry --check as their mode.
# Run: ./tests/netbird-daemon-binary.test.sh
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
S="$SRC/.scripts/netbird-daemon-binary.sh"
PB=/usr/libexec/PlistBuddy
pass=0; fail=0; OUT=""; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
has(){ case "$OUT" in *"$1"*) _pass "$2";; *) _fail "$2 (output: $OUT)";; esac; }
hasnt(){ case "$OUT" in *"$1"*) _fail "$2 (output: $OUT)";; *) _pass "$2";; esac; }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC, output: $OUT)"; }
ok(){ if "${@:2}"; then _pass "$1"; else _fail "$1"; fi; }

[ -f "$S" ] || { echo "missing script under test: $S"; exit 2; }
CL="$SRC/.scripts/machine-checklist.tsv"
[ -f "$CL" ] || { echo "missing machine checklist: $CL"; exit 2; }

T=$(mktemp -d "${TMPDIR:-/tmp}/ndbtest.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
trap 'chmod -R -N "$T" 2>/dev/null; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$T" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; exit 2;; esac
ME=$(id -un)

# Every run of the script goes through $L: a session of its own (no controlling terminal) and stdin
# from /dev/null, so /usr/bin/sudo could neither prompt nor use a tty ticket, whatever the script
# does. The perl exec keeps the pid, so a signal sent to a background run still reaches the script;
# a process-group leader (where setsid fails) forks, forwards the signals and passes the status on.
[ -x /usr/bin/perl ] || { echo "missing /usr/bin/perl for the no-terminal launcher"; exit 2; }
NOTTY="$T/notty"
cat > "$NOTTY" <<'EOF'
#!/usr/bin/perl
use strict; use warnings; use POSIX qw(setsid);
open(STDIN, '<', '/dev/null') or die "notty: stdin: $!\n";
sub sid { my $r = setsid(); return defined $r && $r != -1 }
if (!sid()) {
  my $pid = fork(); die "notty: fork: $!\n" unless defined $pid;
  if ($pid) {
    for my $s (qw(TERM HUP INT)) { $SIG{$s} = sub { kill $s, $pid } }
    my $w; do { $w = waitpid($pid, 0) } while ($w == -1 && $!{EINTR});
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  }
  sid() or die "notty: setsid: $!\n";
}
exec { $ARGV[0] } @ARGV or die "notty: exec: $!\n";
EOF

# The launcher also runs the script under sandbox-exec: no file write outside $T, no network (so
# neither the NetBird daemon's socket nor launchd's), no exec of sudo or launchctl. That is the
# boundary even for a regressed script that writes as the user. A sandbox cannot be applied from
# inside another, so where this one cannot start (an agent's sandboxed shell) the suite runs
# nothing and is inconclusive: no other sandbox stands in for it.
PROFILE="$T/sandbox.sb"
cat > "$PROFILE" <<'EOF'
(version 1)
(allow default)
(deny file-write*)
(allow file-write* (subpath (param "T")) (literal "/dev/null") (literal "/dev/dtracehelper"))
(deny network*)
(deny process-exec (literal "/usr/bin/sudo") (literal "/bin/launchctl"))
EOF
/usr/bin/sandbox-exec -D "T=$T" -f "$PROFILE" /usr/bin/true >/dev/null 2>&1 \
  || { echo "INCONCLUSIVE: sandbox-exec cannot apply the suite's profile here (a run that is already sandboxed cannot start another); run it unsandboxed: ./tests/run.sh netbird-daemon-binary"; exit 2; }
BOX="$T/box"       # no terminal, stdin from /dev/null, the sandbox
printf '#!/bin/sh\nexec "%s" /usr/bin/sandbox-exec -D "T=%s" -f "%s" "$@"\n' "$NOTTY" "$T" "$PROFILE" > "$BOX"
L="$T/ndb"
printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$BOX" "$S" > "$L"   # launcher
chmod 755 "$NOTTY" "$BOX" "$L"
N=0; R=""; FX=""; LIBEXEC=""; COPY=""; PLIST=""; BREWBIN=""; CSIG=""; PSIG=""

# A netbird stand-in: answers version and status --json from fixture files and logs its
# arguments. The build number only makes two stand-ins differ byte for byte.
mk_netbird(){
  cat > "$1" <<EOF
#!/bin/bash
# build $2
FX="$FX"
echo "\$*" >> "\$FX/log-netbird"
case "\${1:-}" in
  version)
    [ -f "\$FX/version-fail" ] && exit 1
    [ -f "\$FX/version-hang-second" ] && [ "\$(grep -c '^version\$' "\$FX/log-netbird")" -ge 2 ] && /bin/sleep 60
    cat "\$FX/version" ;;
  status)
    [ -f "\$FX/status-fail" ] && exit 1
    [ -f "\$FX/status-hang" ] && /bin/sleep 60
    printf '{"daemonVersion":"%s","cliVersion":"0.84.0"}\n' "\$(cat "\$FX/daemonVersion")" ;;
  *) exit 0 ;;
esac
EOF
  chmod 755 "$1"
}

mk_plist(){            # file program; Label, KeepAlive, RunAtLoad and the argument list
  rm -f "$1"
  $PB -c "Add :Label string netbird" -c "Add :KeepAlive bool true" -c "Add :RunAtLoad bool false" \
      -c "Add :ProgramArguments array" -c "Add :ProgramArguments: string $2" \
      -c "Add :ProgramArguments: string service" -c "Add :ProgramArguments: string run" \
      -c "Add :ProgramArguments: string --log-level" -c "Add :ProgramArguments: string info" "$1" >/dev/null 2>&1
  chmod 644 "$1"
}

fresh(){
  N=$((N+1)); R="$T/r$N"; FX="$R/fx"
  mkdir -m 755 "$R" "$R/usr" "$R/usr/local" "$R/bin" "$R/brewbin" "$R/Library" \
    "$R/Library/LaunchDaemons" "$R/opt" "$R/opt/homebrew" "$R/opt/homebrew/bin" "$R/snap" "$FX"
  LIBEXEC="$R/usr/local/libexec"; COPY="$LIBEXEC/netbird"
  PLIST="$R/Library/LaunchDaemons/netbird.plist"; BREWBIN="$R/opt/homebrew/bin/netbird"
  echo 0.84.0 > "$FX/version"; echo 0.83.1 > "$FX/daemonVersion"; echo "$BREWBIN" > "$FX/program"
  mk_netbird "$BREWBIN" 1
  cat > "$R/brewbin/brew" <<EOF
#!/bin/bash
[ -f "$FX/brew-fail" ] && { echo "brew: broken" >&2; exit 1; }
[ "\${1:-}" = --prefix ] || exit 1
if [ -f "$FX/prefix" ]; then cat "$FX/prefix"; else echo "$R/opt/homebrew"; fi
EOF
  cat > "$R/bin/launchctl" <<EOF
#!/bin/bash
echo "\$*" >> "$FX/log-launchctl"
[ -f "$FX/launchctl-fail" ] && exit 1
if [ "\${1:-} \${2:-}" = "print system/netbird" ] && [ -f "$FX/program" ]; then
  printf 'system/netbird = {\n\tactive count = 1\n\tpath = /Library/LaunchDaemons/netbird.plist\n\tprogram = %s\n}\n' "\$(cat "$FX/program")"
  exit 0
fi
exit 113
EOF
  chmod 755 "$R/brewbin/brew" "$R/bin/launchctl"
  mk_plist "$PLIST" "$BREWBIN"
}

oldcopy(){ mkdir -m 755 "$LIBEXEC"; mk_netbird "$COPY" 0; }
run(){ OUT=$(PATH="$R/brewbin:$PATH" "$L" --test-root "$R" "$@" 2>&1); RC=$?; }
run_stage(){ local st=$1; shift; OUT=$(PATH="$R/brewbin:$PATH" "$L" --test-root "$R" --test-stage "$st" "$@" 2>&1); RC=$?; }
mode_is(){ [ "$(stat -f %Lp "$1")" = "$2" ]; }
sig(){ stat -f '%i %m %Lp' "$1" 2>/dev/null; }
same(){ cmp -s "$1" "$2"; }
nostage(){ [ -z "$(find "$R" \( -name '.netbird.*' -o -name 'netbird.plist.*' \) -print 2>/dev/null)" ]; }
plprog(){ $PB -c 'Print :ProgramArguments:0' "$1" 2>/dev/null; }
plx(){ /usr/bin/plutil -convert xml1 -o - "$1"; }
plx_same(){ [ "$(plx "$1")" = "$(plx "$2")" ]; }
plx_changed_lines(){ plx "$1" > "$R/snap/a.xml"; plx "$2" > "$R/snap/b.xml"; diff "$R/snap/a.xml" "$R/snap/b.xml" | grep -c '^[<>]'; }
lints(){ /usr/bin/plutil -lint "$1" >/dev/null 2>&1; }
before(){ CSIG=$(sig "$COPY"); PSIG=$(sig "$PLIST"); cp "$PLIST" "$R/snap/plist.orig" 2>/dev/null; rm -f "$R/snap/copy.orig"; [ ! -f "$COPY" ] || cp "$COPY" "$R/snap/copy.orig"; }
copy_untouched(){ [ "$(sig "$COPY")" = "$CSIG" ] && { [ ! -f "$R/snap/copy.orig" ] || same "$COPY" "$R/snap/copy.orig"; }; }
plist_untouched(){ [ "$(sig "$PLIST")" = "$PSIG" ] && same "$PLIST" "$R/snap/plist.orig"; }
logs_ok(){            # the stubs saw only the read calls: launchctl print, netbird version and status --json
  local bad=0
  if [ -s "$FX/log-launchctl" ] && [ -n "$(grep -vx 'print system/netbird' "$FX/log-launchctl")" ]; then bad=1; fi
  if [ -s "$FX/log-netbird" ] && [ -n "$(grep -vxE 'version|status --json' "$FX/log-netbird")" ]; then bad=1; fi
  if [ "$bad" = 0 ]; then _pass "$1: launchctl saw only print, netbird only version and status --json"; else _fail "$1: a call other than launchctl print, netbird version or netbird status --json ran"; fi
}
fs_state(){           # inode, mtime, size, mode and hash of the copy and the plist, and their parents' listings
  local p
  for p in "$COPY" "$PLIST"; do
    echo "$p: $(stat -f '%i %m %z %Lp' "$p" 2>&1) $(/usr/bin/shasum -a 256 "$p" 2>&1 | cut -d' ' -f1)"
  done
  /bin/ls -laiT "$LIBEXEC" "$R/Library/LaunchDaemons" 2>&1
}
prog_key(){ $PB -c 'Print :Program' "$1" 2>/dev/null; }
refused(){            # label, text the reason must name; the fixture is already unsafe
  before; run
  rc_is 1 "$1: exits 1"
  has "$2" "$1: names $2"
  ok "$1: old copy untouched" copy_untouched
  ok "$1: plist untouched" plist_untouched
  ok "$1: no staged file left" nostage
  logs_ok "$1"
}
migrated(){           # a refresh done and the daemon reloaded onto the copy
  fresh; run
  [ "$RC" -eq 0 ] || _fail "setup refresh (rc=$RC): $OUT"
  echo "$COPY" > "$FX/program"; echo 0.84.0 > "$FX/daemonVersion"
}
count_files(){ find "$R" -name "$1" 2>/dev/null | wc -l | tr -d ' '; }
wait_for_files(){     # pattern, count: bounded wait for staged files
  local i=0
  while [ "$i" -lt 150 ]; do
    [ "$(count_files "$1")" -ge "$2" ] && return 0
    /bin/sleep 0.2; i=$((i+1))
  done
  return 1
}
distinct_names(){ find "$R" -name "$1" 2>/dev/null | sed 's|.*/||' | sort -u | wc -l | tr -d ' '; }

echo "0. the launcher"
tty_probe='if ( : </dev/tty ) 2>/dev/null; then echo tty; else echo notty; fi; [ -z "$(cat)" ] && echo eof'
OUT=$(echo data | "$NOTTY" /bin/sh -c "$tty_probe" 2>&1); has "notty" "a run through the launcher has no controlling terminal"
has "eof" "a run through the launcher has stdin from /dev/null"
OUT=$(echo data | /usr/bin/perl -e 'setpgrp(0,0); exec @ARGV' "$NOTTY" /bin/sh -c "$tty_probe" 2>&1)
has "notty" "a process-group leader still gets no controlling terminal"
OUT=$(/usr/bin/perl -e 'setpgrp(0,0); exec @ARGV' "$NOTTY" /bin/sh -c 'exit 7' 2>&1 <&-); RC=$?
rc_is 7 "a process-group leader's run passes the exit status on"
OUT=$("$NOTTY" /bin/sh -c 'echo $$' 2>&1); [ "$OUT" = "$(echo "$OUT" | tr -dc '0-9')" ] && _pass "the launcher answers" || _fail "the launcher answers"
"$NOTTY" /bin/sh -c 'echo $$ > "$1"; exec /bin/sleep 30' _ "$T/launch-pid" & LP=$!
i=0; while [ ! -s "$T/launch-pid" ] && [ "$i" -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
[ "$(cat "$T/launch-pid" 2>/dev/null)" = "$LP" ] && _pass "the launched process keeps the launcher's pid" || _fail "the launched process keeps the launcher's pid"
kill -TERM "$LP" 2>/dev/null; wait "$LP" 2>/dev/null
OUTDIR=$(mktemp -d "$(dirname "$T")/ndb-outside.XXXXXX") && OUTSIDE="$OUTDIR/control" && echo keep > "$OUTSIDE" || { echo "cannot create the control directory outside $T"; exit 2; }
"$BOX" /bin/sh -c 'echo changed > "$1"; : > "$1.new"' _ "$OUTSIDE" >/dev/null 2>&1
if [ "$(cat "$OUTSIDE")" = keep ] && [ ! -e "$OUTSIDE.new" ]; then _pass "sandbox: a write outside the suite's root is denied (the control file keeps its content, no new file)"; else _fail "sandbox: a write outside the suite's root is denied"; fi
rm -f "$OUTSIDE" "$OUTSIDE.new"; rmdir "$OUTDIR"
"$BOX" /bin/sh -c ': > "$1"' _ "$T/inside" >/dev/null 2>&1
[ -e "$T/inside" ] && _pass "sandbox: a write inside the suite's root works" || _fail "sandbox: a write inside the suite's root works"
/usr/bin/perl -MIO::Socket::INET -MIO::Socket::UNIX -MIO::Select -e '
  my $t = IO::Socket::INET->new(Listen => 5, LocalAddr => "127.0.0.1", LocalPort => 0) or die "tcp: $!";
  my $u = IO::Socket::UNIX->new(Local => $ARGV[0], Listen => 5) or die "unix: $!";
  $| = 1; print $t->sockport, "\n";
  my $sel = IO::Select->new($t, $u);
  while (1) { for my $r ($sel->can_read) { my $c = $r->accept; close $c if $c } }' "$T/listen.sock" > "$T/listen.port" 2>/dev/null & LPID=$!
i=0; while [ ! -s "$T/listen.port" ] && [ "$i" -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done
LPORT=$(cat "$T/listen.port" 2>/dev/null)
probe='use IO::Socket::INET; use IO::Socket::UNIX; my ($k, $a) = @ARGV; my $s = $k eq "tcp" ? IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $a, Timeout => 3) : IO::Socket::UNIX->new(Peer => $a); exit($s ? 0 : 1)'
denied(){             # label, then a command: it works directly and fails through the launcher
  local label=$1; shift
  if ! "$@" >/dev/null 2>&1; then _fail "sandbox: $label (the control, run directly, fails)"; return; fi
  if "$BOX" "$@" >/dev/null 2>&1; then _fail "sandbox: $label"; else _pass "sandbox: $label"; fi
}
denied "a TCP connection is denied" /usr/bin/perl -e "$probe" tcp "$LPORT"
denied "a unix-socket connection is denied" /usr/bin/perl -e "$probe" unix "$T/listen.sock"
denied_exec(){        # label, then a command: it works directly and sandbox-exec cannot exec it (exit 71)
  local label=$1 rc; shift
  if ! "$@" >/dev/null 2>&1; then _fail "sandbox: $label (the control, run directly, fails)"; return; fi
  "$BOX" "$@" >/dev/null 2>&1; rc=$?
  [ "$rc" -eq 71 ] && _pass "sandbox: $label" || _fail "sandbox: $label (exit $rc, not sandbox-exec's 71)"
}
denied_exec "exec of sudo is denied" /usr/bin/sudo -V
denied_exec "exec of launchctl is denied" /bin/launchctl help
kill "$LPID" 2>/dev/null; wait "$LPID" 2>/dev/null
# A failed launcher or sandbox check stops the suite here, before the script runs at all.
if [ "$fail" -gt 0 ]; then
  echo "REFUSING: a launcher or sandbox check failed; no case that runs the script is started"
  echo "RESULT: $pass passed, $fail failed"
  exit 1
fi

# Gate: the suite's safety rests on the script entering test mode. --check is read-only even if
# the parser regressed, so probe with it before any case that can write.
fresh
GATE=$(PATH="$R/brewbin:$PATH" "$L" --test-root "$R" --check 2>&1)
if [ "${GATE%%$'\n'*}" != "test mode: $R" ]; then
  echo "INCONCLUSIVE: $S did not announce 'test mode: $R' first on --test-root; refusing to run any case that can write"
  exit 2
fi
LINES=$(grep -n '\$S\b\|\${S}' "$0" | grep -v -E 'grep|awk|svc_calls|\[ -f|echo|# launcher')
[ -z "$LINES" ] && _pass "no line invokes the script except the launcher definition" || _fail "no line invokes the script except the launcher definition: $LINES"
ORDER=$(awk '/^set_plist_program\(\)/{f=1} f&&/finish_staged_plist/&&!a{a=NR} f&&/hold-plist/&&!h{h=NR} f&&/plist_get "\$STAGED_PLIST" Program/&&!p{p=NR} f&&/^}/{exit} END{print (a&&h&&p&&a<h&&h<p) ? "ok" : "no"}' "$S")
[ "$ORDER" = ok ] && _pass "the staged plist gets its final mode, then the hold, then the unprivileged Program lookup (root's 0600 file is unreadable to it)" || _fail "the staged plist gets its final mode, then the hold, then the unprivileged Program lookup"
[ "$(grep -c '<<' "$S")" = 0 ] && _pass "the script has no here-string or here-document (they need a temp file the sandbox denies)" || _fail "the script has no here-string or here-document"

echo "A. first refresh"
fresh; before; run
rc_is 0 "first run exits 0"
has "test mode: $R" "first run announces test mode"
[ "${OUT%%$'\n'*}" = "test mode: $R" ] && _pass "test mode is the first line" || _fail "test mode is the first line"
ok "libexec created 755" mode_is "$LIBEXEC" 755
ok "the copy is a regular file" test -f "$COPY" -a ! -L "$COPY"
ok "the copy is 755" mode_is "$COPY" 755
ok "the copy is byte-identical to the source" same "$COPY" "$BREWBIN"
[ "$(plprog "$PLIST")" = "$COPY" ] && _pass "the plist entry is the copy" || _fail "the plist entry is the copy"
ok "the plist is 644" mode_is "$PLIST" 644
ok "the plist lints" lints "$PLIST"
[ "$(plx_changed_lines "$R/snap/plist.orig" "$PLIST")" = 2 ] && _pass "the converted plist differs in one line only" || _fail "the converted plist differs in one line only"
has "still runs Homebrew's" "first run says the daemon still runs Homebrew's"
ok "no staged file left" nostage
logs_ok "first run"

echo "B. second run changes nothing"
csig=$(sig "$COPY"); psig=$(sig "$PLIST"); cino=$(stat -f %i "$COPY"); pino=$(stat -f %i "$PLIST")
run
rc_is 0 "second run exits 0"
[ "$(sig "$COPY")" = "$csig" ] && [ "$(stat -f %i "$COPY")" = "$cino" ] && _pass "copy inode and mtime unchanged" || _fail "copy inode and mtime unchanged"
[ "$(sig "$PLIST")" = "$psig" ] && [ "$(stat -f %i "$PLIST")" = "$pino" ] && _pass "plist inode and mtime unchanged" || _fail "plist inode and mtime unchanged"
has "still runs Homebrew's" "second run says it again"
logs_ok "second run"

echo "C. loaded on the copy, daemon on the copy's version"
echo "$COPY" > "$FX/program"; echo 0.84.0 > "$FX/daemonVersion"
csig=$(sig "$COPY"); psig=$(sig "$PLIST")
run
rc_is 0 "exits 0"
has "nothing to do" "says nothing to do"
[ "$(sig "$COPY")" = "$csig" ] && [ "$(sig "$PLIST")" = "$psig" ] && _pass "nothing changed" || _fail "nothing changed"
logs_ok "nothing to do"

echo "D. a rebuilt source with the same version"
printf '# rebuilt\n' >> "$BREWBIN"
cino=$(stat -f %i "$COPY")
run
rc_is 0 "exits 0"
[ "$(stat -f %i "$COPY")" != "$cino" ] && _pass "the copy was replaced" || _fail "the copy was replaced"
ok "the new copy matches the source" same "$COPY" "$BREWBIN"
has "from its next start" "asks for the restart"
hasnt "nothing to do" "never says nothing to do after replacing the copy"
logs_ok "rebuilt source"

echo "E. a Mac with both prefixes"
fresh; mkdir -m 755 "$R/usr/local/bin"; mk_netbird "$R/usr/local/bin/netbird" 2
echo "$R/usr/local" > "$FX/prefix"
run
rc_is 0 "exits 0"
ok "the copy is the /usr/local one" same "$COPY" "$R/usr/local/bin/netbird"
same "$COPY" "$BREWBIN" && _fail "the copy is not the other prefix's" || _pass "the copy is not the other prefix's"
run --undo
rc_is 0 "undo exits 0"
[ "$(plprog "$PLIST")" = "$R/usr/local/bin/netbird" ] && _pass "undo restores that link's path" || _fail "undo restores that link's path"
logs_ok "both prefixes"

echo "F. refused, nothing changed"
fresh; mkdir -m 755 "$LIBEXEC"; cp "$BREWBIN" "$R/elsewhere"; ln -s "$R/elsewhere" "$COPY"
refused "a symlink at the copy's path to identical bytes" "$COPY"
ok "the symlink is still one" test -L "$COPY"
ok "its target is unchanged" same "$R/elsewhere" "$BREWBIN"

fresh; mkdir -m 755 "$LIBEXEC" "$COPY"
refused "a directory at the copy's path" "$COPY"
ok "the directory is still one" test -d "$COPY"

fresh; mkdir -m 755 "$R/real-libexec"; mk_netbird "$R/real-libexec/netbird" 0; ln -s "$R/real-libexec" "$LIBEXEC"
refused "libexec a symlink" "$LIBEXEC"

fresh; oldcopy; chmod 775 "$LIBEXEC"
refused "libexec group-writable" "$LIBEXEC"
ok "libexec is still 775" mode_is "$LIBEXEC" 775

fresh; oldcopy; chmod +a "user:$ME allow add_file,delete_child" "$LIBEXEC"
refused "libexec with an allow ACL" "$LIBEXEC"

fresh; oldcopy; chmod +a "group:everyone deny delete" "$LIBEXEC"
refused "libexec with a deny-only ACL" "$LIBEXEC"

fresh; oldcopy; chmod +a "group:everyone allow write" "$COPY"
refused "the copy with an allow ACL" "$COPY"

fresh; rm -rf "$R/usr/local"
refused "usr/local missing" "$R/usr/local"
ok "usr/local was not created" test ! -e "$R/usr/local"

fresh; oldcopy; chmod 775 "$R/usr/local"
refused "usr/local group-writable" "$R/usr/local: "

fresh; oldcopy; chmod 775 "$R/usr"
refused "usr group-writable" "$R/usr: "

fresh; oldcopy; chmod 775 "$R"
refused "the top of the chain group-writable" "$R: "

echo "G. the source"
fresh; rm "$BREWBIN"
before; run
rc_is 1 "missing source exits 1"
has "$BREWBIN" "missing source is named"
ok "missing source: nothing created" test ! -e "$LIBEXEC"
ok "missing source: plist untouched" plist_untouched
ok "missing source: no staged file" nostage
logs_ok "missing source"

fresh; chmod 644 "$BREWBIN"
before; run
rc_is 1 "non-executable source exits 1"
has "$BREWBIN" "non-executable source is named"
ok "non-executable source: nothing created" test ! -e "$LIBEXEC"
ok "non-executable source: plist untouched" plist_untouched
logs_ok "non-executable source"

fresh; touch "$FX/version-fail"
before; run
rc_is 1 "a source failing version exits 1"
has "$BREWBIN" "a source failing version is named"
ok "a source failing version: nothing created" test ! -e "$LIBEXEC"
ok "a source failing version: plist untouched" plist_untouched
logs_ok "failing source"

fresh; echo /nowhere/else > "$FX/prefix"
run
rc_is 2 "a brew prefix outside the test root exits 2"
has "outside the test root" "a prefix outside the test root is named"
ok "a prefix outside the test root: nothing created" test ! -e "$LIBEXEC"
logs_ok "prefix outside the root"

fresh; touch "$FX/brew-fail"
run
rc_is 1 "a failing brew exits 1"
has "brew" "a failing brew is named"
ok "a failing brew: nothing created" test ! -e "$LIBEXEC"
logs_ok "failing brew"

fresh
OUT=$(PATH=/usr/bin:/bin "$L" --test-root "$R" 2>&1); RC=$?
rc_is 1 "no brew exits 1"
has "brew" "no brew is named"
logs_ok "no brew"

echo "H. a failed or interrupted staged copy keeps the old one"
for st in bad-copy skew-copy hup-copy; do
  fresh; oldcopy; before; run_stage "$st"
  [ "$RC" -ne 0 ] && _pass "$st: exit not 0 (rc=$RC)" || _fail "$st: exit not 0"
  ok "$st: old copy untouched" copy_untouched
  ok "$st: plist untouched" plist_untouched
  ok "$st: no staged file left" nostage
  logs_ok "$st"
done
fresh; oldcopy; run_stage skew-copy
has "staged copy failed" "skew-copy names the failed staged copy"

echo "I. the plist"
fresh; rm "$PLIST"
run
rc_is 0 "no plist exits 0"
has "no service installed: provision.sh installs it; by hand: sudo $COPY service install && sudo $COPY service start" "no plist is said, with the commands to install it by hand"
ok "no plist: the copy is created" same "$COPY" "$BREWBIN"
ok "no plist: the copy is 755" mode_is "$COPY" 755
ok "no plist: nothing created beside it" test ! -e "$PLIST"
logs_ok "no plist"

fresh; before; run_stage bad-plist
rc_is 1 "a corrupt staged plist exits 1"
ok "a corrupt staged plist: plist untouched" plist_untouched
ok "a corrupt staged plist: no staged file" nostage
logs_ok "bad-plist"

fresh; rm "$PLIST"; $PB -c "Add :Label string netbird" "$PLIST" >/dev/null 2>&1; chmod 644 "$PLIST"
before; run
rc_is 1 "a plist without ProgramArguments exits 1"
has "$PLIST" "a plist without ProgramArguments is named"
ok "no ProgramArguments: plist untouched" plist_untouched
ok "no ProgramArguments: no staged file" nostage
logs_ok "no ProgramArguments"

echo "J. per-run staging"
wait_for_modes(){     # pattern, mode, count: bounded wait until that many files of that name have that mode
  local i=0 n
  while [ "$i" -lt 150 ]; do
    n=$(find "$R" -name "$1" -perm "$2" 2>/dev/null | grep -c .)
    [ "$n" -ge "$3" ] && return 0
    /bin/sleep 0.2; i=$((i+1))
  done
  return 1
}
hold_pair(){          # stage, staged-file pattern, mode: two runs of one root held at the same step
  local st=$1 pat=$2 mode=$3 p1 p2 r1 r2
  PATH="$R/brewbin:$PATH" "$L" --test-root "$R" --test-stage "$st" >"$R/out1" 2>&1 & p1=$!
  PATH="$R/brewbin:$PATH" "$L" --test-root "$R" --test-stage "$st" >"$R/out2" 2>&1 & p2=$!
  if wait_for_files "$pat" 2; then
    _pass "$st: two staged files exist at once"
    [ "$(distinct_names "$pat")" = 2 ] && _pass "$st: their names differ" || _fail "$st: their names differ"
    # Both runs are held until $R/release exists, and hold-plist holds before the unprivileged
    # Program lookup: the final mode must be there by then (root's mktemp would leave 600), so a
    # chmod after the lookup or after the hold never lets this wait succeed.
    ok "$st: both staged files reach their final mode $mode while held" wait_for_modes "$pat" "$mode" 2
  else
    _fail "$st: two staged files exist at once"
  fi
  touch "$R/release"
  wait "$p1"; r1=$?; wait "$p2"; r2=$?
  [ "$r1" -eq 0 ] && _pass "$st: the first run exits 0" || _fail "$st: the first run exits 0 (rc=$r1: $(cat "$R/out1"))"
  [ "$r2" -eq 0 ] && _pass "$st: the second run exits 0" || _fail "$st: the second run exits 0 (rc=$r2: $(cat "$R/out2"))"
  OUT=$(cat "$R/out1"); has "still runs Homebrew's" "$st: the first run says its closing message"
  OUT=$(cat "$R/out2"); has "still runs Homebrew's" "$st: the second run says its closing message"
  ok "$st: a valid copy" same "$COPY" "$BREWBIN"
  ok "$st: the plist lints" lints "$PLIST"
  [ "$(plprog "$PLIST")" = "$COPY" ] && _pass "$st: the plist entry is the copy" || _fail "$st: the plist entry is the copy"
  ok "$st: no staged file left" nostage
  logs_ok "$st"
}
fresh; mkdir -m 755 "$LIBEXEC"
hold_pair hold-copy '.netbird.*' 755
fresh; mkdir -m 755 "$LIBEXEC"
hold_pair hold-plist '.netbird.plist.*' 644

fresh; oldcopy; before
PATH="$R/brewbin:$PATH" "$L" --test-root "$R" --test-stage hold-copy >"$R/out1" 2>&1 &
P1=$!
if wait_for_files '.netbird.*' 1; then
  kill -TERM "$P1"; wait "$P1" 2>/dev/null; RC=$?
  [ "$RC" -ne 0 ] && _pass "TERM while the copy is staged: exit not 0 (rc=$RC)" || _fail "TERM while the copy is staged: exit not 0"
else
  kill "$P1" 2>/dev/null; _fail "the copy was staged"
fi
ok "TERM: old copy untouched" copy_untouched
ok "TERM: plist untouched" plist_untouched
ok "TERM: no staged file left" nostage
logs_ok "TERM"

echo "K. undo"
fresh; cp "$PLIST" "$R/snap/plist.orig"; run; echo "$COPY" > "$FX/program"
run --undo
rc_is 0 "undo exits 0"
ok "undo restores the original's converted form" plx_same "$PLIST" "$R/snap/plist.orig"
ok "the copy stays" same "$COPY" "$BREWBIN"
has "service restart" "undo names the restart"
has "takes effect at the reload: sudo $BREWBIN service restart" "undo names the restart through the restored path"
RLINE=$(printf '%s\n' "$OUT" | grep 'service restart')
case "$RLINE" in *"$COPY"*) _fail "undo's restart line never names the copy ($RLINE)";; *) _pass "undo's restart line never names the copy";; esac
has "on hercules at the desktop or by Screen Sharing from the LAN, never over NetBird" "undo keeps the hercules rule"
hasnt "next start" "undo does not say the old binary runs from the next start"
logs_ok "undo"
before; run --undo
rc_is 0 "a second undo before the reload exits 0"
ok "a second undo before the reload: plist untouched" plist_untouched
has "has not reloaded it: sudo $BREWBIN service restart" "a second undo before the reload still names the restart through Homebrew's path"
has "on hercules at the desktop or by Screen Sharing from the LAN, never over NetBird" "a second undo before the reload keeps the hercules rule"
hasnt "nothing to do" "a second undo before the reload is not nothing to do"
touch "$FX/launchctl-fail"; run --undo; rm "$FX/launchctl-fail"
has "sudo $BREWBIN service restart" "an undo that cannot read the loaded program names the restart"
hasnt "nothing to do" "an undo that cannot read the loaded program is not nothing to do"
echo "$BREWBIN" > "$FX/program"; run --undo
has "nothing to do" "an undo after the reload says nothing to do"
hasnt "service restart" "an undo after the reload names no restart"
rm "$FX/program"; run --undo
has "nothing to do" "an undo with no loaded job says nothing to do"
logs_ok "repeated undo"

fresh; cp "$PLIST" "$R/snap/plist.orig"; run
rm "$BREWBIN"; before; run --undo
rc_is 1 "undo with the source missing exits 1"
ok "undo with the source missing: plist untouched" plist_untouched
ok "undo with the source missing: no staged file" nostage
logs_ok "undo with the source missing"

fresh; run
touch "$FX/version-fail"; before; run --undo
rc_is 1 "undo with a source failing version exits 1"
ok "undo with a source failing version: plist untouched" plist_untouched
logs_ok "undo with a failing source"

fresh; cp "$PLIST" "$R/snap/plist.orig"; run
chmod 775 "$LIBEXEC"; run --undo
rc_is 0 "undo does not check the copy's chain"
ok "undo with a broken chain still restores the plist" plx_same "$PLIST" "$R/snap/plist.orig"
logs_ok "undo with a broken chain"

echo "L. check"
migrated; run --check
rc_is 0 "all holding exits 0"

check_fails(){ local st0 st1; st0=$(fs_state); run --check; st1=$(fs_state); rc_is 1 "$1: exits 1"; has "$2" "$1: reason names $2"
  [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 2 ] && _pass "$1: one reason" || _fail "$1: one reason ($OUT)"
  [ "$st0" = "$st1" ] && _pass "$1: --check changed no file or directory entry" || _fail "$1: --check changed a file or directory entry"
  logs_ok "$1"; }
migrated; $PB -c "Set :ProgramArguments:0 $BREWBIN" "$PLIST" >/dev/null
check_fails "the plist entry not the copy" "ProgramArguments"
migrated; chmod 775 "$LIBEXEC"
check_fails "a broken chain" "$LIBEXEC: writable by group or others"
migrated; echo "$BREWBIN" > "$FX/program"
check_fails "the loaded program still Homebrew's" "loaded program"
migrated; printf '# rebuilt\n' >> "$BREWBIN"
check_fails "a copy differing from the source with the same version" "differs from"
migrated; echo 0.83.1 > "$FX/daemonVersion"
check_fails "daemonVersion behind the copy's" "daemonVersion"
migrated; touch "$FX/status-fail"
check_fails "status --json failing" "status --json failed"
migrated; touch "$FX/status-hang"
s=$SECONDS; run --check; el=$((SECONDS - s))
rc_is 1 "status --json blocking exits 1"
has "timed out" "status --json blocking names a timeout"
[ "$el" -lt 20 ] && _pass "status --json blocking returns inside 20 s (${el} s)" || _fail "status --json blocking returns inside 20 s (${el} s)"
logs_ok "status --json blocking"
migrated; rm "$PLIST"
check_fails "no plist" "$PLIST"
migrated; st0=$(fs_state); run --check; st1=$(fs_state)
rc_is 0 "a passing check exits 0"
[ "$st0" = "$st1" ] && _pass "a passing --check changed no file or directory entry" || _fail "a passing --check changed a file or directory entry"
ok "check wrote nothing" nostage
logs_ok "check"

echo "L2. a loaded program that cannot be read"
migrated; touch "$FX/launchctl-fail"
run
rc_is 0 "refresh with a failing launchctl exits 0"
has "could not be read" "refresh says the loaded program could not be read"
has "service restart" "refresh names the restart"
hasnt "nothing to do" "refresh with a failing launchctl is not nothing to do"
hasnt "from its next start" "refresh with a failing launchctl does not promise the next start"
logs_ok "refresh with a failing launchctl"
check_fails "launchctl print failing" "could not be read"
hasnt "not loaded" "launchctl print failing is not called not loaded"
migrated; rm "$FX/program"
run
rc_is 0 "refresh with the job not loaded exits 0"
has "from its next start" "refresh with the job not loaded says the next start"
check_fails "the job not loaded" "not loaded"

echo "L3. a staged copy whose version blocks"
fresh; oldcopy; touch "$FX/version-hang-second"; before
s=$SECONDS; run; el=$((SECONDS - s))
rc_is 1 "a staged copy whose version blocks exits 1"
has "timed out" "a staged copy whose version blocks names a timeout"
[ "$el" -lt 20 ] && _pass "it returns inside 20 s (${el} s)" || _fail "it returns inside 20 s (${el} s)"
ok "a blocking staged copy: old copy untouched" copy_untouched
ok "a blocking staged copy: plist untouched" plist_untouched
ok "a blocking staged copy: no staged file left" nostage
logs_ok "a blocking staged copy"

echo "L4. a plist with a Program key (launchd runs Program before ProgramArguments)"
fresh; $PB -c "Add :Program string $BREWBIN" "$PLIST" >/dev/null; chmod 644 "$PLIST"
cp "$PLIST" "$R/snap/plist.orig"
run
rc_is 0 "refresh with a Program key exits 0"
[ "$(plprog "$PLIST")" = "$COPY" ] && _pass "Program key: ProgramArguments[0] is the copy" || _fail "Program key: ProgramArguments[0] is the copy"
[ "$(prog_key "$PLIST")" = "$COPY" ] && _pass "Program key: Program is the copy" || _fail "Program key: Program is the copy"
ok "Program key: the plist lints" lints "$PLIST"
ok "Program key: no staged file left" nostage
echo "$COPY" > "$FX/program"; echo 0.84.0 > "$FX/daemonVersion"
run --check
rc_is 0 "Program key: --check passes after the refresh"
run --undo
rc_is 0 "Program key: undo exits 0"
[ "$(plprog "$PLIST")" = "$BREWBIN" ] && [ "$(prog_key "$PLIST")" = "$BREWBIN" ] && _pass "Program key: undo restores both" || _fail "Program key: undo restores both"
ok "Program key: undo restores the original's converted form" plx_same "$PLIST" "$R/snap/plist.orig"
logs_ok "Program key"

migrated; $PB -c "Add :Program string $BREWBIN" "$PLIST" >/dev/null
check_fails "only Program differing" "Program is '$BREWBIN'"
before; run
rc_is 0 "refresh with only Program differing exits 0"
[ "$(prog_key "$PLIST")" = "$COPY" ] && [ "$(plprog "$PLIST")" = "$COPY" ] && _pass "only Program differing: refresh sets it" || _fail "only Program differing: refresh sets it"
run --check
rc_is 0 "only Program differing: --check passes after the refresh"

fresh; $PB -c "Add :Program string $COPY" "$PLIST" >/dev/null
[ "$(plprog "$PLIST")" = "$BREWBIN" ] && _pass "setup: ProgramArguments[0] is already Homebrew's" || _fail "setup: ProgramArguments[0] is already Homebrew's"
run --undo
rc_is 0 "undo with ProgramArguments[0] already Homebrew's but Program the copy exits 0"
[ "$(plprog "$PLIST")" = "$BREWBIN" ] && [ "$(prog_key "$PLIST")" = "$BREWBIN" ] && _pass "undo sets Program too" || _fail "undo sets Program too"

fresh; run
prog_key "$PLIST" >/dev/null && _fail "refresh adds no Program key" || _pass "refresh adds no Program key"
run --undo
prog_key "$PLIST" >/dev/null && _fail "undo adds no Program key" || _pass "undo adds no Program key"

echo "L5. test mode never writes outside the root"
outside_plist(){      # a LaunchDaemons that leads outside $R, under $T
  OD="$T/outside$N"; mkdir -m 755 "$OD"; mk_plist "$OD/netbird.plist" "$BREWBIN"
  rm -rf "$R/Library/LaunchDaemons"; ln -s "$OD" "$R/Library/LaunchDaemons"
  cp "$OD/netbird.plist" "$R/snap/outside.orig"
}
outside_untouched(){ same "$OD/netbird.plist" "$R/snap/outside.orig" && [ "$(ls -A "$OD")" = netbird.plist ]; }
for mode in refresh undo; do
  fresh; outside_plist
  if [ "$mode" = refresh ]; then run; else run --undo; fi
  rc_is 1 "LaunchDaemons a symlink outside the root: $mode exits 1"
  has "outside the test root" "LaunchDaemons a symlink outside the root: $mode says so"
  ok "LaunchDaemons a symlink outside the root: $mode leaves the outside plist byte-identical and alone" outside_untouched
  ok "LaunchDaemons a symlink outside the root: $mode created no copy" test ! -e "$LIBEXEC"
  logs_ok "outside LaunchDaemons $mode"
  fresh; mk_plist "$T/elsewhere$N.plist" "$BREWBIN"; rm "$PLIST"; ln -s "$T/elsewhere$N.plist" "$PLIST"
  cp "$T/elsewhere$N.plist" "$R/snap/outside.orig"
  if [ "$mode" = refresh ]; then run; else run --undo; fi
  rc_is 1 "the plist a symlink: $mode exits 1"
  has "symbolic link" "the plist a symlink: $mode says so"
  same "$T/elsewhere$N.plist" "$R/snap/outside.orig" && _pass "the plist a symlink: $mode leaves its target byte-identical" || _fail "the plist a symlink: $mode leaves its target byte-identical"
  ok "the plist a symlink: no staged file" nostage
done
fresh; mkdir -m 755 "$R/inner-ld"; mk_plist "$R/inner-ld/netbird.plist" "$BREWBIN"
rm -rf "$R/Library/LaunchDaemons"; ln -s "$R/inner-ld" "$R/Library/LaunchDaemons"
run
rc_is 0 "LaunchDaemons a symlink inside the root: refresh works"
[ "$(plprog "$PLIST")" = "$COPY" ] && _pass "LaunchDaemons a symlink inside the root: the plist is updated" || _fail "LaunchDaemons a symlink inside the root: the plist is updated"

echo "M. the argument parser (seven cases carry --test-root first on the fixture PATH; the two that carry no --test-root run with a failing brew first, so a regressed parser stops before any write)"
fresh
mkdir "$R/failbin"; printf '#!/bin/sh\nexit 1\n' > "$R/failbin/brew"; chmod 755 "$R/failbin/brew"
parse(){              # label, text the rejection must print, PATH directory with a brew first, arguments
  local label=$1 want=$2 bindir=$3; shift 3
  OUT=$(PATH="$bindir:$PATH" "$L" "$@" 2>&1); RC=$?
  rc_is 2 "$label: exits 2"
  has "$want" "$label: prints '$want'"
  hasnt "test mode:" "$label: never reached test mode"
  hasnt "brew prefix" "$label: never reached the brew prefix guard"
}
parse "--test-stage without --test-root" "usage:" "$R/failbin" --test-stage bad-copy --check
parse "--test-root after the mode" "usage:" "$R/failbin" --check --test-root "$R"
parse "--test-stage after the mode" "usage:" "$R/brewbin" --test-root "$R" --check --test-stage bad-copy
parse "an unknown stage" "unknown test stage: nope" "$R/brewbin" --test-root "$R" --test-stage nope --check
parse "a relative test root" "must be an absolute directory" "$R/brewbin" --test-root rel --check
parse "a missing test root" "is not a directory" "$R/brewbin" --test-root "$T/missing" --check
parse "a test root of /" "must not be /" "$R/brewbin" --test-root / --check
parse "an unknown option" "usage:" "$R/brewbin" --test-root "$R" --bogus
parse "two modes" "usage:" "$R/brewbin" --test-root "$R" --check --undo
[ "$(grep -c 'NETBIRD_DAEMON_BINARY_TEST' "$S")" = 0 ] && _pass "the script reads no environment test seam" || _fail "the script reads no environment test seam"
[ "$(grep -c '/usr/bin/sudo' "$S")" = 1 ] && _pass "sudo appears in one place" || _fail "sudo appears in one place"
[ "$(grep -oE '(^|[^A-Za-z0-9_}])/bin/launchctl' "$S" | wc -l | tr -d ' ')" = 1 ] && _pass "/bin/launchctl appears once, in its assignment (the test root's own bin/launchctl aside)" || _fail "/bin/launchctl appears once, in its assignment"
svc_calls(){          # code outside comments and quoted strings (the messages that name commands) that controls a service
  grep -v -E '^[[:space:]]*#' "$1" | sed 's/"[^"]*"//g' \
    | grep -E 'service[[:space:]]+(start|stop|restart|install|uninstall)|kickstart|bootout|bootstrap|launchctl[[:space:]]+(load|unload)'
}
[ -z "$(svc_calls "$S")" ] && _pass "no service-control call outside comments and message strings" || _fail "no service-control call outside comments and message strings"

echo "N. the checklist row"
[ "$(awk -F'\t' '$1 == "netbird-daemon-binary"' "$CL" | wc -l | tr -d ' ')" = 1 ] && _pass "the checklist has exactly one netbird-daemon-binary row" || _fail "the checklist has exactly one netbird-daemon-binary row"
[ "$(awk -F'\t' '$1 == "netbird-daemon-binary" {print $5}' "$CL")" = '"$DOTFILES/.scripts/netbird-daemon-binary.sh" --check' ] && _pass "its verify is the read-only --check" || _fail "its verify is the read-only --check"

echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
