# Guards: a quoted separator is a word — Implementation Plan

**Status:** In progress

> **For agentic workers:** this plan is run by the line's own session (four tightly coupled changes
> to the same two guards), task by task, each with its own commit and a task review on
> `sp-reviewer`. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** no quoted word makes the pre-merge gate or the forge guard miss a write the CLI sends, and
neither refuses or questions a call because of what an option's value says.

**Architecture:** one new module, `dot_claude/shell_words.py`, splits shell text and marks real
operators by type; the gate and the push rule import it. Rule 3 of the forge guard drops its inline
classifier and runs the gate's file in a `--glab-api` mode that walks the command with the gate's
`scan`.

**Tech Stack:** /usr/bin/python3 3.9, bash 3.2, the repository's bash suites.

**Spec:** `docs/superpowers/specs/2026-12-15-guards-quoted-separator-design.md` (Increments: one)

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

1. A command that is a candidate for both rule 4 and rule 3: past the hook's 60 s nothing is
   decided. Rule 4 has a ceiling of 30 s and rule 3 one of 20 s, which no environment value raises
   (Task 3).
2. The gate's module loaded by path, as the suites do, with `dot_claude` not on `sys.path`: the
   import must still find `shell_words` (Task 1).
3. A large command that only mentions `glab` and `api`, a 200 KB here-document: decided at once, and
   refused, not passed, when the helper is missing (Tasks 1 and 3).
4. Empty words, tabs and carriage returns: split as `shlex` splits them (Task 1's parity test).
5. A quoted `'>&'` or `'|'` after a push: an argument, not a redirection or a pipe, so the push is
   not plain (Task 4).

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

- [ ] **Step 1: Write the failing tests.** Section F's `DEP` layout gets `shell_words.py` beside the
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
- [ ] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: AB1 to AB3, AB4's first row, AB5,
  AB6, AB8's `--jq '|'` rows that refuse and F21 to F24 fail (AB5 and AB6 on the missing module),
  the rest passes.
- [ ] **Step 3: Implement `shell_words.py`.** A single pass over the text with the state (word so
  far or None, quote character or None). Outside quotes a backslash takes the next character; inside
  double quotes it is dropped only before `"` and `\` (`escapes=True`: also `$` and `` ` ``); a
  backslash at the end and an open quote raise `ValueError`. A run of `PUNCT` characters outside
  quotes is one `Operator`. Blanks are `" \t\r"`.
- [ ] **Step 4: Move the gate onto it.** Insert the file's own directory at the front of `sys.path`,
  then import `is_operator` and `split_words`. `tokenize` returns
  `split_words(strip_redirections(text, digits), escapes)`. Delete `PUNCT`, `dquote_escapes`, the
  old `is_operator` and the `shlex` import. In `parse_plain` the leading and trailing newline and
  the `&&` after `cd` ask `is_operator(t, ...)`. `candidates` yields, for each tool word, its words
  up to the next `Operator` and up to each word made of `PUNCT` characters before it; past
  `MAX_ENDS = 32` of those it raises `Unfinished(PLAIN)`, a `Deny`.
- [ ] **Step 5: The front's last resort.** A command holding `$'` is refused. Each of the two
  readings (continuations joined, as written) becomes one line of its own, newlines turned into
  blanks, before the pattern is searched. A text tool that fails is a refusal, never "no match": a
  non-zero status while the text is prepared, or any status of the search but 1. The search reads
  all its input (no `grep -q`), since an early match would end `printf`, with a 1 where SIGPIPE is
  ignored. In `main`, `crude` lets `Unfinished` through: a limit reached there is no miss.
- [ ] **Step 6: Deploy it.** `!.claude/shell_words.py` in `.chezmoiignore`; the subject rows; the
  file in this suite's subject check and in the settings suite's helper list.
- [ ] **Step 7: Run** `./tests/run.sh xreview-guard claude-settings hook-path missing-subject`.
  Expected: no `FAIL`, no `????`. Mutate, one at a time: an `Operator` for a quoted `'|'` (AB1
  fails); `\` dropped before every character in double quotes (AB5); each `is_operator(t, ...)` of
  `parse_plain` back to a text comparison (its AB3 row); `candidates` without the readings up to a
  quoted separator, and without the limit (AB8); the front back to searching line by line (F22), its
  two readings on one line (F22's control), a failed search taken for a miss (F23, F24), `grep -q`
  (F23 where SIGPIPE is ignored), and `crude` keeping `Unfinished` to itself (AB8).
- [ ] **Step 8: Commit** "Guards: one word splitter that marks real operators; the gate uses it".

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

- [ ] **Step 1: Write the failing tests.**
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
    --new --jq --method=PUT`, two unknown options.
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
- [ ] **Step 2: Run** `./tests/xreview-guard.test.sh`. Expected: AC1, AC2, AC3 (its fourth call),
  AC4 and O13 fail; the controls pass (they guard against a weaker net).
- [ ] **Step 3: Implement** (the spec's decision 2). `takes_next`: a long option takes the next word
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
- [ ] **Step 4: Run** the suite. Expected: no `FAIL`. Mutate, one at a time: no doubt in `net_words`
  (AC3 and AC4 fail), and none carried on (AC3); an `=` not read in either loop (AC1); an unknown
  letter read as a boolean (AC3's `-Zq`); a GET in doubt trusted (AC3, AC4); an attached value read
  as unknown (AC1, AC2); `api_unplaced` over every word (AC2); a field by any `=` (O13).
- [ ] **Step 5: Commit** "Pre-merge gate: an option's value is no option and no path; mutations in
  the query string".

### Task 3: Rule 3 reads commands as the gate does

**Depends on:** Task 1 (`is_operator`), Task 2 (`may_write`)

**Files:**
- Modify: `dot_claude/xreview-guard.py` (`scan`, `crude`, `on_alarm`, `main`),
  `dot_claude/executable_git-forge-guard.sh` (fast path, rule 3), `dot_claude/git-push-guard.py`
  (`BUDGET`)
- Test: `tests/git-forge-guard.test.sh`, `tests/subjects/git-forge-guard.tsv` (`xreview-guard.py`
  and `shell_words.py`, both `-`)

**Interfaces — produces:**

```python
Sought = namedtuple("Sought", "seen crude")     # tokens -> bool, and the last resort's pattern
GATED = Sought(gated_anywhere, CRUDE)
GLAB_WRITE = Sought(glab_api_writes, GLAB_API)  # GLAB_API = \bglab\b[^\n]*\bapi\b
def scan(cmd, sought, depth=0): ...
def crude(text, pattern=CRUDE): ...
class Unfinished(Deny): ...                     # Task 1's; the alarm and the nesting limit raise it too
```

`GLAB_API_BUDGET = min(BUDGET, 20)`; in the push guard `BUDGET` is at most 30.0 whatever
`PUSH_GUARD_BUDGET` says. `xreview-guard.py --glab-api`: the command text on stdin;
prints `write`, `read` or `unparseable` and exits 0; any other exit is a failure of the check. In
the shell: `spells <word>...`, the gate's front's test, and `glab_api=0|1`.

- [ ] **Step 1: Write the failing tests** in the rule 3 section (`$BARE`), with this suite's own
  `SEPS`, the nine of Task 1, and a check that the loop ran nine times. Each row fails on the base
  unless marked.
  - ask: `glab api` with `-XDELETE`, `-X=DELETE` and `-iXPUT` on `projects/1/labels/3`; `-X DELETE`
    on the line after `echo hi`, in `for i in 1; do …; done`, after `then`, in `{ …; }`, in `echo
    "$(…)"`, in backticks, behind `timeout 5`; `find . -exec glab api projects/1/issues -f title=x
    \; -exec curl -X GET x \;`, whose words read to the end are a read; `glab -R x api …`, `glab`
    and `api` two blanks apart, `glab 'api' …`, `g'lab' api …`, `$'\x67lab' api …`; and for each
    `SEP`, `glab api -H SEP projects/1/issues -f title=x` (`'()'`, `'>'` and `$'\n'` are *control*:
    the base asks).
  - allow: a read, newline, `rm -f x`; a read, newline, `grep -F a b`; `glab api projects/1 --jq '-1
    # filter'`; two here-documents, one holding `it's glab api -X DELETE p/1`, one `glab api p/1 &&
    glab api -X DELETE p/1`. *Control*: a here-document with the write alone; a read after `# it's a
    comment`; a 200 KB here-document naming `glab` and `api`, decided in under 5 s.
  - a deny wins: `git commit -m 'x⏎⏎Co-authored-by: Claude' && glab api -X DELETE p/1` is denied for
    the attribution (the base asks), and, *control*, the same with `-XDELETE`; `glab mr create
    --description "freeform" && glab api -X DELETE p/1` in `$HEADS` is denied for the template (the
    base asks).
  - the check cannot run, in a staged directory with the front, the gate and `shell_words.py`: first
    the read passes and the write asks; then, without `shell_words.py`, both are denied with
    `$PYNEEDLE`; then, without the gate, the same; `ls -la` stays quiet.
  - the rows under "Rule 3 reads python3's verdict" inject their failure through `PATH`, which the
    fixed `/usr/bin/python3` does not read. They move to stubs in the staged directory: the helper
    missing (a write, a read), one that exits 3, one that prints `banana`.
  - the limits: a Python block loads the gate by path with `XREVIEW_GUARD_BUDGET` at `40`, `x` and
    `5` and reads `GLAB_API_BUDGET` 20, 20 and 5; loads the push guard with `PUSH_GUARD_BUDGET` at
    `100`, `x` and `0.3` and reads `BUDGET` 30, 30 and 0.3; and runs the mode with `scan` replaced
    by a 5 s sleep and the limit at 1: exit 1, nothing printed. Together the two checks then end
    within 50 s; a row that waits that long is not worth its time.
  - the reader's own limits: `glab api projects/1` with 32 times `--jq '|'` passes; with 33, and
    with 10,000 within 5 s, it is denied with the reason that the check could not run; so is a read
    inside nine nested `$( )`, and inside eight it passes.
- [ ] **Step 2: Run** `./tests/git-forge-guard.test.sh`. Expected: the rows above fail but for the
  controls, and every row the suite already had passes, the moved ones included once they are
  staged with the old front's own failure (they fail until Step 4).
- [ ] **Step 3: The helper's mode.** `scan` takes `sought` and hands it down; every `gated_anywhere`
  in it becomes `sought.seen` and every `crude(x)` `crude(x, sought.crude)`.
  `glab_api_writes(tokens)`: some candidate of tool `glab` has `api` after options alone, and
  `may_write` of the words around it. The mode sets the alarm to `GLAB_API_BUDGET`, returns
  `unparseable` on `ValueError` when `crude(cmd, GLAB_API)` matches (else `read`) and on `Deny`, and
  exits 1 on `Unfinished`, which the alarm, the nesting limit and `MAX_ENDS` raise. It reads no
  bypass.
- [ ] **Step 4: The shell.** `spells` with the gap pattern of `executable_xreview-guard.sh`;
  `glab_api=1` when the payload holds `$'` or spells both words; it makes the payload a candidate.
  Rule 3 runs `"$py" -I "$helper" --glab-api` with `$py` chosen as rule 4 chooses it, in place of
  the inline program and the `python3` check; a non-zero exit or an unknown verdict is a deny. **Its
  ask is held in `$pending`,** as rule 4's is, so a deny of rules 1 and 2 still wins over it: the
  wider match would otherwise turn such a deny into an ask. It replaces a held rule 4 ask, as it
  does today, and `allow` releases it, after `FORGE_GUARD=off` too. The messages to the agent stay,
  but for "Restore python3", which becomes the helper (`chezmoi apply`).
- [ ] **Step 5: Run** `./tests/run.sh git-forge-guard xreview-guard`. Expected: no `FAIL`. Mutate:
  `glab_api_writes` that returns False (the ask rows fail); `scan` given the raw text as one more
  nested string (the here-document controls fail); the ask printed at once (the deny-wins rows
  fail); the fast path back to the text `glab api` (the two-blanks, `'api'` and `g'lab'` rows fail);
  `candidates` without the readings up to a quoted separator (the `find` row fails); either limit
  without its ceiling (its row fails); `Unfinished` read as `unparseable` (the rows on the reader's
  own limits fail).
- [ ] **Step 6: Commit** "Forge guard: glab api writes are read as the gate reads them".

### Task 4: Rule 4 sees a push behind a quoted separator

**Depends on:** Task 1 (`split_words`, `is_operator`), Task 3 (`spells`)

**Files:**
- Modify: `dot_claude/git-push-guard.py` (`PUNCT`, `tokenize`, `is_operator`, `parse_plain`,
  `inert_text`, `could_push`), `dot_claude/executable_git-forge-guard.sh` (the selector test)
- Test: `tests/git-forge-guard.test.sh`

**Interfaces — produces:** `live_tokens(cmd, tokens)`, in place of `inert_text`: the tokens it
keeps, or None when the raw text must be read; `word_lists(tokens, depth=0)`; `names_push(tokens,
names)`.

- [ ] **Step 1: Write the failing tests.** `$R` is the suite's repository, `$SHIP` a new one whose
  own configuration holds the alias `ship = push origin main`. Each row fails on the base unless
  marked.
  - deny: `git -C '/x/R&D/repo' push origin main && echo done`; `git -c user.name='A;B' push
    --force origin x | cat`; `bash -c "git -C '/x/R&D' push origin main"`; `git -C '/x/R&D' pom &&
    echo done`; `git '-C' $SHIP ship`, `git -'C' $SHIP ship`, `'cd' $SHIP && git ship`, `g'it' -C
    $SHIP ship`; `git push origin feat '|' tail` and `git push origin feat 2 '>&' 1`, whose extra
    words are arguments made only of separators (the spec's decision 3); `bash -c 'git -C $SHIP
    ship'`, the same with `g"it"`, and `g'it' -C $SHIP ship && echo done`; `env GIT_'CONFIG'_COUNT=1
    git st`.
  - allow: `rg '|' 'git push' docs`; *control*: `git commit -m 'a|b' -m 'git push'`, and `git '-C'
    $SHIP status && echo done`.
  - the suite's own rows that change (decision 3): `sh -c 'git -c "a;b" pom'` moves here from the
    retired spellings and wants a deny; `C3 a quoted operator` and `C3 an escaped pipe` keep their
    deny and want the plain-command reason.
  - a staged directory with the front, the push guard and `shell_words.py`: `git push origin feat`
    passes; without `shell_words.py` it is denied (`could not run`).
- [ ] **Step 2: Run** the suite. Expected: the rows above fail but for the control.
- [ ] **Step 3: The helper.** Import as in Task 1; `tokenize` is `split_words(cmd.replace("\\\n", "
  "))`. Every comparison with an operator's text asks `is_operator(t, ...)`: the newline, `&&`, `;`
  and `|` in `parse_plain`, the `>&` of `2>&1`, the split on `FLAT_OPS`. `word_lists` yields the
  tokens, then those of each word that holds a blank and splits into more than one, to depth 4.
  `names_push`: walking each list, a word whose basename is `git` arms it, an operator that starts a
  command disarms it, and an armed later word in `names` is a hit. `could_push` asks it with `push`
  and `send-pack` beside `push_shape`, and with the aliases beside `alias_text_hit`, over
  `live_tokens` or, when that is None, all the tokens; it collects the selectors over `word_lists`
  and looks for `git` in cmd and for both `git` and `GIT_CONFIG` in cmd with quotes and backslashes
  dropped. `judge` raises `Deny(PLAIN)` for a push with an argument made only of `PUNCT`.
- [ ] **Step 4: The front.** `*git*` becomes `spells git`; the selector test becomes `spells` of the
  long names, a `-C` or `-c` after a blank, quote, backslash or line end, and `cd` before one, gaps
  allowed between the characters.
- [ ] **Step 5: Run** `./tests/run.sh git-forge-guard`. Expected: no `FAIL`, "commands that cannot
  push never run the helper" included. Mutate, one at a time: `names_push` returns False (the rows
  with a quoted `&` or `;` fail); no command strings in `word_lists`; the check in `judge` dropped
  (the C3 rows fail); the front's old selector test (the `'-C'`, `-'C'` and `'cd'` rows
  fail), and its literal `*git*` (the `g'it'` row fails); the text comparisons of `parse_plain` (the
  quoted `'|'` and `'>&'` rows fail) and of `live_tokens` (the `rg '|'` row fails).
- [ ] **Step 6: Commit** "Push guard: a push behind a quoted separator or selector is seen".

### Task 5: Proof, records

**Depends on:** Tasks 1 to 4

**Files:** the spec (Status, measured counts if they moved), this plan (Status, checkboxes)

- [ ] **Step 1: Replay** the recorded commands, sandboxed and from the scratchpad, through the base
  branch's three readers and these: gate verdict (clear, hidden, judged, not plain, unparseable),
  rule 3's verdict, rule 4's `parse_plain` and `could_push` with the aliases stubbed. Expected: no
  gate verdict lost; rule 3's lost asks all reads (the live text of each holds no write); rule 4's
  lost denies none. A lost one that is not false goes back to its task (the spec's decision 3).
- [ ] **Step 2: Enumerate** Task 2's model at six words. Expected: `missed 0`.
- [ ] **Step 3: Render** `.claude/shell_words.py` and both guards with `command chezmoi --source
  <checkout> cat`, lay them out in a scratch directory and feed that copy AB1's and Task 3's first
  rows. Expected: the suites' verdicts.
- [ ] **Step 4: `change-facts`** against the base. Expected: code lines within the spec's size (340,
  at most half again).
- [ ] **Step 5: Run** `./tests/run.sh --changed`. Expected: no `FAIL`, no `????`.
- [ ] **Step 6: Commit** the records, then Codex's pre-merge review of the full range against the
  branch the PR will target, until it approves the head. A commit after the approval, the spec's
  `Implemented` line included, gets a new round.
- [ ] **Step 7: The PR.** Done when all of these hold for one head: the
  approval is for it, the suite ran on it, it is pushed, and the PR is open against `main`, assigned
  to Michael, with its merge state from `merge-state … --boundary`.
