# Pre-merge gate: weigh `gh signoff`, deny it to agents, pin and provision it

**Status:** Implemented (the pull request of branch `feat/gate-gh-signoff`)
**Date:** 2027-01-02
**Sign-off:** Michael, 2027-01-02, "go". Spec review: approve in round 7, no findings
(`xr-1798847615-bee01ce8`).
**Branch:** `feat/gate-gh-signoff`, in the `wt` checkout `~/.local/share/chezmoi-feat-gate-gh-signoff`,
from `main` at `a9cce46`
**Size:** about 25 lines of non-test code: one deny rule and its comment, one provisioning step
modelled on step 8a (the azure-devops extension, 12 lines), one checklist row, one pin line.
**Provisioning:** `gh-signoff-extension`
**Related:** `2026-11-12-xreview-trust-design.md` §5.2 (the deny rules), §5.5 (the canary), §7
(accepted limits); `2026-11-12-forge-push-protection-design.md` §1.1 (the agents' GitHub token);
`2026-11-21-xreview-guard-cli-pin-design.md` (the previous weighing, `gh event`)

## Summary

The gate's canary exits 2 on fenrir (`gh top level: added signoff`): the `gh signoff` extension,
which Michael keeps, was never weighed. This change:

- denies `gh signoff` to Claude Code sessions by permission rule: a signoff is his attestation;
- adds `signoff` to the canary's pin;
- provisions the extension on every Mac at one commit, which a checklist row verifies.

`dot_claude/xreview-guard.py` does not change. His choices: the deny covers the whole command,
reads included; the dependency is the commit fenrir runs; an upgrade shows as drift.

## Mandate

- **Goal.** The pre-merge gate's canary passes again with `gh signoff` weighed: a Claude Code
  session is denied the command, so it cannot sign off, install or uninstall in Michael's name
  under its plain spelling (§5 names what that leaves), and every Mac gets the extension the same
  way, at a pinned commit that the machine checklist verifies.
- **Done when.**
  1. `./tests/xreview-guard-cli.test.sh` exits 0 on fenrir, with `signoff` in `PIN_GH_TOP`.
  2. `Bash(gh signoff*)` is in the deny list of `dot_claude/modify_private_settings.json`, beside
     `Bash(glab stack*)`, and `tests/claude-settings.test.sh` pins it.
  3. `.scripts/provision.sh` installs the extension at the commit of §3 when its folder is missing;
     `.scripts/machine-checklist.tsv` has the row `gh-signoff-extension`, whose verify compares the
     installed commit; `tests/provision.test.sh` and `tests/provisioning.test.sh` pass.
  4. The trust spec's §7 line on `gh signoff` is not rewritten; this spec records the ruling.
  5. `./tests/run.sh --changed` passes and Codex's pre-merge review approves.
- **May touch.** This repository only: `tests/xreview-guard-cli.test.sh`,
  `dot_claude/modify_private_settings.json`, `tests/claude-settings.test.sh`, `.scripts/provision.sh`,
  `.scripts/machine-checklist.tsv`, `tests/provision.test.sh`, `tests/provisioning.test.sh`,
  `tests/subjects/`, `README.md` where it lists provisioning steps, `docs/superpowers/`. Must not
  touch `dot_claude/xreview-guard.py`, `dot_codex/`, or any other repository.
- **Increments.** One.
- **Dependencies.** `basecamp/gh-signoff`, https://github.com/basecamp/gh-signoff, commit
  `24f274070c9dfbb3916347dbf6f9d38d4fb64eca` (v0.2.1).
- **Pre-authorised actions.** None. Michael installed the extension on hercules himself.
- **Decisions I expect to make without you.**
  1. `gh extension install` turns out to need a login that provisioning does not have at that
     step: the step warns with the command and goes on, as step 8a does, and the checklist row
     reports the machine until it is installed. I do not add a login step.
  2. A review asks to gate or deny `gh signoff` inside `xreview-guard.py`: I rule against it (§4)
     and record the ruling; the guard is outside `May touch`.
  3. A review asks for the same deny in Codex's configuration: out of scope (`dot_codex/`), named
     in the PR as an accepted limit.

## 1. What `gh signoff` does

Read from the installed source (618 lines of bash, one file; it calls only `git`, `gh api`, `jq`).
Never run.

| Command | Effect |
|---|---|
| `gh signoff [create] [-f] [context…]`, also any bare word as a context | `POST repos/:owner/:repo/statuses/<HEAD>`: a `success` status `signoff` or `signoff/<context>`, described as "`<git user.name>` signed off". Without `-f` it refuses a dirty or unpushed tree. |
| `gh signoff install [--branch b] [context…]` | `PUT …/branches/<b>/protection`: replaces the branch's protection with one that requires only the signoff statuses. |
| `gh signoff uninstall [--branch b]` | `DELETE …/branches/<b>/protection`: removes all of it. |
| `check`, `status`, `version`, `completion`, `--help` | Read only. |

None proposes or lands a change, which is the gate's subject (trust spec §3.3). The first is a
status under Michael's identity, which trust spec §7 accepts as a limit by name. The other two
change forge settings, a stop for every agent.

## 2. What was measured (2027-01-01 and 2027-01-02)

- fenrir: gh 2.108.0, glab 1.141.0, both equal to the pin. The suite's only
  `INCONCLUSIVE:` line (the versions and the procedure follow it):
  `INCONCLUSIVE: gh top level: added signoff; removed none`. The six other groups match.
- fenrir's extension: `basecamp/gh-signoff` at `24f2740…`, a plain clone on its branch.
- hercules: no extension on 01-01; on 01-02, after Michael's install, the same commit, pinned
  (detached, with gh's `.pin-<commit>` file). This line does not read hercules again: from the
  merge on, the checklist row is what verifies each Mac.
- az: fenrir has azure-devops 1.0.8, hercules 1.0.12; the `az repos pr` names match the pin on
  fenrir. The version line is informational and stays as pinned.
- The agents' `GH_TOKEN` (forge-protection spec §1.1) has Metadata read, Contents read, Pull
  requests write and Issues write: no Commit statuses and no Administration permission. All three
  writes should therefore fail in an agent session. Not confirmed by running one.

## 3. Design

**Deny rule.** `"Bash(gh signoff*)"` joins the deny list with a comment: a status in Michael's name
and two branch-protection writes. It covers the reads too: the bare-word form makes every unknown
word a signoff, so no subcommand list is safe to allow, and agents read statuses with `gh api`.
It takes effect in Claude Code sessions after Michael's `chezmoi apply`.

**Pin.** `signoff` is added to `PIN_GH_TOP`, in sorted order. `PIN_VERSIONS` is unchanged. The
header's rule stays: an extension is pinned only when every machine has it, which §2 and the new
provisioning step make true.

**Provisioning.** A step after 8a in `provision.sh`, only when `gh` is on `PATH`: when
`$XDG_DATA_HOME/gh/extensions/gh-signoff` is missing, run
`gh extension install basecamp/gh-signoff --pin 24f274070c9dfbb3916347dbf6f9d38d4fb64eca` with stdin
from `/dev/null`; on failure warn with that command and go on. An existing folder is left alone,
whatever its commit: the checklist reports drift and Michael decides.

**Checklist row.** `gh-signoff-extension`, `all`, `script`, directly under
`azure-devops-extension`. Verify:
`[ "$(git -C "$XDG_DATA_HOME/gh/extensions/gh-signoff" rev-parse HEAD 2>/dev/null)" = 24f274070c9dfbb3916347dbf6f9d38d4fb64eca ]`.
It passes on fenrir's plain clone and on hercules' pinned one. A bump of the extension is a change
to this repository: the commit in both places, after reading the new code.

## 4. Rejected

- Leaving `gh signoff` undenied, relying on the token alone.
- Gating or denying it inside `xreview-guard.py`.
- Allowing the read-only subcommands.
- A canary that accepts a weighed extension as optional.
- A verify that checks only that the folder exists.
- Re-installing fenrir's copy with `--pin`.

## 5. Accepted limits

- The deny rule matches the plain spelling only. `gh -R x signoff`, an alias, a script or the three
  `gh api` calls themselves are not matched (trust spec §7, unchanged); the token is what stops the
  writes.
- Codex has no such rule and no such backstop. Its daemon starts with a clean environment and must
  hold none of Claude Code's `env` block, forge tokens included (`dot_local/bin/executable_codex-daemon`,
  spec 2026-12-25-codex-claude-import), so a `gh` it runs may resolve Michael's own login. This
  change covers Claude Code sessions only; `dot_codex/` is outside `May touch`.
- A Claude Code token later given Commit statuses or Administration permission removes that backstop.

## 6. Tests

- `tests/claude-settings.test.sh`: the pinned deny list gains `Bash(gh signoff*)`. Revert check:
  remove the rule from the template, the suite fails.
- `tests/provision.test.sh`: a `gh` stub that records its calls and creates the folder on
  `extension install`. Cases, modelled on N2: a run without the folder installs once, with `--pin`
  and the commit; a second run adds no call; a failing install does not end the run and the warning
  names the command; the install reads `/dev/null`.
- `tests/provisioning.test.sh`: the row passes the file's lint. Its verify is run as
  `machine-check.sh` runs it (`row_verify`, `run_verify`) with a stubbed `git`: HEAD at the commit
  passes, HEAD at another commit fails, a missing folder fails. The commit in the row equals the one
  in `provision.sh`, so the two cannot drift apart.
- `tests/xreview-guard-cli.test.sh` exits 0 on fenrir.

## Decisions made without you

### 1. Three more deny rules, for `gh extension exec signoff` (2027-01-02)

- **What came up.** The final whole-branch review found that gh has a second documented plain
  spelling for running an installed extension: `gh extension exec <name> [args]`, with `extensions`
  and `ext` as aliases of `extension` (`gh extension --help`). `Bash(gh signoff*)` does not match
  `gh extension exec signoff`, and §5 did not name that form.
- **Options.** (a) Name it in §5 as one more accepted limit, leaving the token as the only stop.
  (b) Deny the three spellings beside the first rule.
- **Taken: (b).** `"Bash(gh extension exec signoff*)"`, `"Bash(gh extensions exec signoff*)"` and
  `"Bash(gh ext exec signoff*)"` join the deny list and its pin in `tests/claude-settings.test.sh`.
  The goal is that a Claude Code session is denied the command under its plain spelling; this is a
  plain spelling gh documents, the deny list already carries the aliases of its other verbs, and
  the token backstop was never confirmed by a run (§2). Cost: three lines in two files, both
  inside `May touch`.
- **What stays a limit.** `gh extension exec` with a global option before it, and the other forms
  §5 lists.
- **To reverse.** Remove the three rules from `dot_claude/modify_private_settings.json` and from
  the pinned list in the suite.
