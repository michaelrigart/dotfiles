# Guards: an Unquoted Substitution Does Not End a Command, Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: the `plan-run` skill (it overrides
> superpowers:subagent-driven-development). Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Completed (open in Finish: the last suite run, the pre-merge review and the pull request)

**Goal:** The pre-merge gate and the forge guard's rule 3 see a write that follows an unquoted
`$(…)`, `<(…)`, `>(…)` or `$((…))`, and nothing refused today is lost but the false refusals the
spec names.

**Architecture:** The shared splitter keeps an emptied substitution in its word and marks the word.
The gate's `scan` walks each command twice, once with such words and once cut at them as main does,
and refuses a merge or creation that holds one. Rules 3 and 4 get both readings through `scan`.

**Tech Stack:** Python 3.9 (`/usr/bin/python3`), bash suites, `./tests/run.sh`. No dependencies.

**Spec:** `docs/superpowers/specs/2026-12-16-guards-unquoted-substitution-design.md`

## Global Constraints

- Touch only the spec's `May touch`: `dot_claude/shell_words.py`, `dot_claude/xreview-guard.py`,
  `tests/`, `docs/superpowers/`. Not the settings, the ledger, the guards' fronts or the push
  rule's file.
- Never run a gated verb, never use `XREVIEW_GUARD=off` or `FORGE_GUARD=off`. The suites and the
  replay feed the guards command strings and run none of them.
- Execute suites (`./tests/x.test.sh`), never `bash tests/x.test.sh`.
- Public repository: nothing private, no agent attribution. The recorded commands stay in the
  scratchpad, mode 600, and are deleted at the end; no text of theirs reaches a commit or the PR.
- The tasks are tightly coupled, so the line's own session does them, in order.

## Review Focus

- A command with thousands of substitutions: now one long word list where main had many short ones.
  Decided within seconds. Pinned by AD5, whose last word, `merge`, makes the front start the gate.
- Everyday commands with `merge` as an argument after a substitution (`git log $(x) merge`, `diff
  <(…) <(…) && echo merge`): allowed. Pinned by AD4.
- A redirection to a substitution on a reviewed change (`2> >(tee log)`): refused as today, and rule
  3 still asks when only the reading cut there finds a write. Pinned by AD2 and Task 2's last write
  row.
- An approved merge beside one that only one of the two readings finds. Pinned by AD2c.
- A substitution glued to a command's name or to an option (`$(x)git merge`, `$(x)--no-pager`):
  still a command, still an option. Pinned by AD3 and AD1.
- A single-quoted `'$()'` and an escaped `\$()` read as before: AB5 and AB6 hold the splitter to
  shlex's words, and the existing rows pass unchanged but for the three draft cells of Task 1.
- A here-document whose delimiter holds a substitution: refused when the command names a write, so
  nothing after its body is missed. Pinned by AD2d.

---

### Task 1: The splitter marks the word, the gate reads both ways

**Depends on:** none

**Files:** `dot_claude/shell_words.py`, `dot_claude/xreview-guard.py`,
`tests/xreview-guard.test.sh` (a section AD before S; rows AA13 to AA15a)

**Interfaces:** Produces, in `shell_words.py`:

- `EMPTIED`, a compiled pattern matching one substitution whose body has been taken out: `$(())`,
  `$()`, `<()`, `>()` or a pair of backticks.
- `class Expansion(str)`: a word holding an unquoted `EMPTIED` group, and `class Leading(Expansion)`:
  one with no text before its first such group.
- `split_words(text, escapes=False, whole=False)`: with `whole`, an unquoted group joins the word it
  touches and that word is returned as an `Expansion`; the default is main's behaviour, unchanged.
  A run of separators ends where a group starts: `;<()` is the Operator `;`, then an `Expansion`.

In `xreview-guard.py`:

- `scan(cmd, sought) -> (tokens, hidden)`, as its callers use it (rules 3 and 4 pass no `depth`),
  and `walk(cmd, sought, whole, depth=0)`, main's `scan` under a new name.
- `lex`, `skip_word`, `strip_redirections` and `tokenize` gain `whole=False`, their last parameter;
  the default is main's behaviour, unchanged.

- [x] **Step 1: The tests first.** Before `echo "S. the guard never lazy-fetches"` add:

```bash
echo "AD. an unquoted substitution does not end a command (spec 2026-12-16-guards-unquoted-substitution-design)"
# denied: reads commands, one a line, and prints how many the gate denies, then each one it does not.
denied() {
  local c n=0 missed=''
  while IFS= read -r c; do
    if [ "$(decision "$W" "$c")" = deny ]; then n=$((n + 1)); else missed="$missed [$c]"; fi
  done
  printf '%s%s' "$n" "$missed"
}
is "AD1 a gated verb after each form, in a value, a path or a field, where options stand, glued to text, and nested" "$(denied <<'EOF'
git -C $(git rev-parse --show-toplevel) merge side
git -C <(x) merge side
git -C >(x) merge side
git -C $((1)) merge side
git -C $(a)$(b) merge side
gh -R $(cat r) pr merge 5
glab -R$(x) mr create
az --org $(cat o) repos pr create
glab api projects/$(cat id)/merge_requests -f source_branch=x -f target_branch=main
gh api --input <(echo x) -X PUT repos/o/r/pulls/5/merge
gh api repos/o/r/pulls/$((4+1))/merge -X PUT
gh $(cat flags) pr merge 5
git `cat flags` merge side
git $(x)$(y)--no-pager merge side
bash $(echo -x) -c 'git merge x'
timeout 5 git -C $(x) merge side
bash -c 'git -C $(x) merge side'
echo $(( $(git -C $(x) merge side) ))
gh api repos/o/r/pulls/5/merge > $(mktemp) -X PUT
bash $(x) -c "git -C \$(d) merge side"
git -C ${x:-$((1))} merge side
EOF
)" 21
SEEN=''
for c in 'git -C $((1)) $(echo ${x//)/} merge side' 'git -C $(d) --work-tree 12>x merge side'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD1b so is one that only bash 3.2, or only zsh, runs after a substitution" "$SEEN" " deny deny"
GLF='glab mr create --source-branch feature --target-branch main'
is "AD2 an approved creation and merge with an unquoted substitution among the arguments, which the shell may split, or as a redirection's target: denied" \
   "$(for s in '$(cat t)' '`cat t`' 'x$((1+1))' '<(x)' '>(x)' 'x 2> >(tee log)' 'x > $(mktemp)'; do printf '%s\n' "$GLF --title $s" "git merge -m $s feature"; done | denied)" 14
SEEN=''
for s in '"$(cat t)"' '"`cat t`"' '"x$((1+1))"' 'x > "$(mktemp)"'; do
  SEEN="$SEEN $(decision "$W" "$GLF --title $s") $(decision "$W" "git merge -m $s feature")"
done
is "AD2b the same in double quotes are allowed" "$SEEN" " allow allow allow allow allow allow allow allow"
# A directory the gate cannot know, and a merge that only the reading cut at a substitution finds.
SEEN=''
for c in 'cd <(x)/.. && git merge feature' $'git merge feature <<$(x)\n$(x)\ngit merge side\n$' \
         $'git -C "/x\ny" merge side <<$(x)\nit\'s\n$(x)\n$' \
         $'git merge feature > $((echo # (\n) ; git merge side; (true)))' \
         $'git -C "/x\ny" merge side\necho $(echo $(( time )) case x) it\'s'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD2c a command the two readings split differently is denied, an approved merge in it or not" "$SEEN" " deny deny deny deny deny"
SEEN=''
for c in $'cat <<$(x)\n$(x)\ngit merge side\n$' $'cat <<`x y`\n`x y`\ngit merge side\n`x' \
         $'cat <<a<(x)\na<(x)\ngit merge side\na' \
         $'cat <<$(x)\nit\'s\n$(x)\ngit merge side # don\'t' \
         $'cat << \\\n $(x)\nit\'s\n$(x)\ngit merge side # don\'t' \
         $'echo $(( $(case x in x) echo 1;; esac)) ; git -C "/x\ny" -C $(d) merge "side")' \
         $'echo $(( $(echo a # )\n)) ; (git -C $(d) merge side))'; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD2d a merge is seen after a here-document whose delimiter holds a substitution, and after a \$(( that is no arithmetic" \
   "$SEEN" " deny deny deny deny deny deny deny"
# What follows a substitution may be read otherwise than the command cut there: a later GET, a query
# with no mutation, a command name the substitution touches.
is "AD3 a write read up to the substitution is refused whatever follows it" "$(denied <<EOF
gh api repos/o/r/pulls -f title=x \$(x) -X GET
gh api repos/o/r/pulls -f title=\$((1)) -X GET
gh api graphql $GATEDQ \$(x) -f query='{ viewer { login } }'
\$(x)git merge side
\$(x)bash -c "echo \\\$(git merge side)"
bash -c 'gh api repos/o/r/pulls -f title=x \$(x) -X GET'
EOF
)" 6
SEEN=''
for c in 'git log $(x) merge' 'diff <(git show a) <(git show b) && echo merge' 'git stash $(x) && git status' 'f() { git status; }' "git '\$()'\$(x) merge side"; do
  SEEN="$SEEN $(decision "$W" "$c")"
done
is "AD4 commands that merge and propose nothing are allowed, one whose literal '\$()' is git's subcommand too" "$SEEN" \
   " allow allow allow allow allow"
payload "$W" "git log $(/usr/bin/python3 -c 'print("$(date) " * 5000)') merge" > "$ROOT/substitutions.json"
read -r verdict ms < <(timed "$ROOT/substitutions.json")
is "AD5 so is one with 5,000 substitutions, within seconds" \
   "$verdict $([ "$ms" -lt 5000 ] && echo fast || echo "slow:${ms}ms")" "allow fast"
is "AD6 the splitter keeps an unquoted substitution in its word and marks the word, one that begins with it (L) apart from the rest (E), right after a separator too; cut, it ends the word" \
   "$(words expansions)" "$(printf '%s\n' 's:a O:; L:<() E:x$()y s:$() s:f O:() L:$(()) L:``' 's:x$ O:() s:y')"
```

  In the splitter's `words.py` (section AB) add the mode AD6 reads:

```python
elif sys.argv[2] == "expansions":
    print(*(type(t).__name__[0] + ":" + t for t in w.split_words("a;<() x$()y \"$()\" f() $(()) ``", whole=True)))
    print(*(type(t).__name__[0] + ":" + t for t in w.split_words("x$()y")))
```

  In AA13, AA14 and AA15 drop the cell whose value is an unquoted `` `cat f` ``, with one
  `deny/1/1` of the expected text, and the words "an unquoted or" from AA14's label. Add that
  command to AA13a (gh and glab) and AA15a (az), beside the `$(cat f)` one: `deny` each, with the
  new clause, "backticks in double quotes", in the reason.

- [x] **Step 2: See them fail.** `./tests/xreview-guard.test.sh`: AD1 prints `0` and 21 commands,
  AD1b allows both, AD2 prints `12` and the two backtick commands, AD2d allows all seven, AD6 ends in a
  Python error (no `whole`). AD2b, AD2c, AD3 to AD5 and the AA rows pass, as main decides those so
  already. Nothing else fails.

- [x] **Step 3: `split_words`** as in Interfaces. The group is matched outside quotes only, before
  the separators are, and inside a run of them. `Operator`, `is_operator` and `PUNCT` stay as they are.

- [x] **Step 4: The gate.**
  - `lex`: with `whole`, when the frame it pushed for a `$((` closes as `))` and no `"` frame is
    open around it, the arithmetic's text is cut from `out`, which keeps `$(())`. The
    frame's fourth field, unused in `((` frames today, says so; a bare `((` keeps its text. The
    substitutions in the text are in `subs` already, so nothing is added there.
  - `tokenize` and `strip_redirections` hand `whole` down; with it, in `skip_word`, an unquoted
    `EMPTIED` group does not end a redirection's target.
  - `EXPANDED_END` matches a here-document's delimiter up to an unquoted `$(`, `<(`, `>(` or
    backtick in it. `lex`, with `whole`, is unsure of a command with one; `heredoc_word` is unchanged.
  - `scan` walks twice and returns the whole reading's tokens, with `hidden` true when either walk
    says so, or when the two walks' tokens differ, in text or in type, and either's hold what is
    sought. An error of the whole walk never drops what the cut one found: after a `Deny` (a limit
    reached included) or a `ValueError` of its own, `scan` returns the cut tokens and `hidden` true.
  - `walk` passes `whole` to the two `lex` calls whose text it reads, to every `tokenize` call and
    to itself. So `walk(…, whole=False)` is main's `scan`, unchanged at every level.
  - `option_like(word)`: starts with `-` and is not `-`, or is a `Leading`. `skip_options` and
    `only_options` use it. A word that begins with a literal or a quoted substitution is none.
  - `parse_plain` is unchanged: a command with an `Expansion` never reaches it.
  - `PLAIN` gains, after "wrapper or nested shell": ", and with any $(...) or backticks in double
    quotes".

- [x] **Step 5: See them pass.** `./tests/xreview-guard.test.sh`: `failed: 0`.

- [x] **Step 6: Commit** the three files: "Pre-merge gate: read past an unquoted substitution".

- [x] **Step 7: Task review** by `sp-reviewer` on that commit: a safety boundary.

### Task 2: The forge suite, the rejected forms and the replay

**Depends on:** Task 1 (the splitter, and `scan`)

**Files:** `tests/git-forge-guard.test.sh`

- [x] **Step 1: The rows.** Before `echo "== rule 4: a quoted separator, and a quoted selector =="`
  add:

```bash
echo "== rules 3 and 4: an unquoted substitution does not end the command =="
# The spec of 2026-12-16 (guards, an unquoted substitution).
while IFS= read -r cmd; do
  expect ask "write: $cmd" "$BARE" "$cmd"
done <<'EOF'
glab api projects/$(cat id)/issues -f title=x
glab api -H <(x) projects/1/issues -f title=x
glab api -H >(x) projects/1/issues -f title=x
glab api projects/$((1))/issues -f title=x
glab api $(cat flags) projects/1/labels/3 -X DELETE
glab api projects/1/issues -f title=x $(x) -X GET
glab api projects/1/issues -f title=x > $(x) -X GET
EOF
expect allow "read: a path with a substitution"     "$BARE" 'glab api projects/$(cat id)/issues'
expect allow "read: the same with fields and a GET" "$BARE" 'glab api projects/$(cat id)/issues -X GET -f state=opened'
expect deny  "a push after a quoted & and a substitution" "$R" "git -C '/x/R&D' -C \$(cat d) push origin main"
expect deny  "a push beside text that only the reading past a substitution doubts" "$R" \
  "git \$'\\x70ush' origin main; bash \$(x) -c 'git status \"\${x\"y\"}\"'"
```

- [x] **Step 2: They pass here:** `./tests/git-forge-guard.test.sh`: `failed: 0`.

- [x] **Step 3: The revert check:** both suites over three copies of the tree in the scratchpad,
  each with other guards. Form D is the new code with `scan` returning `walk(cmd, sought, True)`
  alone; form A is D with `split_words` returning a plain `str` for an `Expansion`. Each must fail
  exactly these rows, AD1 to AD3 with exactly this many of their commands denied (each row prints
  the number, then the commands that pass):

  | Guards | Gate suite | Forge suite |
  |---|---|---|
  | main's | AA13a and AA15a (the reason), AD1 (0 of 21), AD1b (0 of 2), AD2 (12 of 14, not the two with backticks), AD2d (0 of 7), AD6 | the first five write rows, the push after a quoted & |
  | form A | AA13a and AA15a (the reason), AD1 (18 of 21, not the three with a substitution for options), AD1b (1 of 2, the second), AD2 (0 of 14), AD2c (2 of 5, the here-documents), AD3 (0 of 6), AD6 | the two writes ending in `-X GET`, the push beside doubted text |
  | form D | AA13a and AA15a (the reason), AD2 (0 of 14), AD2c (as form A), AD3 (0 of 6) | the two writes ending in `-X GET`, the push beside doubted text |

- [x] **Step 4: Commit:** "Forge guard suite: a write after an unquoted substitution".

- [x] **Step 5: The replay,** with the harness in the line's scratchpad, `$S`. It and the recorded
  commands are private and stay there. `$S/base` holds main's guards (`origin/main`, 5e284e4) and
  `$S/new` the committed ones, each a copy of the `.py` files of `dot_claude/`; the scripts only
  read command strings with them.
  - `/usr/bin/python3 $S/replay2.py $S $S/corpus.jsonl $S/diff-full.jsonl base new`: all 123,237
    recorded commands, through the gate, rule 3 and rule 4.
  - `/usr/bin/python3 $S/fuzz.py $S new 90000` (gate and rule 3, 1,080,000 mixed commands),
    `$S/fuzzapi.py $S new 20000` (both, 240,000 `gh api` and `glab api` calls) and
    `$S/fuzz4.py $S new 4000` (rule 4, 48,000), each with fixed seeds.

  Expected: no verdict changes in the replay, and no refusal or prompt lost in the random commands.
  Any other change is read one by one: a lost refusal or prompt stops the task until it is back; a
  new false refusal is removed, or named in the spec and the PR.

### Finish

**Depends on:** Task 2

- [x] Preview: `command chezmoi --source <checkout> cat` of both deployed files equals the source.
- [ ] `./tests/run.sh --changed`: no `FAIL` and no `????` row; totals as passed/total, in the pull request.
- [x] `change-facts`; final review by `sp-architect` on the whole range; fixes in the same branch.
- [x] This plan's Status `Implemented`, the spec's `Implemented` with the PR.
- [ ] Pre-merge review of `origin/main...fix/guards-unquoted-substitution`, publish the branch, PR
  against `main`, ready for review, assigned to Michael, its merge state declared with `--boundary`.
