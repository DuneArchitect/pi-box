# Changesets drive release commits that CI pushes to main

Image versions are bumped by knope from changeset files. A push to `main` with pending changesets runs only a release job: CI runs `knope release`, then pushes the resulting commit and per-image tags (`<image>/vX.Y.Z`) back to `main` using a write deploy key. The release commit's own build has no pending changesets, so it is the one that builds and publishes images. A push that changes an image without a changeset fails. We wanted automated bumps while keeping a per-image, human-declared bump size, and splitting release and publish into separate builds avoids a CI loop without `[skip ci]` conventions.

## Considered Options

- **Conventional commits with tag-only releases**: CI would only push tags, never commits, which is a smaller write permission. Rejected: a single commit can't reliably declare different bump sizes for different images in this monorepo.
- **Local `knope release` before merging**: no CI write credential. Rejected: bumping should be automated.

## Consequences

- A deploy key with write access to this repo lives in Buildkite Secrets, and once `main` is protected it is the identity allowed to bypass protection.
- Every published version tag corresponds to a tagged release commit, so unreleased work on `main` is never published.
