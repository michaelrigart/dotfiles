# `/ship` and `/steward` stay off: implementation plan

> **Completed 2026-12-05** on branch `feat/disable-ship-steward`; do not run it again.
>
> **For agentic workers:** run by its controller with the `plan-run` skill. Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** The rendered `~/.claude/settings.json` turns off `/ship` and `/steward` on every apply:
`env.CLAUDE_CODE_DISABLE_SHIP = "1"`, and `skillOverrides` `"ship-local"` and `"steward"` set to
`"off"`.

**Architecture:** `dot_claude/modify_private_settings.json` is a pure stdin-to-stdout jq filter. The
owned `env` object replaces the live `env` wholesale, so the variable goes in it. `skillOverrides`
is owned entry by entry (`.skillOverrides = (live + forced entries)`), so the two skills join the
forced entries there. `tests/claude-settings.test.sh` feeds fixtures through the script and asserts
the output with `jq_is`.

**Tech stack:** bash 3.2, jq.

**Spec:** `docs/superpowers/specs/2026-12-05-disable-ship-steward-design.md` (signed at `f8f3326`).
Read its Mandate and Design before the task.

## Global constraints

- Edit only `dot_claude/modify_private_settings.json` and `tests/claude-settings.test.sh` in this
  checkout (`~/.local/share/chezmoi-feat-disable-ship-steward`). Never write or print
  `~/.claude/settings.json`, never run `chezmoi apply`.
- The modify script's jq program is one single-quoted shell string: no apostrophes anywhere in it.
- Read `tests/AGENTS.md` before touching `tests/`. Run the suite as `./tests/run.sh claude-settings`
  (or `./tests/claude-settings.test.sh`), never with an interpreter prefix. Report totals as
  passed/total.
- Comments match the surrounding style: say why, briefly. No license headers, no agent attribution.
- Implementers do not commit; the controller commits.

## Review focus

1. A live file with `env.CLAUDE_CODE_DISABLE_SHIP` set to `"0"` or `""`, or `skillOverrides` with
   `ship-local`/`steward` set to `"on"`, renders all three back to their owned values.
2. Every other live `skillOverrides` entry is still carried.
3. Each new assertion fails when its line is removed from the modify script (revert check).

## Task 1: assert, then turn both layers on

**Depends on:** none

**Files:** `tests/claude-settings.test.sh`, `dot_claude/modify_private_settings.json`

- [x] **Step 1: write the failing assertions.** In `tests/claude-settings.test.sh`:
  - Beside the `SSL_CERT_FILE` assertion (section around line 490), on the bare file: assert
    `.env.CLAUDE_CODE_DISABLE_SHIP` is `1`, with a one-line comment on why (the docs' table: their
    own steps and watch turns run outside the forge guard, the push guard, the xreview gate and git
    hooks).
  - In the `skillOverrides` section (around line 1208), on the bare file: assert
    `.skillOverrides["ship-local"]` and `.skillOverrides.steward` are `off`. Change the two
    `.skillOverrides | length` expectations from 17 to 19 and the label "exactly 17 skills" to 19.
  - In the existing live-file case for `skillOverrides` (around line 1232): add
    `"ship-local":"on","steward":"user-invocable-only"` to the fixture, and assert both render
    `off`.
  - Add one live-file case for `env` in section E2, beside the `ANTHROPIC_*` cases (around line
    418), which already emit a live fixture and then `{}` again: a fixture with
    `{"env":{"CLAUDE_CODE_DISABLE_SHIP":"0"}}` renders `1`.
- [x] **Step 2: run it and see it fail.** `./tests/claude-settings.test.sh`: the new assertions and
  the two `length` ones fail; nothing else does.
- [x] **Step 3: implement.** In `dot_claude/modify_private_settings.json`:
  - Add `"CLAUDE_CODE_DISABLE_SHIP": "1"` to the owned `env` object, with a short comment: why
    (their own steps and watch turns run outside the forge guard, the push guard, the xreview gate
    and git hooks; https://code.claude.com/docs/en/ship-command.md), that it turns off both
    commands, and that it needs v2.1.331 or later. No apostrophes: the comment sits inside the
    single-quoted jq program.
  - Leave `$off_synced` and its comment as they are. Add a separate list,
    `["ship-local", "steward"] as $off_bundled`, with its own short comment: the second layer of
    the same guard, which holds if a release drops the variable; bundled skills, keyed by bare
    name (the `ship` alias matches nothing at user level). Merge both lists into the forced
    entries: `(($off_synced + $off_bundled) | map({key: ., value: "off"}) | from_entries)`.
- [x] **Step 4: run it green.** `./tests/claude-settings.test.sh` passes; report passed/total.
- [x] **Step 5: revert check.** Remove each of the three new values from the modify script in turn,
  run the suite, see its assertion fail, restore it. Report the three failing labels.

## After the task

Done-when 3: the controller runs `./tests/run.sh --changed` on the final commit, reports
passed/total, and quotes the heavy-suite lines (`needs: heavy …`) in the pre-merge report.
