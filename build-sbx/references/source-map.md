# Source map

The useful documents in https://github.com/docker/sandbox-kit-spec, what
each one answers, and when to open it. Fetch the raw URLs; they return
plain markdown.

## Normative

| URL | Answers | Open when |
|---|---|---|
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/SPEC-v3.md | The descriptor grammar, publishing, OCI layout | A field's exact rule is in doubt |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/capabilities/com.docker.sandbox/TYPE.md | One capability's config and runtime behavior (replace `TYPE`, e.g. `volume@1`) | Configuring or debugging that capability |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/conformance.md | What `kit-tck validate` and `kit-tck runtime` judge | Interpreting a TCK finding |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/schema/kit.schema.json | Descriptor grammar as JSON Schema | Quick field lookup |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/schema/capabilities/com.docker.sandbox/TYPE.schema.json | One capability's allowed config keys | Checking a config shape |
| https://github.com/docker/sandbox-kit-spec/tree/main/spec | The Go validator of record | Docs and behavior disagree; code wins |

### SPEC-v3.md sections

| § | Topic |
|---|---|
| 1 | Overview; 1.2 strict decoding |
| 2 | Full example descriptor |
| 3 | Authoring forms: 3.1 companion pair, 3.2 inline `build:`, 3.3 comment descriptor, 3.4 Kit set, 3.5 content rules by kind |
| 4 | Top-level fields; `version` as fallback |
| 5 | `provides` / `requires` / `integrates` / `conflicts`; 5.1 names, 5.2 versions, 5.3 resolution |
| 6 | `args`; 6.1 final container environment (`${{ kit.env.* }}`) |
| 7 | `capabilities`; 7.1 arity, 7.1.1 groups, 7.2 well-known types table, 7.3 unknown types, 7.4 permission gate |
| 8 | Launch modes |
| 9 | Publishing: 9.1 expansion, 9.2 versioned provides, 9.3 annotations, 9.4 size budget, 9.5 merging a set, 9.6 derived `deb/` provides |
| 10 | OCI layout |
| 11 | Validation summary: every check the library runs |
| 12 | Runtime environment: platform floor, install vs runtime phase |

Add a modeline on line 2 of a descriptor for editor completion:

```yaml
# syntax=docker/sandbox-kit:3
# yaml-language-server: $schema=https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/schema/kit.schema.json
```

## Guides

| URL | Answers |
|---|---|
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/README.md | What a Kit is, tenets, getting started, building, sets, frontend image, conformance commands |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/kit-intro.md | Worked tour of the `gh` Kit, capabilities, composition, the four authoring forms |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/agent-context-placement.md | Where each agent discovers context files (for `agent-context` destinations) |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/RELEASES.md | Frontend tags; when a capability bumps `@N` |

## Upstream skills (verified against real artifacts)

| URL | Answers |
|---|---|
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/SKILL.md | End-to-end authoring: kind, layout, capabilities table, versions, build, publish, signing, groups |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/RECIPES.md | Workload and overlay Dockerfiles, ownership rules, verifying an overlay |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/migrate-kit-to-v3/SKILL.md | v2 → v3 workflow; "What actually catches bugs"; agent-context @1 → @2 |
| https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/migrate-kit-to-v3/FIELD-MAPPING.md | Per-field and per-capability meaning; mixin variants; gotcha checklist |

## Examples

See [examples.md](examples.md) for what each example demonstrates.
