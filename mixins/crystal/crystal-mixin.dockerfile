# syntax=docker/dockerfile:1

FROM scratch AS crystal-amd64
ARG CRYSTAL_VERSION
ARG CRYSTAL_PACKAGE_ITERATION
ARG CRYSTAL_SHA256_AMD64
ADD --checksum=sha256:${CRYSTAL_SHA256_AMD64} \
    https://github.com/crystal-lang/crystal/releases/download/${CRYSTAL_VERSION}/crystal-${CRYSTAL_VERSION}-${CRYSTAL_PACKAGE_ITERATION}-linux-x86_64-bundled.tar.gz /crystal.tar.gz

FROM scratch AS crystal-arm64
ARG CRYSTAL_VERSION
ARG CRYSTAL_PACKAGE_ITERATION
ARG CRYSTAL_SHA256_ARM64
ADD --checksum=sha256:${CRYSTAL_SHA256_ARM64} \
    https://github.com/crystal-lang/crystal/releases/download/${CRYSTAL_VERSION}/crystal-${CRYSTAL_VERSION}-${CRYSTAL_PACKAGE_ITERATION}-linux-aarch64-bundled.tar.gz /crystal.tar.gz

FROM crystal-${TARGETARCH} AS archive

FROM --platform=$BUILDPLATFORM dhi.io/debian-base:trixie-dev AS unpack
ARG CRYSTAL_VERSION
ARG CRYSTAL_PACKAGE_ITERATION
COPY --from=archive /crystal.tar.gz /tmp/crystal.tar.gz
RUN mkdir -p /tmp/crystal /out/opt /out/usr/local/bin \
    && tar -xzf /tmp/crystal.tar.gz --no-same-owner -C /tmp/crystal \
    && mv "/tmp/crystal/crystal-${CRYSTAL_VERSION}-${CRYSTAL_PACKAGE_ITERATION}" /out/opt/crystal \
    && test -x /out/opt/crystal/bin/crystal \
    && test -x /out/opt/crystal/bin/shards \
    && ln -s /opt/crystal/bin/crystal /out/usr/local/bin/crystal \
    && ln -s /opt/crystal/bin/shards /out/usr/local/bin/shards

FROM scratch
COPY --from=unpack /out/ /
