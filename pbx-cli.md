# Build `pbx`, a host CLI for pi-box

Wrap `sbx` to create, run and reattach to pi-box sandboxes. Keep CLI configuration and sandbox choices outside the [shared Pi agent directory](pbx-agent-directory.md). Never mount them as part of Pi's environment.

## Commands

| Command | Behavior |
| --- | --- |
| `pbx init` | Create `~/.pbx/agent/`. On first use, offer `pbx sync sandbox` if `~/.pi/agent/` exists. Declining or having no host Pi leaves a clean setup. |
| `pbx run` | Offer initialization on first use. Select the project, direct or clone mode, Workload Kit, Mixin Kits, capabilities and mounts. Add the shared writable Pi agent directory by default. |
| `pbx run --isolated` | Omit the shared mount at creation. Do not seed from shared state. Preserve the creation choice on reattach. |
| `pbx sync sandbox` | Copy from host Pi (`~/.pi/agent/`) to pi-box (`~/.pbx/agent/`). |
| `pbx sync host` | Copy from pi-box to host Pi. |

Pass `--approve` to sandbox Pi for project trust instead of changing `defaultProjectTrust`. No automatic sync on launch or reattach, watcher, or CLI package installer.

## Sync policy

The argument names the **destination**. Both directories are on the host; no running sandbox is needed. Each invocation is a one-way copy, not a mirror.

- Include `AGENTS.override.md`, `AGENTS.md`, `CLAUDE.md` (including supported `.MD` variants), `SYSTEM.md`, `APPEND_SYSTEM.md`, `keybindings.json`, `prompts/`, `themes/` and all `skills/`. Skip generated or external dependencies (e.g. `node_modules/`, `.venv/`), secret files and symlinks that lead outside the selected resources. Users handle platform-specific skill fixes.
- Merge only approved `settings.json` properties into the destination. Copy portable display, interaction, thinking, context and model preferences. Review tool lists, resource paths and npm/Git package declarations: importing a package can run code on the host. Skip local package paths and credential-bearing URLs.
- Preserve destination commands (e.g. `shellCommandPrefix`, `npmCommand`), proxy, session paths, trust, installation IDs, changelog state and unknown fields.
- Exclude everything else, notably `extensions/`, pi-box-only `pi-kit-context/`, installed packages, caches, sessions, authentication, MCP and model configuration. Pi installs declared packages in the destination environment.

## Acceptance checks

- Exercise first use with and without host Pi, both mount modes and reattachment. Repeated launches never overwrite settings.
- Support `--dry-run` in both directions. Preview changes, flag scripts and package changes, and confirm before writing. Apply only reviewed content within the intended directories; never delete destination-only resources.
- Verify both directions preserve excluded files and settings, including host credentials. Cancellation and dry runs leave both directories unchanged.
