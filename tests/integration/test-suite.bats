# bats file_tags=mixin-kits
load ../helpers/integration

# Point Docker at a socket that does not exist, so any call the stub misses fails
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"

# Copy bin/tests into a scratch tree with the real images' Kit descriptors and Base image release metadata, and
# both Mixin Kits, with a bats stub that only records it ran, so bin/tests --int never
# starts the real integration tier
# usage: make_suite
# sets: suite, bats_ran (the file the bats stub creates)
make_suite() {
  suite=$BATS_TEST_TMPDIR/suite
  bats_ran=$BATS_TEST_TMPDIR/bats-ran
  mkdir -p "$suite/bin" "$suite/tests/integration" "$suite/tests/libs/bats-core/bin"
  cp "$PROJECT_ROOT/bin/tests" "$suite/bin/tests"
  cp "$PROJECT_ROOT/bin/release" "$suite/bin/release"
  local yaml_file relative
  for yaml_file in "$PROJECT_ROOT"/images/*/*.yaml; do
    relative=${yaml_file#"$PROJECT_ROOT"/}
    mkdir -p "$suite/${relative%/*}"
    cp "$yaml_file" "$suite/$relative"
  done
  mkdir -p "$suite/mixins/github" "$suite/mixins/credentials/opencode"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$suite/mixins/github/github-mixin.yaml"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$suite/mixins/credentials/opencode/creds-opencode-mixin.yaml"
  printf '#!/bin/sh\ntouch %s\n' "$bats_ran" > "$suite/tests/libs/bats-core/bin/bats"
  chmod +x "$suite/tests/libs/bats-core/bin/bats"
}

# Put a docker stub first on PATH: `image ls <repository>` lists $PIBOX_STUB_LOCAL_TAG
# when it is in that repository, and lists nothing otherwise
# usage: stub_docker
# sets: PATH
stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
case $* in
  'image ls '*)
    [ -n "${PIBOX_STUB_LOCAL_TAG-}" ] || exit 0
    repository=${PIBOX_STUB_LOCAL_TAG%:*}
    # Any argument may name the tag's repository, bare or as a reference filter
    for arg; do
      case $arg in
        "$repository" | "reference=$repository" | "--filter=reference=$repository")
          printf '%s\n' "$PIBOX_STUB_LOCAL_TAG"
          break
          ;;
      esac
    done
    ;;
esac
exit 0
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

@test "bin/tests --int: runs the integration tier when no image has local tags" {
  make_suite
  stub_docker

  run -0 --separate-stderr "$suite/bin/tests" --int

  [[ -e $bats_ran ]] || fail "expected bin/tests --int to run bats"
}

@test "bin/tests --int: refuses while Mixin Kit tags exist locally, before running any test" {
  make_suite
  stub_docker

  for tag in github-mixin:latest dunearchitect/github-mixin:0.1.0; do
    export PIBOX_STUB_LOCAL_TAG=$tag

    run -1 --separate-stderr "$suite/bin/tests" --int
    assert_stderr_contains "docker image rm $tag"
    [[ ! -e $bats_ran ]] || fail "expected bin/tests --int to refuse before running bats, with $tag"
  done
}

@test "make_head_repo: the fixture repo has no pending Mixin Kit changesets" {
  # A stand-in working tree, so the test never writes changesets into pi-box's own
  local source=$BATS_TEST_TMPDIR/source
  mkdir -p "$source/images/agent-shell/.changeset" \
    "$source/mixins/github/.changeset" \
    "$source/mixins/credentials/opencode/.changeset"
  printf 'version: "0.1.0"\n' > "$source/images/agent-shell/agent-shell.yaml"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$source/mixins/github/github-mixin.yaml"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$source/mixins/credentials/opencode/creds-opencode-mixin.yaml"
  printf 'A pending change\n' > "$source/images/agent-shell/.changeset/pending.patch.md"
  printf 'A pending change\n' > "$source/mixins/github/.changeset/pending.patch.md"
  printf 'A pending change\n' > "$source/mixins/credentials/opencode/.changeset/pending.minor.md"
  git -C "$source" init -q --template=
  mkdir -p "$BATS_TEST_TMPDIR/fixture"

  PROJECT_ROOT=$source make_head_repo "$BATS_TEST_TMPDIR/fixture"

  [[ -f $repo/mixins/github/github-mixin.yaml ]] || fail "expected the fixture repo to have the working tree's files"
  assert_no_changesets_in images/agent-shell
  assert_no_changesets_in mixins/github
  assert_no_changesets_in mixins/credentials/opencode
}

write_failed_build_output() {
  cat > "$1" <<'OUTPUT'
#1 [internal] load local bake definitions
#25 [agent-shell stage-0 1/2] RUN true
#25 0.10 output of a step that passed in an earlier bake
#25 DONE 0.2s
View build details: docker-desktop://dashboard/build/desktop-linux/desktop-linux/earlierbakeref
#1 [internal] load local bake definitions
#24 [agent-shell-docker linux/arm64 stage-0 1/2] RUN apt-get update
#25 [agent-shell-docker linux/amd64 stage-0 1/2] RUN apt-get update
#24 1.20 Get:1 https://download.docker.com/linux/debian trixie InRelease
#25 2.31 E: Failed to fetch https://download.docker.com/linux/debian/dists/trixie/InRelease  404  Not Found
#24 1.50 Reading package lists...
#25 ERROR: process "/bin/bash -euo pipefail -c apt-get update" did not complete successfully: exit code: 100
------
 > [agent-shell-docker linux/amd64 stage-0 1/2] RUN apt-get update:
------
ERROR: target agent-shell-docker: failed to solve: exit code: 100
View build details: docker-desktop://dashboard/build/desktop-linux/desktop-linux/failedbakeref
bin/release ERROR [build-failed] Base image pass: Command failed: docker buildx bake --load base-images
OUTPUT
}

@test "failed_build_steps: prints only the failed steps of the last bake" {
  write_failed_build_output "$BATS_TEST_TMPDIR/build-output"

  run -0 failed_build_steps "$BATS_TEST_TMPDIR/build-output"

  assert_output '#25 [agent-shell-docker linux/amd64 stage-0 1/2] RUN apt-get update
#25 2.31 E: Failed to fetch https://download.docker.com/linux/debian/dists/trixie/InRelease  404  Not Found
#25 ERROR: process "/bin/bash -euo pipefail -c apt-get update" did not complete successfully: exit code: 100'
}

@test "build_record_commands: prints how to inspect each build of the last bake" {
  write_failed_build_output "$BATS_TEST_TMPDIR/build-output"

  run -0 build_record_commands "$BATS_TEST_TMPDIR/build-output"

  assert_output 'docker buildx history logs --builder desktop-linux failedbakeref
docker buildx history open --builder desktop-linux failedbakeref'
}

@test "build_showing_steps: a failed build shows the failed steps' output and how to inspect the build" {
  write_failed_build_output "$BATS_TEST_TMPDIR/build-output"
  release() { cat "$BATS_TEST_TMPDIR/build-output" >&2; return 1; }
  mkdir -p "$BATS_TEST_TMPDIR/capture"

  run -1 --separate-stderr build_showing_steps "$BATS_TEST_TMPDIR/capture" build --release 3> /dev/null

  assert_stderr_contains "Output of the failed build steps:
#25 [agent-shell-docker linux/amd64 stage-0 1/2] RUN apt-get update"
  assert_stderr_contains "Inspect the build:
docker buildx history logs --builder desktop-linux failedbakeref"
}

@test "failed_build_steps: prints every line of a failed step, however long its output" {
  {
    printf '#1 [internal] load local bake definitions\n'
    printf '#7 [agent-shell 2/2] RUN make\n'
    for n in $(seq 1 50); do printf '#7 %d.00 line %d\n' "$n" "$n"; done
    printf '#7 ERROR: process "make" did not complete successfully: exit code: 2\n'
  } > "$BATS_TEST_TMPDIR/build-output"

  run -0 failed_build_steps "$BATS_TEST_TMPDIR/build-output"

  assert_equal "${#lines[@]}" 52
  assert_line --index 0 '#7 [agent-shell 2/2] RUN make'
}

@test "images_in, pibox_images_in, mixin_kits_in: fail when bin/release cannot list the images" {
  make_synthetic_repo
  write_version github-mixin 0.1.0
  mkdir -p "$repo/mixins/github"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$repo/mixins/github/github-mixin.yaml"

  for lister in images_in pibox_images_in mixin_kits_in; do
    run --separate-stderr "$lister" "$repo"

    assert_failure
    assert_error duplicate-image github-mixin
  done
}

@test "version_in: an image not in the repo fails, naming the image" {
  make_synthetic_repo

  run version_in "$repo" no-such-image

  assert_failure
  assert_output --partial "expected no-such-image to be an image in $repo"
}
