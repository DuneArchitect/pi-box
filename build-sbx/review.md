# Review: `build-sbx` skill

Reviewed: `SKILL.md`, `references/*.md` (commit `3e281c3`).

## Method

Every factual claim was checked against these sources:

- Docker docs: `author/`, `build-an-agent/`, `patterns/`, `capabilities/`,
  `distribute/`, `tool-mixins/`, `base-images/`, `kit-sets/`, `use-kits/`.
- `docker/sandbox-kit-spec@main`: SPEC-v3, every capability page, the
  `create-kit-v3` and `migrate-kit-to-v3` skills, all 34 examples,
  `go.mod`, `spec/validate.go`, and `cmd/kit-tck/*.go`.
- The installed CLI, `sbx v0.50.0`: `run`, `create`, `exec`, `kit`,
  `kit inspect`, and `kit sign` help output, plus one probe run.

Verdict labels:

- **CONFIRMED**: reproduced against code, CLI output, or normative text.
- **PLAUSIBLE**: supported by the docs, but I could not run it end to end.
  The sandbox blocked `sbx login` and the sandboxd state directory.

## Verdict

The skill is a well-structured router. The "Rules that hold for every Kit"
are accurate, and most reference tables are faithful to upstream. Its
weaknesses fall into three groups:

1. **Two command mistakes break the main verification loop.** One is an
   invalid flag. The other is stale-sandbox reuse, which silently tests
   old kit content.
2. **It treats the spec repo as the only source of truth.** It ignores the
   docs.docker.com runtime matrix, so it doesn't say which capabilities
   `sbx` supports, ignores, or handles differently in cloud. Authors
   following it can ship kits that are refused, or that are less
   restricted at runtime than they believe.
3. **Security guidance is scattered and incomplete.** There is no
   security checklist. Secret handling, egress tightening, hook privilege,
   arg injection, supply-chain integrity, and negative testing are missing
   or only implied.

---

## Findings (most severe first)

| # | Sev | Verdict | Location | Summary |
|---|---|---|---|---|
| 1 | High | CONFIRMED | `references/build-verify.md:48` | `--detached` is not an `sbx run` flag |
| 2 | High | CONFIRMED | `references/editing.md:40-41`, `references/build-verify.md:47-49`, `SKILL.md:88-89` | The iteration loop re-attaches to an existing sandbox and tests stale kits |
| 3 | High | CONFIRMED | `SKILL.md:39-41` | The authority ranking leaves out the runtime docs and the `sbx` CLI |
| 4 | High | CONFIRMED | `SKILL.md:95-99` | No security pass in "Before you finish" |
| 5 | Med | PLAUSIBLE | `references/capabilities.md:29-30,34-36` | Doesn't say which types `sbx` ignores or lacks, or that they should be optional |
| 6 | Med | CONFIRMED | `references/capabilities.md:17` | `proxyManaged: true` is never stated as the rule |
| 7 | Med | CONFIRMED | `references/capabilities.md:15-16` | Doesn't say how to tighten egress: ports, wildcards, `*`, install phase |
| 8 | Med | CONFIRMED | `references/capabilities.md:19` | Lifecycle gaps: startup runs alongside the agent, hooks run as root, args are spliced into `sh -c` |
| 9 | Med | CONFIRMED | (absent) | Cloud keeps install-phase network and credentials after setup |
| 10 | Med | CONFIRMED | `references/authoring.md:58-59` | `requires` guidance contradicts `SKILL.md:73` |
| 11 | Med | PLAUSIBLE | `references/editing.md:25` | Volume-change advice is unsafe or wrong under `sbx` |
| 12 | Med | CONFIRMED | `references/build-verify.md:85-86` | Leaves out Git sources and the `kit.allowedSources` default |
| 13 | Med | CONFIRMED | `references/authoring.md:71-83` | No guidance on supply-chain integrity: checksums, base digests |
| 14 | Med | CONFIRMED | (absent) | Kit args are plaintext; the skill doesn't warn against putting secrets in args |
| 15 | Low | CONFIRMED | `references/authoring.md:45-46` | "Nothing fails without them" is false for unversioned provides |
| 16 | Low | PLAUSIBLE | `references/build-verify.md:42-44` | Ownership audit is stated as universal but only holds for overlays |
| 17 | Low | CONFIRMED | `references/authoring.md:73-75` | Base-image guidance doesn't cover the documented own-base path |
| 18 | Low | CONFIRMED | `references/build-verify.md:83-84` | Signing skips `sbx kit sign` and consumer enforcement |
| 19 | Low | CONFIRMED | `SKILL.md:87-89` | The default loop `cd`s, then uses a parent-relative path |
| 20 | Low | CONFIRMED | `SKILL.md:71-72`, `references/editing.md:22` | "Literally" and "wildcard doesn't count" ignore the bare `*`/`**` exception |
| 21 | Low | CONFIRMED | `references/build-verify.md:47-48` | Local test runs bind-mount the real workspace |
| 22 | Low | CONFIRMED | `references/capabilities.md:21,23,27` | Missing runtime notes for host-mount, resources, kit-registry |
| 23 | Low | CONFIRMED | `references/authoring.md:71-81` | Efficiency: no `$BUILDPLATFORM`/`TARGETARCH`, static builds |
| 24 | Low | CONFIRMED | `references/examples.md:20,40` | `tool` is a poor "start here" example; the non-DHI list is incomplete |
| 25 | Low | CONFIRMED | `references/editing.md:30` | Mixin-variant row omits dropping `ENTRYPOINT` |
| 26 | Info | CONFIRMED | `SKILL.md:35-37`, all refs | Every link points at unpinned `main`, so the skill drifts and doesn't work offline |

---

## 1. Correctness mistakes

### F1: `--detached` is not a flag (High, CONFIRMED)

`references/build-verify.md:48`:
`sbx run ./<workload> --kit ./<kit-name> --detached --name t .`

`sbx v0.50.0 run --help` lists `-d, --detach`. There is no
`--detached`, so this fails with an unknown-flag error at the step the
skill calls "the check that counts". The upstream `RECIPES.md` and
`migrate-kit-to-v3` have the same typo, so it was copied faithfully.

**Fix:** use `--detach`, or better, `sbx create` (see F2).

### F2: The iteration loop tests stale kits (High, CONFIRMED)

- `references/editing.md:40-41` says to re-run `sbx run ./<kit-name> .`
  and that "it rebuilds only Kits whose source hash changed".
- `references/build-verify.md:48` reuses the fixed name `t`.

In `sbx v0.50.0`, `sbx run` creates a sandbox only "if it does not
already exist". Without `--name`, the name defaults to `<agent>-<workdir>`,
and `--name` "reuses and restarts the sandbox of that name". The docs say
it outright:

- build-an-agent: "Restarting an existing sandbox does not pick up edits.
  Create a new sandbox with a new name."
- tool-mixins: "Reopening an existing sandbox reuses its original kits."

On the second iteration, `--name t` re-attaches to the first build. The
edit loop then passes or fails on old content, which is the worst failure
mode for a verification step.

**Fix:** use a fresh name for each iteration, such as
`--name t-$(date +%s)`, or run `sbx rm t` first. Use `sbx run --rm` for
throwaway runs. Prefer `sbx create --name … ./<workload> --kit ./<kit>`
for non-interactive checks, followed by `sbx exec`.

### F10: `requires` guidance contradicts itself (Med, CONFIRMED)

`references/authoring.md:58-59` says to "name only what every base must
already have". Read literally, that means requiring the platform floor,
which `SKILL.md:73` and upstream both forbid. Upstream's test is
different: "what must already be present, on every base, for this kit to
work at all".

The skill also leaves out the upstream point that, where a requirement is
real, a `deb/<pkg>` require is the correct vocabulary. Instead it says to
avoid `deb/` requires altogether.

**Fix:** reword it to say: "Require only what your Kit cannot work
without and does not ship. That is usually nothing, never the platform
floor, and a `deb/` name when it is real."

### F15: "Nothing fails without them" (Low, CONFIRMED)

`references/authoring.md:45-46` says that omitting `version:` fails
nothing. SPEC-v3 §9.2 makes a versioned provide a MUST at publish.
Upstream: "With no `version:` at all it does not publish:
`RequireVersionedProvides` fails the build". That build fails whenever a
`provides` entry has no `@version`.

### F16: The ownership audit is overlay-only (Low, PLAUSIBLE)

`references/build-verify.md:42-44` puts the `tar | awk` audit in the
general ladder: "every count must be 0/0 or 1000/1000".

Upstream scopes it to "Verifying an overlay". A workload's layout contains
its whole base rootfs. The `wordpress` example builds on
`wordpress:*-apache`, whose `www-data`-owned tree will fail this check
even though it is correct.

**Fix:** label step 4 as mixins only.

### F19: Default loop path mismatch (Low, CONFIRMED)

`SKILL.md:87` runs `cd <kit-name> && …`, then lines 88-89 use
`./<kit-name>`. That path only resolves from the parent directory, and
the `.` workspace becomes the kit source directory.
`references/build-verify.md` notes the parent directory, but `SKILL.md`
does not.

### F20: Exact-match nuance (Low, CONFIRMED)

`spec/validate.go:1678-1683` accepts any inject domain when the phase
allows bare `*` or `**`, and strips the port before matching. The skill's
"literally" (`SKILL.md:71`) and "a wildcard doesn't count"
(`references/editing.md:22`) are right for `*.example.com`, but they are
wrong as general statements.

### F25: Incomplete mixin-variant row (Low, CONFIRMED)

`references/editing.md:30` leaves out two points from FIELD-MAPPING's
"Mixin variants" list:

- Drop `ENTRYPOINT` and say so in the header comment.
- An agent mixin keeps an explicit `directory` with `filename`.
  `spec/validate.go:1269` rejects a mixin `filename` without a
  `directory`.

---

## 2. Runtime fidelity (`sbx`)

### F3: The authority ranking leaves out the runtime (High, CONFIRMED)

`SKILL.md:39-41` ranks the Go validator, SPEC, capability pages,
examples, then guides.

That order is right for **descriptor validity**, but the validator says
nothing about **what `sbx` actually does**. The skill never sends the
agent to the docs.docker.com pages, apart from the install link. Those
pages are the only source for:

- the per-capability local and cloud support matrix, with minimum `sbx`
  versions;
- what `sbx kit add` refuses (credentials, ports, resources, volumes,
  lifecycle `files`, deny rules), and that v3 mixins must be chosen at
  creation;
- Git kit sources (`git+https://…#ref=<commit>&dir=<kit>`) and ZIP
  sources;
- `kit.allowedSources`, `kit.allowLocalKits`, `kit.requireSignature`, and
  `kit.trustedSigners`;
- the own-base workload recipe (see F17);
- `SBX_AGENT` naming, and that a workload's repository name must not
  collide with a built-in agent;
- `sbx policy log` for debugging egress.

**Fix:** add a `references/runtime-sbx.md`, or a source-map section, with
these URLs. Add a rule along these lines: "For descriptor validity, code
wins. For runtime behavior under `sbx`, the docs.docker.com capability
matrix and `sbx <cmd> --help` win."

### F5: Unsupported or ignored types aren't flagged (Med, PLAUSIBLE)

The docs' capabilities matrix lists:

- `agent-interactive-sessions@1` and `usb-device@1` as **Unsupported**;
- `agent-sessions@1` as "Declaration only";
- only `agent-context@1`, with no `@2` row.

The upstream examples mark `agent-context@2` and
`agent-interactive-sessions@1` as `optional: true` for this reason:
`claude.yaml:137,395` and `codex.yaml:277,308`.

`references/capabilities.md:29` presents `@2` as the default and `@1` as
"legacy". Its rows for sessions and USB carry no "make optional" note. An
author who follows the table and declares a required `agent-context@2`
may have the kit refused at launch.

`references/examples.md:10-12` mentions the dual-declaration pattern,
but only to explain why it leaves those types out.

I could not confirm the runtime refusal. `sbx kit inspect --offline`
rejects v3 source kits ("no kit builder configured"), and sign-in was
blocked.

**Fix:** add a "sbx support" column, or state the rule: "Declare
`agent-context@1` and `@2` side by side, both optional. Mark the session
and USB types optional."

### F9: Cloud breaks the install-phase scoping (Med, CONFIRMED)

According to the docs, `network-policy@1/@2` and `credential@1` on cloud
keep installation-phase access after setup. Cloud also does not enforce
`@2` method and path bounds.

The skill teaches install-phase scoping as a security boundary
("absent phase grants nothing") but never mentions cloud. A kit that puts
a broad grant in `install` "because it closes" is broader than intended
on `sbx --cloud`.

---

## 3. Security effectiveness

### F4: No security pass before finishing (High, CONFIRMED)

`SKILL.md:95-99` checks validation, composition, and ownership only.
Security points are spread across rows, and several are missing
entirely (F6-F8, F13, F14, F21). This is the place to add a short,
verifiable checklist:

- [ ] Every credential is `proxyManaged: true`. The inject domains are the
  minimum set, and each is in the matching phase's allow list.
- [ ] Every allow entry names a host plus `:443`, not a bare host, a
  wildcard, or `*`. `install` grants are no broader than the install
  hooks need.
- [ ] No `privileged@1`, `port@1`, `host-mount@1`, or `kit-registry@1`
  "just in case". `ssh-agent@1` uses `unrestricted: false`.
- [ ] Hooks run as `user: "1000"` unless they need root. Every create-phase
  arg used in a command has `enum` or `pattern`.
- [ ] Recipe downloads are verified (checksum or signature). Bases are
  pinned by tag and digest.
- [ ] Negative tests: an undeclared host is refused (`sbx policy log`), and
  the credential env var holds a sentinel, not the secret.

Upstream `migrate-kit-to-v3` step 6 already says to "confirm an
undeclared host is refused".

### F6: `proxyManaged` is never stated as the rule (Med, CONFIRMED)

The credential@1 page:

- "**MUST NOT** place the real secret in the container when
  `proxyManaged`".
- The inject-only shape (no `name`) has no presence in the container at
  all.

The skill mentions "proxy-managed" only as an example feature
(`references/examples.md:19`). Setting `proxyManaged: false`, or reading
the key in a hook, puts the real secret where the agent can read it.

**Fix:** add a capabilities-row note: "Always `proxyManaged: true`. Prefer
inject-only when the tool doesn't need the env var."

### F7: Egress tightening (Med, CONFIRMED)

network-policy@1 says a bare host means "any port unless one is stated".
`*.example.com` matches one label, and `*`/`**` grants all egress.
Every docs example uses `api.anthropic.com:443`.

The skill says nothing about ports or wildcards, and nothing about
keeping `*` confined to `install`. `@2` method and path bounds are only
partly enforced: the upstream skill warns to verify them, and cloud
ignores them (F9).

### F8: Lifecycle security and semantics (Med, CONFIRMED)

`references/capabilities.md:19` notes only that hook env is
deny-by-default. It leaves out three things:

- **Default users.** Install hooks run as root by default (lifecycle@1
  `default-users`), so authors should set `user: "1000"` where root isn't
  needed. The `tool` example runs a startup hook as root that writes to
  `/` on every boot (F24).
- **Arg injection.** `${{ kit.args.x }}` is expanded into `command`, and
  a string command runs via `sh -c`. An arg without `enum`/`pattern`
  becomes shell text. Prefer exporting the arg with `env:` and quoting
  `"$X"`, or constrain it.
- **Ordering.** Under `sbx`, startup hooks run alongside the agent, which
  may start first (author, kit-sets docs). Setup that must finish before
  launch belongs in `install` or the workload entrypoint. Without this, a
  kit that works in testing can race in production.

### F13: Supply-chain integrity (Med, CONFIRMED)

`references/authoring.md:71-83` covers staging and ownership but never
says to:

- verify downloaded artifacts. The upstream `codex`/`codex-mixin` recipes
  check `SHA256SUMS`, and the skill could point to them.
- pin base and build images by digest. Only `cursor` does
  (`@sha256:c2fc…`).

The "pin the version" rule protects the `provides` claim, not the bytes.
A tag can be republished, so the version check alone doesn't prove the
download is genuine.

### F14: Args are plaintext (Med, CONFIRMED)

use-kits: "Argument values are plain text and may be recorded in shell
history and sandbox state. Use stored credentials for secrets." The skill
covers `--kit-arg` (`references/build-verify.md:60`) without this warning.
An author may model a token as an arg.

### F11: Volume-change advice (Med, PLAUSIBLE)

`references/editing.md:25` says that users "must remove the sandbox" to
change a volume's size or mode. The two sources disagree on what that
does:

- **Spec (volume@1):** removing the sandbox **deletes all its volume
  data**, and the skill gives no data-loss warning.
- **`sbx` docs (patterns, capabilities):** local block volumes are
  retained across removal, and reattached when name, kit source, and path
  match. Recreating with a changed size may still hit the recreate
  compatibility refusal.

I can't say definitively which applies under `sbx`, so this needs
testing. A safer edit in both models is to **change the volume path**,
which gives fresh storage, and to tell users to migrate any data they
need.

### F21: Tests mount the real workspace (Low, CONFIRMED)

`sbx run ./<kit> .` bind-mounts the current project into a sandbox whose
in-progress install hooks run as root. For kit testing, use
`sbx create <kit>` with no path, which gives no workspace bind mount, or
a scratch directory.

### F18: Signing (Low, CONFIRMED)

`references/build-verify.md:83-84` mentions only `cosign` on the digest,
by deferring to upstream. The skill should also cover:

- `sbx kit sign` and `sbx kit verify` (native; attach an OCI referrer;
  `--identity-token-file` over `--identity-token`; `--tlog-upload=false`
  for private kits).
- Consumer enforcement through `kit.requireSignature` and
  `kit.trustedSigners`.
- That v3 source directories and Git sources can't be signed.

Upstream's "name the whole identity, not a prefix" warning is the most
important point in this area, and it should be brought inline.

### F22: Missing capability notes (Low, CONFIRMED)

- **`host-mount@1`** (`references/capabilities.md:21`): data is visible to
  the host user, shared across sandboxes of the same kit, and survives
  removal. That makes it a disclosure surface, not just a path.
- **`resources@1`** (`:23`): declare it on the workload only. `sbx`
  ignores it on mixins, ignores `gpu`, and uses whole cores. A required
  GPU is refused on cloud.
- **`kit-registry@1`** (`:27`): `sbx` grants it only to approved OCI
  builder kits. Local and Git sources get nothing.

---

## 4. Efficiency

### F23: Build speed and size (Low, CONFIRMED)

`references/authoring.md:76-78` covers the `scratch` overlay, which is
the main size win. It leaves out patterns the upstream examples and docs
rely on:

- **Cross-compiling in build stages.** `FROM --platform=$BUILDPLATFORM`
  in the build stage, as `gh`, `opencode`, and `skills-hub` do, avoids
  QEMU emulation in the two-platform publish. That is often the largest
  build-time cost.
- **Per-arch downloads.** Map `TARGETARCH` to each vendor's asset name and
  fail on unknown values (tool-mixins doc).
- **Static binaries.** Build with `CGO_ENABLED=0` so the overlay doesn't
  depend on the base's libc (patterns doc). This is also a portability
  fix.
- **ENV collisions.** A merged env key other than `PATH` is owned by the
  first kit to set it. A different value from a second kit is a hard
  composition failure (RECIPES). Keep `ENV` to keys the tool owns.

---

## 5. Skill design and maintainability

- **F12 (Med):** `references/build-verify.md:85-86` says that "only
  registries" work and suggests a directory instead. It doesn't mention
  Git refs and ZIPs. More important for publishers: `kit.allowedSources`
  **defaults to Docker Hub only**. A kit pushed to `ghcr.io` won't run for
  consumers until they allowlist it, so publishers should document the
  `sbx settings set kit.allowedSources …` line. `latest` "can move to a
  kit needing a newer `sbx`", so consumers should pin the version tag or
  digest.
- **F17 (Low):** `references/authoring.md:73-75` names only
  `dhi.io/sbx-templates:*` and says a bare distro "fails at agent launch".
  The docs give two other routes:
  - `docker/sandbox-templates:<variant>` (Ubuntu, with sudo).
  - A working own-base recipe (build-an-agent): `agent` uid 1000 in
    `/etc/passwd`, `/bin/sh` and `/bin/bash`, `BASH_ENV` for persistent
    env, copying the CA bundle to `/etc/ssl/certs/ca-certificates.crt`,
    and `sbx@1`.

  Summarize the requirements rather than implying that only DHI works.
- **F24 (Low):** `references/examples.md:20` recommends `tool` as a
  "Start here" template. It `requires: hello >= 1.0.0`, so it composes
  only onto the `hello` fixture. Its startup hook runs as root and writes
  `/time.txt` on every boot, and its base is `dhi.io/busybox`, not
  `scratch`. Mark `hello` and `tool` as smoke-test fixtures.
  `references/examples.md:40` also leaves out `alpine` (`dhi.io/alpine-base`)
  and `builder` (a `# syntax=dhi/build` recipe, notable in its own right),
  and never lists `dev-tools`.
- **F26 (Info):** every link targets `…/main/…`. Upstream calls the
  schema-3 grammar "unfinished" and capability contracts change, so the
  summaries will drift without notice. The skill also does nothing
  without network access.
  **Fix:** record the upstream commit the summaries were checked against
  (for example `Checked against sandbox-kit-spec@<sha>, sbx v0.50.0`).
  Optionally vendor the four upstream skill files.
- **Overlap:** `docker/sandbox-kit-spec/skills/` already ships
  `create-kit-v3` and `migrate-kit-to-v3`, packaged as a kit
  (`skills/skills.yaml`). This skill mostly routes to them. Its distinct
  value would be the `sbx` runtime layer (F3, F5, F9) and the security
  checklist (F4). Adding those makes it complement upstream rather than
  restate it.

---

## Verified correct (no action)

- Kit model, kinds, strict decoding, lowerCamelCase keys, and that the
  descriptor carries no identity or runtime config (SPEC §1, §4).
- `sbx@1` on a mixin fails validation (`spec/validate.go:605`).
- A mixin `agent-context@1` `filename` requires a `directory`
  (`spec/validate.go:1269`).
- Singleton and instance arity for all 22 types matches SPEC §7.1 and
  §7.2. The table lists every well-known type.
- The capability-to-example mapping in `references/capabilities.md`
  matches the example descriptors.
- `kit-tck` module path `github.com/docker/sandbox-kit-spec/v3`.
  `kit-tck inspect <ref> --dockerfile` works because flags are parsed
  after operands (`cmd/kit-tck/main.go:92-115`).
- `sbx exec t tool --version` passes `--version` to the tool, not to
  `sbx` (probe run).
- `--build-arg version=…` uses the kit arg name (build-an-agent doc).
- `--kit-arg name=value` / `kit.name=value`, `SBX_KIT_BUILDER`, and
  `BUILDX_BUILDER` match `sbx` help and upstream.
- Section numbers in `references/source-map.md` match SPEC-v3, and every
  linked file exists upstream.
- The ownership rules and the GNU/bsdtar-safe awk match RECIPES.md.

## Suggested fix order

1. F1, F2: fix the verification commands. Both are one-line edits with a
   large effect.
2. F4, F6, F7, F8, F14: add the security checklist and capability notes.
3. F3, F5, F9, F12: add an `sbx` runtime reference (support matrix, cloud
   deltas, sources, and settings).
4. F10, F11, F13, F15-F17: correct the authoring and editing guidance.
5. Low and info items as convenient.
