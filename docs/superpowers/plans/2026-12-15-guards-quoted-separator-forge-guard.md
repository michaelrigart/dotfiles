# Guards: a quoted separator is a word, the forge guard — Implementation Plan

**Status:** Completed (increment 2; open in Task 3: the glab pin of Step 4, the review and the
pull request)

> **For agentic workers:** this plan is run by its line's own session, task by task, each with its
> own commit and a task review on `sp-reviewer`. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** rule 3 sees a `glab api` write wherever the gate would see a gated one, no quoted word
makes the forge guard miss a write the CLI sends, and it refuses or questions no call because of
what an option's value says.

**Architecture:** rule 3 of the forge guard drops its inline classifier and runs the gate's file in
a `--glab-api` mode that walks the command with the gate's `scan`. The push rule imports
`shell_words.py`.

**Tech Stack:** /usr/bin/python3 3.9, bash 3.2, the repository's bash suites.

**Spec:** `docs/superpowers/specs/2026-12-15-guards-quoted-separator-design.md`, increment 2

**Base:** `main`, which holds increment 1 since pull request 110 merged.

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

1. A command that is a candidate for both rule 4 and rule 3: past the hook's 60 s the settings
   refuse it, without a reason the agent can act on. Rule 4 has a ceiling of 30 s and rule 3 one of
   20 s, which no environment value raises (Task 1).
2. A large command that only mentions `glab` and `api`, a 200 KB here-document: decided at once, and
   refused, not passed, when the helper is missing (Task 1).
3. A quoted `'>&'` or `'|'` after a push: an argument, not a redirection or a pipe, so the push is
   not plain (Task 2).

---

### Task 1: Rule 3 reads commands as the gate does

**Depends on:** increment 1 (`is_operator`, `candidates`, `may_write`)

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
class Unfinished(Deny): ...                     # increment 1's; the alarm and the nesting limit raise it too
```

`GLAB_API_BUDGET = min(BUDGET, 20)`; in the push guard `LIMIT` is at most 28.0, a second over
`BUDGET`, whatever `PUSH_GUARD_BUDGET` says. `xreview-guard.py --glab-api`: the command text on
stdin; prints `write`, `read` or `unparseable` and exits 0; any other exit is a failure of the
check. In the shell: `spells <word>...`, the gate's front's test, and `glab_api=0|1`.

- [x] **Step 1: Write the failing tests** in the rule 3 section (`$BARE`), with this suite's own
  `SEPS`, the nine of increment 1, and a check that the loop ran nine times. Each row fails on the
  base unless marked.
  - ask: `glab api` with `-XDELETE`, `-X=DELETE` and `-iXPUT` on `projects/1/labels/3`; `-X DELETE`
    on the line after `echo hi`, in `for i in 1; do …; done`, after `then`, in `{ …; }`, in `echo
    "$(…)"`, in backticks, behind `timeout 5`; `find . -exec glab api projects/1/issues -f title=x
    \; -exec curl -X GET x \;`, whose words read to the end are a read; `glab -R x api …`, `glab`
    and `api` two blanks apart, `glab 'api' …`, `g'lab' api …`, `$'\x67lab' api …`; and for each
    `SEP`, `glab api -H SEP projects/1/issues -f title=x` (`'()'`, `'>'` and `$'\n'` are *control*:
    the base asks).
  - allow: a read, newline, `rm -f x`; a read, newline, `grep -F a b`; `glab api projects/1 --jq '-1
    # filter'`; `glab api projects/1/issues -X GET -f state=opened`, and `glab api graphql -X GET -f
    'query={ viewer { login } }'` (without the GET it asks, *control*); two here-documents, one
    holding `it's glab api -X DELETE p/1`, one `glab api p/1 && glab api -X DELETE p/1`. *Control*:
    a here-document with the write alone; a read after `# it's a comment`; a 200 KB here-document
    naming `glab` and `api`, decided in under 5 s.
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
    `100`, `x` and `0.3` and reads `LIMIT` 28, 28 and 1.3; and runs the mode with `scan` replaced by
    a 5 s sleep and the limit at 1: exit 1, nothing printed. Together the two checks then end within
    48 s, and within 50 s with the front's alias listing; a row that waits that long is not worth
    its time.
  - the suite's row on quoted branch names parses the deny's command with `/usr/bin/python3`: the
    `python3` on `PATH` may be a mise shim, whose warning inside the sandbox the row reads as
    output.
  - the reader's own limits: `glab api projects/1` with 32 times `--jq '|'` passes; with 33, and
    with 10,000 within 5 s, it is denied with the reason that the check could not run; so is a read
    inside nine nested `$( )`, and inside eight it passes.
- [x] **Step 2: Run** `./tests/git-forge-guard.test.sh`. Expected: the rows above fail but for the
  controls, and every row the suite already had passes, the moved ones included once they are
  staged with the old front's own failure (they fail until Step 4).
- [x] **Step 3: The helper's mode.** `scan` takes `sought` and hands it down; every `gated_anywhere`
  in it becomes `sought.seen` and every `crude(x)` `crude(x, sought.crude)`; `main` passes `GATED`,
  so the gate's verdicts stay as they are. Rule 3 reads options only, never the endpoint, so the
  gate's rule on an endpoint's `#fragment` has no counterpart here.
  `glab_api_writes(tokens)`: some candidate of tool `glab` has `api` after options alone, and
  `may_write` of the words around it. The mode sets the alarm to `GLAB_API_BUDGET`, returns
  `unparseable` on `ValueError` when `crude(cmd, GLAB_API)` matches (else `read`) and on `Deny`, and
  exits 1 on `Unfinished`, which the alarm, the nesting limit and `MAX_ENDS` raise. It reads no
  bypass.
- [x] **Step 4: The shell.** `spells` with the gap pattern of `executable_xreview-guard.sh`;
  `glab_api=1` when the payload holds `$'` or spells both words; it makes the payload a candidate.
  Rule 3 runs `"$py" -I "$helper" --glab-api` with `$py` chosen as rule 4 chooses it, in place of
  the inline program and the `python3` check; a non-zero exit or an unknown verdict is a deny. **Its
  ask is held in `$pending`,** as rule 4's is, so a deny of rules 1 and 2 still wins over it: the
  wider match would otherwise turn such a deny into an ask. It replaces a held rule 4 ask, as it
  does today, and `allow` releases it, after `FORGE_GUARD=off` too. The messages to the agent stay,
  but for "Restore python3", which becomes the helper (`chezmoi apply`).
- [x] **Step 5: Run** `./tests/run.sh git-forge-guard xreview-guard`. Expected: no `FAIL`. Mutate:
  `glab_api_writes` that returns False (the ask rows fail); `scan` given the raw text as one more
  nested string (the here-document controls fail); the ask printed at once (the deny-wins rows
  fail); the fast path back to the text `glab api` (the two-blanks, `'api'` and `g'lab'` rows fail);
  `candidates` without the readings up to a quoted separator (the `find` row fails); either limit
  without its ceiling (its row fails); `Unfinished` read as `unparseable` (the rows on the reader's
  own limits fail).
- [x] **Step 6: Commit** "Forge guard: glab api writes are read as the gate reads them".

### Task 2: Rule 4 sees a push behind a quoted separator

**Depends on:** increment 1 (`split_words`, `is_operator`), Task 1 (`spells`)

**Files:**
- Modify: `dot_claude/git-push-guard.py` (`PUNCT`, `tokenize`, `is_operator`, `parse_plain`,
  `inert_text`, `could_push`), `dot_claude/executable_git-forge-guard.sh` (the selector test),
  `dot_claude/shell_words.py` (its header)
- Test: `tests/git-forge-guard.test.sh`

**Interfaces — produces:** `live_tokens(tokens)`, in place of `inert_text`: the tokens it
keeps, or None when the raw text must be read; `splits(cmd, tokens)`, its test of whether the tokens
can be trusted; `command_string(t)`, the words of a token that may be a command; `word_lists(tokens,
depth=0)`; `takes_command(sub, args)`, the part of `inert_git` that tells whether git runs an
argument; `given_to(tokens)`, each word with the git subcommand it is given to; `names_push(tokens,
names)`; `subcommand(words)`, the word after git's own options; `gate_tokens(cmd)`, the tokens of
every reading of the gate's `scan`.

- [x] **Step 1: Write the failing tests.** `$R` is the suite's repository, `$SHIP` a new one whose
  own configuration holds the alias `ship = push origin main`. Each row fails on the base unless
  marked.
  - deny: `git -C '/x/R&D/repo' push origin main && echo done`; `git -c user.name='A;B' push
    --force origin x | cat`; `bash -c "git -C '/x/R&D' push origin main"`; `git -C '/x/R&D' pom &&
    echo done`; `git '-C' $SHIP ship`, `git -'C' $SHIP ship`, `'cd' $SHIP && git ship`, `g'it' -C
    $SHIP ship`; `git push origin feat '|' tail` and `git push origin feat 2 '>&' 1`, whose extra
    words are arguments made only of separators (the spec's decision 3); `bash -c 'git -C $SHIP
    ship'`, the same with `g"it"`, and `g'it' -C $SHIP ship && echo done`; `env GIT_'CONFIG'_COUNT=1
    git st`.
  - deny, decision 6: `git -C $'/x/it\'s R&D' push origin main`, the same with `pom`, `git $'-C'
    $SHIP ship`, `bash -c $'echo hi\ngit push origin main'`; `git -C '/x/R&D' push origin main #
    it's done`, the same with a newline after the `&`, and between two comment lines with an
    apostrophe each; `echo "$(git -C "/x/R&D" push origin main)"`; a here-document, its delimiter
    bare, that holds `it's` and `$(git -C '/x/R&D' push origin main)`; `git -C $SHIP ship` after a
    line `# it's a comment`, and as the second line of `bash -c $'echo hi\n…'`; `bash -c $'…'` with
    a `\t` and with a `\x20` right before `push`, its path quoted by `\'` and holding an `&`; the
    push after `cat <<p'ush'⏎push`; `git -C '/x/R&D'` with `-c alias.p='push origin main' p && ls`,
    with `subtree push --prefix a origin main # it's` and `subtree --exec=x push --prefix a && ls`,
    with `2>/dev/null push`, and with `config alias.p 'push origin main' && git -C '/x/R&D' p`;
    `command git -C '/x/R&D' push origin main # it's done`; `git submodule foreach git -C 'a&b' push
    # it's`; `git status && git rebase -x 'git -C "a&b" push' main`, the same with `--exec='git -C
    "a&b" push'`, also behind 65 times `--quiet`, `git status && ` with six times `git rebase -x`
    and then `git -C 'a&b' push`, and with `-ix'git -C "a&b" push'`, and with `git ls-remote
    --upload-pa "sh -c 'git -C a\&b push'" .`; `git -C '/x/R&D' push origin main⏎echo '` and the
    same as the string of a `bash -c` (the reason says the quotes do not pair), and as the argument
    that `bash -c 'eval "$1"' _` is given. *Control*, all allowed: `cat <<'EOF'⏎it's a note⏎'git &
    push'⏎EOF`; `git -C '/x/R&D' log -1 --grep 'push' HEAD # it's a filter`, the same with `--grep
    'git -C "a&b" push'`, also behind 65 other `--grep`, that in a `for` loop, and with `--grep 'git
    -C $SHIP status'`, a comment and `git ship` on the next line; 14,000 times `git rebase -x` in
    one command after `git -C . status &&`, whose `-C` makes the front start the helper, within 10
    s; below a comment that names `push`, `git -C . log -1 --grep $'pu\x73h' HEAD`; `git -C . log -1
    --grep git $'pu\x73h' --`; `git -C '/x/R&D' remote get-url push # it's local`, and the same with
    `config --default push --get a.b`; `git -C . status && printf '%s\n' git $'pu\x73h'`; `git -C .
    log -1 --grep "it's git & push" HEAD`; the alias defined as above and then `status # it's`.
  - allow: `rg '|' 'git push' docs`; *control*: `git commit -m 'a|b' -m 'git push'`, and `git '-C'
    $SHIP status && echo done`.
  - the suite's own rows that change (decision 3): `sh -c 'git -c "a;b" pom'` moves here from the
    retired spellings and wants a deny; `C3 a quoted operator` and `C3 an escaped pipe` keep their
    deny and want the plain-command reason.
  - a staged directory with the front, the push guard and `shell_words.py`: `git push origin feat`
    passes, though the gate's file is missing, and `git -C $'/x/it\'s R&D' push origin main` is
    denied (`could not run`), as it is with a gate there whose `scan` sleeps 6 s, then returns no
    words, and `PUSH_GUARD_BUDGET=2` (a git call that runs out of time says `timed out`); without
    `shell_words.py` the first is too.
- [x] **Step 2: Run** the suite. Expected: the rows above fail but for the control.
- [x] **Step 3: The helper.** Import as the gate does, and name this file in the header of
  `shell_words.py`; `tokenize` is `split_words(cmd.replace("\\\n", " "))`. Every comparison with an
  operator's text asks `is_operator(t, ...)`: the newline, `&&`, `;` and `|` in `parse_plain`, the
  `>&` of `2>&1`, the split on `FLAT_OPS`. `given_to` reads each simple command from its first `git`
  word on, wherever that stands (`command git …`, `env A=1 git …`), and yields each word with that
  git's `subcommand`, or with None before a git. After one whose subcommand is in `NEVER_PUSH` it is
  None as well when `takes_command` says git runs one of its arguments. Each git reads to the end of
  its command (`rest_of_command(tokens, k)`), so a sixth in one simple command is read no further:
  as after a subcommand git does not bring, every later word counts. The time then stays in
  proportion to the length. `command_string` gives the tokens of a word that holds a blank and
  splits into more than one, without the option the word may be attached to (`--exec=…`, `-x…`,
  `-O…`, `-u…`). `word_lists` yields the tokens, then those of each such word, to depth 4, but of
  none given to a subcommand in `NEVER_PUSH`. `names_push`: in each list, a `subcommand` in `names`
  is a hit, and so is a word in `names` given to one that is not in `NEVER_PUSH`. `NEVER_PUSH` is
  `INERT_GIT_SUBCOMMANDS` and git's other subcommands whose arguments are never a push;
  `for-each-repo` is left out. After `config` a word `alias.…` whose next word matches `PUSHY_ALIAS`
  is a hit, in a lookup too. `subcommand` skips the options `parse_plain` knows, with their values;
  it returns an option it does not know as the word, and `push` for an alias that a `-c` before it
  defines as a push. `could_push` asks it with `push` and `send-pack` beside `push_shape`, and with
  the aliases beside `alias_text_hit`, over `live_tokens` or, when that is None, all the tokens; it
  collects the selectors over `word_lists` and looks for `git` in cmd and for both `git` and
  `GIT_CONFIG` in cmd with quotes and backslashes dropped. `splits` is the test `inert_text` opens
  with: quotes that pair, no comment, nothing of `UNSPLITTABLE`. When it fails, or the quotes of a
  word in `word_lists` do not pair, the text search found no match and `git` is in the text,
  `could_push` adds `gate_tokens`, which loads the gate's file, runs `scan` with a `Sought` that
  never finds, keeps each token list it is shown and has `GIT_WORD_RE` as its crude pattern, drops
  the arguments of inert commands from each with `live_tokens` (whose test of the text moves to
  `splits`), and puts an operator before each one. `ValueError`, and a `hidden` from `scan`, mean
  quotes that do not pair, and are a deny that says so; any other exception ends the helper with
  exit 1. One `signal.setitimer` with no handler covers the whole run and ends it at `LIMIT`, 28 s,
  a second after `BUDGET`, which bounds the git calls (the budget may be a fraction, which
  `signal.alarm` refuses). Any other failure of the check, the probe's parse and an unreadable
  payload included, refuses the command. `judge` raises `Deny(PLAIN)` for a push with an argument
  made only of `PUNCT`.
- [x] **Step 4: The front.** `*git*` becomes `spells git`; the selector test becomes `spells` of the
  long names, a `-C` or `-c` after a blank, quote, backslash or line end, and `cd` before one, gaps
  allowed between the characters. The alias listing runs under `/usr/bin/timeout -s KILL 2`, and
  after any failure but git's exit 1 the helper starts. There a configuration lookup that ends with
  another status than 0 or 1 refuses, but for the listing of a directory a selector names.
- [x] **Step 5: Run** `./tests/run.sh git-forge-guard xreview-guard`. Expected: no `FAIL`, "commands
  that cannot push never run the helper" included. Mutate, one at a time: `names_push` returns False
  (the rows with a quoted `&` or `;` fail); `command_string` always empty, or blind to an attached
  value; the check in `judge` dropped (the C3 rows fail); the front's old selector test (the `'-C'`,
  `-'C'` and `'cd'` rows fail), and its literal `*git*` (the `g'it'` row fails); the text
  comparisons of `parse_plain` (the quoted `'|'` and `'>&'` rows fail) and of `live_tokens` (the `rg
  '|'` row fails); `gate_tokens` never called (the decision 6 rows fail), keeping only the command's
  own reading (the substitution and here-document rows fail), or called only when quotes do not pair
  (the two-comments row fails); `names_push` with any later word, or `word_lists` opening data (the
  `--grep` rows fail), with the subcommand alone (the `subtree` and redirect rows fail), or starting
  over at each `git` (the `--grep git` row fails); `subcommand` taking an option's value for the
  word, or blind to a `-c` alias, or counting one that is not used (the rows with them fail); no
  reading of `config`, any word after `config`, `takes_command` not asked, or asked for any
  subcommand, or of 64 words only (their rows fail); no limit on the gits of a command, or a sixth
  one's words taken for data (their rows fail); inert arguments kept in the gate's readings (the
  `printf` row fails); a gate that does not load read as no words (the missing-gate row fails); no
  timer (the short-budget row fails); `ValueError` read as no words, `hidden` ignored, or the words'
  quotes not asked (the unpaired rows fail).
- [x] **Step 6: Commit** "Push guard: a push behind a quoted separator or selector is seen".
- [x] **Step 7: What its review added,** each with its rows and mutants. After a subcommand in
  `NEVER_PUSH`, `given_to` gives the words to no git from a quoted separator or a `{} +` on (the
  `find` rows). `command_string` drops any option letters with `git` right after them (the `env -S`
  row). A quote after a `${` also calls `gate_tokens`, which also says when `scan` is unsure;
  `could_push` then refuses, with a reason of its own, only a text in which `push`, `send-pack` or a
  push alias stands (the `${…}` rows). The front's selector edges get rows for a double quote, a
  backslash, a tab and a line end. From the whole-branch review: the gate's readings are searched
  beside the command's own words when those hold an inert command too, a comment inside a command
  string calls the gate, and `http-push` counts, as in the text search.

### Task 3: Proof, records

**Depends on:** Tasks 1 and 2

**Files:** the spec (Status, measured counts if they moved), this plan (Status, checkboxes)

- [x] **Step 1: Replay** the recorded commands, sandboxed and from the scratchpad, through all three
  readers: the gate's verdict (clear, hidden, judged, not plain, unparseable), since Task 1 changes
  its `scan` and `crude`; rule 3's verdict; rule 4's `parse_plain` and `could_push` with the aliases
  stubbed. Twice: against the guards of `5c51e93`, `main` before increment 1, for the signed
  done-when, and against increment 1's. Expected: no gate verdict lost in either; rule 3's lost asks
  all reads (the live text of each holds no write); rule 4's lost denies none. A lost one that is
  not false goes back to its task (the spec's decision 3).
- [x] **Step 2: Render** `.claude/shell_words.py`, the gate's file and both forge guard files with
  `command chezmoi --source <checkout> cat`, lay them out in a scratch directory and feed that copy
  Task 1's first rows. Expected: the suite's verdicts.
- [x] **Step 3: `change-facts`** against the base. Expected: code lines within the increment's
  estimate (410, and 135 for decision 6; at most 615). It is 689: 74 over the 615, which is half
  again over the 410 alone, and under half again over both (817), so no split.
- [ ] **Step 4: Run** `./tests/run.sh --changed`. Expected: no `FAIL`, no `????`. Not met: no
  `FAIL`, but one `????`. `xreview-guard-cli` pins glab 1.139.0, and 1.140.0 was installed on
  2026-12-15. The pin is not in May touch, so the change that moves it closes this step, and the
  pull request says that done-when 6 is open on this point.
- [ ] **Step 5: Commit** the records, the spec's `Implemented` line included, then Codex's pre-merge
  review of the full range against the branch the PR will target, until it approves the head. A
  commit after the approval gets a new round.
- [ ] **Step 6: The PR.** Done when all of these hold for one head: the approval is for it, the
  suite ran on it, it is pushed, and the PR is open, assigned to Michael, with its merge state from
  `merge-state … --boundary`.
