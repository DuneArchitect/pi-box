#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
failures=0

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

bake_print() {
	(cd "$root" && env -i PATH="$PATH" HOME="$HOME" DOCKER_CONFIG="${DOCKER_CONFIG:-$HOME/.docker}" "$@" \
		docker buildx bake --print 2>/dev/null)
}

ci=$(bake_print AGENT_SHELL_VERSION=0.2.0 AGENT_SHELL_DOCKER_VERSION=1.3.4 SNAPSHOT_DATE=20261101 GIT_SHA=abc123)

check "agent-shell is tagged latest, by version, and by snapshot date" \
	"dunearchitect/pi-box:agent-shell dunearchitect/pi-box:agent-shell_0.2.0 dunearchitect/pi-box:agent-shell_0.2.0_20261101" \
	"$(printf '%s' "$ci" | jq -r '.target["agent-shell"].tags | sort | join(" ")')"

check "agent-shell-docker is tagged with its own version, not the Base image's" \
	"dunearchitect/pi-box:agent-shell-docker dunearchitect/pi-box:agent-shell-docker_1.3.4 dunearchitect/pi-box:agent-shell-docker_1.3.4_20261101" \
	"$(printf '%s' "$ci" | jq -r '.target["agent-shell-docker"].tags | sort | join(" ")')"

local=$(bake_print)

check "without CI variables only the floating tag is produced" \
	"dunearchitect/pi-box:agent-shell|dunearchitect/pi-box:agent-shell-docker" \
	"$(printf '%s' "$local" | jq -r '[.target["agent-shell"].tags, .target["agent-shell-docker"].tags] | map(join(" ")) | join("|")')"

no_date=$(bake_print AGENT_SHELL_VERSION=0.2.0)

check "a version without a snapshot date produces no Snapshot tag" \
	"dunearchitect/pi-box:agent-shell dunearchitect/pi-box:agent-shell_0.2.0" \
	"$(printf '%s' "$no_date" | jq -r '.target["agent-shell"].tags | sort | join(" ")')"

check "agent-shell-docker builds FROM the in-graph agent-shell, not a registry copy" \
	"target:agent-shell" \
	"$(printf '%s' "$ci" | jq -r '.target["agent-shell-docker"].contexts["dunearchitect/pi-box:agent-shell"]')"

check "each target builds its own image directory" \
	"agent-shell agent-shell-docker" \
	"$(printf '%s' "$ci" | jq -r '[.target["agent-shell"].context, .target["agent-shell-docker"].context] | join(" ")')"

only_docker=$(cd "$root" && docker buildx bake --print agent-shell-docker 2>/dev/null)

check "baking agent-shell-docker alone pulls agent-shell into the graph" \
	"agent-shell agent-shell-docker" \
	"$(printf '%s' "$only_docker" | jq -r '.target | keys | join(" ")')"

for t in agent-shell agent-shell-docker; do
	check "$t builds for linux/amd64 and linux/arm64" \
		"linux/amd64 linux/arm64" \
		"$(printf '%s' "$ci" | jq -r --arg t "$t" '.target[$t].platforms | sort | join(" ")')"

	check "$t attaches an SBOM and max-mode provenance" \
		"provenance:max sbom" \
		"$(printf '%s' "$ci" | jq -r --arg t "$t" '.target[$t].attest | map(if .type == "provenance" then "provenance:\(.mode)" else .type end) | sort | join(" ")')"
done

check "the default graph is exactly the two Base images" \
	"agent-shell agent-shell-docker" \
	"$(printf '%s' "$ci" | jq -r '.target | keys | join(" ")')"

check "agent-shell is labelled with its version and git revision" \
	"0.2.0 abc123" \
	"$(printf '%s' "$ci" | jq -r '.target["agent-shell"].labels | [."org.opencontainers.image.version", ."org.opencontainers.image.revision"] | join(" ")')"

check "agent-shell-docker is labelled with its own version and git revision" \
	"1.3.4 abc123" \
	"$(printf '%s' "$ci" | jq -r '.target["agent-shell-docker"].labels | [."org.opencontainers.image.version", ."org.opencontainers.image.revision"] | join(" ")')"

check "nothing is pushed by default" \
	"" \
	"$(printf '%s' "$ci" | jq -r '[.target[] | .output // [] | .[] | select(tostring | test("registry|push=true"))] | map(tostring) | join(" ")')"

layouts=$(bake_print OCI_LAYOUT_DIR=/tmp/candidate)

check "OCI_LAYOUT_DIR exports each target to its own OCI layout directory" \
	"agent-shell:type=oci,tar=false,dest=/tmp/candidate/agent-shell agent-shell-docker:type=oci,tar=false,dest=/tmp/candidate/agent-shell-docker" \
	"$(printf '%s' "$layouts" | jq -r '.target | to_entries | map("\(.key):\(.value.output | map(if type == "object" then to_entries | map("\(.key)=\(.value)") | sort_by(if startswith("type=") then 0 elif startswith("tar=") then 1 else 2 end) | join(",") else . end) | join(" "))") | join(" ")')"

nightly=$(cd "$root" && docker buildx bake --print --no-cache --pull 2>/dev/null)

check "CI can force --no-cache --pull on every target without editing the file" \
	"agent-shell:true:true agent-shell-docker:true:true" \
	"$(printf '%s' "$nightly" | jq -r '.target | to_entries | map("\(.key):\(.value["no-cache"]):\(.value.pull)") | join(" ")')"

publish=$(cd "$root" && docker buildx bake --print --push 2>/dev/null)

check "CI can opt in to pushing every target" \
	"agent-shell:push=true agent-shell-docker:push=true" \
	"$(printf '%s' "$publish" | jq -r '.target | to_entries | map("\(.key):\(.value.output | map(tostring) | join(",") | if test("push=true|\"push\":\"true\"") then "push=true" else . end)") | join(" ")')"

[ "$failures" -eq 0 ]
