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

@test "build <workload kit>: the Kit descriptor optionally requests the github-scoped credential for GitHub's hosts" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx pi-sbx-docker

  local kit
  for kit in pi-sbx pi-sbx-docker; do
    run -0 jq -r '
      .capabilities[] | select(.type == "com.docker.sandbox/credential@1")
        | "\(.config.service) optional=\(.optional) \(.config.phase | if type == "array" then join(",") else . end) \(.config.apiKey.name) proxyManaged=\(.config.apiKey.proxyManaged)",
          (.config.apiKey.inject[] | "\(.domain) \(.username)")
    ' <<< "$(image_annotation "$kit" vnd.docker.sandbox.kit.descriptor)"
    assert_output "github-scoped optional=true runtime GH_TOKEN proxyManaged=true
github.com x-access-token
api.github.com x-access-token"
  done
}

@test "build <workload kit>: the Kit descriptor bounds GitHub's hosts to HTTP methods" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx pi-sbx-docker

  local kit
  for kit in pi-sbx pi-sbx-docker; do
    run -0 jq -r '
      [.capabilities[] | select(.type == "com.docker.sandbox/network-policy@2")
        | .config.runtime.allow[] | if type == "string" then {hosts: [.]} else . end
        | (.methods // ["any"] | join(",")) as $methods
        | .hosts[] | select(test("github"))
        | "\(.) \($methods)"]
      | sort[]
    ' <<< "$(image_annotation "$kit" vnd.docker.sandbox.kit.descriptor)"
    assert_output "api.github.com:443 GET,HEAD,POST,PATCH,PUT
github.com:443 GET,HEAD,POST"
  done
}

@test "build <workload kit>: the kit image runs gh" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx pi-sbx-docker

  local kit
  for kit in pi-sbx pi-sbx-docker; do
    run -0 docker run --rm --network none --entrypoint gh "$kit" --version
    assert_line --regexp '^gh version '
  done
}

@test "build <workload kit>: the kit image rewrites GitHub SSH remotes to HTTPS" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx pi-sbx-docker

  local kit remote
  for kit in pi-sbx pi-sbx-docker; do
    for remote in git@github.com:owner/repo.git ssh://git@github.com/owner/repo.git; do
      run -0 docker run --rm --network none --entrypoint git "$kit" ls-remote --get-url "$remote"
      assert_output "https://github.com/owner/repo.git"
    done
  done
}

@test "build <workload kit>: the kit image sets the sandbox commit identity" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-sbx pi-sbx-docker

  local kit
  for kit in pi-sbx pi-sbx-docker; do
    run -0 docker run --rm --network none --entrypoint git "$kit" config --system --get user.name
    assert_output "Duncan Idaho"
    run -0 docker run --rm --network none --entrypoint git "$kit" config --system --get user.email
    assert_output "duncan@agent.test"
  done
}
