source "${BASH_SOURCE[0]%/*}/common.bash"

unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"
