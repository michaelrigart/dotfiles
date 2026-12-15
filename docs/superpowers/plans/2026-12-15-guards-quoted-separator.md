# Guards: a quoted separator is a word — Implementation Plan

**Status:** Completed (increment 1; the pull request is Step 7 of Task 3)

> **For agentic workers:** this plan is run by the line's own session, task by task, each with its
> own commit and a task review on `sp-reviewer`. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** no quoted word makes the pre-merge gate miss a write the CLI sends, and it refuses no call
because of what an option's value says.

**Architecture:** one new module, `dot_claude/shell_words.py`, splits shell text and marks real
operators by type, and the gate imports it. The forge guard follows in
`2026-12-15-guards-quoted-separator-forge-guard.md`.

**Tech Stack:** /usr/bin/python3 3.9, bash 3.2, the repository's bash suites.

**Spec:** `docs/superpowers/specs/2026-12-15-guards-quoted-separator-design.md`, increment 1

**Base:** `main`, which holds PR #109 (`--jq` in `GLAB_API_VALUE`) since 2026-12-15.

## Global Constraints

- May touch only the files the spec's mandate lists. Not the settings, the ledger, the git hooks, or
  the canary's pin.
- Python 3.9: no match statements, no `X | Y` type unions. Shell fronts run under bash 3.2.
- A guard that fails denies its candidates. A command that is no candidate starts no subprocess.
- Never run a gated verb, with or without `--help`; never set `XREVIEW_GUARD=off` or
  `FORGE_GUARD=off` outside the suites' own cases. The suites feed the guards strings.
- Nothing private is committed: no project or client name from the recorded commands.
- Each new behaviour has rows that fail on the guards of the base branch before its code is written.
  Rows marked *control* pass there too and guard against asking or denying too much, or too little;
  the task names the mutation that fails them, as for test E and the parity test.
- Comments and docstrings in the guards that describe the old reading are corrected in the task that
  changes it.

## Review Focus

1. The gate's module loaded by path, as the suites do, with `dot_claude` not on `sys.path`: the
   import must still find `shell_words` (Task 1).
2. A large command that only mentions a gated verb, a 200 KB here-document: refused, not passed,
   when the helper is missing (Task 1).
3. Empty words, tabs and carriage returns: split as `shlex` splits them (Task 1's parity test).
4. A command with thousands of quoted separators: decided within 5 s (Task 1).

---

### Task 1: The splitter, and the gate on it

**Depends on:** none

**Files:**
- Create: `dot_claude/shell_words.py`
- Modify: `dot_claude/xreview-guard.py` (`PUNCT`, `dquote_escapes`, `tokenize`, `is_operator`,
  `candidates`, `parse_plain`, the imports), `dot_claude/executable_xreview-guard.sh` (the last
  resort), `.chezmoiignore`
- Test: `tests/xreview-guard.test.sh`, `tests/claude-settings.test.sh` (the helper list),
  `tests/subjects/xreview-guard.tsv` (`own`), `tests/subjects/hook-path.tsv` (`-`)

**Interfaces — produces:**

```python
PUNCT = ";&|()<>\n"
class Operator(str): ...                   # a run of separators the shell reads as such
def is_operator(token, *texts): ...        # an Operator, and one of texts when any are given
def split_words(text, escapes=False): ...  # str and Operator items; ValueError on unbalanced quotes
```

- [x] **Step 1: Write the failing tests.** Section F's `DEP` layout gets `shell_words.py` beside the
  guard and the ledger. The suite's subject check, which exits 2 on a missing file, gets it in Step
  6 only, so that the red run reaches the new rows. A new section "AB. a quoted separator is a
  word", after section R's variables exist, with

  ```bash
  NL=$'\n'
  SEPS=("'|'" '"|"' "';'" "'&&'" "'()'" "'>'" "'$NL'" '\|' "\$'\\n'")
  ```

  - AB1 for each `SEP`: `denies "$W" "gh api --jq $SEP -X PUT $GHM" "$PIN"` is 1.
  - AB2 the same after `-t`, `-H`, `-p` and `--cache` with `'|'`, and for `glab api -H '|' -X PUT
    $GLM`.
  - AB3 `decision` is `deny` for `git --namespace ';' merge side` and `git -C ';' merge side`; and
    nested, `bash --rcfile ';' -c 'git merge side'` and `bash -c "gh api --jq '|' -X PUT $GHM"` are
    refused as no plain command (`denies … 'in a shape the gate does not check'`). Approved merges
    with a quoted operator where `parse_plain` looks for a real one are denied, and pass on the
    base: `cd $W '&&' git merge feature`, `'⏎' git merge feature` and `git merge feature '⏎'`.
  - AB4 allowed: `git merge -m ';' feature`, approved, which the base refuses as no plain command;
    and, *control*, `gh api --jq '|' -X PUT $GHM -f sha=$REBASED`, approved and pinned.
  - AB5 parity: a Python block loads `shell_words.py` by path and compares `split_words(t)` with
    `shlex` (posix, `punctuation_chars=PUNCT`, whitespace `" \t\r"`, `whitespace_split`, no
    commenters) for every string of up to four characters of `` a'"\$`|\n\t\r# `` and a blank,
    `ValueError` included; prints `0` differences.
  - AB6 marks: `split_words("a '|' | b \\; ;")` is `["a","|","|","b",";",";"]` with `is_operator`
    `[F,F,T,F,F,T]`; `is_operator` with texts is true only for an operator of that text; with
    `escapes=True`, `"\$x"` in double quotes loses its backslash and without it keeps it.
  - AB8 (the spec's decision 1) refused as no plain command, a gated call that only the reading up
    to the quoted separator finds: `find . -exec gh api graphql -f query='mutation {
    mergePullRequest … }' \; -exec gh api graphql -f query='{ viewer { login } }' \;`; `find . -exec
    glab api projects/:id/merge_requests -f title=t \; -exec curl -X GET x \;`; `watch gh api
    repos/acme/app/pulls -f title=t '|' curl -X GET x`; and the first with `--jq '|'` before
    `graphql`. All but the last are *control*: the base cuts there. *Control*, allowed: two reads in
    one `find`, and a glab read with 32 times `--jq '|'`. The same read with 33 is refused, and with
    10,000 within 5 s.
  - F21 after F20 the guard is moved back and `deployed 'git merge feature'` passes; then only
    `shell_words.py` is moved away and the reason holds `could not run`; then it is moved back.
  - F22 `fallback` denies a `git --namespace 'a⏎b' merge topic` (a real newline in the quotes) and
    `$'\x67it' merge topic`, and, *control*, allows `echo merge; git status`; F23 it denies `git
    merge side` followed by a 200 KB comment; F24 it denies `git mer\⏎ge side`, a verb only the
    joined reading holds, with a stub in front on `PINNED_PATH` that makes `grep`, then `tr`, then
    `awk` exit 3.
- [x] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: AB1 to AB3, AB4's first row, AB5,
  AB6, AB8's `--jq '|'` rows that refuse and F21 to F24 fail (AB5 and AB6 on the missing module),
  the rest passes.
- [x] **Step 3: Implement `shell_words.py`.** A single pass over the text with the state (word so
  far or None, quote character or None). Outside quotes a backslash takes the next character; inside
  double quotes it is dropped only before `"` and `\` (`escapes=True`: also `$` and `` ` ``); a
  backslash at the end and an open quote raise `ValueError`. A run of `PUNCT` characters outside
  quotes is one `Operator`. Blanks are `" \t\r"`.
- [x] **Step 4: Move the gate onto it.** Insert the file's own directory at the front of `sys.path`,
  then import `is_operator` and `split_words`. `tokenize` returns
  `split_words(strip_redirections(text, digits), escapes)`. Delete `PUNCT`, `dquote_escapes`, the
  old `is_operator` and the `shlex` import. In `parse_plain` the leading and trailing newline and
  the `&&` after `cd` ask `is_operator(t, ...)`. `candidates` yields, for each tool word, its words
  up to the next `Operator` and up to each word made of `PUNCT` characters before it; past
  `MAX_ENDS = 32` of those it raises `Unfinished(PLAIN)`, a `Deny`.
- [x] **Step 5: The front's last resort.** A command holding `$'` is refused. Each of the two
  readings (continuations joined, as written) becomes one line of its own, newlines turned into
  blanks, before the pattern is searched. A text tool that fails is a refusal, never "no match": a
  non-zero status while the text is prepared, or any status of the search but 1. The search reads
  all its input (no `grep -q`), since an early match would end `printf`, with a 1 where SIGPIPE is
  ignored. In `main`, `crude` lets `Unfinished` through: a limit reached there is no miss.
- [x] **Step 6: Deploy it.** `!.claude/shell_words.py` in `.chezmoiignore`; the subject rows; the
  file in this suite's subject check and in the settings suite's helper list.
- [x] **Step 7: Run** `./tests/run.sh xreview-guard claude-settings hook-path missing-subject`.
  Expected: no `FAIL`, no `????`. Mutate, one at a time: an `Operator` for a quoted `'|'` (AB1
  fails); `\` dropped before every character in double quotes (AB5); each `is_operator(t, ...)` of
  `parse_plain` back to a text comparison (its AB3 row); `candidates` without the readings up to a
  quoted separator, and without the limit (AB8); the front back to searching line by line (F22), its
  two readings on one line (F22's control), a failed search taken for a miss (F23, F24), `grep -q`
  (F23 where SIGPIPE is ignored), and `crude` keeping `Unfinished` to itself (AB8).
- [x] **Step 8: Commit** "Guards: one word splitter that marks real operators; the gate uses it".

### Task 2: The gate reads an option's value as a value, and the query string

**Depends on:** Task 1 (the suite's section AB, `SEPS`)

**Files:**
- Modify: `dot_claude/xreview-guard.py` (beside `GLAB_API_VALUE`; `api_gated`, `may_write`,
  `api_unplaced`, `api_placeholder`)
- Test: `tests/xreview-guard.test.sh`

**Interfaces — produces:**

```python
API_BOOLEANS = {"-i", "--include", "--paginate", "--silent", "--slurp", "--verbose",
                "--allow-escape-sequences"}
def takes_next(word, takes_value): ...  # True, False, or None for an option the gate does not know
def net_words(args, tool): ...          # [(word, the word after it, doubt)] of the words the net reads
def may_write(args, tool): ...          # as today, over net_words
```

- [x] **Step 1: Write the failing tests.**
  - AC1 allowed: `gh api repos/acme/app/pulls/9 --jq '-1 # filter'`, the same with `'-1 # eXtra'`
    and with `-iq`, the glab MR read with `--jq '-1 # filter'`, the first with `-HAccept:x` before
    it, and both reads with `-i=false` before it.
  - AC2 allowed, a write to `repos/acme/app/issues -f title=t` with: `--jq '.x | "/pulls/"'`, `--jq
    '. #/graphql'`, `-t '/pulls/'`, `-H 'X: /pulls/9'`, `--input /x/pulls/body.json`; and to
    `projects/acme%2Fapp/issues` with `--jq '"/merge_requests/"'`; and a write given by `-iXPOST`
    with `--jq '"/pulls/"'`.
  - AC3, *control*, still denied: `gh api -X PUT $GHM --jq '-1 # filter'` (`$PIN`);
    `gh api $GHM --new --jq --method=PUT` and `gh api $GHM -Zq --method=PUT` (`$SPELL gh`). Not
    controls, `$SPELL gh`: `gh api $GHM -f sha=x --new -XGET` (the base passes it) and `gh api $GHM
    -f --method=PUT --new --method=GET` (the base stops it). *Control*: `gh api $GHM --old --jq --jq
    --new --jq --method=PUT`, two unknown options; and `gh api $GHM -f --method=PUT -zXGET`.
  - AC4 the net: a Python block loads the guard by path and runs every call of one to four words
    over `repos/o/r/pulls/7/merge`, `repos/o/r/issues`, `-X`, `PUT`, `GET`, `-f`, `a=b`, `-fa=b`,
    `--jq`, `-q`, `-iq`, `-1 # fX`, `--method=PUT`, `-XGET`, `--new`, `-z`, `-i`, `-zq`, through a
    model of pflag that also knows `--new V` and `-z V`; a call the model sends as POST, PUT or
    PATCH to the merge endpoint must be seen by `api_gated(parse_api(…))` or `api_unplaced`. It
    prints `1553 missed 0`.
  - O13 denied (`this GraphQL call`): `gh api 'graphql?query=…' -X POST` with `mutation {
    mergePullRequest(input: {}) { clientMutationId } }` plain and percent-encoded; `glab api
    'graphql?query=…' -X POST` with a plain `mutation { mergeRequestAccept … }`; glab with an
    absolute `https://forge.example/api/graphql?query=…` and `mutation+x%7BmergeRequestAccept…`; and
    with the parameter behind `?a=b;`; and, `$SPELL gh`, behind `--new x`. O14, *control*, allowed:
    the same endpoint with `{viewer{login}}` percent-encoded, and with a `createNote` mutation.
- [x] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: AC1, AC2, AC3 (its fourth call),
  AC4 and O13 fail; the controls pass (they guard against a weaker net).
- [x] **Step 3: Implement** (the spec's decision 2). `takes_next`: a long option takes the next word
  when it is in the value set, takes none when it holds an `=` or is in `API_BOOLEANS`, else None; a
  short one is read letter by letter, where a value letter takes the next word only when it is the
  last, an `=` after any letter starts its value and ends the reading (`may_write` stops there too),
  and a letter in neither set is None. `net_words` walks the args once and leaves out the word
  after one that takes it, unless that one is in doubt: the word after an unknown option is, and so
  is the word after an option in doubt that would take it. `may_write` iterates over `net_words` and
  skips a GET or HEAD given in doubt; `api_unplaced` asks `names_gated_path` of the same words, and
  there a field is a word whose `=` stands before any `?`. `api_placeholder` uses `may_write`.
  `api_gated` also searches `unquote_plus` of everything after
  the endpoint's first `?` for `MUTATIONS`.
- [x] **Step 4: Run** the suite. Expected: no `FAIL`. Mutate, one at a time: no doubt in `net_words`
  (AC3 and AC4 fail), none carried on, and none inside a bundle (AC3); an `=` not read in either
  loop (AC1); an unknown letter read as a boolean (AC3's `-Zq`); a GET in doubt trusted (AC3, AC4);
  an attached value read as unknown (AC1, AC2); `api_unplaced` over every word (AC2); a field by any
  `=` (O13).
- [x] **Step 5: Commit** "Pre-merge gate: an option's value is no option and no path; mutations in
  the query string".

### Task 3: Proof, records

**Depends on:** Tasks 1 and 2

**Files:** the spec (measured counts if they moved), this plan (Status, checkboxes)

- [x] **Step 1: Replay** the recorded commands, sandboxed and from the scratchpad, through the base
  branch's gate and this one: clear, hidden, judged, not plain, unparseable. Expected: no verdict
  lost. A lost one that is not false goes back to its task (the spec's decision 3).
- [x] **Step 2: Enumerate** Task 2's model at six words. Expected: `missed 0`.
- [x] **Step 3: Render** `.claude/shell_words.py` and the gate's two files with `command chezmoi
  --source <checkout> cat`, lay them out in a scratch directory and feed that copy AB1's first row.
  Expected: the suite's verdict.
- [x] **Step 4: `change-facts`** against the base. Expected: code lines within the increment's
  estimate (270, at most half again).
- [x] **Step 5: Run** `./tests/run.sh --changed`. Expected: no `FAIL`, no `????`.
- [x] **Step 6: Commit** the records, then Codex's pre-merge review of the full range against the
  branch the PR will target, until it approves the head. A commit after the approval gets a new
  round. The spec stays `In progress`: increment 2 sets `Implemented`.
- [ ] **Step 7: The PR.** Done when all of these hold for one head: the
  approval is for it, the suite ran on it, it is pushed, and the PR is open against `main`, assigned
  to Michael, with its merge state from `merge-state … --boundary`.

### Task 4: The front refuses what nothing has read (decision 5)

Added by the pre-merge review. It replaces the search of Task 1's Step 5 and rows F8 to F11 and F22
to F24. Task 3's steps run again on its commit.

**Files:** `dot_claude/executable_xreview-guard.sh`, `dot_claude/xreview-guard.py`,
`tests/xreview-guard.test.sh`.

**Depends on:** Task 1.

- [x] **Step 1: Write the failing tests.**
  - D11b: a truncated payload with a merge is denied though its description names the bypass.
  - F4: a helper that exits 3 denies `git commit -m "a new test"` too.
  - With the helper missing, `fallback` denies: F8, *control*, the merges of the old F8 to F10, F22
    and F23; F8b `env -S'git merge topic'` and `env -Sgit\ merge\ topic`; F8c `git log --merges`,
    `echo merge; git status` and, *control*, `printf $'a\nb'` (as the signed design says).
  - F9, *control*: it allows `git status`, `ls -la` and a merge with the bypass on it.
  - F9b, *control*: it allows `chezmoi apply` described as "Restore the git merge guard", and so
    `echo ok` in ten nested `$(echo …)`.
  - F10: a merge whose description names the bypass is denied, with `jq` working (*control*) and
    failing, and so is one whose command is an object that holds both.
- [x] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: D11b, F4, F8b, F8c and F10
  fail, no control.
- [x] **Step 3: Implement.** The front's fast-path test becomes `candidate`, on the payload. After
  the helper's failure the payload becomes the command as `jq -e '.tool_input.command | strings'`
  prints it, in JSON; the bypass is looked for in it, and a command that is no `candidate` goes on.
  The rest is denied, with no search, and so is the whole payload when `jq` fails or finds no
  string. In the gate, the branch for a payload without a readable command reads no bypass.
- [x] **Step 4: Run** the suite. Expected: no `FAIL`. Mutate: the command not taken out of the
  payload (F9b, F10), no bypass (F9), a failing `jq` read as no candidate (F10), a helper's failure
  allowed (F3, F8), the raw bypass back in the malformed branch (D11b). Replay the recorded commands
  against the commit before this task. Expected: no verdict differs.
- [x] **Step 5: Commit** "Pre-merge gate: with its check unrunnable, refuse all it would have read".

### Task 5: A fragment is never sent

Added by the pre-merge review, under the mandate's first expected decision.

**Files:** `dot_claude/xreview-guard.py`, `tests/xreview-guard.test.sh`, and one comment in
`dot_claude/executable_xreview-guard.sh` (a lone `az` costs a deny while the helper cannot run).

**Depends on:** Task 2.

- [x] **Step 1: Write the failing tests.** O15 denied: `gh api` to `…/pulls#x` and `…/merges#x` with
  a field, to `graphql#x` with a gated mutation in a field, to `graphql?query=…#x` (*control*), and
  `glab api 'projects/1/merge_requests#x'` with a field. O16 allowed: a query in an absolute URL
  whose fragment names `mergeRequestAccept`, `graphql#?query=…`, and `…/issues#/pulls/` with a
  field.
- [x] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: O15 and O16 fail.
- [x] **Step 3: Implement.** `endpoint_parts` cuts the endpoint at its first `#` and returns the
  query string as written; `api_gated` searches that string, and `judge_api` parses it.
- [x] **Step 4: Run** the suite. Expected: no `FAIL`. Mutate: no cut (O15, O16); the query string
  taken from the whole endpoint (O16).
- [x] **Step 5: Commit** "Pre-merge gate: an endpoint's fragment hides no path and is no query".
- [x] **Step 6: The next review round.** Q23b: an approved, pinned `gh api` merge whose endpoint
  ends in `#?note=x` is allowed, and a `sha` that stands only in the fragment pins nothing. O15
  gains `gh api --new v 'graphql#a=b'` with a gated mutation in a field. `judge_api` looks for the
  `?` before the fragment, `names_gated_path` takes no `=` after a `#` for a field's, and
  `endpoint_parts` splits relative and absolute endpoints the same way. Commit "Pre-merge gate: a ?
  in a fragment starts no query string".
