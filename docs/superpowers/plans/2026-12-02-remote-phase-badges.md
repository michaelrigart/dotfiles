# Remote phase badges: plan

**Spec:** `docs/superpowers/specs/2026-12-02-remote-phase-badges-design.md` (one increment)

**Status:** In progress

Both tasks run in the line's checkout. Each is test-first: write the cases, see them fail, then
the code. Implementers run `./tests/run.sh herdr-app` (the exact name), never the full suite, and
read `tests/AGENTS.md` before touching the suite. `rows.js` is not touched. Fixtures use
`otherbox` and `Org/repo`, never a real machine's project.

## Task 1: the remote read script

**Depends on:** nothing

**Files:** `dot_config/herdr-app/patches/phases.js`, `tests/herdr-app.test.sh`

Add `export const FACTS` to `phases.js`, beside the other constants: the POSIX script of the
spec's "One read per machine". Its arguments are pairs, `<space folder> <git folder>`; `n` counts
pairs from 1. Starting point, measured against a real machine with single folders:

```sh
n=0
while [ $# -ge 2 ]; do
  n=$((n + 1)); made=$1; at=$2; shift 2
  if [ -n "$made" ] && "$HOME/.config/herdr-app/bin/folder-gone" "$made" 2>/dev/null; then printf '%s\tgone\n' "$n"; continue; fi
  cd "$at" 2>/dev/null || continue
  top=$(git rev-parse --path-format=absolute --show-toplevel 2>/dev/null) || continue
  dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || continue
  [ "$dir" = "$top/.git" ] && continue
  case $top in "$HOME/.herdr/worktrees/"*) printf '%s\tnot wt\n' "$n"; continue ;; esac
  branch=$(git symbolic-ref --short -q HEAD) || continue
  url=$(git remote get-url origin 2>/dev/null)
  case $url in *"$(printf '\t')"*|*"
"*) url= ;; esac
  pushed=$(git rev-parse --verify --quiet "origin/$branch")
  work=0
  if [ -n "$(git --no-optional-locks status --porcelain 2>/dev/null)" ]; then work=1
  else
    from=$(git symbolic-ref --short -q refs/remotes/origin/HEAD) || from=origin/main
    [ -n "$pushed" ] && from=origin/$branch
    [ "$(git rev-list --count "$from..HEAD" 2>/dev/null || echo 0)" -gt 0 ] && work=1
  fi
  printf '%s\twt\t%s\t%s\t%s\t%s\n' "$n" "$work" "${pushed:--}" "$branch" "$url"
done
echo end
```

In a JS template literal every backslash of the script is doubled; the test below runs what jsc
prints, so a wrong escape fails there. A `$(…)` strips a trailing newline, so the newline case of
the URL check must still hold for a URL with a newline inside it.

Suite cases, in the jsc block of `tests/herdr-app.test.sh` (skipped with the others when jsc is
missing; raise the `skipped` count to match): jsc prints the exported `FACTS` from the stubbed
copy; the suite runs it with `/bin/sh -c "$script" sh <pairs>` under a scratch `HOME` whose
`.config/herdr-app/bin/folder-gone` is a controlled stub (answers 0 for paths named `*gone*`, 2
for `*unknown*`, else 1), against a real scratch repository with a bare `origin`:

- a clean linked worktree whose branch is pushed: `wt⇥0⇥<sha>⇥<branch>⇥<url>`;
- a dirty one: `work` 1; one with an unpushed commit: `work` 1; one never pushed and with no
  commit beyond the default branch: `work` 0 and `-`;
- the main checkout, a folder that is no repository, a detached HEAD: no line;
- the space folder gone: `gone`, and no git read (the git folder exists and is a worktree);
- the terminal's folder gone while the space folder is there: no line, never `gone`;
- `folder-gone` answering 2, and no `folder-gone` at all: never `gone`;
- a checkout under `$HOME/.herdr/worktrees/`: `not wt`;
- an origin URL holding a newline followed by `2⇥gone`: the output has exactly one line per
  pair, none of them `gone`, and that pair's URL field is empty;
- the output always ends with `end`, and line numbers are the pair's position.

## Task 2: the per-machine look

**Depends on:** Task 1 (reads the lines `FACTS` prints)

**Files:** `dot_config/herdr-app/patches/phases.js`, `tests/herdr-app.test.sh`,
`tests/fixtures/herdr-app/rows-stubs.js`, `tests/fixtures/herdr-app/remote.test.js` (new),
`tests/subjects/herdr-app.tsv`

Code, all in `phases.js`:

- `REMOTE = 30000`. New state in the constructor: `this.far = {}` (machine name ->
  `{ at, busy, ok, facts, applied, seen }`) and `this.applied = {}` for the local look (forge key
  -> the `at` of the answer its rows were made from). A `Phases` made with `Object.create` in the
  existing fixtures has neither: read both with `??` defaults so those fixtures pass unchanged.
- The last lines of `row()` become one function, `settle(id, mr, work)`: an open MR gives draft
  or review with its ref and mark; else `work` gives active; else a merged MR gives merged with
  its ref; else active. `row()` calls it, still reading status and the ahead count only when no
  MR is open. The remote look calls it with the line's `work`.
- `tick()` keeps its local look and gains, after it and behind the same hidden-window test, one
  step per other machine that has spaces (`spaces().filter((s) => s.machine)`, grouped by
  machine; each space's pair is `s.folder` and its first terminal's `cwd`, else `s.folder`; a
  space with neither is left out):
  - a read is due when the machine was never read, `now - at >= REMOTE`, its list of pairs
    changed, or the refresh key was pressed (`forced` reaches every machine, and resets the
    forge answers as today);
  - a redraw without a read is due when the machine's latest read answered (`ok`) and a forge
    key in `applied` is overdue by `ttl()` or has an `at` other than the one recorded;
  - nothing starts while that machine's own `busy` is set. The local `busy` and a machine's
    never block each other.
- A read: `exec("/bin/sh", ["-c", FACTS, "sh", ...pairs], { on: machine, timeout: CALL })`. It
  answered when it resolved with code 0 and its last line is `end`; anything else (a rejection
  included) sets `ok = false`, `at = now` and changes nothing else. An answer becomes `facts`:
  per space id, `gone`, `not wt`, or `{ work, pushed, branch, url }`; a line with an unknown
  number or shape is ignored. A `pushed` that differs from the one this space had in the
  previous answer (both present) sets that repository's forge `at = 0` and
  `hot = now + AFTER_PUSH`, as `watch()` does.
- A redraw, after a read or alone: for each fact, `gone` and `not wt` rows as local ones (the
  "made outside wt" notification once per space, through `this.warned`); a `wt` fact asks
  `this.mrs(where, home())` and calls `settle`. The machine's rows in `this.by` are replaced by
  the result: `this.by` keeps every other id. `applied` becomes the forge `at` per key used.
  Then `cx.notify()`.
- The local look: `this.by` becomes its own rows plus the rows of ids that belong to a listed
  remote space, untouched. Its forge-due test counts only keys in `this.applied` (overdue, or an
  `at` other than recorded), and after a look `this.applied` is rebuilt from `used.keys`. Its
  pruning keeps a forge key that `used.keys` or any machine's `applied` names. `mrs()` takes the
  working directory it is given, as today.
- The header comment's "When it looks" gains the remote lines.

Fixtures: `rows-stubs.js` gets `setSpaces` and `setPanes` (defaults stay `[]`). The suite's loop
runs `remote` beside `rows hidden usage`, checks the new file exists, and copies it; the subject
map gets its row in the same commit.

`remote.test.js` follows `usage.test.js`: `exec` is answered per machine (`options.on`), a call
may answer, fail, reject or hang, every call is recorded; `glab` answers a canned GraphQL body;
local git calls answer for one local linked worktree where a case needs a local space. The test
owns the clock (`Date.now` replaced by a counter it advances) and a fake `cx` whose `spawn` runs
the function and keeps its promise. Cases, each named for the spec's done-when item it serves:

1. An open MR gives `review !7` with the pipeline mark, a draft gives `draft !8`; a merged MR
   with `work` 0 gives `merged !6`; merged with `work` 1, and no MR, give no badge.
2. One `exec` per machine per read with `on` set, whatever the number of spaces; its arguments
   carry each space's folder and its terminal's folder in their places (a space made at
   `/checkout` whose terminal sits in `/other`); no `glab` or `gh` call carries `on`.
3. A machine whose call rejects, exits non-zero, or answers without `end` keeps every badge it
   had, a `gone` one included, and gains no `gone`.
4. While a machine's call hangs, a local look starts and finishes, and `by` still holds the
   machine's rows.
5. `gone` appears only from a `gone` line.
6. With a pipeline running: at 15 s the forge is asked again, the machine is not read, and the
   mark follows the new answer; at 30 s the machine is read.
7. A machine that stopped answering: a forge answer falling due changes none of its badges, and
   across several ticks no local look starts for a repository only that machine uses.
8. A local and a remote space on one repository with a running pipeline: whichever look asks the
   forge first, both badges show the new mark within one tick of the answer, in both orders; a
   frozen machine's does not.
9. A changed `pushed` makes the next look ask the forge again although its answer was fresh;
   with no pipeline in that answer the forge is asked again 15 s later without a machine read,
   and from two minutes after the push only every 60 s.
10. A `wt` line with an empty origin gives no badge.
11. With the window hidden no machine is read.

## After the tasks

The controller runs `./tests/run.sh --changed`, renders the change with
`command chezmoi --source <checkout> cat ~/.config/herdr-app/patches/phases.js`, runs
`change-facts`, then the final review and Codex's pre-merge review. The final commit sets the
spec's and this plan's status.
