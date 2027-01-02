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

**harness**:
The coding agent program a Workload Kit runs, such as Pi. It is versioned independently of the kit that packages it.
_Avoid_: Agent (ambiguous with the `agent` user), workload

**Pi agent directory**:
The directory holding a user's Pi settings, skills, extensions, and context files.
_Avoid_: Agent config, agent dir

**Mixin Kit**:
A Docker Sandbox Kit that packages reusable tools and functionality for combining with Workload Kits.
_Avoid_: Add-on, extension

**Kit Set**:
A saved configuration that combines one Workload Kit with selected Mixin Kits.
_Avoid_: Bundle, profile

**Kit context**:
Prose a Docker Sandbox Kit adds to the harness's system prompt, describing the sandbox environment or tools that kit provides. Every sandbox built with that kit receives it.
_Avoid_: Kit instruction, context blurb, agent context

**User context**:
The system prompt and context files a user keeps in their Pi agent directory or project, such as `SYSTEM.md`, `APPEND_SYSTEM.md`, and `AGENTS.md`. They are the user's alone; kits never write them.
_Avoid_: User instructions, host context

**Kit context override**:
A file in the user's Pi agent directory that replaces one Kit context by name, or turns it off when empty. Part of User context.
_Avoid_: Kit context patch, disabled context

**pi-kit-context**:
Pi extension that loads sandbox-specific Kit context blocks into Pi, ahead of any User context `APPEND_SYSTEM.md` files. Kit context is overridable by the user.
_Avoid_: Kit context extension, context plugin, prompt extension

**Kit descriptor**:
The YAML file that declares a Docker Sandbox Kit's kind (workload, mixin, or set), capabilities, and requirements. It is published in the kit image's manifest, and is usually paired with a Dockerfile that builds the kit's content. Base images are not Kits; their image-named YAML file is used only to keep track of the image version.
_Avoid_: Kit spec, spec.yaml, manifest, kit config

### Running pi-box

**Host Pi agent directory**:
The Pi agent directory used by Pi running directly on the host.
_Avoid_: Host config

**pi-box agent directory**:
The Pi agent directory kept on the host and shared by default across pi-box sandboxes. It is separate from the host Pi agent directory.
_Avoid_: pi-box config, pbx configuration

**pbx config**:
The user's settings for the `pbx` CLI, separate from Pi's own settings and the pi-box agent directory.
_Avoid_: pbx agent config, pi-box config

**Credential binding**:
An approval specifying which domains may receive a service's API key or OAuth token. It is distinct from the stored secret.
_Avoid_: Credential, stored secret

**Stale volume**:
A retained volume whose sandbox the user no longer intends to recreate and whose data they no longer intend to reuse.
_Avoid_: Unmounted volume

### Images

**upstream image**:
A third-party image that a Base image builds on.
_Avoid_: Parent image

**Base image**:
An image this repo publishes for Workload Kits to build on top of. It builds on an upstream image or on another Base image.
_Avoid_: Parent image, child image, template

**downstream image**:
An image that builds on another image in this repo, directly or through other images.
_Avoid_: Descendant, child image

**kit image**:
The published image a Docker Sandbox Kit is built into, carrying the kit's descriptor; what `sbx` pulls from the registry.
_Avoid_: Kit (when meaning the built artifact)

### Publishing

**material change**:
A change that alters an image's published content or how it is built. Changes to documentation alone are not material changes.
_Avoid_: Meaningful change

**changeset**:
A pending declaration that one image changed, with the size of that image's next release. Consumed when that release is cut.
_Avoid_: Change file, release note

**release**:
A new version of one image, cut by a maintainer from the pending changesets on `main`. An image's version changes only through a release, and only when a change materially alters that image.
_Avoid_: Deploy

**maintainer**:
A GitHub user with push and merge permissions to `main`. Responsible for cutting and publishing releases.
_Avoid_: Releaser, owner, admin

**nightly rebuild**:
A scheduled rebuild of every image from the latest release, published only when its upstream content changed.
_Avoid_: Nightly release, nightly build (when meaning a publish)

**snapshot tag**:
An immutable, dated tag of a single published build, for users to pin immutable builds.
_Avoid_: Nightly tag, version tag
