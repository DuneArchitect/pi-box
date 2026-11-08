# syntax=docker/dockerfile:1

# !!--Add the following:
# The ARG and RUN go after the pi install.  The labels and CMD don't create layers, so their position doesn't matter.
#
# ARG APT_LISTS_UPDATED=""
# USER root
# RUN apt-get update -qq
# USER agent
#
# CI then passes something that changes on each scheduled run, e.g. --build-arg APT_LISTS_UPDATED=$(date -u +%F).

FROM dhi.io/node:24-debian13-dev AS node

FROM scratch AS pi-installer
ADD --chmod=0644 https://pi.dev/install.sh /install.sh

FROM dunearchitect/pi-box:agent-shell

USER root

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        fd-find \
        libstdc++6 \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

COPY --link --from=node /usr/bin/node /usr/local/bin/node
COPY --link --from=node /usr/lib/nodejs/npm /usr/local/lib/nodejs/npm
RUN ln -s ../lib/nodejs/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/nodejs/npm/bin/npx-cli.js /usr/local/bin/npx \
    && node -e 'const [maj, min] = process.versions.node.split(".").map(Number); if (maj < 22 || (maj === 22 && min < 19)) { console.error("Pi needs Node >= 22.19; found " + process.versions.node); process.exit(1); }' \
    && npm --version

ENV PI_TELEMETRY=0 \
    PI_CODING_AGENT_DIR=/home/agent/.pi/agent \
    PI_CODING_AGENT_SESSION_DIR=/home/agent/.pi/agent/sessions

USER agent

ARG PI_VERSION
RUN --mount=type=bind,from=pi-installer,source=/install.sh,target=/tmp/pi-install.sh \
    --mount=type=cache,target=/tmp/npm-cache,uid=1000,gid=1000,sharing=locked \
    test -n "$PI_VERSION" \
    && npm_config_cache=/tmp/npm-cache sh /tmp/pi-install.sh \
    && test "$(cat "$PI_CODING_AGENT_DIR/install/current-version")" = "$PI_VERSION" \
    && test "$(command -v pi)" = /home/agent/.local/bin/pi \
    && [[ "$(pi --version)" == *"$PI_VERSION"* ]] \
    && mkdir -p "$PI_CODING_AGENT_SESSION_DIR"

LABEL com.docker.sandboxes.flavor="pi"

ENTRYPOINT ["pi"]
