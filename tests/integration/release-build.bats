load ../helpers/integration

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
  write_distinct_mixin_kit_versions
  capture_resolve_args mixins/github "$BATS_FILE_TMPDIR/github-mixin.resolved"
  capture_resolve_args mixins/vim "$BATS_FILE_TMPDIR/vim-mixin.resolved"
  commit_and_push "Capture the upstream releases the Mixin Kits resolve"

  BUILD_DATE_BEFORE=$(date -u +%Y%m%d)
  build_showing_steps "$BATS_FILE_TMPDIR" build --release
  BUILD_DATE_AFTER=$(date -u +%Y%m%d)
  export BUILD_DATE_BEFORE BUILD_DATE_AFTER
}

teardown_file() {
  if owns_tags; then
    local tags
    tags=$(published_tags && local_build_tags)
    remove_tags $tags
  fi
}

setup() {
  cd "$repo"
}

released_images() {
  pibox_images_in "$repo"
}

@test "build --release: tags every image with its name, its version, and a snapshot tag" {
  images=$(released_images)
  for image in $images; do
    version=$(version_in "$repo" "$image")
    assert_image_exists "$PIBOX_REPOSITORY:$image"
    assert_image_exists "$PIBOX_REPOSITORY:${image}_$version"
    image_exists "$PIBOX_REPOSITORY:${image}_${version}_$BUILD_DATE_BEFORE" \
      || assert_image_exists "$PIBOX_REPOSITORY:${image}_${version}_$BUILD_DATE_AFTER"
  done
}

@test "build --release: every image is built for linux/amd64 and linux/arm64" {
  images=$(released_images)
  for image in $images; do
    run -0 docker image ls --tree "$PIBOX_REPOSITORY:$image"
    assert_output --partial linux/amd64
    assert_output --partial linux/arm64
  done
}

@test "build --release: every platform of every image has an attestation" {
  images=$(released_images)
  for image in $images; do
    image_manifests "$PIBOX_REPOSITORY:$image" | jq -e '
      [.Manifests[] | select(.Kind == "image") | .Descriptor.digest] as $platforms
      | [.Manifests[] | select(.Kind == "attestation") | .AttestationData.For] as $attested
      | ($platforms | length) > 0 and all($platforms[]; . as $digest | any($attested[]; . == $digest))
    ' > /dev/null || fail "expected an attestation for every platform of $PIBOX_REPOSITORY:$image"
  done
}

@test "build --release: pi builds on the agent-shell from the same build, on every platform" {
  for platform in linux/amd64 linux/arm64; do
    assert_builds_on "$PIBOX_REPOSITORY:pi" "$PIBOX_REPOSITORY:agent-shell" "$platform"
  done
}

@test "build --release: pi-docker builds on the agent-shell-docker from the same build, on every platform" {
  for platform in linux/amd64 linux/arm64; do
    assert_builds_on "$PIBOX_REPOSITORY:pi-docker" "$PIBOX_REPOSITORY:agent-shell-docker" "$platform"
  done
}

@test "build --release: labels every image with the commit it was built from and its version" {
  revision=$(head_commit)
  images=$(released_images)
  for image in $images; do
    assert_equal "$(image_label "$PIBOX_REPOSITORY:$image" org.opencontainers.image.revision)" "$revision"
    assert_equal "$(image_label "$PIBOX_REPOSITORY:$image" org.opencontainers.image.version)" "$(version_in "$repo" "$image")"
  done
}

# bats test_tags=mixin-kits
@test "build --release: ends by printing a push command for every published repository" {
  assert_equal "$(tail -n 9 "$BATS_FILE_TMPDIR/stdout")" "docker push -a $PIBOX_REPOSITORY
docker push -a $MIXIN_KIT_NAMESPACE/crystal-mixin
docker push -a $MIXIN_KIT_NAMESPACE/github-mixin
docker push -a $MIXIN_KIT_NAMESPACE/network-policy-mixin
docker push -a $MIXIN_KIT_NAMESPACE/python3-mixin
docker push -a $MIXIN_KIT_NAMESPACE/vim-mixin
docker push -a $MIXIN_KIT_NAMESPACE/creds-openai-account
docker push -a $MIXIN_KIT_NAMESPACE/creds-openai
docker push -a $MIXIN_KIT_NAMESPACE/creds-opencode"
}

@test "build --release: refuses while dunearchitect/pi-box tags exist locally" {
  run -1 --separate-stderr release build --release

  assert_error local-tags-exist "$PIBOX_REPOSITORY"
  assert_stderr_contains "docker image rm $PIBOX_REPOSITORY:"
}

# usage: snapshot_date_of <repository:version>
# prints: the snapshot date this build tagged, whichever side of midnight it ran
snapshot_date_of() {
  if image_exists "$1_$BUILD_DATE_BEFORE"; then
    printf '%s\n' "$BUILD_DATE_BEFORE"
  else
    printf '%s\n' "$BUILD_DATE_AFTER"
  fi
}

# bats test_tags=mixin-kits
@test "build --release: tags each Mixin Kit in its own repository as latest, its version, and a snapshot tag" {
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    version=$(version_in "$repo" "$image")
    repository=$MIXIN_KIT_NAMESPACE/$image
    snapshot=${version}_$(snapshot_date_of "$repository:$version")

    assert_equal "$(docker image ls --format '{{.Tag}}' "$repository" | LC_ALL=C sort)" "$(printf '%s\n' latest "$version" "$snapshot" | LC_ALL=C sort)"
    run -0 pibox_tags
    refute_line --regexp "^$PIBOX_REPOSITORY:${image}(_.*)?$"
  done
}

# bats test_tags=mixin-kits
@test "build --release: every Mixin Kit is built for linux/amd64 and linux/arm64" {
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    run -0 docker image ls --tree "$MIXIN_KIT_NAMESPACE/$image"
    assert_output --partial linux/amd64
    assert_output --partial linux/arm64
  done
}

# bats test_tags=mixin-kits
@test "build --release: every platform of every Mixin Kit has an attestation" {
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    image_manifests "$MIXIN_KIT_NAMESPACE/$image" | jq -e '
      [.Manifests[] | select(.Kind == "image") | .Descriptor.digest] as $platforms
      | [.Manifests[] | select(.Kind == "attestation") | .AttestationData.For] as $attested
      | ($platforms | length) > 0 and all($platforms[]; . as $digest | any($attested[]; . == $digest))
    ' > /dev/null || fail "expected an attestation for every platform of $MIXIN_KIT_NAMESPACE/$image"
  done
}

# bats test_tags=mixin-kits
@test "build --release: every platform of every Mixin Kit carries its descriptor annotation" {
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    for platform in linux/amd64 linux/arm64; do
      descriptor=$(platform_annotation "$MIXIN_KIT_NAMESPACE/$image" "$platform" vnd.docker.sandbox.kit.descriptor)
      [[ -n $descriptor ]] || fail "expected a vnd.docker.sandbox.kit.descriptor annotation on $MIXIN_KIT_NAMESPACE/$image for $platform"
    done
  done
}

# bats test_tags=mixin-kits
@test "build --release: annotates every platform of every Mixin Kit with the commit it was built from and its version" {
  revision=$(head_commit)
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    for platform in linux/amd64 linux/arm64; do
      assert_equal "$(platform_annotation "$MIXIN_KIT_NAMESPACE/$image" "$platform" org.opencontainers.image.revision)" "$revision"
      assert_equal "$(platform_annotation "$MIXIN_KIT_NAMESPACE/$image" "$platform" org.opencontainers.image.version)" "$(version_in "$repo" "$image")"
    done
  done
}

# bats test_tags=mixin-kits
@test "build --release: both platforms of github-mixin carry the gh release resolve-args printed" {
  gh_version=$(resolved_arg "$BATS_FILE_TMPDIR/github-mixin.resolved" GH_VERSION)
  [[ -n $gh_version ]] || fail "expected resolve-args to print GH_VERSION"

  for platform in linux/amd64 linux/arm64; do
    assert_equal "$(image_gh_version "$MIXIN_KIT_NAMESPACE/github-mixin" "$platform")" "$gh_version"
    run -0 jq -r '.provides[]' <<< "$(platform_annotation "$MIXIN_KIT_NAMESPACE/github-mixin" "$platform" vnd.docker.sandbox.kit.descriptor)"
    assert_line "gh@$gh_version"
  done
}

# bats test_tags=mixin-kits
@test "build --release: Vim and fzf provide the resolved stable versions on both platforms" {
  local vim_version fzf_version descriptor platform
  vim_version=$(resolved_arg "$BATS_FILE_TMPDIR/vim-mixin.resolved" VIM_VERSION)
  fzf_version=$(resolved_arg "$BATS_FILE_TMPDIR/vim-mixin.resolved" FZF_VERSION)
  [[ -n $vim_version && -n $fzf_version ]] || fail "expected resolve-args to print Vim and fzf versions"

  for platform in linux/amd64 linux/arm64; do
    descriptor=$(platform_annotation "$MIXIN_KIT_NAMESPACE/vim-mixin" "$platform" vnd.docker.sandbox.kit.descriptor)
    run -0 jq -r '.provides[]' <<< "$descriptor"
    assert_output "vim@$vim_version
fzf@$fzf_version"
  done
}
