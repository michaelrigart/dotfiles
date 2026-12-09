# Human-facing workflow Implementation Plan

> **Completed 2026-12-09** on `feat/human-facing-workflow` (PR #92): all six tasks are on the branch;
> do not run it again.

> **For agentic workers:** run by its controller with the `plan-run` skill, which overrides
> superpowers' subagent-driven-development. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** MR and PR bodies follow the template with plain closing fields; `merge-state` names no
tool; an outage PR opens as a draft; Viu More cards are started and linked; `mandate end` checks
the queue note; nothing is listed as open for Michael without a live check; lines never report to
their opener.

**Architecture:** four small tool changes (`merge-state`, `xreview-guard.py` with the ledger's
reason text, `mandate`, `wt-message`), each with its suite, and the instruction text in
`global.md`, `claude-code.md` and five skills, pinned in `rules.tsv`.

**Tech Stack:** Python 3.9 (`/usr/bin/python3 -I`; `merge-state`, the guard and the ledger), bash
(`mandate`), zsh (`wt-message`), bash test suites, the `agent-instructions` pin suite.

**Spec:** `docs/superpowers/specs/2026-12-08-human-facing-workflow-design.md`, signed at
`f91d425b2af15e1f8b51bfc54098aec06b7e4392`. Every rule below comes from its Design section.

## Global Constraints

- Touch only the spec's `May touch`. Never edit `dot_config/herdr-app/`, `wt`, the settings
  template or `wt-message`'s file checks: those belong to the sibling spec.
- Read `AGENTS.md` and `tests/AGENTS.md` first. Run suites as `./tests/x.test.sh` or
  `./tests/run.sh <exact name>`, never through `bash`. Run only the suites for what you changed,
  never the full suite. Do not commit: the controller commits each task.
- Every new or changed assertion passes the revert check. Deleting an assertion needs a reason in
  your report.
- `global.md` stays within 150 lines, `claude-code.md` within 50, the `cross-review` skill within
  304 (`tests/xreview-skill.test.sh`). Text is wrapped at 100 columns.
- The repository is public: no client name, no Basecamp project name, no real project-home pair.
- Never reword a sentence that holds an anchor of `.scripts/test-audit/pinned-rules.tsv`
  (`.scripts/` is outside May touch); the audit matches across wraps, so rewrapping is fine. The
  pinned-anchor check, after an instruction edit, must print exactly
  `p168 p170 p172 p174 p176 p178 p188 p195 p196 p198 p199 p201 p215 p217 p228 p230 p231 p232
  p233 p236 p237 p238 p240 p261 p263 p314 p318 p353 p355 p357 p359` (the set at the base):

  ```
  /usr/bin/python3 -I - . <<'PY' | tr '\n' ' '
  import sys; sys.path.insert(0, sys.argv[1] + "/.scripts/test-audit"); import rules
  for l in open(sys.argv[1] + "/.scripts/test-audit/pinned-rules.tsv"):
      f = l.rstrip("\n").split("\t")
      if len(f) > 2 and any(k in f[1] for k in ("agents/global.md", "agents/claude-code.md", "cross-review")) \
         and rules.anchor_found(open(sys.argv[1] + "/" + f[1]).read(), f[2]): print(f[0])
  PY
  ```

## Batches

1. Tasks 1, 3, 4, 5 (no shared file or suite).
2. Task 2 (`hook-path` and `xreview-skill` load the guard beside Tasks 1 and 5's files).
3. Task 6 (`rules.tsv`, after Task 5).

The sibling spec's line was opened from the signed commit once this plan was committed (spec
decision 6): `~/.local/share/chezmoi-feat-wt-lines-herdr-status`, briefed, not followed.

## Review Focus

1. The outage gate opens for exactly the same changes as before; only the title test became a
   draft test (Task 2).
2. `mandate end` never refuses because of a note it cannot read, and never for `paused` (Task 3).
3. No instruction text still tells a line to report to its opener, still asks for the title
   marker, or still puts the merge state above the template or rulings in the PR (Tasks 5, 6).

---

### Task 1: `merge-state` prints plain words, `Checked` on stderr

**Depends on:** none. Merge tooling: task review.

**Files:** Modify `dot_local/bin/executable_merge-state`; test `tests/merge-state.test.sh`;
suites `merge-state`, `hook-path`.

- [ ] Fact labels on the Merge line (`conditions()`): `Codex pre-merge none` → `pre-merge review
  missing`; `Claude review none` → `final review missing`; `Claude review not of the head` →
  `final review not of the head`. The stderr detail lines may keep their wording.
- [ ] Stdout holds `**Merge:** …` and, only when there are items, `**Check by hand:**` with its
  items as today. `**Check by hand:** nothing` is no longer printed.
- [ ] The `**Checked:** …` line, built exactly as today, is written to stderr, as the first
  stderr line, before the `merge-state: <detail>` lines. Stdout is still written and flushed
  first; a stderr failure still never changes the exit status.
- [ ] `--help` (`CONDITIONS`) says the Checked line goes to stderr and uses the new labels.
- [ ] Tests: each relabelled fact; `Check by hand` absent when there are no items; `Checked` on
  stderr only, unchanged in content; and a sweep: for every case whose `--check`, `--hold`,
  `--boundary` and paths hold none of them, stdout contains none of `Codex`, `Claude`, `xr-`.
  Update the existing expectations that read `Checked` from stdout. `chk` (about 58 call sites)
  asserts that stderr is exactly one `merge-state:` line per fact and nothing else, and the
  all-clear case that stderr is empty: change them to expect stderr line 1 to be the
  `**Checked:** …` line, then exactly the fact lines; all-clear expects stderr to be exactly the
  `Checked` line. Never relax them to "anything else allowed".

### Task 2: the outage gate wants a draft, not a title marker

**Depends on:** none. Safety boundary: task review.

**Files:** Modify `dot_claude/xreview-guard.py`, `dot_claude/xreview-ledger.py` (the reason text
only); test `tests/xreview-guard.test.sh`, `tests/xreview-ledger.test.sh`; suites
`xreview-guard`, `xreview-ledger`, `xreview-packet`, `hook-path`, `xreview-skill`.

- [ ] `check()` keeps its signature's role: the creation callers pass a predicate that says
  whether the command opens a draft; the outage opening (`unavailable` set by `decide`) passes
  only when it returns true. Nothing else about `check()` or `decide` changes.
- [ ] gh: the draft spellings are `-d` and `--draft`; exactly one occurrence across both, bare
  (no value). glab: exactly one bare `--draft`, and no `--wip`. az: exactly one `--draft`, bare
  or with the value `true` (case-insensitive). Any other count or value (`--draft=false`,
  `-d --draft`, `--draft --draft`) is not a draft. gh's `-e`/`--editor` stays denied in this
  path. Remove `NO_CODEX` and the title predicate; replace `NEEDS_MARKER` with a message that
  says creation passes only as a draft, with one draft flag given once, and points at the
  `cross-review` skill's "Codex out of usage".
- [ ] Ledger reason text (`xreview-ledger.py` around the `unavailable` branch): "…so gh pr create,
  glab mr create and az repos pr create pass only as a draft, and no merge does".
- [ ] Tests: convert section AA (`tests/xreview-guard.test.sh:1618-1720`), never drop a case:
  swap `--title '$MK x'` for `--draft` in AA1, AA7-AA10 and AA12; AA8 becomes a REST create
  with `draft=true`, still denied; AA10 asserts the new message is absent. With a recorded
  outage, allowed: gh `--draft`, gh `-d`, glab `--draft`, az `--draft`, az `--draft true`.
  Denied with the new message, per forge: gh: no flag, `--draft=false`, `-d --draft`,
  `--editor --draft`, a `[no Codex review]` title alone; glab: no flag, `-d <desc>` with no
  `--draft` (glab's `-d` is `--description`), `--draft=false`, `--draft --draft`, `--wip`; az:
  no flag, `--draft false`, `--draft=false`, `--draft --draft`, `--draft yes`. Without an
  outage, a draft is denied as before. Update `xreview-ledger` case M1b to the new reason.

### Task 3: `mandate end` checks the line's queue note

**Depends on:** none. Guard-adjacent (the stop-guard's marker): task review.

**Files:** Modify `dot_local/bin/executable_mandate`; test `tests/mandate.test.sh`; suites
`mandate`, `mandate-stop-guard`.

- [ ] For `end pr`, `end no-pr` and `end blocked` only, before the marker is written: the queue
  folder is `$QUEUE_DIR`, default `$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/MSB/Queue`.
  No folder: print `mandate: no queue folder at <dir>; the queue note was not checked` and go on.
- [ ] For each `*.md` in it, read the YAML front matter (between the first two `---` lines):
  `Line` and `State`, each a double-quoted or bare value. A file that cannot be read: print
  `mandate: cannot read the queue note <name>; skipped` and go on. `Line` resolves to this
  checkout when, after a leading `~` becomes `$HOME` and a trailing `/` is dropped, it equals
  the checkout's root as `mandate` already finds it, or that root's physical path.
- [ ] Any such note whose `State` is `doing` or `todo`: refuse (exit 1, marker unchanged) with
  `mandate: the queue note <name> for this checkout still says <state>: set it to done or
  waiting-on-michael first; if it is the work item's own note, empty its Line instead (each line
  keeps its own note)`.
- [ ] `end paused`, `start` and `status` never read the folder.
- [ ] Tests with a `QUEUE_DIR` fixture: `doing` refuses `end pr`, and `todo` refuses `end
  no-pr` and `end blocked`, each leaving the marker active; `done` and `waiting-on-michael`
  pass; another checkout's `doing` note passes; a `~/…` `Line` matches; an unreadable note
  (mode 000) passes with its message; no folder passes with its message; `end paused` with a
  `doing` note passes; a `doing` note with an empty `Line` passes; the refusal names both
  remedies.

### Task 4: a brief's notification carries no return address

**Depends on:** none

**Files:** Modify `dot_local/bin/executable_wt-message`; test `tests/wt-message.test.sh`; suite
`wt-message`.

- [ ] A brief's notification becomes `: driver brief <id> is in the file <dest> - read it and
  follow it`. The return-address code (`return_to`, the hostname and `HC_TERMINAL_ID` checks)
  goes, since nothing uses it. The header comment says a report's return address is written in
  the brief file by the opener (a scout's).
- [ ] Tests: the brief notification has no `report to`; a brief no longer needs
  `HC_TERMINAL_ID`. The three `refuses_with … HC_TERMINAL_ID` cases and the "holds the return
  address" case are replaced by these. The machine-name section (`:203-214`, a brief from
  `Bad Name` or `''` refused) becomes "a brief from any machine name goes through", and the
  `this=`/INCONCLUSIVE hostname guard at `:16-17` goes. Say so in your report.

### Task 5: `global.md`, `claude-code.md` and the `merge-request` skill

**Depends on:** none. Instruction text: task review.

**Files:** Modify `.chezmoitemplates/agents/global.md`, `.chezmoitemplates/agents/claude-code.md`,
`dot_agents/skills/merge-request/SKILL.md`; pins `tests/fixtures/agent-instructions/rules.tsv`;
suites `agent-instructions`, `agent-skills`, and the pinned-anchor check (Global Constraints).

- [ ] `global.md`, How to work: the first bullet becomes the writing rule: text a person reads
  (MRs, PRs, issues, cards, queue notes, reports, questions) is short, in plain words, and holds
  only what the reader needs to decide or act, answer first; in text others can read, no tool is
  named as the work's author or reviewer and no review id or nonce appears; a tool the change is
  about is named as usual.
- [ ] `global.md`: Rulings are recorded in the final report, not the MR. Finishing: every MR and
  PR "carries" its merge state (the `merge-request` skill). Reporting: before listing anything as
  open for Michael (a step, a cleanup, an owed review), check its live state and leave out what
  is done. Stay within 150 lines by shortening other bullets without changing their meaning,
  only in lines that are no pinned anchor (p201, the no-attribution sentence, is one).
- [ ] `claude-code.md`, Liveness: drop "(a `wt` line: only tell Michael)"; say a `wt` line is
  never awaited: it talks to Michael in its own pane.
- [ ] `merge-request`: the body is the template filled in its order; the content of What and why
  and Evidence goes briefly into the template's own description and verification sections; after
  the template come only `**Merge:**`, `**Check by hand:**` (merge-state's stdout, pasted
  unchanged), `**Decisions made without you:**`, `**Parked for you:**` (one line each, exact
  command), `**After merge:**`, each left out when empty; a template with a notes section takes
  them there; without a template: `## What`, `## Why`, `## How to verify`, then the fields. The
  `Checked` line (merge-state's stderr) and rulings go to the final report. The "In a run under a
  mandate" fields are those closing fields. Update the `merge-state` invocation text (stdout is
  now two fields).
- [ ] `merge-request`: the `[no Codex review]` bullet becomes the draft rule: a PR or MR opened
  while Codex is out of usage opens as a draft with exactly one draft flag (gh `--draft` or `-d`,
  glab `--draft`, az `--draft`), never gh's `--editor`; once a pre-merge round approves the head,
  `gh pr ready <n>`, GitLab MRs stay drafts, Azure: hand Michael the command; and one sentence: a
  title that still starts with the old `[no Codex review]` marker loses it when a round approves.
- [ ] `merge-request`, new bullet: in a repository under `~/Code/ViuMore/` with a row in the vault
  note `3. Areas/Viu More/Basecamp projects.md`, the template's `Story` field links the line's
  card (the `queue` skill starts it), and once the MR is open the card's description gains the
  MR link (`basecamp cards update`); no comments, no assignment notifications, no move to Done.
- [ ] `rules.tsv`: update every row whose terms these edits change (`mr-no-codex-title` and the
  merge-state rows among them) and add a row per new rule (writing rule, rulings to the report,
  live check, Liveness, body format, draft rule, Basecamp MR link). Run
  `./tests/run.sh agent-instructions agent-skills` and the pinned-anchor check.

### Task 6: `cross-review`, `autonomous-run`, `wt-line` and `queue`

**Depends on:** Task 5 (`rules.tsv`). Instruction text: task review.

**Files:** Modify `dot_claude/skills/{cross-review,autonomous-run,wt-line,queue}/SKILL.md`; pins
`tests/fixtures/agent-instructions/rules.tsv`; `tests/xreview-skill.test.sh` only where it pins
text that changes (the Rulings check at line 404); suites `agent-instructions`, `xreview-skill`,
and the pinned-anchor check.

- [ ] `cross-review`, "Codex out of usage": creation passes only as a draft (one draft flag, given
  once; never gh's `--editor`); with the PR already open, make it a draft (`gh pr ready <n>
  --undo`, `glab mr update <n> --draft`; Azure: hand Michael the command); the Merge line names
  `pre-merge review missing`; when a round approves, `gh pr ready <n>` (GitLab stays a draft;
  Azure: Michael's command); after 24 hours the draft and the merge state say what is owed.
  "Acting on findings": rulings go to the final report. "pasting its three fields" (`:251`)
  becomes "pasting its stdout". Stay within 304 lines.
- [ ] `autonomous-run`: every `[no Codex review]` reference becomes the draft (`mandate end`, Codex
  out of usage, the end of a run). Sign-off: in a Viu More repository the line starts its
  Basecamp card (the `queue` skill). The end of a run: before `mandate end`, the line's queue
  note goes to `done` (PR open) or `waiting-on-michael` (a parked step, an owed review), answered
  question notes to `done`; `mandate end` refuses while it says `doing` or `todo`. Child lines: a
  child asking its parent for a new line is the one message a child sends it. Deciding without
  Michael (`:40`): "list it at the top of the PR" becomes "list it in the PR's Decisions made
  without you field".
- [ ] `wt-line`: Opening: the opener keeps only briefing, never collects a report or watches the
  line, and ends with one sentence in its pane (the line, its machine, "follow it there").
  Briefing: the brief names no report; drop "what to report back", "The line reports back with
  `wt-message … report` …" and the notification's "report to"; a line talks to Michael in its own
  pane, keeps its queue note current and never messages its opener; an opener reads a line's
  queue note or PR only when its own next step depends on it (the next increment, a stacked
  retarget, a parent waiting on a child), never to watch it or report to Michael; two messages
  stay: a scout's report (its brief file names the return address) and a child asking its parent
  for a line; a scout's brief carries the opener's address as `$(hostname -s)/$HC_TERMINAL_ID`
  for its `wt-message <address> report <file>`. Stacking: "gives its `wt-rm` only once that
  increment has reported" becomes "once that increment's PR is open"; the retarget's "pasting its
  three fields" (`:76`) becomes "pasting its stdout". Finishing: before listing anything as open
  for Michael, check it live (`git worktree list` on that machine for a `wt-rm`, the PR's state
  for a merge, the path for a removal) and leave out what is done; the line's queue note step as
  in `autonomous-run`; "A final report is the top-level session's report to Michael or to its
  driver" (`:111`) drops "or to its driver" (its `rules.tsv` row `wl-final-report` with it). Leave the
  "run it sandboxed first and retry unsandboxed" sentence and the `herdr-app ls` retry as they
  are (the sibling spec changes them).
- [ ] `queue`: `Line` is set only on a line's own note (and its question and parked-step notes);
  the item note's `Line` stays empty; "Starting or finishing an item updates its State, Owner,
  Next and Line" drops "and Line"; the `Item` row covers a line's note too; a line creates its
  note (`doing`, `Line`, `Item`) when it starts; an item note written under the old rule, with
  a `Line`, gets its `Line` emptied by the line that finds it. Each line keeps a note of its own, `Item`
  linking the work item's note; on
  finishing, the line's note goes to `done` (PR open; the forge carries the merge) or
  `waiting-on-michael` (a parked step, an owed review), answered question notes to `done`, the
  item note to `done` with its last line's PR. Before saying what waits on Michael, check each
  note's claim live and close what is done. New bullet, Basecamp: when a line starts work in a
  repository under `~/Code/ViuMore/` with a row in the vault note, a card named by the brief or
  the note is used only if it belongs to that project, and moves to "In progress"; otherwise a
  new card there (plain title, two or three lines); one card per piece of work; Michael's
  standing instruction, not a stop. The client's-tool bullet is narrowed to comments.
- [ ] `rules.tsv` rows for each changed or new rule (`ar-codex-out`, `cr-out-premerge`, `ar-end`,
  `ar-mandate-end`, `wl-final-report` and the wt-line and queue rules among them). Run
  `./tests/run.sh agent-instructions xreview-skill` and the pinned-anchor check.

---

## After the tasks (controller)

- [ ] Full suite: `./tests/run.sh --changed`, totals as passed/total.
- [ ] Run the change: this branch's `merge-state` on its own head; `grep` of the instruction files
  for `[no Codex review]` (only the one removal sentence), `report to`, `Rulings`, `three
  fields`, `top of the PR`, `to its driver`.
- [ ] `change-facts origin/main...HEAD`; stop and split if code passes about 405 lines.
- [ ] Final review `sp-architect`, whole range; Codex pre-merge dispatch. If it is recorded
  unavailable, the deployed (old) gate applies: `gh pr create --draft --title "[no Codex review]
  …" --head feat/human-facing-workflow --base main --assignee @me --body-file <f>`; once a
  retried round approves, take the marker off (`gh pr edit <n> --title …`) and run `gh pr ready
  <n>`; past 24 hours it stays a draft naming the owed review.
