load ../helpers/integration

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
  write_distinct_mixin_kit_versions
}

setup() {
  cd "$repo"
}

teardown() {
  if owns_tags; then
    local tags
    tags=$(local_build_tags && published_tags)
    remove_tags $tags
  fi
}

# bats test_tags=mixin-kits
@test "build: builds every image under its bare name, without tags in any published repository" {
  assert_mixin_kits_in "$repo"
  build_showing_steps "$BATS_TEST_TMPDIR" build

  images=$(images_in "$repo")
  for image in $images; do
    assert_image_exists "$image"
  done
  assert_equal "$(published_tags)" ""
}

@test "build <image>: builds only the named image" {
  build_showing_steps "$BATS_TEST_TMPDIR" build agent-shell

  assert_image_exists agent-shell
  refute_image_exists agent-shell-docker
  assert_equal "$(pibox_tags)" ""
}

@test "build pi-sbx: the kit image carries its descriptor annotation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx

  assert_image_exists pi-sbx
  run -0 image_annotation_keys pi-sbx
  assert_line vnd.docker.sandbox.kit.descriptor
}

@test "build pi-sbx: the kit image carries its own OCI labels, not agent-shell's" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx

  assert_equal "$(image_label pi-sbx org.opencontainers.image.title)" "pi-sbx"
  assert_equal "$(image_label pi-sbx org.opencontainers.image.description)" "sbx Workload Kit running the Pi coding agent on agent-shell"
  assert_equal "$(image_label pi-sbx org.opencontainers.image.base.name)" "dunearchitect/pi-box:agent-shell"
}

@test "build pi-sbx: the kit image builds on the agent-shell just built, not the published one" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx

  assert_builds_on pi-sbx agent-shell
}

@test "build pi-sbx-docker: the kit image carries its descriptor annotation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  assert_image_exists pi-sbx-docker
  run -0 image_annotation_keys pi-sbx-docker
  assert_line vnd.docker.sandbox.kit.descriptor
}

@test "build pi-sbx-docker: the Kit descriptor requests the in-sandbox Docker Engine" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  run -0 jq -r '.capabilities[].type' <<< "$(image_annotation pi-sbx-docker vnd.docker.sandbox.kit.descriptor)"
  assert_line com.docker.sandbox/dockerd@1
}

@test "build pi-sbx-docker: the Kit descriptor marks dockerd@1 optional and requests privileged@1" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  run -0 jq -r '.capabilities[] | select(.type == "com.docker.sandbox/dockerd@1") | .optional' <<< "$(image_annotation pi-sbx-docker vnd.docker.sandbox.kit.descriptor)"
  assert_output true

  run -0 jq -r '.capabilities[].type' <<< "$(image_annotation pi-sbx-docker vnd.docker.sandbox.kit.descriptor)"
  assert_line com.docker.sandbox/privileged@1
}

@test "build pi-sbx-docker: the kit image asks runtimes without dockerd@1 to start the engine" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  assert_equal "$(image_label pi-sbx-docker com.docker.sandboxes.start-docker)" "true"
}

@test "build pi-sbx-docker: the Kit descriptor allows image pulls from Docker registries, but not pushes" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  run -0 jq -r '
    [.capabilities[] | select(.type == "com.docker.sandbox/network-policy@2")
      | .config.runtime.allow[] | if type == "string" then {hosts: [.]} else . end
      | (.methods // ["any"] | join(",")) as $methods
      | .hosts[] | select(test("(^|[.])docker[.](io|com):|^dhi[.]io:"))
      | "\(.) \($methods)"]
    | sort[]
  ' <<< "$(image_annotation pi-sbx-docker vnd.docker.sandbox.kit.descriptor)"
  assert_output "auth.docker.io:443 GET,HEAD
dhi.io:443 GET,HEAD
production.cloudfront.docker.com:443 GET,HEAD
registry-1.docker.io:443 GET,HEAD"
}

@test "build pi-sbx-docker: the kit image carries its own OCI labels, not agent-shell-docker's" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  assert_equal "$(image_label pi-sbx-docker org.opencontainers.image.title)" "pi-sbx-docker"
  assert_equal "$(image_label pi-sbx-docker org.opencontainers.image.description)" "sbx Workload Kit running the Pi coding agent on agent-shell-docker"
  assert_equal "$(image_label pi-sbx-docker org.opencontainers.image.base.name)" "dunearchitect/pi-box:agent-shell-docker"
}

@test "build pi-sbx-docker: the kit image builds on the agent-shell-docker just built, not the published one" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  assert_builds_on pi-sbx-docker agent-shell-docker
}

# Wrap the GitHub Mixin Kit's resolve-args hook, once per file, so tests can read
# the gh release each build resolved
# usage: capture_github_mixin_args
# sets: github_resolved (the capture file), filled by a first run of the hook if empty
capture_github_mixin_args() {
  github_resolved=$BATS_FILE_TMPDIR/github-mixin.resolved
  [[ -e $repo/mixins/github/resolve-args.real ]] \
    || capture_resolve_args mixins/github "$github_resolved"
  [[ -s $github_resolved ]] || "$repo/mixins/github/resolve-args" > /dev/null
}

# usage: assert_mixin_kit_descriptor <image>
# fails: if the kit image has no descriptor annotation, or it is not a Mixin Kit at the image's VERSION
assert_mixin_kit_descriptor() {
  run -0 image_annotation_keys "$1"
  assert_line vnd.docker.sandbox.kit.descriptor
  local descriptor
  descriptor=$(image_annotation "$1" vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r .kind <<< "$descriptor")" mixin
  assert_equal "$(jq -r .version <<< "$descriptor")" "$(version_in "$repo" "$1")"
}

# bats test_tags=mixin-kits
@test "build github-mixin: the kit image is a Mixin Kit at github-mixin's VERSION" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  assert_image_exists github-mixin
  assert_mixin_kit_descriptor github-mixin
}

# bats test_tags=mixin-kits
@test "build creds-opencode-mixin: the kit image is a Mixin Kit at creds-opencode-mixin's VERSION" {
  build_showing_steps "$BATS_TEST_TMPDIR" build creds-opencode-mixin

  assert_image_exists creds-opencode-mixin
  assert_mixin_kit_descriptor creds-opencode-mixin
}

# bats test_tags=mixin-kits
@test "build github-mixin: the repository stays a kit arg chosen at sandbox creation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  run -0 --separate-stderr docker buildx bake --print github-mixin
  assert_equal "$(jq -r '.target["github-mixin"].args // {} | has("repo")' <<< "$output")" false

  local descriptor
  descriptor=$(image_annotation github-mixin vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r '.args.repo.required' <<< "$descriptor")" true
  assert_equal "$(jq -r '.capabilities[] | select(.type == "com.docker.sandbox/credential@1") | .config.service' <<< "$descriptor")" 'github-${{ kit.args.repo }}'
  # Every other arg is resolved at build time, so only repo is still referenced
  assert_equal "$(jq -r '[.. | strings | scan("\\$\\{\\{ *kit\\.args\\.([A-Za-z0-9_]+)") | .[0]] | unique | .[]' <<< "$descriptor")" repo
}

# bats test_tags=mixin-kits
@test "build github-mixin: /usr/local/bin/gh is the only file added outside the kit's descriptor directory" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  assert_equal "$(image_files github-mixin | grep -v '^usr/share/sandbox/kit/')" usr/local/bin/gh
}

# bats test_tags=mixin-kits
@test "build github-mixin: installs the gh release resolve-args printed, which no source file names" {
  capture_github_mixin_args

  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  local gh_version amd64 arm64 value
  gh_version=$(resolved_arg "$github_resolved" GH_VERSION)
  amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)
  arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)
  [[ -n $gh_version && -n $amd64 && -n $arm64 ]] || fail "expected resolve-args to print GH_VERSION, GH_SHA256_AMD64, and GH_SHA256_ARM64
printed: $(<"$github_resolved")"
  for value in "$gh_version" "$amd64" "$arm64"; do
    run -1 grep -rnF --exclude='*.md' -e "$value" "$repo/mixins/github" "$repo/docker-bake.hcl"
  done
  assert_equal "$(image_gh_version github-mixin)" "$gh_version"
  run -0 jq -r '.provides[]' <<< "$(image_annotation github-mixin vnd.docker.sandbox.kit.descriptor)"
  assert_line "gh@$gh_version"
}

# bats test_tags=mixin-kits
@test "build github-mixin: an archive that does not match its digest fails the build, on each platform" {
  capture_github_mixin_args
  local gh_version amd64 arm64 variable platform
  gh_version=$(resolved_arg "$github_resolved" GH_VERSION)
  amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)
  arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)

  for row in "GH_SHA256_AMD64 linux/amd64" "GH_SHA256_ARM64 linux/arm64"; do
    read -r variable platform <<< "$row"

    # env applies assignments in order, so the wrong digest replaces the resolved one
    run --separate-stderr env \
      "GITHUB_MIXIN_VERSION=$(version_in "$repo" github-mixin)" \
      "GH_VERSION=$gh_version" "GH_SHA256_AMD64=$amd64" "GH_SHA256_ARM64=$arm64" \
      "$variable=$(printf '%064d' 0)" \
      docker buildx bake --progress=plain --load --set "github-mixin.platform=$platform" github-mixin
    assert_failure
    assert_stderr_contains "digest mismatch"
    refute_image_exists github-mixin
  done
}

# bats test_tags=mixin-kits
@test "github.yaml: has no fallback for kitVersion, ghVersion, ghSha256Amd64, or ghSha256Arm64" {
  capture_github_mixin_args
  local args=(
    "kitVersion=$(version_in "$repo" github-mixin)"
    "ghVersion=$(resolved_arg "$github_resolved" GH_VERSION)"
    "ghSha256Amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)"
    "ghSha256Arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)"
  )
  local build=(docker buildx build --progress=plain --load -t github-mixin -f "$repo/mixins/github/github.yaml")

  # With every arg, the descriptor builds, so each failure below is the missing arg
  run -0 --separate-stderr "${build[@]}" "${args[@]/#/--build-arg=}" "$repo/mixins/github"
  remove_tags github-mixin

  local missing arg build_args
  for missing in kitVersion ghVersion ghSha256Amd64 ghSha256Arm64; do
    build_args=()
    for arg in "${args[@]}"; do
      [[ ${arg%%=*} == "$missing" ]] || build_args+=("--build-arg=$arg")
    done

    run --separate-stderr "${build[@]}" "${build_args[@]}" "$repo/mixins/github"
    assert_failure
    grep -E 'ERROR' <<< "$stderr" | grep -qF -- "$missing" \
      || fail "expected an ERROR line naming $missing
stderr: $stderr"
    refute_image_exists github-mixin
  done
}
