source "${BASH_SOURCE[0]%/*}/common.bash"

PIBOX_REPOSITORY=dunearchitect/pi-box

docker_socket() {
  local host=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
  [[ $host == unix://* ]] || return 1
  printf '%s\n' "${host#unix://}"
}

pibox_tags() {
  docker image ls --format '{{.Repository}}:{{.Tag}}' "$PIBOX_REPOSITORY"
}

local_build_tags() {
  local image
  for image in $(images_in "$PROJECT_ROOT"); do
    docker image ls --format '{{.Repository}}:{{.Tag}}' "$image"
  done
}

remove_tags() {
  [[ $# -eq 0 ]] || docker image rm "$@" > /dev/null
}

require_integration_preconditions() {
  command -v jq > /dev/null || fail "integration tests need jq"
  command -v curl > /dev/null || fail "integration tests need curl"
  local driver
  driver=$(docker info --format '{{json .DriverStatus}}' 2> /dev/null) \
    || fail "integration tests need a running Docker daemon"
  [[ $driver == *io.containerd.snapshotter.v1* ]] \
    || fail "integration tests need Docker's containerd image store"
  docker_socket > /dev/null \
    || fail "integration tests need a Docker context on a unix:// socket"
  local leftovers
  leftovers=$(pibox_tags; local_build_tags)
  [[ -z $leftovers ]] \
    || fail "integration tests refuse to run while these tags exist locally; remove them first:
docker image rm $(echo $leftovers)"
  touch "$BATS_FILE_TMPDIR/owns-tags"
}

owns_tags() {
  [[ -e $BATS_FILE_TMPDIR/owns-tags ]]
}

image_exists() {
  docker image inspect "$1" > /dev/null 2>&1
}

assert_image_exists() {
  image_exists "$1" || fail "expected image $1 to exist locally"
}

refute_image_exists() {
  ! image_exists "$1" || fail "expected image $1 not to exist locally"
}

image_label() {
  docker image inspect --format "{{index .Config.Labels \"$2\"}}" "$1"
}

image_manifests() {
  curl -fsS --unix-socket "$(docker_socket)" "http://localhost/images/$1/json?manifests=1"
}

show_build_steps() {
  local grey= reset=
  if [[ -n ${BIN_TEST_COLOR-} ]]; then
    grey='\033[90m'
    reset='\033[0m'
  fi
  awk -v grey="$grey" -v reset="$reset" \
    '/^#[0-9]+ \[/ && !seen[$1]++ { print grey $0 reset; fflush() }' >&3
}

build_showing_steps() {
  local capture=$1
  shift
  {
    local status=0
    release "$@" 3>&- 2>&1 > "$capture/stdout" || status=$?
    printf '%s\n' "$status" > "$capture/status"
  } | tee "$capture/stderr" | show_build_steps
  [[ $(<"$capture/status") -eq 0 ]] || fail "bin/release $* failed; last lines of its output:
$(tail -n 20 "$capture/stderr")"
}
