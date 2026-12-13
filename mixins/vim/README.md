# Personal Vim Mixin Kit

This Mixin Kit supplies a full terminal Vim build and the `fzf` executable.

## Usage

To sync the host machine's vim settings and plugins, this Mixin expects the user's `~/.vim` directory to be mounted read-only at `/home/agent/.vim`, as an additional workspace:

```console
$ sbx run dunearchitect/pi-box:pi-docker . ~/.vim:/home/agent/.vim:ro --kit dunearchitect/vim-mixin
```

The first path after the agent is the primary workspace and cannot take a target, so `.` keeps the current directory in that slot. Each later path is an additional workspace, written as `PATH:TARGET:ro`.

Keep your Vim configuration at `~/.vim/vimrc` (no leading dot). Only `~/.vim` is mounted, so a `~/.vimrc` in your home directory is not visible in the sandbox. Vim reads `~/.vim/vimrc` when no `~/.vimrc` exists. If you prefer to keep editing `~/.vimrc`, make it a symlink to the real file: `ln -s .vim/vimrc ~/.vimrc`. Do not link the other way: a `~/.vim/vimrc` that points back to `~/.vimrc` breaks in the sandbox, because that target is missing there or is the Mixin's own `~/.vimrc`. In the sandbox, the Mixin writes its own `~/.vimrc`, which sources `~/.vim/vimrc` explicitly because Vim reads only the first vimrc it finds.

### Settings that depend on plugins

Vim reads your vimrc before it loads plugins, so at that point the packages in `~/.vim/pack/*/start` are not on `runtimepath` yet. Anything that depends on a plugin, such as a plugin's colorscheme or a call to a plugin's functions, fails or is skipped. Vim loads `after/plugin/` scripts once every plugin has loaded, so sourcing your vimrc again from there applies those settings:

```vim
" ~/.vim/after/plugin/source-vimrc.vim
let s:host_vimrc = expand('~/.vim/vimrc')
if filereadable(s:host_vimrc)
  execute 'source ' . fnameescape(s:host_vimrc)
endif
unlet s:host_vimrc

if exists('*VimMixinApplySandboxSettings')
  call VimMixinApplySandboxSettings()
endif
```

vimrc then runs twice on each start, so it must be safe to source more than once:
- Put autocommands in an `augroup` that starts with `autocmd!`, so they are not added twice.
- Guard plugin-dependent commands so the first pass skips them, for example `if !empty(globpath(&runtimepath, 'colors/OceanicNext.vim'))` before `colorscheme OceanicNext`.

`VimMixinApplySandboxSettings()` exists only in the sandbox, where the Mixin's `~/.vimrc` defines it. It points Vim's backup, swap, undo, and netrw files at `~/.local/state/vim`, which overrides any path your vimrc sets under the read-only `~/.vim`. The `exists()` check skips the call on the host, so the same script works in both places. The Mixin also applies these paths before plugins load, so they hold even when `after/plugin/` scripts do not run, for example with `vim --noplugin`.

The Mixin enables Vim's built-in OSC 52 clipboard provider when available. Yanks write through the terminal. Pasting from the system register may cause the terminal to request host clipboard contents; configure your terminal to ask for approval on each request. The provider does not read the clipboard at startup or on focus changes. This terminal bridge is separate from an `sbx` clipboard capability, which is not yet supported.

At build time, `resolve-args` selects Vim's latest stable signed version tag and fzf's latest stable GitHub release. The source archive for the resolved Vim tag is fetched with a computed SHA-256; fzf release archives must match their published per-architecture SHA-256 digests. Later builds can therefore advance to newer upstream releases, while each individual build uses explicit, verified inputs. The Mixin Kit itself is versioned by this repository's release process.
