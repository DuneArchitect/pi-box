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

# Replace the first match of a string in docker-bake.hcl
# usage: edit_bake <old> <new>
edit_bake() {
  local content
  content=$(<"$repo/docker-bake.hcl")
  [[ $content == *"$1"* ]] || fail "docker-bake.hcl does not contain: $1"
  printf '%s\n' "${content/"$1"/"$2"}" > "$repo/docker-bake.hcl"
}

@test "check: the real docker-bake.hcl resolves with the placeholder Release variables" {
  run -0 --separate-stderr release check

  assert_output "Every Material change has a changeset"
}

@test "check: every Downstream image of agent-shell needs a changeset" {
  printf '# change\n' >> "$repo/agent-shell/Dockerfile"
  write_changeset agent-shell change.minor.md "Change agent-shell"
  commit_all "Change agent-shell"

  run -1 --separate-stderr release check

  assert_stderr_contains "agent-shell-docker builds on agent-shell, so it needs a minor or larger changeset"
  assert_stderr_contains "pi-sbx builds on agent-shell, so it needs a minor or larger changeset"
  assert_stderr_contains "pi-sbx-docker builds on agent-shell-docker, so it needs a minor or larger changeset"
}

@test "check: a change to one target in docker-bake.hcl is a Material change to that image only" {
  edit_bake 'kitVersion = PI_SBX_DOCKER_VERSION' 'kitVersion = PI_SBX_DOCKER_VERSION
    extra      = "1"'
  commit_all "Change pi-sbx-docker's target"

  run -1 --separate-stderr release check

  assert_stderr_contains "pi-sbx-docker has a Material change but no changeset"
  [[ $stderr != *"agent-shell"* && $stderr != *"pi-sbx has"* ]]
}

@test "check: a change to how a Release pins a Base image digest is a Material change to the Workload Kits" {
  edit_bake '"${tags(image, "")[0]}@${digest}"' '"${tags(image, "")[1]}@${digest}"'
  commit_all "Pin Base images by version tag"

  run -1 --separate-stderr release check

  assert_stderr_contains "pi-sbx has a Material change but no changeset"
  assert_stderr_contains "pi-sbx-docker has a Material change but no changeset"
  [[ $stderr != *"agent-shell has"* && $stderr != *"agent-shell-docker has"* ]]
}

@test "check: a change to the Release platforms is a Material change to every image" {
  edit_bake '["linux/amd64", "linux/arm64"]' '["linux/amd64"]'
  commit_all "Drop arm64"

  run -1 --separate-stderr release check

  for image in $(images_in "$repo"); do
    assert_stderr_contains "$image has a Material change but no changeset"
  done
}
