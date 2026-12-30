## 0.3.0 — 2026-12-30
- Add a native development toolchain with GCC, G++, Make, pkg-config, and development libraries for GMP, OpenSSL, XML, YAML, and zlib.

- Reuse APT package downloads and indexes across builds for the same Debian release and architecture.

## 0.2.1 — 2026-12-07
- agent-shell base image updated.

## 0.2.0 — 2026-11-09
- Remove the v2 com.docker.sandboxes.base and start-docker labels; Kit v3 Workload Kits request Docker with the dockerd@1 capability instead
