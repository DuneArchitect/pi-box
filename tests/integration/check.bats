load ../helpers/integration

# Runs bin/release check against the real docker-bake.hcl, so the placeholder
# values and the rules for which image builds on which stay in step with it.
# `buildx bake --print` needs no daemon, so point Docker at a socket that does not exist
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"

setup_file() {
  command -v jq > /dev/null || fail "check tests need jq"
  docker buildx version > /dev/null 2>&1 \
    || fail "check tests need the docker CLI with the buildx plugin"
}

setup() {
  make_head_repo "$BATS_TEST_TMPDIR"
  git -C "$repo" switch -q -c feature
}

# Write a changeset file for the image in a directory, which need not be under images/
# usage: write_changeset_in <image-dir> <filename> <body>
write_changeset_in() {
  mkdir -p "$repo/$1/.changeset"
  printf '%s\n' "$3" > "$repo/$1/.changeset/$2"
}

# Replace the first match of a string in docker-bake.hcl
# usage: edit_bake <old> <new>
edit_bake() {
  local content
  content=$(<"$repo/docker-bake.hcl")
  [[ $content == *"$1"* ]] || fail "docker-bake.hcl does not contain: $1"
  printf '%s\n' "${content/"$1"/"$2"}" > "$repo/docker-bake.hcl"
}

@test "check: the real docker-bake.hcl resolves with the placeholder release variables" {
  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "docker-bake.hcl: image build files use the standardized names" {
  run -0 --separate-stderr docker buildx bake --print
  local bake row image context bake_file descriptor_file source_dockerfile
  bake=$output
  # Base images keep the default Dockerfile name; Kit images are built from their
  # Kit descriptor, which references a <image>.dockerfile source.
  for row in \
    "agent-shell images/agent-shell Dockerfile agent-shell.yaml -" \
    "agent-shell-docker images/agent-shell-docker Dockerfile agent-shell-docker.yaml -" \
    "pi-kit-context extensions/pi-kit-context Dockerfile pi-kit-context.yaml -" \
    "pi images/pi pi.yaml pi.yaml pi.dockerfile" \
    "pi-docker images/pi-docker pi-docker.yaml pi-docker.yaml pi-docker.dockerfile" \
    "crystal-mixin mixins/crystal crystal-mixin.yaml crystal-mixin.yaml crystal-mixin.dockerfile" \
    "github-mixin mixins/github github-mixin.yaml github-mixin.yaml github-mixin.dockerfile" \
    "network-policy-mixin mixins/network-policy network-policy-mixin.yaml network-policy-mixin.yaml -" \
    "python3-mixin mixins/python3 python3-mixin.yaml python3-mixin.yaml python3-mixin.dockerfile" \
    "vim-mixin mixins/vim vim-mixin.yaml vim-mixin.yaml vim-mixin.dockerfile" \
    "creds-openai mixins/credentials/openai creds-openai.yaml creds-openai.yaml -" \
    "creds-openai-account mixins/credentials/openai-account creds-openai-account.yaml creds-openai-account.yaml -" \
    "creds-opencode mixins/credentials/opencode creds-opencode.yaml creds-opencode.yaml -"; do
    read -r image context bake_file descriptor_file source_dockerfile <<< "$row"
    assert_equal "$(jq -r --arg image "$image" '.target[$image].context' <<< "$bake")" "$context"
    assert_equal "$(jq -r --arg image "$image" '.target[$image].dockerfile' <<< "$bake")" "$bake_file"
    [[ -f $repo/$context/$descriptor_file ]] || fail "expected $context/$descriptor_file"
    if [[ $source_dockerfile != - ]]; then
      [[ -f $repo/$context/$source_dockerfile ]] || fail "expected $context/$source_dockerfile"
      grep -Fqx "dockerfile: ./$source_dockerfile" "$repo/$context/$descriptor_file" \
        || fail "expected $context/$descriptor_file to reference ./$source_dockerfile"
    fi
  done
}

@test "Kit descriptors: no kit declares agent-context" {
  local yaml
  for yaml in "$repo"/images/*/*.yaml "$repo"/mixins/*/*.yaml "$repo"/mixins/credentials/*/*.yaml; do
    [[ $(yq -r '[.capabilities[]?.type | select(test("^com.docker.sandbox/agent-context@"))] | length' "$yaml") == 0 ]] \
      || fail "expected ${yaml#"$repo"/} to declare no agent-context"
  done
}

@test "check: every downstream image of agent-shell needs a changeset" {
  printf '# change\n' >> "$repo/images/agent-shell/Dockerfile"
  write_changeset agent-shell change.minor.md "Change agent-shell"
  commit_all "Change agent-shell"

  run -1 --separate-stderr release check

  for image in agent-shell-docker pi pi-docker; do
    assert_error downstream-changeset "$image"
    assert_stderr_contains "bin/release add $image --minor"
  done
}

@test "check: pi and pi-docker need a changeset for a change to pi-kit-context" {
  printf '\n' >> "$repo/extensions/pi-kit-context/index.ts"
  write_changeset_in extensions/pi-kit-context change.minor.md "Change pi-kit-context"
  commit_all "Change pi-kit-context"

  run -1 --separate-stderr release check

  for image in pi pi-docker; do
    assert_error downstream-changeset "$image"
    assert_stderr_contains "bin/release add $image --minor"
  done
  for image in agent-shell agent-shell-docker github-mixin vim-mixin creds-opencode; do
    refute_error "$image"
  done
}

@test "docker-bake.hcl: pi-kit-context is in the base-images group, so Workload Kits can pin to it" {
  run -0 --separate-stderr docker buildx bake --print base-images

  assert_equal "$(jq -r '.target | has("pi-kit-context")' <<< "$output")" true
}

@test "check: a change to one target in docker-bake.hcl is a material change to that image only" {
  edit_bake 'baseImage  = base_image_tag("agent-shell-docker", AGENT_SHELL_DOCKER_DIGEST)' 'baseImage  = base_image_tag("agent-shell-docker", AGENT_SHELL_DOCKER_DIGEST)
    extra      = "1"'
  commit_all "Change pi-docker's target"

  run -1 --separate-stderr release check

  assert_error missing-changeset pi-docker
  for image in agent-shell agent-shell-docker pi; do
    refute_error "$image"
  done
}

@test "check: a change to how a release pins a Base image digest is a material change to the Workload Kits" {
  edit_bake '"${tags(image, "")[0]}@${digest}"' '"${tags(image, "")[1]}@${digest}"'
  commit_all "Pin Base images by version tag"

  run -1 --separate-stderr release check

  assert_error missing-changeset pi
  assert_error missing-changeset pi-docker
  refute_error agent-shell
  refute_error agent-shell-docker
}

@test "check: a change to the release platforms is a material change to every image" {
  edit_bake '["linux/amd64", "linux/arm64"]' '["linux/amd64"]'
  commit_all "Drop arm64"

  run -1 --separate-stderr release check

  assert_mixin_kits_in "$repo"
  images=$(images_in "$repo")
  for image in $images; do
    assert_error missing-changeset "$image"
  done
}

# Append a block to docker-bake.hcl; bake merges a repeated target block into the
# earlier one, so this changes a target without depending on how it is written
# usage: append_bake <hcl>
append_bake() {
  printf '\n%s\n' "$1" >> "$repo/docker-bake.hcl"
}

# bats test_tags=mixin-kits
@test "check: a change to only the github-mixin target in docker-bake.hcl is a material change to github-mixin only" {
  append_bake 'target "github-mixin" {
  labels = {
    "pibox.test.changed" = "1"
  }
}'
  commit_all "Change github-mixin's target"

  run -1 --separate-stderr release check

  assert_error missing-changeset github-mixin
  images=$(images_in "$repo")
  for image in $images; do
    [[ $image == github-mixin ]] || refute_error "$image"
  done
}

# bats test_tags=mixin-kits
@test "check: Mixin Kits are not downstream images of agent-shell" {
  printf '# change\n' >> "$repo/images/agent-shell/Dockerfile"
  write_changeset agent-shell change.minor.md "Change agent-shell"
  commit_all "Change agent-shell"

  run -1 --separate-stderr release check

  for image in agent-shell-docker pi pi-docker; do
    assert_error downstream-changeset "$image"
  done
  assert_mixin_kits_in "$repo"
  refute_error github-mixin
  refute_error creds-openai
  refute_error creds-openai-account
  refute_error creds-opencode
  refute_error vim-mixin
}

# bats test_tags=mixin-kits
@test "check: needs no network, and runs no resolve-args hook, to resolve the GitHub Mixin Kit" {
  local hook_log=$BATS_TEST_TMPDIR/hooks.log curl_log=$BATS_TEST_TMPDIR/curl.log hook
  [[ -f $repo/mixins/github/resolve-args && -x $repo/mixins/github/resolve-args ]] \
    || fail "expected an executable resolve-args hook at mixins/github/resolve-args"
  run -0 --separate-stderr docker buildx bake --print github-mixin
  assert_equal "$(jq -r '.target | has("github-mixin")' <<< "$output")" true
  : > "$hook_log"
  : > "$curl_log"
  # Every hook records that it ran, then fails as it would with api.github.com unreachable
  while IFS= read -r hook; do
    printf '#!/bin/sh\necho "${0%%/resolve-args}" >> %s\nexit 1\n' "$hook_log" > "$hook"
    chmod +x "$hook"
  done < <(find "$repo/images" "$repo/mixins" -name resolve-args -type f)
  # On origin/main too, so the stubbed hooks are not a change on this branch
  commit_and_push_to_main "Stub every resolve-args hook"
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> %s\necho "curl: (6) Could not resolve host: api.github.com" >&2\nexit 6\n' "$curl_log" > "$stub_dir/curl"
  chmod +x "$stub_dir/curl"
  PATH=$stub_dir:$PATH

  run -0 --separate-stderr release check

  assert_no_stderr
  assert_equal "$(<"$hook_log")" ""
  assert_equal "$(<"$curl_log")" ""
}
