# Example Kits

Browse: https://github.com/docker/sandbox-kit-spec/tree/main/examples

Fetch an example's files directly:

- `https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/examples/<kit>/<kit>.yaml`
- `https://raw.githubusercontent.com/docker/sandbox-kit-spec/main/examples/<kit>/<kit>.dockerfile`

Most examples declare `agent-context@1` and `@2` side by side as
optional entries during the runtime rollout, so those two are left out
below.

## Start here

| Kit | Kind | Why read it |
|---|---|---|
| `hello` | workload | The smallest workload: a `dhi.io/sbx-templates` base, a build arg, guidance, `network-policy@2`, `sbx@1` |
| `gh` | mixin | A self-contained tool overlay (Nix closure), a version arg, a proxy-managed credential |
| `tool` | mixin | The smallest content mixin with a `lifecycle@1` hook |
| `motd` | mixin | The single-file inline `build:` form (no `.dockerfile`) |
| `gh-comment` | mixin | The `gh` Kit as a comment descriptor (`gh-comment.dockerfile` only, no `.yaml`) |
| `team` | set | Publishing a composition as one Kit (`team.yaml` only) |

## By pattern

| Need | Kits |
|---|---|
| One agent shipped as both workload and mixin | `claude` + `claude-mixin`, `codex` + `codex-mixin`, `cursor` + `cursor-mixin`, `gemini` + `gemini-mixin`, `opencode` + `opencode-mixin`, `devin` + `devin-mixin`, `docker-agent` + `docker-agent-mixin` |
| Minimal shell workloads | `shell`, `alpine` |
| Headless + interactive session verbs | `claude`, `codex`, `cursor`, `gemini`, `opencode` |
| ACP launch (`acp@1`) | `claude-acp`, `codex-acp`, `cursor`, `gemini`, `opencode` |
| Sets over ACP adapters | `claude-acp-set`, `codex-acp-set` |
| SSH agent | `github-ssh` (auth), `git-signing` (commit signing) |
| Persistent volume, ports, resources, `long-running@1` | `wordpress` |
| Privileged builder with registry access | `builder` |
| Optional capability group | `optional-cache` (volume), `shared-cache` (host-mount) |
| Bundled skills (`agent-skill@1`) | `review-skill`, `skills-hub` (arg-driven) |
| Agent skill discovery (`agent-skills@1`) | `claude`, `codex`, `cursor`, `devin`, `opencode` and their mixins |
| Workload that doesn't use `dhi.io/sbx-templates` | `devin`, `wordpress` (their recipes explain why) |
| Kit with migration notes from v2 | `claude` (`# MIGRATION NOTE:` comments) |

Kits with a `README.md`: `optional-cache`, `shared-cache`, `skills-hub`.
