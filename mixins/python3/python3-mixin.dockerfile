# syntax=docker/dockerfile:1

FROM scratch AS python3-amd64
ARG PYTHON3_VERSION
ARG PYTHON3_BUILD_TAG
ARG PYTHON3_SHA256_AMD64
ADD --checksum=sha256:${PYTHON3_SHA256_AMD64} \
    https://github.com/astral-sh/python-build-standalone/releases/download/${PYTHON3_BUILD_TAG}/cpython-${PYTHON3_VERSION}+${PYTHON3_BUILD_TAG}-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz /python3.tar.gz

FROM scratch AS python3-arm64
ARG PYTHON3_VERSION
ARG PYTHON3_BUILD_TAG
ARG PYTHON3_SHA256_ARM64
ADD --checksum=sha256:${PYTHON3_SHA256_ARM64} \
    https://github.com/astral-sh/python-build-standalone/releases/download/${PYTHON3_BUILD_TAG}/cpython-${PYTHON3_VERSION}+${PYTHON3_BUILD_TAG}-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz /python3.tar.gz

FROM python3-${TARGETARCH} AS archive

FROM --platform=$BUILDPLATFORM dhi.io/debian-base:trixie-dev AS unpack
COPY --from=archive /python3.tar.gz /tmp/python3.tar.gz
RUN mkdir -p /out/opt/python3 /out/usr/local/bin \
    && tar -xzf /tmp/python3.tar.gz --no-same-owner --strip-components=1 -C /out/opt/python3 \
    && test -x /out/opt/python3/bin/python3 \
    && test -x /out/opt/python3/bin/pip3 \
    && ln -s /opt/python3/bin/python3 /out/usr/local/bin/python3 \
    && ln -s /opt/python3/bin/pip3 /out/usr/local/bin/pip3

FROM scratch
COPY --from=unpack /out/ /
