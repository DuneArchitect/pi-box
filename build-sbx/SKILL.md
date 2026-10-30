---
name: build-sbx
description: >-
  Builds and edits Docker Sandbox Kits (sbx, Kit v3 descriptor) — new workload
  or mixin Kits, edits to an existing Kit's descriptor, recipe, capabilities or
  version, kit sets, and the build/run/verify/publish loop with docker buildx,
  sbx and kit-tck. Use when the user mentions sbx, sandbox kits, kit.yaml,
  `# syntax=docker/sandbox-kit:3`, capabilities like network-policy@1 or
  credential@1, or asks why a Kit fails to build, compose, or validate.
---

# Build and edit sandbox Kits

A Kit is one OCI image: layers carry the **content**, the manifest
annotation `vnd.docker.sandbox.kit.descriptor` carries the **declarations**.
The descriptor is YAML whose first line is `# syntax=docker/sandbox-kit:3`;
the BuildKit frontend validates it, builds the content, and publishes both.

## Kit layout

One directory per Kit, with files named after the directory:

```text
<kit-name>/
  <kit-name>.yaml         # descriptor; line 1 is `# syntax=docker/sandbox-kit:3`
  <kit-name>.dockerfile   # content recipe, found by matching filename stem
```

A declaration-only mixin has no `.dockerfile`. Single-file and set forms:
[references/authoring.md](references/authoring.md) step 2.

## Source material

This skill summarizes the public spec repo,
https://github.com/docker/sandbox-kit-spec. Each reference file links the
exact page to fetch when its summary is not enough. The links are
`raw.githubusercontent.com` URLs, which return plain markdown.

Authority when sources disagree: the Go validator
(https://github.com/docker/sandbox-kit-spec/tree/main/spec) > SPEC-v3 >
capability pages > examples > guides.

## Route the task

| The user wants to… | Read next |
|---|---|
| Write a new Kit | [references/authoring.md](references/authoring.md) |
| Change an existing Kit | [references/editing.md](references/editing.md) |
| Pick or configure a capability | [references/capabilities.md](references/capabilities.md) |
| Build, run, validate, or publish | [references/build-verify.md](references/build-verify.md) |
| See a working Kit that does X | [references/examples.md](references/examples.md) |
| Port a v2 `spec.yaml` Kit | https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/migrate-kit-to-v3/SKILL.md |
| Find any other doc | [references/source-map.md](references/source-map.md) |

Load only the reference the task needs.

## Rules that hold for every Kit

- **Decoding is strict.** An unknown or misspelled key is an error. Keys are
  `lowerCamelCase` with title-cased acronyms (`sourceUrl`, `apiKey`).
- **No identity or runtime config in the descriptor.** No top-level `name`,
  image ref, entrypoint, env, user, or workdir; those live in the recipe's
  image config.
- **`kind` decides everything.** `workload` = root filesystem, exactly one
  per composition. `mixin` = overlay, zero or more, may be declaration-only.
  `set` = authoring-only, merges published Kits into one.
- **Capabilities are required by default.** Add `optional: true` when the Kit
  degrades without one; a required capability the host cannot grant refuses
  launch.
- **Network policy is phase-scoped.** An absent phase grants nothing. Every
  credential `inject[].domain` must appear literally in the same phase's allow
  list.
- **Never `requires` the platform floor** (`bash`, `sh`, `curl`, `git`, CA
  store, `agent` uid 1000). `requires` is a closed-set check that refuses
  composition anywhere the name is absent.
- **A pinned provide is a claim about content.** Drive install, `provides`,
  and `version:` from one build arg and make the recipe check the installed
  version.
- **A build is not proof.** Compose a mixin onto a workload and run the tool
  before calling it done.
- **Don't push to a registry namespace the user doesn't own.**

## Default loop

```sh
docker buildx create --name kit-builder --driver docker-container --bootstrap  # once
cd <kit-name> && docker buildx build --builder kit-builder . -f <kit-name>.yaml --output type=cacheonly
sbx run ./<kit-name> .                       # workload
sbx run ./<workload> --kit ./<kit-name> .    # mixin
```

Full ladder, export, `kit-tck`, and publish flags:
[references/build-verify.md](references/build-verify.md).

## Before you finish

- Descriptor validates (`--output type=cacheonly` passes)
- For a mixin: composed onto a workload, tool runs via `sbx exec`
- Ownership audited if the overlay ships anything under `/home`
