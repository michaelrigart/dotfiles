#!/usr/bin/env bash
# Tests for dot_zshrc: Cmd-k, which reaches zsh as Alt-k.
#
# Starts an interactive zsh on a pseudo-terminal, sources the SOURCE dot_zshrc with every
# file it sources stubbed in a temp HOME, and sets a two-line prompt. Then, for Alt-k, it
# reads what zsh wrote back: the screen clear (ED2), the whole prompt redrawn after it, and
# the scrollback erase (ED3) only after the ED2, because at a prompt Ghostty answers ED2 by
# scrolling the screen into the scrollback.
# Last, with the prompt drawn, the functions file changes on disk; Enter on `f` must print the
# reload line (the preexec hook) and only then the new output.
#
# Then a TERM this machine has no terminfo entry for, as an ssh login from Ghostty brings
# (xterm-ghostty without Ghostty's TERMINFO). The login shell (Homebrew zsh) starts with a
# startup file that sources the SOURCE zshenv, as dot_zshrc does first, and recolours the line
# on every key, as zsh-syntax-highlighting does. Typed text must read back once on the line as
# a terminal shows it; the line editor without a terminfo entry repeats it ("eexxiit").
#
# Last, tagteam's completion. A stub Oh My Zsh does what oh-my-zsh.sh does before compinit
# (ZSH_CACHE_DIR, its completions directory on fpath), and a stub tagteam prints a completion
# offering switch and status, and otherwise the words it ran with. `tagteam sw`, Tab and Enter
# must run `tagteam switch` in the first shell, which writes _tagteam, and in the next one,
# which finds it stale and rewrites it. Without Oh My Zsh the block prints nothing.
#
# Needs a pseudo-terminal, which the sandbox does not provide; there it exits 2.
#   ./tests/zshrc.test.sh
# test-requires: unsandboxed  # opens a pseudo-terminal; the sandbox has no pty devices
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
ZSHRC="$SRC/dot_zshrc"
[ -f "$ZSHRC" ] || { echo "missing script under test: $ZSHRC" >&2; exit 2; }
ZSHENV="$SRC/dot_config/zsh/zshenv"
[ -f "$ZSHENV" ] || { echo "missing script under test: $ZSHENV" >&2; exit 2; }
[ -x /bin/zsh ] || { echo "no /bin/zsh" >&2; exit 2; }
LOGIN_ZSH=/opt/homebrew/bin/zsh
[ -x "$LOGIN_ZSH" ] || { echo "no Homebrew zsh at $LOGIN_ZSH, the login shell provision.sh sets" >&2; exit 2; }
GHOSTTY_TI=/Applications/Ghostty.app/Contents/Resources/terminfo
ls "$GHOSTTY_TI"/*/xterm-ghostty >/dev/null 2>&1 ||
  { echo "INCONCLUSIVE: no xterm-ghostty entry under $GHOSTTY_TI (the Brewfile installs Ghostty)" >&2; exit 2; }
PY="$(command -v python3)" || { echo "no python3" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
is() { if [ "$2" = "$3" ]; then _pass "$1"; else _fail "$1" "$2"; fi; }

T="$(mktemp -d "${TMPDIR:-/tmp}/zshrc.XXXXXX")"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.config/zsh" "$T/omz" "$T/brew/share/zsh-syntax-highlighting"
for f in zshenv config aliases; do : > "$T/home/.config/zsh/$f"; done
printf 'f() { print OLD-F }\n' > "$T/home/.config/zsh/functions"
: > "$T/omz/oh-my-zsh.sh"
: > "$T/brew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"

# Prints one line of yes/no fields, or a diagnostic starting with "error": for Alt-k,
# "<ed2> <ed3-after-ed2> <prompt-top-after> <prompt-bottom-after>"; then, for a changed
# functions file and Enter on `f`, "<reload line> <before the new output>".
# Every wait is for a marker, with a timeout only as a bound.
result="$("$PY" -I - "$ZSHRC" "$T" <<'PY' 2>"$T/py.err"
import os, pty, select, sys, time
zshrc, tmp = sys.argv[1], sys.argv[2]
env = {"HOME": tmp + "/home", "ZSH": tmp + "/omz", "HOMEBREW_PREFIX": tmp + "/brew",
       "TERM": "xterm-256color", "PATH": "/usr/bin:/bin"}
try:
    pid, fd = pty.fork()
except OSError as e:
    print("nopty:", e); sys.exit(0)
if pid == 0:
    os.execve("/bin/zsh", ["zsh", "-f", "-i"], env)

def read_until(marker, timeout=5.0):
    buf, end = b"", time.time() + timeout
    while time.time() < end:
        if marker is not None and marker in buf:
            return buf
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
    return buf

read_until(b"%", 3.0)
os.write(fd, ("source '%s'; PS1=$'TOP-LINE\\nBOTTOM> '\r" % zshrc).encode())
if b"BOTTOM> " not in read_until(b"BOTTOM> "):
    print("error: the two-line prompt never appeared"); sys.exit(0)
yn = lambda b: "yes" if b else "no"
def cleared(out):
    ed2 = out.rfind(b"\x1b[2J")
    after = out[ed2:] if ed2 >= 0 else b""
    return [yn(ed2 >= 0), yn(b"\x1b[3J" in after), yn(b"TOP-LINE" in after), yn(b"BOTTOM> " in after)]
fields = []
os.write(fd, b"\x1bk")
fields += cleared(read_until(b"\x1b[3J"))
fnp = tmp + "/home/.config/zsh/functions"
old = os.stat(fnp).st_mtime
with open(fnp, "w") as fh:
    fh.write("f() { print NEW-F }\n")
os.utime(fnp, (old + 60, old + 60))
os.write(fd, b"f\r")
reload_out = read_until(b"NEW-F")
line = b"zsh: reloaded ~/.config/zsh/functions"
fields += [yn(line in reload_out), yn(0 <= reload_out.find(line) < reload_out.find(b"NEW-F"))]
os.kill(pid, 9)
os.waitpid(pid, 0)
print(" ".join(fields))
PY
)"

case "$result" in
  nopty*) echo "INCONCLUSIVE: no pseudo-terminal ($result); run it unsandboxed" >&2; exit 2 ;;
  ''|error*) _fail "the pty run completed" "${result:-$(tail -3 "$T/py.err")}" ;;
  *)
    read -r k2 k3 ktop kbot rl rlorder <<<"$result"
    is "Alt-k clears the screen (ED2)" "$k2" yes
    is "the scrollback erase (ED3) follows the ED2" "$k3" yes
    is "the prompt's top line is redrawn after the clear" "$ktop" yes
    is "and its bottom line" "$kbot" yes
    is "a changed functions file prints the reload line on the next command" "$rl" yes
    is "and the reload line comes before the new function's output" "$rlorder" yes ;;
esac

# One line per TERM: "<the prompt line as shown after typing exit>|<TERM>|<TERMINFO_DIRS>",
# or a diagnostic starting with "error".
terms="$("$PY" -I - "$LOGIN_ZSH" "$ZSHENV" "$T" <<'PY' 2>"$T/py-term.err"
import os, pty, re, select, sys, time
zsh, zshenv, tmp = sys.argv[1:4]
rc = tmp + "/term-rc"
os.makedirs(rc, exist_ok=True)
with open(rc + "/.zshrc", "w") as fh:
    fh.write('source "%s"\n' % zshenv
             + 'zle-line-pre-redraw() { region_highlight=("0 $#BUFFER fg=green") }\n'
             + "zle -N zle-line-pre-redraw\nPS1='P> '\n")

def read_until(fd, marker, timeout=5.0):
    buf, end = b"", time.time() + timeout
    while time.time() < end:
        if marker is not None and marker in buf:
            return buf
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
    return buf

def shown(out, prompt=b"P> "):
    # The prompt line as a terminal shows it: text overwrites at the cursor, CR, BS and the
    # CSI cursor moves and line erase act, and every other escape draws nothing.
    line, col, i = list(prompt), len(prompt), 0
    while i < len(out):
        m = re.match(rb"\x1b\[([0-9;?]*)([@-~])", out[i:])
        if m:
            n = int(m.group(1)) if m.group(1).isdigit() else 1
            if m.group(2) == b"D": col = max(0, col - n)
            elif m.group(2) == b"C": col += n
            elif m.group(2) == b"K": del line[col:]
            i += m.end()
            continue
        c = out[i]
        i += 1
        if c == 0x1b: i += 1
        elif c == 0x0d: col = 0
        elif c == 0x08: col = max(0, col - 1)
        elif c >= 0x20:
            line += [0x20] * (col + 1 - len(line))
            line[col] = c
            col += 1
    return bytes(line).decode(errors="replace")

def run(term, extra):
    env = dict({"HOME": tmp + "/home", "ZDOTDIR": rc, "TERM": term, "PATH": "/usr/bin:/bin"}, **extra)
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(zsh, ["zsh", "-i"], env)
    try:
        out = read_until(fd, b"P> ")
        if b"P> " not in out:
            return "error: no prompt with TERM=%s" % term
        out = out[out.rfind(b"P> ") + 3:]
        for ch in b"exit":
            os.write(fd, bytes([ch]))
            out += read_until(fd, bytes([ch]))
        out += read_until(fd, None, 0.3)
        os.write(fd, b'\x15print -r -- "S-$((1+1))|$TERM|${TERMINFO_DIRS-unset}|E-$((2+2))"\r')
        m = re.search(rb"S-2\|(.*?)\|(.*?)\|E-4", read_until(fd, b"E-4"))
        if not m:
            return "error: no state line with TERM=%s" % term
        return "%s|%s|%s" % (shown(out), m.group(1).decode(), m.group(2).decode())
    finally:
        # Close the master before reaping: a killed zsh with unread output otherwise waits in
        # its tty close for the output to drain, and waitpid with it.
        os.kill(pid, 9)
        os.close(fd)
        os.waitpid(pid, 0)

print(run("xterm-ghostty", {}))
print(run("xterm-no-such-terminal", {}))
PY
)"
case "$terms" in
  ''|error*|*$'\n'error*) _fail "the TERM pty runs completed" "${terms:-$(tail -3 "$T/py-term.err")}" ;;
  *)
    { IFS='|' read -r s1 t1 _; IFS='|' read -r s2 t2 _; } <<<"$terms"
    is "an ssh login's xterm-ghostty, unknown here, edits the line in place" "$s1" "P> exit"
    is "and keeps xterm-ghostty, through Ghostty.app's entry" "$t1" xterm-ghostty
    is "a TERM nothing here ships edits the line in place" "$s2" "P> exit"
    is "through xterm-256color" "$t2" xterm-256color ;;
esac

mkdir -p "$T/omz-comp" "$T/omz-race" "$T/bin"
cat > "$T/omz-comp/oh-my-zsh.sh" <<'ZSH'
[[ -n "$ZSH_CACHE_DIR" ]] || ZSH_CACHE_DIR="$ZSH/cache"
[[ -d "$ZSH_CACHE_DIR/completions" ]] || mkdir -p "$ZSH_CACHE_DIR/completions"
fpath=("$ZSH_CACHE_DIR/completions" $fpath)
autoload -U compinit
compinit -u -d "$ZSH/zcompdump"
ZSH
# Another shell publishing _tagteam between this shell's compinit and the block.
{ cat "$T/omz-comp/oh-my-zsh.sh"
  printf '%s\n' "printf '#compdef tagteam\\ncompadd -- switch status\\n' > \"\$ZSH_CACHE_DIR/completions/_tagteam\""
} > "$T/omz-race/oh-my-zsh.sh"
# With $HOME/.fail-completions, the generator prints part of a completion and fails, leaving
# $HOME/.generator-ran.
cat > "$T/bin/tagteam" <<'SH'
#!/bin/sh
if [ "$*" = "completions zsh" ] && [ -e "$HOME/.fail-completions" ]; then
  printf '#compdef tagteam\ncompadd -- part'
  : > "$HOME/.generator-ran"
  exit 1
elif [ "$*" = "completions zsh" ]; then
  printf '#compdef tagteam\ncompadd -- switch status\n'
else
  printf 'RAN<%s>END\n' "$*"
fi
SH
chmod +x "$T/bin/tagteam"

# One line: "<written> <completed> <regenerated> <completed> <quiet> <raced> <kept>", the
# completed and raced fields being the words `tagteam sw`, Tab and Enter ran tagteam with
# (raced: in a shell whose cache gained _tagteam after its compinit), kept saying whether a
# failed generator left the cached file as it was and no temporary file; or a diagnostic
# starting with "error".
comp="$("$PY" -I - "$ZSHRC" "$T" <<'PY' 2>"$T/py-comp.err"
import os, pty, re, select, sys, time
zshrc, tmp = sys.argv[1], sys.argv[2]
script = tmp + "/omz-comp/cache/completions/_tagteam"
fresh = b"#compdef tagteam\ncompadd -- switch status\n"

def read_until(fd, marker, timeout=5.0):
    buf, end = b"", time.time() + timeout
    while time.time() < end:
        if marker is not None and marker in buf:
            return buf
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
    return buf

def start(omz):
    env = {"HOME": tmp + "/home", "ZSH": tmp + "/" + omz, "HOMEBREW_PREFIX": tmp + "/brew",
           "TERM": "xterm-256color", "PATH": tmp + "/bin:/usr/bin:/bin"}
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(tmp + "/home")
        os.execve("/bin/zsh", ["zsh", "-f", "-i"], env)
    read_until(fd, b"%", 3.0)
    os.write(fd, ("source '%s'; PS1='READY''> '\r" % zshrc).encode())
    out = read_until(fd, b"READY> ")
    if b"READY> " not in out:
        print("error: no prompt after sourcing dot_zshrc with ZSH=%s" % omz); sys.exit(0)
    return pid, fd, out

def stop(pid, fd):
    os.kill(pid, 9)
    os.close(fd)
    os.waitpid(pid, 0)

def written(want, timeout=5.0):
    end = time.time() + timeout
    while True:
        try:
            with open(script, "rb") as fh:
                if fh.read() == want:
                    return "yes"
        except OSError:
            pass
        if time.time() > end:
            return "no"
        time.sleep(0.05)

def completed(fd):
    os.write(fd, b"tagteam sw\t\r")
    m = re.search(rb"RAN<(.*?)>END", read_until(fd, b">END"))
    return (m.group(1).decode() or "none") if m else "none"

fields = []
pid, fd, _ = start("omz-comp")
fields += [written(fresh), completed(fd)]
stop(pid, fd)
with open(script, "wb") as fh:
    fh.write(b"#compdef tagteam\ncompadd -- swoosh status\n")
pid, fd, _ = start("omz-comp")
fields += [written(fresh), completed(fd)]
stop(pid, fd)
pid, fd, out = start("omz")
os.write(fd, b"print -r -- DONE-$((6*7))\r")
out += read_until(fd, b"DONE-42")
out += read_until(fd, None, 0.3)
stop(pid, fd)
fields.append("yes" if not re.search(rb"_tagteam|_comps|no such file", out) else "no")
pid, fd, _ = start("omz-race")
fields.append(completed(fd))
stop(pid, fd)
old = b"#compdef tagteam\ncompadd -- old status\n"
with open(script, "wb") as fh:
    fh.write(old)
home = tmp + "/home"
open(home + "/.fail-completions", "w").close()
pid, fd, _ = start("omz-comp")
end, settled = time.time() + 5.0, False
while time.time() < end and not settled:
    left = [n for n in os.listdir(os.path.dirname(script)) if n.startswith("._tagteam.")]
    settled = os.path.exists(home + "/.generator-ran") and not left
    time.sleep(0.05)
stop(pid, fd)
os.remove(home + "/.fail-completions")
with open(script, "rb") as fh:
    fields.append("yes" if settled and fh.read() == old else "no")
print(" ".join(fields))
PY
)"
case "$comp" in
  ''|error*) _fail "the completion pty runs completed" "${comp:-$(tail -3 "$T/py-comp.err")}" ;;
  *)
    read -r cw1 cr1 cw2 cr2 cq crace ckept <<<"$comp"
    is "a first shell writes _tagteam into Oh My Zsh's completions cache" "$cw1" yes
    is "and tagteam sw, Tab completes to tagteam switch" "$cr1" switch
    is "the next shell rewrites a stale _tagteam" "$cw2" yes
    is "and completes from the new one" "$cr2" switch
    is "without Oh My Zsh the block prints nothing" "$cq" yes
    is "a shell whose cache gained _tagteam after its compinit still completes tagteam switch" "$crace" switch
    is "a failed generator leaves the cached _tagteam as it was and no temporary file" "$ckept" yes ;;
esac

printf '\npassed: %d  failed: %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
