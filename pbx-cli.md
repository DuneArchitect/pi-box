# Design Plan: `pbx`, a CLI for pi-box

We are creating a convenience CLI for running Pi Docker Sandboxes.

- Wrap `sbx` to create, run and reattach to pi-box sandboxes.
- CLI configuration and sandbox choices stay outside the pbx agent directory (~/.pbx/agent/).
- Ships as a single crystal binary via an install.sh curl command.
- The install script source, as well as the crystal CLI source will live in this repository.  A future change will migrate `bin/release` to crystal. These scripts must all live in this mono-repo without interering with one another.

## Questions
1. How do we want to handle Kit updates? Once we get the weekly build running, even the same 'version' of a Kit could have its dependencies updated. Simply on creation? Do we then suggest users recreate their sandboxes after X days?

## installer
- Roughly follows the structure of the Pi installer curl command: `curl -fsSL https://pi.dev/install.sh | sh`
- Prompts to run `pbx init` as last step of install
- Re-running prompts user to re-install or uninstall
- Uninstall asks if the user wants to remove:
  1. sbx, pbx agent config, pbx cli config

## pbx Commands

### `pbx init`
   - Create `~/.pbx/agent/` if it does not exist. Offer `pbx sync sandbox` if `~/.pi/agent/` exists. Declining or having no host Pi leaves a clean setup.
   - Prompts for each of these sbx settings commands:
      - `sbx settings set clipboard.textCopy <true|false>`
        `sbx settings set clipboard.textPaste <true|false>`
        `sbx settings set clipboard.imagePaste <true|false>`
        `sbx settings set telemetry.disabled <true|false>`
      - Or alternatively, sets them directly in the sbx settings file: `~/Library/Application\ Support/com.docker.sandboxes/sandboxes/settings.json`. CLI is maybe more reliable.
### `pbx create <pi|pi-docker|fullKitName> [project-directory] [--name sandbox-name] [--clone|--no-clone] [--isolate] [--kit kitName] [--kit-arg arg-value]`
   - `pbx` builds the command that's passed to `sbx`, ie. `sbx create dunearchitect/pi-box:pi . ~/.pbx/agent:/home/agent/.pi/agent --kit dunearchitect/github-mixin --kit-arg github-mixin.repo=my-project --name my-project --clone`
   - `--kit` arguments ommitting the DockerHub organization (ie. <organization>/<repository>) will default to using the `dunearchitect/` organization, such that users may do `--kit crystal-mixin` instead of `--kit dunearchitect/crystal-mixin`. For official kits that would normally be autofilled, the user would have to manually specifiy the organization `--kit sbx/some-mixin`
   - The same works for the first arg, the Workload Kit.  `pi` and `pi-docker` evaluate to `dunearchitect/pi` etc., but another fully qualified kit name is allowed. Tho this might break pi-box, because many of the features rely on behavior specific to these kits (but a fork could conceivably work).
   - The project directory defaults to current-working directory.
   - The sandbox `--name` defaults to the current-working directory name.
   - Whether or not `--clone` is passed by default is configured in the pbx CLI config. The command line args `--clone|--no-clone` override this default.
   `--isolate` - Omits mounting the pbx agent directory.
### `pbx run [sandbox-name]`
   - Defaults sandbox-name to current working directory name
### `pbx shell [sandbox-name]`
   - Runs `sbx exec -it <sandbox-name> bash`
   - sandbox-name defaults to current working directory name
### `pbx sync <destination:sandbox|host>`
   - Syncs syncable configuration from Pi agent directory to target, ie. from host Pi to pi-box or pi-box to host Pi.
   - Backs up the destination config to a `/tmp` directory before copying the new config over, to allow for "undoing" the changes.
   - Require preview and review + confirmation in both directions
   - Do not write 
   - Do not write through a destination symlink to a file outside the destination Pi agent directory
   - Do not write an unreviewed replacement if a source file changes after preview.
   #### Sync policy
   The argument names the **destination**. Both directories are on the host; no running sandbox is needed. Each invocation is a one-way copy, not a mirror.
   - Include `AGENTS.override.md`, `AGENTS.md`, `CLAUDE.md` (including supported `.MD` variants), `SYSTEM.md`, `APPEND_SYSTEM.md`, `keybindings.json`, `prompts/`, `themes/` and all `skills/`. Skip generated or external dependencies (e.g. `node_modules/`, `.venv/`), secret files and symlinks that lead outside the selected resources. Users handle platform-specific skill fixes.
   - Merge only approved `settings.json` properties into the destination. Copy portable display, interaction, thinking, context and model preferences. Review tool lists, resource paths and npm/Git package declarations: importing a package can run code on the host. Skip local package paths and credential-bearing URLs.
      - `settings.json` should have a `defaultProjectTrust` of allow-all. And this settings not sync.
        - Alternatively, --approve could be passed as part of the Pi startup.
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
   - **During sync:** Both files agree that `defaultProjectTrust` must not be copied from the source.
   #### Still unspecified
   - Unclear how to merge values *within* a property—for example, whether `compaction` is replaced as a whole or merged field by field, or whether `enabledModels` replaces the destination list or combines with it.
### `pbx port`
   - Simple pass through to `sbx port`
### `pbx reset <all|credentials>`
   - all runs `sbx reset`
   - credentials clears the `~/.config/sbx/credentials.yaml` file

### `pbx policy`
   - Assists the policy approval process. Currently with raw `sbx` it's cumbersome:
      1. Run `sbx policy approval ls`
      2. Copy the id of the pending approval
      3. Run `sbx policy approval respond <pasted-id> --option <allow|deny>`
   - Making an interactive prompt to select the pending approval(s) user wants to respond to, and then a simple "allow/deny" should speed this up

## pbx Background hooks
- Checks for updates
- Checks for stale /sessions volumes
   - warns with the command to delete
- Check for divergence between host Pi and pi-box sycnable agent-configuration, offers to run sync
- If any of these hooks take time, for example update check, we will run them less often than every invocation.


## pbx CLI Configuration

- Lives at `~/.config/pbx/config.yaml`
- Can specify default kits to include on every `pbx create`, and default kit args.
- As necessary, provides interpolation values, for example {dirName} to help with convention-based kit args.
   - ie., the github-mixin requires a "github-mixin.repo" kitArg, which by convention will be the name of the workspace directory the sandbox is being mounted on, ie. the repo/project name. It would be nice if the user can configure this in the config.yaml, via some placeholder that indicates the CLI should insert the current-working directory name.
- Can provide default additional mounts, ie. `~/.vim:/home/agent/.vim:ro` (the pbx agent dir is mounted by default, unless the user passes `--isolate` to creation.
- Can disable any of the background hooks that run when pbx is invoked:
   - update check, stale volume warning, sync check etc.
- defaultClone: true|false - specifies whether or not the working directory is cloned by default when creating a sandbox.

