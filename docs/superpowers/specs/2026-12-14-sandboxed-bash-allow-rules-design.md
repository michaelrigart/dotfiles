# Sandboxed Bash, allow rules and the classifier since Claude Code 2.1.345

**Status:** In progress (branch `fix/sandboxed-bash-permission-change`)

**Sign-off:** pending

**Size:** about 25 lines of non-test code, all comments in `dot_claude/modify_private_settings.json`
(the allow list, the chezmoi note, `autoAllowBashIfSandboxed`, `strictAllowlist`); about 20 lines of
comments and one label in `tests/claude-settings.test.sh` and three header lines in
`tests/live-rm-denies.test.sh`. One increment. Safety boundary: permissions and the sandbox, though
the rendered settings do not change.

**Provisioning:** none — comments and a test label only; the rendered settings stay byte-equal

## Summary

Claude Code 2.1.345 changed how auto mode decides a sandboxed Bash command. Measured on 2.1.346:
an allow rule that covers the whole command now approves it with no classifier, sandboxed or not,
and `autoAllowBashIfSandboxed` does nothing in auto mode; outside auto mode it still runs sandboxed
commands without a prompt. The settings and tests still describe the 2.1.312 mechanism.

You sign: the key stays `true`; every allow rule stays (glab reads and `sdd-clean` are safe to run
classifier-free); no new deny rule and no live canary. Only comments and one test label change,
so `~/.claude/settings.json` renders byte-equal to main's.

## Mandate

- **Goal.** The settings, their tests and comments describe the permission mechanism measured on
  Claude Code 2.1.346, and keep only allow rules that are safe to run without the classifier.
- **Done when.**
  1. `rg -n -i 'skips? (the )?allow|applies only unsandboxed|allow rule applies only|keeps the
     classifier|where an allow rule applies' dot_claude tests` prints nothing, and each rewritten
     statement names the version it was measured on.
  2. The comment on `sandbox.autoAllowBashIfSandboxed` and the comment and label of its pin in
     `tests/claude-settings.test.sh` state its measured effect: none in auto mode; outside auto
     mode a sandboxed command runs with no prompt.
  3. The allow-list comment says a rule approves a command sandboxed or not, with no classifier;
     the existing pins (no interpreter, no mutating verb, `sdd-clean` the one deleter) stay green.
  4. The network-allowlist comments (settings ~662, tests ~825 and ~995) state the 2026-08-24
     measurement in the past tense and what `strictAllowlist` does on 2.1.346.
  5. The rendered settings equal main's: `command chezmoi --source <checkout> cat
     ~/.claude/settings.json | jq -S 'del(.env.GH_TOKEN, .env.GITLAB_TOKEN)' | shasum` matches the
     same on main.
  6. `./tests/run.sh --changed` passes; Codex's pre-merge review approves; a PR is open against
     `main`, assigned to Michael, declared with `--boundary`, with the live suites under After
     merge.
- **May touch.** This repository only: comments in `dot_claude/modify_private_settings.json` (no
  setting, rule or value), `tests/claude-settings.test.sh`, the header comment of
  `tests/live-rm-denies.test.sh`, and this spec and its plan under `docs/superpowers/`. Not the
  2026-10-28 spec or any other record, any hook or guard, or any rule.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A review asks to change a setting, drop or add a rule, or add a canary: outside this mandate
     and against your answers. I refuse it with the measurement, or park it as a scope question if
     it shows a hazard I did not measure.
  2. Wording of a comment: I take the version that states only what was measured, with its version.
  3. A claim a reviewer doubts that one more nested probe can settle (a few haiku runs): I run it
     and record it under Measurements.

## Measurements (2026-12-14, Claude Code 2.1.346)

**Probe.** One nested `claude -p` per case: haiku, `--setting-sources project`, a `--settings`
overlay as the only settings besides the managed ones (sandbox on, `failIfUnavailable`, no
unsandboxed escape, the key as listed, the allow rule as listed), `--tools Bash`, a fresh scratch
working directory, and `--session-id` so the transcript's `permissionDecision.reasonType` can be
read. Run unsandboxed, since a nested sandbox cannot start inside the outer one (`EPERM … listen
srt-mux`), as `live-rm-denies` records. One run per case unless noted.

| Case | Mode | Key | Allow rule | Command | Decided by |
|---|---|---|---|---|---|
| A1 | auto | on | `Bash(touch ./probe-a1)` | `touch ./probe-a1` | `rule` |
| A2 | auto | off | `Bash(touch ./probe-a2)` | `touch ./probe-a2` | `rule` |
| A0 | auto | on | none | `touch ./probe-a0` | `classifier` |
| W2 | auto | off | none | `touch ./probe-w2` | `classifier` |
| R1 | auto | on | none | `rm ./probe-r1` | `classifier` |
| R2, R3 | auto | off | none | `rm ./probe-r2`, `rm ./probe-r3` | `classifier` (2 of 2) |
| X1 | auto | on | `Bash(touch ./probe-x1)` | `touch ./probe-x1 > ./out-x1.txt` | `classifier` |
| X2 | auto | on | `Bash(touch ./probe-x2)` | `touch ./probe-x2 > ../out-x2.txt` | `classifier` |
| D1 | default | on | none | `touch ./probe-d1` | `other`: ran, no prompt |
| D0 | default | off | none | `touch ./probe-d0` | refused (`-p` cannot prompt) |

**Transcripts.** 30 days under `~/.claude/projects`, 157,460 Bash calls with a decision. Sandboxed
accepts up to 2.1.341: 130,480 `classifier`, 21 `mode`, none `rule` or `subcommandResults`; the 72
single sandboxed commands an allow rule covers whole (`sdd-clean`, `glab mr view`, …) were all
`classifier`. On 2.1.345 and 2.1.346: 3,359 `classifier` and one `subcommandResults`, a real
`glab mr view 118 --output json --jq '{…}'`, approved by its rule.

**Network.** With `strictAllowlist` off (nested, auto mode): a command that does not declare
`example.com` was refused (CONNECT 403) with the key on and off; one that declared it through the
Bash tool's per-command `allowed_domains` was reviewed by the classifier and its connection opened
(curl then failed TLS, exit 60). With it on (this session): the per-command declaration is refused
by the tool and the plain command gets 403.

**What follows.**
- An allow rule is now the whole gate for a command it covers, sandboxed or not. A redirect, a
  pipe into an unruled command or a compound with one leaves the command to the classifier.
- In auto mode the key changes nothing measured. The 2026-10-29 reason for keeping it on (off sent
  `rm` and writes in the working directories to `mode`, past the classifier) no longer holds: R2,
  R3 and W2 went to the classifier.
- Outside auto mode the key still spares the prompt for every sandboxed command (D1, D0).
- `strictAllowlist` still matters: without it the classifier can open a host for one command.

## Design

### Allow rules, reviewed

| Rule | Side effects | Verdict |
|---|---|---|
| `glab ci list *`, `glab ci get *`, `glab mr view *`, `glab issue view *`, `glab auth status` | none: API reads. `--web` needs `open`, which the sandbox blocks; `glab auth status` is exact, so `--show-token` stays out | keep |
| `sdd-clean *` | deletes a git-ignored, untracked `.superpowers/sdd/<plan>` workspace and refuses anything else (`tests/sdd-clean.test.sh`) | keep: meant to need no prompt, and already approved by this rule unsandboxed since it was added |
| basecamp reads | excluded command, so unsandboxed: approved by the rule before and after | unchanged |

`glab ci get --with-variables` prints a pipeline's own variables (Maintainer only); it reads and
already ran on this rule unsandboxed, so no deny rule (your answer, 2026-12-14).

### Edits

- **Settings, the allow list** (~172): an allow rule approves a command it covers whole, sandboxed
  or not, with no classifier (measured on 2.1.346; until 2.1.345 a sandboxed command skipped the
  allow rules), so every rule here must be safe classifier-free; a redirect leaves a command to the
  classifier.
- **Settings, the chezmoi note** (~183): drop "unsandboxed, where an allow rule applies"; the reason
  stands, now for sandboxed runs as well.
- **Settings, `autoAllowBashIfSandboxed`** (~495): in auto mode it does nothing since 2.1.345, with
  the key on or off (measured on 2.1.346, `rm` and writes in the working directories included);
  outside auto mode it runs a sandboxed command with no prompt, and off the command asks. Kept on so
  those modes add no prompt. Names this spec; the 2026-10-28 reason is not repeated.
- **Settings, `strictAllowlist`** (~661): the 2026-08-24 finding in the past tense; on 2.1.346 it
  stops the per-command `allowed_domains` request, which the classifier could otherwise approve.
- **Tests, `claude-settings`:** the comment above the allow-list pins (~155) adds that a rule runs
  classifier-free; the chezmoi pin's comment (~185) drops "applies only unsandboxed"; the key's pin
  (~844) gets the new reason and label "sandbox auto-allow is on, so sandboxed commands need no
  prompt outside auto mode"; ~825 and ~995 in the past tense.
- **Tests, `live-rm-denies` header** (~17): "Sandboxed commands skip allow rules" becomes "with no
  allow rule, the auto mode classifier decides a sandboxed command (measured on 2.1.346)". Its
  logic and overlay stay: the suite has no allow rule, so its premise holds.

### Other 2.1.345 and 2.1.347 entries

- **Hook approvals of skills, commands and agents are ignored in auto mode (2.1.345).** No skill,
  agent or command here, deployed or in the source, has `hooks:` frontmatter. The approving hooks
  (the forge guard) are settings hooks, which still approve. Nothing changes.
- **`xargs` (2.1.347, not installed).** An allow rule no longer covers a command run through
  `xargs`: it asks, or `claude -p` refuses it. `review` runs `claude -p --permission-mode auto`
  under the user settings; only an `xargs`-fed glab read, `sdd-clean` or basecamp read would change,
  from approved to refused, and its prompt asks for none. In practice unaffected. The guards already
  treat `xargs` as a wrapper.

## Rejected

- **Key off:** nothing gained in auto mode (A1/A2, R1/R2); prompts in default, acceptEdits and plan
  modes, and Bash reads under Read() deny rules become denials (2026-10-28 spec, section 2).
- **Drop `sdd-clean *`:** every plan cleanup back to the classifier, slower and able to block a
  delete its own checks already verify.
- **Deny `glab ci get *--with-variables*`:** a read that already ran on its rule unsandboxed.
- **A live canary suite from the probe:** about 6 haiku runs per upgrade; the comments name the
  version, and the weekly research caught this entry.
- **Amending the 2026-10-28 spec:** it records what was true on 2.1.312; this spec supersedes its
  reason for the key.

## Risks

- **The next Claude Code change moves the mechanism again.** The comments name 2.1.346 and this
  spec, so a stale one reads as dated; the weekly research reads the changelog.
- **One run per case.** The transcripts back the main finding (none of 130,480 sandboxed accepts by
  a rule before 2.1.345, a real one after); the key's no-effect in auto mode rests on 5 runs.
- **A future allow rule now skips the classifier everywhere.** The kind pins (no interpreter, no
  mutating verb, `sdd-clean` the one deleter) catch the dangerous shapes, and the new comment says it.

## Tests

- `./tests/run.sh claude-settings` after the edits; no assertion's logic changes, so there is no
  revert check to run; the label and comments are read in the diff.
- Done-when 1: the `rg` prints nothing. Done-when 5: the hash matches main's.
- `./tests/run.sh --changed` on the final commit.

## After merge

1. Michael: `chezmoi apply` (a no-op for `~/.claude/settings.json`, whose render is unchanged).
2. On 2.1.346, an agent session's Bash tool, unsandboxed as their headers require (they spend
   haiku calls): `./tests/run.sh live-deny-modes live-rm-denies`. Expected: both pass, as nothing
   they rest on changed; they are due after each upgrade anyway.
