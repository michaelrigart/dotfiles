# Retire the Herdr TUI, increment b2: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `usage.sh`, `session-running` and the statusline lose their TUI halves: `usage.sh`
prints the one segment it is asked for, `session-running` no longer reads the TUI's
`session.json`, and the statusline always shows its folder, branch and tagteam segments.

**Architecture:** Deletion only; no new behaviour. The code was built on increment b before its
split (spec decision 7) and is recovered here, then verified against this branch. Nothing is
deployed by the run: `statusline.sh` and `usage.sh` change on a machine only at Michael's apply.

**Tech stack:** chezmoi source tree, bash, sh, Python and the app's JavaScript mod, the suites
under `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-03-retire-herdr-tui-design.md` (the b2 row of
Increments, decision 7, the `usage.sh`, `session-running` and `statusline.sh` bullets of
"Increment b: one front end", done-when 3 as tagged `(b)`). Stacked on increment b
(`chore/retire-herdr-tui-b`, at `7a809c7` when this line started).

## Global constraints

- Touch only this repository. Nothing in `~/.config`, `~/.claude`, `~/.codex`, `~/Library` or
  Homebrew. Never run `herdr`, `hc`, `herdr-app`, `tagteam`, `launchctl`, `brew` or
  `chezmoi apply` without `--dry-run`.
- The files of this increment are exactly: `dot_config/herdr-app/executable_usage.sh`,
  `dot_config/herdr-app/mods/usage/main.js`, `dot_config/herdr-app/bin/executable_session-running`,
  `dot_claude/executable_statusline.sh`, `tests/herdr-usage.test.sh`,
  `tests/fixtures/herdr-app/usage.test.js`, `tests/herdr-app-resume.test.sh`,
  `tests/statusline.test.sh`, `.scripts/test-audit/targeted.jsonl` (the two `herdr-usage` rows
  only), this plan and the spec. A file of increment b (`dot_config/zsh/functions`,
  `dot_local/bin/executable_xreview*`, `dot_config/zsh/zshenv`, the `claude-code.md` fragment and
  their suites) is not edited here.
- Keep the `HERDR_USAGE_NOW` and `HERDR_USAGE_TRACE` variables and the suite's name
  `herdr-usage` (mandate decision 2: no renames). Out of this increment (c owns them):
  `AGENTS.md`, `tests/AGENTS.md`, `README.md`, the skills, `codex-daemon`, the canary,
  `.scripts/test-audit/pinned-rules.tsv` row `p271` and the `targeted.jsonl` rows that were
  already stale on increment a (`process-replay`, `xreview-skill`, `xreview:561-571`,
  `xreview:666-676`, `claude-settings:494-495`). None of them is edited here, whatever a suite
  says: a suite this plan runs that fails on one of them is reported to the driver for the
  increment that owns it, and its failure is quoted in the PR.
- This increment adds no test that names `HERDR_PANE_ID` or `HERDR_ENV`: after increment c the
  spec's search for them covers `tests/` too, and every new mention is one more for c to remove.
- Execute suites (`./tests/x.test.sh`), never `bash tests/x.test.sh`. Implementers never run
  `./tests/run.sh` (it takes the machine's one runner lock; the controller runs it) and do not
  commit. Report totals as passed/total, with the suite's total before the change.
- Never chain commands after a leading `cd`; use absolute paths or `git -C`. No comments or
  attribution beyond rewording the ones named.

## Review focus

1. `usage.sh` with no argument or an unknown one: an empty line and exit 0, never a traceback.
   Nothing calls it that way any more (the TUI's tab bar ran `~/.config/herdr/usage.sh`, which
   increment a removes); the usage mod always names a segment
   (`tests/herdr-usage.test.sh`, "no argument prints an empty line, exit 0").
2. `usage.sh` asked for one segment never fails because the other one does: a hung or failing
   tagteam leaves `codex` untouched, and the reverse.
3. `session-running` still answers 2 for what it cannot tell and never 1 for a running session;
   a leftover `~/.config/herdr/session.json` changes no answer (task 2).
4. The statusline is byte-identical to before for a terminal without `HERDR_PANE_ID`, which is
   every app terminal: only the three conditions go.
5. Mixed versions of the usage mod, between two machines' applies: the applied mod no longer
   strips the Braille blank an unapplied machine's `usage.sh` still appends, so that machine's
   figure carries one blank cell until it applies. Cosmetic; the PR's After merge says so.

### Task 1: recover the built work (done: the commit "Recover increment b2 from the pre-split commit")

**Depends on:** none

- [x] `git checkout 638e08ee85da1d14a3472e8431c564463f821e3e -- <the nine paths of decision 7>`,
  committed. Nothing under `docs/` was taken.
- [x] Checked against this branch before the checkout: eight paths had the same blob at
  `7a809c7` as at `5bf1ef9`, the parent of the source commit, so the checkout overwrote nothing
  increment b changed after the split. `.scripts/test-audit/targeted.jsonl` had changed on b
  (its `xreview` and `xreview-rpc` rows); the source commit's copy differs from b's head only by
  the two removed rows `herdr-usage:346-348` and `herdr-usage:356-357`.
- [x] Focused suites after the recovery: `herdr-usage` 128/128, `herdr-app` 610/610,
  `herdr-app-resume` 14/14, `statusline` 82/82.
- [x] Revert checks, each file put back to `7a809c7` alone and then restored:

  | Reverted | Suite | Result |
  |---|---|---|
  | `usage.sh` (old code, new suite) | `herdr-usage` | fails, "no argument prints an empty line" among them: pinned |
  | `herdr-usage.test.sh` (new code, old suite) | `herdr-usage` | fails, 89 cases: the removed cases pinned the removed mode |
  | `session-running` (old code, new suite) | `herdr-app-resume` | 14/14: nothing pins the removal (task 2) |
  | `herdr-app-resume.test.sh` (new code, old suite) | `herdr-app-resume` | fails, "a session the herdr TUI keeps is running" |
  | `statusline.sh` (old code, new suite) | `statusline` | 82/82: the removed branches need `HERDR_PANE_ID`, which no test may name |
  | `statusline.test.sh` (new code, old suite) | `statusline` | fails, the two "inside a Herdr pane" cases |

### Task 2: pin that `session-running` ignores a leftover TUI session file (done)

**Depends on:** 1

**Files:** `tests/herdr-app-resume.test.sh` only.

Between Michael's apply and his `rm -r ~/.config/herdr`, the TUI's `session.json` is still on
the machine. Before this increment an id it named counted as running, so the app's auto-resume
skipped that session. The removal has no pin (task 1's table).

- [x] Extend the existing close case, no new case and no new id: in the `session-running`
  section, after the rollout is closed (`exec 3<&-`) and before "...and is not once it is
  closed", write a `$HOME/.config/herdr/session.json` that names the Codex id `$x` (the fixture
  line the recovery removed, with its `mkdir -p`, `$x` in place of `$u`). The case's label says
  it: "...and is not once it is closed, whatever a leftover TUI session file says". The
  exit-0 case before it still shows that the open rollout is detected.
- [x] Check: `./tests/herdr-app-resume.test.sh` passes 14/14. Revert check: with
  `dot_config/herdr-app/bin/executable_session-running` put back to `7a809c7` that case
  fails; restore the file with `git checkout HEAD --` and the suite passes again. Report both
  runs. Measured: 14/14 with the edit; 13/14 with the old `session-running`, that case failing;
  14/14 after the restore.

Controller check, no reviewer (no safety boundary, nothing depends on it): the suite's result,
the commit's one file, and that the only test line the commit changes is that case's label.

## After the last task (controller)

- Suites that load this increment's files without owning them: `./tests/hook-path.test.sh`
  (`statusline.sh`), `./tests/herdr-app.test.sh` (`usage.sh`, `session-running`, the usage mod's
  fixture), `./tests/chezmoiremove.test.sh`.
- The spec's searches:
  - `rg 'HERDR_ENV|HERDR_PANE_ID' dot_config/zsh dot_local dot_claude` prints nothing
    (done-when 3 for b, complete with this increment).
  - `git ls-files -z -- . ':!docs' ':!.chezmoiremove' | xargs -0 rg -n
    'herdr-agent-state|herdr-codex-pane-map|herdr-phase-refresh'` prints only the `!`
    tombstone lines of `.chezmoiignore` (done-when 2, unchanged by this increment).
  - `rg -i 'braille|inset|tab.bar|\\u2800|⠀' dot_config/herdr-app/executable_usage.sh
    dot_config/herdr-app/mods/usage/main.js tests/herdr-usage.test.sh
    tests/fixtures/herdr-app/usage.test.js`, `rg 'session\.json|TUI'
    dot_config/herdr-app/bin/executable_session-running` and `rg 'HERDR'
    dot_claude/executable_statusline.sh tests/statusline.test.sh` print nothing.
- `./tests/run.sh --changed` passes (against `main`, so it also runs every heavy suite that
  increments a and b select, `test-audit` among them for `targeted.jsonl`); quote its
  `needs: heavy` lines.
- Run it as its user will, sandboxed. Never a verbose dry run or a `diff`: it can print the
  forge tokens of the deployed `settings.json`.
  - `command chezmoi --source <checkout> cat ~/.claude/statusline.sh`,
    `~/.config/herdr-app/usage.sh` and `~/.config/herdr-app/bin/session-running`, each to a
    scratch file: exit 0, and each file is byte-identical to its source.
  - Both scripts run under `env -i` with a scratch `HOME` and `PINNED_PATH=<scratch bin>:/usr/bin:/bin`,
    where the scratch bin holds only a `tagteam` stub that prints one fixed line, so the real
    `tagteam` is never run. The rendered statusline, fed one session JSON with `COLUMNS=200`,
    prints the same bytes with and without `HERDR_PANE_ID=w1:p2` in that environment, and the
    line names the folder and the stub's figure.
  - The rendered `usage.sh`, in the same environment, with no argument and with `nonsense`,
    prints one empty line and exits 0 with nothing on stderr.
  - `git diff --name-status origin/chore/retire-herdr-tui-b...HEAD` shows one added path, this plan,
    no other added path, no deleted or renamed path and no change to `.chezmoiremove` or
    `.chezmoiignore`: this increment retires
    no deployed file (done-when 8 has nothing for b2). No whole-tree `status` or dry-run apply:
    it renders the 1Password templates (spec decision 3) and shows a's and b's pending changes.
- `change-facts chore/retire-herdr-tui-b...HEAD`: the estimate is 80 non-test lines; over 120
  is a split, recorded in the spec (mandate decision 4). Measured after task 1: 74 (+24 -50).
- Final whole-branch review (`sp-architect`), then Codex's pre-merge review. While b's PR is
  open: `--diff origin/chore/retire-herdr-tui-b...chore/retire-herdr-tui-b2`, the PR against
  `chore/retire-herdr-tui-b`, and `merge-state --hold "until <b's PR> merges and this PR has a
  fresh review against the default branch"`. If b has merged first: rebase onto `main`, review
  against `origin/main...chore/retire-herdr-tui-b2`, the PR against `main`, no hold. If b's
  branch moves, rebase onto it before the review. No `--boundary`: this increment touches no
  sandbox rule, hook registration, guard or `.chezmoiremove` entry.
- Stacked: poll b's PR state (the state field only) on a background timer for at most 24 hours;
  on `MERGED` rebase onto `main`, a fresh full-range pre-merge round, then the retarget and
  `merge-state` again.
- The PR says, under After merge: review focus 5's blank cell between the two machines'
  applies; and that the statusline of every running Claude Code session changes at the apply
  (a TUI pane left open then shows the folder, branch and tagteam segments it hid).
- The PR says for increment c: `tests/AGENTS.md`, `AGENTS.md` and `README.md` are untouched, and
  none of them, nor `dot_config/herdr-app/AGENTS.local.md`, describes `usage.sh`, the tab bar,
  `session-running` or the statusline's pane exception (searched at the head);
  `pinned-rules.tsv` row `p271` and the stale `targeted.jsonl` rows named under Global
  constraints are as increment a left them; `herdr-usage` keeps its name; and the files that still name
  `HERDR_PANE_ID` or `HERDR_ENV` at the head, which the controller lists from a search over the
  tracked source outside `docs/` (when this plan was written: `dot_codex/modify_private_config.toml`
  and the suites `dev`, `wt-functions`, `xreview`, `xreview-app-pane`, `herdr-app`,
  `codex-daemon`, `wt-message` and `provision`, none of them a file of b2; done-when 3's search
  after c covers `tests/`).
