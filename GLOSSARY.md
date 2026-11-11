# pi-box

Hardened images and Docker Sandbox Kits for running coding agents under `sbx`, built and published to Docker Hub as `dunearchitect/pi-box`.

## Language

### Kits

**Docker Sandbox Kit**:
A package of software and configuration that `sbx` uses to set up a docker sandbox.
_Avoid_: Sandbox template, plugin

**Workload Kit**:
A Docker Sandbox Kit that provides the agent harness, environment, and launch command `sbx` uses to start a sandbox.
_Avoid_: Agent image, sandbox image

**Harness**:
The coding agent program a Workload Kit runs, such as Pi. It is versioned independently of the kit that packages it.
_Avoid_: Agent (ambiguous with the `agent` user), workload

**Mixin Kit**:
A Docker Sandbox Kit that packages reusable tools and functionality for combining with Workload Kits.
_Avoid_: Add-on, extension

**Kit Set**:
A saved configuration that combines one Workload Kit with selected Mixin Kits.
_Avoid_: Bundle, profile

### Images

**Upstream image**:
A third-party image that a Base image builds on.
_Avoid_: Parent image

**Base image**:
An image this repo publishes for Workload Kits to build on top of. It builds on an Upstream image or on another Base image.
_Avoid_: Parent image, child image, template

**Downstream image**:
An image that builds on another image in this repo, directly or through other images.
_Avoid_: Descendant, child image

**Kit image**:
The published image a Docker Sandbox Kit is built into, carrying the kit's descriptor; what `sbx` pulls from the registry.
_Avoid_: Kit (when meaning the built artifact)

### Publishing

**Material change**:
A change that alters an image's published content or how it is built. Changes to documentation alone are not Material changes.
_Avoid_: Meaningful change

**Changeset**:
A pending declaration that one image changed, with the size of that image's next Release. Consumed when that Release is cut.
_Avoid_: Change file, release note

**Release**:
A new version of one image, cut by a Maintainer from the pending Changesets on `main`. An image's version changes only through a Release, and only when a change materially alters that image.
_Avoid_: Deploy

**Maintainer**:
A GitHub user with push and merge permissions to `main`. Responsible for cutting and publishing Releases.
_Avoid_: Releaser, owner, admin

**Nightly rebuild**:
A scheduled rebuild of every image from the latest Release, published only when its upstream content changed.
_Avoid_: Nightly release, nightly build (when meaning a publish)

**Snapshot tag**:
An immutable, dated tag of a single published build, for users to pin immutable builds.
_Avoid_: Nightly tag, version tag
