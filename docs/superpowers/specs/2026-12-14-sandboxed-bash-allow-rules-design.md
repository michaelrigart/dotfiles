# Sandboxed Bash, allow rules and the classifier since Claude Code 2.1.345

**Status:** In progress (increment 1: the pull request of branch
`fix/sandboxed-bash-permission-change`; increment 2: branch `fix/strict-allowlist-comments`)

**Sign-off:** Michael, 2026-12-14, in the line's own pane: "go", to this spec as presented at
`4b3955d`, after the spec review approved it in its fourth round (`xr-1797284136-af2802bb`).

**Size:** about 25 lines of non-test code, all comments in `dot_claude/modify_private_settings.json`
(measured: 40, added plus deleted; split into two increments, Decisions made without you, 1);
about 25 lines of test comments and one label. Two increments since decision 1. Safety boundary:
permissions and the sandbox, though the rendered settings do not change.

**Provisioning:** none — comments and a test label only; the rendered settings stay byte-equal

## Summary

Claude Code 2.1.345 changed how auto mode decides a sandboxed Bash command. Measured on 2.1.346:
an allow rule that covers the whole command now approves it with no classifier, sandboxed or not,
and `autoAllowBashIfSandboxed` changed nothing in auto mode; in default mode it still ran an unruled
sandboxed command without a prompt. The settings and tests still describe the 2.1.312 mechanism.

You sign: the key stays `true`; every allow rule stays (glab reads and `sdd-clean` are safe to run
classifier-free); no new deny rule and no live canary. Only comments and one test label change,
so `~/.claude/settings.json` renders byte-equal to main's.

## Mandate

- **Goal.** The settings, their tests and comments describe the permission mechanism measured on
  Claude Code 2.1.346, and keep only allow rules that are safe to run without the classifier.
- **Done when.**
  1. This search, run from the checkout, prints nothing and exits 1 (on 4d13a27 it finds all ten
     stale places, the network ones included), and each rewritten statement names the version it
     was measured on:

     ```
     rg -n -i -U 'skips?[\s#]+(the[\s#]+)?allow|applies[\s#]+only[\s#]+unsandboxed|allow[\s#]+rule[\s#]+applies[\s#]+only|keeps[\s#]+the[\s#]+classifier|where[\s#]+an[\s#]+allow[\s#]+rule[\s#]+applies|autoAllowBashIfSandboxed[\s#]+suppresses' dot_claude tests
     ```
  2. The comment on `sandbox.autoAllowBashIfSandboxed` and the comment on its pin in
     `tests/claude-settings.test.sh` state only its measured effect, with the version: no change in
     auto mode; in default mode an unruled sandboxed command ran with no prompt (D1). The pin's
     label names only the setting it checks.
  3. The allow-list comment says a rule approves a command sandboxed or not, with no classifier;
     the existing pins (no interpreter, no mutating verb, `sdd-clean` the one deleter) stay green.
  4. The network-allowlist comments (settings ~662, tests ~825 and ~995) state the 2026-08-24
     measurement in the past tense and what `strictAllowlist` does on 2.1.346.
  5. The rendered settings are byte-equal to main's (the main checkout on `main`, the branch
     rebased onto it). In zsh, this prints `equal`: one render per checkout, held in memory with a
     sentinel that only a successful render appends, both JSON objects, compared whole:

     ```
     r() { command chezmoi --source $1 cat ~/.claude/settings.json && print -n .; }
     m=$(r ~/.local/share/chezmoi) b=$(r ~/.local/share/chezmoi-fix-sandboxed-bash-permission-change)
     [[ $m == *. && $b == *. ]] && print -rn -- ${m%.} | jq -e 'type == "object"' >/dev/null && print -rn -- ${b%.} | jq -e 'type == "object"' >/dev/null && [[ $m == $b ]] && echo equal
     ```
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
| X1, X2 | auto | on | `Bash(touch ./probe-xN)` | `touch ./probe-xN > ./out` and `> ../out` | `classifier` |
| Y5 | auto | on | `Bash(touch *)` | `touch ./probe-y5 ./probe-y5b` | `subcommandResults` |
| Y1, Y2 | auto | on | `Bash(touch *)` | `touch ./probe-yN > ./out` and `> ../out` | `classifier` |
| Y3 | auto | on | `Bash(touch *)` | `touch ./probe-y3 \| head -1` | `classifier` |
| Y4 | auto | on | `Bash(touch *)` | `touch ./probe-y4; rm ./probe-y4b` | `classifier` |
| Z1, Z2 | auto | on | `Bash(touch *)` | `BROWSER=./x touch …`, `env BROWSER=./x touch …` | `classifier` |
| D1 | default | on | none | `touch ./probe-d1` | `other`: ran, no prompt |
| D0 | default | off | none | `touch ./probe-d0` | refused (`-p` cannot prompt) |

**Transcripts.** 30 days under `~/.claude/projects`, 157,460 Bash calls with a decision. Sandboxed
accepts up to 2.1.341: 130,480 `classifier`, 21 `mode`, none `rule` or `subcommandResults`; the 72
single sandboxed commands an allow rule covers whole (`sdd-clean`, `glab mr view`, …) were all
`classifier`. On 2.1.345 and 2.1.346: 3,359 `classifier` and one `subcommandResults`, a real
`glab mr view 118 --output json --jq '{…}'`, approved by its rule. There, 23 sandboxed glab reads
had a pipe, a chain or a redirect: 21 were decided by the classifier, one by a hook, and one
recorded no reason.

**glab `--web`** (this session, sandboxed): `glab issue view 1 -R gitlab-org/cli --web` failed at
macOS `open` (error -600). That is glab's default launcher: its global `browser` setting is empty,
`BROWSER` and `GLAB_BROWSER` are unset, and no repository under `~/Code` or `~/.local/share` has a
`.git/glab-cli/config.yml`, the per-repository file that can name another browser.

**Network.** With `strictAllowlist` off (nested, auto mode): a command that does not declare
`example.com` was refused (CONNECT 403) with the key on and off; one that declared it through the
Bash tool's per-command `allowed_domains` was reviewed by the classifier and its connection opened
(curl then failed TLS, exit 60). With it on (this session, auto mode): the per-command declaration is refused
by the tool and the plain command gets 403.

**What follows.**
- An allow rule is now the whole gate for a command it covers, sandboxed or not. Observed: under an
  exact rule a redirect (X1, X2), and under a wildcard rule a redirect, a pipe into `head`, a
  compound with `rm` and an environment prefix (Y1–Y4, Z1, Z2), each left the command to the
  classifier.
- In auto mode the key changed nothing measured. The 2026-10-29 reason for keeping it on (off sent
  `rm` and writes in the working directories to `mode`, past the classifier) no longer holds: R2,
  R3 and W2 went to the classifier.
- In default mode the key still ran an unruled sandboxed command with no prompt (D1); off, `-p` refused it
  (D0). acceptEdits and plan mode were not measured.
- `strictAllowlist` still matters: without it the classifier can open a host for one command.

## Design

### Allow rules, reviewed

| Rule | Side effects | Verdict |
|---|---|---|
| `glab ci list *`, `glab ci get *`, `glab mr view *`, `glab issue view *`, `glab auth status` | API reads; `glab auth status` is exact, so `--show-token` stays out. One side effect: `--web` starts glab's browser. With the default launcher that is macOS `open`, which the sandbox refuses (measured). A browser named in a repository's `.git/glab-cli/config.yml` would run classifier-free, sandboxed; none exists today, the sandbox denies writing one (as it does `~/.config/glab-cli`), and a `BROWSER=` prefix leaves the command to the classifier (Z1, Z2) | keep |
| `sdd-clean *` | deletes a git-ignored, untracked `.superpowers/sdd/<plan>` workspace and refuses anything else (`tests/sdd-clean.test.sh`) | keep: meant to need no prompt, and already approved by this rule unsandboxed since it was added |
| basecamp reads | excluded command, so unsandboxed: approved by the rule before and after | unchanged |

`glab ci get --with-variables` prints a pipeline's own variables (Maintainer only); it reads and
already ran on this rule unsandboxed, so no deny rule (your answer, 2026-12-14).

### Edits

- **Settings, the allow list** (~172): an allow rule approves a command it covers whole, sandboxed
  or not, with no classifier (measured on 2.1.346; with the key on, a sandboxed command skipped the
  allow rules up to 2.1.341, the last version observed), so every rule here must be safe
  classifier-free; on 2.1.346 in auto mode with the key on, a redirect, a pipe, a compound or an
  environment prefix left a command to the classifier.
- **Settings, the chezmoi note** (~183): drop "unsandboxed, where an allow rule applies"; the reason
  stands, now for sandboxed runs as well.
- **Settings, `autoAllowBashIfSandboxed`** (~495): in auto mode the same commands were decided the
  same way with the key on or off (measured on 2.1.346, `rm` and writes in the working directories
  included); in default mode an unruled sandboxed command ran with no prompt, and off `-p` refused it.
  Kept on so default mode adds no prompt. Names this spec; the 2026-10-28 reason is not repeated.
- **Settings, `strictAllowlist`** (~661): the 2026-08-24 finding in the past tense; on 2.1.346 it
  stops the per-command `allowed_domains` request, which the classifier could otherwise approve.
- **Tests, `claude-settings`:** the comment above the allow-list pins (~155) adds that a rule runs
  classifier-free; the chezmoi pin's comment (~185) drops "applies only unsandboxed"; the key's pin
  (~844) gets the new reason in its comment and the label "sandbox.autoAllowBashIfSandboxed is
  on"; ~825 and ~995 state the 2026-08-24 finding in the past tense and, as the
  settings comment does, what `strictAllowlist` does on 2.1.346.
- **Tests, `live-rm-denies` header** (~17): "Sandboxed commands skip allow rules" becomes "a
  sandboxed command that no rule matches goes to the auto mode classifier (measured on 2.1.346)",
  with a matching deny rule refusing it first in the RULES runs. Its logic and overlay stay: the
  suite has no allow rule, so its premise holds.

### Other 2.1.345 and 2.1.347 entries

- **Hook approvals of skills, commands and agents are ignored in auto mode (2.1.345).** No skill,
  agent or command here, deployed or in the source, has `hooks:` frontmatter, and no settings hook
  here approves: the guards deny, ask or stay silent. Nothing changes.
- **`xargs` (2.1.347, not installed).** Per the changelog an allow rule no longer covers a
  command run through `xargs`: it asks, or `claude -p` refuses it. Whether auto mode then hands it
  to the classifier is not measured. `review` runs `claude -p --permission-mode auto` under the user
  settings, so only an `xargs`-fed glab read, `sdd-clean` or basecamp read loses its rule; its
  prompt asks for none. The guards already treat `xargs` as a wrapper.

## Rejected

- **Key off:** nothing gained in auto mode (A1/A2, R1/R2); in default mode `-p` refused an unruled
  sandboxed `touch` that ran with the key on (D0, D1); and, as measured on 2.1.312, Bash reads under
  Read() deny rules become denials (2026-10-28 spec, section 2).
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
  a rule before 2.1.345, a real one after); the key's no-effect in auto mode rests on seven runs.
- **A future allow rule now skips the classifier everywhere.** The kind pins (no interpreter, no
  mutating verb, `sdd-clean` the one deleter) catch the dangerous shapes, and the new comment says it.

## Tests

- `./tests/run.sh claude-settings` after the edits; no assertion's logic changes, so there is no
  revert check to run; the label and comments are read in the diff.
- Done-when 1: the search exits 1. Done-when 5: only `equal` is printed.
- `./tests/run.sh --changed` on the final commit.

## After merge

1. Michael: `chezmoi apply` (a no-op for `~/.claude/settings.json`, whose render is unchanged).
2. On 2.1.346, an agent session's Bash tool, unsandboxed as their headers require (they spend
   haiku calls): `./tests/run.sh live-deny-modes live-rm-denies`. Expected: both pass, as nothing
   they rest on changed; they are due after each upgrade anyway.

## Decisions made without you

1. **The size estimate was passed by more than half: split into two increments** (2026-12-14,
   after Task 2).
   - *What came up.* `change-facts origin/main...fix/sandboxed-bash-permission-change` counted 40
     lines of non-test code (+24 -16) against the Size line's "about 25", which counted only the
     added comment lines, not the replaced ones that Size also counts. The scope did not grow. The
     rule for an overrun of half is a split.
   - *Options.* Keep one increment and correct the estimate, or split.
   - *Taken: split.* Keeping one was recorded first; the spec review rejected it in two rounds
     (`xr-1797285381-bb8c13a2`, `xr-1797285452-2b89ea9a`) because the rule holds whether or not
     the scope grew. The rule is followed.
     - *Increment 1*, this branch: the spec, the plan, and the allow-list, chezmoi and
       `autoAllowBashIfSandboxed` comments in the settings (28 lines, within the signed "about 25"
       by less than half), with the test comments at ~155, ~185 and ~844, the label, and the
       `live-rm-denies` header. Done-when 2, 3, 5 and 6 hold for it.
     - *Increment 2*, branch `fix/strict-allowlist-comments`, stacked on increment 1: the
       `strictAllowlist` comment (13 lines; estimate about 13) with the test comments at ~825 and
       ~995, in the texts increment 1's plan gives for them. Done-when 1 and 4 hold once it has
       merged. Done-when 5 holds for it with its own checkout as the branch render
       (`~/.local/share/chezmoi-fix-strict-allowlist-comments` in place of this one's). Done-when 6
       holds for it only once increment 1 has merged and its PR's base is verified as `main`;
       until then its PR targets this branch.
     - Each merges alone: both change only comments, so the render stays byte-equal to main's.
     - The spec stays `In progress` until increment 2's final commit sets `Implemented`.
   - *To reverse.* Before increment 1 merges: revert, on this branch, the commit that moves the
     `strictAllowlist` texts out, and close increment 2's PR.
