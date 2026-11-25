load ../helpers/integration

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
}

setup() {
  cd "$repo"
}

teardown() {
  if owns_tags; then
    remove_tags $(local_build_tags) $(pibox_tags)
  fi
}

@test "build: builds every image under its bare name, without dunearchitect/pi-box tags" {
  build_showing_steps "$BATS_TEST_TMPDIR" build

  for image in $(images_in "$repo"); do
    assert_image_exists "$image"
  done
  assert_equal "$(pibox_tags)" ""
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

@test "build pi-sbx-docker: the Kit descriptor falls back to privileged@1 on runtimes without dockerd@1" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx-docker

  run -0 jq -r '.capabilities[] | select(.type == "com.docker.sandbox/dockerd@1" or .type == "com.docker.sandbox/privileged@1") | "\(.type) optional=\(.optional // false)"' <<< "$(image_annotation pi-sbx-docker vnd.docker.sandbox.kit.descriptor)"
  assert_output "com.docker.sandbox/dockerd@1 optional=true
com.docker.sandbox/privileged@1 optional=false"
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
