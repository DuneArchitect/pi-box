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
  mkdir -p "$repo/$1"
  printf '#!/bin/sh\n%s\n' "$2" > "$repo/$1/resolve-args"
  chmod +x "$repo/$1/resolve-args"
}

@test "build: an unknown option is a usage error" {
  run -2 --separate-stderr release build --bogus

  assert_stderr_contains "unknown option: --bogus"
}

@test "build: a name that is not an image is a usage error" {
  run -2 --separate-stderr release build nope

  assert_stderr_contains "unknown image: nope"
}

@test "build --release: naming an image as well is a usage error" {
  run -2 --separate-stderr release build --release agent-shell

  assert_stderr_contains "--release flag builds every image"
}

@test "build --release: refuses with uncommitted changes, including untracked files" {
  printf 'scratch\n' > "$repo/untracked.txt"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "uncommitted changes"
}

@test "build --release: refuses off main" {
  git -C "$repo" switch -q -c feature

  run -1 --separate-stderr release build --release

  assert_stderr_contains "bin/release build --release runs only on main"
}

@test "build --release: refuses when main has commits origin/main does not" {
  printf 'note\n' > "$repo/notes.md"
  commit_all "Add notes"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "main does not match origin/main"
}

@test "build --release: refuses when origin cannot be fetched" {
  git -C "$repo" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "Cannot fetch main from origin"
}

@test "build --release: refuses while changesets are pending, and lists them" {
  write_changeset agent-shell refresh.patch.md "Refresh CA bundle"
  commit_and_push "Add a changeset"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "Pending changesets must cut a Release"
  assert_stderr_contains "run 'bin/release cut' on main and push it first"
  assert_stderr_contains "agent-shell/.changeset/refresh.patch.md"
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

  assert_stderr_contains "is Docker running?"
}

@test "build: refuses an invalid VERSION before building anything" {
  write_version agent-shell bogus

  run -1 --separate-stderr release build

  assert_stderr_contains "agent-shell/VERSION must be a single line X.Y.Z"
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

  assert_stderr_contains "pibox-test-alpha/resolve-args failed"
  refute_output --partial "docker buildx"
}

@test "build: refuses when resolve-args prints nothing" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "true"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "pibox-test-alpha/resolve-args printed nothing"
}

@test "build: refuses a resolve-args line that is not KEY=VALUE" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo 1.2.3"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "printed a line that is not KEY=VALUE: 1.2.3"
}

@test "build: refuses a resolve-args key that is not an uppercase name" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo pi-version=1.2.3"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "printed an invalid key: pi-version"
}

@test "build: refuses a resolve-args empty value" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo PIBOX_TEST_RESOLVED="

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "printed an empty value for PIBOX_TEST_RESOLVED"
}

@test "build: refuses a resolve-args that is not executable" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_resolve_args pibox-test-alpha "echo PIBOX_TEST_RESOLVED=1.2.3"
  chmod -x "$repo/pibox-test-alpha/resolve-args"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "pibox-test-alpha/resolve-args must be executable"
}
