# asdf-llmlint task runner.
#
# Policy: every recipe is quiet on success and prints only actionable output on
# failure. `just check` runs the full quality gate. Run `just` with no arguments
# to list recipes.

# Strict bash for every recipe so failures abort and propagate through pipes.
set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

# Suppress command echoing; recipes speak only when something is wrong.
set quiet := true

# Shell scripts ShellCheck analyses. Bats files use a DSL ShellCheck cannot
# parse, so they are excluded here. The help.* scripts are listed via a glob
# because their dotted suffixes are not shell extensions and would be skipped by
# a directory walk.
lint_files := "bin/list-all bin/latest-stable bin/download bin/install bin/help.* lib/*.bash test/*.bash"

# Files shfmt formats: the lint set plus the bats tests (shfmt understands bats).
fmt_files := lint_files + " test/*.bats"

# Plugin name and the command used to validate an install.
plugin := "llmlint"
test_command := "llmlint --version"

# List available recipes.
default:
    just --list

# Install the dev tools pinned in .tool-versions (adds missing asdf plugins
# first), then the Node dev dependencies used for releases and commit linting.
bootstrap:
    #!/usr/bin/env bash
    set -euo pipefail
    command -v asdf >/dev/null || { echo "asdf is required: https://asdf-vm.com" >&2; exit 1; }
    installed="$(asdf plugin list)"
    while read -r tool _rest; do
      [ -n "$tool" ] || continue
      printf '%s\n' "$installed" | grep -qx "$tool" || asdf plugin add "$tool"
    done <.tool-versions
    asdf install
    npm ci

# Upgrade the pinned dev toolchain to the latest stable of each tool, then
# refresh the Node dev dependencies. Bumps every asdf plugin in .tool-versions
# to `asdf latest`, rewrites the pin, installs it, and updates package-lock.json.
# Review and commit the resulting .tool-versions / package-lock.json diff, then
# the full gate this re-runs at the end. This recipe changes only those pins and
# never pushes.
upgrade:
    #!/usr/bin/env bash
    set -euo pipefail
    command -v asdf >/dev/null || { echo "asdf is required: https://asdf-vm.com" >&2; exit 1; }
    installed="$(asdf plugin list)"
    while read -r tool _rest; do
      [ -n "$tool" ] || continue
      printf '%s\n' "$installed" | grep -qx "$tool" || asdf plugin add "$tool"
      latest="$(asdf latest "$tool")"
      asdf install "$tool" "$latest"
      asdf set "$tool" "$latest"
    done <.tool-versions
    npm update --save
    npm install
    just check

# Format shell scripts in place (style comes from .editorconfig).
format:
    shfmt --write {{ fmt_files }}

# Fail if any shell script is not formatted; prints the offending diff.
format-check:
    shfmt --diff {{ fmt_files }}

# Lint shell scripts.
lint:
    shellcheck {{ lint_files }}

# Apply the only safe automated fix (formatting). ShellCheck has no autofixer.
lint-fix:
    shfmt --write {{ fmt_files }}

# Lint GitHub Actions workflows.
actionlint:
    actionlint

# Lint Conventional Commit messages on this branch (commits not yet on main).
commitlint:
    npx --no-install commitlint --from main --to HEAD

# Run the unit suite; quiet on success, full TAP on failure.
test:
    out="$(bats --formatter tap test/ 2>&1)" || { printf '%s\n' "$out" >&2; exit 1; }

# Integration test through asdf against the committed plugin tree. Cloning a
# local path tests the current branch's committed HEAD, so commit before running.
plugin-test:
    #!/usr/bin/env bash
    set -euo pipefail
    # A previous failed run can leave the temporary test plugin registered.
    if asdf plugin list 2>/dev/null | grep -qx "asdf-test-{{ plugin }}"; then
      asdf plugin remove "asdf-test-{{ plugin }}"
    fi
    out="$(asdf plugin test {{ plugin }} "$PWD" "{{ test_command }}" 2>&1)" || { printf '%s\n' "$out" >&2; exit 1; }

# End-to-end test: drive the plugin through asdf exactly as a user would
# (`asdf plugin add` + the plugin's bats harness via `asdf plugin test`),
# installing a real version and smoke-testing the installed binary. This is the
# repo's e2e tier; it runs inside `check`. See AGENTS.md ("Testing").
test-e2e: plugin-test

# Full quality gate: format, lint, workflows, unit tests, then the e2e tier.
check: format-check lint actionlint test test-e2e

# Remove transient formatter backup files.
clean:
    find . -name '*.orig' -type f -delete

# Inspection: resolved dev tool versions.
deps:
    asdf current

# Inspection: the installer source this plugin would run (URL, or a local
# LLMLINT_INSTALLER override if set). Does no I/O.
debug-installer:
    bash -c 'source lib/utils.bash && installer_source && echo'

# Inspection: installable versions as asdf sees them (hits the network).
debug-versions:
    bin/list-all

# Inspection: what semantic-release would release (creates nothing). Needs a
# token, e.g. `GITHUB_TOKEN=$(gh auth token) just debug-release`.
debug-release:
    npx --no-install semantic-release --dry-run --no-ci
