# syntax=docker/dockerfile:1

FROM scratch AS gh-amd64
ARG GH_VERSION
ARG GH_SHA256_AMD64
ADD --checksum=sha256:${GH_SHA256_AMD64} \
    https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz /gh.tar.gz

FROM scratch AS gh-arm64
ARG GH_VERSION
ARG GH_SHA256_ARM64
ADD --checksum=sha256:${GH_SHA256_ARM64} \
    https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_arm64.tar.gz /gh.tar.gz

FROM gh-${TARGETARCH} AS gh

FROM --platform=$BUILDPLATFORM dhi.io/debian-base:trixie-dev AS build
COPY --from=gh /gh.tar.gz /tmp/gh.tar.gz
RUN mkdir -p /out/usr/local/bin \
    && tar -xzf /tmp/gh.tar.gz -C /out/usr/local/bin --strip-components=2 --no-same-owner --wildcards '*/bin/gh' \
    && chmod 0755 /out/usr/local/bin/gh

FROM scratch
COPY --from=build /out/ /
