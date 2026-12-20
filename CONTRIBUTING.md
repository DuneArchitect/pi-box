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

Covers `add`, `cut`, `check`, `build` argument checks, and the command dispatcher. It needs `jq` and `mikefarah/yq`, but no Docker daemon: the helpers point `DOCKER_HOST` at a socket that doesn't exist, so any Docker call fails. Each test runs `bin/release` against a throwaway git repo with synthetic images (`pibox-test-alpha`, `pibox-test-beta-tools`) and ignores your global git config. Run it before every pull request.

The fast tier also runs the pi-kit-context unit tests in `tests/pi-kit-context/`, on Node's built-in test runner. Node.js 22.18 or later is required.

### Integration tier (`tests/integration/`)

Runs `bin/release build` and `bin/release build --release` against the real images (this is extremely slow). It needs:

- `jq`, `mikefarah/yq`, and `curl`
- A running Docker daemon with the containerd image store
- No local tags for the publish targets. The suite refuses to start otherwise and prints the `docker image rm` command to clear them. Tagged images created by the test are removed upon completion.
- `tests/integration/build-groups.bats` is the exception: it checks how `bin/release build` reads the `base-images` and `workload-kits` groups from `docker-bake.hcl`, using the real `docker buildx bake --print` and a stub for every other Docker call.

*NOTE: Integration tests build from your local tree, but gitignored files are not included.* Therefore if you are using a `docker-bake.override.hcl`, the test build will differ from the actual output.

### Writing tests

- Put fast tests in `tests/release/<command>.bats` and start the file with `load ../helpers/fast`. Integration tests go in `tests/integration/` with `load ../helpers/integration`.
- Use `make_synthetic_repo` in `setup` and call the script through the `release` helper, never `$PROJECT_ROOT/bin/release` directly. That way the test can't change your real repo.
- Name tests `"<command>: <behavior>"`, e.g. `"add: accepts its arguments in any order"`.

## How to release

Every image is defined by a directory under `images/`, `extensions/`, or `mixins/`. For Workload Kits, the directory name is used for its Dockerfile and Kit descriptor– ex. `images/pi-docker/pi-docker.dockerfile` and `images/pi-docker/pi-docker.yaml`.  Top-level Mixin Kits use `<directory>-mixin` for both files (ex. `mixins/github/github-mixin.yaml` and `mixins/github/github-mixin.dockerfile`). Credential Mixin Kits use `creds-<directory>` (ex. `mixins/credentials/opencode/creds-opencode.yaml`).

Release tooling pulls the version from the top-level `version` in a Kit descriptor. Base images are not Kits, so their image-named YAML file is used only to keep track of the version, and they have a standard `Dockerfile`. pi-box specific extension images live in `extensions/`, and follow the same pattern as Base images. They are built in the same first pass so Workload Kits can pin to them.

`bin/release` writes changesets, cuts releases from them, and builds the images.

### Adding a changeset

When a change has materially altered the images, _(usually by updating its Dockerfile or Kit descriptor)_, document the change with `bin/release add` and commit the resulting changeset along with the change.  Changes that don't alter the image and need no changeset.

Choose what version to bump by what changes for consumers of the image:

| Size | When | Examples |
| -- | -- | -- |
| `patch` | Resulting image is largely unchanged. | Security fixes, refreshed CA bundle, minor tweaks |
| `minor` | Something is added or updated, and resulting image behavior is identical | A new tool, a new environment variable, updating a dependency |
| `major` | Features of the image are removed or behave differently | A tool removed, interface changes, entrypoint changed, a completely new upstream image |

#### Versioning

Images in this repository depend on each other. For example `pi-docker` builds on `agent-shell-docker`, which builds on `agent-shell`. An update to `agent-shell` should also bump the matching version for all its downstream images, ie. a `minor` update bumps the `minor` version of all the rest.

Note that in the future these images are rebuilt on a schedule. Therefore, individual packages can be updated between builds, while keeping the same version. To utilize a pinned version of an image, use the snapshot tag: `pi_0.2.3_20261130`, which is immutable.

### Workflow

1. Make the change. Run `bin/release add` with a bump-size flag and commit the changeset it writes together with the change.
   * Run from an image's directory (`images/<image>/`), or name the image: `bin/release add agent-shell --patch --description "Refresh CA bundle"`
   * The bump-size is one of `--patch`, `--minor`, or `--major`. The description becomes the changelog line written to `images/<image>/.changeset/<slug>.<size>.md`. Without `--description`, it asks for a one-line description.
   * Changesets can also be written by hand: the body is one changelog line without a leading `-`. Indent any further lines under its bullet.
2. Run `bin/tests` (and `bin/tests --int` if the build changed).
3. Open a pull request into `main`. Ensure your branch is properly rebased off `main`, and you've added changesets for every material change to an image.
   * Only `bin/release cut` may update an image's version or `CHANGELOG.md`; don't edit those directly in a pull request.
   * A material change is any change that alters the final baked image.
   * Every downstream image of a change needs its own changeset, at least as large as the changed image's largest.
4. Changes will be squashed on merge, and releases are cut on a `release/*` branch and published by maintainers.

### Cutting a release

Releases are cut by maintainers on a `release/*` branch forked from `origin/main`. All images with pending changesets are cut and released at once.

```sh
git fetch origin main
git switch -c release/<date> origin/main
bin/release cut --dry-run   # preview the image=version pairs
bin/release cut
git push -u origin release/<date>
```

`bin/release cut` refuses unless it is on a `release/*` branch, the working tree is clean, and the branch matches `origin/main` after fetching it, so the release commit is the only commit in the pull request. For each image with pending changesets it takes the largest bump-size, writes the new version, prepends to `CHANGELOG.md`, removes the changesets and then commits: `Release agent-shell 0.4.1, agent-shell-docker 0.2.1`.

`bin/release cut --dry-run` prints the `image=version` pairs it would release and changes nothing.

Changesets merged into `main` while the release pull request is open are not part of the cut. They stay pending for the next release, and `bin/release build --release` refuses until they are released.

### Redoing a cut

Until the release pull request is merged, start the branch over from `origin/main` and cut again:

```sh
git fetch origin main
git reset --hard origin/main   # drops the release commit, bringing the changesets back
bin/release cut
git push --force-with-lease
```

Once merged into `main`, a release is permanent and never rewritten. Cut a new release instead.

## Publishing

Maintainers publish new images manually after the release pull request is merged. Weekly or nightly builds are planned.

### Creating production builds
```sh
bin/release build --release
```

Refuses under any of the following conditions:
- Not on branch `main`
- Working tree has pending changes
- `main` does not match `origin/main`
- There are pending changesets

This rebuilds every image from fresh upstream content (`--pull --no-cache`) for `linux/amd64` and `linux/arm64` with SBOM and provenance attestations, and loads the images into the local store. Publishing the images is done in a separate step.

| Tag | Meaning |
| -- | -- |
| `<image>` | Latest release |
| `<image>_X.Y.Z` | That release |
| `<image>_X.Y.Z_YYYYMMDD` | Snapshot tag: this build of that release, dated in UTC. Tells apart rebuilds of the same version with different upstream packages |

_Release builds need Docker's containerd image store, because the classic store can't hold multi-platform images or attestations._

For a local build, `bin/release build [image…]` builds for the host platform and loads only the `<image>` tag. Naming `agent-shell-docker` builds `agent-shell` first locally and uses it directly. Naming a Workload Kit such as `pi` builds every Base image first, then builds the Workload Kit on the local Base images. Build using `bin/release build` rather than `docker buildx bake` directly; Workload Kits need the args `bin/release` resolves.
