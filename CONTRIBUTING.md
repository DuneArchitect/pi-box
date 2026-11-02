# Contributing

## How to release

Every image (a top-level directory with a `VERSION` file, such as `agent-shell/` and `agent-shell-docker/`) is versioned on its own. `bin/release` writes changesets, cuts Releases from them, and builds the images. There are no git tags: `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release. See `docs/adr/0002-releases-cut-on-pr-branches.md` for why.

### When a change needs a changeset

A change needs a changeset when it materially alters an image: it changes a file in the image's directory in a way that changes the final image (the `Dockerfile`, files it copies, build arguments). Changes only to `*.md`, `scout/`, or `examples/` don't alter the image and need no changeset.

Choose the size by what changes for someone building on or running the image:

| Size | When | Examples |
| -- | -- | -- |
| `patch` | Nothing they rely on changes | Security fixes, refreshed CA bundle, smaller image |
| `minor` | Something is added, and everything they relied on still works | A new tool, a new environment variable |
| `major` | Something they may rely on is removed or behaves differently | A tool removed, the `agent` user, `PATH`, or entrypoint changed, a new Upstream image |

A change to `agent-shell` usually also changes `agent-shell-docker`, which builds on it. Add a changeset for each image whose users notice the change.

### Workflow

1. Make the change. Run `bin/release add` and commit the changeset it writes together with the change.
   * `bin/release add agent-shell` names the image. Run from an image's directory, `bin/release add` picks that image. Otherwise it lists the images and asks.
   * It asks for the size and a one-line description, which becomes the changelog line. It writes `<image>/.changeset/<slug>.<size>.md` and prints the path. It doesn't stage or commit.
   * Changesets can also be written by hand: the body is one changelog line without a leading `-`. Any further lines are indented under its bullet.
2. Before merging into `main`, run `bin/release cut` on the branch as its last commit. For each image with pending changesets it takes the largest size, writes `VERSION`, prepends a section to `CHANGELOG.md`, removes the changesets, and makes one commit, e.g. `Release agent-shell 0.4.0, agent-shell-docker 0.1.1`.
3. Merge into `main` by rebase or squash, with the branch up to date with `main`. Otherwise two branches that cut the same version could both merge without a conflict.

### Batching

PRs into a feature or rc branch keep their changesets pending: don't cut them. When that branch merges to `main`, cut it as a whole, as above. Squash the PRs into the feature branch so the final merge carries a clean history.

### Redoing a cut

If more changes land after the cut, drop the Release commit, commit the changes, and cut again:

```sh
git reset --hard HEAD~1   # brings the changesets back
# make and commit the changes, with changesets if needed
bin/release cut
```

### Publishing from `main`

```sh
bin/release build --release
```

This rebuilds every image from fresh upstream content (`--pull --no-cache`) for `linux/amd64` and `linux/arm64` with SBOM and provenance attestations, and loads the images into the local store. It pushes nothing. Instead it prints one `docker push` line per tag. Run them to publish:

| Tag | Meaning |
| -- | -- |
| `<image>` | Latest Release |
| `<image>_X.Y.Z` | That Release |
| `<image>_X.Y.Z_YYYYMMDD` | Snapshot tag: this build of that Release, dated in UTC. Tells apart rebuilds of the same version with different upstream packages |

Release builds need Docker's containerd image store, because the classic store can't hold multi-platform images or attestations.

For a local build, `bin/release build [image…]` builds for the host platform and loads only the `<image>` tag. Naming `agent-shell-docker` builds `agent-shell` first and uses it directly, never a copy from Docker Hub.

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
