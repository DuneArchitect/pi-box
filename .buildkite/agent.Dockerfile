# syntax=docker/dockerfile:1

ARG JQ_VERSION=1.8.2

FROM scratch AS jq-amd64
ARG JQ_VERSION
ADD --checksum=sha256:b1c22172dd303f3be49e935aa56aa48a8b7a46e0bc838b4997d3bb451495870f --chmod=0755 \
    https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/jq-linux-amd64 /jq

FROM scratch AS jq-arm64
ARG JQ_VERSION
ADD --checksum=sha256:8b85c817833814ddca00a144c33705546355afccf0cf39b188f3cdb48b852309 --chmod=0755 \
    https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/jq-linux-arm64 /jq

FROM jq-${TARGETARCH} AS jq

FROM buildkite/agent:4.9.0@sha256:83d54b18b5e9b71ac25fb49af8468cf92ea388cba3290cd2691637ff13249bf0

COPY --from=jq /jq /usr/local/bin/jq
