# syntax=docker/dockerfile:1

FROM scratch AS gh-amd64
ARG GH_VERSION
ADD --checksum=sha256:a476449fa9625413c54a3734eded62e9e480e49f421ff08e7f3b3879c059a033 \
    https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz /gh.tar.gz

FROM scratch AS gh-arm64
ARG GH_VERSION
ADD --checksum=sha256:5e8a0c51e1a8345f36bd0b8bb88604b6a5388df16f3ab3e3b9b6d794fa223a67 \
    https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_arm64.tar.gz /gh.tar.gz

FROM gh-${TARGETARCH} AS gh

FROM --platform=$BUILDPLATFORM dhi.io/debian-base:trixie-dev AS build
COPY --from=gh /gh.tar.gz /tmp/gh.tar.gz
RUN mkdir -p /out/usr/local/bin \
    && tar -xzf /tmp/gh.tar.gz -C /out/usr/local/bin --strip-components=2 --no-same-owner --wildcards '*/bin/gh' \
    && chmod 0755 /out/usr/local/bin/gh

FROM scratch
COPY --from=build /out/ /
