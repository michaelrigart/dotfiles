#!/usr/bin/env bash
# Tests for dot_local/bin/executable_vault-stale: it prints each vault note whose describes: entry
# matches a file the branch changed, added, removed or renamed, names what it could not read, follows
# no symbolic link, and never opens the real vault (HOME and VAULT_STALE_VAULT are scratch folders).
#
#   ./tests/vault-stale.test.sh   (sandboxed is fine)
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
VS="$SRC/dot_local/bin/executable_vault-stale"
[ -f "$VS" ] || { echo "missing script under test: $VS" >&2; exit 2; }
pass=0; fail=0
_pass() { printf '  PASS: %s\n' "$1"; pass=$((pass + 1)); }
_fail() { printf '  FAIL: %s\n    | got: %s\n' "$1" "$2"; fail=$((fail + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/vault-stale.XXXXXX")" && [ -d "$T" ] || { echo "cannot make a scratch folder" >&2; exit 2; }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_NAMESPACE
trap 'chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@t\n[commit]\n\tgpgsign = false\n' > "$GIT_CONFIG_GLOBAL"

V="$T/vault"
R=""
rc=0
# repo <dir>: a repository on main with one commit; $R names it.
repo() { R=$1; mkdir -p "$R" && git init -q -b main "$R" && commit base; }
commit() { git -C "$R" add -A && git -C "$R" commit -q --allow-empty -m "${1:-c}"; }
# wf <path>: write stdin to <path> in $R.
wf() { case $1 in */*) mkdir -p "$R/${1%/*}";; esac; cat > "$R/$1"; }
# add <path>...: each file, its own path as content.
add() { local p; for p; do printf '%s\n' "$p" | wf "$p"; done; }
# only <path>: a fresh branch off main whose one change adds <path>.
only() { git -C "$R" checkout -q -B one main && add "$1" && commit one; }
# vault: an empty vault.
vault() { chmod -R u+rwX "$V" 2>/dev/null; rm -rf "$V"; mkdir -p "$V"; }
# nf <note>: write stdin to <note> in the vault.
nf() { case $1 in */*) mkdir -p "$V/${1%/*}";; esac; cat > "$V/$1"; }
# note <note> <entry>...: a note whose describes: is a block list of single-quoted entries.
note() {
  local p=$1; shift
  { printf -- '---\ntitle: x\ndescribes:\n'; printf "  - '%s'\n" "$@"; printf -- '---\nbody\n'; } | nf "$p"
}
# runin <dir> <args...>: run the command in <dir>; sets rc, $T/out, $T/err.
runin() {
  local d=$1; shift
  ( CDPATH= cd -- "$d" && HOME="$T" VAULT_STALE_VAULT="$V" "$VS" "$@" ) >"$T/out" 2>"$T/err"; rc=$?
}
run() { runin "$R" "$@"; }
# watched: run under a 10 s alarm, which the command inherits.
watched() {
  ( CDPATH= cd -- "$R" && HOME="${HOMEDIR:-$T}" VAULT_STALE_VAULT="$V" perl -e 'alarm 10; exec @ARGV' "$VS" ) \
    >"$T/out" 2>"$T/err"; rc=$?
}
got() { printf 'rc=%s out=[%s] err=[%s]' "$rc" "$(cat "$T/out")" "$(cat "$T/err")"; }
# hit <note> <entry>: one expected output line.
hit() { printf '%s/%s\t%s' "$V" "$1" "$2"; }
# is <label> <rc> [line...]: the exit status and the whole of stdout; nothing on stderr when rc is 0.
is() {
  local label=$1 want=$2; shift 2
  if [ $# -gt 0 ]; then printf '%s\n' "$@" > "$T/want"; else : > "$T/want"; fi
  if [ "$rc" -eq "$want" ] && cmp -s "$T/want" "$T/out" && { [ "$want" -ne 0 ] || [ ! -s "$T/err" ]; }; then
    _pass "$label"
  else _fail "$label" "$(got)"; fi
}
# says <label> <line>: stderr holds exactly this line.
says() { if grep -qxF -- "$2" "$T/err"; then _pass "$1"; else _fail "$1" "$(got)"; fi; }

# --- the change under test: modify, rename, delete, add ---------------------------------------
repo "$T/Code/Org/repo"
add src/app.rb old/name.txt gone.txt lib/deep/nested/mod.rb kept.txt
commit files
git -C "$R" checkout -q -b feature
printf 'more\n' >> "$R/src/app.rb"
printf 'more\n' >> "$R/lib/deep/nested/mod.rb"
mkdir -p "$R/new"; git -C "$R" mv old/name.txt new/name.txt
git -C "$R" rm -q gone.txt
add 'with space.txt' $'new\nline.txt' -dash.txt
commit change

vault
printf -- '---\ndescribes: ["Org/repo:nothing", "Org/repo:src/app.rb"]\n---\n' | nf "Dev/inline.md"
run; is "an inline list matches" 0 "$(hit Dev/inline.md Org/repo:src/app.rb)"

vault
printf -- "---\ndescribes: [ 'Org/repo:a,b' , Org/repo:src/*.rb ]  # why\n---\n" | nf "inline.md"
run; is "an inline list with single quotes, a bare entry and a comment" 0 "$(hit inline.md 'Org/repo:src/*.rb')"

vault
printf -- '---\ntags: [a]\ndescribes:\n  - Org/repo:nothing\n\n  # why\n  - "Org/repo:src/app.rb"\naliases:\n  - x\n---\n' | nf "Dev/block.md"
run; is "a block list matches" 0 "$(hit Dev/block.md Org/repo:src/app.rb)"

vault
printf -- '---\r\ndescribes:\r\n- Org/repo:src/app.rb  # why\r\n---\r\n' | nf "flush.md"
run; is "an unindented block list with CRLF and a comment" 0 "$(hit flush.md Org/repo:src/app.rb)"

vault
note deep.md 'Org/repo:lib/*.rb'
run; is "* crosses /" 0 "$(hit deep.md 'Org/repo:lib/*.rb')"

vault
note other.md 'Org/other:src/app.rb' 'dotfiles:src/app.rb' 'repo:src/app.rb'
run; is "another project's entry does not match" 0

vault
note old.md 'Org/repo:old/name.txt'
note new.md 'Org/repo:new/name.txt'
run; is "a renamed file matches its old name and its new one" 0 \
  "$(hit new.md Org/repo:new/name.txt)" "$(hit old.md Org/repo:old/name.txt)"

vault
note gone.md 'Org/repo:gone.txt'
run; is "a deleted file matches" 0 "$(hit gone.md Org/repo:gone.txt)"

vault
note kept.md 'Org/repo:kept.txt'
run; is "no match prints nothing and exits 0" 0

vault
note space.md 'Org/repo:with space.txt'
note line.md 'Org/repo:new*line.txt'
note dash.md 'Org/repo:-dash*'
run; is "a diff path with a space, a newline or a leading dash stays one path" 0 \
  "$(hit dash.md 'Org/repo:-dash*')" "$(hit line.md 'Org/repo:new*line.txt')" \
  "$(hit space.md 'Org/repo:with space.txt')"

vault
note two.md 'Org/repo:gone.txt' 'Org/repo:src/app.rb'
note b/z.md 'Org/repo:src/app.rb'
note a.md 'Org/repo:src/app.rb'
run; is "one line per note, its first matching entry, in path order" 0 \
  "$(hit a.md Org/repo:src/app.rb)" "$(hit b/z.md Org/repo:src/app.rb)" "$(hit two.md Org/repo:gone.txt)"

git -C "$R" config diff.relative true
vault
note root.md 'Org/repo:gone.txt'
runin "$R/src"; is "diff.relative and a subdirectory do not narrow the change" 0 "$(hit root.md Org/repo:gone.txt)"
git -C "$R" config --unset diff.relative

# --- which notes are read ----------------------------------------------------------------------
vault
for p in Queue/q.md templates/t.md .obsidian/o.md .trash/d.md Area/Queue/deeper.md; do note "$p" 'Org/repo:gone.txt'; done
run; is "Queue, templates, .obsidian and .trash at the top are not read" 0 "$(hit Area/Queue/deeper.md Org/repo:gone.txt)"

vault
note Guides.md/inside.md 'Org/repo:gone.txt'
run; is "a note under a folder named Guides.md matches" 0 "$(hit Guides.md/inside.md Org/repo:gone.txt)"

vault
note 'note with space.md' 'Org/repo:gone.txt'
note '-dash.md' 'Org/repo:gone.txt'
note '-d/in *[x]?.md' 'Org/repo:gone.txt'
run; is "note names with a space, a leading dash and glob characters" 0 \
  "$(hit '-d/in *[x]?.md' Org/repo:gone.txt)" "$(hit -dash.md Org/repo:gone.txt)" \
  "$(hit 'note with space.md' Org/repo:gone.txt)"

vault
note $'two\nlines\tx.md' 'Org/repo:gone.txt'
note 'two?lines?x.md' 'Org/repo:nothing'
run; is "a note name with a newline or a tab prints no line" 2
says "a note name with a newline or a tab is named, not passed off as another note" "vault-stale: cannot read $V/two?lines?x.md"

vault
note Dev/real.md 'Org/repo:gone.txt'
mkdir -p "$T/outside/folder"
printf -- '---\ndescribes: [Org/repo:gone.txt]\n---\n' > "$T/outside/note.md"
printf -- '---\ndescribes: [Org/repo:gone.txt]\n---\n' > "$T/outside/folder/under.md"
ln -s "$T/outside/note.md" "$V/Dev/linked.md"
chmod 000 "$T/outside/note.md"
run; is "a linked note is not read" 0 "$(hit Dev/real.md Org/repo:gone.txt)"
rm "$V/Dev/linked.md"
ln -s "$T/outside/folder" "$V/linked-folder"
ln -s "$T/outside/folder" "$V/linked-folder.md"
chmod 000 "$T/outside/folder"
run; is "a note under a linked folder is not read" 0 "$(hit Dev/real.md Org/repo:gone.txt)"
chmod 700 "$T/outside/folder"; chmod 600 "$T/outside/note.md"

vault
printf 'x' | nf image.png
chmod 000 "$V/image.png"
printf -- '---\ndescribes: [Org/repo:gone.txt]\n---\n' | nf attachment.txt
run; is "only .md files are read" 0

vault
note real.md 'Org/repo:gone.txt'
mkfifo "$V/Pending.md" "$V/pipe"
watched; is "a FIFO is skipped and the command returns" 0 "$(hit real.md Org/repo:gone.txt)"

vault
printf '# head\ndescribes: [Org/repo:gone.txt]\n---\n' | nf bare.md
printf -- '---\ntitle: x\n---\ndescribes: [Org/repo:gone.txt]\n' | nf body.md
printf -- '---\ndescribes: [Org/repo:gone.txt]\n' | nf unclosed.md
printf -- '---\ndescribes: []\n---\n' | nf empty-list.md
printf -- '---\ndescribes:\ntitle: x\n---\n' | nf no-value.md
printf -- '---\nmeta:\n  describes: [Org/repo:gone.txt]\n---\n' | nf nested.md
: | nf empty.md
run; is "a note with no frontmatter or no describes: is skipped silently" 0

vault
{ printf -- '---\nlong: |\n'; yes '  xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' | head -n 2200
  printf 'describes: [Org/repo:gone.txt]\n---\n'; } | nf large.md
run; is "describes: after 100 kB of other frontmatter matches" 0 "$(hit large.md Org/repo:gone.txt)"

# --- what it cannot read -----------------------------------------------------------------------
vault
note a.md 'Org/repo:gone.txt'
note Dev/locked.md 'Org/repo:gone.txt'
note z.md 'Org/repo:gone.txt'
note shut/in.md 'Org/repo:gone.txt'
chmod 000 "$V/Dev/locked.md" "$V/shut"
run; is "an unreadable note exits 2 and the other matches are still printed" 2 \
  "$(hit a.md Org/repo:gone.txt)" "$(hit z.md Org/repo:gone.txt)"
says "an unreadable note is named" "vault-stale: cannot read $V/Dev/locked.md"
says "an unreadable folder is named" "vault-stale: cannot read $V/shut"

for bad in 'gone.txt' ':gone.txt' 'Org/repo:' ''; do
  vault
  note bad.md "$bad" 'Org/repo:gone.txt'
  run; is "the entry '$bad' exits 2 and the good one still matches" 2 "$(hit bad.md Org/repo:gone.txt)"
  says "the entry '$bad' names the note" "vault-stale: entry without a project in $V/bad.md"
done

for form in 'describes: Org/repo:gone.txt' 'describes: [Org/repo:gone.txt,' \
  'describes: ["Org/repo:gone.txt" x]' $'describes:\n  [Org/repo:gone.txt]' \
  $'describes:\n  - "Org/repo:gone.txt" x' $'describes:\n  - Org/repo:nothing\n-Org/repo:gone.txt' \
  $'describes:\n  - [Org/repo:gone.txt]' $'describes:\n  - Org/repo: gone.txt' \
  'describes: ["Org/repo:gone.txt "]' 'describes: [" Org/repo:gone.txt"]' 'describes: ["Org/repo :gone.txt"]' \
  'describes: ["Org/repo:gone\n.txt"]' $'describes:\n  - "Org/repo:gone\\x2etxt"'; do
  vault
  printf -- '---\n%s\n---\n' "$form" | nf form.md
  run; is "a malformed describes: exits 2: ${form//$'\n'/ }" 2
  says "a malformed describes: names the note: ${form//$'\n'/ }" "vault-stale: cannot read $V/form.md"
done

vault
rmdir "$V"
run; is "a missing vault exits 2" 2
mkdir "$T/elsewhere"; ln -s "$T/elsewhere" "$V"
run; is "a vault that is a link exits 2" 2
says "a vault it cannot open is named" "vault-stale: cannot read $V"
printf -- "---\ndescribes: ['Org/repo:gone.txt']\n---\n" > "$T/elsewhere/n.md"
mkdir "$T/elsewhere/x"
SAVED=$V
for tail in // /. /./ /x/..; do
  V="$SAVED$tail"; run
  is "a vault that is a link, named with a trailing $tail, exits 2 and reads nothing" 2
done
V=$SAVED
rm "$V"

# --- globs, as shell case reads them -----------------------------------------------------------
repo "$T/glob/Code/Org/repo"
# gm <label> <glob> <path that matches> <path that does not>, with HOME=$T/glob.
gm() {
  vault
  note g.md "Org/repo:$2"
  only "$3"; HOMEDIR="$T/glob" grun; is "$1 matches" 0 "$(hit g.md "Org/repo:$2")"
  only "$4"; HOMEDIR="$T/glob" grun; is "$1 does not match" 0
}
grun() { ( CDPATH= cd -- "$R" && HOME="$HOMEDIR" VAULT_STALE_VAULT="$V" "$VS" ) >"$T/out" 2>"$T/err"; rc=$?; }

gm '?' 'g/q?.x' g/qa.x g/qab.x
gm '[ab]' 'g/s[ab].x' g/sa.x g/sc.x
gm '[!a]' 'g/n[!a].x' g/nb.x g/na.x
gm '[^a]' 'g/n[^a].x' g/nb.x g/na.x
gm 'a range' 'g/r[0-4].x' g/r3.x g/r7.x
gm '[\]]' 'g/k[\]].x' 'g/k].x' 'g/k\.x'
gm '[a-]' 'g/h[a-].x' g/h-.x g/hb.x
vault
note g.md 'Org/repo:g/v[z-a].x'
only g/va.x; HOMEDIR="$T/glob" grun; is "a reversed range matches nothing" 0
gm 'a leading ] in a bracket' 'g/k[]a].x' 'g/k].x' g/kb.x
gm '[[:alnum:]]' 'g/c[[:alnum:]].x' g/c7.x g/c_.x
gm '[[:alpha:]]' 'g/c[[:alpha:]].x' g/cq.x g/c7.x
gm '[[:blank:]]' 'g/c[[:blank:]].x' $'g/c\t.x' $'g/c\n.x'
gm '[[:cntrl:]]' 'g/c[[:cntrl:]].x' $'g/c\001.x' g/cq.x
gm '[[:digit:]]' 'g/c[[:digit:]].x' g/c7.x g/cq.x
gm '[[:graph:]]' 'g/c[[:graph:]].x' 'g/c!.x' 'g/c .x'
gm '[[:lower:]]' 'g/c[[:lower:]].x' g/cq.x g/cQ.x
gm '[[:print:]]' 'g/c[[:print:]].x' 'g/c .x' $'g/c\t.x'
gm '[[:punct:]]' 'g/c[[:punct:]].x' 'g/c!.x' g/cq.x
gm '[[:space:]]' 'g/c[[:space:]].x' $'g/c\n.x' g/cq.x
gm '[[:upper:]]' 'g/c[[:upper:]].x' g/cQ.x g/cq.x
gm '[[:xdigit:]]' 'g/c[[:xdigit:]].x' g/cF.x g/cG.x
gm '\*' 'g/e\*.x' 'g/e*.x' g/ex.x
gm 'an unclosed [' 'g/u[.x' 'g/u[.x' g/u.x
gm 'a dot, parentheses and a plus' 'g/m.(1)+.x' 'g/m.(1)+.x' 'g/mx(1).x'
gm 'a star between literals' 'g/*ab*cd' g/xabyabzcd g/xabyc

vault
printf -- '---\ndescribes: ["Org/repo:g/e\\\\*.x"]\n---\n' | nf g.md
only 'g/e*.x'; HOMEDIR="$T/glob" grun
is "a doubled backslash in double quotes is one" 0 "$(hit g.md 'Org/repo:g/e\*.x')"

vault
note g.md "Org/repo:g/$(printf '*a%.0s' {1..30})*b"
only "g/$(printf 'a%.0s' {1..200})"
HOMEDIR="$T/glob" watched; is "a glob of many stars returns" 0

vault
note g.md "Org/repo:$(printf '[%.0s' {1..12000})" 'Org/repo:g/*'
HOMEDIR="$T/glob" watched; is "a glob over 1024 bytes exits 2 and the good entry still matches" 2 "$(hit g.md 'Org/repo:g/*')"
says "a glob over 1024 bytes names the note" "vault-stale: cannot read $V/g.md"

vault
open=$(printf '[%.0s' {1..1000})
{ printf -- '---\ndescribes:\n'; for _ in {1..300}; do printf "  - 'Org/repo:%s'\n" "$open"; done
  printf -- '---\n'; } | nf g.md
HOMEDIR="$T/glob" watched; is "many unclosed [ return" 0

# --- the project -------------------------------------------------------------------------------
repo "$T/.local/share/chezmoi"
only zshrc
vault
note dot.md 'dotfiles:zshrc'
note org.md 'Org/repo:zshrc'
run; is "the dotfiles checkout is the project dotfiles" 0 "$(hit dot.md dotfiles:zshrc)"
git -C "$R" worktree add -q "$T/.local/share/chezmoi-line" -b line
printf 'x\n' >> "$T/.local/share/chezmoi-line/zshrc"
git -C "$T/.local/share/chezmoi-line" commit -q -am line
runin "$T/.local/share/chezmoi-line"
is "a sibling worktree takes its main checkout's project" 0 "$(hit dot.md dotfiles:zshrc)"
export GIT_DIR="$T/Code/Org/repo/.git"
run; is "an exported GIT_DIR does not change the result" 0 "$(hit dot.md dotfiles:zshrc)"
unset GIT_DIR

vault
note out.md 'Org/repo:f' 'dotfiles:f'
note one.md 'repo:f'
note deep.md 'Org/sub/repo:f'
repo "$T/Code/repo"; only f
run; is "a checkout directly under ~/Code is the project of its own name" 0 "$(hit one.md repo:f)"
repo "$T/Code/Org/sub/repo"; only f
run; is "a checkout three folders under ~/Code is the project of its whole path" 0 "$(hit deep.md Org/sub/repo:f)"
# ~/Code/dotfiles has no project key: the name is the chezmoi repository's. The Code folder itself
# is tried last, because a repository there would hold the ones above.
for d in elsewhere-repo .local/share/other Code/dotfiles Code; do
  repo "$T/$d"; only f
  run; is "a checkout at $d exits 2" 2
  says "a checkout at $d is refused by name" "vault-stale: not a checkout under ~/Code or the dotfiles"
done
rm -rf "$T/Code/.git"
mkdir "$T/plain"
runin "$T/plain"; is "outside a repository exits 2" 2
says "outside a repository says so" "vault-stale: not a git repository"

# --- the base ----------------------------------------------------------------------------------
repo "$T/Code/Org/stack"
add s.txt; commit file
git -C "$R" checkout -q -b lower
printf 'lower\n' >> "$R/s.txt"; commit lower
git -C "$R" checkout -q -b upper
printf 's.txt\n' > "$R/s.txt"; add u.txt; commit upper
vault
note s.md 'Org/stack:s.txt'
run --base lower; is "a file the upper branch restores matches against the lower one" 0 "$(hit s.md Org/stack:s.txt)"
run; is "and not against the default branch" 0
git -C "$R" update-ref refs/remotes/origin/trunk lower
git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
run; is "the default base is the remote's default branch" 0 "$(hit s.md Org/stack:s.txt)"
git -C "$R" symbolic-ref -d refs/remotes/origin/HEAD

run --bogus; is "an unknown option exits 2" 2
says "an unknown option gets the usage" "vault-stale: usage: vault-stale [--base <ref>]"
run --base; is "--base without a ref exits 2" 2
run extra; is "an argument exits 2" 2
run --base lower extra; is "an argument after --base exits 2" 2
run --base nosuch; is "a base that names no commit exits 2" 2
says "a base that names no commit is named" "vault-stale: no commit named 'nosuch'"
run --base "--output=$T/written"
if [ "$rc" -eq 2 ] && [ -z "$(find "$T" -name 'written*')" ]; then _pass "--base --output=<file> exits 2 and creates no file"
else _fail "--base --output=<file> exits 2 and creates no file" "$(got)"; fi

echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
