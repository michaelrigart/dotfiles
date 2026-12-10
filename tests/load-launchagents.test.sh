#!/usr/bin/env bash
# Mocked test for .scripts/load-launchagents.sh. launchctl is a stub backed by a file of
# loaded labels, so bootstrap and bootout really change what print answers; the script
# never reaches the host's launchd. Run: ./tests/load-launchagents.test.sh
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
SUT="$SRC/.scripts/load-launchagents.sh"
HOOK="$SRC/run_onchange_after_load-launchagents.sh.tmpl"
LIST="$SRC/.scripts/machine-checklist.tsv"
for f in "$SUT" "$HOOK" "$LIST"; do [ -f "$f" ] || { echo "MISSING SUBJECT: $f"; exit 2; }; done
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi not on PATH" >&2; exit 2; }
pass=0; fail=0; OUT=""; RC=0
_pass(){ echo "  PASS: $1"; pass=$((pass+1)); }
_fail(){ echo "  FAIL: $1"; fail=$((fail+1)); }
has(){ case "$OUT" in *"$1"*) _pass "$2";; *) _fail "$2";; esac; }
hasnt(){ case "$OUT" in *"$1"*) _fail "$2";; *) _pass "$2";; esac; }
rc_is(){ [ "$RC" -eq "$1" ] && _pass "$2" || _fail "$2 (rc=$RC)"; }
called(){ grep -qF -- "$1" "$CALLS" && _pass "$2" || _fail "$2"; }
not_called(){ grep -qF -- "$1" "$CALLS" && _fail "$2" || _pass "$2"; }

T=$(mktemp -d "${TMPDIR:-/tmp}/loadla.XXXXXX") || { echo "cannot create a temp dir"; exit 2; }
trap 'rm -rf "$T"' EXIT
T=$(cd "$T" && pwd -P)
[ -n "$T" ] && [ -d "$T" ] || { echo "REFUSING: temp root did not resolve"; exit 2; }
case "$T" in "$HOME"|"$HOME"/*) echo "REFUSING: temp root is inside the real HOME"; exit 2;; esac
mkdir -p "$T/bin" "$T/home/Library/LaunchAgents"
# The loader runs from a copy inside a source tree of its own: it loads only a plist whose
# Library/LaunchAgents/<label>.plist(.tmpl) exists in the tree two levels up from itself.
LS="$T/loadersrc"; mkdir -p "$LS/.scripts" "$LS/Library/LaunchAgents"
cp "$SUT" "$LS/.scripts/load-launchagents.sh"; SUT="$LS/.scripts/load-launchagents.sh"
CALLS="$T/calls"; LOADED="$T/loaded"; : > "$CALLS"; : > "$LOADED"
LA="$T/home/Library/LaunchAgents"
REC="$T/home/.local/state/launchagents"
UID_NOW=$(id -u)

# File-backed launchctl: print exits 0 iff the label is listed, bootstrap adds it (unless
# FAIL_BOOTSTRAP names it), bootout removes it. Like launchd, bootstrap of a loaded label
# fails with 5. Race knobs: LINGER names a label that still answers print once after its
# bootout (and refuses bootstrap until then); FAIL_FIRST names one whose first bootstrap
# fails. Every call is logged. A label listed in $LOADED.disabled is disabled: print-disabled
# lists it as disabled (every other loaded label as enabled), and like launchd its bootstrap fails.
cat > "$T/bin/launchctl" <<'L'
#!/usr/bin/env bash
echo "launchctl $*" >> "$CALLS"
[ -n "${LOADED:-}" ] || { echo "launchctl stub: LOADED unset" >&2; exit 99; }
verb=$1; target=$2
case "$verb" in
  print)     label=${target##*/}
             if grep -qx "$label" "$LOADED"; then exit 0; fi
             if [ -f "$LOADED.linger" ]; then rm -f "$LOADED.linger"; exit 0; fi
             exit 1 ;;
  print-disabled)
             echo "disabled services = {"
             while read -r l; do echo "	\"$l\" => enabled"; done < "$LOADED"
             [ -f "$LOADED.disabled" ] && while read -r l; do echo "	\"$l\" => disabled"; done < "$LOADED.disabled"
             echo "}" ;;
  bootstrap) label=$(basename "$3" .plist)
             grep -qx "$label" "$LOADED" && exit 5
             [ -f "$LOADED.disabled" ] && grep -qx "$label" "$LOADED.disabled" && exit 119
             [ -f "$LOADED.linger" ] && exit 5
             [ "${FAIL_BOOTSTRAP:-}" = "$label" ] && exit 5
             if [ "${FAIL_FIRST:-}" = "$label" ] && [ ! -f "$LOADED.failed1" ]; then : > "$LOADED.failed1"; exit 5; fi
             echo "$label" >> "$LOADED" ;;
  bootout)   label=${target##*/}
             grep -vx "$label" "$LOADED" > "$LOADED.n"; mv "$LOADED.n" "$LOADED"
             [ "${LINGER:-}" = "$label" ] && echo "$label" > "$LOADED.linger" ;;
esac
exit 0
L
chmod +x "$T/bin/launchctl"

plist(){ printf '<plist>%s</plist>\n' "$2" > "$LA/$1.plist"; : > "$LS/Library/LaunchAgents/$1.plist.tmpl"; }
plist_nosrc(){ printf '<plist>%s</plist>\n' "$2" > "$LA/$1.plist"; }
load(){ OUT=$(env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" CALLS="$CALLS" LOADED="$LOADED" \
    FAIL_BOOTSTRAP="${FAIL_BOOTSTRAP:-}" FAIL_FIRST="${FAIL_FIRST:-}" LINGER="${LINGER:-}" \
    /bin/bash "$SUT" 2>&1); RC=$?; }
reset(){ : > "$CALLS"; : > "$LOADED"; rm -f "$LOADED.linger" "$LOADED.failed1" "$LOADED.disabled" "$LA"/*.plist "$LS"/Library/LaunchAgents/*
  [ -d "$REC" ] && chmod -R u+w "$REC"; rm -rf "$T/home/.local"; }

echo "A. no plists"
reset; load
rc_is 0 "no plists: exit 0"
not_called "launchctl bootstrap" "and nothing is bootstrapped"

echo "B. a job that is not loaded is bootstrapped and recorded"
reset; plist be.netronix.one v1; load
rc_is 0 "exit 0"
has "  loaded be.netronix.one" "reported loaded"
called "launchctl bootstrap gui/$UID_NOW $LA/be.netronix.one.plist" "bootstrapped into the user's gui domain"
not_called "launchctl bootout" "nothing booted out first"
cmp -s "$LA/be.netronix.one.plist" "$REC/be.netronix.one.plist" \
  && _pass "the plist is recorded" || _fail "the plist is recorded"

echo "C. loaded with an identical record: untouched"
: > "$CALLS"; load
rc_is 0 "exit 0"
has "  unchanged be.netronix.one" "reported unchanged"
not_called "launchctl bootout" "no bootout on a second run"
not_called "launchctl bootstrap" "no bootstrap on a second run"

echo "D. a changed plist reloads only that job"
plist be.netronix.two v1; load
plist be.netronix.one v2; : > "$CALLS"; load
has "  reloaded be.netronix.one" "the edited job is reloaded"
has "  unchanged be.netronix.two" "the other job is not"
called "launchctl bootout gui/$UID_NOW/be.netronix.one" "the edited job was booted out"
not_called "launchctl bootout gui/$UID_NOW/be.netronix.two" "the other job was not"
cmp -s "$LA/be.netronix.one.plist" "$REC/be.netronix.one.plist" \
  && _pass "the record follows the reload" || _fail "the record follows the reload"
: > "$CALLS"; load
not_called "launchctl bootout" "the run after a reload changes nothing"

echo "E. loaded with no record: reloaded once, then recorded"
rm -f "$REC/be.netronix.two.plist"; : > "$CALLS"; load
has "  reloaded be.netronix.two" "a missing record counts as changed"
cmp -s "$LA/be.netronix.two.plist" "$REC/be.netronix.two.plist" \
  && _pass "and is recorded" || _fail "and is recorded"

echo "F. codex-app-server is never reloaded"
reset; plist be.netronix.codex-app-server v1; load
has "  loaded be.netronix.codex-app-server" "absent: it is bootstrapped"
plist be.netronix.codex-app-server v2; : > "$CALLS"; load
has "  unchanged be.netronix.codex-app-server (never reloaded here: a reload disconnects every Codex session)" \
  "loaded and edited: left alone, with the reason"
not_called "launchctl bootout" "no bootout"
not_called "launchctl bootstrap" "no bootstrap"
rm -f "$REC/be.netronix.codex-app-server.plist"; : > "$CALLS"; load
not_called "launchctl bootout" "a missing record does not reload it either"
[ -e "$REC/be.netronix.codex-app-server.plist" ] \
  && _fail "and no record is written for a loaded one" || _pass "and no record is written for a loaded one"

echo "G. a bootstrap failure is reported, unrecorded, and fails the run at the end"
reset; plist be.netronix.bad v1; plist be.netronix.good v1
FAIL_BOOTSTRAP=be.netronix.bad load; FAIL_BOOTSTRAP=
rc_is 1 "exit 1"
has "  could not load be.netronix.bad — run: launchctl bootstrap gui/$UID_NOW $LA/be.netronix.bad.plist" "the remedy is named"
has "  loaded be.netronix.good" "the other job still loads"
[ -e "$REC/be.netronix.bad.plist" ] \
  && _fail "the failed job is not recorded" || _pass "the failed job is not recorded"

echo "H. a reload waits for the bootout to finish, and a lost bootstrap is retried once"
reset; plist be.netronix.one v1; load; plist be.netronix.one v2; : > "$CALLS"
LINGER=be.netronix.one load; LINGER=
rc_is 0 "a label that lingers after bootout: exit 0"
has "  reloaded be.netronix.one" "it is reloaded once the label is gone"
n=$(grep -c "^launchctl bootstrap" "$CALLS" || true)
[ "$n" = 1 ] && _pass "with a single bootstrap (it waited, it did not retry)" || _fail "with a single bootstrap (bootstraps=$n)"
reset; plist be.netronix.one v1; : > "$CALLS"
FAIL_FIRST=be.netronix.one load; FAIL_FIRST=
rc_is 0 "a first bootstrap that fails: exit 0 after the retry"
has "  loaded be.netronix.one" "the retry loads it"
n=$(grep -c "^launchctl bootstrap" "$CALLS" || true)
[ "$n" = 2 ] && _pass "with exactly one retry" || _fail "with exactly one retry (bootstraps=$n)"
cmp -s "$LA/be.netronix.one.plist" "$REC/be.netronix.one.plist" \
  && _pass "and records it" || _fail "and records it"

echo "I. a failed record write is reported, and the job still counts as loaded"
reset; plist be.netronix.one v1; mkdir -p "$REC"; chmod 555 "$REC"
load
rc_is 1 "exit 1"
has "  loaded be.netronix.one" "the job is loaded"
has "  could not record be.netronix.one in $REC" "the failed record is named"
grep -qx be.netronix.one "$LOADED" && _pass "and launchd has it" || _fail "and launchd has it"
chmod 755 "$REC"

echo "J. other plists are ignored"
reset; plist com.example.other v1; load
rc_is 0 "exit 0"
not_called "launchctl bootstrap" "only be.netronix.* is loaded"

echo "J2. a deployed plist the source no longer has is skipped, not bootstrapped"
reset; plist be.netronix.kept v1; plist_nosrc be.netronix.removed v1; load
rc_is 0 "exit 0"
has "  skipped be.netronix.removed: not in the source" "the orphan is reported"
not_called "launchctl bootstrap gui/$UID_NOW $LA/be.netronix.removed.plist" "and not bootstrapped"
grep -qx be.netronix.removed "$LOADED" && _fail "and not loaded" || _pass "and not loaded"
[ -e "$REC/be.netronix.removed.plist" ] && _fail "and not recorded" || _pass "and not recorded"
has "  loaded be.netronix.kept" "a plist the source has still loads"
: > "$CALLS"; echo be.netronix.removed >> "$LOADED"; load
not_called "launchctl bootout" "an orphan that is already loaded is not booted out either"
rm -f "$LS/Library/LaunchAgents/be.netronix.kept.plist.tmpl"; printf '<plist>v1</plist>\n' > "$LS/Library/LaunchAgents/be.netronix.kept.plist"; : > "$CALLS"; load
has "  unchanged be.netronix.kept" "a non-template source plist counts as in the source"

echo "J3. a job disabled with launchctl disable stays off, so a disable is how a job is kept off"
reset; plist be.netronix.off v1; plist be.netronix.on v1; echo be.netronix.off > "$LOADED.disabled"; load
rc_is 0 "exit 0"
has "  skipped be.netronix.off: disabled" "the disabled job is reported"
not_called "launchctl bootstrap gui/$UID_NOW $LA/be.netronix.off.plist" "and not bootstrapped"
has "  loaded be.netronix.on" "an enabled job still loads"
echo be.netronix.off >> "$LOADED"; plist be.netronix.off v2; : > "$CALLS"; load
rc_is 0 "a disabled job still loaded whose plist changed: exit 0"
not_called "launchctl bootout" "and it is not booted out"

echo "K. chezmoi reruns the loader when a plist, as rendered for this machine, changes"
# The run_onchange_ script carries one hash line per plist template, of the template RENDERED
# with the current data, so a data value a plist uses moves the hash with no template edited.
CP="$T/src"; mkdir -p "$CP/.scripts" "$CP/Library/LaunchAgents"
cp "$HOOK" "$CP/"; cp "$SRC"/Library/LaunchAgents/*.plist* "$CP/Library/LaunchAgents/"
printf '#!/bin/sh\necho loader-ran >> "$LOADER_MARK"\n' > "$CP/.scripts/load-launchagents.sh"
chmod +x "$CP/.scripts/load-launchagents.sh"
cfg(){ printf '[data]\n  is_arm = %s\n  name = "n"\n  email = "e@example.com"\n' "$1" > "$T/chezmoi-$1.toml"; }
cfg true; cfg false
render(){ OUT=$(chezmoi --source "$CP" --config "$T/chezmoi-$1.toml" --config-format toml \
    execute-template --file "$CP/run_onchange_after_load-launchagents.sh.tmpl" 2>&1); RC=$?; }
run_hook(){ printf '%s\n' "$SCRIPT" > "$T/hook.sh"
  OUT=$(env -i PATH=/usr/bin:/bin LOADER_MARK="$T/loader-mark" "$@" /bin/sh "$T/hook.sh" 2>&1); RC=$?; }
render true
rc_is 0 "the hook renders"
# apply may run from a fresh clone at a new path each time: the text must not carry the path
CP2="$T/other/clone-2"; mkdir -p "$CP2"; cp -R "$CP/." "$CP2/"
OUT1="$OUT"; OUT2=$(chezmoi --source "$CP2" --config "$T/chezmoi-true.toml" --config-format toml \
    execute-template --file "$CP2/run_onchange_after_load-launchagents.sh.tmpl" 2>&1); OUT="$OUT1"
[ "$OUT1" = "$OUT2" ] && _pass "rendering from two source paths gives byte-identical text" \
  || _fail "rendering from two source paths gives byte-identical text"
case "$OUT1" in *"$T"*) _fail "and the text names no source path";; *) _pass "and the text names no source path";; esac
n_plists=$(ls "$SRC"/Library/LaunchAgents | wc -l | tr -d ' ')
n=$(printf '%s\n' "$OUT" | grep -cE '^# be\.netronix\.[a-z-]+\.plist(\.tmpl)? [0-9a-f]{64}$' || true)
[ "$n_plists" -ge 1 ] && [ "$n" = "$n_plists" ] \
  && _pass "one hash line per file under Library/LaunchAgents ($n)" || _fail "one hash line per file under Library/LaunchAgents ($n of $n_plists)"
case "$OUT" in "#!/bin/sh"*) _pass "a /bin/sh script";; *) _fail "a /bin/sh script";; esac
printf '%s\n' "$OUT" | sh -n && _pass "that parses" || _fail "that parses"
BASE="$OUT"; SCRIPT="$OUT"
render true
[ "$OUT" = "$BASE" ] && _pass "rendering twice gives the same script" || _fail "rendering twice gives the same script"
printf '<!-- edited -->\n' >> "$CP/Library/LaunchAgents/be.netronix.ssh-agent.plist.tmpl"
render true
[ "$OUT" != "$BASE" ] && _pass "editing a plist template changes the script" || _fail "editing a plist template changes the script"
cp "$SRC/Library/LaunchAgents/be.netronix.ssh-agent.plist.tmpl" "$CP/Library/LaunchAgents/"
render false
[ "$OUT" != "$BASE" ] && _pass "changing only is_arm (no template edited) changes the script" \
  || _fail "changing only is_arm (no template edited) changes the script"
printf '<plist>v1</plist>\n' > "$CP/Library/LaunchAgents/be.netronix.static.plist"
render true; STATIC="$OUT"
printf '%s\n' "$OUT" | grep -qE '^# be\.netronix\.static\.plist [0-9a-f]{64}$' \
  && _pass "a static (non-template) plist gets its own hash line" || _fail "a static (non-template) plist gets its own hash line"
printf '<plist>v2</plist>\n' > "$CP/Library/LaunchAgents/be.netronix.static.plist"
render true
[ "$OUT" != "$STATIC" ] && _pass "editing a static plist changes the script" || _fail "editing a static plist changes the script"
rm -f "$CP/Library/LaunchAgents/be.netronix.static.plist"
: > "$T/loader-mark"
run_hook DOTFILES_PROVISIONING=1 CHEZMOI_SOURCE_DIR="$CP"
rc_is 0 "DOTFILES_PROVISIONING=1: exit 0"
[ ! -s "$T/loader-mark" ] && _pass "and the loader is not called" || _fail "and the loader is not called"
run_hook DOTFILES_PROVISIONING=1
rc_is 0 "DOTFILES_PROVISIONING=1 exits 0 before reading CHEZMOI_SOURCE_DIR"
run_hook CHEZMOI_SOURCE_DIR="$CP"
rc_is 0 "otherwise: exit 0 with a quiet loader"
[ -s "$T/loader-mark" ] && _pass "the loader under CHEZMOI_SOURCE_DIR/.scripts is called" || _fail "the loader under CHEZMOI_SOURCE_DIR/.scripts is called"
: > "$T/loader-mark"
run_hook DOTFILES_PROVISIONING=0 CHEZMOI_SOURCE_DIR="$CP"
[ -s "$T/loader-mark" ] && _pass "DOTFILES_PROVISIONING=0 does not skip it" || _fail "DOTFILES_PROVISIONING=0 does not skip it"
: > "$T/loader-mark"
run_hook
rc_is 1 "CHEZMOI_SOURCE_DIR unset: exit 1"
has "CHEZMOI_SOURCE_DIR" "and names the variable"
[ ! -s "$T/loader-mark" ] && _pass "and nothing is called" || _fail "and nothing is called"
run_hook CHEZMOI_SOURCE_DIR="$T/nowhere"
rc_is 1 "CHEZMOI_SOURCE_DIR without a loader: exit 1"
printf '#!/bin/sh\nexit 7\n' > "$CP/.scripts/load-launchagents.sh"
run_hook CHEZMOI_SOURCE_DIR="$CP"
rc_is 7 "a failing loader fails the script"

echo "L. the machine checklist's launchagents row, against the stub launchctl"
# Its verify, as machine-check runs it: zsh -f with MACHINE, RESEARCH_HOST and DOTFILES. The source
# tree holds be.netronix.a (a template), be.netronix.c (a plain plist) and weekly-research, which
# deploys only on the research host (beta here).
VERIFY=$(awk -F'\t' '$1 == "launchagents" { print $5 }' "$LIST")
D="$T/dotfiles"; mkdir -p "$D/Library/LaunchAgents"
: > "$D/Library/LaunchAgents/be.netronix.a.plist.tmpl"; : > "$D/Library/LaunchAgents/be.netronix.c.plist"
: > "$D/Library/LaunchAgents/be.netronix.weekly-research.plist.tmpl"
row(){ env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" CALLS="$CALLS" LOADED="$LOADED" MACHINE="$1" RESEARCH_HOST=beta \
    DOTFILES="$D" /bin/zsh -f -c "$VERIFY" >/dev/null 2>&1; }
deployed(){ for l in "$@"; do : > "$LA/be.netronix.$l.plist"; done; }
loaded(){ for l in "$@"; do echo "be.netronix.$l" >> "$LOADED"; done; }
verdict(){ if row "$1"; then echo pass; else echo fail; fi; }
is(){ [ "$2" = "$3" ] && _pass "$1" || _fail "$1 (got $2)"; }
[ -n "$VERIFY" ] && _pass "the launchagents row has a verify" || _fail "the launchagents row has a verify"
reset; deployed a c; loaded a c
is "every source LaunchAgent deployed and loaded passes" "$(verdict alpha)" pass
reset; deployed a; loaded a
is "one the source has that is not deployed fails" "$(verdict alpha)" fail
reset; deployed a c; loaded a
is "a deployed one that is not loaded fails" "$(verdict alpha)" fail
reset; deployed a c; loaded a; echo be.netronix.c > "$LOADED.disabled"
is "a deployed one disabled with launchctl disable passes" "$(verdict alpha)" pass
reset; deployed a c; loaded a c
is "weekly-research is not expected off the research host" "$(verdict alpha)" pass
is "...and is on it" "$(verdict beta)" fail
reset; deployed a c weekly-research; loaded a c weekly-research
is "...where deployed and loaded it passes" "$(verdict beta)" pass
reset; deployed a c old; loaded a c
is "a leftover the source no longer has, deployed and not loaded, still fails" "$(verdict alpha)" fail

echo; echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
