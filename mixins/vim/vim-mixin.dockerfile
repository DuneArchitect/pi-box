# syntax=docker/dockerfile:1

# Build Vim and obtain fzf from the same Debian release used by the Base images.
# Only their runtime files are copied into the Mixin Kit overlay.
FROM dhi.io/debian-base:trixie-dev AS build

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
USER root

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update --error-on=any \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        curl \
        fzf \
        libncurses-dev \
    && rm -rf /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Follow upstream Vim and Debian fzf releases; this personal Kit intentionally
# does not pin their versions.
ADD https://github.com/vim/vim/archive/refs/heads/master.tar.gz /tmp/vim.tar.gz

RUN mkdir -p /tmp/vim \
    && tar -xzf /tmp/vim.tar.gz --strip-components=1 -C /tmp/vim \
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
    && test -f "$(find /opt/vim/share/vim -path '*/pack/dist/opt/osc52/plugin/osc52.vim' -print -quit)" \
    && ! ldd /opt/vim/bin/vim | grep -q 'not found' \
    && mkdir -p /out/opt /out/usr/local/bin \
    && cp -a /opt/vim /out/opt/vim \
    && install -m 0755 /usr/bin/fzf /out/usr/local/bin/fzf \
    && for command in vim vi view vimdiff; do \
         ln -s /opt/vim/bin/vim "/out/usr/local/bin/$command"; \
       done

FROM scratch
COPY --from=build /out/ /
