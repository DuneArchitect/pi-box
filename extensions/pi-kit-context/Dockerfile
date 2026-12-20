# syntax=docker/dockerfile:1

# Image for the `pi-kit-context` Pi extension:
# Currently only applies to pi-box, so bundled with the release instead of published.
# Holds the extension source, for the `pi` and `pi-docker` Workload Kits to copy from.

FROM scratch

# Each Workload Kit copies to /opt/pi-kit-context/, then into Pi's extensions directory on every boot
COPY index.ts /opt/pi-kit-context/index.ts

LABEL org.opencontainers.image.title="pi-kit-context" \
      org.opencontainers.image.description="Pi extension to load Kit context into Pi's system prompt"
