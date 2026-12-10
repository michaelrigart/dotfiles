# Boundary review fixes: the mandate's queue check, wt-message's wait, provisioning checks

**Status:** Implemented (branch `fix/merged-range-review-followups`, its PR against `main`)

**Sign-off:** Michael, 2026-12-10, in the line's own pane: "continue", to this spec as presented
at `4fdc8af`, after the spec review approved it in its fourth round.

**Size:** about 60 lines of non-test code: `mandate` 10, `wt-message` 40, `configure.sh` 4,
`provision.sh` 1, `machine-checklist.tsv` 4 rows edited in place. One increment. Safety boundaries:
the stop-guard's `mandate end`, and the provisioning checks' read-only rule.

**Provisioning:** `tagteam-daemon`, `github-ssh`, `gitlab-ssh`, `sshd-key-only`: their verify
changes; no new step, and `chezmoi apply` deploys nothing new for them.

## Summary

Of 12 boundary findings from the 2026-12-10 reviews of #46, #54, #87, #92 and #93, eight are fixed
test-first; four are ruled on as Michael answered (the two xreview-guard ones, Vorta, Syncthing).
1. `mandate end` skips a queue note for another machine and decodes `\"` and `\\` in `Line`.
2. `wt-message` gives up 30 s after it first sees a dialog, however slow or hung `hc get` is.
3. `configure.sh` installs tagteam's LaunchAgent without proxy variables; its row fails on a
   plist it cannot read.
4. `provision.sh` refuses a Vorta export that holds more than one JSON value.
5. The ssh rows never write `known_hosts` and end inside 20 s; `sshd-key-only` fails while sshd's
   config has a `Match` block or an `Include` it does not read.

## Mandate

- **Goal.** Every one of the 12 boundary findings of the 2026-12-10 merged-range reviews is fixed
  test-first or ruled on with evidence, in one PR that Michael merges.
- **Done when.**
  1. `mandate end` ignores a `doing` note whose `Machine` names another machine, and matches a
     `Line` that holds `\"` or `\\`: `mandate` cases.
  2. `wt-message` refuses 30 s after it first sees the dialog on a monotonic clock, however slow
     `hc get` is, and neither a hung `hc get` nor a child of it holding its output can hold it:
     `wt-message` cases.
  3. `configure.sh` runs `tagteam daemon install` with no proxy variable in its environment
     (`provision` case), and the `tagteam-daemon` verify fails on a missing or unreadable plist
     (`provisioning` case).
  4. `provision.sh` writes no `~/.vorta-init.json` from an export holding two JSON values:
     `provision` case.
  5. Every checklist verify that runs `ssh` reads no ssh config, passes
     `StrictHostKeyChecking=yes` and ends inside 20 s on a stalled server, and the `sshd-key-only`
     verify fails while sshd's config holds a `Match` line or an unknown `Include`, in any case or
     indentation: `provisioning` cases.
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
     cap), and deadline transitions run on a controlled clock, never a tight elapsed-time
     assertion that a loaded machine breaks.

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

- One limit, a deadline `wait=30` seconds on, read on the monotonic clock: `mono` prints it in
  milliseconds (`/usr/bin/perl`, `Time::HiRes`, `CLOCK_MONOTONIC`), so a wall-clock step cannot
  stretch it. The pause count goes: with real one-second pauses it never binds before the deadline.
- `bounded <ms> <command…>`, a few lines of `/usr/bin/perl`, forks the command into a process group
  of its own and kills that group when the milliseconds pass (`Time::HiRes` alarm, fractional),
  and again once the command ends: no descendant can hold the probe's output open. It exits 124 on
  the timeout.
- `probe` runs `bounded` on `hc get` with exactly the milliseconds left. It returns 124 without
  probing when none are left, and 124 when the answer arrives at or after the deadline: a result
  past it is never accepted, and a hung probe ends at it.
- The first probe's deadline is `wait` seconds on; when it shows the dialog, the deadline is reset
  to `wait` seconds on from then. Each pause is the time left, at most one second; with none left
  the script refuses without pausing. In the loop a 124 refuses with "still shows a dialog after 30
  seconds: nothing sent"; any other failure, and a 124 on the first probe, refuses with "cannot
  establish what runs in …: nothing sent".
- Tests, on a copy whose `mono` reads a clock file that the `sleep` stub advances by its argument
  and the fake `hc` by a set amount (the count cases become clock cases): a dialog that closes after
  three asks sends after three pauses; a clearing answer at 29.9 s sends, at 30.0 s refuses; a
  dialog that stays refuses after 30 pauses and 30 asks; a slow answer past the deadline sends
  nothing; a dialog still shown at 29.9 s is followed by one 0.1 s pause and a refusal, no probe.
  On a copy whose `wait` is 3, in real time, each under a 20 s cap whose expiry is its own
  failure: a fake `hc get` that hangs on its first call, one that hangs on its second with a child
  holding its output, and one that answers at once but leaves such a child, each end with the
  script's own refusal or send (on main the hangs reach the cap).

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
  `provision.sh:436–446` enrols both host keys with `accept-new` before these rows matter. The
  config can change other state too (`AddKeysToAgent`, `LocalCommand`, a `Match exec` helper that
  runs before any `-o` applies), so both read no config: `-F /dev/null`, beside the
  `UpdateHostKeys=no` they have, which a config-free ssh would otherwise default to `yes`. The
  agent they name holds the keys git uses, and `github.com`, `gitlab.com`, user `git`, port 22 are
  the defaults. The cost: a network that reaches them only through a route the config sets shows ✗
  on these rows while git works. And `ConnectTimeout=10` ends at the key exchange, so a server
  that stalls during authentication holds the verify until the runner's 30 s kill: both run under
  `/usr/bin/timeout 20`.
- `sshd-key-only`: `sshd -G` ignores `Match` blocks, and `-C` is refused without `-T`
  ("connection parameter (-C) provided without test mode"), which needs root to read the host
  keys. With Remote Login on, the row also fails while `/etc/ssh/sshd_config`,
  `/etc/ssh/sshd_config.d/*` or `/etc/ssh/crypto.conf` holds a `Match` keyword, or an `Include`
  other than the stock `/etc/ssh/sshd_config.d/*` and `/etc/ssh/crypto.conf`. Keywords are
  matched as sshd reads them: any case, after any blanks, followed by a blank or `=`. Each read
  uses the `[ $? -eq 1 ]` form, so a file it cannot read fails the row. Its step text says to
  check such a block by hand. Today none of these files holds either. A `Match` added later
  shows ✗ until he looks.
- Tests in `provisioning.test.sh`: a lint, in the read-only section, that every verify running
  `ssh` passes `-F /dev/null`, `StrictHostKeyChecking=yes` and `UpdateHostKeys=no`, so a later
  ssh row is held to them too. Each ssh row's verify, with its `timeout` rewritten to 2 and an
  `ssh` stub that hangs, exits 1 on its own under a 10 s cap whose expiry is reported as a
  separate failure (on main the cap expires). The
  `sshd-key-only` verify runs with its folder and `/usr/sbin/sshd` rewritten to a scratch folder
  and a stub, and a `launchctl` stub reporting Remote Login on: with a stock config and a hardened
  drop-in it passes; it fails with `Match` in the drop-in, `  match` in the main file,
  `MATCH=User x`, an `Include /tmp/x`, and an unreadable drop-in.

## Rulings (no change)

1. **xreview-guard `:1704`, the outage description file is not bound to its bytes (P1).** The
   draft state it protects is enforced nowhere: `CLI_VERBS` (`:877`) gates only create and merge,
   so `glab mr update <n> --ready`, a `--description-file` holding `/ready` and a `/ready` note
   all undo a draft ungated, and the guard's own advice (`:187`) names `glab mr update`. A writer
   able to swap the scratch file can run those. The merge gate never reads the draft state.
   Accepted exception: such a writer can make the MR open ready rather than become ready a moment
   later; only a concurrent writer of the agent's own scratch file can, and it gains nothing the
   ungated verbs do not give it.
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
- The row tests rewrite paths and limits in the verify text: a rewrite that stops matching would
  make a test vacuous, so each test first asserts its rewrite changed the text.

## Decisions made without you

1. **`peer-host-key` stays as on main; its read-only route is parked for Michael.** The lint of §5
   found a third row whose verify runs `ssh` through the user's config, `peer-host-key` (a `you`
   row, not among the 12 findings), which done-when 5 would hold to `-F /dev/null`. A config-free
   ssh does not reach the peer by the name and route the config gives it (its `HostName`, an
   alias), so `-F /dev/null` would show ✗ on a working pair. Keeping the config lets a `Match exec`
   helper run, which the checklist's read-only rule does not allow (the spec review held this in
   two rounds). The read-only option left is a manual row (verify `-`), but that changes
   `tests/project-homes-config.test.sh`, outside `May touch`, and the row as spec
   2026-11-30-project-homes designed it. Taken: the row stays exactly as on main; the lint names it
   as its one exception, which must still carry `StrictHostKeyChecking=yes` and
   `UpdateHostKeys=no`; done-when 5 holds for every other ssh verify. Parked for Michael, in the PR
   and the queue: make `peer-host-key` a manual row (recommended: its step already says what to
   compare by hand), or keep it. Reverse: drop the exception from the lint once the row is
   settled.
2. **One increment at 99 lines.** The change measures 99 lines of non-test code (`change-facts`:
   +77 −22) against the `**Size:**` estimate of about 60, past half again (90), which calls for a
   split. Options: split it (say the checklist rows into a second PR), or keep one increment.
   Taken: one. The overrun is the old lines each fix replaces (22 deleted) and `wt-message`'s
   process-group watchdog with its signal forwarding (+49 −8); 99 lines is far under the few
   hundred an increment aims for, and a split would add a PR and a review round for no smaller
   review. Reverse: move the `machine-checklist.tsv` rows and their cases to a PR of their own.
