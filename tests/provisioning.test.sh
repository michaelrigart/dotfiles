#!/usr/bin/env bash
# test-slow  # 70 s on 2026-12-31
# Test for the provisioning checklist .scripts/machine-checklist.tsv (spec 2026-11-22-complete-
# provisioning, section 5). Section 1: the checklist is well-formed and every verify command stays
# read-only. The lint runs against the real list and against throwaway lists, one negative fixture
# per rule, so each check is shown able to fail. The structural rules are the ones machine-check.sh
# enforces: the fixtures that break them must also make machine-check.sh exit 2, and the real list
# (every verify swapped for `true`) must pass it. Only section 6 runs a verify of the real list, its
# text read from the list, against stubs and scratch files, never the machine.
# Sections 2 to 4 check the repository's coverage: new specs name their provisioning, every setup
# script and LaunchAgent is reached by it; each against the real tree and a throwaway one.
# Section 6 runs rows' verifies against stubs.
# Run: ./tests/provisioning.test.sh
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
LISTFILE="$SRC/.scripts/machine-checklist.tsv"
TOML="$SRC/.chezmoidata/machines.toml"
CHECKER="$SRC/.scripts/machine-check.sh"
PLUGINS="$SRC/dot_config/agents/plugins.conf"
pass=0; fail=0; OUT=""; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC)"; }

for f in "$LISTFILE" "$TOML" "$CHECKER" "$PLUGINS"; do
  [ -f "$f" ] || { echo "MISSING SUBJECT: ${f#"$SRC"/}"; exit 2; }
done

T=$(mktemp -d "${TMPDIR:-/tmp}/provisioningtest.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
mkdir -p "$T/src/.chezmoidata" "$T/src/.scripts"
cp "$TOML" "$T/src/.chezmoidata/machines.toml"
cp "$CHECKER" "$T/src/.scripts/machine-check.sh"
chmod 755 "$T/src/.scripts/machine-check.sh"

KNOWN=$(sed -n 's/^known_hostnames *= *\[\(.*\)\]/\1/p' "$TOML" | tr -d '" ' | tr ',' ' ')
[ -n "$KNOWN" ] || { echo "no known_hostnames in $TOML"; exit 2; }
FIRST_KNOWN=${KNOWN%% *}

# Left boundary of a forbidden command word: not a letter, digit, underscore, dot or dash before it.
B='(^|[^[:alnum:]_.-])'
# The verify lint's forbidden fragments: a name, the ERE that finds it, and a verify that has it.
F_NAME=(); F_RE=(); F_EX=()
forbid(){ F_NAME+=("$1"); F_RE+=("$2"); F_EX+=("$3"); }
forbid "sudo"              "${B}sudo(edit)?([^[:alnum:]_-]|$)"    'sudo -n true'
forbid "sudo"              "${B}sudo(edit)?([^[:alnum:]_-]|$)"    'true && /usr/bin/sudo'
forbid "sudo"              "${B}sudo(edit)?([^[:alnum:]_-]|$)"    'sudoedit /etc/hosts'
forbid "op"                "${B}op[[:space:]]"                     'op read op://Private/Item/field'
forbid "op"                "${B}op[[:space:]]"                     'op inject -i x'
forbid "op"                "${B}op[[:space:]]"                     'op run -- true'
forbid "rm"                "${B}rm[[:space:]]"                     'rm -f /tmp/x'
forbid "mv"                "${B}mv[[:space:]]"                     'mv a b'
forbid "cp"                "${B}cp[[:space:]]"                     'cp a b'
forbid "tee"               "${B}tee[[:space:]]"                    'true | tee x'
forbid "touch"             "${B}touch[[:space:]]"                  'touch x'
forbid "mkdir"             "${B}mkdir[[:space:]]"                  'mkdir x'
forbid "ln"                "${B}ln[[:space:]]"                     'ln -s a b'
forbid "chmod"             "${B}chmod[[:space:]]"                  'chmod 600 x'
forbid "chown"             "${B}chown[[:space:]]"                  'chown me x'
forbid "kill"              "${B}(kill|killall|pkill)[[:space:]]"   'killall Dock'
forbid "kickstart"         "${B}kickstart"                         'launchctl kickstart gui/501/x'
forbid "bootstrap"         "${B}bootstrap"                         'launchctl bootstrap gui/501 x'
forbid "bootout"           "${B}bootout"                           'launchctl bootout gui/501/x'
forbid "launchctl change"  "${B}launchctl[[:space:]]+(load|unload|enable|disable|remove|submit|start|stop|kill)" 'launchctl unload x'
forbid "defaults write"    "${B}defaults[[:space:]]+(-[A-Za-z]+[[:space:]]+)*(write|delete|import|rename)" 'defaults write com.x y 1'
forbid "osascript"         "${B}osascript"                         'osascript -e x'
forbid "open"              "${B}open[[:space:]]"                   'open -a Alfred'
forbid "netbird change"    "${B}netbird[[:space:]]+(up|down|login|logout|service)" 'netbird up'
forbid "netbird change"    "${B}netbird[[:space:]]+(up|down|login|logout|service)" 'netbird down'
forbid "herdr plugin change" "${B}herdr[[:space:]]+plugin[[:space:]]+(link|unlink|install|uninstall|enable|disable|update)" 'herdr plugin link /x'
forbid "herdr plugin change" "${B}herdr[[:space:]]+plugin[[:space:]]+(link|unlink|install|uninstall|enable|disable|update)" 'herdr plugin unlink dev.phase'
forbid "mise change"       "${B}mise[[:space:]]+(install|use|trust|upgrade|uninstall|prune|set|unset|self-update)" 'mise install'
forbid "mise change"       "${B}mise[[:space:]]+(install|use|trust|upgrade|uninstall|prune|set|unset|self-update)" 'mise use node@22'
forbid "mise change"       "${B}mise[[:space:]]+(install|use|trust|upgrade|uninstall|prune|set|unset|self-update)" 'mise trust'
forbid "daemon change"     "${B}(codex-)?daemon[[:space:]]+(update|start|stop|restart|install|uninstall)" '"$real" app-server daemon update --from-cli'
forbid "daemon change"     "${B}(codex-)?daemon[[:space:]]+(update|start|stop|restart|install|uninstall)" 'codex-daemon update --yes'
forbid "daemon change"     "${B}(codex-)?daemon[[:space:]]+(update|start|stop|restart|install|uninstall)" 'tagteam daemon install'
forbid "daemon change"     "${B}(codex-)?daemon[[:space:]]+(update|start|stop|restart|install|uninstall)" 'tagteam daemon uninstall'
forbid "launchctl change"  "${B}launchctl[[:space:]]+(setenv|unsetenv|config)" 'launchctl setenv X y'
forbid "launchctl change"  "${B}launchctl[[:space:]]+(setenv|unsetenv|config)" 'launchctl config user path /x'
forbid "sed -i"            "${B}sed[[:space:]]+(-[A-Za-z-]+[[:space:]]+)*(-[A-Za-z]*i|--in-place)" "sed -i '' s/a/b/ x"
forbid "sed -i"            "${B}sed[[:space:]]+(-[A-Za-z-]+[[:space:]]+)*(-[A-Za-z]*i|--in-place)" 'sed -n -i.bak p x'
forbid "curl output file"  "${B}curl[[:space:]]+([^|;&]*[[:space:]])?(-[A-Za-z]*[oO]|--output|--remote-name)([[:space:]]|\$)" 'curl -fsSL -o /tmp/x https://x'
forbid "curl output file"  "${B}curl[[:space:]]+([^|;&]*[[:space:]])?(-[A-Za-z]*[oO]|--output|--remote-name)([[:space:]]|\$)" 'curl --output /tmp/x https://x'
forbid "xattr change"      "${B}xattr[[:space:]]+([^|;&]*[[:space:]])?-[A-Za-z]*[wdc]" 'xattr -w a b f'
forbid "tccutil"           "${B}tccutil" 'tccutil reset All'
forbid "security change"   "${B}security[[:space:]]+(add-|delete-|import|set-|create-|remove-|unlock-keychain)" 'security add-generic-password -a x'
forbid "security change"   "${B}security[[:space:]]+(add-|delete-|import|set-|create-|remove-|unlock-keychain)" 'security delete-generic-password -a x'
forbid "brew change"       "${B}brew[[:space:]]+(install|upgrade|update|uninstall|reinstall|cleanup|tap|untap|link|unlink|services|bundle[[:space:]]+(install|cleanup|dump))" 'brew bundle install'

# Rows whose ssh must read the user's config, which names the peer Macs: they still need the other two.
SSH_CONFIG_ROWS=" peer-host-key "
# lint <list>: one "line: problem" per finding on stdout; status 1 when there is one.
lint(){
  local list=$1 n=0 bad=0 line tabs id mach by step verify stripped i segs seg
  local seen=" " seen_you=0
  p(){ echo "$n: $1"; bad=1; }
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [ -z "$(printf '%s' "$line" | tr -d '[:space:]')" ] && continue
    case "$line" in \#*) continue ;; esac
    tabs=$(printf '%s' "$line" | tr -cd '\t' | wc -c | tr -d ' ')
    if [ "$tabs" -ne 4 ]; then p "expected 5 tab-separated fields, found $((tabs + 1))"; continue; fi
    id=$(printf '%s\n' "$line" | cut -f1)
    mach=$(printf '%s\n' "$line" | cut -f2)
    by=$(printf '%s\n' "$line" | cut -f3)
    step=$(printf '%s\n' "$line" | cut -f4)
    verify=$(printf '%s\n' "$line" | cut -f5 | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    printf '%s' "$id" | grep -Eq '^[a-z0-9-]+$' || p "id must match [a-z0-9-]+"
    case "$seen" in *" $id "*) p "duplicate id $id" ;; esac
    seen="$seen$id "
    case "$mach" in all|research_host) ;; *) case " $KNOWN " in *" $mach "*) ;; *) p "machines must be all, research_host or a known machine" ;; esac ;; esac
    case "$by" in script|you) ;; *) p "by must be script or you" ;; esac
    [ -z "$(printf '%s' "$step" | tr -d '[:space:]')" ] && p "empty step"
    [ -z "$verify" ] && p "empty verify"
    [ "$by" = script ] && [ "$verify" = - ] && p "a script row needs a verify command"
    if [ "$by" = you ]; then seen_you=1; fi
    if [ "$by" = script ] && [ "$seen_you" -eq 1 ]; then p "a script row after a you row: script rows come first"; fi
    [ -z "$verify" ] || [ "$verify" = - ] && continue
    /bin/zsh -f -n -c "$verify" >/dev/null 2>&1 || p "verify does not parse (zsh -n)"
    i=0
    while [ "$i" -lt "${#F_NAME[@]}" ]; do
      [[ $verify =~ ${F_RE[$i]} ]] && p "verify contains ${F_NAME[$i]}"
      i=$((i + 1))
    done
    # Every sqlite3 opens its database read-only: a bare one can create or journal a file.
    if [ "$(printf '%s' "$verify" | grep -Eo "${B}sqlite3" | wc -l | tr -d ' ')" -ne \
         "$(printf '%s' "$verify" | grep -Eo "${B}sqlite3[[:space:]]+(-[A-Za-z]+[[:space:]]+)*-readonly[[:space:]]" | wc -l | tr -d ' ')" ]; then
      p "verify runs sqlite3 without -readonly"
    fi
    # A redirect to anything but /dev/null; 2>&1 style duplications are allowed.
    stripped=$(printf '%s' "$verify" | sed -E -e 's/[0-9&]*>[[:space:]]*\/dev\/null([^[:alnum:]_\/.-]|$)/\1/g' -e 's/[0-9]*>&[0-9-]([^[:alnum:]_\/.-]|$)/\1/g')
    case "$stripped" in *">"*) p "verify redirects to a file (> or >>)" ;; esac
    # Each ssh command (the text from it to the next | ; & or )) reads no config, records no host key and
    # learns none: -F /dev/null, StrictHostKeyChecking=yes and UpdateHostKeys=no (ssh-add, ssh-keygen and
    # paths are not ssh).
    segs=$(printf '%s' "$verify" | grep -Eo '(^|[^[:alnum:]_./-]|/usr/bin/)ssh([[:space:]][^|;&)]*|$)')
    while IFS= read -r seg; do
      [ -n "$seg" ] || continue
      case "$SSH_CONFIG_ROWS" in
        *" $id "*) ;;
        *) printf '%s' "$seg" | grep -Eq -- '-F[[:space:]]+/dev/null([[:space:]]|$)' || p "verify runs ssh without -F /dev/null" ;;
      esac
      printf '%s' "$seg" | grep -Eq 'StrictHostKeyChecking=yes([[:space:]]|$)' || p "verify runs ssh without StrictHostKeyChecking=yes"
      printf '%s' "$seg" | grep -Eq 'UpdateHostKeys=no([[:space:]]|$)' || p "verify runs ssh without UpdateHostKeys=no"
    done <<< "$segs"
  done < "$list"
  return "$bad"
}

# row id machines by step verify: one tab-separated line.
row(){ printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5"; }
fx="$T/fixture.tsv"
# lint_of <what the fixture is>: lints $fx into OUT/RC.
lint_of(){ OUT=$(lint "$fx"); RC=$?; }
says(){ case "$OUT" in *"$1"*) _pass "$2" ;; *) _fail "$2 (got: ${OUT:-nothing})" ;; esac; }
# mc <list>: machine-check.sh against the real machines.toml with this list, into OUT/RC.
mc(){ cp "$1" "$T/src/.scripts/machine-checklist.tsv"; OUT=$("$T/src/.scripts/machine-check.sh" --machine "$FIRST_KNOWN" </dev/null 2>&1); RC=$?; }
GOOD=$(row ok-row all script "Step" true)

echo "== the real checklist"
lint_of_real(){ OUT=$(lint "$LISTFILE"); RC=$?; }
lint_of_real
rc_is 0 "the real checklist passes the lint"
[ -z "$OUT" ] && _pass "the lint reports nothing for it" || _fail "the lint reports nothing for it (got: $OUT)"
[ "$(grep -vc '^#' "$LISTFILE")" -ge 40 ] && _pass "it holds its rows (not an emptied list)" || _fail "it holds its rows (not an emptied list)"
[ -x "$LISTFILE" ] && _fail "the checklist is data: not executable" || _pass "the checklist is data: not executable"
# Task 1's checker accepts it: every verify swapped for `true` (the `-` rows kept), on each known machine.
awk -F'\t' 'BEGIN { OFS = "\t" } /^#/ { print; next } NF == 5 { if ($5 !~ /^[[:space:]]*-[[:space:]]*$/) $5 = "true" } { print }' "$LISTFILE" > "$T/real-true.tsv"
for m in $KNOWN; do
  cp "$T/real-true.tsv" "$T/src/.scripts/machine-checklist.tsv"
  OUT=$("$T/src/.scripts/machine-check.sh" --machine "$m" </dev/null 2>&1); RC=$?
  rc_is 0 "machine-check.sh accepts the real list's structure on $m"
done

echo "== a clean list"
{ echo '# a comment'; echo; row ok-row all script "Step" true; row you-row "$FIRST_KNOWN" you "Do it" ' - '; row r-row research_host you "Do it" 'true >/dev/null 2>&1'; row q-row all you "Do it" 'true 2>&1 | cat >/dev/null'; } > "$fx"
lint_of; rc_is 0 "comments, blank lines, a padded '-', >/dev/null and 2>&1 pass"
mc "$fx"; rc_is 0 "and machine-check.sh accepts the same list"

echo "== structure, and agreement with machine-check.sh"
# structural <description> <expected lint text> <expected machine-check text> <the bad line>
structural(){
  { printf '%s\n' "$GOOD"; printf '%s\n' "$4"; } > "$fx"
  lint_of
  rc_is 1 "$1: the lint fails"
  says "$2" "$1: the lint names it"
  mc "$fx"
  rc_is 2 "$1: machine-check.sh exits 2 as well"
  case "$OUT" in *"$3"*) _pass "$1: with the same complaint" ;; *) _fail "$1: with the same complaint (got: $OUT)" ;; esac
}
structural "four fields" "expected 5 tab-separated fields, found 4" "expected 5 tab-separated fields" "$(printf 'x1\tall\tscript\tStep')"
structural "six fields" "expected 5 tab-separated fields, found 6" "expected 5 tab-separated fields" "$(printf 'x1\tall\tscript\tStep\ttrue\textra')"
structural "an id with a capital" "id must match [a-z0-9-]+" "id must match [a-z0-9-]+" "$(row Bad_Id all script Step true)"
structural "an empty id" "id must match [a-z0-9-]+" "id must match [a-z0-9-]+" "$(row '' all script Step true)"
structural "a duplicate id" "duplicate id ok-row" "duplicate id ok-row" "$(row ok-row all script Step true)"
structural "machines not known" "machines must be all, research_host or a known machine" "machines must be all, research_host or a known machine" "$(row x1 gamma script Step true)"
structural "by not script or you" "by must be script or you" "by must be script or you" "$(row x1 all robot Step true)"
structural "an empty step" "empty step" "empty step" "$(row x1 all script '' true)"
structural "a whitespace-only step" "empty step" "empty step" "$(row x1 all script '   ' true)"
structural "an empty verify" "empty verify" "empty verify" "$(row x1 all you Step '')"
structural "'-' on a script row" "a script row needs a verify command" "a script row needs a verify command" "$(row x1 all script Step -)"
structural "'-' with whitespace on a script row" "a script row needs a verify command" "a script row needs a verify command" "$(row x1 all script Step ' - ')"
# Only the lint has these (machine-check.sh does not enforce them).
{ row y1 all you "Manual" -; row s1 all script "Late script" true; } > "$fx"
lint_of; rc_is 1 "a script row after a you row: the lint fails"
says "2: a script row after a you row: script rows come first" "a script row after a you row: the lint names it and its line"
{ row y1 all you "Manual" -; row y2 all you "Manual too" true; } > "$fx"
lint_of; rc_is 0 "you rows after you rows are fine"
{ printf '%s\n' "$GOOD"; row p1 all script "Does not parse" 'if [ -f x ]; then'; } > "$fx"
lint_of; rc_is 1 "a verify that does not parse: the lint fails"
says "2: verify does not parse (zsh -n)" "a verify that does not parse: the lint names it and its line"
{ printf '%s\n' "$GOOD"; row p1 all script "Parses" 'if [ -f x ]; then true; fi'; } > "$fx"
lint_of; rc_is 0 "a verify that parses passes"

echo "== read-only: forbidden fragments"
i=0
while [ "$i" -lt "${#F_NAME[@]}" ]; do
  { printf '%s\n' "$GOOD"; row f1 all script "Writes" "${F_EX[$i]}"; } > "$fx"
  lint_of
  rc_is 1 "'${F_EX[$i]}': the lint fails"
  says "2: verify contains ${F_NAME[$i]}" "'${F_EX[$i]}': the lint names ${F_NAME[$i]} and its line"
  i=$((i + 1))
done
# Words that merely contain a forbidden one are not that command.
for v in 'perform=1; [ "$perform" = 1 ]' 'print -r -- "keep"' 'cmp -s a b' 'echo perform it; echo desktop stop' 'stop=1; true' 'brew bundle check --no-upgrade --file x' 'launchctl print gui/501/x' 'defaults read com.x y' 'xmllint --xpath "string(//a)" x' 'netbird status' 'herdr plugin list' 'mise ls --missing' '"$real" app-server daemon version' 'tagteam daemon status' 'sqlite3 -readonly x.db "select 1"' 'sqlite3 -batch -readonly x.db "select 1"; sqlite3 -readonly y.db "select 2"' 'xattr -p a f' 'curl -sS --proto "=https" -w x https://x' 'sed -n "s/a/b/p" x' 'security find-generic-password -a x' 'launchctl print system/x'; do
  { printf '%s\n' "$GOOD"; row w1 all script "Fine" "$v"; } > "$fx"
  lint_of; rc_is 0 "'$v' is not flagged"
done

echo "== read-only: sqlite3 opens read-only"
for v in 'sqlite3 x.db "select 1"' 'sqlite3 -readonly x.db "select 1"; sqlite3 y.db "select 2"' 'sqlite3 -batch x.db "select 1"' 'x=$(sqlite3 -readonlyx.db 1)'; do
  { printf '%s\n' "$GOOD"; row q1 all script "Queries" "$v"; } > "$fx"
  lint_of
  rc_is 1 "'$v': the lint fails"
  says "2: verify runs sqlite3 without -readonly" "'$v': the lint names it"
done

echo "== read-only: redirects"
for v in 'true > out' 'true >out' 'true >> out' 'true 2> err' 'true &> out' 'true 1>out' 'true > /dev/nullx' 'true >/dev/null >out' 'true >&2x' 'true 2>&1x' 'true >&2file'; do
  { printf '%s\n' "$GOOD"; row r1 all script "Redirects" "$v"; } > "$fx"
  lint_of
  rc_is 1 "'$v': the lint fails"
  says "2: verify redirects to a file" "'$v': the lint names it"
done
for v in 'true >/dev/null' 'true > /dev/null' 'true 2>/dev/null' 'true &>/dev/null' 'true >/dev/null 2>&1' 'true 2>&1' 'true >&2'; do
  { printf '%s\n' "$GOOD"; row r1 all script "Redirects" "$v"; } > "$fx"
  lint_of; rc_is 0 "'$v' is allowed"
done

echo "== read-only: a path naming sudoers is no sudo"
{ printf '%s\n' "$GOOD"; row s1 all script "Sudoers" '[ -f /private/etc/sudoers.d/x ]'; } > "$fx"
lint_of; rc_is 0 "a verify that tests a file in /private/etc/sudoers.d is allowed"

echo "== read-only: ssh reads no config and learns no host key"
SSH_OK='ssh -F /dev/null -o StrictHostKeyChecking=yes -o UpdateHostKeys=no -T git@x'
{ printf '%s\n' "$GOOD"; row s1 all script "Asks" "$SSH_OK"; } > "$fx"
lint_of; rc_is 0 "an ssh with all three is allowed"
while IFS='|' read -r what v need; do
  { printf '%s\n' "$GOOD"; row s1 all script "Asks" "$v"; } > "$fx"
  lint_of
  rc_is 1 "$what: the lint fails"
  says "2: verify runs ssh without $need" "$what: the lint names it"
done <<'EOF'
no -F /dev/null|ssh -o StrictHostKeyChecking=yes -o UpdateHostKeys=no -T git@x|-F /dev/null
-F with another file|ssh -F /dev/nullx -o StrictHostKeyChecking=yes -o UpdateHostKeys=no -T git@x|-F /dev/null
no StrictHostKeyChecking=yes|ssh -F /dev/null -o UpdateHostKeys=no -T git@x|StrictHostKeyChecking=yes
StrictHostKeyChecking=accept-new|ssh -F /dev/null -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=no -T git@x|StrictHostKeyChecking=yes
no UpdateHostKeys=no|ssh -F /dev/null -o StrictHostKeyChecking=yes -T git@x|UpdateHostKeys=no
a bare ssh behind timeout|/usr/bin/timeout 20 ssh -T git@x|-F /dev/null
/usr/bin/ssh after another command|true; /usr/bin/ssh -T git@x|UpdateHostKeys=no
a second ssh after a compliant one|ssh -F /dev/null -o StrictHostKeyChecking=yes -o UpdateHostKeys=no -T a && ssh b|-F /dev/null
-F /dev/null in another command|grep -F /dev/null f; ssh -o StrictHostKeyChecking=yes -o UpdateHostKeys=no h|-F /dev/null
EOF
{ printf '%s\n' "$GOOD"; row peer-host-key all you "Asks" 'ssh -o StrictHostKeyChecking=yes -o UpdateHostKeys=no m true'; } > "$fx"
lint_of; rc_is 0 "a row listed as reading the user's ssh config needs no -F /dev/null"
{ printf '%s\n' "$GOOD"; row peer-host-key all you "Asks" 'ssh -o UpdateHostKeys=no m true'; } > "$fx"
lint_of; rc_is 1 "and still needs StrictHostKeyChecking=yes"
says "2: verify runs ssh without StrictHostKeyChecking=yes" "and the lint names it"
for v in 'ssh-add -l' 'ssh-keygen -F x -f ~/.ssh/known_hosts' 'ls /etc/ssh ~/.ssh/config' 'SSH_AUTH_SOCK=$HOME/.local/state/ssh-agent/agent.sock ssh-add -l' 'sshd -G'; do
  { printf '%s\n' "$GOOD"; row s2 all script "Not ssh" "$v"; } > "$fx"
  lint_of; rc_is 0 "'$v' is not an ssh command"
done

# ---- Sections 2 to 5: provisioning coverage. Each check is a function of a source root, run against
# the real repository and against a throwaway tree with one negative fixture.
IDS=$(grep -v '^#' "$LISTFILE" | cut -f1 | grep -v '^[[:space:]]*$')
# <spec file name>:<id> pairs: a retired row a spec's **Provisioning:** line may still name, one per line
RETIRED_IDS=2026-11-22-complete-provisioning-design.md:herdr-plugins

echo "== 2: new specs declare their provisioning"
# check_specs <root>: one "<spec>: problem" per finding; status 1 when there is one. A spec dated
# 2026-11-22 or later with an after-merge style heading needs a **Provisioning:** line: `none — <reason>`
# or only backticked ids that are in the checklist (the line runs to the next blank line or the next
# **Header:** line).
check_specs(){
  local root=$1 bad=0 f name block rest ids id
  for f in "$root"/docs/superpowers/specs/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*.md; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    [[ "${name:0:10}" < "2026-11-22" ]] && continue
    grep -Eiq '^#{2,4}[[:space:]].*(michael.{1,3}s steps|after[- ](the )?merg|post-merge|after .{0,25}apply|rollout|migration|activation|acceptance)' "$f" || continue
    block=$(awk 'f && /^[[:space:]]*$/ { exit } /^\*\*Provisioning:\*\*/ { f = 1; sub(/^\*\*Provisioning:\*\*[[:space:]]*/, "") } f && /^\*\*[A-Z][^*]*:\*\*/ { exit } f { printf "%s ", $0 }' "$f")
    if [ -z "$(printf '%s' "$block" | tr -d '[:space:]')" ]; then echo "$name: no **Provisioning:** line"; bad=1; continue; fi
    case "$block" in
      "none — "*)
        [ -n "$(printf '%s' "${block#none — }" | tr -d '[:space:]')" ] || { echo "$name: none needs a reason"; bad=1; } ;;
      *)
        ids=$(printf '%s' "$block" | grep -Eo '`[^`]*`' | tr -d '`')
        rest=$(printf '%s' "$block" | sed -E 's/`[^`]*`//g')
        if [ -z "$ids" ] || [ -n "$(printf '%s' "$rest" | tr -d '[:space:],')" ]; then
          echo "$name: **Provisioning:** is none — <reason> or backticked ids"; bad=1; continue
        fi
        for id in $ids; do
          case $'\n'"$IDS"$'\n' in *$'\n'"$id"$'\n'*) continue ;; esac
          case $'\n'"$RETIRED_IDS"$'\n' in *$'\n'"$name:$id"$'\n'*) ;; *) echo "$name: $id is not in the checklist"; bad=1 ;; esac
        done ;;
    esac
  done
  return "$bad"
}
OUT=$(check_specs "$SRC"); RC=$?
rc_is 0 "the real specs declare their provisioning"
[ -z "$OUT" ] && _pass "the check reports nothing for them" || _fail "the check reports nothing for them (got: $OUT)"
[ -n "$(find "$SRC/docs/superpowers/specs" -name '2026-11-22-*.md' 2>/dev/null)" ] && _pass "a spec from the cutoff day is among them" || _fail "a spec from the cutoff day is among them"
FIRST_ID=${IDS%%$'\n'*}
spec_fx(){ # spec_fx <file name> <body>: a one-spec tree at $T/specs
  rm -rf "$T/specs"; mkdir -p "$T/specs/docs/superpowers/specs"; printf '%s\n' "$2" > "$T/specs/docs/superpowers/specs/$1"
}
spec_case(){ # spec_case <description> <name> <body> <expected rc> <expected text>
  spec_fx "$2" "$3"; OUT=$(check_specs "$T/specs"); RC=$?
  rc_is "$4" "$1"
  [ -z "$5" ] || says "$5" "$1: and names it"
}
H=$'# T\n\n## Michael\'s steps after merge\n\nDo it.'
spec_case "a new spec with steps and no line fails" 2026-11-22-x-design.md "$H" 1 "no **Provisioning:** line"
spec_case "a bare none fails" 2026-11-22-x-design.md $'# T\n**Provisioning:** none —\n\n## Rollout\nx' 1 "none needs a reason"
spec_case "none with a hyphen fails" 2026-11-22-x-design.md $'# T\n**Provisioning:** none - nothing\n\n## Rollout\nx' 1 "none — <reason> or backticked ids"
spec_case "an unknown id fails" 2026-11-22-x-design.md $'# T\n**Provisioning:** `no-such-row-xyz`\n\n## Rollout\nx' 1 "no-such-row-xyz is not in the checklist"
spec_case "ids with prose around them fail" 2026-11-22-x-design.md "$(printf '# T\n**Provisioning:** `%s` and more\n\n## Rollout\nx' "$FIRST_ID")" 1 "none — <reason> or backticked ids"
spec_case "a heading of the activation kind needs it too" 2026-12-01-x-design.md $'# T\n\n### Activation\nx' 1 "no **Provisioning:** line"
for h in "After the merge" "After Michael's apply" "After merging" "Post-merge steps"; do
  spec_case "a heading '$h' needs it too" 2026-12-01-x-design.md "$(printf '# T\n\n## %s\nx' "$h")" 1 "no **Provisioning:** line"
done
spec_case "a retired id passes" 2026-11-22-complete-provisioning-design.md $'# T\n**Provisioning:** `herdr-plugins`\n\n## Rollout\nx' 0 ""
spec_case "a retired id in another spec fails" 2026-11-22-x-design.md $'# T\n**Provisioning:** `herdr-plugins`\n\n## Rollout\nx' 1 "herdr-plugins is not in the checklist"
spec_case "the exception's own key is not an id" 2026-11-22-x-design.md $'# T\n**Provisioning:** `2026-11-22-complete-provisioning-design.md:herdr-plugins`\n\n## Rollout\nx' 1 "2026-11-22-complete-provisioning-design.md:herdr-plugins is not in the checklist"
spec_case "a known id passes" 2026-11-22-x-design.md "$(printf '# T\n**Provisioning:** `%s`\n\n## Rollout\nx' "$FIRST_ID")" 0 ""
spec_case "a line that continues on the next line passes" 2026-11-22-x-design.md "$(printf '# T\n**Provisioning:** `%s`,\n`%s`\n\n## Rollout\nx' "$FIRST_ID" "$FIRST_ID")" 0 ""
spec_case "none with a reason passes" 2026-11-22-x-design.md $'# T\n**Provisioning:** none — no machine setup\n\n## Rollout\nx' 0 ""
spec_case "a valid id list directly followed by another header passes" 2026-11-22-x-design.md "$(printf '# T\n**Provisioning:** `%s`\n**Status:** In progress\n\n## Rollout\nx' "$FIRST_ID")" 0 ""
spec_case "none with a reason directly followed by another header passes" 2026-11-22-x-design.md $'# T\n**Provisioning:** none — no machine setup\n**Status:** In progress\n\n## Rollout\nx' 0 ""
spec_case "a bare none directly followed by a header still fails" 2026-11-22-x-design.md $'# T\n**Provisioning:** none —\n**Status:** In progress\n\n## Rollout\nx' 1 "none needs a reason"
spec_case "a spec without such a heading needs no line" 2026-11-22-x-design.md $'# T\n\n## Design\nx' 0 ""
spec_case "an older spec is exempt" 2026-11-21-x-design.md "$H" 0 ""

echo "== 3: every setup script is reachable"
ADHOC=(forge-protection.sh skill-updates.sh measure-interventions.py preflight-ssh-agent.sh)
ADHOC_WHY=("read-only forge audit, run by Michael" "weekly skill-update workflow" "workflow metrics, run by Michael" "preflight of the ssh agent, run by Michael")
# check_scripts <root>: each executable file directly in .scripts/ other than provision.sh is named
# on a non-comment line of provision.sh or configure.sh, or is in the ad-hoc table.
check_scripts(){
  local root=$1 bad=0 f name a hit
  local text; text=$(grep -hv '^[[:space:]]*#' "$root/.scripts/provision.sh" "$root/.scripts/configure.sh" 2>/dev/null)
  for f in "$root"/.scripts/*; do
    [ -f "$f" ] && [ -x "$f" ] || continue
    name=$(basename "$f")
    [ "$name" = provision.sh ] && continue
    hit=0
    for a in "${ADHOC[@]}"; do [ "$a" = "$name" ] && hit=1; done
    # The whole name: not part of a longer one (agents.sh inside reconcile-agents.sh).
    printf '%s\n' "$text" | grep -Eq -- "(^|[^[:alnum:]_.-])${name//./\\.}([^[:alnum:]_.-]|\$)" && hit=1
    [ "$hit" -eq 1 ] || { echo "$name is called by neither provision.sh nor configure.sh, and is not ad hoc"; bad=1; }
  done
  for a in "${ADHOC[@]}"; do [ -x "$root/.scripts/$a" ] || { echo "ad-hoc entry $a is not an executable in .scripts/"; bad=1; }; done
  return "$bad"
}
OUT=$(check_scripts "$SRC"); RC=$?
rc_is 0 "every executable in .scripts/ is reachable or ad hoc"
[ -z "$OUT" ] && _pass "the check reports nothing for the real directory" || _fail "the check reports nothing for the real directory (got: $OUT)"
[ "${#ADHOC[@]}" -eq "${#ADHOC_WHY[@]}" ] && _pass "each ad-hoc script has its reason" || _fail "each ad-hoc script has its reason"
scripts_fx(){ # a copy of the real .scripts/ top level: the two entry points, the called ones, the ad-hoc ones
  rm -rf "$T/sc"; mkdir -p "$T/sc/.scripts"
  for f in "$SRC"/.scripts/*; do [ -f "$f" ] && cp -p "$f" "$T/sc/.scripts/"; done
}
scripts_fx; OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 0 "a copy of the directory passes"
printf '#!/bin/sh\n' > "$T/sc/.scripts/stray-helper.sh"; chmod 755 "$T/sc/.scripts/stray-helper.sh"
OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 1 "an executable nothing calls fails"
says "stray-helper.sh is called by neither" "an executable nothing calls: the check names it"
chmod 644 "$T/sc/.scripts/stray-helper.sh"; OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 0 "a data file (not executable) is not a script"
rm -f "$T/sc/.scripts/stray-helper.sh"
sed -i.bak 's/load-launchagents\.sh/loader-gone/g' "$T/sc/.scripts/configure.sh"; OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 1 "a script configure.sh no longer names fails"
says "load-launchagents.sh is called by neither" "a script no longer named: the check names it"
scripts_fx; { printf '# machine-check.sh\n'; sed 's/machine-check\.sh/gone-check/g' "$SRC/.scripts/provision.sh"; } > "$T/sc/.scripts/provision.sh"
sed -i.bak 's/machine-check\.sh/gone-check/g' "$T/sc/.scripts/configure.sh"
OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 1 "a name that only a comment mentions fails"
says "machine-check.sh is called by neither" "a name only in a comment: the check names it"
scripts_fx; printf '#!/bin/sh\n' > "$T/sc/.scripts/agents.sh"; chmod 755 "$T/sc/.scripts/agents.sh"; OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 1 "an executable whose name is only part of a called one fails"
says "agents.sh is called by neither" "a name inside reconcile-agents.sh: the check names it"
for n in check.sh settings.sh launchagents.sh; do
  printf '#!/bin/sh\n' > "$T/sc/.scripts/$n"; chmod 755 "$T/sc/.scripts/$n"; OUT=$(check_scripts "$T/sc"); RC=$?
  rc_is 1 "$n inside a longer called name fails"; says "$n is called by neither" "$n: the check names it"
done
scripts_fx; rm -f "$T/sc/.scripts/skill-updates.sh"; OUT=$(check_scripts "$T/sc"); RC=$?
rc_is 1 "an ad-hoc entry whose script is gone fails"
says "ad-hoc entry skill-updates.sh" "an ad-hoc entry gone: the check names it"

echo "== 4: every LaunchAgent label is the loader's"
# check_labels <root>: each Library/LaunchAgents/*.plist* has a Label that starts be.netronix. and
# equals the file name without .tmpl and .plist (the loader takes the label from the file name).
check_labels(){
  local root=$1 bad=0 f name want label n=0
  for f in "$root"/Library/LaunchAgents/*.plist*; do
    [ -f "$f" ] || continue
    n=$((n + 1)); name=$(basename "$f"); want=${name%.tmpl}; want=${want%.plist}
    label=$(tr '\n' ' ' < "$f" | sed -n 's/.*<key>Label<\/key>[[:space:]]*<string>\([^<]*\)<\/string>.*/\1/p')
    case "$label" in be.netronix.*) ;; *) echo "$name: Label is not be.netronix.* (got: ${label:-none})"; bad=1; continue ;; esac
    [ "$label" = "$want" ] || { echo "$name: Label $label is not $want"; bad=1; }
  done
  [ "$n" -gt 0 ] || { echo "no LaunchAgent found"; bad=1; }
  return "$bad"
}
OUT=$(check_labels "$SRC"); RC=$?
rc_is 0 "every real LaunchAgent label is be.netronix.<file name>"
[ -z "$OUT" ] && _pass "the check reports nothing for them" || _fail "the check reports nothing for them (got: $OUT)"
plist_fx(){ # plist_fx <file name> <label>
  rm -rf "$T/la"; mkdir -p "$T/la/Library/LaunchAgents"
  printf '<plist><dict>\n    <key>Label</key>\n    <string>%s</string>\n</dict></plist>\n' "$2" > "$T/la/Library/LaunchAgents/$1"
}
plist_fx be.netronix.a.plist.tmpl be.netronix.a; OUT=$(check_labels "$T/la"); RC=$?
rc_is 0 "a .plist.tmpl whose label matches passes"
plist_fx be.netronix.a.plist be.netronix.a; OUT=$(check_labels "$T/la"); RC=$?
rc_is 0 "a plain .plist whose label matches passes"
plist_fx be.netronix.a.plist.tmpl com.example.a; OUT=$(check_labels "$T/la"); RC=$?
rc_is 1 "a label outside be.netronix. fails"
says "Label is not be.netronix.*" "a foreign label: the check names it"
plist_fx be.netronix.a.plist.tmpl be.netronix.b; OUT=$(check_labels "$T/la"); RC=$?
rc_is 1 "a label that differs from the file name fails"
says "Label be.netronix.b is not be.netronix.a" "a differing label: the check names both"
plist_fx be.netronix.a.plist.tmpl ''; OUT=$(check_labels "$T/la"); RC=$?
rc_is 1 "an empty label fails"
rm -rf "$T/la"; mkdir -p "$T/la/Library/LaunchAgents"; printf '<plist><dict></dict></plist>\n' > "$T/la/Library/LaunchAgents/be.netronix.a.plist"
OUT=$(check_labels "$T/la"); RC=$?
rc_is 1 "a plist with no label fails"
rm -rf "$T/la"; mkdir -p "$T/la/Library/LaunchAgents"; OUT=$(check_labels "$T/la"); RC=$?
rc_is 1 "an empty directory fails (not a vacuous pass)"

echo "== 5: plugins.conf declares the marketplace of its official plugins"
# A fresh Claude Code lists no marketplace, not even claude-plugins-official, until one is added, so
# a plugin from it installs at provisioning only when plugins.conf declares that marketplace.
# check_official <plugins.conf>: one problem line and status 1 when it declares such a plugin without it.
check_official(){
  grep -Eq '^claude_plugin[[:space:]]+[^[:space:]]+@claude-plugins-official([[:space:]]|$)' "$1" || return 0
  grep -Eq '^claude_marketplace[[:space:]]+anthropics/claude-plugins-official([[:space:]]|$)' "$1" && return 0
  echo "a claude-plugins-official plugin without claude_marketplace anthropics/claude-plugins-official"; return 1
}
OUT=$(check_official "$PLUGINS"); RC=$?
rc_is 0 "the real plugins.conf declares the official marketplace its plugins need"
printf 'claude_plugin  superpowers@claude-plugins-official\n' > "$T/plugins.conf"
OUT=$(check_official "$T/plugins.conf"); RC=$?
rc_is 1 "an official plugin without its marketplace fails"
says "without claude_marketplace anthropics/claude-plugins-official" "an undeclared official marketplace: the check names it"
printf '# claude_marketplace  anthropics/claude-plugins-official\nclaude_plugin  superpowers@claude-plugins-official\n' > "$T/plugins.conf"
OUT=$(check_official "$T/plugins.conf"); RC=$?
rc_is 1 "a commented-out marketplace line does not count"
printf 'claude_marketplace  anthropics/claude-plugins-official\nclaude_plugin  superpowers@claude-plugins-official\n' > "$T/plugins.conf"
OUT=$(check_official "$T/plugins.conf"); RC=$?
rc_is 0 "an official plugin with its marketplace passes"
printf 'claude_marketplace  basecamp/claude-plugins\nclaude_plugin  basecamp@37signals\n' > "$T/plugins.conf"
OUT=$(check_official "$T/plugins.conf"); RC=$?
rc_is 0 "no official plugin needs no official marketplace"

echo "== 6: row verifies against stubs"
# The only place a verify of the real list runs: its text read from the list by id, in a scratch HOME,
# with the stubs first on PATH, so it never reaches the machine. A verify that reads machine state
# through a command must have that command stubbed (or pointed at scratch files) by the case.
RESEARCH=$(sed -n 's/^research_host *= *"\(.*\)"/\1/p' "$TOML")
VCAPSEC=10; VOUT="$T/verify.out"; VFLAG="$T/verify.capped"; VWATCH="$T/verify-watch.pl"
cat > "$VWATCH" <<'PERL'
my ($flag, $cap, @cmd) = @ARGV;
my $pid = fork();
if (!$pid) { setpgrp(0, 0); exec @cmd; exit 127; }
setpgrp($pid, $pid);
$SIG{ALRM} = sub { kill 'KILL', -$pid; open my $f, '>', $flag; close $f; waitpid($pid, 0); exit 137; };
alarm $cap;
waitpid($pid, 0);
my $st = $?;
kill 'KILL', -$pid;
exit($st & 127 ? 128 + ($st & 127) : $st >> 8);
PERL
# row_verify <id>: the verify of that row of the real list
row_verify(){ awk -F'\t' -v id="$1" '$1 == id { print $5 }' "$LISTFILE"; }
# run_verify <verify text> <home> <stubs folder> [cap seconds]: the verify as machine-check.sh runs it
# (env -i with its variables, PATH with the stubs first, /bin/zsh -f -c, stdin /dev/null, working
# directory the scratch home), under a cap of its own, default $VCAPSEC. Sets VRC (the verify's exit
# status; 137 when the cap killed it), VCAP (1 when the cap expired, else 0) and the output in $VOUT.
run_verify(){
  local h=$2 stubs=$3 cap=${4:-$VCAPSEC} u; u=$(id -un)
  rm -f "$VFLAG"
  ( cd "$h" && exec env -i MACHINE="$FIRST_KNOWN" DOTFILES="$SRC" KNOWN_HOSTNAMES="$KNOWN" RESEARCH_HOST="$RESEARCH" \
      USER="$u" LOGNAME="$u" HOME="$h" XDG_CONFIG_HOME="$h/.config" XDG_DATA_HOME="$h/.local/share" \
      XDG_CACHE_HOME="$h/.cache" XDG_STATE_HOME="$h/.local/state" \
      PATH="$stubs:$h/.local/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
      /usr/bin/perl "$VWATCH" "$VFLAG" "$cap" /bin/zsh -f -c "$1" ) </dev/null >"$VOUT" 2>&1
  VRC=$?
  if [ -e "$VFLAG" ]; then VCAP=1; else VCAP=0; fi
}
# verdict <description> <pass|fail>: the last run_verify ended on its own, and with that verdict
verdict(){
  [ "$VCAP" -eq 0 ] && _pass "$1: ends on its own" || _fail "$1: ends on its own (the ${VCAPSEC}s cap expired)"
  if [ "$VCAP" -ne 0 ]; then _fail "$1: $2s (capped)"; return; fi
  case "$2" in
    pass) [ "$VRC" -eq 0 ] && _pass "$1: passes" || _fail "$1: passes (rc=$VRC)" ;;
    fail) [ "$VRC" -ne 0 ] && _pass "$1: fails" || _fail "$1: fails (rc=$VRC)" ;;
  esac
}
# bare <verify> <command>...: succeeds when the verify never spells one of the commands as a path
bare(){ local v=$1 c; shift; for c in "$@"; do printf '%s' "$v" | grep -Eq "/$c([^[:alnum:]_.-]|\$)" && return 1; done; return 0; }
# guard <description> <verify> <command>...: the case's proof that those commands, which its stubs stand
# in for, resolve only to the stubs (no path spelling bypasses PATH); on failure it records a FAIL and
# returns 1, and the case does not run the verify
guard(){
  local d=$1; shift
  if bare "$@"; then _pass "$d: every call of the stubbed commands is bare"; return 0; fi
  _fail "$d: every call of the stubbed commands is bare (a path spelling would bypass the stub)"; return 1
}

mkdir -p "$T/home-cap"
run_verify 'sleep 30 & sleep 30' "$T/home-cap" "$T/home-cap" 1
[ "$VCAP" -eq 1 ] && [ "$VRC" -eq 137 ] && _pass "a verify that outlasts the cap is reported as capped, not as a verdict" || _fail "a verify that outlasts the cap is reported as capped, not as a verdict (cap=$VCAP rc=$VRC)"
run_verify 'exit 3' "$T/home-cap" "$T/home-cap" 1
[ "$VCAP" -eq 0 ] && [ "$VRC" -eq 3 ] && _pass "a verify that ends on its own keeps its exit status" || _fail "a verify that ends on its own keeps its exit status (cap=$VCAP rc=$VRC)"
for v in 'ssh -T x' 'SSH_AUTH_SOCK=$HOME/.local/state/ssh-agent/agent.sock /usr/bin/timeout 20 ssh -T x' 'ls $HOME/.ssh/authorized_keys; ssh-add -l'; do
  bare "$v" ssh && _pass "a bare call of ssh is accepted: $v" || _fail "a bare call of ssh is accepted: $v"
done
for v in '/usr/bin/ssh -T x' '/usr/bin/timeout 20 /usr/bin/ssh -T x' 'x=$(/opt/homebrew/bin/ssh -T x)' '"/usr/bin/ssh" -T x' 'ssh -T x; $HOME/.local/bin/ssh y'; do
  bare "$v" ssh && _fail "a path spelling of ssh is refused: $v" || _pass "a path spelling of ssh is refused: $v"
done
bare '$HOME/.local/bin/tagteam daemon status' tagteam && _fail "a path spelling of tagteam is refused" || _pass "a path spelling of tagteam is refused"
bare '/bin/launchctl print-disabled system' launchctl && _fail "a path spelling of launchctl is refused" || _pass "a path spelling of launchctl is refused"
OUT=$(guard "a mutated verify" "$(row_verify github-ssh | sed 's# ssh -F# /usr/bin/ssh -F#')" ssh); RC=$?
rc_is 1 "a verify with /usr/bin/ssh in place of ssh is refused before it runs"
says "FAIL: a mutated verify: every call of the stubbed commands is bare" "and the refusal is recorded as a failure"

# gh-signoff-extension: the verify compares the commit the extension's folder is at. The stub git
# answers only the exact four words the row passes, for that folder: the content of $HOME/head when the
# folder is there, a diagnostic on stderr and 128 for a missing folder or any other arguments.
# The commit is read from provision.sh, so the row is held to the one that step installs.
GSO_COMMIT=$(sed -n 's/^ *GH_SIGNOFF_COMMIT=\([0-9a-f]\{40\}\)$/\1/p' "$SRC/.scripts/provision.sh")
[ -n "$GSO_COMMIT" ] && _pass "provision.sh names the commit of the signoff extension" || _fail "provision.sh names the commit of the signoff extension"
GSO_VERIFY=$(row_verify gh-signoff-extension)
[ -n "$GSO_VERIFY" ] && _pass "the gh-signoff-extension verify is in the real list" || _fail "the gh-signoff-extension verify is in the real list"
# Every machine, and provisioning's own step: a row narrowed to one machine would stop reporting the others.
GSO_WHO=$(awk -F'\t' '$1 == "gh-signoff-extension" { print $2 "/" $3 }' "$LISTFILE")
[ "$GSO_WHO" = all/script ] && _pass "the gh-signoff-extension row is for every machine, done by provisioning" || _fail "the gh-signoff-extension row is for every machine, done by provisioning (found: ${GSO_WHO:-none})"
mkdir -p "$T/gso-stubs"
cat > "$T/gso-stubs/git" <<'GSO'
#!/bin/sh
d="$XDG_DATA_HOME/gh/extensions/gh-signoff"
if [ $# -eq 4 ] && [ "$1" = -C ] && [ "$2" = "$d" ] && [ "$3" = rev-parse ] && [ "$4" = HEAD ] && [ -d "$d" ]; then cat "$HOME/head"; exit 0; fi
echo "fatal: cannot change to '$2': No such file or directory" >&2
exit 128
GSO
chmod 755 "$T/gso-stubs/git"
# gso_case <home name> <folder: ext|parent> <head> <description> <pass|fail>
gso_case(){
  local h="$T/home-gso-$1"
  rm -rf "$h"; mkdir -p "$h/.local/share/gh/extensions"
  [ "$2" = ext ] && mkdir -p "$h/.local/share/gh/extensions/gh-signoff"
  printf '%s\n' "$3" > "$h/head"
  guard "$4" "$GSO_VERIFY" git || return 0
  run_verify "$GSO_VERIFY" "$h" "$T/gso-stubs"; verdict "$4" "$5"
}
gso_case at ext "$GSO_COMMIT" "gh-signoff-extension at the reviewed commit" pass
gso_case other ext 0000000000000000000000000000000000000000 "gh-signoff-extension at another commit" fail
gso_case none parent "$GSO_COMMIT" "gh-signoff-extension with no extension folder" fail
[ ! -s "$VOUT" ] && _pass "and a missing folder prints nothing" || _fail "and a missing folder prints nothing ($(head -n 1 "$VOUT"))"

TAG_ID=io.github.michaelrigart.tagteam
TAG_VERIFY=$(row_verify tagteam-daemon)
[ -n "$TAG_VERIFY" ] && _pass "the tagteam-daemon verify is in the real list" || _fail "the tagteam-daemon verify is in the real list"
mkdir -p "$T/tag-stubs"
printf '#!/bin/sh\n[ "$*" = "daemon status --json" ] || exit 2\nprintf "%%s\\n" '"'"'{"service":{"installed":true,"loaded":true}}'"'"'\n' > "$T/tag-stubs/tagteam"
chmod 755 "$T/tag-stubs/tagteam"
# tag_home <name> [plist body]: a scratch home, with the tagteam plist when a body is given
# tag_case <home name> <description> <pass|fail>: the verify in that home, unless it spells tagteam as a path
tag_case(){ guard "$2" "$TAG_VERIFY" tagteam || return 0; run_verify "$TAG_VERIFY" "$T/home-$1" "$T/tag-stubs"; verdict "$2" "$3"; }
tag_home(){
  rm -rf "$T/home-$1"; mkdir -p "$T/home-$1/Library/LaunchAgents"
  [ $# -lt 2 ] || printf '%s\n' "$2" > "$T/home-$1/Library/LaunchAgents/$TAG_ID.plist"
}
PLIST_CLEAN='<plist><dict><key>Label</key><string>io.github.michaelrigart.tagteam</string></dict></plist>'
PLIST_PROXY='<plist><dict><key>Label</key><string>x</string><key>EnvironmentVariables</key><dict><key>HTTPS_PROXY</key><string>http://127.0.0.1:1</string></dict></dict></plist>'
tag_home clean "$PLIST_CLEAN"
tag_case clean "tagteam-daemon with a plist that names no proxy" pass
tag_home proxy "$PLIST_PROXY"
tag_case proxy "tagteam-daemon with a plist that names a proxy" fail
tag_home none
tag_case none "tagteam-daemon with no plist" fail
tag_home unreadable "$PLIST_CLEAN"
chmod 000 "$T/home-unreadable/Library/LaunchAgents/$TAG_ID.plist"
if [ -r "$T/home-unreadable/Library/LaunchAgents/$TAG_ID.plist" ]; then
  echo "  SKIP: chmod 000 leaves the plist readable here; the unreadable-plist case was not run"
else
  tag_case unreadable "tagteam-daemon with a plist it cannot read" fail
fi
tag_home fifo; mkfifo "$T/home-fifo/Library/LaunchAgents/$TAG_ID.plist"
tag_case fifo "tagteam-daemon with a named pipe for a plist" fail

mkdir -p "$T/ssh-stubs"
printf '#!/bin/sh\n: > "%s/ssh-started"\nexec /bin/sleep 300\n' "$T" > "$T/ssh-stubs/ssh"
chmod 755 "$T/ssh-stubs/ssh"
for id in github-ssh gitlab-ssh; do
  v=$(row_verify "$id"); w=${v/timeout 20/timeout 2}
  if [ -z "$v" ] || [ "$w" = "$v" ]; then _fail "$id: its verify has a timeout 20 to rewrite to timeout 2"; continue; fi
  _pass "$id: its verify has a timeout 20 to rewrite to timeout 2"
  guard "$id" "$w" ssh || continue
  mkdir -p "$T/home-$id"; rm -f "$T/ssh-started"
  run_verify "$w" "$T/home-$id" "$T/ssh-stubs"
  verdict "$id with an ssh that never answers" fail
  [ "$VRC" -eq 1 ] && _pass "$id with an ssh that never answers: exits 1" || _fail "$id with an ssh that never answers: exits 1 (rc=$VRC)"
  [ -e "$T/ssh-started" ] && _pass "$id: the ssh stub started" || _fail "$id: the ssh stub started"
done

mkdir -p "$T/sshd-stubs"
printf '#!/bin/sh\n: > "%s/sshd-called"\nprintf "passwordauthentication no\\nkbdinteractiveauthentication no\\npermitrootlogin no\\n"\n' "$T" > "$T/sshd-stubs/sshd"
printf '#!/bin/sh\n[ "$*" = "print-disabled system" ] || exit 2\nprintf "disabled services = {\\n\\t\\"com.openssh.sshd\\" => enabled\\n}\\n"\n' > "$T/sshd-stubs/launchctl"
chmod 755 "$T/sshd-stubs/sshd" "$T/sshd-stubs/launchctl"
SSHD_VERIFY=$(row_verify sshd-key-only)
SSHD_PATH_ORIG=/usr/sbin/sshd
# sshd_etc <name>: a scratch /etc/ssh with a stock main file, a hardened drop-in, 100-macos.conf and crypto.conf
sshd_etc(){
  local d=$T/etc-$1
  rm -rf "$d"; mkdir -p "$d/sshd_config.d"
  printf '# stock\nInclude /etc/ssh/sshd_config.d/*\nUsePAM yes\n' > "$d/sshd_config"
  printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' > "$d/sshd_config.d/000-hardening.conf"
  printf 'Include /etc/ssh/crypto.conf\n' > "$d/sshd_config.d/100-macos.conf"
  printf 'Ciphers aes256-ctr\n' > "$d/crypto.conf"
}
# sshd_run <name> <description> <pass|fail> <sshd called|sshd not called>: the verify with Remote Login on and a key stored, sshd
# rewritten to the stub and e=/etc/ssh to the scratch /etc/ssh of that name, launchctl left bare for its
# stub; a rewrite that changes nothing, or a launchctl spelled as a path, records a FAIL and the verify
# does not run
sshd_run(){
  local h=$T/home-sshd-$1 w=${SSHD_VERIFY//"$SSHD_PATH_ORIG"/"$T/sshd-stubs/sshd"} before=$SSHD_VERIFY
  if [ "$w" = "$before" ]; then _fail "$2: the sshd path in the verify is rewritten to the stub"; return 0; fi
  _pass "$2: the sshd path in the verify is rewritten to the stub"
  before=$w; w=${w/ e=\/etc\/ssh / e=$T/etc-$1 }
  if [ "$w" = "$before" ]; then _fail "$2: e=/etc/ssh is rewritten to the scratch folder"; return 0; fi
  _pass "$2: e=/etc/ssh is rewritten to the scratch folder"
  guard "$2" "$w" launchctl || return 0
  rm -rf "$h" "$T/sshd-called"; mkdir -p "$h/.ssh"; printf 'ssh-ed25519 AAAA key\n' > "$h/.ssh/authorized_keys"
  run_verify "$w" "$h" "$T/sshd-stubs"; verdict "$2" "$3"
  case "$4" in
    "sshd called") [ -e "$T/sshd-called" ] && _pass "$2: sshd was asked" || _fail "$2: sshd was asked" ;;
    "sshd not called") [ -e "$T/sshd-called" ] && _fail "$2: sshd was not asked (the file checks come first)" || _pass "$2: sshd was not asked (the file checks come first)" ;;
  esac
}
sshd_etc stock; sshd_run stock "sshd-key-only with a stock sshd_config, a hardened drop-in and 100-macos.conf" pass "sshd called"
sshd_etc symlink; mv "$T/etc-symlink/crypto.conf" "$T/etc-symlink/crypto.real"; ln -s crypto.real "$T/etc-symlink/crypto.conf"
sshd_run symlink "sshd-key-only with crypto.conf a symlink to a regular file" pass "sshd called"
sshd_etc dropin; printf 'Match User x\n  PasswordAuthentication yes\n' >> "$T/etc-dropin/sshd_config.d/000-hardening.conf"
sshd_run dropin "sshd-key-only with Match User x in the drop-in" fail "sshd not called"
sshd_etc main; printf '  match all\n' >> "$T/etc-main/sshd_config"
sshd_run main "sshd-key-only with '  match all' in the main file" fail "sshd not called"
sshd_etc equals; printf 'MATCH=User x\n' >> "$T/etc-equals/sshd_config.d/000-hardening.conf"
sshd_run equals "sshd-key-only with MATCH=User x" fail "sshd not called"
sshd_etc include; printf 'Include /tmp/x\n' >> "$T/etc-include/sshd_config"
sshd_run include "sshd-key-only with Include /tmp/x" fail "sshd not called"
sshd_etc crypto; printf 'Include /etc/ssh/sshd_config.d/*\nmatch user y\n' >> "$T/etc-crypto/crypto.conf"
sshd_run crypto "sshd-key-only with a Match in crypto.conf" fail "sshd not called"
sshd_etc case; printf 'Include /etc/ssh/Crypto.conf\n' >> "$T/etc-case/sshd_config"
sshd_run case "sshd-key-only with Include /etc/ssh/Crypto.conf" fail "sshd not called"
sshd_etc quotedmatch; printf '"Match" User x\n' >> "$T/etc-quotedmatch/sshd_config.d/000-hardening.conf"
sshd_run quotedmatch "sshd-key-only with \"Match\" User x" fail "sshd not called"
sshd_etc quotedinclude; printf '"Include" /tmp/x\n' >> "$T/etc-quotedinclude/sshd_config"
sshd_run quotedinclude "sshd-key-only with \"Include\" /tmp/x" fail "sshd not called"
sshd_etc twoargs; printf 'Include /etc/ssh/sshd_config.d/* /tmp/x\n' >> "$T/etc-twoargs/sshd_config"
sshd_run twoargs "sshd-key-only with an allowed Include path and a second argument" fail "sshd not called"
sshd_etc fifo; mkfifo "$T/etc-fifo/sshd_config.d/050-fifo.conf"
sshd_run fifo "sshd-key-only with a named pipe in sshd_config.d" fail "sshd not called"
sshd_etc unreadable; chmod 000 "$T/etc-unreadable/sshd_config.d/000-hardening.conf"
if [ -r "$T/etc-unreadable/sshd_config.d/000-hardening.conf" ]; then
  echo "  SKIP: chmod 000 leaves the drop-in readable here; the unreadable-drop-in case was not run"
else
  sshd_run unreadable "sshd-key-only with a drop-in it cannot read" fail "sshd not called"
fi

echo
echo "Passed: $pass / $((pass + fail))"
[ "$fail" -eq 0 ]
