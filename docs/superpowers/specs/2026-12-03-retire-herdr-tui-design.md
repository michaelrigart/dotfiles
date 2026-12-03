# Retire the Herdr TUI

**Status:** In progress

**Sign-off:** Michael, 2026-12-03: "sign-off" (after Codex spec review xr-1796310816-6db3210a approved)

**Size:** about 3,400 lines of non-test code, nearly all deleted: increment a about 3,170 (2,780 of
them twelve whole files, 220 five whole functions), b about 180, c about 60. It rests on `wc -l` of the files named below and
on the regions read for this spec at `f542ac3`. Tests: about 6,000 lines deleted, and
`tests/xreview.test.sh` and `tests/live-codex-daemon.test.sh` re-pointed to the app.

**Provisioning:** none — this change removes machine setup (the plugin-link step and its checklist
row, the Homebrew formula) and adds none; the after-merge commands only clean machines already set up

## Mandate

- **Goal.** Remove everything in the dotfiles that exists only for the Herdr TUI (config, scripts,
  hooks, plugins, LaunchAgent, provisioning, tests, instructions), so the app is the only front
  end. `dev`, `wt`, `wt-rm`, `xreview` and the Codex daemon keep working unchanged in the app.
- **Done when.**
  1. `dot_config/herdr/` no longer exists in the source: `config.toml`, `layout.sh`,
     `tab-goto.sh`, `phase.sh`, `clear-pane.sh` and both plugins are deleted, and
     `codex-pane-command` and `usage.sh` live under `dot_config/herdr-app/` with every caller
     pointing there. `git ls-files dot_config/herdr` prints nothing. (a)
  2. The phase-refresh LaunchAgent, the Claude and Codex `herdr-agent-state` hooks, the Codex
     pane-map hook and the `hooks.json` template are deleted, with their settings entries:
     `git ls-files` lists none of them, and the rendered Claude settings hold no SessionStart
     command naming `herdr` (in `claude-settings.test.sh`). (a) Once b has removed xreview's
     pane-map warning, `rg 'herdr-agent-state|herdr-codex-pane-map|herdr-phase-refresh'` over the
     source outside `docs/`, `.chezmoiremove` and the tombstone lines of `.chezmoiignore` prints
     nothing. (b)
  3. No front-end branch is left: `wt-rm` only closes app spaces (a); `dev` always opens an app
     space and `xreview` always uses `xreview-app-pane`, and `rg 'HERDR_ENV|HERDR_PANE_ID'` over
     `dot_config/zsh`, `dot_local` and `dot_claude` prints nothing (b). After c,
     `rg 'HERDR_ENV|HERDR_PANE_ID|HERDR_SESSION|HERDR_SOCKET_PATH|HERDR_WORKSPACE_ID'` over the
     source outside `docs/` and `tests/fixtures/test-audit/pins/` prints nothing (the canary, the
     Codex config comments and `tests/AGENTS.md` hold the last mentions until then).
  4. The retirement list of spec 2026-11-14-herdr-app-native-tools §5.7 is carried out:
     `xreview-app`, `claude-app`, `claude-settings.json` and the plain and `--no-focus` forms of
     `wt-app` are gone, and `"herdr *"` is no longer in `sandbox.excludedCommands`. (a)
  5. Provisioning no longer installs the TUI: `brew "herdr"`, the plugin-link step of
     `provision.sh` and the `herdr-plugins` checklist row are removed. (a)
  6. Tests follow the code: the suites `herdr-phase`, `herdr-config`, `herdr-clear-pane`,
     `herdr-agent-rows`, `herdr-codex-pane-map`, `dev-topology`, `dev-integrations` and
     `herdr-app-xreview` and their subject maps are deleted, with the TUI close cases of
     `wt-functions`, whose app-space refusal cases stay (a); the TUI sections of `dev` and `xreview-rpc` are removed and
     `xreview.test.sh` runs against the app stub (b); `live-codex-daemon` drives an app terminal (c). `./tests/run.sh --changed` passes on
     every increment.
  7. `AGENTS.md`, `tests/AGENTS.md`, `README.md`, the agent fragments and the skills no longer
     describe the TUI, and their pinned rules are updated. Old specs and plans stay as written. (c;
     a rule a suite pins against a file or setting an earlier increment removes changes there)
  8. `.chezmoiremove` deletes the deployed TUI files at the next apply: against a scratch
     destination seeded with every path this change retires, `command chezmoi --source <checkout>
     --destination <scratch> apply --dry-run --verbose` lists each one as deleted, and against an
     empty one lists none; and
     each PR lists the one-off commands for what chezmoi cannot undo, for both machines. (a, and
     each later increment for what it retires)
- **May touch.** This repository, and the queue folder in the vault. As the last step of
  increment c, the two Terminal IDE notes in the vault (Michael's instruction, 2026-12-03: they
  are edited by the run, before c's PR, not after its merge). Nothing in `~/.config`, `~/.claude`,
  `~/.codex`, `~/Library` or Homebrew: deployed files change only at Michael's apply. Not
  `docs/superpowers/` records of other changes, not `tests/fixtures/herdr-app/tui-shapes.json`,
  not Codex's own `tui.*` settings.
- **Increments.** Three, see Increments.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. Something the inventory calls TUI-only turns out to be read by the app or by a kept script:
     it stays, moved under `herdr-app/` if it sat in `dot_config/herdr/`, and the spec records it.
  2. A kept function or variable carries a TUI name (`_wt_prepare_for_herdr`,
     `_wt_herdr_lock_reason`, `_wt_ensure_herdr_lock`, `herdr-usage.test.sh`):
     not renamed. Herdr is also the app's name, and a rename is churn outside the goal.
  3. A suite still needs a TUI stub after its TUI cases are gone (`xr_herdr` in `wt-functions`,
     the `herdr` stub in `xreview.test.sh`): the cases move to the app stub; a case that only
     pins TUI behaviour is deleted; a safety pin is kept against the app or replaced, never just
     dropped.
  4. An increment's real size passes its estimate by half: a is signed as not splittable (below);
     b or c is split at a suite boundary and the split recorded.
  5. `codex-daemon check` keeps refusing a daemon that is not a Codex process and loses only the
     `HERDR_*` scan. A review asks to scan for `HC_*` instead: declined as a new feature, recorded
     as a possible follow-up.
  6. The unpinned smart-splits.nvim does not load with the present key maps: the maps are brought
     to the current release's API and the plugin stays unpinned. If that cannot be made to work,
     the plugin still stays unpinned, and the PR says what fails, under `Check by hand`.
  7. The canary cannot be rebuilt on an app terminal without a capability `hc` or `herdr-app`
     lacks: it keeps every case that needs none, the others are listed in the PR as dropped with
     the reason, and the suite stays. It is not deleted.
  8. A review asks to keep a retired shim for old recorded sessions: declined, you accepted that
     cost.
  9. A vault note describes TUI behaviour the app has no equivalent for: the passage is removed,
     not rewritten into a guess about the app.

## Why

Michael, 2026-12-03: "We switched over to the herdr-app. I haven't used the TUI anymore, and
honestly, I wont be using it anymore. I'm fully going on the herdr-app route. So you can cleanup
everything related to the TUI that is not used anywhere else."

The app does not use the `herdr` binary, its server or its socket: its mods import the app's own
`herdr` module, and its scripts call `hc` and `herdr-app`. App terminals carry `HC_TERMINAL_ID`,
`HC_SCOPE` and `HC_TERMINAL_SOCKET` and no `HERDR_*` variable (read in this line's own terminal).

## What recon settled

- **`.chezmoiremove` skips ignored targets** (measured with chezmoi 2.74.2 in a scratch source: an
  entry under an ignored `.claude/*` or `.codex/*` is not removed; the same entry with its `!`
  re-include is). So every removed file under an allowlist tree keeps its `!` line in
  `.chezmoiignore` as a tombstone, as `.claude/subagent-statusline.sh` already does.
- **`features.hooks`** is pinned only for Herdr's Codex hook. The deployed `~/.codex/hooks.json`
  holds exactly the two Herdr entries. The pin becomes `deleteValueAtPath "features.hooks"`,
  because the template carries every key it does not name.
- **`SSH_AUTH_SOCK` in `zshenv`** stays: the code points every shell at the native agent whether or
  not Herdr is involved. Only its comment loses the sentence about herdr's proxy.
- **`codex-daemon check`**: the `HERDR_*` scan guarded the Herdr hook that ran inside the daemon.
  With the hook gone a pane's variables in the daemon change nothing, so the scan goes (c) and
  xreview's two refusals that cite it are reworded.
- **tagteam:** no effect. tagteam is not called by any file this change removes; the statusline's
  tagteam segment was hidden only inside a TUI pane and now always shows, as it already does in
  the app.
- **`wt-rm`** calls `_wt_stop_herdr_workspaces` from every terminal, and with `herdr` installed
  that function refuses on a stopped session that remembers the checkout or on any non-default
  session. So the TUI close leaves `wt-rm` in a, not b: after a, `wt-rm` never runs `herdr`.
- **`dev` and `xreview` after a:** both pick the TUI only when `HERDR_ENV` or `HERDR_PANE_ID` is
  set, which no app terminal has. Their TUI branches are unreachable from the app and are removed
  in b.

## Design

### Increment a: files, hooks, provisioning

Moved (`git mv`, content unchanged but for paths in comments):
`dot_config/herdr/codex-pane-command` and `executable_usage.sh` to `dot_config/herdr-app/`, with
two `!` lines in `.chezmoiignore`. Callers: `xreview` (`PANE_CMD_FILE`), `open-space`,
`mods/usage/main.js`; the subject maps of `xreview`, `dev`, `live-codex-daemon` and
`herdr-usage`; and the suites that name the old paths: `xreview.test.sh` (its copy and the
missing-file case), `herdr-usage.test.sh` (`SCRIPT`), `live-codex-daemon.test.sh` (`PCMD`),
`herdr-app.test.sh` (its pane-command fixtures) and `tests/fixtures/herdr-app/usage.test.js`.

Deleted whole: `dot_config/herdr/config.toml`, `executable_layout.sh`, `executable_tab-goto.sh`,
`executable_phase.sh`, `executable_clear-pane.sh`, `plugin-phase/`, `plugin-agent-rows/`;
`Library/LaunchAgents/be.netronix.herdr-phase-refresh.plist.tmpl`;
`dot_claude/hooks/executable_herdr-agent-state.sh`; `dot_codex/executable_herdr-agent-state.sh`,
`executable_herdr-codex-pane-map.py`, `modify_private_hooks.json`;
`dot_config/herdr-app/bin/executable_xreview-app`, `executable_claude-app`,
`claude-settings.json.tmpl`.

Edited:
- `dot_claude/modify_private_settings.json`: the `herdr_hook` argument and its SessionStart entry
  go; `"herdr *"` leaves `excludedCommands`, and the comments above it stop naming herdr.
- `dot_codex/modify_private_config.toml`: `features.hooks` as above.
- `dot_config/zsh/functions`: `_wt_herdr_read`, `_wt_herdr_label`, `_wt_herdr_classify`,
  `_wt_stopped_herdr_has_checkout` and `_wt_stop_herdr_workspaces` go; `_wt_close_front_ends`
  checks and closes app spaces only; `wt-rm`'s messages stop naming Herdr workspaces.
- `wt-app`: only `--prompt` is left; any other argument prints the usage and exits 1.
- `dot_zshrc`: `TRAPURG` and its comment go (only `clear-pane.sh` sent the signal); the Alt-k
  widget stays. `dot_config/ghostty/config`: the comment loses `clear-pane.sh`.
- `Brewfile.tmpl`: `brew "herdr"` goes; the font comment stops citing `phase.sh`.
- `provision.sh`: the plugin-link step goes and section 12b is Neovim only;
  `machine-checklist.tsv`: the `herdr-plugins` row goes and the `acceptance` row loses its TUI
  clause. `smart-splits.lua`: the tag pin and its comment go.
- `.chezmoitemplates/agents/claude-code.md`: `herdr` leaves the excluded-tools list;
  `autonomous-run/SKILL.md`: the `herdr notification show` sentence goes (`ar-notify`). Both in
  this increment because they describe the exclusion this increment removes.
- `.chezmoiignore`: the `!` lines of the removed `~/.claude`, `~/.codex` and
  `herdr-app/claude-settings.json` files stay, under a tombstone comment.
- `.chezmoiremove`, each path by name, never the folder (TUI state in `~/.config/herdr` is
  Michael's to delete): `.config/herdr/config.toml`, `layout.sh`, `tab-goto.sh`, `phase.sh`,
  `clear-pane.sh`, `usage.sh`, `codex-pane-command`, `plugin-phase`, `plugin-agent-rows`;
  `Library/LaunchAgents/be.netronix.herdr-phase-refresh.plist`;
  `.claude/hooks/herdr-agent-state.sh`; `.codex/herdr-agent-state.sh`,
  `.codex/herdr-codex-pane-map.py`; `.config/herdr-app/bin/xreview-app`,
  `bin/claude-app`, `claude-settings.json`. `.codex/hooks.json` is not listed (decision 6).

Tests: the eight suites of done-when 6 and their subject maps are deleted; the TUI rows and cases
leave `hook-path`, `claude-settings` (three SessionStart hooks), `codex-config`, `provision`,
`provisioning`, `load-launchagents`, `zshrc` (the SIGURG half), `herdr-app` (the shim cases) and
the test-audit metadata (`audit.py`, `targeted.jsonl`, `pinned-rules.tsv`, `rules.tsv`). `dev.tsv`
loses its rows for the deleted files; the cases in `dev.test.sh` that load `layout.sh`,
`tab-goto.sh` or `config.toml` go with them here (its startup guard, and section M's TUI
navigation bindings and tag pin; M's checks of the Neovim maps that still ship stay), the rest of
its TUI sections in b. `wt-functions.test.sh` loses the TUI cases of sections T and U and its
`herdr` stub. Its app cases stay, with their TUI setup removed: U4c (a failed `checkout-spaces
check` closes and removes nothing) and U4d (a failed `checkout-spaces close` leaves the checkout).
Every case elsewhere in the suite that reads a logged `herdr workspace close` to pin the order of
teardown, the interrupted-run control included, reads the `checkout-spaces` stub's log instead, in
both directions (closed when it must be, not closed when it must not be).

Between a and c the `live-codex-daemon` canary still drives a TUI tab, so it cannot run on a
machine where `herdr` is uninstalled. It is a gated suite that no default run includes; c rebuilds
it. Its one assertion fed by the deleted pane-map hook ("herdr knows the scratch pane's thread")
goes in a.

### Increment b: one front end

- `dev()`: the front-end test, both `layout.sh` calls and `DEV_LAYOUT` go; a linked checkout takes
  the lock and `open-space` runs. Header comment rewritten.
- `xreview`: `FRONT_END` and `PANE_CLI` go, every pane call names `xreview-app-pane`, the TUI
  wording of the refusals and `warn_pane_map_untrusted` go. `report_to_herdr` and its call go,
  and with them the `report-agent-session` form in `xreview-app-pane` and its cases: its only
  implementation left is a no-op. `xreview-rpc`: `hooks-status` goes.
- `usage.sh`: the no-argument tab-bar mode and the Braille inset go; `main.js` stops stripping it.
- `session-running`: the read of `~/.config/herdr/session.json` goes, with the one case of
  `herdr-app-resume.test.sh` that rests on it.
- `statusline.sh`: the three `HERDR_PANE_ID` conditions go (always true in the app).
- `claude-code.md` lines 12-13: `xreview` and `wt` act on the app's space.
- Tests: what a left of `dev.test.sh` sections C, D, E, F0/F1, G, J, L-native-worktree, N, Q
  and P; `xreview-rpc.test.sh`'s `hooks-status`
  cases; `xreview.test.sh` runs every case against the app stub, and FE2, FE3, the TUI half of
  FE6 and the PM section go; `statusline`, `herdr-usage` and `zshenv` follow.

### Increment c: the canary, then the words

- `tests/live-codex-daemon.test.sh` drives a scratch app terminal through `xreview-app-pane`, `hc`
  and `herdr-app` instead of a TUI tab; the AGENTS.md row and the checklist rows that describe
  how to run it follow.
- `codex-daemon`: the `HERDR_*` scan and its wording go; `codex-daemon.test.sh` and
  `codex-launcher.test.sh` follow. The comments in the Codex config template, the daemon plist
  and `provision.sh` are reworded. The `codex` launcher keeps refusing an interactive
  `--remote`; its message gives the shared local daemon as the reason instead of herdr's hook,
  and `codex-launcher.test.sh` follows.
- `AGENTS.md` (the `layout.sh` rule `a-herdr-bare`, the gated-suite table, the layout tree),
  `tests/AGENTS.md` (the `herdr-phase` gotcha, the `HERDR_SESSION` history), `README.md`,
  `global.md` if its wording still implies the TUI, the `wt-line` skill, `herdr-app/AGENTS.local.md`,
  and the pinned rules that quote them.
- Last: the two Terminal IDE notes in the vault.

## Increments

| | Delivers | Non-test lines | `main` works after it alone because |
|---|---|---|---|
| a `chore/retire-herdr-tui` | the two shared files moved; TUI files, hooks, LaunchAgent, shims, provisioning, `wt-rm`'s TUI close and their suites gone | about 3,170 | the app reads the two files from their new place in the same apply, `wt-rm` no longer runs `herdr`, and no app terminal reaches the TUI branches left in `dev` and `xreview` |
| b, stacked on a | `dev` and `xreview` have one front end | about 180 | it only removes branches that a made unreachable |
| b2, after b (decision 7) | `usage.sh`, `session-running`, the statusline and the `zshenv` comment lose their TUI halves | about 85 | none of them changes what a file of b does (decision 7 names the one file a suite of b copies) |
| c, after a has merged; it merges after b and b2 | the canary on the app, `codex-daemon check`, instructions, README, vault notes | about 60 | it changes a gated suite, one check and text |

**Increment a is over the 2,000-line ceiling and is not split.** About 2,780 of its lines are
twelve files deleted whole and about 220 are five functions deleted whole, which a reviewer
reads as a list of names; the edited lines are about 170. Splitting the deletions over two increments would add a merge and a review round and leave
`main` in between with half a TUI. This exception is part of what Michael signs.

Each increment is its own line. This line runs a; the driver opens b and c. They merge in the
order a, b, c: c is opened once a has merged, stacked on b while b is still open, and its done-when
greps assume b. Since decision 7 the order is a, b, b2, c: once a has merged the driver opens b2,
stacked on b while b is open, and c is opened after b2, stacked on b2 while it is open or on
`main` once it has merged; c's done-when greps assume b and b2.

## Safety

- **Boundaries this change touches**, declared to `merge-state` with `--boundary`: the sandbox's
  `excludedCommands` (one entry fewer, so strictly narrower), the Claude and Codex SessionStart
  hook registrations (removed), and `.chezmoiremove` (it deletes files in `$HOME` at apply).
- `.chezmoiremove` names files and the two plugin folders chezmoi itself deployed, never
  `~/.config/herdr` itself, so no state the TUI wrote is deleted by an apply.
- `.codex/hooks.json` is not removed by chezmoi (decision 6). Michael removes it by hand before
  the apply, after the one command of After merge has shown that it holds only the two Herdr
  entries.
- Apply when no review is running: xreview reads the pane command at dispatch, from the old path
  before the apply and the new one after.

## After merge (in each PR, for fenrir and hercules)

After a, on each machine, in this order.

Before the apply (decision 6), compare `~/.codex/hooks.json` with the two Herdr registrations as
chezmoi wrote them for this home. The file is read whole and nothing in it is rewritten:

```
jq -e -s --arg a "/bin/bash '$HOME/.codex/herdr-agent-state.sh' session" --arg b "/usr/bin/python3 '$HOME/.codex/herdr-codex-pane-map.py'" 'length == 1 and .[0] == {hooks: {SessionStart: [{hooks: [{command: $a, timeout: 10, type: "command"}]}, {hooks: [{command: $b, timeout: 10, type: "command"}]}]}}' ~/.codex/hooks.json; print "jq exit: $?"
```

On `true` and `jq exit: 0`, remove the file:

```
rm ~/.codex/hooks.json
```

When the file is not there (jq says it cannot open it), there is nothing to remove: go on to
`chezmoi apply`. That is also the state after a removal whose apply failed, so the sequence can
be run again. On anything else (`false`, a parse error), the file holds something that is not
chezmoi's: take the two Herdr registrations out of it by hand and keep the rest. Then
`chezmoi apply`.

Only after `chezmoi apply` has succeeded there (until then the deployed app still reads
`codex-pane-command` and `usage.sh` from `~/.config/herdr`):

```
launchctl bootout gui/$(id -u)/be.netronix.herdr-phase-refresh
```
```
brew uninstall herdr
```
```
rm -r ~/.config/herdr ~/.local/state/herdr-layout
```

The exact list (other TUI state under `~/.cache` and `~/.local/state`) is fixed in the PR from
what the deleted scripts wrote. An old Claude Code session recorded with `claude-app`,
`xreview-app` or `claude-settings.json` no longer resumes by itself: start it again with `claude`.

Between the two applies, the usage segment of the app's bar shows a dash for the other machine,
in both directions: the applied mod asks the other machine for `~/.config/herdr-app/usage.sh`,
which is not there yet, and the unapplied mod asks the applied machine for the copy its apply
removed. It resumes once both machines have applied. The remote `wt` handover has its own
mixed-version note in decision 1.

## Tests

No new behaviour, so no new suite. Each increment's check is the done-when greps above, the dry-run
apply of item 8, the focused suites of the files it edits, and `./tests/run.sh --changed` before
its pre-merge review. The safety pins in deleted suites (`herdr-clear-pane` is in the audit's
`SAFETY_SUITES`) are dropped only with the code they guard; a pin whose rule outlives the TUI is
moved to a kept suite.

## Decisions made without you

1. **The remote `wt` handover (increment a).** `wt` on a machine that is not the project's home
   ran `wt-app --no-focus <branch>` on the home machine, and a retires that form of `wt-app`.
   Options: keep a `--no-focus` branch form in `wt-app` for this one caller; or have the remote
   call `wt --no-focus "$@" || exit 1`, which `wt-app` only wrapped. Taken: the second, because
   done-when 4 has the `--no-focus` form of `wt-app` gone in a. Cost, in one direction only: a
   machine without the apply that hands over to a home machine with it still sends
   `wt-app --no-focus` and gets `wt-app`'s usage line. The other direction works (the old
   `wt-app` wrapped the same `wt --no-focus`), so applying on the calling machine first, or on
   both before the next handover, avoids it. Reverse: restore the branch form in
   `dot_config/herdr-app/bin/executable_wt-app` and the old remote tail in
   `dot_config/zsh/functions`.
2. **`dev.test.sh`'s layout sections go in a, not b.** The Design gives a only the cases that
   load `layout.sh`, `tab-goto.sh` or `config.toml`, and leaves sections C, D, E, F0/F1, G, J,
   L-native-worktree, N, Q and P to b. Those sections execute `layout.sh`, which a deletes, so
   they cannot pass once a has merged alone. Options: keep `layout.sh` until b; or remove the
   sections in a. Taken: remove them in a (492 cases to 157), because the Design deletes the
   script in a. b's share of that suite shrinks to what still reads `dev()`'s front-end test.
   Reverse, before a merges, as one move: restore from `origin/main` those sections of
   `tests/dev.test.sh`, the files they execute or read (`dot_config/herdr/executable_layout.sh`,
   `executable_tab-goto.sh`, `config.toml`, and `codex-pane-command` as a copy beside the one a
   moves to `herdr-app`) and their four rows in `tests/subjects/dev.tsv`, take the four paths out
   of `.chezmoiremove`, and give all of it to b. After a has merged there is nothing to restore:
   the sections tested deleted code.
3. **Done-when 8's dry run is half done in the run.** The command as done-when 8 writes it
   renders every template of the checkout, and the 1Password ones need Michael's consent, which
   an agent cannot give. Options: call the item met on a narrower run; or record what the run
   could show and leave the signed command to Michael before the merge. Taken: the second. Shown
   in the run, as partial evidence: with `--include remove` added, which applies `.chezmoiremove`
   and renders no template, the command lists exactly the sixteen paths a adds to
   `.chezmoiremove` against a destination seeded with them (a bystander
   `~/.config/herdr/session.json` is not listed) and prints nothing against an empty one, both
   exit 0. Outstanding: the two runs without that flag, against the seeded and the empty scratch
   destination. They are parked for Michael, with their commands, in PR #74 under Check by hand,
   and done-when 8 is not met for a until he has run them. Without the flag the verbose diff
   holds every rendered template, the private keys and forge tokens among them, so the parked
   commands never show it: each pipes the dry run through a filter that keeps only the removal
   lines and counts them, and prints chezmoi's own exit status after it. Reverse: none needed.
4. **A retired checklist id stays valid for the spec that named it.** `tests/provisioning.test.sh`
   requires every id a spec's `**Provisioning:**` line names to be a checklist row, and the
   2026-11-22 complete-provisioning spec names `herdr-plugins`, which a removes. Options: edit
   that spec, which May touch forbids; or let the test accept a retired id for the spec that
   named it. Taken: `RETIRED_IDS` in the test, one `<spec file name>:<id>` line per exception; any
   other spec naming the id fails. A later increment that removes a row an old spec names adds a
   line. Reverse: delete `RETIRED_IDS` and its two cases.
5. **`wt-app --prompt` with further arguments is refused.** The Design says any other argument
   prints the usage and exits 1; before a, arguments after `--prompt` were ignored. Options: keep
   ignoring them; or refuse. Taken: refuse, as the Design reads; both callers (the popup mod and
   `keys.json`) pass `--prompt` alone. Reverse: relax the guard at the top of `wt-app`.
6. **`~/.codex/hooks.json` is removed by hand, not by `.chezmoiremove`.** The Design listed it
   among the removal entries. Entries there stay for good, so that entry would delete, at every
   later apply, a hooks file Michael creates after the retirement (Codex's pre-merge finding).
   Options: keep the plain entry and a note in the PR; an entry `.chezmoiremove` emits only
   while the file's text is exactly the retired registrations; or no entry, and one command for
   Michael. Tried: the second, through five review rounds; each found another state of the path
   that the template either deleted wrongly or failed the whole apply on (a literal `~`, a
   directory, a symlink, an unreadable file), and a template cannot catch a failed read. Taken:
   the third. `.chezmoiremove` has no entry and `.chezmoiignore` no re-include for the file, so
   chezmoi never touches it; `tests/chezmoiremove.test.sh` pins that an apply leaves it as it is.
   This departs from done-when 8 for this one file: done-when 8 has every retired path, the
   deployed `hooks.json` among them, listed as deleted by the dry run, and with this decision the
   dry run lists the other sixteen and not this one. The Mandate section is not edited; the
   departure is listed at the top of the PR, and merging it is Michael's acceptance of it.
   After merge has Michael compare the file with the two registrations and remove it on each
   machine before the apply, so Codex never runs registrations whose scripts are gone; a file
   that differs he edits by hand. Reverse: add the path to `.chezmoiremove` and its `!` line to
   `.chezmoiignore`.
7. **Increment b is split in two (mandate decision 4).** Built whole, b measured 302 lines of
   non-test code (`change-facts`: +71 -231) against its estimate of 180, over the half-again
   limit of 270. The estimate missed `xreview-rpc`'s `hooks-status` code (77 lines) and the
   comments reworded in `xreview`. Options: one PR over its estimate; or the split the mandate
   names, at a suite boundary. Taken: the split. **b** (`chore/retire-herdr-tui-b`, 225 lines)
   keeps what the Increments table says b delivers: `dev()`, `xreview`, `xreview-app-pane`,
   `xreview-rpc`, the `claude-code.md` sentence, and the suites `dev`, `wt-functions`,
   `xreview`, `xreview-app-pane`, `xreview-rpc` and `agent-instructions`. **b2** (about 85
   lines) takes the rest of the Design's b list: `usage.sh` with `mods/usage/main.js`,
   `session-running`, `statusline.sh`, the `zshenv` comment, and the suites `herdr-usage`,
   `herdr-app-resume`, `statusline` and `zshenv`, with the two `herdr-usage` rows of the audit's
   `targeted.jsonl`; and with `usage.sh` its fixture `tests/fixtures/herdr-app/usage.test.js` and
   the `herdr-app` suite that runs it. No file of b2 changes what a file of b does, so `main`
   works after b alone. One file of b2 is read from b: the `wt-functions` suite copies
   `dot_config/zsh/zshenv` into its fixture homes, and b2 changes only a comment in it, so the
   suite passes with the file as it is and as it will be. b2 is already built and passed its
   suites. It is recovered from commit `638e08ee85da1d14a3472e8431c564463f821e3e` of this
   repository (the whole of b before the split, on a's `5bf1ef9`; on no branch, so its line
   takes it soon) by checking out from it exactly these paths, and nothing under `docs/`:
   `dot_config/herdr-app/executable_usage.sh`, `dot_config/herdr-app/mods/usage/main.js`,
   `dot_config/herdr-app/bin/executable_session-running`, `dot_claude/executable_statusline.sh`,
   `dot_config/zsh/zshenv`, `tests/herdr-usage.test.sh`, `tests/fixtures/herdr-app/usage.test.js`,
   `tests/herdr-app-resume.test.sh`, `tests/statusline.test.sh`, `tests/zshenv.test.sh` and
   `.scripts/test-audit/targeted.jsonl`. Its line writes its own plan and has its own reviews
   and PR; a stack is at most two deep, so it opens once a has merged, stacked on b while b is
   open. Until b2 merges, done-when 3's search for b still prints the three `HERDR_PANE_ID`
   conditions of `statusline.sh`; c is opened after b2 (Increments), because its searches
   assume all of b. Reverse: check those paths out of that commit onto b
   before it merges, and close b2.
