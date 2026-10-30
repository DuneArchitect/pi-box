# Sources

This skill's summaries were checked on 2026-10-29 against two sources:

- **Spec repo:** `docker/sandbox-kit-spec` at commit
  `4a1e7bf310bb0f8d36bf97fb017ee974ebab4ae3`.
- **Docker docs:** the Docker Sandboxes pages, at `sbx` v0.50.0.

The schema-3 grammar is still evolving. When a detail matters, read the
pinned page below with WebFetch. Never run tools to check it.

## Which source wins

| Question | Authority, highest first |
|---|---|
| Is this descriptor valid? | Go validator `spec/validate.go`, then SPEC-v3, then the capability page |
| What must a runtime do with a capability? | The capability page, then SPEC-v3 |
| What does `sbx` actually do or support? | The Docker docs capabilities matrix and author guides, then the spec |
| How should a recipe be shaped? | `create-kit-v3/RECIPES.md`, then the upstream examples |

When the spec and the `sbx` docs disagree, report both. Two known cases:

- **Volume retention on removal.** The spec says removal deletes the
  volumes. The `sbx` local docs say they're retained and reattached.
- **Hook environment.** The spec makes it deny-by-default for all hooks.
  `sbx` passes proxy settings and certificate paths to install hooks,
  and gives startup hooks the full environment.

## Spec repo (pinned)

Base: `https://raw.githubusercontent.com/docker/sandbox-kit-spec/4a1e7bf310bb0f8d36bf97fb017ee974ebab4ae3/`

| Path | Covers |
|---|---|
| `docs/spec/SPEC-v3.md` | The grammar. §3 authoring forms, §4 fields, §5 provides/requires, §6 args, §6.1 `kit.env`, §7 capabilities (§7.1 arity, §7.1.1 groups, §7.4 permission surface), §9.5 merging a set, §10 OCI layout and overlay ownership, §11 validation summary, §12 platform floor |
| `docs/spec/capabilities/com.docker.sandbox/<type>.md` | One capability's config and runtime behavior |
| `schema/kit.schema.json` | Descriptor JSON Schema (editor modeline) |
| `schema/capabilities/com.docker.sandbox/<type>.schema.json` | One capability's config keys |
| `spec/validate.go` | Validator of record |
| `skills/create-kit-v3/SKILL.md` | Authoring decisions, capability gotchas, versions and provides |
| `skills/create-kit-v3/RECIPES.md` | Workload and overlay recipes, ownership, venvs, symlinks |
| `skills/migrate-kit-to-v3/FIELD-MAPPING.md` | Per-field meaning, mixin variants, gotcha checklist |
| `docs/agent-context-placement.md` | Where each agent discovers context files |

## Upstream examples (pinned, `examples/<kit>/`)

| Need | Kits |
|---|---|
| Smallest workload / shell workloads | `hello` (a smoke-test fixture), `shell`, `alpine` |
| Self-contained tool mixin (Nix closure, `@2`, credential) | `gh`; `gh-comment` is the same Kit as a comment descriptor |
| Inline `build:` form | `motd` |
| Set | `team`, `claude-acp-set`, `codex-acp-set` |
| One agent as a workload and as a mixin | `claude`/`claude-mixin`, `codex`/`codex-mixin`, `cursor`, `gemini`, `opencode`, `devin`, `docker-agent` (each with `-mixin`) |
| Checksum-verified download | `codex`, `codex-mixin` |
| Base pinned by digest | `cursor` |
| Cross-build with `$BUILDPLATFORM` | `gh`, `opencode`, `skills-hub` |
| SSH agent | `github-ssh` (auth), `git-signing` (signing) |
| Volume, ports, resources, `long-running@1` on a non-template base | `wordpress` |
| Privileged builder with a DHI build-definition recipe | `builder` |
| Optional capability group | `optional-cache` (volume), `shared-cache` (host-mount) |
| Bundled skills | `review-skill`, `skills-hub` |

`tool` is a smoke-test fixture. It requires `hello`, and its startup
hook runs as root. Don't copy it as a template.

## Docker docs

Base: `https://docs.docker.com/ai/sandboxes/customize/`

| Page | Covers |
|---|---|
| `author/` | Layout, capabilities overview, lifecycle timing, `kit.env`, `resources@1`, `long-running@1` |
| `author/capabilities/` | **The `sbx` support matrix** (local/cloud, minimum versions) and what `sbx kit add` can't apply |
| `author/build-an-agent/` | A workload on your own base (UBI): `agent` user, CA bundle, `BASH_ENV`, credential, settings file |
| `author/tool-mixins/` | A `scratch` overlay with a `TARGETARCH` mapping, and keeping access rules with the tool |
| `author/base-images/` | `docker/sandbox-templates` variants and own-base requirements |
| `author/kit-sets/` | Set structure, re-exported args, file conflicts, hooks and instructions in sets |
| `author/patterns/` | Build tools out of the mixin, hooks after combining Kits, seeding mounted storage |
| `use-kits/` | How consumers pass args (plaintext warning) and volume persistence |
