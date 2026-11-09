load ../helpers/integration

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
  write_version pibox-test-unlisted 0.1.0
  commit_all "Add an image that docker-bake.hcl does not build"

  BUILD_DATE_BEFORE=$(date -u +%Y%m%d)
  build_showing_steps "$BATS_FILE_TMPDIR" build --release
  BUILD_DATE_AFTER=$(date -u +%Y%m%d)
  export BUILD_DATE_BEFORE BUILD_DATE_AFTER
}

teardown_file() {
  if owns_tags; then
    remove_tags $(pibox_tags) $(local_build_tags)
  fi
}

setup() {
  cd "$repo"
}

released_images() {
  images_in "$repo" | grep -vx pibox-test-unlisted
}

@test "build --release: tags every image with its name, its version, and a Snapshot tag" {
  for image in $(released_images); do
    version=$(<"$repo/$image/VERSION")
    assert_image_exists "$PIBOX_REPOSITORY:$image"
    assert_image_exists "$PIBOX_REPOSITORY:${image}_$version"
    image_exists "$PIBOX_REPOSITORY:${image}_${version}_$BUILD_DATE_BEFORE" \
      || assert_image_exists "$PIBOX_REPOSITORY:${image}_${version}_$BUILD_DATE_AFTER"
  done
}

@test "build --release: every image is built for linux/amd64 and linux/arm64" {
  for image in $(released_images); do
    run -0 docker image ls --tree "$PIBOX_REPOSITORY:$image"
    assert_output --partial linux/amd64
    assert_output --partial linux/arm64
  done
}

@test "build --release: every platform of every image has an attestation" {
  for image in $(released_images); do
    image_manifests "$PIBOX_REPOSITORY:$image" | jq -e '
      [.Manifests[] | select(.Kind == "image") | .Descriptor.digest] as $platforms
      | [.Manifests[] | select(.Kind == "attestation") | .AttestationData.For] as $attested
      | ($platforms | length) > 0 and all($platforms[]; . as $digest | any($attested[]; . == $digest))
    ' > /dev/null || fail "expected an attestation for every platform of $PIBOX_REPOSITORY:$image"
  done
}

@test "build --release: pi-sbx builds on the agent-shell from the same build, on every platform" {
  for platform in linux/amd64 linux/arm64; do
    assert_builds_on "$PIBOX_REPOSITORY:pi-sbx" "$PIBOX_REPOSITORY:agent-shell" "$platform"
  done
}

@test "build --release: labels every image with the commit it was built from and its version" {
  revision=$(head_commit)
  for image in $(released_images); do
    assert_equal "$(image_label "$PIBOX_REPOSITORY:$image" org.opencontainers.image.revision)" "$revision"
    assert_equal "$(image_label "$PIBOX_REPOSITORY:$image" org.opencontainers.image.version)" "$(<"$repo/$image/VERSION")"
  done
}

@test "build --release: ends by printing the push command" {
  assert_equal "$(tail -n 1 "$BATS_FILE_TMPDIR/stdout")" "docker push -a $PIBOX_REPOSITORY"
}

@test "build --release: warns about an image the build did not produce, and still succeeds" {
  [[ $(<"$BATS_FILE_TMPDIR/stderr") == *"pibox-test-unlisted was not built!"* ]] \
    || fail "expected a warning that pibox-test-unlisted was not built"
}

@test "build --release: refuses while dunearchitect/pi-box tags exist locally" {
  run -1 --separate-stderr release build --release

  assert_stderr_contains "require zero $PIBOX_REPOSITORY tags locally"
  assert_stderr_contains "docker image rm $PIBOX_REPOSITORY:"
}
