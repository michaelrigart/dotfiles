# Writing and changing suites

What binds only while a file under `tests/` is written or changed. Running suites, the runner's
knobs, the gated suites and reporting: the root `AGENTS.md`, Testing.

## A new suite

A suite whose subject has moved must fail loudly, not silently pass: each one checks its
target exists and exits 2 if not. Keep that when adding suites — a guard test whose guard
is missing otherwise reports every "must allow" case as a pass. Exit 2, never 1: 1 means an
assertion failed. `run.sh` prints the guard's line under the suite's `????` row.
`tests/missing-subject.test.sh` hides the file of every `guard` row in `tests/subjects/` and
pins the exit, so a suite whose guard changes updates its roles there.

Each suite that loads a file has `tests/subjects/<suite>.tsv`: one row per file, three
tab-separated columns, `file`, `lang`, `role` (`#` and blank lines skipped). `own_suite` is
the one suite marking a file `own`; otherwise `-`, meaning the audit never mutates it. `guard`
marks a file whose absence the suite must turn into exit 2; `own,guard` is both. A file no
suite loads is absent.

`run.sh` starts each suite in an empty folder outside the checkout. A subject that runs under
`/bin/bash` and changes into its own repository is run from a copy: in the sandbox bash 3.2 puts
here-documents in the current folder, and a `chezmoi` that another suite runs on the checkout stops
when one of them vanishes.

Two output idioms exist and `run.sh` counts both: prose (`  ok  …` / `  PASS: …`) and the
`KEY=VALUE` status the `live-agent-auth`, `live-agent-signing`, `live-credential-boundary` and
`live-write-boundary` suites share (the first three also so they never print key material). A kv
suite encodes failures in its values and exits with the count, so it is judged on exit status
alone — the prose cross-check does not apply to it. A kv suite that fails a probe closes with one
`failed_keys=<key>,<key>` line (not when it dies early, before any key); `run.sh` shows that line
and any `INCONCLUSIVE:` lines under the FAIL row, never a `KEY=VALUE` line, so no value is
echoed, and does not count it as an assertion. A new kv suite should print it.
`tests/write-boundary-probe.test.sh` drives `live-write-boundary` against a throwaway `HOME`
and a stubbed `mkdir`, so its `.git/modules` probe, its sibling probe (including the
INCONCLUSIVE-only exit 2, through the `WRITE_BOUNDARY_SIBLING_ONLY` seam, refused against the
real home) and `failed_keys` line are tested without measuring a sandbox.

## A suite in parts

A suite that would hold up the whole run is cut into sections that run side by side (`run.sh`'s
header). It stays one file with one name, one set of tags and one subject file, and run by itself it
runs whole. Mark it `# test-parts: <n>`, with `n` the number of its sections, add `tests/section.sh`
(role `guard`) to its subject file and its missing-file guard, source it, and write:

```sh
if section; then
…
section_end; fi
sections_done   # once, after the last section
```

- **Few sections, of equal time.** The longest part sets the time; its seconds go in `# test-slow`.
- **Outside a section** stands what every part needs or must check: helpers, fixtures more than one
  section uses, and a check over everything the suite did (nothing left running, no secret printed).
- **Never** a `section` under a condition or inside another one: the parts would count differently.
- **A new boundary is checked,** because a case can pass only for want of what an earlier section left
  behind. Compare what the section starts from in a whole run and alone (`RUN_PART=<k>
  ./<suite>.test.sh`): the files in its temporary folder, variables, functions, working directory. A
  check that something is absent or was not called counts only when it still fails, in that section
  alone, with its subject broken.
- **The parts run at the same time:** no fixed path, port or lock outside the suite's own folder.
- Cases that measure time go in the last section, with `# test-parts: <n> last-alone`.

## Suite-specific

Running a zsh suite under `bash` reports bogus syntax errors that read exactly like a
regression, because it stubs zsh builtins. `./tests/x.test.sh` is always right;
`bash tests/x.test.sh` is the footgun. `run.sh` executes them for this reason.

One suite-specific gotcha worth keeping: `codex-config` drives the `modify_` **template**
via `chezmoi execute-template --with-stdin --file` — without `--with-stdin` every case dies
on "map has no entry for key stdin", and its empty-input fixture is `''`, not `'{}'`,
because that file is TOML.

`xreview-guard-cli` (its exit 2: the root `AGENTS.md`, Testing): the pin in the suite is updated
in the change that weighs the new command or flag (gate it, deny it or leave it).
