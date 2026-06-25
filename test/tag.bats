#!/usr/bin/env bats
#
# Version → release-tag mapping. Installable versions are bare; upstream release
# tags carry a leading "v".

load test_helper

@test "release_tag adds the leading v to a bare version" {
  run release_tag 0.2.8
  [ "$output" = "v0.2.8" ]
}

@test "release_tag is idempotent for an already-tagged value" {
  run release_tag v0.2.8
  [ "$output" = "v0.2.8" ]
}
