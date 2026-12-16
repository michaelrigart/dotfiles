# Guards: a quoted separator is a word, and an option's value is not an option

**Status:** Implemented — pull request #110 (increment 1) and the pull request from branch
`fix/forge-guard-quoted-separator` (increment 2)

**Sign-off:** Michael, 2026-12-15, asked whether he signs the spec as it stands, the query-string
item included: "go"

**Size:** signed at about 340 lines of non-test code, added plus deleted, over five files, in one
increment; with every part written it was about 680, in two increments (Increments, decision 4),
and as merged it is about 1020, decision 6 and what the reviews added included.
Safety boundary: the pre-merge gate and the forge guard.

**Provisioning:** none — the guards deploy with `chezmoi apply`, on both machines.

**Related:** `2026-12-15-xreview-guard-glab-jq-design.md`, What stays (the three items this spec
takes up); `2026-11-12-xreview-trust-design.md` §2 (threat model) and §7 (accepted limits);
`2026-11-14-gate-dquote-c-string-design.md` §5 and §9 (the gate's reading of shell text)

## Summary

The forge guard (rule 3 asks before a `glab api` write, rule 4 judges pushes) misses ordinary writes
such as `glab api -XDELETE …`. It and the pre-merge gate also drop a word's quotes and then take a
quoted separator (`'|'`) for the end of the command, so a write after it goes unseen. You sign:

- rule 3 reading commands as the gate does, so it sees `-XDELETE`, a write on a second line, in a
  loop or in `"$(…)"`; on the recorded commands its prompts drop from 238 to 195;
- one shared word splitter that keeps quoted separators apart from real ones, for all three readers;
- rule 4 seeing a push behind a quoted separator, as in `git -C '/x/R&D/repo' push …`;
- the gate and rule 3 no longer reading any option's value, a jq expression say, as options or a
  path;
- the gate finding a GraphQL merge in the endpoint's query string (new since your answers).

## Mandate

- **Goal.** Rule 3 sees a `glab api` write wherever the gate would see a gated one. But for What
  stays, no quoted word makes the gate or the forge guard miss a write the CLI sends, and neither
  refuses or questions a call because of what an option's value says. A GraphQL mutation the gate
  stops in a field, it also stops in the endpoint's query string.
- **Done when.**
  1. A quoted, escaped or `$'…'` separator at any place in a command changes nothing in what the
     gate, rule 3 or rule 4 sees, and rule 3 asks about every plain write listed under What was
     measured (Tests, A to C).
  2. The false refusals under What was measured are gone from the gate and from rule 3 (Tests, D).
  3. Over every `gh api` call of up to six words from the enumeration's word set, two options
     unknown to the gate included, no gated write that main's gate catches is missed. The suite
     holds the same check for up to four words (Tests, E).
  4. A gated mutation in an endpoint's query string is denied as it is in a field, and a query there
     passes (Tests, F).
  5. A replay of the recorded commands through main's guards and these shows no deny and no ask
     lost, except false ones, each kind named in this spec.
  6. Each new test fails on main's guards and passes here (E, which guards against a weaker net,
     fails instead on the rejected form C); `./tests/run.sh --changed` shows no `FAIL` and no `????`
     row.
  7. Codex's pre-merge review approves; a PR is open against `main`, assigned to Michael, with its
     merge state declared with `--boundary`.
- **May touch.** This repository only: `dot_claude/shell_words.py` (new),
  `dot_claude/xreview-guard.py`, `dot_claude/executable_xreview-guard.sh`,
  `dot_claude/git-push-guard.py`, `dot_claude/executable_git-forge-guard.sh`, `.chezmoiignore`,
  `tests/`, `docs/superpowers/`. Not the settings, the ledger, the git hooks, or the canary's pin.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A review finds another way a quoted word hides a write from these readers: I fix it here, with
     a test, when it lies in the files above.
  2. A review asks for a spelling the threat model leaves out (What stays): I decline and name it in
     the PR.
  3. The replay shows a lost deny or ask that is not false: I change the design until it is back. If
     a false refusal cannot go without losing one, that refusal stays and the PR says so.
  4. `fix/xreview-guard-cli-glab-pin` has not merged when this is ready for review: I stack on it,
     as the `wt-line` skill says. Once it has merged, I rebase.
  5. A review asks rule 3 to let GraphQL queries through without a prompt: I decline (What stays).

## What was measured (2026-12-15)

Command strings were fed to main's guards; nothing in them was run. The CLIs (gh 2.107.0, glab
1.139.0) ran only against a local stub, on a labels endpoint and with a GraphQL read. The replay
covers the 119,165 distinct Bash commands naming git, gh, glab or az in this Mac's transcripts of
the last 75 days.

**Plain writes rule 3 misses.** It reads a method only as a word of its own, so `glab api -XDELETE
…`, `-X=DELETE` and `-iXPUT` pass without the ask. It knows a command's start only at the front and
after a lone operator, and takes a newline for a blank, so `glab api -X DELETE …` goes unseen on a
second line, after `do`, `then` or `{`, in `"$(…)"` or backticks, and behind `timeout`. It looks for
the text `glab api`, so it skips `glab -R x api` and `glab 'api'`. For the same reasons it asks
about a read followed by a line with `rm -f x`. On the recorded commands:

| Rule 3 | Main | This design |
|---|---|---|
| Asks | 238 | 195 |
| Writes let through | 12, and 4 GraphQL queries | 0 |
| Reads asked about (text in a here-document, an apostrophe in a comment) | 59 | 0 |

**Writes behind a quoted separator.** `SEP` is a word of separators only: `'|'`, `"|"`, `';'`,
`'&&'`, `'()'`, `'>'`, a quoted newline, `\|`, `$'\n'`. All of these pass unseen on main:

| Command | Reader | What the CLI does |
|---|---|---|
| `gh api -t SEP -X PUT <merge endpoint>`, or `-p SEP` | gate | sends it, exit 0 (`-p` refuses a newline) |
| the same after `--jq` or `-q` | gate | sends it, then reports the filter |
| the same for glab after `--jq` | gate, rule 3 | sends it when `SEP` is a newline, else refuses |
| `git --namespace SEP merge x`, `bash --rcfile SEP -c 'git merge x'` | gate | not run |
| `git -C '/x/R&D/repo' push origin main && echo done` | rule 4 | not run |
| `git -c user.name='A;B' push --force origin x`, piped to `cat` | rule 4 | not run |

After `-H`, `--cache`, `-f` or `--input` the CLIs refuse such a value. 114 recorded commands hold
such a word (`tr '\n' ';'`); in none did it hide a gated verb.

**False refusals** by main's gate, all harmless calls:

| Call | Why |
|---|---|
| a read of an MR or PR with `--jq '-1 # filter'` | the expression is read as the options `-f`, `-F` or `-X`; rule 3 asks too |
| a write elsewhere whose `--jq`, `-t`, `-H` or `--input` value names `/pulls/` or `/merge_requests/`, or ends in `/graphql` | it is read as the endpoint |

**A mutation in the query string.** The gate looks for `mergePullRequest` and its like in the fields
only, so `gh api 'graphql?query=mutation…' -X POST` passes, and so does glab with an absolute URL.
Both CLIs send the query string as written. GitLab's `graphql_controller.rb` reads `query` from the
URL as well as the body and refuses mutations on GET and HEAD only, so it should run one. GitHub
documents only the JSON body; whether it runs one from the URL is unknown, and the gate assumes it
does.

## Design

### One splitter, `dot_claude/shell_words.py`

`split_words(text)` returns the words and operators `shlex` returns today, except that an operator
is an `Operator`, a `str` subclass, and a word never is. `is_operator(token)` tests that type; with
spellings given it also compares the text, so `is_operator(t, "&&")` is false for a quoted `'&&'`.
It raises `ValueError` on unbalanced quotes, as `shlex` does. With `escapes=True` it also drops the
backslash of `\$` and `` \` `` inside double quotes, which replaces the gate's `dquote_escapes`
rewrite. A prototype gave the same words as `shlex` on all 119,165 commands.

The gate and the push rule import it and delete their own copies. A guard that cannot load it exits
non-zero. The forge guard already denies every candidate then. The gate's front searched the text
for a tool and its verb instead, which misses spellings; it now refuses all it would hand over
(decision 5). The module gets its own `.chezmoiignore` entry.

### The gate

- Every place that compares a token with an operator's text (`cd … &&`, a trailing newline) asks
  `is_operator`. The command walk reads a quoted separator both ways (decision 1, at the end).
- **An option's value is read as a value.** `may_write` and `api_unplaced` are a net beside the
  parse: they scan every word, so a call the parse misreads is still caught. They now skip the word
  after an option the gate knows takes a value (`GH_API_VALUE`, `GLAB_API_VALUE`), alone or ending a
  bundle whose other letters are all known booleans (`-iq`, never `-Zq`). They do not skip it when
  the word before that option starts with `-` and is neither a known boolean, nor a `--name=value`,
  nor itself skipped: that word may be an option newer than the gate, and the known option its
  value. Decision 2 refines both conditions.
- The known booleans are a new short set beside the two value sets. A name missing from it can only
  cause a refusal, never a miss.
- `api_gated` searches a GraphQL endpoint's whole query string, percent-escapes and `+` decoded, for
  the mutations it searches the fields for, whatever the method or the parameter's name. The fields
  are read that way today, and naming one parameter would need a model of each server's parser (`;`,
  repeats).
- An endpoint's `#fragment` is dropped before its path and query string are read, since neither CLI
  sends it (checked against a local stub). `gh api 'repos/o/r/pulls#x' -f …`, `…/merges#x` and
  `graphql#x` hid a write, on main too; a fragment that names a mutation refused a query, and a
  `?` in one refused an approved, pinned merge. Found
  by the pre-merge review and fixed here as the mandate's first expected decision says.

**Why the net is not weaker.** Measured over every call of up to six words from 16 (the endpoints,
`-X`, `--method=`, `-f`, `--jq`, `-q`, `-iq`, values, a boolean, and two value-taking options the
gate does not know, one of them also in a bundle), against a model of how the CLIs read options. Of
155,294 gated writes the CLI would send, main's gate misses none, this form none, and the form
without the last condition 10,238 (`<merge endpoint> --new --jq --method=PUT`). The model was
checked on the stub with 700 sampled calls: each of the 257 that reached the endpoint carried the
method the model gives.

### Rule 3

The inline classifier goes. The forge guard runs the gate's file with `--glab-api` and the command
on stdin, and gets `write`, `read` or `unparseable`, with today's meaning and wording to the agent.
The helper walks the command with the gate's `scan`, which takes the test to apply as an argument: a
`glab … api` call writes when the net says so (decision 2), so fields with an explicit GET, which
glab sends as a query string, no longer ask. A write inside a substitution or a
nested shell asks, and so does text `scan` cannot split when `glab` and `api` share a line of it, or
that it is unsure of (a quote inside `"${…}"`) when both stand anywhere in it. Running out of the
gate's time limit, like any other failure of the check, is a deny.

The fast path widens from the text `glab api` to the test the gate's front applies: both words
anywhere in the payload, quotes, backslashes and line ends allowed between their letters (`g'lab'`),
or any `$'…'` string. About 2% of the recorded commands start the helper for it.

### Rule 4

- `parse_plain`, `flat_list` and `live_tokens` (`inert_text` on main) ask `is_operator`, so a quoted
  separator is an argument.
- `could_push` keeps its text search, which cuts the text at every separator, quoted or not, and
  adds one over the words: a word naming git whose subcommand is `push`, `send-pack` or a push
  alias. After `log`, `remote` and git's other subcommands that never push, no word counts; after
  any other word a later one counts too, as in `git subtree push`. It looks at what `live_tokens`
  leaves over, and into a word that is itself a command string, as in `bash -c "git -C 'a&b' push
  …"`.
- The front starts the helper when git and a repository selector (`-C`, `--git-dir`, `cd` and the
  like) may hide a push alias, but it wants them bare, so `git '-C' /x <alias>` passes. It now
  matches git and every selector as the gate's front matches its words, quotes, backslashes and line
  ends allowed beside and between the characters: 217 more recorded commands start the helper and
  pass, and one is denied (below).
- A check that fails or outruns its 30 s refuses the command. The front's listing of the aliases
  has 2 s of them; when it fails, the helper looks again, and refuses when git cannot read its
  configuration there either.

Decisions 3 and 6 add to this. In the replay 12 recorded commands become denies, and no deny is
lost: 4 written in this repository to test or to quote these guards, and 8 whose quotes do not pair,
which neither bash nor zsh parses. Rules 1 and 2 match on text, where a quoted separator can only
add a match, so they stay.

## Tests

In `tests/xreview-guard.test.sh` and `tests/git-forge-guard.test.sh`:

- **A, the gate:** each `SEP` before the method on an unpinned merge is denied for the missing pin;
  the same for `git`, for another option than `--jq`, and inside `bash -c`. An approved, pinned
  merge with a quoted separator is allowed. A gated call that `\;` ends is refused, whatever the
  next command's words say (decision 1).
- **B, rule 3:** each plain write listed above asks, and so does each `SEP` before a field and a
  `g'lab' api` write, and a write that `\;` ends before a read. A read followed by a line with `rm
  -f`, fields with an explicit GET, a here-document that shows a write, and an apostrophe in a
  comment do not.
- **C, rule 4:** the two table rows, a nested `bash -c`, a push alias, and an alias of another
  repository behind `'-C'`, `-'C'` or `'cd'` are denied; `rg '|' 'git push' docs` passes. Denied too
  are a push after a `$'…'` string with an escaped quote, one on the second line of a `$'…'` command
  string, and one after a quoted `&` beside comments with an apostrophe, behind a wrapper
  (`command`), inside a quoted substitution or inside one in an expanding here-document (decision
  6). `push` as the value of an option, a path or a remote is no push, in letters or in escapes:
  `git -C '/x/R&D' log -1 --grep 'push' HEAD # it's a filter` passes.
- **D, false refusals:** every row of the table is allowed, and passes rule 3 when it is a read; the
  same expression does not free a real write to the merge endpoint.
- **E, the net:** the enumeration for calls of up to four words, unknown options and bundles
  included, with the model of the CLIs' reading.
- **F, the query string:** a gated mutation there is denied for gh and glab, plain and
  percent-encoded; a query and an ungated mutation pass the gate. A write whose endpoint ends in a
  fragment is denied, and a fragment that only names a mutation or a path refuses nothing.
- **G, deployment:** `shell_words.py` is managed, and each guard denies its candidates without it,
  one with a quoted newline between tool and verb and one spelled in `$'…'` included.

The `glab api --jq` rows need `--jq` in `GLAB_API_VALUE`, which the other line adds.

## What stays

- The accepted limits of the trust spec §7 and the 2026-11-14 spec §5: aliases, variables, `eval`,
  scripts, `env -S`'s own escapes.
- Rule 3 asks about GraphQL queries as it does today (34 of the 193 recorded calls it reads as
  writes), but for one with an explicit GET, on which GitLab runs no mutation. Telling a query from
  a mutation would loosen a danger gate on its reading of the query text: a change of its own.
- A push word or alias that is itself broken by quotes (`pu''sh`) or spelled in `$'…'` is not
  hunted, and does not start rule 4's helper: "a push spelled so that none of them shows is not this
  guard's to find" (its front's header). Covering the first would deny 15 recorded commands that
  only named the guard's own file.
- Rule 4 denies on doubt, as its header says. Outside the plain grammar it still refuses a harmless
  command in which, as far as it reads, git could be given `push` or a push alias as its subcommand:
  after a subcommand git does not bring (`git subtree add --prefix push …`), in any argument of a
  git that is told to run a command (`git ls-remote --upload-pack=x . 'git push'`), where git's name
  is an argument of a program it does not know, or of any in a loop or a group, where the output of
  `printf` or `echo` goes to one, which may be a shell, or where a push word follows an alias's key
  in `git config`, as the pattern of a lookup too (`config --get alias.p push`). It also refuses one
  that gives a `bash -c` string an argument which names git and whose quotes do not pair (`bash -c
  'git log --grep "$1"' _ "it's git"`): the string may run its argument (`eval "$1"`). Main refuses
  on the text alike (`git -C . log -- push && ls`, `printf '%s' git push | sed -n 1p`). Of the
  recorded commands only those under Rule 4 are newly refused.
- Rule 4 looks a push alias up in the current directory and in each one a `-C`, `--git-dir` or
  `GIT_DIR` names on its own, as on main. One that only two of them name together, or a `cd` and a
  `-C`, is missed outside the plain grammar, with a quoted separator or without (`git -C /x -C sub
  ship && ls`). There, a directory in which git cannot read its configuration counts as one
  without aliases of its own, since the command may make it itself or name it in a variable.
- Where a quote in a command string pairs with the wrong one, as after a comment with an apostrophe,
  rule 4 reads the string right only when it goes to a program the gate knows as a shell. The same
  string given to `ssh` or `tmux` hides a push behind a quoted separator, as on main (`ssh h "ls #
  it's ⏎ git -C 'a&b' push"`). So does a command held in a variable (`X="git -C 'a&b' push"; $X`).
- For text they cannot split (27 recorded commands), the gate and rule 3 read line by line, as the
  gate does today: across lines the gate would falsely refuse 2 of them.
- The gate, and rule 3 with it, takes any word that names a tool for a possible command, an option's
  value too, since it never tries to tell which word runs: `gh api -t 'git' merge` is refused, and
  `glab api -X GET --hostname glab api -f a=b` asks. One recorded command has such a value, and it
  passes.
- An unquoted mention of a write (`echo glab api -X POST x`) now asks, as the gate denies one. No
  recorded command holds one.

## Rejected

- **A. Fix each of the three tokenizers.** Three copies of one rule, and rule 3 would still miss the
  second line.
- **B. Deny a command that holds a quoted separator and names a forge tool.** 114 recorded commands
  hold such a word, all harmless.
- **C. Skip every known option's value, without a condition.** It misses writes after an option
  newer than the gate.
- **D. Let zsh split the command** (the 2026-11-14 spec §9). It costs a process per command and
  needs a second reader for bash.

## Risks

- **One file breaks three readers.** Then every candidate command is refused, visibly, until
  `chezmoi apply` restores it; nothing passes unseen.
- **The deployed guards keep the holes until the apply,** on both machines.

## Increments

1. **The pre-merge gate,** about 270 lines, 327 as built: the splitter, and the gate reading quoted
   separators, options' values and the query string (Tests A, D to F for the gate, G for
   `shell_words.py`). `main` works with it alone: the forge guard loads none of it and stays as it
   is.
2. **The forge guard,** about 410 lines and 135 for decision 6, 689 as built: rule 3 through the
   gate's file, rule 4 on the splitter (Tests B, C, D for rule 3, the rest of G). It builds on
   increment 1 and sets this spec `Implemented`.

Until the second merges, rules 3 and 4 keep the misses under What was measured, as `main` has them.

## Decisions made without you

1. **A quoted separator is read both as an argument and as the end of a command** (2026-12-15, the
   review of the first task).
   - *What came up.* Some programs end a command at such a word: `find … -exec A \; -exec B \;`,
     tmux's `\;`, `watch A '|' B`. Main's gate cuts there, so it catches a gated `A`. With the word
     read only as an argument, the words of `B` join those of `A`, and in `gh api` the last method
     and the last `query` win. So `find . -exec gh api graphql -f query='mutation { mergePullRequest
     … }' \; -exec gh api graphql -f query='{ viewer { login } }' \;`, denied by main, would pass.
     The recorded commands hold no such call, so the replay did not show it.
   - *Options.* Read it as an argument only, and lose those denies. Know the programs that end a
     command at such a word (a list, wrong with the next program). Try both readings.
   - *Taken.* Both. For each word that names a tool, the gate and rule 3 judge its words up to the
     real end of the command, and also up to each word of separators on the way; the command is
     gated when any of them is. Main judges the words up to the first such word, so no deny of
     main's can be lost. Rule 4 already works this way: its text search cuts at every separator, its
     word search at real ones only.
   - *The bound.* Each reading parses the words again, so the work grows with the square of their
     number. Past 32 such words after one tool word both guards refuse the command, at once. A
     reader that stops at a limit of its own has not read the command, so rule 3 treats this limit
     and the gate's nesting limit as it treats the time limit: a deny, never an ask. In the recorded
     commands no tool word has even one such word after it.
   - *Cost.* Four false refusals, none of them in a recorded command. A read whose fields come
     before a value of separators only and its method after it (`gh api …/pulls -f state=open -t '|'
     -X GET`) stays refused, as on main. New are `find … -exec git merge --abort \;`, since
     `--abort` is no longer the only argument; two calls in one `find` that are harmless apart and
     not when joined, such as a read of `…/pulls` and then a GraphQL query; and a quoted mention of
     a merge after a nested shell in one `find` (`-exec sh -c '…' _ {} \; -exec grep 'git merge' {}
     \;`), read as one more string for that shell. Ending the shell's strings at the `\;` would hide
     the merge in `bash -c 'eval "$2"' _ ';' 'git merge x'`.
   - *Tests.* Under A and B, a write that only the reading up to the quoted separator finds, for
     each reader. Under D, and for each guard, a read with 32 such words passes, one with 33 is
     refused, and one with 10,000 is refused within seconds. Rule 3 refuses a command nested past
     the gate's limit.
   - *To reverse it.* Make `candidates` in `xreview-guard.py` stop at real operators only, and drop
     the test rows for `\;`.

2. **The net knows every form of a known option, and trusts no GET that may be a value**
   (2026-12-15, the review of the second task).
   - *What came up.* With an option newer than the gate that takes a value, a write main stops would
     pass: `gh api …/pulls -f --method=PUT --new --method=GET`. Main stopped it by accident, on the
     `PUT` in the field's value. The enumeration did not show it, since its words held no GET
     spelled as one word. Three false refusals were left as well, after an option with its value
     attached: `gh api …/issues -XPOST --jq '"/pulls/"'`, `gh api …/pulls/9 -HAccept:x --jq '-1 #
     filter'`, and `gh api …/pulls/9 -i=false`, whose `f` read as a field. And a mutation in the
     query string passed behind such a new option, since the net took `graphql?query=…` for a field.
   - *Options.* Accept the first as out of reach today, and list the others under What stays. Or
     read options in the net letter by letter, as the CLIs do.
   - *Taken.* The second, which is also the simpler rule. An option is one that takes the next word,
     one that does not (a known boolean, or any option with its value attached: `--name=value`,
     `-XPOST`, `-i=false`), or unknown. After an unknown one the next word is in doubt: if it is an
     option it skips nothing, a GET or HEAD it gives does not make the call a read, and if it would
     take the next word, that one is in doubt too. So is the rest of a bundle after an unknown
     letter (`-zXGET`). A word is a field only when its `=` stands before any `?` or `#`.
   - *Measured.* With `-XGET` and `-fa=b` added to the 16 words, up to six words: of 421,773 gated
     writes main misses 6,328, the form this replaces 5,724 (332 of which main stops), this form
     none. Over the recorded commands no verdict changes. Of 1.2 million random calls the two CLIs
     accept, the net took no write for a read, so `api_placeholder` and rule 3 ask the net alone.
   - *Cost.* A read with fields, an unknown option and then its GET is refused: `gh api …/pulls -f
     state=open --new -XGET`. Not covered: a mutation in the query string behind an unknown option
     that holds the endpoint's place, with no write option (it reaches the server as a GET; main
     stops a few of these by accident), a REST write behind an unknown option whose value is
     `graphql` (main misses it too, and stops it by accident when that value ends in a fragment),
     and an option's value that the shell or a wrapper splits
     again (braces, `watch gh api --jq '. <endpoint>' -X PUT`).
   - *To reverse it.* Restore `net_words` from the commit before, and its rows under AC and O13.
3. **Rule 4: a separator as an argument of a push is refused, and a command string is read for
   selectors too** (2026-12-15, the draft of the fourth task against the suite).
   - *What came up.* Main denies `git push origin --delete done '|' tail` for its form. With the
     `'|'` read as a refspec it became a delete of three branches, which rule 4 only asks about. And
     `bash -c 'git -C /x ship'`, with `ship` a push alias of `/x`, passes on main: the helper reads
     `-C` and `GIT_DIR` at the top level only.
   - *Options.* Let the first become an ask, which the replay allows (no recorded command is one).
     Or keep the deny. Leave the second to the accepted limit on aliases, or fix it as the mandate's
     first expected decision says.
   - *Taken.* A push with an argument made only of separators is refused as no plain push, whatever
     the argument's place. The selectors are collected from the words of a command string as well,
     and git's own name and `GIT_CONFIG` are looked for with quotes dropped (`g'it' -C /x ship`).
   - *One row of the suite turns round.* `sh -c 'git -c "a;b" pom'` was pinned as allowed, among the
     spellings rule 4 no longer hunts. A push alias behind a quoted separator in a nested shell is
     what this spec's Tests C deny, so the row moves there and wants a deny. Two other rows keep
     their deny and get the plain-push reason in place of the merged-delete one.
   - *Measured.* Main against this form over 1,408 combinations of push commands, separators and
     trailers: no deny becomes an ask. The 39 that become a pass run no push (`git status ';' git
     push origin main`). Over the recorded commands the 3 denies named above were the only change.
   - *To reverse it.* Drop the check in `judge`, and read `tokens` instead of `word_lists(tokens)`
     in `could_push`.
4. **Two increments instead of one** (2026-12-15, the third task measured before its commit).
   - *What came up.* The signed estimate was 340 lines in one increment. With every part written the
     change is 680, over the half again at which a line splits. About 290 of the 680 are deletions,
     110 of them rule 3's inline classifier, and decisions 1 to 3 added code.
   - *Options.* Cut between the gate and the forge guard, or after rule 3 (510 and 170), or keep one
     pull request over its size.
   - *Taken.* The first. Each pull request then holds one guard, the parts are 270 and 410 lines,
     and the first is written. The goal, the done-when and the files stay as signed: each increment
     meets the done-when for its own guard, and both together meet all of it.
   - *Cost.* Two merges and two applies, and rule 3's and rule 4's misses stay until the second.
   - *To reverse it.* Merge the second pull request into the first one's branch before merging that.
5. **With the gate unrunnable, its front refuses every command it would hand over** (2026-12-15, the
   pre-merge review).
   - *What came up.* When `xreview-guard.py` cannot run, and a missing `shell_words.py` is now one
     more way to that, the front searched the text for a tool and its verb as whole words. `env
     -S'git merge x'` reads `-Sgit merge x` without its quotes and passed. So it does on main, with
     the gate missing.
   - *Options.* Widen the search for this spelling too (six commits changed it before); or
     refuse every command that reached the helper, as the forge guard does.
   - *Taken.* The second, judged on the command alone. A command is refused when it can spell a tool
     and a verb, or holds a `$'…'` string, which can spell any word and which the front cannot
     decode. Only the gate can tell a call from a mention. A command that does neither goes on, also
     one the working gate would refuse at a limit of its own (ten nested `$(…)` around an `echo`)
     because its description started the gate: with another description that command never reaches
     it. The call's description no longer counts: one that named the bypass opened the gate when
     `jq` failed, and in the gate itself when no command could be read from the payload. With `jq`
     failing too, or a command that is no string, the front cannot tell the description from the
     command, so it refuses on either.
   - *Not taken.* The gate searches text it cannot split in the same way, so `env -S'git merge x'`
     beside quotes it cannot read passes, as on main and as What stays accepts. Three drafts of a
     wider search each refused a harmless mention or missed another spelling.
   - *Cost.* While the gate cannot run, 27% of the recorded commands are refused instead of 10%:
     `git log --merges`, a commit message that says "new", and, as signed, any command with a `$'…'`
     string (1.3% hold one and name no tool and verb). `chezmoi apply` still runs, and in a terminal
     no hook judges it. With a working gate no verdict changes, but for a payload from which no
     command can be read (not JSON, or JSON of another shape): a bypass in it opens nothing.
   - *To reverse it.* Revert its commit, which brings the search back.
6. **Where rule 4's own words cannot be trusted, it also searches the gate's** (2026-12-15, the
   drafts of increment 2 tried on more spellings, before any of its code).
   - *What came up.* Pushes still passed the draft of rule 4, as they pass main, when a quote pairs
     with the wrong one. Its words are `shlex`'s, which does not know `$'…'` (`git -C $'/x/it\'s
     R&D' push origin main`, and the `\n` of `bash -c $'echo hi\ngit push origin main'`), a comment
     or a here-document with an apostrophe (`git -C '/x/R&D' push origin main # it's done`), or
     quotes inside a quoted substitution (`echo "$(git -C "/x/R&D" push origin main)"`). The `&`
     then stands outside quotes, or there are no words at all.
   - *Options.* Name them under What stays, though the first done-when covers them. Patch rule 4's
     splitter and search, or take the gate's lexer alone, or match `push` as any word after git
     (earlier forms of this decision, each with a gap its review found). Walk every push with the
     gate's `scan`. Take `git` only where a command starts, which would miss `timeout 5 git …` and
     `sudo -u x git …`; main's text search sees those. Or only the commands rule 4 already calls
     unsplittable.
   - *Taken.* The last: a command with a here-document, a substitution, a `$'…'`, a comment or a
     quote after a `${`, or whose quotes, or those of a string in it, do not pair. Rule 4 searches
     most such commands' raw text today, since it does not trust its own words. When that finds no
     push, it now also walks the command with the gate's `scan`, as rule 3 does, keeps the words of
     each reading `scan` makes (the command, its substitutions, nested shells, expanding
     here-documents), drops the arguments of inert commands from them as it does from its own
     (`printf`), and searches them beside its own. What it looks for there is git's subcommand,
     found past git's own options, as the plain grammar does: after `log`, `remote` or another whose
     arguments are never a push no word counts, `git` itself or a whole command included, unless git
     runs that argument, apart or attached to its option (`rebase -x`, `--exec=…`, `bisect run`,
     `submodule foreach`, `--upload-pack`), and only up to a quoted separator or a `{} +`, which may
     end its command (`find … -exec git status \; -exec git … push`). A push alias that `-c` or `git
     config` defines counts. After a word that is no subcommand git brings (`subtree`, `lfs`, a
     variable) each later one counts, as the text search has it. This only adds a search, so no deny
     is lost. When the gate's file cannot be loaded, or the walk fails or takes longer than rule 4's
     30 s, the command is refused. So is one whose quotes do not pair, or that runs a string naming
     git whose quotes do not: `bash -c` runs the lines before such a quote. One that `scan` is
     unsure of (a quote inside `"${…}"`) is refused only when `push`, `send-pack` or a push alias
     also stands in its text, inside a word (`pushed`) too.
   - *Measured.* Over the recorded commands 9 more become denies, 8 of them those whose quotes do
     not pair. About 20,800 of them are walked, which takes some 20 ms each, and at most 3 s for 200
     KB.
   - *Cost.* About 135 lines, and rule 4 needs the gate's file for such a command, as rule 3 does
     for each of its own. One nested past the gate's eight levels is refused, as the gate does. A
     push alias of another repository beside an apostrophe in a comment is now denied as well (`#
     it's ⏎ git -C <repository> <alias>`), which main misses. Once the helper runs, a subcommand
     counts by its value, so `pu''sh` there is a push too, though it is still not hunted. A
     here-document fed to a shell stays a script, as under What stays, when its body has an odd
     quote.
   - *To reverse it.* Drop `gate_tokens` and its call in `could_push`; `subcommand` can stay.
