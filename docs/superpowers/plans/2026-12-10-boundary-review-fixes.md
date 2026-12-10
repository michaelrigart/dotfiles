# Plan: boundary review fixes

**Spec:** `docs/superpowers/specs/2026-12-10-boundary-review-fixes-design.md` (one increment),
signed at `03cd67d`.
**Checkout:** `~/.local/share/chezmoi-fix-merged-range-review-followups`, branch
`fix/merged-range-review-followups`.
**Status:** Complete (tasks 1–8 committed on `fix/merged-range-review-followups`); do not run again.

Every implementation task (1–7): test first (the case fails on the code before the change, passes
after; show both), run only the suites for what it changed (`./tests/run.sh <exact suite name>`), never the full
suite. Execute suites, never prefix an interpreter. Read `tests/AGENTS.md` before touching a suite;
a new file a suite loads gets its `tests/subjects/<suite>.tsv` row in the same commit. Implementers
do not commit; the controller commits each task with the `Bug-introduced-by:` trailer it names.
No comments beyond what the surrounding code has; match its style.

**Order.** Batch A: Tasks 1, 2 and 3 (disjoint files; no suite of one loads another's files).
Then Tasks 4, 5, 6 and 7 one at a time, in that order: 3 and 4 share `tests/provision.test.sh`;
`tests/provisioning.test.sh` loads `configure.sh` and `provision.sh`; 5, 6 and 7 share it and
`machine-checklist.tsv`. Then Task 8.

## Task 1: `mandate end` reads `Machine` and decodes escapes

**Depends on:** none. **Files:** `dot_local/bin/executable_mandate`, `tests/mandate.test.sh`.
**Trailer:** `Bug-introduced-by: 298ad7419a35c730788f005eaa68ea4462a6aef9`. Spec §1.

- The front-matter awk also emits `Machine`. A quoted value is decoded in one left-to-right pass:
  `\\` gives `\`, `\"` gives `"`, any other backslash stays. Bare values are not decoded.
- A `doing`/`todo` note is skipped when its `Machine` is non-empty, not `none`, and differs
  (case ignored) from `hostname -s`; when `hostname -s` prints nothing, `Machine` is ignored and
  the path decides. Call `hostname` through `PATH` so the suite can stub it.
- Tests in the "== queue note" section, extending `qnote` with an optional `Machine` argument
  (existing calls unchanged): `Machine: otherbox` on this checkout's doing note passes; the stub's
  host name (also in other case), `none`, and no `Machine` refuse; a stub printing nothing
  refuses; a checkout whose path holds `"` and `\`, its `Line` written escaped as the queue skill
  says, refuses; a `Line` with `\n` (backslash, n) is not decoded. Update the header comment's
  description of `end` if it no longer holds.

## Task 2: `wt-message`'s dialog wait on a monotonic deadline

**Depends on:** none. **Files:** `dot_local/bin/executable_wt-message`, `tests/wt-message.test.sh`.
**Trailer:** `Bug-introduced-by: 9b1dfc6e567962005a253bc058a18070d31aae5b`. Spec §2.

- `wait=30` on one line; `mono()` on one line, printing the monotonic clock in whole ms
  (`/usr/bin/perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC`), so a copy can swap either.
- `bounded <ms> <command…>`: `/usr/bin/perl` forks the command; the child `setpgrp(0,0)` and
  execs; the parent also sets the child's group, arms `Time::HiRes` alarm for the fractional
  seconds, waits; on the alarm it kills the group with KILL, reaps, exits 124; after a normal end
  it kills the group too (ignore ESRCH) and exits with the command's status (128+signal if
  signalled). It runs `$HOME/.local/bin/hc` by path, as `hc()` does.
- `probe`: ms left = deadline − `mono`; none left → 124 without running; else
  `bounded <left> hc get $recipient --json`; an answer at or after the deadline → 124.
- Flow: deadline = `mono` + `wait`·1000; first probe (failure of any kind: "cannot establish what
  runs in $recipient: nothing sent"). If it shows the dialog, the deadline is reset from then.
  Loop while the dialog shows: ms left ≤ 0 → refuse "still shows a dialog after $wait seconds:
  nothing sent"; pause `min(1 s, left)` with `/bin/sleep` (fraction printed with 3 decimals);
  probe; 124 → the dialog refusal; other failure → "cannot establish…". The pause count goes.
- Tests. A copy whose `mono` line reads `$STATE/clock` (ms), whose `/bin/sleep` stub adds its
  argument ×1000 to that file, and a fake-hc setting (a `$STATE` file) by which each `get`
  advances it. The three existing count cases become clock cases: closes after three asks →
  three 1 s pauses, four asks, sent; a clearing answer arriving at 29 900 ms sends, at 30 000 ms
  refuses; a dialog that stays → 30 pauses, 30 asks, refused with the dialog line; a slow answer
  past the deadline (dialog gone) sends nothing; a dialog still shown at 29 900 ms → one `0.100`
  pause, no further ask, refused. Keep every other assertion of those cases (one send, the
  notification, only get/write/send calls). Then a copy with `wait=3` and the real `mono`, each
  case run under a 20 s cap whose expiry is its own failure and distinct exit (a perl alarm
  wrapper that kills the script's process group): new fake terminals whose `get` hangs on the
  first call; hangs on the second (dialog first) with a background child holding stdout; answers
  idle at once but leaves a background child holding stdout. Each ends by itself with exit 1, 1
  and 0 respectively. The fake `hc` records its own pid and process group, and its child's, in
  `$STATE`. Each case writes the script's output to scratch files, never a command substitution
  or pipe; the watchdog, when it fires, kills the script's group and every recorded group and pid
  before it returns; after each case, fired or not, the test kills what was recorded, asserts none
  of it is alive, and only then reads the output files. Show the hang cases reach the cap on the
  old script, and that cleanup then leaves no process.

## Task 3: `configure.sh` installs tagteam's daemon without proxy variables

**Depends on:** none. **Files:** `.scripts/configure.sh`, `tests/provision.test.sh`.
**Trailer:** `Bug-introduced-by: 687172f0cf3f836bf6eaa48f9c8fe07ede09eb59`. Spec §3.

- Build `-u <name>` for every exported parameter whose lowercased name contains `proxy`
  (`${(k)parameters}`, type `*export*`) and run `env <those> tagteam daemon install`. Reword the
  block's comment: the unit records the calling shell's proxy variables, so the install clears
  them.
- Test in L2: the `tagteam` stub appends the names of the proxy variables in its environment to
  a file; a `cfg` run with `HTTP_PROXY`, `https_proxy` and `DOCKER_HTTP_PROXY` exported (passed
  through however `cfg` builds the environment) leaves that file empty, and the install is still
  called and reported. Show it fails on the old line.

## Task 4: the Vorta export must be one JSON value

**Depends on:** Task 3 (shares `tests/provision.test.sh`). **Files:** `.scripts/provision.sh`,
`tests/provision.test.sh`. **Trailer:**
`Bug-introduced-by: 00835fc7d0ef32d13e71c83338d35cccc913dcef`. Spec §4.

- `jq -es 'length == 1 and (.[0] | <the existing predicate>)'`, as `reconcile-agents.sh:213`.
- Test: the bad-input loop (the `for bad in` over exports) gains the valid `$VORTA_EXPORT` twice,
  newline-separated. Show it fails on the old line.

## Task 5: the `tagteam-daemon` row fails on a plist it cannot read

**Depends on:** Task 4. **Files:** `.scripts/machine-checklist.tsv`,
`tests/provisioning.test.sh`. **Trailer:**
`Bug-introduced-by: 687172f0cf3f836bf6eaa48f9c8fe07ede09eb59`. Spec §3.

- The verify's last test becomes `{ /usr/bin/grep -qi proxy "$f"; [ $? -eq 1 ]; }` with `f` the
  plist path. The step text: `configure.sh` clears the proxy variables for the install; by hand,
  `tagteam daemon install` in a terminal of the desktop login with none set.
- A new section 6 in `provisioning.test.sh`, "row verifies against stubs", and the header's "No
  verify command of the real list ever runs here" narrowed to: only section 6 runs a verify, its
  text read from the real list, against stubs and scratch files, never the machine. A helper runs
  a verify as the runner does (`env -i`, the header's variables, `/bin/zsh -f -c`, stdin
  `/dev/null`, a scratch `HOME`, a stub folder first on `PATH`) under a cap whose expiry is its
  own failure. Cases with a `tagteam` stub reporting installed and loaded: clean plist passes;
  plist naming a proxy fails; no plist fails; unreadable plist fails (skip when it stays
  readable). Show the missing and unreadable cases pass on the old verify.

## Task 6: the ssh rows read no config and end inside 20 s

**Depends on:** Task 5 (uses its helper). **Files:** `.scripts/machine-checklist.tsv`,
`tests/provisioning.test.sh`. **Trailer:**
`Bug-introduced-by: 187ad979431c9b712ec1936d4e34c76fa9a8f3e0`. Spec §5.

- `github-ssh` and `gitlab-ssh`: `SSH_AUTH_SOCK=… /usr/bin/timeout 20 ssh -F /dev/null -o
  BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none -o StrictHostKeyChecking=yes -o
  UpdateHostKeys=no -T git@…`, the rest unchanged.
- Lint, in the read-only part of section 1 with its negative fixtures as the others have: a verify
  that runs `ssh` as a command (not `ssh-add`, `ssh-keygen`, a path containing `ssh`) must carry
  `-F /dev/null`, `StrictHostKeyChecking=yes` and `UpdateHostKeys=no`; fixtures missing each one
  fail, a verify using only `ssh-add` passes.
- Section 6: an `ssh` stub that records that it started (a file in the scratch root), then
  `exec`s a long sleep. Each fixed row's verify, with `timeout 20` rewritten to `timeout 2` (assert
  the rewrite changed the text), exits 1 on its own under a 10 s cap, and the stub started. To show
  the failure on main, run the old row's verify unchanged (it has no `timeout`): the stub starts and
  the cap expires.

## Task 7: `sshd-key-only` fails on `Match` and on an unknown `Include`

**Depends on:** Task 6. **Files:** `.scripts/machine-checklist.tsv`,
`tests/provisioning.test.sh`. **Trailer:**
`Bug-introduced-by: 187ad979431c9b712ec1936d4e34c76fa9a8f3e0`. Spec §5.

- In the Remote-Login-on branch, beside the `sshd -G` checks: one assignment `e=/etc/ssh`, the
  files `$e/sshd_config`, `$e/sshd_config.d/*(N)`, `$e/crypto.conf(N)`; fail while any holds a line
  matching `^[[:space:]]*match([[:space:]]|=)` (case ignored), or an `Include` line (same form)
  whose arguments are not exactly `/etc/ssh/sshd_config.d/*` or `/etc/ssh/crypto.conf`; every grep
  read uses the `[ $? -eq 1 ]` (or `-le 1` where output is consumed) form so an unreadable file
  fails the row. Step text: a `Match` block or another `Include` is checked by hand.
- Section 6: the verify with `/usr/sbin/sshd` rewritten to a stub printing the hardened settings
  (assert that rewrite changed the text, on the old verify too) and, on the fixed verify only,
  `e=/etc/ssh` rewritten to a scratch folder (assert it changed the text), a `launchctl` stub
  reporting `com.openssh.sshd` enabled, a non-empty scratch `authorized_keys`. Passes with a stock
  `sshd_config` (its `Include /etc/ssh/sshd_config.d/*`), a hardened drop-in and a `100-macos.conf`
  with `Include /etc/ssh/crypto.conf`; fails with `Match User x` in the drop-in, `  match all` in
  the main file, `MATCH=User x`, `Include /tmp/x`, and an unreadable drop-in. Show the `Match` cases
  pass on the old verify.

## Task 8: records

**Depends on:** Tasks 1–7. **Files:** the spec, this plan.

Spec `**Status:** Implemented (branch `fix/merged-range-review-followups`, its PR against
`main`)`; this plan's status: complete, do not run again. Controller's own commit.

## Finish (controller)

Not tasks; gates, in order, on the final head:

1. The change run as its user will, sandboxed, and scoped to the two deployed scripts only:
   `command chezmoi --source <checkout> cat ~/.local/bin/mandate` and `… ~/.local/bin/wt-message`,
   each compared with its source file (never an unscoped `apply --dry-run`, which can render
   secrets); `wt-message` with no arguments prints its usage. The row cases already ran each
   changed verify. Recorded in the ledger, with `change-facts origin/main...HEAD`.
2. `./tests/run.sh --changed`, every suite green (fix a red run first), totals as passed/total.
3. `sp-architect`'s whole-branch review; fix wave.
4. Codex's pre-merge review of `origin/main...fix/merged-range-review-followups`, every round
   fixed, until it approves the head. Any commit made in 3 or 4 sends the run back to 2 on the new
   head before the next review round; the totals and the approval that reach the PR are both of
   the head that is pushed.
5. Push; `gh pr create --base main --head fix/merged-range-review-followups --assignee @me`,
   ready, its body the What/Why/How-to-verify with the four rulings and their evidence (spec
   "Rulings"), then `merge-state` with `--boundary` for the stop-guard and the checklist's
   read-only rule.
6. CI wait, queue notes closed, `mandate end pr <url>`, final report.
