# Scout scan — 2026-10-30 — `dunearchitect/pi-box:agent-shell`

| Field | Value |
|---|---|
| Scan date | 2026-10-30 |
| Image | `dunearchitect/pi-box:agent-shell` |
| Digest | `0a8bd58cd62f` (linux/arm64) |
| Provenance | `git@github.com:DuneArchitect/pi-box.git` @ `30fdbd4` |
| Base image | `dhi.io/debian-base:trixie-dev` (`7995f6739e5a`) |
| Size / packages | 81 MB / 127 packages |
| Scout CLI | 1.27.0 (SBOM, provenance, and VEX from attestation) |
| Scout totals | 0C · 14H · 14M · 72L · 9? = **109 CVEs in 24 packages** |
| Recommendations | None |

## Delta vs. ledger

First scan processed: all 109 CVEs are **new** and were evaluated in full. See [cve-ledger.md](cve-ledger.md).

| Change | Count | CVEs |
|---|---|---|
| New | 109 | all |
| Unchanged (reused verdict) | 0 | — |
| Version changed (re-checked) | 0 | — |
| Resolved since last scan | 0 | — |

## Results

| Verdict | Count |
|---|---|
| Reachable — act | 1 |
| Reachable — low | 15 |
| Conditional | 1 |
| Not reachable | 61 |
| Not affected | 13 |
| Disputed / by design | 18 |

| Package | Scout (C/H/M/L/?) | Verdict summary |
|---|---|---|
| vim-tiny | 0/11/13/6/9 | 1 act (CVE-2026-41411), 2 low (28421, 32249), 1 conditional (44656), rest compiled out or no runtime scripts |
| libexpat1 | 0/2/0/0 | Not reachable (only git-http-push links expat) |
| zlib1g | 0/1/0/0 | Affected via the `gzclearerr` form, not reachable |
| tar | 0/0/1/1 | Disputed / by design |
| openssh-client | 0/0/0/10 | Server-side, disputed, or low (CVE-2020-14145: empty known_hosts) |
| libgnutls30t64 | 0/0/0/7 | 6 low via git HTTPS (needs trusted-CA mis-issuance), BEAST not reachable |
| libc6 | 0/0/0/7 | Upstream non-issues |
| libcurl4t64 | 0/0/0/7 | Not affected (libssh/wolfSSL/wolfSSH/legacy-LDAP only) |
| libldap2, libkrb5support0, libudev1 | 0/0/0/13 | Not reachable or not affected (server components, unused paths) |
| coreutils, git, diffutils | 0/0/0/8 | 5 low (need attacker-controlled args; git sideband ANSI/prompt injection), 3 disputed |
| others (gcrypt, sudo, sqlite, openssl, gpgv, passwd, perl, apt, util-linux, jq) | 0/0/0/13 | Not reachable, not affected, or disputed |

## Actions taken

- **CVE-2026-41411** (vim tags-file backtick → shell): applied mitigation **M1** (`set tags=` in `/etc/vim/vimrc.tiny`, `Dockerfile:55`). Verified: the PoC did **not** create `/tmp/PWNED` on the `vi-test` build.
- Fix not available in trixie (no update in trixie-security, proposed-updates, or backports; Debian's trixie packaging branch unchanged since 2025-05-22). Fixed in forky/sid `2:9.2.0858-1`.

## Method notes

- CVE records from cveawg.mitre.org plus Debian security tracker notes.
- vim: features read from the Debian `vim-tiny 2:9.1.1230-2` arm64 binary; `#ifdef` guards and fix commits checked against the v9.1.1230 sources.
- Libraries: trixie dependency closure resolved, and imports scanned across 813 ELF files in 133 .debs. Advisories, source, and Debian build rules read.
- **Limit:** the DHI image layers could not be pulled (the Docker CDN was blocked from the analysis sandbox), so the analysis used Debian-archive binaries. Assumptions A1 and A3 should be confirmed on the real image.
