# Project homes — Implementation Plan

**Status:** Implemented — the pull request from branch `feat/project-homes` (run completed 2026-12-01; do not run again)

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `wt`, `dev` and the app's worktree picker open a project's line or space on the machine
the project lives on, read from one 1Password-backed file, and a driver can brief a line there.

**Architecture:** one lookup (`_code_home`) in `dot_config/zsh/functions` reads
`~/.config/code/config.json`; `wt` and `dev` hand the whole command to the home machine with
`hc exec --on`; a SessionStart hook and `open-space --pick` call the same lookup; `wt-message`
carries briefs and reports between machines.

**Tech Stack:** zsh, bash (the hook), jq, chezmoi templates, Herdr's `hc` and `herdr-app`.

**Spec:** `docs/superpowers/specs/2026-11-30-project-homes-design.md`. Read its Design, Risks and
Testing sections before any task.

## Global Constraints

- This repository is public. Fixtures use invented names only: organisation `Org`, repositories
  `repo` and `other`, the second machine `otherbox`. No real project name anywhere.
- This machine's name, in the code and in a test, is whatever `/bin/hostname -s` prints
  (`scutil --get ComputerName` answers `MacBook Pro` inside the sandbox); build
  each fixture file from it ("here") and `otherbox` ("elsewhere"). No override seam for the name.
- `hc` is `$HOME/.local/bin/hc`, `herdr-app` is `$HOME/.local/bin/herdr-app`, `jq` is
  `/usr/bin/jq`, `hostname` is `/bin/hostname`: full paths in the code, no environment override.
  Suites place their fakes in the scratch `$HOME/.local/bin`.
- The file is `$HOME/.config/code/config.json`, never through `XDG_CONFIG_HOME`.
- Read `tests/AGENTS.md` before touching a suite. Execute suites (`./tests/x.test.sh`), never
  prefix an interpreter. A file a suite newly loads gets its row in `tests/subjects/<suite>.tsv`
  in the same commit.
- An implementer runs only the suites its task names, never the full suite. `wt-functions` is
  heavy (about 150 s): run it by exact name, `./tests/run.sh wt-functions`.
- Tests first: each task's new assertions fail before its code exists.
- No secret, no `op` call, nothing run on another machine by an implementer.
- Comments inside the jq program of `dot_claude/modify_private_settings.json` carry no apostrophe.

## Review Focus

- A branch or start point with spaces, quotes, `;` or `$(…)`: it reaches the home machine as one
  argument, unchanged (Task 2).
- A config file that is valid JSON of the wrong shape (an array, `projects` a string, a `null`
  entry): an error for every project, never the default (Task 2).
- `hc` missing or failing (`machine ls` exits non-zero, prints no JSON): a refusal naming the
  home, nothing created locally (Task 2).
- A hook run where `git`, `jq` or the functions file is missing, or stdin is not JSON: silent,
  exit 0, the session starts (Task 4).
- `wt-message` given a file that does not exist or is empty: nothing written, nothing sent,
  exit 1 (Task 5).

---

### Task 1: the file's template and the checklist rows

**Depends on:** none. Runs first: `tests/provisioning.test.sh` is red on this branch until the
spec's `**Provisioning:**` line names existing rows. Gets a per-task review: it changes the
host-key check, and later tasks read the file it renders.

**Files:**
- Create: `dot_config/code/private_config.json.tmpl`, `tests/project-homes-config.test.sh` (bash,
  mode 755), `tests/subjects/project-homes-config.tsv`
- Modify: `.scripts/machine-checklist.tsv`

**Produces:** the deployed `~/.config/code/config.json` (mode 600), pretty-printed JSON
`{"default_machine": <string>, "projects": {<Org/repo>: <string>}}`.

- [ ] **Step 1: failing tests.** `project-homes-config.test.sh` renders the real template the way
  `tests/unifi-network-mcp.test.sh` L108-113 does: `sed` replaces
  `onepasswordRead "op://Private/Project homes/notes"` with `env "TV_NOTE"`, then
  `command chezmoi execute-template --source <scratch>`, where the scratch source holds only a
  `.chezmoidata/machines.toml` with `known_hostnames = ["alpha", "beta"]`, so no real machine
  name is in a fixture and the suite does not follow the inventory. Exit 2 when the template is
  missing. Cases, with `alpha` and `beta` as the known names:
  - a valid note renders JSON equal to the note under `jq -S`, and the output is pretty-printed
    (more than one line);
  - each of these fails the render (non-zero exit, empty output): not JSON; a JSON array; no
    `default_machine`; no `projects`; `projects` a string; an entry whose value is `null`; an
    entry whose value is a number; a third top-level key; `default_machine` `otherbox`; an entry
    naming `otherbox`;
  - the template text contains the exact reference `op://Private/Project homes/notes`.
  - the two widened verifies, read from the checklist's own rows and run as
    `env -i HOME=… MACHINE=alpha KNOWN_HOSTNAMES="alpha beta" PATH=<stubs>:/usr/bin:/bin /bin/zsh -f -c <verify>`
    with stub `ssh` and `hc` that log their arguments: `peer-host-key` asks only `beta` and
    passes on `Permission denied (publickey)`, fails when the stub prints a host-key failure;
    with `MACHINE=beta` it asks only `alpha`; with three names it asks both others and fails
    when the second one fails. `herdr-machine` likewise: passes when the stub's listing has
    `beta`, fails when it lacks it, never asks for `alpha` itself. The suite's map gets
    `.scripts/machine-checklist.tsv` (`data`, `-`).
- [ ] **Step 2:** `./tests/project-homes-config.test.sh` exits 2 (no template yet).
- [ ] **Step 3: implement the template.** Parse with `fromJson`, check the shape with `fail` and
  a message naming what is wrong, emit with `toPrettyJson`.
- [ ] **Step 4: checklist rows**, five tab-separated fields each.
  - New `project-homes`, `all`, `script`, placed with the other chezmoi-renders rows (before any
    `you` row): step `chezmoi renders ~/.config/code/config.json, which machine each project lives on, from the 1Password note "Project homes"`;
    verify `/usr/bin/jq -e '(.default_machine | type == "string") and (.projects | type == "object")' "$HOME/.config/code/config.json" >/dev/null`.
  - New `fenrir-remote-login`, `fenrir`, `you`, directly after `hercules-sharing`: step
    `Turn on Remote Login (System Settings, General, Sharing), so hercules can reach fenrir`;
    verify `d=$(launchctl print-disabled system 2>/dev/null) && print -r -- "$d" | grep -Eq 'com\.openssh\.sshd.* enabled'`.
  - `hercules-host-key` becomes `peer-host-key`, `all`: step
    `With the other Mac reachable: run ssh <other> true once from this one, comparing the host key with ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub there; redo it after that Mac is reinstalled`;
    verify: the row's existing `ssh … true 2>&1 | grep -q 'Permission denied ('` command, run in
    a loop over every name in `$KNOWN_HOSTNAMES` other than `$MACHINE`, failing on the first miss.
  - `herdr-machine` becomes `all`: step `Run hc machine add <other> for the other Mac`; verify
    loops the same way with
    `hc machine ls --json | /usr/bin/jq -e --arg m "$m" '.machines[] | select(.name == $m)' >/dev/null`.
- [ ] **Step 5:** `./tests/project-homes-config.test.sh` passes;
  `./tests/run.sh provisioning machine-check missing-subject` passes. Commit:
  `Render the project homes file and list its setup`.

### Task 2: the lookup and the hand-over in `wt` and `dev`

**Depends on:** none. Gets a per-task review: it adds remote execution to unsandboxed `wt`, and
Tasks 3, 4 and 6 call what it creates.

**Files:**
- Modify: `dot_config/zsh/functions` (`dev` L146-206, `wt` L974-982, new helpers beside
  `_wt_primary`)
- Test: `tests/wt-functions.test.sh` (new section `AA`), `tests/dev.test.sh` (new section `L`),
  `tests/subjects/wt-functions.tsv` (add `dot_config/herdr-app/bin/executable_wt-app`, `zsh`,
  `-`: the loopback executes it)

**Produces:**
- `_code_home <dir>`: returns 0 and sets the globals `_CODE_KEY` (`Org/repo`), `_CODE_HOME` and
  `_CODE_THIS`; all three are empty when no rule applies (not a git repository or git missing,
  outside `~/Code`, no file), and it prints nothing then. Returns 2 after printing
  `code-home: …` on stderr for a broken file, and 3 after printing it for an empty answer from
  `hostname`; no other status. `wt`, `dev` and the picker stop on both.
- `_code_handover <home> <rel-cwd> <script> [arg…]`: the two checks, then
  `hc exec --on <home> --cwd "$HOME/Code/<rel-cwd>" --timeout 600 --env WT_DELEGATED=1 -- /bin/zsh -ic <script> <arg0> [arg…]`.
  Returns `hc`'s status; prints the remote output.
- The remote scripts are two fixed single-quoted strings, `_CODE_WT_REMOTE` and
  `_CODE_DEV_REMOTE`, that read only `"$@"`.

- [ ] **Step 1: failing tests in `wt-functions.test.sh`, section `AA`.** Helpers:
  - `homes <json>` writes `$HOME/.config/code/config.json`; `HERE=$(/bin/hostname -s)`.
  - `hc_loop` installs a loopback `hc` at `$HOME/.local/bin/hc`: it appends its argv, one
    argument per line and a blank line after each call, to `$CLOG`; `machine ls` prints
    `$MOCK_HC_MACHINES` (default: `otherbox` connected) and exits `${MOCK_HC_LS_RC:-0}`; `exec`
    runs the argv after `--` locally, in `--cwd` rewritten from `$HOME` to `$MOCK_REMOTE_HOME`,
    with `HOME=$MOCK_REMOTE_HOME` and each `--env`. `remote_home` builds that second home: its
    own `Code/Org/repo`, `.config/zsh/functions` and `.config/herdr-app/bin/wt-app` linked to
    the source files, the suite's `open-space` stub, and a config naming the remote machine as
    home (its `hostname` answer is this same machine, so its file says `HERE`).
  - a `herdr-app` stub in `$HOME/.local/bin` answering `ls` from `$MOCK_APP_LS` and logging `do`.
  Cases:
  1. no file: `wt feature/a` behaves as section T (local checkout, `open-space` called), `$CLOG`
     empty.
  2. file with this machine as default, and as the project's entry: local, `$CLOG` empty.
  3. a repository outside `~/Code` with any file: local.
  4. entry `otherbox`: no local checkout; `$CLOG` holds two call records in order, `machine`
     `ls` first, and the second is exactly `exec`, `--on`, `otherbox`,
     `--cwd`, `$HOME/Code/Org/repo`, `--timeout`, `600`, `--env`, `WT_DELEGATED=1`, `--`,
     `/bin/zsh`, `-ic`, the script, `wt`, `feature/a`; the checkout exists under the remote home;
     the output has `opened` , `otherbox` and the Claude terminal from `$MOCK_APP_LS`
     (`otherbox/t7`); with no `claude-code` terminal there, it says there is none.
  5. default `otherbox`, no entry: handed over. Entry `HERE` with default `otherbox`: local.
  6. `wt 'we ird;$(touch x)' 'ma in'`: both arrive as single arguments in `$CLOG`; no `x` file.
  7. broken files, each refused with `code-home:` and nothing created or sent: not JSON, an
     array, no `projects`, `projects` a string, the project's entry `null`, another project's
     entry a number, a machine name `Bad Name`.
  8. `WT_DELEGATED=1` with entry `otherbox`: refused, output names both machines and
     `chezmoi apply`, `$CLOG` has no `exec`.
  9. `otherbox` absent from `machine ls`, present but `disconnected`, `machine ls` exiting 1, and
     no `hc` file at all: each refused naming `otherbox`, nothing created.
  10. the line's checkout exists only locally: handed over, the local checkout untouched
      (`sha` before and after), the output names it and both machines.
  11. remote working directory holds an empty `.git` folder inside an enclosing repository: exit
      1, no branch made in the enclosing repository. A remote primary checkout made with
      `--separate-git-dir`: refused, nothing created (`_wt_primary` answers its git directory).
  12. without `--no-focus` the `herdr-app` log has `space.select` with the remote space's id;
      with `--no-focus` it has none. The remote call always carries `--no-focus`.
  13. the remote `wt` failing (a start point that does not exist there): its message is shown,
      `wt` returns 1, and the output does not say `nothing was created`.
  13b. a timeout: with `MOCK_HC_EXEC_AFTER_RC=124` the loopback runs the command (the remote
      checkout now exists), then prints `timed out` and exits 124. `wt` returns 1, shows the
      remote output, names `otherbox` and gives `wt-prepare feature/a` to run there; it does
      not say `nothing was created`.
  14. `wt-prompt` after a hand-over waits for Enter (`_WT_NOTICE` set).
  15. `~/Code` a symlink to another folder: an entry `otherbox` still hands over.
  16. `runsnap` (the agent shell snapshot): `wt` with entry `otherbox` hands over.
- [ ] **Step 2: failing tests in `dev.test.sh`, section `L`,** with the same loopback: `dev`
  local when no file; entry `otherbox` hands over with `$CLOG` holding the path relative to
  `~/Code` as the argument; a path missing on the remote exits 1 and never runs `fzf`
  (`MOCK_FZF_SELECT` set, selection never used); a linked checkout whose remote twin is on
  another branch (`feature/a` here, `feature-a` there) exits 1; a detached linked checkout
  here whose remote twin is on a branch exits 1 and opens no space there; a detached one on both
  sides reaches the remote `dev`, whose own `is detached` refusal comes back with exit 1;
  without `--no-focus`, and with a local space open at the same path, the caller's `herdr-app`
  log has `space.select` with the remote space's id (`otherbox/…`) and none for the local one;
  `--no-focus` suppresses the local `space.select`; a broken file refuses.
- [ ] **Step 3:** `./tests/run.sh wt-functions` and `./tests/dev.test.sh` fail on the new
  sections only.
- [ ] **Step 4: implement.**
  - `_code_home`: `_wt_primary` from `<dir>`; both it and `$HOME/Code` through `:A`; the shape
    check is one `/usr/bin/jq -e` expression: `default_machine` a string, `projects` an object,
    every value a string, every name matching `^[a-z0-9][a-z0-9-]*$`; the home is the entry when
    `has($key)`, else the default.
  - `wt`: after the usage check and before `_wt_create_or_prepare`, `_code_home "$PWD"`; return 1
    on its error; when `_CODE_HOME` is set and differs from `_CODE_THIS`, print the old-checkout
    notice if `<primary>-<slug>` exists here, call `_code_handover`, select the space unless
    `--no-focus`, print the opened line, set `_WT_NOTICE=1`, return. Otherwise unchanged.
  - `_CODE_WT_REMOTE`: the script sources `"$HOME/.config/zsh/functions"`, requires
    `"$(_wt_primary)"` and `$PWD` to be equal under `:A` (exit 1 with a `wt:` line otherwise),
    then runs `"$HOME/.config/herdr-app/bin/wt-app" --no-focus "$@"`.
  - `dev`: after `repo` is resolved, `_code_home "$repo"`; hand over with `_CODE_DEV_REMOTE`,
    arguments the path relative to the resolved `~/Code`, a kind (`primary`, `branch` or
    `detached`) and, for `branch`, the branch. The lookup runs before `dev`'s own
    `_wt_prepare_for_herdr`. The script requires `git -C <path> rev-parse --show-toplevel` to
    equal the path under `:A`; for `branch`, `symbolic-ref --short HEAD` to equal it; for
    `detached`, HEAD to be detached there too; then runs `dev --no-focus <path>`.
  - Messages: every refusal made before the hand-over starts `wt:` or `dev:`, names
    `_CODE_KEY`, the home and this machine, and ends `nothing was created.` A failure of the
    hand-over itself never says that: it shows the remote output, names the home, and for `wt`
    adds `the checkout may exist there unprepared; on <home> run: wt-prepare <branch>`.
- [ ] **Step 5:** both suites pass; `zsh -n dot_config/zsh/functions`. Commit:
  `Open wt lines and dev spaces on the project's home machine`.

### Task 3: the app's worktree picker

**Depends on:** Task 2 (`_code_home`, `dev`). Gets a per-task review: it routes an unsandboxed
picker into remote execution.

**Files:**
- Modify: `dot_config/herdr-app/bin/executable_open-space` (after `trap finish EXIT`, L80, and
  before the `existing=` lookup, L82)
- Test: `tests/herdr-app.test.sh`; `tests/fixtures/herdr-app/stubs/hc` if it needs `machine ls`

- [ ] **Step 1: failing tests**, each in a `newworld`. `newworld` keeps its checkouts under
  `$world/repos`, outside the rule, so the routing cases make their own primary and linked
  checkout under the scratch `$HOME/Code/Org/repo`. Every case that ends in a hand-over or a
  refusal also asserts the picker's own tab is closed (`tab.close`). With a file naming `otherbox` for the
  picked checkout's repository, `--pick` runs no `space.new` and no `space.select` for a local
  space and the `hc` stub's log shows the `exec --on otherbox` hand-over; with no file, a
  detached checkout still makes its local space as today; with a file naming this machine, the
  existing `--pick` cases are unchanged; with a broken file, `--pick` exits non-zero, makes no
  space and prints the `code-home:` line; with a home elsewhere and a detached checkout, no
  local space is made.
- [ ] **Step 2:** `./tests/herdr-app.test.sh` fails on the new cases only.
- [ ] **Step 3: implement.** Only under `--pick`, and only once the `finish` trap is installed:
  source `$HOME/.config/zsh/functions` and call `_code_home "$repo"`; on its error `die`; when
  the home is another machine, `dev "$repo"`, with `--no-focus` in front when the picker got it
  (it hands over), and exit with its status, so the trap closes the tab on success and on
  failure; otherwise fall through to today's code. Step 1 gains a pair run against a listing seeded with an `otherbox` space at the picked
  checkout's path (id `otherbox/spR`) and an `hc` stub that answers `machine ls` with `otherbox`
  connected and lets `exec` succeed: `--pick` hands over and logs `space.select` with
  `otherbox/spR`; `--pick --no-focus` hands over and logs no `space.select` with that id.
- [ ] **Step 4:** `./tests/herdr-app.test.sh` passes. Commit:
  `Make the worktree picker follow the project's home`.

### Task 4: the SessionStart warning

**Depends on:** Task 2 (`_code_home`). Your check, no per-task review.

**Files:**
- Create: `dot_claude/hooks/executable_project-home.sh` (bash, mode 755),
  `tests/project-home-hook.test.sh` (bash, mode 755), `tests/subjects/project-home-hook.tsv`
- Modify: `dot_claude/modify_private_settings.json` (SessionStart, after the memory-health
  entry), `.chezmoiignore` (after L100: `!.claude/hooks/project-home.sh`),
  `tests/claude-settings.test.sh` (L947 `length` 3 → 4, one `jq_is` for the new command, timeout
  10, no matcher), `tests/subjects/hook-path.tsv`

- [ ] **Step 1: failing tests** in `project-home-hook.test.sh`, modelled on
  `tests/memory-health.test.sh` (`fire` pipes `{hook_event_name:"SessionStart", cwd:<dir>}` to
  the hook with `PINNED_PATH="$PATH"` and a scratch `HOME` whose `.config/zsh/functions` links
  to the source): home copy → no output, exit 0; no file → no output; a directory outside
  `~/Code` → no output; home elsewhere → `.hookSpecificOutput.hookEventName` is `SessionStart`,
  the context names `otherbox` and this machine and contains `do not edit or commit here` and
  `wt`; a linked checkout of that repository → the same; broken file → a context containing
  `config.json` and `broken`; stdin empty, not JSON, no `jq` on the path, no `git` on the path, a directory
  that is not a repository, no functions file → no output on stdout or stderr, exit 0.
- [ ] **Step 2:** the new suite exits 2; `./tests/claude-settings.test.sh` fails on the two pins.
- [ ] **Step 3: implement.** The hook opens with the exact pin line `tests/hook-path.test.sh`
  requires (copy it from `executable_memory-health.sh`), reads `.cwd`, runs
  `/bin/zsh -c 'source "$HOME/.config/zsh/functions" && _code_home "$1" && print -r -- "$_CODE_HOME" "$_CODE_THIS"' _ "$cwd"`,
  with stderr kept apart, and prints the JSON with `jq -cn`. Only `_code_home`'s status 2 is a
  broken file; status 3 (no machine name) and every other failure are silence. Step 1 gains
  that case: a valid file and a `hostname` that answers nothing: the scratch home's
  `.config/zsh/functions` is a copy whose `/bin/hostname` is replaced with `/usr/bin/true` by
  `sed`, and the hook itself is fired; exit 0, stdout and stderr empty. Context text: `This project lives on <home>; this copy on
  <this> is not the working copy. Do not edit or commit here. wt and dev run from here open on
  <home>, so open a line with wt as usual; if that hand-over fails, report it to Michael.`
  Settings entry: `/opt/homebrew/bin/bash $HOME/.claude/hooks/project-home.sh`, timeout 10.
- [ ] **Step 4:** `./tests/project-home-hook.test.sh`, `./tests/claude-settings.test.sh`,
  `./tests/hook-path.test.sh` pass. Commit: `Warn a session started outside the project's home`.

### Task 5: `wt-message`

**Depends on:** none. Gets a per-task review: it types into other sessions from outside the
sandbox.

**Files:**
- Create: `dot_local/bin/executable_wt-message` (zsh, mode 755), `tests/wt-message.test.sh`
  (zsh, mode 755), `tests/subjects/wt-message.tsv`

**Produces:** `wt-message <machine>/<terminal> brief|report <file>`; exit 0 after the send,
exit 1 with one `wt-message: …` line otherwise. The message lands at
`$HOME/.local/state/wt-messages/<id>.md` on the recipient's machine, `<id>` =
`<YYYYMMDD>-<kind>-<8 random [a-z0-9]>`.

- [ ] **Step 1: failing tests**, scratch `HOME` with a fake `hc` in `.local/bin` that logs argv
  per line and saves the stdin of `file write` to a capture file; `ls --json` answers from a
  mock listing in which `otherbox/t7` has `app` `claude-code` and `otherbox/t8` has none:
  1. `brief` to `otherbox/t7` with `HC_TERMINAL_ID=t3`: `file write --on otherbox` gets the
     file's bytes and a path under `/…/.local/state/wt-messages/` ending `.md`; then `send`,
     `otherbox/t7`, and one notification that starts with `: `, contains `brief`, that path and
     the return address `<here>/t3`, and matches `^: [A-Za-z0-9 /.-]+$`.
  2. `report`: the notification contains `report` and the path, and no return address.
  3. two briefs: two different paths.
  4. the calls happen in the order: write, get, send. With an answer that turns
     `otherbox/t7` into a non-agent once the write has happened, nothing is sent and it exits 1.
  5. each sends nothing and exits 1: `HC_TERMINAL_ID` unset (for a brief: nothing written
     either), `HC_TERMINAL_ID='t3;x'`, recipient `otherbox/t8` (not an agent), recipient
     `otherbox/t9` (not listed), recipient without a machine part, kind `other`, a missing file,
     an empty file, `file write` exiting 1. For the missing file, the empty file, the bad kind
     and the bad recipient form, the fake records no `file write` either.
  5b. a scratch `HOME` whose path holds a character outside the allowlist (`home+x`): the
     expanded notification fails its check; exit 1 and no `send`.
  6. each notification from cases 1 and 2, run as `zsh -ic <notification>` in a scratch
     directory: exit 0, no output, no file created.
  7. a hostile `PATH` with fake `hc`, `jq` and `hostname` first: none of them runs.
- [ ] **Step 2:** `./tests/wt-message.test.sh` exits 2.
- [ ] **Step 3: implement**, in the spec's order (return address, write, build, check, agent
  check, send); `PATH` pinned at the top as `open-space` does; the recipient's path is built
  from this machine's `$HOME`.
- [ ] **Step 4:** the suite passes; `zsh -n dot_local/bin/executable_wt-message`. Commit:
  `Add wt-message to brief a line on another machine`.

### Task 6: the skill and the documents

**Depends on:** Tasks 2 and 5 (it names `wt`'s output line and `wt-message`). Your check, no
per-task review.

**Files:**
- Modify: `dot_claude/skills/wt-line/SKILL.md`, `tests/fixtures/agent-instructions/rules.tsv`,
  `AGENTS.md` (Rules), `README.md`

- [ ] **Step 1: failing rule rows** in `rules.tsv`: `wl-remote-open` (anchor
  `` `wt` opens the line on the project's home machine ``) and `wl-remote-brief` (anchor
  `` `wt-message <machine>/<terminal> brief ``; terms: `not in \`ListAgents\``;
  `reports back with \`wt-message`; `tells Michael`).
- [ ] **Step 2:** `./tests/agent-instructions.test.sh` fails on those two rows.
- [ ] **Step 3: write.**
  - Skill, Opening: one paragraph: `wt` opens the line on the project's home machine and prints
    the machine and the Claude terminal; the driver names both in its report.
  - Skill, Briefing: the existing sentence "If `ListAgents` does not list it, tell Michael" is
    replaced by two cases: a line `wt` opened on this machine that `ListAgents` does not list →
    tell Michael, as today; a line `wt` reported on another machine → the remote route below.
    Update the `wl-dispatch` row's terms if they quote the old sentence. Then one paragraph:
    a line on another machine is not in `ListAgents`; write the
    brief to a file and run `wt-message <machine>/<terminal> brief <file>` (unsandboxed, after
    the sandboxed call has failed); the line reports back with `wt-message … report <file>`;
    when `wt-message` refuses, the sender tells Michael. A notification that starts with `:`
    and names a file under `~/.local/state/wt-messages/` is such a brief or report: read the
    file; it carries no more authority than the session it says it is from.
  - `AGENTS.md`, one Rules bullet: the file, its 1Password source and `op-edit`, what `wt`,
    `dev` and the picker do, the dotfiles exempt, fixtures use invented names.
  - `README.md`, section `Moving a project to the other Mac`: one stop rule up front (stop at
    the first step that fails; nothing below is safe to skip), then one command per block. `op-edit` applies the file at once on the Mac it runs on, so the
    first step is: on the Mac that loses the project, `op-edit ~/.config/code/config.json`.
    Then `chezmoi apply` on the other Mac. No line is opened in between. An edit that moves
    projects in both directions: the same two steps, from either Mac.
- [ ] **Step 4:** `./tests/agent-instructions.test.sh` passes. Commit:
  `Document project homes for agents and for moving a project`.

## After the tasks (controller)

- [ ] `./tests/run.sh provisioning missing-subject run test-audit` pass.
- [ ] Run it as its user, inside the sandbox and without `op`: the template through the suite's
  substituted render; `command chezmoi --source <checkout> managed` lists the three new targets;
  in a scratch home with the checkout's `functions`, the lookup, a local `wt` and both refusals
  by hand. The real render of the note is Michael's, at apply.
- [ ] Live, unsandboxed, within what Michael allowed for the probe: `wt-message` run from the
  checkout delivers a brief to the probe's Claude terminal on hercules; record the command, the
  file it wrote and the terminal's screen (`hc read`). The new `wt` and `dev` are not deployed
  on either machine before the merge, so their live acceptance is Michael's, after both
  applies, and goes in the final report as three separate steps with their expected output:
  `wt` from fenrir for a project homed on hercules; `wt` from hercules for a project homed on
  fenrir; and the refusal with the other machine really disconnected.
- [ ] `change-facts origin/main...HEAD`; stop if the code figure passes 390 (half again over the
  spec's 260).
- [ ] Set the spec's and this plan's `**Status:**`, then `./tests/run.sh --changed`.
- [ ] The final whole-branch review (`sp-architect`), then Codex's pre-merge review
  (`--diff origin/main...feat/project-homes`), then the pull request. Its merge state is run
  with `--hold "until Michael has created the 1Password note Project homes"`: a missing note
  fails every `chezmoi apply`. The final report's first step for Michael is creating that note,
  before the merge command; no agent calls `op` or asks for the note's contents. Its last step,
  after his acceptance checks, is the probe's removal on hercules: `wt-rm` for each probe line,
  run in `~/Code/Scratch/wt-probe`, then deleting that folder.
