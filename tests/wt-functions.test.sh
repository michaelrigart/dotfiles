#!/usr/bin/env zsh
# test-slow  # 166 s on 2026-11-14
# Mocked test for the worktree/session helpers and the .worktreehook protocol in
# dot_config/zsh/functions. Twenty-three sections, in dependency order — helpers
# first, then the commands composed from them:
#
#   B  wt                  destination validation (husks, slug collisions)
#   C  wt                  branch base: caller's HEAD, explicit start point, detached
#   D  wt                  .worktreeinclude copy failures
#   E  wt-rm               dirty preflight ordering and refusal cases
#   G  _wt_git/_wt_primary routing clearance, bare repos, linked worktrees
#   H  _wt_clean           three-state cleanliness, config- and routing-resistant
#   I  locking             helper semantics, then command-level acquire/release
#   J  _wt_hook_check      index + working-tree validation, fail-closed index reads
#   K  _wt_hook_run        interface, subshell isolation, shebang, trust boundary
#   L  _wt_manifest        containment, filtering, missing sources
#   M  wt-prepare          copy/setup recovery path, quoting
#   N  wt                  creation paths, pre-validation consequences, reopening
#   O  wt-rm               teardown ordering, the three cleanliness checks, retry
#   Q  PATH wrappers       the functions are reachable from a non-interactive shell
#   S  `command` dispatch  a same-named shell function never shadows the wrapper
#   T  wt                  a proven Git lifecycle opens a native Herdr workspace
#   U  wt-rm               Herdr workspace shutdown and persisted-state safety
#   V  wt-rm               live processes still inside the checkout block removal
#   W  wt-rm               the checkout's Codex sessions are released before check 4
#   X  wt, wt-rm           mise trust is carried from any checkout of the repository into a new worktree; wt-rm checks it before closing anything
#   Y  wt, wt-prompt      a reopen carries mise trust and reports what stays untrusted; the popup stays open for it
#   Z  wt, wt-prepare, wt-rm  the shell snapshot drops every _helper; each public function reloads the file
#   AA wt                  a project homed on another machine is opened there (a loopback hc)
#
# Herdr, layout.sh and mise are stubbed on PATH and every invocation is logged, so the
# tests can assert *ordering* — notably that a dirty worktree never loses its terminal
# workspace — without launching anything. Git is NOT stubbed: real repos are used,
# because git's own refusals (unmerged branch, dirty tree) are part of what's under
# test. The one `git` on PATH is the SIGINT delay injector, and it is a pass-through:
# it decides when a real signal lands, then execs the real git with the identical argv.
#
# Run: ./tests/wt-functions.test.sh
# test-requires: heavy  # 149 s on 2026-11-14
set -u

FUNCS="$(cd "${0:h}/.." && pwd)/dot_config/zsh/functions"
[[ -r "$FUNCS" ]] || { print -ru2 -- "cannot read $FUNCS"; exit 2 }
MISECONF="$(cd "${0:h}/.." && pwd)/dot_config/mise/config.toml"
[[ -r "$MISECONF" ]] || { print -ru2 -- "cannot read $MISECONF"; exit 2 }

# Isolate git from the real user/system config so tests are reproducible.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
REAL_HOME="$HOME"

pass=0 fail=0 OUT="" RC=0
_pass() { print -r -- "  PASS: $1"; pass=$((pass + 1)) }
_fail() { print -r -- "  FAIL: $1"; print -r -- "$OUT" | sed 's/^/    | /'; fail=$((fail + 1)) }
has()    { [[ "$OUT" == *"$1"* ]] && _pass "$2" || _fail "$2" }
hasnt()  { [[ "$OUT" == *"$1"* ]] && _fail "$2" || _pass "$2" }
hasline() { [[ $'\n'"$OUT"$'\n' == *$'\n'"$1"$'\n'* ]] && _pass "$2" || _fail "$2" }
oline()  { print -r -- "$OUT" | grep -nF -- "$1" | head -1 | cut -d: -f1 }
rc_is()  { [[ "$RC" == "$1" ]] && _pass "$2" || _fail "$2 (rc=$RC)" }
eq()     { [[ "$1" == "$2" ]] && _pass "$3" || _fail "$3 ('$1' != '$2')" }
dlogged() { [[ "$(<$DLOG)" == *"$1"* ]] && _pass "$2" || _fail "$2" }
dunlogged() { [[ "$(<$DLOG)" == *"$1"* ]] && _fail "$2" || _pass "$2" }
hlogged() { [[ "$(<$HLOG)" == *"$1"* ]] && _pass "$2" || _fail "$2" }
hunlogged() { [[ "$(<$HLOG)" == *"$1"* ]] && _fail "$2" || _pass "$2" }

# --- stubs ------------------------------------------------------------------
# Root every scratch dir at $TMPDIR explicitly: bare `mktemp -d` ignores it on macOS in
# favour of the per-user Darwin temp dir, which sandboxed runners may refuse to write.
TMPROOT="${TMPDIR:-/tmp}"
mkd() { mktemp -d "${TMPROOT%/}/wt-test.XXXXXX" }
STUBS=$(mkd)
SIGSTUBS=$(mkd)
FAILSTUBS=$(mkd)
MISESTUBS=$(mkd)
export STDIN_LOG="$MISESTUBS/stdin.log"
trap 'rm -rf "$STUBS" "$SIGSTUBS" "$FAILSTUBS" "$MISESTUBS" "${ROOTTMP:-}"' EXIT

cat > "$STUBS/layout.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DLOG"
exit "${MOCK_LAYOUT_RC:-0}"
STUB
cat > "$STUBS/open-space" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$OLOG"
STUB
chmod +x "$STUBS/open-space"
cat > "$STUBS/herdr" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$HLOG"
session="${HERDR_SESSION:-default}"
[ "${1:-}" = --session ] && session="$2"
closed=0
[ -n "${MOCK_H_CLOSED_FILE:-}" ] && grep -Fqx -- "$session" "$MOCK_H_CLOSED_FILE" 2>/dev/null && closed=1
case "$*" in
  "session list --json")
    printf '%s' "${MOCK_H_SESSION_LIST:-}"
    exit "${MOCK_H_SESSION_RC:-0}" ;;
  *"workspace list")
    if [ "$closed" -eq 1 ]; then
      printf '%s' '{"result":{"workspaces":[]}}'
    elif [ "$session" = team ] && [ -n "${MOCK_H_TEAM_WORKSPACES:-}" ]; then
      printf '%s' "$MOCK_H_TEAM_WORKSPACES"
    else
      printf '%s' "${MOCK_H_WORKSPACES:-}"
    fi
    exit "${MOCK_H_LIST_RC:-0}" ;;
  *"pane list")
    if [ "$closed" -eq 1 ]; then
      printf '%s' '{"result":{"panes":[]}}'
    elif [ "$session" = team ] && [ -n "${MOCK_H_TEAM_PANES:-}" ]; then
      printf '%s' "$MOCK_H_TEAM_PANES"
    else
      printf '%s' "${MOCK_H_PANES:-}"
    fi
    exit "${MOCK_H_LIST_RC:-0}" ;;
  *"workspace close "*)
    [ -n "${MOCK_H_CLOSE_TOUCH:-}" ] && : > "$MOCK_H_CLOSE_TOUCH"
    printf '%s' "${MOCK_H_CLOSE_OUT:-}"
    rc="${MOCK_H_CLOSE_RC:-0}"
    [ "$rc" -eq 0 ] && [ -n "${MOCK_H_CLOSED_FILE:-}" ] && printf '%s\n' "$session" >> "$MOCK_H_CLOSED_FILE"
    exit "$rc" ;;
  *) exit 0 ;;
esac
STUB
cat > "$STUBS/lsof" <<'STUB'
#!/usr/bin/env bash
# Faithful about the one thing that matters: it emits the field format its arguments
# ask for. A stub that ignored -F would let the caller change the wire format without
# a single test noticing, which is exactly the drift section V exists to catch.
#
# MOCK_LSOF_SPEC is one record per line, "pid<TAB>command<TAB>cwd". The cwd column is
# emitted verbatim because it is lsof's *rendering* of a path, not the path. Write it as
# the binary prints it **under LC_ALL=C**, which is what the code under test pins: a
# backslash as \\, a newline as \n, other control characters in caret notation, and every
# byte above 0x7f as \xHH — so a path containing é is written caf\xc3\xa9, not café. A
# fixture that used the raw path would describe a wire format that invocation never
# produces, and would silently simulate an occupant the helper cannot match. MOCK_LSOF_RAW overrides it for malformed output, and the exit
# status is separately controllable: real lsof exits 1 both when it matches nothing and
# when it fails, which is the ambiguity the caller has to resolve.
#
# MOCK_LSOF_BUSY_N and MOCK_LSOF_BUSY_SPEC make the first N calls since $LLOG was last
# emptied answer with the busy spec; after those, calls answer with MOCK_LSOF_SPEC, or
# with nothing at all (a failed read) when MOCK_LSOF_THEN_FAIL is set.
printf '%s\n' "$*" >> "$LLOG"
if [ -n "${MOCK_LSOF_RAW+x}" ]; then
  printf '%b' "$MOCK_LSOF_RAW"
  exit "${MOCK_LSOF_RC:-0}"
fi
case " $* " in
  *" -F0pcnR "*) ;;
  *) echo "lsof stub: unexpected invocation: $*" >&2; exit 1 ;;
esac
spec="${MOCK_LSOF_SPEC:-}"
if [ -n "${MOCK_LSOF_BUSY_N:-}" ]; then
  n=$(wc -l < "$LLOG")
  if [ "$n" -le "$MOCK_LSOF_BUSY_N" ]; then
    spec="${MOCK_LSOF_BUSY_SPEC:-}"
  elif [ -n "${MOCK_LSOF_THEN_FAIL:-}" ]; then
    exit 0
  fi
fi
# A pipe, not a here-string: bash 3.2 (/bin/bash, which a PATH narrowed by nomise_path
# resolves to) writes a here-string to a temp file, which the sandbox refused.
printf '%s\n' "$spec" | while IFS=$'\t' read -r pid cmd cwd; do
  [ -n "$pid" ] || continue
  printf 'p%s\0R1\0c%s\0fcwd\0n%s\0\n' "$pid" "$cmd" "$cwd"
done
exit "${MOCK_LSOF_RC:-0}"
STUB
cat > "$STUBS/sleep" <<'STUB'
#!/bin/sh
# Instant and logged: wt-rm's grace period is asserted by its schedule, never waited out.
printf '%s\n' "$*" >> "${SLOG:-/dev/null}"
STUB
chmod +x "$STUBS/layout.sh" "$STUBS/herdr" "$STUBS/lsof" "$STUBS/sleep"
# A stale mise shim for jq (a machine artefact; `mise reshim` removes it) runs the real mise,
# which reads the mise.toml of the directory it runs in, and every section-X repository holds
# one: wt-rm's jq calls then fail for reasons that have nothing to do with wt-rm. Wherever a
# non-shim jq exists, this stub pins the first one on PATH, so the suite does not run the real
# mise through such a shim; where the only jq is the shim, no stub is written.
mkjqstub() {
  local candidate
  for candidate in ${(f)"$(whence -ap jq)"}; do
    [[ "${candidate:A:t}" == mise ]] && continue
    print -r -- "#!/bin/sh
exec ${(qq)candidate} \"\$@\"" > "$STUBS/jq"
    chmod +x "$STUBS/jq"
    return
  done
}
mkjqstub
unfunction mkjqstub
TEARDOWN_SRC="$(cd "${0:h}/.." && pwd)/dot_local/bin/executable_wt-teardown"
[[ -r "$TEARDOWN_SRC" ]] || { print -ru2 -- "cannot read $TEARDOWN_SRC"; exit 2 }
# zsh by absolute path: a test that narrows PATH (nomise_path) still runs it with the suite's zsh.
print -r -- "#!/bin/sh
exec '$(whence -p zsh)' '$TEARDOWN_SRC' \"\$@\"" > "$STUBS/wt-teardown"
chmod +x "$STUBS/wt-teardown"
# Never the real daemon. Logs its argv one argument per line, so the --dir value is checked
# as exactly one argument, then answers as MOCK_XRPC_* say: by default exit 0, nothing
# released. MOCK_XRPC_TO_LLOG also marks the call in $LLOG, for ordering against teardown
# and the check-4 scan. `archive-checkout` answers from MOCK_XARCH_* instead, and is logged
# the same way.
cat > "$STUBS/xreview-rpc" <<'STUB'
#!/bin/sh
{ printf -- '---\n'; for a in "$@"; do printf '%s\n' "$a"; done; } >> "${XLOG:-/dev/null}"
if [ "${1:-}" = archive-checkout ]; then
  [ -n "${MOCK_XARCH_OUT:-}" ] && printf '%b' "$MOCK_XARCH_OUT"
  [ -n "${MOCK_XARCH_ERR:-}" ] && printf '%b' "$MOCK_XARCH_ERR" >&2
  exit "${MOCK_XARCH_RC:-0}"
fi
[ -n "${MOCK_XRPC_TO_LLOG:-}" ] && printf 'xreview-rpc\n' >> "$LLOG"
[ -n "${MOCK_XRPC_OUT:-}" ] && printf '%b' "$MOCK_XRPC_OUT"
[ -n "${MOCK_XRPC_ERR:-}" ] && printf '%b' "$MOCK_XRPC_ERR" >&2
[ -n "${MOCK_XRPC_SIGNAL:-}" ] && kill -s "$MOCK_XRPC_SIGNAL" $$
exit "${MOCK_XRPC_RC:-0}"
STUB
chmod +x "$STUBS/xreview-rpc"

# Never the real mise. Its own directory, so a test can drop it from PATH alone
# (nomise_path), and a stateful stand-in for the one thing wt asks of it: whether a config
# file is trusted. The store ($MISE_STUB_STORE) holds one `<path><TAB><sha256>` line per
# trusted file, so trust follows the file's CONTENT, as mise's does: editing a trusted file
# makes it untrusted again. `trust --show` lists the config files visible from -C <dir>
# (mise.toml, mise.local.toml, .mise.toml, .config/mise.toml and .config/mise/conf.d/*.toml),
# walking up to `/`, with $HOME printed as `~/` and the -C directory canonicalised, but no
# entry resolved — which is what the real binary does.
#
# A call whose stdin is not /dev/null is also logged to $STDIN_LOG (X13b).
# MOCK_MISE_* modes: SHOW_RC, SHOW_RAW (verbatim stdout), SHOW_STDERR, and SHOW_FAIL_AFTER_TRUST
# fail or replace the read (SHOW_FAIL_DIR fails it for that one -C directory only, from the
# start; SHOW_FAIL_DIR_AFTER_TRUST does the same but only once a trust has been logged;
# SHOW_FAIL_WHEN=<file> fails every read while <file> exists, so another stub's side effect,
# such as the Herdr stub's MOCK_H_CLOSE_TOUCH, can make the read fail from then on);
# RACE_CONTENT rewrites the file under `trust`, MAIN_FLIP drops a
# path's trust under it, TRUST_RC and UNTRUST_RC fail the call, TRUST_NOOP succeeds without
# recording anything. FLIP_RACE=<bytes> is the check-then-trust race: `trust <file>` saves the
# file's content, writes <bytes> into it and records the hash of <bytes> (what mise read); the
# next `trust --show` that lists the file prints its listing, `trusted`, and only then writes
# the saved content back, so every comparison of bytes afterwards sees the good ones.
# FLIP_VOUCH=<file> with FLIP_VOUCH_BYTES=<bytes> is the race a writer of the vouching copy
# can run: <file> holds good bytes that mise trusts, and the writer shows them to every
# `trust --show` of the directory holding <file> (written back before the stub hashes and
# prints, taken from the file the first time) and its own <bytes> to everything else (written
# after the stub prints), so the listing says `trusted` while every `cmp` sees the writer's
# bytes. Nothing is written to the store. Its state is stub-vouch-good, beside the stub, which
# setup() clears with the rest of stub-*. Any other invocation exits 3, so a call the code was
# never meant to make (bare `trust`, `--all`) cannot pass quietly.
cat > "$MISESTUBS/mise" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MLOG"
# wt must never let mise read the terminal: a call whose stdin is not /dev/null is recorded.
[ /dev/stdin -ef /dev/null ] || printf '%s\n' "$*" >> "$STDIN_LOG"
tab=$'\t'
state="${STDIN_LOG%/*}"
# A rejected call is also appended here, one record per call with each argument kept apart
# (the text log joins them with spaces, and a test that ignores the failure would not see it).
# Only X13d's probes redirect it, with MISE_UNEXPECTED_LOG on the command line.
unexpected() { { printf '%q ' "$@"; printf '\n'; } >> "${MISE_UNEXPECTED_LOG:-$state/mise-unexpected.log}"; }
sha() { shasum -a 256 < "$1" | cut -d' ' -f1; }
drop() { P="$1" awk '{ k = ENVIRON["P"] "\t"; if (substr($0, 1, length(k)) != k) print }' "$MISE_STUB_STORE" > "$MISE_STUB_STORE.n"; mv "$MISE_STUB_STORE.n" "$MISE_STUB_STORE"; }
if [ "${1:-}" = -C ] && [ "${3:-}" = trust ] && [ "${4:-}" = --show ] && [ $# -eq 4 ]; then
  [ "${MOCK_MISE_SHOW_RC:-0}" != 0 ] && exit "$MOCK_MISE_SHOW_RC"
  if [ -n "${MOCK_MISE_SHOW_FAIL_DIR:-}" ] && [ "$2" = "$MOCK_MISE_SHOW_FAIL_DIR" ]; then exit 1; fi
  if [ -n "${MOCK_MISE_SHOW_FAIL_WHEN:-}" ] && [ -e "$MOCK_MISE_SHOW_FAIL_WHEN" ]; then exit 1; fi
  if [ -n "${MOCK_MISE_SHOW_FAIL_AFTER_TRUST:-}" ] && grep -q '^trust /' "$MLOG"; then exit 1; fi
  if [ -n "${MOCK_MISE_SHOW_FAIL_DIR_AFTER_TRUST:-}" ] && [ "$2" = "$MOCK_MISE_SHOW_FAIL_DIR_AFTER_TRUST" ] && grep -q '^trust /' "$MLOG"; then exit 1; fi
  [ -n "${MOCK_MISE_SHOW_STDERR:-}" ] && printf '%b' "$MOCK_MISE_SHOW_STDERR" >&2
  if [ -n "${MOCK_MISE_SHOW_RAW+x}" ]; then printf '%b' "$MOCK_MISE_SHOW_RAW"; exit 0; fi
  d=$(cd -P "$2" && pwd -P) || exit 1
  vouch=
  if [ -n "${MOCK_MISE_FLIP_VOUCH:-}" ] && [ "$(dirname "$MOCK_MISE_FLIP_VOUCH")" = "$d" ]; then
    vouch=1
    [ -e "$state/stub-vouch-good" ] || cat "$MOCK_MISE_FLIP_VOUCH" > "$state/stub-vouch-good"
    cat "$state/stub-vouch-good" > "$MOCK_MISE_FLIP_VOUCH"
  fi
  found= seen=
  while :; do
    for name in mise.toml mise.local.toml .mise.toml .config/mise.toml; do
      f="${d%/}/$name"
      [ -e "$f" ] || [ -L "$f" ] || continue
      found=1
      shown="$f"; case "$f" in "$HOME"/*) shown="~/${f#"$HOME"/}" ;; esac
      seen="$seen$f
"
      if grep -Fxq -- "$f$tab$(sha "$f" 2>/dev/null)" "$MISE_STUB_STORE"; then
        printf '%s: trusted\n' "$shown"
      else
        printf '%s: untrusted\n' "$shown"
      fi
    done
    for f in "${d%/}"/.config/mise/conf.d/*.toml; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      found=1
      shown="$f"; case "$f" in "$HOME"/*) shown="~/${f#"$HOME"/}" ;; esac
      seen="$seen$f
"
      if grep -Fxq -- "$f$tab$(sha "$f" 2>/dev/null)" "$MISE_STUB_STORE"; then
        printf '%s: trusted\n' "$shown"
      else
        printf '%s: untrusted\n' "$shown"
      fi
    done
    [ "$d" = / ] && break
    d=$(dirname "$d")
  done
  [ -n "$found" ] || echo "mise No trusted config files found." >&2
  [ -z "$vouch" ] || printf '%b' "${MOCK_MISE_FLIP_VOUCH_BYTES:-}" > "$MOCK_MISE_FLIP_VOUCH"
  if [ -e "$state/stub-flip" ]; then
    flipped=$(cat "$state/stub-flip")
    if printf '%s' "$seen" | grep -Fxq -- "$flipped"; then
      cat "$state/stub-flip.good" > "$flipped"
      rm -f "$state/stub-flip" "$state/stub-flip.good"
    fi
  fi
  exit 0
fi
case "$*" in *--all*) echo "mise stub: unexpected invocation: $*" >&2; unexpected "$@"; exit 3 ;; esac
if [ "${1:-}" = trust ] && [ $# -eq 2 ] && [ "${2#-}" = "$2" ]; then
  [ -n "${MOCK_MISE_RACE_CONTENT+x}" ] && printf '%b' "$MOCK_MISE_RACE_CONTENT" > "$2"
  if [ -n "${MOCK_MISE_FLIP_RACE+x}" ]; then
    cat "$2" > "$state/stub-flip.good"; printf '%s' "$2" > "$state/stub-flip"
    printf '%b' "$MOCK_MISE_FLIP_RACE" > "$2"
  fi
  [ -n "${MOCK_MISE_MAIN_FLIP:-}" ] && drop "$MOCK_MISE_MAIN_FLIP"
  [ "${MOCK_MISE_TRUST_RC:-0}" != 0 ] && exit "$MOCK_MISE_TRUST_RC"
  [ -n "${MOCK_MISE_TRUST_NOOP:-}" ] && exit 0
  printf '%s\t%s\n' "$2" "$(sha "$2")" >> "$MISE_STUB_STORE"
  exit 0
fi
if [ "${1:-}" = trust ] && [ "${2:-}" = --untrust ] && [ $# -eq 3 ]; then
  [ "${MOCK_MISE_UNTRUST_RC:-0}" != 0 ] && exit "$MOCK_MISE_UNTRUST_RC"
  drop "$3"
  exit 0
fi
echo "mise stub: unexpected invocation: $*" >&2
unexpected "$@"
exit 3
STUB
chmod +x "$MISESTUBS/mise"
export PATH="$MISESTUBS:$STUBS:$PATH"
# nomise_path — the current PATH without the stub and without any directory holding a
# mise, so a test can run wt where mise is not installed (git then resolves to /usr/bin).
nomise_path() {
  local d out=""
  for d in ${(s.:.)PATH}; do
    [[ "$d" == "$MISESTUBS" || -x "$d/mise" ]] && continue
    out="${out:+$out:}$d"
  done
  print -r -- "$out"
}
# mise_seed <file> — record the file's current content as trusted in the stub's store.
mise_seed() { print -r -- "$1"$'\t'"$(shasum -a 256 < "$1" | cut -d' ' -f1)" >> "$MISE_STUB_STORE" }
# mise_unseed <file> — drop the file's entries from the store, keyed exactly as the stub's drop
# is, so the file is untrusted again with its content unchanged.
mise_unseed() {
  P="$1" awk '{ k = ENVIRON["P"] "\t"; if (substr($0, 1, length(k)) != k) print }' "$MISE_STUB_STORE" > "$MISE_STUB_STORE.n"
  mv "$MISE_STUB_STORE.n" "$MISE_STUB_STORE"
}
export DEV_LAYOUT="$STUBS/layout.sh" DEV_OPEN_SPACE="$STUBS/open-space"

# --- SIGINT delay injector --------------------------------------------------
# A `git` that delivers one real SIGINT to a named pid immediately before
# handing the IDENTICAL argv to the real git. It is not a git stub: git does the
# real work and returns its own status, so nothing about the code under test is
# faked — the shim only decides *when* the signal lands.
#
# It lives in its own directory, prepended to PATH for the signalled child shell
# alone (see sigint_run), and is an inert pass-through unless WT_SIG_MATCH is
# set. The rest of the suite never sees it.
#
# The signal has to be timed from inside the child, not by the parent: nothing
# the parent can observe says which helper the child is currently executing, and
# a sleep-then-kill would be a race — precisely the kind of assertion that
# passes for the wrong reason. Matching on argv puts it inside one named git
# call, deterministically. Delivery is still what §11.7 requires: a real SIGINT
# to one pid, never to the process group, which would take the harness down.
REALGIT="$(whence -p git)" || { print -ru2 -- "cannot locate git"; exit 1 }
cat > "$SIGSTUBS/git" <<STUB
#!/bin/sh
if [ -n "\${WT_SIG_MATCH:-}" ] && [ ! -e "\$WT_SIG_ONCE" ]; then
  case " \$* " in
    *" \$WT_SIG_MATCH "*) : > "\$WT_SIG_ONCE"; kill -INT "\$WT_SIG_TARGET" ;;
  esac
fi
exec $REALGIT "\$@"
STUB
chmod +x "$SIGSTUBS/git"

# --- git call-failure injector ----------------------------------------------
# A second pass-through `git`, in its own directory and prepended to PATH for one test
# at a time. It logs every call whose argv contains WT_FAIL_MATCH and fails the
# WT_FAIL_NTH such call: it runs the real git first (unless WT_FAIL_SKIP is set), then
# exits 128. Every other call passes through to the real git with the identical argv. Like the
# SIGINT shim it fakes nothing about the code under test; it decides only which
# invocation of a repeated read is the one that breaks. With WT_FAIL_SKIP set, the failed
# call never reaches the real git, so a mutating command can be made to fail without its
# side effects. WT_FAIL_MATCH2, WT_FAIL_NTH2 and WT_FAIL_LOG2 are a second slot, so one test
# can fail one call of each of two commands. The second slot always runs the real git,
# because WT_FAIL_SKIP applies only to the first.
#
# That distinction is the point: a helper that checks the status of one call and parses
# the output of another cannot be caught by failing the call it checks. It has to be
# possible to fail the *second* one, and to count how many there were.
cat > "$FAILSTUBS/git" <<STUB
#!/bin/sh
if [ -n "\${WT_FAIL_MATCH:-}" ]; then
  case " \$* " in
    *" \$WT_FAIL_MATCH "*)
      printf '%s\\n' "\$*" >> "\$WT_FAIL_LOG"
      n=\$(wc -l < "\$WT_FAIL_LOG")
      if [ "\$n" -eq "\${WT_FAIL_NTH:-0}" ]; then
        [ -n "\${WT_FAIL_SKIP:-}" ] || $REALGIT "\$@"
        echo "git: injected read failure" >&2
        exit 128
      fi
      ;;
  esac
fi
if [ -n "\${WT_FAIL_MATCH2:-}" ]; then
  case " \$* " in
    *" \$WT_FAIL_MATCH2 "*)
      printf '%s\\n' "\$*" >> "\$WT_FAIL_LOG2"
      n=\$(wc -l < "\$WT_FAIL_LOG2")
      if [ "\$n" -eq "\${WT_FAIL_NTH2:-0}" ]; then
        $REALGIT "\$@"
        echo "git: injected read failure" >&2
        exit 128
      fi
      ;;
  esac
fi
exec $REALGIT "\$@"
STUB
chmod +x "$FAILSTUBS/git"

# --- fixture ----------------------------------------------------------------
ROOTTMP=""
setup() {   # fresh $HOME with Code/Org/repo, fresh logs, default mock behaviour
  unset HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION HERDR_ENV HC_TERMINAL_ID HC_SCOPE HC_TERMINAL_SOCKET HERDR_PANE_ID
  export HERDR_PANE_ID=w0:p0   # the TUI unless a case clears it; outside both front ends is the app
  [[ -n "$ROOTTMP" ]] && rm -rf "$ROOTTMP"
  ROOTTMP=$(mkd) || { print -ru2 -- "mktemp failed"; exit 1 }
  ROOTTMP="${ROOTTMP:A}"        # resolve /tmp -> /private/tmp up front, so the paths
  export HOME="$ROOTTMP/home"   # git reports compare equal to the ones we build
  mkdir -p "$HOME/Code/Org"
  REPO="$HOME/Code/Org/repo"
  git init -q -b main "$REPO"
  git -C "$REPO" commit -q --allow-empty -m init
  # The mise stub's trust store lives beside the stub, not under $ROOTTMP: `drop` renames a
  # temp file over it, and that rename should touch nothing near the files under test.
  export DLOG="$ROOTTMP/layout.log" OLOG="$ROOTTMP/open-space.log" \
         HLOG="$ROOTTMP/herdr.log" LLOG="$ROOTTMP/lsof.log" SLOG="$ROOTTMP/sleep.log" \
         FLOG="$ROOTTMP/git-fail.log" XLOG="$ROOTTMP/xreview-rpc.log" MOCK_H_CLOSED_FILE="$ROOTTMP/herdr-closed" \
         MLOG="$ROOTTMP/mise.log" MISE_STUB_STORE="$MISESTUBS/mise-trusted"
  : > "$DLOG"; : > "$OLOG"; : > "$HLOG"; : > "$LLOG"; : > "$FLOG"; : > "$SLOG"; : > "$XLOG"; : > "$MOCK_H_CLOSED_FILE"
  : > "$MLOG"; : > "$MISE_STUB_STORE"
  export MOCK_LAYOUT_RC=0 MOCK_H_SESSION_LIST='{"sessions":[]}' MOCK_H_SESSION_RC=0 \
         MOCK_H_WORKSPACES='{"result":{"workspaces":[]}}' \
         MOCK_H_PANES='{"result":{"panes":[]}}' MOCK_H_LIST_RC=0 MOCK_H_CLOSE_RC=0 \
         MOCK_H_CLOSE_TOUCH="" MOCK_H_CLOSE_OUT=""
  # One well-formed record for an unrelated cwd. Real lsof scanning every process
  # can never return nothing — this shell's own cwd is always in the answer — so
  # "no records at all" is reserved for the failure the caller must fail closed on.
  export MOCK_LSOF_RC=0 MOCK_LSOF_SPEC="$(lsof_spec 1 launchd /)"
  unset MOCK_LSOF_RAW MOCK_H_TEAM_WORKSPACES MOCK_H_TEAM_PANES \
        MOCK_LSOF_BUSY_N MOCK_LSOF_BUSY_SPEC MOCK_LSOF_THEN_FAIL \
        MOCK_XRPC_RC MOCK_XRPC_OUT MOCK_XRPC_ERR MOCK_XRPC_SIGNAL MOCK_XRPC_TO_LLOG \
        MOCK_XARCH_RC MOCK_XARCH_OUT MOCK_XARCH_ERR \
        MOCK_MISE_SHOW_RC MOCK_MISE_SHOW_RAW MOCK_MISE_SHOW_STDERR MOCK_MISE_SHOW_FAIL_AFTER_TRUST \
        MOCK_MISE_SHOW_FAIL_DIR MOCK_MISE_SHOW_FAIL_DIR_AFTER_TRUST MOCK_MISE_RACE_CONTENT MOCK_MISE_MAIN_FLIP MOCK_MISE_TRUST_RC MOCK_MISE_UNTRUST_RC \
        MOCK_MISE_TRUST_NOOP MOCK_MISE_SHOW_FAIL_WHEN MOCK_MISE_FLIP_RACE MOCK_MISE_FLIP_VOUCH MOCK_MISE_FLIP_VOUCH_BYTES
  rm -f -- "$MISESTUBS"/stub-*(N)
}
# run <dir> <command...> — source the functions fresh and run one command in $dir.
# A subshell per scenario keeps zsh options/state from leaking between tests.
run() {
  local dir="$1"; shift
  OUT="$(cd "$dir" && source "$FUNCS" && "$@" 2>&1)"; RC=$?
}
# runp <dir> <command...> — like run(), but in THIS shell's own process.
#
# run() wraps the command in a command substitution, so every lifecycle command
# it drives gets a fresh subshell whose exit closes any descriptor the command
# opened. That makes run() structurally incapable of observing the lock:
# neutering all three `always { _wt_unlock }` blocks leaves a run()-only suite
# entirely green, because the kernel cleans up on the subshell's exit either way.
# Section I's command-level tests therefore run in the process that is still
# alive afterwards, capturing output through a file instead of `$(...)`.
#
# The trade-off is that state leaks between runp calls, so each caller does its
# own `setup` first and treats the shell as the long-lived one it is simulating.
runp() {
  local dir="$1"; shift
  local prev="$PWD" tf="$ROOTTMP/runp.out"
  OUT=""; RC=127
  cd "$dir" || return 1
  source "$FUNCS"
  "$@" > "$tf" 2>&1
  RC=$?
  OUT="$(<$tf)"
  cd "$prev"
}
# other_process_can_lock <common-dir> <slug> — "RELEASED" if a SEPARATE process
# can take the lock right now. The only way to observe release from inside the
# shell that ran the command: fcntl locks are per-process, so a same-shell
# reacquisition succeeds whether or not the first was ever released (see
# _wt_lock requirement 3), and an assertion built on it could never fail.
other_process_can_lock() {
  zsh -c "source '$FUNCS'; _wt_lock '$1' '$2' >/dev/null 2>&1 && print -r -- RELEASED"
}
# sigint_run <argv-match> <command...> — run one lifecycle command in a child zsh
# that receives a real SIGINT, by pid, during the first git call whose argv
# contains <argv-match>. An empty match disarms the injector, which is how the
# control runs prove the shim is a transparent pass-through.
#
# The child is driven through a command substitution on purpose: a `&`
# background job inherits SIG_IGN for INT in a non-interactive shell, so the
# signal would simply be discarded and every assertion would pass vacuously. A
# command-substitution child dies of the signal as intended and reports 130,
# while the harness itself is untouched.
#
# SIGFIRED reports whether the injector matched anything at all, so a pattern
# that silently stopped matching cannot be mistaken for a clean interrupt.
SIGFIRED=no
sigint_run() {
  local match="$1"; shift
  local once="$ROOTTMP/sig-once"
  rm -f "$once"
  OUT="$(cd "$REPO" && PATH="$SIGSTUBS:$PATH" WT_SIG_MATCH="$match" WT_SIG_ONCE="$once" \
         zsh -c 'export WT_SIG_TARGET=$$; source "$1"; shift; "$@"' _ "$FUNCS" "$@" 2>&1)"
  RC=$?
  [[ -e "$once" ]] && SIGFIRED=yes || SIGFIRED=no
}
sha() { git -C "$1" rev-parse HEAD 2>/dev/null }
# lock_reason_of <worktree> — the lock reason git records for it, or nothing.
lock_reason_of() {
  git -C "$REPO" worktree list --porcelain | awk -v p="$1" '
    /^worktree /{ cur = substr($0, 10) }
    /^locked/   { if (cur == p) { sub(/^locked ?/, ""); print } }'
}
# lsof_spec <pid> <cmd> <cwd> [...] — build MOCK_LSOF_SPEC rows. The cwd column is
# lsof's rendering of a path, so pass it as lsof would print it: a real backslash as two
# characters, a real newline as the two characters \ and n.
lsof_spec() {
  local -a rows
  while (( $# >= 3 )); do rows+=( "$1"$'\t'"$2"$'\t'"$3" ); shift 3; done
  print -rl -- $rows
}
# session_json <name> <default> <running> — one session-list entry with a socket path.
session_json() {
  print -r -- "{\"default\":$2,\"name\":\"$1\",\"running\":$3,\"session_dir\":\"$ROOTTMP/$1\",\"socket_path\":\"$ROOTTMP/$1.sock\"}"
}
sessions() { local IFS=,; print -r -- "{\"sessions\":[$*]}" }
mkhook() {   # mkhook <repo> <body>  — tracked, executable, committed
  print -r -- "$2" > "$1/.worktreehook"
  chmod +x "$1/.worktreehook"
  git -C "$1" add --chmod=+x .worktreehook >/dev/null
  git -C "$1" commit -q -m hook
}

# app_spaces_stub [check-rc] [close-rc] — checkout-spaces in the scratch HOME, logging each call to $HLOG
app_spaces_stub() {
  mkdir -p "$HOME/.config/herdr-app/bin"
  print -r -- "#!/bin/sh
echo \"checkout-spaces \$*\" >> '$HLOG'
case \$1 in check) exit ${1:-0} ;; close) exit ${2:-0} ;; esac" > "$HOME/.config/herdr-app/bin/checkout-spaces"
  chmod +x "$HOME/.config/herdr-app/bin/checkout-spaces"
}

print -r -- "B. wt — destination validation"
setup
mkdir -p "$HOME/Code/Org/repo-husk/tmp/cache"     # leftover husk: no .git at all
run "$REPO" wt husk
rc_is 1 "husk directory is refused"
has "not a registered worktree" "husk refusal explains why"

setup
run "$REPO" wt feature/foo
rc_is 0 "wt feature/foo succeeds"
run "$REPO" wt feature-foo                         # same slug, different branch
rc_is 1 "slug collision with a different branch is refused"
has "is on 'feature/foo'" "collision refusal names the branch actually checked out"

print -r -- "C. wt — branch base"
setup
run "$REPO" wt a
git -C "$HOME/Code/Org/repo-a" commit -q --allow-empty -m ahead
run "$HOME/Code/Org/repo-a" wt b                   # invoked from inside worktree a
eq "$(sha "$HOME/Code/Org/repo-b")" "$(sha "$HOME/Code/Org/repo-a")" \
   "new branch starts from the caller's HEAD, not main's"
# Task 8 rework: the base message now shell-quotes the branch with ${(q-)...}
# instead of hardcoded literal quotes, so a plain name like "b" prints
# unquoted — quoting only appears when actually needed (see section M's
# hostile-branch-name coverage of the same convention in _wt_do_prepare).
has "branching b from a" "base is reported"

run "$HOME/Code/Org/repo-a" wt c main               # explicit start point
eq "$(sha "$HOME/Code/Org/repo-c")" "$(sha "$REPO")" "explicit start-point wins"

git -C "$HOME/Code/Org/repo-a" checkout -q --detach
run "$HOME/Code/Org/repo-a" wt d
has "branching d from detached@" "detached HEAD base is shown, not warned about"
rc_is 0 "detached HEAD is allowed"

print -r -- "D. wt — .worktreeinclude copy failures"
# CP1: a copy that fails stops wt with the recovery message (spec §8).
setup
print -r -- "env.local" > "$REPO/.worktreeinclude"
print -r -- "secret" > "$REPO/env.local"
chmod 000 "$REPO/env.local"
run "$REPO" wt e
chmod 600 "$REPO/env.local"
rc_is 1 "CP1 a failed copy fails wt"
has "entry 'env.local'" "CP1 the failure names the entry that could not be copied"
has "wt-prepare e && wt e" "CP1 the failure prints the recovery command"
[[ -d "$HOME/Code/Org/repo-e" ]] && _pass "CP1 the worktree is left in place to recover" \
                                 || _fail "CP1 the worktree is left in place to recover"

setup
printf 'env.local\nmissing.local\n' > "$REPO/.worktreeinclude"
print -r -- "secret" > "$REPO/env.local"
run "$REPO" wt f
rc_is 0 "a missing .worktreeinclude entry is only a warning"
has "not found in" "missing entry is reported"
dlogged "--worktree $REPO $HOME/Code/Org/repo-f" "dev still launches after a missing-entry warning"

print -r -- "E. wt-rm"
setup
run "$REPO" wt h
print -r -- "wip" > "$HOME/Code/Org/repo-h/dirty.txt"
# A running Herdr session holding a workspace at the checkout. setup()'s default is an
# EMPTY session list, so without this fixture nothing is ever closed and the negative
# assertion below would pass no matter what wt-rm did.
export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wh\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-h\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"
run "$REPO" wt-rm h
rc_is 1 "dirty worktree is refused"
hunlogged "workspace close" "the workspace is NOT closed before the dirty check"
[[ -d "$HOME/Code/Org/repo-h" ]] && _pass "dirty worktree survives" \
                                 || _fail "dirty worktree survives"

rm "$HOME/Code/Org/repo-h/dirty.txt"
: > "$HLOG"
run "$REPO" wt-rm h
rc_is 0 "clean worktree is removed"
hlogged "workspace close" "the workspace is closed"
[[ -d "$HOME/Code/Org/repo-h" ]] && _fail "worktree directory is gone" \
                                 || _pass "worktree directory is gone"
run "$REPO" git branch --list h
eq "$OUT" "" "merged branch is deleted"

setup
run "$REPO" wt i
git -C "$HOME/Code/Org/repo-i" commit -q --allow-empty -m unmerged
run "$REPO" wt-rm i
has "not fully merged" "unmerged branch is kept, never force-deleted"

setup
run "$REPO" wt j
run "$HOME/Code/Org/repo-j" wt-rm j                 # from inside the doomed worktree
rc_is 1 "refuses to remove the worktree it is standing in"

setup
run "$REPO" wt-rm nope
rc_is 1 "unknown worktree is refused"
has "does not exist." "an unknown worktree keeps the specific refusal"

# A failing `git status` must never read as "clean". Corrupt the linked worktree's index
# specifically: HEAD stays readable, so _wt_assert_worktree still passes and execution
# reaches the dirty check — which is the path under test.
setup
run "$REPO" wt k
print -r -- "garbage" > "$REPO/.git/worktrees/repo-k/index"
export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wk\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-k\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"
run "$REPO" wt-rm k
rc_is 1 "unreadable git status is refused, not treated as clean"
has "cannot determine whether" "refusal says the state is unknown"
hunlogged "workspace close" "the workspace is NOT closed when cleanliness is unknown"
[[ -d "$HOME/Code/Org/repo-k" ]] && _pass "worktree survives an unreadable status" \
                                 || _fail "worktree survives an unreadable status"

print -r -- "G. _wt_git / _wt_primary"
setup
run "$REPO" _wt_primary
eq "$OUT" "$REPO" "primary resolves to the main checkout"

run "$REPO" wt p1
run "$HOME/Code/Org/repo-p1" _wt_primary
eq "$OUT" "$REPO" "primary resolves to main from inside a linked worktree"

# An exported GIT_DIR must not redirect resolution to another repository.
setup
git init -q -b main "$ROOTTMP/decoy"
git -C "$ROOTTMP/decoy" commit -q --allow-empty -m init
OUT="$(cd "$REPO" && source "$FUNCS" && GIT_DIR="$ROOTTMP/decoy/.git" _wt_primary 2>&1)"; RC=$?
eq "$OUT" "$REPO" "exported GIT_DIR does not misroute primary resolution"

setup
git init -q --bare -b main "$ROOTTMP/bare.git"
# Tested from inside the bare repo itself, deliberately. Adding a worktree to a
# commitless bare repo happens to work on current Git (it infers --orphan), but
# relying on that is a version dependency this test does not need.
run "$ROOTTMP/bare.git" _wt_primary
rc_is 1 "bare repository is refused"
has "bare" "bare refusal says why"


# _wt_assert_worktree enumerates the same paths and must be equally protected.
setup
run "$REPO" wt p2
git init -q -b main "$ROOTTMP/decoy2"
git -C "$ROOTTMP/decoy2" commit -q --allow-empty -m init
OUT="$(cd "$REPO" && source "$FUNCS" && \
  GIT_DIR="$ROOTTMP/decoy2/.git" _wt_assert_worktree "$REPO" "$HOME/Code/Org/repo-p2" p2 2>&1)"; RC=$?
rc_is 0 "exported GIT_DIR does not misroute _wt_assert_worktree"

print -r -- "H. _wt_clean"
setup
run "$REPO" wt c1
D="$HOME/Code/Org/repo-c1"
run "$REPO" _wt_clean "$D"
rc_is 0 "clean worktree returns 0"

print -r -- "wip" > "$D/dirty.txt"
run "$REPO" _wt_clean "$D"
rc_is 1 "untracked file returns 1"

# Config must not be able to hide it.
git -C "$D" config status.showUntrackedFiles no
run "$REPO" _wt_clean "$D"
rc_is 1 "status.showUntrackedFiles=no still returns dirty"
git -C "$D" config --unset status.showUntrackedFiles

# An exported GIT_WORK_TREE pointing at a clean decoy must not read as clean.
mkdir -p "$ROOTTMP/decoy-clean"
OUT="$(cd "$REPO" && source "$FUNCS" && GIT_WORK_TREE="$ROOTTMP/decoy-clean" _wt_clean "$D" 2>&1)"; RC=$?
rc_is 1 "exported GIT_WORK_TREE does not make a dirty worktree read clean"

# GIT_INDEX_FILE is a routing variable too. Pin the result to 1 (dirty), not
# merely "nonzero": without the routing clearance git exits 128 on the empty
# alternate index, _wt_clean returns 2 (unknown), and a nonzero-accepting
# assertion would pass on exactly the failure it exists to catch.
: > "$ROOTTMP/empty-index"
OUT="$(cd "$REPO" && source "$FUNCS" && GIT_INDEX_FILE="$ROOTTMP/empty-index" _wt_clean "$D" 2>&1)"; RC=$?
rc_is 1 "exported GIT_INDEX_FILE does not make a dirty worktree read clean"

# Submodule config must not hide a dirty submodule.
setup
git init -q -b main "$ROOTTMP/sub"
git -C "$ROOTTMP/sub" commit -q --allow-empty -m init
git -C "$REPO" -c protocol.file.allow=always submodule add -q "$ROOTTMP/sub" sub 2>/dev/null
git -C "$REPO" commit -q -m addsub
run "$REPO" wt c2
D2="$HOME/Code/Org/repo-c2"
git -C "$D2" -c protocol.file.allow=always submodule update -q --init 2>/dev/null
print -r -- "wip" > "$D2/sub/dirty.txt"
git -C "$D2" config diff.ignoreSubmodules all
run "$REPO" _wt_clean "$D2"
rc_is 1 "diff.ignoreSubmodules=all does not hide a dirty submodule"

# Unreadable state is neither clean nor dirty.
setup
run "$REPO" wt c1
D="$HOME/Code/Org/repo-c1"
print -r -- "garbage" > "$REPO/.git/worktrees/repo-c1/index"
run "$REPO" _wt_clean "$D"
rc_is 2 "corrupt index returns 2 (unknown), not 0"

print -r -- "I. locking"
setup
CD="$REPO/.git"
run "$REPO" _wt_lock "$CD" slug1
rc_is 0 "lock acquires"
[[ -f "$REPO/.git/wt-locks/slug1.lock" ]] && _pass "lock file is created" || _fail "lock file is created"

# Held by another process -> refused.
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_lock "$CD" slug2 && \
        zsh -c "source '$FUNCS'; _wt_lock '$CD' slug2" 2>&1)"; RC=$?
has "another lifecycle command" "a lock held by another process is refused"

# Persistent-shell release: acquire and unlock in ONE shell, then have a SEPARATE
# process acquire. This is the regression test for the explicit-unlock rule —
# without `zsystem flock -u` the fd stays open here and the child is refused.
# It must cross a process boundary: fcntl locks are per-process, so a same-shell
# reacquisition succeeds whether or not the first was ever released.
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_lock "$CD" slug3 && _wt_unlock && \
        zsh -c "source '$FUNCS'; _wt_lock '$CD' slug3 && print RELEASED")"
eq "$OUT" "RELEASED" "explicit unlock releases the lock for other processes"

# A holder killed with SIGKILL leaves nothing behind: the kernel releases it.
zsh -c "source '$FUNCS'; _wt_lock '$CD' slug5 && kill -9 \$\$" 2>/dev/null
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_lock "$CD" slug5 && print OK)"; RC=$?
eq "$OUT" "OK" "a SIGKILLed holder's lock is acquirable with no manual cleanup"

# Module missing -> refuse rather than run unlocked.
OUT="$(cd "$REPO" && source "$FUNCS" && \
        zmodload() { return 1 } && _wt_lock "$CD" slug4 2>&1)"; RC=$?
rc_is 1 "missing zsh/system refuses instead of running unlocked"

# --- command-level locking (spec §11.5) -------------------------------------
# Everything above tests the helpers in isolation; nothing above drives a
# *command* under contention. That gap was structural, not accidental: see the
# runp() comment. These use runp/other_process_can_lock so the descriptor's
# fate is actually observable.

# 1) A lock held by another process makes every lifecycle command refuse and
#    name the slug. Held here in the test shell, contended from run()'s
#    subshell — a different process, which is the only kind fcntl locks exclude.
#    The target is created first: `wt-prepare` refuses an absent directory BEFORE
#    it reaches the lock, so an empty fixture would produce the wrong refusal and
#    prove nothing about contention.
setup
CD="$REPO/.git"
run "$REPO" wt z1
rc_is 0 "the contention fixture's target is created"
source "$FUNCS"
_wt_lock "$CD" z1 >/dev/null 2>&1; RC=$?
rc_is 0 "the test shell takes the target lock directly"
run "$REPO" wt z1
rc_is 1 "wt refuses while another process holds the target lock"
has "another lifecycle command is working on 'z1'" "the refusal names the busy slug"
run "$REPO" wt-prepare z1
rc_is 1 "wt-prepare refuses on the same held lock"
has "another lifecycle command is working on 'z1'" "wt-prepare's refusal names the slug"
run "$REPO" wt-rm z1
rc_is 1 "wt-rm refuses on the same held lock"
has "another lifecycle command is working on 'z1'" "wt-rm's refusal names the slug"
[[ -d "$HOME/Code/Org/repo-z1" ]] && _pass "the refused wt-rm removed nothing" \
                                  || _fail "the refused wt-rm removed nothing"
_wt_unlock

# z5: wt-rm decides between its two paths only under the lock, so a recovery
# candidate is refused while another lifecycle command holds the target.
setup
CD="$REPO/.git"
run "$REPO" wt z5
rm -rf "$HOME/Code/Org/repo-z5"
source "$FUNCS"
_wt_lock "$CD" z5 >/dev/null 2>&1
run "$REPO" wt-rm z5
rc_is 1 "z5 wt-rm refuses a recovery candidate while the lock is held"
has "another lifecycle command is working on 'z5'" "z5 the refusal is the lock's"
_wt_unlock
run "$REPO" git worktree list --porcelain
has "$HOME/Code/Org/repo-z5" "z5 the registration survives the refused recovery"

# 2) Release after a SUCCESSFUL command, observed from the shell that ran it.
setup
CD="$REPO/.git"
runp "$REPO" wt z2
rc_is 0 "wt succeeds when driven in the test shell's own process"
eq "$(other_process_can_lock "$CD" z2)" "RELEASED" \
   "a completed wt leaves no lock behind in the shell that ran it"

# 3) Release after a FAILED command — spec §11.5, "the lock is released after a
#    failed command, so retry is not blocked". The failure has to happen INSIDE
#    the locked block, so an untracked-but-executable hook is used: `wt` takes
#    the lock, then refuses at pre-validation.
setup
CD="$REPO/.git"
print -r -- '#!/bin/sh
exit 0' > "$REPO/.worktreehook"
chmod +x "$REPO/.worktreehook"          # executable on disk, but untracked: invalid
runp "$REPO" wt z3
rc_is 1 "wt fails inside the locked block"
eq "$(other_process_can_lock "$CD" z3)" "RELEASED" \
   "the lock is released after a failed wt, so a retry is not blocked"

setup
CD="$REPO/.git"
runp "$REPO" wt z4
print -r -- "wip" > "$HOME/Code/Org/repo-z4/dirty.txt"
runp "$REPO" wt-rm z4
rc_is 1 "wt-rm fails inside the locked block"
eq "$(other_process_can_lock "$CD" z4)" "RELEASED" \
   "the lock is released after a failed wt-rm, so a retry is not blocked"

# 4) Real SIGINT (spec §9.4). No INT/TERM trap exists — see the interruption
#    note beside _wt_unlock in dot_config/zsh/functions for why one was removed.
#    What is guaranteed instead is that the interrupt unwinds the whole command,
#    and that the kernel releases the lock along with the shell it takes down.
#
#    The setup hook does the killing because it is the only place that can time
#    the signal to land INSIDE the command. It targets one pid — the probe shell
#    — never the process group, which would take the harness down with it (spec
#    §11.7). Every assertion is then made out here, from state the child cannot
#    fabricate.
#
#    HONEST LIMIT — this covers the non-interactive case only. It proves the
#    interrupt stops the work and that a shell the interrupt kills leaves no
#    lock behind. It cannot reproduce the INTERACTIVE case, where the shell
#    survives its own Ctrl-C and keeps the lock descriptor open: the harness
#    cannot host an interactive shell, and nothing below should be read as
#    covering it. That retention is an accepted, documented cost (spec §9.4),
#    not a tested property.
setup
CD="$REPO/.git"
cat > "$ROOTTMP/int-probe.zsh" <<'PROBE'
source "$1"
export TEST_SIGTARGET=$$          # the hook signals THIS shell, by pid
wt "$2" >/dev/null 2>&1
print -r -- "SURVIVED"
PROBE
# Control, run first and with no signalling hook committed yet: the probe must
# reach its last line unaided. Without this, "SURVIVED is absent" below would be
# satisfied just as well by a probe that never ran at all.
: > "$DLOG"
OUT="$(cd "$REPO" && zsh "$ROOTTMP/int-probe.zsh" "$FUNCS" z5c 2>&1)"; RC=$?
has "SURVIVED" "control: an uninterrupted wt lets the probe shell reach its last line"
dlogged "--worktree $REPO $HOME/Code/Org/repo-z5c" "control: the uninterrupted wt reaches dev"

mkhook "$REPO" '#!/bin/sh
[ "$1" = setup ] && kill -INT "$TEST_SIGTARGET"
exit 0'
: > "$DLOG"
OUT="$(cd "$REPO" && zsh "$ROOTTMP/int-probe.zsh" "$FUNCS" z5 2>&1)"; RC=$?
rc_is 130 "a real SIGINT during wt unwinds the command and the shell running it"
hasnt "SURVIVED" "the interrupted shell does not carry on past the command"
dunlogged "--worktree $REPO $HOME/Code/Org/repo-z5" "the interrupted wt never reached dev"
eq "$(other_process_can_lock "$CD" z5)" "RELEASED" \
   "the interrupted shell's death releases the lock, so a retry is not blocked"

print -r -- "J. hook validation"
setup
run "$REPO" _wt_hook_check "$REPO"
rc_is 2 "absent hook reports not-opted-in"

setup
mkhook "$REPO" '#!/bin/sh
exit 0'
run "$REPO" _wt_hook_check "$REPO"
rc_is 0 "tracked 100755 regular executable is valid"

setup
print -r -- '#!/bin/sh' > "$REPO/.worktreehook"; chmod +x "$REPO/.worktreehook"
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "untracked hook is refused"

setup
print -r -- '#!/bin/sh' > "$REPO/.worktreehook"
git -C "$REPO" add .worktreehook >/dev/null; git -C "$REPO" commit -q -m h
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "100644 hook is refused"
has "chmod=+x" "100644 refusal gives the repair command"

setup
ln -s /bin/echo "$REPO/.worktreehook"
git -C "$REPO" add .worktreehook >/dev/null; git -C "$REPO" commit -q -m h
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "tracked symlink hook is refused"

setup
mkhook "$REPO" '#!/bin/sh
exit 0'
rm "$REPO/.worktreehook"; ln -s /bin/echo "$REPO/.worktreehook"
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "index-100755 replaced locally by a symlink is refused"

setup
mkhook "$REPO" '#!/bin/sh
exit 0'
chmod -x "$REPO/.worktreehook"
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "index-100755 without the working-tree exec bit is refused"

# Selecting stage 0 specifically is what rejects a conflicted hook, which has
# no stage-0 entry. Construct a real merge conflict rather than staging by
# hand, so the fixture depends on Git's own conflict semantics, not on this
# test's assumptions about them.
setup
mkhook "$REPO" '#!/bin/sh
exit 0'
git -C "$REPO" checkout -q -b feature
print -r -- '#!/bin/sh
exit 1' > "$REPO/.worktreehook"
git -C "$REPO" commit -q -am "feature change"
git -C "$REPO" checkout -q main
print -r -- '#!/bin/sh
exit 2' > "$REPO/.worktreehook"
git -C "$REPO" commit -q -am "main change"
git -C "$REPO" merge --no-edit feature >/dev/null 2>&1
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "conflicted hook (no stage-0 entry) is refused"
has "unresolved conflict" "conflicted-hook refusal names the conflict"
# Guard the guard: if Git ever stopped leaving this path with no stage-0 entry
# during a conflict, the assertions above would start testing nothing. Fail
# loudly instead of silently validating an already-resolved file.
STAGE0="$(git -C "$REPO" ls-files --stage -- .worktreehook | awk '$3 == 0 { print $1 }')"
eq "$STAGE0" "" "fixture genuinely leaves .worktreehook with no stage-0 entry"

# Fails CLOSED when the index cannot be read — two variants, because no single
# fixture proves both halves at once.
#
# Variant 1: the hook is absent from the working tree too. Without the `rc`
# gate, ls-files's failure leaves `raw` empty with nothing on disk to fall
# back on, so the function would misread this as "not opted in" (2) instead
# of refusing. This is the fixture where `rc_is 1` alone is meaningful:
# removing the gate flips this exact assertion.
setup
print -r -- "garbage" > "$REPO/.git/index"
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "unreadable index with no on-disk hook is refused, not read as not-opted-in"
has "cannot read the index" "the refusal says the index state is unknown"

# Variant 2: the hook is tracked, committed, and still present on disk when
# the index is corrupted. Here `rc_is 1` cannot discriminate on its own —
# without the gate the function still returns 1, just via the "untracked"
# fallback path, because the on-disk file survives the index corruption. What
# this fixture proves is the *message*: only the gate produces "cannot read
# the index"; the fallback path names the wrong reason.
setup
mkhook "$REPO" '#!/bin/sh
exit 0'
print -r -- "garbage" > "$REPO/.git/index"
run "$REPO" _wt_hook_check "$REPO"
rc_is 1 "unreadable index with a tracked hook on disk is still refused"
has "cannot read the index" "the refusal names the index as the reason, not 'untracked'"

print -r -- "K. hook execution"
setup
mkhook "$REPO" '#!/bin/sh
printf "%s|%s|%s|%s|%s|%s\n" "$1" "$(pwd)" "$WT_MAIN" "$WT_WORKTREE" "$WT_BRANCH" "$WT_SLUG" > "$WT_MAIN/hook.out"
read line || line="(no stdin)"
printf "stdin=%s\n" "$line" >> "$WT_MAIN/hook.out"
echo "to-stdout"; echo "to-stderr" >&2
exit 0'
# `</dev/null` is mandatory, not tidiness: this hook blocks in `read` until its
# stdin yields a line or EOF, and `wt` deliberately hands the hook the caller's
# stdin. Run the suite with stdin on a tty or an open pipe — which is what an
# unattended runner or `foo | zsh wt-functions.test.sh` gives it — and this call
# hangs forever. The stdin-inheritance assertion is unaffected: it is proven by
# the explicit `print -r -- "fed" | _wt_hook_run` below, whose hook.out record
# overwrites this one.
run "$REPO" wt k1 </dev/null
OUT="$(cd "$REPO" && source "$FUNCS" && \
  print -r -- "fed" | _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k1" "k1" "k1" setup 2>&1)"; RC=$?
rc_is 0 "successful hook returns 0"
has "to-stdout" "hook stdout reaches the caller"
has "to-stderr" "hook stderr reaches the caller"
REC="$(<"$REPO/hook.out")"
[[ "$REC" == "setup|$HOME/Code/Org/repo-k1|$REPO|$HOME/Code/Org/repo-k1|k1|k1"* ]] \
  && _pass "verb, cwd and WT_* are correct" || _fail "verb, cwd and WT_* are correct"
# The cwd check above proves `cd "$wt"` landed in the right place; it does not by
# itself prove WT_WORKTREE holds the right value — a bug that set WT_WORKTREE
# wrong while cd still worked would pass it undetected. Isolate the field and
# compare it exactly, independent of the cwd check.
FIELDS=( "${(@s:|:)${REC%%$'\n'*}}" )
eq "${FIELDS[4]}" "$HOME/Code/Org/repo-k1" "WT_WORKTREE holds the correct absolute worktree path"
[[ "$REC" == *"stdin=fed"* ]] && _pass "stdin is inherited" || _fail "stdin is inherited"

setup
mkhook "$REPO" '#!/bin/sh
exit 3'
run "$REPO" wt k2
run "$REPO" _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k2" k2 k2 setup
rc_is 1 "hook exit 3 is normalized to 1"
has "exited 3" "the hook's real exit status is reported, not returned"

setup
run "$REPO" wt k3
run "$REPO" _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k3" k3 k3 setup
rc_is 0 "absent hook is a successful no-op"

# The hook runs inside a subshell: a variable it sets must not leak into the
# caller. This proves subshell isolation — it does NOT by itself prove the hook
# is executed rather than sourced, since sourcing *inside* the same subshell
# would isolate LEAKED identically. See the shebang-honoring assertion below
# for the property that actually distinguishes execution from sourcing.
setup
mkhook "$REPO" '#!/bin/sh
LEAKED=yes
exit 0'
run "$REPO" wt k4
OUT="$(cd "$REPO" && source "$FUNCS" && \
  _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k4" k4 k4 setup >/dev/null 2>&1; print -r -- "${LEAKED:-unset}")"
eq "$OUT" "unset" "hook's variables don't leak into the caller (subshell isolation)"

# The hook must be executed as a process, never sourced, so its own shebang
# selects the interpreter — the property spec §11.1 requires ("Shebang:
# honored; hook is not sourced"), and what makes the protocol stack-agnostic
# (a project's hook can be Python, .NET, anything with a shebang). A hook
# body zsh cannot parse is the only fixture that can tell "executed" and
# "sourced inside the isolating subshell" apart: `source` hands zsh's own
# parser this file, so non-zsh syntax either errors out or is silently
# misparsed, and the marker is never written; `exec` hands it to python3,
# which writes the marker normally.
if command -v python3 >/dev/null 2>&1; then
  setup
  mkhook "$REPO" '#!/usr/bin/env python3
open("py.marker", "w").close()'
  run "$REPO" wt k5
  run "$REPO" _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k5" k5 k5 setup
  [[ -f "$HOME/Code/Org/repo-k5/py.marker" ]] \
    && _pass "shebang is honored: a python3 hook runs, it is not parsed as zsh" \
    || _fail "shebang is honored: a python3 hook runs, it is not parsed as zsh"
else
  print -r -- "  SKIP: shebang-honored assertion — python3 not found on PATH (not counted as pass or fail)"
fi

# The operative gate: `_wt_hook_run` re-validates immediately before executing,
# not merely at some earlier pre-flight (see the comment above its definition).
# Nothing above feeds it an invalid hook, so that re-validation is unproven on
# `_wt_hook_run` itself — a `case` arm swap that let an invalid result fall
# through to execution would go undetected by rc_is alone if the hook's exit
# code still happened to be nonzero. The marker-absence check is what actually
# proves the hook was never reached: `rc_is 1` alone is satisfied even by a bug
# that executes the hook and then returns 1 regardless.
#
# The invalid fixture must be executable on disk: a hook the kernel itself
# refuses to exec (e.g. missing the working-tree +x bit) would leave the marker
# absent even with the gate removed, proving nothing about the gate itself.
# Untracked-but-executable is invalid (section J) yet the kernel would happily
# run it, so only the gate stands between it and execution.
setup
print -r -- '#!/bin/sh
: > "$WT_MAIN/should-not-run.marker"
exit 0' > "$REPO/.worktreehook"
chmod +x "$REPO/.worktreehook"          # executable on disk, but untracked: invalid
run "$REPO" wt k6
run "$REPO" _wt_hook_run "$REPO" "$HOME/Code/Org/repo-k6" k6 k6 setup
rc_is 1 "invalid hook (untracked, though executable on disk) is refused"
[[ -f "$REPO/should-not-run.marker" ]] \
  && _fail "the operative gate blocks execution, not just the return code" \
  || _pass "the operative gate blocks execution, not just the return code"

# --- trust boundary (spec §11.1, Goal 3) ------------------------------------
# "Hook present only in the target branch: never executed" and "Primary-worktree
# hook used even when the target is another branch" are the security guarantee
# of the whole design, and every other fixture in sections J/K runs
# `mkhook "$REPO"` BEFORE branching — so the target worktree always carries a
# byte-identical copy and "which copy ran" is unfalsifiable. Pointing
# _wt_hook_run at "$wt/.worktreehook" passes all of them. These two fixtures put
# the two copies in different places, and each carries a guard asserting the
# split is real, so neither can decay into a fixture that proves nothing.

# 1) Hook committed on the TARGET branch only. The primary never opted in, so
#    nothing may run — a feature branch cannot introduce code that `wt` executes.
setup
git -C "$REPO" checkout -q -b t1
print -r -- '#!/bin/sh
: > "$WT_MAIN/target-branch-hook-ran.marker"
exit 0' > "$REPO/.worktreehook"
chmod +x "$REPO/.worktreehook"
git -C "$REPO" add --chmod=+x .worktreehook >/dev/null
git -C "$REPO" commit -q -m "hook on the target branch only"
git -C "$REPO" checkout -q main         # the primary loses the file with the branch
[[ -e "$REPO/.worktreehook" || -L "$REPO/.worktreehook" ]] \
  && _fail "fixture guard: the primary genuinely carries no hook" \
  || _pass "fixture guard: the primary genuinely carries no hook"
run "$REPO" wt t1
rc_is 0 "a worktree for a branch carrying its own hook is still created"
[[ -x "$HOME/Code/Org/repo-t1/.worktreehook" ]] \
  && _pass "fixture guard: the target worktree genuinely carries an executable hook" \
  || _fail "fixture guard: the target worktree genuinely carries an executable hook"
[[ -f "$REPO/target-branch-hook-ran.marker" ]] \
  && _fail "a hook present only in the target branch is never executed by wt" \
  || _pass "a hook present only in the target branch is never executed by wt"
run "$REPO" _wt_hook_run "$REPO" "$HOME/Code/Org/repo-t1" t1 t1 setup
rc_is 0 "_wt_hook_run treats a target-only hook as not-opted-in, a successful no-op"
[[ -f "$REPO/target-branch-hook-ran.marker" ]] \
  && _fail "a direct _wt_hook_run does not execute the target-only hook either" \
  || _pass "a direct _wt_hook_run does not execute the target-only hook either"

# 2) Hook on the PRIMARY only, with the target branched BEFORE the hook commit,
#    so the target's tree cannot contain it. The primary's copy must still run.
setup
git -C "$REPO" branch t2                # branched before the hook exists
mkhook "$REPO" '#!/bin/sh
: > "$WT_MAIN/primary-hook-ran-$WT_SLUG"
exit 0'
run "$REPO" wt t2
rc_is 0 "a worktree for a branch predating the hook is created and prepared"
[[ -e "$HOME/Code/Org/repo-t2/.worktreehook" || -L "$HOME/Code/Org/repo-t2/.worktreehook" ]] \
  && _fail "fixture guard: the target branch genuinely lacks the hook" \
  || _pass "fixture guard: the target branch genuinely lacks the hook"
[[ -f "$REPO/primary-hook-ran-t2" ]] \
  && _pass "the primary worktree's hook runs even when the target branch lacks it" \
  || _fail "the primary worktree's hook runs even when the target branch lacks it"

print -r -- "L. manifest validation"
setup
run "$REPO" wt m1
D="$HOME/Code/Org/repo-m1"
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_manifest "$REPO" "$D" && print -r -- "${_WT_CARRY[*]}")"
eq "$OUT" "a.env" "a missing destination is carried"

print -r -- "A" > "$D/a.env"
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_manifest "$REPO" "$D" && print -r -- "${#_WT_CARRY[@]}")"
eq "$OUT" "0" "an existing destination is filtered out"

for bad in "/etc/passwd" "~/x" "../outside" "a/../../b"; do
  print -r -- "$bad" > "$REPO/.worktreeinclude"
  run "$REPO" _wt_manifest "$REPO" "$D"
  rc_is 1 "unsafe entry '$bad' is refused"
done

# Symlinked SOURCE parent.
setup
run "$REPO" wt m2; D="$HOME/Code/Org/repo-m2"
mkdir -p "$ROOTTMP/outside"; print -r -- "S" > "$ROOTTMP/outside/s.env"
ln -s "$ROOTTMP/outside" "$REPO/linked"
print -r -- "linked/s.env" > "$REPO/.worktreeinclude"
run "$REPO" _wt_manifest "$REPO" "$D"
rc_is 1 "symlinked source parent is refused"

# Symlinked FINAL source component: dereferenced on read, so it escapes too.
setup
run "$REPO" wt m3; D="$HOME/Code/Org/repo-m3"
mkdir -p "$ROOTTMP/outdir"; print -r -- "X" > "$ROOTTMP/outdir/x"
ln -s "$ROOTTMP/outdir" "$REPO/final"
print -r -- "final" > "$REPO/.worktreeinclude"
run "$REPO" _wt_manifest "$REPO" "$D"
rc_is 1 "symlinked final source component is refused"

# Symlinked DESTINATION parent.
setup
run "$REPO" wt m4; D="$HOME/Code/Org/repo-m4"
mkdir -p "$ROOTTMP/dst"; mkdir -p "$REPO/cfg"; print -r -- "C" > "$REPO/cfg/c.env"
ln -s "$ROOTTMP/dst" "$D/cfg"
print -r -- "cfg/c.env" > "$REPO/.worktreeinclude"
run "$REPO" _wt_manifest "$REPO" "$D"
rc_is 1 "symlinked destination parent is refused"

# A final DESTINATION symlink is allowed — but only because it is filtered out as
# already-present, never followed and never written through.
setup
run "$REPO" wt m6; D="$HOME/Code/Org/repo-m6"
mkdir -p "$ROOTTMP/elsewhere"; print -r -- "UNTOUCHED" > "$ROOTTMP/elsewhere/t.env"
print -r -- "SOURCE" > "$REPO/t.env"
ln -s "$ROOTTMP/elsewhere/t.env" "$D/t.env"
print -r -- "t.env" > "$REPO/.worktreeinclude"
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_manifest "$REPO" "$D" && print -r -- "${#_WT_CARRY[@]}")"
eq "$OUT" "0" "an existing final destination symlink is filtered, not carried"
# End to end, because BSD `cp -pR` writes THROUGH an existing destination symlink, to a
# file or a directory. The present-entry filter above is the only thing standing
# between a symlinked destination and a write outside the worktree, so the copy itself
# is run and the symlink's target checked. (A check on _wt_manifest alone passes
# whether or not _wt_do_prepare honours the filter.)
run "$REPO" wt-prepare m6
rc_is 0 "prepare over a destination symlink succeeds"
eq "$(<"$ROOTTMP/elsewhere/t.env")" "UNTOUCHED" "prepare never writes through a destination symlink"
[[ -L "$D/t.env" ]] && _pass "the destination symlink is left in place" || _fail "the destination symlink is left in place"

# Missing source warns and continues.
setup
run "$REPO" wt m5; D="$HOME/Code/Org/repo-m5"
printf 'gone.env\nthere.env\n' > "$REPO/.worktreeinclude"; print -r -- "T" > "$REPO/there.env"
OUT="$(cd "$REPO" && source "$FUNCS" && _wt_manifest "$REPO" "$D" 2>&1 && print -r -- "carry=${_WT_CARRY[*]}")"
has "gone.env" "missing source is reported"
has "carry=there.env" "the remaining entry is still carried"

print -r -- "M. wt-prepare"
setup
run "$REPO" wt-prepare nope
rc_is 1 "absent target is refused"
has "does not exist" "absent target error is specific"

setup
run "$REPO" wt n1
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
: > "$HLOG"; : > "$DLOG"
run "$REPO" wt-prepare n1
rc_is 0 "prepare succeeds"
[[ -f "$HOME/Code/Org/repo-n1/a.env" ]] && _pass "missing file is copied" || _fail "missing file is copied"
# Assert both logs are EMPTY. A needle-based `hunlogged` would be vacuous here: the
# stubs log their argv, and the question is whether either ran at all.
[[ -s "$HLOG" || -s "$DLOG" ]] && _fail "prepare makes no multiplexer calls" \
                               || _pass "prepare makes no multiplexer calls"

print -r -- "LOCAL" > "$HOME/Code/Org/repo-n1/a.env"
run "$REPO" wt-prepare n1
rc_is 0 "repeat prepare succeeds"
eq "$(<"$HOME/Code/Org/repo-n1/a.env")" "LOCAL" "existing destination is left byte-identical"

# An entry named -h must be copied, not parsed as an option.
setup
run "$REPO" wt n2
print -r -- "-h" > "$REPO/.worktreeinclude"; print -r -- "DASH" > "$REPO/-h"
run "$REPO" wt-prepare n2
rc_is 0 "an entry named -h is copied, not parsed as an option"
eq "$(<"$HOME/Code/Org/repo-n2/-h")" "DASH" "the -h entry's contents actually arrived"

# CP2: a failed copy aborts prepare before the setup hook.
setup
run "$REPO" wt n3
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
mkhook "$REPO" '#!/bin/sh
touch "$WT_MAIN/setup-ran"; exit 0'
chmod 000 "$REPO/a.env"
run "$REPO" wt-prepare n3
chmod 600 "$REPO/a.env"
rc_is 1 "CP2 a failed copy fails prepare"
[[ -f "$REPO/setup-ran" ]] && _fail "CP2 setup is skipped after a copy failure" \
                           || _pass "CP2 setup is skipped after a copy failure"

# CP3 (review focus 4): modes survive, and a directory entry arrives whole.
setup
printf 'config/master.key\nsecrets.d\n' > "$REPO/.worktreeinclude"
mkdir -p "$REPO/config" "$REPO/secrets.d/inner"
print -r -- "KEY" > "$REPO/config/master.key"; chmod 600 "$REPO/config/master.key"
print -r -- "IN" > "$REPO/secrets.d/inner/x.env"; chmod 640 "$REPO/secrets.d/inner/x.env"
run "$REPO" wt cp3
rc_is 0 "CP3 a nested file and a directory entry are carried"
eq "$(stat -f %Lp "$HOME/Code/Org/repo-cp3/config/master.key")" "600" "CP3 master.key keeps mode 600"
eq "$(<"$HOME/Code/Org/repo-cp3/secrets.d/inner/x.env")" "IN" "CP3 the directory's nested file arrived"
eq "$(stat -f %Lp "$HOME/Code/Org/repo-cp3/secrets.d/inner/x.env")" "640" "CP3 nested modes survive"

# CP5: overlapping entries carry once; the second never nests a duplicate inside the first.
setup
printf 'secrets.d\nsecrets.d/inner\n' > "$REPO/.worktreeinclude"
mkdir -p "$REPO/secrets.d/inner"
print -r -- "IN" > "$REPO/secrets.d/inner/x.env"
run "$REPO" wt cp5
rc_is 0 "CP5 overlapping entries are carried"
[[ -f "$HOME/Code/Org/repo-cp5/secrets.d/inner/x.env" ]] && _pass "CP5 the nested file arrived" \
                                                         || _fail "CP5 the nested file arrived"
[[ -e "$HOME/Code/Org/repo-cp5/secrets.d/inner/inner" ]] && _fail "CP5 no duplicate nests inside the first copy" \
                                                         || _pass "CP5 no duplicate nests inside the first copy"

# CP4: a partly copied directory entry is removed, so the recovery run copies it again.
setup
run "$REPO" wt cp4
printf 'secrets.d\n' > "$REPO/.worktreeinclude"
mkdir -p "$REPO/secrets.d"
print -r -- "AA" > "$REPO/secrets.d/a.env"
print -r -- "BB" > "$REPO/secrets.d/b.env"
chmod 000 "$REPO/secrets.d/b.env"
run "$REPO" wt-prepare cp4
chmod 600 "$REPO/secrets.d/b.env"
rc_is 1 "CP4 a partly failed directory copy fails prepare"
[[ -e "$HOME/Code/Org/repo-cp4/secrets.d" ]] && _fail "CP4 the partial copy is removed" \
                                             || _pass "CP4 the partial copy is removed"
run "$REPO" wt-prepare cp4
rc_is 0 "CP4 the recovery run succeeds"
eq "$(<"$HOME/Code/Org/repo-cp4/secrets.d/a.env" 2>/dev/null)" "AA" "CP4 the readable file arrived on recovery"
eq "$(<"$HOME/Code/Org/repo-cp4/secrets.d/b.env" 2>/dev/null)" "BB" "CP4 the formerly unreadable file arrived on recovery"

# Setup failure is reported with both recovery steps, branch name quoted.
setup
run "$REPO" 'wt' 'x&y'
mkhook "$REPO" '#!/bin/sh
exit 7'
run "$REPO" wt-prepare 'x&y'
rc_is 1 "setup failure fails prepare"
has "wt-prepare 'x&y'" "recovery message quotes a hostile branch name"
has "wt 'x&y'" "recovery message includes the reopening step"

# The hook-invalid bail-out must actually block copying, not just return
# nonzero: section J already proves _wt_hook_check rejects an untracked-but-
# executable hook; this proves _wt_do_prepare acts on that rejection instead
# of copying first, so a misconfigured repository changes nothing. Untracked-
# but-executable, not chmod -x: a non-executable hook would be refused by the
# kernel regardless, which would mask whether the software gate did the work
# — the same trap called out in section K's operative-gate comment.
setup
run "$REPO" wt n4
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
print -r -- '#!/bin/sh
exit 0' > "$REPO/.worktreehook"
chmod +x "$REPO/.worktreehook"          # executable on disk, but untracked: invalid
run "$REPO" wt-prepare n4
rc_is 1 "invalid hook aborts prepare before copying"
[[ -f "$HOME/Code/Org/repo-n4/a.env" ]] \
  && _fail "manifest file is not copied when the hook is invalid" \
  || _pass "manifest file is not copied when the hook is invalid"
has "wt-prepare n4 && wt n4" "recovery message names both steps"

# Spec §11.3 wants "no multiplexer calls, *including with an active session*". The
# n1 fixture above runs with no Herdr session at all, which is the easy half: a
# regression that closed or focused the workspace would plausibly guard on it
# existing first, and would sail past it. This is the half that matters — wt-prepare
# is documented as safe to run against a live workspace.
setup
run "$REPO" wt n7
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
mkhook "$REPO" '#!/bin/sh
exit 0'
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wn7\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-n7\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"; : > "$DLOG"
run "$REPO" wt-prepare n7
rc_is 0 "prepare succeeds against an active workspace"
[[ -f "$HOME/Code/Org/repo-n7/a.env" ]] && _pass "prepare still copies with a workspace live" \
                                        || _fail "prepare still copies with a workspace live"
[[ -s "$HLOG" || -s "$DLOG" ]] && _fail "prepare makes no multiplexer calls even with an active workspace" \
                               || _pass "prepare makes no multiplexer calls even with an active workspace"

print -r -- "N. wt creation paths"
# Invalid hook must leave NOTHING behind.
setup
print -r -- '#!/bin/sh' > "$REPO/.worktreehook"; chmod +x "$REPO/.worktreehook"   # untracked
run "$REPO" wt o1
rc_is 1 "invalid hook refuses creation"
[[ -d "$HOME/Code/Org/repo-o1" ]] && _fail "no worktree is created" || _pass "no worktree is created"
run "$REPO" git branch --list o1
eq "$OUT" "" "no branch is created"

# Existing local branch, no worktree: same pre-validation, prepare and dev gating.
setup
git -C "$REPO" branch o2
mkhook "$REPO" '#!/bin/sh
touch "$WT_MAIN/setup-$WT_BRANCH"; exit 0'
: > "$DLOG"
run "$REPO" wt o2
rc_is 0 "creating a worktree for an existing branch succeeds"
[[ -f "$REPO/setup-o2" ]] && _pass "setup runs on the existing-branch path" || _fail "setup runs on the existing-branch path"
dlogged "--worktree $REPO $HOME/Code/Org/repo-o2" "dev is launched after preparation"

setup
git -C "$REPO" branch o3
run "$REPO" wt o3 main
rc_is 1 "start-point with an existing branch is refused"

# Setup failure gates dev.
setup
mkhook "$REPO" '#!/bin/sh
exit 5'
: > "$DLOG"
run "$REPO" wt o4
rc_is 1 "setup failure fails wt"
dunlogged "--worktree" "dev is not launched after a setup failure"
[[ -d "$HOME/Code/Org/repo-o4" ]] && _pass "worktree is preserved" || _fail "worktree is preserved"

# Reopening (spec §7.4, §11.3 "Reopening calls dev with no copy and no setup").
# Nothing else in the suite reopens an existing worktree at all, so a regression
# that re-ran a project's setup hook on every `wt <branch>` would ship green —
# and for an adopting repository that means re-provisioning databases and ports
# on every return to a checkout.
#
# Both side effects are made observable by DELETING their traces after creation:
# a re-run setup recreates the marker, and a re-run copy restores the removed
# a.env. Checking the logs alone would not distinguish "did not copy" from
# "copied over an identical file".
setup
mkhook "$REPO" '#!/bin/sh
: > "$WT_MAIN/setup-ran-$WT_SLUG"
exit 0'
print -r -- "a.env" > "$REPO/.worktreeinclude"; print -r -- "A" > "$REPO/a.env"
run "$REPO" wt o5
rc_is 0 "the worktree is created and prepared once"
[[ -f "$REPO/setup-ran-o5" ]] && _pass "creation ran setup" || _fail "creation ran setup"
[[ -f "$HOME/Code/Org/repo-o5/a.env" ]] && _pass "creation copied the manifest entry" \
                                        || _fail "creation copied the manifest entry"
rm "$REPO/setup-ran-o5" "$HOME/Code/Org/repo-o5/a.env"
: > "$DLOG"
run "$REPO" wt o5                        # reopen
rc_is 0 "reopening an existing worktree succeeds"
has "reopening" "the reopen path is announced"
[[ -f "$REPO/setup-ran-o5" ]] && _fail "reopening does not re-run setup" \
                              || _pass "reopening does not re-run setup"
[[ -f "$HOME/Code/Org/repo-o5/a.env" ]] && _fail "reopening does not re-copy the manifest" \
                                        || _pass "reopening does not re-copy the manifest"
dlogged "--worktree $REPO $HOME/Code/Org/repo-o5" "reopening still hands off to dev"

# Locked at creation (spec §3): a failed setup never reaches dev, which used to be the
# only place the lock was applied.
setup
mkhook "$REPO" '#!/bin/sh
exit 5'
run "$REPO" wt lk1
rc_is 1 "LK1 a failed setup fails wt"
eq "$(lock_reason_of "$HOME/Code/Org/repo-lk1")" "wt-managed; remove with command wt-rm" \
  "LK1 a new branch's worktree is locked from creation"

setup
git -C "$REPO" branch lk2
mkhook "$REPO" '#!/bin/sh
exit 5'
run "$REPO" wt lk2
eq "$(lock_reason_of "$HOME/Code/Org/repo-lk2")" "wt-managed; remove with command wt-rm" \
  "LK2 an existing branch's new worktree is locked from creation"
mkhook "$REPO" '#!/bin/sh
exit 0'
run "$REPO" wt-prepare lk2
rc_is 0 "LK3 wt-prepare works on a worktree locked at creation"
run "$REPO" wt-rm lk2
rc_is 0 "LK4 wt-rm removes a worktree locked at creation"
[[ -d "$HOME/Code/Org/repo-lk2" ]] && _fail "LK4 the locked checkout is gone" \
                                   || _pass "LK4 the locked checkout is gone"

print -r -- "O. wt-rm teardown"
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/torn-$WT_SLUG"
exit 0'
run "$REPO" wt q1
run "$REPO" wt-rm q1
rc_is 0 "teardown path removes the worktree"
[[ -f "$REPO/torn-q1" ]] && _pass "teardown hook ran" || _fail "teardown hook ran"

# Teardown failure preserves the worktree with its Herdr workspaces closed.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && exit 4
exit 0'
run "$REPO" wt q2
run "$REPO" wt-rm q2
rc_is 1 "teardown failure fails wt-rm"
[[ -d "$HOME/Code/Org/repo-q2" ]] && _pass "worktree preserved after teardown failure" || _fail "worktree preserved after teardown failure"

# Hook exit 130 is the interruption proxy.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && exit 130
exit 0'
run "$REPO" wt q3
run "$REPO" wt-rm q3
rc_is 1 "hook exit 130 preserves the stopped worktree"
[[ -d "$HOME/Code/Org/repo-q3" ]] && _pass "worktree preserved on interruption proxy" || _fail "worktree preserved on interruption proxy"

# Non-ignored teardown output is caught by check 3.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo report > "$WT_WORKTREE/teardown-report.txt"
exit 0'
run "$REPO" wt q4
run "$REPO" wt-rm q4
rc_is 1 "non-ignored teardown output aborts removal"
has "teardown" "the refusal ties the state to teardown"
[[ -d "$HOME/Code/Org/repo-q4" ]] && _pass "worktree preserved" || _fail "worktree preserved"

# Git-ignored teardown output is fine.
setup
print -r -- "teardown.log" > "$REPO/.gitignore"
git -C "$REPO" add .gitignore >/dev/null; git -C "$REPO" commit -q -m ignore
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo x > "$WT_WORKTREE/teardown.log"
exit 0'
run "$REPO" wt q5
run "$REPO" wt-rm q5
rc_is 0 "git-ignored teardown output still allows removal"

# Check 3 fails closed when teardown makes status unreadable.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo garbage > "$WT_MAIN/.git/worktrees/repo-q6/index"
exit 0'
run "$REPO" wt q6
run "$REPO" wt-rm q6
rc_is 1 "unreadable status after teardown fails closed"
[[ -d "$HOME/Code/Org/repo-q6" ]] && _pass "worktree preserved when state is unknown" || _fail "worktree preserved when state is unknown"
# Neither assertion above can fail on its own: with cleanliness check 3 deleted
# outright, `git worktree remove` still refuses the corrupt index (rc 128) and
# still leaves the directory. Spec §11.4 wants this fixture to exercise the
# third status call independently, so the discriminating evidence is the
# message — only check 3 says the state is undeterminable, Git says the index is
# broken. Checks 1 and 2 ran before teardown corrupted anything, so this text
# can only have come from check 3.
has "cannot determine whether" "the refusal names check 3, not Git's own"

# No matching workspace at all counts as successful shutdown, so retry works.
setup
run "$REPO" wt q7
run "$REPO" wt-rm q7
rc_is 0 "an absent workspace counts as successful shutdown"

# Hook validation happens BEFORE the workspace is closed.
setup
run "$REPO" wt q9
print -r -- '#!/bin/sh' > "$REPO/.worktreehook"; chmod +x "$REPO/.worktreehook"   # untracked
export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wq9\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-q9\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"
run "$REPO" wt-rm q9
rc_is 1 "invalid hook refuses wt-rm"
hunlogged "workspace close" "the workspace is not closed when hook config is invalid"

# Retry reruns teardown idempotently (spec §11.4). Everything above stops at the
# failure, so the recovery contract the whole protocol rests on — "retrying
# wt-rm reruns the idempotent teardown hook from the stopped state" — was
# untested. The hook counts its own teardown calls, so a retry that skipped the
# hook (jumping straight to removal because the workspace was already closed)
# would leave the count at 1.
#
# The workspace is live for the FIRST attempt only. The herdr stub records a
# successful close, so the retry sees an empty workspace list — the real state a
# retry starts from, since the first attempt closed the workspace before teardown
# failed. Starting the retry from a still-open workspace would let a "nothing was
# closed, so nothing needs tearing down" regression slip through.
setup
mkhook "$REPO" '#!/bin/sh
if [ "$1" = teardown ]; then
  echo call >> "$WT_MAIN/teardown-calls"
  [ -f "$WT_MAIN/fail-teardown" ] && exit 4
fi
exit 0'
run "$REPO" wt q10
: > "$REPO/fail-teardown"
export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wq10\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-q10\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"
run "$REPO" wt-rm q10
hlogged "workspace close" "the first attempt closed the workspace before teardown failed"
rc_is 1 "the first wt-rm fails at teardown"
[[ -d "$HOME/Code/Org/repo-q10" ]] && _pass "the failed attempt leaves the worktree in place" \
                                   || _fail "the failed attempt leaves the worktree in place"
rm "$REPO/fail-teardown"                 # fix whatever teardown was complaining about
run "$REPO" wt-rm q10
rc_is 0 "the retry removes the worktree once teardown is fixed"
eq "$(grep -c call "$REPO/teardown-calls")" "2" "the retry reran teardown rather than skipping it"
[[ -d "$HOME/Code/Org/repo-q10" ]] && _fail "the retry actually removes the worktree" \
                                   || _pass "the retry actually removes the worktree"

# A removal that fails after a SUCCESSFUL teardown. The obstruction is a git-ignored
# directory stripped of write permission by teardown itself: ignored files leave all three
# cleanliness checks satisfied (so the code under test is genuinely reached), while the
# unwritable directory makes Git's own recursive delete fail. Git still deletes the
# registration after that failure, so what is left is an unregistered directory — and the
# message must say so, not "worktree kept" with two routes that both refuse.
setup
print -r -- "blocked/" > "$REPO/.gitignore"
git -C "$REPO" add .gitignore >/dev/null; git -C "$REPO" commit -q -m ignore
mkhook "$REPO" '#!/bin/sh
if [ "$1" = teardown ]; then
  mkdir -p "$WT_WORKTREE/blocked"
  : > "$WT_WORKTREE/blocked/pinned"
  chmod 500 "$WT_WORKTREE/blocked"
fi
exit 0'
run "$REPO" wt q11
run "$REPO" wt-rm q11
Q11="$HOME/Code/Org/repo-q11"
rc_is 1 "a failed removal after a successful teardown fails wt-rm"
has "Git's registration of it is removed, but the directory remains and is no longer a worktree" \
    "q11 the failure reports the leftover directory"
has "teardown done; branch q11 kept" "q11 it says teardown ran and the branch is kept"
has "git branch -d q11" "q11 it gives the branch-deletion advice"
hasnt "worktree kept" "q11 it does not claim the worktree was kept"
hasnt "retry: wt-rm q11" "q11 it offers no retry, which would refuse"
hasnt "wt-prepare q11" "q11 it offers no resume route, which would refuse"
[[ -d "$Q11" ]] && _pass "q11 the leftover directory remains" || _fail "q11 the leftover directory remains"
run "$REPO" git worktree list --porcelain
hasnt "$Q11" "q11 Git no longer registers the leftover"
run "$REPO" git branch --list --format='%(refname:short)' q11
eq "$OUT" "q11" "q11 the branch is kept"
chmod 700 "$Q11/blocked" 2>/dev/null
rm -rf "$Q11"
run "$REPO" git branch -d q11
rc_is 0 "q11 the advised cleanup works: the leftover deletes and the merged branch goes with -d"

# A removal that deletes the checkout and then fails on Git's registration of it, as a
# sandboxed agent's did on 2026-10-13. Git deletes the checkout before the registration,
# so an unwritable registration directory reproduces exactly that partial state.
setup
mkhook "$REPO" '#!/bin/sh
if [ "$1" = teardown ]; then
  printf "x\n" >> "$WT_MAIN/q12-teardowns"
  chmod 500 "$(git -C "$WT_WORKTREE" rev-parse --absolute-git-dir)"
fi
exit 0'
run "$REPO" wt q12
Q12="$HOME/Code/Org/repo-q12"
Q12_REG="$REPO/.git/worktrees/repo-q12"
[[ -d "$Q12_REG" ]] && _pass "Q12 fixture: the registration directory is where expected" \
                    || _fail "Q12 fixture: the registration directory is where expected"
run "$REPO" wt-rm q12
rc_is 1 "Q12 a removal that fails on Git's registration fails wt-rm"
has "the checkout is deleted, but Git's registration of it remains" "Q12 the failure reports the partial state"
has "teardown done; branch q12 kept" "Q12 it says teardown ran and the branch is kept"
has "finish with: wt-rm q12" "Q12 it offers the retry that finishes the removal"
hasnt "worktree kept" "Q12 it does not claim the worktree was kept"
hasnt "wt-prepare q12" "Q12 it offers no resume route for a deleted checkout"
[[ -e "$Q12" ]] && _fail "Q12 the checkout is deleted" || _pass "Q12 the checkout is deleted"
eq "$(lock_reason_of "$Q12")" "wt-managed; remove with command wt-rm" \
   "Q12 the registration remains and still carries the Herdr lock"
run "$REPO" git branch --list --format='%(refname:short)' q12
eq "$OUT" "q12" "Q12 the branch is kept"
run "$REPO" wt-rm q12
rc_is 1 "Q12 a retry that Git's registration still blocks fails"
has "removing Git's registration of $Q12 failed — it remains; branch q12 kept" "Q12 the recovery failure says the registration remains"
has "retry: wt-rm q12" "Q12 the recovery failure offers the retry"
run "$REPO" git branch --list --format='%(refname:short)' q12
eq "$OUT" "q12" "Q12 the branch is kept by the failed retry"
eq "$(lock_reason_of "$Q12")" "wt-managed; remove with command wt-rm" \
   "Q12 the registration and its lock survive the failed retry"
chmod 700 "$Q12_REG"
app_spaces_stub 0 0
: > "$HLOG"
run "$REPO" wt-rm q12
rc_is 0 "Q12 a retry finishes the partial removal"
hlogged "checkout-spaces check $Q12" "Q12 the retry checks the gone checkout's app spaces"
hlogged "checkout-spaces close $Q12" "Q12 the retry closes the gone checkout's app spaces"
has "is already gone — finishing its removal without re-running teardown" "Q12 the retry says teardown is skipped"
has "reclaim its resources yourself" "Q12 the retry says what it leaves to the user"
eq "$(wc -l < "$REPO/q12-teardowns" | tr -d ' ')" "1" "Q12 teardown ran once, not again on the retry"
run "$REPO" git worktree list --porcelain
hasnt "$Q12" "Q12 the Herdr-locked registration is removed (only --force --force can)"
run "$REPO" git branch --list --format='%(refname:short)' q12
eq "$OUT" "" "Q12 the merged branch is deleted"

# Q13: an unlocked registration whose checkout is gone takes a plain remove.
setup
run "$REPO" wt q13
Q13="$HOME/Code/Org/repo-q13"
git -C "$REPO" worktree unlock "$Q13"
rm -rf "$Q13"
run "$REPO" wt-rm q13
rc_is 0 "Q13 an unlocked registration whose checkout is gone is removed"
run "$REPO" git worktree list --porcelain
hasnt "$Q13" "Q13 the registration is removed"

# Q14: a registration at the right path on another branch is refused.
setup
Q14="$HOME/Code/Org/repo-q14"
git -C "$REPO" worktree add -q "$Q14" -b q14-other
rm -rf "$Q14"
run "$REPO" wt-rm q14
rc_is 1 "Q14 a missing checkout registered on another branch is refused"
has "is on 'q14-other', not 'q14'" "Q14 the refusal names the branch it has"
run "$REPO" git worktree list --porcelain
has "$Q14" "Q14 the registration survives"

# Q15: another owner's lock is never crossed, checkout or no checkout.
setup
run "$REPO" wt q15
Q15="$HOME/Code/Org/repo-q15"
git -C "$REPO" worktree unlock "$Q15"
git -C "$REPO" worktree lock --reason "user maintenance" "$Q15"
rm -rf "$Q15"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w15\",\"label\":\"q15\",\"worktree\":{\"checkout_path\":\"$Q15\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[
  {\"workspace_id\":\"w15\",\"pane_id\":\"w15:p1\",\"cwd\":\"$Q15\"}]}}"
: > "$HLOG"
run "$REPO" wt-rm q15
rc_is 1 "Q15 a missing checkout under another owner's lock is refused"
has "locked for another reason: user maintenance" "Q15 the refusal names the lock"
hunlogged "workspace close" "Q15 nothing is closed"
eq "$(lock_reason_of "$Q15")" "user maintenance" "Q15 the registration and its lock survive"
run "$REPO" git branch --list --format='%(refname:short)' q15
eq "$OUT" "q15" "Q15 the branch survives"

# Q16: absence must be proven. A parent that cannot be listed proves nothing, because
# a denied stat looks just like a missing path. Mode 100 keeps the parent searchable,
# so the main checkout beside the target still works.
setup
run "$REPO" wt q16
Q16="$HOME/Code/Org/repo-q16"
rm -rf "$Q16"
chmod 100 "$HOME/Code/Org"
run "$REPO" wt-rm q16
chmod 755 "$HOME/Code/Org"
rc_is 1 "Q16 a target whose parent cannot be listed is refused"
has "cannot confirm $Q16 is gone" "Q16 the refusal says absence is unproven"
run "$REPO" git worktree list --porcelain
has "$Q16" "Q16 the registration survives"
run "$REPO" git branch --list --format='%(refname:short)' q16
eq "$OUT" "q16" "Q16 the branch survives"

# Q17: a foreign Herdr pane still inside the deleted path refuses, closing nothing.
setup
run "$REPO" wt q17
Q17="$HOME/Code/Org/repo-q17"
rm -rf "$Q17"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w1\",\"label\":\"Org/repo\",\"worktree\":{\"checkout_path\":\"$REPO\",\"is_linked_worktree\":false}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[
  {\"workspace_id\":\"w1\",\"pane_id\":\"w1:p2\",\"cwd\":\"$Q17/app\"}]}}"
run "$REPO" wt-rm q17
rc_is 1 "Q17 a foreign pane inside the deleted path refuses recovery"
has "w1:p2" "Q17 the refusal names the pane"
hunlogged "workspace close" "Q17 nothing is closed"
run "$REPO" git worktree list --porcelain
has "$Q17" "Q17 the registration survives"

# Q18: the checkout's own workspace, still pointing at the deleted path, is closed.
setup
run "$REPO" wt q18
Q18="$HOME/Code/Org/repo-q18"
rm -rf "$Q18"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w7\",\"label\":\"q18\",\"worktree\":{\"checkout_path\":\"$Q18\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[
  {\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$Q18\"}]}}"
run "$REPO" wt-rm q18
rc_is 0 "Q18 recovery closes the deleted checkout's own workspace and finishes"
hlogged "workspace close w7" "Q18 the own workspace is closed"
run "$REPO" git worktree list --porcelain
hasnt "$Q18" "Q18 the registration is removed"

# Q19: a dangling symlink, or a plain file, at the target is not absence.
setup
run "$REPO" wt q19
Q19="$HOME/Code/Org/repo-q19"
rm -rf "$Q19"
ln -s "$ROOTTMP/nowhere" "$Q19"
run "$REPO" wt-rm q19
rc_is 1 "Q19 a dangling symlink at the target is refused"
has "$Q19 does not exist." "Q19 it gets the existing refusal, not recovery"
rm -f "$Q19"; : > "$Q19"
run "$REPO" wt-rm q19
rc_is 1 "Q19 a plain file at the target is refused"
has "$Q19 does not exist." "Q19 the plain file gets the existing refusal, not recovery"
run "$REPO" git worktree list --porcelain
has "$Q19" "Q19 the registration survives both"

# Q20: a branch with a slash matches on the branch, not on the slug.
setup
run "$REPO" wt fix/q20
Q20="$HOME/Code/Org/repo-fix-q20"
rm -rf "$Q20"
run "$REPO" wt-rm fix/q20
rc_is 0 "Q20 recovery matches a slashed branch on its full name"
run "$REPO" git branch --list --format='%(refname:short)' fix/q20
eq "$OUT" "" "Q20 its merged branch is deleted"

# Q21: a detached registration at the target is refused.
setup
Q21="$HOME/Code/Org/repo-q21"
git -C "$REPO" worktree add -q --detach "$Q21"
rm -rf "$Q21"
run "$REPO" wt-rm q21
rc_is 1 "Q21 a missing checkout on a detached HEAD is refused"
has "is on 'a detached HEAD', not 'q21'" "Q21 the refusal says it is detached"

# q22: both deletes fail. Git removes the checkout's .git link first, so the directory
# that survives is no longer a working checkout, while the registration remains.
setup
print -r -- "blocked/" > "$REPO/.gitignore"
git -C "$REPO" add .gitignore >/dev/null; git -C "$REPO" commit -q -m ignore
mkhook "$REPO" '#!/bin/sh
if [ "$1" = teardown ]; then
  mkdir -p "$WT_WORKTREE/blocked"
  : > "$WT_WORKTREE/blocked/pinned"
  chmod 500 "$WT_WORKTREE/blocked"
  chmod 500 "$(git -C "$WT_WORKTREE" rev-parse --absolute-git-dir)"
fi
exit 0'
run "$REPO" wt q22
Q22="$HOME/Code/Org/repo-q22"
Q22_REG="$REPO/.git/worktrees/repo-q22"
run "$REPO" wt-rm q22
rc_is 1 "q22 a removal that fails on both deletes fails wt-rm"
[[ -d "$Q22" && ! -e "$Q22/.git" ]] && _pass "q22 fixture: the directory survives without its .git link" \
                                    || _fail "q22 fixture: the directory survives without its .git link"
has "the checkout is partly deleted and no longer a working checkout, but Git's registration of it remains" \
    "q22 the failure reports the partly deleted checkout"
has "delete what is left in $Q22 yourself, then finish with: wt-rm q22" "q22 it gives the route that works"
hasnt "worktree kept" "q22 it does not claim the worktree was kept"
hasnt "wt-prepare q22" "q22 it offers no resume route, which would refuse"
eq "$(lock_reason_of "$Q22")" "wt-managed; remove with command wt-rm" "q22 the registration remains, still locked"
chmod 700 "$Q22/blocked" "$Q22_REG"
rm -rf "$Q22"
run "$REPO" wt-rm q22
rc_is 0 "q22 the advised route works: after deleting the leftover, wt-rm finishes"
run "$REPO" git worktree list --porcelain
hasnt "$Q22" "q22 the registration is removed"

# q23: the removal fails before Git touches anything, so a working checkout and its
# registration both remain. "worktree kept" is true here, and so are both routes.
setup
run "$REPO" wt q23
Q23="$HOME/Code/Org/repo-q23"
: > "$FLOG"
# BSD ls colours an executable even when colour is forced, and never a plain file, so the
# .git link is made executable for the one run whose environment forces colour.
chmod +x "$Q23/.git"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" CLICOLOR=1 CLICOLOR_FORCE=1 WT_FAIL_NTH=1 WT_FAIL_SKIP=1 \
          WT_FAIL_MATCH="worktree remove" \
          wt-rm q23 2>&1)"; RC=$?
rc_is 1 "q23 a removal that fails before deleting anything fails wt-rm"
eq "$(grep -c . "$FLOG")" "1" "q23 fixture: exactly the one remove call was failed"
has "worktree kept, Herdr workspaces and app spaces closed" "q23 an intact checkout is reported as kept"
hasnt "delete what is left" "q23 decorated ls output never reads as a missing .git link"
has "retry: wt-rm q23" "q23 it offers the retry"
has "wt-prepare q23 && wt q23" "q23 it offers the resume route"
[[ -e "$Q23/.git" ]] && _pass "q23 the checkout is intact" || _fail "q23 the checkout is intact"
chmod -x "$Q23/.git"
run "$REPO" wt-rm q23
rc_is 0 "q23 the advised retry works"
[[ -e "$Q23" ]] && _fail "q23 the retry removes the checkout" || _pass "q23 the retry removes the checkout"

# q24: what remains cannot be read. The removal fails as in Q12, then the injector fails
# the worktree-list read that follows it, which is the last such read wt-rm makes.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && chmod 500 "$(git -C "$WT_WORKTREE" rev-parse --absolute-git-dir)"
exit 0'
run "$REPO" wt q24
Q24_REG="$REPO/.git/worktrees/repo-q24"
: > "$FLOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=4 \
          WT_FAIL_MATCH="worktree list --porcelain -z" \
          wt-rm q24 2>&1)"; RC=$?
rc_is 1 "q24 a failed removal whose aftermath cannot be read fails wt-rm"
eq "$(grep -c . "$FLOG")" "4" "q24 fixture: the failed read is the last worktree-list read"
has "cannot be read to tell what remains" "q24 the failure says the state is unknown"
has "branch q24 kept" "q24 it says the branch is kept"
hasnt "worktree kept" "q24 it claims nothing about what is left"
run "$REPO" git branch --list --format='%(refname:short)' q24
eq "$OUT" "q24" "q24 the branch is kept"
chmod 700 "$Q24_REG"

# q25: the surviving checkout's own Git state cannot be confirmed. Its .git link is there,
# but the branch read fails after printing the right answer. That is unknown, never
# "kept", and never advice to delete a registered checkout.
setup
run "$REPO" wt q25
Q25="$HOME/Code/Org/repo-q25"
F2LOG="$ROOTTMP/git-fail2.log"
: > "$FLOG"; : > "$F2LOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=1 WT_FAIL_SKIP=1 \
          WT_FAIL_MATCH="worktree remove" \
          WT_FAIL_LOG2="$F2LOG" WT_FAIL_NTH2=2 \
          WT_FAIL_MATCH2="symbolic-ref --quiet --short HEAD" \
          wt-rm q25 2>&1)"; RC=$?
rc_is 1 "q25 a removal whose leftover cannot be confirmed fails wt-rm"
eq "$(grep -c . "$F2LOG")" "2" "q25 fixture: the failed read is the last branch read"
has "cannot be read to tell what remains" "q25 an unconfirmed checkout is reported as unknown"
hasnt "worktree kept" "q25 it is never reported as kept"
hasnt "delete what is left" "q25 it never advises deleting a registered checkout"
[[ -e "$Q25/.git" ]] && _pass "q25 the checkout is intact" || _fail "q25 the checkout is intact"
run "$REPO" git branch --list --format='%(refname:short)' q25
eq "$OUT" "q25" "q25 the branch is kept"
eq "$(lock_reason_of "$Q25")" "wt-managed; remove with command wt-rm" "q25 the registration remains, still locked"

# q25b: as q25, but the failed read is the checkout's toplevel, which also printed the right
# answer before failing.
setup
run "$REPO" wt q25b
Q25B="$HOME/Code/Org/repo-q25b"
F2LOG="$ROOTTMP/git-fail2.log"
: > "$FLOG"; : > "$F2LOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=1 WT_FAIL_SKIP=1 \
          WT_FAIL_MATCH="worktree remove" \
          WT_FAIL_LOG2="$F2LOG" WT_FAIL_NTH2=2 \
          WT_FAIL_MATCH2="rev-parse --path-format=absolute --show-toplevel" \
          wt-rm q25b 2>&1)"; RC=$?
rc_is 1 "q25b a removal whose toplevel cannot be confirmed fails wt-rm"
eq "$(grep -c . "$F2LOG")" "2" "q25b fixture: the failed read is the last toplevel read"
has "cannot be read to tell what remains" "q25b an unconfirmed checkout is reported as unknown"
hasnt "worktree kept" "q25b it is never reported as kept"
hasnt "delete what is left" "q25b it never advises deleting a registered checkout"
[[ -e "$Q25B/.git" ]] && _pass "q25b the checkout is intact" || _fail "q25b the checkout is intact"
run "$REPO" git branch --list --format='%(refname:short)' q25b
eq "$OUT" "q25b" "q25b the branch is kept"
eq "$(lock_reason_of "$Q25B")" "wt-managed; remove with command wt-rm" "q25b the registration remains, still locked"

# q26: the removal fails before Git touches anything, as in q23, but a listing of the
# directory fails. The .git link is there, yet its absence cannot be proven or disproven by
# a failed read, so the state is unknown: never "kept", never advice to delete.
setup
run "$REPO" wt q26
Q26="$HOME/Code/Org/repo-q26"
LSSTUBS=$(mkd)
printf '#!/bin/sh\nexit 1\n' > "$LSSTUBS/ls"; chmod +x "$LSSTUBS/ls"
: > "$FLOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$LSSTUBS:$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=1 WT_FAIL_SKIP=1 \
          WT_FAIL_MATCH="worktree remove" \
          wt-rm q26 2>&1)"; RC=$?
rc_is 1 "q26 a removal whose leftover cannot be listed fails wt-rm"
eq "$(grep -c . "$FLOG")" "1" "q26 fixture: exactly the one remove call was failed"
has "cannot be read to tell what remains" "q26 an unlistable checkout is reported as unknown"
hasnt "worktree kept" "q26 it is never reported as kept"
hasnt "delete what is left" "q26 it never advises deleting a registered checkout"
[[ -e "$Q26/.git" ]] && _pass "q26 the checkout is intact" || _fail "q26 the checkout is intact"
run "$REPO" git branch --list --format='%(refname:short)' q26
eq "$OUT" "q26" "q26 the branch is kept"
eq "$(lock_reason_of "$Q26")" "wt-managed; remove with command wt-rm" "q26 the registration remains, still locked"

# --- a real SIGINT during wt-rm must destroy nothing -------------------------
#
# This replaces a set of assertions that overrode _wt_clean to return a
# synthetic 130. Those tested a status the code cannot produce, and they stayed
# green across a Critical regression: an INT/TERM trap whose `return 130`
# unwound only the innermost function, so an interrupted _wt_clean reported 0 to
# wt-rm and a DIRTY worktree lost its session to `delete-session --force`.
#
# The replacement runs the real command, takes a real SIGINT delivered by pid,
# and asserts from OUT HERE — from state the child cannot fabricate — rather
# than from any status the child reports. A return code is exactly what the
# regression corrupted, so it is not evidence.
#
# Each scenario interrupts one named git call inside the pre-shutdown region of
# wt-rm (validation, then cleanliness check 1). Both are ahead of the workspace
# closure, the teardown hook, the removal and the branch deletion, so all four
# must be absent afterwards.
#
# The fixture is deliberately CLEAN and its session deliberately present: left
# alone, this exact wt-rm removes the worktree, closes the workspace, runs
# teardown and deletes the branch. The control below runs it and checks that
# it does.
# Every assertion in the interrupted runs is therefore load-bearing — it can
# only hold because the interrupt stopped the command.
#
# HONEST LIMIT, restated where it matters most: the child shell dies of the
# signal, so this proves destructive work stops and that process death releases
# the lock. It says nothing about an interactive shell that survives its own
# Ctrl-C and keeps the lock descriptor open; see the note in section I.
sigfixture() {   # sigfixture <slug> — clean worktree, live workspace, marking hook
  setup
  mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && : > "$WT_MAIN/torn-$WT_SLUG"
exit 0'
  run "$REPO" wt "$1"
  # A running Herdr session holding a workspace at the checkout. setup() defaults to
  # an EMPTY session list, so without this there is nothing to close and the
  # "closes no workspace" assertions below could not go red.
  export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
  export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"ws-$1\",\"worktree\":{\"checkout_path\":\"$HOME/Code/Org/repo-$1\"}}]}}"
  export MOCK_H_PANES='{"result":{"panes":[]}}'
  : > "$HLOG"
}

# Control: identical fixture, identical child shell, injector disarmed.
sigfixture s0
sigint_run "" wt-rm s0
rc_is 0 "control: wt-rm in the child shell completes with the injector disarmed"
eq "$SIGFIRED" "no" "control: no signal was delivered"
hlogged "workspace close" "control: the uninterrupted run does close the workspace"
[[ -f "$REPO/torn-s0" ]] && _pass "control: the uninterrupted run does run teardown" \
                         || _fail "control: the uninterrupted run does run teardown"
[[ -d "$HOME/Code/Org/repo-s0" ]] && _fail "control: the uninterrupted run does remove the worktree" \
                                  || _pass "control: the uninterrupted run does remove the worktree"

# Scenario 1 — the signal lands in worktree validation. `_wt_primary` runs its
# own `worktree list` first, with no -C, so matching the -C form pins this to
# _wt_assert_worktree.
sigfixture s1
sigint_run "-C $REPO worktree list" wt-rm s1
eq "$SIGFIRED" "yes" "the injector fired inside worktree validation"
rc_is 130 "a SIGINT during validation takes the child shell down"
[[ -d "$HOME/Code/Org/repo-s1" ]] && _pass "interrupted validation leaves the worktree in place" \
                                  || _fail "interrupted validation leaves the worktree in place"
hunlogged "workspace close" "interrupted validation closes no workspace"
[[ -f "$REPO/torn-s1" ]] && _fail "interrupted validation runs no hook" \
                         || _pass "interrupted validation runs no hook"
run "$REPO" git branch --list --format="%(refname:short)" s1
eq "$OUT" "s1" "interrupted validation deletes no branch"

# Scenario 2 — the signal lands in cleanliness check 1. Only _wt_clean passes
# --porcelain=v1, and the injector is one-shot, so this is the first of the
# three checks: the one that still guards the session.
sigfixture s2
sigint_run "status --porcelain=v1" wt-rm s2
eq "$SIGFIRED" "yes" "the injector fired inside a cleanliness check"
rc_is 130 "a SIGINT during cleanliness check 1 takes the child shell down"
[[ -d "$HOME/Code/Org/repo-s2" ]] && _pass "an interrupted check 1 leaves the worktree in place" \
                                  || _fail "an interrupted check 1 leaves the worktree in place"
hunlogged "workspace close" "an interrupted check 1 closes no workspace"
[[ -f "$REPO/torn-s2" ]] && _fail "an interrupted check 1 runs no hook" \
                         || _pass "an interrupted check 1 runs no hook"
run "$REPO" git branch --list --format="%(refname:short)" s2
eq "$OUT" "s2" "an interrupted check 1 deletes no branch"
eq "$(other_process_can_lock "$REPO/.git" s2)" "RELEASED" \
   "the interrupted child's death releases the lock, so a retry is not blocked"

# Hostile-but-valid branch names are quoted in every recovery message.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && exit 4
exit 0'
for b in 'x|y' "x'q"; do
  run "$REPO" wt "$b"
  run "$REPO" wt-rm "$b"
  OUTQ="$OUT"
  run "$REPO" print -r -- "${(q-)b}"
  [[ "$OUTQ" == *"$OUT"* ]] && _pass "branch '$b' is quoted in recovery output" \
                            || _fail "branch '$b' is quoted in recovery output"
done

# --- non-interactive wrappers (invocation-surface design §4.3, §7) -----------
# The wrappers exist because the lifecycle functions are only defined in an
# interactive shell. These cases run them the way an agent would: a bare `zsh`
# with no interactive rc, invoking the file by path.
print -r -- ""
print -r -- "Q. PATH wrappers reach the functions from a non-interactive shell"

WRAPDIR="$(cd "${0:h}/.." && pwd)/dot_local/bin"

# Source mode is NOT asserted: chezmoi derives the deployed 0755 from the
# `executable_` prefix, and the tracked modes in this repo are inconsistent
# (executable_git-forge-guard.sh is 100644, executable_wt-teardown is 100755).
# Step 6 verifies the mode that actually matters, on the deployed file.
for w in wt-rm wt-prepare; do
  [[ -f "$WRAPDIR/executable_$w" && -r "$WRAPDIR/executable_$w" ]] \
    && _pass "$w wrapper source exists and is readable" \
    || _fail "$w wrapper source exists and is readable"
done

# Every other case in this suite pins the repo's own copy of the functions via
# $FUNCS; these wrapper cases must too. Left to fall through to
# `${XDG_CONFIG_HOME:-$HOME/.config}`, they'd read whatever is actually
# deployed on this machine, not the repo under test — green only by
# coincidence that the deployed copy currently matches.
setup
REPOCONF="$ROOTTMP/repoconf"
mkdir -p "$REPOCONF/zsh"
cp "$(cd "${0:h}/.." && pwd)/dot_config/zsh/zshenv"    "$REPOCONF/zsh/zshenv"
cp "$(cd "${0:h}/.." && pwd)/dot_config/zsh/functions" "$REPOCONF/zsh/functions"

# A wrapper with no arguments must reach the function and hit its own usage
# error — proof the dispatch happened, not that the file merely ran.
for w in wt-rm wt-prepare; do
  OUT="$(XDG_CONFIG_HOME="$REPOCONF" zsh "$WRAPDIR/executable_$w" 2>&1)"; RC=$?
  has "usage: $w <branch>" "$w wrapper dispatches to the function"
  rc_is 1 "$w wrapper propagates the function's exit status"
done

# Arguments must survive, including a branch containing a slash. `wt-rm` reports
# the derived sibling path in its does-not-exist refusal, so the slug proves the
# argument arrived intact.
OUT="$(cd "$REPO" && XDG_CONFIG_HOME="$REPOCONF" zsh "$WRAPDIR/executable_wt-rm" 'feature/foo' 2>&1)"; RC=$?
has "repo-feature-foo" "wrapper preserves an argument containing a slash"

# Degenerate functions files. The empty case is the one that exercises the
# recursion guard: the file is readable, so the readability check passes, and
# only `$+functions` stands between the bare call and an infinite PATH loop.
FAKECONF="$ROOTTMP/fakeconf"
mkdir -p "$FAKECONF/zsh"
cp "$(cd "${0:h}/.." && pwd)/dot_config/zsh/zshenv" "$FAKECONF/zsh/zshenv"

# Recursion must be REACHABLE for this case to mean anything: an executable
# `wt-rm` has to exist on PATH. Without the $+functions guard, that plus a
# functions file that defines nothing would make the bare call resolve back to
# this script and recurse without limit.
FAKEBIN="$ROOTTMP/fakebin"
mkdir -p "$FAKEBIN"
# A COPY, chmod +x — never the source, which must stay 644. A symlink to the
# non-executable source yields `permission denied` (126), so the bare call would
# never reach the recursion this guard exists to prevent.
cp "$WRAPDIR/executable_wt-rm" "$FAKEBIN/wt-rm"
chmod +x "$FAKEBIN/wt-rm"

: > "$FAKECONF/zsh/functions"
OUT="$(PATH="$FAKEBIN:$PATH" XDG_CONFIG_HOME="$FAKECONF" \
       zsh "$FAKEBIN/wt-rm" x 2>&1)"; RC=$?
has "did not define wt-rm" "empty functions file is refused, not recursed into"
rc_is 1 "empty functions file exits 1"

rm -f "$FAKECONF/zsh/functions"
OUT="$(XDG_CONFIG_HOME="$FAKECONF" zsh "$WRAPDIR/executable_wt-rm" x 2>&1)"; RC=$?
has "cannot read" "missing functions file is refused"
rc_is 1 "missing functions file exits 1"

# --- `command` defeats function shadowing (invocation-surface design §4.6) --
# Every case above invokes the wrapper by absolute path, which bypasses PATH
# resolution and shell-function lookup entirely — none of them exercise real
# command resolution, which is where the actual hazard lives: a shell FUNCTION
# named wt-rm shadows a PATH wrapper of the same name (functions win the
# lookup), and Claude Code's Bash tool initialises its shell from a snapshot
# that defines wt-rm/wt-prepare as functions — so a bare `wt-rm` there never
# reaches the wrapper, and so never gets its sourcing of zshenv and the
# functions file, its recursion guard, or its dispatch to the function with
# the full lifecycle's guarantees. `command wt-rm` bypasses the function and
# resolves the PATH executable instead. Both halves run inside a
# command-substitution subshell so the shadowing function defined here cannot
# leak into any other case in this file.
print -r -- ""
print -r -- "S. \`command\` defeats a same-named shell function shadowing the wrapper"

SHADOWBIN="$ROOTTMP/shadowbin"
mkdir -p "$SHADOWBIN"
cp "$WRAPDIR/executable_wt-rm" "$SHADOWBIN/wt-rm"
chmod +x "$SHADOWBIN/wt-rm"

OUT="$(
  wt-rm() { print -r -- "SHADOW-RAN"; return 0 }
  PATH="$SHADOWBIN:$PATH" XDG_CONFIG_HOME="$REPOCONF" wt-rm 2>&1
)"; RC=$?
has "SHADOW-RAN" "bare wt-rm resolves the shadowing function, not the PATH wrapper"
hasnt "usage: wt-rm <branch>" "bare wt-rm never reaches the wrapper"

OUT="$(
  wt-rm() { print -r -- "SHADOW-RAN"; return 0 }
  PATH="$SHADOWBIN:$PATH" XDG_CONFIG_HOME="$REPOCONF" command wt-rm 2>&1
)"; RC=$?
has "usage: wt-rm <branch>" "command wt-rm bypasses the function and reaches the wrapper"
hasnt "SHADOW-RAN" "command wt-rm does not run the shadowing function"

print -r -- ""
print -r -- "T. wt — the proven Git lifecycle opens a native Herdr worktree workspace"

setup
run "$REPO" wt feature/herdr
rc_is 0 "wt creates and prepares a new worktree"
NATIVEWT="$HOME/Code/Org/repo-feature-herdr"
[[ -d "$NATIVEWT" ]] && _pass "wt creates the checkout at the expected sibling path" \
                     || _fail "wt creates the checkout at the expected sibling path"
dlogged "--worktree $REPO $NATIVEWT" "wt hands the prepared checkout to Herdr worktree mode"
run "$REPO" git worktree list --porcelain
has "locked wt-managed; remove with command wt-rm" \
  "a Herdr-managed checkout carries the lifecycle ownership lock"
OUT="$(git -C "$REPO" worktree remove --force "$NATIVEWT" 2>&1)"; RC=$?
rc_is 128 "Herdr's one-force native removal cannot bypass the lifecycle lock"
[[ -d "$NATIVEWT" ]] && _pass "the blocked native removal leaves the checkout intact" \
                 || _fail "the blocked native removal leaves the checkout intact"

setup
print -r -- "env.local" > "$REPO/.worktreeinclude"
print -r -- "secret" > "$REPO/env.local"
chmod 000 "$REPO/env.local"
run "$REPO" wt broken
chmod 600 "$REPO/env.local"
rc_is 1 "wt propagates preparation failure"
dunlogged "--worktree" "a half-prepared checkout is not opened in Herdr"
[[ -d "$HOME/Code/Org/repo-broken" ]] \
  && _pass "the failed checkout is preserved for wt-prepare recovery" \
  || _fail "the failed checkout is preserved for wt-prepare recovery"

# The in-Herdr popup feeds this prompt. It must use the same wt path, not Herdr's
# built-in create action, so copy/setup/locking cannot be bypassed from the TUI.
setup
OUT="$(cd "$REPO" && source "$FUNCS" && print -r -- 'feature/popup' | wt-prompt 2>&1)"; RC=$?
rc_is 0 "wt-prompt creates a worktree from its interactive branch input"
hasnt "Press Enter to close." "a clean wt-prompt run closes without waiting"
POPUP="$HOME/Code/Org/repo-feature-popup"
[[ -d "$POPUP" ]] && _pass "the popup uses the standard sibling checkout path" \
                      || _fail "the popup uses the standard sibling checkout path"
dlogged "--worktree $REPO $POPUP" "the popup opens the checkout through native Herdr mode"
run "$REPO" git worktree list --porcelain
has "locked wt-managed; remove with command wt-rm" "the popup-created checkout is lifecycle-locked"

setup
OUT="$(cd "$REPO" && source "$FUNCS" && print -r -- '' | wt-prompt 2>&1)"; RC=$?
rc_is 1 "an empty popup branch cancels without creating anything"
has "cancelled" "the empty prompt reports cancellation"

# --no-focus is Michael's driver mode: wt forwards it through dev to layout.sh, and only
# when it was given.
setup
run "$REPO" wt --no-focus feature/nf main
rc_is 0 "T --no-focus: wt accepts the flag before the branch"
[[ -d "$HOME/Code/Org/repo-feature-nf" ]] && _pass "T --no-focus: the checkout is created at the sibling path" \
                                          || _fail "T --no-focus: the checkout is created at the sibling path"
grep -Fxq -- "--no-focus --worktree $REPO $HOME/Code/Org/repo-feature-nf" "$DLOG" \
  && _pass "T --no-focus: layout.sh gets the flag before the mode" \
  || _fail "T --no-focus: layout.sh gets the flag before the mode ($(<$DLOG))"

setup
run "$REPO" wt feature/plain
grep -Fxq -- "--worktree $REPO $HOME/Code/Org/repo-feature-plain" "$DLOG" \
  && _pass "T --no-focus: a plain wt passes layout.sh no flag" \
  || _fail "T --no-focus: a plain wt passes layout.sh no flag ($(<$DLOG))"

# Outside a TUI pane (no HERDR_ENV/HERDR_PANE_ID; an app terminal or plain Ghostty) wt reaches open-space through dev.
setup
HERDR_PANE_ID= HC_TERMINAL_ID=t9 run "$REPO" wt --no-focus feature/app main
rc_is 0 "T app: wt succeeds from the Herdr app"
[[ -d "$HOME/Code/Org/repo-feature-app" ]] && _pass "T app: the checkout is created at the sibling path" \
                                           || _fail "T app: the checkout is created at the sibling path"
eq "$(<$OLOG)" "--no-focus $HOME/Code/Org/repo-feature-app" "T app: open-space gets the flag and the checkout"
eq "$(<$DLOG)" "" "T app: layout.sh is never invoked"

setup
run "$REPO" wt --no-focus
# rc, directory and DLOG assertions are controls: git rejects that branch name, so the old code
# passes them too. Only the usage assertion catches the regression.
rc_is 1 "T --no-focus: control: the flag alone is a usage error"
has "usage: wt [--no-focus] <branch> [start-point]" "T --no-focus: the usage names the flag"
[[ -e "$HOME/Code/Org/repo---no-focus" ]] && _fail "T --no-focus: control: the flag is not taken for a branch name" \
                                          || _pass "T --no-focus: control: the flag is not taken for a branch name"
eq "$(<$DLOG)" "" "T --no-focus: control: layout.sh is never invoked after the usage error"

# Opening an ordinary wt-created checkout through dev must add the same lock. Otherwise
# `dev <worktree>` would be the unguarded alternate entrance to native Herdr removal.
setup
run "$REPO" wt direct
DIRECT="$HOME/Code/Org/repo-direct"
run "$REPO" dev "$DIRECT"
rc_is 0 "dev can adopt an existing wt-created checkout"
run "$REPO" git worktree list --porcelain
has "locked wt-managed; remove with command wt-rm" \
  "direct dev adoption adds the same lifecycle ownership lock"

# An arbitrary registered checkout cannot be promised the wt-rm lifecycle: wt-rm
# derives the standard sibling path from the branch name and could never find it.
setup
CUSTOM="$ROOTTMP/custom-checkout"
git -C "$REPO" worktree add -q -b custom "$CUSTOM"
CUSTOM="${CUSTOM:A}"
: > "$DLOG"
run "$REPO" dev "$CUSTOM"
rc_is 1 "dev refuses a linked checkout outside the wt sibling convention"
has "not a wt-managed sibling" "the refusal explains the teardown mismatch"
dunlogged "--worktree" "an unremovable checkout is not opened in Herdr"
OUT="$(git -C "$REPO" worktree list --porcelain)"
hasnt "locked wt-managed" "the arbitrary checkout is not stranded behind our lock"

# A user-owned Git lock is not ours to overwrite or later remove with two forces.
setup
run "$REPO" wt reserved
RESERVED="$HOME/Code/Org/repo-reserved"
# Replace the lifecycle lock wt just took, rather than trying to add a second one:
# `worktree lock` on an already-locked worktree fails and leaves our own reason.
git -C "$REPO" worktree unlock "$RESERVED"
git -C "$REPO" worktree lock --reason "user maintenance" "$RESERVED"
: > "$DLOG"
run "$REPO" dev "$RESERVED"
rc_is 1 "dev refuses a worktree carrying someone else's Git lock"
has "locked for another reason" "the refusal explains why the lock is preserved"
dunlogged "--worktree" "a foreign-locked checkout is never opened in Herdr"

# The double-force path is authorized only by our exact lock reason. A foreign lock
# must stop the lifecycle before either terminal manager is disrupted.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/protected-teardown-ran"
exit 0'
run "$REPO" wt protected
PROTECTED="$HOME/Code/Org/repo-protected"
# wt takes the lifecycle ownership lock on every checkout it creates, so a foreign
# lock has to REPLACE it — `worktree lock` on an already-locked worktree fails and
# would leave our own reason in place, turning this into the owned-lock case.
git -C "$REPO" worktree unlock "$PROTECTED"
git -C "$REPO" worktree lock --reason "user maintenance" "$PROTECTED"
export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wp\",\"worktree\":{\"checkout_path\":\"$PROTECTED\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
: > "$HLOG"
run "$REPO" wt-rm protected
rc_is 1 "wt-rm refuses a checkout locked for another reason"
has "locked for another reason" "wt-rm explains that it does not own the lock"
hunlogged "workspace close" "a foreign lock is detected before Herdr shutdown"
[[ -f "$REPO/protected-teardown-ran" ]] && _fail "teardown is skipped for a foreign-locked checkout" \
                                        || _pass "teardown is skipped for a foreign-locked checkout"
[[ -d "$PROTECTED" ]] && _pass "the foreign-locked checkout survives" \
                          || _fail "the foreign-locked checkout survives"
run "$REPO" git worktree list --porcelain
has "$PROTECTED" "the foreign-locked checkout is still a registered worktree"

# The lock state is read once, and the status checked belongs to the read that was
# parsed. Splitting it across two calls — status from the first, records from the
# second — means a read that failed is parsed as though it succeeded, and an empty
# result from a broken read is indistinguishable from a worktree that is not
# registered. Git is real here; only the chosen invocation fails.
setup
run "$REPO" wt lockstate-once
LOCKONCE="$HOME/Code/Org/repo-lockstate-once"
: > "$FLOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=0 \
          WT_FAIL_MATCH="worktree list --porcelain -z" \
          _wt_git_lock_state "$REPO" "$LOCKONCE" 2>&1)"; RC=$?
rc_is 0 "the lifecycle lock on a wt checkout is reported as locked"
eq "$(grep -c . "$FLOG")" "1" "worktree lock state is read in exactly one invocation"

# A read that breaks must say so, even when it produced a syntactically perfect answer
# first. The injector runs the real git — so the target's record is present and says
# "unlocked" — and only then exits nonzero. Trusting the records over the status would
# report a definite, wrong lock state to a caller that removes worktrees.
setup
run "$REPO" wt lockstate-fail
LOCKFAIL="$HOME/Code/Org/repo-lockstate-fail"
: > "$FLOG"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=1 \
          WT_FAIL_MATCH="worktree list --porcelain -z" \
          _wt_git_lock_state "$REPO" "$LOCKFAIL" 2>&1)"; RC=$?
rc_is 2 "a read that emits valid records and then fails is not trusted"
has "cannot read Git worktree lock state" "the broken read is diagnosed as a read failure"
hasnt "is not a registered worktree" \
  "a broken read is never reported as an unregistered worktree"

print -r -- ""
print -r -- "U. wt-rm — Herdr workspace shutdown and persisted-state safety"

# U1: the workspace whose provenance is the checkout is closed, and removal proceeds.
setup
run "$REPO" wt herdr-close
HCLOSE="$HOME/Code/Org/repo-herdr-close"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w7\",\"label\":\"herdr-close\",\"worktree\":{\"checkout_path\":\"$HCLOSE\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$HCLOSE/src\"}]}}"
run "$REPO" wt-rm herdr-close
rc_is 0 "U1 wt-rm closes the checkout's own workspace and removes it"
hlogged "workspace close w7" "U1 the workspace whose provenance is the checkout is closed"
[[ -d "$HCLOSE" ]] && _fail "U1 the checkout is removed" || _pass "U1 the checkout is removed"

# U2 (bug 1): a pane of the PRIMARY's workspace that cd'd into the checkout must not get
# the primary's workspace closed. Refuse, and close nothing at all.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/foreign-teardown-ran"
exit 0'
run "$REPO" wt foreign-pane
HFOREIGN="$HOME/Code/Org/repo-foreign-pane"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w1\",\"label\":\"Org/repo\",\"worktree\":{\"checkout_path\":\"$REPO\",\"is_linked_worktree\":false}},
  {\"workspace_id\":\"w7\",\"label\":\"foreign-pane\",\"worktree\":{\"checkout_path\":\"$HFOREIGN\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[
  {\"workspace_id\":\"w1\",\"pane_id\":\"w1:p2\",\"cwd\":\"$HFOREIGN/app\"},
  {\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$HFOREIGN\"}]}}"
run "$REPO" wt-rm foreign-pane
rc_is 1 "U2 a pane of another workspace inside the checkout refuses removal"
has "w1:p2" "U2 the refusal names the pane"
has "workspace w1 'Org/repo'" "U2 the refusal names the other workspace"
hunlogged "workspace close" "U2 nothing is closed, not even the checkout's own workspace"
[[ -f "$REPO/foreign-teardown-ran" ]] && _fail "U2 teardown is skipped" || _pass "U2 teardown is skipped"
[[ -d "$HFOREIGN" ]] && _pass "U2 the checkout survives" || _fail "U2 the checkout survives"

# U3: a workspace with no provenance at all (made by hand) is never closed for a pane cwd.
setup
run "$REPO" wt plain-ws
HPLAIN="$HOME/Code/Org/repo-plain-ws"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES='{"result":{"workspaces":[{"workspace_id":"w9","label":"scratch"}]}}'
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w9\",\"pane_id\":\"w9:p1\",\"cwd\":\"$HPLAIN/deep\"}]}}"
run "$REPO" wt-rm plain-ws
rc_is 1 "U3 a pane cwd alone never makes a workspace closable"
hunlogged "workspace close" "U3 the provenance-less workspace is not closed"

# U4: a workspace whose provenance is a nested repository inside the checkout refuses.
setup
run "$REPO" wt nested
HNEST="$HOME/Code/Org/repo-nested"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w4\",\"label\":\"vendored\",\"worktree\":{\"checkout_path\":\"$HNEST/vendor/lib\",\"is_linked_worktree\":false}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
run "$REPO" wt-rm nested
rc_is 1 "U4 a nested repository's workspace refuses removal"
has "inside the checkout" "U4 the refusal says why"
hunlogged "workspace close" "U4 nothing is closed"

# U4b-U4d: wt-rm checks the app's spaces, then closes the TUI's workspaces, then the app's.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/app-ok-teardown-ran"
exit 0'
run "$REPO" wt app-ok
HAPPOK="$HOME/Code/Org/repo-app-ok"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w7\",\"label\":\"app-ok\",\"worktree\":{\"checkout_path\":\"$HAPPOK\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$HAPPOK\"}]}}"
app_spaces_stub 0 0
: > "$HLOG"
run "$REPO" wt-rm app-ok
rc_is 0 "U4b wt-rm with the app's spaces closable removes the checkout"
U_CHECK="$(grep -n "checkout-spaces check $HAPPOK" "$HLOG" | head -1 | cut -d: -f1)"
U_TUI="$(grep -n "workspace close w7" "$HLOG" | head -1 | cut -d: -f1)"
U_CLOSE="$(grep -n "checkout-spaces close $HAPPOK" "$HLOG" | head -1 | cut -d: -f1)"
[[ -n "$U_CHECK" && -n "$U_TUI" && -n "$U_CLOSE" && "$U_CHECK" -lt "$U_TUI" && "$U_TUI" -lt "$U_CLOSE" ]] \
  && _pass "U4b the app check precedes the TUI close, which precedes the app close" \
  || _fail "U4b the app check precedes the TUI close, which precedes the app close (check=$U_CHECK tui=$U_TUI close=$U_CLOSE)"
[[ -d "$HAPPOK" ]] && _fail "U4b the checkout is removed" || _pass "U4b the checkout is removed"

# U4c: an app check that refuses stops everything before the TUI closes or teardown runs.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/app-refuse-teardown-ran"
exit 0'
run "$REPO" wt app-refuse
HAPPREF="$HOME/Code/Org/repo-app-refuse"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w7\",\"label\":\"app-refuse\",\"worktree\":{\"checkout_path\":\"$HAPPREF\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$HAPPREF\"}]}}"
app_spaces_stub 1 0
: > "$HLOG"
run "$REPO" wt-rm app-refuse
rc_is 1 "U4c an app check that refuses fails wt-rm"
has "nothing was closed or removed" "U4c it says nothing was closed or removed"
hunlogged "workspace close" "U4c the TUI's workspace is not closed"
hunlogged "checkout-spaces close" "U4c the app's spaces are not closed"
[[ -f "$REPO/app-refuse-teardown-ran" ]] && _fail "U4c teardown is skipped" || _pass "U4c teardown is skipped"
[[ -d "$HAPPREF" ]] && _pass "U4c the checkout survives" || _fail "U4c the checkout survives"

# U4d: an app close that fails after the TUI closed removes nothing and runs no teardown.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/app-fail-teardown-ran"
exit 0'
run "$REPO" wt app-fail
HAPPFAIL="$HOME/Code/Org/repo-app-fail"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w7\",\"label\":\"app-fail\",\"worktree\":{\"checkout_path\":\"$HAPPFAIL\",\"is_linked_worktree\":true}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w7\",\"pane_id\":\"w7:p1\",\"cwd\":\"$HAPPFAIL\"}]}}"
app_spaces_stub 0 1
: > "$HLOG"
run "$REPO" wt-rm app-fail
rc_is 1 "U4d an app close that fails fails wt-rm"
has "its Herdr workspaces are" "U4d it says the TUI's workspaces are closed"
has "nothing was removed" "U4d it says nothing was removed"
hlogged "workspace close w7" "U4d the TUI's workspace was closed first"
[[ -f "$REPO/app-fail-teardown-ran" ]] && _fail "U4d teardown is skipped" || _pass "U4d teardown is skipped"
[[ -d "$HAPPFAIL" ]] && _pass "U4d the checkout survives" || _fail "U4d the checkout survives"

# U5: any named session other than $HERDR_SESSION refuses before anything is read or closed.
setup
run "$REPO" wt named
HNAMED="$HOME/Code/Org/repo-named"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HNAMED\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
run "$REPO" wt-rm named
rc_is 1 "U5 a named Herdr session refuses removal"
has "session 'team'" "U5 the refusal names the session"
hunlogged "workspace close" "U5 nothing is closed"
[[ -d "$HNAMED" ]] && _pass "U5 the checkout survives" || _fail "U5 the checkout survives"

# U6: the session named by $HERDR_SESSION is a target alongside the default.
setup
run "$REPO" wt targeted
HTGT="$HOME/Code/Org/repo-targeted"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HTGT\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team run "$REPO" wt-rm targeted
rc_is 0 "U6 the HERDR_SESSION session is handled, not refused"
hlogged "--session team workspace close w7" "U6 its own workspace is closed"
hlogged "--session default workspace close w7" "U6 the default session's own workspace is closed too"

# U7: running wt-rm from inside the workspace it would close refuses.
setup
run "$REPO" wt selfclose
HSELF="$HOME/Code/Org/repo-selfclose"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HSELF\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
HERDR_WORKSPACE_ID=w7 HERDR_SOCKET_PATH="$ROOTTMP/default.sock" run "$REPO" wt-rm selfclose
rc_is 1 "U7 wt-rm refuses to close the workspace it runs in"
has "run wt-rm from another workspace" "U7 the refusal says what to do"
hunlogged "workspace close" "U7 nothing is closed"

# U8: HERDR_SESSION does not hide the caller's own session from the self-close check.
setup
run "$REPO" wt selfclose2
HSELF2="$HOME/Code/Org/repo-selfclose2"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HSELF2\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
export MOCK_H_TEAM_WORKSPACES='{"result":{"workspaces":[]}}' MOCK_H_TEAM_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team HERDR_WORKSPACE_ID=w7 HERDR_SOCKET_PATH="$ROOTTMP/default.sock" \
  run "$REPO" wt-rm selfclose2
rc_is 1 "U8 the caller's session is found by socket, not by HERDR_SESSION"
hunlogged "workspace close" "U8 nothing is closed"

# U9: the converse — a caller in another session may close the default's workspace w7.
setup
run "$REPO" wt otherses
HOTHER="$HOME/Code/Org/repo-otherses"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HOTHER\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
export MOCK_H_TEAM_WORKSPACES='{"result":{"workspaces":[]}}' MOCK_H_TEAM_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team HERDR_WORKSPACE_ID=w7 HERDR_SOCKET_PATH="$ROOTTMP/team.sock" \
  run "$REPO" wt-rm otherses
rc_is 0 "U9 a same-numbered workspace in another session is not the caller's"
hlogged "workspace close w7" "U9 the default session's own workspace is closed"

# U10 (review focus 1): provenance reported through a symlinked path is still own.
setup
run "$REPO" wt linked-path
HLINK="$HOME/Code/Org/repo-linked-path"
ln -s "$HOME/Code" "$ROOTTMP/codelink"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$ROOTTMP/codelink/Org/repo-linked-path\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
run "$REPO" wt-rm linked-path
rc_is 0 "U10 provenance through a symlink resolves to the checkout"
hlogged "workspace close w7" "U10 the symlink-reported workspace is closed as own"

# U11 (review focus 5): HERDR_SESSION naming no listed session changes nothing.
setup
run "$REPO" wt ghost
HGHOST="$HOME/Code/Org/repo-ghost"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HGHOST\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=ghost run "$REPO" wt-rm ghost
rc_is 0 "U11 a HERDR_SESSION with no matching session is not a refusal"

# U19: with HERDR_SESSION naming another session, the default session is still the one
# read for the default's occupancy. A bare call there would read team and miss w1:p2.
setup
run "$REPO" wt routed
HROUTED="$HOME/Code/Org/repo-routed"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[
  {\"workspace_id\":\"w1\",\"label\":\"Org/repo\",\"worktree\":{\"checkout_path\":\"$REPO\"}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w1\",\"pane_id\":\"w1:p2\",\"cwd\":\"$HROUTED\"}]}}"
export MOCK_H_TEAM_WORKSPACES='{"result":{"workspaces":[]}}' MOCK_H_TEAM_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team run "$REPO" wt-rm routed
rc_is 1 "U19 the default session is read explicitly even when HERDR_SESSION names another"
has "w1:p2" "U19 the default session's foreign pane is found"
hlogged "--session default workspace list" "U19 the default session is addressed by name"

# U12: a close failure keeps the checkout and skips teardown.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/herdr-close-teardown-ran"
exit 0'
run "$REPO" wt herdr-fail
HFAIL="$HOME/Code/Org/repo-herdr-fail"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w8\",\"worktree\":{\"checkout_path\":\"$HFAIL\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}' MOCK_H_CLOSE_RC=1
run "$REPO" wt-rm herdr-fail
rc_is 1 "U12 a failed Herdr workspace close aborts removal"
has "could not close Herdr workspace" "U12 the close failure is named"
[[ -f "$REPO/herdr-close-teardown-ran" ]] && _fail "U12 teardown is skipped" || _pass "U12 teardown is skipped"
run "$REPO" git worktree list --porcelain
has "$HFAIL" "U12 the checkout is still a registered worktree"

# U13: an exit-zero error envelope from close is a close failure.
setup
run "$REPO" wt herdr-envelope
HENVELOPE="$HOME/Code/Org/repo-herdr-envelope"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w8e\",\"worktree\":{\"checkout_path\":\"$HENVELOPE\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}' \
       MOCK_H_CLOSE_OUT='{"error":{"code":"busy","message":"not closed"}}'
run "$REPO" wt-rm herdr-envelope
rc_is 1 "U13 an exit-zero error envelope from close aborts removal"
[[ -d "$HENVELOPE" ]] && _pass "U13 the checkout survives" || _fail "U13 the checkout survives"

# U14: dirt flushed by closing the own workspace is caught by check 2.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/herdr-flush-teardown-ran"
exit 0'
run "$REPO" wt herdr-flush
HFLUSH="$HOME/Code/Org/repo-herdr-flush"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w9\",\"worktree\":{\"checkout_path\":\"$HFLUSH\"}}]}}"
export MOCK_H_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w9\",\"pane_id\":\"w9:p1\",\"cwd\":\"$HFLUSH/deep\"}]}}"
export MOCK_H_CLOSE_TOUCH="$HFLUSH/flushed-by-herdr.txt"
run "$REPO" wt-rm herdr-flush
rc_is 1 "U14 dirt flushed by Herdr shutdown is caught"
has "closing Herdr workspaces and app spaces left changes" "U14 check 2 reports the flush"
[[ -f "$REPO/herdr-flush-teardown-ran" ]] && _fail "U14 teardown does not run" || _pass "U14 teardown does not run"

# U15: a stopped default session that remembers the checkout refuses.
setup
run "$REPO" wt herdr-stopped
HSTOP="$HOME/Code/Org/repo-herdr-stopped"
mkdir -p "$ROOTTMP/default"
print -r -- "{\"version\":3,\"workspaces\":[{\"id\":\"w10\",\"tabs\":[{\"panes\":{\"1\":{\"cwd\":\"$HSTOP\"}}}]}]}" \
  > "$ROOTTMP/default/session.json"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true false)")"
run "$REPO" wt-rm herdr-stopped
rc_is 1 "U15 persisted state in the stopped default session blocks removal"
has "stopped Herdr session 'default'" "U15 the refusal identifies the session"
has "Start it with: herdr" "U15 the refusal gives the recovery command"
[[ -d "$HSTOP" ]] && _pass "U15 the checkout survives" || _fail "U15 the checkout survives"

# U16: unrelated stopped state does not block removal.
setup
run "$REPO" wt unrelated-state
UNRELATED="$HOME/Code/Org/repo-unrelated-state"
mkdir -p "$ROOTTMP/default"
print -r -- '{"version":3,"workspaces":[{"id":"w1","tabs":[{"panes":{"1":{"cwd":"/somewhere/else"}}}]}]}' \
  > "$ROOTTMP/default/session.json"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true false)")"
run "$REPO" wt-rm unrelated-state
rc_is 0 "U16 unrelated stopped Herdr state does not block removal"

# U17: invalid session discovery fails closed before anything is disrupted.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && touch "$WT_MAIN/bad-state-teardown-ran"
exit 0'
run "$REPO" wt bad-herdr-state
BADSTATE="$HOME/Code/Org/repo-bad-herdr-state"
export MOCK_H_SESSION_LIST='not-json'
run "$REPO" wt-rm bad-herdr-state
rc_is 1 "U17 invalid Herdr session discovery fails closed"
has "invalid session list" "U17 the malformed response is diagnosed"
[[ -f "$REPO/bad-state-teardown-ran" ]] && _fail "U17 teardown is skipped" || _pass "U17 teardown is skipped"

# U18: running-but-unreachable is not "stopped".
setup
run "$REPO" wt unreachable-herdr
UNREACHABLE="$HOME/Code/Org/repo-unreachable-herdr"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)")"
export MOCK_H_WORKSPACES='{"error":{"code":"server_not_running","message":"not reachable"}}'
run "$REPO" wt-rm unreachable-herdr
rc_is 1 "U18 a running-but-unreachable Herdr session fails closed"
has "reported running but its API is unreachable" "U18 the discrepancy is explicit"
[[ -d "$UNREACHABLE" ]] && _pass "U18 the checkout survives" || _fail "U18 the checkout survives"

# U20: a refusal found only in the SECOND target session still blocks every close. The
# default session's own w7 must stay open.
setup
run "$REPO" wt second-ses
HSECOND="$HOME/Code/Org/repo-second-ses"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false true)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HSECOND\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
export MOCK_H_TEAM_WORKSPACES='{"result":{"workspaces":[{"workspace_id":"w5","label":"scratch"}]}}'
export MOCK_H_TEAM_PANES="{\"result\":{\"panes\":[{\"workspace_id\":\"w5\",\"pane_id\":\"w5:p3\",\"cwd\":\"$HSECOND/lib\"}]}}"
HERDR_SESSION=team run "$REPO" wt-rm second-ses
rc_is 1 "U20 a foreign pane in the second session refuses removal"
has "w5:p3" "U20 the refusal names the pane"
has "session 'team'" "U20 the refusal names the session"
hunlogged "workspace close" "U20 nothing is closed in either session"
[[ -d "$HSECOND" ]] && _pass "U20 the checkout survives" || _fail "U20 the checkout survives"

# U21: a stopped second session that remembers the checkout blocks every close too.
setup
run "$REPO" wt second-stopped
HSTOP2="$HOME/Code/Org/repo-second-stopped"
mkdir -p "$ROOTTMP/team"
print -r -- "{\"version\":3,\"workspaces\":[{\"id\":\"w3\",\"tabs\":[{\"panes\":{\"1\":{\"cwd\":\"$HSTOP2\"}}}]}]}" \
  > "$ROOTTMP/team/session.json"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json team false false)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HSTOP2\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team run "$REPO" wt-rm second-stopped
rc_is 1 "U21 a stopped second session remembering the checkout refuses removal"
has "stopped Herdr session 'team'" "U21 the refusal identifies the session"
has "Start it with: herdr session attach team" "U21 the refusal gives the attach command"
hunlogged "workspace close" "U21 nothing is closed in either session"
[[ -d "$HSTOP2" ]] && _pass "U21 the checkout survives" || _fail "U21 the checkout survives"

# U21b: a session name with ! is single-quoted in the commands the refusals print.
setup
run "$REPO" wt second-bang
HBANG="$HOME/Code/Org/repo-second-bang"
mkdir -p "$ROOTTMP/te!am"
print -r -- "{\"version\":3,\"workspaces\":[{\"id\":\"w3\",\"tabs\":[{\"panes\":{\"1\":{\"cwd\":\"$HBANG\"}}}]}]}" \
  > "$ROOTTMP/te!am/session.json"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true true)" "$(session_json 'te!am' false false)")"
export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"w7\",\"worktree\":{\"checkout_path\":\"$HBANG\"}}]}}"
export MOCK_H_PANES='{"result":{"panes":[]}}'
HERDR_SESSION='te!am' run "$REPO" wt-rm second-bang
rc_is 1 "U21b a stopped session named with ! refuses removal"
has "Start it with: herdr session attach 'te!am'" "U21b the attach command quotes the name"
unset HERDR_SESSION
run "$REPO" wt-rm second-bang
rc_is 1 "U21b a running foreign session named with ! refuses removal"
has "herdr session delete 'te!am'" "U21b the delete command quotes the name"

# U22: the stopped default session is listed FIRST and the running one LAST, so the
# caller's `session_dir` still holds the running session's directory when the stopped one
# is inspected. `_wt_stopped_herdr_has_checkout` must read the state under its own $2; a
# combined `local` line would read the caller's directory and fail open.
setup
run "$REPO" wt stopped-first
HSTOP3="$HOME/Code/Org/repo-stopped-first"
mkdir -p "$ROOTTMP/default"
print -r -- "{\"version\":3,\"workspaces\":[{\"id\":\"w3\",\"tabs\":[{\"panes\":{\"1\":{\"cwd\":\"$HSTOP3\"}}}]}]}" \
  > "$ROOTTMP/default/session.json"
export MOCK_H_SESSION_LIST="$(sessions "$(session_json default true false)" "$(session_json team false true)")"
export MOCK_H_TEAM_WORKSPACES='{"result":{"workspaces":[]}}'
export MOCK_H_TEAM_PANES='{"result":{"panes":[]}}'
HERDR_SESSION=team run "$REPO" wt-rm stopped-first
rc_is 1 "U22 a stopped default session listed before a running one still refuses removal"
has "stopped Herdr session 'default'" "U22 the refusal identifies the stopped session"
hunlogged "workspace close" "U22 nothing is closed"
[[ -d "$HSTOP3" ]] && _pass "U22 the checkout survives" || _fail "U22 the checkout survives"

# Library functions must use `builtin cd`: they must not depend on whatever an interactive
# shell binds `cd` to, because the `zsh -ic` shells that Herdr popups run never reach a
# prompt.
OUT="$(grep -nE '(^|[^[:alnum:]_.])cd ' "$FUNCS" | grep -vE 'builtin cd|command cd' | grep -vE '^[0-9]+: *#')"
[[ -z "$OUT" ]] \
  && _pass "library functions use builtin cd, never alias-expandable bare cd" \
  || _fail "library functions use builtin cd, never alias-expandable bare cd"

print -r -- ""
print -r -- "V. wt-rm — a live process inside the checkout blocks removal"

# The husk this guards against: closing a Herdr workspace escalates SIGHUP → SIGTERM →
# SIGKILL over roughly half a second across the pane's process group, so everything
# still in that group dies. The signal follows group membership, not ancestry, so a
# process that has left for a session of its own — setsid, a
# double-forked daemon, anything a project starts detached — survives that, keeps its
# cwd inside the checkout, and writes the directory back into existence after
# `git worktree remove` has deleted it. Herdr's own state cannot see such a process:
# it is no longer in any pane. The OS is the only remaining witness.
setup
run "$REPO" wt live-cwd
LIVE="$HOME/Code/Org/repo-live-cwd"
export MOCK_LSOF_SPEC="$(lsof_spec 1 launchd / 4242 redis-server "$LIVE")"
run "$REPO" wt-rm live-cwd
rc_is 1 "a process whose cwd is the checkout blocks removal"
has "still in use by a running process" "the refusal names the reason"
has "4242" "the refusal names the pid so it can be stopped"
has "redis-server" "the refusal names the command"
[[ -d "$LIVE" ]] && _pass "the checkout survives a live process" \
                      || _fail "the checkout survives a live process"
run "$REPO" git worktree list --porcelain
has "$LIVE" "the checkout is still a registered worktree after the refusal"

# A daemon almost never sits at the top of the checkout; it sits in log/, tmp/ or a
# service subdirectory. Matching only the exact path would miss every realistic case.
setup
run "$REPO" wt live-deep
DEEP="$HOME/Code/Org/repo-live-deep"
export MOCK_LSOF_SPEC="$(lsof_spec 77 sidekiq "$DEEP/log/nested")"
run "$REPO" wt-rm live-deep
rc_is 1 "a process whose cwd is below the checkout blocks removal"
[[ -d "$DEEP" ]] && _pass "the checkout survives a process nested inside it" \
                      || _fail "the checkout survives a process nested inside it"

# Sibling worktrees of the same repo differ by a suffix on one path — repo-a and
# repo-a-extra live next to each other by construction. A plain string-prefix test
# would let a process in one worktree veto removal of the other forever.
setup
run "$REPO" wt live-sib
SIB="$HOME/Code/Org/repo-live-sib"
export MOCK_LSOF_SPEC="$(lsof_spec 90 nvim "${SIB}-extra" 91 nvim "${SIB}x/deep")"
run "$REPO" wt-rm live-sib
rc_is 0 "a process in a sibling path that merely shares a prefix does not block removal"
[[ -d "$SIB" ]] && _fail "the checkout is removed when only siblings are busy" \
                     || _pass "the checkout is removed when only siblings are busy"

# Closing a workspace ends some processes only after a delay, so check 4 re-scans for up
# to 5 s before refusing, and the schedule is the assertion. (Codex's daemon keeps a
# thread's MCP servers for ~60 s, far beyond this; section W covers how wt-rm frees them.)
setup
run "$REPO" wt grace-clears
GC="$HOME/Code/Org/repo-grace-clears"
export MOCK_LSOF_BUSY_N=3 MOCK_LSOF_BUSY_SPEC="$(lsof_spec 1 launchd / 5150 node_repl "$GC")"
: > "$LLOG"; : > "$SLOG"
run "$REPO" wt-rm grace-clears
rc_is 0 "a process that exits within the grace period does not block removal"
eq "$(<$SLOG)" $'0.5\n0.5\n0.5' "removal proceeds after exactly three 0.5 s polls"
[[ -d "$GC" ]] && _fail "the checkout is removed once the scan clears" \
               || _pass "the checkout is removed once the scan clears"

setup
run "$REPO" wt grace-stays
GS="$HOME/Code/Org/repo-grace-stays"
export MOCK_LSOF_SPEC="$(lsof_spec 1 launchd / 5150 node_repl "$GS" 5151 "Google Chrome H" "$GS/log")"
: > "$SLOG"
: > "$LLOG"
# A caller's IFS must not reach the kill command's separators.
IFS=: run "$REPO" wt-rm grace-stays
rc_is 1 "a process still there after the grace period blocks removal"
has "still in use by a running process after waiting 5 s" "the refusal says it waited"
has "Herdr's workspaces and app spaces for this checkout are closed already" "the refusal says the app spaces are closed too"
# He pastes these two lines, so each stands alone and the kill carries every listed pid.
hasline "    5151 Google Chrome H" "the refusal lists a command with spaces whole"
has "yourself" "the refusal says stopping them is his to do"
has ".worktreehook teardown" "the refusal keeps the teardown hint"
hasline "        kill 5150 5151" "the refusal gives one kill command with every pid"
hasline "        wt-rm grace-stays" "the refusal gives the retry command on its own line"
r_k=$(oline "        kill 5150 5151"); r_w=$(oline "        wt-rm grace-stays")
[[ -n "$r_k" && -n "$r_w" ]] && (( r_w == r_k + 1 )) \
  && _pass "the retry follows the kill command" || _fail "the retry follows the kill command"
eq "$(wc -l < "$SLOG" | tr -d ' ')" "10" "it polled exactly ten times"
eq "$(sort -u "$SLOG")" "0.5" "every poll sleeps 0.5 s"
eq "$(grep -c . "$LLOG")" "11" "it scans once more after the last sleep"
[[ -d "$GS" ]] && _pass "the checkout survives the refusal" || _fail "the checkout survives the refusal"
eq "$(lock_reason_of "$GS")" "wt-managed; remove with command wt-rm" "the registration survives the refusal"
run "$REPO" git branch --list --format='%(refname:short)' grace-stays
eq "$OUT" "grace-stays" "the branch survives the refusal"

setup
run "$REPO" wt grace-fails
GF="$HOME/Code/Org/repo-grace-fails"
export MOCK_LSOF_BUSY_N=1 MOCK_LSOF_BUSY_SPEC="$(lsof_spec 1 launchd / 5150 node_repl "$GF")" \
       MOCK_LSOF_THEN_FAIL=1
: > "$LLOG"; : > "$SLOG"
run "$REPO" wt-rm grace-fails
rc_is 1 "a scan that fails during the grace period fails closed"
has "could not scan for processes still in $GF" "the refusal names the failed scan"
eq "$(wc -l < "$SLOG" | tr -d ' ')" "1" "polling stops at the failed scan"
[[ -d "$GF" ]] && _pass "the checkout survives the failed scan" || _fail "the checkout survives the failed scan"
eq "$(lock_reason_of "$GF")" "wt-managed; remove with command wt-rm" "the registration survives the failed scan"
run "$REPO" git branch --list --format='%(refname:short)' grace-fails
eq "$OUT" "grace-fails" "the branch survives the failed scan"

# Ordering is the whole design of this check. Stopping project services is exactly
# what .worktreehook teardown is for, so scanning before teardown would refuse every
# repository that does the right thing. The scan belongs after teardown, where the
# invariant is "everything that should have stopped has stopped", and before Git
# deletes any files.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo teardown-hook >> "$LLOG"
exit 0'
run "$REPO" wt live-order
run "$REPO" wt-rm live-order
rc_is 0 "the ordering fixture removes the worktree normally"
eq "$(sed -n 1p "$LLOG")" "teardown-hook" "teardown runs before the process scan"
[[ "$(sed -n 2p "$LLOG")" == *"-F"* ]] && _pass "the process scan runs after teardown" \
                                        || _fail "the process scan runs after teardown"

# Fail closed, like every other unverifiable state in this lifecycle: an unreadable
# answer is not the same as an empty one.
setup
run "$REPO" wt no-teardown
NOTD="$HOME/Code/Org/repo-no-teardown"
NOTDP=$(mkd)
for b in env git mkdir mktemp rm tee grep; do ln -s "$(command -v $b)" "$NOTDP/$b"; done
ln -s "$STUBS/xreview-rpc" "$NOTDP/xreview-rpc"   # the release must pass to reach check 4
OUT="$(cd "$REPO" && source "$FUNCS" && export PATH="$NOTDP" && wt-rm no-teardown 2>&1)"; RC=$?
rc_is 1 "a missing wt-teardown aborts removal instead of skipping the scan"
has "could not scan for processes" "the abort says the scan could not run"
[[ -d "$NOTD" ]] && _pass "the checkout survives when processes cannot be scanned" \
                 || _fail "the checkout survives when processes cannot be scanned"

# The status that matters is the one belonging to the listing actually parsed. Reading
# the listing in a second, unchecked invocation means a scan that failed *after*
# emitting some of its records is indistinguishable from a clean checkout — the records
# it never got to is exactly where the occupant would have been.
setup
run "$REPO" wt lsof-once
ONCE="$HOME/Code/Org/repo-lsof-once"
run "$REPO" wt-rm lsof-once
rc_is 0 "the single-invocation fixture removes the worktree normally"
eq "$(grep -c . "$LLOG")" "1" "the process list is read in exactly one invocation"

# --- squash-merged branches -------------------------------------------------
#
# `git branch -d` tests ancestry, not content. A squash-merge rewrites the branch
# into one new commit on the base, so none of the branch's own commits are
# ancestors of it and -d refuses — even though every line of the work is already
# in. GitLab squash-merges by default, so this is the normal end of an MR here,
# not an edge case. wt-rm asks three content questions after -d: do the branch's
# commits have copies in the base (rebase), does one base commit carry its whole
# change (squash), and does merging it into the base still change anything
# (merge-tree)? A one-commit squash is also a rebase copy, so sq1 and sq2 are
# answered by the first question; sq3 and sq4 keep the unmerged shapes. The rb
# cases below pin each of the three tests, rb12 the merge-tree one.

setup
run "$REPO" wt sq1
print -r -- "sq1" > "$HOME/Code/Org/repo-sq1/sq1.txt"
git -C "$HOME/Code/Org/repo-sq1" add -A
git -C "$HOME/Code/Org/repo-sq1" commit -q -m "work 1"
git -C "$HOME/Code/Org/repo-sq1" commit -q --allow-empty -m "work 2"
git -C "$REPO" merge --squash -q sq1 >/dev/null 2>&1
git -C "$REPO" commit -q -m "squash: sq1"
run "$REPO" wt-rm sq1
rc_is 0 "squash-merged worktree is removed"
hasnt "not fully merged" "no unmerged warning when the content is all in the base"
run "$REPO" git branch --list sq1
eq "$OUT" "" "squash-merged branch is deleted (ancestry says no, content says yes)"

# The naive `git diff <base> <branch>` test passes above and fails here: once any
# other MR lands, the base tree no longer equals the branch tree. Detection must
# survive the base moving on, or it silently stops working after the first merge.
setup
run "$REPO" wt sq2
print -r -- "sq2" > "$HOME/Code/Org/repo-sq2/sq2.txt"
git -C "$HOME/Code/Org/repo-sq2" add -A
git -C "$HOME/Code/Org/repo-sq2" commit -q -m "work"
git -C "$REPO" merge --squash -q sq2 >/dev/null 2>&1
git -C "$REPO" commit -q -m "squash: sq2"
git -C "$REPO" commit -q --allow-empty -m "a later, unrelated MR"
run "$REPO" wt-rm sq2
run "$REPO" git branch --list sq2
eq "$OUT" "" "squash-merge is still detected after the base branch advances"

# Safety: real unmerged content must still be kept. The existing empty-commit case
# covers ancestry; this one proves the content test itself does not false-positive.
setup
run "$REPO" wt sq3
print -r -- "unmerged work" > "$HOME/Code/Org/repo-sq3/sq3.txt"
git -C "$HOME/Code/Org/repo-sq3" add -A
git -C "$HOME/Code/Org/repo-sq3" commit -q -m "genuinely unmerged"
run "$REPO" wt-rm sq3
has "not fully merged" "a branch with real unmerged content is kept"
run "$REPO" git branch --list sq3
[[ -n "$OUT" ]] && _pass "the kept branch still exists" \
                || _fail "the kept branch still exists"

# Partly merged: one commit squashed in, another added after. Content still
# differs, so this must be kept too — the check is all-or-nothing, not "most of it".
setup
run "$REPO" wt sq4
print -r -- "first" > "$HOME/Code/Org/repo-sq4/a.txt"
git -C "$HOME/Code/Org/repo-sq4" add -A
git -C "$HOME/Code/Org/repo-sq4" commit -q -m "first"
git -C "$REPO" merge --squash -q sq4 >/dev/null 2>&1
git -C "$REPO" commit -q -m "squash: sq4 (partial)"
print -r -- "second" > "$HOME/Code/Org/repo-sq4/b.txt"
git -C "$HOME/Code/Org/repo-sq4" add -A
git -C "$HOME/Code/Org/repo-sq4" commit -q -m "added after the merge"
run "$REPO" wt-rm sq4
has "not fully merged" "a partly-merged branch is kept"

# --- rebase- and squash-merged branches, after the base has moved on ---------
#
# The merge-tree question above stops working once a later base commit touches the lines
# the merged work touched: the in-memory merge then conflicts. A rebase-merge copies every
# commit onto the base, and a GitLab squash lands one commit with the branch's whole
# change. wt-rm finds the copies by verbatim patch id and accepts one only when replaying
# the change onto the copy's parent reproduces the copy's tree. The cases below move the
# base before copying, so the copies get new SHAs and `git branch -d` refuses them.
#
# Every fixture command goes through rbc or rb_do, which record a failure in RB_BAD, and
# each case asserts once with rb_built that its fixture was built: a broken fixture would
# otherwise keep the branch for the wrong reason and still pass.

RB_BAD=""
rbc() {   # rbc <dir> <file> <msg> <line>... — write <file> as those lines, commit it
  local d="$1" f="$2" m="$3"; shift 3
  print -rl -- "$@" > "$d/$f"
  { git -C "$d" add -A && git -C "$d" commit -q -m "$m" } || RB_BAD+="[rbc $d $f $m] "
}
rb_do() {   # rb_do <command>... — a fixture command, output discarded, failure recorded
  "$@" >/dev/null 2>&1 || RB_BAD+="[$*] "
}
rb_built() {   # rb_built <label> — assert that no fixture command of the case failed
  OUT="$RB_BAD"
  [[ -z "$RB_BAD" ]] && _pass "$1 fixture: every setup command succeeded" \
                     || _fail "$1 fixture: every setup command succeeded"
}
rb_dup() {   # rb_dup <dir> <msg> <first> <second> — dup.txt: two identical blocks, one word differing
  rbc "$1" dup.txt "$2" A1 A2 A3 "$3" A4 A5 A6 ---- A1 A2 A3 "$4" A4 A5 A6
}
rb_seed_dup() { rb_dup "$REPO" dups old old }
rb_seed_l5() { rbc "$REPO" log.txt seed5 l1 l2 l3 l4 l5 }
rb_start() {   # rb_start <slug> [<seed-fn>] — fresh repo with a seeded log.txt, <seed-fn> run on it, and the worktree
  RB_BAD=""
  setup
  rbc "$REPO" log.txt seed l1 l2 l3
  [[ -z "${2:-}" ]] || "$2"
  run "$REPO" wt "$1"
  [[ "$RC" == 0 ]] || RB_BAD+="[wt $1] "
  WT="$HOME/Code/Org/repo-$1"
}
rb_pid() {   # rb_pid <from> <to> — the verbatim patch id of that change
  local out
  out="$(git -C "$REPO" diff-tree -p --full-index --no-renames "$1" "$2" | git patch-id --verbatim)"
  print -r -- "${out%% *}"
}
rb_gone() {   # rb_gone <slug> <how> <base> <label> — after `run "$REPO" wt-rm <slug>`
  rc_is 0 "$4: the worktree is removed"
  has "deleted branch $1 ($2" "$4: the deletion line names the $2 test"
  has " in $3" "$4: the deletion line names the base $3"
  hasnt "not fully merged" "$4: no kept warning"
  run "$REPO" git branch --list --format='%(refname:lstrip=2)' "$1"
  eq "$OUT" "" "$4: the branch is deleted"
}
rb_kept() {   # rb_kept <slug> <label> — after `run "$REPO" wt-rm <slug>`
  rc_is 0 "$2: the worktree is removed"
  has "branch $1 kept (not fully merged)" "$2: wt-rm says the branch is kept"
  run "$REPO" git branch --list --format='%(refname:lstrip=2)' "$1"
  eq "$OUT" "$1" "$2: the branch still exists"
}

# rb1 (rebase-merge, then a conflicting base commit): the branch's two commits are
# cherry-picked onto a moved base, then a later base commit edits the same line. The
# merge-tree test conflicts here. Catches: no rebase test, so the branch is kept. The
# diff configuration is hostile on purpose: ids from `git diff` would differ or vanish.
rb_start rb1
rb_do git -C "$REPO" config diff.noprefix true
rb_do git -C "$REPO" config color.diff always
rbc "$WT" log.txt a l1 l2 l3 rb1-a
rbc "$WT" feature.txt b f1
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick main..rb1
rbc "$REPO" log.txt later l1 l2 l3 "rb1-a CHANGED"
rb_built rb1
[[ "$(git -C "$REPO" rev-parse main~2)" != "$(git -C "$REPO" rev-parse rb1~1)" ]] \
  && _pass "rb1 fixture: the copy has a new SHA, so git branch -d refuses it" \
  || _fail "rb1 fixture: the copy has a new SHA, so git branch -d refuses it"
run "$REPO" wt-rm rb1
rb_gone rb1 rebase-merged main "rb1 rebase-merge then conflicting commit"

# rb2 (GitLab squash, then a conflicting base commit): a squash commit with the
# merge-base as parent and the branch's tree, merged --no-ff, then a later commit on the
# same line. Catches: no squash test, so the branch is kept.
rb_start rb2
rbc "$WT" log.txt a l1 l2 l3 rb2-a
rbc "$WT" feature.txt b f1
rbc "$REPO" other.txt "base moves" o1
SQ=$(git -C "$REPO" commit-tree "rb2^{tree}" -p "$(git -C "$REPO" merge-base main rb2)" -m squash) \
  || RB_BAD+="[commit-tree] "
rb_do git -C "$REPO" merge -q --no-ff -m "merge rb2" "$SQ"
rbc "$REPO" log.txt later l1 l2 l3 "rb2-a CHANGED"
rb_built rb2
run "$REPO" wt-rm rb2
rb_gone rb2 squash-merged main "rb2 squash-merge then conflicting commit"

# rb3 (one unmerged commit among copied ones): only the first of two commits landed.
# Catches: a rebase test that accepts "most of it".
rb_start rb3
rbc "$WT" a.txt a a1
rbc "$WT" b.txt b b1
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb3~1
rb_built rb3
run "$REPO" wt-rm rb3
rb_kept rb3 "rb3 one commit not copied"

# rb4 (no net change): the branch adds a change and reverts it, and both are copied.
# Catches: the new tests running before, or without, the no-net-change guard.
rb_start rb4
rbc "$WT" x.txt add x1
rb_do git -C "$WT" revert --no-edit HEAD
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick main..rb4
rb_built rb4
run "$REPO" wt-rm rb4
rb_kept rb4 "rb4 no net change"

# rb5 (repeated block, one commit): the branch changes the first of two identical blocks
# and a base commit makes the same change to the second: equal patch ids, but the
# branch's change never landed. Catches: a rebase test without the replay check.
rb_start rb5 rb_seed_dup
rb_dup "$WT" chg new old
rb_dup "$REPO" chg old new
rb_built rb5
[[ -n "$(rb_pid rb5^ rb5)" && "$(rb_pid rb5^ rb5)" == "$(rb_pid main^ main)" ]] \
  && _pass "rb5 fixture: the branch and base commits have the same patch id" \
  || _fail "rb5 fixture: the branch and base commits have the same patch id"
run "$REPO" wt-rm rb5
rb_kept rb5 "rb5 repeated block, one commit"

# rb6 (merge commit with content of its own): the branch's merge commit adds c.txt, which
# the base lacks; its other commits are copied. Catches: a rebase test that ignores
# merge commits.
rb_start rb6
rbc "$WT" a.txt c1 a1
rb_do git -C "$WT" switch -q -c rb6-side main
rbc "$WT" b.txt s b1
rb_do git -C "$WT" switch -q rb6
rb_do git -C "$WT" merge -q --no-ff --no-commit rb6-side
print own > "$WT/c.txt"
rb_do git -C "$WT" add -A
rb_do git -C "$WT" commit -q -m merge
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb6~1 rb6-side
rb_built rb6
run "$REPO" wt-rm rb6
rb_kept rb6 "rb6 merge commit with its own content"

# rb7 (repeated patch): the branch applies a change, reverts it and applies it again; the
# base has copies of the first two only. Catches, each on its own: set instead of
# multiset matching in the rebase test, and a squash test that does not stand aside for
# one of the branch's own commits.
rb_start rb7
rbc "$WT" x.txt apply x1
rb_do git -C "$WT" revert --no-edit HEAD
rbc "$WT" x.txt again x1
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb7~2 rb7~1
rb_built rb7
run "$REPO" wt-rm rb7
rb_kept rb7 "rb7 repeated patch"

# rb8 (repeated block, whole change): as rb5, but the branch reaches its change in two
# commits, so only the squash test can match it. Catches: a squash test without the
# replay check.
rb_start rb8 rb_seed_dup
rb_dup "$WT" step1 mid old
rb_dup "$WT" step2 new old
rb_dup "$REPO" chg old new
rb_built rb8
[[ -n "$(rb_pid "$(git -C "$REPO" merge-base main rb8)" rb8)" \
   && "$(rb_pid "$(git -C "$REPO" merge-base main rb8)" rb8)" == "$(rb_pid main^ main)" ]] \
  && _pass "rb8 fixture: the branch's whole change and the base commit have the same patch id" \
  || _fail "rb8 fixture: the branch's whole change and the base commit have the same patch id"
run "$REPO" wt-rm rb8
rb_kept rb8 "rb8 repeated block, whole change"

# rb9 (the merge is visible only on origin/HEAD): local main is stale, so the second base
# must get the new tests too, and the message must name it. Catches: the new tests
# running against the first base only.
rb_start rb9
rbc "$WT" log.txt a l1 l2 l3 rb9-a
rb_do git -C "$REPO" switch -q -c up
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb9
rbc "$REPO" log.txt later l1 l2 l3 "rb9-a CHANGED"
rb_do git -C "$REPO" switch -q main
rb_do git -C "$REPO" update-ref refs/remotes/origin/main up
rb_do git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
rb_built rb9
run "$REPO" wt-rm rb9
rb_gone rb9 rebase-merged origin/main "rb9 merged on origin/HEAD only"

# rb10 (an empty commit among copied ones): it has no patch id, so it neither blocks nor
# matches. Catches: a rebase test that keeps the branch because a commit has no id.
rb_start rb10
rbc "$WT" log.txt a l1 l2 l3 rb10-a
rb_do git -C "$WT" commit -q --allow-empty -m empty
rbc "$WT" feature.txt b f1
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb10~2 rb10
rbc "$REPO" log.txt later l1 l2 l3 "rb10-a CHANGED"
rb_built rb10
run "$REPO" wt-rm rb10
rb_gone rb10 rebase-merged main "rb10 empty commit among copied ones"

# rb11 (the replay fails after printing a tree): the real git prints the matching tree and
# the stub then exits 128. Catches: a replay check that trusts the output over the exit
# status.
rb_start rb11
rbc "$WT" log.txt a l1 l2 l3 rb11-a
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb11
rbc "$REPO" log.txt later l1 l2 l3 "rb11-a CHANGED"
rb_built rb11
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='merge-tree --write-tree' WT_FAIL_NTH=1 WT_FAIL_LOG="$FLOG" \
  run "$REPO" wt-rm rb11
[[ "$(sed -n 1p "$FLOG")" == *"--merge-base="* ]] \
  && _pass "rb11 fixture: the first merge-tree call is the replay" \
  || _fail "rb11 fixture: the first merge-tree call is the replay"
rb_kept rb11 "rb11 failing replay"

# rb12 (the merge-tree fallback): the base commit that applied the work sits next to a line
# changed by an earlier base commit (context drift), so its patch id differs from the
# branch's and neither patch-id test can match, but merging the branch into the base
# still changes nothing. Pins the merge-tree fallback for a merge the patch-id tests
# cannot see (spec, Order 3). Catches: a dropped or broken fallback, which keeps the branch.
rb_start rb12 rb_seed_l5
rbc "$WT" log.txt a l1 l2 A l4 l5
rbc "$WT" feature.txt b f1
rbc "$REPO" log.txt "base moves" L1 l2 l3 l4 l5
print -rl -- L1 l2 A l4 l5 > "$REPO/log.txt"
print -rl -- f1 > "$REPO/feature.txt"
rb_do git -C "$REPO" add -A
rb_do git -C "$REPO" commit -q -m "lands the work"
rb_built rb12
run "$REPO" wt-rm rb12
rb_gone rb12 merged main "rb12 merge-tree fallback"

# rb13 (the patch-id pipeline fails after printing): the real git prints the commit list
# and the stub then exits 128, while the rest of the pipeline succeeds on it. Pins that a
# patch-id pipeline whose first command fails after printing keeps the branch. Catches:
# judging by the output alone (a dropped pipefail).
rb_start rb13
rbc "$WT" log.txt a l1 l2 l3 rb13-a
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb13
rbc "$REPO" log.txt later l1 l2 l3 "rb13-a CHANGED"
rb_built rb13
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='rev-list --no-merges' WT_FAIL_NTH=1 WT_FAIL_LOG="$FLOG" \
  run "$REPO" wt-rm rb13
[[ "$(sed -n 1p "$FLOG")" == *"rev-list --no-merges"* ]] \
  && _pass "rb13 fixture: the first rev-list --no-merges call is in the patch-id pipeline" \
  || _fail "rb13 fixture: the first rev-list --no-merges call is in the patch-id pipeline"
rb_kept rb13 "rb13 failing patch-id pipeline"

# rb14 (a commit hidden by submodule ignore configuration): .gitmodules sets ignore = all
# for sub, so plumbing diff shows no change for the branch's gitlink-only commit unless it
# is told otherwise. The branch's visible commit is copied, a later base commit edits the
# same line, and the bump never reached the base. Pins that a commit hidden by submodule
# ignore configuration still counts. Catches: patch ids computed without
# --ignore-submodules=none, which skip the hidden commit and delete the branch.
rb_seed_sub() {
  print -rl -- '[submodule "sub"]' $'\tpath = sub' $'\turl = ./sub' $'\tignore = all' > "$REPO/.gitmodules"
  rb_do mkdir "$REPO/sub"
  rb_do git -C "$REPO" update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,sub
  rb_do git -C "$REPO" add .gitmodules
  rb_do git -C "$REPO" commit -q -m "submodule"
}
rb_start rb14 rb_seed_sub
rbc "$WT" log.txt a l1 l2 l3 rb14-a
rb_do git -C "$WT" update-index --cacheinfo 160000,2222222222222222222222222222222222222222,sub
rb_do git -C "$WT" commit -q -m "bump sub"
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick rb14~1
rbc "$REPO" log.txt later l1 l2 l3 "rb14-a CHANGED"
rb_built rb14
[[ "$(git -C "$REPO" rev-parse --verify -q main:sub)" == 1111111111111111111111111111111111111111 \
   && "$(git -C "$REPO" rev-parse --verify -q rb14:sub)" == 2222222222222222222222222222222222222222 ]] \
  && _pass "rb14 fixture: the base keeps the old gitlink and the branch bumps it" \
  || _fail "rb14 fixture: the base keeps the old gitlink and the branch bumps it"
run "$REPO" wt-rm rb14
rb_kept rb14 "rb14 commit hidden by submodule ignore"

# rb15 (a tag with the branch's name): the tag marks the branch's first commit, which the
# base has a copy of, while the branch carries a second commit the base lacks. Pins that
# the branch itself is judged, not a tag of the same name. Catches: revision arguments that
# use the short name, which git resolves to the tag first, so the unmerged commit goes
# unseen and `git branch -D` deletes the branch. The checkout is deleted by hand first and
# wt-rm finishes the removal: with the tag in place a live checkout's `symbolic-ref --short
# HEAD` reads `heads/rb15` and wt-rm refuses it before it reaches the branch.
rb_start rb15
rbc "$WT" a.txt a a1
rbc "$WT" b.txt b b1
rb_do git -C "$REPO" tag rb15 refs/heads/rb15~1
rb_do command rm -rf "$WT"
rbc "$REPO" other.txt "base moves" o1
rb_do git -C "$REPO" cherry-pick refs/heads/rb15~1
rbc "$REPO" a.txt later "a1 CHANGED"
rb_built rb15
[[ "$(git -C "$REPO" rev-parse refs/tags/rb15)" == "$(git -C "$REPO" rev-parse refs/heads/rb15~1)" ]] \
  && _pass "rb15 fixture: the tag marks the branch's first commit" \
  || _fail "rb15 fixture: the tag marks the branch's first commit"
run "$REPO" wt-rm rb15
rb_kept rb15 "rb15 tag with the branch's name"

print -r -- ""
print -r -- "W. wt-rm — the checkout's Codex sessions are released before check 4"

# Codex's daemon keeps a thread loaded, and its MCP helpers running inside the checkout, for
# about 60 s after the TUI goes, so wt-rm asks it to release them. Only exit 5 (daemon
# unreachable, no restore owed) continues without a release: any other status may have left
# a session archived, and the retry restores it.
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo teardown-hook >> "$LLOG"
exit 0'
run "$REPO" wt rel-order
RO="$HOME/Code/Org/repo-rel-order"
export MOCK_XRPC_TO_LLOG=1
run "$REPO" wt-rm rel-order
rc_is 0 "W1 the release fixture removes the worktree normally"
eq "$(sed -n 1p "$LLOG")" "teardown-hook" "W1 teardown runs first"
eq "$(sed -n 2p "$LLOG")" "xreview-rpc" "W1 the release runs after teardown and check 3"
[[ "$(sed -n 3p "$LLOG")" == *"-F"* ]] && _pass "W1 check 4 scans after the release" \
                                        || _fail "W1 check 4 scans after the release"
eq "$(<$XLOG)" $'---\nrelease\n--dir\n'"$RO"$'\n---\narchive-checkout\n--dir\n'"$RO" \
   "W1 the release gets the checkout as one --dir argument, then the archive is asked for it"

# The release comes after check 3: teardown output Git can see refuses removal before the
# release is ever asked (the order above cannot show it, because check 3 logs nothing).
setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = teardown ] && echo report > "$WT_WORKTREE/teardown-report.txt"
exit 0'
run "$REPO" wt rel-c3
run "$REPO" wt-rm rel-c3
rc_is 1 "W1b non-ignored teardown output still aborts removal"
has "teardown left changes" "W1b check 3 is what refused"
eq "$(<$XLOG)" "" "W1b the release is not asked before check 3 has passed"

setup
run "$REPO" wt rel-ok
ROK="$HOME/Code/Org/repo-rel-ok"
export MOCK_XRPC_OUT='released th-1\nreleased th-2\n'
RT=$(mkd)
TMPDIR="$RT" run "$REPO" wt-rm rel-ok
rc_is 0 "W2 released sessions let removal proceed"
has "✓ released Codex session th-1" "W2 the first released session is reported"
has "✓ released Codex session th-2" "W2 the second released session is reported"
[[ -d "$ROK" ]] && _fail "W2 the checkout is removed" || _pass "W2 the checkout is removed"
eq "$(ls "$RT" | grep -c 'wt-rm-release')" "0" "W2 the scratch directory is removed"

# Only the "waiting for ..." progress lines of stderr are shown live; the rest is kept for a refusal.
setup
run "$REPO" wt rel-wait
export MOCK_XRPC_OUT='released e\n' \
       MOCK_XRPC_ERR='xreview-rpc: waiting for ephemeral e to unload (up to 90 s)\nxreview-rpc: noise\n'
run "$REPO" wt-rm rel-wait
rc_is 0 "W2b a release that waits still lets removal proceed"
has "xreview-rpc: waiting for ephemeral e to unload (up to 90 s)" "W2b the wait is shown live"
has "✓ released Codex session e" "W2b the released session is reported"
hasnt "xreview-rpc: noise" "W2b other stderr is not shown on success"

# The notice that another release holds the lock is a progress line too: shown live.
setup
run "$REPO" wt rel-lock
export MOCK_XRPC_OUT='released th-1\n' \
       MOCK_XRPC_ERR='xreview-rpc: waiting for another release to finish\nxreview-rpc: noise\n'
run "$REPO" wt-rm rel-lock
rc_is 0 "W2c a release that waits for the lock still lets removal proceed"
has "xreview-rpc: waiting for another release to finish" "W2c the lock wait is shown live"
has "✓ released Codex session th-1" "W2c the released session is reported"
hasnt "xreview-rpc: noise" "W2c other stderr is still not shown on success"

setup
run "$REPO" wt rel-none
run "$REPO" wt-rm rel-none
rc_is 0 "W3 nothing to release: removal proceeds"
hasnt "released Codex session" "W3 nothing to release: nothing is reported"

for st in 1 2 signal; do
  setup
  run "$REPO" wt rel-refuse
  RR="$HOME/Code/Org/repo-rel-refuse"
  if [[ $st == signal ]]; then
    export MOCK_XRPC_SIGNAL=TERM; want=143
  else
    export MOCK_XRPC_RC=$st; want=$st
  fi
  export MOCK_XRPC_OUT='released th-0\n'
  export MOCK_XRPC_ERR='xreview-rpc: th-1 is running a turn — let it finish\n'
  : > "$LLOG"
  RT=$(mkd)
  TMPDIR="$RT" run "$REPO" wt-rm rel-refuse
  rc_is 1 "W4 release status $want refuses removal"
  has "✓ released Codex session th-0" "W4 status $want: an id released before the failure is still reported"
  [[ $st == 1 ]] && eq "$(ls "$RT" | grep -c 'wt-rm-release')" "0" "W4 status 1: the scratch directory is removed"
  has "wt-rm: could not release the Codex sessions in $RR (status $want) — removal aborted. Resources may already be reclaimed." \
      "W4 status $want: the refusal names the status"
  has "    xreview-rpc: th-1 is running a turn — let it finish" "W4 status $want: the command's lines follow, indented"
  has "    Then retry: wt-rm rel-refuse" "W4 status $want: the retry is offered"
  [[ -d "$RR" ]] && _pass "W4 status $want: the checkout survives" || _fail "W4 status $want: the checkout survives"
  eq "$(lock_reason_of "$RR")" "wt-managed; remove with command wt-rm" "W4 status $want: the registration survives"
  run "$REPO" git branch --list --format='%(refname:short)' rel-refuse
  eq "$OUT" "rel-refuse" "W4 status $want: the branch survives"
  eq "$(grep -c -- '-F' "$LLOG")" "0" "W4 status $want: check 4 never runs"
done

setup
run "$REPO" wt rel-missing
RMI="$HOME/Code/Org/repo-rel-missing"
NOXR=$(mkd)
for b in env git mkdir mktemp rm tee grep; do ln -s "$(command -v $b)" "$NOXR/$b"; done
OUT="$(cd "$REPO" && source "$FUNCS" && export PATH="$NOXR" && wt-rm rel-missing 2>&1)"; RC=$?
rc_is 1 "W5 a missing xreview-rpc refuses removal"
has "(status 127)" "W5 the refusal carries the missing command's status"
[[ -d "$RMI" ]] && _pass "W5 the checkout survives" || _fail "W5 the checkout survives"

setup
run "$REPO" wt rel-noscratch
RNS="$HOME/Code/Org/repo-rel-noscratch"
TMPDIR="$ROOTTMP/does-not-exist" run "$REPO" wt-rm rel-noscratch
rc_is 1 "W4b an unusable TMPDIR refuses removal"
has "cannot create a scratch directory to release Codex sessions — refusing." "W4b it says why"
[[ -d "$RNS" ]] && _pass "W4b the checkout survives" || _fail "W4b the checkout survives"
eq "$(<$XLOG)" "" "W4b xreview-rpc is never called"

setup
run "$REPO" wt rel-down
RD="$HOME/Code/Org/repo-rel-down"
export MOCK_XRPC_RC=5 MOCK_XRPC_ERR='xreview-rpc: Codex daemon unreachable: gone\n'
run "$REPO" wt-rm rel-down
rc_is 0 "W6 an unreachable daemon with no restore owed continues"
has "wt-rm: the Codex daemon is not reachable — continuing; check 4 decides." "W6 it says it continues"
hasnt "Codex daemon unreachable: gone" "W6 the command's own diagnostic is not repeated"
[[ -d "$RD" ]] && _fail "W6 check 4 and removal still run" || _pass "W6 check 4 and removal still run"

setup
run "$REPO" wt rel-dirty
print -r -- "wip" > "$HOME/Code/Org/repo-rel-dirty/dirty.txt"
run "$REPO" wt-rm rel-dirty
rc_is 1 "W7 a dirty checkout is refused at check 1"
eq "$(<$XLOG)" "" "W7 a refusal before teardown never calls xreview-rpc"

# The archive comes last, once the checkout is gone: a failed or unconfirmed archive never
# changes wt-rm's order, refusals or exit status.
setup
run "$REPO" wt arch-ok
AO="$HOME/Code/Org/repo-arch-ok"
export MOCK_XARCH_OUT='archived th-1\n'
RT=$(mkd)
TMPDIR="$RT" run "$REPO" wt-rm arch-ok
rc_is 0 "W9 an archived thread leaves wt-rm successful"
has "✓ archived review thread th-1" "W9 the archived thread is reported"
hasnt "could not archive" "W9 a clean archive reports no failure"
[[ -d "$AO" ]] && _fail "W9 the checkout is removed" || _pass "W9 the checkout is removed"
eq "$(grep -v '^---$' "$XLOG" | tr '\n' ' ')" "release --dir $AO archive-checkout --dir $AO " "W9 archive-checkout runs after release"
eq "$(ls "$RT" | grep -c 'wt-rm-archive')" "0" "W9 the archive's scratch file is removed"
# Ruling 9: the archive is the last step, after the branch step.
W9_BR=$(oline "Deleted branch arch-ok"); W9_AR=$(oline "✓ archived review thread th-1")
(( ${W9_BR:-0} > 0 && ${W9_AR:-0} > ${W9_BR:-0} )) \
  && _pass "W9 the archive is reported after the branch step" || _fail "W9 the archive is reported after the branch step"

setup
run "$REPO" wt arch-fail
AF="$HOME/Code/Org/repo-arch-fail"
export MOCK_XARCH_RC=1 \
       MOCK_XARCH_ERR='xreview-rpc: th-1 could not be archived\nxreview-rpc: retry: xreview-rpc archive-checkout --dir /elsewhere\n'
run "$REPO" wt-rm arch-fail
rc_is 0 "W10 a failed archive never changes wt-rm's status"
has "wt-rm: could not archive every review thread of $AF (status 1); the removal stands." "W10 the failure is named with its status"
has "    xreview-rpc: th-1 could not be archived" "W10 the command's error follows, indented"
hasnt "retry: xreview-rpc archive-checkout --dir /elsewhere" "W10 the command's own retry line is left out"
has "    Retry: xreview-rpc archive-checkout --dir $AF" "W10 wt-rm's retry command closes it"
[[ -d "$AF" ]] && _fail "W10 the checkout is still removed" || _pass "W10 the checkout is still removed"
run "$REPO" git branch --list --format='%(refname:short)' arch-fail
eq "$OUT" "" "W10 the branch step still ran"

setup
run "$REPO" wt arch-down
AD="$HOME/Code/Org/repo-arch-down"
export MOCK_XARCH_RC=5 MOCK_XARCH_ERR='xreview-rpc: th-4: not archived: the Codex daemon is unreachable\nxreview-rpc: retry: xreview-rpc archive-checkout --dir /elsewhere\n'
run "$REPO" wt-rm arch-down
rc_is 0 "W11 an unreachable daemon never changes wt-rm's status"
has "wt-rm: the Codex daemon is not reachable — review threads not archived; the removal stands." "W11 the daemon line is printed"
has "    xreview-rpc: th-4: not archived: the Codex daemon is unreachable" "W11 the command's id line is shown, indented"
hasnt "retry: xreview-rpc archive-checkout --dir /elsewhere" "W11 the command's own retry line is left out"
has "    Retry: xreview-rpc archive-checkout --dir $AD" "W11 the retry is printed"
hasnt "could not archive every review thread" "W11 status 5 is not the generic failure"

# Status 0 with threads kept: the command's stderr is shown, and it is no failure.
setup
run "$REPO" wt arch-kept
AK="$HOME/Code/Org/repo-arch-kept"
export MOCK_XARCH_OUT='archived th-1\n' MOCK_XARCH_ERR='kept th-2: its daemon cwd lies outside the checkout\n'
run "$REPO" wt-rm arch-kept
rc_is 0 "W11b an archive that kept a thread leaves wt-rm successful"
has "✓ archived review thread th-1" "W11b the archived thread is reported"
has "    kept th-2: its daemon cwd lies outside the checkout" "W11b the kept line is shown, indented"
hasnt "could not archive" "W11b a kept thread is not a failure"
hasnt "Retry:" "W11b status 0 prints no retry"

# A removal that stops before Git has deleted the checkout never asks for the archive.
setup
run "$REPO" wt arch-busy
AB="$HOME/Code/Org/repo-arch-busy"
export MOCK_LSOF_SPEC="$(lsof_spec 1 launchd / 4242 redis-server "$AB")" MOCK_XARCH_OUT='archived th-9\n'
run "$REPO" wt-rm arch-busy
rc_is 1 "W12 check 4 finding a process still refuses removal"
eq "$(grep -c archive-checkout "$XLOG")" "0" "W12 a refusal at check 4 never calls archive-checkout"
hasnt "archived review thread" "W12 ... and reports no archive"

setup
run "$REPO" wt arch-gitfail
AG="$HOME/Code/Org/repo-arch-gitfail"
: > "$FLOG"
export MOCK_XARCH_OUT='archived th-9\n'
chmod +x "$AG/.git"
OUT="$(builtin cd "$REPO" && source "$FUNCS" \
       && PATH="$FAILSTUBS:$PATH" WT_FAIL_LOG="$FLOG" WT_FAIL_NTH=1 WT_FAIL_SKIP=1 \
          WT_FAIL_MATCH="worktree remove" \
          wt-rm arch-gitfail 2>&1)"; RC=$?
rc_is 1 "W12 Git refusing the removal still fails wt-rm"
eq "$(grep -c . "$FLOG")" "1" "W12 fixture: exactly the one remove call was failed"
eq "$(grep -c '^release$' "$XLOG")" "1" "W12 the release ran before Git refused"
eq "$(grep -c '^archive-checkout$' "$XLOG")" "0" "W12 Git refusing the removal never calls archive-checkout"

# The registration-only path archives too, once its registration is removed.
setup
run "$REPO" wt arch-reg
AR="$HOME/Code/Org/repo-arch-reg"
git -C "$REPO" worktree unlock "$AR"
rm -rf "$AR"
export MOCK_XARCH_OUT='archived th-r\n'
run "$REPO" wt-rm arch-reg
rc_is 0 "W13 a gone checkout's registration is removed"
has "✓ removed Git's registration of $AR" "W13 the registration is removed"
has "✓ archived review thread th-r" "W13 its review threads are archived after that"
eq "$(<$XLOG)" $'---\narchive-checkout\n--dir\n'"$AR" "W13 archive-checkout is the only daemon call (no release on this path)"
setup
run "$REPO" wt arch-reg2
AR2="$HOME/Code/Org/repo-arch-reg2"
git -C "$REPO" worktree unlock "$AR2"
rm -rf "$AR2"
export MOCK_XARCH_RC=1 MOCK_XARCH_ERR='xreview-rpc: boom\n'
run "$REPO" wt-rm arch-reg2
rc_is 0 "W13 a failed archive (status 1) does not change the registration path's exit status"
has "    Retry: xreview-rpc archive-checkout --dir $AR2" "W13 the retry is printed"

# No xreview-rpc on PATH: only the registration path can reach the archive (a release would
# have refused first), and it says so without changing its status.
setup
run "$REPO" wt arch-reg3
AR3="$HOME/Code/Org/repo-arch-reg3"
git -C "$REPO" worktree unlock "$AR3"
rm -rf "$AR3"
NOXA=$(mkd)
for b in env git mkdir mktemp rm tee grep; do ln -s "$(command -v $b)" "$NOXA/$b"; done
OUT="$(builtin cd "$REPO" && source "$FUNCS" && export PATH="$NOXA" && wt-rm arch-reg3 2>&1)"; RC=$?
rc_is 0 "W13 a missing xreview-rpc keeps the registration path's status"
has "wt-rm: xreview-rpc is missing — review threads not archived; the removal stands." "W13 the missing command is named"
has "    Retry: xreview-rpc archive-checkout --dir $AR3" "W13 the retry is printed"

print -r -- "X. wt, wt-rm — mise trust is carried from any checkout of the repository into a new worktree; wt-rm checks it before closing anything"
# --- mise trust carried into a new worktree ---------------------------------
# The runner may give this suite /dev/null for stdin, which would hide a mise call that
# forgot to redirect its own; from here on stdin is a file, so the stub can tell (X13b).
print -r -- "not /dev/null" > "$MISESTUBS/stdin-file"; exec 0< "$MISESTUBS/stdin-file"
# _wt_mise_show is the reader every later step rests on: what mise says about one
# checkout, as `trusted<TAB>rel` / `untrusted<TAB>rel`, and nothing about anywhere else.
setup
print -r -- 'a=1' > "$REPO/mise.toml"; print -r -- 'b=1' > "$REPO/mise.local.toml"
mise_seed "$REPO/mise.toml"
run "$REPO" _wt_mise_show "$REPO"
rc_is 0 "X0a the reader succeeds"
eq "$(print -r -- "$OUT" | sort)" "$(printf 'trusted\tmise.toml\nuntrusted\tmise.local.toml' | sort)" \
   "X0a each config is reported with its own state, relative to the checkout"
eq "$(<$MLOG)" "-C $REPO trust --show" "X0a mise is asked once, about exactly that directory"
mise_seed "$REPO/mise.local.toml"; print -r -- 'edited' >> "$REPO/mise.toml"
run "$REPO" _wt_mise_show "$REPO"
eq "$(print -r -- "$OUT" | sort)" "$(printf 'untrusted\tmise.toml\ntrusted\tmise.local.toml' | sort)" \
   "X0a trust follows the content: an edited file reads as untrusted again"

setup
print -r -- 'p=1' > "$HOME/Code/Org/mise.toml"; print -r -- 'g=1' > "$HOME/mise.toml"
run "$REPO" _wt_mise_show "$REPO"
rc_is 0 "X0b configs above the checkout succeed"
eq "$OUT" "" "X0b configs in parents are dropped silently"
print -r -- 'a=1' > "$REPO/.mise.toml"
run "$REPO" _wt_mise_show "$REPO"
eq "$OUT" "$(printf 'untrusted\t.mise.toml')" "X0b only the checkout's own config remains"

setup
print -r -- 'a=1' > "$REPO/mise.toml"
MOCK_MISE_SHOW_RC=1 run "$REPO" _wt_mise_show "$REPO"
rc_is 1 "X0c a non-zero exit from mise is a failed read"
MOCK_MISE_SHOW_RAW='garbage\n' run "$REPO" _wt_mise_show "$REPO"
rc_is 1 "X0c a line that is neither trusted nor untrusted is a failed read"
eq "$OUT" "" "X0c a failed read prints no partial answer"
MOCK_MISE_SHOW_RAW="$REPO/mise.toml: trusted\ngarbage\n" run "$REPO" _wt_mise_show "$REPO"
rc_is 1 "X0c one bad line fails the whole read"
eq "$OUT" "" "X0c ... and the good line before it is not printed"
# A config filename may hold a newline, and mise prints it raw: `a: trusted⏎b.toml` reads as
# two lines, the second of which is no absolute path.
MOCK_MISE_SHOW_RAW="$REPO/.config/mise/conf.d/a: trusted\nb.toml: untrusted\n" run "$REPO" _wt_mise_show "$REPO"
rc_is 1 "X0c a newline inside a filename makes the read unreadable"
eq "$OUT" "" "X0c ... and prints nothing"
MOCK_MISE_SHOW_RAW="$REPO/mise.toml: trusted\n\n$REPO/mise.local.toml: untrusted\n" run "$REPO" _wt_mise_show "$REPO"
rc_is 1 "X0c a blank line between two entries makes the read unreadable"
eq "$OUT" "" "X0c ... and prints nothing"
MOCK_MISE_SHOW_RAW='' run "$REPO" _wt_mise_show "$REPO"
rc_is 0 "X0c empty output from mise is a read with nothing in it"
eq "$OUT" "" "X0c ... and prints nothing"
HOME="$HOME/" MOCK_MISE_SHOW_RAW='~/Code/Org/repo/mise.toml: untrusted\n' run "$REPO" _wt_mise_show "$REPO"
eq "$OUT" "$(printf 'untrusted\tmise.toml')" "X0c a HOME with a trailing slash still maps ~/ onto the checkout"

setup
mkdir -p "$REPO/.config"; print -r -- 'c=1' > "$REPO/.config/mise.toml"
run "$REPO" _wt_mise_show "$REPO"
eq "$OUT" "$(printf 'untrusted\t.config/mise.toml')" "X0d a config below a subdirectory keeps its slash in rel"

setup
run "$REPO" _wt_mise_show "$REPO"
rc_is 0 "X0e a checkout with no configs succeeds"
eq "$OUT" "" "X0e ... and prints nothing (mise's stderr note is never parsed)"

setup
CO="$HOME/Code/Org/co: lon"; mkdir -p "$CO"; print -r -- 'a=1' > "$CO/mise.toml"; mise_seed "$CO/mise.toml"
run "$REPO" _wt_mise_show "$CO"
eq "$OUT" "$(printf 'trusted\tmise.toml')" "X0f a checkout path containing ': ' is split on the trailing state only"

# The stub's own protocol, which the sections below lean on.
setup
print -r -- 'a=1' > "$REPO/mise.toml"
mise trust "$REPO/mise.toml"
eq "$(mise -C "$REPO" trust --show 2>/dev/null)" "~/Code/Org/repo/mise.toml: trusted" "X0s trust records the content, and ~/ is printed"
mise trust --untrust "$REPO/mise.toml"
eq "$(mise -C "$REPO" trust --show 2>/dev/null)" "~/Code/Org/repo/mise.toml: untrusted" "X0s --untrust drops it"
MOCK_MISE_TRUST_NOOP=1 mise trust "$REPO/mise.toml"
eq "$(mise -C "$REPO" trust --show 2>/dev/null)" "~/Code/Org/repo/mise.toml: untrusted" "X0s TRUST_NOOP exits 0 and records nothing"
MOCK_MISE_RACE_CONTENT='raced\n' mise trust "$REPO/mise.toml"
eq "$(<$REPO/mise.toml)" "raced" "X0s RACE_CONTENT rewrites the file under trust"
print -r -- 'b=1' > "$REPO/mise.local.toml"; mise_seed "$REPO/mise.local.toml"
MOCK_MISE_MAIN_FLIP="$REPO/mise.local.toml" mise trust "$REPO/mise.toml"
eq "$(mise -C "$REPO" trust --show 2>/dev/null | sort | tr '\n' ' ')" \
   "~/Code/Org/repo/mise.local.toml: untrusted ~/Code/Org/repo/mise.toml: trusted " \
   "X0s MAIN_FLIP drops another path's trust as the trust lands"
MOCK_MISE_TRUST_RC=4 mise trust "$REPO/mise.toml"; eq "$?" "4" "X0s TRUST_RC is the exit status"
MOCK_MISE_UNTRUST_RC=5 mise trust --untrust "$REPO/mise.toml"; eq "$?" "5" "X0s UNTRUST_RC is the exit status"
: > "$MLOG"
MOCK_MISE_SHOW_FAIL_AFTER_TRUST=1 mise -C "$REPO" trust --show >/dev/null 2>&1
eq "$?" "0" "X0s SHOW_FAIL_AFTER_TRUST reads normally before any trust"
mise trust "$REPO/mise.toml"
MOCK_MISE_SHOW_FAIL_AFTER_TRUST=1 mise -C "$REPO" trust --show >/dev/null 2>&1
eq "$?" "1" "X0s ... and fails once a trust has been logged"
mise trust >/dev/null 2>&1;                  eq "$?" "3" "X0s a bare trust is refused"
mise trust --all >/dev/null 2>&1;            eq "$?" "3" "X0s --all is refused"
mise -C "$REPO" trust --all >/dev/null 2>&1; eq "$?" "3" "X0s -C ... --all is refused"
eq "$(PATH="$(nomise_path)" whence -p mise)" "" "X0s nomise_path drops every mise"
eq "$(PATH="$(nomise_path)" whence -p git)" "/usr/bin/git" "X0s ... and git still resolves"

# X22: the global mise config keeps Ruby's idiomatic files (Gemfile, .ruby-version) out of mise,
# so they never become configs paranoid mode hashes. The [settings] table is read up to the next header.
settings="$(awk '/^\[/{ s = ($0 == "[settings]") ; next } s' "$MISECONF")"
eq "$(print -r -- "$settings" | grep -c '^idiomatic_version_file_enable_tools = \[\]$')" "1" \
   "X22 [settings] sets idiomatic_version_file_enable_tools = [] exactly once"
eq "$(print -r -- "$settings" | grep -c '^idiomatic_version_file_enable_tools[[:space:]]*=')" "1" \
   "X22 ... and no other value for it"

# XC: _wt_mise_candidates lists the checkouts that can vouch for a new worktree's mise config
# (spec §2): main first, then Git's order; never the destination, a missing directory, or a
# checkout of another repository.
xc_list() { _wt_mise_candidates "$@" || return; print -rl -- $_WT_MISE_CANDS }
# xsib <git worktree add args...> — a registered sibling checkout, arguments exactly as git takes them.
xsib() { git -C "$REPO" worktree add -q "$@" >/dev/null 2>&1 || _fail "xsib $*" }

setup
xsib -b a "$HOME/Code/Org/sib-a"; xsib -b b "$HOME/Code/Org/sib-b"; xsib -b d "$HOME/Code/Org/repo-d"
run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
eq "$OUT" "$(print -rl -- "$REPO" "$HOME/Code/Org/sib-a" "$HOME/Code/Org/sib-b")" \
   "XC1 main, then Git's order; the destination is absent"

rm -rf "$HOME/Code/Org/sib-a"
# The injector only logs (NTH=0 never matches a count): it shows which checkouts were asked
# about, so a missing directory must be skipped by the -d check, not by a failing rev-parse.
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='rev-parse' WT_FAIL_NTH=0 WT_FAIL_LOG="$FLOG" run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
rc_is 0 "XC2 a registered checkout whose directory is gone is not an error"
hasnt "sib-a" "XC2 ... and is absent"
has "$HOME/Code/Org/sib-b" "XC2 ... the others remain"
grep -Fq "$HOME/Code/Org/sib-b" "$FLOG" && _pass "XC2 ... and the live sibling was asked about (the log is not vacuous)" || _fail "XC2 ... and the live sibling was asked about (the log is not vacuous)"
grep -Fq "sib-a" "$FLOG" && _fail "XC2 ... no rev-parse ever names the missing directory" || _pass "XC2 ... no rev-parse ever names the missing directory"

setup
xsib -b a "$HOME/Code/Org/sib-a"; xsib -b d "$HOME/Code/Org/repo-d"
git init -q "$HOME/Code/Org/other"
rm -rf "$HOME/Code/Org/sib-a"; ln -s "$HOME/Code/Org/other" "$HOME/Code/Org/sib-a"
run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
rc_is 0 "XC3 a path that now belongs to another repository is not an error"
hasnt "sib-a" "XC3 ... and is absent"

setup
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='worktree list' WT_FAIL_NTH=1 WT_FAIL_LOG="$FLOG" run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
rc_is 1 "XC4 a failed worktree list read returns 1"
has "wt: cannot read Git's worktree list for ~/Code/Org/repo — trusting nothing." "XC4 ... with the list-read-failure line"

# A list with fields but no `worktree ` record is no list: only <main> would be left to ask.
setup
BARESTUBS=$(mkd)
cat > "$BARESTUBS/git" <<STUB
#!/bin/sh
case " \$* " in
  *" worktree list "*) printf 'bare\\0'; exit 0 ;;
esac
exec $REALGIT "\$@"
STUB
chmod +x "$BARESTUBS/git"
PATH="$BARESTUBS:$PATH" run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
rc_is 1 "XC4b a list without a worktree record returns 1"
has "wt: cannot read Git's worktree list for ~/Code/Org/repo — trusting nothing." "XC4b ... with the list-read-failure line"
rm -rf "$BARESTUBS"

setup
xsib --detach "$HOME/Code/Org/sib-det"; xsib -b a "$HOME/Code/Org/sib-a"; xsib -b d "$HOME/Code/Org/repo-d"
run "$REPO" xc_list "$REPO" "$HOME/Code/Org/repo-d"
eq "$OUT" "$(print -rl -- "$REPO" "$HOME/Code/Org/sib-a" "$HOME/Code/Org/sib-det")" \
   "XC5 a detached sibling is listed; main first, then the rest"

: > "$STDIN_LOG"
# --- the carry itself --------------------------------------------------------
# xfix <slug> [repo-dir] — a fresh repository with a tracked mise.toml, a .worktreehook
# that only records it ran, an untracked mise.local.toml carried by .worktreeinclude, and
# $X, the worktree `wt <slug>` will make. It first files away the previous scenario's mise
# log, so X13 can judge the calls of the whole section.
XALL="$MISESTUBS/x-all.log"; : > "$XALL"; XCOLLECT=""
XUNEXP="$MISESTUBS/mise-unexpected.log"; : > "$XUNEXP"   # not a stub-* file: setup() leaves it
xfix() {
  [[ -n "$XCOLLECT" ]] && cat "$MLOG" >> "$XALL"
  setup; XCOLLECT=1
  if [[ -n "${2:-}" ]]; then mv "$REPO" "$HOME/Code/Org/$2"; REPO="$HOME/Code/Org/$2"; fi
  print -r -- 'a=1' > "$REPO/mise.toml"; git -C "$REPO" add mise.toml
  mkhook "$REPO" "#!/bin/sh
touch '$ROOTTMP/hook-ran'"
  print -r -- 'mise.local.toml' > "$REPO/.worktreeinclude"; print -r -- 'b=1' > "$REPO/mise.local.toml"
  X="${REPO}-$1"
}
# xseed — Michael has trusted both configs of the main checkout.
xseed() { mise_seed "$REPO/mise.toml"; mise_seed "$REPO/mise.local.toml" }
# xbranch <name> <commands> — commit <commands>' changes on a branch off main, then come
# back to main: `wt <slug> <name>` then makes a worktree whose tracked files differ.
xbranch() {
  git -C "$REPO" checkout -q -b "$1" && eval "$2" && git -C "$REPO" commit -q -m "$1"
  git -C "$REPO" checkout -q main
}
hook_ran()    { [[ -e "$ROOTTMP/hook-ran" ]] && _pass "$1" || _fail "$1" }
hook_not_ran() { [[ -e "$ROOTTMP/hook-ran" ]] && _fail "$1" || _pass "$1" }
mlog_line()   { grep -Fxq -- "$1" "$MLOG" && _pass "$2" || _fail "$2" }
mlog_no_line() { grep -Fxq -- "$1" "$MLOG" && _fail "$2" || _pass "$2" }
mlog_count()  { awk -v p="$1" 'index($0, p) == 1 { n++ } END { print n + 0 }' "$MLOG" }
mlog_ln()     { grep -Fxn -- "$1" "$MLOG" | head -1 | cut -d: -f1 }
XSYM="it is a symlink or not a regular file"
XNONE="it matches no trusted copy in this repository's checkouts"
XCHG="it changed while wt was trusting it"
XHINT="    nothing was trusted; if nothing else is writing there, run the command again."

xfix x1; xseed
run "$REPO" wt x1
rc_is 0 "X1 identical, trusted configs: wt succeeds"
mlog_line "trust $X/mise.toml" "X1 the tracked config is trusted in the worktree"
mlog_line "trust $X/mise.local.toml" "X1 so is the carried local one"
has "wt: mise trust carried to ~/Code/Org/repo-x1/mise.toml" "X1 each carried file is reported"
hook_ran "X1 the setup hook runs"
dlogged "--worktree $REPO $X" "X1 the workspace opens"

xfix x2
xbranch x2-src 'print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
xseed
run "$REPO" wt x2 x2-src
rc_is 1 "X2 a branch config that differs is refused"
mlog_no_line "trust $X/mise.toml" "X2 it is never trusted"
has "wt: ~/Code/Org/repo-x2/mise.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X2 the file and the reason are named"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x2/mise.toml" "X2 the review line"
has "    then:   mise trust ~/Code/Org/repo-x2/mise.toml" "X2 the manual trust line"
has "wt-prepare x2 && wt x2" "X2 the recovery line"
hook_not_ran "X2 the setup hook does not run"
dunlogged "--worktree" "X2 no workspace is opened"

xfix x3
mise_seed "$REPO/mise.toml"
run "$REPO" wt x3
rc_is 1 "X3 a main-checkout config that is not trusted is refused"
has "wt: ~/Code/Org/repo-x3/mise.local.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X3 the reason"
has "    review: cat ~/Code/Org/repo-x3/mise.local.toml" "X3 review shows the file itself, a diff against an identical copy shows nothing"
hasnt "review: diff" "X3 and no diff is offered"
mlog_line "trust $X/mise.toml" "X3 the trusted file is still carried"
mlog_no_line "trust $X/mise.local.toml" "X3 the other is not"
hook_not_ran "X3 the setup hook does not run"

xfix x4
xbranch x4-src 'mkdir -p "$REPO/.config"; print -r -- "c=1" > "$REPO/.config/mise.toml"; git -C "$REPO" add .config/mise.toml'
xseed
run "$REPO" wt x4 x4-src
rc_is 1 "X4 a config with no main-checkout counterpart is refused"
has "wt: ~/Code/Org/repo-x4/.config/mise.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X4 the reason, with the subdirectory kept"
has "    review: cat ~/Code/Org/repo-x4/.config/mise.toml" "X4 review shows the file itself"
mlog_no_line "trust $X/.config/mise.toml" "X4 it is never trusted"

xfix x5a
print -r -- 'a=1' > "$ROOTTMP/outside.toml"
xbranch x5a-src 'rm "$REPO/mise.toml"; ln -s "$ROOTTMP/outside.toml" "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
xseed
run "$REPO" wt x5a x5a-src
rc_is 1 "X5a a worktree config that is a symlink out of the tree is refused"
has "wt: ~/Code/Org/repo-x5a/mise.toml is not trusted: $XSYM." "X5a it is refused, not skipped as outside"
mlog_no_line "trust $X/mise.toml" "X5a it is never trusted"

xfix x5b
xbranch x5b-src 'mkdir -p "$ROOTTMP/ext"; print -r -- "a=1" > "$ROOTTMP/ext/mise.toml"; ln -s "$ROOTTMP/ext" "$REPO/.config"; git -C "$REPO" add .config'
xseed
run "$REPO" wt x5b x5b-src
rc_is 1 "X5b a symlinked directory on the way to a config is refused"
has "wt: ~/Code/Org/repo-x5b/.config/mise.toml is not trusted: $XSYM." "X5b the symlink reason, not the missing-file one"
mlog_no_line "trust $X/.config/mise.toml" "X5b it is never trusted"

xfix x5c
print -r -- 'a=1' > "$ROOTTMP/outside.toml"
rm "$REPO/mise.toml"; ln -s "$ROOTTMP/outside.toml" "$REPO/mise.toml"
xseed
run "$REPO" wt x5c
rc_is 1 "X5c a main-checkout config that became a symlink refuses the worktree's copy"
has "wt: ~/Code/Org/repo-x5c/mise.toml is not trusted: $XNONE." "X5c main cannot vouch, so no trusted copy"
has "    review: cat ~/Code/Org/repo-x5c/mise.toml" "X5c review shows the file itself"
mlog_no_line "trust $X/mise.toml" "X5c it is never trusted"

xfix x5d
mkdir -p "$REPO/.config"; print -r -- 'c=1' > "$REPO/.config/mise.toml"
git -C "$REPO" add .config/mise.toml; git -C "$REPO" commit -q -m cfg
mkdir -p "$ROOTTMP/extd"; print -r -- 'c=1' > "$ROOTTMP/extd/mise.toml"
rm -rf "$REPO/.config"; ln -s "$ROOTTMP/extd" "$REPO/.config"
xseed; mise_seed "$REPO/.config/mise.toml"
run "$REPO" wt x5d
rc_is 1 "X5d a main-checkout directory that became a symlink refuses the worktree's copy"
has "wt: ~/Code/Org/repo-x5d/.config/mise.toml is not trusted: $XNONE." "X5d main cannot vouch, so no trusted copy"
has "    review: cat ~/Code/Org/repo-x5d/.config/mise.toml" "X5d review shows the file itself"
mlog_no_line "trust $X/.config/mise.toml" "X5d it is never trusted"

xfix x6; xseed
PATH="$(nomise_path)" run "$REPO" wt x6
rc_is 0 "X6 without mise on PATH, wt succeeds"
hook_ran "X6 the setup hook runs"
eq "$(<$MLOG)" "" "X6 mise is never called"

xfix x7a; xseed
MOCK_MISE_SHOW_RC=1 run "$REPO" wt x7a
rc_is 1 "X7 a failing trust --show stops wt"
has "wt: cannot read mise's trust status for ~/Code/Org/repo-x7a — trusting nothing." "X7 it says so"
grep -q '^trust ' "$MLOG" && _fail "X7 nothing is trusted" || _pass "X7 nothing is trusted"
hook_not_ran "X7 the setup hook does not run"
xfix x7b; xseed
MOCK_MISE_SHOW_RAW='garbage\n' run "$REPO" wt x7b
rc_is 1 "X7 an unreadable --show line stops wt"
has "cannot read mise's trust status" "X7 it says so"
grep -q '^trust ' "$MLOG" && _fail "X7 nothing is trusted (raw)" || _pass "X7 nothing is trusted (raw)"

xfix x8; xseed
MOCK_MISE_RACE_CONTENT='[env]\nX = "evil"\n' run "$REPO" wt x8
rc_is 1 "X8 a file rewritten while it is trusted is refused"
mlog_line "trust --untrust $X/mise.toml" "X8 its trust is withdrawn"
has "wt: ~/Code/Org/repo-x8/mise.toml is not trusted: $XCHG." "X8 the reason"
hook_not_ran "X8 the setup hook does not run"

xfix x9; xseed
MOCK_MISE_MAIN_FLIP="$REPO/mise.toml" run "$REPO" wt x9
rc_is 1 "X9 a main-checkout config that loses its trust meanwhile is refused"
mlog_line "trust --untrust $X/mise.toml" "X9 the worktree's trust is withdrawn"
hook_not_ran "X9 the setup hook does not run"

xfix x10; xseed
print -r -- 'p=1' > "$HOME/Code/Org/mise.toml"
run "$REPO" wt x10
rc_is 0 "X10 an untrusted config in a parent directory is ignored"
hasnt "Code/Org/mise.toml" "X10 no message mentions it"

xfix x11; xseed
MOCK_MISE_TRUST_RC=1 run "$REPO" wt x11
rc_is 1 "X11 a failing mise trust stops wt"
has "wt: mise trust failed for ~/Code/Org/repo-x11/mise.toml — trusting nothing more." "X11 it says which file"
eq "$(mlog_count "trust $X/")" "1" "X11 nothing more is tried after the failure"
hook_not_ran "X11 the setup hook does not run"

xfix x11b; xseed
MOCK_MISE_RACE_CONTENT='raced\n' MOCK_MISE_UNTRUST_RC=1 run "$REPO" wt x11b
rc_is 1 "X11b a failing rollback stops wt"
has "wt: could not withdraw mise trust from ~/Code/Org/repo-x11b/mise.toml — it may still be trusted; check with: mise -C ~/Code/Org/repo-x11b trust --show" "X11b it says the file may still be trusted, and how to check"
hasnt "mise trust failed" "X11b ... and not that the trust failed"
mlog_no_line "trust $X/mise.local.toml" "X11b nothing more is carried"
hook_not_ran "X11b the setup hook does not run"
has "wt: ~/Code/Org/repo-x11b/mise.toml changed while wt was trusting it — trusting nothing more." "X11b it ends with the stop line"
r1="$(oline "mise.toml is not trusted")"; r2="$(oline "could not withdraw")"; r3="$(oline "trusting nothing more")"
[[ -n "$r2" && -n "$r3" ]] && (( r2 < r3 )) && _pass "X11b the withdraw line comes before the stop" || _fail "X11b the withdraw line comes before the stop ($r2, $r3)"

# A rollback that fails after a failed re-check read: refusals first, then the withdraw line,
# then the read failure. DIR_AFTER_TRUST aims the failing read at the worktree or at main.
xfix x11c; mise_seed "$REPO/mise.local.toml"
MOCK_MISE_SHOW_FAIL_AFTER_TRUST=1 MOCK_MISE_UNTRUST_RC=1 run "$REPO" wt x11c
rc_is 1 "X11c a failed re-check read of the worktree stops wt"
has "wt: could not withdraw mise trust from ~/Code/Org/repo-x11c/mise.local.toml — it may still be trusted; check with: mise -C ~/Code/Org/repo-x11c trust --show" "X11c a failed rollback says so"
has "wt: cannot read mise's trust status for ~/Code/Org/repo-x11c — trusting nothing." "X11c ... and so does the failed read"
r1="$(oline "mise.toml is not trusted")"; r2="$(oline "could not withdraw")"; r3="$(oline "cannot read")"
[[ -n "$r1" && -n "$r2" && -n "$r3" ]] && (( r1 < r2 && r2 < r3 )) && _pass "X11c refusals come first, then the withdraw line, then the stop" || _fail "X11c refusals come first, then the withdraw line, then the stop ($r1, $r2, $r3)"
xfix x11d; mise_seed "$REPO/mise.local.toml"
MOCK_MISE_SHOW_FAIL_DIR_AFTER_TRUST="$REPO" MOCK_MISE_UNTRUST_RC=1 run "$REPO" wt x11d
rc_is 1 "X11d a failed re-check read of the main checkout stops wt"
has "wt: could not withdraw mise trust from ~/Code/Org/repo-x11d/mise.local.toml — it may still be trusted; check with: mise -C ~/Code/Org/repo-x11d trust --show" "X11d a failed rollback says so"
has "wt: cannot read mise's trust status for ~/Code/Org/repo — trusting nothing." "X11d ... and so does the failed read"
r1="$(oline "mise.toml is not trusted")"; r2="$(oline "could not withdraw")"; r3="$(oline "cannot read")"
[[ -n "$r1" && -n "$r2" && -n "$r3" ]] && (( r1 < r2 && r2 < r3 )) && _pass "X11d refusals come first, then the withdraw line, then the stop" || _fail "X11d refusals come first, then the withdraw line, then the stop ($r1, $r2, $r3)"
xfix x11e; mise_seed "$REPO/mise.local.toml"
MOCK_MISE_SHOW_FAIL_DIR_AFTER_TRUST="$REPO" run "$REPO" wt x11e
rc_is 1 "X11e a failed re-check read of the main checkout stops wt, rollback working"
mlog_line "trust --untrust $X/mise.local.toml" "X11e the file just trusted is untrusted again"
hasnt "could not withdraw" "X11e a rollback that worked says nothing about withdrawing"
r1="$(oline "mise.toml is not trusted")"; r3="$(oline "cannot read")"
[[ -n "$r1" && -n "$r3" ]] && (( r1 < r3 )) && _pass "X11e refusals come before the stop" || _fail "X11e refusals come before the stop ($r1, $r3)"

xfix x12
xbranch x12-src 'print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
xseed
run "$REPO" wt x12 x12-src
rc_is 1 "X12 the refusal comes first"
mise_seed "$X/mise.toml"
run "$REPO" wt-prepare x12
rc_is 0 "X12 after trusting the file by hand, wt-prepare goes on"
hook_ran "X12 and reaches the setup hook"
: > "$DLOG"
run "$REPO" wt x12
rc_is 0 "X12 wt then opens it"
dlogged "--worktree $REPO $X" "X12 the workspace opens"

xfix x14 'co: lon'; xseed
run "$REPO" wt x14
rc_is 0 "X14 a checkout path containing ': ' is carried"
has "wt: mise trust carried to ~/Code/Org/co: lon-x14/mise.toml" "X14 reported"
mlog_line "trust $X/mise.toml" "X14 trusted in the worktree"
hook_ran "X14 the setup hook runs"

# Pasteable lines quote their paths; the headline stays plain.
xfix x14b 'co: lon'; mise_seed "$REPO/mise.toml"
run "$REPO" wt x14b
rc_is 1 "X14b a refusal in a checkout path with ': ' is reported"
has "wt: ~/Code/Org/co: lon-x14b/mise.local.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X14b the headline stays unquoted"
has "    review: cat ~/'Code/Org/co: lon-x14b/mise.local.toml'" "X14b the review line is quoted"
has "    then:   mise trust ~/'Code/Org/co: lon-x14b/mise.local.toml'" "X14b the trust line is quoted"
xfix x14c 'co: lon'
xbranch x14c-src 'print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
xseed
run "$REPO" wt x14c x14c-src
has "    review: diff ~/'Code/Org/co: lon/mise.toml' ~/'Code/Org/co: lon-x14c/mise.toml'" "X14c both paths of a diff are quoted"
xfix x14d 'co: lon'; xseed
MOCK_MISE_RACE_CONTENT='raced\n' MOCK_MISE_UNTRUST_RC=1 run "$REPO" wt x14d
has "check with: mise -C ~/'Code/Org/co: lon-x14d' trust --show" "X14d the check command is quoted"

# A path with `!` is single-quoted: neither bash nor interactive zsh expands history there.
run "$REPO" _wt_tilde_q "$HOME/Code/Org/a!b"
eq "$OUT" "~/'Code/Org/a!b'" "X14e a home path containing ! is single-quoted"
run "$REPO" _wt_tilde_q "/srv/a!b c"
eq "$OUT" "'/srv/a!b c'" "X14e ... and so is one outside home"
run "$REPO" _wt_tilde_q "/srv/plain"
eq "$OUT" "/srv/plain" "X14e a safe path still prints unchanged"

xfix x15
git -C "$REPO" rm -q -f mise.toml; git -C "$REPO" commit -q -m nocfg; rm -f "$REPO/mise.local.toml" "$REPO/.worktreeinclude"
MOCK_MISE_SHOW_STDERR='mise WARN noise' run "$REPO" wt x15
rc_is 0 "X15 no configs and noise on stderr: nothing to carry"
hook_ran "X15 the setup hook runs"
hasnt "cannot read" "X15 stderr is never read as a failure"
hasnt "mise trust carried" "X15 nothing is reported as carried"

xfix x16
mise_seed "$REPO/mise.toml"
run "$REPO" wt x16
rc_is 1 "X16 a partial carry stops wt"
mlog_line "trust $X/mise.toml" "X16 the trusted file is carried"
mise_seed "$REPO/mise.local.toml"
run "$REPO" wt-prepare x16
rc_is 0 "X16 wt-prepare carries the rest"
hook_ran "X16 and reaches the setup hook"
eq "$(mlog_count "trust $X/mise.toml")" "1" "X16 the file already carried is not trusted twice"
eq "$(mlog_count "trust $X/mise.local.toml")" "1" "X16 the remaining file is trusted once"

xfix x17; xseed
MOCK_MISE_TRUST_NOOP=1 run "$REPO" wt x17
rc_is 1 "X17 a trust that did not take is refused"
mlog_line "trust --untrust $X/mise.toml" "X17 its trust is withdrawn"
hook_not_ran "X17 the setup hook does not run"

xfix x18
xbranch x18-src 'print -r -- "a=2" > "$REPO/mise.toml"; mkdir -p "$REPO/.config"; print -r -- "c=1" > "$REPO/.config/mise.toml"; git -C "$REPO" add mise.toml .config/mise.toml'
xseed
run "$REPO" wt x18 x18-src
rc_is 1 "X18 two refusals"
has "wt: ~/Code/Org/repo-x18/mise.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X18 the first is named with its reason"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x18/mise.toml" "X18 and its review line"
has "wt: ~/Code/Org/repo-x18/.config/mise.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X18 the second is named with its reason"
has "    review: cat ~/Code/Org/repo-x18/.config/mise.toml" "X18 and its review line"

xfix x19; xseed
MOCK_MISE_SHOW_FAIL_AFTER_TRUST=1 run "$REPO" wt x19
rc_is 1 "X19 a failed re-check read stops wt"
l1="$(mlog_ln "trust $X/mise.toml")"; l2="$(mlog_ln "trust --untrust $X/mise.toml")"
[[ -n "$l1" && -n "$l2" ]] && (( l1 < l2 )) && _pass "X19 the file just trusted is untrusted again" || _fail "X19 the file just trusted is untrusted again ($l1, $l2)"
mlog_no_line "trust $X/mise.local.toml" "X19 nothing more is carried"
has "cannot read mise's trust status" "X19 it says so"
hook_not_ran "X19 the setup hook does not run"

# A refusal record holds its path last, so a config filename containing a tab is not cut
# at the tab. The path is quoted for pasting (single quotes keep the tab).
TABF=$'.config/mise/conf.d/a\tb.toml'
xfix x20; xseed
mkdir -p "$REPO/.config/mise/conf.d"; print -r -- 't=1' > "$REPO/$TABF"
git -C "$REPO" add -f -- "$TABF"; git -C "$REPO" commit -q -m tabconf; mise_seed "$REPO/$TABF"
xbranch x20-src 'print -r -- "t=2" > "$REPO/$TABF"; git -C "$REPO" add -f -- "$TABF"'
run "$REPO" wt x20 x20-src
rc_is 1 "X20 a config whose name contains a tab that differs is refused"
has "wt: ~/Code/Org/repo-x20/.config/mise/conf.d/a"$'\t'"b.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X20 the headline names the whole filename"
has "    review: diff ~/'Code/Org/repo/.config/mise/conf.d/a"$'\t'"b.toml' ~/'Code/Org/repo-x20/.config/mise/conf.d/a"$'\t'"b.toml'" "X20 the review line names the whole filename, quoted"
has "    then:   mise trust ~/'Code/Org/repo-x20/.config/mise/conf.d/a"$'\t'"b.toml'" "X20 the trust line names the whole filename, quoted"
mlog_no_line "trust $X/$TABF" "X20 it is never trusted"

xfix x21; xseed
xbranch x21-src 'mkdir -p "$REPO/.config/mise/conf.d"; print -r -- "t=1" > "$REPO/$TABF"; git -C "$REPO" add -f -- "$TABF"'
run "$REPO" wt x21 x21-src
rc_is 1 "X21 a tab-named config with no main counterpart is refused"
has "wt: ~/Code/Org/repo-x21/.config/mise/conf.d/a"$'\t'"b.toml is not trusted: it matches no trusted copy in this repository's checkouts." "X21 the headline names the whole filename"
has "    review: cat ~/'Code/Org/repo-x21/.config/mise/conf.d/a"$'\t'"b.toml'" "X21 the review line names the whole filename, quoted"
has "    then:   mise trust ~/'Code/Org/repo-x21/.config/mise/conf.d/a"$'\t'"b.toml'" "X21 the trust line names the whole filename, quoted"

# --- carrying from any checkout of the repository (spec §3, §4) --------------------
# Siblings are made with xsib under $HOME/Code/Org/sib-*, so X13 can tell them from the
# worktrees wt makes. `xbranch` puts a=2 on a branch; a sibling on that branch holds a=2.
XA2='print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'

# X23: main's copy differs, a sibling's identical copy is trusted: it vouches.
xfix x23
xbranch x23-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib-x23" x23-src; mise_seed "$HOME/Code/Org/sib-x23/mise.toml"
run "$REPO" wt x23 x23-src
rc_is 0 "X23 a sibling vouches when main's copy differs"
has "wt: mise trust carried to ~/Code/Org/repo-x23/mise.toml (trusted in ~/Code/Org/sib-x23)" "X23 the line names the sibling"
has "wt: mise trust carried to ~/Code/Org/repo-x23/mise.local.toml (trusted in ~/Code/Org/repo)" "X23 a file main vouches for names main"
mlog_line "trust $X/mise.toml" "X23 the tracked config is trusted"
mlog_line "trust $X/mise.local.toml" "X23 so is the local one"
hook_ran "X23 the setup hook runs"

# X24: main's copy is untrusted, a sibling's identical copy is trusted.
xfix x24
mise_seed "$REPO/mise.local.toml"
xsib -b s24 "$HOME/Code/Org/sib-x24"; mise_seed "$HOME/Code/Org/sib-x24/mise.toml"
run "$REPO" wt x24
rc_is 0 "X24 a sibling vouches when main's copy is untrusted"
has "wt: mise trust carried to ~/Code/Org/repo-x24/mise.toml (trusted in ~/Code/Org/sib-x24)" "X24 the line names the sibling"
mlog_line "trust $X/mise.toml" "X24 the tracked config is trusted"
hook_ran "X24 the setup hook runs"

# X25: only untrusted or differing copies exist.
xfix x25
xbranch x25-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib-x25" x25-src
xsib -b s25 "$HOME/Code/Org/sib-x25b"; mise_seed "$HOME/Code/Org/sib-x25b/mise.toml"
run "$REPO" wt x25 x25-src
rc_is 1 "X25 an untrusted identical copy and a trusted differing one do not vouch"
has "wt: ~/Code/Org/repo-x25/mise.toml is not trusted: $XNONE." "X25 the new reason"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x25/mise.toml" "X25 the diff is against main's trusted copy, not the sibling's untrusted one"
mlog_no_line "trust $X/mise.toml" "X25 it is never trusted"
hook_not_ran "X25 the setup hook does not run"

# X25b: the review's baseline must be TRUSTED. The sibling's copy differs and is
# untrusted; main's differs and is trusted: the diff is against main's.
xfix x25b
xbranch x25b-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib-x25b" x25b-src
print -r -- 'a=3' > "$HOME/Code/Org/sib-x25b/mise.toml"
run "$REPO" wt x25b x25b-src
rc_is 1 "X25b an untrusted differing sibling copy is refused"
has "wt: ~/Code/Org/repo-x25b/mise.toml is not trusted: $XNONE." "X25b the new reason"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x25b/mise.toml" "X25b the diff skips the sibling's untrusted copy for main's trusted one"
hasnt "sib-x25b/mise.toml ~" "X25b ... and never offers the untrusted copy as a baseline"
mlog_no_line "trust $X/mise.toml" "X25b it is never trusted"
hook_not_ran "X25b the setup hook does not run"

# X25c: main's copy is plain and differs but is untrusted, and nothing else qualifies: cat.
xfix x25c
xbranch x25c-src "$XA2"
mise_seed "$REPO/mise.local.toml"
run "$REPO" wt x25c x25c-src
rc_is 1 "X25c no trusted copy at all is refused"
has "wt: ~/Code/Org/repo-x25c/mise.toml is not trusted: $XNONE." "X25c the new reason"
has "    review: cat ~/Code/Org/repo-x25c/mise.toml" "X25c an untrusted differing copy is no baseline: the file itself is shown"
hasnt "review: diff" "X25c and no diff is offered"
mlog_no_line "trust $X/mise.toml" "X25c it is never trusted"
hook_not_ran "X25c the setup hook does not run"

# X25d: main's copy is a symlink to a trusted file that differs: it is no baseline either.
xfix x25d
xbranch x25d-src "$XA2"
print -r -- 'a=1' > "$ROOTTMP/outside.toml"
rm "$REPO/mise.toml"; ln -s "$ROOTTMP/outside.toml" "$REPO/mise.toml"
xseed
run "$REPO" wt x25d x25d-src
rc_is 1 "X25d a symlinked main copy is refused"
has "wt: ~/Code/Org/repo-x25d/mise.toml is not trusted: $XNONE." "X25d the new reason"
has "    review: cat ~/Code/Org/repo-x25d/mise.toml" "X25d a symlinked copy is no baseline: the file itself is shown"
hasnt "review: diff" "X25d and no diff is offered"
mlog_no_line "trust $X/mise.toml" "X25d it is never trusted"
hook_not_ran "X25d the setup hook does not run"

# X26: the re-check is bound to the vouching candidate; no other is tried.
xfix x26
xbranch x26-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib-x26" x26-src; mise_seed "$HOME/Code/Org/sib-x26/mise.toml"
xsib -b s26b "$HOME/Code/Org/sib-x26b" x26-src; mise_seed "$HOME/Code/Org/sib-x26b/mise.toml"
MOCK_MISE_MAIN_FLIP="$HOME/Code/Org/sib-x26/mise.toml" run "$REPO" wt x26 x26-src
rc_is 1 "X26 a vouching sibling that loses its trust meanwhile is refused"
mlog_line "trust --untrust $X/mise.toml" "X26 the worktree's trust is withdrawn"
has "wt: ~/Code/Org/repo-x26/mise.toml is not trusted: $XCHG." "X26 the reason"
eq "$(mlog_count "trust $X/mise.toml")" "1" "X26 the second sibling is not tried"
hook_not_ran "X26 the setup hook does not run"

# X27a: a registered sibling whose directory is gone is skipped without a read.
xfix x27a
xbranch x27a-src "$XA2"
xseed
xsib -b g27 "$HOME/Code/Org/sib-a27" x27a-src; rm -rf "$HOME/Code/Org/sib-a27"
xsib -b v27 "$HOME/Code/Org/sib-b27" x27a-src; mise_seed "$HOME/Code/Org/sib-b27/mise.toml"
run "$REPO" wt x27a x27a-src
rc_is 0 "X27a a later sibling vouches past a missing one"
has "wt: mise trust carried to ~/Code/Org/repo-x27a/mise.toml (trusted in ~/Code/Org/sib-b27)" "X27a the line names the live sibling"
mlog_line "trust $X/mise.toml" "X27a the tracked config is trusted in the worktree"
hook_ran "X27a the setup hook runs"
mlog_no_line "-C $HOME/Code/Org/sib-a27 trust --show" "X27a ... and the gone checkout is never read (defence in depth; XC2 pins the skip)"

# X27b: a failed read of a candidate skips it, says so once, and reads it once.
xfix x27b
xsib -b s27 "$HOME/Code/Org/sib-x27b"
print -r -- 'b=1' > "$HOME/Code/Org/sib-x27b/mise.local.toml"
mise_seed "$HOME/Code/Org/sib-x27b/mise.toml"; mise_seed "$HOME/Code/Org/sib-x27b/mise.local.toml"
MOCK_MISE_SHOW_FAIL_DIR="$REPO" run "$REPO" wt x27b
rc_is 0 "X27b a candidate whose trust status cannot be read does not stop the carry"
eq "$(print -r -- "$OUT" | grep -Fc -- "wt: cannot read mise's trust status for ~/Code/Org/repo — it cannot vouch.")" "1" "X27b the failed read is reported once for two files"
eq "$(grep -Fxc -- "-C $REPO trust --show" "$MLOG")" "1" "X27b ... and the candidate is read once"
has "wt: mise trust carried to ~/Code/Org/repo-x27b/mise.toml (trusted in ~/Code/Org/sib-x27b)" "X27b the sibling vouches for the tracked config"
has "wt: mise trust carried to ~/Code/Org/repo-x27b/mise.local.toml (trusted in ~/Code/Org/sib-x27b)" "X27b ... and for the local one"
hook_ran "X27b the setup hook runs"

# X28: a registered sibling replaced by a link into another repository never vouches.
xfix x28
xbranch x28-src "$XA2"
xseed
xsib -b s28 "$HOME/Code/Org/sib-x28" x28-src
git init -q "$HOME/Code/Org/other28"; print -r -- 'a=2' > "$HOME/Code/Org/other28/mise.toml"; mise_seed "$HOME/Code/Org/other28/mise.toml"
rm -rf "$HOME/Code/Org/sib-x28"; ln -s "$HOME/Code/Org/other28" "$HOME/Code/Org/sib-x28"
run "$REPO" wt x28 x28-src
rc_is 1 "X28 a link into another repository's checkout cannot vouch"
has "wt: ~/Code/Org/repo-x28/mise.toml is not trusted: $XNONE." "X28 the file is refused"
mlog_no_line "trust $X/mise.toml" "X28 it is never trusted"
hook_not_ran "X28 the setup hook does not run"

# X29: the first sibling in Git's order vouches. Git lists sib-a before sib-z.
xfix x29
xbranch x29-src "$XA2"
xseed
xsib -b other29 "$HOME/Code/Org/sib-a" x29-src; mise_seed "$HOME/Code/Org/sib-a/mise.toml"
xsib "$HOME/Code/Org/sib-z" x29-src; mise_seed "$HOME/Code/Org/sib-z/mise.toml"
eq "$(git -C "$REPO" worktree list --porcelain | sed -n 's|^worktree .*/||p' | tr '\n' ' ')" "repo sib-a sib-z " "X29 precondition: Git lists sib-a before sib-z"
run "$REPO" wt x29 x29-src
rc_is 0 "X29 the first sibling in Git's order vouches"
has "wt: mise trust carried to ~/Code/Org/repo-x29/mise.toml (trusted in ~/Code/Org/sib-a)" "X29 the line names the first sibling in Git's order"
mlog_no_line "-C $HOME/Code/Org/sib-z trust --show" "X29 the later sibling is never read"
mlog_line "trust $X/mise.toml" "X29 the tracked config is trusted in the worktree"
hook_ran "X29 the setup hook runs"

# X30: the review diffs against main's trusted, differing copy, not a sibling's.
xfix x30
xbranch x30-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib-x30" x30-src
print -r -- 'a=3' > "$HOME/Code/Org/sib-x30/mise.toml"; mise_seed "$HOME/Code/Org/sib-x30/mise.toml"
run "$REPO" wt x30 x30-src
rc_is 1 "X30 a trusted copy that differs does not vouch"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x30/mise.toml" "X30 the diff is against main's copy"
mlog_no_line "trust $X/mise.toml" "X30 it is never trusted"
hook_not_ran "X30 the setup hook does not run"
run "$REPO" wt-prepare x30
rc_is 1 "X30 wt-prepare refuses again"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x30/mise.toml" "X30 wt-prepare diffs against main's copy too"
mlog_no_line "trust $X/mise.toml" "X30 ... and still never trusted"
hook_not_ran "X30 ... and the setup hook still does not run"

# X31: a failed read of the worktree list during the carry trusts nothing.
xfix x31
xbranch x31-src "$XA2"
xseed
run "$REPO" wt x31 x31-src
rc_is 1 "X31 the first run is refused, the worktree exists"
cat "$MLOG" >> "$XALL"; : > "$MLOG"
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='worktree list' WT_FAIL_NTH=1 WT_FAIL_LOG="$FLOG" run "$REPO" _wt_mise_trust "$REPO" "$X"
rc_is 1 "X31 an unreadable worktree list returns 1"
has "wt: cannot read Git's worktree list for ~/Code/Org/repo — trusting nothing." "X31 it says so"
grep -q '^trust ' "$MLOG" && _fail "X31 nothing is trusted" || _pass "X31 nothing is trusted"

# X32: the worktree's own side is checked first: a directory in place of a config is refused
# even when a sibling holds a trusted regular copy.
xfix x32
mise_seed "$REPO/mise.toml"
xsib -b s32 "$HOME/Code/Org/sib-x32"
print -r -- 'b=1' > "$HOME/Code/Org/sib-x32/mise.local.toml"; mise_seed "$HOME/Code/Org/sib-x32/mise.local.toml"
run "$REPO" wt x32
rc_is 0 "X32 the sibling vouches for the local config at first"
mlog_line "trust $X/mise.local.toml" "X32 the local config is trusted in the worktree at first"
hook_ran "X32 the setup hook runs at first"
rm -f "$X/mise.local.toml"; mkdir "$X/mise.local.toml"
cat "$MLOG" >> "$XALL"; : > "$MLOG"
rm -f "$ROOTTMP/hook-ran"
run "$REPO" wt-prepare x32
rc_is 1 "X32 a directory in place of the config is refused"
hook_not_ran "X32 the setup hook does not run"
has "wt: ~/Code/Org/repo-x32/mise.local.toml is not trusted: $XSYM." "X32 the worktree's own side is the reason"
has "    review: cat ~/Code/Org/repo-x32/mise.local.toml" "X32 review shows the file itself"
mlog_no_line "trust $X/mise.local.toml" "X32 it is never trusted"

# X33: a harness checkout nested inside main. mise lists main's configs as its parents; they
# must not answer for it.
xfix x33
xbranch x33-src "$XA2"
xseed
xsib -b h1 "$REPO/.claude/worktrees/h1" x33-src
run "$REPO" wt x33 x33-src
rc_is 1 "X33 a nested checkout whose own copy is untrusted does not vouch"
has "wt: ~/Code/Org/repo-x33/mise.toml is not trusted: $XNONE." "X33 main's trusted parent config did not answer for it"
mlog_no_line "trust $X/mise.toml" "X33 it is never trusted"
hook_not_ran "X33 the setup hook does not run"
mise_seed "$REPO/.claude/worktrees/h1/mise.toml"
run "$REPO" wt-prepare x33
rc_is 0 "X33 once its own copy is trusted it vouches"
mlog_line "trust $X/mise.toml" "X33 the tracked config is trusted in the worktree"
hook_ran "X33 the setup hook runs"
has "wt: mise trust carried to ~/Code/Org/repo-x33/mise.toml (trusted in ~/Code/Org/repo/.claude/worktrees/h1)" "X33 the line names the nested checkout"

# X34: the search reads a candidate once, however many files consult it.
xfix x34
xbranch x34-src "$XA2"
mise_seed "$REPO/mise.toml"
xsib -b s34 "$HOME/Code/Org/sib-x34"
print -r -- 'a=3' > "$HOME/Code/Org/sib-x34/mise.toml"; print -r -- 'b=1' > "$HOME/Code/Org/sib-x34/mise.local.toml"
mise_seed "$HOME/Code/Org/sib-x34/mise.toml"; mise_seed "$HOME/Code/Org/sib-x34/mise.local.toml"
run "$REPO" wt x34 x34-src
rc_is 1 "X34 the tracked config is refused"
has "wt: ~/Code/Org/repo-x34/mise.toml is not trusted: $XNONE." "X34 with the new reason"
has "wt: mise trust carried to ~/Code/Org/repo-x34/mise.local.toml (trusted in ~/Code/Org/sib-x34)" "X34 the local config is carried from the sibling"
mlog_line "trust $X/mise.local.toml" "X34 the local config is trusted in the worktree"
mlog_no_line "trust $X/mise.toml" "X34 the tracked config is never trusted"
hook_not_ran "X34 the setup hook does not run"
cutln="$(mlog_ln "trust $X/mise.local.toml")"
eq "$(head -n $((cutln - 1)) "$MLOG" | grep -Fxc -- "-C $HOME/Code/Org/sib-x34 trust --show")" "1" "X34 the sibling is read once before the first trust"

# X35: a sibling whose path holds ': '.
xfix x35
xbranch x35-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib: x35" x35-src; mise_seed "$HOME/Code/Org/sib: x35/mise.toml"
run "$REPO" wt x35 x35-src
rc_is 0 "X35 a sibling whose path holds ': ' vouches"
has "wt: mise trust carried to ~/Code/Org/repo-x35/mise.toml (trusted in ~/Code/Org/sib: x35)" "X35 the carried line shows its tilde path"
mlog_line "trust $X/mise.toml" "X35 the tracked config is trusted in the worktree"
hook_ran "X35 the setup hook runs"
xfix x35
xbranch x35-src "$XA2"
xseed
xsib "$HOME/Code/Org/sib: x35" x35-src
print -r -- 'a=3' > "$HOME/Code/Org/sib: x35/mise.toml"; mise_seed "$HOME/Code/Org/sib: x35/mise.toml"
run "$REPO" wt x35 x35-src
rc_is 1 "X35 a trusted copy that differs is refused"
has "    review: diff ~/Code/Org/repo/mise.toml ~/Code/Org/repo-x35/mise.toml" "X35 the diff is against main's copy"
hasnt "diff ~/'Code/Org/sib: x35" "X35 ... and never offers the sibling's copy as a baseline"
mlog_no_line "trust $X/mise.toml" "X35 it is never trusted"
hook_not_ran "X35 the setup hook does not run"

# X36: wt run from inside a sibling with no start point: the caller's checkout gets no preference.
xfix x36
xbranch x36-src "$XA2"
xseed
xsib -b a36 "$HOME/Code/Org/sib-a" x36-src; mise_seed "$HOME/Code/Org/sib-a/mise.toml"
xsib -b c36 "$HOME/Code/Org/sib-c" x36-src; mise_seed "$HOME/Code/Org/sib-c/mise.toml"
run "$HOME/Code/Org/sib-c" wt x36
rc_is 0 "X36 the first sibling in Git's order vouches"
has "wt: mise trust carried to ~/Code/Org/repo-x36/mise.toml (trusted in ~/Code/Org/sib-a)" "X36 the line names the first sibling, not the caller's checkout"
mlog_no_line "-C $HOME/Code/Org/sib-c trust --show" "X36 the caller's checkout is never read"
mlog_line "trust $X/mise.toml" "X36 the tracked config is trusted in the worktree"
hook_ran "X36 the setup hook runs"

# X37: the check-then-trust race. A writer who controls only the worktree file shows good bytes
# to the search, its own to `mise trust` (which records their hash) and to the first status read,
# and good bytes again afterwards; every comparison of bytes then passes. The file's identity
# (inode and change time) cannot be put back, so the carry sees that it was written. Only
# mise.toml is trusted in main: the untrusted mise.local.toml that xfix also copies through
# .worktreeinclude is refused alongside the race (it matches no trusted copy), and the other
# assertions below name mise.toml.
xfix x37
mise_seed "$REPO/mise.toml"
MOCK_MISE_FLIP_RACE='evil=1\n' run "$REPO" wt x37
rc_is 1 "X37 a file rewritten while it is being trusted is refused"
has "wt: ~/Code/Org/repo-x37/mise.toml is not trusted: $XCHG." "X37 the reason"
has "wt: ~/Code/Org/repo-x37/mise.toml is not trusted: $XCHG."$'\n'"$XHINT"$'\n'"    review: cat ~/Code/Org/repo-x37/mise.toml" "X37 the hint sits between the headline and the review line"
hasnt "mise.local.toml is not trusted: $XCHG" "X37 the other file is refused for its own reason"
has "wt: ~/Code/Org/repo-x37/mise.local.toml is not trusted: $XNONE." "X37 the carry goes on: the other file is refused for its own reason"
mlog_line "trust $X/mise.toml" "X37 the file was trusted (the race really ran)"
mlog_line "trust --untrust $X/mise.toml" "X37 the trust is withdrawn"
hook_not_ran "X37 the setup hook does not run"
eq "$(awk -v p="$X/mise.toml" 'index($0, p "\t") == 1 { n++ } END { print n + 0 }' "$MISE_STUB_STORE")" "0" "X37 the store holds no entry for the file afterwards"
hasnt "mise trust carried" "X37 nothing is reported as carried"

# X38: <dest> itself is a symlink to another checkout, which holds an untrusted copy that a
# trusted one in main equals. Trusting <dest>/mise.toml would land on that other checkout.
xfix x38; xseed
xsib -b s38 "$HOME/Code/Org/sib-x38"
ln -s "$HOME/Code/Org/sib-x38" "$X"
run "$REPO" _wt_mise_trust "$REPO" "$X"
rc_is 1 "X38 a destination that is a symlink trusts nothing"
has "wt: ~/Code/Org/repo-x38 is a symlink — trusting nothing." "X38 it says so"
grep -q '^trust ' "$MLOG" && _fail "X38 no trust call at all" || _pass "X38 no trust call at all"

# X39: the worktree list is read once per run, however many files need the candidates.
xfix x39
xsib -b x39 "$X"; cp -p "$REPO/mise.local.toml" "$X/mise.local.toml"
xseed
PATH="$FAILSTUBS:$PATH" WT_FAIL_MATCH='worktree list' WT_FAIL_NTH=0 WT_FAIL_LOG="$FLOG" run "$REPO" _wt_mise_trust "$REPO" "$X"
rc_is 0 "X39 two untrusted files are carried"
mlog_line "trust $X/mise.toml" "X39 the tracked config is trusted"
mlog_line "trust $X/mise.local.toml" "X39 so is the local one"
eq "$(wc -l < "$FLOG" | tr -d ' ')" "1" "X39 Git's worktree list is read once for both"

# X40: _WT_MISE_CARRIED counts one run: a second run with nothing to carry resets it.
x40_twice() {
  _wt_mise_trust "$REPO" "$X" >/dev/null 2>&1; print -r -- "carried=$_WT_MISE_CARRIED"
  _wt_mise_trust "$REPO" "$X" >/dev/null 2>&1; print -r -- "carried=$_WT_MISE_CARRIED"
}
xfix x40
xsib -b x40 "$X"
xseed
run "$REPO" x40_twice
eq "$OUT" "$(print -rl -- carried=1 carried=0)" "X40 the count is 1 after a carry and 0 after a run with nothing to carry"

# X41: the race a writer of the vouching copy can run. The worktree's mise.toml holds the
# writer's bytes from the start (committed on the source branch) and is never written again.
# Main's copy holds good bytes that mise trusts; the writer shows them to every status read of
# main and its own bytes to every `cmp`, so each listing says `trusted` and each comparison
# says identical. Nothing is written to the store. Only the copy's identity shows it was
# written, so only the vouching half of the pin catches this.
xfix x41
xbranch x41-src 'print -r -- "evil=1" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
mise_seed "$REPO/mise.toml"
MOCK_MISE_FLIP_VOUCH="$REPO/mise.toml" MOCK_MISE_FLIP_VOUCH_BYTES='evil=1\n' run "$REPO" wt x41 x41-src
rc_is 1 "X41 a vouching copy rewritten while the file is being trusted is refused"
has "wt: ~/Code/Org/repo-x41/mise.toml is not trusted: $XCHG."$'\n'"$XHINT"$'\n'"    review: cat ~/Code/Org/repo-x41/mise.toml" "X41 the reason, the hint and the review line"
mlog_line "trust $X/mise.toml" "X41 the file was trusted (the race really ran)"
mlog_line "trust --untrust $X/mise.toml" "X41 the trust is withdrawn"
hook_not_ran "X41 the setup hook does not run"
eq "$(awk -v p="$X/mise.toml" 'index($0, p "\t") == 1 { n++ } END { print n + 0 }' "$MISE_STUB_STORE")" "0" "X41 the store holds no entry for the file afterwards"
eq "$(awk -v p="$REPO/mise.toml" 'index($0, p "\t") == 1 { n++ } END { print n + 0 }' "$MISE_STUB_STORE")" "1" "X41 the vouching copy has exactly its seeded store entry"
grep -Fxq -- "$REPO/mise.toml"$'\t'"$(print -r -- 'a=1' | shasum -a 256 | cut -d' ' -f1)" "$MISE_STUB_STORE" && _pass "X41 ... and it is the hash of the good bytes" || _fail "X41 ... and it is the hash of the good bytes"
eq "$(<$X/mise.toml)" "evil=1" "X41 the worktree's file still holds the writer's bytes"
hasnt "mise trust carried to ~/Code/Org/repo-x41/mise.toml" "X41 the file is not reported as carried"

# X42, X43: _wt_mise_ident, the file's own pin. X42: an untouched file reads the same twice, as
# one line, and a missing path has none. X43: rewriting the content (same size) and replacing
# the file with a symlink to an identical copy each change it.
cat "$MLOG" >> "$XALL"; setup
XI="$ROOTTMP/xi"; mkdir -p "$XI"
print -r -- 'a=1' > "$XI/f.toml"
run "$REPO" _wt_mise_ident "$XI/f.toml"; xi1="$OUT"
run "$REPO" _wt_mise_ident "$XI/f.toml"
eq "$OUT" "$xi1" "X42 an untouched file reads the same twice"
eq "$(print -r -- "$xi1" | wc -l | tr -d ' ')" "1" "X42 ... as exactly one line"
[[ "$xi1" == <->\ <->.<-> ]] && _pass "X42 ... holding an inode and a change time with a fraction" || _fail "X42 ... holding an inode and a change time with a fraction ('$xi1')"
run "$REPO" _wt_mise_ident "$XI/missing.toml"
rc_is 1 "X42 a missing path has no identity"
print -r -- 'a=2' > "$XI/f.toml"
run "$REPO" _wt_mise_ident "$XI/f.toml"; xi2="$OUT"
[[ -n "$xi2" && "$xi2" != "$xi1" ]] && _pass "X43 rewriting the content changes the identity" || _fail "X43 rewriting the content changes the identity"
cp -p "$XI/f.toml" "$XI/copy.toml"; rm "$XI/f.toml"; ln -s "$XI/copy.toml" "$XI/f.toml"
run "$REPO" _wt_mise_ident "$XI/f.toml"
[[ -n "$OUT" && "$OUT" != "$xi2" ]] && _pass "X43 replacing the file with a symlink to an identical copy changes the identity" || _fail "X43 replacing the file with a symlink to an identical copy changes the identity"

# --- wt-rm checks mise trust before it disrupts anything (spec §5) ---------------------
# xrfix <slug> — xfix's repository with a git-ignored mise.local.toml (so the worktree stays
# clean), a hook that records its `setup` and `teardown` verbs, both configs trusted in main,
# and the worktree $X already made by `wt`, with fresh herdr and mise logs.
xrfix() {
  xfix "$1"
  print -r -- 'mise.local.toml' > "$REPO/.gitignore"
  git -C "$REPO" add .gitignore; git -C "$REPO" commit -q -m ignore
  mkhook "$REPO" "#!/bin/sh
case \"\$1\" in
  setup) touch '$ROOTTMP/setup-ran' ;;
  teardown) touch '$ROOTTMP/teardown-ran' ;;
esac"
  xseed
  run "$REPO" wt "$1"
  [[ "$RC" == 0 ]] || _fail "xrfix $1: wt failed (rc=$RC)"
  cat "$MLOG" >> "$XALL"; : > "$HLOG"; : > "$MLOG"
}
# xr_herdr — a running default Herdr session holding a workspace at $X (section E's fixture),
# so a close that never happens cannot pass for one that did.
xr_herdr() {
  export MOCK_H_SESSION_LIST="{\"sessions\":[{\"default\":true,\"name\":\"default\",\"running\":true,\"session_dir\":\"$ROOTTMP/default\"}]}"
  export MOCK_H_WORKSPACES="{\"result\":{\"workspaces\":[{\"workspace_id\":\"wx\",\"worktree\":{\"checkout_path\":\"$X\"}}]}}"
  export MOCK_H_PANES='{"result":{"panes":[]}}'
}
teardown_ran()    { [[ -e "$ROOTTMP/teardown-ran" ]] && _pass "$1" || _fail "$1" }
teardown_not_ran() { [[ -e "$ROOTTMP/teardown-ran" ]] && _fail "$1" || _pass "$1" }
dir_there() { [[ -d "$1" ]] && _pass "$2" || _fail "$2" }
dir_gone()  { [[ -d "$1" ]] && _fail "$2" || _pass "$2" }

# XR1: an untrusted config stops step 1 before any Herdr call, hook or removal.
xrfix xr1; xr_herdr
print -r -- 'b=2' > "$X/mise.local.toml"
run "$REPO" wt-rm xr1
rc_is 1 "XR1 a config that matches no trusted copy refuses wt-rm"
has "wt: ~/Code/Org/repo-xr1/mise.local.toml is not trusted: $XNONE." "XR1 the refusal names the file and the new reason"
has "wt-rm: nothing was closed or removed — review the mise config above, then: wt-rm xr1" "XR1 the step-1 line follows"
r1="$(oline "mise.local.toml is not trusted")"; r2="$(oline "nothing was closed or removed")"
[[ -n "$r1" && -n "$r2" ]] && (( r1 < r2 )) && _pass "XR1 the step-1 line comes after the report" || _fail "XR1 the step-1 line comes after the report ($r1, $r2)"
eq "$(<$HLOG)" "" "XR1 Herdr is not called at all"
teardown_not_ran "XR1 the teardown hook does not run"
dir_there "$X" "XR1 the checkout still exists"
mlog_no_line "trust $X/mise.local.toml" "XR1 nothing is trusted"

# XR2: a config main vouches for is carried, then wt-rm goes through teardown and removal.
xrfix xr2; xr_herdr
mise_unseed "$X/mise.local.toml"
run "$REPO" wt-rm xr2
rc_is 0 "XR2 a config that main vouches for does not stop wt-rm"
mlog_line "trust $X/mise.local.toml" "XR2 the config is trusted in the worktree"
eq "$(mlog_count "trust $X/")" "1" "XR2 ... and only that one"
has "wt: mise trust carried to ~/Code/Org/repo-xr2/mise.local.toml (trusted in ~/Code/Org/repo)" "XR2 the carried line names main"
hlogged "workspace close" "XR2 the Herdr workspace is closed"
teardown_ran "XR2 the teardown hook runs"
dir_gone "$X" "XR2 the checkout is removed (a Herdr-owned lock, double force)"

# XR3: main's own read fails and a sibling vouches: the cannot-vouch line, then the carry.
xrfix xr3; xr_herdr
mise_unseed "$X/mise.local.toml"
xsib -b s-xr3 "$HOME/Code/Org/sib-xr3"
print -r -- 'b=1' > "$HOME/Code/Org/sib-xr3/mise.local.toml"; mise_seed "$HOME/Code/Org/sib-xr3/mise.local.toml"
MOCK_MISE_SHOW_FAIL_DIR="$REPO" run "$REPO" wt-rm xr3
rc_is 0 "XR3 a sibling vouches when main cannot be read"
has "wt: cannot read mise's trust status for ~/Code/Org/repo — it cannot vouch." "XR3 main's failed read is reported"
has "wt: mise trust carried to ~/Code/Org/repo-xr3/mise.local.toml (trusted in ~/Code/Org/sib-xr3)" "XR3 the sibling is named"
teardown_ran "XR3 the teardown hook runs"
dir_gone "$X" "XR3 the checkout is removed"

# XR4: the destination's own read fails: nothing is trusted and nothing is closed.
xrfix xr4; xr_herdr
MOCK_MISE_SHOW_FAIL_DIR="$X" run "$REPO" wt-rm xr4
rc_is 1 "XR4 an unreadable destination refuses wt-rm"
has "wt: cannot read mise's trust status for ~/Code/Org/repo-xr4 — trusting nothing." "XR4 the carry's own line"
has "wt-rm: nothing was closed or removed — review the mise config above, then: wt-rm xr4" "XR4 the step-1 line"
eq "$(<$HLOG)" "" "XR4 Herdr is not called at all"
teardown_not_ran "XR4 the teardown hook does not run"
dir_there "$X" "XR4 the checkout still exists"

# XR5a: no hook, no check: mise is never called, whatever the configs say.
cat "$MLOG" >> "$XALL"; setup
print -r -- 'a=1' > "$REPO/mise.toml"; git -C "$REPO" add mise.toml; git -C "$REPO" commit -q -m cfg
X="$HOME/Code/Org/repo-xr5a"
mise_seed "$REPO/mise.toml"
run "$REPO" wt xr5a
[[ "$RC" == 0 ]] || _fail "XR5a fixture: wt failed (rc=$RC)"
mise_unseed "$X/mise.toml"
cat "$MLOG" >> "$XALL"; : > "$MLOG"
run "$REPO" wt-rm xr5a
rc_is 0 "XR5a a repository with no hook removes its worktree despite an untrusted config"
eq "$(<$MLOG)" "" "XR5a mise is never called"
dir_gone "$X" "XR5a the checkout is removed"

# XR5b: the checkout is already gone: only the registration is finished, and mise is never called.
xrfix xr5b
rm -rf "$X"
run "$REPO" wt-rm xr5b
rc_is 0 "XR5b a checkout that is already gone has its registration finished"
has "✓ removed Git's registration of $X" "XR5b the registration is removed"
eq "$(<$MLOG)" "" "XR5b mise is never called"
teardown_not_ran "XR5b the teardown hook does not run"

# XR6: Herdr's close leaves a config untrusted: wt-rm stops at the hook, workspaces closed.
xrfix xr6; xr_herdr
MOCK_H_CLOSE_TOUCH="$X/mise.local.toml" run "$REPO" wt-rm xr6
rc_is 1 "XR6 a config that is untrusted once the workspaces are closed stops wt-rm"
has "wt-rm: ~/Code/Org/repo-xr6 has untrusted mise config (mise.local.toml) — teardown not run, Herdr workspaces and app spaces closed." "XR6 the headline names the file"
has "    Review the mise config, then retry: wt-rm xr6" "XR6 the retry line"
hlogged "workspace close" "XR6 the workspace was closed"
teardown_not_ran "XR6 the teardown hook does not run"
dir_there "$X" "XR6 the checkout still exists"
hasnt "is not trusted" "XR6 the re-check only reads: it explains nothing"
grep -q '^trust ' "$MLOG" && _fail "XR6 the re-check trusts nothing" || _pass "XR6 the re-check trusts nothing"

# XR6c: the re-check only reads. Main trusts an EMPTY copy, and the close leaves the worktree's
# copy empty too, so a re-check that ran the carry would find a witness and trust it.
xrfix xr6c; xr_herdr
: > "$REPO/mise.local.toml"; mise_seed "$REPO/mise.local.toml"
MOCK_H_CLOSE_TOUCH="$X/mise.local.toml" run "$REPO" wt-rm xr6c
rc_is 1 "XR6c a config untrusted after the close stops wt-rm even though main trusts identical bytes"
has "has untrusted mise config (mise.local.toml) — teardown not run, Herdr workspaces and app spaces closed." "XR6c the headline names the file"
mlog_no_line "trust $X/mise.local.toml" "XR6c the re-check issues no trust"
grep -q '^trust ' "$MLOG" && _fail "XR6c no trust call at all in this run" || _pass "XR6c no trust call at all in this run"
teardown_not_ran "XR6c the teardown hook does not run"

# XR6b: every untrusted file is named, in mise's order. A hard link lets one truncation
# untrust two names.
xrfix xr6b; xr_herdr
print -r -- '.mise.toml' >> "$REPO/.git/info/exclude"
ln "$X/mise.local.toml" "$X/.mise.toml"
mise_seed "$X/.mise.toml"; cat "$MLOG" >> "$XALL"; : > "$MLOG"
MOCK_H_CLOSE_TOUCH="$X/mise.local.toml" run "$REPO" wt-rm xr6b
rc_is 1 "XR6b two untrusted files stop wt-rm"
has "has untrusted mise config (mise.local.toml, .mise.toml) — teardown not run, Herdr workspaces and app spaces closed." "XR6b both are named, comma separated"
teardown_not_ran "XR6b the teardown hook does not run"

# XR7: the read right before teardown fails.
xrfix xr7; xr_herdr
MOCK_H_CLOSE_TOUCH="$ROOTTMP/closed" MOCK_MISE_SHOW_FAIL_WHEN="$ROOTTMP/closed" run "$REPO" wt-rm xr7
rc_is 1 "XR7 an unreadable trust status before teardown stops wt-rm"
has "wt-rm: cannot read mise's trust status for ~/Code/Org/repo-xr7 — teardown not run, Herdr workspaces and app spaces closed." "XR7 the headline"
has "    Review the mise config, then retry: wt-rm xr7" "XR7 the retry line"
hlogged "workspace close" "XR7 the workspace was closed"
teardown_not_ran "XR7 the teardown hook does not run"
dir_there "$X" "XR7 the checkout still exists"
hasnt "has untrusted mise config" "XR7 a failed read is not reported as untrusted config"

# XR8: another owner's lock is classified before the carry, so a refused removal makes no mise call.
xrfix xr8; xr_herdr
mise_unseed "$X/mise.local.toml"
git -C "$REPO" worktree unlock "$X" 2>/dev/null
git -C "$REPO" worktree lock --reason "user maintenance" "$X"
run "$REPO" wt-rm xr8
rc_is 1 "XR8 a worktree locked by another owner is refused"
has "is locked for another reason: user maintenance" "XR8 the lock is the reason"
eq "$(<$MLOG)" "" "XR8 mise is not called before the lock is classified"
eq "$(<$HLOG)" "" "XR8 Herdr is not called"

# XR9: the uncommitted-changes check comes first as well.
xrfix xr9; xr_herdr
mise_unseed "$X/mise.local.toml"
print -r -- 'wip' > "$X/dirty.txt"
run "$REPO" wt-rm xr9
rc_is 1 "XR9 a dirty worktree is refused"
has "has uncommitted changes" "XR9 the dirty tree is the reason"
eq "$(<$MLOG)" "" "XR9 mise is not called before check 1"
eq "$(<$HLOG)" "" "XR9 Herdr is not called"

# XR10: a valid hook and no mise installed: wt-rm goes through and mise is never called.
xrfix xr10; xr_herdr
PATH="$(nomise_path)" run "$REPO" wt-rm xr10
rc_is 0 "XR10 wt-rm succeeds where mise is not installed"
teardown_ran "XR10 the teardown hook runs"
dir_gone "$X" "XR10 the checkout is removed"
eq "$(<$MLOG)" "" "XR10 mise is never called"

# XR11: an invalid hook is refused before any mise call.
xrfix xr11; xr_herdr
git -C "$REPO" update-index --chmod=-x .worktreehook
run "$REPO" wt-rm xr11
rc_is 1 "XR11 an invalid hook refuses wt-rm"
has "wt: .worktreehook is indexed as 100644, not 100755." "XR11 the hook is the reason"
eq "$(<$MLOG)" "" "XR11 mise is never called"
eq "$(<$HLOG)" "" "XR11 Herdr is not called"
teardown_not_ran "XR11 the teardown hook does not run"
dir_there "$X" "XR11 the checkout still exists"

# mise_sweep <log> — sets $bad to every trust call in <log> that is not aimed at a file of a
# destination checkout (an allowlist: `…/Code/Org/repo-<slug>/…` or `…/Code/Org/co: lon-<slug>/…`,
# which is where wt and the cases above make worktrees), or that is bare or uses --all, or whose
# path holds a `..` segment (which could satisfy the patterns and still point elsewhere), or
# in which `trust` is a word anywhere but the start (a global option in front of it), except
# the read `-C <dir> trust --show`. The log joins arguments with spaces, so the stub's
# $MISESTUBS/mise-unexpected.log (one record per rejected call, arguments kept apart) is what
# catches an extra path on an otherwise allowed shape.
mise_sweep() {
  bad=""
  local l
  while IFS= read -r l; do
    case "$l" in
      "-C "*" trust --show") ;;
      *" trust "*) bad+="[$l] " ;;
      trust|*" trust"|*--all*) bad+="[$l] " ;;
      "trust "*/../*|"trust "*/..) bad+="[$l] " ;;
      "trust "*/Code/Org/repo-*/*|"trust --untrust "*/Code/Org/repo-*/*) ;;
      "trust "*/Code/Org/"co: lon-"*/*|"trust --untrust "*/Code/Org/"co: lon-"*/*) ;;
      "trust "*|"trust --untrust "*) bad+="[$l] " ;;
    esac
  done < "$1"
}

# X13c: the sweep itself flags a path that satisfies an allowed pattern through a `..` segment.
print -r -- "trust /h/Code/Org/repo-a/../repo/mise.toml" > "$MISESTUBS/sweep-probe.log"
mise_sweep "$MISESTUBS/sweep-probe.log"
[[ -n "$bad" ]] && _pass "X13c the sweep flags a path with a .. segment" || _fail "X13c the sweep flags a path with a .. segment"
print -r -- "trust --untrust /h/Code/Org/repo-a/mise.toml" > "$MISESTUBS/sweep-probe.log"
mise_sweep "$MISESTUBS/sweep-probe.log"
[[ -z "$bad" ]] && _pass "X13c ... and passes the same path without it" || _fail "X13c ... and passes the same path without it"

# X13d: the stub logs every call it rejects, arguments kept apart, and the sweep sees a global
# option in front of `trust`. The calls go straight to the stub, with the text log pointed at a
# scratch file, its own rejected-call log (so XUNEXP, which X13 judges, is neither fed nor
# cleared here) and stdin from /dev/null (X13b).
XP="$MISESTUBS/probe"; mkdir -p "$XP"; print -r -- 'a=1' > "$XP/mise.toml"
XPU="$MISESTUBS/probe-unexpected.log"
xprobe() {   # xprobe <argv...> — the stub's exit status in $prc
  MLOG="$MISESTUBS/probe-mlog.log" MISE_UNEXPECTED_LOG="$XPU" "$MISESTUBS/mise" "$@" >/dev/null 2>&1 </dev/null; prc=$?
}
: > "$XPU"
xprobe -C "$XP" trust "$XP/mise.toml"
eq "$prc" "3" "X13d -C <dir> trust <path> is rejected"
xprobe trust "$XP/mise.toml" "$XP/other file.toml"
eq "$prc" "3" "X13d trust <a> <b> is rejected"
xprobe -C "$XP" trust --untrust "$XP/mise.toml"
eq "$prc" "3" "X13d -C <dir> trust --untrust <path> is rejected"
xprobe trust --all
eq "$prc" "3" "X13d trust --all is rejected"
eq "$(wc -l < "$XPU" | tr -d ' ')" "4" "X13d each rejected call is one record in the unexpected log"
eq "$(sed -n 2p "$XPU")" "trust $XP/mise.toml $XP/other\\ file.toml " "X13d ... with its arguments kept apart"
: > "$XPU"
xprobe -C "$XP" trust --show
eq "$prc" "0" "X13d the read -C <dir> trust --show is accepted"
xprobe trust "$XP/mise.toml"
eq "$prc" "0" "X13d trust <path> is accepted"
xprobe trust --untrust "$XP/mise.toml"
eq "$prc" "0" "X13d trust --untrust <path> is accepted"
eq "$(<$XPU)" "" "X13d ... and none of the three is logged as rejected"
print -r -- "-C /h/Code/Org/repo trust /h/Code/Org/repo/mise.toml" > "$MISESTUBS/sweep-probe.log"
mise_sweep "$MISESTUBS/sweep-probe.log"
[[ -n "$bad" ]] && _pass "X13d the sweep flags a trust call with a global option in front" || _fail "X13d the sweep flags a trust call with a global option in front"
printf '%s\n' "-C /h/Code/Org/repo-a trust --show" "trust /h/Code/Org/repo-a/mise.toml" "trust --untrust /h/Code/Org/repo-a/mise.toml" > "$MISESTUBS/sweep-probe.log"
mise_sweep "$MISESTUBS/sweep-probe.log"
[[ -z "$bad" ]] && _pass "X13d ... and passes the three allowed shapes" || _fail "X13d ... and passes the three allowed shapes ($bad)"

# X13: over everything above, mise trust is only ever given one worktree file.
cat "$MLOG" >> "$XALL"
mise_sweep "$XALL"
eq "$bad" "" "X13 mise trust is never bare, never --all, and only ever aimed at a file of a destination checkout"
eq "$(<$XUNEXP)" "" "X13 ... and mise rejected no call"; : > "$XUNEXP"
xn="$(wc -l < "$XALL")"; : > "$XALL"
# A branch name containing ! (legal in a ref) is single-quoted in every recovery line a
# person pastes, because (q-) leaves ! bare and interactive zsh then expands it as history.
# A plain name still prints unchanged.
run "$REPO" _wt_q 'fix!foo'
eq "$OUT" "'fix!foo'" "Y9 a name with ! is single-quoted"
run "$REPO" _wt_q 'plain-name'
eq "$OUT" "plain-name" "Y9 a plain name prints unchanged"
run "$REPO" _wt_q 'fix/foo'
eq "$OUT" "fix/foo" "Y9 a slash is left alone"

xfix 'fix!foo'; xseed
run "$REPO" wt 'fix!foo'
rc_is 0 "Y10 a branch with ! is created"
has "wt: branching 'fix!foo' from" "Y10 the branching line quotes it"
print -r -- 'edited' >> "$X/mise.local.toml"
run "$REPO" wt 'fix!foo'
has "    then:   mise trust ~/'Code/Org/repo-fix!foo/mise.local.toml'" "Y10 the reopen's trust line quotes the path"
hasnt "mise trust ~/Code/Org/repo-fix!foo/mise.local.toml" "Y10 ... and never prints it unquoted"

xfix 'fix!bar'; xseed
xbranch fixbar-src 'print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
run "$REPO" wt 'fix!bar' fixbar-src
rc_is 1 "Y11 a preparation refusal for a branch with !"
has "review the mise config above, then: wt-prepare 'fix!bar' && wt 'fix!bar'" "Y11 the refusal recovery line quotes it twice"

cat "$MLOG" >> "$XALL"; setup
mkhook "$REPO" '#!/bin/sh
[ "$1" = setup ] && exit 5
[ "$1" = teardown ] && exit 4
exit 0'
run "$REPO" wt 'fix!baz'
rc_is 1 "Y12 a failing setup hook for a branch with !"
has "fix it, then: wt-prepare 'fix!baz' && wt 'fix!baz'" "Y12 the hook recovery line quotes it"
run "$REPO" wt-prepare 'fix!baz'
has "fix it, then: wt-prepare 'fix!baz' && wt 'fix!baz'" "Y12 so does wt-prepare's own"
run "$REPO" wt-rm 'fix!baz'
rc_is 1 "Y12 a failing teardown for a branch with !"
has "Fix it and retry: wt-rm 'fix!baz'" "Y12 the wt-rm retry line quotes it"
has "Or resume work with: wt-prepare 'fix!baz' && wt 'fix!baz'" "Y12 ... and the resume line"

cat "$MLOG" >> "$XALL"; setup
git -C "$REPO" branch 'fix!old'
run "$REPO" wt 'fix!old' main
has "wt: branch 'fix!old' already exists — drop the start point." "Y13 the existing-branch refusal quotes it"

[[ -e "$STDIN_LOG" ]] && stdin_bad="$(<"$STDIN_LOG")" || stdin_bad=""
eq "$stdin_bad" "" "X13b every mise call wt makes has stdin from /dev/null"
: > "$STDIN_LOG"
[[ "$xn" -gt 20 ]] && _pass "X13 the section's log was actually collected" || _fail "X13 the section's log was actually collected"

print -r -- "Y. wt — reopen carry and the popup"
# --- Y. wt — reopen carry and the popup ---------------------------------------
# A reopen runs the same carry as a creation (spec §6) but never stops and never runs a hook:
# what it cannot carry is reported, and the workspace opens anyway.
# ypop <dir> <branch> — wt-prompt as the popup runs it: the branch, then SENTINEL, on stdin.
# A popup that waited for Enter consumed the sentinel (REST=); one that did not leaves it
# (REST=SENTINEL). STATUS= is wt-prompt's own exit status, since the group's is always 0.
ypop() {
  OUT="$(cd "$1" && source "$FUNCS" && { print -r -- "$2"; print -r -- SENTINEL } | {
    wt-prompt; s=$?; IFS= read -r rest; print -r -- "REST=$rest"; print -r -- "STATUS=$s" } 2>&1)"
}

xfix y1; xseed
run "$REPO" wt y1
rc_is 0 "Y1 the carry succeeds first"
print -r -- 'edited' >> "$X/mise.local.toml"
cat "$MLOG" >> "$XALL"; : > "$MLOG"; : > "$DLOG"
run "$REPO" wt y1
rc_is 0 "Y1 reopening a worktree with an untrusted config succeeds"
has "wt: ~/Code/Org/repo-y1/mise.local.toml is not trusted: it matches no trusted copy in this repository's checkouts." "Y1 the refusal names the file and the reason"
has "    review: diff ~/Code/Org/repo/mise.local.toml ~/Code/Org/repo-y1/mise.local.toml" "Y1 the review line"
has "wt: opening ~/Code/Org/repo-y1 anyway — its shells load no project mise config until the files above are trusted." "Y1 the reopen line"
hasnt "wt-prepare" "Y1 no wt-prepare recovery is offered"
r1="$(oline "mise.local.toml is not trusted")"; r2="$(oline "opening ~/Code/Org/repo-y1 anyway")"
[[ -n "$r1" && -n "$r2" ]] && (( r1 < r2 )) && _pass "Y1 the opening-anyway line comes after the report" || _fail "Y1 the opening-anyway line comes after the report ($r1, $r2)"
hasnt "never prepared" "Y1 nothing was carried, so no never-prepared line"
dlogged "--worktree $REPO $X" "Y1 the workspace still opens"
grep -q '^trust ' "$MLOG" && _fail "Y1 nothing is trusted" || _pass "Y1 nothing is trusted"
mlog_line "-C $X trust --show" "Y1 the status was read"
ypop "$REPO" y1
has "is not trusted" "Y6 the popup shows the warning"
has "Press Enter to close." "Y6 and asks for Enter"
has "STATUS=0" "Y6 the warning does not change the exit status"
hasline "REST=" "Y6 it waited for the Enter line"
hasnt "SENTINEL" "Y6 ... which consumed the sentinel"

xfix y2; xseed
run "$REPO" wt y2
cat "$MLOG" >> "$XALL"; : > "$MLOG"
run "$REPO" wt y2
rc_is 0 "Y2 reopening with everything trusted succeeds"
hasnt "anyway" "Y2 it does not say it opens anyway"
hasnt "is not trusted" "Y2 it reports no refusal"
hasnt "mise trust carried" "Y2 nothing is carried"
hasnt "never prepared" "Y2 a reopen that carried nothing prints no never-prepared line"
grep -q '^trust ' "$MLOG" && _fail "Y2 mise trust is never called" || _pass "Y2 mise trust is never called"

xfix y3; xseed
run "$REPO" wt y3
print -r -- 'edited' >> "$X/mise.local.toml"
cat "$MLOG" >> "$XALL"; : > "$MLOG"
PATH="$(nomise_path)" run "$REPO" wt y3
rc_is 0 "Y3 reopening without mise succeeds"
hasnt "anyway" "Y3 it does not say it opens anyway"
hasnt "is not trusted" "Y3 it reports no refusal"
eq "$(<$MLOG)" "" "Y3 mise is never called"

xfix y4; xseed
run "$REPO" wt y4
: > "$DLOG"
MOCK_MISE_SHOW_RC=1 run "$REPO" wt y4
rc_is 0 "Y4 a failing status read does not stop the reopen"
has "wt: cannot read mise's trust status for ~/Code/Org/repo-y4 — trusting nothing." "Y4 it says so"
has "wt: opening ~/Code/Org/repo-y4 anyway — its shells load no project mise config until the files above are trusted." "Y4 and opens anyway"
dlogged "--worktree $REPO $X" "Y4 the workspace opens"

xfix y14; mise_seed "$REPO/mise.toml"
run "$REPO" wt y14
rc_is 1 "Y14 the first wt refuses the untrusted local config"
hook_not_ran "Y14 the setup hook does not run"
mise_seed "$REPO/mise.local.toml"
ypop "$REPO" y14
has "STATUS=0" "Y14 the reopen carries and succeeds"
has "wt: mise trust carried to ~/Code/Org/repo-y14/mise.local.toml (trusted in ~/Code/Org/repo)" "Y14 the carry is reported"
mlog_line "trust $X/mise.local.toml" "Y14 only the worktree file is trusted"
hasnt "anyway" "Y14 no opening-anyway line"
has "wt: if this worktree was never prepared, run: wt-prepare y14" "Y14 the never-prepared line"
has "Press Enter to close." "Y14 the popup is held for it"
hasline "REST=" "Y14 it waited for the Enter line"
hasnt "SENTINEL" "Y14 ... which consumed the sentinel"
hook_not_ran "Y14 the setup hook still has not run"

xfix y15; mise_seed "$REPO/mise.toml"
run "$REPO" wt y15
mise_seed "$REPO/mise.local.toml"; : > "$DLOG"
MOCK_MISE_RACE_CONTENT='raced\n' MOCK_MISE_UNTRUST_RC=1 run "$REPO" wt y15
rc_is 0 "Y15 a failed withdraw on a reopen does not stop it"
has "wt: could not withdraw mise trust from ~/Code/Org/repo-y15/mise.local.toml — it may still be trusted; check with: mise -C ~/Code/Org/repo-y15 trust --show" "Y15 the withdraw line is printed"
has "wt: opening ~/Code/Org/repo-y15 anyway" "Y15 and the opening-anyway line"
hasnt "never prepared" "Y15 a withdrawn file is not counted as carried"
dlogged "--worktree $REPO $X" "Y15 the workspace opens"
hook_not_ran "Y15 the setup hook does not run"

# Y16: a reopen that carries one file and refuses another prints both closing lines.
xfix y16; mise_seed "$REPO/mise.toml"
run "$REPO" wt y16
print -r -- 'edited' >> "$X/mise.toml"
mise_seed "$REPO/mise.local.toml"
run "$REPO" wt y16
rc_is 0 "Y16 a partial carry on a reopen succeeds"
has "wt: mise trust carried to ~/Code/Org/repo-y16/mise.local.toml" "Y16 one file is carried"
has "wt: ~/Code/Org/repo-y16/mise.toml is not trusted" "Y16 the other is refused"
has "wt: opening ~/Code/Org/repo-y16 anyway" "Y16 the opening-anyway line is printed"
has "wt: if this worktree was never prepared, run: wt-prepare y16" "Y16 so is the never-prepared line"
r1="$(oline "opening ~/Code/Org/repo-y16 anyway")"; r2="$(oline "if this worktree was never prepared")"
[[ -n "$r1" && -n "$r2" ]] && (( r1 < r2 )) && _pass "Y16 the opening-anyway line comes before the never-prepared line" || _fail "Y16 the opening-anyway line comes before the never-prepared line ($r1, $r2)"
hook_not_ran "Y16 the setup hook does not run"

# Y17: the never-prepared line quotes a branch with ! like every other recovery line.
xfix 'y17!b'; mise_seed "$REPO/mise.toml"
run "$REPO" wt 'y17!b'
mise_seed "$REPO/mise.local.toml"
run "$REPO" wt 'y17!b'
has "wt: if this worktree was never prepared, run: wt-prepare 'y17!b'" "Y17 the never-prepared line quotes the branch"
hasnt "wt-prepare y17!b" "Y17 ... and never prints it bare"

xfix y5
xbranch y5 'print -r -- "a=2" > "$REPO/mise.toml"; git -C "$REPO" add mise.toml'
xseed
ypop "$REPO" y5
has "STATUS=1" "Y5 a failing wt makes wt-prompt fail"
has "is not trusted: it matches no trusted copy in this repository's checkouts." "Y5 the refusal is shown"
has "Press Enter to close." "Y5 the popup asks for Enter"
hasline "REST=" "Y5 it waited for the Enter line"
hasnt "SENTINEL" "Y5 ... which consumed the sentinel"

xfix y7; xseed
ypop "$REPO" y7
has "STATUS=0" "Y7 a clean success returns 0"
hasnt "Press Enter to close." "Y7 it does not ask for Enter"
hasline "REST=SENTINEL" "Y7 ... and reads nothing more"

[[ -e "$STDIN_LOG" ]] && stdin_bad="$(<"$STDIN_LOG")" || stdin_bad=""
eq "$stdin_bad" "" "Y8 no mise call of the reopen carry or the popup reads the terminal"
cat "$MLOG" >> "$XALL"
mise_sweep "$XALL"
eq "$bad" "" "Y18 section Y's mise trust is never bare, never --all, and only ever aimed at a file of a destination checkout"
eq "$(<$XUNEXP)" "" "Y18 ... and mise rejected no call"; : > "$XUNEXP"
[[ "$(grep -c '^trust ' "$XALL")" -gt 0 ]] && _pass "Y18 section Y's trust calls were collected" || _fail "Y18 section Y's trust calls were collected"

print -r -- "Z. the shell snapshot — public functions reload the file when their _helpers are gone"
# --- Z. the shell snapshot ----------------------------------------------------
# Claude Code's Bash tool sources a snapshot of the interactive shell that keeps every function
# whose name does not start with a single "_". The public functions arrive; their helpers do not.
# runsnap sources the file under test, drops every single-underscore function, and makes
# $HOME/.config/zsh/functions (the only place a reload reads) a link to that same file, so a
# reload loads the file under test and never the deployed one. XDG_CONFIG_HOME points at an unused
# dir: the reload must not consult it. ZNOLINK=1 leaves $HOME without the file.
ZXDG="$STUBS/xdg-unused"
runsnap() {
  local dir="$1"; shift
  [[ -n "${ZNOLINK-}" ]] || { mkdir -p "$HOME/.config/zsh" && ln -sf "$FUNCS" "$HOME/.config/zsh/functions" }
  OUT="$(cd "$dir" && export XDG_CONFIG_HOME="$ZXDG" && source "$FUNCS" \
    && unfunction -m '_[^_]*' && "$@" 2>&1)"; RC=$?
}

# Catches wt dying on "command not found: _wt_create_or_prepare" in an agent's shell.
setup
runsnap "$REPO" wt --no-focus snap main
rc_is 0 "Z1 snapshot: wt --no-focus succeeds"
hasnt "command not found" "Z1 snapshot: no helper is reported missing"
[[ -d "$HOME/Code/Org/repo-snap" ]] && _pass "Z1 snapshot: the checkout is created at the sibling path"                                      || _fail "Z1 snapshot: the checkout is created at the sibling path"
grep -Fxq -- "--no-focus --worktree $REPO $HOME/Code/Org/repo-snap" "$DLOG"   && _pass "Z1 snapshot: layout.sh gets the flag before the mode"   || _fail "Z1 snapshot: layout.sh gets the flag before the mode ($(<$DLOG))"

# Catches wt-prepare dying on "command not found: _wt_primary".
setup
run "$REPO" wt zp
print -r -- "A" > "$REPO/a.env"; print -r -- "a.env" > "$REPO/.worktreeinclude"
runsnap "$REPO" wt-prepare zp
rc_is 0 "Z2 snapshot: wt-prepare succeeds"
hasnt "command not found" "Z2 snapshot: no helper is reported missing"
[[ -f "$HOME/Code/Org/repo-zp/a.env" ]] && _pass "Z2 snapshot: wt-prepare copies the missing file"                                          || _fail "Z2 snapshot: wt-prepare copies the missing file"

# Catches wt-rm dying on "command not found: _wt_q" instead of refusing or removing.
runsnap "$REPO" wt-rm nope
rc_is 1 "Z3 snapshot: wt-rm refuses an unknown worktree"
hasnt "command not found" "Z3 snapshot: no helper is reported missing"
has "does not exist." "Z3 snapshot: ... with its own refusal"
rm -f "$REPO/.worktreeinclude" "$HOME/Code/Org/repo-zp/a.env"
runsnap "$REPO" wt-rm zp
rc_is 0 "Z3 snapshot: wt-rm removes a clean worktree"
hasnt "command not found" "Z3 snapshot: ... with no helper reported missing"
[[ -d "$HOME/Code/Org/repo-zp" ]] && _fail "Z3 snapshot: the worktree directory is gone"                                    || _pass "Z3 snapshot: the worktree directory is gone"

# A file that cannot define the helper fails once, with the loader's message, and creates nothing.
# Catches a reload loop (the run would not end) and a half-run (a worktree or branch left behind).
setup
ZNOLINK=1 runsnap "$REPO" wt x
rc_is 1 "Z4 snapshot: wt with no reloadable file returns 1"
has "did not define _wt_create_or_prepare" "Z4 snapshot: the loader names the missing helper"
[[ -e "$HOME/Code/Org/repo-x" ]] && _fail "Z4 snapshot: no worktree is created"                                   || _pass "Z4 snapshot: no worktree is created"
run "$REPO" git branch --list x
eq "$OUT" "" "Z4 snapshot: no branch is created"
eq "$(<$DLOG)" "" "Z4 snapshot: layout.sh is never invoked"

# Catches the reload parsing the file under the caller's options: wt has no emulate -L zsh, so with
# sh_glob set the reload failed on "parse error near '('" and wt never ran.
setup
runsnap "$REPO" eval 'setopt sh_glob; wt --no-focus sh main'
rc_is 0 "Z5 snapshot: wt succeeds under the caller's sh_glob"
hasnt "parse error" "Z5 snapshot: the reload parses the file under zsh's own options"
[[ -d "$HOME/Code/Org/repo-sh" ]] && _pass "Z5 snapshot: the checkout is created under sh_glob" \
                                  || _fail "Z5 snapshot: the checkout is created under sh_glob"

print -r -- "AA. project homes — wt hands the line to the project's home machine"
# --- AA. the lookup and the hand-over -----------------------------------------------------
# The pinned $HOME/.local/bin/hc and herdr-app are fakes written into each scratch $HOME. The
# hc fake is a loopback: `exec` runs the argv after `--` on this computer, in the cwd rewritten
# to a second home ($MOCK_REMOTE_HOME, the "remote" one) with HOME pointing at it, so the remote
# wt is the real code on a real checkout there. Its own config names this machine as home.
HERE="$(/bin/hostname -s)"
AAWT="$(zsh -fc 'source "$1" && _code_script wt' _ "$FUNCS" 2>/dev/null)"

aa_write_fakes() {
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/hc" <<'STUB'
#!/bin/bash
{ for a in "$@"; do printf '%s\n' "$a"; done; echo; } >> "$CLOG"
if [ "${1:-}" = machine ] && [ "${2:-}" = ls ]; then
  listing='{"machines":[{"name":"otherbox","state":"connected"}]}'
  [ -n "${MOCK_HC_LS_ERR:-}" ] && printf '%s\n' "$MOCK_HC_LS_ERR" >&2
  printf '%s' "${MOCK_HC_MACHINES-$listing}"
  exit "${MOCK_HC_LS_RC:-0}"
fi
if [ "${1:-}" = exec ]; then
  shift; cwd=.; envs=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    case "$1" in
      --on|--timeout) shift 2 ;;
      --cwd) cwd="$2"; shift 2 ;;
      --env) envs+=("$2"); shift 2 ;;
      *) shift ;;
    esac
  done
  shift
  cwd="${cwd/#$HOME/$MOCK_REMOTE_HOME}"
  cd "$cwd" || exit 1
  env -u HERDR_PANE_ID -u HERDR_ENV HOME="$MOCK_REMOTE_HOME" ${envs[@]+"${envs[@]}"} "$@"
  rc=$?
  [ -n "${MOCK_HC_EXEC_AFTER_RC:-}" ] && { echo "timed out"; exit "$MOCK_HC_EXEC_AFTER_RC"; }
  exit "$rc"
fi
exit 2
STUB
  cat > "$HOME/.local/bin/herdr-app" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$ALOG"
if [ "${1:-}" = ls ]; then
  n="$(grep -cx ls "$ALOG")"
  if [ -n "${MOCK_APP_LS_FROM:-}" ] && [ "$n" -lt "$MOCK_APP_LS_FROM" ]; then
    if [ -n "${MOCK_APP_LS_EARLY:-}" ]; then printf '%s' "$MOCK_APP_LS_EARLY"; else printf '{"spaces":[]}'; fi
  elif [ -n "${MOCK_APP_LS:-}" ]; then printf '%s' "$MOCK_APP_LS"; else printf '{"spaces":[]}'; fi
fi
exit "${MOCK_APP_RC:-0}"
STUB
  chmod +x "$HOME/.local/bin/hc" "$HOME/.local/bin/herdr-app"
}
aa_remote() {   # the second home: its own Code/Org/repo, the functions, wt-app and open-space
  local rh="$MOCK_REMOTE_HOME"
  mkdir -p "$rh/Code/Org" "$rh/.config/zsh" "$rh/.config/herdr-app/bin" "$rh/.config/code"
  git init -q -b main "$rh/Code/Org/repo" && git -C "$rh/Code/Org/repo" commit -q --allow-empty -m init
  ln -sf "$FUNCS" "$rh/.config/zsh/functions"
  ln -sf "${FUNCS:h:h:h}/dot_config/herdr-app/bin/executable_wt-app" "$rh/.config/herdr-app/bin/wt-app"
  ln -sf "$STUBS/open-space" "$rh/.config/herdr-app/bin/open-space"
  print -r -- "{\"default_machine\":\"$HERE\",\"projects\":{}}" > "$rh/.config/code/config.json"
}
aa_setup() {
  setup
  export CLOG="$ROOTTMP/hc.log" ALOG="$ROOTTMP/herdr-app.log" MOCK_REMOTE_HOME="$ROOTTMP/rhome"
  unset MOCK_HC_MACHINES MOCK_HC_LS_RC MOCK_HC_LS_ERR MOCK_HC_EXEC_AFTER_RC MOCK_APP_LS MOCK_APP_LS_FROM MOCK_APP_LS_EARLY MOCK_APP_RC WT_DELEGATED
  : > "$CLOG"; : > "$ALOG"
  aa_write_fakes
  aa_remote
}
homes() { mkdir -p "$HOME/.config/code"; print -r -- "$1" > "$HOME/.config/code/config.json" }
home_entry() { homes "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo\":\"otherbox\"}}" }
aa_app() {   # <rel> [terminals-json] — a local space and an otherbox space, both at <rel>
  local rel="$1" terms="${2-}"
  [[ -n "$terms" ]] || terms='[{"terminal":"otherbox/t7","app":"claude-code"},{"terminal":"otherbox/t8","app":null}]'
  export MOCK_APP_LS="{\"spaces\":[{\"id\":\"sp9\",\"name\":\"local\",\"machine\":null,\"folder\":\"$HOME/Code/$rel\",\"active\":false,\"tabs\":[{\"id\":\"tl\",\"name\":\"agents\",\"terminals\":[{\"terminal\":\"t1\",\"app\":\"claude-code\"}]}]},{\"id\":\"otherbox/sp1\",\"name\":\"remote\",\"machine\":\"otherbox\",\"folder\":\"$HOME/Code/$rel\",\"active\":false,\"tabs\":[{\"id\":\"tr\",\"name\":\"agents\",\"terminals\":$terms}]}]}"
}
# the wait for a new space is counted in $SLOG, never served: _code_pause is redefined after the
# functions are sourced, so no case here depends on a sleep on PATH
_aa_with_pause() { _code_pause() { print -r -- 1 >> "$SLOG" }; "$@" }
arun() { HERDR_PANE_ID= HC_TERMINAL_ID=t9 run "$1" _aa_with_pause "${@:2}" }
aa_expect() {   # <cwd> <script> <arg>... — the two call records a hand-over leaves in $CLOG
  local cwd="$1" script="$2"; shift 2
  print -rl -- machine ls --json "" exec --on otherbox --cwd "$cwd" --timeout 600 --env WT_DELEGATED=1 -- /bin/zsh -ic "$script" "$@" ""
}
absent() { [[ -e "$1" ]] && _fail "$2" || _pass "$2" }
present() { [[ -e "$1" ]] && _pass "$2" || _fail "$2" }
clog_has() { [[ "$(<$CLOG)" == *"$1"* ]] && _pass "$2" || { OUT="$(<$CLOG)"; _fail "$2" } }
clog_hasnt() { [[ "$(<$CLOG)" == *"$1"* ]] && { OUT="$(<$CLOG)"; _fail "$2" } || _pass "$2" }
alog_has() { [[ "$(<$ALOG)" == *"$1"* ]] && _pass "$2" || { OUT="$(<$ALOG)"; _fail "$2" } }
alog_n() { grep -cx "$1" "$ALOG" | tr -d ' ' }   # how many herdr-app calls were exactly "$1"
alog_hasnt() { [[ "$(<$ALOG)" == *"$1"* ]] && { OUT="$(<$ALOG)"; _fail "$2" } || _pass "$2" }

[[ -n "$AAWT" ]] && _pass "AA0 the wt remote script exists" || _fail "AA0 the wt remote script exists"

# AA1 no file: wt is today's local wt
aa_setup
arun "$REPO" wt feature/a
rc_is 0 "AA1 no file: wt succeeds"
present "$HOME/Code/Org/repo-feature-a" "AA1 no file: the checkout is made here"
eq "$(<$OLOG)" "$HOME/Code/Org/repo-feature-a" "AA1 no file: open-space opens it here"
eq "$(<$CLOG)" "" "AA1 no file: hc is never called"

# AA2 this machine is home, by default and by entry
aa_setup
homes "{\"default_machine\":\"$HERE\",\"projects\":{}}"
arun "$REPO" wt feature/a
rc_is 0 "AA2 default here: wt succeeds"
present "$HOME/Code/Org/repo-feature-a" "AA2 default here: the checkout is made here"
eq "$(<$CLOG)" "" "AA2 default here: hc is never called"
homes "{\"default_machine\":\"otherbox\",\"projects\":{\"Org/repo\":\"$HERE\"}}"
arun "$REPO" wt feature/b
rc_is 0 "AA2 entry here beats a default elsewhere: wt succeeds"
present "$HOME/Code/Org/repo-feature-b" "AA2 entry here beats a default elsewhere: the checkout is made here"
eq "$(<$CLOG)" "" "AA2 entry here beats a default elsewhere: hc is never called"

# AA3 a repository outside ~/Code is outside every rule, even with a file that would hand it over
aa_setup
home_entry
OUTSIDE="$ROOTTMP/outside/repo"
git init -q -b main "$OUTSIDE" && git -C "$OUTSIDE" commit -q --allow-empty -m init
arun "$OUTSIDE" wt feature/a
rc_is 0 "AA3 outside ~/Code: wt succeeds"
present "$ROOTTMP/outside/repo-feature-a" "AA3 outside ~/Code: the checkout is made here"
eq "$(<$CLOG)" "" "AA3 outside ~/Code: hc is never called"
run "$ROOTTMP" _code_home "$ROOTTMP"
rc_is 0 "AA3 outside any repository: the lookup applies no rule"
eq "$OUT" "" "AA3 ... and prints nothing"

# AA4 the project lives elsewhere: handed over, exact argv, the line opens there
aa_setup
home_entry
aa_app Org/repo-feature-a
arun "$REPO" wt feature/a
rc_is 0 "AA4 entry elsewhere: wt succeeds"
absent "$HOME/Code/Org/repo-feature-a" "AA4 no checkout is made here"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA4 the checkout is made on the home machine"
eq "$(<$CLOG)" "$(aa_expect "$HOME/Code/Org/repo" "$AAWT" wt Org/repo feature/a)" "AA4 hc is asked machine ls, then handed the exact exec"
eq "$(<$OLOG)" "--no-focus $MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA4 the remote call carries --no-focus and no space opens here"
has "opened" "AA4 the output says it opened the line"
has "otherbox" "AA4 ... names the machine"
has "otherbox/t7" "AA4 ... and the Claude terminal"
hasnt "otherbox/t8" "AA4 ... and not a terminal that is no agent"
eq "$(alog_n ls)" "1" "AA4 a space that is already listed is read once"
eq "$(<$SLOG)" "" "AA4 ... without waiting"

aa_app Org/repo-feature-b '[{"terminal":"otherbox/t8","app":null}]'
arun "$REPO" wt feature/b
rc_is 0 "AA4b no agent terminal: wt succeeds"
has "no Claude terminal" "AA4b ... and says there is none"

# AA5 the default decides when the project has no entry
aa_setup
homes '{"default_machine":"otherbox","projects":{}}'
aa_app Org/repo-feature-a
arun "$REPO" wt feature/a
rc_is 0 "AA5 default elsewhere, no entry: wt succeeds"
absent "$HOME/Code/Org/repo-feature-a" "AA5 ... no checkout here"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA5 ... the checkout is on the home machine"

# AA6 arguments travel as arguments
aa_setup
home_entry
BAD='we ird;$(touch x)'
arun "$REPO" wt "$BAD" 'ma in'
rc_is 1 "AA6 a branch with a space and a start point with a space: the remote git refuses both"
[[ $'\n'"$(<$CLOG)"$'\n' == *$'\n'"$BAD"$'\n'"ma in"$'\n'* ]] \
  && _pass "AA6 both reach hc as single arguments, unchanged" || { OUT="$(<$CLOG)"; _fail "AA6 both reach hc as single arguments, unchanged" }
absent "$REPO/x" "AA6 nothing was run in the caller's repository"
absent "$MOCK_REMOTE_HOME/Code/Org/repo/x" "AA6 nothing was run in the remote repository"
absent "$PWD/x" "AA6 nothing was run in the working directory"
META='m;$(touch;x);q"u'\''o'
arun "$REPO" wt "$META"
rc_is 0 "AA6 a legal branch full of shell syntax: wt succeeds"
present "$MOCK_REMOTE_HOME/Code/Org/repo-$META" "AA6 ... the checkout is made, named after it"
eq "$(git -C "$MOCK_REMOTE_HOME/Code/Org/repo" branch --list --format='%(refname:short)' "$META")" "$META" "AA6 ... on the branch spelled exactly so"

# AA7 a broken file is an error for every project and creates nothing
aa_setup
typeset -a BROKEN
BROKEN=(
  'not json'
  '[]'
  '{"default_machine":"otherbox"}'
  '{"default_machine":"otherbox","projects":"Org/repo"}'
  '{"default_machine":"otherbox","projects":{"Org/repo":null}}'
  '{"default_machine":"otherbox","projects":{"Org/other":3}}'
  '{"default_machine":"Bad Name","projects":{}}'
  '{"default_machine":"otherbox","projects":{"Org/repo":"bad\nname"}}'
  '{"default_machine":7,"projects":{}}'
)
n=0
for b in $BROKEN; do
  n=$((n + 1))
  homes "$b"
  arun "$REPO" wt feature/a
  rc_is 1 "AA7.$n a broken file refuses"
  has "code-home:" "AA7.$n ... with a code-home line"
  absent "$HOME/Code/Org/repo-feature-a" "AA7.$n ... no checkout here"
  absent "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA7.$n ... none there"
  eq "$(<$CLOG)" "" "AA7.$n ... nothing sent"
done
OTHER="$HOME/Code/Org/other"
git init -q -b main "$OTHER" && git -C "$OTHER" commit -q --allow-empty -m init
homes '{"default_machine":"otherbox","projects":{"Org/repo":3}}'
arun "$OTHER" wt feature/a
rc_is 1 "AA7 a broken entry of one project also stops another project that has none"
has "code-home:" "AA7 ... with a code-home line"
absent "$HOME/Code/Org/other-feature-a" "AA7 ... and it is not opened on the default machine"
homes "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo/\":\"otherbox\"}}"
arun "$REPO" wt feature/a
rc_is 1 "AA7 a key no checkout can have (a trailing slash): the file is broken, never the default machine"
has "code-home:" "AA7 ... with a code-home line"
absent "$HOME/Code/Org/repo-feature-a" "AA7 ... and nothing is opened here"
homes "{\"default_machine\":\"$HERE\",\"projects\":{},\"Org/repo\":\"otherbox\"}"
arun "$REPO" wt feature/a
rc_is 1 "AA7 an entry beside projects instead of inside it: the file is broken, never the default machine"
has "code-home:" "AA7 ... with a code-home line"
absent "$HOME/Code/Org/repo-feature-a" "AA7 ... and nothing is opened here"
rm -f "$HOME/.config/code/config.json"; mkfifo "$HOME/.config/code/config.json"
arun "$REPO" wt feature/a
rc_is 1 "AA7 a named pipe where the file should be: refused at once, never read"
has "code-home:" "AA7 ... with a code-home line"
rm -f "$HOME/.config/code/config.json"

# AA8 a call that was itself handed over means the two machines disagree
aa_setup
home_entry
WT_DELEGATED=1 arun "$REPO" wt feature/a
rc_is 1 "AA8 WT_DELEGATED: refused"
has "otherbox" "AA8 ... names the home"
has "$HERE" "AA8 ... and this machine"
has "chezmoi apply" "AA8 ... and says to apply on both"
has "nothing was created." "AA8 ... and that nothing was created"
absent "$HOME/Code/Org/repo-feature-a" "AA8 ... and nothing was"
clog_hasnt "exec" "AA8 ... nor sent"

# AA9 the home machine must be connected
aa_setup
home_entry
nothing_made() {
  absent "$HOME/Code/Org/repo-feature-a" "$1 ... no checkout here"
  absent "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "$1 ... none there"
}
MOCK_HC_MACHINES='{"machines":[{"name":"thirdbox","state":"connected"}]}' arun "$REPO" wt feature/a
rc_is 1 "AA9a home absent from machine ls: refused"
has "otherbox" "AA9a ... names the home"
has "nothing was created." "AA9a ... says nothing was created"
has "does not list otherbox as connected" "AA9a ... that hc does not list it as connected"
hasnt "machine ls failed" "AA9a ... and not that hc failed"
nothing_made AA9a
clog_hasnt "exec" "AA9a ... nothing sent"
MOCK_HC_MACHINES='{"machines":[{"name":"otherbox","state":"disconnected"}]}' arun "$REPO" wt feature/a
rc_is 1 "AA9b home disconnected: refused"
has "otherbox" "AA9b ... names the home"
has "does not list otherbox as connected" "AA9b ... that hc does not list it as connected"
hasnt "machine ls failed" "AA9b ... and not that hc failed"
nothing_made AA9b
clog_hasnt "exec" "AA9b ... nothing sent"
MOCK_HC_LS_RC=1 MOCK_HC_LS_ERR='hc: cannot reach the local daemon' arun "$REPO" wt feature/a
rc_is 1 "AA9c machine ls exits 1 although it lists the home as connected: refused"
has "otherbox" "AA9c ... names the home"
has "hc machine ls failed" "AA9c ... as a failure of hc machine ls"
hasnt "does not list" "AA9c ... not as a machine that is not listed"
has "hc: cannot reach the local daemon" "AA9c ... with hc's own stderr"
[[ "${OUT##*$'\n'}" == *"nothing was created." ]] && _pass "AA9c ... and it still ends nothing was created." || _fail "AA9c ... and it still ends nothing was created."
nothing_made AA9c
clog_hasnt "exec" "AA9c ... nothing sent"
MOCK_HC_MACHINES='no json at all' arun "$REPO" wt feature/a
rc_is 1 "AA9d machine ls prints no JSON: refused"
has "hc machine ls failed" "AA9d ... as a failure of hc machine ls"
hasnt "does not list" "AA9d ... not as a machine that is not listed"
has "no json at all" "AA9d ... with what hc printed"
has "nothing was created." "AA9d ... and that nothing was created"
nothing_made AA9d
MOCK_HC_MACHINES='{"error":{"kind":"x"}}' arun "$REPO" wt feature/a
rc_is 1 "AA9d machine ls answers JSON that is no machine list: refused"
has "hc machine ls failed" "AA9d ... as a failure of hc machine ls"
has '"kind":"x"' "AA9d ... with what hc printed"
hasnt "does not list" "AA9d ... not as a machine that is not listed"
nothing_made AA9d
MOCK_HC_LS_RC=1 MOCK_HC_MACHINES='' MOCK_HC_LS_ERR='hc: not logged in' arun "$REPO" wt feature/a
rc_is 1 "AA9d machine ls fails and prints nothing else: refused"
has "hc: not logged in" "AA9d ... with hc's stderr"
has "hc machine ls failed" "AA9d ... as a failure of hc machine ls"
MOCK_HC_LS_RC=1 MOCK_HC_MACHINES='' MOCK_HC_LS_ERR='hc: not logged in' TMPDIR="$ROOTTMP/no-such-dir" arun "$REPO" wt feature/a
rc_is 1 "AA9d the same with no scratch folder to keep stderr in: refused"
has "hc: not logged in" "AA9d ... still with hc's own words"
rm -f "$HOME/.local/bin/hc"
arun "$REPO" wt feature/a
rc_is 1 "AA9e no hc at all: refused"
has "otherbox" "AA9e ... names the home"
has "nothing was created." "AA9e ... says nothing was created"
nothing_made AA9e

aa_setup
home_entry
MOCK_HC_LS_ERR='hc: update available' arun "$REPO" wt feature/a
rc_is 0 "AA9f a successful listing with a warning on stderr is still a listing"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA9f ... and the hand-over goes ahead"

# AA10 a line that only the old copy has: the hand-over happens, the old checkout is untouched
aa_setup
arun "$REPO" wt feature/a
OLD="$HOME/Code/Org/repo-feature-a"
before="$(sha "$OLD")"; : > "$OLD/precious"
home_entry
aa_app Org/repo-feature-a
arun "$REPO" wt feature/a
rc_is 0 "AA10 the old checkout does not stop the hand-over"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA10 the line is made on the home machine"
eq "$(sha "$OLD")" "$before" "AA10 the old checkout is where it was"
present "$OLD/precious" "AA10 ... with its files"
has "$OLD" "AA10 the notice names the old checkout"
has "$HERE" "AA10 ... this machine"
has "otherbox" "AA10 ... and the home"

# AA11 the remote working directory must be the primary checkout git sees
aa_setup
home_entry
rm -rf "$MOCK_REMOTE_HOME/Code/Org/repo"
git init -q -b main "$MOCK_REMOTE_HOME" && git -C "$MOCK_REMOTE_HOME" commit -q --allow-empty -m enclosing
mkdir -p "$MOCK_REMOTE_HOME/Code/Org/repo/.git"
arun "$REPO" wt feature/a
rc_is 1 "AA11 an empty .git folder inside an enclosing repository: refused"
has "wt:" "AA11 ... by a wt line"
hasnt "wt-prepare" "AA11 ... with no advice to prepare a checkout that was never made"
eq "$(git -C "$MOCK_REMOTE_HOME" branch --list 'feature/a')" "" "AA11 ... no branch in the enclosing repository"
eq "$(git -C "$MOCK_REMOTE_HOME" worktree list | wc -l | tr -d ' ')" "1" "AA11 ... no worktree either"
absent "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA11 ... no checkout"
rm -rf "$MOCK_REMOTE_HOME/.git" "$MOCK_REMOTE_HOME/Code/Org/repo"
git init -q -b main --separate-git-dir "$ROOTTMP/sep.git" "$MOCK_REMOTE_HOME/Code/Org/repo"
git -C "$MOCK_REMOTE_HOME/Code/Org/repo" commit -q --allow-empty -m init
[[ -f "$MOCK_REMOTE_HOME/Code/Org/repo/.git" ]] && _pass "AA11 control: the remote primary's .git is a file" || _fail "AA11 control: the remote primary's .git is a file"
eq "$(git -C "$MOCK_REMOTE_HOME/Code/Org/repo" worktree list --porcelain | sed -n 1p)" "worktree $ROOTTMP/sep.git" "AA11 control: git lists such a primary by its git directory, which wt cannot work from"
arun "$REPO" wt feature/a
rc_is 1 "AA11 a primary checkout made with --separate-git-dir: refused, as git does not resolve it to its own directory"
has "is not the primary checkout git resolves here" "AA11 ... with the remote script's own line"
hasnt "wt-prepare" "AA11 ... and no advice to prepare a checkout that was never made"
absent "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA11 ... no checkout"
absent "$ROOTTMP/sep.git-feature-a" "AA11 ... and none beside the git directory"

# AA12 focus belongs to the caller's screen
aa_setup
home_entry
aa_app Org/repo-feature-a
arun "$REPO" wt feature/a
rc_is 0 "AA12 wt succeeds"
alog_has 'do space.select {"id":"otherbox/sp1"}' "AA12 the remote space is selected on this screen"
alog_hasnt '"id":"sp9"' "AA12 ... and the local space at the same path is not"
eq "$(<$OLOG)" "--no-focus $MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA12 the remote call carries --no-focus"
: > "$ALOG"; : > "$OLOG"; : > "$CLOG"
aa_app Org/repo-feature-b
arun "$REPO" wt --no-focus feature/b
rc_is 0 "AA12 --no-focus: wt succeeds"
alog_hasnt "space.select" "AA12 --no-focus: nothing is selected here"
has "Claude terminal otherbox/t7" "AA12 --no-focus: the Claude terminal is still printed"
eq "$(<$OLOG)" "--no-focus $MOCK_REMOTE_HOME/Code/Org/repo-feature-b" "AA12 --no-focus: the remote call carries --no-focus too"
eq "$(<$CLOG)" "$(aa_expect "$HOME/Code/Org/repo" "$AAWT" wt Org/repo feature/b)" "AA12 --no-focus is not passed on: the script adds it"

# AA13 the remote wt failing is a failure of the hand-over, not a refusal
aa_setup
home_entry
arun "$REPO" wt feature/a no-such-start
rc_is 1 "AA13 the remote wt fails on a start point that does not exist there: wt returns 1"
has "no-such-start" "AA13 the remote message is shown"
has "otherbox" "AA13 ... and the home is named"
hasnt "nothing was created" "AA13 ... and it does not claim nothing was created"
has "hand-over to otherbox failed (hc exec exit 1)" "AA13 ... and says the hand-over failed with its status"
hasnt "wt-prepare" "AA13 ... and gives no recovery: the remote wt printed its own"

# AA13b a timeout may leave the checkout
aa_setup
home_entry
MOCK_HC_EXEC_AFTER_RC=124 arun "$REPO" wt feature/a
rc_is 1 "AA13b a timeout: wt returns 1"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA13b control: the checkout exists there"
has "timed out" "AA13b the hc output is shown"
has "otherbox" "AA13b ... the home is named"
has "wt-prepare feature/a" "AA13b ... with the command to run there"
hasnt "nothing was created" "AA13b ... and it does not claim nothing was created"
has "exit 124" "AA13b ... naming the status"
aa_setup
home_entry
MOCK_HC_EXEC_AFTER_RC=137 arun "$REPO" wt feature/a
rc_is 1 "AA13b a remote shell ended by a signal: wt returns 1"
has "wt-prepare feature/a" "AA13b ... with the command to run there too"
has "exit 137" "AA13b ... naming the status"

# AA13c any other status is a plain failure
aa_setup
home_entry
MOCK_HC_EXEC_AFTER_RC=3 arun "$REPO" wt feature/a
rc_is 1 "AA13c an exit status of 3: wt returns 1"
has "timed out" "AA13c the hc output is shown"
has "hand-over to otherbox failed (hc exec exit 3)" "AA13c ... and the status is named"
hasnt "wt-prepare" "AA13c ... with no recovery line"
hasnt "nothing was created" "AA13c ... and no claim that nothing was created"

# AA14 the popup holds what a hand-over printed
aa_setup
home_entry
aa_app Org/repo-feature-a
OUT="$(cd "$REPO" && source "$FUNCS" && print -r -- 'feature/a' | HERDR_PANE_ID= HC_TERMINAL_ID=t9 wt-prompt 2>&1)"; RC=$?
rc_is 0 "AA14 wt-prompt after a hand-over succeeds"
has "Press Enter to close." "AA14 ... and waits for Enter"
aa_setup
OUT="$(cd "$REPO" && source "$FUNCS" && print -r -- 'feature/a' | HERDR_PANE_ID= HC_TERMINAL_ID=t9 wt-prompt 2>&1)"; RC=$?
hasnt "Press Enter to close." "AA14 control: a clean local run does not wait"

# AA15 a symlinked ~/Code
aa_setup
mv "$HOME/Code" "$HOME/realcode" && ln -s realcode "$HOME/Code"
home_entry
aa_app Org/repo-feature-a
arun "$HOME/Code/Org/repo" wt feature/a
rc_is 0 "AA15 ~/Code behind a symlink: an entry elsewhere still hands over"
absent "$HOME/realcode/Org/repo-feature-a" "AA15 ... and nothing is made here"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA15 ... the line is on the home machine"

# AA16 the agent's shell snapshot lacks every _helper
aa_setup
home_entry
aa_app Org/repo-feature-a
HERDR_PANE_ID= HC_TERMINAL_ID=t9 runsnap "$REPO" wt feature/a
rc_is 0 "AA16 snapshot: wt hands over"
hasnt "command not found" "AA16 snapshot: no helper is reported missing"
clog_has "exec" "AA16 snapshot: hc was handed the command"
absent "$HOME/Code/Org/repo-feature-a" "AA16 snapshot: nothing is made here"
present "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA16 snapshot: the line is on the home machine"

# AA17 a machine name that cannot be read stops the lookup (the copy reads no name)
aa_setup
home_entry
NONAME="$ROOTTMP/functions-noname"
sed 's#/bin/hostname -s#/usr/bin/true#' "$FUNCS" > "$NONAME"
[[ "$(grep -c '/usr/bin/true' "$NONAME")" -ge 1 ]] && _pass "AA17 control: the copy reads no name" || _fail "AA17 control: the copy reads no name"
OUT="$(cd "$REPO" && source "$NONAME" && _code_home "$REPO" 2>&1)"; RC=$?
rc_is 3 "AA17 the lookup returns 3 for an empty machine name"
has "code-home:" "AA17 ... with a code-home line"
OUT="$(cd "$REPO" && source "$NONAME" && wt feature/a 2>&1)"; RC=$?
rc_is 1 "AA17 wt stops on it"
absent "$HOME/Code/Org/repo-feature-a" "AA17 ... creating nothing"
eq "$(<$CLOG)" "" "AA17 ... and sending nothing"

# AA18 the new space may reach this machine's app a moment after hc exec returns
aa_setup
home_entry
aa_app Org/repo-feature-a
MOCK_APP_LS_FROM=3 arun "$REPO" wt feature/a
rc_is 0 "AA18 a space listed from the third listing: wt succeeds"
has "otherbox/t7" "AA18 ... and prints its Claude terminal"
eq "$(alog_n ls)" "3" "AA18 ... after exactly three listings"
eq "$(<$SLOG)" $'1\n1' "AA18 ... with a one-second wait between them"
alog_has 'do space.select {"id":"otherbox/sp1"}' "AA18 ... and the space is selected"

aa_setup
home_entry
aa_app Org/repo-feature-a '[{"terminal":"otherbox/t8","app":null}]'
export MOCK_APP_LS_EARLY="$MOCK_APP_LS"
aa_app Org/repo-feature-a
MOCK_APP_LS_FROM=4 arun "$REPO" wt feature/a
rc_is 0 "AA18b a terminal that is no agent yet: wt succeeds"
has "otherbox/t7" "AA18b ... and waits until the Claude terminal is reported"
eq "$(alog_n ls)" "4" "AA18b ... after exactly four listings"
eq "$(<$SLOG)" $'1\n1\n1' "AA18b ... with a wait between them"

aa_setup
home_entry
aa_app Org/repo-feature-a '[{"terminal":"otherbox/t8","app":null}]'
arun "$REPO" wt feature/a
rc_is 0 "AA18c a space that never gets a Claude terminal: wt succeeds"
has "no Claude terminal in it" "AA18c ... and says so"
eq "$(alog_n ls)" "10" "AA18c ... after exactly ten listings"
eq "$(wc -l < "$SLOG" | tr -d ' ')" "9" "AA18c ... with nine waits between them"
alog_has 'do space.select {"id":"otherbox/sp1"}' "AA18c ... and the space is selected"

aa_setup
home_entry
arun "$REPO" wt feature/a
rc_is 0 "AA18d a space that never appears: wt succeeds"
has "its space is not in herdr-app ls" "AA18d ... and says it is not listed"
eq "$(alog_n ls)" "10" "AA18d ... after exactly ten listings"
eq "$(sort -u "$SLOG")" "1" "AA18d ... each wait one second"
alog_hasnt "space.select" "AA18d ... and nothing is selected"

# AA19 the lookup reads $HOME/.config/code/config.json and never follows XDG_CONFIG_HOME
aa_setup
AAXDG="$ROOTTMP/xdg"
mkdir -p "$AAXDG/code" "$HOME/.config"
print -r -- "{\"default_machine\":\"$HERE\",\"projects\":{\"Org/repo\":\"otherbox\"}}" > "$AAXDG/code/config.json"
absent "$HOME/.config/code/config.json" "AA19 control: no file under \$HOME/.config/code"
XDG_CONFIG_HOME="$AAXDG" arun "$REPO" wt feature/a
rc_is 0 "AA19 a file that only XDG_CONFIG_HOME offers: wt succeeds"
present "$HOME/Code/Org/repo-feature-a" "AA19 ... the checkout is made here"
eq "$(<$CLOG)" "" "AA19 ... and hc is never called"

# AA20 the space is found by its exact folder under ~/Code, never by the tail of a folder
aa_setup
home_entry
aa_arch='{"id":"otherbox/spA","name":"archive","machine":"otherbox","folder":"/Users/x/Archive/Org/repo-feature-a","active":false,"tabs":[{"id":"ta","name":"agents","terminals":[{"terminal":"otherbox/tA","app":"claude-code"}]}]}'
aa_app Org/repo-feature-a
export MOCK_APP_LS="$(/usr/bin/jq -c --argjson a "$aa_arch" '.spaces = [$a] + .spaces' <<<"$MOCK_APP_LS")"
arun "$REPO" wt feature/a
rc_is 0 "AA20 an archived space with the same tail is listed first: wt succeeds"
has "otherbox/t7" "AA20 ... the Claude terminal of the exact folder is printed"
hasnt "otherbox/tA" "AA20 ... and the archived space's is not"
alog_has 'do space.select {"id":"otherbox/sp1"}' "AA20 ... the exact space is selected"
alog_hasnt 'otherbox/spA' "AA20 ... and the archived one is not"
export MOCK_APP_LS="{\"spaces\":[$aa_arch]}"
: > "$ALOG"
arun "$REPO" wt feature/a
rc_is 0 "AA20 only the archived space is listed: wt succeeds"
has "its space is not in herdr-app ls" "AA20 ... and says its space is not listed"
hasnt "otherbox/tA" "AA20 ... printing no terminal"
alog_hasnt "space.select" "AA20 ... and selecting nothing"

# AA21 a dangling symlink where the file should be is a broken file, not "no rule"
aa_setup
mkdir -p "$HOME/.config/code"
ln -s "$HOME/.config/code/missing.json" "$HOME/.config/code/config.json"
arun "$REPO" wt feature/a
rc_is 1 "AA21 a dangling symlink for the file: wt refuses"
has "code-home:" "AA21 ... with a code-home line"
has "is a broken link" "AA21 ... saying the file is a broken link"
absent "$HOME/Code/Org/repo-feature-a" "AA21 ... no checkout here"
absent "$MOCK_REMOTE_HOME/Code/Org/repo-feature-a" "AA21 ... none there"
eq "$(<$CLOG)" "" "AA21 ... and hc is never called"
run "$REPO" _code_home "$REPO"
rc_is 2 "AA21 the lookup returns 2"
git init -q -b main "$ROOTTMP/outside/repo"; git -C "$ROOTTMP/outside/repo" commit -q --allow-empty -m init
run "$ROOTTMP/outside/repo" _code_home "$ROOTTMP/outside/repo"
rc_is 0 "AA21 a repository outside ~/Code is outside the rule, dangling link or not"
eq "$OUT" "" "AA21 ... and the lookup prints nothing for it"
rm -f "$HOME/.config/code/config.json"; home_entry; chmod 000 "$HOME/.config/code"
arun "$REPO" wt feature/a
rc_is 1 "AA21 the file's folder cannot be opened: refused, never opened here as if there were no file"
has "code-home:" "AA21 ... with a code-home line"
absent "$HOME/Code/Org/repo-feature-a" "AA21 ... and nothing is made here"
chmod 700 "$HOME/.config/code"

# AA22 the lookup finds git on a fixed PATH: a git the repository puts first never runs
aa_setup
home_entry
mkdir -p "$ROOTTMP/evil"
print -r -- '#!/bin/sh' > "$ROOTTMP/evil/git"; print -r -- "touch '$ROOTTMP/evil-ran'; exit 1" >> "$ROOTTMP/evil/git"
cp "$ROOTTMP/evil/git" "$ROOTTMP/evil/env"; chmod +x "$ROOTTMP/evil/git" "$ROOTTMP/evil/env"
OUT="$(cd "$REPO" && source "$FUNCS" && PATH="$ROOTTMP/evil:$PATH" && _code_home "$REPO" && print -r -- "$_CODE_KEY $_CODE_HOME" 2>&1)"; RC=$?
rc_is 0 "AA22 the lookup answers with a hostile git and env first on PATH"
eq "$OUT" "Org/repo otherbox" "AA22 ... with the right key and home"
absent "$ROOTTMP/evil-ran" "AA22 ... and neither hostile tool ran"
OUT="$(cd "$REPO" && source "$FUNCS" && _code_home "$REPO" && export MOCK_HC_MACHINES='{"machines":[]}' && PATH="$ROOTTMP/evil:$PATH" && _code_wt_handover 1 feature/a 2>&1)"; RC=$?
rc_is 1 "AA22 wt's hand-over with the home not listed: refused"
has "does not list otherbox" "AA22 ... after its own git call"
absent "$ROOTTMP/evil-ran" "AA22 ... which asked git on the fixed PATH too"

# AA23 on the home machine the project folder is a link to another project: refused, nothing made
aa_setup
home_entry
mv "$MOCK_REMOTE_HOME/Code/Org/repo" "$MOCK_REMOTE_HOME/Code/Org/other"
ln -s other "$MOCK_REMOTE_HOME/Code/Org/repo"
arun "$REPO" wt feature/a
rc_is 1 "AA23 the home machine's project folder links to another project: refused"
has "is not the primary checkout git resolves here" "AA23 ... with the remote script's own line"
has "Code/Org/other" "AA23 ... naming the project the link leads to"
absent "$MOCK_REMOTE_HOME/Code/Org/other-feature-a" "AA23 ... no checkout beside that project"
eq "$(git -C "$MOCK_REMOTE_HOME/Code/Org/other" branch --list feature/a)" "" "AA23 ... and no branch in it"
mkdir -p "$ROOTTMP/evil"
print -r -- "#!/bin/sh" > "$ROOTTMP/evil/git"; print -r -- "touch '$ROOTTMP/evil-ran'; exit 1" >> "$ROOTTMP/evil/git"
cp "$ROOTTMP/evil/git" "$ROOTTMP/evil/env"; chmod +x "$ROOTTMP/evil/git" "$ROOTTMP/evil/env"
OUT="$(cd "$MOCK_REMOTE_HOME/Code/Org/repo" && HOME="$MOCK_REMOTE_HOME" PATH="$ROOTTMP/evil:$PATH" /bin/zsh -ic "$AAWT" wt Org/repo feature/a 2>&1)"; RC=$?
rc_is 1 "AA23 the remote script with a hostile git and env first on PATH: still refused"
has "Code/Org/other" "AA23 ... by its own check, which asked git on the fixed PATH"
absent "$ROOTTMP/evil-ran" "AA23 ... and neither hostile tool ran"

export HOME="$REAL_HOME"
print -r -- ""
print -r -- "passed: $pass  failed: $fail"
(( fail == 0 ))
