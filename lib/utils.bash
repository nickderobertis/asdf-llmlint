# shellcheck shell=bash
#
# Shared helpers for the asdf-llmlint plugin scripts.
#
# Sourced by bin/list-all, bin/latest-stable, bin/download and bin/install.
# Sourcing this file has no side effects: it only defines constants and
# functions. All network access happens inside functions the caller invokes
# explicitly, never at source time.
#
# Design: this plugin WRAPS upstream's installer (scripts/install.sh) rather
# than reimplementing the download. Platform detection, asset naming, the
# download itself, and SHA-256 verification all live in that upstream script;
# here we only enumerate versions and shell out to the installer. So there is no
# target-triple table, asset-name template, or checksum helper in this file —
# that is deliberate (see AGENTS.md "Wrapping the upstream installer").
#
# Bash is required because these helpers use arrays and `local`. The features
# used stay within the Bash 3.2 baseline that ships on macOS so a single set of
# scripts runs unmodified on both Linux and macOS.

# The managed command and the upstream project that publishes its binaries.
TOOL_NAME="llmlint"
GH_OWNER="nickderobertis"
GH_REPO_NAME="llmlint"
GH_API="https://api.github.com/repos/${GH_OWNER}/${GH_REPO_NAME}"

# Upstream's installer, which this plugin wraps. Fetched from the default branch
# (not pinned) so the plugin always runs upstream's current install logic — the
# whole point of wrapping. Override with LLMLINT_INSTALLER (a path to a local
# installer script) to test offline or to pin a copy.
INSTALLER_URL="https://raw.githubusercontent.com/${GH_OWNER}/${GH_REPO_NAME}/main/scripts/install.sh"

# Print a concise, actionable error to stderr and exit nonzero.
fail() {
  printf 'asdf-%s: %s\n' "$TOOL_NAME" "$*" >&2
  exit 1
}

# Resolve the GitHub API token from two candidate values, preferring the first.
# GITHUB_API_TOKEN takes precedence; GITHUB_TOKEN (commonly provided by CI and
# local tooling) is honoured as a fallback. Pure: reads only its arguments and
# prints the effective token, which may be empty.
resolve_github_token() {
  printf '%s' "${1:-${2:-}}"
}

# curl against the GitHub REST API.
#
# A token is used only when available, purely to raise the anonymous rate limit;
# it is never required for public use. The token is attached here and only here.
# The installer fetch (download_file) and upstream's own asset downloads
# deliberately omit it: those URLs redirect to a separate CDN host where a
# forwarded Authorization header would be useless and risk leaking the token.
gh_api_curl() {
  local token
  token=$(resolve_github_token "${GITHUB_API_TOKEN:-}" "${GITHUB_TOKEN:-}")
  if [ -n "$token" ]; then
    curl --fail --silent --show-error --location --retry 3 --retry-delay 1 \
      -H "Accept: application/vnd.github+json" \
      -H "Authorization: token ${token}" "$@"
  else
    curl --fail --silent --show-error --location --retry 3 --retry-delay 1 \
      -H "Accept: application/vnd.github+json" "$@"
  fi
}

# Download a public URL to a destination path. No credentials are sent, so the
# header is not forwarded when GitHub redirects to its asset/raw CDN.
#   download_file <url> <dest>
download_file() {
  local url=$1 dest=$2
  curl --fail --silent --show-error --location --retry 3 --retry-delay 1 \
    -o "$dest" "$url"
}

# Extract installable stable versions from a GitHub releases API JSON array.
#
# Pure I/O boundary: reads the JSON on stdin and writes versions on stdout, so
# the version/pre-release policy is unit-tested against fixtures with no network.
# A version is installable only if a published, non-draft, non-pre-release
# release exists for it, and only when the tag is strict MAJOR.MINOR.PATCH after
# stripping a leading "v". Pre-releases and release candidates are excluded from
# every flow by design; see README "Version policy".
filter_release_versions() {
  jq -r '
    .[]
    | select(.draft == false and .prerelease == false)
    | .tag_name
    | ltrimstr("v")
    | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))
  '
}

# Print every installable stable version, one per line, in upstream order.
# The GitHub releases API is the source of truth; pages are followed until a
# short page indicates the end.
list_all_versions() {
  local page=1 body count
  while :; do
    body=$(gh_api_curl "${GH_API}/releases?per_page=100&page=${page}") ||
      fail "could not fetch releases from GitHub (set GITHUB_API_TOKEN if you are being rate limited)"
    count=$(printf '%s' "$body" | jq 'length')
    [ "$count" -gt 0 ] || break
    printf '%s' "$body" | filter_release_versions
    # A short final page means there are no further releases to fetch.
    [ "$count" -lt 100 ] && break
    page=$((page + 1))
  done
}

# Pick the newest version matching an optional query prefix from an ascending,
# newline-separated list read on stdin. Pure; empty output means no match.
# The query matches a whole version or a major / major.minor series, so "0.1"
# selects 0.1.x but not 0.10.x.
latest_matching() {
  local query=$1 latest="" version
  while IFS= read -r version; do
    [ -n "$version" ] || continue
    if [ -n "$query" ]; then
      case "$version" in
        "$query" | "$query".*) ;; # within the requested series
        *) continue ;;
      esac
    fi
    latest=$version # ascending input, so the last kept line is the newest
  done
  printf '%s' "$latest"
}

# Sort dotted MAJOR.MINOR.PATCH versions ascending (oldest first, newest last).
#
# `sort -V` is intentionally avoided: it is absent or behaves differently on
# macOS/BSD and busybox. list_all_versions yields only strict numeric semver, so
# a per-field numeric sort is correct, portable and simpler than the alternatives.
sort_versions() {
  LC_ALL=C sort -t. -k1,1n -k2,2n -k3,3n
}

# Map an installable version (bare, e.g. 0.2.8) to its upstream release tag
# (v-prefixed, e.g. v0.2.8). Idempotent: a value already carrying a leading "v"
# is not doubled. Pure (string in, string out).
release_tag() {
  printf 'v%s' "${1#v}"
}

# Print the installer source to use: a caller-provided LLMLINT_INSTALLER if set
# (a local path, used by tests and as a pin/escape hatch), otherwise the
# upstream URL. Pure; does no I/O.
installer_source() {
  printf '%s' "${LLMLINT_INSTALLER:-$INSTALLER_URL}"
}

# Make upstream's installer available at <dest> and print the path to run.
# Uses a local LLMLINT_INSTALLER directly when set; otherwise downloads the
# upstream URL to <dest>. The only network step in the install path that this
# plugin performs itself (the asset download is upstream's installer's job).
#   obtain_installer <dest>
obtain_installer() {
  local dest=$1 source
  source=$(installer_source)
  case "$source" in
    /* | ./* | ../*)
      [ -f "$source" ] ||
        fail "LLMLINT_INSTALLER is set but not a readable file: $source"
      printf '%s' "$source"
      ;;
    *)
      download_file "$source" "$dest" ||
        fail "could not download the llmlint installer from $source"
      printf '%s' "$dest"
      ;;
  esac
}

# Run upstream's installer to place the llmlint executable into <bindir> for
# <version>. The installer downloads the matching release asset, verifies its
# SHA-256, and extracts the binary — this plugin does none of that itself.
#
# <bindir> is prepended to PATH for the installer's subprocess so its "directory
# is not on your PATH" note (irrelevant under asdf shims) stays silent; the
# parent PATH is unaffected. Run with `sh` to match upstream's POSIX shebang and
# the documented `curl ... | sh` install method, without depending on an exec
# bit on the fetched file.
#   run_installer <installer_path> <version> <bindir>
run_installer() {
  local installer=$1 version=$2 bindir=$3
  mkdir -p "$bindir"
  PATH="${bindir}:${PATH}" sh "$installer" \
    --version "$(release_tag "$version")" --to "$bindir"
}
