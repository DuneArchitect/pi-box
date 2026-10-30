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

FROM --platform=$BUILDPLATFORM dhi.io/node:24-debian13-dev AS deps
WORKDIR /out/opt/pi
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/tmp/npm-cache,sharing=locked \
    npm ci --ignore-scripts --omit=dev --no-audit --no-fund --cache /tmp/npm-cache \
 && chown -R 0:0 /out
ARG PI_VERSION
RUN node -e 'const v = require("./node_modules/@earendil-works/pi-coding-agent/package.json").version; if (v !== process.env.PI_VERSION) { console.error("package-lock.json resolves pi " + v + " but the Kit pins " + process.env.PI_VERSION); process.exit(1); }'

FROM dhi.io/sbx-templates:shell
USER root
RUN node -e 'const [maj, min] = process.versions.node.split(".").map(Number); if (maj < 22 || (maj === 22 && min < 19)) { console.error("Pi needs Node >= 22.19; the base has " + process.versions.node); process.exit(1); }' \
 && install -d -o 1000 -g 1000 /home/agent/.pi /home/agent/.pi/agent
COPY --link --from=deps /out/opt/pi /opt/pi
ARG PI_VERSION
RUN ln -s /opt/pi/node_modules/.bin/pi /usr/local/bin/pi \
 && test "$(command -v pi)" = /usr/local/bin/pi \
 && scratch="$(mktemp -d)" \
 && HOME="$scratch" PI_CODING_AGENT_DIR="$scratch" PI_OFFLINE=1 pi --version | grep -qF "${PI_VERSION}" \
 && rm -rf "$scratch" \
 && ! find /home/agent -uid 0 | grep -q .
ENV IS_SANDBOX=1 \
    PI_CODING_AGENT_DIR=/home/agent/.pi/agent \
    PI_CODING_AGENT_SESSION_DIR=/home/agent/.pi/agent/sessions \
    PI_SKIP_VERSION_CHECK=1 \
    PI_TELEMETRY=0
USER agent
WORKDIR /home/agent/workspace
ENTRYPOINT ["pi"]
CMD []
