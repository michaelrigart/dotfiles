# Michael's setup

This folder is deployed by chezmoi from Michael's dotfiles repository (main checkout
`~/.local/share/chezmoi`, public). Herdr's `AGENTS.md` stays the reference for how the app
works; where a change goes is decided here and in the repository's own `AGENTS.md`, which has
the rest (previews, tests, the allowlist).

- **Never edit a managed file here,** this one included. They come from `dot_config/herdr-app/`
  in the repository (`keys.json` and `programs.json` from `.tmpl`
  templates), so a lasting note goes in `dot_config/herdr-app/AGENTS.local.md`. Change the source in a `wt` checkout of the repository, never in the main checkout; it
  deploys once Michael merges it and runs `chezmoi apply`, which overwrites an edit made here.
- **A new file or mod** goes in the source too, with its own `!` re-include in the
  repository's `.chezmoiignore`: this folder is an allowlist, and chezmoi silently drops
  anything not on it. The repository is public, so nothing private goes in these files.
- **`mods/michael-spaces`, `mods/michael-menu`, `mods/michael-new-menu` and `mods/michael-tabs`**
  are clones of Herdr's `spaces`, `menu`, `new-menu` and `tabs` mods: `bin/respaces` makes them
  again and applies `patches/` with `bin/patch-mod`.
  Never edit them or add them to the repository: change `patches/` or `bin/patch-mod` in the
  source. Once Michael has applied it, the guard rebuilds the clones within a minute of a change
  to `patches/*.js` or `bin/patch-mod`, and after an app update: no manual run is needed (run
  `respaces` by hand only when the guard reports a failure).
- **`settings.json`** is a `create_` seed: chezmoi writes it only when it is missing, and the
  app owns it after that. To bring a live change back into the source, run
  `command chezmoi --source <wt checkout> add --create ~/.config/herdr-app/settings.json`.
  A plain `add` (of the file or of a tree that holds it) makes it fully managed, and `re-add`
  skips it.
- **`keys.json` and `programs.json`** are `.json.tmpl` templates: edit them in the source
  (`chezmoi add` asks to drop the template).
- **Suites:** `tests/herdr-app*.test.sh` in the repository; the `patch-mod` checks skip without
  the app and fail after an update moves a patched line.
- Everything else here (`view.json`, `shared.json`, `data/`, Herdr's shipped mods and
  layouts, `AGENTS.md`) is the app's own.
