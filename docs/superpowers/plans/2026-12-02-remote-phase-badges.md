# Remote phase badges: plan

**Spec:** `docs/superpowers/specs/2026-12-02-remote-phase-badges-design.md` (one increment)

**Status:** Completed: executed on branch `feat/remote-phase-badges` on 2026-12-02. Do not run it
again. Codex approved it in its third round (7, 2 and 0 findings, `xr-1796209419-c2083c09`).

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
  raw=$(git remote get-url origin 2>/dev/null; echo .)
  url=; [ "$(printf '%s\n' "$raw" | wc -l)" -eq 2 ] && url=$(printf '%s\n' "$raw" | sed -n 1p)
  case $url in *"$(printf '\t')"*) url= ;; esac
  pushed=$(git rev-parse --verify --quiet "origin/$branch")
  work=0
  if [ -n "$(git --no-optional-locks status --porcelain 2>/dev/null)" ]; then work=1
  else
    from=$(git symbolic-ref --short -q refs/remotes/origin/HEAD) || from=origin/main
    [ -n "$pushed" ] && from=origin/$branch
    [ "$(git rev-list --count "$from..HEAD" 2>/dev/null || echo 0)" -gt 0 ] && work=1
  fi
  [ -n "$pushed" ] || pushed=-
  printf '%s\twt\t%s\t%s\t%s\t%s\n' "$n" "$work" "$pushed" "$branch" "$url"
done
echo end
```

In a JS template literal every backslash of the script is doubled and a `${` would be read as
JavaScript, so the script uses none; the test below runs what jsc prints, so a wrong escape fails
there. A `$(…)` strips trailing newlines, which is why the URL is read once with a closing `.` line:
the value that is checked (exactly one line before the `.`, no tab) is the value printed.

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
- an origin URL holding a newline followed by `2⇥gone`, one that ends in an extra newline, and
  a one-line URL holding a tab: the output has exactly one line per pair, none of them `gone`,
  and that pair's line has six fields with the URL field empty;
- the output always ends with `end`, and line numbers are the pair's position.

## Task 2: the per-machine look

**Depends on:** Task 1 (reads the lines `FACTS` prints)

**Files:** `dot_config/herdr-app/patches/phases.js`, `tests/herdr-app.test.sh`,
`tests/fixtures/herdr-app/rows-stubs.js`, `tests/fixtures/herdr-app/remote.test.js` (new),
`tests/subjects/herdr-app.tsv`

Code, all in `phases.js`:

- `REMOTE = 30000`. New state in the constructor: `this.far = {}` (machine name ->
  `{ at, busy, ok, facts, applied, seen, forced }`) and `this.applied = {}` for the local look (forge key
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
  - a read is due when the machine was never read, `now - at >= REMOTE`, its list of spaces
    changed (`seen`: the space ids with their pairs, so a space reopened at the same folder
    under a new id counts), or the refresh key was pressed. The key sets every listed
    machine's own `forced`, which stays set until that machine starts a read, so a refresh
    pressed while a read is in flight starts one more read when it ends; it resets the forge
    answers as today;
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
  the result: `this.by` keeps every other id. `applied` becomes, per forge key, the `at` of
  the answer each row actually consumed (read when `mrs()` hands it over, the oldest when rows
  of one look consumed different answers), never the cache's `at` when the look ends. Then
  `cx.notify()`.
- The local look: `this.by` becomes its own rows plus the rows of ids that belong to a listed
  remote space, untouched. Its forge-due test counts only keys in `this.applied` (overdue, or an
  `at` other than recorded), and a look rebuilds `this.applied` the same way a machine's does:
  the `at` each row consumed, the oldest per key. Its pruning keeps a forge key that `used.keys` or any machine's `applied` names. `mrs()` takes the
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
   `/checkout` whose terminal sits in `/other`). With one remote space on a GitLab origin and
   one on a GitHub origin, the `glab` call and both `gh pr list` calls were made, none carries
   `on`, and each has the home folder as `cwd`; the GitHub space shows `review #9`.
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
12. A local look with two rows on one repository, the second row's git still pending when a
    machine's look refreshes that repository: after the local look ends, the next tick redraws
    the local rows from the newer answer (the first row does not keep the old mark).
13. A remote space closed and reopened at the same folder under a new id is read at the next
    tick, not 30 s later, and the old id's fact gives the new one no badge.
14. The refresh key pressed while a machine's read is in flight: when that read ends, the next
    tick starts exactly one more read of that machine.

## After the tasks

The controller runs `./tests/run.sh --changed`, renders the change with
`command chezmoi --source <checkout> cat ~/.config/herdr-app/patches/phases.js`, runs
`change-facts`, then the final review and Codex's pre-merge review. The final commit sets the
spec's and this plan's status.

Done when 1 and 2 are looks at the deployed app, so they stay open at the PR: its after-merge
steps are the spec's Rollout (`chezmoi apply`, then `respaces` with the window open, on each
machine where the app runs), followed by the two looks, listed as pending until Michael has seen
them.
