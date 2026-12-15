# Gate reads glab's `--jq` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Implemented (the pull request of branch `fix/xreview-guard-cli-glab-pin`). Completed
2026-12-15: do not run this plan again. The steps under Finish run on this commit; the pull request
holds their results.

**Goal:** The pre-merge gate reads a `glab api` call with `--jq` as glab 1.139.0 does, and the
canary's pin records that glab 1.139.0 was weighed.

**Architecture:** `GLAB_API_VALUE` in the gate is the one list of glab `api` options that take a
value; `--jq` joins it. The canary's pin then moves to the names and version measured.

**Tech Stack:** Python 3 (the gate), bash suites, `./tests/run.sh`.

**Spec:** `docs/superpowers/specs/2026-12-15-xreview-guard-glab-jq-design.md`

## Global Constraints

- Touch only the spec's `May touch`: `dot_claude/xreview-guard.py`, `tests/xreview-guard.test.sh`,
  `tests/xreview-guard-cli.test.sh`, `docs/superpowers/`. Not the forge guard, the settings, or the
  gh and az parts of the gate and the pin.
- Never run a gated verb, with or without `--help`; never use `XREVIEW_GUARD=off`. The suites feed
  the gate command strings and run none of them.
- Execute suites (`./tests/x.test.sh`), never `bash tests/x.test.sh`.
- Public repository: nothing private, no agent attribution. Check `git branch --show-current` before
  each commit.
- Both tasks are small, so the line's own session does them, in order.

## Review Focus

- An expression that looks like an option (`--jq --method=GET`): glab takes it as the expression, so
  the call is still a POST and stays gated. Pinned in Task 1.
- `--jq=X`, and `--jq X` after the endpoint, read as before: no other set or function of the gate
  changes.
- gh's options and the canary's gh and az pins stay as they are.

---

### Task 1: The gate reads `--jq`

**Depends on:** none

**Files:** `tests/xreview-guard.test.sh` (section R), `dot_claude/xreview-guard.py:896-902`

**Interfaces:** Produces: `GLAB_API_VALUE` containing `"--jq"`; `parse_api`, `may_write` and
`api_placeholder` read it unchanged.

- [x] **Step 1: Test first.** After case R7 in `tests/xreview-guard.test.sh`, add:

```bash
# glab's --jq takes a value (1.139): the word after it is the expression, never the endpoint or an
# option, even when it ends as a GraphQL endpoint does or spells a method.
is "R8 glab's --jq before the endpoint: a merge behind an expression ending in /graphql and a write behind one spelling a method are denied, an approved, pinned merge and a GraphQL query are allowed" \
   "$(denies "$W" "glab api --jq '. #/graphql' -X PUT $GLM" "$PIN") $(denies "$W" "glab api --jq --method=GET $GLM -f sha=$REBASED" 'writes to an MR/PR path whose source, head or destination') $(decision "$W" "glab api --jq .iid -X PUT $GLM -f sha=$REBASED") $(decision "$W" "glab api --jq .data graphql -f query='query { currentUser { username } }'")" \
   "1 1 allow allow"
```

- [x] **Step 2: Run** `./tests/xreview-guard.test.sh` — expected: R8 alone FAILs, `got: 0 0 deny
  deny`.
- [x] **Step 3: Implement.** In `dot_claude/xreview-guard.py` add `"--jq"` to `GLAB_API_VALUE` after
  `"--input"`, keeping lines within 100 columns. In the comment above `GH_API_VALUE`, `glab 1.130's`
  becomes `glab 1.139's`; gh's version stays.
- [x] **Step 4: Run** `./tests/xreview-guard.test.sh` — expected: every case passes, 570/570.
- [x] **Step 5: Commit** both files: "Pre-merge gate: glab api's --jq takes a value".

### Task 2: The pin moves to glab 1.139.0

**Depends on:** Task 1 (the pin says the gate has weighed `--jq`)

**Files:** `tests/xreview-guard-cli.test.sh`

- [x] **Step 1: See it fail.** Run `./tests/xreview-guard-cli.test.sh` — expected: exit 2, the two
  `INCONCLUSIVE:` lines of the spec.
- [x] **Step 2: Move the pin.** `PIN_VERSIONS`: `glab 1.139.0`. `PIN_GLAB_TOP`: `artifact-central` in
  place of `artifact-registry`. `PIN_GLAB_API_FLAGS`: `--jq` after `--input`.
- [x] **Step 3: Run** it again — expected: exit 0, seven `PASS` lines.
- [x] **Step 4: Commit:** "Move the pre-merge gate's CLI pin to glab 1.139.0", the body naming the
  outcome of each name: `artifact-central` (the renamed `artifact-registry`) left ungated, `--jq`
  read as an option with a value.

### Finish

- [ ] Task review of Task 1 (a safety boundary), then the final whole-branch review. Fix what they
  find.
- [ ] Final pre-merge commit: the spec reads `Implemented`, this plan `Implemented` with its boxes
  ticked.
- [ ] On that commit, `./tests/run.sh --changed`: no `FAIL`, no `????` row; keep its `needs: heavy`
  lines for the PR.
- [ ] Codex's pre-merge review of `origin/main...fix/xreview-guard-cli-glab-pin` on the same commit.
  Any later commit needs a new test run and a new round.
- [ ] Push that head; PR against `main`, assigned to Michael, merge state with `--boundary`.
