source "${BASH_SOURCE[0]%/*}/common.bash"

PIBOX_REPOSITORY=dunearchitect/pi-box
# Each Mixin Kit publishes to its own repository, dunearchitect/<image>
MIXIN_KIT_NAMESPACE=dunearchitect

# ..:: Docker Lookups ::..
# Find the Docker daemon's socket, from $DOCKER_HOST or else the current context
# usage: docker_socket
# prints: socket path, without the unix:// prefix
# returns: 1 if the host is not a unix:// socket
docker_socket() {
  local host=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
  [[ $host == unix://* ]] || return 1
  printf '%s\n' "${host#unix://}" # strip `unix://`, leaving the socket path
}

# usage: pibox_tags
# prints: local dunearchitect/pi-box <repository>:<tag> names, one per line
pibox_tags() {
  docker image ls --format '{{.Repository}}:{{.Tag}}' "$PIBOX_REPOSITORY"
}

# usage: mixin_kit_tags
# prints: local dunearchitect/<Mixin Kit> <repository>:<tag> names, one per line
mixin_kit_tags() {
  local kits image
  kits=$(mixin_kits_in "$PROJECT_ROOT") || return
  for image in $kits; do
    docker image ls --format '{{.Repository}}:{{.Tag}}' "$MIXIN_KIT_NAMESPACE/$image"
  done
}

# Tags in every published repository: dunearchitect/pi-box and each Mixin Kit's
# usage: published_tags
# prints: local <repository>:<tag> names, one per line
published_tags() {
  pibox_tags
  mixin_kit_tags
}

# Tags a local build makes, one bare-named repository per image
# usage: local_build_tags
# prints: local <image>:<tag> names, one per line
local_build_tags() {
  local images image
  images=$(images_in "$PROJECT_ROOT") || return
  for image in $images; do
    docker image ls --format '{{.Repository}}:{{.Tag}}' "$image"
  done
}

# usage: remove_tags [tag...]
# Does nothing when given no tags, since `docker image rm` fails without args
remove_tags() {
  [[ $# -eq 0 ]] || docker image rm "$@" > /dev/null
}

# ..:: Preconditions ::..
# Check the tools and Docker setup integration tests need, and that no tags
# they build already exist locally. Call from setup_file.
# usage: require_integration_preconditions
# fails: if a precondition is not met
# sets: the owns-tags marker in $BATS_FILE_TMPDIR, once every check passes
require_integration_preconditions() {
  command -v jq > /dev/null || fail "integration tests need jq"
  command -v curl > /dev/null || fail "integration tests need curl"
  local driver
  driver=$(docker info --format '{{json .DriverStatus}}' 2> /dev/null) \
    || fail "integration tests need a running Docker daemon"
  # --release builds need the containerd image store, as in bin/release
  [[ $driver == *io.containerd.snapshotter.v1* ]] \
    || fail "integration tests need Docker's containerd image store"
  # image_manifests talks to the daemon's API over this socket
  docker_socket > /dev/null \
    || fail "integration tests need a Docker context on a unix:// socket"
  # Refuse to run over existing tags, so teardown never removes tags it did not build
  local leftovers
  leftovers=$(published_tags && local_build_tags)
  [[ -z $leftovers ]] \
    || fail "integration tests refuse to run while these tags exist locally; remove them first:
docker image rm $(echo $leftovers)"
  touch "$BATS_FILE_TMPDIR/owns-tags"
}

# Whether this .bats file passed its preconditions, so its tags are safe to remove
# usage: owns_tags
# returns: 0 if the owns-tags marker exists, 1 otherwise
owns_tags() {
  [[ -e $BATS_FILE_TMPDIR/owns-tags ]]
}

# ..:: Image Inspection ::..
# usage: image_exists <image>
# returns: 0 if the image exists locally, 1 otherwise
image_exists() {
  docker image inspect "$1" > /dev/null 2>&1
}

# usage: assert_image_exists <image>
# fails: if the image does not exist locally
assert_image_exists() {
  image_exists "$1" || fail "expected image $1 to exist locally"
}

# usage: refute_image_exists <image>
# fails: if the image exists locally
refute_image_exists() {
  ! image_exists "$1" || fail "expected image $1 not to exist locally"
}

# usage: image_label <image> <label>
# prints: the label's value, or an empty line if it is not set
image_label() {
  docker image inspect --format "{{index .Config.Labels \"$2\"}}" "$1"
}

# Query the Docker Engine API directly, since `docker image inspect` does not
# list an image's per-platform manifests or attestations
# usage: image_manifests <image>
# prints: the image's inspect JSON, including its manifests list
image_manifests() {
  curl -fsS --unix-socket "$(docker_socket)" "http://localhost/images/$1/json?manifests=1"
}

# usage: image_layers <image> [platform]
# prints: the image's layer digests, base layers first, one per line
image_layers() {
  docker image inspect ${2:+--platform "$2"} --format '{{range .RootFS.Layers}}{{println .}}{{end}}' "$1"
}

# A kit builds on a base when its layers start with all of the base's layers
# usage: assert_builds_on <kit-image> <base-image> [platform]
# fails: if the kit's layers do not start with the base's layers
assert_builds_on() {
  local base_layers kit_layers
  base_layers=$(image_layers "$2" ${3:+"$3"})
  kit_layers=$(image_layers "$1" ${3:+"$3"})
  [[ -n $base_layers && $kit_layers == "$base_layers"$'\n'* ]] \
    || fail "expected $1 to build on the local $2${3:+ for $3}"
}

# Read annotations from the saved OCI layout, since `docker image inspect` does not show them
# usage: image_annotation_keys <image>
# prints: annotation keys on the image's index and manifests, sorted and unique
image_annotation_keys() {
  local layout file
  layout=$(mktemp -d "$BATS_TEST_TMPDIR/layout.XXXXXX")
  docker save "$1" | tar -x -C "$layout"
  for file in "$layout/index.json" "$layout"/blobs/sha256/*; do
    jq -r '(.annotations // {} | keys[]), (.manifests[]?.annotations // {} | keys[])' "$file" 2> /dev/null || true
  done | sort -u
}

image_annotation() {
  local layout file
  layout=$(mktemp -d "$BATS_TEST_TMPDIR/layout.XXXXXX")
  docker save "$1" | tar -x -C "$layout"
  for file in "$layout/index.json" "$layout"/blobs/sha256/*; do
    jq -r --arg key "$2" '(.annotations // {})[$key] // empty, (.manifests[]?.annotations // {})[$key] // empty' "$file" 2> /dev/null || true
  done | sort -u
}

# Read one platform's annotation from the saved OCI layout, whether it is on the
# index's descriptor of that platform's manifest or on the manifest itself
# usage: platform_annotation <image> <os/arch> <key>
# prints: the annotation's value, or nothing if that platform does not carry it
platform_annotation() {
  local layout file digest
  layout=$(mktemp -d "$BATS_TEST_TMPDIR/layout.XXXXXX")
  docker save "$1" | tar -x -C "$layout"
  for digest in $(
    for file in "$layout/index.json" "$layout"/blobs/sha256/*; do
      jq -r --arg platform "$2" '
        .manifests[]? | select(.platform != null and "\(.platform.os)/\(.platform.architecture)" == $platform)
        | .digest' "$file" 2> /dev/null || true
    done | sort -u
  ); do
    for file in "$layout/index.json" "$layout"/blobs/sha256/*; do
      jq -r --arg digest "$digest" --arg key "$3" '
        .manifests[]? | select(.digest == $digest) | (.annotations // {})[$key] // empty' "$file" 2> /dev/null || true
    done
    # sha256:<hex> is stored at blobs/sha256/<hex>
    jq -r --arg key "$3" '(.annotations // {})[$key] // empty' "$layout/blobs/${digest/://}" 2> /dev/null || true
  done | sort -u
}

# List the files in an image's layers, from the saved OCI layout
# usage: image_files <image>
# prints: paths without a leading ./ or /, directories left out, sorted and unique
image_files() {
  local layout file
  layout=$(mktemp -d "$BATS_TEST_TMPDIR/layout.XXXXXX")
  docker save "$1" | tar -x -C "$layout"
  for file in "$layout"/blobs/sha256/*; do
    # Manifests and configs are JSON, not tar, so tar fails on them
    tar -tf "$file" 2> /dev/null || true
  done | sed -e 's|^\./||' -e 's|^/||' | grep -v -e '/$' -e '^$' | sort -u
}

# Run the gh the kit image installed, so its version is the binary's own
# usage: image_gh_version <image> [platform]
# prints: the version gh reports, e.g. 2.107.0
image_gh_version() {
  docker run --rm ${2:+--platform "$2"} --entrypoint /usr/local/bin/gh "$1" --version \
    | awk 'NR == 1 { print $3 }'
}

# Wrap an image's resolve-args hook so each run also saves what it printed
# usage: capture_resolve_args <image-dir> <capture-file>
# Moves the hook to resolve-args.real beside the wrapper
capture_resolve_args() {
  mv "$repo/$1/resolve-args" "$repo/$1/resolve-args.real"
  cat > "$repo/$1/resolve-args" <<EOF
#!/bin/sh
set -eu
resolved=\$("\${0%/*}/resolve-args.real")
printf '%s\n' "\$resolved" > '$2'
printf '%s\n' "\$resolved"
EOF
  chmod +x "$repo/$1/resolve-args"
}

# usage: resolved_arg <capture-file> <KEY>
# prints: the value the captured resolve-args run printed for KEY
resolved_arg() {
  awk -F= -v key="$2" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$1"
}

# ..:: Build Progress ::..
# Filter build output down to the first line of each build step, e.g.
# `#5 [agent-shell 2/4] RUN ...`, greyed out when bin/tests enables color
# usage: <build output> | show_build_steps
# prints: build steps to fd 3, which bats shows on the terminal as the test runs
show_build_steps() {
  local grey= reset=
  if [[ -n ${BIN_TEST_COLOR-} ]]; then
    grey='\033[90m'
    reset='\033[0m'
  fi
  # $1 is the step number (#5), so seen[] keeps only each step's first line;
  # fflush prints each step as it starts, not when the build ends
  awk -v grey="$grey" -v reset="$reset" \
    '/^#[0-9]+ \[/ && !seen[$1]++ { print grey $0 reset; fflush() }' >&3
}

# Run bin/release, showing its build steps live and saving its output
# usage: build_showing_steps <capture-dir> <command> [args...]
# sets: <capture-dir>/stdout, <capture-dir>/stderr, and <capture-dir>/status
# fails: if bin/release exits nonzero, showing the last lines of its stderr
build_showing_steps() {
  local capture=$1
  shift # drops the capture dir, leaving the bin/release args in $@
  {
    local status=0
    # 3>&- closes fd 3, so build processes left running cannot keep bats waiting;
    # 2>&1 sends stderr (the build output) down the pipe, then stdout goes to a file
    release "$@" 3>&- 2>&1 > "$capture/stdout" || status=$?
    # A pipeline's status is its last command's, so save bin/release's to a file
    printf '%s\n' "$status" > "$capture/status"
  } | tee "$capture/stderr" | show_build_steps
  [[ $(<"$capture/status") -ne 0 ]] || return 0
  local steps records
  steps=$(failed_build_steps "$capture/stderr")
  records=$(build_record_commands "$capture/stderr")
  fail "bin/release $* failed; last lines of its output:
$(tail -n 20 "$capture/stderr")${steps:+

Output of the failed build steps:
$steps}${records:+

Inspect the build:
$records}"
}

failed_build_steps() {
  awk '
    NR == FNR {
      if (/^#1 \[/) { split("", failed); start = FNR }
      if ($1 ~ /^#[0-9]+$/ && $2 == "ERROR:") failed[$1] = 1
      next
    }
    FNR >= start && ($1 in failed)
  ' "$1" "$1"
}

build_record_commands() {
  local link builder ref
  awk '
    /^#1 \[/ { split("", links) }
    match($0, /docker-desktop:\/\/dashboard\/build\/[^[:space:]]+/) { links[substr($0, RSTART, RLENGTH)] = 1 }
    END { for (link in links) print link }
  ' "$1" | sort | while IFS= read -r link; do
    ref=${link##*/}
    builder=${link#docker-desktop://dashboard/build/}
    builder=${builder%%/*}
    printf 'docker buildx history logs --builder %s %s\n' "$builder" "$ref"
    printf 'docker buildx history open --builder %s %s\n' "$builder" "$ref"
  done
}

write_distinct_mixin_kit_versions() {
  set_kit_yaml_version "$repo/mixins/crystal/crystal-mixin.yaml" 0.7.0
  set_kit_yaml_version "$repo/mixins/github/github-mixin.yaml" 0.3.0
  set_kit_yaml_version "$repo/mixins/credentials/openai/creds-openai.yaml" 0.4.0
  set_kit_yaml_version "$repo/mixins/credentials/openai-account/creds-openai-account.yaml" 0.5.0
  set_kit_yaml_version "$repo/mixins/credentials/opencode/creds-opencode.yaml" 0.2.0
  set_kit_yaml_version "$repo/mixins/vim/vim-mixin.yaml" 0.1.0
  set_kit_yaml_version "$repo/mixins/network-policy/network-policy-mixin.yaml" 0.6.0
  set_kit_yaml_version "$repo/mixins/python3/python3-mixin.yaml" 0.8.0
}
