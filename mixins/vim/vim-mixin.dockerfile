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

FROM dhi.io/debian-base:trixie-dev AS fzf-install

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
USER root
ARG FZF_VERSION

COPY --from=fzf /fzf.tar.gz /tmp/fzf.tar.gz

RUN mkdir -p /tmp/fzf /out/usr/local/bin \
    && tar -xzf /tmp/fzf.tar.gz -C /tmp/fzf fzf \
    && test "$(/tmp/fzf/fzf --version | awk '{print $1}')" = "$FZF_VERSION" \
    && install -m 0755 /tmp/fzf/fzf /out/usr/local/bin/fzf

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

COPY --from=vim-source /vim.tar.gz /tmp/vim.tar.gz

RUN mkdir -p /tmp/vim \
    && tar -xzf /tmp/vim.tar.gz --strip-components=1 -C /tmp/vim \
    && cd /tmp/vim/src \
    && ./configure \
        --prefix=/opt/vim \
        --enable-fail-if-missing \
        --with-features=huge \
        --with-tlib=tinfo \
        --enable-terminal \
        --enable-gui=no \
        --enable-gpm=no \
        --without-x \
        --without-wayland \
        --disable-pixman \
        --disable-canberra \
        --disable-libsodium \
        --disable-acl \
        --disable-netbeans \
        --disable-nls \
        --disable-xattr \
        --disable-xsmp \
        --disable-xsmp-interact \
        --disable-xim \
    && make -j"$(nproc)" \
    && make install DESTDIR=/out

ARG VIM_VERSION

RUN /out/opt/vim/bin/vim --version | grep -q '+clipboard_provider' \
    && actual_vim_version=$(/out/opt/vim/bin/vim -Nu NONE -n -i NONE -es \
         -c 'call writefile([printf("%d.%d.%04d", v:versionlong / 1000000, (v:versionlong / 10000) % 100, v:versionlong % 10000)], "/tmp/vim-version")' \
         -c 'qa!' \
         && cat /tmp/vim-version) \
    && test "$actual_vim_version" = "$VIM_VERSION" \
    && test -f "$(find /out/opt/vim/share/vim -path '*/pack/dist/opt/osc52/plugin/osc52.vim' -print -quit)" \
    && ldd /out/opt/vim/bin/vim > /tmp/vim-ldd \
    && ! grep -q 'not found' /tmp/vim-ldd \
    && mkdir -p /out/usr/local/bin \
    && for command in vim vi view vimdiff; do \
         ln -s /opt/vim/bin/vim "/out/usr/local/bin/$command"; \
       done

FROM scratch
COPY --from=build /out/ /
COPY --from=fzf-install /out/ /
