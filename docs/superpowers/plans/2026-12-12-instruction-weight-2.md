# Plan: instruction weight 2

**Spec:** `docs/superpowers/specs/2026-12-12-instruction-weight-2-design.md` (one increment), signed
at `0f5fd9b` (`5374679` before the rebase on `origin/main`), with decisions 1 (rows 17–20), 2 and
3 under "Decisions made without you".
**Checkout:** `~/.local/share/chezmoi-chore-instruction-weight-2`, branch
`chore/instruction-weight-2`.
**Status:** Complete (branch `chore/instruction-weight-2`, its PR against `main`); do not run again

The line's own session does all three tasks: they are small and each builds on the last. Focused
run: `./tests/run.sh agent-instructions`, plus the suites a task names; `./tests/run.sh --changed`
after Task 3. Read `tests/AGENTS.md` first; suites are executed, never prefixed. Only comment
lines change in any script; the one exception is `tests/agent-instructions.test.sh`, whose cap
checks done-when 2 requires (spec decision 2).

**Constraints, all tasks (from the spec):** no rule lost or weakened; a clause a home lacks is
added to that home, never dropped; every text under the spec's "Stays word for word" survives as
one unbroken run; no existing `rules.tsv` row changes; nothing outside the spec's "May touch".

**Measured.** The root text below was built by script from main's file: 218 lines, 16,845 bytes,
no prose line over 100 bytes, and the word-for-word check of Task 3 finds all 37 protected runs.

## Review focus

1. A pointer that names one entry point and misses another (`re-add`, `--all`, `--changed` with or
   without a changed subject, direct execution): each pointer row's terms hold every moment (Task 2).
2. A protected text that loses a word in a rewrap: the word-for-word check (Task 3).
3. A prose line escaping the width rule, or a table row tripping it: the revert check widens a
   prose line and pads a table row (Task 2).
4. A home sentence deleted later while the root no longer states it: one row per clause, on
   the line that holds it (Task 1).
5. A stale clause carried into a home unverified: `zshrc`'s "SIGURG" (dropped, row 14c).

## Sentence table

Root lines are main's. `dup` quotes the home's words on main; `move` gives the text added.

| # | Root sentence | Verdict | Home sentence or added text |
|---|---|---|---|
| 1 | "(Claude Code's shell snapshot omits every function whose name starts with a single `_`, so each public function … reloads the file when it is missing)" (29–31) | dup | `dot_config/zsh/functions:116`: "Code's shell snapshot keeps only functions whose names do not start with a single "_", so an"; `:118`: "calls this when its first helper is missing, then re-runs itself on the file's definitions." |
| 2a | "`settings.json` is a `create_` seed (the app writes it): `add --create` brings a live change back" (35–36) | dup | `AGENTS.local.md`: "**`settings.json`** is a `create_` seed: chezmoi writes it only when it is missing, and the app owns it after that. To bring a live change back … `add --create`" |
| 2b | "`mods/michael-{spaces,menu,new-menu,tabs}` come from `bin/respaces`, never added" (37–38) | dup | `AGENTS.local.md`: "are clones of Herdr's … `bin/respaces` makes them again … Never edit them or add them to the repository" |
| 3a | "plain `add` (file or tree) makes it fully managed, `re-add` skips it" (36–37) | move | appended to the `settings.json` bullet: "A plain `add` (of the file or of a tree that holds it) makes it fully managed, and `re-add` skips it." |
| 3b | "Edit `.json.tmpl` files in the source (`add` asks to drop the template)" (38–39) | move | new bullet: "**`keys.json` and `programs.json`** are `.json.tmpl` templates: edit them in the source (`chezmoi add` asks to drop the template)." |
| 3c | "Suites: `tests/herdr-app*.test.sh`; `patch-mod` checks skip without the app, fail after an update moves a patched line" (39–40) | move | new bullet: "**Suites:** `tests/herdr-app*.test.sh` in the repository; the `patch-mod` checks skip without the app and fail after an update moves a patched line." |
| 4 | the helper inventory in parentheses (66–67) | drop | an inventory no test pins; the directory is current |
| 5 | "installs the Claude Code mods lock into `/Library/Application Support/ClaudeCode/` and refuses a `managed-settings.d` beside it" (75–77) | dup | the script, line 2: "Installs the Claude Code managed mods lock"; line 3: "as /Library/Application Support/ClaudeCode/managed-settings.json"; line 6: "a managed-settings.d beside it is always" (refused) |
| 7 | "because `zshenv` puts `~/.local/bin` in front of Homebrew after `brew shellenv` (which prepends); `tests/zshenv.test.sh` pins the order" (96–98) | move | `executable_codex` header, two comment lines after "shadows the Homebrew binary": "zshenv puts ~/.local/bin in front of Homebrew after `brew shellenv` (which prepends);" and "tests/zshenv.test.sh pins the order." |
| 8 | "The daemon would update itself outside Homebrew, so it is pinned to the CLI's package with `codex-daemon update`, which leaves launchd's daemon running" (100–101) | move | `executable_codex-daemon` header, two comment lines under the `update` usage: "The daemon would update itself outside Homebrew, so `update` pins it to the CLI's package," and "and leaves launchd's daemon running." |
| 9 | "default: half the online CPUs, at least 2"; "Output is buffered and printed in name order"; the `# test-serial` and `# test-slow` sentences (146–152) | dup | `tests/run.sh:26–37` |
| 10 | the F7 example; "(no suite carries it today)"; the `jq` timings | drop | an example, a point-in-time fact, a measurement |
| 11 | the `jq` sentence (153–154) | dup | `tests/run.sh:51–53`, and the runner's stderr line when it exits 2 |
| 12, 20 | the lock path and `RUN_SH_LOCK`; what a waiting runner prints, "again each minute", how long it waited; the non-integer exit 2; `RUN_SH_LOCKED=1` (156–162) | dup | `tests/run.sh:39–49` |
| 13, 18 | heavy row: which files are a subject, "committed or not"; "skipped by default for their length"; "An exact name or `--all` runs one regardless" (178) | dup | `tests/run.sh:61–66`; the root's gating paragraph ("are skipped by default", "only an exact suite name lifts it") and command block (`--all`: "heavy ones included") |
| 14a | `reconcile-agents`' cell | dup | its `# test-requires:` line |
| 14b | `ssh-credential-inventory`'s cell | dup | its `# test-requires:` line |
| 14c | `zshrc`'s cell | dup; "SIGURG" dropped | header: "Starts an interactive zsh on a pseudo-terminal"; `# test-requires:` line: "the sandbox has no pty devices". Neither the suite nor `dot_zshrc` mentions SIGURG |
| 14d, 19 | `live-deny-modes`' cell | dup; the cap moves | header lines 2–7 (the four modes, the control run, the `# test-requires:` line); added comment line: "Each run of this suite is capped by --max-budget-usd." |
| 14e, 19 | `live-rm-denies`' cell | dup; the cap and "retried once" move | header lines 2, 7–11 (the throwaway roots), 32–34 ("even after its retry"), 56–57 ("about 24 haiku runs"); added comment line: "Each run of this suite is capped by --max-budget-usd, and an unfaithful run is retried once." |
| 14f, 19 | `live-weekly-research`'s cell | dup; the session-state clause moves | `# test-requires:` line: "sandbox-exec cannot start inside the sandbox; spends two haiku calls"; header: "haiku, budget"; added comment line under the `# test-requires:` line: "claude also writes session state under ~/.claude, which the sandbox denies." |
| 15 | cold cache: the list of suites, "and the warm-up command" (220–222) | dup | each suite's own `INCONCLUSIVE:` line, which carries the warm-up command |
| 17 | seven Layout entries (121–125, 128, 130) | dup | the Rules bullets, as spec decision 1 names them; `docs/superpowers/` as tracked design records: the global instructions' Design records table |

## The root's new text

Each item replaces exactly the quoted span of main; text before and after the span stays.
Then every prose paragraph and bullet is rewrapped at 100 bytes (table rows, fenced blocks and
headings are left alone), which covers main's wide lines 16, 20, 23, 93, 147, 167, 211, 213.

1. From " (Claude Code's shell snapshot" through "when it is missing)" (29–31): deleted, so the
   sentence reads "The zsh wrapper reaches agent shells too: off main it refuses previews, …".
2. From "`settings.json` is a `create_` seed" through "moves a patched line." (35–40): "Before a
   `chezmoi add` or `re-add` whose scope includes that folder, or a change under
   `dot_config/herdr-app/`, and when a `herdr-app` suite fails, read
   `dot_config/herdr-app/AGENTS.local.md`."
3. After "pins all three, and the renders." (52): "`AGENTS.md` itself stays within 220 lines and
   17,200 bytes, pinned there too."
4. From " (`provision.sh`," through "`preflight-ssh-agent.sh`)" (66–67): deleted.
5. From " installs the Claude Code mods lock" through "beside it;" (75–77): " (the Claude Code
   mods lock):".
6. From ", because `zshenv` puts" through "pins the order." (96–98): ".".
7. From "The daemon would update itself" through "canary." (100–102): "Michael re-runs
   `codex-daemon update` after every `brew upgrade codex`, when no review is active, then runs
   the `live-codex-daemon` canary. Before changing the launcher, `codex-daemon` or the `PATH`
   order in `zshenv`, read the headers of `dot_local/bin/executable_codex` and
   `executable_codex-daemon`."
8. The paragraph 146–154: "Suites run in parallel (`RUN_JOBS`; an explicit `RUN_JOBS=1` restores
   sequential order). The verdicts are the same either way; a load-sensitive suite's assertion
   count can differ. Before setting a knob or marking a suite (`# test-serial`, `# test-slow`),
   read `./tests/run.sh --help`."
9. The paragraph 156–162: "**The runner locks itself:** one per machine. A runner that has to
   wait prints on stderr who holds the lock. `RUN_SH_LOCK_WAIT=<seconds>` bounds the wait (`0`
   does not wait): past it the runner prints `giving up`, runs no suite, prints no totals and
   exits 75. Never wrap it in `lockf` yourself."
10. Row 178: the three spans of rows 13 and 18 are deleted; it then reads "… | Before every
    pre-merge review run `./tests/run.sh --changed`: it runs each one whose subject changed
    against main, and runs it whenever it cannot tell. After a tool upgrade …".
11. Rows 179–181: "| `reconcile-agents`, `ssh-credential-inventory`, `zshrc` | unsandboxed |
    sandboxed, each exits 2 rather than green |".
12. Rows 183–185: "| `live-deny-modes`, `live-rm-denies`, `live-weekly-research` | unsandboxed +
    model | spend model calls. Run after each Claude Code upgrade |".
13. After the table, a new paragraph: "Before any command that runs a gated suite (its exact
    name, `--all`, `--changed` or `--changed=<ref>`, or the file itself), read the suite's
    header." Under `--changed` that is every heavy suite, since the runner also runs one when
    it cannot tell.
14. The paragraph 220–226: "An `INCONCLUSIVE:` exit 2 from a cold external cache, from a CLI
    upgrade that changed what `xreview-guard-cli` pins, or from a missing CLI or az extension
    directory is not a regression: the line `run.sh` shows under the suite's `????` row names the cause,
    and for a cold cache the warm-up command."
15. Layout lines 121–125, 128 and 130 are deleted.

## Task 1: the homes hold every clause

**Depends on:** none.
**Files:** `dot_config/herdr-app/AGENTS.local.md`, `dot_local/bin/executable_codex`,
`dot_local/bin/executable_codex-daemon`, `tests/live-deny-modes.test.sh`,
`tests/live-rm-denies.test.sh`, `tests/live-weekly-research.test.sh`,
`tests/fixtures/agent-instructions/rules.tsv`,
`tests/subjects/agent-instructions.tsv`.

**The pinning rule.** A fixture row holds a clause only if the clause is among its terms, so
no row here pins a phrase: every row's terms are whole sentences or whole lines.

- **A passage of a script.** The suite's block parser reads every `# …` comment line as a block
  of its own, so a passage gets one row per comment line: the anchor and the one term are both
  the whole line, without its leading `#`. The parser unescapes `\;` in terms only, so the
  anchor is the raw line and a `;` is written `\;` in the term alone. One exception:
  `tests/run.sh:51–52` hold the `jq` timing the spec drops (row 10), so line 51 is pinned up to
  ", because" and line 52 from "With none" on. A word changed anywhere in
  the passage fails a row. Each line occurs once in its file (asserted when the rows are
  generated). Ids are `<prefix>-<n>`, numbered down the passage.
- **A Markdown block.** One row; its terms are every sentence of the block, whole.

All rows are safety `no`. Passages already on main (`dup`), 73 rows:

| Prefix | File | Lines on main | Holds |
|---|---|---|---|
| `h-functions` | `dot_config/zsh/functions` | 115–118 | row 1 |
| `h-installer` | `.scripts/install-claude-managed-settings.sh` | 2–3, 5–7 (4 is the usage line) | row 5 |
| `h-run-sched` | `tests/run.sh` | 26–37 | rows 9, 10's rules |
| `h-run-lock` | `tests/run.sh` | 39–49 | rows 12, 20 |
| `h-run-jq` | `tests/run.sh` | 51–53 | row 11 |
| `h-run-changed` | `tests/run.sh` | 61–67 | row 13 |
| `h-req-reconcile` | `tests/reconcile-agents.test.sh` | 6 | row 14a |
| `h-req-ssh` | `tests/ssh-credential-inventory.test.sh` | 6–10, 13 | row 14b |
| `h-req-zshrc` | `tests/zshrc.test.sh` | 4, 24, 26 | row 14c |
| `h-req-deny-modes` | `tests/live-deny-modes.test.sh` | 2–7 | rows 14d, 19 |
| `h-req-rm-denies` | `tests/live-rm-denies.test.sh` | 2, 7–11, 32–34, 56–57 | rows 14e, 19 |
| `h-req-weekly` | `tests/live-weekly-research.test.sh` | 2, 14–15 | rows 14f, 19 |

Added comment lines (`move`), one row each, anchor and term the whole line:

| id | File | The line |
|---|---|---|
| `h-codex-order-1` | `dot_local/bin/executable_codex` | ``zshenv puts ~/.local/bin in front of Homebrew after `brew shellenv` (which prepends);`` |
| `h-codex-order-2` | same | `tests/zshenv.test.sh pins the order.` |
| `h-daemon-update-1` | `dot_local/bin/executable_codex-daemon` | ``The daemon would update itself outside Homebrew, so `update` pins it to the CLI's package,`` |
| `h-daemon-update-2` | same | `and leaves launchd's daemon running.` |
| `h-deny-modes-cap` | `tests/live-deny-modes.test.sh` | ``Each `claude -p` call of this suite is capped by its own --max-budget-usd.`` |
| `h-rm-denies-cap` | `tests/live-rm-denies.test.sh` | ``Each `claude -p` call of this suite is capped by its own --max-budget-usd.`` |
| `h-rm-denies-retry` | same (on main, line 48) | `A run that is not faithful is rebuilt over a fresh tree and run once more (haiku sometimes` |
| `h-weekly-state` | `tests/live-weekly-research.test.sh` | `claude also writes session state under ~/.claude, which the sandbox denies.` |

Markdown blocks, in `dot_config/herdr-app/AGENTS.local.md` unless named:

| id | Anchor | Terms: every sentence of |
|---|---|---|
| `h-herdr-seed` | ``is a `create_` seed`` | the `settings.json` bullet on main, then the sentence of row 3a |
| `h-herdr-mods` | `are clones of Herdr's` | the `mods/michael-*` bullet on main |
| `h-herdr-tmpl` | `asks to drop the template` | the bullet of row 3b |
| `h-herdr-suites` | `` `tests/herdr-app*.test.sh` `` | the bullet of row 3c |
| `h-design-records` | `` `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md` `` in `.chezmoitemplates/agents/global.md` | the table row: `the approved design`, `yes` |

- [ ] Rebase the branch on `origin/main` (it holds only records so far); confirm main's
  `AGENTS.md` is still the one this plan's line ranges refer to (`git diff 1861159 origin/main
  -- AGENTS.md` is empty), or re-derive them.
- [ ] Generate the passage rows with a script that reads each range, asserts every line is a
  comment that occurs once in its file, and prints the row; add them, the added-line rows and
  the Markdown rows, and a subject-map row (`<file>`, its language as the other maps give it,
  `-`) for each file above that `tests/subjects/agent-instructions.tsv` lacks.
- [ ] Run `./tests/run.sh agent-instructions`: the 73 passage rows, `h-herdr-mods` and
  `h-design-records` pass on main's text, which is the `dup` evidence; the seven added-line
  rows, `h-herdr-seed` (on row 3a's sentence), `h-herdr-tmpl` and `h-herdr-suites` fail. A
  passage row that fails means the plan misread main: stop and correct the range.
- [ ] Add the `move` texts. Run `agent-instructions`, `herdr-app`, `codex-launcher`,
  `codex-daemon`, `missing-subject`: all pass.
- [ ] Commit: "Homes hold the detail AGENTS.md repeats".

## Task 2: the root, its caps and its pointers

**Depends on:** Task 1 (the pointers name homes that must already hold the text).
**Files:** `AGENTS.md`, `tests/agent-instructions.test.sh`,
`tests/fixtures/agent-instructions/rules.tsv`.

- [ ] In `agent-instructions.test.sh` replace the 246-line check with three: at most 220 lines;
  at most 17,200 bytes (`wc -c`); no line over 100 (awk `length`, as for `global.md`) outside
  lines starting with `|` and fenced blocks (toggled by a line starting with three backticks).
- [ ] Add these rows on `AGENTS.md`. By the pinning rule, each row's terms are every sentence
  named, whole, as it stands in the new file (for a protected block, as on main):

| id | Safety | Anchor | Terms: every sentence of |
|---|---|---|---|
| `a-public` | yes | `**This repo is public.**` | the introduction (main 3–5) |
| `a-secret` | yes | `**Never commit a secret.**` | the bullet (main 9–18), the `jq 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN)'` filter and the `apply --dry-run` clause included |
| `a-main-clean` | yes | ``stays on a clean `main` `` | the bullet (main 53–59) |
| `a-real-run` | yes | `running it for real (sudo` | the installer sentence as rewritten, and the `forge-protection.sh check` sentence |
| `a-fragments-private` | yes | `nothing private goes in them` | "Edit a fragment; …" and "This repo is public: nothing private goes in them." |
| `a-herdr-pointer` | no | `` `dot_config/herdr-app/AGENTS.local.md` `` | both sentences of the bullet |
| `a-codex-rules` | no | ``never `command -v codex` `` | the bullet's first four sentences |
| `a-codex-pointer` | no | `read the headers of` | the bullet's last sentence |
| `a-help-pointer` | no | `` `./tests/run.sh --help` `` | all three sentences of the paragraph |
| `a-lock` | no | `**The runner locks itself:**` | all four sentences of the paragraph |
| `a-gated-header` | no | `read the suite's header` | the sentence |
| `a-inconclusive` | no | `is not a regression: the line` | the sentence |
| `a-caps` | no | `` `AGENTS.md` itself stays within`` | the sentence |

- [ ] Run `agent-instructions`: the three cap checks fail, and so do six pointer rows
  (`a-herdr-pointer`, `a-codex-pointer`, `a-help-pointer`, `a-gated-header`, `a-inconclusive`,
  `a-caps`); `a-real-run` fails too, on the rewritten installer sentence. The other four safety rows
  pass on main's text, and so do `a-lock` and `a-codex-rules` once their terms are cut to the
  sentences main shares with the new text (the rest join after the rewrite). Revert check for
  each safety row, after the rewrite: change one word in each of two different sentences in
  turn, see the row fail each time, restore. For `a-secret` three: `.env.GITLAB_TOKEN`,
  `apply --dry-run` (the same sentence, both redactions), and "must print nothing".
- [ ] Rewrite `AGENTS.md` as "The root's new text" says. Run `agent-instructions`: all pass;
  `wc -l -c AGENTS.md` is at most 220 and 17,000.
- [ ] Revert checks, each restored after: blank lines appended up to 221 lines fail the line
  cap only; a table row padded until the file is exactly 17,201 bytes fails the byte cap only;
  one prose line widened to 101 fails the width rule only.
- [ ] Commit: "AGENTS.md keeps rules and points at the detail".

## Task 3: evidence and finish

**Depends on:** Task 2.
**Files:** this plan, the spec (`**Status:**`).

- [ ] Word-for-word check. From `git show origin/main:AGENTS.md`, take these line ranges,
  collapse whitespace, and require each as a substring of the branch's collapsed file: 3–5, 9–18,
  19–22, 23, 24–29 (to "apply --dry-run --verbose`."), 31–34 (from "off main it refuses"), 41–44,
  45–52, 53–59, 60–65, 67–75 (from "outside provisioning" to "holds it."), 77–80 (from "only
  `configure.sh`"), 81–83, 84–85, 86–90, 91, 92–93, 94–95, 98–99 (the "Interactive starts …"
  sentence), 99–100 (the "Anything needing …" sentence), 103–108, 109–115, 136–144, 164–167,
  169–174, 182, 186, 188–192, 194–196, 198–200, 202–205, 207–208, 210–214, 216–218, 228–235,
  237–239, 243–245. Record the output here. Revert check: change one word of the secrets
  bullet, see it fail, restore it.
- [ ] Triggers. Record here, per pointer, the entry point of each agent kind: a Claude Code
  session and its `sp-*` subagents get the root `AGENTS.md` as project instructions, Codex loads
  it natively, so every pointer is read before the moment it names (`web-researcher` omits it
  and holds only web tools).
- [ ] Render check, with the branch rebased on `origin/main` (Task 1 starts with that
  rebase, so both renders share a base): `command chezmoi --source <checkout> apply --dry-run
  --verbose`, filtered as the root's secrets rule says, differs from the main checkout's render
  only in three files:
  `~/.local/bin/codex` and `~/.local/bin/codex-daemon` by the comment lines of rows 7 and 8, and
  `~/.config/herdr-app/AGENTS.local.md` by the Markdown of rows 3a–3c.
- [ ] Final review (`sp-architect`) and its fixes; then the last commit sets the spec to
  `Implemented` and this plan to `Complete`, with the two records above in it.
- [ ] On that commit: `./tests/run.sh --changed`; `change-facts origin/main...HEAD`; lines,
  bytes and bytes ÷ 4 on main and on the branch for `AGENTS.md` and each file that grew. These
  go in the PR and the final report, not in a later commit. Then Codex's pre-merge review; a
  fix round repeats this step on its last commit; push.
- [ ] The PR: against `main`, assigned to Michael, its body carrying the before/after table
  (lines, bytes, tokens), "Decisions made without you" and the `merge-state` output; check the
  assignee and the base with `gh pr view`.
- [ ] The final report lists the memory notes that look stale, read from the memory index and
  checked against the repository; none is edited.

## Evidence (Task 3)

- **Task 1, red then green.** With the rows added and no text moved, `agent-instructions` read
  408/418: the 73 passage rows, `h-herdr-mods` and `h-design-records` passed on main's text, and
  exactly the seven added-line rows, `h-herdr-seed`, `h-herdr-tmpl` and `h-herdr-suites` failed.
  After the text: `agent-instructions` 418/418, `herdr-app` 904/904, `codex-launcher` 116/116,
  `codex-daemon` 89/89, `missing-subject` 77/77.
- **Task 2, red then green.** Before the rewrite `agent-instructions` read 421/433: the three
  caps failed (245 lines, 20,808 bytes, line 16 too wide), and so did the six pointer rows,
  `a-real-run`, `a-lock` and `a-codex-rules`. The last two carry their whole paragraph as one
  term, which is stricter than the cut-down terms this plan allowed, so they fail before the
  rewrite too. After it: 433/433.
- **Revert checks.** 221 lines fails the line cap only; a table row padded to 17,201 bytes fails
  the byte cap only; one prose line at 101 fails the width rule only. Each safety row fails on a
  one-word change in each of two sentences: `a-secret` on `.env.GITLAB_TOKEN`, on the
  `apply --dry-run` clause and on "must print nothing"; `a-public`, `a-main-clean`, `a-real-run`
  and `a-fragments-private` on two each. The file was restored byte for byte after each.
- **Word for word.** `protected runs: 37  missing: 0` against `origin/main` (`c094edf`). With
  "Every secret is a template" changed to "a file", the check reports `MISSING 9-18` and
  exits 1.
- **Triggers.** A Claude Code session and its `sp-*` subagents receive the root `AGENTS.md` as
  project instructions at start; Codex loads it natively. So each of the four pointers
  (herdr-app, the launcher, `./tests/run.sh --help`, a gated suite's header) is read before the
  moment it names. `web-researcher` omits project instructions and holds only web tools, so it
  can reach none of those moments.
- **Render.** `command chezmoi --source <checkout> cat` against the main checkout's render
  (`c094edf`): `~/.local/bin/codex` gains three comment lines, `~/.local/bin/codex-daemon` two,
  `~/.config/herdr-app/AGENTS.local.md` the six Markdown lines of rows 3a–3c. No other path the
  branch changes is deployed, and no non-comment line of a script changed.
- **`change-facts origin/main...HEAD`** on the final head: code 5 lines (+5 −0), against an
  estimate of 20; test 123 (+122 −1, the 246-line check replaced); no dependency or CI workflow
  lines.
- **Measured on the final text.** `AGENTS.md`: 218 lines, 16,866 bytes (main: 245, 20,808).
- **Final review (`sp-architect`, on `cfadd7b`): changes, three fixed.** (1) The subject-map row
  for `dot_config/herdr-app/AGENTS.local.md` said `prose` where `tests/subjects/herdr-app.tsv`
  says `data`, and `.scripts/test-audit/audit.py` refuses two languages for one file: now
  `data`. (2) The herdr-app pointer gained a moment, "when a `herdr-app` suite fails", since the
  `patch-mod` clause that explains such a failure moved. (3) The merged unsandboxed row reads "each exits 2 rather than green":
  `reconcile-agents` prints no `INCONCLUSIVE:` line.
  Ruling: no code — the gated-suite pointer keeps `--changed` and `--changed=<ref>` — cost:
  decision 1 added them because a heavy suite runs under `--changed`, and its header is where
  a moved clause would be looked for.
  Ruling: no code — the spec's Size line says "seven gated suites", three changed — style: an
  estimate, kept as signed.
- **Codex pre-merge round 1 (`xr-1797099513-6e2ecafa`): three minor findings, all fixed.** The
  width check tracks the opening fence's character and length (a `~~~` block is exempt, and a
  three-backtick line inside a four-backtick block no longer ends it). The budget notes say the
  cap is per `claude -p` call. The row on the installer's usage line is gone (72 passage rows).
- **Codex pre-merge round 2 (`xr-1797099865-b858dce5`): one minor finding, fixed.** A fence
  marker may be indented by up to three spaces, opening or closing, as CommonMark allows.
- **Claude whole-range review on `3c85e06` (`sp-architect`): changes, fixed.** The merged
  INCONCLUSIVE sentence promised "the next step" for a missing CLI or az extension, where main
  promised only the warm-up command for a cold cache: it now reads "names the cause, and for a
  cold cache the warm-up command". The retry note added to `live-rm-denies` repeated its header
  (line 48 on main), so it is gone and a row pins the header's line.
  Ruling: no code — the spec's sentence table, row 4, still names Layout as a home of the helper
  inventory — style: decision 1 records that Layout's `.scripts/` entry left.
