# Boundary review fixes: the mandate's queue check, wt-message's wait, provisioning checks

**Status:** In progress (branch `fix/merged-range-review-followups`)

**Sign-off:** pending

**Size:** about 30 lines of non-test code: `mandate` 10, `wt-message` 10, `configure.sh` 4,
`provision.sh` 1, `machine-checklist.tsv` 4 rows edited in place. One increment. Safety boundaries:
the stop-guard's `mandate end`, and the provisioning checks' read-only rule.

**Provisioning:** `tagteam-daemon`, `github-ssh`, `gitlab-ssh`, `sshd-key-only`: their verify
changes; no new step, and `chezmoi apply` deploys nothing new for them.

## Summary

The 2026-12-10 reviews of the merged PRs #46, #54, #87, #92 and #93 left 12 findings on safety
boundaries. Eight are fixed here, each test-first; four are ruled on, no change, as Michael
answered on 2026-12-10 (the two xreview-guard findings, Vorta's keychain item, Syncthing's user).
1. `mandate end` skips a queue note for another machine and decodes `\"` and `\\` in `Line`.
2. `wt-message` gives up 30 s after it first sees a dialog, however slow `hc get` is.
3. `configure.sh` installs tagteam's LaunchAgent without proxy variables; its row fails on a
   plist it cannot read.
4. `provision.sh` refuses a Vorta export that holds more than one JSON value.
5. The ssh rows never write `known_hosts`; `sshd-key-only` fails while sshd's config has a `Match`.
6. Nothing changes in `xreview-guard.py`, instruction files or skills.

## Mandate

- **Goal.** Every one of the 12 boundary findings of the 2026-12-10 merged-range reviews is fixed
  test-first or ruled on with evidence, in one PR that Michael merges.
- **Done when.**
  1. `mandate end` ignores a `doing` note whose `Machine` names another machine, and matches a
     `Line` that holds `\"` or `\\`: `mandate` cases.
  2. `wt-message` refuses 30 s after it first sees the dialog, however slow `hc get` is, and a
     hung `hc get` cannot hold it: `wt-message` cases.
  3. `configure.sh` runs `tagteam daemon install` with no proxy variable in its environment
     (`provision` case), and the `tagteam-daemon` verify fails on a missing or unreadable plist
     (`provisioning` case).
  4. `provision.sh` writes no `~/.vorta-init.json` from an export holding two JSON values:
     `provision` case.
  5. Every checklist verify that runs `ssh` passes `StrictHostKeyChecking=yes`, and the
     `sshd-key-only` verify fails while a `Match` line is in sshd's config: `provisioning` cases.
  6. The four rulings are in the PR, each with its evidence.
  7. `./tests/run.sh --changed` is green, Codex's pre-merge review approves, and the PR is open,
     ready for review, assigned to Michael, with its merge state.
- **May touch.** This repository only: `dot_local/bin/executable_mandate`,
  `dot_local/bin/executable_wt-message`, `.scripts/configure.sh`, `.scripts/provision.sh`,
  `.scripts/machine-checklist.tsv`; `tests/mandate.test.sh`, `tests/wt-message.test.sh`,
  `tests/provision.test.sh`, `tests/provisioning.test.sh` and their maps under `tests/subjects/`;
  `docs/superpowers/`. Outside it: this line's notes in the vault's `Queue/`. Not
  `dot_claude/xreview-guard.py`, and no instruction file or skill.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A fix whose test cannot be made to fail on main: the finding gets a ruling naming the attempt,
     not an untested change.
  2. A pre-merge finding outside these 12 that lies inside `May touch`: fixed here, test-first;
     anything else is recorded in the PR for Michael.
  3. A test that needs a timing bound: the bound is generous (a hang is caught by the suite's own
     timeout), never a tight elapsed-time assertion that a loaded machine breaks.

## Design

### 1. `mandate end`: the note's machine and its escapes (#92)

`mandate end` refuses while a queue note for this checkout says `doing` or `todo`. The vault syncs
between fenrir and hercules, so a note of a line on the other Mac that names the same absolute path
refuses here (`mandate:194`). And the reader strips a value's quotes without decoding the two
escapes the `queue` skill prescribes, so a path holding `"` or `\` never matches and the run ends
with its note open (`mandate:182`). Both came with the queue check of #92 (`db34248`).

- The front-matter reader also takes `Machine`. A `doing` or `todo` note is skipped when its
  `Machine` is set, is not `none`, and differs from `hostname -s` (case ignored). An empty or
  `none` value, or no output from `hostname -s`, leaves the path match alone to decide: dotfiles
  notes carry `Machine: none`, and an unknown host must not let a run end past its open note.
- A double-quoted value is decoded in one left-to-right pass: `\\` is `\`, `\"` is `"`, any other
  backslash stays as written. A bare value is not decoded.
- Tests, in the queue-note section: a `doing` note for this checkout with `Machine: otherbox`
  lets `end` through; with this host's name (a `hostname` stub on `PATH`), with `none`, and with no
  `Machine` it refuses; a checkout whose path holds `"` and `\`, written escaped in `Line`, refuses;
  `hostname` printing nothing still refuses. On main the `otherbox` case refuses and the escape
  case ends the mandate: both fail there.

### 2. `wt-message`: a wait bounded in time (#93)

Before it sends, `wt-message` waits while the recipient shows Claude Code's startup dialog. It
counts 30 one-second pauses, but each `hc get` to the other machine is unbounded, so slow probes
stretch the wait past 30 s and a hung one never ends (`wt-message:65–71`).

- Every `hc get` of this step runs under `/usr/bin/perl -e 'alarm shift; exec @ARGV' <secs>`, the
  bound `checkout-spaces:41` already uses. The first probe gets 30 s. When it shows the dialog, a
  deadline is set 30 s on (`EPOCHSECONDS`, `zsh/datetime` is loaded). Each later probe gets the
  seconds left, at least 1; past the deadline with the dialog still shown the script refuses as
  today. A probe the alarm ends exits non-zero, so the script refuses with "cannot establish what
  runs in …: nothing sent".
- Tests: the cases that count 30 sleeps and 31 probes are rewritten for the deadline, on a copy of
  the script whose 30 becomes 3. A fake `hc get` that shows the dialog and hangs on its second
  call: the script refuses within a 20 s cap (on main it hangs and the cap fails it). One that
  hangs on its first call: the same. One that shows the dialog and takes 1 s a call: the script
  refuses after at most 3 probes (on main 4; load only lowers the count). A dialog that closes
  before the deadline still sends.

### 3. tagteam's daemon without a proxy (#87)

`tagteam daemon install` writes the calling shell's proxy variables into its LaunchAgent.
`configure.sh:131–139` runs it bare, so a run from a shell with a proxy set leaves a daemon pointed
at a proxy that dies with that shell, and reports success. The `tagteam-daemon` row's
`[ -z "$(grep -i proxy <plist>)" ]` passes when the plist is missing or unreadable, since grep's
error prints nothing.

- `configure.sh` runs the install under `env` with `-u` for every exported variable whose name
  holds `proxy` in any case, the same test the row applies (an agent's sandboxed shell exports 21,
  among them `HTTP_PROXY`, `grpc_proxy`, `DOCKER_HTTP_PROXY`, `CLOUDSDK_PROXY_*`). Its comment and
  the row's step text say so.
- The row's last test becomes `{ /usr/bin/grep -qi proxy "$f"; [ $? -eq 1 ]; }`: only a readable
  plist that names no proxy passes.
- Tests: in `provision.test.sh` L2 the `tagteam` stub records the proxy names it sees; a run with
  `HTTP_PROXY`, `https_proxy` and `DOCKER_HTTP_PROXY` exported leaves it none. In
  `provisioning.test.sh` the row's verify runs in a scratch `HOME` with a `tagteam` stub reporting
  installed and loaded, as `herdr-app.test.sh` runs its row: it passes with a clean plist, and
  fails with one naming a proxy, with none, and with one it cannot read.

### 4. The Vorta export is one JSON value (#54)

`provision.sh:698` checks the 1Password export with `jq -e`, which judges the last value of a
stream, so an extra object before a valid profile passes and both are written to
`~/.vorta-init.json`. The check becomes `jq -es 'length == 1 and (.[0] | <the same predicate>)'`,
as `reconcile-agents.sh:213` does. Test: the bad-input loop of `provision.test.sh` gets the valid
export twice in a row.

### 5. Read-only ssh rows, and `Match` in sshd's config (#46)

- `github-ssh` and `gitlab-ssh`: `BatchMode=yes` and `UpdateHostKeys=no` do not stop a first
  host key being recorded when the user's ssh config says `StrictHostKeyChecking accept-new`.
  Both pass `-o StrictHostKeyChecking=yes`, which a command line sets over the config file.
  `provision.sh:436–446` enrols both host keys with `accept-new` before these rows matter.
- `sshd-key-only`: `sshd -G` ignores `Match` blocks, and evaluating them needs `sshd -T`, which
  needs root to read the host keys. With Remote Login on, the row also fails while a line starting
  with `Match` is in `/etc/ssh/sshd_config`, `/etc/ssh/sshd_config.d/*` or `/etc/ssh/crypto.conf`
  (the files the stock config includes; none holds one today), read with the same `[ $? -eq 1 ]`
  form. Its step text says to check such a block by hand. A `Match` added later shows ✗ until he
  looks; an `Include` of some other file is outside the check.
- Tests in `provisioning.test.sh`: a lint that every verify running `ssh` passes
  `StrictHostKeyChecking=yes`, which would also hold a later ssh row to the read-only rule. The
  `sshd-key-only` verify runs with `/etc/ssh` and `/usr/sbin/sshd` rewritten to a scratch folder
  and a stub, and a `launchctl` stub reporting Remote Login on: with a stock config and a hardened
  drop-in it passes; with a `Match` block added to the drop-in, and in a second case to the main
  file, it fails.

## Rulings (no change)

1. **xreview-guard `:1704`, the outage description file is not bound to its bytes (P1).** The
   draft state it protects is enforced nowhere: `CLI_VERBS` (`:877`) gates only create and merge,
   so `glab mr update <n> --ready`, a `--description-file` holding `/ready` and a `/ready` note
   all undo a draft ungated, and the guard's own advice (`:187`) names `glab mr update`. A writer
   able to swap the scratch file can run those. The merge gate never reads the draft state.
2. **xreview-guard `:1762`, Azure accepts `--description a b`.** The `=`-form rule exists for
   `$(cat …)`, whose output az could read as an option. For literal words `az_options` (`:1876`)
   reads `-`-words as az does, and `AZ_CREATE_ALLOWED` (`:1834`) denies every option not named;
   `AA15c` pins the form on purpose.
3. **Vorta's keychain item is not tied to the profile's repository (the `vorta` row).** Spec
   2026-11-25-script-provisioning-rows §4 chose "a `vorta-repo` item"; tying it to the repository
   rests on Vorta's keychain account scheme, which cannot be confirmed here (agents are denied
   `security find-generic-password`), and a wrong guess shows ✗ on a working machine.
4. **Syncthing's GUI username in argv (`provision.sh:547`).** The same spec, §3, specifies
   `--gui-user`; Syncthing has no stdin form for it, and the name is stored in clear in
   `config.xml`.

## Risks

- A wrong `hostname -s` (renamed Mac) makes `mandate end` skip a note named for this machine:
  the `identity` row keeps `HostName` equal to the machine's name.
- `env -u` names only variables set at the call; tagteam reading a proxy from a config file is
  outside this fix and the row still catches it.
- The `Match` test rewrites the row's paths: a row that stops naming `/etc/ssh` makes the rewrite
  a no-op, so the test first asserts the rewrite changed the text.
