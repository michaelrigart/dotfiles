# Phase badges for spaces on another machine

**Status:** Implemented — the pull request from branch `feat/remote-phase-badges`; done when 1
and 2 are looks at the deployed app, after the merge

**Sign-off:** Michael, 2026-12-02, in the line's own pane: "yes", to the spec as presented after
Codex's spec review `xr-1796207787-85fd4903` approved it, and to the space proposed there for done
when 1.

**Size:** about 95 lines of non-test code, all in `dot_config/herdr-app/patches/phases.js` (the
remote read script about 25, the per-machine look and its kept facts about 55, the shared phase
rule and the header comment about 15). It rests on the file as read for this spec (300 lines) and on the probe below,
which ran the script as drafted. One increment. By line count this is a small change; it has a
spec because running programs on another machine is new for this file.

**Provisioning:** `herdr-app`

## Mandate

- **Goal.** Spaces in Herdr.app that live on another machine get the same phase badge as local
  ones: draft, review or merged with the MR or PR number and the pipeline mark. It works
  whichever machine the app runs on: "remote" means "not the computer the app runs on".
- **Done when.**
  1. A linked-worktree space on the other machine with an open MR shows `review` or `draft`
     `!<iid>` plus the pipeline mark, matching GitLab. One look, at a space Michael names at
     sign-off (this repository is public, so the record names no project).
  2. One whose MR merged, with no local work, shows `merged !<iid>`; one with no MR shows nothing.
     One look.
  3. While the other machine does not answer, its spaces keep their last badge and never read
     `gone`, and a look at the local spaces still starts and finishes. In
     `tests/herdr-app.test.sh`.
  4. `gone` shows for a remote space only when that machine itself answers that the folder does
     not exist. In the suite.
  5. Local spaces behave as today: the existing `herdr-app` cases pass unchanged.
  6. `./tests/run.sh --changed` passes.
- **May touch.** This repository only: `dot_config/herdr-app/patches/phases.js`,
  `tests/herdr-app.test.sh` with `tests/fixtures/herdr-app/` and `tests/subjects/herdr-app.tsv`,
  `docs/superpowers/`, and `AGENTS.md` or `README.md` if a rule changes. Not `rows.js`, not the
  TUI's `phase.sh`, nothing on hercules beyond read-only probes with `hc exec` (git reads, a
  scratch repository).
- **Increments.** One.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. The remote read turns out slow or flaky on a large repository: I keep one call per machine
     and its 20 s limit; a read that times out is treated as "did not answer" (badges kept).
  2. A review asks for a stale marker, a dimmed badge or a change in `rows.js`: declined, you
     ruled it out.
  3. A review asks to move the local spaces onto the same script: declined in this change (done
     when 5); recorded as a possible follow-up.
  4. jsc cannot run the asynchronous cases as the usage test does: I fall back to a fake `cx`
     whose `spawn` hands back the promise, still under jsc, in the same suite.
  5. The app answers something this spec did not measure (for example `panes()` has no folder
     for a remote terminal): the space's own `folder` is used, and a space without one gets no
     badge.

## Why

`phases.js` looks only at spaces on this computer: `places()` filters `!s.machine`, and git, the
`.git` watch, `bin/folder-gone`, `glab` and `gh` all run here. Since 2026-11-29 Michael works some
projects on hercules from fenrir's app, so those rows carry no badge and he cannot see which of
them are in review or merged.

## Not in scope

- The TUI badges (`phase.sh`). Azure DevOps.
- A stale marker or a dimmed badge for a machine that does not answer.
- The default-branch hiding in a remote row's tail (`rows.js` already ignores this computer's
  default for another machine's repository).
- Moving the local spaces onto the batched script.

## Measured on 2026-12-02, from fenrir

- `herdr-app ls` lists the other machine's spaces with `machine: "<name>"`, an id
  `<name>/<id>` and their `folder` on that machine; one has an empty folder.
- The app's `exec(cmd, args, { on, timeout })` runs a program on a space's machine and rejects
  when it cannot start or the machine is unreachable (`herdr.d.ts`); the usage mod uses it.
- The script below, run as `hc exec --on hercules -- /bin/sh -c <script> sh <six folders>`,
  answered in 1.2 s: the main checkout printed nothing, four linked worktrees printed their line,
  a folder that does not exist printed `gone` (through hercules' own deployed `folder-gone`), and
  the output closed with `end`. `hc exec` gives the program `PATH=/usr/bin:/bin:/usr/sbin:/sbin`,
  so it uses `/usr/bin/git`.
- `glab api graphql --hostname gitlab.com … -f p=<group>/<project>`, run from a folder that is
  not that repository, lists the open MR of one of those worktrees' branches: the forge lookup
  needs no checkout.

## Design

### What stays

The local look is untouched: `places()` keeps its filter, `row()` keeps its git calls, the watch
and `folder-gone` call. One thing moves: the last lines of `row()`, which turn "the MR, and
whether there is local work" into a phase, become a small function that the remote look calls too,
so the rule (an open MR first, then local work, then a merged MR) lives in one place.

### One read per machine

For every other machine with spaces, one call:
`exec("/bin/sh", ["-c", FACTS, "sh", ...pairs], { on: machine, timeout: CALL })`. `FACTS` is a
POSIX script held, and exported, in `phases.js`. Each space is a pair of arguments, as for a
local space: the folder it was made at (`s.folder`, what `gone` is about) and where its git state
is read (its first terminal's live folder when the app knows one, else `s.folder`). A space with
neither is skipped. For each pair, in order, the script prints at most one line:

| Line | Meaning |
|---|---|
| `<n>⇥gone` | that machine's `~/.config/herdr-app/bin/folder-gone` exited 0 for the folder the space was made at; nothing else is read for it |
| `<n>⇥not wt` | the checkout is under that machine's `~/.herdr/worktrees/` |
| `<n>⇥wt⇥<work>⇥<pushed>⇥<branch>⇥<origin url>⇥<top>` | a linked worktree on a branch: `work` is 1 with uncommitted changes or commits not on `origin/<branch>` (not on the default branch when it was never pushed), `pushed` is `origin/<branch>`'s commit or `-`, `top` is the worktree's top-level folder (added by decision 4) |
| nothing | not a repository, a main checkout, a detached HEAD, or a folder that cannot be told |

It ends with `end`. The git reads are the ones `row()` makes, `--no-optional-locks` included.
The origin URL is printed without the user part of a `scheme://user@host` URL, so a token kept in
one never leaves its machine. No field can hold a tab or a newline: a branch name cannot, an
origin URL that holds one is printed empty (no forge, so no MR), and a top-level folder that holds one is printed empty (its
space's pushes are then not told; a newline at the path's very end is dropped by the shell
instead, see decision 4), so no line can pose as another space's. A moved ref in "When"
is told by the `top` field: decision 4 under "Decisions made without you".

The answer counts only when the call exits 0 and the last line is `end`. Otherwise the machine
"did not answer": nothing about its spaces changes, and it is asked again when next due. `gone`
therefore comes only from that machine's own answer; a machine without `folder-gone` (exit 127)
never says it.

For each `wt` line the app works out the forge from the origin URL and asks `mrs()` exactly as a
local row does. `glab` and `gh` run on this computer, with the home folder as working directory.

### When

- Each machine is read every 30 s (`REMOTE`), at once when its list of spaces changes, and on the
  refresh key.
- When a space's `pushed` commit differs from the one read before, its repository's forge answer
  is dropped and the repository is hot for two minutes, as the local watch does for a moved
  remote ref.
- Forge freshness is the existing rule, shared with local rows: 60 s idle, 15 s while a pipeline
  runs or a repository is hot. The machine's last answer is kept, so when a forge answer its
  spaces use falls due between two reads, the forge is asked again and the badges are worked out
  from the kept answer: the machine itself is still read only every 30 s.
- Forge answers are shared, so whoever asks first (the local look or a machine's) makes the
  answer fresh for the others. Each of them therefore remembers which answer its badges were
  worked out from, and works them out again when a repository it uses has an answer that is
  overdue or newer than that one. The local look gains this second half too; it changes when a
  local badge is redrawn only where a machine's look refreshed a repository both use.
- A machine whose latest read did not answer is frozen: its badges are not worked out again from
  the kept answer either, until it answers.
- Nothing while the window is hidden, as today.

### Kept apart from the local look

Each machine has its own state (`{ at, busy, ok, facts, applied }`, `applied` being the forge
answers its badges were worked out from, by repository) and its own in-flight flag, so a
machine that hangs until the 20 s timeout holds back neither the local look nor another machine.
Consequences in the existing code:

- The local look rebuilds `this.by` from its own rows and carries the remote rows over as they
  are. A machine's rows are replaced only by that machine's answer.
- The local look's "is a forge answer due" test counts only the repositories local spaces use:
  a remote-only repository whose machine is away must not make the local look run every tick.
  Its pruning of forge answers nobody uses keeps the union: what local spaces use and what each
  machine's last answer named.
- The "Worktree made outside wt" notification is sent once per space, as for local ones.

### Tests

A new fixture `tests/fixtures/herdr-app/remote.test.js`, run under jsc by the suite's existing
loop, with `rows-stubs.js` gaining settable `spaces()` and `panes()`. `exec` is stubbed per machine: the remote
script's answer is a canned text, `glab` answers a canned MR list. Cases:

- an open MR gives `review !7` with its pipeline mark, a draft gives `draft`; merged with
  `work` 0 gives `merged !6`, merged with `work` 1 and no MR give none (done when 1 and 2);
- the calls: one `exec` per machine per read, with `on` set, however many spaces, carrying
  each space's own folder and its terminal's folder in their places (a space made at one
  folder whose terminal sits in another); `glab` and `gh` never carry `on`;
- a local and a remote space on one repository with a running pipeline: whichever look asks the
  forge first, both badges show the new mark within one tick of the answer, in both orders, and
  a frozen machine's does not;
- an answer whose origin field is empty gives no badge, and a line numbered for another space
  inside one space's fields cannot be produced by the script (the real-script case below, with
  an origin URL holding a newline and `2⇥gone`);
- on a clock the test moves, with a pipeline running: at 15 s the forge is asked again, the
  machine is not, and the mark shown follows the new forge answer; at 30 s the machine is read;
- a machine that stopped answering: a forge answer falling due changes none of its badges, and
  across several ticks no local look starts for a repository only that machine uses;
- a machine whose call rejects, exits non-zero, or answers without `end` keeps every badge it
  had, a `gone` one included, and never gains a `gone` (done when 3);
- while a machine's call hangs, a local look starts and finishes, and its result keeps the
  remote rows (done when 3);
- `gone` appears only from a `gone` line (done when 4);
- a changed `pushed` commit makes the next look ask the forge again, although its answer was
  fresh; with that answer showing no pipeline, the forge is asked again 15 s later without the
  machine being read, and from two minutes after the push only every 60 s;
- with the window hidden no machine is read.

The script itself runs for real in the suite: jsc prints the exported `FACTS`, and the suite
runs it with `/bin/sh` and a scratch `HOME` against real temporary checkouts (a clean linked
worktree, a dirty one, one with an unpushed commit, a main checkout, a terminal folder that is
gone while the space's folder is there, a space folder that is gone) and a controlled
`folder-gone` that answers gone, there, or cannot tell.

Each passes the revert check against the change it covers. `tests/subjects/herdr-app.tsv` gets
the fixture's row in the same commit.

## Rollout

After the merge, on each machine where the app runs (fenrir, and hercules when it is used at its
own screen): `chezmoi apply`, then `~/.config/herdr-app/bin/respaces` with the app's window open.
Then done when 1 and 2 are one look each. A machine that only hosts spaces needs nothing new: it
already has `folder-gone` from its own apply.

## Decisions made without you

1. **The size is 228 lines, not about 95, and it stays one increment.**
   - *What came up.* `change-facts` counts 228 lines of non-test code (+186 −42), more than half
     again over the estimate. The estimate missed three things: comment lines (about 40), the
     lines `row()` loses and regains when its phase rule and its "made outside wt" warning become
     functions the remote rows share (about 45), and the bookkeeping of which forge answer each
     look's rows came from, which the spec review added after the estimate was made.
   - *Options.* Split it into two increments (the script and its tests; then the look), or keep
     one.
   - *Taken.* One increment. The script alone does nothing in the app, each half would be about a
     hundred lines, and a second line costs a second review round and a second merge for no
     smaller risk: the whole is still well under the few hundred lines an increment aims for.
   - *To reverse.* Merge commits `4c483a4` and `28b231e` (the script, unreferenced) first as their
     own pull request, then the rest.
   - *After the reviews.* The final review and the pre-merge rounds added fixes; the branch
     ends at 275 lines (+228 −47). The decision stands for the same reasons.
2. **`mrs()` stores a forge answer as part of the lookup itself.**
   - *What came up.* The plan said `mrs()` stays as it is. With two looks sharing the cache, every
     caller waiting on one lookup stored the answer again under a slightly later time, so a look
     that had recorded an earlier time saw the answer as "replaced" and redrew once more for
     nothing after every lookup; and a caller arriving between the lookup's end and the store
     asked the forge a second time.
   - *Options.* Keep the store in each caller and compare answers by content, or store once in the
     lookup.
   - *Taken.* Store once in the lookup: one lookup, one stored answer, one time. For local spaces
     alone the answers and their timing are the same.
   - *To reverse.* Move the store back into each caller as in `28b231e`, keeping the record of
     which answer each look consumed (on a cache hit and after a lookup alike), and give the
     "replaced" test another identity for an answer than its time.
   - *After the reviews.* A pre-merge round found that a time is no identity (two answers can be
     stored in one millisecond), so each stored answer now carries a serial number and
     "replaced" compares those. The store stays in the lookup.
3. **The local watch now remembers a moved remote ref in two cases where it forgot it.**
   - *What came up.* Pre-merge findings on the remote read: a moved ref seen while no forge answer
     was cached was lost, and a forge lookup already in flight when the move was seen stored its
     older answer as fresh. The same two gaps are in the local watch on main, which keeps "moved"
     inside the cached answer.
   - *Options.* Fix them for remote spaces only, with a second mechanism beside the watch's; or
     keep one record of a moved ref per repository that the watch and the remote read share.
   - *Taken.* One shared record. So for local spaces, in those two cases only, the forge is asked
     more than on main: one extra lookup after a push seen during a lookup, and the 15 s pace for
     two minutes after a push seen before any answer was cached (measured against main's file
     under the same stubs: 13 lookups against 12, and 11 against 6 over 200 s). Every other local
     sequence measured was identical call for call. This goes past "the watch stays untouched" in
     this spec's Design; done when 5 holds as written (the existing cases pass unchanged).
   - *To reverse.* Give the local watch back its own deadline as on main: `watch()` sets the
     cached answer's `at` to 0 and a `hot` deadline on it, the store in `lookup()` carries `hot`
     over to the new answer, and `ttl()` reads that `hot` beside `moved`; `moves()` is then
     called from the remote read alone.
   - *After the final review.* One more local difference exists, with no machine involved, and
     it comes from the Design's "remembers which answer its badges were worked out from", not
     from the shared record: when the rows of one local look end up on different answers for
     one repository (two worktrees of it either side of the 15 s expiry, or one row's lookup
     failing and a later row's succeeding), the next tick runs one more local look. Measured
     against main's file under the same stubs: 3 looks against 2, the same 2 forge lookups, and
     the row left behind shows the newer mark about 2 s later instead of up to 15 s later. So
     "identical call for call" above holds for forge lookups, not for git reads in that case.
4. **The remote answer's `wt` line carries the worktree's top-level folder, and a push is told by it.**
   - *What came up.* A push is seen when a space's `origin/<branch>` commit differs between two
     answers. Three pre-merge rounds in a row each found the test for "the same checkout" wrong:
     the branch alone, then the branch and the repository, then those and the terminal's folder
     (a push followed by `cd src` was then missed). That is a loop that does not converge on
     this point, so I took the structural option once.
   - *Options.* Keep inferring the checkout from what the app knows; restart the line from the
     spec; or let git name the checkout.
   - *Taken.* Git names it. The `wt` line in "One read per machine" gains a last field, the
     worktree's top-level folder, printed empty when it holds a tab or a newline (a newline at
     its very end is dropped by the shell instead, so two worktrees whose paths differ only by
     that would read as one; accepted):
     `<n>⇥wt⇥<work>⇥<pushed>⇥<branch>⇥<origin url>⇥<top>`. A push is counted only when the
     top-level folder (not empty), the branch and the repository are the same in both answers
     and the commit differs. A restart would have rebuilt the same design around the same
     question.
   - *To reverse.* Drop the field from the script and from `read()`, and compare the branch and
     the repository alone; a switch between two clones on one branch name then counts as a push
     (two minutes of 15 s forge lookups for that repository).
