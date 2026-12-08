# Human-facing workflow: plain MRs, Basecamp cards, closed queue items, reliable lines

**Status:** Approved

**Sign-off:** pending

**Size:** about 380 lines of non-test code: A ~260 (`merge-state` 35, the guard and ledger text
30, `mandate` 35, instruction text 160), B ~120 (`phases.js` 25, `respaces-guard` 20, `wt` hints
15, settings 2, `wt-line` text 25). Merge tooling, a guard and the sandbox are safety boundaries.

**Provisioning:** none — everything deploys with `chezmoi apply`; no machine setup.

## Summary

Michael's nine points of 2026-12-08, in two increments:

1. Text for people (MRs, PRs, issues, cards, queue notes, reports) is short and plain. An MR or
   PR body is the repository's template, filled in its order, and names no AI tool or review.
2. During a Codex outage a PR opens as a draft instead of with a `[no Codex review]` title.
3. Viu More work gets a Basecamp card, moved to "In progress" when work starts, linked both ways
   with its MR.
4. A run cannot end with its queue note still `doing`. Nothing is listed as open for Michael
   until checked live.
5. Lines stop reporting to the session that opened them. Cross-machine lines work both ways
   (proved live), and the Herdr sidebar stops losing badges.

## Mandate

- **Goal.** Everything agents write for people is short, plain and in the reader's own format;
  Viu More MRs and Basecamp cards point at each other; queue notes and to-do lists match the live
  state; lines run without reporting back; `wt` lines and Herdr badges work across both machines.
- **Done when.**
  1. `global.md` holds one rule for all text written for people, and `./tests/run.sh
     agent-instructions` passes with `global.md` within 150 lines.
  2. The `merge-request` skill makes the body the template, filled in its order, with only the
     closing fields below added at its end (none above); without a template: What, Why, How to
     verify.
  3. `merge-state` stdout holds no `Codex`, `Claude`, model name or nonce, a `merge-state` suite
     case proves it, and `Checked` goes to stderr.
  4. `xreview-guard` lets a PR or MR open during a recorded outage only as a draft and never
     asks for a title marker; `xreview-guard` suite cases prove both, and no instruction file
     names `[no Codex review]`.
  5. The `merge-request` skill says how a Viu More line finds its Basecamp project (the vault
     note), creates or reuses the card, moves it to "In progress" at the start of work, and
     links card and MR both ways.
  6. `mandate end pr|no-pr|blocked` refuses while a queue note whose `Line` is this checkout says
     `doing` or `todo`; `mandate` suite cases prove it.
  7. `global.md`, `wt-line` and `queue` say: check live before listing anything as open for
     Michael; a `wt-rm` step needs `git worktree list` on that machine to show the checkout.
  8. `wt-line` says a line never messages its opener, and an opener reads a line's state only
     when its own next step depends on it.
  9. From fenrir a line is opened and briefed on hercules, and from that hercules session one on
     fenrir, following the skill only; both runs are recorded in increment B's PR.
  10. `phases.js` runs at most six row looks at once and keeps a row's last badge when its look
      fails; `respaces-guard` rebuilds the clones when the patch files change; `herdr-app`
      suite cases prove all three.
  11. Both PRs are open, ready for review, assigned to Michael, each body in the new format.
- **May touch.** This repository only: `.chezmoitemplates/agents/`, `dot_agents/skills/
  merge-request/`, `dot_claude/skills/{autonomous-run,cross-review,wt-line,queue}/`,
  `dot_claude/xreview-guard.py`, `dot_claude/xreview-ledger.py` (reason text),
  `dot_local/bin/executable_{merge-state,mandate,wt-message}`, `dot_config/zsh/functions` (the
  `wt` hand-over hints), `dot_config/herdr-app/`, `dot_claude/modify_private_settings.json`
  (`excludedCommands` only), `tests/`, `docs/superpowers/`. Outside it: the vault's `Queue/` and
  `3. Areas/Viu More/Basecamp projects.md`, and the probe checkouts below. Not other
  repositories, not Basecamp (no card is due for dotfiles work).
- **Increments.** See Increments: A, then B, each its own line from `main`.
- **Dependencies.** None.
- **Pre-authorised actions.** Owned by increment B's line, each once:
  1. On fenrir, in `~/Code/ViuMore/VM.Charts` (home hercules): `wt --no-focus scout/wt-probe`,
     then `wt-message hercules/<terminal> brief <file>` to the session it prints.
  2. That hercules session, by the brief, in `~/Code/tafl` (home fenrir): `wt --no-focus
     scout/wt-probe`, then `wt-message fenrir/<terminal> brief <file>`. The briefs tell each probe
     to reply in its own pane and do nothing else. Branches are never pushed.
- **Decisions I expect to make without you.**
  1. The exact plain words for each `merge-state` fact (for example `pre-merge review missing`).
  2. Where a template has a notes-like section (curato's Notes), the closing fields go in it.
  3. A pin (`rules.tsv`, `test-audit`) naming a changed sentence: updated in the same commit.
  4. `global.md` over 150 lines: shorten other bullets there without changing their meaning.
  5. If the classifier blocks a real `wt-message` brief in the probe, add a narrow `autoMode`
     allow rule for briefs and reports, inside the settings template, and record it.
  6. Codex is out until 2026-12-10 13:07: where this line's dispatch is recorded unavailable,
     `sp-architect` stands in (the `cross-review` skill), and the PR follows the gate deployed
     at the time: today's title marker until A is merged and applied, a draft after.

## A. Writing, MR format, gate, Basecamp, queue, live checks, report-back

**Writing rule (global.md, How to work).** Replaces "Be concise and direct": text a person reads
(MRs, PRs, issues, cards, queue notes, reports, questions) is short, in plain words, and holds
only what the reader needs to decide or act, the answer first. Text others can read (MRs, PRs,
issues, cards, commits) names no AI tool, model, agent, review id or nonce.

**MR and PR body (merge-request skill).** The body is the repository's template, filled in its
order: the `What and why` and `Evidence` content goes into the template's own description and
verification sections, briefly. After the template, and only these, each left out when empty:

```
**Merge:** <merge-state's line>
**Check by hand:** <merge-state's items>
**Decisions made without you:** one line each
**Parked for you:** one line each, the exact command
**After merge:** the commands
```

Without a template: `## What`, `## Why`, `## How to verify`, then the same fields. Rulings leave
the PR and go to the final report (`global.md`'s Rulings bullet changes with it).

**`merge-state`.** Stdout prints `**Merge:**` and, when there are items, `**Check by hand:**`;
`Check by hand: nothing` is no longer printed. The `Checked` line moves to stderr, unchanged, for
the final report. Fact labels on the Merge line say what is missing, without tool names:
`Codex pre-merge none` → `pre-merge review missing`; `Claude review none` → `final review
missing`; `Claude review not of the head` → `final review not of the head`. The 14 conditions,
the ranking and the cap are unchanged.

**Outage gate.** `xreview-guard` keeps every condition of the outage opening (a recorded
`unavailable` entry for exactly this change and destination, no standing findings, no pending
dispatch, never a merge or a REST create), and swaps the title test for a draft test:
`gh pr create` with `--draft`/`-d`, `glab mr create` with `--draft`, `az repos pr create` with
`--draft` or `--draft true`. `--editor` stays refused. When a retried round approves, the line
runs `gh pr ready <n>`; GitLab MRs stay drafts as always; on Azure Michael is handed the command.
With the PR already open, the line makes it a draft (`gh pr ready <n> --undo`,
`glab mr update <n> --draft`). The ledger's reason text and the `cross-review`, `autonomous-run`
and `merge-request` skills follow.

**Basecamp (merge-request skill).** In a repository under `~/Code/ViuMore/`, the Basecamp project
is the row for it in the vault note `3. Areas/Viu More/Basecamp projects.md` (private: it names
clients); no row, no card. When work starts (sign-off, or a small change's first commit): if the
brief or the queue note names a card, move it to "In progress"; otherwise create one there, a
plain title and two or three lines. When the MR opens, its template's `Story` field links the
card, and the card's description gains the MR link. One card per piece of work: each increment's
MR is added to it. No comments, no assignment notifications, no move to Done. This is Michael's
standing instruction, so it is neither a stop nor the queue skill's "comment in a client's own
tool", which stays his to give.

**Queue closing (`mandate end`).** Before ending with `pr`, `no-pr` or `blocked`, `mandate` reads
the queue folder (`QUEUE_DIR`, default the vault's `Queue/`) and refuses, naming the note, while a
note whose `Line` resolves to this checkout (`~` expanded) has `State` `doing` or `todo`. No
folder: it says so and goes on. `paused` is not checked. The `wt-line` finish and the
`autonomous-run` end name the step: set the item note to `done` (PR open; the forge carries the
merge) or `waiting-on-michael` (a parked step), and every answered question note to `done`.

**Check live (global.md Reporting, wt-line Finishing, queue).** Before listing anything as open
for Michael (a step, a cleanup, an owed review), check its live state and leave out what is done:
`git worktree list` on that machine for `wt-rm`, the PR's state for a merge, the file for a
removal. Reading the queue to say what waits on him, each note's claim is checked the same way.

**Report-back (wt-line).** A brief names no report; a line talks to Michael in its own pane,
keeps its queue note current and never messages its opener. Opening a line ends with one sentence
in the opener's pane (the line, its machine, "follow it there"). An opener reads a line's queue
note or PR only when its own next step depends on it (the next increment, a stacked retarget, a
parent waiting on a child), never to watch it or report to Michael. A scout still reports (its
findings are the next brief), so `wt-message report` stays.

## B. Cross-machine lines and Herdr status

**Probe first.** The line runs the two pre-authorised probes before changing code, and records
each failure as a finding; the fixes below are what recon found, and the probe adds to them.

**`wt-message` unsandboxed.** `wt-message *` joins `sandbox.excludedCommands`; `claude-code.md`'s
excluded-tools list and the `wt-line` skill drop the "sandboxed first, then retry" step.

**Remote failure hints (`wt`).** When the hand-over fails after the checkout may exist (a hook
failure, exit 124, a signal), the hint prints the full command to run from this machine:
`hc exec --on <home> --cwd ~/Code/<key> -- /bin/zsh -ic 'wt-prepare <branch> && wt --no-focus
<branch>'`, and `wt-line` gets a short "a line on another machine failed" paragraph: run that
command unsandboxed; `hc machine ls` showing the home not connected, or a project not cloned
there, goes to Michael with the command.

**Herdr badges (`patches/phases.js`, `mods/respaces-guard`).**
- `lookHere` runs row looks through a pool of six, as the shipped `spaces` mod does
  (`AT_ONCE`), instead of all at once (measured: 247 open files against a limit of 256 with 39
  spaces).
- A row whose look fails keeps its last badge until the next look succeeds.
- `respaces-guard` rebuilds the clones when a hash of `patches/*.js` and `bin/patch-mod` differs
  from the one it recorded, as it already does when the app version changes (the 12-05 change to
  `phases.js` ran stale for 21 hours until a manual `respaces`).

## Tests and acceptance

- `merge-state`: stdout has no `Codex`/`Claude`/`xr-` for any input; `Checked` only on stderr;
  `Check by hand` absent when empty; each relabelled fact.
- `xreview-guard`: outage + draft flag allows (gh `--draft`, `-d`; glab; az both forms); outage
  without draft denies, naming the draft rule; a title marker alone denies; no outage + draft
  denies; `--editor` denies.
- `mandate`: a `doing` note for this checkout refuses `end pr`; `done` passes; another checkout's
  `doing` note passes; `~` paths match; no folder passes with a note; `paused` is not checked.
- `herdr-app`: 40 spaces with an exec stub that counts in-flight calls: at most six; a failing
  look keeps the previous badge; changed patch hash triggers the rebuild, the same hash does not.
- Instruction text: `rules.tsv` pins for each changed rule; `agent-instructions` and
  `xreview-skill` (304-line cap) pass.
- The two probes, recorded in increment B's PR: commands, outputs, and what failed and was fixed.

## Increments

- **A** (~260): writing rule, MR format, `merge-state`, the outage gate, Basecamp, queue closing,
  live checks, report-back. Works alone: only text and the tools that print or gate it change.
- **B** (~120): `wt-message` unsandboxed, remote hints, Herdr badges, the probes. Works alone;
  it shares only `wt-line` (another section) and one `claude-code.md` line with A, so whichever
  merges second rebases.

This line runs A. Once A's plan is committed it opens B's line from `main` with `wt`, briefs it
with this spec's signed commit, and does not follow it.

## Risks

- PRs lose the `Checked` line: the Merge line still names every failing fact, and the final
  report keeps the full line.
- A draft is less visible than a title marker: the Merge line and the queue note say what is owed.
- `mandate end` reads iCloud files that may lag a sync: the refusal names the note.
- The probes leave two checkouts for Michael's `wt-rm`, listed in B's report after a live check.

## Rejected

- Merge state in a PR comment; merge state only in the final report; a `[review pending]` title
  prefix; a label (must exist in each repository).
- The Basecamp mapping in each repository's AGENTS.md (a change in a dozen repositories) or in the
  Project homes note (changes `wt`'s config parser).
