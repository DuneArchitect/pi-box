# syntax=docker/dockerfile:1

# Base image for a `agent-shell-docker` docker sandbox kit:
# Builds on agent-shell and adds Docker Engine, the CLI, and the buildx and compose plugins.

FROM dunearchitect/pi-box:agent-shell
ARG TARGETARCH

LABEL org.opencontainers.image.title="agent-shell-docker" \
      org.opencontainers.image.description="Minimal Base image for sbx agent harnesses with a Docker engine" \
      org.opencontainers.image.base.name="dunearchitect/pi-box:agent-shell" \
      com.docker.sandboxes.flavor="shell-docker"

# Strict bash for RUN steps: stop on errors, unset variables, and pipe failures
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# Use root user for package installs
USER root

# Docker Engine packages. Rebuilds only when the Base image or this command changes
# (apt requires "locked" build cache, it cannot handle concurrent builds)
# - Adds `agent` to the `docker` group so it can use the daemon without sudo
RUN --mount=type=cache,id=apt-trixie-${TARGETARCH},target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=apt-lists-trixie-${TARGETARCH},target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Cache::archives=/var/cache/apt/buildkit install -y --no-install-recommends \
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
