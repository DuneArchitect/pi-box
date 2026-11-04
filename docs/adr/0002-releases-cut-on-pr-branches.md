# Releases are cut on the PR branch, and published by hand

Image versions are set from changeset files by `bin/release`, and a Release is cut by the PR author, not CI.
- While working, the PR author records each change that materially alters an image with `bin/release add`, which writes a changeset into that image's `.changeset/`.
- PR authors run `bin/release cut` before opening their PR, which raises each changed image's `VERSION`, prepends `CHANGELOG.md`, removes the consumed changesets, and commits the result onto the branch. It refuses to run on `main`.
- PRs merge squashed and by rebase only. Every merge to `main` therefore arrives as a finished Release.
- A maintainer publishes by running `bin/release build --release`, which rebuilds every image from fresh upstream content for both platforms, then pushing the built tags by hand.
- Nothing appears on `main` that a human didn't merge. Any future CI gets no write credential to the repo.
- Batching changes can be done on a feature / rc branch that is released as a whole when it merges to `main`. In this case the final PR does not need to be squashed, so long as contributions to the feature branch are squashed appropriately.

## Considered Options

- **Commit or push hooks that cut the Release**: hooks run on every iteration, not when a PR is ready, so a second changeset added after the first push would release the same image twice inside one PR. GitHub's merge button runs no local hooks. There are no local hooks.
- **Release PRs** (changesets/action, release-please style): changesets pile up on `main` and are released later. Rejected: `main` HEAD would no longer be the latest Release, so a release build from `main` could publish unreleased changes.

## Consequences

- There are no git tags. GitHub's rebase and squash merges create new SHAs, so a tag made on a branch would point to a commit that never reaches `main`. `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release.
- `bin/release add` and `bin/release cut` need only POSIX `sh`, `awk`, and `git`, so contributors install nothing extra to cut a Release. Only `bin/release build` needs Docker.
- Branches must be up to date before merging. Otherwise two PRs that cut the same version could both merge, because identical `VERSION` edits apply without conflict.
- Nothing automated blocks a PR into `main` that forgot its changeset or its Release. Review is the only guard.
- A release build pulls and rebuilds from scratch, so the same `X.Y.Z` can be published more than once with different upstream packages. The dated Snapshot tag tells those builds apart.
