# Codex asks Michael before it leaves its sandbox: implementation plan

> **For agentic workers:** run this plan with the `plan-run` skill, in the line's own checkout. The
> line's session does the one task itself: it is two small edits. Steps use checkbox (`- [ ]`)
> syntax for tracking.

**Goal:** the rendered Codex config always names Michael as the approver, and the suite pins that.

**Architecture:** one enforced top-level key in the chezmoi modify template of
`~/.codex/config.toml`, beside the enforced model and effort, and its assertions in section C of
`tests/codex-config.test.sh`.

**Tech Stack:** a chezmoi modify template (Go templates, TOML), a bash suite.

**Spec:** `docs/superpowers/specs/2026-12-30-codex-approvals-ask-michael-design.md`

## Global Constraints

- Only `dot_codex/modify_private_config.toml` and `tests/codex-config.test.sh` change, plus this
  plan's boxes and the spec's Status line.
- The key is `approvals_reviewer`, the value `"user"`, at the top level of the rendered file.
- No other key gains or loses a rule: not `approval_policy`, `sandbox_mode`, `features.*` or `apps`.
- The live `~/.codex` is not touched before the merge.
- No client name in any file, and no tool named as author in a commit.

## Review Focus

1. A live file that names `auto_review`, as Codex's permissions menu writes it: `user` wins.
2. An empty live file, as on a new machine: the key is there.
3. The key is top-level in a file that also has tables: read as `d["approvals_reviewer"]` from the
   parsed output, never by a pattern.
4. A second render of the output changes nothing: K.4 compares whole renders, so it covers the key.

---

## Task 1: enforce the approver, test first

**Depends on:** nothing

**Files:** `tests/codex-config.test.sh`, `dot_codex/modify_private_config.toml`

- [ ] **Step 1: the failing test.** In section C of `tests/codex-config.test.sh`:
  - the section's `echo` becomes `C. the reviewer's model and effort and the approver are enforced;
    tier and plan-mode effort are seeded`;
  - the first fixture gains the line `approvals_reviewer = "auto_review"`, and after its effort
    assertion:

    ```bash
    tq 'd["approvals_reviewer"]' "'user'"          "approvals go to Michael over a live auto_review"
    ```
  - after the effort assertion of the `emit ''` half:

    ```bash
    tq 'd["approvals_reviewer"]' "'user'"          "approvals go to Michael when no approver is named"
    ```
- [ ] **Step 2: see it fail.** `./tests/run.sh codex-config`: exactly the two new assertions fail,
  the first with `'auto_review'`, the second with a `KeyError`.
- [ ] **Step 3: the change.** In `dot_codex/modify_private_config.toml`:
  - the header list gains, after the line on the reviewer's model and effort, a line in the same
    shape: `- enforce Michael as the approver,`;
  - after the `model_reasoning_effort` line, a comment and the key:

    ```
    {{- /* Approvals go to Michael. With no approver named, Codex 0.180.0 and later let an automatic
           reviewer answer when a workspace-write session asks to leave its sandbox (spec
           2026-12-30-codex-approvals-ask-michael). Enforced, not seeded: Codex's permissions menu
           writes this same key.                                                           */ -}}
    {{- $config = setValueAtPath "approvals_reviewer" "user" $config -}}
    ```
- [ ] **Step 4: see it pass.** `./tests/run.sh codex-config`: every assertion passes.
- [ ] **Step 5: commit** both files: `Codex config: approvals go to Michael, not the automatic
  reviewer`.
- [ ] **Step 6: done-when 2.** A script in the scratchpad, not committed, renders one live file that
  names `auto_review` through this branch's template and through `main`'s
  (`git show main:dot_codex/modify_private_config.toml`), with `chezmoi execute-template
  --with-stdin` as the suite does. For each render it starts the installed Codex's `app-server` with
  that file in a throwaway `CODEX_HOME`, sends one `thread/start` (sandbox `workspace-write`,
  approval policy `on-request`), and prints `approvalsReviewer` from the answer. Expected: `user`
  for this branch, `auto_review` for `main`. Both lines and the Codex version go in the PR.
- [ ] **Step 7: as Michael will get it.** `command chezmoi --source <checkout> cat
  ~/.codex/config.toml | rg '^approvals_reviewer'` prints `approvals_reviewer = "user"`.

## Finish

`./tests/run.sh --changed` on the final commit, the final review, the pre-merge review, then the PR.
After the merge and Michael's apply on both Macs, the line checks done-when 4 of the spec.
