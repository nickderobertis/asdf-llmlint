# asdf-llmlint

[![CI](https://github.com/nickderobertis/asdf-llmlint/actions/workflows/ci.yml/badge.svg)](https://github.com/nickderobertis/asdf-llmlint/actions/workflows/ci.yml)

An [asdf](https://asdf-vm.com) plugin for [**llmlint**](https://github.com/nickderobertis/llmlint) —
an LLM-as-judge linter that enforces code-quality rules deterministic linters
cannot express.

The plugin installs the prebuilt `llmlint` release binaries and exposes the
`llmlint` command as an asdf shim. It does this by **wrapping upstream's own
installer** (`scripts/install.sh`): the plugin fetches that script and runs it,
so platform detection, asset selection, download, and SHA-256 verification are
upstream's responsibility and stay correct as upstream evolves — this plugin
only enumerates versions and delegates the install.

## Supported platforms

| OS | Architectures |
| --- | --- |
| Linux | `x86_64` (amd64), `aarch64` (arm64) |
| macOS | `x86_64` (Intel), `arm64` (Apple Silicon) |

Windows is **not supported** through asdf: asdf does not target it. Upstream does
publish a Windows binary — install it with `cargo install llmlint --locked` or
the upstream installer under Git Bash/MSYS/WSL instead.

## Dependencies

The plugin and the upstream installer it wraps shell out to a small, explicit set
of tools, all standard on a typical developer machine: `bash`, `curl` (or
`wget`), `tar`, `jq` (for listing versions), and a SHA-256 utility (`sha256sum`
on Linux, `shasum` on macOS). There is nothing to build — releases are prebuilt
binaries.

## Install

Add the plugin by URL:

```sh
asdf plugin add llmlint https://github.com/nickderobertis/asdf-llmlint
```

### Latest version

```sh
asdf install llmlint latest
asdf set llmlint latest
```

### A specific version

```sh
asdf list all llmlint
asdf install llmlint 0.2.8
asdf set llmlint 0.2.8
```

### Verify

```sh
llmlint --version
```

## How it works

`asdf install llmlint <version>` runs two plugin steps:

1. **download** — fetches upstream's `scripts/install.sh` and runs it as
   `install.sh --version v<version> --to <dir>`. The installer downloads the
   matching release asset, verifies its `.sha256`, and extracts the `llmlint`
   binary. The plugin harvests just that binary.
2. **install** — copies the binary into the asdf install path and smoke-tests it
   with `llmlint --version`, rolling back the install if that fails.

Version listing (`asdf list all`, `latest`) reads the GitHub releases API
directly; only the install path goes through the wrapped script.

## Version policy

Only stable releases are installable. Drafts, pre-releases, release candidates,
and any tag that is not a strict `MAJOR.MINOR.PATCH` are excluded from both
`asdf list all` and `latest`. There is no pre-release channel.

## GitHub API token (optional)

Listing versions calls the public GitHub releases API. If you hit the anonymous
rate limit, export a token to raise it:

```sh
export GITHUB_API_TOKEN=<your token>   # any token with public read access
```

`GITHUB_TOKEN` is honoured as a fallback (handy in CI, where it is provided
automatically), with `GITHUB_API_TOKEN` taking precedence. A token is never
required for normal use, and it is never sent when fetching the installer or
downloading release binaries (only when listing versions). See
[`.env.example`](.env.example).

## Advanced: pinning the installer

By default the plugin fetches upstream's installer from the default branch on
each install, so it always uses upstream's current logic. To run a local,
reviewed copy instead — for an offline install or to pin a known-good installer
— set `LLMLINT_INSTALLER` to its path before installing:

```sh
LLMLINT_INSTALLER=/path/to/install.sh asdf install llmlint 0.2.8
```

## Troubleshooting

- **Unsupported platform** — the wrapped installer aborts with
  `unsupported operating system` / `unsupported architecture` when upstream
  publishes no binary for your host. Only Linux and macOS on `x86_64`/`aarch64`
  are supported through asdf.
- **Upstream rate limiting** — `could not fetch releases from GitHub` usually
  means the anonymous API rate limit was hit while listing versions. Set
  `GITHUB_API_TOKEN` (above) and retry.
- **Checksum mismatch** — the wrapped installer aborts on a checksum mismatch
  (`checksum mismatch …`); nothing is installed. It is most often a truncated or
  corrupted download — clear any proxy cache and retry.
- **Installer failed for version …** — the release tag has no asset for your
  platform, or the installer could not be fetched. Confirm the version exists on
  the [releases page](https://github.com/nickderobertis/llmlint/releases) and
  that `raw.githubusercontent.com` is reachable.
- **Command not found / stale shim** — after installing or switching versions,
  ensure asdf is on your `PATH` and run `asdf reshim llmlint`. Confirm the active
  version with `asdf current llmlint`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full workflow. In short:

1. Install [asdf](https://asdf-vm.com).
2. From the repo root, install the pinned dev tools (this adds the required
   asdf plugins for you):

   ```sh
   just bootstrap
   ```

   `just bootstrap` runs `asdf install` (which includes Node, used by the
   release and commit-lint tooling) and then `npm ci`.
3. Optionally `direnv allow` to auto-load a local `.env` (see `.envrc`).
4. Run the full quality gate:

   ```sh
   just check
   ```

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org)
(enforced by commitlint), and releases are cut automatically by semantic-release
when commits land on `main`. See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

### Daily development

```sh
just format        # format shell scripts
just lint          # shellcheck
just test          # unit tests (Bats)
just plugin-test   # asdf plugin test against the committed tree
just check         # the full gate: format-check, lint, actionlint, test, plugin-test
```

### Permissions allowlist

The repository ships a conservative tool allowlist under `.claude/` for agentic
development environments. It permits the `just` recipes above plus a few narrow
direct commands (the dev tools, scoped `git` state commands, read-only
inspection). It contains no broad shell rules and no deny list. Prefer running
work through `just` recipes so the allowlist stays small.
