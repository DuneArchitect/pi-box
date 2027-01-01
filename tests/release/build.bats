load ../helpers/fast

setup() {
  make_head_repo "$BATS_TEST_TMPDIR"
}

# Put a docker stub first on PATH: it answers `buildx bake --print` with no
# targets, so named images build in one bake, and prints any other command
# with PIBOX_TEST_RESOLVED. Build groups are tested in tests/integration/build-groups.bats
# usage: stub_docker
# sets: PATH
stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
case $* in
  'buildx bake --print '*) printf '{"target":{}}\n'; exit 0 ;;
esac
printf 'docker %s\n' "$*"
printf 'PIBOX_TEST_RESOLVED=%s\n' "${PIBOX_TEST_RESOLVED-unset}"
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

# Write an executable resolve-args hook for an image
# usage: write_resolve_args <image> <shell line>
write_resolve_args() {
  mkdir -p "$repo/images/$1"
  printf '#!/bin/sh\n%s\n' "$2" > "$repo/images/$1/resolve-args"
  chmod +x "$repo/images/$1/resolve-args"
}

@test "build: an unknown option is a usage error" {
  run -2 --separate-stderr release build --bogus

  assert_error unknown-option --bogus
}

@test "build: a name that is not an image is a usage error" {
  run -2 --separate-stderr release build nope

  assert_error unknown-image nope
}

@test "build --release: a named image must be a Mixin Kit image" {
  for image in agent-shell pi; do
    run -2 --separate-stderr release build --release "$image"

    assert_error release-with-images "$image"
  done
}

@test "build --release: accepts at most one Mixin Kit image" {
  run -2 --separate-stderr release build --release python3-mixin vim-mixin

  assert_error release-with-images --release
}

@test "build --release: refuses with uncommitted changes, including untracked files" {
  printf 'scratch\n' > "$repo/untracked.txt"

  run -1 --separate-stderr release build --release

  assert_error dirty-tree
}

@test "build --release: refuses off main" {
  git -C "$repo" switch -q -c feature

  run -1 --separate-stderr release build --release

  assert_error not-on-main "bin/release build --release"
}

@test "build --release: refuses when main has commits origin/main does not" {
  printf 'note\n' > "$repo/notes.md"
  commit_all "Add notes"

  run -1 --separate-stderr release build --release

  assert_error main-out-of-sync main
}

@test "build --release: refuses when origin cannot be fetched" {
  git -C "$repo" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"

  run -1 --separate-stderr release build --release

  assert_error fetch-failed origin
}

@test "build --release: refuses while changesets are pending, and lists them" {
  write_changeset agent-shell refresh.patch.md "Refresh CA bundle"
  commit_and_push "Add a changeset"

  run -1 --separate-stderr release build --release

  assert_error pending-changesets
  assert_stderr_contains "images/agent-shell/.changeset/refresh.patch.md"
}

@test "build --release: refuses a named Mixin Kit with pending changesets" {
  release add python3-mixin --patch --description "Refresh Python"
  commit_and_push "Add a Python changeset"

  run -1 --separate-stderr release build --release python3-mixin

  assert_error pending-changesets
  assert_stderr_contains "mixins/python3/.changeset/refresh-python.patch.md"
}

@test "build: a local build runs off main without an origin" {
  stub_docker
  git -C "$repo" switch -q -c feature
  git -C "$repo" remote remove origin
  write_version pibox-test-alpha 0.1.0

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line "docker buildx bake --load pibox-test-alpha"
}

@test "build --release: refuses when Docker is not reachable" {
  run -1 --separate-stderr release build --release

  assert_error docker-unreachable
}

@test "build: refuses an invalid version before building anything" {
  write_version agent-shell bogus

  run -1 --separate-stderr release build

  assert_error invalid-version images/agent-shell/agent-shell.yaml
}

@test "build: exports the KEY=VALUE lines an image's resolve-args prints, before running bake" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo PIBOX_TEST_RESOLVED=1.2.3"

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line "docker buildx bake --load pibox-test-alpha"
  assert_line "PIBOX_TEST_RESOLVED=1.2.3"
}

@test "build: runs resolve-args only for the named images" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  write_resolve_args pibox-test-beta-tools "exit 1"

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line "docker buildx bake --load pibox-test-alpha"
}

@test "build: refuses when resolve-args fails, before running bake" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "exit 1"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-failed images/pibox-test-alpha/resolve-args
  refute_output --partial "docker buildx"
}

@test "build: refuses when resolve-args prints nothing" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "true"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-empty images/pibox-test-alpha/resolve-args
}

@test "build: refuses a resolve-args line that is not KEY=VALUE" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo 1.2.3"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-invalid-line images/pibox-test-alpha/resolve-args
  assert_stderr_contains "1.2.3"
}

@test "build: refuses a resolve-args key that is not an uppercase name" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo pi-version=1.2.3"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-invalid-key images/pibox-test-alpha/resolve-args
  assert_stderr_contains "pi-version"
}

@test "build: refuses a resolve-args empty value" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo PIBOX_TEST_RESOLVED="

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-empty-value images/pibox-test-alpha/resolve-args
  assert_stderr_contains "PIBOX_TEST_RESOLVED"
}

@test "build: refuses a resolve-args that is not executable" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo PIBOX_TEST_RESOLVED=1.2.3"
  chmod -x "$repo/images/pibox-test-alpha/resolve-args"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-not-executable images/pibox-test-alpha/resolve-args
}
