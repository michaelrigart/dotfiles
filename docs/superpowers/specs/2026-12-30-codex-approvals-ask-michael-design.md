# Codex asks Michael before it leaves its sandbox

**Status:** Implemented — the pull request from branch `fix/codex-approvals-ask-michael`

**Sign-off:** Michael, 2026-12-31, in the line's own pane: "continue", to the question whether he
signs this spec as it is at `98aa2d12`, after the spec review approved it in its second round.

**Size:** about 10 lines of non-test code, all in `dot_codex/modify_private_config.toml` (one
enforced key, its comment, one line in the file's header). One increment.

**Provisioning:** none — the config deploys with `chezmoi apply`

## Summary

- When a Codex session that may change files wants to do something outside its sandbox, Codex asks
  Michael again. Since Codex 0.180.0 an automatic reviewer, a second AI model, answers in his place.
- The change is one line in the Codex config, put back at every `chezmoi apply`.
- Done when a test holds the line, the installed Codex starts such a session with Michael as the
  approver, and after his apply both Macs' configs name him.
- Michael's choices (2026-12-30): he approves, not the automatic reviewer; and a line in the config,
  not a system-wide lock. Some exceptions stay (Limits).

## Mandate

- **Goal.** Codex asks Michael, not its automatic reviewer, before a session that may write leaves
  its sandbox, on both Macs, whatever a Codex upgrade makes the default.
- **Done when.**
  1. The rendered Codex config has `approvals_reviewer = "user"` at its top level, over a live
     `"auto_review"` and on an empty live file. `tests/codex-config.test.sh` pins both, and both
     assertions fail without the line.
  2. A config file that names `auto_review` is rendered twice, through this branch's template and
     through `main`'s. In a throwaway home, the installed Codex starts a workspace-write session
     with approver `user` from the first and `auto_review` from the second. The PR shows both.
  3. `./tests/run.sh --changed` passes and the pre-merge review approves.
  4. After the merge and Michael's `chezmoi apply`: the config on each Mac names `user`, and the
     `turn_context` of a new workspace-write session on hercules reads `approvals_reviewer` `user`.
- **May touch.** In this repository: `dot_codex/modify_private_config.toml`,
  `tests/codex-config.test.sh`, and this spec and its plan under `docs/superpowers/`. Outside it,
  for done-when 4 only: reading the `approvals_reviewer` line of `~/.codex/config.toml` on both
  Macs, one throwaway Codex session on hercules, and reading that session's own `turn_context`. No
  other permission, sandbox, hook or guard setting.
- **Increments.** one
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A reviewer asks to close one of the exceptions under Limits, with a system-wide lock or
     otherwise: declined by Michael's choice, recorded in the PR.
  2. A reviewer asks to pin a related key as well (`approval_policy`, `sandbox_mode`, the
     `guardian_approval` feature): declined, since with an explicit approver none of them brings the
     automatic reviewer back.
  3. Codex is upgraded during the run: done-when 2 is measured again on the new version. If the key
     no longer works there, the PR says so and is held.

## Why

The release notes of Codex 0.180.0 (2026-12-23) say that eligible workspace-write sessions default
to automatic approval review, and that an explicit choice is respected. The code of that release
picks the automatic reviewer when no approver is configured, the provider is OpenAI's own, the
feature `guardian_approval` is on (its default), the approval policy can ask, and the sandbox is
workspace-write. Neither Mac's config names an approver.

It has happened. On 2026-12-25 a session on hercules asked to run `codex-daemon check` outside the
sandbox, and the automatic reviewer answered "allow" after four seconds. Three seconds later it
allowed a small test call to an MCP tool.

The cost is small. In December hercules recorded three workspace-write turns and fenrir one under
the automatic reviewer. The TUI already sends a notification when an approval waits.

## What changes

1. `dot_codex/modify_private_config.toml` sets the top-level key `approvals_reviewer` to `"user"`
   with `setValueAtPath`, beside the other enforced keys. A short comment gives the reason: unset,
   Codex 0.180.0 and later choose the automatic reviewer for a workspace-write session. The list at
   the top of the file names it.
2. `tests/codex-config.test.sh`: section C, which holds the enforced and seeded model settings,
   gains the key in its fixture as `"auto_review"`, with an assertion that it is forced to `user`,
   and one that it is set on an empty live file.

## Approaches

- **An enforced line (chosen).** Codex's permissions menu writes this same key into the config file,
  so a choice made there would otherwise last. Enforced, the next apply undoes it, as it does for
  the model and effort.
- **A line seeded only when absent.** Rejected: the first choice in that menu would stay for good.
- **A system-wide lock:** `allowed_approvals_reviewers` in `/etc/codex/requirements.toml`. By
  Codex's code it would also close the exceptions below. Rejected by Michael: it needs his admin
  password on each Mac and one more script to maintain.
- **`codex-daemon check` reports a drift.** Rejected: only Michael's own choice in the menu causes
  one, the next apply undoes it, and the check does not report the model or effort either.

## What does not change

- **Cross-reviews.** Their turns run read-only with approval policy `never`, so nothing is asked.
- **The approval policy and the sandbox.** Only who answers changes, not when Codex asks.
- **The daemon needs no restart.** Measured: a running 0.180.0 app server gave `auto_review` to a
  new session, and `user` to the next one after the line was added to its config file.
- **The desktop app** needs nothing of its own. The Codex it bundles (0.180.0-alpha.5.1) gave the
  same results. By its code, which was read and not run, the app passes on the config's approver
  unless a permission mode is picked in the app.

## Limits

Michael accepted the first three on 2026-12-30, and the last two with his sign-off.

- **Older sessions.** A session started under the automatic reviewer keeps it when it is resumed
  (measured), and one that is open keeps it until a new one is started. Three such sessions are on
  hercules and one on fenrir.
- **His own choice.** Automatic review picked in Codex's menu holds until the next apply. Picked in
  the desktop app, it holds for that session.
- **A trusted repository's own Codex config** wins over this line (measured). It can already switch
  the sandbox and all approvals off (measured), so this is no new hole. `xreview` refuses to
  dispatch in a repository with a `.codex` entry.
- **A start flag.** `--approve-for-me`, or `-c` naming the automatic reviewer, wins for the session
  started with it, every time it is used. The `codex` launcher refuses `-c` for an interactive
  session unless `--no-daemon` is given, and no script in this repository passes either flag.
- **Connected apps.** Codex can hold an approver per connected app, which wins for that app's tools.
  Neither Mac's config has an `apps` table, and this change adds no rule for one.

## Risk

- **A later Codex renames or drops the key.** The automatic reviewer would come back without a
  warning. The weekly research reads the Codex release notes, which is how this change was found.
- **Codex waits while Michael is away.** That is the behaviour he chose.

## Test

Test first: extend section C, see both assertions fail against the unchanged template, then add the
line and see the suite pass. The revert check is the same failure. Done-when 2 is run by hand before
the PR: for each of the two renders, the installed Codex's `app-server` in a throwaway `CODEX_HOME`
and one `thread/start` with sandbox `workspace-write` and approval policy `on-request`, reading
`approvalsReviewer` in the answer. Both renders start from the same file, so the result does not
depend on what Codex's own default is that day. It makes no model call and does not touch the live
`~/.codex`.

## Rollout

The change takes effect after the merge, when Michael runs `chezmoi apply` on fenrir and on
hercules. Sessions already open keep the old approver, so he starts new ones. The line then checks
done-when 4.
