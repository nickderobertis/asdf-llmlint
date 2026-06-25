# shellcheck shell=bash
#
# Common setup for the bats suite: locate the plugin root and load the shared
# library so its functions can be exercised directly. BATS_TEST_DIRNAME is the
# directory of the .bats file being run.
PLUGIN_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
export PLUGIN_DIR

# shellcheck source=lib/utils.bash
source "$PLUGIN_DIR/lib/utils.bash"

# Write a stand-in for upstream's installer to <path>. It mimics the real
# install.sh interface (--version <tag> --to <dir>) without any network: it
# writes a fake llmlint executable into the target dir, plus two markers used by
# tests — `.version` (the tag it was handed, to assert the v-prefix mapping) and
# `.path-ok` (present only if the target dir was on PATH when it ran, to assert
# run_installer prepends the bindir).
make_fake_installer() {
  local path=$1
  cat >"$path" <<'SH'
#!/bin/sh
set -eu
version=""
to=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) version="$2"; shift 2 ;;
    --to) to="$2"; shift 2 ;;
    *) shift ;;
  esac
done
mkdir -p "$to"
printf '%s' "$version" >"$to/.version"
case ":$PATH:" in
  *":$to:"*) : >"$to/.path-ok" ;;
esac
cat >"$to/llmlint" <<'BIN'
#!/bin/sh
[ "${1:-}" = "--version" ] && echo "llmlint test"
BIN
chmod +x "$to/llmlint"
SH
  chmod +x "$path"
}

# A stand-in installer that fails outright (e.g. asset missing for the platform).
make_failing_installer() {
  local path=$1
  cat >"$path" <<'SH'
#!/bin/sh
echo "installer: simulated failure" >&2
exit 1
SH
  chmod +x "$path"
}

# A stand-in installer that succeeds but produces no llmlint executable, to
# exercise the "installer ran but yielded nothing" guard.
make_empty_installer() {
  local path=$1
  cat >"$path" <<'SH'
#!/bin/sh
set -eu
to=""
while [ $# -gt 0 ]; do
  case "$1" in
    --to) to="$2"; shift 2 ;;
    *) shift ;;
  esac
done
mkdir -p "$to"
SH
  chmod +x "$path"
}
