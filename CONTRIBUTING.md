# Contributing

## How to release

Every image (a top-level directory with a `VERSION` file, such as `agent-shell/` and `agent-shell-docker/`) is versioned on its own. `bin/release` writes changesets, cuts Releases from them, and builds the images. `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release. See `docs/adr/0002-releases-cut-on-pr-branches.md`.

### Adding a changeset

When a change has materially altered the images, usually by updating its `Dockerfile`, document the change with `bin/release add` and commit the resulting changeset along with the change.  Changes only to `*.md`, `scout/`, or `examples/` don't alter the image and need no changeset.

Choose what version to bump by what changes for consumers of the image:

| Size | When | Examples |
| -- | -- | -- |
| `patch` | Resulting image is largely unchanged. | Security fixes, refreshed CA bundle, minor tweaks |
| `minor` | Something is added or updated, and resulting image behavior is identical | A new tool, a new environment variable, updating a dependency |
| `major` | Features of the image are removed or behave differently | A tool removed, interface changes, entrypoint changed, a completely new Upstream image |

#### Versioning

Images in this repository depend on each other. For example `pi-sbx-docker` builds on `agent-shell-docker`, which builds on `agent-shell`. An update to `agent-shell` should also bump the matching version for all its dependencies, ie. a `minor` update bumps the `minor` version of all the rest.

Note that these images are rebuilt on a schedule. Therefore, individual packages can be updated between builds, while keeping the same version. To utilize a pinned version of an image, use the snapshot tag: `pi-sbx_0.2.3_2026113`, which is immutable.

### Workflow

1. Make the change. Run `bin/release add` and commit the changeset it writes together with the change.
   * Run from an image's directory, or name the image: `bin/release add agent-shell`
   * It asks for the bump-size and a one-line description, which becomes the changelog line written to `<image>/.changeset/<slug>.<size>.md`
   * Changesets can also be written by hand: the body is one changelog line without a leading `-`. Indent any further lines under its bullet.
2. Before opening a pull request into `main`, run `bin/release cut` on the branch as its last commit. For each image with pending changesets it takes the largest bump-size, writes `VERSION`, prepends to `CHANGELOG.md`, removes the changesets and commits, e.g. `Release agent-shell 0.4.1, agent-shell-docker 0.2.1`.

### Batching

Changes can be batched by utilizing a feature or rc branch to keep their changesets pending. When the feature branch is ready to be merged to `main`, then cut the release as above.

### Redoing a cut

If more changes land after the cut, drop the Release commit, commit the changes, and cut again:

```sh
# brings the changesets back
git reset --hard HEAD~1
# Commit new changes and add new changeset
bin/release cut
```

## Publishing

### Creating production builds
```sh
bin/release build --release
```

This rebuilds every image from fresh upstream content (`--pull --no-cache`) for `linux/amd64` and `linux/arm64` with SBOM and provenance attestations, and loads the images into the local store. Publishing the images is done in a separate step.

| Tag | Meaning |
| -- | -- |
| `<image>` | Latest Release |
| `<image>_X.Y.Z` | That Release |
| `<image>_X.Y.Z_YYYYMMDD` | Snapshot tag: this build of that Release, dated in UTC. Tells apart rebuilds of the same version with different upstream packages |

_Release builds need Docker's containerd image store, because the classic store can't hold multi-platform images or attestations._

For a local build, `bin/release build [image…]` builds for the host platform and loads only the `<image>` tag. Naming `agent-shell-docker` builds `agent-shell` first locally and uses it directly.

### When `bin/release` refuses

| Command | Message | What to do |
| -- | -- | -- |
| any | `missing subcommand`, `unknown subcommand: …` | Use `build`, `add`, or `cut`. |
| `add`, `build` | `unknown image: …` | Use a top-level directory that has a `VERSION` file. |
| `build` | `unknown option: …` | The only option is `--release`. |
| `add` | `add takes at most one image` | Name one image per changeset. |
| `cut` | `cut takes no arguments` | Run `bin/release cut` alone. It cuts every image with pending changesets. |
| `add` | `no input; nothing written` | Input ended before all answers were given. Run it again in a terminal. |
| `cut`, `build --release` | `the working tree has uncommitted changes (untracked files count); commit or remove them first` | Commit, stash, or delete the changes, including untracked files. |
| `cut` | `refusing to cut a Release on main; …` | Cut on your branch before merging. |
| `cut` | `…: name must end in .patch.md, .minor.md, or .major.md` | Rename the changeset with a valid size, commit, and cut again. |
| `cut` | `…: body is empty` | Write a changelog line into the changeset, commit, and cut again. |
| `cut`, `build` | `<image>/VERSION must be a single line X.Y.Z` | Fix `VERSION` to one line, such as `0.3.0`, and commit. |
| `cut` | `commit failed; run 'git reset --hard' to undo the cut, …` | Run `git reset --hard`, fix the git error shown above it (often a missing `user.name` or `user.email`), and cut again. |
| `build --release` | `pending changesets must be released before a release build; …` | A branch merged without its Release. Cut it on a branch and merge that into `main`. |
| `build --release` | `cannot read 'docker info'; is Docker running?` | Start Docker. |
| `build --release` | `Docker is not using the containerd image store, …` | In Docker Desktop, enable *Use containerd for pulling and storing images*. On Docker Engine, set `"features": {"containerd-snapshotter": true}` in `daemon.json` and restart the daemon. |
| `build --release` | `'docker buildx bake --print' failed; …` | `docker-bake.hcl` doesn't evaluate. Run `docker buildx bake --print` to see the error. Nothing was built. |
| `build --release` | `found no tags to push in 'docker buildx bake --print' output; …` | Nothing was built. Your buildx prints a layout `bin/release` doesn't parse, so update `push_commands` in `bin/release` to match it. |
