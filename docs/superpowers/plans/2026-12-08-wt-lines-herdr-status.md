# Plan: `wt` from any checkout, cross-machine lines both ways, Herdr badges that stay

**Spec:** `docs/superpowers/specs/2026-12-08-wt-lines-herdr-status-design.md` (one increment).
**Checkout:** `~/.local/share/chezmoi-feat-wt-lines-herdr-status`, branch `feat/wt-lines-herdr-status`.
**Status:** Complete: all seven tasks are on the branch; do not run it again.

Every task: test first (the case fails before the change, passes after), run only the suites for
what it changed (`./tests/run.sh <exact suite name>`; `wt-functions` is heavy, so name it exactly),
never the full suite. Execute suites, never prefix an interpreter. Read `tests/AGENTS.md` before
touching a suite; a new file a suite loads gets its `tests/subjects/<suite>.tsv` row in the same
commit. Implementers do not commit; the controller commits each task.

**Order.** Batch A: Tasks 1, 2 and 3 (disjoint files; no suite of one loads another's files).
Then Tasks 4, 5 and 6 one at a time, in that order: they share `tests/herdr-app.test.sh` (and 5
and 6 its subject map), and that suite loads `dot_config/zsh/functions`, which Task 3 edits. Then
Task 7.

## Task 1: `wt-message` refuses what it must not send

**Depends on:** none. **Files:** `dot_local/bin/executable_wt-message`, `tests/wt-message.test.sh`.

`wt-message` is about to run unsandboxed (Task 2), so it checks the file and sends only what it
checked. Order: the path and name checks below first, then the existing `-f/-r/-s` "no message"
check, then the open as `{ exec {fd}<$resolved } 2>/dev/null || die …` (a bare `2>/dev/null` on
`exec` would silence every later `die`). The allowed root is one line,
`allowed=/private/tmp/claude-$UID`, and `lsof` is called by its full path on one line, so the
suite can point a copy at a scratch root or a stub.

- The resolved path (`${file:A}`) lies under `$allowed/` and not under `$allowed/bash-edit-diff/`.
- Neither the given name nor the resolved name matches the sandbox's read-deny globs, matched
  case-insensitively: `*.key`, `*.pem`, `.env.production*`, `secrets.*.yml`.
- The resolved path is opened once on a descriptor (`exec {fd}<…`). The descriptor must be a
  regular file with exactly one link (`zstat -f $fd`), and the path the descriptor really names,
  `/usr/sbin/lsof -a -p $$ -d $fd -Fn` (exactly one `n` line), must equal the resolved path. That
  refuses a hard link to a file elsewhere and a swap of the file or of any folder above it
  between the check and the open. `hc file write` reads that descriptor, never the path again.
- Each refusal is the script's usual one line (`wt-message: …`), names what was wrong, and sends
  nothing: no `hc` call at all.

Tests. The suite's scratch root moves under the real allowed root: `mkdir -p -m 700
/private/tmp/claude-$UID` first, then `mktemp -d /private/tmp/claude-$UID/wt-message-tests.XXXXXX`,
so every existing delivery case (still passing) has its file inside it. New cases, each exit 1,
one line naming the cause, and no `hc` call in the log: an existing file outside the root
(`/etc/hosts`); `x.key`, `X.PEM`, `.env.production.local` and `secrets.prod.yml` inside the root;
a link `brief.md` inside the root to `x.key` inside the root (only the resolved name matches); a
symlink inside the root to a file outside it; a folder link inside the root to a folder outside it,
with the file named through it; a hard link (two links) inside the root. The `bash-edit-diff/` case
uses a copy of the script whose `allowed=` line the suite rewrites to its scratch root (as the
suite already rewrites `/bin/hostname`), with an existing, non-empty
`<scratch>/bash-edit-diff/x.md`: refused, and the line names `bash-edit-diff`. The descriptor's
path check gets two cases through a copy whose `/usr/sbin/lsof` the suite rewrites to a stub:
the stub prints a different `n` path; the stub prints no `n` line (and, separately, two). Each:
exit 1, one line naming the cause, no `hc` call.

## Task 2: `wt-message` unsandboxed, by declaration

**Depends on:** none. **Files:** `dot_claude/modify_private_settings.json`,
`tests/claude-settings.test.sh`, `.chezmoitemplates/agents/claude-code.md`,
`tests/fixtures/agent-instructions/rules.tsv` (and any other pin `./tests/run.sh agent-instructions`
or `test-audit` names for the changed sentence).

- `sandbox.excludedCommands` gains `"wt-message *"` after `"wt *"`; the `claude-settings` case that
  pins the exact list says six tools, and an `x_match` case shows `wt-message otherbox/t1 brief
  /private/tmp/claude-501/x.md` matches one pattern.
- No `autoMode` rule (spec, Decisions made without you 2).
- `claude-code.md` Excluded tools: `` `docker`, `basecamp`, `wt`, `wt-message`, `xreview` and
  `review` are declared unsandboxed in `sandbox.excludedCommands`. `` The file stays within 50
  lines; the `rules.tsv` row `cc-excluded-tools` carries the new sentence (updated first, so the
  suite fails until the sentence changes).

## Task 3: `wt -C` and the remote hand-over hint

**Depends on:** none. **Files:** `dot_config/zsh/functions` (`wt` and `_code_wt_handover` only),
`tests/wt-functions.test.sh`.

- `wt [-C <checkout>] [--no-focus] <branch> [start-point]`, the two options in either order before
  the branch. `-C` runs `wt` as if started in `<checkout>`: refuse, creating nothing, when it is
  not a folder or not inside a git repository (one line naming it, "nothing was created", exit
  1); otherwise `builtin cd -q` there, run the rest, and go back to the caller's folder in an
  `always` block. `wt`'s own usage line becomes `usage: wt [-C <checkout>] [--no-focus] <branch>
  [start-point]`; the pin at `tests/wt-functions.test.sh` ("T --no-focus: the usage names the
  flag") follows. `_wt_create_or_prepare`'s usage line, which `wt` never reaches, is unchanged.
- `_code_wt_handover`: after any non-zero status once the command was sent (`_CODE_SENT`), it asks
  the home whether the checkout exists: one `hc exec --on <home> --cwd ~/Code --timeout 60 --
  /bin/sh -c 'if [ -d "$1" ]; then echo yes; else echo no; fi' sh <key>-<slug>`, read by its
  stdout, so an `hc` error of any status is never taken for "absent". When the answer is `yes`, or
  anything but exactly `yes` or `no` (no answer), it prints the status, that the checkout exists
  (or may exist) there, and the full
  command to finish from this machine: `hc exec --on <home> --cwd ~/Code/<key> --timeout 600 --env
  WT_DELEGATED=1 -- /bin/zsh -ic '<inner>'`, where `<inner>` is `wt-prepare <branch> && wt
  --no-focus <branch>` with the branch quoted by `_wt_q`, and the whole inner text quoted for the
  outer shell so a branch holding `'`, `!` or `$` pastes as itself; the folder via `_wt_tilde_q`.
  When the home answers that it does not exist, the line says only that the hand-over failed with
  its status, as now. This replaces the 124/signal-only hint (Rulings: a hook failure and a
  missing start point both exit 1, so the status cannot tell them apart; `--timeout 600` and
  `WT_DELEGATED=1` are what the hand-over itself passes, and `hc exec` defaults to 60 s).
- Cases: `-C` from a folder outside the repository opens the checkout there and leaves the
  caller's folder unchanged; `-C` with a missing folder and with a folder outside any repository
  refuse with nothing created; `--no-focus -C` and `-C --no-focus` both work; `-C` to a project
  homed on otherbox hands over from that project. The suite's fake `hc` applies
  `MOCK_HC_EXEC_AFTER_RC` only to the hand-over exec (argv `/bin/zsh -ic …`), and a separate knob
  sets the existence question's answer (default: the real `sh` run against the mock home). AA11
  and AA13 (nothing made, the question answers `no`) keep "no `wt-prepare`"; AA13b (124, 137) and
  AA13c (3), the checkout made, answer `yes` and expect the "exists there" wording and the full
  line with `--timeout 600` and `--env WT_DELEGATED=1`; a new case has the remote `wt` exit 1
  after making the checkout (a failing setup hook in the remote repository), the probe's case,
  and expects the same; a question that fails (the knob makes it print nothing, exit 5) prints the
  "may exist" line; a branch with a `'` in it pastes back to itself (the printed inner command,
  evaluated, names the branch).

## Task 4: `open-space` finishes when the runtime tab fails

**Depends on:** Task 3 (its suite loads `functions`). **Files:**
`dot_config/herdr-app/bin/executable_open-space`, `tests/herdr-app.test.sh`,
`tests/fixtures/herdr-app/stubs/herdr-app` (it answers `{}` to every `do`, so it needs a knob to
fail one `pane.split` and to leave a terminal out of `ls`).

Spec, Decisions made without you 1. Exactly the runtime tab's three steps (`tab.new`, its
`pane_of`, its split) become best effort: a failure in any of them prints one line on stderr
(`open-space: the runtime tab is incomplete (<what failed>); the agents tab is open.`), skips the
rest of the three, and the script goes on to the `tab.select` of the agents tab and exits 0.
`space.new`, the agents `pane_of` and the Codex split keep `err_exit`. Under `--pick` the warning
path sets `pick=` itself, as the refusals before it do, so `finish` keeps the tab open with the
message. Cases: the runtime split fails: exit 0, the line on stderr, the Codex split in the log
before it, `tab.select` after; the runtime tab's terminal is missing from `ls`: exit 0, the line,
and no runtime `pane.split` in the log; the Codex split fails: non-zero exit; under `--pick` with
the runtime split failing, `close-own-tab` is not called.

## Task 5: the local look, six rows at a time, keeping a badge on a failed look

**Depends on:** Task 4 (shared suite file). **Files:** `dot_config/herdr-app/patches/phases.js`,
`tests/fixtures/herdr-app/rows.test.js` (or a new `local.test.js`, run from `herdr-app.test.sh`
like the others, with its `tests/subjects/herdr-app.tsv` row), `tests/herdr-app.test.sh`.

- `lookHere` runs its per-row work (`vanished`, then `row`) through a pool of `AT_ONCE = 6`
  workers, as the shipped `spaces` mod does, instead of `Promise.all` over every place.
- A row's look has three outcomes: a row, `null` (clear: the main checkout, a detached HEAD, no
  branch), or failed (keep). Failed is: an exec that rejects (a timeout rejects too), or the two
  `rev-parse` calls that locate the checkout exiting non-zero (its folder was not found gone by
  `vanished`). A failed row keeps `this.by[id]` as it was; every other exit code is an answer.
- Cases: 40 spaces, an exec stub that counts rows in flight: never more than six, all 40 drawn; a
  space whose git exec rejects keeps the badge an earlier look gave it, and loses it again when a
  later look clears it; a space whose two `rev-parse` calls exit 128 while `folder-gone` answers 1
  keeps its earlier badge; a detached checkout clears its badge; a clean branch with commits
  origin does not have shows `active`.

## Task 6: `respaces-guard` rebuilds when the patches change

**Depends on:** Task 5 (shared suite file and subject map). **Files:**
`dot_config/herdr-app/mods/respaces-guard/main.js`, a new
`tests/fixtures/herdr-app/respaces-guard.test.js` (stubs as the other jsc tests; extend
`rows-stubs.js` or add a stub file), `tests/herdr-app.test.sh`, `tests/subjects/herdr-app.tsv`.

- A hash of `patches/*.js` and `bin/patch-mod` under `appHome()` (one `exec`, e.g. `shasum -a 256`
  over the sorted files; a failed exec is no hash and no run that time), taken at start and every
  60 s once the layout is ready.
- Shared `respaces.patches` records the last attempt: `{ hash, ok }`. At start, respaces runs when
  the version changed (as now), or no record exists, or the record's hash differs, or the last
  attempt failed. On a 60 s check it runs only when the hash differs from the record's. Each run
  records the hash it ran for and whether it exited 0; a success also records the version.
- No run starts while one is in flight; the start check and the timer share one flag.
- The first start with no version record still records the version without a run, but a missing
  patch record runs once (the apply that deploys this rebuilds once).
- Notifications as now; a run caused by the patches says so in its title.
- A "start" in the tests is a fresh module instance: the harness writes the stubbed guard under
  distinct file names (`respaces-guard-1.js`, `-2.js`, …) that import one shared stub module, so
  `shared()` persists across starts while the module-scoped `started` does not. No test-only
  export in the guard.
- Cases: no record at start runs once and records it; the same hash at start and on later checks
  runs nothing; a change while running runs once; a failed run is not retried on the timer, and
  is retried at the next start; a check during a run that never settles starts no second run; a
  failed hash runs nothing.

## Task 7: `wt-line` says how lines are opened and briefed now

**Depends on:** Tasks 1–3 (it describes their behaviour) and 2 (`rules.tsv`). **Files:**
`dot_claude/skills/wt-line/SKILL.md`, `tests/fixtures/agent-instructions/rules.tsv`.

First the `rules.tsv` rows, so `./tests/run.sh agent-instructions` fails before the text changes:
`wl-open` gains the failed hand-over's route; new rows pin the `wt -C` sentence, the
`wt-message` root and name rule, and the failed hand-over's route. (The checker tests only that
terms are present, so the dropped sandbox-first wording is checked by reading the diff.) Then the
text:

- Opening (`wl-open`'s sentence): a session in any checkout opens a line with `wt -C <checkout>
  --no-focus <branch> [start]`. "If `wt` fails, it stops and tells Michael" stays for a failure
  before the hand-over; after a failed hand-over that printed an `hc exec … wt-prepare …` command,
  the driver runs that command (it fails sandboxed at `hc`'s start lock, so it is retried
  unsandboxed after that failure), and tells Michael with the command when `hc machine ls` does
  not list the home `connected` or the project is not cloned there.
- `wt-message`: drop "it needs the sandbox off, so run it sandboxed first and retry unsandboxed";
  it is declared unsandboxed, and sends only a file under `/private/tmp/claude-<uid>/` (write the
  brief in the scratchpad) not named like a secret. `herdr-app ls` keeps "(unsandboxed)" without
  the comparison to `wt-message`.

## After the tasks

- Full suite: `./tests/run.sh --changed` (runs `wt-functions` because its subject changed).
- Use, inside the sandbox: `command chezmoi --source <checkout> cat` of `~/.local/bin/wt-message`,
  `~/.config/herdr-app/bin/open-space`, `~/.config/herdr-app/patches/phases.js`,
  `~/.config/herdr-app/mods/respaces-guard/main.js`, `~/.claude/CLAUDE.md` and
  `~/.claude/skills/wt-line/SKILL.md`; settings only through `command chezmoi --source <checkout>
  cat ~/.claude/settings.json | jq 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN) |
  .sandbox.excludedCommands'` (never a whole dry-run diff of that file); the real `wt-message`
  refusing a scratch file outside the root.
- `change-facts origin/main...HEAD`; the final review (`sp-architect`), then the pre-merge round.
- The PR carries the probe's commands, outputs and what was fixed (spec Actions performed), the
  re-probe under After merge (Done-when 1), decision 1's record of the app defect, and the merge
  state from `/Users/michael/.local/share/chezmoi-feat-human-facing-workflow/dot_local/bin/executable_merge-state`
  in the sibling spec's body format (mandate decision 3).
