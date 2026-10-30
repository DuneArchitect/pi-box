# Build, verify, publish

Steps are ordered from cheapest to most expensive. Sources:

- https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/SKILL.md
  ("Build, run, verify", "Publish")
- https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/migrate-kit-to-v3/SKILL.md
  (steps 4–8, "What actually catches bugs")
- https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/README.md

## Tools

- `docker buildx` — the frontend is pulled from the `# syntax=` line;
  nothing to install
- `sbx` — https://docs.docker.com/ai/sandboxes/install/
- `kit-tck` — `go install github.com/docker/sandbox-kit-spec/v3/cmd/kit-tck@latest`,
  or a binary from https://github.com/docker/sandbox-kit-spec/releases
- Create a container builder once. Publishing through the `docker` driver
  with the classic store can drop the descriptor annotation.

```sh
docker buildx create --name kit-builder --driver docker-container --bootstrap
```

## Ladder

Run from inside the Kit directory.

```sh
# 1. Validate (fails in ~1s on a bad field; once the descriptor is valid, the full recipe is still built)
docker buildx build --builder kit-builder . -f <kit-name>.yaml --output type=cacheonly
#    pass args by the Kit's arg name, not its buildArg name:
#    --build-arg version=2.99.0

# 2. Export an OCI layout
docker buildx build --builder kit-builder . -f <kit-name>.yaml -t <kit-name>:<ver> \
  --output type=oci,dest=/tmp/<kit-name>-layout,tar=false

# 3. Conformance (tag only, not <kit-name>:<ver>)
kit-tck validate --layout /tmp/<kit-name>-layout <ver>

# 4. Ownership audit (every count must be 0/0 or 1000/1000)
for b in /tmp/<kit-name>-layout/blobs/sha256/*; do tar --numeric-owner -tvf "$b" 2>/dev/null; done \
  | awk '{print ($2 ~ /\//) ? $2 : $3"/"$4}' | sort | uniq -c | sort -rn

# 5. Run locally; no registry needed (from the parent directory)
sbx run ./<kit-name> .                                # workload
sbx run ./<workload> --kit ./<kit-name> --detached --name t .
sbx exec t <tool> --version                           # mixin: actually run the tool
sbx kit inspect ./<kit-name>                          # resolved declarations
```

Notes:

- `sbx run … -- <args>` appends **agent** arguments; it doesn't run your
  binary. Use `sbx exec` instead.
- `sbx kit validate` does not accept a v3 source Kit. Use step 1 instead.
- To select a builder: `SBX_KIT_BUILDER=host|sandbox`, or
  `BUILDX_BUILDER=kit-builder`.
- Pass Kit args with `--kit-arg name=value` or `--kit-arg kit.name=value`.
- Bind credentials with `sbx secret set <service>`.
- `kit-tck` findings `overlay-home-ownership` (fail) and
  `overlay-links-resolve` (warn) are explained in the "Verifying an overlay"
  section of
  https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/RECIPES.md.

## Publish

The build is the publish step; there is no separate pack step.

```sh
docker buildx build --builder kit-builder . -f <kit-name>.yaml \
  --platform linux/amd64,linux/arm64 --provenance=mode=min --push \
  -t <registry>/<kit-name>:<ver> -t <registry>/<kit-name>:latest \
  --metadata-file /tmp/<kit-name>-push.json
kit-tck validate <registry>/<kit-name>:<ver>
```

- Push all platforms in one invocation. Separate per-platform pushes to the
  same tag overwrite each other.
- Validate after the push too, because a registry or exporter can drop
  annotations.
- If you sign, sign the digest from `--metadata-file`, never the tag. See
  "Publish" in create-kit-v3 SKILL.md.
- The runtime only resolves Kit images from registries. An image that exists
  only in the local store won't run; use a Kit directory instead.
