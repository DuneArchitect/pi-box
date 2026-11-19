load ../helpers/integration

# These tests run in the integration suite to reduce dependencies for
# the "fast" suite, as these require the docker CLI.  However it may make
# sense to move them to the fast suite and simply ensure runners have all
# dependencies installed.

# Point Docker at a socket that does not exist, so any call the stub misses
# fails instead of building; `buildx bake --print` needs no daemon
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"

setup_file() {
  command -v jq > /dev/null || fail "build group tests need jq"
  docker buildx version > /dev/null 2>&1 \
    || fail "build group tests need the docker CLI with the buildx plugin"
}

setup() {
  stub_docker
}

# Put a docker stub first on PATH: it hands `buildx bake --print` to the real
# docker, fakes `image inspect`, `info` (containerd image store) and `image ls`
# (no local tags) for --release, and prints any other command. A build bake
# also prints the *_DIGEST env vars it was given, and each target's baseImage
# as the real bake resolves it from them, unless its targets include
# $PIBOX_STUB_BAKE_FAILS, which makes it exit 1 after printing the command
# usage: stub_docker
# sets: PIBOX_REAL_DOCKER (exported), PATH
stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  PIBOX_REAL_DOCKER=$(command -v docker)
  export PIBOX_REAL_DOCKER
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
case $* in
  'buildx bake --print '*) exec "$PIBOX_REAL_DOCKER" "$@" ;;
  'image inspect --format {{.Id}} '*)
    [ -z "${PIBOX_STUB_INSPECT_FAILS-}" ] || exit 1
    printf 'sha256:%064d\n' 0
    exit 0
    ;;
  'image inspect '*)
    [ -z "${PIBOX_STUB_RELEASE_INSPECT_FAILS-}" ] || exit 1
    exit 0
    ;;
  'info '*) printf '[["io.containerd.snapshotter.v1"]]\n'; exit 0 ;;
  'image ls '*) exit 0 ;;
  'buildx bake '*)
    printf 'docker %s\n' "$*"
    [ -z "${PIBOX_STUB_BAKE_FAILS-}" ] || case " $* " in *" $PIBOX_STUB_BAKE_FAILS "*) exit 1 ;; esac
    env | grep '_DIGEST=' | sort || true
    shift 2 # drop `buildx bake`, leaving the options and targets
    "$PIBOX_REAL_DOCKER" buildx bake --print "$@" \
      | jq -r '.target[].args.baseImage // empty | "baseImage=" + .'
    exit 0
    ;;
esac
printf 'docker %s\n' "$*"
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

# Make a synthetic repo whose docker-bake.hcl has pibox-test-beta-tools as its
# one Base image and pibox-test-alpha as its one Workload Kit, whose baseImage
# arg is pinned to the Base image digest as the real docker-bake.hcl does
# usage: make_grouped_repo [<kit args>]
#   <kit args>: HCL for the kit's args block, replacing the pinned baseImage;
#   '' gives the kit no args
# sets: repo; changes the current directory to $repo
make_grouped_repo() {
  local kit_args=${1-'baseImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "${CUT_RELEASE ? "dunearchitect/pi-box:" : ""}pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"'}
  make_synthetic_repo
  cat > "$repo/docker-bake.hcl" <<EOF
variable "CUT_RELEASE" {
  type    = bool
  default = false
}

variable "PIBOX_TEST_BETA_TOOLS_DIGEST" {
  default = ""
}

group "base-images" {
  targets = ["pibox-test-beta-tools"]
}

group "workload-kits" {
  targets = ["pibox-test-alpha"]
}

target "pibox-test-beta-tools" {
  context = "images/pibox-test-beta-tools"
}

target "pibox-test-alpha" {
  context = "images/pibox-test-alpha"
  args = {
    $kit_args
  }
}
EOF
}

@test "build <Workload Kit>: builds the base-images group first, then the kit pinned to each Base image's digest" {
  make_grouped_repo

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 1 "docker buildx bake --load pibox-test-alpha"
  assert_line --index 2 "PIBOX_TEST_BETA_TOOLS_DIGEST=sha256:$(printf '%064d' 0)"
}

@test "build <Workload Kit>: runs the resolve-args hook of every Base image it builds, once" {
  make_grouped_repo
  # Naming the Base image as well puts it in the first pass twice, so its hook could run twice
  local ran=$BATS_TEST_TMPDIR/beta-tools-resolve-args-ran
  printf '#!/bin/sh\necho ran >> %s\necho PIBOX_TEST_RESOLVED=1\n' "$ran" > "$repo/images/pibox-test-beta-tools/resolve-args"
  chmod +x "$repo/images/pibox-test-beta-tools/resolve-args"

  run -0 --separate-stderr release build pibox-test-beta-tools pibox-test-alpha

  assert_line --index 0 "docker buildx bake --load base-images pibox-test-beta-tools"
  [ "$(cat "$ran")" = ran ] || fail "images/pibox-test-beta-tools/resolve-args ran $(grep -c . "$ran" 2> /dev/null || echo 0) times, expected once"
}

@test "build <Workload Kit>: refuses when a Base image's resolve-args fails, before building anything" {
  make_grouped_repo
  printf '#!/bin/sh\nexit 1\n' > "$repo/images/pibox-test-beta-tools/resolve-args"
  chmod +x "$repo/images/pibox-test-beta-tools/resolve-args"

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error resolve-args-failed images/pibox-test-beta-tools/resolve-args
  refute_output --partial "docker buildx bake"
}

@test "build <Workload Kit>: refuses a kit built on the published Base image, before building the kit" {
  make_grouped_repo 'baseImage = "dunearchitect/pi-box:pibox-test-beta-tools"'

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha"
  assert_stderr_contains "dunearchitect/pi-box:pibox-test-beta-tools"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: refuses a kit pinned to a Base image digest from another run, before building the kit" {
  make_grouped_repo "baseImage = \"pibox-test-beta-tools@sha256:$(printf '%064d' 1)\""

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: refuses a kit with no baseImage arg, before building the kit" {
  make_grouped_repo ''

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha"
  assert_stderr_contains "baseImage: unset"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build --release: pins each Workload Kit to the published name of the Base image just built" {
  make_grouped_repo
  commit_and_push "Group the images"

  run -0 --separate-stderr release build --release

  assert_line "docker buildx bake --load --pull --no-cache workload-kits"
  assert_line "baseImage=dunearchitect/pi-box:pibox-test-beta-tools@sha256:$(printf '%064d' 0)"
}

@test "build <Base image>: builds only that image, in a single bake" {
  make_grouped_repo

  run -0 --separate-stderr release build pibox-test-beta-tools

  assert_output "docker buildx bake --load pibox-test-beta-tools"
}

@test "build <Workload Kit>: refuses when a Base image was not built, before building the kit" {
  make_grouped_repo
  export PIBOX_STUB_INSPECT_FAILS=1

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error base-image-not-built pibox-test-beta-tools
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: names the Base image pass when its bake fails, before building the kit" {
  make_grouped_repo
  export PIBOX_STUB_BAKE_FAILS=base-images

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error build-failed "Base image pass"
  assert_stderr_contains "docker buildx bake --load base-images"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: names the Workload Kit pass when its bake fails" {
  make_grouped_repo
  export PIBOX_STUB_BAKE_FAILS=pibox-test-alpha

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error build-failed "Workload Kit pass"
  assert_stderr_contains "docker buildx bake --load pibox-test-alpha"
}

@test "build: refuses an image in neither build group, before building anything" {
  make_grouped_repo
  write_version pibox-test-unlisted 0.1.0

  run -1 --separate-stderr release build

  assert_stderr_contains "pibox-test-unlisted"
  assert_error ungrouped-images
  refute_output --partial "docker buildx bake"
}

@test "build --release: refuses an image in neither build group, before building anything" {
  make_grouped_repo
  write_version pibox-test-unlisted 0.1.0
  commit_and_push "Add an image in neither build group"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "pibox-test-unlisted"
  assert_error ungrouped-images
  refute_output --partial "docker buildx bake"
}

@test "build --release: refuses when a grouped image was not built, without printing the push command" {
  make_grouped_repo
  commit_and_push "Group the images"
  export PIBOX_STUB_RELEASE_INSPECT_FAILS=1

  run -1 --separate-stderr release build --release

  assert_error image-not-built pibox-test-alpha
  refute_output --partial "docker push"
}

@test "build pi-sbx: the real docker-bake.hcl groups build Base images first, then pi-sbx with baseImage pinned to the local agent-shell" {
  make_head_repo "$BATS_TEST_TMPDIR"
  # The hook fetches PI_VERSION from pi.dev, not needed for a test that does not build
  rm "$repo/images/pi-sbx/resolve-args"

  run -0 --separate-stderr release build pi-sbx

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 1 "docker buildx bake --load pi-sbx"
  assert_line "AGENT_SHELL_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "baseImage=agent-shell@sha256:$(printf '%064d' 0)"
}

@test "build pi-sbx-docker: the real docker-bake.hcl groups build Base images first, then pi-sbx-docker with baseImage pinned to the local agent-shell-docker" {
  make_head_repo "$BATS_TEST_TMPDIR"
  # The hook fetches PI_VERSION from pi.dev, not needed for a test that does not build
  rm "$repo/images/pi-sbx-docker/resolve-args"

  run -0 --separate-stderr release build pi-sbx-docker

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 1 "docker buildx bake --load pi-sbx-docker"
  assert_line "AGENT_SHELL_DOCKER_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "baseImage=agent-shell-docker@sha256:$(printf '%064d' 0)"
}

@test "build --release: the real docker-bake.hcl groups build with PI_VERSION from the Workload Kits' resolve-args" {
  make_head_repo "$BATS_TEST_TMPDIR"
  # The groups are read before resolve-args sets PI_VERSION, which CUT_RELEASE requires;
  # the stub hook stands in for the pi.dev lookup
  printf '#!/bin/sh\necho PI_VERSION=1.2.3\n' > "$repo/images/pi-sbx/resolve-args"
  printf '#!/bin/sh\necho PI_VERSION=1.2.3\n' > "$repo/images/pi-sbx-docker/resolve-args"
  commit_and_push "Stub the pi.dev lookup"

  run -0 --separate-stderr release build --release

  assert_line "docker buildx bake --load --pull --no-cache base-images"
  assert_line "docker buildx bake --load --pull --no-cache workload-kits"
  assert_line "baseImage=dunearchitect/pi-box:agent-shell@sha256:$(printf '%064d' 0)"
  assert_line "baseImage=dunearchitect/pi-box:agent-shell-docker@sha256:$(printf '%064d' 0)"
}
