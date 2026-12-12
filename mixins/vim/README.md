# Personal Vim Mixin Kit

This Mixin Kit supplies a full terminal Vim build and the `fzf` executable.

## Usage

To sync the host machine's vim settings and plugins, this Mixin expects `~/.sbxenv.yaml` to mount the user's `~/.vim` directory to the sandbox readonly:

```yaml
# ~/.sbxenv.yaml
schemaVersion: "1"
agent: pi-box
workspace: ${{ env.projectDir }}

kits:
  - dunearchitect/vim-mixin

additionalWorkspaces:
  - path: ./.vim  # relative paths resolve from this file's directory
    target: /home/agent/.vim
    readOnly: true
```

Ensure your `.vimrc` lives at `~/.vim/.vimrc`.  Vim will pick up configuration in this location.  If you prefer to leave it in your home directory, be sure to symlink into `~/.vim`.

Some plugins require re-sourcing configuration after they load. An example setup needs to be provided here.

The Mixin enables Vim's built-in OSC 52 clipboard provider when available. Yanks write through the terminal. Pasting from the system register may cause the terminal to request host clipboard contents; configure your terminal to ask for approval on each request. The provider does not read the clipboard at startup or on focus changes. This terminal bridge is separate from an `sbx` clipboard capability, which is not yet supported.

At build time, `resolve-args` selects Vim's latest stable signed version tag and fzf's latest stable GitHub release. The source archive for the resolved Vim tag is fetched with a computed SHA-256; fzf release archives must match their published per-architecture SHA-256 digests. Later builds can therefore advance to newer upstream releases, while each individual build uses explicit, verified inputs. The Mixin Kit itself is versioned by this repository's release process.
