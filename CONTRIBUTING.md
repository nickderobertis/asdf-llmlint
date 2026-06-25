# Contributing

Thanks for improving asdf-llmlint. This guide covers the layout, the
conventions, and how to validate changes. Durable design constraints live in
[`AGENTS.md`](AGENTS.md) and the nested `AGENTS.md` files; this document is the
practical how-to.

## Repository structure

```
bin/            asdf plugin scripts (list-all, latest-stable, download, install, help.*)
lib/utils.bash  shared constants and functions sourced by the bin/ scripts
test/           Bats unit tests and test_helper.bash
justfile        task runner and quality gate
.github/        Linux + macOS CI
.tool-versions  pinned development tools (managed with asdf)
```

## Design: wrapping the upstream installer

The defining choice in this plugin is that the install path **wraps upstream's
own installer** (`scripts/install.sh` in
[nickderobertis/llmlint](https://github.com/nickderobertis/llmlint)) rather than
reimplementing it. `bin/download` fetches that script and runs it
(`install.sh --version v<version> --to <dir>`); the script handles platform
detection, asset selection, the download, SHA-256 verification, and extraction.

Consequences for contributors:

- There is **no** target-triple table, asset-name template, or checksum helper
  in `lib/utils.bash`. Do not add one. If an install fails because upstream
  changed its asset layout, the fix belongs upstream, not here — the wrapper
  picks it up automatically.
- The library's job is narrow: enumerate versions (GitHub releases API), map a
  bare version to its `v`-prefixed tag, and shell out to the installer.
- `LLMLINT_INSTALLER` overrides the installer source with a local path. The unit
  tests use it to run a fake installer offline; it is also a user escape hatch.

## Getting set up

1. Install [asdf](https://asdf-vm.com).
2. `just bootstrap` — adds any missing asdf plugins for the tools in
   `.tool-versions`, runs `asdf install`, then `npm ci`.
3. Optionally `direnv allow` (see `.envrc`) to auto-load a local `.env`.
4. Optionally enable the pre-commit hooks: install
   [pre-commit](https://pre-commit.com) and run `pre-commit install`. The hooks
   reuse the `just` recipes, so they match CI. They are not required and are not
   part of `just check`.

## Shell style

- Bash with `set -euo pipefail`. Stay within the Bash 3.2 feature set so scripts
  run on the Bash that ships with macOS as well as on Linux.
- Quote every expansion. Prefer simple shell over clever shell.
- No `sort -V` (not portable); use the numeric field sort in `lib/utils.bash`.
- Use `mktemp -d` for scratch space and clean it up, including on failure.
- Formatting is enforced by shfmt and configured in `.editorconfig`; linting is
  enforced by ShellCheck (`.shellcheckrc`). Run `just format` before committing.

## Running the checks

```sh
just format-check   # shfmt --diff
just lint           # shellcheck
just actionlint     # workflow linting
just test           # Bats unit tests (offline, deterministic)
just plugin-test    # asdf plugin test (see below)
just check          # all of the above, in order
```

`just test` is quiet on success; for live per-test output run `bats test/`
directly.

## Running `asdf plugin test`

`asdf plugin test` clones the repository and performs a real install, so it
tests **committed** state. Commit your work, then:

```sh
just plugin-test
```

The recipe clones the current branch's `HEAD`, lists versions, installs the
latest (fetching and running upstream's installer), and runs `llmlint --version`.
If a previous run failed and left a temporary `asdf-test-llmlint` plugin
registered, the recipe removes it first.

## Testing the install path

Network behaviour is covered by `asdf plugin test`, not the unit suite. The unit
tests drive `bin/download` and `bin/install` through a **fake installer** set via
`LLMLINT_INSTALLER`, so they run offline and on any architecture. When you change
the wrapper:

1. If you touch version parsing, update `test/parsing.bats` and its fixture.
2. If you touch the installer wrapper (`obtain_installer`, `run_installer`, the
   download/install scripts), update `test/installer.bats`,
   `test/download.bats`, or `test/install.bats` to match — including the failure
   paths (installer fails, produces no binary, smoke test fails).
3. Run `just check`, then `just plugin-test` on the target platform if you can.

Every shared `lib/` helper must have a direct bats test; that is the coverage bar
(see [`AGENTS.md`](AGENTS.md) "Coverage decision"). There is no line-coverage
gate.

## Diagnostics: fail or stay silent

Checks in the quality gate must fail the build or produce no output — never
warn-only. If a particular diagnostic is not worth failing on, disable it with a
documented reason rather than letting it emit warnings. Do not mask failures
with `|| true`, blanket ignores, or output redirection that hides the cause.

## Minimal output

Gate recipes are quiet on success and print only actionable detail on failure
(the failing check and its file/test/message). Do not add recipes that dump test
logs, dependency trees, or banners on success. Inspection recipes (`just deps`,
`just debug-*`) may print freely; they are not part of the gate.

## Commit messages

Commits follow [Conventional Commits](https://www.conventionalcommits.org):
`type(optional scope): summary`, for example `fix: handle empty release list`.
Allowed types are `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `perf`,
`refactor`, `revert`, `style`, `test`. Keep the summary lower-case with no
trailing period.

commitlint enforces this in two places: the optional local commit-msg hook
(enabled by `pre-commit install`) and a required `commitlint` check on every PR.
Validate a branch's messages locally with:

```sh
just commitlint
```

## Releases (automated)

Releases are cut by [semantic-release](https://semantic-release.gitbook.io) when
commits land on `main`. It reads the commit types since the last release and
decides the bump:

- `feat:` → minor (e.g. 0.1.0 → 0.2.0)
- `fix:` / `perf:` → patch (e.g. 0.1.0 → 0.1.1)
- a `BREAKING CHANGE:` footer (or `type!:`) → major
- other types (`docs`, `ci`, `chore`, `refactor`, `test`, `style`, `build`) →
  no release

So **the commit type is the release control** — there is no manual version
bump, tag, or release step. Preview what would be released with
`GITHUB_TOKEN=$(gh auth token) just debug-release`. Tags are human-facing
versioning only; asdf installs the plugin from the default branch.

## Pull request checklist

- [ ] `just check` passes locally.
- [ ] Commits follow Conventional Commits (`just commitlint`), with the type
      chosen to produce the intended release bump.
- [ ] New or changed behaviour has tests (parsing, selection, the installer
      wrapper, download/install, failure paths).
- [ ] Scripts stay portable (no `sort -V`, no GNU-only flags, Bash 3.2 safe).
- [ ] The download/checksum/platform logic stays delegated to upstream's
      installer — not reintroduced here.
- [ ] Success paths emit only what asdf expects; errors are concise and go to
      stderr.
- [ ] Comments and docs are written for future readers, not as a change log.
- [ ] No secrets, tokens, or large artifacts are committed.
- [ ] Durable constraints are captured in the nearest `AGENTS.md`.
