## 1.2.0 — 2026-12-30
- Add a native development toolchain with GCC, G++, Make, pkg-config, and development libraries for GMP, OpenSSL, XML, YAML, and zlib.

- Reuse APT package downloads and indexes across builds for the same Debian release and architecture.

## 1.1.1 — 2026-12-24
- Append ~/.pi/agent/bin to path.

## 1.1.0 — 2026-12-20
- Install Pi under `/opt/pi` instead of the Pi agent directory, so the host ~/.pi/agent can be mounted at /home/agent/.pi/agent without conflict.
  - Remove PI_CODING_AGENT_SESSION_DIR and PI_TELEMETRY env variables.

- Load pi-docker's Kit context into Pi's system prompt with pi-kit-context.

- Remove not-yet-supported capabilities: agent-sessions@1 and agent-interactive-sessions@1.

- Remove the redundant agent-skills@1 capability, and the agent-context@2 capability that is replaced by pi-kit-context.

- Use PI_CODING_AGENT_DIR in Kit descriptor, so that volumes are mounted in the correct location. Defaults to the default Pi location of ~/.pi/agent.

## 1.0.1 — 2026-12-07
- agent-shell base image updated.

## 1.0.0 — 2026-12-07
- Rename the Workload Kit image to pi-docker

## 0.2.0 — 2026-11-30
- Move the OpenCode credential and opencode.ai network access to the OpenCode credential Mixin Kit.
  License pi-box under GPL-3.0+.

- Build fixes for docker environment, and minor build improvements.

  Apply the optional tag to the dockerd@1 capability, and add privileged@1 alongside the start-docker label.
  Make the Pi version check failure more explicit.
  Make baseImage arg optional.

## 0.1.0 — 2026-11-10
- Add the pi-sbx-docker Workload Kit: Pi on agent-shell-docker, with the in-sandbox Docker Engine started at boot and pulls allowed from Docker Hub and Docker Hardened Images
