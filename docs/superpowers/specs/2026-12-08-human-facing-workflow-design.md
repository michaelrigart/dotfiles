# Human-facing workflow: plain MRs, Basecamp cards, closed queue items, no report-back

**Status:** Implemented — the pull request from branch `feat/human-facing-workflow`

**Sign-off:** Michael, 2026-12-08, in the line's own pane: "sign both", to this spec and its
sibling as presented at `8574e21`, after `sp-architect`'s spec review (standing in for Codex,
whose dispatch `xr-1796765548-6ad51d22` is recorded unavailable) approved them.

**Size:** about 270 lines of non-test code: `merge-state` 35, `xreview-guard.py` and the ledger's
reason text 35, `mandate` 40, `wt-message` 5, instruction text 155. One increment. Merge tooling
and a guard are safety boundaries. Its sibling spec, `2026-12-08-wt-lines-herdr-status-design.md`,
holds Michael's points 6 and 7.

**Provisioning:** none — everything deploys with `chezmoi apply`; no machine setup.

## Summary

Michael's points 1–5, 8 and 9 of 2026-12-08:
1. Text for people is short and plain. An MR or PR body is the repository's template plus a few
   closing fields, naming no tool as its author or reviewer.
2. In a Codex outage a PR opens as a draft, not with a `[no Codex review]` title.
3. Viu More work gets a Basecamp card, "In progress" when work starts, linked both ways with its MR.
4. A run cannot end with its queue note `doing`; nothing is listed as open for Michael until
   checked live.
5. Lines stop reporting to the session that opened them.

## Mandate

- **Goal.** Everything agents write for people is short, plain and in the reader's own format;
  Viu More MRs and Basecamp cards point at each other; queue notes and to-do lists match the live
  state; lines run without reporting back.
- **Done when.**
  1. `global.md` holds the writing rule below, and `./tests/run.sh agent-instructions` passes.
  2. The `merge-request` skill makes the body the template, filled in its order, with only the
     closing fields added at its end; without a template: What, Why, How to verify.
  3. No word `merge-state` writes itself on stdout names Codex, Claude or a nonce, and `Checked`
     goes to stderr: `merge-state` suite cases.
  4. During a recorded outage the gate lets a PR or MR open only as a draft, with one draft flag
     given once, and never asks for a title marker: `xreview-guard` suite cases; no instruction
     file asks for `[no Codex review]` (one `merge-request` sentence removes an old one).
  5. The `queue` skill starts the Basecamp card (find, check, "In progress") when work starts,
     and `merge-request` links card and MR both ways.
  6. `mandate end pr|no-pr|blocked` refuses while a readable queue note for this checkout says
     `doing` or `todo`, and goes on when none does or a note cannot be read: `mandate` cases.
     Each line keeps its own note, linked to the item's.
  7. `global.md`, `wt-line` and `queue` say to check live before listing anything as open for
     Michael.
  8. No instruction file or brief notification tells a line to report to its opener, except a
     scout and a child asking its parent for a line: `rules.tsv` pins and a `wt-message` case.
  9. The PR is open and assigned to Michael, its body in the new format; ready for review, or a
     draft naming the owed review where a Codex outage outlasts the retries.
- **May touch.** This repository only: `.chezmoitemplates/agents/`, `dot_agents/skills/
  merge-request/`, `dot_claude/skills/{autonomous-run,cross-review,wt-line,queue}/`,
  `dot_claude/xreview-guard.py`, `dot_claude/xreview-ledger.py` (reason text),
  `dot_local/bin/executable_{merge-state,mandate,wt-message}` (`wt-message`: its notification
  text), `tests/`, `docs/superpowers/`. Outside it: the vault's `Queue/` and
  `3. Areas/Viu More/Basecamp projects.md`. Not other repositories, not Basecamp (dotfiles work
  gets no card).
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. The plain words for each `merge-state` fact (for example `pre-merge review missing`).
  2. A template with a notes section (curato's Notes): the closing fields go in it.
  3. A pin (`rules.tsv`, `test-audit`) naming a changed sentence: updated in the same commit.
  4. `global.md` over 150 lines: shorten other bullets there without changing their meaning.
  5. Codex out until 2026-12-10 13:07: where this line's dispatch is recorded unavailable,
     `sp-architect` stands in (the `cross-review` skill). The PR follows the gate deployed when
     it opens: today's title marker, removed the old way once a retried round approves. Its
     merge state comes from this checkout's `merge-state`, in the new body format.
  6. Once this spec's plan is committed, this line opens the sibling spec's line (Increments).

## Design

**Writing rule (global.md, How to work; replaces "Be concise and direct").** Text a person reads
(MRs, PRs, issues, cards, queue notes, reports, questions) is short, in plain words, and holds
only what the reader needs to decide or act, answer first. In text others can read, no tool is
named as the work's author or reviewer, and no review id or nonce appears; a tool that is the
subject of the change is named as usual.

**MR and PR body (merge-request skill; `global.md` Finishing says "carries", not "opens with").**
The template, filled in its order; what was `What and why` and `Evidence` goes briefly into its
own description and verification sections. After it, only these, each left out when empty:

```
**Merge:** <merge-state's line>
**Check by hand:** <merge-state's items>
**Decisions made without you:** one line each
**Parked for you:** one line each, the exact command
**After merge:** the commands
```

Without a template: `## What`, `## Why`, `## How to verify`, then the same fields. Rulings go to
the final report, not the PR (`global.md` Rulings and the `cross-review` skill change with it).

**`merge-state`.** Stdout: `**Merge:**`, and `**Check by hand:**` only when it has items. The
`Checked` line moves to stderr, unchanged, for the final report. Its own fact labels drop tool
names: `Codex pre-merge none` → `pre-merge review missing`, `Claude review none` → `final review
missing`, `Claude review not of the head` → `final review not of the head`. Values and paths the
caller gives are printed as given. Conditions, ranking and cap are unchanged.

**Outage gate.** `xreview-guard` keeps every condition of the outage opening (an `unavailable`
entry for exactly this change and destination, no standing findings, no pending dispatch, never a
merge or a REST create) and swaps the title test for a draft test: exactly one draft flag, given
once, as `one()` treats `--title` (`gh pr create` `--draft` or `-d`; `glab mr create --draft`;
`az repos pr create --draft` or `--draft true`); any other value (`--draft=false`) denies;
`--editor` stays refused. A retried round's approval: `gh pr ready <n>`; GitLab MRs stay drafts as
always; on Azure Michael gets the command. A PR already open becomes a draft (`gh pr ready <n>
--undo`, `glab mr update <n> --draft`). A run that ends with the review still owed sets its
note to `waiting-on-michael`, `Next` naming the review. A title that still starts with the old
marker loses it when a round approves (one `merge-request` sentence). The ledger's reason text and
the `cross-review`, `autonomous-run` and `merge-request` skills follow.

**Basecamp.** In a repository under `~/Code/ViuMore/`, the project is its row in the vault note
`3. Areas/Viu More/Basecamp projects.md` (private: it names clients); no row, no card.
- *Start (queue skill, "starts a work item"; autonomous-run at sign-off).* A card named by the
  brief or the queue note is used only if it belongs to that project; it moves to "In progress".
  Otherwise a new card there: a plain title and two or three lines. One card per piece of work.
- *MR (merge-request skill).* The template's `Story` field links the card; the card's description
  gains the MR link, one per increment. No comments, no assignment notifications, no move to Done.
- Michael's standing instruction covers exactly this, so it is not a stop; the queue skill's
  sentence on a client's tool is narrowed to comments, which stay his to give.

**Queue closing (`mandate end`).** For `pr`, `no-pr` and `blocked`, `mandate` reads the queue
folder (`QUEUE_DIR`, default the vault's `Queue/`) and refuses, naming the note, while a note
whose `Line` resolves to this checkout (`~` expanded) parses with `State` `doing` or `todo`. A note
it cannot read is printed and skipped; no folder is said and skipped; `paused` is not checked.
Each line keeps a note of its own, `Item` linking the work item's note, so two lines never share
one. The `wt-line` finish and the `autonomous-run` end name the step: the line's note goes to
`done` (PR open; the forge carries the merge) or `waiting-on-michael` (a parked step, an owed
review), every answered question note to `done`, and the item note to `done` with its last
line's PR.

**Check live (global.md Reporting, wt-line Finishing, queue).** Before listing anything as open
for Michael (a step, a cleanup, an owed review), check its live state and leave out what is done:
`git worktree list` on that machine for a `wt-rm`, the PR's state for a merge, the path for a
removal. Saying what waits on him from the queue, each note's claim is checked the same way.

**Report-back.** A line talks to Michael in its own pane, keeps its queue note current and never
messages its opener. Opening a line ends with one sentence in the opener's pane (the line, its
machine, "follow it there"). An opener reads a line's queue note or PR only when its own next
step depends on it (the next increment, a stacked retarget, a parent waiting on a child), never to
watch it or report to Michael. Two messages stay: a scout's report (its findings are the next
brief; its brief file names the return address) and a child asking its parent for a new line.
Text that says otherwise changes: `wt-line` (briefing, "once that increment has reported" becomes
"once its PR is open"), `claude-code.md` Liveness (a `wt` line is never awaited),
`autonomous-run` Child lines, and `wt-message`, whose brief notification drops "report to".

## Tests and acceptance

- `merge-state`: no `Codex`, `Claude` or `xr-` in its own words on stdout; `Checked` only on
  stderr; `Check by hand` absent when empty; each relabelled fact.
- `xreview-guard`: outage with `--draft`, `-d`, glab `--draft`, az both forms allows; outage
  without a draft flag, with `--draft=false`, with two draft flags, or with a title marker alone
  denies; a draft without an outage denies; `--editor` denies.
- `mandate`: a `doing` note for this checkout refuses `end pr`; `done` passes; another checkout's
  `doing` note passes; `~` paths match; an unreadable note and no folder pass with a message;
  `paused` is not checked.
- `wt-message`: a brief's notification holds no "report to".
- A `rules.tsv` pin per changed rule; `agent-instructions` and `xreview-skill` (304-line cap) pass.

## Increments

One. After this spec's plan is committed, this line pushes the branch and opens the sibling
spec's line with `wt --no-focus feat/wt-lines-herdr-status <the commit that signs both specs>`,
so that checkout holds its signed spec; that PR targets `main`. It briefs that line once and does
not follow it. Both touch `wt-line` (other sections) and `claude-code.md` (one line each), so
whichever merges second rebases.

## Risks

- PRs lose the `Checked` line: the Merge line still names every failing fact; the final report
  keeps the full line.
- A draft says less than a title marker: the Merge line and the queue note say what is owed.
- `mandate end` reads iCloud files that may lag a sync: a refusal names the note.

## Rejected

Merge state in a PR comment or only in the final report; a `[review pending]` title prefix; a
label; the Basecamp mapping in each repository's AGENTS.md or in the Project homes note.
