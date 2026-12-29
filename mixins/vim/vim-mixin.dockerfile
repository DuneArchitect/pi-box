# syntax=docker/dockerfile:1

# Image for the `vim-mixin` docker sandbox Mixin Kit:
# Provides Vim built from source and a prebuilt fzf, as files copied onto a Base image.
#
# resolve-args chooses a stable Vim tag and fzf release for each build, and supplies
# VIM_VERSION, VIM_SHA256, FZF_VERSION and FZF_SHA256_AMD64/ARM64.
# (The exact source/archive digests are used by the checksum-verified ADDs below)

# Vim source stage: tarball of the chosen Vim tag, checksum-verified
FROM scratch AS vim-source
ARG VIM_VERSION
ARG VIM_SHA256
ADD --checksum=sha256:${VIM_SHA256} \
    https://github.com/vim/vim/archive/refs/tags/v${VIM_VERSION}.tar.gz /vim.tar.gz

# fzf archive stages: release tarball per target architecture, checksum-verified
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

# fzf archive for the target platform, selected by TARGETARCH
FROM fzf-${TARGETARCH} AS fzf

# fzf install stage: unpacks the archive and stages the binary under /out
# Fails the build if the unpacked fzf is not the requested FZF_VERSION
FROM dhi.io/debian-base:trixie-dev AS fzf-install

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
USER root
ARG FZF_VERSION

COPY --from=fzf /fzf.tar.gz /tmp/fzf.tar.gz

RUN mkdir -p /tmp/fzf /out/usr/local/bin \
    && tar -xzf /tmp/fzf.tar.gz -C /tmp/fzf fzf \
    && test "$(/tmp/fzf/fzf --version | awk '{print $1}')" = "$FZF_VERSION" \
    && install -m 0755 /tmp/fzf/fzf /out/usr/local/bin/fzf

# Vim build stage: compiles Vim for the target platform and stages it under /out
# (dynamic dependencies are kept to the Debian runtime libraries already present in the Workload Kit Base images)
FROM dhi.io/debian-base:trixie-dev AS build
ARG TARGETARCH

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
USER root

# Debian Packages needed to build Vim
# (apt requires "locked" build cache, it cannot handle concurrent builds)
RUN --mount=type=cache,id=apt-trixie-${TARGETARCH},target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=apt-lists-trixie-${TARGETARCH},target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Cache::archives=/var/cache/apt/buildkit install -y --no-install-recommends \
        build-essential \
        libncurses-dev

COPY --from=vim-source /vim.tar.gz /tmp/vim.tar.gz

# Configures a terminal-only Vim (no GUI, X11, or Wayland), installed under /opt/vim in /out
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

# Verifies the build, then links the Vim commands onto PATH.
# Checks +clipboard_provider, the bundled osc52 plugin, no missing shared libraries,
# and that the built version matches the "provides" version, passed in as VIM_VERSION.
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
    && ln -s /opt/vim/bin/vim /out/usr/local/bin/vi \
    && for command in vim view vimdiff ex rview rvim xxd; do \
         ln -s "/opt/vim/bin/$command" "/out/usr/local/bin/$command"; \
       done

# Mixin Kit layer: only the compiled Vim and fzf files
FROM scratch
COPY --from=build /out/ /
COPY --from=fzf-install /out/ /
