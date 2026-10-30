# syntax=docker/dockerfile:1

FROM dunearchitect/pi-box:agent-shell

LABEL org.opencontainers.image.title="agent-shell-docker" \
      org.opencontainers.image.description="Minimal base image for sbx agent harnesses with a Docker engine" \
      org.opencontainers.image.base.name="dunearchitect/pi-box:agent-shell" \
      com.docker.sandboxes.flavor="shell-docker" \
      com.docker.sandboxes.base="dunearchitect/pi-box:agent-shell" \
      com.docker.sandboxes.start-docker="true"

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

USER root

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

ENV NO_PROXY=${NO_PROXY},172.16.0.0/12 \
    no_proxy=${no_proxy},172.16.0.0/12

USER agent
