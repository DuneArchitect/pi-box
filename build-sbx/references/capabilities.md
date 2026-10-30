# Capability chooser

Each type is `com.docker.sandbox/<type>`. For a type's full contract, fetch:

- Page: `https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/capabilities/com.docker.sandbox/<type>.md`
- Config schema: `https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/schema/capabilities/com.docker.sandbox/<type>.schema.json`

Arity comes from SPEC-v3 §7.2. "Easy to get wrong" condenses the
"Capabilities" table in
https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/create-kit-v3/SKILL.md.
For the Example column, see [examples.md](examples.md).

| Type | Use for | Arity | Easy to get wrong | Example |
|---|---|---|---|---|
| `network-policy@1` | Egress by host | singleton | Phase-scoped; an absent phase grants nothing | `shell`, `claude` |
| `network-policy@2` | Egress bounded by method/path | singleton | Can't coexist with `@1`; check which bounds the runtime actually enforces | `gh`, `hello` |
| `credential@1` | One service's auth | per (service, phase) | Required unless `optional: true`; inject domains must be in the phase's allow list | `gh`, `claude` |
| `ssh-agent@1` | git over SSH, commit signing | per phase | Set `unrestricted: false`; use `sign: [git]` for signing; usually `optional: true` | `github-ssh`, `git-signing` |
| `lifecycle@1` | Install/startup hooks, staged files, interactive argv | singleton | Hook env is deny-by-default | `tool`, `claude` |
| `volume@1` | Persistent private paths | per path | Settings can't change on recreate; an omitted `size` conflicts with an explicit one | `wordpress`, `optional-cache` |
| `host-mount@1` | Host-shared cache or data | per path | Give only the in-container path; it conflicts with a volume at the same path | `shared-cache` |
| `port@1` | Inbound ports | per (container, transport) | Only declare ports you need | `wordpress`, `builder` |
| `resources@1` | CPU/memory limits | singleton | — | `wordpress`, `builder` |
| `privileged@1` | Elevation | singleton, no config | The largest widening available | `builder` |
| `long-running@1` | Outlive client sessions | singleton, no config | Doesn't mean restart-on-failure | `wordpress` |
| `git-identity@1` | Commits attributed to the user | singleton, no config | Sets name/email only; signing is a separate grant | — |
| `kit-registry@1` | Registry access for Kits | singleton, no config | — | `builder` |
| `sbx@1` | "Launch this as an agent" | singleton, no config | Workload-only; on a mixin it fails validation | all agent workloads |
| `agent-context@2` | Inline guidance for the agent | per profile destination | `content:` only; don't mix with selected @1 entries; warns above 64 KiB, fails above 512 KiB | most examples |
| `agent-context@1` | Legacy progressive guidance | per profile destination | A mixin with a `filename` also needs an absolute `directory` | most examples (optional, alongside @2) |
| `agent-skill@1` | One bundled skill | per effective name | `path` must be absolute and literal once published | `review-skill`, `skills-hub` |
| `agent-skills@1` | Where the agent discovers skills | per path | Declared on the agent Kit, not the skill Kit | `claude`, `codex` |
| `acp@1` | ACP agent launch command | per agent | A complete stdio command, not an argv tail; usually `optional: true` | `claude-acp`, `cursor` |
| `agent-sessions@1` | Headless verbs (prompt, continue, resume, list) | singleton | Only flags verified against the real CLI | `claude`, `codex` |
| `agent-interactive-sessions@1` | TUI verbs | singleton | A present key means the verb is supported, so declare only verified verbs | `claude`, `codex` |
| `usb-device@1` | USB passthrough | instance | — | — |

## Rules across types

- `optional: true` → the entry is skipped and recorded if the host can't
  grant it. Required (the default) → the launch is refused. SPEC-v3 §7, §7.3.
- Unknown types are carried opaquely. A host refuses an unknown
  required type. SPEC-v3 §7.3.
- Groups couple optional features together; `optional` goes on the
  group only. SPEC-v3 §7.1.1.
- Permission surface and the gate are covered in SPEC-v3 §7.4.
- Volume/host-mount merge and conflict rules: the prose after the
  capabilities table in create-kit-v3 SKILL.md, and the `volume@1` page.
- Where agents look for context files:
  https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/agent-context-placement.md

SPEC-v3 is at
https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/SPEC-v3.md.
