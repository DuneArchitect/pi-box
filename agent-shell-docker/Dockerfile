# syntax=docker/dockerfile:1

# Base image for a `agent-shell-docker` docker sandbox kit:
# Builds on agent-shell and adds Docker Engine, the CLI, and the buildx and compose plugins.
#
# Build (multi-arch, with SBOM + provenance) and push:
#   docker buildx build \
#     --platform linux/amd64,linux/arm64 \
#     --sbom=true --provenance=mode=max \
#     -t dunearchitect/pi-box:agent-shell-docker \
#     -t dunearchitect/pi-box:agent-shell-docker_<version> .
#
#   docker push -a dunearchitect/pi-box

FROM dunearchitect/pi-box:agent-shell

LABEL org.opencontainers.image.title="agent-shell-docker" \
      org.opencontainers.image.description="Minimal base image for sbx agent harnesses with a Docker engine" \
      org.opencontainers.image.base.name="dunearchitect/pi-box:agent-shell" \
      com.docker.sandboxes.flavor="shell-docker" \
      com.docker.sandboxes.base="dunearchitect/pi-box:agent-shell" \
      com.docker.sandboxes.start-docker="true"

# Strict bash for RUN steps: stop on errors, unset variables, and pipe failures
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# Use root user for package installs
USER root

# Docker Engine packages. Rebuilds only when the base image or this command changes
# (apt requires "locked" build cache, it cannot handle concurrent builds)
# - Adds `agent` to the `docker` group so it can use the daemon without sudo
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        containerd.io \
        docker-buildx-plugin \
        docker-ce \
        docker-ce-cli \
        docker-compose-plugin \
        pigz \
    && groupadd -f docker \
    && usermod -aG docker agent \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Append Docker's default address range (172.16.0.0/12) to the proxy bypass list inherited
# from agent-shell, so traffic to nested containers does not go through the sandbox proxy
ENV NO_PROXY=${NO_PROXY},172.16.0.0/12 \
    no_proxy=${no_proxy},172.16.0.0/12

# Return to agent user; ENTRYPOINT and CMD are inherited from agent-shell
USER agent
