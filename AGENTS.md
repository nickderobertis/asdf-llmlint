# Repository guide

This repository is an [asdf](https://asdf-vm.com) plugin that installs the
`llmlint` command. It contains no application source code: it is a set of shell
scripts asdf invokes, plus their tests and tooling.

The defining design choice is that the install path **wraps upstream's own
installer** (`scripts/install.sh` in
[nickderobertis/llmlint](https://github.com/nickderobertis/llmlint)) rather than
reimplementing it. Platform detection, asset naming, download, and SHA-256
checksum verification all live in that upstream script; this plugin fetches and
runs it, so it tracks upstream changes automatically instead of drifting. See
"Wrapping the upstream installer".

## Two standing goals on every task

The user drives product features and their request is the priority — but carry
two goals into *every* task. When either is the lowest-error path to what the
user asked, fold it into the same task without asking first; surface the rest as
follow-ups.

1. **Engineer the context for next time.** Make the next agent (and you) see
   more for less: realistic tests that exercise the real install path the way a
   user does — especially when they report a bug existing tests missed (the
   suite plus `asdf plugin test` is the only QA loop, see "Testing") — scripts
   and recipes that automate repetitive steps and shrink their output to signal,
   and terse `AGENTS.md` notes capturing what the code doesn't make obvious.
2. **Engineer the codebase and environment.** Be the engineer the user isn't:
   prioritize the technical initiatives that keep the codebase clean,
   maintainable, and repeatable, and keep setup automated (`just bootstrap` from
   a clean clone). Strict quality gates plus local/CI parity — the same `just
   check` on the same pinned toolchain across the Linux and macOS legs — make
   results repeatable, not "works on my machine."

## Stack and composition

Composed from the create-repo skill's reference pieces:

- **Product shape — `shapes/asdf-plugin.md`.** The deliverable is the `bin/`
  script contract (`list-all`, `latest-stable`, `download`, `install`, `help.*`)
  asdf invokes. The version/stable policy, install-path safety, host-tool
  integration (`asdf plugin test`), and "scripts never call asdf" rule come from
  this shape.
- **Language — `languages/bash.md`.** Pure Bash held to the Bash 3.2 feature set
  for macOS portability, with `shellcheck` + `shfmt` as the enforced lint/format
  gates and `bats` for unit tests. The host-tool integration is the e2e tier.
- **Cross-cutting — `ci.md` (always).** CI runs `just bootstrap` then `just
  check` on `ubuntu-latest` + `macos-latest` and proves the real end-user
  install path with `asdf-vm/actions/plugin-test`. Branch-protection and
  squash-merge model recorded under "Commits and releases".
- **Cross-cutting — `releasing.md`.** Conventional Commits → semantic-release
  cuts plugin versions automatically on push to `main`.

Excluded, with reason:

- **The plugin does *not* reimplement download/checksum/platform logic** (the
  pattern `shapes/asdf-plugin.md` describes for upstreams without an installer).
  llmlint ships a robust `scripts/install.sh`; wrapping it is strictly less code
  to maintain and stays correct as upstream evolves. So there is no
  asset-name templating, no target-triple table, and no checksum helper here —
  those are upstream's job. This plugin only enumerates versions and delegates.
- **`shapes/cli.md`** — the installed `llmlint` binary is a CLI, but it is
  *upstream's* product, not this repo's; this repo ships the plugin that
  installs it.
- **`monorepo.md`** — single plugin, single language, one deployable.
- **The live/integration and benchmark tiers from `ci.md`** — no credentialed
  external service beyond the public GitHub releases API (covered by `asdf
  plugin test`), and shell glue is not performance-sensitive.

## Architecture

- `bin/` — the asdf plugin scripts; each is an entry point asdf calls directly.
- `lib/utils.bash` — shared constants and functions sourced by `bin/`. Sourcing
  has no side effects; all network access lives in functions the caller invokes.
- `test/` — Bats unit tests plus `test_helper.bash`.
- `justfile` — the task runner and quality gate.
- `.github/workflows/` — `ci.yml` (Linux + macOS quality and integration),
  `commitlint.yml` (Conventional Commit enforcement on PRs), `release.yml`
  (automated releases on push to `main`).

The plugin runtime is pure shell. The only Node here is dev-only tooling for
release automation and commit linting (`package.json`, the lockfile,
`.releaserc.json`, `.commitlintrc.json`); it is never required to use the plugin,
and the package is private (never published to npm).

## asdf plugin script contract

- `bin/list-all` (required) prints all installable versions on one line, space
  separated, oldest first and newest last.
- `bin/download` (required) fetches the upstream installer, runs it to produce
  the verified binary, and leaves only that binary in `ASDF_DOWNLOAD_PATH`. On
  failure it leaves nothing there.
- `bin/install` (required) installs into `ASDF_INSTALL_PATH` and nowhere else
  (temp files excepted and cleaned up).
- `bin/latest-stable` prints exactly one stable version and accepts an optional
  series query; it exits nonzero when nothing matches.
- `bin/help.*` print human-readable help; asdf adds its own headings.
- Plugin scripts read asdf-provided variables (`ASDF_INSTALL_TYPE`,
  `ASDF_INSTALL_VERSION`, `ASDF_INSTALL_PATH`, `ASDF_DOWNLOAD_PATH`).
- Plugin scripts must never invoke `asdf` themselves, must not call
  `asdf reshim`, and must not modify shell startup files.

## Wrapping the upstream installer

- `bin/download` obtains `scripts/install.sh` from llmlint (`INSTALLER_URL` in
  `lib/utils.bash`) and runs it as `install.sh --version vX.Y.Z --to <dir>`. The
  installer downloads the matching release asset, verifies its `.sha256`, and
  extracts the binary — so this plugin neither builds asset URLs nor checksums.
- The installer is fetched from `main`, not pinned, so the plugin always uses
  upstream's current logic (the point of wrapping). `LLMLINT_INSTALLER` overrides
  the source with a local path — used by the unit tests (offline) and available
  as an escape hatch / pin.
- The target bindir is prepended to `PATH` when invoking the installer so its
  "directory is not on your PATH" note — meaningless under asdf shims — stays
  silent. Other installer progress (download/verify) is left on stderr; it is
  genuine progress for a network operation.
- Version → tag mapping: installable versions are bare (`0.2.8`); the release
  tag carries a leading `v` (`v0.2.8`). `release_tag` does the mapping.

## Version and stable policy

- The GitHub releases API is the source of truth for installable versions: a
  version is installable only if a published, non-draft, non-pre-release exists
  for it, and only when the tag is strict `MAJOR.MINOR.PATCH` after stripping a
  leading `v`. Drafts, pre-releases, and RCs are excluded from every flow.
- Do not use `sort -V` (absent/inconsistent on macOS/BSD/busybox); versions are
  strict semver, so the per-field numeric `sort_versions` is correct and
  portable.
- `GITHUB_API_TOKEN` (falling back to `GITHUB_TOKEN`) only raises the API rate
  limit and only on API calls; it is never required and never sent with the
  installer fetch or asset downloads. Never commit a token.

## Install-path safety

`bin/install` writes only under `ASDF_INSTALL_PATH`, keeps only the runtime
executable, smoke-tests it with `--version`, and removes its own directory if
that fails so a broken version is never left installed.

## Quality gate

`just check` is the gate: format check, shell lint, workflow lint, unit tests,
and `asdf plugin test`. CI runs the same on Linux and macOS.

- Diagnostics fail or stay silent. Warning-only checks are not part of the gate;
  disable a not-worth-failing check with a documented reason instead.
- Do not mask failures with `|| true`, blanket ignores, or output redirection
  that hides the cause.

## Minimal-output policy

Every gate recipe is quiet on success and prints only actionable output on
failure. Successful runs do not dump test logs or banners. Inspection recipes
(`deps`, `debug-*`) may print freely; they are not part of the gate.

## Testing

Tests are shell-native (Bats) and offline: exercise the pure helpers in `lib/`
against fixtures and temp files, and exercise `bin/download`/`bin/install`
through a fake installer via `LLMLINT_INSTALLER` (never the network). Cover every
shared helper. Real network behaviour is validated by `asdf plugin test`.

### End-to-end (e2e) decision

The e2e tier is `just test-e2e` (→ `plugin-test`), which drives the plugin
through asdf as a user does: `asdf plugin test` clones the committed tree, then
runs a real `list-all` → `download` (fetch + run the upstream installer) →
`install` of an actual release, finishing with the `llmlint --version` smoke
test. For an asdf plugin the host-tool install path *is* the end-to-end journey,
so this is the e2e and it runs inside `just check` and CI — not a second,
parallel suite. It covers the happy path and failure handling (a failed smoke
test removes the install dir; a missing asset / failed installer aborts).

### Coverage decision

There is no line-coverage gate, by deliberate decision (per `bash.md`, shell is
the case most likely to justify dropping it): `kcov`/`bashcov` are coarse and
platform-fragile (`kcov` is effectively Linux-only, so it would not run the
macOS leg) and cannot see the `bin/` scripts, which only execute *inside* asdf.
Coverage is enforced structurally instead: every shared `lib/` helper has direct
bats tests, and the end-to-end install path is proven by `asdf plugin test` on
Linux and macOS in CI. New `lib/` helpers must ship with their own tests — that,
not a `--fail-under` number, is the bar.

## Commits and releases

- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org);
  commitlint enforces this locally (commit-msg hook) and as a required PR check.
- Releases are automated: on push to `main`, semantic-release derives the next
  version from commit types since the last release, tags it, and publishes a
  GitHub Release. `feat` → minor, `fix`/`perf` → patch, a `BREAKING CHANGE:`
  footer → major; other types release nothing. The commit type is the release
  control. Do not hand-tag, hand-edit a version, or add an npm-publish step;
  asdf installs the plugin from the default branch, so tags are human-facing
  versioning only. A changelog is intentionally not committed back (avoids a bot
  push against the protected branch).
- **Merge model.** Squash-merge only, via PR, with auto-merge: the default
  branch is protected (merge commits and rebase-merging disabled, one PR = one
  squash commit whose subject is the PR title). Queue with `gh pr merge --auto
  --squash`. Every gating check is required (`check (ubuntu-latest)`, `check
  (macos-latest)`, `quality`/`plugin-test` splits, `commitlint`), plus linear
  history, conversation resolution, no force-push/deletion; admins may bypass.
  Apply with the create-repo skill's `scripts/setup_github_governance.py`.
- PRs follow `.github/pull_request_template.md` (terse **What** / **Why**); the
  squash body comes from the PR description.

## Keeping the allowlist current

The agent command allowlist lives in `.claude/settings.json`; the tool enforces
it. Keep it current: when a new routine command joins the workflow, add it
rather than re-approving each session. Keep it narrow — prefer allowlists, leave
dangerous operations out unless genuinely required.

## Documentation, comments, and AGENTS.md files

Write for future maintainers, not as a narrative of how the repo came to be.
Comment only the non-obvious: portability traps, upstream quirks, surprising
constraints — never obvious shell syntax. Encode durable constraints in the
nearest `AGENTS.md`; keep them minimal and high-signal. Nested `AGENTS.md`
(`bin/`, `lib/`, `test/`) hold only constraints specific to their subtree.

## After the main task: refine and hand off

After the user's task, act on the two standing goals: propose materially-helpful
follow-ups (a script for a step done by hand, an `AGENTS.md` note for a gotcha, a
test/fixture that improves visibility), each with its likely impact. Skip
busywork; if nothing helps, say so.
