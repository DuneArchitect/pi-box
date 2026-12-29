# syntax=docker/dockerfile:1

# Base image for a minimal `agent-shell` docker sandbox kit:
# Includes the the non-root `agent` user and some basic tools.

ARG BASE_IMAGE=dhi.io/debian-base:trixie-dev

FROM ${BASE_IMAGE} AS base

# Redeclare ARGs for use in this STAGE
ARG BASE_IMAGE
ARG TARGETARCH

LABEL org.opencontainers.image.title="agent-shell" \
      org.opencontainers.image.description="Minimal Base image for docker sbx kits" \
      org.opencontainers.image.base.name="${BASE_IMAGE}" \
      com.docker.sandboxes.flavor="shell"

# Strict bash for RUN steps: stop on errors, unset variables, and pipe failures
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

USER root

RUN --mount=type=cache,id=apt-trixie-${TARGETARCH},target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=apt-lists-trixie-${TARGETARCH},target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Cache::archives=/var/cache/apt/buildkit install -y --no-install-recommends \
        build-essential \
        libgmp-dev \
        libssl-dev \
        libxml2-dev \
        libyaml-dev \
        pkg-config \
        zlib1g-dev \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Debian Packages. Rebuilds only when the Base image or this command changes
# (apt requires "locked" build cache, it cannot handle concurrent builds)
# - 'set tags=' in vimrc.tiny mitigates CVE-2026-41411 by disabling tag lookup.
#   Remove once Debian's security tracker marks this fixed for trixie.
RUN --mount=type=cache,id=apt-trixie-${TARGETARCH},target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=apt-lists-trixie-${TARGETARCH},target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Cache::archives=/var/cache/apt/buildkit install -y --no-install-recommends \
        bash \
        bash-completion \
        ca-certificates \
        curl \
        git \
        jq \
        less \
        openssh-client \
        passwd \
        procps \
        psmisc \
        ripgrep \
        sudo \
        tini \
        vim-tiny \
    && update-ca-certificates \
    && printf '%s\n' 'set tags=' >> /etc/vim/vimrc.tiny \
    && git config --system init.defaultBranch main \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old


# Adds agent account w. passwordless sudo, writable dirs, bash completions, and a custom shell prompt
RUN groupadd --gid 1000 agent \
    && useradd --uid 1000 --gid 1000 --no-log-init --create-home \
        --home-dir /home/agent --shell /bin/bash agent \
    && printf '%s\n' 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent \
    && printf '%s\n' 'Defaults:agent env_keep += "http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY SSL_CERT_FILE CURL_CA_BUNDLE REQUESTS_CA_BUNDLE GIT_SSL_CAINFO NODE_EXTRA_CA_CERTS"' > /etc/sudoers.d/proxyconfig \
    && chmod 0440 /etc/sudoers.d/agent /etc/sudoers.d/proxyconfig \
    && visudo -c \
    && mkdir -p \
        /home/agent/workspace \
        /home/agent/.local/bin \
        /home/agent/.local/share \
        /home/agent/.local/state \
        /home/agent/.config \
        /home/agent/.cache \
        /home/agent/.docker/sandbox/locks \
    && touch /etc/sandbox-persistent.sh \
    && chown agent:agent /etc/sandbox-persistent.sh \
    && chmod 0644 /etc/sandbox-persistent.sh \
    && printf '%s\n' 'if [ -f /etc/sandbox-persistent.sh ]; then . /etc/sandbox-persistent.sh; fi' >> /home/agent/.bashrc \
    && printf '%s\n' "alias ls='ls --color=auto'" 'alias vim=vi' >> /home/agent/.bashrc \
    && chown -R agent:agent /home/agent \
    && chmod 0750 /home/agent \
    && cat >> /home/agent/.bashrc <<'EOF'
if [ -r /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
fi
if [ -f /usr/lib/git-core/git-sh-prompt ]; then . /usr/lib/git-core/git-sh-prompt; fi
type __git_ps1 >/dev/null 2>&1 || __git_ps1() { :; }
__sbx_status() { if [ $? -eq 0 ]; then __sbx_c=32; else __sbx_c=31; fi; __sbx_g=$(__git_ps1 "%s"); }
PROMPT_COMMAND=__sbx_status
PS1='\[\e[2m\]\A\[\e[0m\] \[\e[34m\]\w${__sbx_g:+(}\[\e[33m\]${__sbx_g}\[\e[34m\]${__sbx_g:+)}\[\e[0m\] \[\e[${__sbx_c}m\]\$\[\e[0m\] '
EOF

# Environment Variables
ENV HOME=/home/agent \
    USER=agent \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PATH=/home/agent/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    BASH_ENV=/etc/sandbox-persistent.sh \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
    CURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt \
    REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt \
    GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt \
    NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt \
    NO_PROXY=localhost,127.0.0.1,::1 \
    no_proxy=localhost,127.0.0.1,::1 \
    EDITOR=vi \
    VISUAL=vi

USER agent
WORKDIR /home/agent/workspace

# tini: a tiny init that runs as PID 1 and launches CMD as its child.
# Reaps orphaned zombie processes and forwards signals to CMD
# (lets `docker stop` shut the container down cleanly)
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/bin/bash"]
