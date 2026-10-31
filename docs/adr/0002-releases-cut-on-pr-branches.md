# Releases are cut on the PR branch, and CI never writes to the repo

Image versions are set by knope from changeset files, but a Release is cut by the PR author, not by CI. Before merge, the author runs `knope release`, a custom workflow that runs `PrepareRelease` and commits the `VERSION`, `CHANGELOG.md`, and consumed-changeset changes onto the branch. A required GitHub Actions check (read-only, no secrets) blocks PRs into `main` that still carry pending changesets, change an image without raising its `VERSION`, or reuse a version already on `main`. PRs merge by rebase or squash only. Every merge to `main` therefore arrives as a finished Release and causes exactly one build, which publishes. CI has no write credential to the repo, and nothing appears on `main` that a person didn't merge. Batching is done on a feature or rc branch that is released as a whole when it merges to `main`.

## Considered Options

- **CI cuts the Release on `main`** (the previous ADR-0002): CI ran `knope release` and pushed the release commit and tags with a deploy key that could bypass branch protection. Rejected: it needs a repo write credential in CI, puts commits on `main` that nobody merged, and splits each Release into two builds.
- **Commit or push hooks that cut the Release**: hooks run on every iteration, not when a PR is ready, so a second changeset added after the first push would release the same image twice inside one PR. GitHub's merge button runs no local hooks. Hooks stay warn-only.
- **CI pushes tags only**: still a write credential in CI, and nothing reads the tags.
- **Release PRs** (changesets/action, release-please style): changesets pile up on `main` and are released later. Rejected: Nightly rebuilds assume `main` HEAD is always the latest Release.

## Consequences

- There are no git tags. knope's `Release` step always tags `HEAD`, and GitHub's rebase and squash merges create new SHAs, so a tag made on a branch would point to a commit that never reaches `main`. The workflow uses `PrepareRelease` only, with `ignore_conventional_commits = true`. `VERSION`, `CHANGELOG.md`, and the Docker version tags are the record of a Release.
- Contributors need knope installed to cut a Release on their own PRs.
- Branches must be up to date before merging. Otherwise two PRs that cut the same version could both merge, because identical `VERSION` edits apply without conflict.
- The publish set is the images whose `VERSION` changed in the pushed range, plus every image built on them. "Material change" is used only by the guards.
