# Contributing

## Running tests

`bin/tests` runs the [bats](https://github.com/bats-core/bats-core) suite for `bin/release`. On the first run it fetches bats-core, bats-support, and bats-assert as git submodules under `tests/libs/`.

```sh
bin/tests                              # fast tier only
bin/tests --int                        # integration tier only
bin/tests --all                        # both tiers
bin/tests tests/release/cut.bats       # specific files
```

### Fast tier (`tests/release/`)

Covers `add`, `cut`, `check`, `build` argument checks, and the command dispatcher. It needs `jq`, but no Docker daemon: the helpers point `DOCKER_HOST` at a socket that doesn't exist, so any Docker call fails. Each test runs `bin/release` against a throwaway git repo with synthetic images (`pibox-test-alpha`, `pibox-test-beta-tools`) and ignores your global git config. Run it before every pull request.

### Integration tier (`tests/integration/`)

Runs `bin/release build` and `bin/release build --release` against the real images (this is extremely slow). It needs:

- `jq` and `curl`
- A running Docker daemon with the containerd image store
- No local tags for the publish targets. The suite refuses to start otherwise and prints the `docker image rm` command to clear them. Tagged images created by the test are removed upon completion.
- `tests/integration/build-groups.bats` is the exception: it checks how `bin/release build` reads the `base-images` and `workload-kits` groups from `docker-bake.hcl`, using the real `docker buildx bake --print` and a stub for every other Docker call.
- `tests/integration/check.bats` is another: it runs `bin/release check` against the real `docker-bake.hcl` with `docker buildx bake --print`, which needs no daemon.

*NOTE: Integration tests build from your local tree, but gitignored files are not included.* Therefore if you are using a `docker-bake.override.hcl`, the test build will differ from the actual output.

### Writing tests

- Put fast tests in `tests/release/<command>.bats` and start the file with `load ../helpers/fast`. Integration tests go in `tests/integration/` with `load ../helpers/integration`.
- Use `make_synthetic_repo` in `setup` and call the script through the `release` helper, never `$PROJECT_ROOT/bin/release` directly. That way the test can't change your real repo.
- Name tests `"<command>: <behavior>"`, e.g. `"add: accepts its arguments in any order"`.

## How to release

Every image (a top-level directory with a `VERSION` file, such as `agent-shell/` and `agent-shell-docker/`) is versioned on its own. `bin/release` writes changesets, cuts Releases from them, and builds the images. `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release.

### Adding a changeset

When a change has materially altered the images, usually by updating its `Dockerfile`, document the change with `bin/release add` and commit the resulting changeset along with the change.  Changes only to `*.md`, `scout/`, or `examples/` don't alter the image and need no changeset.

Choose what version to bump by what changes for consumers of the image:

| Size | When | Examples |
| -- | -- | -- |
| `patch` | Resulting image is largely unchanged. | Security fixes, refreshed CA bundle, minor tweaks |
| `minor` | Something is added or updated, and resulting image behavior is identical | A new tool, a new environment variable, updating a dependency |
| `major` | Features of the image are removed or behave differently | A tool removed, interface changes, entrypoint changed, a completely new Upstream image |

#### Versioning

Images in this repository depend on each other. For example `pi-sbx-docker` builds on `agent-shell-docker`, which builds on `agent-shell`. An update to `agent-shell` should also bump the matching version for all its Downstream images, ie. a `minor` update bumps the `minor` version of all the rest.

Note that in the future these images are rebuilt on a schedule. Therefore, individual packages can be updated between builds, while keeping the same version. To utilize a pinned version of an image, use the snapshot tag: `pi-sbx_0.2.3_20261130`, which is immutable.

### Workflow

1. Make the change. Run `bin/release add` with a bump-size flag and commit the changeset it writes together with the change.
   * Run from an image's directory, or name the image: `bin/release add agent-shell --patch --description "Refresh CA bundle"`
   * The bump-size is one of `--patch`, `--minor`, or `--major`. The description becomes the changelog line written to `<image>/.changeset/<slug>.<size>.md`. Without `--description`, it asks for a one-line description.
   * Changesets can also be written by hand: the body is one changelog line without a leading `-`. Indent any further lines under its bullet.
2. Run `bin/tests` (and `bin/tests --int` if the build changed).
3. Commit your changes, run `git fetch origin main`, then run `bin/release check` to confirm you've added changesets for every Material change to an image. CI runs the same check on every pull request into `main`, and a pull request cannot merge until it passes.
   * The check compares only the commits since your branch left `origin/main`; uncommitted changes, including changesets not yet committed, are not checked.
   * A Material change is a change to an image's directory, other than `*.md`, `scout/`, or `.changeset/`, or to its target in `docker-bake.hcl`.
   * Every Downstream image of a changed image needs its own changeset, at least as large as the changed image's largest.
   * `VERSION` and `CHANGELOG.md` are written only by `bin/release cut`; don't edit them in a pull request.
   * When a change looks material but isn't, such as reformatting a `Dockerfile`, a Maintainer can add the `no-changeset` label to skip the check.
4. Open a pull request into `main`. Ensure your branch is properly rebased off `main`.
   * Changes will be squashed on merge, and Releases are cut and published by Maintainers.

### Cutting a Release (Maintainers)

Releases are cut only on `main`, by a maintainer. All images with pending changesets are cut and released at once.

```sh
git checkout main
git pull
bin/release cut --dry-run   # preview the image=version pairs
bin/release cut
git push origin main
```

`bin/release cut` refuses unless it is on `main`, the working tree is clean, and `main` matches `origin/main` after fetching it. For each image with pending changesets it takes the largest bump-size, writes `VERSION`, prepends to `CHANGELOG.md`, removes the changesets and commits, e.g. `Release agent-shell 0.4.1, agent-shell-docker 0.2.1`. It does not push.

`bin/release cut --dry-run` prints the `image=version` pairs it would release and changes nothing. It runs anywhere, including off `main` or with uncommitted changes.

### Redoing a cut

Before pushing, drop the Release commit and cut again:

```sh
# brings the changesets back
git reset --hard HEAD~1
bin/release cut
```

After pushing, a Release is permanent. Never rewrite it; cut a new Release instead.

## Publishing

Maintainers publish new images manually after pushing a Release. Weekly or nightly builds are planned.

### Creating production builds
```sh
bin/release build --release
```

Like `bin/release cut`, it refuses unless on `main`, the working tree is clean, and `main` matches `origin/main` after fetching it. Also refuses if there are any changesets are pending.

This rebuilds every image from fresh upstream content (`--pull --no-cache`) for `linux/amd64` and `linux/arm64` with SBOM and provenance attestations, and loads the images into the local store. Publishing the images is done in a separate step.

| Tag | Meaning |
| -- | -- |
| `<image>` | Latest Release |
| `<image>_X.Y.Z` | That Release |
| `<image>_X.Y.Z_YYYYMMDD` | Snapshot tag: this build of that Release, dated in UTC. Tells apart rebuilds of the same version with different upstream packages |

_Release builds need Docker's containerd image store, because the classic store can't hold multi-platform images or attestations._

For a local build, `bin/release build [image…]` builds for the host platform and loads only the `<image>` tag. Naming `agent-shell-docker` builds `agent-shell` first locally and uses it directly. Naming a Workload Kit such as `pi-sbx` builds every Base image first, then builds the workload kit on the local base images. Build using `bin/release build` rather than `docker buildx bake` directly; Workload Kits need the args `bin/release` resolves.
