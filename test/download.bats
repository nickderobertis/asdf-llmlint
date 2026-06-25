#!/usr/bin/env bats
#
# bin/download behaviour, driven through a stand-in installer (LLMLINT_INSTALLER)
# so it stays offline and architecture-independent. The real installer fetch and
# asset download are exercised by `asdf plugin test`.

load test_helper

setup() {
  DOWNLOAD="$BATS_TEST_TMPDIR/download"
  export ASDF_INSTALL_TYPE=version
  export ASDF_INSTALL_VERSION=0.2.8
  export ASDF_DOWNLOAD_PATH="$DOWNLOAD"
}

@test "download harvests only the executable into the download path" {
  local fake="$BATS_TEST_TMPDIR/install.sh"
  make_fake_installer "$fake"
  LLMLINT_INSTALLER="$fake" run "$PLUGIN_DIR/bin/download"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -x "$DOWNLOAD/llmlint" ]
  # Only the binary is harvested; the installer's scratch markers do not leak in.
  [ ! -e "$DOWNLOAD/.version" ]
  [ ! -e "$DOWNLOAD/.path-ok" ]
}

@test "download leaves nothing behind when the installer fails" {
  local fake="$BATS_TEST_TMPDIR/install.sh"
  make_failing_installer "$fake"
  LLMLINT_INSTALLER="$fake" run "$PLUGIN_DIR/bin/download"
  [ "$status" -ne 0 ]
  # The installer's own stderr may precede it, so match anywhere in the output.
  [[ "$output" == *"asdf-llmlint: "* ]]
  [ ! -e "$DOWNLOAD" ]
}

@test "download fails clearly when the installer produces no binary" {
  local fake="$BATS_TEST_TMPDIR/install.sh"
  make_empty_installer "$fake"
  LLMLINT_INSTALLER="$fake" run "$PLUGIN_DIR/bin/download"
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not produce the 'llmlint' executable"* ]]
  [ ! -e "$DOWNLOAD" ]
}

@test "download rejects a non-version install type without touching the network" {
  export ASDF_INSTALL_TYPE=ref ASDF_INSTALL_VERSION=main
  run "$PLUGIN_DIR/bin/download"
  [ "$status" -ne 0 ]
  [[ "$output" == *"only 'version' installs are supported"* ]]
  [ ! -e "$DOWNLOAD" ]
}
