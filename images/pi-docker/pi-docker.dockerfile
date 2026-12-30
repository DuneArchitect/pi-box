# syntax=docker/dockerfile:1

# Image for the `pi-docker` docker sandbox Workload Kit:
# Runs the Pi coding agent on the `agent-shell-docker` Base image.
#
# Built through the Kit descriptor (pi-docker.yaml), which supplies PI_VERSION, BASE_IMAGE, and PI_KIT_CONTEXT_IMAGE.
# Build from the repo root, on the agent-shell-docker and pi-kit-context built in the same run, with:
#   bin/release build pi-docker

# agent-shell-docker Base image, replaced by bin/release as name:tag@sha256:<digest>
ARG BASE_IMAGE=dunearchitect/pi-box:agent-shell-docker
# pi-kit-context extension image, replaced by bin/release as name:tag@sha256:<digest>
ARG PI_KIT_CONTEXT_IMAGE=dunearchitect/pi-box:pi-kit-context

# pi-kit-context source stage: the extension source is copied out of it
FROM ${PI_KIT_CONTEXT_IMAGE} AS pi-kit-context

# Node source stage: the node binary and npm are copied out of it
FROM dhi.io/node:24-debian13-dev AS node

# Pi's official installer, bind-mounted into the install step
FROM scratch AS pi-installer
ADD --chmod=0644 https://pi.dev/install.sh /install.sh

FROM ${BASE_IMAGE}
ARG TARGETARCH

USER root

# Debian Packages needed by Pi on top of agent-shell-docker
# (apt requires "locked" build cache, it cannot handle concurrent builds)
# (fd-find ships as `fdfind` on Debian; symlinked to `fd` for Pi's tooling)
RUN --mount=type=cache,id=apt-trixie-${TARGETARCH},target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=apt-lists-trixie-${TARGETARCH},target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Cache::archives=/var/cache/apt/buildkit install -y --no-install-recommends \
        fd-find \
        libstdc++6 \
    && mkdir -p /usr/local/bin \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && fd --version \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Node runtime copied from the node stage, with npm/npx wired onto PATH.
# Fails the build if Node is older than Pi's minimum (22.19)
COPY --link --from=node /usr/bin/node /usr/local/bin/node
COPY --link --from=node /usr/lib/nodejs/npm /usr/local/lib/nodejs/npm
RUN ln -s ../lib/nodejs/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/nodejs/npm/bin/npx-cli.js /usr/local/bin/npx \
    && node -e 'const [maj, min] = process.versions.node.split(".").map(Number); if (maj < 22 || (maj === 22 && min < 19)) { console.error("Pi needs Node >= 22.19; found " + process.versions.node); process.exit(1); }' \
    && npm --version \
    && npx --version

# pi-kit-context extension, copied on every boot into Pi's extensions directory
# by the lifecycle@1 startup hook in pi-docker.yaml
COPY --link --from=pi-kit-context /opt/pi-kit-context/ /opt/pi-kit-context/

# Pi is installed to /opt so as to not conflict with the host-mounted Pi agent directory (/home/agent/.pi/agent)
# (`install -d` creates a directory, -o(wned) by the 'agent' user and in its -g(roup))
ARG PI_INSTALL_DIR=/opt/pi
RUN install -d -o agent -g agent "$PI_INSTALL_DIR"

USER agent

# Installs Pi as the agent user into /opt/pi, then verifies the installed version matches
# the "provides" described in pi-docker.yaml, passed in as PI_VERSION.
# Also verifies `pi` resolves to /opt/pi and nothing was installed into /home/agent/.pi/agent.
# (In practice PI_VERSION is set by ./resolve-args during bin/release)
ARG PI_VERSION
RUN --mount=type=bind,from=pi-installer,source=/install.sh,target=/tmp/pi-install.sh \
    --mount=type=cache,target=/tmp/npm-cache,uid=1000,gid=1000,sharing=locked \
    fail() { echo "$*" >&2; exit 1; } \
    && { [ -n "$PI_VERSION" ] || fail "piVersion kit arg is required"; } \
    && PI_CODING_AGENT_DIR="$PI_INSTALL_DIR" npm_config_cache=/tmp/npm-cache sh /tmp/pi-install.sh \
    && installed="$(cat "$PI_INSTALL_DIR/install/current-version")" \
    && { [ "$installed" = "$PI_VERSION" ] \
         || fail "piVersion mismatch: kit arg piVersion=$PI_VERSION, but pi.dev/install.sh installed $installed. Set piVersion=$installed."; } \
    && { pi_path="$(readlink -f "$(command -v pi)")"; [ "$pi_path" = "$PI_INSTALL_DIR/bin/pi" ] \
         || fail "pi resolves to '$pi_path', expected $PI_INSTALL_DIR/bin/pi"; } \
    && { pi_version="$(pi --version)"; [[ "$pi_version" == *"$PI_VERSION"* ]] \
         || fail "pi --version reports '$pi_version', expected $PI_VERSION"; } \
    && { [ ! -e /home/agent/.pi/agent/install ] && [ ! -e /home/agent/.pi/agent/bin/pi ] \
         || fail "pi.dev/install.sh wrote into /home/agent/.pi/agent, ignoring PI_CODING_AGENT_DIR=$PI_INSTALL_DIR"; } \
    && mkdir -p /home/agent/.pi/agent/sessions /home/agent/.pi/agent/extensions

# Kit context directories: each Kit's lifecycle@1 files write its Kit context here,
# for pi-kit-context to read.
RUN mkdir -p /home/agent/.local/share/pi-kit-context/workload /home/agent/.local/share/pi-kit-context/mixins

ENV PI_CODING_AGENT_DIR=/home/agent/.pi/agent
# Place ~/.pi/agent/bin last on PATH so Pi doesn't prepend it, which
# may conflict with a host mounted installation of Pi
ENV PATH="${PATH}:${PI_CODING_AGENT_DIR}/bin"

LABEL org.opencontainers.image.title="pi-docker" \
      org.opencontainers.image.description="sbx Workload Kit running the Pi coding agent on agent-shell-docker" \
      org.opencontainers.image.base.name="dunearchitect/pi-box:agent-shell-docker" \
      com.docker.sandboxes.flavor="pi-docker" \
      com.docker.sandboxes.start-docker="true"

ENTRYPOINT ["pi"]
