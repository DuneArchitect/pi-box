# Releases are cut on the PR branch, and CI never writes to the repo

Image versions are set from changeset files by `bin/changeset`, and a Release is cut by the PR author, not CI.
- Before merge, PR author runs `bin/changeset release`, which raises each changed image's `VERSION`, prepends `CHANGELOG.md`, removes the consumed changesets, and commits the result onto the branch.
- A required GitHub Actions check runs `bin/changeset check` and blocks PRs into `main` that carry pending changesets or change an image without raising its `VERSION`.
- PRs merge squashed and by rebase only. Every merge to `main` therefore arrives as a finished Release and causes exactly one build which is published.
- CI has no write credential to the repo, and nothing appears on `main` that a human didn't merge.
- Batching changes can be done on a feature / rc branch that is released as a whole when it merges to `main`. In this case the final PR does not need to be squashed, so long as contributions to the feature branch are squashed appropriately.

## Considered Options

- **CI cuts the Release on `main`**: CI ran the release step and pushed the release commit and tags with a deploy key that could bypass branch protection. Rejected: it needs a repo write credential in CI, puts commits on `main` that nobody merged, and splits each Release into two builds.
- **Commit or push hooks that cut the Release**: hooks run on every iteration, not when a PR is ready, so a second changeset added after the first push would release the same image twice inside one PR. GitHub's merge button runs no local hooks. There are no local hooks.
- **CI pushes tags only**: still a write credential in CI, and nothing reads the tags.
- **Release PRs** (changesets/action, release-please style): changesets pile up on `main` and are released later. Rejected: Nightly rebuilds assume `main` HEAD is always the latest Release.

## Consequences

- There are no git tags. GitHub's rebase and squash merges create new SHAs, so a tag made on a branch would point to a commit that never reaches `main`. `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release.
- `bin/changeset` needs only POSIX `sh`, `awk`, and `git`, so contributors install nothing extra to cut a Release.
- Branches must be up to date before merging. Otherwise two PRs that cut the same version could both merge, because identical `VERSION` edits apply without conflict. This is also why the check only compares `VERSION` against the PR base: the base is `main`.
- PRs into feature / rc branches are not checked. A batched PR that forgets its changeset loses only its changelog line; the image still can't reach `main` without a Release.
- The publish set is the images whose `VERSION` changed in the pushed range, plus every image built on them. "Material change" is used only by the guards.
