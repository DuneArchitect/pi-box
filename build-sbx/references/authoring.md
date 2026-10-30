# Authoring a new Kit

Summary of the decisions in order. Full treatment:

- https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/SKILL.md
- https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/RECIPES.md

SPEC-v3 sections below refer to
https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/SPEC-v3.md.

## 1. Choose the kind

| | `workload` | `mixin` |
|---|---|---|
| Layers | Root filesystem | Overlay on a workload |
| Per composition | Exactly one | Zero or more |
| Owns | `ENTRYPOINT`, `CMD`, `USER`, `WORKDIR` | Only additive config: env, labels, ports, volumes |
| Content | Required | Optional (declaration-only allowed) |

Most new Kits should be mixins. A tool that is worth shipping as a
workload is usually worth shipping as both, like `claude` and
`claude-mixin`. A mixin's `ENTRYPOINT`/`CMD`/`USER`/`WORKDIR` has no
effect after composition.

`kind: set` publishes a composition as one Kit; see SPEC-v3 §3.4 and §9.5.

## 2. Choose the authoring form

| Form | Shape | Example |
|---|---|---|
| Companion pair (default) | `<kit-name>.yaml` + `<kit-name>.dockerfile`, matched by stem | `gh` |
| Inline `build:` | Dockerfile text inside the descriptor | `motd` |
| Comment descriptor | `# kit:` block inside a Dockerfile | `gh-comment` |
| Set | `kits:` list of published refs | `team` |

`build:`, `dockerfile:`, and `kits:` are mutually exclusive. Source:
SPEC-v3 §3. Example URLs: [examples.md](examples.md).

## 3. Write the descriptor

Start from the "Descriptor skeleton" in create-kit-v3 SKILL.md, or copy
the nearest example from [examples.md](examples.md). Top-level fields:
SPEC-v3 §4.

Fill in `version:`, `sourceUrl:`, and `licenses:`. Nothing fails
without them, but the published artifact is worse off.

## 4. Versions, provides, requires

- Declare a build-phase `version` arg with a `pattern`, wire it to
  the recipe via `buildArg`, and reference it from `provides` and
  `version:`. One value then drives the install, the provide, the
  OCI version label, and the tag.
- In the recipe, re-read the installed version and fail if it doesn't
  match.
- An unversioned provide falls back to `version:`, which is the Kit's
  release number, not the tool's. Pin the provide or drop it.
- `requires` must stay literal and name only what every base must
  already have. Usually that is nothing. Never require `deb/curl`,
  `deb/git`, etc. Never author a `deb/` provide; publishing derives
  those (SPEC-v3 §9.6).

Source: create-kit-v3 SKILL.md, "Versions, provides and requires";
SPEC-v3 §5, §6.

## 5. Declare capabilities

Pick from [capabilities.md](capabilities.md). Read each capability's
page before using it.

## 6. Write the content recipe

- **Workload:** build on a base with the platform floor. The hardened
  `dhi.io/sbx-templates:*` images have it. A bare distro image builds
  but fails at agent launch.
- **Mixin:** stage files under `/out` in a build stage, then
  `FROM scratch` + `COPY --from=build /out /`. Put `ENV` on the final
  stage. Prefer `/usr/local` and `/opt`, and avoid `/home/agent`.
- **Ownership:** if the overlay ships anything under `/home`, `/home`
  must be `0:0` and `/home/agent` must be `1000:1000`. Use
  `chown -R 1000:1000 /out/home/agent`, exactly at that level.
- **Things that can't travel in an overlay:** apt packages, files that
  must merge with a base file, and a venv without its interpreter.

Source: RECIPES.md (all sections).

## 7. Build and verify

Follow [build-verify.md](build-verify.md).
