# Plan: instruction weight 2

**Spec:** `docs/superpowers/specs/2026-12-12-instruction-weight-2-design.md` (one increment), signed
at `5374679`.
**Checkout:** `~/.local/share/chezmoi-chore-instruction-weight-2`, branch
`chore/instruction-weight-2`.
**Status:** In progress

The line's own session does all three tasks: they are small and each builds on the last. Focused
run: `./tests/run.sh agent-instructions`, plus the suites a task names; `./tests/run.sh --changed`
after Task 3. Read `tests/AGENTS.md` first; suites are executed, never prefixed. Only comment
lines change in any script, and no executable line.

**Constraints, all tasks (from the spec):** no rule lost or weakened; a clause a home lacks is
added to that home, never dropped; every text under the spec's "Stays word for word" survives as
one unbroken run; no existing `rules.tsv` row changes; nothing outside the spec's "May touch".

**`rules.tsv` on a script.** The suite's block parser treats every `# …` comment line as a block
of its own, so a row on a script holds its anchor and all its terms on one physical line.

## Review focus

1. A pointer that names one entry point and misses another (`re-add`, `--all`, direct
   execution): each pointer row's terms hold every moment (Task 2).
2. A protected text that loses a word in a rewrap: the word-for-word check (Task 3).
3. A wide line hidden in a table row or code fence passing the width rule by accident, or a
   prose line escaping it: the width check's revert check uses a prose line (Task 2).
4. A home sentence deleted later while the root no longer states it: one row per home (Task 1).
5. A stale clause carried into a home unverified: `zshrc`'s "SIGURG" (Task 1, dropped).

## Sentence table

Root lines are main's. `dup` quotes the home's sentence; `move` gives the text added.

| # | Root sentence | Verdict | Home sentence or added text |
|---|---|---|---|
| 1 | "(Claude Code's shell snapshot omits every function whose name starts with a single `_`, so each public function … reloads the file when it is missing)" (29–31) | dup | `dot_config/zsh/functions:115–118`: "Claude Code's shell snapshot keeps only functions whose names do not start with a single "_" … Each public function calls this when its first helper is missing" |
| 2a | "`settings.json` is a `create_` seed (the app writes it): `add --create` brings a live change back" (35–36) | dup | `AGENTS.local.md`: "**`settings.json`** is a `create_` seed: chezmoi writes it only when it is missing, and the app owns it after that. To bring a live change back … `add --create`" |
| 2b | "`mods/michael-{spaces,menu,new-menu,tabs}` come from `bin/respaces`, never added" (37–38) | dup | `AGENTS.local.md`: "are clones of Herdr's … `bin/respaces` makes them again … Never edit them or add them to the repository" |
| 3a | "plain `add` (file or tree) makes it fully managed, `re-add` skips it" (36–37) | move | appended to the `settings.json` bullet: "A plain `add` (of the file or of a tree that holds it) makes it fully managed, and `re-add` skips it." |
| 3b | "Edit `.json.tmpl` files in the source (`add` asks to drop the template)" (38–39) | move | new bullet: "**`keys.json` and `programs.json`** are `.json.tmpl` templates: edit them in the source (`chezmoi add` asks to drop the template)." |
| 3c | "Suites: `tests/herdr-app*.test.sh`; `patch-mod` checks skip without the app, fail after an update moves a patched line" (39–40) | move | new bullet: "**Suites:** `tests/herdr-app*.test.sh` in the repository; the `patch-mod` checks skip without the app and fail after an update moves a patched line." |
| 4 | "(`provision.sh`, `configure.sh`, `reconcile-agents.sh`, `machine-check.sh`, `load-launchagents.sh`, `preflight-ssh-agent.sh`)" (66–67) | drop | an inventory; Layout names the directory, and `ls` is current where this list was not pinned |
| 5 | "installs the Claude Code mods lock into `/Library/Application Support/ClaudeCode/` and refuses a `managed-settings.d` beside it" (75–77) | dup | the script's header, lines 2–7: "Installs the Claude Code managed mods lock … as /Library/Application Support/ClaudeCode/managed-settings.json … a managed-settings.d beside it is always refused" |
| 7 | "because `zshenv` puts `~/.local/bin` in front of Homebrew after `brew shellenv` (which prepends); `tests/zshenv.test.sh` pins the order" (96–98) | move | `executable_codex` header, after "shadows the Homebrew binary": "zshenv puts ~/.local/bin in front of Homebrew after `brew shellenv` (which prepends);" / "tests/zshenv.test.sh pins the order." |
| 8 | "The daemon would update itself outside Homebrew, so it is pinned to the CLI's package with `codex-daemon update`, which leaves launchd's daemon running" (100–101) | move | `executable_codex-daemon` header, under the `update` line: "The daemon would update itself outside Homebrew, so `update` pins it to the CLI's package," / "and leaves launchd's daemon running." |
| 9 | "default: half the online CPUs, at least 2"; "Output is buffered and printed in name order"; the `# test-serial` and `# test-slow` sentences (146–152) | dup | `tests/run.sh:26–37` |
| 10 | "(`xreview-packet` F7 slices a 20,000-file case into 8 or 9)"; "(no suite carries it today)"; "(about 6 ms a call, against about 90 ms through the shim)" | drop | an example, a point-in-time fact, a measurement; the rule each explains stays or is in `run.sh` |
| 11 | "gives its suites the first `jq` on `PATH` that is not a mise shim … exits 2 before any suite when there is none or it is older than 1.8.1" (153–154) | dup | `tests/run.sh:51–53`, and the runner's own stderr line at exit |
| 12 | "`lockf` on `/tmp/claude-$(id -u)/tests-run.lock`, `RUN_SH_LOCK` overrides the path"; "(arguments, checkout, minutes held) … and once it has the lock how long it waited (`run.sh: waited 9 min …`)"; "a value that is not a non-negative integer exits 2"; "A nested runner sees `RUN_SH_LOCKED=1` and does not lock again" (156–162) | dup | `tests/run.sh:39–49` |
| 13 | heavy row: "(its file in `tests/subjects/`, its own file, `tests/run.sh`)", "committed or not" (178) | dup | `tests/run.sh:61–67` |
| 14a | `reconcile-agents`: "writes temp dirs and an XDG config dir; sandboxed, mktemp is denied and it exits 2" | dup | its `# test-requires:` line |
| 14b | `ssh-credential-inventory`: "the `Read(~/.ssh/**)` deny blocks enumeration; it then exits 2 (INCONCLUSIVE) rather than green" | dup | its header and `# test-requires:` line |
| 14c | `zshrc`: "drives a real zsh on a pseudo-terminal (Alt-k and SIGURG), and the sandbox has no pty devices" | dup; "SIGURG" dropped | its header ("Starts an interactive zsh on a pseudo-terminal … Alt-k"); neither the suite nor `dot_zshrc` mentions SIGURG any more |
| 14d | `live-deny-modes`: "four modes and a control, each capped by `--max-budget-usd`" | dup; cap moves | header names the four modes and the control; added under them: "Each run is capped by --max-budget-usd." |
| 14e | `live-rm-denies`: "about 24 runs when no retry is needed, each capped …; a run the model did not send faithfully is retried once … throwaway copies of the rm deny roots under `~/.cache`" | dup | its header (lines 3–34 and 56); a clause Task 1 finds missing is added there |
| 14f | `live-weekly-research`: "a few cents of model calls on the … `sandbox-exec` profile and network proxy, and a `sandbox-exec` cannot start inside the sandbox" | dup | its header and `# test-requires:` line ("spends two haiku calls", "budget 0.5") |
| 15 | cold cache: "`codex-config`, `claude-settings`, `live-feedback-skill` and `git-pre-push-hook` exit 2 with an `INCONCLUSIVE:` line and the warm-up command" (220–222) | dup | each suite's own `INCONCLUSIVE:` line, which carries the warm-up command |

## The root's new text

Each replaces the named lines of main; everything else in the file is unchanged but for
rewrapping the prose lines over 100 columns (16, 20, 23, 93, 147, 167).

- **29–32:** "The zsh wrapper reaches agent shells too: off main it refuses previews, and on main
  its clone into `~/.cache` hits a sandbox denial."
- **35–40:** "chezmoi manages only Michael's files in `~/.config/herdr-app` (the allowlist). Before
  a `chezmoi add` or `re-add` whose scope includes that folder, or a change under
  `dot_config/herdr-app/`, read `dot_config/herdr-app/AGENTS.local.md`: `settings.json` is a seed
  that a plain `add` would make fully managed."
- **45–52:** the bullet on main, then: "`AGENTS.md` itself stays within 220 lines and 17,200 bytes,
  pinned there too."
- **66–67:** "`.scripts/` are ad-hoc helpers; outside provisioning, Michael runs them with …"
- **75–77:** "`install-claude-managed-settings.sh` (the Claude Code mods lock): only `configure.sh`
  runs it, never `chezmoi apply`; running it for real …"
- **96–102:** "`~/.local/bin/codex` is a launcher that shadows Homebrew's `codex`. Interactive
  starts attach to the launchd-started daemon or refuse (`--no-daemon` is the escape). Anything
  needing the real binary uses `codex-daemon real-bin`, never `command -v codex`. Michael re-runs
  `codex-daemon update` after every `brew upgrade codex`, when no review is active, then runs the
  `live-codex-daemon` canary. Before changing the launcher, `codex-daemon` or the `PATH` order in
  `zshenv`, read the headers of `dot_local/bin/executable_codex` and `executable_codex-daemon`."
- **146–154:** "Suites run in parallel (`RUN_JOBS`; an explicit `RUN_JOBS=1` is honoured and
  restores sequential order). The verdicts are the same either way; a load-sensitive suite's
  assertion count can differ. Before setting a knob or marking a suite (`# test-serial`,
  `# test-slow`), read `./tests/run.sh --help`: it holds the scheduling, the lock and the `jq`
  the runner picks."
- **156–162:** "**The runner locks itself:** one per machine. A runner that has to wait prints on
  stderr who holds the lock, again each minute. `RUN_SH_LOCK_WAIT=<seconds>` bounds the wait (`0`
  does not wait): past it the runner prints `giving up`, runs no suite, prints no totals and exits
  75. Never wrap it in `lockf` yourself."
- **176–186:** the table keeps its header and its last row (the four boundary suites) and the
  `live-codex-daemon` row as on main. The heavy row loses only row 13's two clauses. Rows 179–181
  become "| `reconcile-agents`, `ssh-credential-inventory`, `zshrc` | unsandboxed | sandboxed,
  each exits 2 (INCONCLUSIVE) rather than green |". Rows 183–185 become "| `live-deny-modes`,
  `live-rm-denies`, `live-weekly-research` | unsandboxed + model | spend model calls, each capped
  by a budget, and `claude` writes session state under `~/.claude`, which the sandbox denies. Run
  after each Claude Code upgrade |". After the table: "Before any command that runs a gated
  suite (its exact name, `--all`, or the file itself), read the suite's header: it says what the
  suite spends, writes and measures."
- **220–226:** "An `INCONCLUSIVE:` exit 2 is not a regression when it comes from a cold external
  cache (after adding or bumping an external, before the warm-up), from a glab, gh or az upgrade
  that changed the commands or the `api` flags the pre-merge gate was measured against
  (`xreview-guard-cli`), or from a missing CLI or az extension directory. `run.sh` shows the line
  under the suite's `????` row: it names the cause and the next step."

## Task 1: the homes hold every clause

**Depends on:** none.
**Files:** `dot_config/herdr-app/AGENTS.local.md`, `dot_local/bin/executable_codex`,
`dot_local/bin/executable_codex-daemon`, `tests/live-deny-modes.test.sh` (and `live-rm-denies` if
a clause of 14e is missing), `tests/fixtures/agent-instructions/rules.tsv`,
`tests/subjects/agent-instructions.tsv`.

- [ ] Add one `rules.tsv` row per home sentence of the table (safety `no`), ids `h-…`: rows
  1, 2a, 2b, 3a, 3b, 3c, 5, 7 (two lines), 8 (two lines), 9 (`RUN_JOBS at a time`, the
  `# test-serial` line, the `# test-slow` line), 11, 12 (`RUN_SH_LOCK (default`, the non-integer
  line), 13, 14a–14f. Add a subject-map row (`<file>`, its language, `-`) for each file the rows
  name that the map lacks.
- [ ] Run `./tests/run.sh agent-instructions`: the rows for 3a, 3b, 3c, 7, 8 and 14d fail
  (their text is not there yet); every other new row passes, which is the `dup` evidence.
  A `dup` row that fails means the home lacks the clause: add it (spec decision 1).
- [ ] Add the `move` texts of the table. Run `agent-instructions`, `herdr-app`,
  `codex-launcher`, `codex-daemon`, `missing-subject`: all pass.
- [ ] Commit: "Homes hold the detail AGENTS.md repeats".

## Task 2: the root, its caps and its pointers

**Depends on:** Task 1 (the pointers name homes that must already hold the text).
**Files:** `AGENTS.md`, `tests/agent-instructions.test.sh`,
`tests/fixtures/agent-instructions/rules.tsv`.

- [ ] In `agent-instructions.test.sh` replace the 246-line check with three: at most 220 lines;
  at most 17,200 bytes (`wc -c`); no line over 100 columns outside lines starting with `|` and
  fenced blocks (an `awk` that toggles on a line starting with three backticks).
- [ ] Add `rules.tsv` rows on `AGENTS.md`. Safety `yes`: `a-public` (anchor `**This repo is
  public.**`), `a-secret` (`**Never commit a secret.**`; terms: "Every secret is a template",
  "`git diff --cached`", "must print nothing", "never whole"), `a-main-clean` ("stays on a clean
  `main`"; "never switched, never edited in place", "Check `git branch --show-current` before
  each commit"), `a-real-run` ("running it for real (sudo"; "is Michael's", "only `configure.sh`
  runs it, never `chezmoi apply`"), `a-fragments-private` ("nothing private goes in them").
  Safety `no`: `a-herdr-pointer` (anchor the `AGENTS.local.md` path; "`chezmoi add` or `re-add`",
  "whose scope includes", "a change under `dot_config/herdr-app/`"), `a-codex-rules` ("never
  `command -v codex`"; "`codex-daemon real-bin`", "attach to the launchd-started daemon or
  refuse", "`--no-daemon`", "after every `brew upgrade codex`", "when no review is active"),
  `a-codex-pointer` ("read the headers of"; "the launcher", "`PATH` order in `zshenv`", both
  paths), `a-help-pointer` ("`./tests/run.sh --help`"; "setting a knob", "marking a suite",
  "`# test-serial`", "`# test-slow`"), `a-lock` ("**The runner locks itself:**"; "exits 75",
  "Never wrap it in `lockf` yourself"), `a-gated-header` ("read the suite's header"; "its exact
  name", "`--all`", "the file itself"), `a-inconclusive` ("is not a regression when"; "cold
  external cache", "`xreview-guard-cli`", "names the cause and the next step"), `a-caps`
  ("`AGENTS.md` itself stays within"; "220 lines", "17,200 bytes").
- [ ] Run `agent-instructions`: the three cap checks and the pointer rows fail; the safety rows
  pass on main's text.
- [ ] Rewrite `AGENTS.md` as "The root's new text" says. Run `agent-instructions`: all pass.
- [ ] Revert checks, each restored after: a 221st line fails the line cap; 200 bytes appended to
  a table row fail the byte cap and not the width rule; one prose line widened to 101 columns
  fails the width rule.
- [ ] Commit: "AGENTS.md keeps rules and points at the detail".

## Task 3: evidence and finish

**Depends on:** Task 2.
**Files:** this plan, the spec (`**Status:**`).

- [ ] Word-for-word check. From `git show origin/main:AGENTS.md`, take these line ranges,
  collapse whitespace, and require each as a substring of the branch's collapsed file: 3–5, 9–18,
  19–22, 23, 24–29 (to "apply --dry-run --verbose`."), 31–34 (from "off main it refuses"), 41–44,
  45–52, 53–59, 60–65, 67–75 (from "outside provisioning"), 77–80 (from "only `configure.sh`"),
  81–83, 84–85, 86–90, 91, 92–93, 94–95, 98–99 (the "Interactive starts …" sentence), 99–100 (the
  "Anything needing …" sentence), 103–108, 109–115, 136–144, 164–167, 169–174, 182, 186, 188–192,
  194–196, 198–200, 202–205, 207–208, 210–214, 216–218, 228–235, 237–239, 243–245. Record the
  script's output here. Revert check: change one word of the secrets bullet, see it fail.
- [ ] Triggers. Record here, per pointer, the entry point of each agent kind: a Claude Code
  session and its `sp-*` subagents get the root `AGENTS.md` as project instructions, Codex loads
  it natively, so every pointer is read before the moment it names (`web-researcher` omits it
  and holds only web tools).
- [ ] Render check: `command chezmoi --source <checkout> apply --dry-run --verbose` shows only
  the three edited deployed files (`AGENTS.local.md`, `codex`, `codex-daemon`), comments only.
- [ ] `./tests/run.sh --changed`; `change-facts origin/main...HEAD`; measure lines, bytes and
  bytes ÷ 4 for `AGENTS.md` and each file that grew; record all three here.
- [ ] Final review (`sp-architect`), then set the spec to `Implemented` and this plan to
  `Complete` in the last commit, Codex's pre-merge review, push, PR against `main`.
