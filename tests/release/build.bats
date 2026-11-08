load ../helpers/fast

setup() {
  make_head_repo "$BATS_TEST_TMPDIR"
}

stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
targets_json() {
  printf '{"target":{'
  separator=
  for target in $1; do
    printf '%s"%s":{}' "$separator" "$target"
    separator=,
  done
  printf '}}\n'
}
case $* in
  'buildx bake --print base-images') targets_json "${PIBOX_STUB_BASE_IMAGES-}"; exit 0 ;;
  'buildx bake --print workload-kits') targets_json "${PIBOX_STUB_WORKLOAD_KITS-}"; exit 0 ;;
  'image inspect --format {{.Id}} '*)
    [ -z "${PIBOX_STUB_INSPECT_FAILS-}" ] || exit 1
    printf 'sha256:%064d\n' 0
    exit 0
    ;;
esac
printf 'docker %s\n' "$*"
printf 'PIBOX_TEST_RESOLVED=%s\n' "${PIBOX_TEST_RESOLVED-unset}"
env | grep '_DIGEST=' | sort || true
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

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

@test "build --release: refuses while changesets are pending, and lists them" {
  write_changeset agent-shell refresh.patch.md "Refresh CA bundle"
  commit_all "Add a changeset"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "Pending changesets must cut a Release"
  assert_stderr_contains "agent-shell/.changeset/refresh.patch.md"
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

@test "build <Workload Kit>: builds the base-images group first, then the kit pinned to each Base image's digest" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  export PIBOX_STUB_BASE_IMAGES=pibox-test-beta-tools PIBOX_STUB_WORKLOAD_KITS=pibox-test-alpha

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 2 "docker buildx bake --load pibox-test-alpha"
  assert_line --index 4 "PIBOX_TEST_BETA_TOOLS_DIGEST=sha256:$(printf '%064d' 0)"
}

@test "build <Base image>: builds only that image, in a single bake" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  export PIBOX_STUB_BASE_IMAGES=pibox-test-beta-tools PIBOX_STUB_WORKLOAD_KITS=pibox-test-alpha

  run -0 --separate-stderr release build pibox-test-beta-tools

  assert_output "docker buildx bake --load pibox-test-beta-tools
PIBOX_TEST_RESOLVED=unset"
}

@test "build <Workload Kit>: refuses when a Base image was not built, before building the kit" {
  stub_docker
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  export PIBOX_STUB_BASE_IMAGES=pibox-test-beta-tools PIBOX_STUB_WORKLOAD_KITS=pibox-test-alpha
  export PIBOX_STUB_INSPECT_FAILS=1

  run -1 --separate-stderr release build pibox-test-alpha

  assert_stderr_contains "Base image pibox-test-beta-tools was not built"
  refute_line "docker buildx bake --load pibox-test-alpha"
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
