# Capabilities

Every type is `com.docker.sandbox/<type>`. The full contract for each one
is its capability page; see [sources.md](sources.md).

## Choose and support

The "sbx local" and "sbx cloud" columns come from the Docker docs'
capabilities matrix (checked 2026-10-29, against `sbx` v0.50.0). A version
means the first `sbx` release that supports the type. **Unsupported**
means a required entry is refused and an optional one is skipped. Re-check
the matrix for newer `sbx` releases.

| Type | Use for | Arity | Grants access? | sbx local | sbx cloud | Default stance |
|---|---|---|---|---|---|---|
| `network-policy@1` | Egress by host | singleton | yes | v0.45.0 | limited | Declare it whenever the Kit reaches the network |
| `network-policy@2` | Egress bounded by method and path | singleton, exclusive with @1 | yes | v0.45.0 | hosts only; method/path not enforced | Only when a host must carry one API and nothing else |
| `credential@1` | One service's authentication | per (service, phase) | yes | v0.45.0 | limited | `optional: true` unless the Kit can't run unauthenticated |
| `ssh-agent@1` | git over SSH, commit signing | per phase | yes | v0.48.0 | unsupported | `optional: true`, `unrestricted: false` |
| `volume@1` | Private persistent or tmpfs path | per path | yes (the path) | v0.45.0 | ordinary disk | State `size` |
| `host-mount@1` | Data shared with the host and other sandboxes | per path | yes | v0.50.0 | unsupported | `optional: true`; prefer `volume@1` |
| `port@1` | Inbound port | per (container, transport) | yes | v0.45.0 | TCP only | Only ports a service actually listens on |
| `resources@1` | CPU/memory defaults | singleton | no | limited | limited | Workload only |
| `privileged@1` | Elevation | singleton, no config | yes (the largest widening) | v0.48.0 | unsupported | Avoid; give the reason in `description` |
| `long-running@1` | Outlive client sessions | singleton, no config | no | v0.47.0 | unsupported | Only for real services |
| `lifecycle@1` | Hooks, generated files, interactive argv | singleton | no | v0.45.0 | v0.45.0 | One entry per Kit |
| `sbx@1` | Agent launch contract | singleton, no config | no | v0.45.0 | v0.45.0 | Every agent workload; never on a mixin |
| `kit-registry@1` | Runtime Kit registry | singleton, no config | yes | v0.45.0 (approved builder Kits only) | unsupported | Builder Kits only |
| `git-identity@1` | User's git name/email | singleton, no config | yes (discloses them) | v0.48.0 | unsupported | `optional: true` |
| `agent-context@1` | Agent instructions (staged file or inline) | per profile destination | no | v0.45.0 | v0.45.0 | Declare it, `optional: true`, next to @2 |
| `agent-context@2` | Agent instructions (inline only) | per profile destination | no | not in matrix | not in matrix | `optional: true`, next to @1 |
| `agent-skill@1` | One bundled skill | per effective name | no | v0.48.0 | unsupported | `optional: true` |
| `agent-skills@1` | Where the agent discovers skills | per path | yes (host store) | v0.45.0 | unsupported | On the agent Kit only |
| `acp@1` | ACP launch command | per agent | no | not in matrix | not in matrix | `optional: true` (spec SHOULD) |
| `agent-sessions@1` | Headless verbs | singleton | no | declaration only | declaration only | Only verbs you've verified |
| `agent-interactive-sessions@1` | TUI verbs | singleton | no | unsupported | unsupported | `optional: true` |
| `usb-device@1` | USB passthrough | instance | yes | unsupported | unsupported | Don't use with `sbx` |

**Agent-context rollout.** Declare `@1` and `@2` side by side, both
optional, and share one config through a YAML anchor. An anchor only works
with inline `content`, because `@2` rejects `contentFile`:

```yaml
  - type: com.docker.sandbox/agent-context@1
    optional: true
    config: &ctx
      content: Use gh for GitHub operations.
  - type: com.docker.sandbox/agent-context@2
    optional: true
    config: *ctx
```

---

## Access

### network-policy@1

```yaml
- type: com.docker.sandbox/network-policy@1
  config:
    install:                 # open only while install hooks run
      allow: [registry.npmjs.org:443]
    runtime:                 # the agent and startup hooks
      allow: [api.example.com:443]
      deny: [telemetry.example.com]
```

| Pattern | Meaning |
|---|---|
| `api.example.com` | That host on **any port** |
| `api.example.com:443` | That host on that port |
| `*.example.com` | Exactly one subdomain label |
| `*` / `**` | All egress |

- A phase you leave out grants nothing, and a deny entry beats an allow
  entry. Hosts that install hooks reach belong in `install`. Hosts that
  the agent or startup hooks reach belong in `runtime`.
- **Least privilege:**
  - Write `host:443`, not a bare host.
  - Avoid wildcards.
  - Confine `*` to `install`, and only for build-heavy Kits.
- **On cloud, install-phase access stays open after setup.** Don't put
  anything in `install` you wouldn't accept at runtime.

### network-policy@2

```yaml
- type: com.docker.sandbox/network-policy@2
  config:
    runtime:
      allow:
        - github.com:443                  # bare entry: any request
        - hosts: [api.github.com]         # bounded entry: only these requests
          methods: [GET, HEAD]
          paths: [/repos/**]
      deny:
        - hosts: [api.github.com]
          methods: [DELETE]
```

- `hosts` must name hosts literally on a bounded allow entry.
- `paths` requires `methods`.
- `ANY` must be the only method when you use it.
- `@2` can't appear alongside `@1`.
- **Cloud enforces the host, not the method or path.** Don't treat a
  method or path bound as a security boundary unless the target runtime
  enforces it.

### credential@1

```yaml
- type: com.docker.sandbox/credential@1
  optional: true
  description: GitHub API access for gh
  config:
    service: github                 # key in the host credential store (lowercase-kebab)
    phase: runtime                  # or [install, runtime]; the list form needs a newer reader
    apiKey:
      name: GH_TOKEN                # omit it (keeping inject) for inject-only: nothing in the container at all
      proxyManaged: true
      inject:
        - {domain: api.github.com, header: Authorization, format: "Bearer %s"}
        - {domain: github.com, scheme: basic, username: x-access-token}
```

- **Always set `proxyManaged: true`.** The real value then stays on the
  host, and the container sees a sentinel. Prefer **inject-only** (no
  `name`) when the tool doesn't read the variable.
- `oauth.passthrough: true` hands the real token to the container. Treat
  it as a downgrade and avoid it.
- Every `inject[].domain` must be in the allow list of each phase you
  list. Ports are ignored when matching. `*.example.com` does **not**
  cover `api.example.com`, but a bare `*` covers every domain.
- Declaring a credential doesn't allow the connection. It still needs
  its own allow entry.
- Keep inject domains to the minimum. An over-broad injection can break
  downloads from other hosts.
- At least one of `apiKey` or `oauth` is required. Under `apiKey`, at
  least one of `name` or `inject` is required.
- Cloud keeps install-scoped credentials after setup.

### ssh-agent@1

```yaml
- type: com.docker.sandbox/ssh-agent@1
  optional: true
  description: Sign commits with the user's SSH key
  config:
    phase: runtime
    unrestricted: false             # the default is true: anything, with every key
    sign: [git]
    authenticate: [git@github.com]  # literal host, no wildcard, port, or IP
```

- Always state `unrestricted: false`, with at least one of `sign` or
  `authenticate`.
- Prefer `credential@1` over HTTPS when a token will do.
- `authenticate` doesn't allow the connection. The host still needs an
  allow entry.
- A hook that uses the agent must list `SSH_AUTH_SOCK` in its `env:`.
- Commit signing also needs git config: `gpg.format=ssh` and
  `gpg.ssh.defaultKeyCommand="ssh-add -L"`.

---

## Storage

### volume@1

```yaml
- type: com.docker.sandbox/volume@1
  config:
    path: /home/agent/.cache/tool   # absolute
    size: 2g                        # powers of 1024
    tmpfs: false
    mode: "0755"
```

- **Always state `size`.** If you omit it, it conflicts with another
  Kit's explicit request at the same path. `sbx` local defaults to 512m.
- Two requests for one path merge only when the settings are equal.
  Different settings conflict.
- A retained volume's size, mode, and tmpfs setting **can't change** when
  the sandbox is recreated. Treat them as fixed once published. To change
  them, move to a **new path**, which gets fresh storage.
- The mount hides any image files at that path, and new storage starts
  empty before hooks run. Ship defaults elsewhere in the image, and copy
  them in from an install hook only if the destination doesn't exist yet
  (see `dockerfile.md`, "Seed a mounted path").
- A fresh mount may come up owned by root. Fix ownership in a hook.
- Under `sbx`, local block volumes are retained, and reattached when the
  sandbox name, Kit source, and path match. The spec says removal
  deletes them. Don't promise users either behavior.

### host-mount@1

```yaml
- type: com.docker.sandbox/host-mount@1
  optional: true
  config:
    path: /home/agent/.cache/pip    # absolute and canonical; there is no host-path field
    mode: "0755"
```

- The data is **visible to the host user**, shared across sandboxes of
  the same Kit, and kept after the sandbox is removed. Use it only for
  caches or shared data you'd accept on the host. Use `volume@1` for
  anything private.
- A host mount at the same path as a volume, or as another host mount,
  conflicts.
- Wrap it in an optional group with the setup that depends on it.

---

## Execution

### lifecycle@1

```yaml
- type: com.docker.sandbox/lifecycle@1
  config:
    install:                        # once, at create, before the entrypoint
      - command: [sh, -c, 'update-ca-certificates']
        user: "0"
        env: [WORKSPACE_DIR]        # deny-by-default
        description: Register the team CA
    startup:                        # every boot; must be idempotent
      - command: [sh, -c, 'mkdir -p "$HOME/.cache/tool"']
        user: "1000"
        background: false
    files:                          # written after install hooks, before the entrypoint
      - path: /home/agent/.config/tool/settings.json   # absolute; or ${{ kit.env.HOME }}/…
        content: '{"model": "${{ kit.args.model }}"}'
        mode: "0644"
        overwrite: false            # the default is true
    interactive: []                 # TTY argv tail; meaningful on workloads only
```

- There may be at most one lifecycle entry per Kit. An entry with no
  hooks, no files, and no `interactive` is invalid.
- **Hook users:**
  - Install hooks default to root. Set `user: "1000"` unless the hook
    needs root.
  - Startup hooks default to the agent user. Don't elevate them without a
    reason.
- **Hook environments are deny-by-default.**
  - List every variable a hook or its child processes read, including
    `HTTP_PROXY`, `HTTPS_PROXY`, `SSH_AUTH_SOCK`, `WORKSPACE_DIR`, and
    `SBX_AGENT`.
  - `sbx` passes proxy settings and certificate paths to install hooks
    anyway, and gives startup hooks the full environment. Declaring the
    variables is still the portable choice.
- **Under `sbx`, startup hooks run alongside the agent**, so the agent
  may start before they finish. Put setup that must finish before launch
  in `install` hooks, or in the workload's entrypoint.
- **Expansion:**
  - `${{ kit.args.* }}` expands in commands and file contents.
    `${{ kit.env.* }}` expands in file paths and contents.
  - `$VAR` stays literal and is left for the shell.
  - A string `command` runs through `sh -c`, so constrain any arg it
    interpolates (see `descriptor.md`, args).
- `files` belong to the agent user. Two Kits writing the same path is a
  composition error. Use `overwrite: false` for state on persistent
  volumes.
- `interactive` must equal `agent-interactive-sessions@1`'s `newSession`
  when the Kit declares both.

### sbx@1

```yaml
- type: com.docker.sandbox/sbx@1
```

- Declare it on agent workloads only. A mixin that declares it fails
  validation.
- It commits the image to the launch contract: `/bin/sh`, `/bin/bash`,
  an `agent` user with uid 1000 and home `/home/agent`, and a `USER` in
  the image config. The host launches the agent through non-interactive
  bash, with `BASH_ENV`.

### resources@1

```yaml
- type: com.docker.sandbox/resources@1
  config: {cpu: 4, memory: 8g}
```

- Declare it on the **workload** only. `sbx` ignores it on mixins, uses
  whole CPU cores, and doesn't select GPUs from `gpu`.
- A required GPU request is refused on cloud.
- Users can override the values at creation.

### privileged@1, port@1, long-running@1, kit-registry@1

- **`privileged@1`** is the strongest grant there is. Declare it only for
  nested container engines, and say why in `description`, because a
  person approves it.
- **`port@1`** needs `container` (1-65535). `transport` defaults to tcp,
  and `family` defaults to ipv4. Use `dual` only when the service listens
  on both families.
- **`long-running@1`** takes no config. Any one Kit declaring it applies
  it to the whole sandbox. It doesn't restart a failed service. Make it
  `optional: true` when auto-stop is tolerable, because cloud refuses a
  required entry.
- **`kit-registry@1`** is for builder Kits only. `sbx` grants it only to
  approved OCI builder Kits, never to local or Git sources.

---

## Agent integration

### agent-context@1 and @2

```yaml
# workload, @1: profile + staged body
- type: com.docker.sandbox/agent-context@1
  config:
    filename: AGENTS.md
    directory: /home/agent/.codex      # optional absolute path; required on a mixin that sets filename
    contentFile: ./codex-context.md    # or content:, not both
# tool mixin: body only, no profile
- type: com.docker.sandbox/agent-context@2
  config:
    content: Use the bundled tools.
```

- `filename` without `directory` is allowed on **workloads only**. An
  agent mixin must give an absolute `directory`. A tool mixin gives a
  body only.
- `@1`: a `contentFile` body is staged into the image and **never
  arg-expanded**. Use inline `content` when the body interpolates an arg.
- `@2`: `content` only. Bodies from every selected Kit are concatenated.
  Don't mix selected `@1` and `@2` requests in one composition.
- Inline bodies count toward the descriptor's size budget.

### agent-skill@1 and agent-skills@1

```yaml
# on the skill Kit
- type: com.docker.sandbox/agent-skill@1
  optional: true
  config:
    path: /usr/share/example-skills/review   # absolute, literal once published; must contain SKILL.md
    name: review-pr                          # optional discovery name
# on the agent Kit
- type: com.docker.sandbox/agent-skills@1
  config:
    path: /home/agent/.claude/skills
    mode: readonly                           # readwrite widens host-store access
```

- Ship skills under a prefix specific to the Kit, never under
  `/home/agent`.
- A required skill fails when no `agent-skills@1` destination is
  selected, so make skill requests optional.

### acp@1

```yaml
- type: com.docker.sandbox/acp@1
  optional: true
  config:
    agent: claude                  # unversioned provides name
    command: [claude-agent-acp]    # a complete stdio command, not an argv tail
    env: {CLAUDE_CODE_EXECUTABLE: /usr/local/bin/claude}
```

### agent-sessions@1 and agent-interactive-sessions@1

```yaml
- type: com.docker.sandbox/agent-sessions@1
  config:
    prompt: [-p, "{{.Prompt}}"]
    resume: [--resume, "{{.SessionID}}"]
    continue: [--continue]
- type: com.docker.sandbox/agent-interactive-sessions@1
  optional: true
  config:
    continue: [--continue]
```

- These are argv **tails**. `prompt` must reference `{{.Prompt}}`, and
  `resume` must reference `{{.SessionID}}`. `list` is a complete command,
  and it must be the same on both capabilities.
- In the interactive capability, a key that is present means the verb is
  supported. Declare only flags you've verified against the real CLI.
- Workloads only; drop them from `-mixin` variants. `sbx` accepts
  `agent-sessions@1` but doesn't run it, and doesn't support the
  interactive capability.

### git-identity@1

```yaml
- type: com.docker.sandbox/git-identity@1
  optional: true
  description: Attribute commits to the user
```

- It takes no config. It discloses the user's name and email, and grants
  no authentication or signing.
- Under `sbx`, it needs `user.name` and `user.email` in the host's git
  config.
