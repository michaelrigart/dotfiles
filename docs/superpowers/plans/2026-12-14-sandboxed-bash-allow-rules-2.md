# Sandboxed Bash and allow rules since 2.1.345, increment 2 — Implementation Plan

**Status:** Complete (branch `fix/strict-allowlist-comments`, PR #108); do not run it again. Task 4
Steps 5 to 7 check and review the commit that sets this, so PR #108 holds their outcome, not this
file.

> **For agentic workers:** this plan is run by the line's own session (small, tightly coupled
> comment work), task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the `strictAllowlist` comment in the settings and the two network comments in the
settings suite state the 2026-08-24 finding in the past tense and what `strictAllowlist` did on
Claude Code 2.1.346, with no setting, rule or value changed.

**Architecture:** comment-only edits in the jq modify script, so the rendered
`~/.claude/settings.json` stays byte-equal to main's; comment-only edits in the settings suite.

**Tech Stack:** jq program with `#` comments (`dot_claude/modify_private_settings.json`), bash
suite.

**Spec:** `docs/superpowers/specs/2026-12-14-sandboxed-bash-allow-rules-design.md` (signed at
`0e45051`), its decision 1, which defines this increment.

**Increment:** 2 of 2, branch `fix/strict-allowlist-comments`, stacked on increment 1 (PR #106,
branch `fix/sandboxed-bash-permission-change`). The texts start from increment 1's plan, Task 1
Step 4 and Task 2 Steps 3 and 5, rescoped below so that each statement names the version, mode and
key state the spec's Measurements give it, and no more.

## Global Constraints

- May touch only: the `strictAllowlist` comment in `dot_claude/modify_private_settings.json`, the
  comments at ~825 and ~997 in `tests/claude-settings.test.sh`, this plan, and the spec's Status
  and decision records. No setting, rule, value, label or assertion.
- Every 2.1.346 statement cites only the spec's Measurements. They scope the network cases so:
  with `strictAllowlist` off (auto mode), a command not declaring the host was refused with the
  key on and off, and one declaring it in `allowed_domains` went to the classifier and connected
  (key not named); with it on (auto mode), the tool refused the declaration and the plain command
  got 403 (key not named). A comment names the key only where the Measurements do.
- The 2026-08-24 statements are that date's record, commit `fdddcda` ("there is no prompt:
  autoAllowBashIfSandboxed suppresses it, so sandboxed curl to any host returned 200"), measured
  on Claude Code 2.1.241 (commit `4a98a25`: "Re-measured on 2.1.241"). Done-when 4 keeps them, in
  the past tense, and done-when 1 has each rewritten one name 2.1.241. Lines this increment does
  not rewrite (the earlier loss of the setting, the 2026-08-24 retest) stay as they are.
- No apostrophe in a settings comment: the jq program sits in a single-quoted bash string, so a
  `'` ends it. No backslash either.
- Comment lines stay within 100 columns, at the surrounding indentation. Nothing private: the
  repository is public.
- Size: the spec estimates about 13 lines of non-test code; more than 19 means a split.

## Review Focus

1. A comment edit that breaks the jq program: caught by the render check (Task 1 Step 2).
2. A claim widened past the Measurements (a key state, mode or version they do not name, a
   present-tense rule): the texts below are scoped; the reviews check them against the spec.
3. A stale phrase left behind: the spec's done-when 1 search (Tasks 1 and 2).
4. An edit outside a comment: Task 1 Step 3 and Task 2 Step 3 diff for `#` lines only.

---

### Task 1: The `strictAllowlist` settings comment

**Depends on:** none

**Files:**
- Modify: `dot_claude/modify_private_settings.json` (~668-672)

- [x] **Step 1: Replace the comment's first five lines** (from "strictAllowlist is what makes" to
  the line ending "It was reportedly enabled once before and lost, because this block is") with,
  at the same indentation (eight spaces), keeping the lines after them:

```
# strictAllowlist: until 2026-08-24 it was off, non-listed hosts were merely prompted,
# and autoAllowBashIfSandboxed suppressed that prompt too, so the allowlist was
# decorative (verified then on Claude Code 2.1.241: sandboxed `curl https://example.com`
# returned 200). On 2.1.346 in auto mode with it off, a command to an unlisted host was
# refused with the sandbox auto-allow on and off, and one that asked for the host in
# allowed_domains, a parameter of the Bash tool, went to the classifier, which let it
# connect. With strictAllowlist on, the tool rejected that request and the plain command was
# refused. It was reportedly enabled once before and lost, because this block is
```

- [x] **Step 2: Verify the render is byte-equal to main's** (spec done-when 5, in zsh, with this
  checkout as the branch). Expected output: `equal`.

```
r() { command chezmoi --source $1 cat ~/.claude/settings.json && print -n .; }
m=$(r ~/.local/share/chezmoi) b=$(r ~/.local/share/chezmoi-fix-strict-allowlist-comments)
[[ $m == *. && $b == *. ]] && print -rn -- ${m%.} | jq -e 'type == "object"' >/dev/null && print -rn -- ${b%.} | jq -e 'type == "object"' >/dev/null && [[ $m == $b ]] && echo equal
```

- [x] **Step 3: Verify:** the spec's done-when 1 search over `dot_claude` alone prints nothing and
  exits 1; `git diff -U0 dot_claude/` shows only `#` lines; no line over 100 columns.
- [x] **Step 4: Commit** `dot_claude/modify_private_settings.json`: "Settings: the strictAllowlist
  comment states its 2026-08-24 finding and 2.1.346".

### Task 2: The network test comments

**Depends on:** Task 1 (the comments cite the same measurements)

**Files:**
- Modify: `tests/claude-settings.test.sh` (~825-827, ~997-999)

- [x] **Step 1: The strictAllowlist note** (~825): replace the three lines from "The 2026-08-03
  note kept it off" to "silently-allow-anything vs block." with:

```
# The 2026-08-03 note kept it off to "be prompted rather than blocked". There was no prompt
# on Claude Code 2.1.241: autoAllowBashIfSandboxed suppressed it, so sandboxed curl to a
# non-allowlisted host just returned 200. The real choice was silently-allow-anything vs block.
# On 2.1.346 in auto mode with strictAllowlist off, a command to an unlisted host was refused
# with the sandbox auto-allow on and off, and one that asked for the host in allowed_domains, a
# parameter of the Bash tool, went to the classifier, which let it connect. With strictAllowlist
# on, the Bash tool rejected that request.
```

- [x] **Step 2: Section P's comment** (~997): replace the three lines from "Until 2026-08-24 this
  list was decorative" to "It had reportedly been enabled once and was" with:

```
# Until 2026-08-24 this list was decorative: without strictAllowlist a non-listed host was
# merely prompted, and autoAllowBashIfSandboxed suppressed the prompt, so sandboxed
# `curl https://example.com` returned 200 on Claude Code 2.1.241. On 2.1.346 in auto mode,
# with strictAllowlist on, the Bash tool rejected a per-command allowed_domains request for an
# unlisted host.
# It had reportedly been enabled once and was
```

- [x] **Step 3: Verify.** `git diff -U0 tests/` shows only `#` lines; `bash -n
  tests/claude-settings.test.sh` exits 0 silently; `./tests/run.sh claude-settings` passes
  (passed equals total); the spec's done-when 1 search over `dot_claude tests` prints nothing and
  exits 1; no line over 100 columns.
- [x] **Step 4: Commit** the suite: "Tests: the network comments state the 2026-08-24 finding and
  2.1.346".

### Task 3: Final checks, review and pull request

**Depends on:** Task 2

- [x] **Step 1:** `change-facts origin/fix/sandboxed-bash-permission-change...HEAD` counts at most
  19 lines of non-test code. More is a split, recorded as a decision under the spec.
- [x] **Step 2:** set the spec's Status to `In progress (increment 1: PR #106; increment 2: the
  pull request of branch fix/strict-allowlist-comments)`; commit. The spec becomes `Implemented`,
  and this plan complete, only in the final commit (Task 4 Step 4).
- [x] **Step 3:** `./tests/run.sh --changed` on that commit; read each `needs:` line; every run
  suite passes. `xreview-guard-cli` reading INCONCLUSIVE (exit 2, glab 1.139.0 installed against
  the pinned 1.138.0) is not this change. Run on `371dade` (the comments as reviewed): 79 suites
  run, 78 ok, `xreview-guard-cli` INCONCLUSIVE as above; `xreview`, `git-forge-guard`,
  `wt-functions` and `test-audit` skipped with "needs: heavy (no subject changed since cc4f186)".
- [x] **Step 4:** done-when 5 (Task 1 Step 2) and the done-when 1 search once more on that commit.
  On `371dade`: done-when 5 printed `equal`; the search printed nothing and exited 1.
- [x] **Step 5:** Codex pre-merge review against
  `origin/fix/sandboxed-bash-permission-change...fix/strict-allowlist-comments` (the
  `cross-review` skill); a fix round reruns Steps 3 and 4. Then push and open the PR against
  `fix/sandboxed-bash-permission-change`, assigned to Michael (the `merge-request` skill), with
  `merge-state --boundary --hold "until PR #106 merges and this PR has a fresh review against
  main"`. Approved on `2552f31`; PR #108 opened on it.

### Task 4: Retarget once increment 1 merges

**Depends on:** Task 3

- [x] **Step 1:** poll PR #106's state field only, on a background timer, for at most 24 hours.
- [x] **Step 2:** once it reads `merged`: `git fetch origin`; `git rebase --onto origin/main
  f1beb3d8a1082b9f9078443c91426d3654b8376f` (the lower tip this branch was stacked on, so only
  this increment's commits replay, however #106 was merged); `git log origin/main..HEAD` then
  lists only this increment's commits. Not needed: #106 landed as a merge commit (`05653f9`) that
  contains `f1beb3d` with the same tree, so without a rebase the log already lists only this
  increment's commits, and the commit ids recorded above stay valid.
- [x] **Step 3:** wait, on the Step 1 timer, until the main checkout is on `main` (`git -C
  ~/.local/share/chezmoi branch --show-current`), clean (`git -C ~/.local/share/chezmoi status
  --porcelain` prints nothing) and at `origin/main` (`rev-parse HEAD`); Michael pulls it after
  merging #106. If the 24 hours end first, stop here: nothing below is committed, the hold stays,
  and the final report says what is missing. It was on `main`, clean and at `05653f9`.
- [x] **Step 4:** set the spec's Status to `Implemented` (increment 1: PR #106; increment 2: PR
  #<this PR's number>); mark this plan complete; commit. This is the final commit.
- [ ] **Step 5:** rerun Task 3 Steps 3 and 4 on it, done-when 5 against the main checkout as
  Step 3 left it.
- [ ] **Step 6:** a fresh full-range Codex pre-merge round against
  `origin/main...fix/strict-allowlist-comments`; a fix round reruns Step 5.
- [ ] **Step 7:** after its approval: push the reviewed head (`git push --force-with-lease origin
  fix/strict-allowlist-comments` if the rebase moved it, else a plain push); retarget the PR to
  `main` (`gh pr edit <n> --base main`); confirm with `gh pr view <n> --json
  headRefOid,baseRefName` that the head is the reviewed commit and the base is `main`; then run
  `merge-state --boundary` again without `--hold`. Done-when 6 then holds.
