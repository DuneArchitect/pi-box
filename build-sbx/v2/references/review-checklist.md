# Static review checklist

Use this when the user asks you to review existing Kit files. Read every
file in the Kit directory first: the descriptor, the recipe, context
files, and any staged scripts.

Each item is tagged with the class it falls under:

- **[invalid]**: the frontend rejects it at build.
- **[refused]**: the runtime refuses it at launch or composition.
- **[incorrect]**: it passes both checks, but the content contradicts a
  declaration, or a race breaks it at runtime.
- **[insecure]**: it grants more than needed or exposes a secret.
- **[inefficient]**: it costs build time or image size.
- **[style]**

## Descriptor

1. **[invalid]** Line 1 is `# syntax=docker/sandbox-kit:3`, and
   `schemaVersion` is the string `"3"`.
2. **[invalid]** No unknown or misspelled keys at any level. Keys are
   lowerCamelCase with title-cased acronyms.
3. **[invalid]** No top-level `name`, image, entrypoint, env, user, or
   workdir.
4. **[invalid]** At most one of `build:`, `dockerfile:`, or `kits:` is
   present. A `dockerfile:` path is relative and stays inside the
   directory.
5. **[invalid]** Every `${{ kit.args.x }}` has a declared arg.
   References appear only in `provides`, `version:`, and capability
   configs, never in `requires`, `integrates`, or `conflicts`.
6. **[invalid]** Each arg has at most one of `default`/`required`,
   `enum`/`pattern`, and `env`/`buildArg`.
7. **[invalid]** Each `provides` entry has `@version`, or the Kit has a
   `version:` fallback. There is no `v` prefix, and nothing under `deb/`
   or `apk/`.
8. **[invalid]** Singleton types appear once, `network-policy@1` and
   `@2` don't appear together, and config-less types carry no `config`.
9. **[invalid]** `sbx@1` isn't on a mixin. An agent-context `filename`
   on a mixin has a `directory`.
10. **[invalid]** Every credential `inject[].domain` is in the allow list
    of each phase the credential names.
11. **[invalid]** Groups put `optional` only on the group, and are
    neither empty nor nested.
12. **[invalid]** Lifecycle file paths are absolute (`${{ kit.env.HOME }}`,
    never `$HOME` or `~`). A lifecycle entry isn't empty.
13. **[refused]** A required capability isn't missing or unsupported in
    the target runtime: check the table in `capabilities.md`. Required
    `agent-context@2`, `agent-interactive-sessions@1`, `usb-device@1`, or
    any cloud-unsupported type on a cloud target are the usual cases.
14. **[refused]** `requires` names no platform-floor tool and no
    conditional dependency. A `deb/` or `apk/` entry appears only when
    every intended workload uses that package database. Each provided name
    has a single owner across the intended composition.
15. **[refused]** A mixin `ENV` key doesn't collide with a value the
    workload or other mixins may set.
16. **[refused]** `volume@1` states `size`, and two Kits agree on the
    settings for a shared path. A Kit that already shipped hasn't changed
    a volume's size, mode, or tmpfs setting.
17. **[insecure]** Credentials are `proxyManaged: true`, or inject-only,
    and `oauth.passthrough` isn't set.
18. **[insecure]** Allow entries use `host:443`, with no wildcards, and
    `*` appears only in `install`. Nothing in `install` would be
    unacceptable at runtime, because cloud keeps it open.
19. **[insecure]** `ssh-agent@1` has `unrestricted: false`. No
    `privileged@1`, `port@1`, `host-mount@1`, `kit-registry@1`, or
    `agent-skills@1` `readwrite` without a stated need.
    `privileged@1.description` says why.
20. **[insecure]** No secret is modeled as an arg. Every arg interpolated
    into a hook `command` has an `enum` or a `pattern`.
21. **[insecure]** Hooks run as `user: "1000"` unless they need root, and
    each hook's `env:` lists only what it reads.
22. **[incorrect]** Setup that must finish before the agent starts is in
    `install`, not `startup`. Startup hooks are idempotent.
23. **[style]** `displayName`, `description`, `sourceUrl`, and `licenses`
    are present, and each capability has a `description` that a person
    approving it would understand.

## Recipe

1. **[refused]** A workload's base carries the platform floor: an
   `agent` user with uid 1000, bash, curl, git, and CA certificates.
   Otherwise the recipe supplies them.
2. **[refused]** A workload ends with `USER agent` and an explicit
   `ENTRYPOINT`. `CMD` holds only arguments, or is `[]`.
3. **[refused]** A mixin's final stage is `FROM scratch` with
   `COPY --from=… /out /`, and nothing is staged under `/home`. If
   something is, `/home` is `0:0` and `/home/agent` is `1000:1000`, with
   the chown done at exactly that level.
4. **[refused]** No apt or apk packages are copied out of a build stage.
   No venv ships without its interpreter. No symlink points outside the
   overlay. Nothing depends on merging into a file the base owns.
5. **[refused]** `ENV` sits on the final stage, not a build stage.
6. **[insecure]** Every download is checksum- or signature-verified, and
   bases are pinned by digest.
7. **[insecure]** No secrets in `ARG`, `ENV`, `COPY`, or the build
   context. Foreign uids in copied package trees are reset with
   `chown -R 0:0`.
8. **[incorrect]** The installed version is checked against the pinned arg
   wherever the binary can run in the build.
9. **[inefficient]** Download and compile stages use
   `--platform=$BUILDPLATFORM` with a `TARGETARCH` mapping. Build tools
   and caches don't reach the final stage. Cache mounts are used for
   package managers.
10. **[style]** The recipe starts with `# syntax=docker/dockerfile:1`,
    and each non-obvious choice has a short comment explaining it.

## Output format

```markdown
## Kit review: <kit>

| # | Class | File:line | Finding | Fix |
|---|---|---|---|---|
| 1 | invalid | <kit>/<kit>.yaml:12 | … | … |

### Corrected snippets
<minimal YAML or Dockerfile changes>

### Check it yourself
<the build and sandbox commands from hand-off.md, filled in for this Kit,
with one check for each applicable item in "Limits of static review" in SKILL.md>
```

Order findings: invalid, refused, incorrect, insecure, inefficient, style. Give the
spec section or capability page for each invalid or refused item.
