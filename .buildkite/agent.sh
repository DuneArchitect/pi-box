#!/bin/sh
set -eu

repo=$(git rev-parse --show-toplevel)
image=pi-box-buildkite-agent
container=pi-box-buildkite-agent

case "${1:-}" in
    build)
        docker build -f "$repo/.buildkite/agent.Dockerfile" -t "$image" "$repo/.buildkite"
        ;;
    run)
        : "${BUILDKITE_AGENT_TOKEN:?export BUILDKITE_AGENT_TOKEN before starting the agent}"
        docker run -d \
            --name "$container" \
            --restart unless-stopped \
            -e BUILDKITE_AGENT_TOKEN \
            -v /var/run/docker.sock:/var/run/docker.sock \
            "$image"
        ;;
    *)
        echo "usage: $0 build|run" >&2
        exit 2
        ;;
esac
