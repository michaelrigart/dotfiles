# Instruction weight 2: the dotfiles `AGENTS.md` keeps rules, its detail moves beside the work

**Status:** Implemented (branch `chore/instruction-weight-2`, its PR against `main`)
**Date:** 2026-12-12
**Sign-off:** Michael, 2026-12-12 ("go", in the line's pane, on the spec at a2403d2). Codex approved round 4 (xr-1797095637-dd93de3f).
**Branch:** `chore/instruction-weight-2`, checkout `~/.local/share/chezmoi-chore-instruction-weight-2`
**Source:** Michael, 2026-12-12 ("see what you can do to improve. Keep our research and findings in
mind"); follows `2026-11-13-instruction-weight-design.md` (item 41 of the 2026-11-11 setup review).
**Size:** about 20 lines of non-test code, all comments (the headers of `executable_codex`,
`executable_codex-daemon` and seven gated suites); the rest is instruction text: about 45 lines
leave `AGENTS.md`, about 20 are added elsewhere. Rests on the sentence table below.
**Provisioning:** none — no machine setup changes.

## Summary

The dotfiles `AGENTS.md` loads in every dotfiles session, subagent dispatch and Codex review: 245
lines, 20,808 bytes, about 5,200 tokens (bytes ÷ 4). Much of its detail is already written where
the work happens (`./tests/run.sh --help`, the launcher's header, the suites' own headers,
`dot_config/herdr-app/AGENTS.local.md`), so this removes the second copy and leaves a pointer.
Result: at most 220 lines and 17,000 bytes (about 4,250 tokens, −18%), held by a byte cap,
because the line cap alone let the file grow 2.1 KB since 2026-11-13. No rule is lost or
weakened, and whatever binds at the moment a suite is invoked stays in the root. Michael's
choices: the four points under "Differs from the interview", and the mandate.

## Mandate

- **Goal.** Cut the dotfiles `AGENTS.md` by about a fifth by moving single-topic detail to the
  place an agent reads when it does that work, a pointer left in the root, no rule lost or
  weakened; and pin a cap that holds the size.
- **Done when.**
  1. `AGENTS.md` is at most 220 lines and 17,000 bytes, with no line wider than 100 columns
     outside table rows and fenced code; the PR shows before/after lines, bytes and tokens.
  2. `tests/agent-instructions.test.sh` fails when `AGENTS.md` passes 220 lines, 17,200 bytes or
     the width rule; each of the three passes the revert check.
  3. Every row of the sentence table holds on the final commit: a moved clause is in its home,
     a duplicate's other copy says the same, a dropped one is no rule. The plan carries the
     table at sentence level.
  4. Every existing `rules.tsv` row passes with its terms unchanged; every moved clause has a
     row on its home, and every pointer a row whose terms hold its path and its trigger.
  5. Each text under "Stays word for word" occurs whole in the branch's `AGENTS.md`, as it is
     on main apart from rewrapping.
  6. `./tests/run.sh --changed` passes; Codex's pre-merge review approves; a PR is open against
     `main`, assigned to Michael, with its merge state.
  7. The final report lists the memory notes that look stale; none is changed.
- **May touch.** This repository only: `AGENTS.md`; `tests/agent-instructions.test.sh`; `tests/fixtures/agent-instructions/rules.tsv`;
  `tests/subjects/agent-instructions.tsv`; comment lines of `tests/run.sh` and of the suites
  `zshrc`, `reconcile-agents`, `ssh-credential-inventory`, `live-deny-modes`, `live-rm-denies`,
  `live-weekly-research` and `live-codex-daemon`; comment lines of
  `dot_local/bin/executable_codex`, `dot_local/bin/executable_codex-daemon` and
  `.scripts/install-claude-managed-settings.sh`; `dot_config/herdr-app/AGENTS.local.md`; this
  spec and its plan under `docs/superpowers/`; and this line's queue notes in the vault. Not:
  the three fragments, skills, any executable line of any script, guards, hooks, settings,
  `.chezmoiignore`, other design records, memory.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A copy that the table calls a duplicate turns out to lack a clause: I add the clause to
     that home; I never drop it.
  2. A review asks for a sentence back in the root: I take it back. If the file then passes
     done-when 1, a description sentence leaves instead; a rule never does.
  3. A comment edit makes a heavy suite's subject change: the suite runs under `--changed`; I
     do not avoid the edit to save the minutes.
  4. `merge-state` reads `check first` (instruction text changed): expected, stated in the PR.

## Differs from the interview

1. **A fifth, not a quarter: 220 lines and 17,000 bytes, not 190 and 16,000.** The spec review
   showed that six paragraphs I meant to move bind when a suite is invoked, a Codex session is
   started or routing code is reviewed, so they stay. The caps are 220 lines and 17,200 bytes.
2. **Project homes stays whole.** The `wt-line` skill loads only when a line is opened; an
   agent changing `dev` or the app's picker never loads it.
3. **No nested `AGENTS.md` for herdr-app.** The app owns `~/.config/herdr-app/AGENTS.md`, and
   the source already has `dot_config/herdr-app/AGENTS.local.md`, which states most of the
   root's paragraph. The missing clauses go there; the root points at it.
4. **The runner's knobs leave the root.** The 2026-11-13 spec put the scheduling and lock text
   back at pre-merge because `tests/AGENTS.md` does not load while running. Their home is now
   the runner's own `--help`. What a run's reader needs stays: exit 75, the differing assertion
   count, never wrap it in `lockf`.

## Design

**The test for each sentence.** It stays in the root when it is a rule that binds before its
home is open (invoking a suite included), or tells a reader what a run's output means. It
leaves when the root can name the moment its home must be read, and that moment comes before
the sentence binds. Such a pointer is a rule: it names the path and the moment, and has a
`rules.tsv` row holding both. Nothing moves into an agent body (measured: Sonnet subagents
ignore rules there); the root file reaches every agent, Codex included, as project context.

**Stays word for word** (done-when 5): the introduction with "This repo is public."; Never
commit a secret; the `.chezmoiignore` allowlist; edit in a `wt` checkout and the preview
commands; the fragments bullet with "nothing private goes in them"; main stays clean; a line
ends with its PR and no agent merges; the provisioning rule, "running it for real … is
Michael's" and `forge-protection.sh check`; the pre-push hook; weekly-research; project homes;
the launcher's "attach … or refuse (`--no-daemon` is the escape)" sentence; Troubleshooting;
the Checks line and command block; the gating paragraph; the `git-pre-push-hook` and
`forge-protection` notes; the `live-write-boundary` sibling paragraph; never run the four
`live-*` suites unsandboxed; control for sandbox mode; never brace expansion, with which suite
takes an argument; passed/total; Reading a run; the `tests/AGENTS.md` pointer.

### Sentence table

`dup` = the home already says it and the root's copy goes; `move` = the text is added to the
home; `drop` = explanation, no rule.

| # | Root text (lines on main) | Verdict | Home | When the home is read |
|---|---|---|---|---|
| 1 | shell snapshot omits `_` functions, public ones reload (29–31) | dup | `dot_config/zsh/functions`, the `functions-reload` comment | editing that file, the only place the rule is applied |
| 2 | herdr-app: `create_` seed, `add --create`, the `michael-*` mods come from `respaces` (35–38) | dup | `dot_config/herdr-app/AGENTS.local.md` | root pointer: before a `chezmoi add` or `re-add` whose scope includes `~/.config/herdr-app`, or a change under `dot_config/herdr-app/` |
| 3 | herdr-app: plain `add` makes it fully managed, `re-add` skips it; edit `.json.tmpl` in the source; the suites; `patch-mod` checks skip or fail (36–40) | move | same | same |
| 4 | `.scripts` helper inventory (66–67) | drop | Layout and the directory | — |
| 5 | managed-settings installer: what it installs, refuses `managed-settings.d` (75–77) | dup | the script's header | agents only run its suite; the safety sentence stays in the root |
| 7 | `zshenv` puts `~/.local/bin` in front after `brew shellenv`; `tests/zshenv.test.sh` pins it (96–98) | move | header of `executable_codex` | root pointer: before changing the launcher, `codex-daemon` or the PATH order in `zshenv` |
| 8 | daemon would update itself outside Homebrew; `update` leaves launchd's daemon running (100–101) | move | header of `executable_codex-daemon`, at `update` | same |
| 9 | `RUN_JOBS` default, buffered output in name order, `# test-serial`, `# test-slow` (146–152) | dup | `tests/run.sh` header | root pointer: `./tests/run.sh --help` before setting a knob or marking a suite |
| 10 | `xreview-packet` F7 example; "no suite carries it today"; `jq` timings (148–154) | drop | — | — |
| 11 | runner picks a non-shim `jq`, exits 2 without one or below 1.8.1 (153–154) | dup | `tests/run.sh` header; the runner prints the reason when it exits | `--help`; the exit's own line |
| 12 | lock path, `RUN_SH_LOCK`, what a waiting runner prints, non-integer exits 2, `RUN_SH_LOCKED` (156–162) | dup | `tests/run.sh` header; the waiting runner prints who holds the lock | `--help`; the wait's own line |
| 13 | heavy row: which files count as a subject, "committed or not", "whenever it cannot tell" (178) | dup | `tests/run.sh` header | `--help` |
| 14 | per-suite "Why" cells of the gated table (179–185) | dup, missing clauses move | the suite's header comment | root pointer: before any command that runs a gated suite (its exact name, `--all`, or the file itself), read its header |
| 15 | cold cache and `xreview-guard-cli`: the list of suites (220–226) | dup | each suite's `INCONCLUSIVE:` line names the cause and the next step | the run's own output |

**What the root keeps of each.** (2–3) "chezmoi manages only Michael's files in
`~/.config/herdr-app`" and the pointer. (5) only `configure.sh` runs it, never `chezmoi apply`,
and the safety sentence. (7–8) the launcher shadows Homebrew's `codex`; interactive starts attach or refuse;
`codex-daemon real-bin`, never `command -v codex`; Michael re-runs `codex-daemon update` after every `brew upgrade
codex`, when no review is active, then the canary; the pointer. (9–13) suites run in parallel
and `RUN_JOBS=1` is sequential; the verdicts are the same either way though a load-sensitive
count can differ; one runner per machine, a waiting one says who holds the lock;
`RUN_SH_LOCK_WAIT` and exit 75 with no suite run; never wrap it in `lockf`; the pointer.
(15) an `INCONCLUSIVE:` exit 2 from a cold external cache, a CLI upgrade that changed the
gated commands or a missing CLI is not a regression; the line under the `????` row names the
cause and the next step.

**The gated table (14)** becomes one row per requirement. Each row keeps its suites, what they
need, what running them costs or does, and when to run them:

| Needs | Suites | What and when |
|---|---|---|
| `heavy` | the four, with their timings | `--changed` before every pre-merge review; all four by name after a tool upgrade, with the command |
| unsandboxed | `reconcile-agents`, `ssh-credential-inventory`, `zshrc` | sandboxed, each exits 2 (INCONCLUSIVE), not green |
| unsandboxed + model | `live-deny-modes`, `live-rm-denies`, `live-weekly-research` | spend model calls, each capped; `claude` writes under `~/.claude`; after each Claude Code upgrade |
| unsandboxed + the Herdr app + clean daemon | `live-codex-daemon` | drives the real daemon and a scratch app tab; from a terminal of the app after `chezmoi apply`, when no review is active |
| **fresh session after `chezmoi apply`, and SANDBOXED** | the four `live-*` boundary suites | they measure the sandbox |

What leaves is per-suite explanation (how many runs, which modes, which syscall the sandbox
denies). `run.sh` strips the comment from a `# test-requires:` line before printing a skip, so
the skip line is no trigger: the root's read-the-header pointer is.

## Testing

- **Caps** (`agent-instructions`): `AGENTS.md` at most 220 lines and 17,200 bytes; no line over
  100 columns outside rows starting with `|` and fenced blocks. The fragments bullet
  gains one sentence after its last, naming these caps; its text on main stays whole before it.
- **`rules.tsv`:** no existing row changes. New rows: one per `move` clause on its home (rows
  3, 7, 8, 14); one per `dup` home for the clause the root no longer states (rows 1, 2, 5, 9,
  11, 12, 13); one per pointer (rows 2, 7, 9, 14) whose terms are the path and every moment
  the pointer names (`add` and `re-add`; an exact name, `--all` and the file itself); the kept
  rules of 7–8; and safety rows for "This repo is public.",
  "Never commit a secret", "stays on a clean `main`" and "running it for real", which have
  none today.
- **Stays word for word:** a check in the plan takes each listed text from `origin/main`,
  whitespace-collapsed, and finds it as one unbroken run in the branch's file, collapsed the
  same way; it fails when a word of any of them is removed or changed.
- **Triggers:** for each pointer the plan names the entry point of each agent kind (a Claude
  session, a subagent, Codex) and shows the root sentence it reads there.
- **Pre-merge:** `./tests/run.sh --changed`, heavy lines quoted; the report gives lines, bytes
  and tokens for `AGENTS.md` and each file that grew, measured on the final commit.

## Rejected

- Compressing sentences in place (the 2026-11-13 spec's reason stands).
- A skill for weekly-research or for running tests: its description would load in every
  session of every repository.
- Path-scoped `.claude/rules/`: Codex does not read them.
- Moving the gated-suite requirements, or anything that binds when a suite is invoked, out of
  the root; moving project homes to the `wt-line` skill; moving Troubleshooting to `README.md`.

## Out of scope

The three fragments (capped, trimmed twice); skills; memory (reported only); other
repositories' `AGENTS.md`.

## Decisions made without you

1. **More leaves the root than the sentence table listed** (2026-12-12, at plan review).
   - **What came up.** Codex's plan review measured the root text the plan prescribed at about
     17,900 bytes; done-when 1 allows 17,000. Built by script from main, it was 17,971 bytes and
     231 lines.
   - **Options.** (a) End the run on an unmet done-when. (b) Cut text under "Stays word for
     word". (c) Cut further among text that is neither protected nor a rule, and shorten each
     pointer to its path and its moment.
   - **Taken: (c),** the only one that meets the signed done-when and touches no protected text
     and no rule. The draft then measures 218 lines and 16,844 bytes, with every protected text
     found whole. The table gains these rows:

     | # | Root text (lines on main) | Verdict | Home |
     |---|---|---|---|
     | 17 | Layout entries `.chezmoiignore`, `.chezmoiexternal.toml`, `.chezmoitemplates/agents/`, `.scripts/`, `tests/`, `private_dot_ssh/`, `docs/superpowers/` (121–125, 128, 130) | dup | the Rules bullets on the allowlist and the ignored paths, the skills, the fragments, `.scripts/`, `tests/` and secrets; that `docs/superpowers/` holds tracked design records is in the global instructions' Design records table, which every agent loads. "(never deployed)" is dropped: chezmoi never deploys `.chezmoitemplates`. The other five entries stay |
     | 18 | heavy row: "skipped by default for their length", "An exact name or `--all` runs one regardless" (178) | dup | the gating paragraph above the table and the command block |
     | 19 | model row: "each capped by `--max-budget-usd`", "`claude` writes session state under `~/.claude`, which the sandbox denies" (183–185) | dup; the cap moves to `live-deny-modes` and `live-rm-denies`, the session-state clause to `live-weekly-research`, whose header lacks it | the three suites' headers (row 14) |
     | 20 | lock: "again each minute" (158) | dup | `tests/run.sh` header |

     Each pointer names its path and its moments and no summary of the home. The gated-suite
     pointer also names `--changed` and `--changed=<ref>`, which lift a heavy suite's gate. Row
     15's kept sentence is the one this spec already gives under "What the root keeps".
   - **To reverse.** Restore those lines from main's `AGENTS.md` and raise the two caps in
     `tests/agent-instructions.test.sh` and in the fragments bullet by what they add.

2. **The cap checks are executable lines of `tests/agent-instructions.test.sh`** (2026-12-12, at
   plan review).
   - **What came up.** "May touch" names `tests/agent-instructions.test.sh` whole, and done-when
     2 requires it to fail past the caps; the same bullet's "Not:" list says "any executable
     line of any script". Read literally, the two cannot both hold.
   - **Options.** (a) Read "any script" as covering the test file, so done-when 2 cannot be
     met. (b) Read the specific grant as governing for that one file: the scripts whose
     comment lines alone may change are the ones the bullet lists as "comment lines of".
   - **Taken: (b).** Done-when 2 is signed and can only be met by changing that file's checks,
     and the bullet names the file without the "comment lines of" limit it puts on every
     script it means to restrict. The executable change is confined to replacing the one
     246-line check with the line, byte and width checks. No executable line of any other
     file changes.
   - **To reverse.** Restore the 246-line check from main; the caps then hold only as text in
     the fragments bullet.

3. **Row 15 keeps the az extension case** (2026-12-12, at plan review).
   - **What came up.** "What the root keeps" above shortens row 15's sentence to "a missing
     CLI". Main says "when a CLI, or the az extension directory, is missing": `xreview-guard-cli`
     also exits 2 with `az` installed and its extension directory gone.
   - **Options.** (a) Follow the shorthand, on the reading that a missing extension is a
     missing CLI. (b) Keep main's clause.
   - **Taken: (b).** With `az` installed, a reader would not take "a missing CLI" to cover its
     extension, and would read that exit 2 as a regression. The kept sentence reads "from a
     missing CLI or az extension directory". It costs 26 bytes, inside done-when 1.
   - **To reverse.** Drop "or az extension directory" from the sentence and from the
     `a-inconclusive` row's term.
