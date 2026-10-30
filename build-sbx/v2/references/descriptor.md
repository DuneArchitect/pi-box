# Descriptor structure

Normative source: SPEC-v3 (see [sources.md](sources.md)). Section numbers
below refer to it.

## 1. Choose the kind

| | `workload` | `mixin` | `set` (authoring only) |
|---|---|---|---|
| Layers | Root filesystem | Overlay on a workload | The listed Kits' layers, merged |
| Per composition | Exactly one | Zero or more | Publishes as a `workload` or `mixin` |
| Content | Required | Optional (declaration-only allowed) | `kits:` list only; no recipe |
| Owns | `ENTRYPOINT`, `CMD`, `USER`, `WORKDIR`, a legacy context filename | Only additive config: env, labels, ports, volumes | Its own args, display fields, extra capabilities |

- Write a **workload** when you own the environment the agent runs in.
  Write a **mixin** to add a tool, credential, or policy to someone
  else's. Most new Kits should be mixins.
- An agent shipped both ways is two sibling Kits, such as `claude` and
  `claude-mixin`. The two can't compose together because each provides
  the same name (§5.3).
- A mixin's `ENTRYPOINT`, `CMD`, `USER`, and `WORKDIR` are ignored after
  composition.

## 2. Authoring form and file layout

The directory and the descriptor take the Kit's name, and the recipe
shares the descriptor's filename stem:

```text
<kit>/
  <kit>.yaml          # line 1: # syntax=docker/sandbox-kit:3
  <kit>.dockerfile    # omit for a declaration-only mixin
  <kit>-context.md    # optional, agent-context@1 contentFile
  .dockerignore       # the Kit directory is the build context
```

| Form | Shape | Rules (§3) |
|---|---|---|
| Companion pair (default) | `<stem>.yaml` + `<stem>.dockerfile` | A missing conventional companion means declaration-only. `dockerfile:` names another file: relative, inside the directory, and it must exist. |
| Inline | `build: \|` with Dockerfile text | The block may carry its own `# syntax=` line. It is exclusive with `dockerfile:`. |
| Comment descriptor | A Dockerfile with a `# kit:` comment block | It may not also declare `build:` or `dockerfile:`. A second `# syntax=` after the block names the content's frontend. |
| Set | `kind: set` + `kits:` | No `build:` and no `dockerfile:`. |

`build:`, `dockerfile:`, and `kits:` are mutually exclusive.

Put this on line 2 of the descriptor for editor completion:

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/schema/kit.schema.json
```

## 3. Top-level fields (§4)

```yaml
# syntax=docker/sandbox-kit:3
schemaVersion: "3"          # REQUIRED, exactly the string "3"
kind: mixin                 # REQUIRED: workload | mixin | set
displayName: GitHub CLI
description: gh, installed from the official release tarball
author: "Name <a@b.com>"    # display only, never identity
sourceUrl: https://github.com/cli/cli
iconUrl: https://…          # https only
version: "${{ kit.args.version }}"   # fallback version; may reference a build-phase arg
licenses: [MIT]             # SPDX identifiers
provides: []
requires: []
integrates: []
conflicts: []
args: {}
capabilities: []
# build: | / dockerfile: / kits: (one at most)
```

- Never use `kind: sandbox`, the old spelling of `workload`.
- Fill in `version:`, `sourceUrl:`, and `licenses:`. Publishing **fails**
  when a `provides` entry has no `@version` and no `version:` fallback
  (§9.2).
- No string may contain NUL.
- The descriptor travels in the image manifest. Above 64 KiB the frontend
  warns, and above 512 KiB it fails (§9.4). Put long instruction bodies
  in files (`contentFile`, agent-context@1) or keep them short.

## 4. `args` (§6)

```yaml
args:
  version:
    default: "2.98.0"
    pattern: '^[0-9]+\.[0-9]+\.[0-9]+$'
    description: Release to install
    buildArg: GH_VERSION       # build phase: passed to the recipe and baked into the published descriptor
  timeout:
    default: "30000"
    pattern: '^[0-9]+$'
    env: TOOL_TIMEOUT          # create phase: exported to the container
  team:
    required: true
    enum: [alpha, beta]
```

- The key must match `^[A-Za-z_][A-Za-z0-9_]*$`.
- `default` and `required` are mutually exclusive, as are `enum` and
  `pattern`, and `env` and `buildArg`.
- An arg is **private by default**. It reaches the build only through
  `buildArg`, and the container only through `env`.
- Every `${{ kit.args.x }}` must have a declared `args.x`.
- `pattern` is RE2 and matches the **whole** value.
- **Constrain every arg** with `enum` or `pattern`. Create-phase args
  expand inside lifecycle hook `command` strings, which run through
  `sh -c`, so an unconstrained value becomes shell text. When a hook
  needs the value, prefer `env:` on the arg and `"$NAME"` in the hook,
  with `NAME` listed in the hook's `env:`.
- **Never model a secret as an arg.** Values are plaintext and end up in
  shell history and sandbox state. Use `credential@1`.
- When a string is nothing but a reference, the value takes on its type:
  `8080` becomes an integer, while `1.0` and `007` stay strings. The
  volume `size` and `mode` fields always stay text.

## 5. `provides`, `requires`, `integrates`, `conflicts` (§5)

```yaml
provides: ["gh@${{ kit.args.version }}"]
requires: ["node >= 20.0.0, < 21.0.0"]
integrates: ["docker-engine >= 25.0.0"]
conflicts: ["podman"]
```

- A version is `[0-9]+(\.[0-9A-Za-z-]+)*`, with **no `v` prefix**.
- Operators are `>=`, `>`, `<=`, `<`, and `=`. Comma-separated
  constraints are ANDed.
- Arg references are allowed **only** in `provides` and `version:`.
  `requires`, `integrates`, and `conflicts` stay literal.
- Bare names fall into the `com.docker.kit/` namespace. A namespace of
  your own must be reverse-DNS, such as `com.example/tool`.
- Never write entries under `deb/` or `apk/` yourself. Publishing
  derives them from a workload's package database.
- A composition may have **only one provider per name**.
- An **unversioned provide** satisfies only an unconstrained require. It
  falls back to `version:`, which is the Kit's own release number, not
  the tool's. Pin the provide, or drop it.
- **What belongs in `requires`.** Ask: "Must this already be present on
  every base for the Kit to work at all?" Leave out the platform floor.
  Leave out tools that only a build stage uses. Leave out conditional
  dependencies: let the hook probe for the tool and fail with a clear
  message.
- **Package names in `requires` tie the Kit to one base family.** Where a
  requirement is real, use the derived name: `deb/<pkg>` or `apk/<pkg>`.
  Never invent a name. Publishing derives these names only from a
  **workload's** package database (§9.6):
  - `deb/<pkg>` resolves only on Debian-based workloads. It refuses
    Alpine and Wolfi workloads, which publish `apk/` names. It also
    refuses RPM-based workloads such as UBI, which publish no derived
    names at all.
  - A multi-platform workload publishes a package only when every
    platform has the same version of it. Check each architecture, not
    just your own.
  - If the Kit must run on more than one base family, leave the entry out
    and probe in the hook instead.

## 6. Capability list grammar (§7)

```yaml
capabilities:
  - type: com.docker.sandbox/credential@1   # REQUIRED: <namespace>/<name>@<int>
    name: GitHub access                     # display label only
    optional: true                          # default false
    description: GitHub API access          # shown to the approver
    config: {}                              # type-specific; strict for well-known types
```

- **Singleton types** may appear at most once per declaration block:
  `network-policy@1/@2`, `resources@1`, `privileged@1`, `kit-registry@1`,
  `agent-sessions@1`, `agent-interactive-sessions@1`, `lifecycle@1`,
  `sbx@1`, `long-running@1`, and `git-identity@1`.
- The two `network-policy` versions are exclusive of each other.
- **Config-less types** reject any `config`, even `{}` or `null`:
  `privileged@1`, `kit-registry@1`, `sbx@1`, `long-running@1`, and
  `git-identity@1`.
- Exact duplicate entries are rejected.
- A host refuses an unknown type when it is required, and skips it when
  it is optional.

### Groups (§7.1.1)

Use a group when skipping one capability must also skip the hooks, files,
or guidance that go with it:

```yaml
capabilities:
  - group:
      name: Persistent pip cache
      optional: true            # on the group only, never on members (not even false)
      capabilities:
        - type: com.docker.sandbox/volume@1
          config: {path: /home/agent/.cache/pip, size: 2g}
        - type: com.docker.sandbox/lifecycle@1
          config:
            files:
              - path: /home/agent/.config/pip/pip.conf
                overwrite: false
                content: |
                  [global]
                  cache-dir = /home/agent/.cache/pip
```

- Groups can't be empty, can't nest, and can't be mixed with ordinary
  items inside a group.
- Selection is all-or-nothing.
- Readers older than the group extension reject groups. `sbx` supports
  them from v0.48.0.
- Hand-authored Kits normally omit `declarationBlocks`.

## 7. Final-environment references (§6.1)

- In capability config strings, use `${{ kit.env.NAME }}` for a value
  from the final container environment, such as
  `path: "${{ kit.env.HOME }}/.config/tool/settings.json"`.
- `$HOME`, `${HOME}`, and `~/` are **literal** here.
- These references are not allowed in map keys or display metadata.
- A missing name is an error. An empty value counts as present.

## 8. Sets (§3.4, §9.5)

```yaml
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: set
displayName: Codex with tools
version: "1.0.0"
args:
  lint_mode:
    default: check
    enum: [check, fix]
kits:
  - ref: docker.io/docker/sbx-kit-codex:0.155.1
    digest: sha256:…          # optional when authored; pins rebuilds
  - ref: docker.io/my-org/linter-kit:1.0.0
    args:
      mode: ${{ kit.args.lint_mode }}
capabilities:
  - type: com.docker.sandbox/network-policy@1
    config:
      runtime:
        allow: [packages.company.example:443]
```

- Each `ref` must be a **registry reference**. Local paths and Git URLs
  are refused. Every set needs at least one Kit, and no two entries may
  name the same Kit.
- The order of `kits:` means nothing. Composition follows the dependency
  graph. When two Kits ship the same file, the later layer wins at
  merge, without an error, so check paths for collisions.
- A re-exported arg (`${{ kit.args.x }}` as a Kit's arg value) must
  restate the Kit's own contract: required where it was required,
  defaulted where it was defaulted, and the same `enum` (or a narrower
  one) or `pattern`.
- The published kind is `workload` if one listed Kit is a workload, and
  `mixin` otherwise. Two workloads is an error.
- Merge rules:
  - `provides` and `conflicts`: union.
  - `requires`: union minus what the set satisfies itself.
  - Network allow and deny lists: union per phase.
  - Credentials: one owner per (service, phase).
  - Lifecycle hooks: concatenated. Duplicate file paths or two
    `interactive` declarations are errors.
  - `optional`: required wins.
- When a set adds `agent-context`, leave out `filename`. The workload
  chooses the instruction file.
- Keep each component's own network and credential requests in that
  component. Put only shared access, such as a package registry, on the
  set.

## 9. Skeletons

### Tool mixin

```yaml
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
displayName: GitHub CLI
description: gh, installed from the official release tarball
sourceUrl: https://github.com/cli/cli
licenses: [MIT]
version: "${{ kit.args.version }}"

args:
  version:
    default: "2.98.0"
    pattern: '^[0-9]+\.[0-9]+\.[0-9]+$'
    buildArg: GH_VERSION

provides: ["gh@${{ kit.args.version }}"]

capabilities:
  - type: com.docker.sandbox/network-policy@1
    config:
      runtime:
        allow: [github.com:443, api.github.com:443]
  - type: com.docker.sandbox/credential@1
    optional: true
    description: GitHub API access for gh
    config:
      service: github
      phase: runtime
      apiKey:
        name: GH_TOKEN
        proxyManaged: true
        inject:
          - {domain: api.github.com, header: Authorization, format: "Bearer %s"}
  - type: com.docker.sandbox/agent-context@1
    optional: true
    config: &ctx
      content: Use gh for GitHub operations.
  - type: com.docker.sandbox/agent-context@2
    optional: true
    config: *ctx
```

### Agent workload

```yaml
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: workload
displayName: Team Claude Code
version: "${{ kit.args.version }}"

args:
  version:
    default: "2.1.278"
    pattern: '^[0-9]+\.[0-9]+\.[0-9]+$'
    buildArg: CLAUDE_VERSION
  model:
    default: sonnet
    enum: [sonnet, opus, haiku]

provides: ["claude@${{ kit.args.version }}"]

capabilities:
  - type: com.docker.sandbox/sbx@1
  - type: com.docker.sandbox/network-policy@1
    config:
      runtime:
        allow: [api.anthropic.com:443]
  - type: com.docker.sandbox/credential@1
    description: Anthropic API access
    config:
      service: anthropic
      phase: runtime
      apiKey:
        name: ANTHROPIC_API_KEY
        proxyManaged: true
        inject:
          - {domain: api.anthropic.com, header: x-api-key, format: "%s"}
  - type: com.docker.sandbox/lifecycle@1
    config:
      files:
        - path: /home/agent/.config/claude-team/settings.json
          content: |
            {"model": "${{ kit.args.model }}"}
          mode: "0644"
  - type: com.docker.sandbox/agent-context@1
    optional: true
    config:
      filename: CLAUDE.md
      contentFile: ./context.md
```

The credential here is required because the agent can't run without it.
In the mixin above it is optional, because `gh` still works
unauthenticated.
