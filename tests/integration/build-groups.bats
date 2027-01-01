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
# also prints the *_DIGEST env vars it was given, and each target's baseImage and
# piKitContextImage as the real bake resolves them, unless its targets include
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
[ -z "${PIBOX_STUB_LOG-}" ] || printf '%s\n' "$*" >> "$PIBOX_STUB_LOG"
case $* in
  'buildx bake --print '*) exec "$PIBOX_REAL_DOCKER" "$@" ;;
  'image inspect --format {{.Id}} '*)
    [ -z "${PIBOX_STUB_INSPECT_FAILS-}" ] || exit 1
    printf 'sha256:%064d\n' 0
    exit 0
    ;;
  'image inspect '*)
    [ -z "${PIBOX_STUB_RELEASE_INSPECT_FAILS-}" ] || exit 1
    [ -z "${PIBOX_STUB_MISSING_IMAGE-}" ] || case $* in *" $PIBOX_STUB_MISSING_IMAGE"*) exit 1 ;; esac
    exit 0
    ;;
  'info '*) printf '[["io.containerd.snapshotter.v1"]]\n'; exit 0 ;;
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
    exit 0
    ;;
  'buildx bake '*)
    printf 'docker %s\n' "$*"
    [ -z "${PIBOX_STUB_BAKE_FAILS-}" ] || case " $* " in *" $PIBOX_STUB_BAKE_FAILS "*) exit 1 ;; esac
    env | grep '_DIGEST=' | sort || true
    shift 2 # drop `buildx bake`, leaving the options and targets
    printed=$("$PIBOX_REAL_DOCKER" buildx bake --print "$@") || exit 1
    if [ -n "${PIBOX_STUB_BAKE_JSON-}" ]; then
      printf '%s\n' "$printed" > "$PIBOX_STUB_BAKE_JSON"
    fi
    printf '%s\n' "$printed" \
      | jq -r '.target[].args // {} | (.baseImage // empty | "baseImage=" + .), (.piKitContextImage // empty | "piKitContextImage=" + .)'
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

group "mixin-kits" {
  targets = []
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

@test "build <Workload Kit>: refuses a kit whose other build arg names a Base image not built in this run, before building the kit" {
  make_grouped_repo 'baseImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"
    toolsImage = "dunearchitect/pi-box:pibox-test-beta-tools"'

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha (toolsImage: dunearchitect/pi-box:pibox-test-beta-tools)"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: refuses a kit whose other build arg names a dunearchitect/pi-box image outside base-images, before building the kit" {
  make_grouped_repo 'baseImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"
    toolsImage = "dunearchitect/pi-box:pibox-test-beta-tools_1.2.0"'

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha (toolsImage: dunearchitect/pi-box:pibox-test-beta-tools_1.2.0) [not in base-images]"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: refuses a kit whose other build arg names a Base image through docker.io, before building the kit" {
  make_grouped_repo 'baseImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"
    toolsImage = "docker.io/dunearchitect/pi-box:pibox-test-beta-tools"'

  run -1 --separate-stderr release build pibox-test-alpha

  assert_error unpinned-workload-kits
  assert_stderr_contains "pibox-test-alpha (toolsImage: docker.io/dunearchitect/pi-box:pibox-test-beta-tools). Set each"
  refute_line "docker buildx bake --load pibox-test-alpha"
}

@test "build <Workload Kit>: builds a kit whose other build args name pinned Base images or images outside the repo" {
  make_grouped_repo 'baseImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"
    toolsImage = PIBOX_TEST_BETA_TOOLS_DIGEST == "" ? "dunearchitect/pi-box:pibox-test-beta-tools" : "pibox-test-beta-tools@${PIBOX_TEST_BETA_TOOLS_DIGEST}"
    nodeImage = "dhi.io/node:24"'

  run -0 --separate-stderr release build pibox-test-alpha

  assert_line "docker buildx bake --load pibox-test-alpha"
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

@test "build pi: the real docker-bake.hcl groups build Base images first, then pi with baseImage pinned to the local agent-shell" {
  make_head_repo "$BATS_TEST_TMPDIR"
  # The hook fetches PI_VERSION from pi.dev, not needed for a test that does not build
  rm "$repo/images/pi/resolve-args"

  run -0 --separate-stderr release build pi

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 1 "docker buildx bake --load pi"
  assert_line "AGENT_SHELL_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "baseImage=agent-shell@sha256:$(printf '%064d' 0)"
  assert_line "PI_KIT_CONTEXT_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "piKitContextImage=pi-kit-context@sha256:$(printf '%064d' 0)"
}

@test "build pi-docker: the real docker-bake.hcl groups build Base images first, then pi-docker with baseImage pinned to the local agent-shell-docker" {
  make_head_repo "$BATS_TEST_TMPDIR"
  # The hook fetches PI_VERSION from pi.dev, not needed for a test that does not build
  rm "$repo/images/pi-docker/resolve-args"

  run -0 --separate-stderr release build pi-docker

  assert_line --index 0 "docker buildx bake --load base-images"
  assert_line --index 1 "docker buildx bake --load pi-docker"
  assert_line "AGENT_SHELL_DOCKER_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "baseImage=agent-shell-docker@sha256:$(printf '%064d' 0)"
  assert_line "PI_KIT_CONTEXT_DIGEST=sha256:$(printf '%064d' 0)"
  assert_line "piKitContextImage=pi-kit-context@sha256:$(printf '%064d' 0)"
}

@test "build --release: the real docker-bake.hcl groups build with PI_VERSION from the Workload Kits' resolve-args" {
  # The groups are read before resolve-args sets PI_VERSION, which CUT_RELEASE requires;
  # the stub hook stands in for the pi.dev lookup
  make_head_repo_with_stub_hooks
  commit_and_push "Stub the pi.dev lookup"

  run -0 --separate-stderr release build --release

  assert_line "docker buildx bake --load --pull --no-cache base-images"
  assert_line "docker buildx bake --load --pull --no-cache workload-kits"
  assert_line "baseImage=dunearchitect/pi-box:agent-shell@sha256:$(printf '%064d' 0)"
  assert_line "baseImage=dunearchitect/pi-box:agent-shell-docker@sha256:$(printf '%064d' 0)"
  assert_line "piKitContextImage=dunearchitect/pi-box:pi-kit-context@sha256:$(printf '%064d' 0)"
}

# Copy the pi-box working tree with the real docker-bake.hcl, replacing every
# resolve-args hook, and adding the GitHub Mixin Kit's, with one that records its
# directory and prints valid values for every build arg a hook sets.
# Also logs every docker command the stub receives.
# usage: make_head_repo_with_stub_hooks
# sets: repo, hook_log, PIBOX_STUB_LOG (exported); changes the current directory to $repo
make_head_repo_with_stub_hooks() {
  make_head_repo "$BATS_TEST_TMPDIR"
  hook_log=$BATS_TEST_TMPDIR/hooks.log
  : > "$hook_log"
  local hook
  while IFS= read -r hook; do
    cat > "$hook" <<HOOK
#!/bin/sh
echo "\${0%/resolve-args}" | sed 's|^$repo/||' >> '$hook_log'
echo PI_VERSION=1.2.3
echo GH_VERSION=2.107.0
echo GH_SHA256_AMD64=$(printf '%064d' 1)
echo GH_SHA256_ARM64=$(printf '%064d' 2)
echo VIM_VERSION=9.2.1509
echo VIM_SHA256=$(printf '%064d' 4)
echo FZF_VERSION=0.75.0
echo FZF_SHA256_AMD64=$(printf '%064d' 5)
echo FZF_SHA256_ARM64=$(printf '%064d' 6)
echo CRYSTAL_VERSION=1.23.0
echo CRYSTAL_PACKAGE_REVISION=2
echo CRYSTAL_SHA256_AMD64=$(printf '%064d' 7)
echo CRYSTAL_SHA256_ARM64=$(printf '%064d' 8)
echo PYTHON3_VERSION=3.15.3
echo PYTHON3_BUILD_TAG=20261215
echo PYTHON3_SHA256_AMD64=$(printf '%064d' 9)
echo PYTHON3_SHA256_ARM64=$(printf '%064d' 10)
HOOK
    chmod +x "$hook"
  done < <({ find "$repo/images" "$repo/mixins" -name resolve-args -type f; echo "$repo/mixins/github/resolve-args"; } | sort -u)
  export PIBOX_STUB_LOG=$BATS_TEST_TMPDIR/docker.log
  : > "$PIBOX_STUB_LOG"
}

# usage: bakes
# prints: the build bakes in $output, in the order they ran
bakes() {
  printf '%s\n' "$output" | grep '^docker buildx bake ' || true
}

# Take a Mixin Kit out of the mixin-kits group in the fixture's docker-bake.hcl,
# leaving it in no build group
# usage: ungroup_mixin_kit <image>
ungroup_mixin_kit() {
  awk -v image="\"$1\"" '
    /^group "mixin-kits"/ { in_group = 1 }
    in_group { gsub(image " *, *", ""); gsub(", *" image, ""); gsub(image, "") }
    in_group && /^}/ { in_group = 0 }
    { print }
  ' "$repo/docker-bake.hcl" > "$repo/docker-bake.hcl.new"
  mv "$repo/docker-bake.hcl.new" "$repo/docker-bake.hcl"
  local group
  for group in base-images workload-kits mixin-kits; do
    "$PIBOX_REAL_DOCKER" buildx bake -f "$repo/docker-bake.hcl" --print "$group" \
      | jq -e --arg image "$1" '.target | has($image) | not' > /dev/null \
      || fail "expected $1 in no build group of docker-bake.hcl after removing it from mixin-kits"
  done
}

# bats test_tags=mixin-kits
@test "build: bakes the base-images group, then workload-kits, then mixin-kits" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build

  assert_equal "$(bakes)" "docker buildx bake --load base-images
docker buildx bake --load workload-kits
docker buildx bake --load mixin-kits"
}

# bats test_tags=mixin-kits
@test "build github-mixin: bakes only github-mixin, resolves no Base image digest, and runs only its resolve-args hook" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build github-mixin

  assert_output "docker buildx bake --load github-mixin"
  refute grep -q '^image inspect' "$PIBOX_STUB_LOG"
  assert_equal "$(<"$hook_log")" "mixins/github"
}

# bats test_tags=mixin-kits
@test "build creds-opencode: bakes only creds-opencode, and runs no resolve-args hook" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build creds-opencode

  assert_output "docker buildx bake --load creds-opencode"
  assert_equal "$(<"$hook_log")" ""
}

# bats test_tags=mixin-kits
@test "build vim-mixin: bakes only vim-mixin after resolving latest Vim and fzf releases" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build vim-mixin

  assert_output "docker buildx bake --load vim-mixin"
  assert_equal "$(<"$hook_log")" "mixins/vim"
}

# bats test_tags=mixin-kits
@test "build github-mixin pi: bakes base-images, then pi pinned to the agent-shell just built, then github-mixin" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build github-mixin pi

  assert_equal "$(bakes)" "docker buildx bake --load base-images
docker buildx bake --load pi
docker buildx bake --load github-mixin"
  assert_line "baseImage=agent-shell@sha256:$(printf '%064d' 0)"
}

# bats test_tags=mixin-kits
@test "build github-mixin agent-shell: bakes agent-shell, then github-mixin" {
  make_head_repo_with_stub_hooks

  run -0 --separate-stderr release build github-mixin agent-shell

  assert_equal "$(bakes)" "docker buildx bake --load agent-shell
docker buildx bake --load github-mixin"
}

# bats test_tags=mixin-kits
@test "build github-mixin: names the Mixin Kit pass when its bake fails" {
  make_head_repo_with_stub_hooks
  export PIBOX_STUB_BAKE_FAILS=github-mixin

  run -1 --separate-stderr release build github-mixin

  assert_error build-failed "Mixin Kit pass"
  assert_stderr_contains "docker buildx bake --load github-mixin"
}

# bats test_tags=mixin-kits
@test "build: refuses a Mixin Kit in no build group, before building anything" {
  make_head_repo_with_stub_hooks
  ungroup_mixin_kit github-mixin

  run -1 --separate-stderr release build

  assert_error ungrouped-images
  assert_stderr_contains github-mixin
  refute_output --partial "docker buildx bake"
}

# bats test_tags=mixin-kits
@test "build --release: refuses a Mixin Kit in no build group, before building anything" {
  make_head_repo_with_stub_hooks
  ungroup_mixin_kit github-mixin
  commit_and_push "Take github-mixin out of the mixin-kits group"

  run -1 --separate-stderr release build --release

  assert_error ungrouped-images
  assert_stderr_contains github-mixin
  refute_output --partial "docker buildx bake"
}

# bats test_tags=mixin-kits
@test "build --release python3-mixin: builds and verifies only the named Mixin Kit image" {
  make_head_repo_with_stub_hooks
  awk '/^echo PYTHON3_/' "$repo/mixins/python3/resolve-args" > "$BATS_TEST_TMPDIR/python-args"
  {
    printf '#!/bin/sh\nprintf "%%s\\n" mixins/python3 >> "%s"\n' "$hook_log"
    cat "$BATS_TEST_TMPDIR/python-args"
  } > "$repo/mixins/python3/resolve-args"
  set_kit_yaml_version "$repo/mixins/python3/python3-mixin.yaml" 0.8.0
  write_changeset agent-shell refresh.patch.md "Refresh CA bundle"
  commit_and_push "Stub the Python hook and add an unrelated changeset"
  export PIBOX_STUB_LOCAL_TAG=$PIBOX_REPOSITORY:agent-shell
  export PIBOX_STUB_BAKE_JSON=$BATS_TEST_TMPDIR/bake.json

  run -0 --separate-stderr release build --release python3-mixin

  local repository=$MIXIN_KIT_NAMESPACE/python3-mixin
  assert_equal "$(bakes)" 'docker buildx bake --load --pull --no-cache python3-mixin'
  assert_equal "$(<"$hook_log")" mixins/python3
  assert_equal "$(grep '^image ' "$PIBOX_STUB_LOG")" "image ls --format {{.Repository}}:{{.Tag}} $repository
image inspect $repository:latest"
  assert_equal "$(printf '%s\n' "$output" | grep '^docker push ')" "docker push -a $repository"
  refute grep -q '^push' "$PIBOX_STUB_LOG"
  jq -e --arg repository "$repository" '
    (.target | keys) == ["python3-mixin"]
    and (.target["python3-mixin"] | .args.python3Version == "3.15.3"
      and .platforms == ["linux/amd64", "linux/arm64"]
      and (.attest | sort_by(.type)) == [{type: "provenance", mode: "max"}, {type: "sbom"}]
      and .tags[:2] == [$repository + ":latest", $repository + ":0.8.0"]
      and (.tags[2] | startswith($repository + ":0.8.0_") and test("_[0-9]{8}$")))
  ' "$PIBOX_STUB_BAKE_JSON"
}

# bats test_tags=mixin-kits
@test "build --release python3-mixin: refuses stale tags in the selected repository" {
  make_head_repo_with_stub_hooks
  commit_and_push "Stub every resolve-args hook"
  local repository=$MIXIN_KIT_NAMESPACE/python3-mixin
  export PIBOX_STUB_LOCAL_TAG=$repository:latest

  run -1 --separate-stderr release build --release python3-mixin

  assert_error local-tags-exist "$repository"
  assert_stderr_contains "docker image rm $PIBOX_STUB_LOCAL_TAG"
  refute_output --partial 'docker buildx bake'
}

# bats test_tags=mixin-kits
@test "build --release: bakes mixin-kits as a release, prints a push command per published repository, and pushes nothing" {
  make_head_repo_with_stub_hooks
  commit_and_push "Stub every resolve-args hook"

  run -0 --separate-stderr release build --release

  assert_line "docker buildx bake --load --pull --no-cache mixin-kits"
  assert_equal "$(printf '%s\n' "$output" | tail -n 9)" "docker push -a $PIBOX_REPOSITORY
docker push -a $MIXIN_KIT_NAMESPACE/crystal-mixin
docker push -a $MIXIN_KIT_NAMESPACE/github-mixin
docker push -a $MIXIN_KIT_NAMESPACE/network-policy-mixin
docker push -a $MIXIN_KIT_NAMESPACE/python3-mixin
docker push -a $MIXIN_KIT_NAMESPACE/vim-mixin
docker push -a $MIXIN_KIT_NAMESPACE/creds-openai-account
docker push -a $MIXIN_KIT_NAMESPACE/creds-openai
docker push -a $MIXIN_KIT_NAMESPACE/creds-opencode"
  refute grep -q '^push' "$PIBOX_STUB_LOG"
}

# bats test_tags=mixin-kits
@test "build --release: refuses when a Mixin Kit was not built, without printing any push command" {
  make_head_repo_with_stub_hooks
  commit_and_push "Stub every resolve-args hook"
  export PIBOX_STUB_MISSING_IMAGE=$MIXIN_KIT_NAMESPACE/github-mixin

  run -1 --separate-stderr release build --release

  assert_error image-not-built github-mixin
  refute_output --partial "docker push"
  [[ $stderr != *"docker push"* ]] || fail "expected no docker push command
stderr: $stderr"
}

# bats test_tags=mixin-kits
@test "build --release: refuses while any published repository has a local tag, before building anything" {
  make_head_repo_with_stub_hooks
  commit_and_push "Stub every resolve-args hook"

  for row in \
    "$PIBOX_REPOSITORY $PIBOX_REPOSITORY:agent-shell" \
    "$MIXIN_KIT_NAMESPACE/github-mixin $MIXIN_KIT_NAMESPACE/github-mixin:0.1.0" \
    "$MIXIN_KIT_NAMESPACE/vim-mixin $MIXIN_KIT_NAMESPACE/vim-mixin:0.1.0" \
    "$MIXIN_KIT_NAMESPACE/creds-opencode $MIXIN_KIT_NAMESPACE/creds-opencode:0.1.0"; do
    read -r repository tag <<< "$row"
    export PIBOX_STUB_LOCAL_TAG=$tag

    run -1 --separate-stderr release build --release
    assert_error local-tags-exist "$repository"
    assert_stderr_contains "docker image rm $tag"
    refute_output --partial "docker buildx bake"
  done
}
