---
name: plan-run
description: Use when running an implementation plan as its controller. Its rules take precedence over superpowers:subagent-driven-development and its templates.
---

# Plan runs

Where this skill and superpowers' subagent-driven-development disagree, this skill wins
(the global instructions, Plan runs). What it does not mention runs as that skill says.

## Batches

A plan covers one increment, and a run ends with that increment's finish.

A batch is dispatched tasks (Who does a task) with no pending dependency, disjoint files (neither
one's tests load the other's), and no shared test resource such as a database, server or port.
Dispatch a batch's implementers together in the line's checkout; they do not commit. Then commit
the tasks one at a time, check or review each on exactly its commit, and run the batch's focused
suites together once.

## Who does a task

This replaces "Fresh subagent per task". Dispatch an implementer for a task that is sizeable and
separable. Do the others yourself, in the line's checkout: a small task, or tasks so coupled that
each builds on what the last one showed. A task you do keeps its own commit and its own review or
check, as below, and you are the implementer its fix rounds resume.

## Which tasks get a per-task review

This replaces "Never skip the task review". A task gets the task review
(`task-reviewer-prompt.md`, on `sp-reviewer`) when it touches a safety boundary as global Sizing
lists it, or when a later task calls, extends or reads what it creates (a function, a command, a
file format, a schema), as that task's `Depends on:` line says. Running after a task, or sharing a
file or a suite with it, does not count.

Every other task gets your check instead, and no reviewer: run its focused tests yourself and read
the result; compare its commit's files with the brief's; and read the lines its commit removes from
test files, so that no assertion is dropped or weakened and no test is skipped. A failed check goes
back to the implementer as a fix round. The final whole-branch review and Codex's pre-merge review
still read every task.

## Triage

This replaces "adjudicate only at the cap". Apply the global instructions' Claude review findings
rule to every finding of a task review, re-review or final review as it arrives, before any fix
round. A finding without code is a ledger line, `Ruling: no code — <finding> — <theoretical|style>:
<why>`, and reaches the final report's rulings with the others. Every finding that gets code enters
the fix loop in its round, whatever its severity; nothing else does. A spec-compliance gap is never
triaged: fix it, or take it to Michael as a spec change. Under a mandate it is a decision made
without him (the `autonomous-run` skill). The reviewer's prompt never carries the triage: it
reports everything, and you triage. Hand the final review your no-code rulings with the other
ledger lines; one it reopens by naming a real caller gets code. A finding you ruled on that Codex
raises later is a Codex finding, handled by the `cross-review` skill.

## Tests

This replaces `implementer-prompt.md`'s "run the full suite once before committing". Every
implementer and fixer dispatch says: run the suites for what you changed and the linters, never the
full suite. You run the full suite once, after the last task, and fix a red run before dispatching
the final review. The global instructions' rule for the final commit still holds.

## Routing

This replaces Model Selection's reviewer and escalation choices.

- Dispatch the `sp-*` type and never pass `model`: the type carries it.
- Task reviews and re-reviews: `sp-reviewer`. The final whole-branch review: `sp-architect`.
- Fix rounds 1–3 resume the implementer. Rounds 4–5 and the final fix wave go to `sp-standard`, and
  to `sp-architect` only after an `sp-standard` round on the same findings failed.

## Before the final review

Run the change once the way its user will, inside the sandbox: the `run` skill for an app;
`command chezmoi --source <checkout> cat <target>` or `apply --dry-run --verbose` for the dotfiles;
a CLI against a scratch home. Record the command and what it showed in the ledger. Anything
unexpected is a finding for the final review's fix wave. What needs Michael (an apply, an
unsandboxed or live suite) goes in the final report as his step.

Run `change-facts <base>...<head>` and record its output in the ledger. For a spec with a
`**Size:**` line, a code figure over the ceiling, or half again over the increment's estimate in
the spec, stops the run: the proposed split goes to Michael, because it changes the spec. Under a
mandate the controller makes the split itself and records it (the `autonomous-run` skill). An
increment whose signed spec records that it cannot be split is not stopped by the ceiling, only by
its estimate. A spec signed without a `**Size:**` line is never split.

## After the run

Delete a finished `.superpowers/sdd/<plan>` workspace with `sdd-clean <workspace>`, never `rm -rf`.
