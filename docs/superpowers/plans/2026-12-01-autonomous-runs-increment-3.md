# Autonomous runs, increment 3 (Codex out of usage) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this repository the `plan-run` skill overrides both.

**Status:** Completed: executed on branch `feat/autonomous-runs-codex-outage-2` on 2026-12-01. Do not run it again. Codex approved it in the third round of a second review (4, 2 and 0 findings, `xr-1796152054-c9d8a6e3`). Its plan review first ran four rounds (9, 4, 2 and 2 findings; `xr-1796145406-22fd8f33`, `xr-1796145588-ea25c63f`, `xr-1796145703-422b0b95`, `xr-1796145821-a7a9790d`) and did not converge on one item of Task 2: how the guard knows that the `[no Codex review]` title reaches the forge as written when the shell can read its brackets as a pattern. Michael decided that item on 2026-12-01: the guard checks only the `--title` value it reads, and the pattern case is an accepted limit (spec entry 7, Accepted limits). Task 2 below follows that decision.

**Goal:** When Codex's reviewer turn fails on its usage limit, `xreview collect` records that in the ledger and exits 7, and the pre-merge gate then lets a PR or MR be *created*, marked `[no Codex review]` in its title, while every merge stays denied.

**Architecture:** One rule in `xreview-ledger.py`, the function `outage`, decides whether an outage is recorded and is the only writer of an `unavailable` entry. `xreview collect` calls it when its wait exits 1. `decide` keeps `allow: false` and adds one field, `unavailable`. `xreview-guard.py` reads that field in the CLI creation forms only. Every case the rule does not cover ends exactly as on main today.

**Tech Stack:** bash (`xreview`), Python 3.9 at `/usr/bin/python3` (ledger, guard), `jq`, the bash suites `tests/xreview-ledger.test.sh`, `tests/xreview-guard.test.sh`, `tests/xreview.test.sh` (heavy), `tests/agent-instructions.test.sh` with `rules.tsv`.

**Spec:** `docs/superpowers/specs/2026-12-01-autonomous-runs-design.md` (signed 2026-12-01). This plan builds its section "Codex out of usage" **as amended by entry 7 of "Decisions made without you"**, which Codex approved at a `spec` review (`xr-1796145209-62bdd0aa`, round 4). Where the two differ, entry 7 holds. Read entry 7, the three rows marked 3 in "Where each change lands", the gate bullet of Safety and the `xreview-*` paragraph of Testing before any task.

**Branch:** `feat/autonomous-runs-codex-outage-2`, in `~/.local/share/chezmoi-feat-autonomous-runs-codex-outage-2`, from main 5da0e0b. It is the restart of this increment (spec entry 6); nothing of the first branch's code is used. **Estimate (spec):** 200 code, 270 test; over 300 code is a split, recorded as a decision.

## Global Constraints

- **Files this increment may change:** `dot_claude/xreview-ledger.py`, `dot_claude/xreview-guard.py`, `dot_local/bin/executable_xreview`, `dot_claude/skills/cross-review/SKILL.md`, `dot_agents/skills/merge-request/SKILL.md`, one bullet and one new bullet of `dot_claude/skills/autonomous-run/SKILL.md` (Task 4 says why), `tests/xreview-ledger.test.sh`, `tests/xreview-guard.test.sh`, `tests/xreview.test.sh`, `tests/fixtures/agent-instructions/rules.tsv`, the line cap in `tests/xreview-skill.test.sh` (Rulings), the spec and this plan. Nothing else: not `xreview-rpc`, not `merge-state`, not `xreview-guard.sh`, not a setting, a hook or a deny rule.
- **Fail closed to today's behaviour.** No input gets a repair path. A condition of the rule that does not hold records nothing; `collect` then ends with today's `die`. Do not add a check outside `outage` and `decide`.
- **`allow` stays `false` for an outage.** Every caller that reads only `allow` (each merge form, each REST create, `merge-state`) is not touched.
- A field that is missing or of another type is a refusal, never read for truthiness.
- No test seam for time: tests date entries relative to the real clock.
- Never exhaust or fake a real Codex outage. Suites use their stubs.
- Python is written for 3.9: no `match`, no `X | Y` unions. Bash matches the file it is in.
- Execute suites directly (`./tests/xreview-ledger.test.sh`), never with an interpreter prefix. Implementers run the suites for what they changed and the linters, never the full suite. Read `tests/AGENTS.md` before changing a suite.
- Logic is test-first: write the failing cases, see them fail, implement, see them pass. Each new assertion passes the revert check.
- No file gains a new subject: `tests/subjects/*.tsv` do not change.
- Implementers do not commit; the controller does, one commit per task, imperative mood, no attribution, after `git branch --show-current` reads `feat/autonomous-runs-codex-outage-2`.
- This repository is public: nothing private in any file.

## Interfaces (fixed here; every task uses these exact names)

**The ledger entry**, written only by `outage`:

```json
{"v":2,"kind":"unavailable","nonce":"xr-…","checkpoint":"spec|plan|pre-merge",
 "branch":"<branch dispatched on>","unavailable_at":"<xreview-ledger now>","error_class":"usageLimitExceeded"}
```

It holds no targets and no `dispatched_at`: it names its dispatch by nonce.

**`xreview-ledger.py outage REPO TURNS_DIR NONCE ERR_FILE`**: exit 0 and `appended` or `present` on stdout when the outage is on record; exit 1 otherwise. When `ERR_FILE` shows a usage limit but another condition fails, one stderr line: `xreview-ledger: Codex reports its usage limit, but no outage is recorded for <nonce>: <why>`. When it shows no usage limit: exit 1, silent.

**`decide`'s output** gains one key, `"unavailable"`: `null`, or the nonce of the latest review when the creation-only opening applies. `allow` is `false` either way and the exit status stays 1.

**`turns/<nonce>.answered`**: one line, `<thread> <turn>`, written by dispatch only when `turn/start` answered with an id and that id went into the turn record.

**`xreview collect`** exits **7** when `outage` recorded it, after printing on stderr:

```
xreview: Codex is out of usage for <nonce>: recorded as unavailable in the ledger. Do NOT retry the dispatch now; the cross-review skill's "Codex out of usage" says what follows.
```

**The title marker** is the literal `[no Codex review]`, at the start of the `--title` value.

## Review Focus

1. No merge form and no REST create passes on an outage: they read `allow`. Pinned in Task 2.
2. An outage never clears findings: a latest receipt that is not `approve`, another pending dispatch, or a ledger line that cannot be read keeps creation closed. Pinned in Task 1.
3. Only `outage` writes the entry, and only when every condition of entry 7 holds; each condition has one refusal row. Pinned in Task 1.
4. A sliced round, an unanswered `turn/start`, and any error but `usageLimitExceeded` end as today. Pinned in Tasks 1 and 3.
5. The skill text leaves one rule per situation: "an outage parks the review" is gone wherever increment 1 wrote it.

---

### Task 1: The ledger's one rule, and `decide` answers it

**Depends on:** none

**Files:**
- Modify: `dot_claude/xreview-ledger.py` (`read_entries`, `append`, `states_of`, `describe`, `decide`, `main`, the docstring and `USAGE`; new `write`, `is_outage`, `usage_limit`, `outage`, `outage_closed`)
- Test: `tests/xreview-ledger.test.sh`

**Interfaces:**
- Produces: the `outage` command; the entry; `decide`'s `unavailable` key; `describe` printing `<checkpoint>/unavailable <nonce> at <dispatched_at>`. Tasks 2 and 3 use them.

- [ ] **Step 1: Write the failing cases** in `tests/xreview-ledger.test.sh`, in two new sections after the existing ones, reusing `mkrepo`, `put`, `gate`, `L`. Helpers to add:

```bash
# ago <hours>: that long before now (negative: after), in the ledger's time format.
ago() { /usr/bin/python3 -c 'import sys, datetime as d
print((d.datetime.now(d.timezone.utc) - d.timedelta(hours=float(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%S.%fZ"))' "$1"; }
# opening [dest] [dest-rev] [tip]: decide's allow and unavailable, as "<allow>/<nonce or null>".
opening() { L decide "$G" "${1:-main}" "${2:-main}" "${3:-feature}" | jq -r '"\(.allow)/\(.unavailable)"'; }
# turn <dir> <nonce> <checkpoint> <targets-json>: the files of a plain dispatch whose turn/start
# answered, as xreview writes them: the turn record, .answered and .targets.
turn() {
  mkdir -p "$1"
  printf 'th-1 tu-1 %s feature\n' "$3" > "$1/$2"
  printf 'th-1 tu-1\n' > "$1/$2.answered"
  jq -nc --arg n "$2" --arg cp "$3" --argjson t "$4" \
    '{v:2,nonce:$n,dispatched_at:"2026-12-01T10:00:00.000000Z",checkpoint:$cp,targets:$t,switches:{},specs:[]}' > "$1/$2.targets"
}
# limit <file> [class] [message]: turn-wait's error output for a failed turn of that class.
limit() { printf 'xreview-rpc: reviewer turn failed: {"message": "%s", "codexErrorInfo": "%s", "additionalDetails": null}\n' "${3:-You have hit your usage limit.}" "${2:-usageLimitExceeded}" > "$1"; }
```

  **Every history is isolated.** The suite's `G` has moved on since `GT` was taken and holds earlier reviews, so neither is reused. Add `history <name>`: it makes a fresh repository with `mkrepo "$ROOT/<name>"`, a `feature` branch with one edit (`variant`, `commit`), switches back to `main`, and sets `G` to it, `GC` to its common directory, `GT` (the target `put` defaults to) to `L normalize "$G" main...feature`, and `GTF` to that with `packet:"full"` added (`jq -c '. + {packet:"full"}'`). `GTF` is only for the pending entry of a dispatch that gets an outage, which the rule requires to record a plain packet; every other pending entry and every receipt takes `GT`, without a packet, because `whole()` asks a packeted receipt for switches that `put` does not write. So `put`, `gate` and `opening` work on it unchanged. Every fixture write in the two sections goes through `ok() { "$@" >/dev/null || _fail "fixture: $*" refused; }` (`ok put r1 pending`, `ok L outage …`), so a row can never pass because its fixture was refused. Each row below that says "a fresh history" calls it with a new name; pending entries are appended with `put <nonce> pending "" pre-merge "$GTF"`. In the first section every row uses a fresh nonce in one history (a refused row leaves a pending entry that no later row of that section reads, since `outage` reads by nonce); in the second section every row is a fresh history.

  **Section "the outage rule" (`L outage "$G" <turns> <nonce> <err>`).** Each row starts from a fresh nonce with the intact fixture (pending entry, `turn`, `limit`) and changes one thing:

  | Case | Expect |
  |---|---|
  | intact pre-merge dispatch | exit 0, `appended`; the ledger line is exactly the interface's keys, `checkpoint` `pre-merge`, `branch` `feature`, `error_class` `usageLimitExceeded`, `unavailable_at` in the time format, no `targets` key |
  | the same again | exit 0, `present`; still one `unavailable` line for the nonce |
  | intact pre-merge dispatch whose target records `packet:"delta"` in both the targets file and the pending entry, and whose error line carries another message (`limit <file> usageLimitExceeded "Try again later."`): the wording is never read | exit 0, `appended` |
  | intact `spec` dispatch with `targets: []`, run from a second repository | `appended`, in that repository's ledger; `L show` there prints its nonce, `spec` and branch |
  | two repositories A and B (`history` twice, keeping each one's path and common directory): an intact pre-merge dispatch whose one target and pending entry are B's, with `outage` run from A (`L outage "$A" …`) | `appended`; B's ledger holds the `unavailable` line, and A has no ledger line for the nonce |
  | A and B again: an intact `plan` dispatch whose one full target is B's, run from A | `appended`; A's ledger holds the line, and B's ledger file is unchanged (compare it before and after) |
  | an intact pre-merge dispatch with two targets in one repository (destinations `main` and `other`), both `full` in the targets file and in the pending entry (built with `jq -nc` and `ok L append "$GC" …`, since `put` writes one target) | `appended` |
  | that two-target dispatch on a fresh nonce, the second target alone `packet:"slices"` in the targets file | exit 1, no entry |
  | the same, the second target alone `packet:"slices"` in the pending entry | exit 1, no entry |
  | error class `serverOverloaded`; no failed-turn line; an empty file; a missing file | exit 1, nothing on stderr, no entry |
  | `codexErrorInfo` an object (`{"usageLimitExceeded":{}}`); the class with a trailing space; text after the JSON object; the line twice | exit 1, no entry |
  | the turn record: missing; three fields; five fields; two lines; checkpoint `merge`; checkpoint differing from the targets file's | exit 1, stderr `no outage is recorded for <nonce>`, no entry (each) |
  | `.answered`: missing; another turn id; another thread | exit 1, no entry |
  | `.slices` exists; `.merged` exists | exit 1, no entry |
  | `.targets`: missing; not JSON; a list; another nonce; a target with `packet:"slices"`; a target with no `packet`; targets of two repositories | exit 1, no entry |
  | pre-merge: `targets: []`; no pending entry of the nonce; the pending entry's target says `packet:"slices"`; the pending entry's checkpoint is `plan`; a receipt of the nonce on record; the pending line written a second time straight into the ledger file (`put` would answer `present`) | exit 1, no entry (each) |
  | `spec`: a pending entry of the nonce on record in the run repository | exit 1, no entry |
  | `spec`: a receipt of the nonce on record in the run repository and no pending entry (the receipt appended with `ok L append "$GC" …`, checkpoint `spec`) | exit 1; the ledger file is unchanged |
  | `L append "$GC"` with the suite's `entry pending <nonce> "$GC"` (the third argument, so its target names this history's repository, not section E's) | `appended`: the control |
  | `L append "$GC"` with `entry pending <another nonce> "$GC"`, its kind alone changed to `unavailable` | refused, exit 1; the ledger file is unchanged |

  **Section "the creation-only opening" (`opening`, `gate`).** Entries go through `put` (pending, receipts; the sixth argument dates a dispatch) and `outage` for the outage:

  | Case | Expect |
  |---|---|
  | pending, then its outage (the real sequence), dispatched now | `false/<nonce>`; the reason holds `pre-merge/unavailable <nonce>` and `[no Codex review]` |
  | dispatched 23 hours ago | `false/<nonce>`: the window is 24 hours, not less |
  | dispatched 25 hours ago | `false/null`; the reason says the dispatch is not within the last 24 hours |
  | dispatched 1 hour in the future | `false/null` |
  | an earlier receipt `changes` on the same change, then the outage | `false/null`; the reason names that receipt |
  | an earlier receipt `approve`, then the outage | `false/<nonce>` |
  | an earlier receipt whose verdict is `maybe`, then the outage | `false/null` |
  | an earlier receipt with no `verdict` key (`put` always writes one, so this receipt is built with `jq -nc` as `put` builds it, `del(.verdict)`, and appended with `ok L append "$GC" …`; `L show "$G"` must hold it), then the outage | `false/null` |
  | two earlier reviews of the change, `changes` then `approve`, then the outage | `false/<nonce>`: the later receipt counts |
  | two earlier reviews of the change, `approve` then `changes`, then the outage | `false/null` |
  | an older dispatch of the same change still pending beside the outage | `false/null`; the reason names the pending nonce |
  | two dispatches of the change, each with its own outage | `false/<the later nonce>` |
  | the outage, then a newer pending dispatch | `false/null` (the latest state is pending) |
  | the outage, then a newer receipt `approve` | `true/null` |
  | the outage open, then one unreadable line appended to the ledger file (`printf '{"v":2,\n'`) | `false/null`; the reason says a line of the ledger cannot be read |
  | the outage open, then a line that is JSON but no object (`null`, and `[]`) | `false/null` (each) |
  | an approving receipt with that same unreadable line in the file | `true/null`: an approval is judged as today |
  | the branch gets another commit after the outage (another fingerprint) | `false/null`; "no full-range pre-merge review of this change is on record" |
  | another destination; a pending entry whose target is partial (`full:false`) with an outage | `false/null` |
  | an `unavailable` line for the pending nonce written straight into the file with `error_class` `serverOverloaded`, or with `checkpoint` `spec` | `false/null`, and the review reads `pre-merge/pending` |
  | `on_record` and `on_record_branch` for the open case | list `pre-merge/unavailable <nonce> at …` |

- [ ] **Step 2: Run** `./tests/xreview-ledger.test.sh`; the new cases fail, every old one passes.

- [ ] **Step 3: Implement.**
  - Constants: `OUTAGE_CLASS = "usageLimitExceeded"`, `OUTAGE_HOURS = 24`, `CHECKPOINTS = ("spec", "plan", "pre-merge")`, `PLAIN_PACKETS = ("full", "delta")`, `FAILED_TURN = "xreview-rpc: reviewer turn failed: "`.
  - `read_entries(path, skipped=None)`: when `skipped` is a list, append the line number of every line that is not a JSON object: one that does not parse, and one that parses to anything else (`null`, a list). Behaviour without it is unchanged.
  - `append` keeps its validation (kinds `pending` and `receipt` only) and hands the write to a new `write(common, entry)`, which is today's body from `path = ledger_file(common)` on. `outage` calls `write` directly.
  - `is_outage(entry)`: `v == 2`, `kind == "unavailable"`, `nonce` a non-empty string, `error_class == OUTAGE_CLASS`.
  - `usage_limit(err_file)`: True only when the file reads as UTF-8, exactly one of its lines starts with `FAILED_TURN`, and the rest of that line is one JSON value (`json.loads`) that is a dict whose `codexErrorInfo == OUTAGE_CLASS`. Any error reading or parsing is False.
  - `outage(repo, turns, nonce, err_file)`: returns `None` when `usage_limit` is False. Otherwise it raises `Fail(why)` at the first condition of spec entry 7 that does not hold, in this order, and else returns `write(common, entry)`:
    1. `nonce` matches `\A[A-Za-z0-9_-]+\Z`.
    2. The turn record `<turns>/<nonce>` is exactly one line ending in a newline, of four non-empty fields split on single spaces; the third is in `CHECKPOINTS`.
    3. `<turns>/<nonce>.answered` reads exactly `<thread> <turn>\n`, the record's first two fields.
    4. Neither `<turns>/<nonce>.slices` nor `<turns>/<nonce>.merged` exists (`os.path.lexists`).
    5. `<turns>/<nonce>.targets` is one JSON dict with `nonce` equal to the nonce and `checkpoint` equal to the record's; `targets` is a list of dicts, each with `packet` in `PLAIN_PACKETS` and `repo` a non-empty string; they name at most one repository.
    6. `pre-merge`: exactly one repository, and `common` is it. Otherwise `common = common_dir(repo)`.
    7. In `common`'s ledger (absent: no entries), among the v2 entries of this nonce: no receipt; for `pre-merge` exactly one `pending`, whose `checkpoint` is `pre-merge` and whose `targets` is a non-empty list of dicts each with `packet` in `PLAIN_PACKETS`; for `spec` and `plan` no `pending`.
  - `main`: `outage` with four arguments. `None` is exit 1 with no output; a `Fail` from it prints the interface's stderr line (prefix the reason) and exits 1; a result is printed, exit 0.
  - `states_of`: first collect `out = {e["nonce"] for e in entries if is_outage(e)}`. After the loop, a state whose kind is `pending` and whose nonce is in `out` becomes `dict(entry, kind="unavailable")`: the pending entry's own targets and `dispatched_at`, under the other kind. The loop's kind filter is unchanged, so an outage entry is never a state by itself. `decide` already passes only entries whose `checkpoint` is `pre-merge`, so a `spec` or `plan` outage entry never marks a pre-merge review.
  - `describe`: the state word is the verdict for a receipt, else the entry's `kind`.
  - `decide`: add `"unavailable": None` to `out`; read the ledger with `skipped`. In the `elif reviews:` branch, when the latest state's kind is `unavailable`, `why = outage_closed(reviews, skipped)`: the first of
    1. `skipped` is not empty: `line <n> of the ledger cannot be read`;
    2. the latest's `dispatched_at` does not match `AT_FORMAT`, does not parse (`datetime.strptime(..., "%Y-%m-%dT%H:%M:%S.%fZ")`, as UTC), lies after now, or more than `OUTAGE_HOURS` before it: `its dispatch is not within the last 24 hours`;
    3. another review in `reviews` has kind `pending`: `<describe> is still open`;
    4. the latest receipt among `reviews`, if any, has a verdict other than `approve`: `the latest verdict on this change is <describe>`.
    With no `why`, set `out["unavailable"] = latest["nonce"]`. Reasons, no final period: open, `the latest review of this change is <describe>, not an approval; Codex was out of usage, so gh pr create, glab mr create and az repos pr create pass with a title that starts with [no Codex review], and no merge does`; closed, `the latest review of this change is <describe>, not an approval, and the outage opens nothing: <why>`. Every other kind keeps today's reason, word for word.
  - Update the docstring's command list, `USAGE`, and the `append` and `decide` lines.

- [ ] **Step 4: Run** `./tests/xreview-ledger.test.sh` (all pass) and `/usr/bin/python3 -m py_compile dot_claude/xreview-ledger.py`.

- [ ] **Step 5: Revert check** on five cases: the `.answered` condition, the sliced pending entry, the 24-hour bound, the earlier `changes`, the unreadable line. Remove the rule, see the case fail, restore.

### Task 2: The guard opens creation only, with the title marker

**Depends on:** Task 1 (`decide`'s `unavailable` key)

**Files:**
- Modify: `dot_claude/xreview-guard.py` (`check`, `judge_create_cli`, `judge_az`, two constants)
- Test: `tests/xreview-guard.test.sh`

- [ ] **Step 1: Write the failing cases** in `tests/xreview-guard.test.sh`, in a new section. A helper `outage <repo> <range> [hours-ago]` records one pending review of the range as `review` does (its `dispatched_at` that many hours ago, default now) and appends the interface's `unavailable` line for its nonce straight to `$(L path <repo>)` with `jq -nc`. Use `decision`, `reason` and `denies`.

  | Command | Expect |
  |---|---|
  | `gh pr create --head feature --base main --title "[no Codex review] Add x" --body b` | allow |
  | `gh pr new …` the same; `-t` for `--title`; the title in single quotes; `--title="[no Codex review] Add x"`; a title that holds an escaped quote (`--title "[no Codex review] say \"x\""`) | allow |
  | `glab mr create --source-branch feature --target-branch main --title "[no Codex review] Add x" --description d`, and the same with `--draft` | allow |
  | `az repos pr create` on the suite's Azure fixture, the outage recorded for exactly its change and destination, `--title "[no Codex review] Add x"` | allow |
  | each of the three with a title that lacks the marker, has it later (`Add x [no Codex review]`), or in another case (`[No Codex Review] x`) | deny; the reason names `[no Codex review]` |
  | each with no title; gh with `--fill` and no title | deny, same reason |
  | the title unquoted with its spaces escaped (`--title [no\ Codex\ review]\ Add\ x`) | allow: the guard checks the value it reads, not how the shell expands it (spec entry 7, Accepted limits) |
  | `--title "$T"`; `--title "[no Codex review] $(x)"`; `--title` twice | deny |
  | the marked `gh pr create` with `--editor`, and with `-e` | deny; the reason names `--editor` |
  | `gh pr merge 7 --merge --match-head-commit <head>`; `glab mr merge 7 --sha <head> --auto-merge=false`; `git merge feature` on main, each spelt as the suite's passing case | deny, the reason holds `not an approval` |
  | the REST creates, each spelt as the suite's existing passing case for that endpoint, with a marked `title` field | deny, the reason holds `not an approval`; with an approving receipt instead they pass, in the same section |
  | the marked `gh pr create` when the dispatch is 25 hours old; when a `changes` receipt precedes the outage; when the branch head moved after the dispatch | deny |
  | an approved change with a marked title, with no title, with `--editor` | allow: an approval never reads the title |
  | no entry at all, marked title | deny, with today's reason |

- [ ] **Step 2: Run** `./tests/xreview-guard.test.sh`; the new allow cases fail.

- [ ] **Step 3: Implement.**
  - `NO_CODEX = "[no Codex review]"` and one message, `NEEDS_MARKER`: creation passes during the outage only with a literal `--title` that starts with the marker, and without gh's `--editor`; the `cross-review` skill's "Codex out of usage" holds the steps.
  - `check(...)` takes one more keyword argument, `title=None`: a function returning the literal title or `None`, or raising `Deny`. After `if d["allow"]: return`: when `title is not None` and `d.get("unavailable")` is a non-empty string, call it; return when the result is a string starting with `NO_CODEX`; otherwise the denial's text gets `NEEDS_MARKER` appended. The title is read only on this path.
  - **Nothing about the shell's expansion of the title is checked.** The guard's words have lost their quoting, and the check is on the value alone: no search for quotes in the command text, no pattern match against the directory (spec entry 7, Accepted limits).
  - `judge_create_cli` passes a function that, for gh, raises `Deny` (naming `--editor`, with `NEEDS_MARKER`) when `flag_on` holds for `-e` or `--editor`, and returns `one(flags, ("-t", "--title"), "--title")`. `judge_az` passes `lambda: az_one(opts, ("--title",), "--title")` (az's `-t` is the target branch).
  - `judge_create_gitlab_api`, `judge_create_github_api`, the merge judges and `judge_git_merge` are not touched.

- [ ] **Step 4: Run** `./tests/xreview-guard.test.sh` and `./tests/xreview-guard-cli.test.sh` (all pass) and `py_compile`.

- [ ] **Step 5: Revert check** on a REST-create case and one merge case (pass `title` there: they must fail), and on the `--editor` case.

### Task 3: `xreview` records the answered turn and asks the rule

**Depends on:** Task 1 (the `outage` command)

**Files:**
- Modify: `dot_local/bin/executable_xreview` (`_dispatch_turn`, `_collect_fail`, `cmd_dispatch`'s cleanup list, the comment above `COLLECT_BUDGET_DEFAULT`, `usage`)
- Test: `tests/xreview.test.sh` (heavy; run it by its exact path, about 9 minutes)

- [ ] **Step 1: Write the failing cases** in `tests/xreview.test.sh`, beside the existing failed-turn cases (F4). The `xreview-rpc` stub's `turn-wait` gains one knob: when `RPC_WAIT_ERR` is set it prints that text on stderr before exiting. The usage-limit line is the one in Task 1's `limit` helper.

  | Case | Expect |
  |---|---|
  | a dispatch whose `turn/start` answered | `turns/<nonce>.answered` is `<thread> <turn>` |
  | a dispatch whose `turn/start` exits 6 | no `.answered` file |
  | pre-merge dispatch, `turn-wait` exits 1 with the usage-limit line | exit 7; the stderr line of Interfaces; nothing on stdout; the ledger holds `pending` and `unavailable` for the nonce and no receipt; `xreview-ledger decide` for the change gives `unavailable` the nonce |
  | collect the same nonce again | exit 7; still one `unavailable` entry |
  | a `spec` dispatch with no `--diff`, the same failure | exit 7; `xreview receipts` prints a line with its nonce, `unavailable` and `spec` |
  | `serverOverloaded` | exit 1; today's `the reviewer turn failed … report this and stop`; no `unavailable` entry |
  | exit 1 with no failed-turn line (today's F4) | unchanged |
  | exits 3, 4 and 5 from `turn-wait`, each with the usage-limit line on stderr | today's exit and message for that status; no entry |
  | the exit-6 dispatch above, collected with the usage-limit failure | exit 1; no entry |
  | a sliced round whose first slice approved and whose second fails with the usage-limit line | exit 1; no entry |

- [ ] **Step 2: Run** `./tests/xreview.test.sh`; the new cases fail.

- [ ] **Step 3: Implement.**
  - `_dispatch_turn`: in the branch where `turn/start` answered and the id-form record was moved into place, write `printf '%s %s\n' "$thread" "$turn" > "$dir/turns/$nonce.answered"`, best effort (`2>/dev/null || true`), with one comment line saying what reads it. `cmd_dispatch`'s pre-turn cleanup loop (`for s in targets shown slices`) gains `answered`.
  - `_collect_fail`: before its `case`, `if [ "$rc" = 1 ] && ledger outage "$(pwd)" "$dir/turns" "$nonce" "$werr" >/dev/null; then` print the Interfaces line on stderr and `exit 7`. The ledger's own stderr line passes through. Nothing else changes: the `case` and its messages stay as they are. No check of `sliced` or of any file is added in bash; the rule is the ledger's.
  - Name exit 7 in the comment above `COLLECT_BUDGET_DEFAULT` and in `usage` under `collect`.

- [ ] **Step 4: Run** `./tests/xreview.test.sh` (all pass) and `bash -n dot_local/bin/executable_xreview`.

- [ ] **Step 5: Revert check** on the `serverOverloaded` case (make the rule accept any class in a scratch copy named by `XREVIEW_LEDGER`: it must fail) and on the exit-6 case (write `.answered` there too: it must fail).

### Task 4: The skills take the new path

**Depends on:** none (the names are fixed under Interfaces)

**Files:**
- Modify: `dot_claude/skills/cross-review/SKILL.md`, `dot_agents/skills/merge-request/SKILL.md`, `dot_claude/skills/autonomous-run/SKILL.md`
- Modify: `tests/fixtures/agent-instructions/rules.tsv`
- Test: `tests/agent-instructions.test.sh`, `tests/agent-skills.test.sh`, `tests/xreview-skill.test.sh`

**Why `autonomous-run` is touched.** The spec's table gives increment 3 the `cross-review` and `merge-request` skills. Increment 1 wrote the interim rule into `autonomous-run` as well: its "Codex cannot review" bullet lists "or Codex is out of usage". Left there it contradicts this increment. The file is inside the mandate's `May touch`; it is recorded under Rulings in the PR.

- [ ] **Step 1: Change the pins first** in `rules.tsv` (they fail until the text follows). A row's terms sit in one block; terms are case-sensitive substrings after whitespace collapses; a `yes` row keeps every clause.
  - `ar-codex-refuses`: replace exactly two terms, `or Codex is out of usage` and `park the review like a stop`, by one term that spans the new join, ``(report it, never re-dispatch), park the review like a stop``. Every other term stays, `Michael's call: report this and stop.` included. Putting the outage clause back then fails the row.
  - `cr-run-refusal`: replace the term `Codex being out of usage parks it the same way, and a child whose spec review cannot run waits.` with `A child whose spec review cannot run waits.`
  - New rows, each directly after the row it belongs with, each `yes`, its terms covering every clause of its block below: `ar-codex-out` (`autonomous-run`, anchor `**Codex out of usage.**`), `cr-out-entry`, `cr-out-premerge`, `cr-out-back`, `cr-out-checkpoint` (`cross-review`), `mr-no-codex-title` (`merge-request`).

- [ ] **Step 2: Run** `./tests/agent-instructions.test.sh`; the new and changed rows fail.

- [ ] **Step 3: `autonomous-run`.** In "While the run waits", the bullet **Codex cannot review.**: delete `, or Codex is out of usage` (re-wrap, change no other word). Add one bullet directly after it:

  > - **Codex out of usage.** When `xreview collect` exits 7 it has recorded the outage, and the review is not parked. At a spec or plan checkpoint `sp-architect` reviews in Codex's place and the run goes on. At pre-merge Claude's review stands in, the PR opens marked `[no Codex review]`, and the pre-merge dispatch is retried; the run then ends once a retried round has approved or its 24 hours are up. The `cross-review` skill's "Codex out of usage" holds the steps for both. A usage limit that `collect` does not record (exit 1) parks the review like any other failed turn.

- [ ] **Step 4: `cross-review`.** In "In a run", replace the sentence `Codex being out of usage parks it the same way, and a child whose spec review cannot run waits.` with `A child whose spec review cannot run waits. A Codex outage that collect has recorded (exit 7) does not park it: Codex out of usage, below.` In "Dispatching", after the paragraph on exit 3, add: `**Exit 7 — Codex is out of usage,** and the ledger says so: see Codex out of usage.` Add a section after "In a run", each bullet one block:

  > ## Codex out of usage
  >
  > - **The entry.** `xreview collect` exits 7 when the reviewer turn failed on Codex's usage limit and it has recorded that: an `unavailable` entry for the nonce in the ledger. Only `xreview` writes one, and only from Codex's own error: never bring an outage about, and never write an entry by hand. It records only a plain dispatch: one repository, not sliced, a turn that `turn/start` answered. Anything else exits 1 like every failed turn, and the review is parked as "In a run" says. What follows applies in a run (under a mandate, or a small change from its brief).
  > - **Pre-merge.** The `sp-architect` whole-range review stands in and is declared to `merge-state`. For 24 hours from the dispatch the gate lets `gh pr create`, `glab mr create` and `az repos pr create` through for exactly that change and destination, only with a literal `--title` that starts with `[no Codex review]`, and never with gh's `--editor`. It still denies every merge and every REST create. It stays closed while Codex's latest verdict on that same change is not an approval or another dispatch of it is pending: an outage never clears findings. `merge-state` then reads `check first` and names the ledger's reason. The way past it is never `XREVIEW_GUARD=off`.
  > - **When Codex is back.** Retry the pre-merge dispatch on a background timer, hourly, for at most 24 hours. Findings of a round that runs are fixed as always. When a round approves the head, remove the title marker (`gh pr edit <n> --title …`, `glab mr update <n> --title …`; on Azure hand Michael the command) and run `merge-state` again, pasting its three fields. After 24 hours stop: the PR's title and merge state still say what is owed, and the final report names it.
  > - **A spec or plan checkpoint.** Only when the line's own dispatch for that checkpoint ended in an `unavailable` entry, `sp-architect` reviews in its place, cold. The substitute is bound to that dispatch: name its nonce, which `xreview receipts` shows with that checkpoint and branch; another line's outage is not this line's. Record it under "Decisions made without you", so the PR is `check first`. A child's spec then carries `**Sign-off:** delegated under that mandate; Codex out of usage (xreview <nonce>, unavailable); sp-architect review of <40-character commit> approved its fit`, and the child's PR says so. Any other Codex failure does not open this route: the child waits.

- [ ] **Step 5: `merge-request`.** Add one bullet directly after the no-attribution bullet:

  > - **`[no Codex review]`.** A PR or MR opened while Codex is out of usage (the `cross-review` skill) has a title that starts with `[no Codex review]`, given literally with `--title` and inside quotes (unquoted, the shell may read the brackets as a pattern and replace the title): the gate passes its creation only with that marker. The marker says which review is owed; it is not attribution, and the no-attribution rule does not remove it. It comes off only once a pre-merge round has approved the head, together with a fresh `merge-state`.

- [ ] **Step 6: Run** `./tests/agent-instructions.test.sh`, `./tests/agent-skills.test.sh`, `./tests/xreview-skill.test.sh` (all pass). Revert check on `cr-out-premerge` (delete "every merge": the row fails) and `ar-codex-refuses` (put `, or Codex is out of usage` back: the row fails).

### Task 5: Finish

**Depends on:** Tasks 1 to 4

- [ ] **Step 1:** Mark this plan completed (a `**Status:**` line: executed on this branch, do not run it again). In the spec header set `**Status:** Implemented`, naming increment 2's PR #67 and this branch's pull request: this is the last increment. Commit. Nothing is committed after Step 5 except review fixes, and every such commit repeats Steps 2 and 5 on the new head.
- [ ] **Step 2:** `./tests/run.sh --changed` from this checkout; quote its heavy lines and totals as passed/total.
- [ ] **Step 3:** Run the change once as its user will, sandboxed, against a scratch `XDG_STATE_HOME`: build a plain dispatch's files and pending entry for this branch's change, run `xreview-ledger.py outage`, then feed `xreview-guard.py` a marked and an unmarked `gh pr create` payload and a `gh pr merge` payload; record the three decisions. `command chezmoi --source <checkout> apply --dry-run --verbose` shows only the files above (filter the settings diff as `AGENTS.md` says).
- [ ] **Step 4:** `change-facts origin/main...HEAD`; over 300 code lines is a split, recorded as a decision.
- [ ] **Step 5:** The `sp-architect` whole-branch review, then Codex's pre-merge review (`--diff origin/main...feat/autonomous-runs-codex-outage-2`), fix rounds as the `cross-review` skill says. Convergence is counted per round; two rounds in a row mostly about the previous round's fixes end this increment without a PR.
- [ ] **Step 6:** On the approved head, with no further commit: `merge-state main <head> … --boundary "the pre-merge gate: a creation-only opening on a recorded Codex outage"`, each decision as a `--check`, then the PR against `main`, ready for review, assigned to Michael. The PR is `check first`.

## Rulings to carry into the PR

- With the PR already open when the outage is recorded (a fix after its CI, a stacked PR's fresh review), the line puts the marker on the open PR's title and refreshes `merge-state` instead of parking; the spec's section does not name that case, and the marker is what it adds everywhere else.
- A run whose PR is marked `[no Codex review]` ends when a retried round has approved or its 24 hours are up, not on its CI; a run whose outage is recorded while the gate stays closed has no PR and ends as "Codex cannot review" says.
- "Codex cannot review" names a `collect` that exits 1 with `the reviewer turn failed`, which the new sentences point at; it parked before as well, by the message's own "report this and stop".
- The rule checks for a sliced round before the turn record, not fourth as Task 1 lists, so that a sliced round's refusal names slicing.
- No code for the error file lying in `TMPDIR`: writing a usage-limit line into it in the moment between a failed turn and the rule's read gains only the creation-only opening with the marked title; spec entry 7 now says so.

- No code for a task-review finding that deeply nested JSON in the error file or the targets file ends in a Python traceback: it still records nothing and exits 1, and no caller produces such a file (theoretical).

- The `cross-review` skill's line cap in `tests/xreview-skill.test.sh` goes from 267 to 304: the new section took the skill from 267 to 304 lines, and no clause is cut to make a number (the spec's line-budget rule).

- The guard checks the `--title` value it reads and not the shell's expansion of it; Michael decided this on 2026-12-01 (spec entry 7, Accepted limits).

- The gate requires the latest receipt, if any, to be `approve`, where the spec says "is not `changes`", and counts the 24 hours from the dispatch (spec entry 7).
- `autonomous-run`'s "Codex cannot review" bullet loses its outage clause, and the skill gains one bullet (Task 4).
- Each hourly retry that fails again is a new dispatch with its own entry, so the opening follows the latest failed dispatch of that exact change; the retry itself stops after 24 hours.
