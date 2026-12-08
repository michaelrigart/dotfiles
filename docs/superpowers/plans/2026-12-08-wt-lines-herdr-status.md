# Plan: `wt` from any checkout, cross-machine lines both ways, Herdr badges that stay

**Spec:** `docs/superpowers/specs/2026-12-08-wt-lines-herdr-status-design.md` (one increment).
**Checkout:** `~/.local/share/chezmoi-feat-wt-lines-herdr-status`, branch `feat/wt-lines-herdr-status`.
**Status:** In progress.

Every task: test first (the case fails before the change, passes after), run only the suites for
what it changed (`./tests/run.sh <exact suite name>`; `wt-functions` is heavy, so name it exactly),
never the full suite. Execute suites, never prefix an interpreter. Read `tests/AGENTS.md` before
touching a suite; a new file a suite loads gets its `tests/subjects/<suite>.tsv` row in the same
commit. Implementers do not commit; the controller commits each task.

## Task 1: `wt-message` refuses what it must not send

**Depends on:** none. **Files:** `dot_local/bin/executable_wt-message`, `tests/wt-message.test.sh`.

`wt-message` is about to run unsandboxed (Task 2), so it checks the file before anything else,
before the existing "no message" check, and sends only what it checked:

- `root=/private/tmp/claude-$UID`. The resolved path (`${file:A}`) must lie under `$root/` and not
  under `$root/bash-edit-diff/`.
- The given name and the resolved name must match none of the sandbox's read-deny globs, matched
  case-insensitively: `*.key`, `*.pem`, `.env.production*`, `secrets.*.yml`.
- Open the resolved path once on a descriptor (`exec {fd}<…`), then `zstat -f $fd` it: a regular
  file with exactly one link, whose device and inode equal `zstat -L` of the resolved path, which
  must not be a link. A swap between the check and the open, or a hard link to a file elsewhere,
  is refused. `hc file write` reads that descriptor, never the path again.
- Each refusal is the script's usual one line (`wt-message: …`), names what was wrong, and sends
  nothing: no `hc` call at all.

Tests (the suite's scratch root moves to `mktemp -d /private/tmp/claude-$UID/wt-message-tests.XXXXXX`
so its message files lie inside the root whatever `TMPDIR` is): an existing file outside the root
(`/etc/hosts`); a path in `$root/bash-edit-diff/` (it need not exist: the path check comes first);
`x.key`, `X.PEM`, `.env.production.local` and `secrets.prod.yml` inside the root; a symlink inside
the root to a file outside it; a hard link (two links) inside the root. Each: exit 1, one line, the
log holds no `hc` call. Every existing delivery case still passes with its file inside the root.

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
  lines; the `rules.tsv` row `cc-excluded-tools` carries the new sentence.

## Task 3: `wt -C` and the remote hand-over hint

**Depends on:** none. **Files:** `dot_config/zsh/functions` (`wt` and `_code_wt_handover` only),
`tests/wt-functions.test.sh`.

- `wt [-C <checkout>] [--no-focus] <branch> [start-point]`, the two options in either order before
  the branch. `-C` runs `wt` as if started in `<checkout>`: refuse, creating nothing, when it is
  not a folder or not inside a git repository (one line naming it, "nothing was created", exit
  1); otherwise `builtin cd -q` there, run the rest, and go back to the caller's folder in an
  `always` block. Usage lines show `-C`.
- `_code_wt_handover`: any non-zero status after the command was sent (`_CODE_SENT`) prints the
  status and the full command to finish from this machine, `hc exec --on <home> --cwd
  ~/Code/<key> -- /bin/zsh -ic '<inner>'`, where `<inner>` is `wt-prepare <branch> && wt
  --no-focus <branch>` with the branch quoted by `_wt_q`, and the whole inner text quoted for the
  outer shell so a branch holding `'`, `!` or `$` pastes as itself; the folder via `_wt_tilde_q`.
  The line says the checkout may exist there. wt cannot tell a refusal from a failure after the
  checkout was made, because a hook failure and a missing start point both exit 1, so this
  replaces the 124/signal-only hint.
- Cases: `-C` from a folder outside the repository opens the checkout there (the same as AA-series
  local wt) and leaves the caller's folder unchanged; `-C` with a missing folder and with a folder
  outside any repository refuse with nothing created; `--no-focus -C` and `-C --no-focus` both
  work; `-C` to a project homed on otherbox hands over from that project. AA13, AA13b and AA13c
  now expect the full `hc exec … wt-prepare … && wt --no-focus …` line (exit 1, 124, 137 and 3),
  and a branch with a `'` in it pastes back to itself (eval the printed inner command's quoting).

## Task 4: `open-space` finishes when the runtime tab fails

**Depends on:** none. **Files:** `dot_config/herdr-app/bin/executable_open-space`,
`tests/herdr-app.test.sh`, `tests/fixtures/herdr-app/stubs/herdr-app` if it needs a failure knob.

Spec, Decisions made without you 1. Exactly the runtime tab's three steps (`tab.new`, its
`pane_of`, its split) become best effort: a failure in any of them prints one line on stderr
(`open-space: the runtime tab is incomplete (<what failed>); the agents tab is open.`), skips the
rest of the three, and the script goes on to the `tab.select` of the agents tab and exits 0.
`space.new`, the agents `pane_of` and the Codex split keep `err_exit`. Under `--pick` the warning
path clears `pick` (as `die` does) so `finish` keeps the tab open with the message. Cases: the stub
fails `pane.split` on the runtime tab's pane only: exit 0, the line on stderr, the Codex split in
the log before it, `tab.select` after; the stub fails the Codex split: non-zero exit; under
`--pick` with the runtime split failing, `close-own-tab` is not called.

## Task 5: the local look, six rows at a time, keeping a badge on a failed look

**Depends on:** none. **Files:** `dot_config/herdr-app/patches/phases.js`,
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
  later look clears it; a detached checkout clears its badge; a clean branch with commits origin
  does not have shows `active`.

## Task 6: `respaces-guard` rebuilds when the patches change

**Depends on:** none. **Files:** `dot_config/herdr-app/mods/respaces-guard/main.js`, a new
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
- Cases (each "start" a fresh module instance): no record at start runs once and records it; the
  same hash at start and on later checks runs nothing; a change while running runs once; a failed
  run is not retried on the timer, and is retried at the next start; a check during a run that
  never settles starts no second run; a failed hash runs nothing.

## Task 7: `wt-line` says how lines are opened and briefed now

**Depends on:** Tasks 1–3 (it describes their behaviour). **Files:**
`dot_claude/skills/wt-line/SKILL.md`, plus any pin naming a changed sentence.

- Opening: a session in any checkout opens a line in another project with `wt -C <checkout>
  --no-focus <branch> [start]`.
- `wt-message`: drop "it needs the sandbox off, so run it sandboxed first and retry unsandboxed";
  it is declared unsandboxed and sends only a file under `/private/tmp/claude-<uid>/` (write the
  brief in the scratchpad) not named like a secret; `herdr-app ls` keeps "(unsandboxed)".
- A failed hand-over: run the `hc exec …` command `wt` printed, unsandboxed; when `hc machine ls`
  does not list the home `connected`, or the project is not cloned there, tell Michael with that
  command instead.

## After the tasks

- Full suite: `./tests/run.sh --changed` (runs `wt-functions` because its subject changed).
- Use: `command chezmoi --source <checkout> apply --dry-run --verbose` for the changed targets;
  `wt-message` against a scratch file outside the root, refused, with the real script.
- `change-facts origin/main...HEAD`; the final review (`sp-architect`), then the pre-merge round.
