# `wt` from any checkout, cross-machine lines both ways, Herdr badges that stay

**Status:** Implemented (branch `feat/wt-lines-herdr-status`, its PR against `main`)

**Sign-off:** Michael, 2026-12-08, in the line's own pane: "sign both", to this spec and its
sibling as presented at `8574e21`, after `sp-architect`'s spec review (standing in for Codex,
whose dispatch `xr-1796765548-6ad51d22` is recorded unavailable) approved them.

**Size:** about 150 lines of non-test code: `patches/phases.js` 35, `mods/respaces-guard` 25,
`wt -C` and the remote hints 30, `wt-message`'s path check 15, settings 10, `wt-line` text 25;
`open-space` 15 (Decisions made without you 1).
One increment. The sandbox and a deny-adjacent setting are safety boundaries. Its sibling spec,
`2026-12-08-human-facing-workflow-design.md`, holds Michael's other points.

**Provisioning:** none — everything deploys with `chezmoi apply`; no machine setup.

## Summary

Michael's points 6 and 7 of 2026-12-08:
1. A live probe opens and briefs a line from fenrir on hercules, and from there one on fenrir,
   before any change; the same probe runs again after the merge.
2. `wt -C <checkout>` opens a line in any project from any session; a failed remote hand-over
   prints the exact command to finish it there.
3. `wt-message` runs unsandboxed, and so first refuses to send a file outside the sessions' temp
   folders, or one named like a key or secret.
4. The Herdr sidebar looks at six rows at a time, keeps a badge when a look fails, and rebuilds its
   mod copies when the badge code changes.

## Mandate

- **Goal.** Lines open and get briefed across fenrir and hercules in both directions, from any
  session, and the Herdr sidebar keeps showing every line's status.
- **Done when.**
  1. Before any code change, the baseline probe runs both ways and its outcome is in the PR; the
     re-probe is under its After merge.
  2. `wt -C` opens a line there, and a bad `-C` creates nothing: `wt-functions` cases.
  3. `wt-message *` is in `sandbox.excludedCommands` (`claude-settings` case), and `wt-message`
     sends only a file under the allowed root and not named like a secret: `wt-message` cases.
  4. `phases.js` looks at most six rows at once and keeps a row's last badge when its look fails;
     `respaces-guard` rebuilds the clones when the patch files change while the app runs, once
     per change and never twice at once: `herdr-app` cases.
  5. The PR is open and assigned to Michael, its body in the new format; ready for review, or a
     draft naming the owed review where a Codex outage outlasts the retries.
- **May touch.** This repository only: `dot_config/zsh/functions` (`wt` only),
  `dot_local/bin/executable_wt-message`, `dot_config/herdr-app/`,
  `dot_claude/modify_private_settings.json` (`excludedCommands` and one `autoMode` allow rule for
  `wt-message`), `.chezmoitemplates/agents/claude-code.md` (the excluded-tools line),
  `dot_claude/skills/wt-line/`, `tests/`, `docs/superpowers/`. Outside it: the vault's `Queue/`,
  and the probe checkouts. Not other repositories.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** Owned by this spec's line, once, branches never pushed:
  1. Baseline, from fenrir: `hc exec --on fenrir --cwd ~/Code/ViuMore/VM.Charts --timeout 600 --
     /bin/zsh -ic 'wt --no-focus scout/wt-probe'` (home hercules), then `wt-message
     hercules/<terminal> brief <file>` to the terminal it prints. The brief tells that session to
     run, once, `hc exec --on hercules --cwd ~/Code/ViuMore/opsmaster --timeout 600 -- /bin/zsh
     -ic 'wt --no-focus scout/wt-probe'` (home fenrir) and `wt-message fenrir/<terminal> brief
     <file>` with a brief to reply in its pane and do nothing else, then to reply in its own pane
     and stop.
- **Decisions I expect to make without you.**
  1. If the classifier blocks a baseline brief: one `autoMode` allow rule for `wt-message`
     briefs and reports between this user's two machines, sending a file the script accepts,
     proved by the re-probe.
  2. A probe failure recon did not foresee: fixed here when it is in `wt`, `wt-message`,
     `wt-line` or the Herdr mods; otherwise recorded with its command for Michael.
  3. Codex out until 2026-12-10 13:07: as the sibling spec's decision 5. Until the sibling is
     applied, the merge state comes from its checkout's `merge-state` by absolute path, in the
     new body format.

## Design

**Baseline probe first** (the pre-authorised action), with the deployed tools; each failure is a
finding, and the fixes below are what recon found.

**`wt -C <checkout>`** runs `wt` as if started there, so a session in any checkout (a driver in
the dotfiles, a line in another project) opens a line in any project; `wt-line` names it.

**`wt-message` unsandboxed.** `wt-message *` joins `sandbox.excludedCommands`, plus decision 1's
rule if needed; `claude-code.md`'s excluded-tools line and `wt-line` drop "sandboxed first, then
retry". Unsandboxed, it could send any readable file, keys included, so it first refuses a file
whose resolved path is outside `/private/tmp/claude-<uid>/` (the sessions' temp folders and
scratchpads, where briefs and reports are written), inside its `bash-edit-diff/`, or whose name
matches the sandbox's read-deny globs (`*.key`, `*.pem`, `.env.production*`, `secrets.*.yml`).

**Remote failure hints.** When the hand-over fails after the checkout may exist (a hook failure,
exit 124, a signal; `wt` asks the home, and only a checkout it says is absent gets no hint), `wt`
prints the full command to run from this machine: `hc exec --on <home> --cwd ~/Code/<key>
--timeout 600 --env WT_DELEGATED=1 -- /bin/zsh -ic 'wt-prepare <branch> && wt --no-focus
<branch>'`. `wt-line`
says: run it unsandboxed; a home not `connected` in `hc machine ls`, or a project not cloned
there, goes to Michael with the command.

**Herdr badges.**
- `lookHere` (`patches/phases.js`) looks at most six rows at once, as the shipped `spaces` mod's
  `AT_ONCE` does, instead of all at once (measured: 247 open files, limit 256, 39 spaces).
- A look fails only when an exec rejects or times out, or the two `rev-parse` calls that locate
  the checkout exit non-zero while its folder exists; that row keeps its last badge until a look
  succeeds. Every other exit code is an answer: a detached HEAD or the main checkout still
  clears, an unpushed branch still shows `active`.
- `respaces-guard` compares a hash of `patches/*.js` and `bin/patch-mod` every 60 seconds as
  well as at start, and runs `respaces` when it differs from the last attempt's or none is
  recorded (so the apply that deploys this rebuilds once); a failed hash is retried only at the
  next start, and no run starts while one is in flight (the 12-05 `phases.js` change ran stale
  for 21 hours, the app open throughout).

**Re-probe (After merge in this PR).** Once both machines have applied both specs, Michael asks
any session on fenrir to run the probe again with `wt -C` and `scout/wt-probe-2`, following
`wt-line` only.

## Tests and acceptance

- `wt-functions`: `wt -C` opens there; a bad `-C` refuses, creating nothing; a failed hand-over
  after the checkout may exist prints the full `hc exec` command.
- `wt-message`: a file outside the allowed root, in `bash-edit-diff/`, named `*.key` (or any
  deny glob) inside the root, or a link inside the root to a file outside it, refuses with nothing
  sent.
- `herdr-app`: 40 spaces, a stub counting rows in flight: at most six; a rejected exec keeps the
  previous badge; a detached checkout clears; a clean unpushed branch shows `active`; no
  recorded hash at start rebuilds once; a hash change while running rebuilds once, a failed one is
  not retried until start, and no second run starts during one. `open-space` (decision 1): a
  failed runtime split, after the Codex split was made, exits 0 with the warning and still selects
  the agents tab; a runtime tab whose terminal the listing does not show exits 0 with the warning
  and makes no runtime split; a failed Codex split still exits non-zero; under `--pick` the
  warning keeps the tab open.
- The probes: commands, outputs, and what failed and was fixed, in the PR.

## Risks

- The probes leave four checkouts (two per machine) for Michael's `wt-rm`, each listed after a
  live check.
- `respaces` reloads the sidebar's mods while the app runs, as it already does after an update.

## Decisions made without you

1. **`open-space` finishes when the runtime tab fails, and the app defect is recorded for you.**
   The baseline probe's fenrir → hercules `wt` failed in `open-space` on hercules: the agents tab
   and its Codex split were made, then the app adopted the tab `tab.new` made and the split on it
   failed, so `wt` exited 1 and printed no terminal. This departs from mandate decision 2, which
   records a failure outside `wt`, `wt-message`, `wt-line` and the Herdr mods for you:
   `open-space` is in `bin/`, not a mod, and the defect is the app's. It is fixed here as well,
   because `wt` cannot open a line on hercules without it, and `dot_config/herdr-app/` is in May
   touch. Options: only record it; wait in `open-space` for the app to settle (the adopted panes
   stay `adopt:` for hours); or tolerate the runtime tab. Taken: tolerate it, and record it.
   Exactly `tab.new` for the runtime tab, its `pane_of` and its split become best effort: a
   failure prints `open-space: the runtime tab is incomplete …` on stderr and the script goes on
   to the `tab.select` of the agents tab and exits 0. A failed `space.new` or Codex split still
   fails, because a line without its Codex pane cannot be reviewed. Under `--pick` a warning from
   this machine keeps the tab open, as a refusal does. Two cases still close on a warning and
   leave only the missing runtime tab to show it: the new-worktree popup on a local `open-space`
   (it holds on a failure or a hand-over), and `--pick` of a checkout homed on another machine.
   For you: hercules' app turns a `tab.new` tab into an adopted one (named `2`, panes
   `adopt:p:<terminal>`), seen in three of its spaces. To reproduce, on hercules: `herdr-app do
   tab.new '{"name":"runtime","space":"<a space id>","folder":"<its folder>"}'`, then `herdr-app
   ls`: an adopted tab is named `2`, with `adopt:` panes.
   Reverse: revert the `open-space` commit.
2. **No `autoMode` rule for `wt-message`** (mandate decision 1). Options: add the rule anyway, or
   none until a block is seen. Taken: none. Mandate decision 1 adds it only when the classifier
   blocks a brief, the probe met no block either way, and an unneeded allow rule only widens what
   the classifier passes. Reverse: if the re-probe after merge meets a block, a new line adds it.
3. **`sp-architect` reviewed in Codex's place** (mandate decision 3). Codex was out of usage for
   this line's spec dispatch `xr-1796767654-f71902b6` and plan dispatch `xr-1796768067-c5181464`
   (both recorded unavailable). Options: wait until 2026-12-10, or the `cross-review` skill's
   stand-in. Taken: the stand-in, cold. It approved this amended spec in its second round; its
   three low findings are fixed in the commit after `a5356c5`. It approved the plan in its third
   round, at `2e9917b`. Reverse: a Codex review of the
   spec and plan once it is back; the pre-merge round is retried hourly as the skill says.

## Actions performed

1. Baseline probe (Pre-authorised action 1), from fenrir: started 2026-12-08 23:03 CET.
   Outcome, 23:06 CET, deployed tools. Each command ran once on the other machine: its sandboxed
   attempt failed at `hc`'s local start lock before reaching it, and was run once more unsandboxed.
   - fenrir → hercules: `hc exec` fails sandboxed (`cannot open core start lock: Operation not
     permitted`, exit 5); unsandboxed it exits 1 with `wt: the hand-over to hercules failed (hc
     exec exit 1).` and no hint. The checkout, its lock and the space were made on hercules, but
     `open-space` there failed on the runtime tab: the app adopted the tab `tab.new` made (named
     `2`, pane `adopt:p:t8p`) and the split on it failed, so `err_exit` failed `wt`, which printed
     no terminal. Hercules' app shows the same adopted tab in two older spaces. The terminal
     (`hercules/t8m`) was found with `herdr-app ls`, stretching `wt-line`'s fallback, which covers
     a `wt` that succeeded without naming one. `wt-message` fails
     sandboxed (the same lock), then delivers unsandboxed; no classifier block.
   - hercules → fenrir (the briefed session): `hc exec` sandboxed exit 5, unsandboxed exit 0,
     printing `Claude terminal fenrir/t2fq`; `wt-message` sandboxed exit 1, unsandboxed exit 0;
     `fenrir/t2fq` replied "probe brief received on fenrir". No classifier block.
   - Left for `wt-rm scout/wt-probe`: `~/Code/ViuMore/VM.Charts-scout-wt-probe` on hercules,
     `~/Code/ViuMore/opsmaster-scout-wt-probe` on fenrir.
