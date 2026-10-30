# Editing an existing Kit

Capability pages are at
`https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/docs/spec/capabilities/com.docker.sandbox/<type>.md`.
For SPEC-v3 sections, see [source-map.md](source-map.md).

## First, get the source

| You have | Do |
|---|---|
| A Kit directory | Read `<kit-name>.yaml` and `<kit-name>.dockerfile`; keep the comments, which record the reasoning |
| A published ref only | `kit-tck inspect <ref>` prints the descriptor; `kit-tck inspect <ref> --dockerfile > <kit-name>.dockerfile` recovers the recipe |
| A running sandbox | `/usr/share/sandbox/kit/<kit-name>/kit.yaml` and `kit.dockerfile` |
| A v2 `spec.yaml` | Stop: follow https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/skills/migrate-kit-to-v3/SKILL.md |

## Common edits

| Edit | What to watch | Source |
|---|---|---|
| Allow a new host | Put it in the phase that reaches it: `install` for install hooks, `runtime` for the agent and startup hooks | `network-policy@1` page |
| Bound a host to specific HTTP methods/paths | Switch to `network-policy@2`; it can't coexist with `@1`; bounded entries name hosts literally | `network-policy@2` page |
| Add a credential | `optional: true` unless the Kit can't run without it; each `inject[].domain` must be in that phase's allow list, matched exactly (a wildcard doesn't count) | `credential@1` page |
| Add or change a hook | Hook env is deny-by-default; declare every variable it or its child processes read (`HTTP_PROXY`, `HTTPS_PROXY`, `SSH_AUTH_SOCK`, …) | `lifecycle@1` page |
| Bump the tool version | Change the `version` arg default, not the provide string; the recipe's version check should fail on mismatch | create-kit-v3 SKILL.md, "Versions, provides and requires" |
| Change a volume's size or mode | Retained volume settings can't change when the sandbox is recreated; recreation refuses. Users must remove the sandbox | `volume@1` page |
| Rename or remove a field | Decoding is strict, so older readers reject new fields and new readers reject removed ones | SPEC-v3 §1.2 |
| Move agent guidance from @1 to @2 | Inline the body as `content:` and remove `contentFile`; migrate every selected contributor together because mixing is an error; audit `${{ kit.* }}` spellings | migrate-kit-to-v3 SKILL.md, "Migrating agent-context@1 to @2" |
| Make a feature optional together with its hooks/files | Wrap them in a `group` with `optional: true` on the group, not on its members | SPEC-v3 §7.1.1; `optional-cache` example |
| Use a path from the final env | `${{ kit.env.HOME }}`; `$HOME`, `${HOME}`, and `~/` stay literal | SPEC-v3 §6.1 |
| Add a `-mixin` variant of a workload | New sibling directory; drop `sbx@1`, `agent-sessions@1`, `agent-interactive-sessions@1` | FIELD-MAPPING.md, "Mixin variants" |
| Ship a skill | `agent-skill@1` with an absolute `path` under a Kit-specific prefix | `agent-skill@1` page; `review-skill` example |

Upstream skill URLs are listed in [source-map.md](source-map.md); examples
in [examples.md](examples.md).

## After the edit

1. Re-run `--output type=cacheonly`. A bad field fails in about a second,
   with its line number.
2. Re-run the local loop with `sbx run ./<kit-name> .`. It rebuilds only
   Kits whose source hash changed.
3. If you changed ownership or the overlay layout, repeat the
   composition check, not just the build. Fixing the uid numbers can still
   break the tool.
4. Inside the sandbox, check that what you declared actually arrived:
   `cat /usr/share/sandbox/kit/<kit-name>/kit.yaml`.
