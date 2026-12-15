# Sandboxed Bash and allow rules since 2.1.345 — Implementation Plan

**Status:** Complete for increment 1 (branch `fix/sandboxed-bash-permission-change`); do not
run it again. Increment 2 has its own plan.

> **For agentic workers:** this plan is run by the line's own session (small, tightly coupled
> comment work), task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the settings, their tests and comments describe the permission mechanism measured on
Claude Code 2.1.346, with no setting, rule or value changed.

**Architecture:** comment-only edits in the jq modify script, so the rendered
`~/.claude/settings.json` stays byte-equal to main's; comment and one label edit in the settings
suite; one header sentence in `live-rm-denies`.

**Tech Stack:** jq program with `#` comments (`dot_claude/modify_private_settings.json`), bash
suites.

**Spec:** `docs/superpowers/specs/2026-12-14-sandboxed-bash-allow-rules-design.md` (signed at
`0e45051`).

**Increment:** 1 of 2 since the spec's decision 1. Task 1 Step 4 and Task 2 Steps 3 and 5 moved to
increment 2 (branch `fix/strict-allowlist-comments`), whose line plans them from the texts here:
Task 3 takes them out of this branch.

## Global Constraints

- May touch only: comments in `dot_claude/modify_private_settings.json` (no setting, rule or
  value), `tests/claude-settings.test.sh`, the header comment of `tests/live-rm-denies.test.sh`,
  this plan and the spec's Status.
- Every rewritten statement names the version or date it was measured on; nothing claims a case
  the spec's Measurements do not hold (acceptEdits and plan mode were not measured).
- Comment lines stay within 100 columns, matching the surrounding indentation.
- Nothing private: the repository is public.
- No apostrophe in a settings comment: the jq program sits in a single-quoted bash string, so a
  `'` ends it (found in Task 1; the render check failed until the word was changed).

## Review Focus

1. A comment edit that breaks the jq program (an unclosed string, a `#` inside a string): caught
   by the render check in Task 1.
2. A rewritten comment that still matches the spec's stale-phrase search: caught by the search in
   Tasks 1 and 2.
3. A label change that also changes an assertion's logic: Task 2 diffs only comment and label
   lines.
4. A claim widened past the measurements (all modes, every redirect): the texts below are scoped;
   the pre-merge review checks them against the spec.
5. Gated suites: `live-rm-denies` is not run (unsandboxed, model); its logic does not change.

---

### Task 1: Settings comments

**Depends on:** none

**Files:**
- Modify: `dot_claude/modify_private_settings.json` (~172-174, ~183-186, ~495-499, ~661-668)

- [x] **Step 1: Replace the allow-list comment** (the three lines from "With the sandbox
  auto-allow on" to "section 2).") with, at the same indentation:

```
# An allow rule approves a command it covers whole, sandboxed or not, and auto mode then asks no
# classifier (measured on Claude Code 2.1.346). With the sandbox auto-allow on, a sandboxed command
# skipped the allow rules up to 2.1.341, the last version observed; the 2.1.345 changelog records
# the change. So every rule here must be safe to run classifier-free. Observed on 2.1.346 in auto
# mode with the sandbox auto-allow on: under an exact rule a redirect, and under Bash(touch *) a
# redirect, `touch ./f | head`, `touch ./f; rm ./g` and a BROWSER= prefix each left the command
# to the classifier (spec 2026-12-14-sandboxed-bash-allow-rules).
```

- [x] **Step 2: Replace the chezmoi note** (four lines from "NOTE: no chezmoi rule here.") with:

```
# NOTE: no chezmoi rule here. chezmoi diff and status run the modify_ scripts and templates of
# the writable source, so a rule, which applies sandboxed or not (measured on Claude Code
# 2.1.346), would run code an agent wrote with no classifier. chezmoi cat also runs op
# unsandboxed and can render private keys. All go to the auto-mode classifier.
```

- [x] **Step 3: Replace the `autoAllowBashIfSandboxed` comment** (five lines from "On: a
  sandboxed command skips") with:

```
# In auto mode switching this changed no decision measured on Claude Code 2.1.346: with it on
# or off a matching allow rule decided a sandboxed command, and the classifier decided an unruled
# one, rm and writes in the working directories included (with it on, a sandboxed command
# skipped the allow rules up to 2.1.341, the last version observed; the 2.1.345 changelog records
# the change). In default mode an unruled sandboxed command ran
# with no prompt, and with it off claude -p refused it. Kept on so default mode adds no prompt
# (spec 2026-12-14-sandboxed-bash-allow-rules).
```

- [x] **Step 4 (moved to increment 2): Replace the first three sentences of the
  `strictAllowlist` comment** (from
  "strictAllowlist is what makes" to "no prompt.") with, keeping the lines after them:

```
# strictAllowlist: until 2026-08-24 it was off, non-listed hosts were merely prompted, and
# autoAllowBashIfSandboxed suppressed that prompt too, so the allowlist was decorative
# (verified then: sandboxed `curl https://example.com` returned 200). On Claude Code 2.1.346 in
# auto mode, with it off an unlisted host was refused unless the command asked for it in
# allowed_domains, a parameter of the Bash tool, which the classifier could approve; with it on
# the Bash tool rejected that request for an unlisted host.
```

- [x] **Step 5: Verify the render is byte-equal to main's** (spec done-when 5, in zsh). Expected
  output: `equal`.

- [x] **Step 6: Verify the settings file is clean of the old mechanism:** the spec's done-when 1
  search over `dot_claude` alone. Expected: no output, exit 1.

- [x] **Step 7: Commit** `dot_claude/modify_private_settings.json`: "Settings: comments state the
  permission mechanism measured on 2.1.346".

### Task 2: Test comments and label

**Depends on:** Task 1 (the comments cite the same measurements)

**Files:**
- Modify: `tests/claude-settings.test.sh` (~155-157, ~183-186, ~821-826, ~843-847, ~994-995)
- Modify: `tests/live-rm-denies.test.sh` (~18-19)

- [x] **Step 1: The allow-list pins' comment** (~155): after "actually drives (glab, basecamp)."
  insert "A rule approves its command sandboxed or not, with no classifier (measured on Claude Code
  2.1.346, spec 2026-12-14-sandboxed-bash-allow-rules)." and rewrap the paragraph.

- [x] **Step 2: The chezmoi pin's comment** (~183-186): replace "and an allow rule applies only
  unsandboxed, so it would run code an agent wrote with no classifier." with "and an allow rule
  applies sandboxed or not (measured on 2.1.346), so it would run code an agent wrote with no
  classifier."

- [x] **Step 3 (moved to increment 2): The strictAllowlist note** (~822-824): "There is no
  prompt: autoAllowBashIfSandboxed suppresses it" becomes "There was no prompt:
  autoAllowBashIfSandboxed suppressed it"; after "The real choice was silently-allow-anything vs
  block." add "On Claude Code 2.1.346 in auto mode, with it off an unlisted host was refused unless
  the command asked for it in allowed_domains, a parameter of the Bash tool, which the classifier
  could approve; with it on the Bash tool rejected that request for an unlisted host."

- [x] **Step 4: The key's pin** (~843-847): replace its three comment lines with

```
# Kept on. In auto mode switching it changed no decision measured on Claude Code 2.1.346: with
# it on or off a matching allow rule decided a sandboxed command and the classifier decided an
# unruled one. In default mode an unruled sandboxed command ran with no prompt, and with it off
# claude -p refused it (spec 2026-12-14-sandboxed-bash-allow-rules).
```

  and its label with `"sandbox.autoAllowBashIfSandboxed is on"`. The jq expression and expected
  value stay.

- [x] **Step 5 (moved to increment 2): Section P's comment**
  (~994-995): "a non-listed host is merely prompted, and
  autoAllowBashIfSandboxed suppresses the prompt" becomes "a non-listed host was merely prompted,
  and autoAllowBashIfSandboxed suppressed the prompt"; after the sentence ending "returned 200."
  add "On 2.1.346 in auto mode, strictAllowlist also made the Bash tool reject a per-command
  allowed_domains request for an unlisted host."

- [x] **Step 6: The `live-rm-denies` header** (~18-19): "Sandboxed commands skip allow rules and
  the auto mode classifier decides." becomes "A sandboxed command that no rule
  matches goes to the auto mode classifier (measured on Claude Code 2.1.346), as in the BARE
  runs; in the RULES runs a matching deny rule refuses it first." Rewrap to 100 columns.

- [x] **Step 7: Verify.** `git diff -U0 tests/` shows only `#` lines and the one label string;
  `bash -n tests/claude-settings.test.sh && bash -n tests/live-rm-denies.test.sh` exits 0 silently;
  `./tests/run.sh claude-settings` passes (passed equals total); the spec's done-when 1 search over
  `dot_claude tests` prints nothing and exits 1.

- [x] **Step 8: Commit** both suites: "Tests: comments and the auto-allow label state the measured
  mechanism".

### Task 3: Take the `strictAllowlist` texts out

**Depends on:** Task 2, and the spec's decision 1 approved by its spec review

- [x] **Step 1:** restore, from `origin/main`, the `strictAllowlist` comment in the settings and
  the test comments at ~825 and ~995, leaving every other hunk; commit: "Settings and tests: the
  strictAllowlist comments move to the next increment".
- [x] **Step 2: Verify.** Done-when 5 prints `equal`; `./tests/run.sh claude-settings` passes; the
  done-when 1 search finds exactly three places, all `autoAllowBashIfSandboxed suppresses`: the
  `strictAllowlist` comment and the test comments at ~825 and ~995; `change-facts
  origin/main...HEAD` counts at most 37 lines of code (half again over "about 25").

### Task 4: Final checks

**Depends on:** Task 3

- [x] **Step 1:** the spec's Status stays `In progress`, naming this branch's PR once it exists
  (increment 2's final commit sets `Implemented`); mark this plan complete for increment 1; commit.
- [x] **Step 2:** `./tests/run.sh --changed` on that final commit; read each `needs:` line; every
  run suite passes.
- [x] **Step 3:** done-when 5 once more on the final commit, and the done-when 1 search as in
  Task 3 Step 2.
- [x] **Step 4:** Codex pre-merge review against
  `origin/main...fix/sandboxed-bash-permission-change` (the `cross-review` skill); a fix round
  reruns Steps 2 and 3. Then push and open the PR (the `merge-request` skill), declared with
  `--boundary`.
- [x] **Step 5:** open increment 2's line, stacked on this branch: `wt -C
  /Users/michael/.local/share/chezmoi-fix-sandboxed-bash-permission-change --no-focus
  fix/strict-allowlist-comments fix/sandboxed-bash-permission-change`, and brief its session with
  the spec, this plan and the increment (the `wt-line` skill). The brief says its done-when 5
  renders its own checkout, `~/.local/share/chezmoi-fix-strict-allowlist-comments`, as the branch,
  and its done-when 6 holds only once this branch has merged and its PR's base is `main`.
