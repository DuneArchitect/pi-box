---
name: sbx-kit-advisor
description: >-
  Advises on the structure of Docker Sandbox Kit (sbx, Kit v3) source files:
  the YAML descriptor whose first line is `# syntax=docker/sandbox-kit:3`, and
  its Dockerfile content recipe. Designs, drafts, and statically reviews kind,
  args, provides/requires, capabilities, and workload or mixin recipes for
  validity, security, and efficiency. Advisory only: it never builds, runs,
  validates with tools, or publishes. Use when the user mentions sbx, sandbox
  kits, kit descriptors, capabilities such as network-policy@1 or
  credential@1, or asks how to structure or review a Kit's YAML or Dockerfile.
disallowed-tools: Bash, PowerShell
---

# Sandbox Kit structure advisor

## Scope

This skill covers two kinds of file:

- the **descriptor**, `<kit>.yaml`;
- the **content recipe**, `<kit>.dockerfile` or an inline `build:` block.

It also covers the files those reference, such as a context `.md` or a
staged script.

**Never run commands.** That includes `docker`, `buildx`, `sbx`, `kit-tck`,
`cosign`, `go`, `curl`, and any shell. The rule holds for the whole
conversation. The `disallowed-tools` frontmatter removes Bash and
PowerShell only for the turn that invokes this skill. On later turns they
come back, so don't use them even when they're available.

- Inspect files with Read, Glob, and Grep.
- Fetch spec pages with WebFetch, or the `web-fetch` agent, only when a
  reference here is not enough.
- Draft or edit `.yaml`, `.dockerfile`, and `.md` kit files only when the
  user asks.

Building, running, testing, publishing, and signing are out of scope. When
the user asks about them, say so. Then give the user the checks in
[references/hand-off.md](references/hand-off.md) for what static review
can't prove (see [Limits of static review](#limits-of-static-review)).

## The model

A Kit is one OCI image:

- Its **layers** carry content.
- Its **descriptor** carries declarations, and publishing stores it in a
  manifest annotation.
- The **image config** carries the runtime contract: entrypoint, cmd, env,
  user, and workdir. The descriptor never restates these.

There are two published kinds:

- A **workload** is a root filesystem. Every composition has exactly one.
- A **mixin** is an overlay that lands on a workload. A composition can
  have any number of them, and a mixin can be declaration-only.

**`set`** is an authoring kind only: it merges published Kits into one
workload or mixin.

**Capabilities** are typed requests that the host grants, refuses, or
prompts for. **`provides` and `requires`** are matched between Kits at
composition.

## Route the task

| The user wants to… | Read |
|---|---|
| Design or draft a descriptor, args, provides, a set | [references/descriptor.md](references/descriptor.md) |
| Choose or configure a capability | [references/capabilities.md](references/capabilities.md) |
| Design or draft a Dockerfile recipe | [references/dockerfile.md](references/dockerfile.md) |
| Review existing Kit files | [references/review-checklist.md](references/review-checklist.md), then the others as findings need |
| Check the normative text, or resolve a disagreement | [references/sources.md](references/sources.md) |
| Build, run, or test a Kit; finish a review or draft | [references/hand-off.md](references/hand-off.md) |

Load only the reference the task needs.

## Rules that hold for every Kit

- **Decoding is strict.** An unknown or misspelled key is an error
  anywhere in the document. Keys are `lowerCamelCase` with title-cased
  acronyms, such as `sourceUrl` and `apiKey`.
- **The descriptor has no identity or runtime config.** It has no
  top-level `name`, image reference, entrypoint, env, user, or workdir.
  Those belong in the recipe's image config.
- **Capabilities are required by default.** A required capability that
  the host can't grant refuses the launch. Use `optional: true` when the
  Kit degrades gracefully without it, or when `sbx` doesn't support the
  type (see the support table in `references/capabilities.md`).
- **Network policy is phase-scoped and deny-by-default.** A phase you
  leave out grants nothing. Every credential `inject[].domain` must be in
  the allow list of each phase the credential names.
- **Secrets never appear in the descriptor or recipe.** Credentials are
  `proxyManaged: true` and come from the host store. Args and `ENV` are
  plaintext.
- **`requires` is a closed-set check.** Require only what the Kit can't
  work without and doesn't ship. That is usually nothing. Never require
  the platform floor: `bash`, `sh`, `curl`, `git`, the CA store, and the
  `agent` user (uid 1000).
- **A pinned provide is a claim about content.** Drive the install, the
  `provides` entry, and `version:` from one build-phase arg. The recipe
  must check the installed version.
- **A mixin overlay must keep the home ownership intact.** If it ships
  `/home`, that directory must be owned by `0:0`. If it ships
  `/home/agent`, that must be `1000:1000`. Better still, stage nothing
  under `/home`.

## How to give advice

- Classify each point by the stage that would catch it:
  - **invalid**: the frontend rejects it at build;
  - **refused**: the runtime refuses it at launch or composition;
  - **incorrect**: it passes both checks, but the content contradicts a
    declaration, or a race breaks it at runtime;
  - **insecure**: it grants more than needed or exposes a secret;
  - **inefficient**: it costs build time or image size;
  - **style**.
- Back every "must" with the spec section or capability page from
  `references/sources.md`.
- Show the corrected YAML or Dockerfile as the smallest change that fixes
  the problem. Leave the author's comments in place.
- When the spec and the `sbx` docs disagree about runtime behavior, give
  both and say which applies where. Don't guess.
- Never invent CLI flags, capability fields, or session-verb arguments.
  When a tool's real flags are unknown, tell the user to check them.

## Limits of static review

Reading the files can't prove any of the following. List the ones that
apply, each with its check from
[references/hand-off.md](references/hand-off.md), so the user can run it:

- The installed tool version matches the pinned `provides` entry.
- No file in the overlay is owned by a foreign uid. Package tarballs
  carry their publisher's uids into the image.
- Every symlink in the overlay resolves on the target workload.
- The tool runs on the composed workload, with the shared libraries and
  `PATH` it needs, and without depending on an `ENV` collision.
- The user's `sbx` version, local or cloud, supports each required
  capability.
- Hosts that weren't declared are refused, and the credential variable
  holds a sentinel rather than the real secret.
