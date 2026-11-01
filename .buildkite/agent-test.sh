#!/bin/sh
set -eu

repo=$(git rev-parse --show-toplevel)
dockerfile="$repo/.buildkite/agent.Dockerfile"
context="$repo/.buildkite"
image=pi-box-buildkite-agent:test
log=$(mktemp "${TMPDIR:-/tmp}/agent-test.XXXXXX")
trap 'rm -f "$log"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

echo "--- build"
docker build -f "$dockerfile" -t "$image" "$context"

echo "--- jq is the pinned binary"
[ "$(docker run --rm --entrypoint sh "$image" -c 'command -v jq')" = /usr/local/bin/jq ] \
    || fail "jq does not resolve to /usr/local/bin/jq"
docker run --rm --entrypoint jq "$image" --version

echo "--- docker buildx"
docker run --rm --entrypoint docker "$image" buildx version

echo "--- tools for pipeline scripts"
docker run --rm --entrypoint sh "$image" -c 'for t in sh git curl jq docker; do command -v "$t" || exit 1; done'

echo "--- checksum mismatch fails the build"
if docker build --no-cache --progress plain --build-arg JQ_VERSION=1.8.1 \
    -f "$dockerfile" -t "$image-mismatch" "$context" >"$log" 2>&1; then
    fail "build with a mismatched jq download succeeded"
fi
grep -q "digest mismatch" "$log" || {
    cat "$log" >&2
    fail "build failed, but not on a checksum mismatch"
}

echo "--- bake --print from a checkout"
git -C "$repo" archive HEAD \
    | docker run --rm -i \
        -v /var/run/docker.sock:/var/run/docker.sock \
        --entrypoint sh "$image" \
        -c 'mkdir -p /tmp/checkout && tar -x -C /tmp/checkout && cd /tmp/checkout && docker buildx bake --print'

echo "PASS"
