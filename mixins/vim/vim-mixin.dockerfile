# syntax=docker/dockerfile:1

# resolve-args chooses a stable Vim tag and fzf release for each build, then
# supplies the exact source/archive digests used by these checksum-verified ADDs.
FROM scratch AS vim-source
ARG VIM_VERSION
ARG VIM_SHA256
ADD --checksum=sha256:${VIM_SHA256} \
    https://github.com/vim/vim/archive/refs/tags/v${VIM_VERSION}.tar.gz /vim.tar.gz

FROM scratch AS fzf-amd64
ARG FZF_VERSION
ARG FZF_SHA256_AMD64
ADD --checksum=sha256:${FZF_SHA256_AMD64} \
    https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_amd64.tar.gz /fzf.tar.gz

FROM scratch AS fzf-arm64
ARG FZF_VERSION
ARG FZF_SHA256_ARM64
ADD --checksum=sha256:${FZF_SHA256_ARM64} \
    https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_arm64.tar.gz /fzf.tar.gz

FROM fzf-${TARGETARCH} AS fzf

# Build Vim for the target platform. Keep its dynamic dependencies to the
# Debian runtime libraries already present in the Workload Kit Base images.
FROM dhi.io/debian-base:trixie-dev AS build

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
USER root

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        libncurses-dev \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

ARG VIM_VERSION
ARG FZF_VERSION

COPY --from=vim-source /vim.tar.gz /tmp/vim.tar.gz
COPY --from=fzf /fzf.tar.gz /tmp/fzf.tar.gz

RUN mkdir -p /tmp/vim /tmp/fzf \
    && tar -xzf /tmp/vim.tar.gz --strip-components=1 -C /tmp/vim \
    && tar -xzf /tmp/fzf.tar.gz -C /tmp/fzf fzf \
    && cd /tmp/vim/src \
    && ./configure \
        --prefix=/opt/vim \
        --with-features=huge \
        --with-tlib=tinfo \
        --enable-multibyte \
        --enable-terminal \
        --enable-gui=no \
        --enable-gpm=no \
        --without-x \
        --disable-acl \
        --disable-netbeans \
        --disable-nls \
        --disable-xattr \
        --disable-xsmp \
        --disable-xsmp-interact \
        --disable-xim \
    && make -j2 \
    && make install \
    && /opt/vim/bin/vim --version | grep -q '+clipboard_provider' \
    && actual_vim_version=$(/opt/vim/bin/vim -Nu NONE -n -i NONE -es \
         -c 'call writefile([printf("%d.%d.%04d", v:versionlong / 1000000, (v:versionlong / 10000) % 100, v:versionlong % 10000)], "/tmp/vim-version")' \
         -c 'qa!' \
         && cat /tmp/vim-version) \
    && test "$actual_vim_version" = "$VIM_VERSION" \
    && test -f "$(find /opt/vim/share/vim -path '*/pack/dist/opt/osc52/plugin/osc52.vim' -print -quit)" \
    && ! ldd /opt/vim/bin/vim | grep -q 'not found' \
    && test "$(/tmp/fzf/fzf --version | awk '{print $1}')" = "$FZF_VERSION" \
    && mkdir -p /out/opt /out/usr/local/bin \
    && cp -a /opt/vim /out/opt/vim \
    && install -m 0755 /tmp/fzf/fzf /out/usr/local/bin/fzf \
    && for command in vim vi view vimdiff; do \
         ln -s /opt/vim/bin/vim "/out/usr/local/bin/$command"; \
       done

FROM scratch
COPY --from=build /out/ /
