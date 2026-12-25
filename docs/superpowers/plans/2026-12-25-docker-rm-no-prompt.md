# `docker rm` no longer prompts: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does the one task itself: it is two small edits. Steps use checkbox (`- [ ]`)
> syntax for tracking.

**Goal:** the rendered settings carry no `Bash(docker rm*)` ask rule, and the suite pins that.

**Architecture:** one rule leaves the `ask` array of `dot_claude/modify_private_settings.json`, a
NOTE comment takes its place, and `tests/claude-settings.test.sh` pins the new list and the absence.

**Tech Stack:** a chezmoi `modify_` script (bash and jq), a bash suite.

**Spec:** `docs/superpowers/specs/2026-12-25-docker-rm-no-prompt-design.md`

## Global Constraints

- Only `dot_claude/modify_private_settings.json` and `tests/claude-settings.test.sh` change, plus
  the spec's Status line.
- `Bash(docker rmi*)`, `Bash(docker volume rm*)`, `Bash(docker system prune*)` and
  `Bash(docker compose down*)` stay in the ask list.
- No other permission rule, hook or guard changes.
- The deployed `~/.claude/settings.json` is never printed whole.
- No tool named as author in a commit; comments only in the style the files already have.

## Review Focus

1. The ask list after the change: exactly the old list minus one rule.
2. The NOTE comment sits inside a jq array literal: it must not break the program.
3. The absence check fails when the rule is put back (the revert check).

---

## Task 1: remove the rule, test first

**Depends on:** nothing

**Files:** `tests/claude-settings.test.sh`, `dot_claude/modify_private_settings.json`

- [x] **Step 1: the failing test.** In `tests/claude-settings.test.sh`:
  - in `EXP_ASK`, drop `"Bash(docker rm*)",` so the line starts with `"Bash(docker rmi*)"`;
  - above `EXP_ASK`, after the `Edit()` note, add a note in the same voice: `"Bash(docker rm*)"` is
    DELIBERATELY ABSENT, do not add it back; it prompted on every `docker rm`, a line's own test
    container included; an ask rule is absolute, so it could not be narrowed; removed 2026-12-25
    (spec 2026-12-25-docker-rm-no-prompt); the classifier judges it now; the four other docker
    rules stay;
  - after the `Bash(docker *)` absence check, add

    ```bash
    jq_is '.permissions.ask | index("Bash(docker rm*)")' null \
          "the docker rm gate is gone: the classifier judges a container removal"
    ```
    `docker rmi` staying is pinned by the exact-list assertion, as before.
- [x] **Step 2: see it fail.** `./tests/run.sh claude-settings`: the exact-list assertion and the
  new absence assertion fail.
- [x] **Step 3: the change.** In `dot_claude/modify_private_settings.json`, the `ask` array:
  remove `"Bash(docker rm*)",` and put above the docker lines

  ```
  # NOTE: no "Bash(docker rm*)" here on purpose. It prompted on every docker rm,
  # test containers the line itself created included, and an ask rule is absolute (no
  # allow rule or hook narrows it). Removed 2026-12-25: the auto-mode classifier judges
  # docker rm now, as it does docker container rm. The four rules below stay.
  ```

  The comment sits inside the single-quoted jq program: it holds no apostrophe. `bash -n
  dot_claude/modify_private_settings.json` passes after the edit.
- [x] **Step 4: see it pass.** `./tests/run.sh claude-settings` passes, all assertions.
- [x] **Step 5: the rendered list.** `command chezmoi --source <checkout> cat ~/.claude/settings.json`
  piped through `jq '.permissions.ask | map(select(test("docker")))'` prints exactly the four
  remaining rules.
- [x] **Step 6: revert check.** Put the rule back in the template, see the exact-list and absence assertions fail,
  restore.
- [x] **Step 7: commit** both files in one commit.

## Finish

Task 1 is done (commit `7533622`). The finish itself is not ticked here, because it runs after this
file's last commit: `./tests/run.sh --changed` with totals as passed/total, the cold diff review,
the pre-merge review against `origin/main`, and the PR with `--boundary`. The PR records their
outcome. The spec's Status went from `Approved` to `Implemented` in one commit.
