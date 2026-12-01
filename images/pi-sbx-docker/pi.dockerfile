# syntax=docker/dockerfile:1

# Image for the `pi-sbx-docker` docker sandbox Workload Kit:
# Runs the Pi coding agent on the `agent-shell-docker` Base image.
#
# Built through the Kit descriptor (pi.yaml), which supplies PI_VERSION and BASE_IMAGE.
# Build from the repo root, on the agent-shell-docker built in the same run, with:
#   bin/release build pi-sbx-docker

# agent-shell-docker Base image, replaced by bin/release as name:tag@sha256:<digest>
ARG BASE_IMAGE=dunearchitect/pi-box:agent-shell-docker

# Node source stage: the node binary and npm are copied out of it
FROM dhi.io/node:24-debian13-dev AS node

# Pi's official installer, bind-mounted into the install step
FROM scratch AS pi-installer
ADD --chmod=0644 https://pi.dev/install.sh /install.sh

FROM scratch AS gh-keyring
ADD --chmod=0644 https://cli.github.com/packages/githubcli-archive-keyring.gpg /keyring.gpg

FROM ${BASE_IMAGE}

USER root

# Debian Packages needed by Pi on top of agent-shell-docker
# (apt requires "locked" build cache, it cannot handle concurrent builds)
# (fd-find ships as `fdfind` on Debian; symlinked to `fd` for Pi's tooling)
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    --mount=type=bind,from=gh-keyring,source=/keyring.gpg,target=/tmp/gh-keyring.gpg \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/tmp/gh-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        fd-find \
        gh \
        libstdc++6 \
    && mkdir -p /usr/local/bin \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && fd --version \
    && gh --version \
    && rm -rf /etc/apt/sources.list.d/github-cli.list /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

RUN git config --system --add url.https://github.com/.insteadOf git@github.com: \
    && git config --system --add url.https://github.com/.insteadOf ssh://git@github.com/ \
    && git config --system user.name "Duncan Idaho" \
    && git config --system user.email duncan@agent.test

# Node runtime copied from the node stage, with npm/npx wired onto PATH.
# Fails the build if Node is older than Pi's minimum (22.19)
COPY --link --from=node /usr/bin/node /usr/local/bin/node
COPY --link --from=node /usr/lib/nodejs/npm /usr/local/lib/nodejs/npm
RUN ln -s ../lib/nodejs/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/nodejs/npm/bin/npx-cli.js /usr/local/bin/npx \
    && node -e 'const [maj, min] = process.versions.node.split(".").map(Number); if (maj < 22 || (maj === 22 && min < 19)) { console.error("Pi needs Node >= 22.19; found " + process.versions.node); process.exit(1); }' \
    && npm --version \
    && npx --version

# Environment Variables: disable telemetry and pin Pi's config and session dirs
ENV PI_TELEMETRY=0 \
    PI_CODING_AGENT_DIR=/home/agent/.pi/agent \
    PI_CODING_AGENT_SESSION_DIR=/home/agent/.pi/agent/sessions

USER agent

# Installs Pi as the agent user, then verifies the installed version matches
# the "provides" described in pi.yaml, passed in as PI_VERSION.
# (In practice this is set by ./resolve_args during bin/release)
ARG PI_VERSION
RUN --mount=type=bind,from=pi-installer,source=/install.sh,target=/tmp/pi-install.sh \
    --mount=type=cache,target=/tmp/npm-cache,uid=1000,gid=1000,sharing=locked \
    test -n "$PI_VERSION" \
    && npm_config_cache=/tmp/npm-cache sh /tmp/pi-install.sh \
    && installed="$(cat "$PI_CODING_AGENT_DIR/install/current-version")" \
    && { [ "$installed" = "$PI_VERSION" ] \
         || { echo "piVersion mismatch: kit arg piVersion=$PI_VERSION, but pi.dev/install.sh installed $installed. Set piVersion=$installed." >&2; exit 1; }; } \
    && test "$(command -v pi)" = /home/agent/.local/bin/pi \
    && [[ "$(pi --version)" == *"$PI_VERSION"* ]] \
    && mkdir -p "$PI_CODING_AGENT_SESSION_DIR"

LABEL org.opencontainers.image.title="pi-sbx-docker" \
      org.opencontainers.image.description="sbx Workload Kit running the Pi coding agent on agent-shell-docker" \
      org.opencontainers.image.base.name="dunearchitect/pi-box:agent-shell-docker" \
      com.docker.sandboxes.flavor="pi-docker" \
      com.docker.sandboxes.start-docker="true"

ENTRYPOINT ["pi"]
