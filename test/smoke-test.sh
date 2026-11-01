#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/bin/smoke-test"
work=$(mktemp -d "${TMPDIR:-/tmp}/smoke-test-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
failures=0

mkdir -p "$work/bin"
cat >"$work/bin/docker" <<'EOF'
#!/bin/sh
printf '%s ' "$@" | tr '\n' ' ' >>"$STUB_LOG"
printf '\n' >>"$STUB_LOG"
if [ -n "${STUB_FAIL:-}" ]; then
	case "$*" in
	*"$STUB_FAIL"*)
		echo "stub docker: simulated failure" >&2
		exit 1
		;;
	esac
fi
case "$1 ${2:-}" in
"buildx bake")
	case " $* " in
	*" --print "*)
		printf '%s\n' '{"target":{"agent-shell":{"platforms":["linux/amd64","linux/arm64"]},"agent-shell-docker":{"platforms":["linux/amd64","linux/arm64"]},"agent-shell-extra":{"platforms":["linux/amd64"]}}}'
		;;
	esac
	;;
run*)
	case "$*" in
	*'id -un'*) printf '%s\n' "${STUB_IDENTITY:-agent /home/agent/workspace}" ;;
	esac
	;;
esac
exit 0
EOF
chmod +x "$work/bin/docker"

smoke() {
	STUB_LOG="$work/$1.log"
	export STUB_LOG STUB_FAIL STUB_IDENTITY
	: >"$STUB_LOG"
	shift
	PATH="$work/bin:$PATH" "$script" "$@" >"$STUB_LOG.out" 2>&1
	status=$?
	out=$(cat "$STUB_LOG.out")
	log=$(cat "$STUB_LOG")
	STUB_FAIL=
	STUB_IDENTITY=
}

STUB_FAIL=
STUB_IDENTITY=

builds() {
	printf '%s\n' "$log" | grep '^buildx bake ' | grep -v -e ' --print ' || true
}

failure_report() {
	printf '%s\n' "$out" | awk '/^FAIL/ { f = 1; print; next } /^(\+ |ok |FAIL|smoke-test:)/ { f = 0 } f'
}

platform_and_image() {
	while read -r line; do
		printf '%s\n' "$line" | grep -o -e '--platform [^ ]*' -e 'pi-box-smoke:[^ ]*' | tr '\n' ' ' | sed 's/ $//'
		echo
	done | sort -u
}

runs() {
	printf '%s\n' "$log" | grep '^run ' || true
}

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

smoke pass agent-shell
check "a healthy agent-shell passes" "0" "$status"

check "agent-shell is built for every platform bake lists" \
	"linux/amd64 linux/arm64" \
	"$(builds | grep -o "\*\.platform=[^ ]*" | sed 's/.*=//' | tr '\n' ' ' | sed 's/ $//')"

check "each build loads its image into docker under a per-platform tag" \
	"agent-shell.output=type=docker agent-shell.tags=pi-box-smoke:agent-shell-amd64|agent-shell.output=type=docker agent-shell.tags=pi-box-smoke:agent-shell-arm64" \
	"$(builds | while read -r line; do printf '%s\n' "$line" | grep -o -e 'agent-shell\.output=[^ ]*' -e 'agent-shell\.tags=[^ ]*' | tr '\n' ' ' | sed 's/ $//'; echo; done | paste -sd '|' -)"

check "every run uses the loaded image for its own platform" \
	"--platform linux/amd64 pi-box-smoke:agent-shell-amd64
--platform linux/arm64 pi-box-smoke:agent-shell-arm64" \
	"$(runs | platform_and_image)"

check "agent-shell checks the tools named in the ticket on each platform" \
	"2" \
	"$(runs | grep -c 'git --version && rg --version && jq --version && curl --version && id agent')"

check "agent-shell never runs privileged" "0" "$(runs | grep -c -e '--privileged')"

smoke docker_pass agent-shell-docker
check "a healthy agent-shell-docker passes" "0" "$status"
check "agent-shell-docker also gets the agent-shell checks on each platform" \
	"2 2" \
	"$(runs | grep -c 'git --version && rg --version && jq --version && curl --version && id agent') $(runs | grep -c 'id -un')"
check "agent-shell-docker starts dockerd privileged and runs hello-world on each platform" \
	"--platform linux/amd64 pi-box-smoke:agent-shell-docker-amd64
--platform linux/arm64 pi-box-smoke:agent-shell-docker-arm64" \
	"$(runs | grep -e '--privileged' | grep 'dockerd' | grep 'docker info' | grep 'docker run --rm hello-world' | platform_and_image)"

STUB_FAIL='hello-world'
smoke docker_fail agent-shell-docker
check "a failing dockerd check exits non-zero and shows the command" \
	"1 yes" \
	"$status $(failure_report | tr '\n' ' ' | grep -q "command: docker run .*--privileged.*hello-world" && echo yes)"

STUB_FAIL='*.platform=linux/amd64'
smoke build_fail agent-shell
check "a failed build exits non-zero and shows the build command" \
	"1 yes" \
	"$status $(failure_report | grep -q "command: docker buildx bake .*platform=linux/amd64" && echo yes)"
check "a platform whose build failed is not run, the others still are" \
	"--platform linux/arm64" \
	"$(runs | grep -o -e '--platform [^ ]*' | sort -u)"

STUB_FAIL='rg --version'
smoke missing_tool agent-shell
check "a failing tool check exits non-zero" "1" "$status"
check "the failing command is shown" \
	"yes" \
	"$(failure_report | grep -q "command: docker run .*rg --version" && echo yes)"
check "remaining platforms are still checked after a failure" \
	"linux/amd64 linux/arm64" \
	"$(runs | grep -o -e '--platform [^ ]*' | sed 's/--platform //' | sort -u | tr '\n' ' ' | sed 's/ $//')"

STUB_IDENTITY='root /'
smoke wrong_user agent-shell
check "a container not running as agent in /home/agent/workspace fails" "1" "$status"
check "the user and workdir failure shows the command, expected and actual" \
	"agent /home/agent/workspace|root /" \
	"$(failure_report | grep -q 'command: docker run .*id -un' &&
		failure_report | sed -n 's/^  expected: //p;s/^  actual: *//p' | sort -u | paste -sd '|' -)"

smoke one_platform --platform linux/amd64 agent-shell
check "--platform tests only that platform" \
	"0 linux/amd64 --platform linux/amd64" \
	"$status $(builds | grep -o "\*\.platform=[^ ]*" | sed 's/.*=//' | sort -u) $(runs | grep -o -e '--platform [^ ]*' | sort -u)"

smoke nightly agent-shell -- --pull --no-cache
check "bake arguments after -- reach every build" \
	"2" \
	"$(builds | grep -c -e ' --pull --no-cache ')"

layout="$work/candidate/agent-shell-docker"
mkdir -p "$layout"
printf '%s\n' '{"schemaVersion":2,"manifests":[{"mediaType":"application/vnd.oci.image.index.v1+json","digest":"sha256:1111111111111111111111111111111111111111111111111111111111111111","size":1609}]}' >"$layout/index.json"

loads() {
	printf '%s\n' "$log" | grep '^buildx build ' || true
}

smoke from_layout --oci-layout "$layout" agent-shell-docker
check "an image from an OCI layout passes" "0" "$status"
check "testing an OCI layout builds nothing with bake" "" "$(builds)"
check "each platform of the OCI layout is loaded into docker under its per-platform tag" \
	"--platform linux/amd64 pi-box-smoke:agent-shell-docker-amd64
--platform linux/arm64 pi-box-smoke:agent-shell-docker-arm64" \
	"$(loads | platform_and_image)"
check "the loaded image is the one in the OCI layout, by digest" \
	"2" \
	"$(loads | grep -c "oci-layout://$layout@sha256:1111111111111111111111111111111111111111111111111111111111111111")"
check "the OCI layout gets the same checks on each platform" \
	"--platform linux/amd64 pi-box-smoke:agent-shell-docker-amd64
--platform linux/arm64 pi-box-smoke:agent-shell-docker-arm64" \
	"$(runs | grep -e '--privileged' | grep 'hello-world' | platform_and_image)"

smoke missing_layout --oci-layout "$work/candidate/agent-shell" agent-shell
check "a missing OCI layout exits non-zero without running anything" "1:" "$status:$(runs)"

smoke layout_and_bake_args --oci-layout "$layout" agent-shell-docker -- --no-cache
check "bake arguments with an OCI layout are a usage error" "2:" "$status:$log"

smoke unknown_target pi-sbx
check "a target missing from the bake graph exits 2 without building or running anything" \
	"2::" \
	"$status:$(builds):$(runs)"

smoke graph_target agent-shell-extra
check "any target in the bake graph is accepted" \
	"0:--platform linux/amd64 pi-box-smoke:agent-shell-extra-amd64" \
	"$status:$(runs | platform_and_image)"
check "only agent-shell-docker gets the dockerd check" "0" "$(runs | grep -c -e '--privileged')"

smoke no_target
check "a missing target exits 2 without touching docker" "2:" "$status:$log"

STUB_FAIL='--print'
smoke no_platforms agent-shell
check "a failure to read platforms from bake exits non-zero without building" "1:0" "$status:$(builds | grep -c .)"

[ "$failures" -eq 0 ]
