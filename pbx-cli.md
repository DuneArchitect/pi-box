# Design Plan: `pbx`, a CLI for pi-box

We are creating a convenience CLI for running Pi Docker Sandboxes.

- Wrap `sbx` to create, run and reattach to pi-box sandboxes.
- Keep pbx configuration and sandbox choices outside the pbx agent directory (`~/.pbx/agent/`). This directory is distinct from the host Pi agent directory (normally `~/.pi/agent/`).
- Ship a single Crystal binary via an `install.sh` curl command.
- Keep the installer and Crystal CLI source in this repository, separate from `bin/release` and its future migration to Crystal.

## Kit updates — open questions

A nightly rebuild can change the harness or other dependencies without changing a Kit's release version. A version tag can therefore point to a newer build. A snapshot tag pins one immutable build.

For v3 Kit compositions, `sbx create` defaults to `--pull missing`, so creation may reuse a cached kit image. Reattaching to an existing sandbox does not update its Kits.

- Should `pbx create` request `--pull always` or keep the `sbx` default?
- Should `pbx` suggest recreating existing sandboxes? If so, what should trigger that suggestion?

## installer
- Roughly follows the structure of the Pi installer curl command: `curl -fsSL https://pi.dev/install.sh | sh`
- Prompts to run `pbx init` as last step of install
- Re-running prompts user to re-install or uninstall
- Uninstall asks if the user wants to remove:
  1. `sbx`
  2. The pbx agent directory
  3. The pbx configuration

## pbx Commands

### `pbx init`
   - Create `~/.pbx/agent/` if it does not exist. Offer `pbx sync sandbox` if `~/.pi/agent/` exists. Declining or having no host Pi leaves a clean setup.
   - Prompt for each of the following settings. These apply to all local `sbx` sandboxes, not just pi-box.
      - `sbx settings set clipboard.textCopy <true|false>`
      - `sbx settings set clipboard.textPaste <true|false>`
      - `sbx settings set clipboard.imagePaste <true|false>`
      - `sbx settings set telemetry.disabled <true|false>`
   - `clipboard.textPaste` is available in the `sbx settings` CLI even though the published settings reference omits it.
   - Open question: use `sbx settings set` or edit the platform-specific settings file directly? The CLI avoids depending on the file's location and format.

### `pbx create <pi|pi-docker|fullKitName> [project-directory] [--name sandbox-name] [--clone|--no-clone] [--isolate] [--kit kitName] [--kit-arg arg-value]`
   - `pbx` builds the command that's passed to `sbx`, ie. `sbx create dunearchitect/pi-box:pi . ~/.pbx/agent:/home/agent/.pi/agent --kit dunearchitect/github-mixin --kit-arg github-mixin.repo=my-project --name my-project --clone`
   - The first argument selects the Workload Kit. `pi` resolves to `dunearchitect/pi-box:pi` and `pi-docker` to `dunearchitect/pi-box:pi-docker`. Both are tags in the same Docker Hub repository. A fully qualified reference is also allowed, but features that rely on pi-box conventions may not work with other Workload Kits.
   - Each `--kit` selects a Mixin Kit. Unlike the Workload Kits, pi-box Mixin Kits have their own repositories. A bare name defaults to the `dunearchitect` organization: `--kit crystal-mixin` means `--kit dunearchitect/crystal-mixin`. Specify other organizations explicitly, e.g. `--kit sbx/some-mixin`.
   - The project directory defaults to current-working directory.
   - The sandbox `--name` defaults to the current-working directory name.
   - `--clone` and `--no-clone` override `defaultClone` in the pbx configuration. Clone mode applies only to the project directory (the primary workspace). Additional workspaces, including the pbx agent directory, remain direct mounts with their configured access modes.
   - `--isolate` omits the pbx agent directory mount. It does not change the Workload Kit's persistent Pi sessions volume.

### `pbx run [sandbox-name]`
   - Reattach with `sbx run --name <sandbox-name>`. The name defaults to the current working directory name.
### `pbx shell [sandbox-name]`
   - Runs `sbx exec -it <sandbox-name> bash`
   - sandbox-name defaults to current working directory name
### `pbx sync <destination:sandbox|host>`
   The argument names the **destination**. Both Pi agent directories are on the host; no running sandbox is needed. Each invocation is a one-way copy, not a mirror.

   - `pbx sync sandbox` copies from the host Pi agent directory to the pbx agent directory.
   - `pbx sync host` copies from the pbx agent directory to the host Pi agent directory.
   - Require preview, review and confirmation in both directions. Back up the destination configuration in `/tmp` before applying changes.
   - Do not write through a destination symlink to a file outside the destination Pi agent directory.
   - Do not write an unreviewed replacement if a source file changes after preview.

   #### Sync policy (draft)
   - Include `AGENTS.override.md`, `AGENTS.md`, `CLAUDE.md` (including supported `.MD` variants), `SYSTEM.md`, `APPEND_SYSTEM.md`, `keybindings.json`, `prompts/`, `themes/` and all `skills/`. Skip generated or external dependencies (e.g. `node_modules/`, `.venv/`), secret files and symlinks that lead outside the selected resources. Users handle platform-specific skill fixes.
   - Merge only approved `settings.json` properties into the destination. Copy portable display, interaction, thinking, context and model preferences. Review tool lists, resource paths and npm/Git package declarations: importing a package can run code on the host. Skip local package paths and credential-bearing URLs.
   - Preserve destination commands (e.g. `shellCommandPrefix`, `npmCommand`), proxy, session paths, trust, installation IDs, changelog state and unknown fields.
   - Exclude everything else, notably `extensions/`, pi-box-only `pi-kit-context/`, installed packages, caches, sessions, authentication, MCP and model configuration. Pi installs declared packages in the destination environment.
   #### Use the source value for approved portable preferences
   - **Display:** `theme`, `editorPaddingX`
   - **Interaction:** `steeringMode`
   - **Thinking and context:** `defaultThinkingLevel`, `compaction`
   - **Model preferences:** `defaultProvider`, `defaultModel`, `enabledModels`
   #### Keep the destination value for local settings
   - **Shell and commands:** `shellPath`, `shellCommandPrefix`, `npmCommand`, `selfUpdateCommand`
   - **Editor, proxy, sessions, and trust:** `externalEditor`, `httpProxy`, `sessionDir`, `defaultProjectTrust`
   - **Identifiers and changelog state:** `deviceId`, `trackingId`, `lastChangelogVersion`, `extensionChangelogVersions`
   - **Unknown properties and destination-only preferences:** Leave them unchanged. If the destination has a portable preference that the source lacks, don’t delete or reset it.
   #### Review tool lists, resource paths, and package declarations separately
   - The `pbx sync host` scenario requires the preview to call out changes to **tool lists**, **resource paths**, and **eligible npm and Git package declarations**.
   - The user can approve just the package declarations. In that case, the host receives the approved declarations while its tool list and resource paths stay unchanged.
   - Local package paths and credential-bearing URLs are excluded, and `pbx` itself must not install packages or run their code.
   #### Project trust: merge rule vs. launch behavior
   - **During sync:** Never copy `defaultProjectTrust` from the source. Preserve the destination's setting.
   - **At launch:** Pi accepts `ask` (the default), `always`, or `never` for `defaultProjectTrust`. Whether to leave Pi's trust behavior unchanged, set `always` in the pbx agent directory, or pass `--approve` for a Pi invocation remains open.
   #### Still unspecified
   - Unclear how to merge values *within* a property—for example, whether `compaction` is replaced as a whole or merged field by field, or whether `enabledModels` replaces the destination list or combines with it.
### `pbx port`
   - Simple pass through to `sbx port`
### `pbx reset <all|credentials>`
   - `pbx reset all` runs `sbx reset`. This resets the entire local Docker Sandboxes installation, including unrelated sandboxes, policies and stored secrets.
   - `pbx reset credentials` clears the credential bindings in `~/.config/sbx/credentials.yaml` so Kits must obtain approval again. This affects all bindings in that file, not just those used by pi-box. It does **not** delete stored secrets.

### `pbx policy`
   - Let the user select one or more pending approvals interactively instead of copying IDs from `sbx policy approval ls`.
   - Present the options offered by each approval and submit the selected option with `sbx policy approval respond <approval-id> --option <option-id>`.
   - For network requests, `allow` grants access for the requesting sandbox. `dismiss` leaves the destination blocked without adding a deny rule. A later request can prompt again.

## pbx Background hooks
- Checks for updates
- Flag potentially stale Pi sessions volumes.
   - Both pi-box Workload Kits store Pi sessions on a persistent volume at `/home/agent/.pi/agent/sessions` by default, separate from the shared pbx agent directory.
   - Since `sbx` 0.56, removing a local sandbox retains its block volumes. Recreating a sandbox with the same name and compatible volume request at the same path reattaches the existing data.
   - A volume is stale when the user no longer intends to recreate the sandbox or reuse its sessions. An unmounted volume or a missing sandbox alone does not establish that.
   - Warn about candidates and show `sbx volume rm <volume-name>` for manual removal. How to identify candidates remains open.
- Check for divergence between the syncable contents of the host Pi agent directory and the pbx agent directory, and offer to run sync.
- If any of these hooks take time, for example update check, we will run them less often than every invocation.


## pbx CLI Configuration

- Keep pbx configuration in `~/.config/pbx/config.yaml`. Do not depend on `~/.sbxenv.yaml`: support for that file is inconsistent and its behavior changes frequently.
- Can specify default kits to include on every `pbx create`, and default kit args.
- As necessary, provides interpolation values, for example {dirName} to help with convention-based kit args.
   - ie., the github-mixin requires a "github-mixin.repo" kitArg, which by convention will be the name of the workspace directory the sandbox is being mounted on, ie. the repo/project name. It would be nice if the user can configure this in the config.yaml, via some placeholder that indicates the CLI should insert the current-working directory name.
- Can provide default additional mounts, e.g. `~/.vim:/home/agent/.vim:ro`. The pbx agent directory is mounted by default unless the user passes `--isolate` at creation.
- Can disable any of the background hooks that run when pbx is invoked:
   - update check, stale volume warning, sync check etc.
- defaultClone: true|false - specifies whether or not the working directory is cloned by default when creating a sandbox.

