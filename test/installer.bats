#!/usr/bin/env bats
#
# The installer-wrapping helpers: which installer source is chosen, obtaining a
# local installer, and running it to place the binary. A stand-in installer
# keeps these offline; the real fetch + asset download is covered by `asdf
# plugin test`.

load test_helper

@test "installer_source defaults to the upstream URL" {
  unset LLMLINT_INSTALLER
  run installer_source
  [ "$output" = "$INSTALLER_URL" ]
  [[ "$output" == https://raw.githubusercontent.com/nickderobertis/llmlint/* ]]
}

@test "installer_source honours a local LLMLINT_INSTALLER override" {
  LLMLINT_INSTALLER=/tmp/my-installer.sh run installer_source
  [ "$output" = "/tmp/my-installer.sh" ]
}

@test "obtain_installer returns a local installer path as-is" {
  local fake="$BATS_TEST_TMPDIR/install.sh"
  make_fake_installer "$fake"
  LLMLINT_INSTALLER="$fake" run obtain_installer "$BATS_TEST_TMPDIR/unused"
  [ "$status" -eq 0 ]
  [ "$output" = "$fake" ]
  # A local override must not be re-downloaded to the destination.
  [ ! -e "$BATS_TEST_TMPDIR/unused" ]
}

@test "obtain_installer fails clearly when the local override is missing" {
  LLMLINT_INSTALLER="$BATS_TEST_TMPDIR/nope.sh" run obtain_installer "$BATS_TEST_TMPDIR/unused"
  [ "$status" -ne 0 ]
  [[ "$output" == "asdf-llmlint: "* ]]
  [[ "$output" == *"not a readable file"* ]]
}

@test "run_installer places the executable and passes the v-prefixed tag" {
  local fake="$BATS_TEST_TMPDIR/install.sh" bindir="$BATS_TEST_TMPDIR/bin"
  make_fake_installer "$fake"
  run run_installer "$fake" 0.2.8 "$bindir"
  [ "$status" -eq 0 ]
  [ -x "$bindir/llmlint" ]
  # The fake records the --version it received; the bare 0.2.8 must arrive as v0.2.8.
  [ "$(cat "$bindir/.version")" = "v0.2.8" ]
}

@test "run_installer prepends the bindir to PATH so the installer's PATH note stays silent" {
  local fake="$BATS_TEST_TMPDIR/install.sh" bindir="$BATS_TEST_TMPDIR/bin"
  make_fake_installer "$fake"
  run run_installer "$fake" 0.2.8 "$bindir"
  [ "$status" -eq 0 ]
  # The fake drops .path-ok only when its --to dir was on PATH while it ran.
  [ -f "$bindir/.path-ok" ]
}

@test "run_installer propagates an installer failure" {
  local fake="$BATS_TEST_TMPDIR/install.sh" bindir="$BATS_TEST_TMPDIR/bin"
  make_failing_installer "$fake"
  run run_installer "$fake" 0.2.8 "$bindir"
  [ "$status" -ne 0 ]
}
