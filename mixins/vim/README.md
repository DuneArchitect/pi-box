# Personal Vim Mixin Kit

This Mixin Kit supplies a full terminal Vim build and the `fzf` executable. It deliberately does not include the user's Vim settings or plugin repositories: those remain on the host and are mounted read-only at `/home/agent/.vim` through the user's `~/.sbxenv.yaml` configuration.

Keep the host config at `~/.vim/.vimrc`. The Mixin writes a generic `~/.vimrc` wrapper that loads it and moves backup, swap, and netrw state under `~/.local/state/vim`. The host's `~/.vim/after/plugin/source-vimrc.vim` can source the config again after plugin packages load; its autocommands should therefore be idempotent.

The host plugin tree must include the Vim packages, including `fzf.vim`. The Mixin provides the separate `fzf` executable on `PATH`. Updating the host config or plugin files does not require rebuilding the Mixin; start a new Vim process to load changes.

The Mixin enables Vim's built-in OSC 52 clipboard provider when available. Yanks write through the terminal. Pasting from the system register may cause the terminal to request host clipboard contents; configure iTerm2 to ask for approval on each request. The provider does not read the clipboard at startup or on focus changes. This terminal bridge is separate from an `sbx` clipboard capability.

At build time, `resolve-args` selects Vim's latest stable signed version tag and fzf's latest stable GitHub release. The source archive for the resolved Vim tag is fetched with a computed SHA-256; fzf release archives must match their published per-architecture SHA-256 digests. Later builds can therefore advance to newer upstream releases, while each individual build uses explicit, verified inputs. The Mixin Kit itself is versioned by this repository's release process.
