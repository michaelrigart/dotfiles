# Plan: instruction weight 2

**Spec:** `docs/superpowers/specs/2026-12-12-instruction-weight-2-design.md` (one increment), signed
at `5374679`, with decisions 1 (rows 17–20) and 2 under "Decisions made without you".
**Checkout:** `~/.local/share/chezmoi-chore-instruction-weight-2`, branch
`chore/instruction-weight-2`.
**Status:** In progress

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
| 14d, 19 | `live-deny-modes`' cell | dup; the cap moves | header: "default, auto, acceptEdits and", "A control run"; `# test-requires:` line; added comment line: "Each run is capped by --max-budget-usd." |
| 14e, 19 | `live-rm-denies`' cell | dup; the cap moves | header line 56: "about 24 haiku runs when no retry is needed"; "even after its retry"; `# test-requires:` line; added comment line: "Each run is capped by --max-budget-usd." |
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
   `dot_config/herdr-app/`, read `dot_config/herdr-app/AGENTS.local.md`."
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
    sandboxed, each exits 2 (INCONCLUSIVE) rather than green |".
12. Rows 183–185: "| `live-deny-modes`, `live-rm-denies`, `live-weekly-research` | unsandboxed +
    model | spend model calls. Run after each Claude Code upgrade |".
13. After the table, a new paragraph: "Before any command that runs a gated suite (its exact
    name, `--all`, `--changed` or `--changed=<ref>`, or the file itself), read the suite's
    header." Under `--changed` that is every heavy suite, since the runner also runs one when
    it cannot tell.
14. The paragraph 220–226: "An `INCONCLUSIVE:` exit 2 from a cold external cache, from a CLI
    upgrade that changed what `xreview-guard-cli` pins, or from a missing CLI or az extension
    directory is not a regression: the line `run.sh` shows under the suite's `????` row names the cause and the
    next step."
15. Layout lines 121–125, 128 and 130 are deleted.

## Task 1: the homes hold every clause

**Depends on:** none.
**Files:** `dot_config/herdr-app/AGENTS.local.md`, `dot_local/bin/executable_codex`,
`dot_local/bin/executable_codex-daemon`, `tests/live-deny-modes.test.sh`,
`tests/live-rm-denies.test.sh`, `tests/live-weekly-research.test.sh`,
`tests/fixtures/agent-instructions/rules.tsv`,
`tests/subjects/agent-instructions.tsv`.

The suite's block parser reads every `# …` comment line as a block of its own, so a row on a
script holds its anchor and its terms on one physical line; a clause on another line gets its
own row. Each anchor below occurs once in its file on main (checked with `rg -c -F`), or is the
`move` text. For a row on a script the term is the whole comment line (a `;` in it is written
`\;` in the fixture), so no word of the line can change unseen. All rows are safety `no`.

| id | File | Anchor | Terms |
|---|---|---|---|
| `h-snapshot` | `dot_config/zsh/functions` | `shell snapshot keeps only functions` | `Code's shell snapshot keeps only functions whose names do not start with a single "_", so an` |
| `h-snapshot-reload` | same | `calls this when its first helper is missing` | `calls this when its first helper is missing, then re-runs itself on the file's definitions.` |
| `h-herdr-seed` | `dot_config/herdr-app/AGENTS.local.md` | ``is a `create_` seed`` | `chezmoi writes it only when it is missing`; `the app owns it after that`; `add --create`; `makes it fully managed`; `` `re-add` skips it`` |
| `h-herdr-mods` | same | `are clones of Herdr's` | `` `bin/respaces` ``; `Never edit them or add them to the repository` |
| `h-herdr-tmpl` | same | `asks to drop the template` | `` `keys.json` and `programs.json` ``; `edit them in the source` |
| `h-herdr-suites` | same | `` `tests/herdr-app*.test.sh` `` | `skip without the app`; `fail after an update moves a patched line` |
| `h-installer-lock` | `.scripts/install-claude-managed-settings.sh` | `Installs the Claude Code managed mods lock` | `Installs the Claude Code managed mods lock (claude-managed-settings.json, beside this` |
| `h-installer-target` | same | `as /Library/Application Support/ClaudeCode/managed-settings.json` | `script) as /Library/Application Support/ClaudeCode/managed-settings.json.` |
| `h-installer-d` | same | `a managed-settings.d beside it is always` | `an unsafe directory above it is never fixed, and a managed-settings.d beside it is always` |
| `h-installer-refused` | same | `refused. Writes use sudo.` | `refused. Writes use sudo.` |
| `h-codex-order` | `dot_local/bin/executable_codex` | `in front of Homebrew after` | `` zshenv puts ~/.local/bin in front of Homebrew after `brew shellenv` (which prepends); `` |
| `h-codex-order-pin` | same | `tests/zshenv.test.sh pins the order` | `tests/zshenv.test.sh pins the order.` |
| `h-daemon-pin` | `dot_local/bin/executable_codex-daemon` | `would update itself outside Homebrew` | `` The daemon would update itself outside Homebrew, so `update` pins it to the CLI's package, `` |
| `h-daemon-running` | same | `leaves launchd's daemon running` | `and leaves launchd's daemon running.` |
| `h-run-jobs` | `tests/run.sh` | `RUN_JOBS at a time` | `Suites run concurrently, RUN_JOBS at a time (default: half the online CPUs, at least 2;` |
| `h-run-order` | same | `output is buffered and printed in name order` | `output is buffered and printed in name order, so the verdicts are the same either way (a` |
| `h-run-serial` | same | ``carries a `# test-serial` line`` | `` machine (timing assertions, fixed ports, shared state) carries a `# test-serial` line and `` |
| `h-run-serial-alone` | same | `runs alone after the parallel ones` | `runs alone after the parallel ones; so does every suite gated on a condition other than` |
| `h-run-slow` | same | ``A suite marked `# test-slow` is dispatched ahead`` | `` A suite marked `# test-slow` is dispatched ahead of the unmarked ones in the parallel phase (a `` |
| `h-run-slow-heavy` | same | `one too, when a run selects it` | `` `heavy` one too, when a run selects it), so a long one does not start last; the marked ones go `` |
| `h-run-slow-longest` | same | `longest first, by the first integer in the marker's comment` | `` longest first, by the first integer in the marker's comment (`# test-slow  # 508 s on ...`; none `` |
| `h-run-slow-ties` | same | `counts as 0), ties by name` | `counts as 0), ties by name. The marker orders dispatch only, and a serial suite, or one gated on` |
| `h-run-slow-unaffected` | same | ``something other than `heavy`, is unaffected`` | `` something other than `heavy`, is unaffected. `` |
| `h-run-lock` | same | `RUN_SH_LOCK (default` | `RUN_SH_LOCK (default /tmp/claude-$(id -u)/tests-run.lock). The runner that holds it writes` |
| `h-run-wait` | same | `that has to wait prints at once, and then each minute, who holds the lock` | `that has to wait prints at once, and then each minute, who holds the lock and for how` |
| `h-run-waited` | same | `once it has the lock, how long it waited` | `long, and, once it has the lock, how long it waited. The record is advisory: without a` |
| `h-run-integer` | same | `A value that is not a non-negative integer exits 2` | `unset, it waits without bound. A value that is not a non-negative integer exits 2.` |
| `h-run-nested` | same | `an invocation that sees it does not` | `The runner exports RUN_SH_LOCKED=1 to its suites, and an invocation that sees it does not` |
| `h-run-jq` | same | `first jq on PATH that is not a mise shim` | `Suites get the first jq on PATH that is not a mise shim, linked first on their PATH, because` |
| `h-run-jq-floor` | same | `one older than 1.8.1` | `an inactive mise shim costs about 90 ms a call. With none, or one older than 1.8.1 or whose` |
| `h-run-jq-exit` | same | `exits 2 before any suite` | `--version does not parse, the runner prints one line on stderr and exits 2 before any suite.` |
| `h-run-subjects` | same | `files of tests/subjects/<suite>.tsv (one` | `` files of tests/subjects/<suite>.tsv (one `file<TAB>lang<TAB>role` row per file) in the working `` |
| `h-run-own-file` | same | `tree or at the merge base, its own file and tests/run.sh` | `tree or at the merge base, its own file and tests/run.sh.` |
| `h-run-tree` | same | `the working tree against the merge base` | `<ref> (default main) and HEAD, that is the working tree against the merge base (so a change` |
| `h-req-reconcile` | `tests/reconcile-agents.test.sh` | `sandboxed, mktemp is denied (exit 2)` | `test-requires: unsandboxed  # writes temp dirs and an XDG config dir; sandboxed, mktemp is denied (exit 2)` |
| `h-req-ssh` | `tests/ssh-credential-inventory.test.sh` | `it exits 2 (INCONCLUSIVE), not green` | `test-requires: unsandboxed  # the Read(~/.ssh/**) deny blocks enumeration; it exits 2 (INCONCLUSIVE), not green` |
| `h-req-zshrc` | `tests/zshrc.test.sh` | `the sandbox has no pty devices` | `test-requires: unsandboxed  # opens a pseudo-terminal; the sandbox has no pty devices` |
| `h-req-deny-modes` | `tests/live-deny-modes.test.sh` | `test-requires: unsandboxed, model` | `test-requires: unsandboxed, model  # spends model calls; claude writes session state under ~/.claude, which the sandbox denies` |
| `h-deny-modes-modes` | same | `holds in every permission mode: default, auto, acceptEdits and` | `Canary that a deny rule holds in every permission mode: default, auto, acceptEdits and` |
| `h-deny-modes-control` | same | `A control run` | `with an overlay that allows Bash(touch:*) and denies Bash(touch ./deny-canary*). A control run` |
| `h-deny-modes-cap` | same | `Each run is capped by --max-budget-usd.` | `Each run is capped by --max-budget-usd.` |
| `h-req-rm-denies` | `tests/live-rm-denies.test.sh` | `test-requires: unsandboxed, model` | `test-requires: unsandboxed, model  # spends haiku calls, and claude writes session state under ~/.claude, which the sandbox denies` |
| `h-rm-denies-runs` | same | `about 24 haiku runs when no retry is needed` | `Run after each Claude Code upgrade; about 24 haiku runs when no retry is needed (the control` |
| `h-rm-denies-faithful` | same | `a run that was not faithful` | `INCONCLUSIVE  anything else: a run that was not faithful (the model rewrote the command, ran` |
| `h-rm-denies-retry` | same | `even after its retry` | `another one, or a denial named another command) even after its retry, a BARE` |
| `h-rm-denies-throwaway` | same | `with HOME set to a throwaway` | `star in a rule is a literal star. It renders the real rules with HOME set to a throwaway` |
| `h-rm-denies-cap` | same | `Each run is capped by --max-budget-usd.` | `Each run is capped by --max-budget-usd.` |
| `h-req-weekly` | `tests/live-weekly-research.test.sh` | `sandbox-exec cannot start inside the sandbox` | `test-requires: unsandboxed, model  # sandbox-exec cannot start inside the sandbox; spends two haiku calls` |
| `h-weekly-state` | same | `claude also writes session state under ~/.claude` | `claude also writes session state under ~/.claude, which the sandbox denies.` |
| `h-design-records` | `.chezmoitemplates/agents/global.md` | `` `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md` `` | `the approved design`; `yes` |

- [ ] Rebase the branch on `origin/main` (it holds only records so far); confirm main's
  `AGENTS.md` is still the one this plan's line ranges refer to (`git diff 1861159 origin/main
  -- AGENTS.md` is empty), or re-derive them.
- [ ] Add the rows, and a subject-map row (`<file>`, its language as the other maps give it,
  `-`) for each file above that `tests/subjects/agent-instructions.tsv` lacks.
- [ ] Run `./tests/run.sh agent-instructions`: exactly the rows on `move` text fail
  (`h-herdr-seed` on its two new terms, `h-herdr-tmpl`, `h-herdr-suites`, `h-codex-order`,
  `h-codex-order-pin`, `h-daemon-pin`, `h-daemon-running`, `h-deny-modes-cap`,
  `h-rm-denies-cap`, `h-weekly-state`); every other new row passes on main's text, which is the `dup` evidence. A
  `dup` row that fails means the home lacks the clause: add it there (spec decision 1 of the
  mandate's list).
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
- [ ] Add these rows on `AGENTS.md`:

| id | Safety | Anchor | Terms |
|---|---|---|---|
| `a-public` | yes | `**This repo is public.**` | `This repo is public`; `Canonical agent context for every agent` |
| `a-secret` | yes | `**Never commit a secret.**` | `Every secret is a template`; `` `git diff --cached` ``; `must print nothing`; `never whole` |
| `a-main-clean` | yes | ``stays on a clean `main` `` | `never switched, never edited in place`; ``Check `git branch --show-current` before each commit`` |
| `a-real-run` | yes | `running it for real (sudo` | `is Michael's: agents use its suite`; ``only `configure.sh` runs it, never `chezmoi apply` `` |
| `a-fragments-private` | yes | `nothing private goes in them` | `This repo is public: nothing private goes in them` |
| `a-herdr-pointer` | no | `` `dot_config/herdr-app/AGENTS.local.md` `` | ``Before a `chezmoi add` or `re-add` whose scope includes that folder``; ``or a change under `dot_config/herdr-app/` `` |
| `a-codex-rules` | no | ``never `command -v codex` `` | `` `codex-daemon real-bin` ``; `attach to the launchd-started daemon or refuse`; `` `--no-daemon` ``; ``after every `brew upgrade codex`, when no review is active`` |
| `a-codex-pointer` | no | `read the headers of` | ``Before changing the launcher, `codex-daemon` or the `PATH` order in `zshenv` ``; `` `dot_local/bin/executable_codex` and `executable_codex-daemon` `` |
| `a-help-pointer` | no | `` `./tests/run.sh --help` `` | ``Before setting a knob or marking a suite (`# test-serial`, `# test-slow`)`` |
| `a-lock` | no | `**The runner locks itself:**` | `exits 75`; `runs no suite`; ``Never wrap it in `lockf` yourself`` |
| `a-gated-header` | no | `read the suite's header` | `its exact name`; `` `--all` ``; `` `--changed` or `--changed=<ref>`, or the file itself`` |
| `a-inconclusive` | no | `is not a regression: the line` | `cold external cache`; `` `xreview-guard-cli` ``; `a missing CLI or az extension directory`; `names the cause and the next step` |
| `a-caps` | no | `` `AGENTS.md` itself stays within`` | `220 lines and 17,200 bytes` |

- [ ] Run `agent-instructions`: the three cap checks fail, and so do six rows
  (`a-herdr-pointer`, `a-codex-pointer`, `a-help-pointer`, `a-gated-header`, `a-inconclusive`,
  `a-caps`); the five safety rows, `a-lock` and `a-codex-rules` pass on main's text. For those
  seven, the revert check: cut one term's words from `AGENTS.md`, see the row fail, restore.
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
