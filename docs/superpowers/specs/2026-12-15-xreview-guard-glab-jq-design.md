# Pre-merge gate: read glab's new `--jq`, and move the CLI pin to glab 1.139.0

**Status:** Implemented (the pull request of branch `fix/xreview-guard-cli-glab-pin`)

**Sign-off:** Michael, 2026-12-15, in the line's own pane: "I sign the spec, I follow your
recommendation. No limits, it needs to work properly", to this spec as presented at `1fe9262`, after
the spec review approved it in its third round (`xr-1797329049-d4724d37`).

**Size:** about 3 lines of non-test code, all in `dot_claude/xreview-guard.py`. One increment.
Safety boundary: the pre-merge gate.

**Provisioning:** none — the gate deploys with `chezmoi apply`, and both machines already run glab
1.139.0.

**Related:** `2026-11-12-xreview-trust-design.md` §5.5 (the canary and its procedure) and §7
(accepted limits); `2026-11-21-xreview-guard-cli-pin-design.md` (the previous weighing)

## Summary

glab 1.139.0 changed two names the canary pins. `artifact-central` is `artifact-registry` renamed;
it touches no merge request and is left alone. `glab api --jq <expression>` is new and takes a
value, which the gate does not know: it reads the expression as the endpoint when the option stands
before it.

The effect is mostly false refusals, and two holes, both contrived: behind an expression that ends
in `/graphql` (`glab api --jq '. #/graphql' -X PUT <merge endpoint>`) or that spells a method
(`--jq --method=GET`), a merge goes out without the gate seeing it.

You sign one change to the gate: `--jq` joins the glab options that take a value. Tests that fail
without it come along, and the pin moves to glab 1.139.0.

## Mandate

- **Goal.** The pre-merge gate has been weighed against the commands and `api` flags glab 1.139.0
  offers, reads the endpoint, method and fields of a call with `--jq` as glab does, and the canary's
  pin records that.
- **Done when.**
  1. `./tests/xreview-guard-cli.test.sh` exits 0 with seven `PASS` lines on glab 1.139.0.
  2. Each new name has its outcome and reason in this spec (What was measured).
  3. `tests/xreview-guard.test.sh` holds the cases under Tests; each fails on the gate without the
     fix and passes with it, and the whole suite passes.
  4. `./tests/run.sh --changed` shows no `FAIL` and no `????` row.
  5. Codex's pre-merge review approves; a PR is open against `main`, assigned to Michael, with its
     merge state declared with `--boundary`.
- **May touch.** This repository only: `dot_claude/xreview-guard.py`,
  `tests/xreview-guard.test.sh`, `tests/xreview-guard-cli.test.sh`, `docs/superpowers/`. Not the
  forge guard, the settings, or the gh and az parts of the gate and the pin.
- **Increments.** One.
- **Dependencies.** None.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A review asks the gate to refuse every `api` option it does not know (Rejected, B): I decline
     it as outside this drift and name it in the PR.
  2. A review finds another glab 1.139.0 `api` option the gate misreads: I fix it here, the same
     way, with a test.
  3. gh or az moves past its pin while this runs: I leave that pin, and say so in the PR.
  4. A review asks for anything under What stays to be fixed here: I decline, for the reasons given
     there.

## What was measured (2026-12-15)

The canary against glab 1.139.0, gh 2.107.0, az 2.94.1 with azure-devops 1.0.8: five of seven
groups match. The two that differ:

| Name | What it is | Outcome |
|---|---|---|
| `artifact-central` (added), `artifact-registry` (removed) | One command, renamed: its `--help` says so, and the old name still works with a warning. Subcommands under both names: `get-token`, `go-auth`, `login`, `publish`, `status`. They fetch a registry token, set up a package manager, or publish a package. | **Left alone.** None proposes or lands a change. |
| `glab api --jq` (added) | "Filter JSON output with a jq expression." Takes a value; no short form. It changes only what is printed. | **Neither gated nor denied, but read:** the gate must know that it takes a value. |

The other `glab api` options that take a value are the ones in `GLAB_API_VALUE`.

How glab reads it, measured against a local stub server on a labels endpoint: `--jq X <endpoint>`,
`--jq=X <endpoint>` and `<endpoint> --jq X` all send the request to `<endpoint>`. glab refuses a
syntax error before it sends; an unknown function or a blank expression (a lone newline) is reported
only after the write.

How the gate reads it before this change. `--jq=X` is read right. An expression that starts with `-`
is taken for an option, wherever it stands; any other, before the endpoint, for the endpoint:

| Call, with `--jq X` before the endpoint | Gate before | Should be |
|---|---|---|
| an MR create or merge, `X` = `.iid` | denied: "cannot read its options" | judged by its review, as without `--jq` |
| a GraphQL query, `X` = `.data` | denied: the same | allowed |
| an MR create or merge, `X` = `. #/graphql` | **allowed, unseen** | judged by its review |
| an MR create or merge by fields, `X` = `--method=GET`, after the endpoint too | **allowed, unseen** | judged by its review |

In the last row glab sends the write and only then rejects the expression. In the row above it, the
net that catches misread calls (`api_unplaced`) leaves GraphQL calls to the mutation check, and an
endpoint whose last path segment is `graphql` counts as one. An expression that ends that way is
contrived, and the comment form is valid jq that glab runs.

The forge guard (`executable_git-forge-guard.sh`, rule 3) also reads `glab api`. It looks for write
flags among all the words and never reads an endpoint, so the misreading above does not reach it.

## Design

In `dot_claude/xreview-guard.py`, `GLAB_API_VALUE` gains `"--jq"`, and the comment above it names
glab 1.139 for glab's options. Every reader of `api` options (`parse_api`, `may_write`,
`api_placeholder`) takes the set from there, so all of them follow.

An older glab refuses `--jq` as an unknown flag and sends nothing, so reading it as value-taking is
safe there too.

In `tests/xreview-guard-cli.test.sh`: `PIN_VERSIONS` reads `glab 1.139.0`; `PIN_GLAB_TOP` has
`artifact-central` in place of `artifact-registry`; `PIN_GLAB_API_FLAGS` gains `--jq`.

### Tests

In section R of `tests/xreview-guard.test.sh` ("api options as the CLIs read them"), each with
`--jq <expression>` before the endpoint:

| Call | Expected | Without the fix |
|---|---|---|
| an unpinned merge, expression `. #/graphql` | denied: a forge merge must pin the head | allowed |
| an approved, pinned merge, expression `.iid` | allowed | denied |
| a GraphQL query with no mutation, expression `.data` | allowed | denied |
| a write to a merge path by fields, expression `--method=GET` | denied: a write the gate cannot resolve | allowed |

### What stays

Outside this change, and not for good: on Michael's word at sign-off ("No limits") the items below
are taken up in a line of their own, `fix/guards-quoted-separator`, with its own spec.

**False refusals.** Two checks scan every word of the call, the jq expression included, and can
mistake part of it for an option or a path:

| Expression | Effect |
|---|---|
| starts with `-` and holds an `f`, `F` or `X`, as `-1 # filter` | the gate refuses a read of an MR; with an `f` or `F` the forge guard also asks, as if it were a write |
| names `/merge_requests/`, `/pulls/` or `/merges/`, or ends in `/graphql`, on a write elsewhere | the gate refuses that write |

They are left. The gate's net (`may_write`, `api_unplaced`) reads the raw words on purpose, so that
it still catches a call the parse gets wrong, as it caught most of the calls above; skipping the
words the parse calls a jq value would make it trust the parse. gh's `--jq` has always behaved this
way. The way out is another spelling of the expression, or piping to `jq`.

**A quoted word made only of separators** (`'|'`, `';'`, `'>'`, a newline) before the method and endpoint.
The gate's and the forge guard's tokenizers drop the quotes, read the word as the end of the
command, and see no write after it. It is older than this drift and not about `--jq` on glab: `gh api
--jq '|' -X PUT <merge endpoint>` sends its write and passes the gate today. On glab 1.139.0 only
the lone newline gets that far. Such a filter is always an error, so no agent writes one by mistake,
and deliberate evasion is outside the gate's threat model (trust spec §2). Closing it means a
tokenizer that keeps quoting, in two guards: a change of its own, if Michael wants it.

**A GraphQL mutation in the endpoint's query string** (`graphql?query=mutation…`), found in the
review of this change. `api_gated` looks for mutations in the fields only, for gh and glab alike. It
is older than this drift. With `--jq` before such an endpoint the gate used to refuse the call, only
because it misread it; now it passes, as the same call without `--jq` always has.

## Rejected

- **A. Move the pin only.** The canary goes green over a gate that misreads the flag.
- **B. Refuse every `api` write that carries an option the gate does not know.** It would close this
  kind of gap for good, including the days between a CLI upgrade and the next canary run, which the
  trust spec accepts as a limit. It needs a second list per CLI, of the options without a value, and
  covers gh as well, so it is a change of its own (about 15 lines and its tests). Not needed for
  this drift.
- **C. Deny `--jq` on a writing call,** as `--placeholder` is. `--placeholder` can change the path;
  `--jq` only filters output, and reading an id from a write's answer is ordinary use.

## Risks

- **The deployed gate keeps both holes until the apply.** Both machines need `chezmoi apply` after the
  merge.
- **A later glab turns `--jq` into an option without a value.** The canary pins names, not kinds, so
  it would not notice. Unlikely for a filter option; gh's has kept its value.
