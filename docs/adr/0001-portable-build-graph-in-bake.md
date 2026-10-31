# Build graph lives in docker-bake.hcl, CI only schedules and publishes

The image chain (Upstream image → Base images → Workload Kits), its build order, platforms, and tags are defined in `docker-bake.hcl` at the repo root. CI tooling is limited to triggering the build, providing secrets, and running `docker buildx bake`. We are still evaluating CI tools (Buildkite with a self-hosted agent first, others later) and the CI provider is not yet chosen, so keeping the build graph in a CI-agnostic file lets the whole pipeline run by hand on a laptop and moves between CI tools without a rewrite.

## Considered Options

- **CI-native pipeline**: build steps, ordering, and per-image matrix defined in the CI tool's own YAML. Rejected: gives richer per-image UI, but every CI tool evaluated would need its own rewrite, and the build could not be reproduced without that CI tool.

## Consequences

- CI pipeline files stay deliberately thin. Logic added there instead of in bake undermines this decision.
- Bake target names become the interface between CI and the build.
