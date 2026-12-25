# `docker rm` no longer prompts

**Status:** Implemented — the pull request from branch `fix/docker-rm-no-prompt`

**Sign-off:** Michael, 2026-12-25, in the line's own pane: "go", to the question whether he signs
this spec as it is at `e25a23a`, after the spec review approved it in its second round
(xr-1798165931-1f9eff47).

**Size:** about 10 lines of non-test code, all in `dot_claude/modify_private_settings.json` (one
rule removed, one NOTE comment added). One increment.

**Provisioning:** none — the settings deploy with `chezmoi apply`

## Summary

- The ask rule `Bash(docker rm*)` goes. An agent's `docker rm`, for example `docker rm --force` on a
  line's own test container, is then judged by the auto-mode classifier and no longer prompts.
- The four other docker ask rules stay: `docker rmi`, `docker volume rm`, `docker system prune`,
  `docker compose down`.
- Done when the rendered settings lack the rule, keep those four, and `tests/claude-settings.test.sh`
  pins both.
- Michael's choices: remove the rule whole and put no narrower gate in its place; keep the four.

## Mandate

- **Goal.** Agents are no longer prompted for `docker rm`; the auto-mode classifier judges each
  call. The other four docker ask rules stay.
- **Done when.**
  1. The rendered settings' `permissions.ask` has no `Bash(docker rm*)`.
  2. It still has `Bash(docker rmi*)`, `Bash(docker volume rm*)`, `Bash(docker system prune*)` and
     `Bash(docker compose down*)`.
  3. `tests/claude-settings.test.sh` pins both: the exact ask list without the rule, and a check of
     its own that the rule is absent, with a "do not add it back" note.
  4. `dot_claude/modify_private_settings.json` carries a NOTE dated 2026-12-25 saying why the rule
     is gone.
  5. `./tests/run.sh --changed` passes and the pre-merge review approves.
- **May touch.** This repository only: `dot_claude/modify_private_settings.json`,
  `tests/claude-settings.test.sh`, and this spec and its plan under `docs/superpowers/`. No other
  permission rule, hook or guard.
- **Increments.** one
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A reviewer asks for a narrower gate in the rule's place (a hook that asks only for containers
     the line did not create, a deny rule for some spelling): declined as out of scope, recorded in
     the PR.
  2. A reviewer asks to remove or change one of the four remaining docker rules: declined, they stay
     by Michael's choice.
  3. Another file turns out to pin or gate the rule: parked as a scope question, since it lies
     outside May touch; the work on the two named files continues.

## Why

The prompt reads "Rule Bash(docker rm\*) from user settings overrides auto mode." It fires on every
`docker rm`, including the removal of a container the line itself started for a test. An ask rule
is absolute: no allow rule and no hook can narrow it (the NOTE comments in the ask list record the
same for the removed `Edit()`, `glab api` and `git push` rules). Removing it is the only way to stop
the prompt.

## What changes

1. `dot_claude/modify_private_settings.json`, the `ask` array: `"Bash(docker rm*)"` is removed, and
   a NOTE comment in the file's habit takes its place: no `Bash(docker rm*)` on purpose, it prompted
   on a line's own test containers, an ask rule is absolute, removed 2026-12-25, the classifier
   judges `docker rm` now, and the four rules below it stay.
2. `tests/claude-settings.test.sh`: `EXP_ASK` loses the rule; a comment above it says the rule is
   deliberately absent; and beside the existing `Bash(docker *)` absence check one `jq_is` asserts
   `index("Bash(docker rm*)")` is `null`.

## What does not change

- `docker container rm` is gated today by no rule, hook or guard, so it is already judged by the
  classifier. This change makes `docker rm` behave the same.
- `Bash(docker rm*)` also matched `docker rmi…`. That command keeps its prompt through
  `Bash(docker rmi*)`, which stays; done-when 2 pins it.
- The managed settings carry no permission rules, and no hook or guard names a docker removal.
- `docker` stays in `sandbox.excludedCommands`.

## Risk

An agent can remove a container without a prompt, also one it did not create, and with
`docker rm -v` (`--volumes`) the container's anonymous volumes go with it. The classifier judges
each call, as it already does for `docker container rm`. A container's image and its named volumes
survive `docker rm`. Only the four retained spellings still prompt: other spellings of the same
removals (`docker image rm`, `docker volume remove`) match no ask rule today, and this change
leaves that as it is. Michael accepted on 2026-12-25 that `docker rm` goes to the classifier; the
anonymous-volume case is named here for his sign-off.

## Test

Test first: change `EXP_ASK` and add the absence check, see both fail against the unchanged
template, then remove the rule and see the suite pass. Revert check: putting the rule back fails
both assertions.

## Rollout

The change takes effect only after the merge, when Michael runs `chezmoi apply` on fenrir and on
hercules. A session already running may keep the old rule until it is restarted.
