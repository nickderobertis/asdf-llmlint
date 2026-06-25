#!/usr/bin/env bats
#
# bin/install behaviour: where files land, the post-install smoke test and its
# rollback, and the concise failures for a missing artifact or an unsupported
# install type. A stand-in executable keeps these tests architecture-independent;
# the real binary is exercised by `asdf plugin test`.

load test_helper

setup() {
  DOWNLOAD="$BATS_TEST_TMPDIR/download"
  INSTALL="$BATS_TEST_TMPDIR/install"
  mkdir -p "$DOWNLOAD"
  export ASDF_INSTALL_TYPE=version
  export ASDF_INSTALL_VERSION=0.2.8
  export ASDF_INSTALL_PATH="$INSTALL"
  export ASDF_DOWNLOAD_PATH="$DOWNLOAD"
}

# A fake llmlint that answers --version, so install's smoke test passes
# regardless of host architecture.
fake_binary() {
  cat >"$DOWNLOAD/llmlint" <<'SH'
#!/usr/bin/env bash
[ "${1:-}" = "--version" ] && echo "llmlint 0.2.8"
SH
  chmod +x "$DOWNLOAD/llmlint"
}

# A fake llmlint that cannot run (simulates a corrupt or wrong-arch binary).
broken_binary() {
  cat >"$DOWNLOAD/llmlint" <<'SH'
#!/usr/bin/env bash
exit 1
SH
  chmod +x "$DOWNLOAD/llmlint"
}

@test "install places an executable under bin/ and nothing outside install path" {
  fake_binary
  run "$PLUGIN_DIR/bin/install"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -x "$INSTALL/bin/llmlint" ]
}

@test "install rolls back its directory when the smoke test fails" {
  broken_binary
  run "$PLUGIN_DIR/bin/install"
  [ "$status" -ne 0 ]
  [[ "$output" == *"failed to run"* ]]
  [ ! -e "$INSTALL" ]
}

@test "install fails clearly when the downloaded binary is missing" {
  run "$PLUGIN_DIR/bin/install"
  [ "$status" -ne 0 ]
  [[ "$output" == "asdf-llmlint: "* ]]
  [[ "$output" == *"download"* ]]
  [ ! -d "$INSTALL" ]
}

@test "install rejects a non-version install type" {
  fake_binary
  export ASDF_INSTALL_TYPE=ref ASDF_INSTALL_VERSION=main
  run "$PLUGIN_DIR/bin/install"
  [ "$status" -ne 0 ]
  [[ "$output" == *"only 'version' installs are supported"* ]]
}
