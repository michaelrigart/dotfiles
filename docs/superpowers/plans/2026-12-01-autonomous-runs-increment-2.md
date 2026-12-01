# Autonomous runs, increment 2 (the stop-guard and `mandate`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this repository the `plan-run` skill overrides both.

**Goal:** A line with an active mandate cannot end its turn on a question, a menu or a bare stop, and cannot call `AskUserQuestion`; the line starts and ends that state with one small command.

**Architecture:** `mandate` (bash, `~/.local/bin`) writes one marker file, `.superpowers/mandate.json`, in the checkout. One read-only hook script, `mandate-stop-guard.sh`, wired twice in the settings (`Stop`, and `PreToolUse` for `AskUserQuestion`), reads the marker and the hook input and blocks or passes. `mandate start` binds the session: it writes the session id Claude Code gives a Bash command (`CLAUDE_CODE_SESSION_ID`) to the marker, and the guard holds exactly that session. Where the variable is absent the marker holds no id and nobody is held. The `autonomous-run` skill gains the commands.

**Tech Stack:** bash, jq, git (in `mandate` only), the chezmoi `modify_` settings script, bash suites under `tests/`.

**Status:** Implemented (executed 2026-12-01 on `feat/autonomous-runs-stop-guard`; do not run it again). Added during execution, after review: `mandate` reports a failed marker write instead of success; the marker lies in the checkout's git directory, not in `.superpowers/` (entry 4 of the spec's "Decisions made without you"), and `mandate` finds the checkout by the guard's own walk; a git directory must hold `HEAD`, be named by a `.git` directory or a one-line gitfile and lie outside the checkout's own tree, `start` checks its answer against git's own, and paths with control characters are unsupported (entry 5 of the spec's "Decisions made without you" states the boundary); a spec with CRLF line endings or with bytes that are not UTF-8 is accepted, one with a NUL byte is refused as not a text file, and one outside the checkout gets its own refusal; the spec's commit is looked up without signature output and may be a 40- or 64-character id; `mandate` refuses without `jq`; it refuses a marker path that is a directory; the guard decides on one snapshot of the marker, parsed by `jq` from the file; the skill names when a stacked line ends its mandate, tells the line to run `mandate` from its checkout and once the sign-off is committed, and says that a background process or recurring wake-up left running lets every turn end. Size at the end: about 300 lines of code against the 220 estimated (under the 330 at which the spec's mandate asks for a split) and about 1,500 lines of tests against 320: the reviews asked for a row per refused layout.

The sections below describe the plan as it was approved; where they name `.superpowers/mandate.json`, entry 4 of the spec's "Decisions made without you" and the code are what holds.

**Spec:** `docs/superpowers/specs/2026-12-01-autonomous-runs-design.md` (signed 2026-12-01; merged with PR #65). This plan implements its section "The stop-guard" as amended by entry 3 of "Decisions made without you" (the guard only reads the marker, and `mandate start` binds the session by its id; no token), its Increments row 2, and the increment-2 rows of "Where each change lands", Safety and Testing. Read those before any task.

## Measured before any code

Scratch `claude -p` sessions, Claude Code 2.1.332, 2026-12-01, with a logging hook on `Stop` and on `PreToolUse` for `AskUserQuestion`.

| Question | Result |
|---|---|
| Shape of `background_tasks` | a background Bash command: `{"id":"bpu3lkutb","type":"shell","status":"running","description":"sleep 100","command":"sleep 100"}`; a background subagent: `{"id":"a144cc759ffecd583","type":"subagent","status":"running","description":"…","agent_type":"general-purpose"}`. Empty array when none |
| Scheduled wake-up | `CronCreate` and `ScheduleWakeup` were each called once in one session; its `Stop` input then held two `session_crons` entries: `{"id":"2d04845d","schedule":"9 9 1 12 *","recurring":false,"prompt":"probe wake"}` (the `CronCreate` one, by its schedule) and `{"id":"fd72f13a","schedule":"10 9 * * *","recurring":false,"prompt":"probe wake"}` (the `ScheduleWakeup` one, due at 09:10). Empty array when none |
| Does the harness wake the session | yes: after the background command ended, the session ran again and `Stop` fired a second time with an empty list |
| The session id, for a command | in the `-p` sessions a Bash command had `CLAUDE_CODE_SESSION_ID`, equal to the `session_id` on that session's hook input; the hooks had it too. An interactive session's Bash command has the variable as well (seen in this line's own session); its equality with the hook's id there is not measured, and is part of the one look under `Check by hand`. The documentation does not name it |
| Token in the transcript when a hook runs | yes, and still after `/compact` (same `transcript_path`); no longer used (entry 3 of the spec's "Decisions made without you") |
| Resume | `--resume` keeps `session_id` and `transcript_path` |
| A stop blocked every time | the hook ran 9 times (`stop_hook_active` true from the second), then the harness ended the turn |
| Other `Stop` input fields | `session_id`, `transcript_path`, `cwd`, `permission_mode`, `hook_event_name`, `stop_hook_active`, `last_assistant_message` |
| `AskUserQuestion` deny reason reaches the model | not measurable headless: the tool does not exist in `-p` mode. Rests on the documented matcher and on the five existing `PreToolUse` guards, whose deny reasons the model acts on. One look after apply, in the PR under `Check by hand` |
| `/clear` | cannot be sent headless. The design does not depend on it: a session with a new id runs `mandate start` again |

So the `Stop` hook ships; no fallback of the spec's "Measured in the plan" is taken.

## Global Constraints

- May touch only: `dot_local/bin/executable_mandate`, `dot_claude/hooks/executable_mandate-stop-guard.sh`, `dot_claude/modify_private_settings.json`, `dot_claude/skills/autonomous-run/SKILL.md`, `.chezmoiignore`, `tests/`, `docs/superpowers/`. No other guard, no deny rule, no sandbox setting, no dependency. `dot_claude/xreview-*.py`, `dot_local/bin/executable_xreview`, the `cross-review` and `merge-request` skills belong to increment 3's line: never touch them.
- The guard grants nothing and never asks: both entries deny/block or pass. It fails open on every error (no `onFailure`).
- The guard is read-only: it creates, writes and deletes no file, and never runs `git` (hooks run outside the sandbox; the checkout is writable by sandboxed commands).
- The guard's first command is exactly `PATH=${PINNED_PATH:-/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin}; export PATH` (`tests/hook-path.test.sh` pins it). Bash 3.2 compatible.
- `modify_private_settings.json` is one single-quoted jq program: no apostrophe anywhere in what is added, comments included.
- Never edit a deployed file, never run `chezmoi apply`. Preview with `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs-stop-guard …`.
- New scripts and suites are mode 755 in git (`git add --chmod=+x`). Suites follow `tests/AGENTS.md`: exit 2 when the subject is missing, the `_pass`/`_fail` idiom of `tests/prompt-audit.test.sh`, a `tests/subjects/<suite>.tsv` row per file loaded. Execute suites directly, never with an interpreter prefix. Run the suites for what you changed, never the full suite.
- Each new check passes the revert check: break the code, see the row fail, restore it.
- This repository is public: no private name, path or secret in any file.
- Commits: imperative mood, no attribution, one per task. `git branch --show-current` reads `feat/autonomous-runs-stop-guard` before each.

## The marker (shared by Tasks 1 and 2)

`<checkout root>/.superpowers/mandate.json`, one JSON object:

```json
{"version":1,"state":"active","spec":"docs/superpowers/specs/2026-12-01-x-design.md",
 "commit":"<40 hex>","started":"2026-12-01T09:00:00Z","session_id":"<the session's id, or the empty string>"}
```

An ended run keeps those fields and has `"state":"ended"`, `"ended":"<UTC time>"` and `"outcome":{"kind":"pr|no-pr|blocked|paused","detail":"<url or reason, empty for paused>"}`. `spec` is relative to the checkout root; `commit` is the last commit that touched the spec (`git log -1 --format=%H -- <spec>`). `session_id` is `$CLAUDE_CODE_SESSION_ID` when that matches `^[0-9a-fA-F-]{8,64}$`, else `""`: a marker that holds nobody.

**A valid marker**, the one definition both scripts use (one `jq` predicate, the same text in each): a JSON object with `version` equal to 1; `state` `active` or `ended`; `spec`, `commit`, `started` and `session_id` strings; and, when `state` is `ended`, `ended` a string and `outcome` an object whose `kind` is one of the four and whose `detail` is a string. Anything else is corrupt. There is no other rule on `spec`: what `mandate start` writes, the guard accepts.

**No lock.** `mandate` replaces the marker atomically and does not serialize two commands: a checkout runs one line (`AGENTS.md`: every branch is a `wt` checkout with its own session), and the worst outcome of two overlapping starts is that the first is no longer held, which the spec's Safety section accepts. Recorded under Rulings in the PR.

## Review Focus

1. A line that is rightly waiting must be let go: any non-empty `background_tasks` or `session_crons` passes, whatever the entries hold (an unknown `type` too). Task 2, rows B4-B6.
2. Michael's second session in the checkout, and a fork of the line's conversation, are never held, also when one reaches a hook before the line's session does. Task 2, rows B7-B8.
3. A guard that cannot judge passes: no `jq`, a payload that is not JSON, a marker that is not the shape above, an input without a session id. Task 2, rows B12-B16.
4. `mandate end` always works, so a line is never trapped: on a corrupt marker too. Task 1, row M14.
5. A spec path or a reason with quotes, spaces or a backslash reaches the marker and the block reason as valid JSON. Task 1, row M16; Task 2, row B3.

---

### Task 1: The `mandate` command

**Depends on:** none

**Files:**
- Create: `dot_local/bin/executable_mandate` (755)
- Create: `tests/mandate.test.sh` (755), `tests/subjects/mandate.tsv` (`dot_local/bin/executable_mandate	bash	own,guard`)
- Modify: `tests/missing-subject.test.sh` only if its roles are listed by hand there (read it first)

**Interfaces:**
- Produces: the marker above, and this command line. Exit 0 done, 1 refused, 2 usage (a usage line on stderr). Every refusal is one line on stderr starting `mandate: `.
  - `mandate start <spec-path>`: the checkout root is `git rev-parse --show-toplevel` of the current directory (not a repository: refused). Refuses, in this order: the spec is not tracked or differs from `HEAD` (`… is not committed`); its entry in `HEAD` is not a regular file, mode `100644` or `100755` in `git ls-tree HEAD` (`… is not a regular file`). The two line checks then read the committed blob (`git show HEAD:<spec>`), never the working tree: it has no line that is exactly `## Mandate` (`… has no ## Mandate section`); it has no line starting `**Sign-off:**` (`… has no **Sign-off:** line`); the text after that marker on its first such line, trimmed, is empty or starts with `pending` in any case (`… is not signed`); a marker with `state` `active` names another spec (`a mandate is active for <spec>; end it first`). Otherwise it writes the marker atomically (a temporary file in `.superpowers/`, then `mv`), replacing an ended, a corrupt, or an active same-spec marker, and prints one line on stdout: `mandate: active for <spec> at <commit>, holding session <session_id>`. With no usable `CLAUDE_CODE_SESSION_ID` the marker is written all the same, exit 0, the stdout line ends `, holding no session`, and stderr says `mandate: no session id (CLAUDE_CODE_SESSION_ID); the stop-guard holds nobody and this run relies on the rules`.
  - `mandate end pr <url>` (the url starts `http://` or `https://`), `mandate end no-pr <reason…>`, `mandate end blocked <reason…>` (a reason is the remaining words joined by one space, not empty), `mandate end paused` (no further word). An active marker becomes an ended one; prints `mandate: ended <kind>`. A marker already ended: prints `mandate: already ended`, changes nothing, exit 0. A corrupt marker is replaced by an ended one with empty `spec`, `commit`, `started` and `session_id`, exit 0. No marker: `mandate: no mandate here`, exit 1.
  - `mandate status`: `none`, or `active <spec> since <started>`, or `ended <kind> <detail> at <ended>`; a corrupt marker prints `corrupt <path>` and exits 1.
  - Corrupt is as defined under The marker.

- [ ] **Step 1: Write `tests/mandate.test.sh`.** Each case builds a scratch git repository under `mktemp -d` (`GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1`, `-c commit.gpgsign=false`), runs `bash "$SRC/dot_local/bin/executable_mandate"` inside it and asserts on exit status, stdout, stderr and the marker read with `jq`. A good spec is a file with a `**Sign-off:** Michael, 2026-12-01` line and a `## Mandate` line, committed. Rows:

| Row | Case | Expect |
|---|---|---|
| M1 | `start` on an untracked spec | exit 1, `is not committed`, no marker |
| M1a | a committed symbolic link named as the spec, pointing at an untracked file that holds a good spec | exit 1, `is not a regular file`, no marker |
| M2 | `start` on a spec changed since `HEAD` (unstaged, and staged) | exit 1 both, `is not committed` |
| M3 | no `## Mandate` line (`### Mandate` and `## Mandate notes` do not count) | exit 1, `has no ## Mandate section` |
| M4 | no `**Sign-off:**` line | exit 1, `has no **Sign-off:** line` |
| M5 | `**Sign-off:** pending`, `**Sign-off:**   Pending until review`, `**Sign-off:**` alone | exit 1 each, `is not signed` |
| M6 | a good spec | exit 0; stdout line 1 `mandate: active for <spec> at <40 hex>`, ending `, holding session <id>` with `CLAUDE_CODE_SESSION_ID` a UUID (the suite's default); the marker's keys are exactly `commit,session_id,spec,started,state,version`; `session_id` is that UUID; `state` `active`; `spec` relative to the root; `commit` equals `git log -1 --format=%H -- <spec>`; `started` is UTC ISO-8601 |
| M6a | a good spec with `CLAUDE_CODE_SESSION_ID` unset, empty, and `not an id!` | exit 0 each; `session_id` `""`; stdout ends `, holding no session`; stderr holds `the stop-guard holds nobody` |
| M7 | `start` from a subdirectory with a relative path, and with an absolute path | the marker lands in the root's `.superpowers/`, `spec` root-relative |
| M8 | `start` again on the same spec | exit 0, `state` `active`; run with another `CLAUDE_CODE_SESSION_ID`, the marker holds the new id and a later `started` or the same |
| M9 | `start` on a second good spec while the first is active | exit 1, `a mandate is active for`, marker unchanged |
| M10 | `end pr https://example.com/pr/1` | exit 0; `state` `ended`; `outcome` `{"kind":"pr","detail":"https://example.com/pr/1"}`; `ended` is a UTC time; `spec`, `commit`, `started` kept |
| M11 | `end no-pr the restart did not converge`, `end blocked all left is parked`, `end paused` (each on a fresh active marker) | exit 0, `outcome.kind` and `outcome.detail` as given, `paused` has detail `""` |
| M12 | `end pr` with no url, `end pr ftp://x`, `end no-pr` with no reason, `end paused extra`, `end`, `end bogus x`, no arguments, `start` with no path, `start a b` | exit 2 each, marker unchanged |
| M13 | `end paused` with no marker; `end paused` twice | exit 1 `no mandate here`; second exit 0 `already ended`, first outcome kept |
| M14 | `end blocked x` on a marker holding `not json`; on `{"state":"active"}`; on an otherwise valid active marker with `version` 2; on `{"version":1,"state":"ended","spec":"s","commit":"c","started":"t","session_id":""}` (ended, no outcome); `status` on each of those first | `status` prints `corrupt <path>`, exit 1; `end` exit 0, and the marker is then a valid ended one with that outcome, never `already ended` |
| M15 | `status` with none, active, ended, corrupt; `start` after an ended and after a corrupt marker | the lines above; `start` exit 0 |
| M16 | a spec at `docs/a "quoted" dir/it's spec.md`, ended with the reason `a "b" \ c's` | the marker parses, `spec` and `outcome.detail` equal the inputs byte for byte |
| M17 | `start` outside any git repository | exit 1, no file written |

- [ ] **Step 2: Run it.** `./tests/mandate.test.sh`; expected: exit 2, `missing script under test`.
- [ ] **Step 3: Write `dot_local/bin/executable_mandate`** to the interface above: bash, `set -uo pipefail`, every JSON read and write through `jq` (`--arg`, never string concatenation), no `eval`. Aim for about 110 lines.
- [ ] **Step 4: Run it again.** Expected: the last line reads `passed: N  failed: 0`.
- [ ] **Step 5: Revert checks.** Remove the staged-change check (M2 fails), restore; accept any `CLAUDE_CODE_SESSION_ID` (M6a fails), restore.
- [ ] **Step 6: Run** `./tests/missing-subject.test.sh` and `./tests/run.sh mandate`; both pass.
- [ ] **Step 7: Commit** `Add the mandate command`

---

### Task 2: The stop-guard hook

**Depends on:** Task 1 (the marker, and row B17 runs the real command)

**Files:**
- Create: `dot_claude/hooks/executable_mandate-stop-guard.sh` (755)
- Create: `tests/mandate-stop-guard.test.sh` (755), `tests/subjects/mandate-stop-guard.tsv` (the hook `bash	own,guard`; `dot_local/bin/executable_mandate	bash	guard`)
- Modify: `.chezmoiignore` (after line 100, `!.claude/hooks/subagent-shell-context.sh`: add `!.claude/hooks/mandate-stop-guard.sh`)
- Modify: `tests/subjects/hook-path.tsv` (row `dot_claude/hooks/executable_mandate-stop-guard.sh	bash	-`, in order)

**Interfaces:**
- Consumes: the marker.
- Produces: the command Task 3 wires, `/opt/homebrew/bin/bash $HOME/.claude/hooks/mandate-stop-guard.sh`. It reads the hook input on stdin and always exits 0. It passes by printing nothing. It blocks a `Stop` with `{"decision":"block","reason":R}` and denies a `PreToolUse` of `AskUserQuestion` with `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":R}}`, where R is, with the marker's `spec` in place of `<spec>`:

  > A mandate is active (`<spec>`). Do not end the turn on a question or a stop. Decide for the goal and record it under "Decisions made without you"; park a stop in the queue and go on. Waiting: start the background timer or poll first. The run is over: `mandate end pr <url> | no-pr <reason> | blocked <reason> | paused`.

- The decision, in this order; every "pass" is exit 0 with empty stdout:
  1. Empty input, input that is not a JSON object, or no `jq`: pass.
  2. The event is neither `Stop` nor `PreToolUse` with `tool_name` `AskUserQuestion`: pass.
  3. Find the checkout: start at `$CLAUDE_PROJECT_DIR` when it is set, else the input's `cwd`; not an absolute path: pass. Walk up to the first directory that has a `.git` entry (file or directory); none before `/`: pass. The marker is `<that directory>/.superpowers/mandate.json`; not a file: pass.
  4. The marker is corrupt (as defined under The marker): pass, and print `mandate-stop-guard: corrupt marker <path>; not holding` on stderr.
  5. `state` is not `active`: pass.
  6. The event is `Stop` and it is not the case that `background_tasks` and `session_crons` are both present as empty arrays: pass. (A non-empty one is work in flight; a missing one or one of another type cannot be judged.)
  7. The marker's `session_id` is empty, or the input's `session_id` is not a string equal to it: pass.
  8. Block or deny.

- [ ] **Step 1: Write `tests/mandate-stop-guard.test.sh`.** A helper builds a scratch checkout (a directory with an empty `.git/` and `.superpowers/mandate.json` written with `jq -n`, `session_id` `s-line`); `fire <event json>` pipes the input to `env -u CLAUDE_PROJECT_DIR -u CLAUDE_CODE_SESSION_ID PINNED_PATH="$PATH" bash "$HOOK"` (the suite runs inside Claude sessions that export both). Those are defaults: `fire` applies a row's own assignments after them, from a `FIRE_ENV` array (`FIRE_ENV=(PINNED_PATH="$nojq")` for B14, `FIRE_ENV=(CLAUDE_PROJECT_DIR="$checkout")` for B20), through one `env` call, so a row can replace `PINNED_PATH` and captures stdout, stderr and status. `stop` and `ask` build the two inputs with `jq -cn` (`session_id` `s-line` unless the row says otherwise, `cwd`, `transcript_path`, `stop_hook_active:false`, `background_tasks:[]`, `session_crons:[]`; `tool_name`, `tool_input`). Rows:

| Row | Case | Expect |
|---|---|---|
| B1 | `Stop`, no marker | empty stdout, exit 0 |
| B2 | `Stop`, active marker, the input's `session_id` equals the marker's | stdout is one JSON object, `decision` `block`, `reason` equals R for that spec exactly |
| B3 | as B2 with `spec` `docs/a "q" \ it's.md` | valid JSON, the reason holds the spec byte for byte |
| B4 | as B2 with `background_tasks` `[{"id":"b1","type":"shell","status":"running","command":"sleep 100"}]` | pass |
| B5 | as B2 with a subagent entry, and with `[{"type":"something-new"}]` | pass both |
| B6 | as B2 with `session_crons` `[{"id":"c1","schedule":"9 9 1 12 *","recurring":false,"prompt":"p"}]` | pass |
| B6a | as B2 with `background_tasks` an object, a string, `null`, and absent; the same four for `session_crons` | pass each |
| B7 | active marker, input `session_id` `s-other` (a second session, a fork); an input with no `session_id`; one whose `session_id` is a number | pass each, for `Stop` and for `AskUserQuestion` |
| B8 | `s-other` fired first, then `s-line`, then `s-other` again | pass, block, pass: no order binds the wrong one |
| B8a | a marker with `session_id` `""`, input `session_id` `""`, and input `s-line` | pass both: a marker without an id holds nobody |
| B9 | a valid ended marker for each outcome kind, built by the helper with `ended` and a complete `outcome` | pass with empty stderr (so not by way of the corrupt rule), for both events |
| B10 | `PreToolUse` `AskUserQuestion`, active, the marker's session | `hookSpecificOutput.permissionDecision` `deny`, `hookEventName` `PreToolUse`, the reason equals R; no `decision` key; `background_tasks` plays no part (a non-empty one still denies) |
| B11 | `PreToolUse` with `tool_name` `Bash`, and an event `SessionStart`, both active and bound | pass |
| B12 | marker `not json`; `[]`; state `running`; `session_id` a number; no `session_id` key; `spec` a number; `version` 2; no `version`; no `commit` | pass each, stderr holds `corrupt marker` and the marker's path |
| B13 | input `not json`, empty input, input `[]` | pass, exit 0, empty stderr |
| B14 | `PINNED_PATH` naming a directory of links to the system tools without `jq`, active and the marker's session | pass |
| B15 | `transcript_path` missing from the input, and naming no file, active and the marker's session | block: the guard does not read the transcript |
| B16 | `cwd` relative, `cwd` missing, a `cwd` with no `.git` above it | pass |
| B17 | a real repository: `CLAUDE_CODE_SESSION_ID=<uuid A> mandate start` on a good spec whose root-relative path is 320 characters long and holds a space and a quote | an input with session A blocks; then `mandate end paused`: pass; then `mandate start` as session B: A passes, B blocks; then `mandate start` with the variable unset: A and B pass |
| B18 | `cwd` a subdirectory of the checkout | block |
| B19 | `cwd` inside `<checkout>/.claude/worktrees/x`, which has its own `.git` file and no marker | pass |
| B20 | `CLAUDE_PROJECT_DIR` the checkout, `cwd` elsewhere | block |
| B21 | the guard writes nothing: before and after B2, B10 and B12 the checkout's file list (`find`) and the marker's bytes are equal; with `.superpowers` a symbolic link to another directory holding the marker, that directory's file list is unchanged too | equal |
| B22 | the script holds no `git ` command word and no `>` redirection to a file other than `&2` and `/dev/null` (a `grep` over the source, comments aside) | none |

- [ ] **Step 2: Run it.** Expected: exit 2, `missing script under test`.
- [ ] **Step 3: Write the hook** to the interface: a header comment in the style of `executable_prompt-audit.sh` (what it does, that it never writes, fails open, runs outside the sandbox), then the PATH pin, then `set -uo pipefail`. Read input fields with `jq -r`, build both outputs with `jq -cn --arg`. Aim for about 70 lines.
- [ ] **Step 4: Run** `./tests/mandate-stop-guard.test.sh`, `./tests/hook-path.test.sh`, `./tests/missing-subject.test.sh`. Expected: `failed: 0` in each (the hook-path suite pins the PATH line of every `.sh` under `dot_claude/hooks`).
- [ ] **Step 5: Revert checks.** Make step 6 pass only on a non-empty array (B6a fails) and drop it (B4-B6 fail); drop step 5 (B9 fails for both events); drop step 7 (B7, B8 fail); let an empty `session_id` match an empty one (B8a fails); restore all five.
- [ ] **Step 6: Preview the deploy.** `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs-stop-guard managed --include=files | grep -E 'mandate'` prints `.claude/hooks/mandate-stop-guard.sh` and `.local/bin/mandate`. Remove the `.chezmoiignore` line, see the first disappear, restore it.
- [ ] **Step 7: Commit** `Add the mandate stop-guard hook`

---

### Task 3: Wire the two hook entries

**Depends on:** Task 2 (the script the entries name must be in the hook-path mirror)

**Files:**
- Modify: `dot_claude/modify_private_settings.json` (the `"hooks"` object, lines 338-460)
- Modify: `tests/claude-settings.test.sh` (the guard block near lines 916-943, and a new block beside "R.")

- [ ] **Step 1: Change the tests first.** In `tests/claude-settings.test.sh`: the row `'.hooks.PreToolUse | length' 5 "no PreToolUse entry beyond the five guards"` becomes 6 with the label `no PreToolUse entry beyond the five guards and the mandate stop-guard`. Add, with `CMD='/opt/homebrew/bin/bash $HOME/.claude/hooks/mandate-stop-guard.sh'`: `hook_matchers PreToolUse "$CMD"` equals `AskUserQuestion`; `.hooks.Stop | length` is 1; exactly one `Stop` entry without a `matcher` whose hook has that command and `timeout` 10; neither entry's hook has an `onFailure` key; and a live file that already holds a foreign `Stop` hook loses it (owned keys are replaced wholesale): after `emit '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"x"}]}]}}'`, `[.hooks.Stop[].hooks[].command]` equals exactly `[$CMD]`.
- [ ] **Step 2: Run** `./tests/claude-settings.test.sh`; expected: the new rows FAIL, nothing else.
- [ ] **Step 3: Add the entries.** A sixth `PreToolUse` entry `{ "matcher": "AskUserQuestion", "hooks": [ { "type": "command", "command": "/opt/homebrew/bin/bash $HOME/.claude/hooks/mandate-stop-guard.sh", "timeout": 10 } ] }` and a new key `"Stop": [ { "hooks": [ <the same hook object> ] } ]`, with a jq comment above each in the file's style saying: spec 2026-12-01-autonomous-runs, the stop-guard; it holds a line with an active mandate to its run; it denies or passes and never asks; it is not a safety control, so it fails open; tests in `tests/mandate-stop-guard.test.sh`. Extend the "Fifth entry" comment block with a "Sixth entry" sentence. No apostrophe.
- [ ] **Step 4: Run** `./tests/claude-settings.test.sh` and `./tests/hook-path.test.sh`; expected `failed: 0` in each, and hook-path's "all N configured hook and statusline commands were exercised" counts two more than before.
- [ ] **Step 5: Revert check.** Add the `Stop` key only when the live file has none (`.hooks.Stop // […]`): the foreign-fixture row fails; restore.
- [ ] **Step 6: Preview.** `command chezmoi --source /Users/michael/.local/share/chezmoi-feat-autonomous-runs-stop-guard cat ~/.claude/settings.json | jq 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN) | .hooks | {Stop, ask: [.PreToolUse[] | select(.matcher == "AskUserQuestion")]}'` shows both entries. Never print the file whole.
- [ ] **Step 7: Commit** `Wire the mandate stop-guard into the settings`

---

### Task 4: The skill gains the commands

**Depends on:** Task 1 (the command line)

**Files:**
- Modify: `dot_claude/skills/autonomous-run/SKILL.md` (a new section between `## Stops` and `## Child lines`; one sentence in `## The end of a run`)
- Modify: `tests/fixtures/agent-instructions/rules.tsv`

- [ ] **Step 1: Add the pin rows first** (they fail). `file` is the skill; six tab-separated fields as the existing `ar-*` rows; each bullet below is one block, and each term is copied from the sentence as written.

| id | anchor | safety | terms must cover |
|---|---|---|---|
| `ar-mandate-start` | `` **`mandate start <spec>`.** `` | yes | right after Michael's sign-off; after the delegated approval for a child; a later increment, a restart or a run another session began; after `/clear`; what it refuses; it binds the session that ran it by its session id; never in a subagent; no session id means the guard holds nobody and the final report says so; a small change never runs it |
| `ar-mandate-held` | `**While it is active**` | yes | blocks the end of a turn and denies `AskUserQuestion`; background work or a scheduled wake-up lets the turn end; start the timer or the poll first; grants nothing; never delete the marker or start a timer you do not need |
| `ar-mandate-end` | `` **`mandate end`.** `` | yes | all four forms and when each; before the final report; `mandate start` resumes a paused run |

- [ ] **Step 2: Run** `./tests/agent-instructions.test.sh 2>&1 | grep -c FAIL`; expected: 3.
- [ ] **Step 3: Write the section**, lines at most 100 columns:

```markdown
## The stop-guard

- **`mandate start <spec>`.** Run it as the run's first command: right after Michael's sign-off for
  a root spec, after the delegated approval for a child, and in a session's first turn when it
  takes up a later increment, a restart or a run another session began, after `/clear` too. It
  refuses a spec that is not committed, has no `## Mandate` section or whose `**Sign-off:**` is
  `pending`. It writes `.superpowers/mandate.json` and binds the session that ran it, by its
  session id, so run it yourself, never in a subagent. If it reports that it has no session id,
  the guard holds nobody and the rules above bind as before: say so in the final report. A small
  change has no mandate and never runs it.
- **While it is active** a hook blocks the end of a turn and denies `AskUserQuestion`, each with the
  reason to act on: decide and record, park a stop, go on. A turn may end while background work or
  a scheduled wake-up is in flight, so start the background timer or the poll first when a turn
  ends on a wait. The guard grants nothing and is no safety control: never delete the marker or
  start a timer you do not need to get past it.
- **`mandate end`.** End the run before the final report: `mandate end pr <url>` once the PR is
  open and its CI wait is over; `mandate end no-pr <reason>` when a restart did not converge or
  Codex cannot review; `mandate end blocked <reason>` when everything left is parked; `mandate end
  paused` when Michael says to halt, and `mandate start` on the same spec resumes it. `mandate
  status` prints the state.
```

  In `## The end of a run`, after "The final report follows `wt-line`.", add the sentence: "End the mandate first (The stop-guard)." Do not edit an existing pinned sentence in the middle.
- [ ] **Step 4: Run** `./tests/agent-instructions.test.sh` and `./tests/agent-skills.test.sh`; expected: passed equals total in both.
- [ ] **Step 5: Revert check** on `ar-mandate-held`: delete "never delete the marker", see the row FAIL, restore.
- [ ] **Step 6: Commit** `Teach the autonomous-run skill the mandate commands`

---

## After the last task

- `./tests/run.sh --changed` from this checkout; quote its totals and its `needs: heavy` lines.
- `change-facts origin/main...feat/autonomous-runs-stop-guard`: the code figure against the estimate (220; half again is 330). Over it: split as the mandate's decision 4 says, and record it.
- Run it once as its user will, with both scripts named by absolute path in this checkout (`SRC=/Users/michael/.local/share/chezmoi-feat-autonomous-runs-stop-guard`; nothing is deployed yet, and a deployed copy would be an older one): in a scratch repository under `$TMPDIR`, `CLAUDE_CODE_SESSION_ID=<a uuid> bash "$SRC/dot_local/bin/executable_mandate" start <spec>`; `bash "$SRC/dot_claude/hooks/executable_mandate-stop-guard.sh"` fed a `Stop` input with that `session_id` and with another (`CLAUDE_PROJECT_DIR` unset, `cwd` the scratch repository); `… mandate end paused`; the guard again.
- The PR is declared to `merge-state` with `--boundary` (it adds hooks) and a `--check` for each of the spec's decisions 3, 4 and 5 (4 and 5 were made during execution); `Check by hand` names the one look this plan could not measure: after apply, in an interactive session in a scratch checkout, run `mandate start`, ask the session to call `AskUserQuestion` and see it denied and act on the reason (that also shows the interactive session id binds), then `mandate end paused`. The same look covers the two other things only an interactive session shows: before ending it, end a turn on a plain question and see the stop blocked; then `/clear`, `mandate start` again, end a turn and see it blocked (the session id a Bash command gets follows the new session).
