# Little Snitch: what a restore loses, Implementation Plan (increment 3)

> **For agentic workers:** run it with the `plan-run` skill. Steps use checkbox syntax for
> tracking.

> **Executed 2026-12-20.** Tasks 1 and 2 and Task 3 Steps 1 and 2 are done; do not run them again.
> Task 3 Step 3 is the finish, which the line that ran this plan carries out.

**Goal:** Increment 3 of the Little Snitch agent access: the root helper maps the system user and
refuses a rule of a user outside the mapping; the command sends no temporary rule, checks the rules
that filter, and gives counts.

**Spec:** `docs/superpowers/specs/2026-12-18-little-snitch-agent-access-design.md` (signed at
d385025; Increments, 3; Decisions made without you, 10).

**Size:** about 110 lines of non-test code. Past 165 (half again), split it as a decision made
without Michael.

## Global constraints

- Never run `sudo`, the installer, the `littlesnitch` tool, `op`, or `little-snitch-rules` against
  the real helper. Every run is a suite's copy with stub tools.
- The pre-authorised actions belong to the line `feat/little-snitch-agent-access`. This line runs
  and parks none.
- Fixtures hold invented rules, hosts and programs only.
- A message gives counts, never a rule's text. The helper's stderr stays one line.
- The helper stays bash 3.2 with `/usr/bin/jq`; the command stays Python 3.9, standard library.
- Test first: each step's cases fail before its code is written, and pass after.

## Tasks

### Task 1: The helper maps user 0 and refuses a rule of an unmapped user

**Depends on:** none. **Who:** the controller. **Review:** task review (a safety boundary).

Files: `.scripts/little-snitch-root.sh`, `tests/little-snitch-access.test.sh`.

- [x] **Step 1, the cases** (in section A, beside A6 and A7):
  - A live `users` list of only uid 501 with a good input: exit 0, and the restore call's map
    argument is exactly `0 > 0, 501 > 501`.
  - A live list of 0 and 501 still gives `0 > 0, 501 > 501` (no double entry); a list of 501 and
    502 gives `0 > 0, 501 > 501, 502 > 502`.
  - Exit 65, `restore-model` never called, for an input rule with: a `uid` not in the live list
    (502); a `uid` that is a string, `null`, a float with a fraction, or negative; an `owner` that
    is another string, a number or `null`.
  - Exit 0 for input rules with `"owner": "system"` and no `uid`, with `"uid": 501`, with `"uid":
    0` when the list has no user 0, and with neither key.
- [x] **Step 2, the code.**
  - `MAP` is built from `[0] + [.users[].uid] | unique`, each as `"\(.) > \(.)"`, joined by `, `.
  - After `export_live` and the live-format test, and before `new.json` is built: every input
    rule must satisfy `(has("owner") | not) or .owner == "system"` and `(has("uid") | not) or`
    its `uid` is a number equal to one of those mapped ids. Otherwise `fail 65 "a rule belongs to
    a user that is not in the user mapping"`.
  - The header comment's exit list names the new refusal under 65.
- [x] **Step 3.** `./tests/little-snitch-access.test.sh`, then commit.

### Task 2: The command sends no temporary rule, checks rules that filter, and counts

**Depends on:** Task 1 (its suite reads the helper for the checks that both accept the same
input). **Who:** the controller. **Review:** task review (a safety boundary).

Files: `dot_local/bin/executable_little-snitch-rules`, `tests/little-snitch-rules.test.sh`.

- [x] **Step 1, the suite's fixture and stub.** The base live fixture gets no rule with a
  `lifetime` (its two temporary rules become permanent ones), and a `users` list of 501 with one
  rule of `"owner": "system"` and `"origin": "frontend"`, one with `"uid": 0` and one with `"uid":
  501`; an existing assertion that names the number of fixture rules follows the new number. The
  stub helper does what Little Snitch 7 does: on a restore, every rule with a `lifetime` that was
  live or is in the input is not kept as a rule, and is appended as an entry
  with action `suggestion` and origin `expiredTemporary`. A knob `drop-system` makes it drop the
  input's rules with `"owner": "system"` (the bug of 2026-12-20). The hercules cases that depended
  on the fixture's temporary rules move to the cases below. No assertion of an existing case is
  removed or weakened otherwise.
- [x] **Step 2, the cases.**
  - A rules file with a rule that has a `lifetime`, on the fenrir and on the hercules copy:
    refused, no helper restore, no restore folder, the message has the count.
  - fenrir, two temporary rules live (an allow and a deny), the file without them: the restore is
    open; its output says 2 temporary rules ended and counts the system user's rules; `rollback`
    exits 0, the permanent rules are live again, and its message says 2 temporary rules were not
    given back. The same through the undo timer: the state is `rolled-back` and the `timer` file
    carries the count.
  - fenrir, a suggestion in the live list that the stub changes on restore: the restore is open.
  - `drop-system` on the fenrir copy: the restore is rolled back and the rollback fails; the
    message holds the reason the restore was undone, with its counts (1 sent rule missing, 0 not
    sent), and the rollback's own counts; the state is `rollback-failed`.
  - `return-other` (existing knob): the message now has the counts.
  - A new rule, and a live rule, with a `uid` the export's `users` lacks, or an `owner` that is not
    `system`: refused before any helper restore, with the count; a rule with `"owner": "system"`
    and one with `"uid": 0` are accepted.
  - hercules: a live temporary deny (and an ask) refuses every restore, with the count, also a set
    that only adds an allow; a live temporary allow that the file carries as permanent is accepted,
    and `rollback` puts it live as permanent and says 1 allow was made permanent; the file leaving
    that allow out is refused (additions only).
  - The helper and the command accept the same owners: the suite runs the command's owner test and
    reads the helper's two conditions, as it already does for the rule actions.
  - A restore saved before this change, built by hand in the state folder as `open` with an
    `old-rules.json` that holds a temporary allow and a temporary deny: on the fenrir copy
    `rollback`, and in a second case the undo timer, send neither, end `rolled-back` and count 2
    not given back; on the hercules copy, with only the temporary allow saved, `rollback` sends
    it as permanent, ends `rolled-back` and counts 1 made permanent; with the temporary deny saved
    too, `rollback`, and in a second case the undo timer, call no helper restore, end
    `rollback-failed`, never `rolled-back`, and the message has the count of 1 and no "made
    permanent".
  - hercules, a live temporary allow carried as permanent, and the helper refuses the rollback
    (knob `refuse`): `rollback-failed`, and the message has no "made permanent". The same state,
    and the export after the rollback fails (the existing unchecked case's knob): `unchecked`,
    and the message has no "made permanent".
- [x] **Step 3, the code.**
  - `owner_ok(rule, mapped)`, with `mapped_users(config)`: the mapped ids are 0 and every `uid` of
    the configuration's `users` that is a number; a rule passes when it has no `owner` or it is
    `"system"`, and has no `uid` or it is a number among the mapped ids. `cmd_restore` counts the
    failing rules of the new list and of the live list, and refuses when either is not 0.
  - `cmd_restore` refuses a rules file in which any rule has a `lifetime` key, with the count.
  - Where `full_replace()` is false: before the additions-only check, live rules with a `lifetime`
    that are not allow rules refuse the restore, with the count.
  - `old-rules.json` and `state.json` keep their content and format: the live rules as they were.
    `sendable(old)` gives what a rollback sends, with two counts, and `do_rollback`, the one place
    a rollback is sent from, applies it to the rules it read: where `full_replace()` is true, the
    rules without those that have a `lifetime` (`ended` is their number); elsewhere, each allow
    with a `lifetime` loses that key (`kept` is their number), and when any other rule has a
    `lifetime`, `do_rollback` sends nothing, records `rollback-failed` and returns it with their
    count as the detail. The check after the rollback compares with what was sent.
    `cmd_restore` uses the same function for the number its second output line gives.
  - `returned(sent, back)` replaces `same_rules` for the two checks after a helper restore (the
    restore's and the rollback's): over the rules whose action is not `suggestion`, compared with
    `match_key` as multisets, it gives (sent and not back, back and not sent). Both 0 is a pass.
    `same_rules` stays for the test of the live rules against the named export.
  - Messages. A restore whose rules differ: `the rules that came back differ from <path>: <a> sent
    rule(s) missing, <b> that were not sent`. `do_rollback` also returns what made a rollback
    fail: the same two counts for the old rules, or the helper's exit. `rollback_message` puts the
    reason the restore was undone and that detail into the `rollback-failed` text too. The text
    of the one outcome that was read back and found right, `rolled-back`, ends with `temporary
    rules not given back: <ended>; allows made permanent: <kept>` when either is not 0, and the
    timer writes the same ending into its `timer` file. No other outcome carries those two
    counts: `unchecked` keeps its text, and a rollback that failed, is stuck or did not finish
    names only its own detail (the two comparison counts, the helper's exit, or the number of
    saved temporary rules that are not allow rules).
  - After the line `restore <n>: <count> rules in place, …`, which stays as it is, a second line:
    `rules of the system user in place: <s>; temporary rules ended: <ended>; temporary allows now
    permanent: <kept>`, where `<s>` counts
    the rules that came back with `"owner": "system"` or `"uid": 0`, an action that is not
    `suggestion` and an `origin` that is not `factory`.
  - The module's docstring says what a restore does to temporary rules.
- [x] **Step 4.** `./tests/little-snitch-rules.test.sh`, then commit.

### Task 3: The finish

**Depends on:** Tasks 1 and 2. **Who:** the controller.

- [x] **Step 1.** Read the README's Little Snitch section and the two checklist rows against the
  new behaviour; change a sentence only if it became untrue, with `tests/readme-little-snitch`.
- [x] **Step 2.** Run the command once as its user would, sandboxed: the suite's fenrir copy in a
  scratch home with the stub helper (export, restore, confirm). Record what it printed.
- [x] **Step 3.** `change-facts`, `./tests/run.sh --changed`, the final whole-branch review, the
  spec's Status and this plan's banner, Codex's pre-merge review, the PR with `--boundary`.

## Review focus

- Nothing can be restored before every refusal has been decided: the owner test, the `lifetime`
  test and hercules' two tests come before the restore's folder and timer exist.
- A lost or changed rule that filters always fails the check, on both Macs, after a restore and
  after a rollback.
- hercules: no path sends a rule with a `lifetime`; the additions-only check is not weaker.
- No count or message can carry rule text.
