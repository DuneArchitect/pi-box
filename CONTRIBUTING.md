# Contributing

Every change that reaches `main` arrives as a finished Release. You cut it yourself on your PR branch before merging, with `bin/changeset`. CI never cuts a Release and never writes to the repo. See `docs/adr/0002-releases-cut-on-pr-branches.md` for why.

## Prerequisites

To cut a Release you need only POSIX `sh`, `awk`, and `git`. `shellcheck` is optional locally: CI runs `bin/lint` on your PR, and you can run it yourself.

## Add a changeset

An image is any top-level directory with a `VERSION` file, such as `agent-shell/` or `agent-shell-docker/`. If your change materially alters an image, add a changeset for it:

```sh
mkdir -p agent-shell/.changeset
printf 'Add ripgrep.\n' > agent-shell/.changeset/add-ripgrep.minor.md
git add agent-shell/.changeset/add-ripgrep.minor.md
git commit -m 'Add changeset for ripgrep'
```

- The path is `<image>/.changeset/<slug>.<major|minor|patch>.md`. One changeset covers one image. If your change touches two images, add one in each.
- The body is one changelog line, without a leading `-`. Any further lines are indented under its bullet for you.
- Changes only to `*.md` files, `scout/`, or `examples/` are not material and need no changeset.

Choose the Release size by what changes for someone using the image:

- `patch`: a fix or package refresh that users won't notice.
- `minor`: something new, such as an added tool, that keeps everything else working.
- `major`: something users depend on is removed or changed, such as a removed tool or a different user or entrypoint.

If an image has several pending changesets, the largest size wins. Versions follow plain semver, so a `major` on `0.x` goes to `1.0.0`.

## Cut the Release

Cut the Release as the last commit on a PR into `main`. Commit all your work first, then run:

```sh
bin/changeset release
```

For each image with pending changesets, this raises `<image>/VERSION`, prepends a section to `<image>/CHANGELOG.md`, removes the consumed changesets, and makes one commit, such as `Release agent-shell 0.2.0`. It doesn't push. With nothing pending, it prints `nothing to release`.

It refuses with one of these messages, and changes nothing:

- `changeset: refusing to release on main; cut the Release on the PR branch`
- `changeset: working tree is dirty; commit or remove changes first` (untracked files count)
- `changeset: <file>: unknown Release size; name it <slug>.<major|minor|patch>.md`
- `changeset: <file>: empty body`

To batch several PRs into one Release, merge them into a feature or rc branch with their changesets still pending. PRs into feature or rc branches are not checked. Cut the Release on that branch when it merges to `main`.

To change the branch after cutting the Release, first drop the Release commit with `git reset --hard HEAD~1`, which brings your changesets back. Then commit your changes and cut the Release again, so the PR makes one Release per image.

## Check before pushing

Update your local `main` and run the same check CI runs on PRs into `main`:

```sh
git fetch origin main:main
bin/changeset check main
```

It prints nothing and exits 0 when it passes. Otherwise it prints one line per failing image:

- `changeset: <image> has pending changesets; run bin/changeset release before merging`: cut the Release.
- `changeset: <image> changed since main but its VERSION <version> is not above the base's <version>; if its Release is not cut yet, add a changeset in <image>/.changeset/ and run bin/changeset release; if it is, drop the release commit, rebase onto main, and re-run bin/changeset release`: if you haven't cut the Release yet, add the missing changeset, commit it, and cut the Release. If you have, see below.

### Recover when `main` already has your version

Another PR released the same image first, so your Release commit is stale. With the Release commit as the last commit on your branch:

```sh
git fetch origin main:main
git reset --hard HEAD~1
git rebase main
bin/changeset release
bin/changeset check main
git push --force-with-lease origin HEAD
```

If the rebase stops on a conflict, resolve it as usual and run `git rebase --continue` before cutting the Release.

## Merge

PRs into `main` merge by rebase or squash only, and your branch must be up to date with `main` before merging. If `main` moved, update your branch with the recovery steps above. They work whether or not another PR released the same image.
