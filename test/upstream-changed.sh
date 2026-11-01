#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/bin/upstream-changed"
work=$(mktemp -d "${TMPDIR:-/tmp}/upstream-changed-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
failures=0

real_docker=$(command -v docker)
mkdir -p "$work/bin"
cat >"$work/bin/docker" <<EOF
#!/bin/sh
if [ "\${1:-} \${2:-} \${3:-}" != "buildx imagetools inspect" ]; then
	exec "$real_docker" "\$@"
fi
shift 3
ref=
format=
while [ \$# -gt 0 ]; do
	case \$1 in
	--format) format=\$2; shift ;;
	--format=*) format=\${1#--format=} ;;
	-*) ;;
	*) ref=\$1 ;;
	esac
	shift
done
dir="\$FAKE_REGISTRY/\$(printf '%s' "\$ref" | tr -c 'A-Za-z0-9._-' '_')"
if [ -f "\$dir/error" ]; then
	cat "\$dir/error" >&2
	exit 1
fi
if [ ! -d "\$dir" ]; then
	printf 'ERROR: %s: not found\n' "\$ref" >&2
	exit 1
fi
case \$format in
'{{json .SBOM}}') cat "\$dir/sbom.json" ;;
'{{json .Provenance}}') cat "\$dir/provenance.json" ;;
*) printf 'fake docker: unsupported --format %s\n' "\$format" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/docker"

check() {
	name=$1
	expected=$2
	actual=$3
	if [ "$expected" = "$actual" ]; then
		printf 'ok   %s\n' "$name"
	else
		printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$name" "$expected" "$actual"
		failures=$((failures + 1))
	fi
}

debian_base_amd64=sha256:0a5c4e2d9f1b7c3e8a6d4f2b0c9e7a5d3f1b8c6e4a2d0f9b7c5e3a1d8f6b4c2e
debian_base_arm64=sha256:1b6d5f3e0a2c8d4f9b7e5a3c1d0f8b6e4c2a9d7f5b3e1c0a8d6f4b2e9c7a5d3f
debian_base_amd64_next=sha256:2c7e6a4f1b3d9e5a0c8f6b4d2e1a9c7f5d3b0e8a6c4f2d1b9e7c5a3f0d8b6e4a
debian_base_arm64_next=sha256:3d8f7b5a2c4e0f6b1d9a7c5e3f2b0d8a6e4c1f9b7d5a3e2c0f8b6d4a1e9c7f5b
dockerfile_frontend=sha256:4e9a8c6b3d5f1a7c2e0b8d6f4a3c1e9b7f5d2a0c8e6b4f3d1a9c7e5b2f0d8a6c
dockerfile_frontend_next=sha256:5f0b9d7c4e6a2b8d3f1c9e7a5b4d2f0c8a6e3b1d9f7c5a4e2b0d8f6c3a1e9b7d

agent_shell_packages="base-files=13.8+deb13u1 bash=5.2.37-1.1+b2 ca-certificates=20250419 curl=8.14.1-2 git=1:2.47.2-0.2 libc6=2.41-12 tini=0.19.0-3"
agent_shell_docker_packages="$agent_shell_packages containerd.io=1.7.28-1~debian.13~trixie docker-ce=5:28.5.1-1~debian.13~trixie pigz=2.8-1"

sbom() {
	jq -n --arg build "$1" --arg packages "$2" '
		def package($arch):
			(index("=")) as $i | .[:$i] as $name | .[$i + 1:] as $version |
			{
				name: $name,
				SPDXID: "SPDXRef-Package-deb-\($name)-\($version | @base64 | ascii_downcase | gsub("[^a-z0-9]"; ""))",
				versionInfo: $version,
				supplier: "Person: Debian Maintainers <debian-devel@lists.debian.org>",
				downloadLocation: "NOASSERTION",
				filesAnalyzed: false,
				sourceInfo: "acquired package info from DPKG DB: /var/lib/dpkg/status, /usr/share/doc/\($name)/copyright",
				licenseConcluded: "NOASSERTION",
				licenseDeclared: "NOASSERTION",
				copyrightText: "NOASSERTION",
				externalRefs: [
					{referenceCategory: "SECURITY", referenceType: "cpe23Type", referenceLocator: "cpe:2.3:a:\($name):\($name):\($version):*:*:*:*:*:*:*"},
					{referenceCategory: "PACKAGE_MANAGER", referenceType: "purl", referenceLocator: "pkg:deb/debian/\($name)@\($version | @uri)?arch=\($arch)&distro=debian-13"}
				]
			};
		def document($arch): {
			spdxVersion: "SPDX-2.3",
			dataLicense: "CC0-1.0",
			SPDXID: "SPDXRef-DOCUMENT",
			name: "/run/src/core/sbom",
			documentNamespace: "https://anchore.com/syft/dir/run/src/core/sbom-\($build)-\($arch)",
			creationInfo: {
				licenseListVersion: "3.27",
				creators: ["Organization: Anchore, Inc", "Tool: syft-v1.33.0"],
				created: "2026-11-01T02:\($build | length | tostring)0:00Z"
			},
			packages: (
				[{
					name: "/run/src/core/sbom",
					SPDXID: "SPDXRef-DocumentRoot-Directory-run-src-core-sbom",
					downloadLocation: "NOASSERTION",
					filesAnalyzed: false,
					primaryPackagePurpose: "FILE",
					supplier: "NOASSERTION"
				}]
				+ ($packages | split(" ") | map(package($arch)))
			),
			relationships: [{spdxElementId: "SPDXRef-DOCUMENT", relationshipType: "DESCRIBES", relatedSpdxElement: "SPDXRef-DocumentRoot-Directory-run-src-core-sbom"}]
		};
		{"linux/amd64": {SPDX: document("amd64")}, "linux/arm64": {SPDX: document("arm64")}}
	'
}

provenance() {
	jq -n --arg build "$1" --arg amd64 "${2#sha256:}" --arg arm64 "${3#sha256:}" --arg frontend "${4#sha256:}" '
		def predicate($arch; $base):
			{
				builder: {id: ""},
				buildType: "https://mobyproject.org/buildkit@v1",
				materials: [
					{uri: "pkg:docker/docker/dockerfile@1", digest: {sha256: $frontend}},
					{uri: "pkg:docker/dhi.io/debian-base@trixie-dev?platform=linux%2F\($arch)", digest: {sha256: $base}}
				],
				invocation: {
					configSource: {entryPoint: "Dockerfile"},
					parameters: {
						frontend: "gateway.v0",
						args: {
							cmdline: "docker/dockerfile:1",
							source: "docker/dockerfile:1",
							"label:org.opencontainers.image.revision": $build
						},
						locals: [{name: "context"}, {name: "dockerfile"}]
					},
					environment: {platform: "linux/arm64"}
				},
				buildConfig: {
					llbDefinition: [{
						id: "step0",
						op: {
							Op: {source: {identifier: "docker-image://dhi.io/debian-base:trixie-dev@sha256:\($base)"}},
							platform: {Architecture: $arch, OS: "linux"},
							constraints: {}
						}
					}]
				},
				metadata: {
					buildInvocationID: "invocation-\($build)",
					buildStartedOn: "2026-11-01T02:00:00Z",
					buildFinishedOn: "2026-11-01T02:0\($build | length | tostring):00Z",
					reproducible: false,
					completeness: {parameters: true, environment: true, materials: false},
					"https://mobyproject.org/buildkit@v1#metadata": {
						vcs: {revision: $build, source: "https://github.com/dunearchitect/pi-box.git"}
					}
				}
			};
		{"linux/amd64": {SLSA: predicate("amd64"; $amd64)}, "linux/arm64": {SLSA: predicate("arm64"; $arm64)}}
	'
}

register() {
	dir="$registry/$(printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_')"
	mkdir -p "$dir"
	printf '%s\n' "$2" >"$dir/sbom.json"
	printf '%s\n' "$3" >"$dir/provenance.json"
}

published() {
	register "dunearchitect/pi-box:$1_$(cat "$root/$1/VERSION")" "$2" "$3"
}

built() {
	digest=$(printf 'sha256:%064d' "$(printf '%s' "$1" | wc -c | tr -d ' ')")
	mkdir -p "$candidate/$1"
	jq -n --arg digest "$digest" --arg target "$1" '{
		schemaVersion: 2,
		mediaType: "application/vnd.oci.image.index.v1+json",
		manifests: [
			{mediaType: "application/vnd.oci.image.index.v1+json", digest: $digest, size: 1609,
			 annotations: {"io.containerd.image.name": "docker.io/dunearchitect/pi-box:\($target)", "org.opencontainers.image.ref.name": $target}}
		]
	}' >"$candidate/$1/index.json"
	register "oci-layout://$candidate/$1@$digest" "$2" "$3"
}

scenario() {
	registry="$work/$1/registry"
	candidate="$work/$1/candidate"
	mkdir -p "$registry" "$candidate"
}

detect() {
	PATH="$work/bin:$PATH" FAKE_REGISTRY="$registry" "$script" --candidate "$candidate" 2>"$registry/../stderr"
}

baseline() {
	published agent-shell \
		"$(sbom nightly1 "$agent_shell_packages")" \
		"$(provenance nightly1 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
	published agent-shell-docker \
		"$(sbom nightly1 "$agent_shell_docker_packages")" \
		"$(provenance nightly1 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
}

scenario no_upstream_change
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
built agent-shell-docker \
	"$(sbom nightly22 "$agent_shell_docker_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "two builds with no upstream change compare as unchanged" "0:" "$?:$out"

scenario debian_package_update
baseline
built agent-shell \
	"$(sbom nightly22 "$(printf '%s' "$agent_shell_packages" | sed 's/curl=[^ ]*/curl=8.14.1-2+deb13u1/')")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
built agent-shell-docker \
	"$(sbom nightly22 "$(printf '%s' "$agent_shell_docker_packages" | sed 's/curl=[^ ]*/curl=8.14.1-2+deb13u1/')")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "a changed Debian package version compares as changed" "0:agent-shell
agent-shell-docker" "$?:$out"

scenario upstream_image_update
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64_next" "$dockerfile_frontend")"
built agent-shell-docker \
	"$(sbom nightly22 "$agent_shell_docker_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64_next" "$dockerfile_frontend")"
out=$(detect)
check "a changed Upstream image digest compares as changed" "0:agent-shell
agent-shell-docker" "$?:$out"

scenario frontend_update
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend_next")"
built agent-shell-docker \
	"$(sbom nightly22 "$agent_shell_docker_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend_next")"
out=$(detect)
check "a new Dockerfile frontend alone is not an upstream change" "0:" "$?:$out"

scenario base_image_changed
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64_next" "$debian_base_arm64_next" "$dockerfile_frontend")"
built agent-shell-docker \
	"$(sbom nightly1 "$agent_shell_docker_packages")" \
	"$(provenance nightly1 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "an image built on a changed image in the bake graph is changed too" "0:agent-shell
agent-shell-docker" "$?:$out"

scenario descendant_changed
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
built agent-shell-docker \
	"$(sbom nightly22 "$(printf '%s' "$agent_shell_docker_packages" | sed 's/docker-ce=[^ ]*/docker-ce=5:28.5.2-1~debian.13~trixie/')")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "a changed image does not mark the image it is built on as changed" "0:agent-shell-docker" "$?:$out"

unchanged_build() {
	built agent-shell \
		"$(sbom nightly22 "$agent_shell_packages")" \
		"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
	built agent-shell-docker \
		"$(sbom nightly22 "$agent_shell_docker_packages")" \
		"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
}

scenario pre_pipeline_multi_platform
baseline
published agent-shell null null
unchanged_build
out=$(detect)
check "a published multi-platform image without SBOM or provenance compares as changed" "0:agent-shell
agent-shell-docker" "$?:$out"

scenario pre_pipeline_single_platform
baseline
published agent-shell-docker '{}' '{}'
unchanged_build
out=$(detect)
check "a published single-platform image without SBOM or provenance compares as changed" "0:agent-shell-docker" "$?:$out"

scenario sbom_only
baseline
published agent-shell "$(sbom nightly1 "$agent_shell_packages")" null
unchanged_build
out=$(detect)
check "a published image with an SBOM but no provenance compares as changed" "0:agent-shell
agent-shell-docker" "$?:$out"

scenario never_published
published agent-shell \
	"$(sbom nightly1 "$agent_shell_packages")" \
	"$(provenance nightly1 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
unchanged_build
out=$(detect)
check "an image whose version is not published yet compares as changed" "0:agent-shell-docker" "$?:$out"

scenario registry_unavailable
baseline
unchanged_build
ref="dunearchitect/pi-box:agent-shell_$(cat "$root/agent-shell/VERSION")"
printf 'ERROR: failed to do request: Head "https://registry-1.docker.io/v2/%s": dial tcp: i/o timeout\n' "$ref" \
	>"$registry/$(printf '%s' "$ref" | tr -c 'A-Za-z0-9._-' '_')/error"
out=$(detect)
check "a registry failure exits non-zero instead of guessing" "1:" "$?:$out"

scenario candidate_without_attestations
baseline
built agent-shell null null
built agent-shell-docker null null
out=$(detect)
check "a fresh build without SBOM and provenance exits non-zero" "1:" "$?:$out"

scenario unsupported_provenance
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64_next" "$debian_base_arm64_next" "$dockerfile_frontend" |
		jq 'map_values(.SLSA |= {buildDefinition: {resolvedDependencies: .materials}})')"
built agent-shell-docker \
	"$(sbom nightly22 "$agent_shell_docker_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "provenance without SLSA v0.2 materials exits non-zero instead of ignoring the Upstream image" "1:" "$?:$out"

scenario candidate_missing
baseline
built agent-shell \
	"$(sbom nightly22 "$agent_shell_packages")" \
	"$(provenance nightly22 "$debian_base_amd64" "$debian_base_arm64" "$dockerfile_frontend")"
out=$(detect)
check "a bake target without a fresh build exits non-zero" "1" "$?"

[ "$failures" -eq 0 ]
