# bats file_tags=mixin-kits
load ../helpers/integration

# Resolves the real docker-bake.hcl as a release would, without building.
# `buildx bake --print` needs no daemon, so point Docker at a socket that does not exist
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"

setup_file() {
  command -v jq > /dev/null || fail "Mixin Kit bake tests need jq"
  docker buildx version > /dev/null 2>&1 \
    || fail "Mixin Kit bake tests need the docker CLI with the buildx plugin"
}

setup() {
  make_head_repo "$BATS_TEST_TMPDIR"
  export_release_variables
}

# Export valid values for every variable a release requires, as bin/release and
# the resolve-args hooks would
# usage: export_release_variables
export_release_variables() {
  local images image variable
  images=$(images_in "$repo")
  for image in $images; do
    case $image in
      pi) variable=PI_KIT_VERSION ;;
      *) variable=$(printf '%s' "$image" | tr 'a-z-' 'A-Z_')_VERSION ;;
    esac
    export "$variable=0.1.0" # e.g. GITHUB_MIXIN_VERSION=0.1.0
  done
  export GITHUB_MIXIN_VERSION=0.3.0 CREDS_OPENCODE_VERSION=0.2.0
  export CREDS_OPENAI_VERSION=0.4.0 CREDS_OPENAI_ACCOUNT_VERSION=0.5.0
  export NETWORK_POLICY_MIXIN_VERSION=0.6.0
  export CUT_RELEASE=true PI_VERSION=3.1.4 SNAPSHOT_DATE=20261201 GIT_SHA=test
  export GH_VERSION=2.107.0
  GH_SHA256_AMD64=$(printf '%064d' 1)
  GH_SHA256_ARM64=$(printf '%064d' 2)
  export GH_SHA256_AMD64 GH_SHA256_ARM64
  export VIM_VERSION=9.2.1509 VIM_SHA256=$(printf '%064d' 4)
  export FZF_VERSION=0.75.0 FZF_SHA256_AMD64=$(printf '%064d' 5) FZF_SHA256_ARM64=$(printf '%064d' 6)
  export CRYSTAL_VERSION=1.23.0 CRYSTAL_PACKAGE_REVISION=2
  export CRYSTAL_SHA256_AMD64=$(printf '%064d' 7) CRYSTAL_SHA256_ARM64=$(printf '%064d' 8)
  export PYTHON3_VERSION=3.15.3 PYTHON3_BUILD_TAG=20261215
  export PYTHON3_SHA256_AMD64=$(printf '%064d' 9) PYTHON3_SHA256_ARM64=$(printf '%064d' 10)
}

# usage: bake_tags <bake-json> <target>
# prints: the target's tags, sorted, one per line
bake_tags() {
  jq -r --arg target "$2" '.target[$target].tags[]' <<< "$1" | LC_ALL=C sort
}

exported_version() {
  local variable
  case $1 in
    pi) variable=PI_KIT_VERSION ;;
    *) variable=$(printf '%s' "$1" | tr 'a-z-' 'A-Z_')_VERSION ;;
  esac
  printf '%s\n' "${!variable}"
}

@test "docker-bake.hcl: vim-mixin receives resolved latest stable Vim and fzf inputs" {
  run -0 --separate-stderr docker buildx bake --print vim-mixin

  assert_equal "$(jq -r '.target["vim-mixin"].context' <<< "$output")" mixins/vim
  assert_equal "$(jq -r '.target["vim-mixin"].dockerfile' <<< "$output")" vim-mixin.yaml
  assert_equal "$(jq -r '.target["vim-mixin"].args.vimVersion' <<< "$output")" "$VIM_VERSION"
  assert_equal "$(jq -r '.target["vim-mixin"].args.vimCommit' <<< "$output")" null
  assert_equal "$(jq -r '.target["vim-mixin"].args.vimSha256' <<< "$output")" "$VIM_SHA256"
  assert_equal "$(jq -r '.target["vim-mixin"].args.fzfVersion' <<< "$output")" "$FZF_VERSION"
  assert_equal "$(jq -r '.target["vim-mixin"].args.fzfSha256Amd64' <<< "$output")" "$FZF_SHA256_AMD64"
  assert_equal "$(jq -r '.target["vim-mixin"].args.fzfSha256Arm64' <<< "$output")" "$FZF_SHA256_ARM64"
  assert_equal "$(jq -r '.target["vim-mixin"].tags[0]' <<< "$output")" dunearchitect/vim-mixin:latest
  assert_equal "$(jq -r '.target["vim-mixin"].tags[1]' <<< "$output")" dunearchitect/vim-mixin:0.1.0
}

@test "docker-bake.hcl: crystal-mixin receives the resolved Crystal version and archives" {
  run -0 --separate-stderr docker buildx bake --print crystal-mixin

  assert_equal "$(jq -r '.target["crystal-mixin"].args.crystalVersion' <<< "$output")" "$CRYSTAL_VERSION"
  assert_equal "$(jq -r '.target["crystal-mixin"].args.crystalPackageRevision' <<< "$output")" "$CRYSTAL_PACKAGE_REVISION"
  assert_equal "$(jq -r '.target["crystal-mixin"].args.crystalSha256Amd64' <<< "$output")" "$CRYSTAL_SHA256_AMD64"
  assert_equal "$(jq -r '.target["crystal-mixin"].args.crystalSha256Arm64' <<< "$output")" "$CRYSTAL_SHA256_ARM64"
}

@test "docker-bake.hcl: python3-mixin receives the resolved CPython version and archives" {
  run -0 --separate-stderr docker buildx bake --print python3-mixin

  assert_equal "$(jq -r '.target["python3-mixin"].args.python3Version' <<< "$output")" "$PYTHON3_VERSION"
  assert_equal "$(jq -r '.target["python3-mixin"].args.python3BuildTag' <<< "$output")" "$PYTHON3_BUILD_TAG"
  assert_equal "$(jq -r '.target["python3-mixin"].args.python3Sha256Amd64' <<< "$output")" "$PYTHON3_SHA256_AMD64"
  assert_equal "$(jq -r '.target["python3-mixin"].args.python3Sha256Arm64' <<< "$output")" "$PYTHON3_SHA256_ARM64"
  assert_equal "$(jq -c '.target["python3-mixin"].platforms' <<< "$output")" '["linux/amd64","linux/arm64"]'
}

@test "docker-bake.hcl: a release of python3-mixin still requires its resolved CPython version" {
  run --separate-stderr env RELEASE_MIXIN=python3-mixin PYTHON3_VERSION= docker buildx bake --print python3-mixin

  assert_failure
  assert_stderr_contains 'PYTHON3_VERSION must be a stable CPython 3 release version'
}

@test "docker-bake.hcl: a release resolves github-mixin with the gh build args resolve-args prints" {
  run -0 --separate-stderr docker buildx bake --print github-mixin

  assert_equal "$(jq -r '.target["github-mixin"].args.ghVersion' <<< "$output")" 2.107.0
  assert_equal "$(jq -r '.target["github-mixin"].args.ghSha256Amd64' <<< "$output")" "$GH_SHA256_AMD64"
  assert_equal "$(jq -r '.target["github-mixin"].args.ghSha256Arm64' <<< "$output")" "$GH_SHA256_ARM64"
}

@test "docker-bake.hcl: a release requires every resolved vim and fzf build arg" {
  for row in \
    "VIM_VERSION|" "VIM_VERSION|latest" \
    "VIM_SHA256|" "VIM_SHA256|abc123" \
    "FZF_VERSION|" "FZF_VERSION|latest" \
    "FZF_SHA256_AMD64|" "FZF_SHA256_AMD64|abc123" \
    "FZF_SHA256_ARM64|" "FZF_SHA256_ARM64|abc123"; do
    IFS='|' read -r variable value <<< "$row"

    run --separate-stderr env "$variable=$value" docker buildx bake --print vim-mixin
    assert_failure
    assert_stderr_contains "$variable"
  done
}

@test "docker-bake.hcl: a release requires every gh build arg" {
  for row in "GH_VERSION|" "GH_VERSION|latest" \
    "GH_SHA256_AMD64|" "GH_SHA256_AMD64|abc123" \
    "GH_SHA256_ARM64|" "GH_SHA256_ARM64|abc123"; do
    IFS='|' read -r variable value <<< "$row"

    run --separate-stderr env "$variable=$value" docker buildx bake --print github-mixin
    assert_failure
    assert_stderr_contains "$variable"
  done
}

@test "docker-bake.hcl: a release tags each Mixin Kit in its own repository, and not in dunearchitect/pi-box" {
  run -0 --separate-stderr docker buildx bake --print mixin-kits

  assert_mixin_kits_in "$repo"
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    version=$(exported_version "$image")
    assert_equal "$(bake_tags "$output" "$image")" "$MIXIN_KIT_NAMESPACE/$image:$version
$MIXIN_KIT_NAMESPACE/$image:${version}_20261201
$MIXIN_KIT_NAMESPACE/$image:latest"
  done
}

@test "docker-bake.hcl: a release gives each Mixin Kit its own version annotation and no kitVersion arg" {
  run -0 --separate-stderr docker buildx bake --print mixin-kits
  bake=$output

  assert_mixin_kits_in "$repo"
  kits=$(mixin_kits_in "$repo")
  for image in $kits; do
    version=$(exported_version "$image")
    assert_equal "$(jq -r --arg target "$image" '.target[$target].args // {} | has("kitVersion")' <<< "$bake")" false
    run -0 jq -r --arg target "$image" '.target[$target].annotations[]' <<< "$bake"
    assert_line "manifest:org.opencontainers.image.version=$version"
  done
}

@test "docker-bake.hcl: a rebuild of the same release tags a new snapshot and installs the newer gh" {
  run -0 --separate-stderr env SNAPSHOT_DATE=20261101 GH_VERSION=2.106.0 docker buildx bake --print github-mixin
  earlier=$output
  run -0 --separate-stderr env SNAPSHOT_DATE=20261201 GH_VERSION=2.107.0 docker buildx bake --print github-mixin
  later=$output

  # The version tag moves to the new build, beside its own snapshot tag
  run -0 bake_tags "$earlier" github-mixin
  assert_line "$MIXIN_KIT_NAMESPACE/github-mixin:0.3.0"
  assert_line "$MIXIN_KIT_NAMESPACE/github-mixin:0.3.0_20261101"
  run -0 bake_tags "$later" github-mixin
  assert_line "$MIXIN_KIT_NAMESPACE/github-mixin:0.3.0"
  assert_line "$MIXIN_KIT_NAMESPACE/github-mixin:0.3.0_20261201"
  refute_line "$MIXIN_KIT_NAMESPACE/github-mixin:0.3.0_20261101"
  assert_equal "$(jq -r '.target["github-mixin"].args.ghVersion' <<< "$later")" 2.107.0
}
