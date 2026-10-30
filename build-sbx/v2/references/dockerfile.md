# Recipe structure

The recipe is ordinary Dockerfile text. The Kit frontend validates the
descriptor, then hands the recipe to the Dockerfile frontend. The build
context root is the Kit directory, so keep a `.dockerignore` there.

Upstream patterns: `create-kit-v3/RECIPES.md`, and the `examples/`
directory (see [sources.md](sources.md)).

## 1. Workload recipe

A workload's layers are the whole root filesystem. Its image config is the
launch contract.

### Pick a base that carries the platform floor

| Base | Notes |
|---|---|
| `dhi.io/sbx-templates:<variant>` | Hardened; used by most upstream examples |
| `docker/sandbox-templates:<variant>` | Ubuntu; runs as `agent` with sudo; variants per agent (`claude-code`, `codex`, `shell`, …) |
| Your own distro image | Supply the floor yourself (below) |

What a base of your own must supply (docs: base-images, build-an-agent):

- `curl`, `git`, and a populated CA store. Point `SSL_CERT_FILE`,
  `CURL_CA_BUNDLE`, `REQUESTS_CA_BUNDLE`, and `NODE_EXTRA_CA_CERTS` at
  `/etc/ssl/certs/ca-certificates.crt`. On a distro that keeps its bundle
  elsewhere, such as UBI, copy the bundle there.
- `/bin/sh` and `/bin/bash`, both executable.
- A non-root `agent` user with uid 1000 and home `/home/agent`, present
  in `/etc/passwd`, and `USER agent` in the image config.
- A persistent-env file named by `BASH_ENV`, as an absolute path. The
  host launches the agent through non-interactive bash, which reads
  neither profiles nor `.bashrc`.
- A bare distro or busybox base builds fine but fails when the agent
  launches.

```dockerfile
# syntax=docker/dockerfile:1
FROM dhi.io/sbx-templates:shell-docker@sha256:<digest>
ARG TOOL_VERSION
ARG TARGETARCH
USER root
RUN set -eux; \
    curl -fsSLo /tmp/tool "https://example.com/releases/${TOOL_VERSION}/tool-linux-${TARGETARCH}"; \
    curl -fsSLo /tmp/tool.sha256 "https://example.com/releases/${TOOL_VERSION}/tool-linux-${TARGETARCH}.sha256"; \
    printf '%s  /tmp/tool\n' "$(cut -d' ' -f1 /tmp/tool.sha256)" | sha256sum -c -; \
    install -m 0755 /tmp/tool /usr/local/bin/tool; rm -f /tmp/tool /tmp/tool.sha256; \
    tool --version | grep -qF "${TOOL_VERSION}"
ENV IS_SANDBOX=1
USER agent
WORKDIR /home/agent/workspace
ENTRYPOINT ["tool"]
CMD []
```

- Install system packages as `root`, then switch back with `USER agent`
  before installing anything into the agent's home. An installer run as
  root writes to `/root`, where the agent can't use it.
- `ENTRYPOINT` plus `CMD` is the headless argv. `CMD []` clears arguments
  inherited from the base. Use `CMD` only for default *arguments*; a
  `CMD` that repeats the binary adds a stray argument. The interactive
  tail goes in lifecycle `interactive:`, not in the image.
- When a workspace is mounted, `WORKDIR` doesn't decide where it mounts.
- Templates without sudo leave the agent unable to install system
  packages at runtime, so install them in the recipe.
- **The version check is required.** The `provides` pin claims the
  installed version, so the recipe has to prove it.
- `FROM` another published Kit inherits its files but **not** its
  capabilities. Restate the network, credential, storage, and hook
  declarations in your own descriptor.

## 2. Mixin overlay recipe

A mixin lands on a filesystem you've never seen. Stage everything under
`/out`, then copy it into `scratch`:

```dockerfile
# syntax=docker/dockerfile:1
FROM --platform=$BUILDPLATFORM dhi.io/debian-base:trixie-dev@sha256:<digest> AS build
ARG TOOL_VERSION
ARG TARGETARCH
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) p=linux-x64 ;; arm64) p=linux-arm64 ;; \
      *) echo "unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    mkdir -p /out/usr/local/bin; \
    curl -fsSLo /out/usr/local/bin/tool "https://example.com/releases/${TOOL_VERSION}/${p}/tool"; \
    curl -fsSLo /tmp/sums "https://example.com/releases/${TOOL_VERSION}/SHA256SUMS"; \
    sum="$(grep " ${p}/tool\$" /tmp/sums | cut -d' ' -f1)"; \
    printf '%s  %s\n' "$sum" /out/usr/local/bin/tool | sha256sum -c -; \
    chmod 0755 /out/usr/local/bin/tool

FROM scratch
COPY --from=build /out /
ENV TOOL_HOME=/opt/tool
```

- **`FROM scratch` as the last stage.** Only `/out` ships. Build tools,
  package managers, and caches stay behind in the build stage. A mixin
  that builds on a larger base ships only the files it adds or changes,
  but `scratch` makes that explicit.
- **Cross-build without emulation.** Use
  `FROM --platform=$BUILDPLATFORM` for stages that only download or
  compile. Map `TARGETARCH` to the vendor's asset names, and fail on any
  value you haven't mapped.
- **A cross-built stage can't run the target binary**, so the version
  check from section 1 isn't possible there. Tie the checksum to the
  versioned asset instead, and confirm the version on the composed
  sandbox.
- **Static binaries.** For Go, build with `CGO_ENABLED=0`. Elsewhere,
  make sure the tool doesn't depend on libraries the workload may lack.
- **Put `ENV` on the final stage**, because a build stage's config is
  thrown away. A mixin's `ENV`, labels, ports, and volumes merge into the
  composed image, and its `PATH` entries are appended. Its `ENTRYPOINT`,
  `CMD`, `USER`, and `WORKDIR` are ignored.
- **An `ENV` key is owned by the first Kit that sets it.** A second Kit
  may set the same value, but a different value fails the composition.
  Keep `ENV` to keys the tool owns. Leave keys a base may already set,
  such as `BROWSER`, `TERM`, and `LANG`, to an `/etc/profile.d` drop.
  That drop reaches only login shells, not the agent.
- **Prefer `/usr/local` and `/opt`. Avoid `/home/agent`.** The agent's
  home may be a mounted volume, and staging there is how the ownership
  traps below happen.
- **Every symlink must resolve within the overlay.** Installers often
  move a launcher but leave its payload behind, so a build-stage
  `test -x` passes in the build stage and the shipped link points at
  nothing.

### What can't travel in an overlay

- **apt/apk packages.** They need the composed base's package database
  and their shared libraries. Copying files out of them produces a broken
  overlay. Ship a static binary, a vendor tarball, or a self-contained
  tree, or install at create time from an install hook and document the
  `requires`.
- **Files that must merge with a base file.** A layer replaces a file; it
  doesn't merge into it. Write the content from a lifecycle `files` entry
  or a hook instead.
- **A virtualenv without its interpreter.** Bundle a standalone Python,
  such as `uv tool install --managed-python`, so that
  `readlink -f <venv>/bin/python` resolves inside the overlay. Otherwise
  build the venv at create time.

### Ownership

An overlay's directory entries **replace** the base's, owner included:

- `/home` must be `0:0`, and `/home/agent` must be `1000:1000`. Getting
  either wrong takes the home away from the user who needs it.
- These lines all get it wrong:

  ```dockerfile
  COPY --chown=1000:1000 x /home/agent/x   # BuildKit chowns the parents it creates, so /home becomes 1000
  RUN chown -R 1000:1000 /out              # /home becomes 1000 by way of the staging root
  RUN chown -R 1000:1000 /out/home/agent/x # one level too deep: /home/agent stays root
  ```

- This idiom gets it right. Start the chown exactly at the agent's home,
  and use numeric ids, because `scratch` has no `/etc/passwd`:

  ```dockerfile
  RUN mkdir -p /out/home/agent && cp -a /home/agent/.local /out/home/agent/.local \
   && chown -R 1000:1000 /out/home/agent
  ```

- **Normalize foreign owners.** npm, PyPI, and vendor tarballs keep the
  publisher's uids, such as `501:20` or `1001:1001`. Add
  `chown -R 0:0 <tree>` to any tree you copy into `/out` from a package.

### Seed a mounted path

A `volume@1` mount hides image files at its path. Ship defaults elsewhere
in the image, then copy them in from an install hook, only when the
destination doesn't exist yet:

```yaml
build: |
  FROM scratch
  COPY defaults.json /usr/share/company-cli/defaults.json
capabilities:
  - type: com.docker.sandbox/volume@1
    config: {path: /home/agent/.company-cli, size: 1g}
  - type: com.docker.sandbox/lifecycle@1
    config:
      install:
        - command: |
            set -eu
            if [ ! -e /home/agent/.company-cli/config.json ]; then
              chown 1000:1000 /home/agent/.company-cli
              install -o 1000 -g 1000 -m 0644 /usr/share/company-cli/defaults.json /home/agent/.company-cli/config.json
            fi
          user: "0"
```

## 3. Supply chain and secrets

- **Verify every download.** Check a checksum or a signature before using
  a downloaded file. The `codex` example checks the vendor's
  `SHA256SUMS`. A checksum fetched from the same origin catches
  corruption but not a compromised origin. Prefer signed checksums, or
  digests published elsewhere.
- **Pin bases by digest**, as in `name:tag@sha256:…`; the `cursor`
  example does this. A tag can be republished. Tools like Renovate can
  move digests deliberately.
- **Start with `# syntax=docker/dockerfile:1`** so the Dockerfile syntax
  doesn't depend on whatever frontend the builder defaults to.
- **No secrets in `ARG`, `ENV`, `COPY`, or the build context.** They
  persist in layers and image history. For an authenticated download at
  build time, use a BuildKit secret mount (`RUN --mount=type=secret,…`).
  Runtime secrets always come through `credential@1`.
- Don't ship build tools, package caches, or `.git` in the final stage.
- In a tree copied from a package, prefer a root-owned install. The
  agent needs write access to a prefix directory to add packages, not to
  the tool's own files.

## 4. Efficiency

- Order instructions from the least-changing to the most-changing: the
  base, then system packages, then the version-pinned download, then
  scripts copied from the context.
- Use `RUN --mount=type=cache,target=…` for apt, npm, pip, and go caches
  in build stages. Nothing from them reaches the final `scratch` stage.
- Combine `apt-get update` and `install` in one `RUN`. In a workload,
  clean the lists in the same layer.
- Keep the build context small with `.dockerignore`.
- Keep the descriptor small. Long instruction bodies belong in
  `contentFile` (`@1`) or short inline text.

## 5. Inline and comment forms

- **Inline `build:`.** The block may begin with its own `# syntax=` line,
  and it can `COPY` files beside the descriptor. Use it for small
  recipes, such as a `FROM scratch` that copies one file. Prefer a
  companion `.dockerfile` once the recipe needs real logic.
- **Comment descriptor.** Write `# syntax=docker/sandbox-kit:3`, then a
  `# kit:` block, then `# syntax=docker/dockerfile:1`, then the recipe.
  The block is dedented byte for byte, so keep its indentation
  consistent.
