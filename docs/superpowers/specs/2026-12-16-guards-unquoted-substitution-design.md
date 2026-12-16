# Guards: an unquoted substitution does not end a command

**Status:** In progress (branch `fix/guards-unquoted-substitution`)

**Sign-off:** Michael, 2026-12-16, in the line's pane: "go"

**Size:** about 85 lines of non-test code, added plus deleted, over two files, from a working draft
of 77. One increment. Safety boundary: the pre-merge gate and the forge guard.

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
  lost but one: a reviewed merge or creation may send its output to a substitution (`> $(mktemp)`).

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
refusal but the kind under What passes now; over 48,000 for rule 4, none. The gate takes 0.04 s on a
short command, as on main, and 1.5 s on one of 200 KB (main: 0.7).

## Design

### The splitter, `dot_claude/shell_words.py`

`split_words` gets text whose substitutions are empty (`$()`, `<()`, `>()` and a pair of backticks),
as the gate's `lex` leaves them. Outside quotes it now keeps such a group in the word it touches,
when the caller asks for that, and returns that word as an `Expansion`, a `str` subclass beside
`Operator`. In a quoted `"$(…)"` the word stays a plain `str`, so the two forms never read the same.
`f()` and `(…)` stay operators.

### The gate, `dot_claude/xreview-guard.py`

- **Arithmetic.** For the first of the two walks below, `lex` also takes the text of a `$((…))` out,
  leaving `$(())`. That text runs nothing but the substitutions in it, which `lex` lists either way.
- **The plain command.** `parse_plain` refuses a command that holds an `Expansion`, as it refuses an
  operator. So whatever the words after it say, a gated verb there is never judged, only refused.
  The refusal's text gains one clause: put a `$(…)` or backticks in double quotes.
- **Both readings.** `scan` walks the command twice, nested shells and substitutions included: once
  as above, and once with every unquoted substitution cutting the command, in a redirection's target
  too, and arithmetic read where it stands, which is main's walk unchanged. The command is gated
  when either finds a gated verb. What stands after a substitution can turn a write into a read (`gh
  api …/pulls -f title=x $(cat flags) -X GET`, where the flags may end in `--jq` and take the `-X`),
  and text can touch one (`$(true)git merge x`); so every refusal of main's stays, its false ones
  included (What stays).
- **Options.** A word that begins with an unquoted `$(…)` or backticks may expand to options or to
  nothing. `skip_options` and `only_options` read past it as past an option. It is still a word
  everywhere else, so it can be an option's value.
- **Redirections.** In the first walk `skip_word` keeps such a group in a redirection's target, so
  `2> >(tee log)` and `> $(mktemp)` are dropped whole.

Rule 3 runs the gate's walk and needs no change. Rule 4 searches every reading the walk makes of a
command with a substitution, so it gets the new ones beside main's, and needs none either.

### What passes now

A merge or creation whose redirection goes to a substitution (`git merge feature 2> >(tee log)`) is
judged like any other, so a reviewed one passes; main refuses it unjudged. A redirection never
changes what runs, the quoted form (`> "$(mktemp)"`) passes today, and the substitution's body is
read on its own. Nothing else passes that main stops: rule 3 still asks about `glab api … -f title=x
> $(mktemp) -X GET`, since main's walk is one of the two.

### New refusals that are not writes

None in the recorded commands. By design: a reviewed merge or creation whose unquoted backticks
would expand to one harmless word, and a command whose options-to-be turn out to be a subcommand
(`git $(echo log) merge`).

## Tests

In `tests/xreview-guard.test.sh` and `tests/git-forge-guard.test.sh`:

- **A, the gate sees it:** every gate row of the table; each form alone and glued to text (`-R$(x)`,
  `p/$(x)/merge_requests`, `$(a)$(b)`, `$(x)--no-pager`); behind `timeout` and in a nested shell; and
  `echo $(( $(git -C $(x) merge side) ))`, a merge in arithmetic that only the new walk can find.
- **B, reviewed and still refused:** a creation (glab) and a merge (git) with each form among the
  arguments. The same two with the substitution quoted, or as a redirection's target, are allowed.
- **C, rule 3:** a write after each form asks; `glab api projects/$(x)/issues` does not, with `-X
  GET -f state=opened` or without.
- **D, rule 4:** the table's row is denied.
- **E, both readings:** refused, as on main: `gh api repos/o/r/pulls -f title=x $(x) -X GET`, the
  same with `$((1))` in the title and no `$(x)`, a GraphQL mutation with a second `query` field
  after the substitution, `$(x)git merge side`, `$(x)bash -c "echo \$(git merge side)"`, and
  `timeout 5 gh api "repos/o/r/$((12/pulls/2))" -f title=x`, whose path main reads as a PR's. Rule 3
  still asks about the first with glab. Form D passes each of them. Rule 3 also still asks about
  `glab api projects/1/issues -f title=x > $(x) -X GET`.
- **F, no false refusal:** `git log $(x) merge`, `diff <(git show a) <(git show b) && echo merge`,
  `git stash $(x) && git status`, `f() { git status; }`.

Three rows for drafts (AA13 to AA15) pin that an unquoted backtick is refused with the draft's own
reason. It is now refused earlier, as no plain command, like `$(…)`. So that cell leaves them for
rows that pin the refusal alone, as AA13a and AA15a do for `$(…)`.

## What stays

- The accepted limits of the trust spec §7: a verb from a substitution or a variable (`git $(echo
  merge) x`), aliases, `eval`, scripts.
- A read whose `-X GET` stands after a field and a substitution (`glab api … -f state=$(x) -X GET`)
  is refused or asked about, as on main. With the `-X GET` first it passes.
- Options held in a variable: `git $FLAGS merge side` passes, as on main.
- A substitution that gives git an option and leaves its value outside (`git $(echo -C) /x merge
  y`).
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
