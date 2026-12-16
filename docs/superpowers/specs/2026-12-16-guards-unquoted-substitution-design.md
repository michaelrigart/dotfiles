# Guards: an unquoted substitution does not end a command

**Status:** Implemented — the pull request from branch `fix/guards-unquoted-substitution`

**Sign-off:** Michael, 2026-12-16, in the line's pane: "go"

**Size:** about 85 lines of non-test code, added plus deleted, over two files, from a working draft
of 77 (built: 119). One increment. Safety boundary: the pre-merge gate and the forge
guard.

**Provisioning:** none — the guards deploy with `chezmoi apply`, on both machines.

**Related:** `2026-12-15-guards-quoted-separator-design.md` (the splitter this changes, and its What
stays); `2026-11-12-xreview-trust-design.md` §2 (threat model) and §7 (accepted limits)

## Summary

`git -C $(git rev-parse --show-toplevel) merge side` passes the pre-merge gate unseen, and `glab api
projects/$(cat id)/issues -f title=x` passes the forge guard's rule 3 without its prompt. Both
guards read the command with each substitution's body taken out, and take the `()` that is left for
a separator. You sign:

- an unquoted `$(…)`, `<(…)`, `>(…)` or `$((…))` stays part of its word, so what follows is read;
- such a word is marked: a merge or creation that holds one is refused, reviewed or not, as today,
  and one with unquoted backticks is refused too (new);
- one that stands where options go (`gh $(cat flags) pr merge 5`) counts as options;
- each command is also read as main reads it, cut at its substitutions, so no refusal or prompt is
  lost. (Signed as "lost but one", a reviewed merge with `> $(mktemp)`; decision 2 keeps that one.)

## Mandate

- **Goal.** The pre-merge gate and the forge guard's rule 3 see a write that follows an unquoted
  `$(…)`, `<(…)`, `>(…)` or `$((…))`, and no refusal or prompt of today's is lost to it but the
  false ones this spec names.
- **Done when.**
  1. The three reported commands, and the same with `<(…)`, `>(…)` and `$((…))`, are refused by the
     gate, and rule 3 asks about the `glab api` ones (Tests, A and C).
  2. A reviewed merge or creation with an unquoted substitution, backticks included, among its
     arguments is refused (Tests, B).
  3. A replay of the recorded commands through main's guards and these shows no deny and no ask
     lost, except false ones, and none new, each kind named in this spec.
  4. Each new row that pins a refusal or a prompt fails on main's guards and passes here; those of B
     that main refuses too fail on the rejected form A instead, and those of E on form D.
     `./tests/run.sh --changed` shows no `FAIL` and no `????` row.
  5. Codex's pre-merge review approves; a PR is open against `main`, assigned to Michael, with its
     merge state declared with `--boundary`.
- **May touch.** This repository only: `dot_claude/shell_words.py`, `dot_claude/xreview-guard.py`,
  `tests/`, `docs/superpowers/`. Not the settings, the ledger, the guards' fronts or the push rule's
  file.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A review finds another way an unquoted substitution hides a write from these readers: I fix it
     here, with a test, when it lies in the files above.
  2. A review asks for a spelling listed under What stays: I decline and name it in the PR.
  3. The replay shows a lost deny or ask that is not false: I change the design until it is back.
  4. The replay shows a new false refusal: I remove it if no true one goes with it, else I name it.

## What was measured (2026-12-16)

Command strings were fed to main's readers and to the draft's; nothing in them was run.

**Writes that pass unseen on main:**

| Command | Reader |
|---|---|
| `git -C $(git rev-parse --show-toplevel) merge side` | gate |
| `gh -R $(cat r) pr merge 5`, `az --org $(cat o) repos pr create` | gate |
| `glab api projects/$(cat id)/merge_requests -f source_branch=x -f target_branch=main` | gate, rule 3 |
| `gh api --input <(echo x) -X PUT repos/o/r/pulls/5/merge` | gate |
| `gh api repos/o/r/pulls/$((4+1))/merge -X PUT` | gate |
| `gh $(cat flags) pr merge 5`, `` git `cat flags` merge side `` | gate |
| `bash $(echo -x) -c 'git merge x'` | gate |
| `git -C '/x/R&D' -C $(cat d) push origin main` | rule 4 |

With double quotes around a `$(…)` or `$((…))` main sees every one of them, except where it stands
for options, which a quoted word cannot. A `<(…)` or `>(…)` has no quoted form.

**Reviewed changes.** On the gate suite's fixture, with an approved review on record, main refuses
`glab mr create -s feature -b main --yes --title $(cat t)` and `git merge -m $(cat msg) feature`,
and allows both with backticks. The shell splits the text: `x -b other` in `t` changes the
destination, a second word in `msg` is a second branch to merge.

**The draft.** Over the 23,401 recorded commands that hold a substitution (of 123,237 naming a forge
tool, this Mac, 75 days) no verdict of the gate, rule 3 or rule 4 changes. Over 1.3 million random
commands, a fifth of them `gh api` and `glab api` calls, rule 3 loses no prompt and the gate no
refusal; over 48,000 for rule 4, none. The gate takes 0.04 s on a
short command, as on main, and 1.5 s on one of 200 KB (main: 0.7).

## Design

### The splitter, `dot_claude/shell_words.py`

`split_words` gets text whose substitutions are empty (`$()`, `<()`, `>()` and a pair of backticks),
as the gate's `lex` leaves them. Outside quotes it now keeps such a group in the word it touches,
when the caller asks for that, and returns that word as an `Expansion`, a `str` subclass beside
`Operator`. In a quoted `"$(…)"` the word stays a plain `str`, so the two forms never read the same.
`f()` and `(…)` stay operators.

### The gate, `dot_claude/xreview-guard.py`

- **Both readings.** `scan` walks the command twice, nested shells and substitutions included: once
  with each unquoted substitution kept in its word, and once cut there, which is main's walk
  unchanged. The command is gated when either finds a gated verb. What stands after a substitution
  can turn a write into a read (`gh api …/pulls -f title=x $(cat flags) -X GET`, where the flags may
  end in `--jq` and take the `-X`), and text can touch one (`$(true)git merge x`); so every refusal
  of main's stays, its false ones included (What stays).
- **Where they differ, nothing is judged.** When the two walks' words are not the same, an
  `Expansion` counted as different from a plain word, a gated verb that either finds is refused,
  reviewed or not. The new walk can only add refusals: what it makes of a command lets none through.
  The refusal's text gains one clause: put a `$(…)` or backticks in double quotes.
- **Arithmetic.** For the new walk `lex` also takes the text of an unquoted `$((…))` out, leaving
  `$(())`; one that does not close as `))` is none, and keeps its text. Arithmetic runs nothing but
  the substitutions in it, which `lex` lists either way.
- **Where the new walk fails, main's result stands.** When only the new walk is unsure of a command
  (a quote in a double-quoted `${…}` after a substitution) or finds a quote that does not pair, the
  command is refused or asked about.
- **Here-documents.** The shell takes a substitution in a delimiter whole (`cat <<$(x)`); main reads
  the delimiter as `$`, and takes every line up to a `$` for text. The shells differ on where such a
  body ends: for `<<$(x  y)` bash 5.3 looks for the line `$(x y)`, bash 3.2 and zsh for the line as
  written. So the new walk is unsure of such a command, and it is refused, or asked about, when its
  text names what the reader looks for.
- **Options.** A word that begins with an unquoted substitution counts as an option: `$(…)` or
  backticks may expand to options or to nothing. `skip_options` and `only_options` read past it. It
  is still a word everywhere else, so it can be an option's value.
- **Redirections.** In the new walk `skip_word` keeps such a group in a redirection's target, so
  `> $(mktemp)` is dropped whole and what follows it is read.

Rule 3 runs the gate's walk and needs no change. Rule 4 searches every reading the walks make of a
command with a substitution, so it gets the new ones beside main's. Its own file needs no change: a
doubt of the new walk reaches it as a refusal, not as an error that drops main's readings.

### What passes now

Nothing that main stops (decision 2).

### New refusals that are not writes

None in the recorded commands. By design: a reviewed merge or creation whose unquoted backticks
would expand to one harmless word; a command whose options-to-be turn out to be a subcommand (`git
$(echo log) merge`); a GraphQL read after options from a substitution (`gh api $(cat flags) graphql
-f query='{ viewer { login } }'`), whose endpoint is then unknown; and what main already refuses
wrongly when no substitution stands before it, such as a command with over 32 quoted separators.

A call that main's gate refuses with a literal number or a quoted substitution, and passed with an
unquoted one, is refused too: `gh api repos/o/r/pulls/$(cat n)/comments -f body=x`, a comment. Rule
3 asks about the same call with glab, which it does today for a literal number.

And one kind for the gate, rule 3 and rule 4 alike: a command with a here-document whose delimiter
holds an unquoted substitution, when its text names what the reader looks for, be it a write or not:
`git` with `merge`, `gh` or `glab` with `pr`, `mr` or `api`, or `az` with `repos` and `pr`, for the
gate; `glab api` for rule 3; `git` for rule 4. No recorded command has such a delimiter, and under a
plain or a quoted one nothing changes. Rule 4 also refuses any other command that names git and that
only the new walk is unsure of, push or no push.

## Tests

In `tests/xreview-guard.test.sh` and `tests/git-forge-guard.test.sh`:

- **A, the gate sees it:** every gate row of the table; each form alone and glued to text (`-R$(x)`,
  `p/$(x)/merge_requests`, `$(a)$(b)`, `$(x)$(y)--no-pager`); behind `timeout` and in a nested shell; and
  `echo $(( $(git -C $(x) merge side) ))`, a merge in arithmetic that only the new walk can find;
  an `-X PUT` after a redirection to `$(mktemp)`; a merge after a `\$(d)` that only a nested shell
  expands; one after `${x:-$((1))}`; and one after a substitution that only bash 3.2, or only zsh,
  runs (`$(echo ${x//)/}`, `12>x`).
- **B, reviewed and still refused:** a creation (glab) and a merge (git) with each form among the
  arguments, or as a redirection's target. The same two with the substitution quoted are allowed.
- **C, rule 3:** a write after each form asks; `glab api projects/$(x)/issues` does not, with `-X
  GET -f state=opened` or without.
- **D, rule 4:** the table's row is denied.
- **E, both readings:** refused, as on main: `gh api repos/o/r/pulls -f title=x $(x) -X GET`, the
  same with `$((1))` in the title and no `$(x)`, a GraphQL mutation with a second `query` field
  after the substitution, `$(x)git merge side`, `$(x)bash -c "echo \$(git merge side)"`, and the
  first again inside `bash -c '…'`, where the outer words of both walks are the same. Rule 3
  still asks about the first with glab, and about `glab api projects/1/issues -f title=x > $(x) -X
  GET`. Also an approved merge after `cd <(x)/..`, one with an unreviewed merge in its target (`>
  $((…))` that is no arithmetic), and an unreviewed one before a quote that only the new walk leaves
  unpaired. And for rule 4, a push with its word in `$'\x70…'` beside text that only the new walk is
  unsure of. Form D passes each of them.
- **G, only the new walk sees it:** a merge after a here-document whose delimiter holds `$(x)`,
  `<(x)` or a pair of backticks, with an apostrophe in its body or a line continuation before the
  delimiter too, and after a `$((` that is no arithmetic.
- **F, no false refusal:** `git log $(x) merge`, `diff <(git show a) <(git show b) && echo merge`,
  `git stash $(x) && git status`, `f() { git status; }`.

Three rows for drafts (AA13 to AA15) pin that an unquoted backtick is refused with the draft's own
reason. It is now refused earlier, as no plain command, like `$(…)`. So that cell moves to AA13a and
AA15a, beside the one for `$(…)`, and both check that the reason says to quote it.

## What stays

- The accepted limits of the trust spec §7: a verb from a substitution or a variable (`git $(echo
  merge) x`), aliases, `eval`, scripts.
- A read whose `-X GET` stands after a field and a substitution (`glab api … -f state=$(x) -X GET`)
  is refused or asked about, as on main. With the `-X GET` first it passes.
- Options held in a variable: `git $FLAGS merge side` passes, as on main.
- A substitution that gives git an option and leaves its value outside (`git $(echo -C) /x merge
  y`).
- A here-document whose delimiter holds a blank inside `${…}` (`<<${x y}`), quotes inside a quoted
  substitution (`<<"$(echo "a b")"`) or a `$` before its quotes (`<<$'E'`), or stands after a line
  continuation and a blank: the reader looks for another line than the shell and takes what follows
  for the body, as on main. None of them is an unquoted substitution.
- A command whose quotes do not pair in main's walk either is decided by the search of its raw text
  alone, as on main. After `cat <<$(x)` with an apostrophe in its body, that search misses a merge
  whose verb stands a quoted newline after its tool (`git -C "/x<newline>y" merge side`).
- zsh's other parentheses in a word: `=(…)`, `${(Q)x}`, a glob's `*(/)`. No recorded command has one
  after a forge tool.

## Rejected

- **A. Keep the group in the word, unmarked** (the four lines reported with the item, arithmetic
  added). It closes every reported case, but `--title $(cat t)` then reads as `--title "$(cat t)"`,
  and both reviewed commands above pass.
- **B. Put the double quotes in before splitting.** The same loss, and the quotes would be wrong
  where the word is already part quoted.
- **C. Refuse any command with a forge tool and an unquoted substitution.** 234 recorded commands
  have one after the tool's name, none of them a gated write.
- **D. Read the whole command only.** Simpler, but it passes the commands under Tests E, which main
  refuses. Adding main's cut to the one place that lists a command's words keeps some of them; the
  nested shells and the bash 3.2 reading need it too, so the whole walk is made twice.
- **E. Judge what the new walk finds** when the two differ, refusing only an `Expansion` among the
  words (the signed design). Decision 2 says why not.

## Risks

- **One file breaks three readers.** As before: every candidate command is then refused, visibly,
  until `chezmoi apply` restores it.
- **The deployed guards keep the gap until the apply,** on both machines.

## Decisions made without you

1. **Arithmetic is taken out for the new reading only** (plan review, 2026-12-16). The signed text
   had `lex` take it out for both walks and hand it on to be read by itself. Then main's walk was
   not quite main's: `gh api "repos/o/r/$((12/pulls/2))" -f title=x` lost its refusal, and the text
   counted as a nested command, which refused a reviewed draft and a command eight levels deep that
   pass today. Options: an exception for each, or leave main's walk alone. Taken: the second, which
   is less code and keeps what the Mandate asks, that nothing refused today is lost. To reverse:
   make `lex` take it out in both walks, and list it among the substitutions.
2. **A command the two walks split differently is refused, never judged** (code review, 2026-12-16).
   In the signed design a reviewed merge was judged by the new walk alone, so that a redirection to a
   substitution would pass. Three commands that main refuses then passed beside an approved merge:
   one with a second merge after `<<$(x)`, one with it inside `> $((…))` that is no arithmetic, and
   one after `cd <(x)/..`. Options: an exception for each, or never judge such a command. Taken: the
   second, one rule in place of several, and the Mandate's goal in full. It costs the one thing that
   would have passed: a reviewed merge with `2> >(tee log)` or `> $(mktemp)` stays refused, as today,
   and passes with the target in double quotes or a plain file. To reverse: have `scan` return the
   new walk's words and `parse_plain` refuse an `Expansion`.
3. **A here-document whose delimiter holds a substitution makes the guards unsure** (code reviews,
   2026-12-16). `cat <<$(x)` hid a merge after the body, on main too. It is the Mandate's first
   expected decision. Options: take the delimiter whole and skip the body; read the body as
   commands; or refuse the command when it names a write. Taken: the third. The first hides a
   command wherever the shells end the body elsewhere than the guard does. The second was built
   first, and an apostrophe in the body could still hide what followed. The third costs a false
   refusal nobody has met (New refusals). To reverse: drop `EXPANDED_END` and its one use.
