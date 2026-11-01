#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/publish-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
failures=0

real_docker=$(command -v docker)
mkdir -p "$work/stubs"
cat >"$work/stubs/docker" <<EOF
#!/bin/sh
case "\${1:-} \${2:-}" in
"buildx bake")
	case " \$* " in
	*" --print "*) exec "$real_docker" "\$@" ;;
	esac
	printf 'bake %s| AGENT_SHELL_VERSION=%s AGENT_SHELL_DOCKER_VERSION=%s SNAPSHOT_DATE=%s GIT_SHA=%s\n' "\$*" "\${AGENT_SHELL_VERSION:-}" "\${AGENT_SHELL_DOCKER_VERSION:-}" "\${SNAPSHOT_DATE:-}" "\${GIT_SHA:-}" >>"\$STUB_LOG"
	printf '%s\n' "\${OCI_LAYOUT_DIR:-}" >"\$STUB_LOG.layouts"
	printf '%s\n' "\${BUILDX_BUILDER:-}" >"\$STUB_LOG.builder"
	printf '%s' "\${DOCKERHUB_TOKEN:-}" >>"\$STUB_LOG.token"
	[ -d "\${OCI_LAYOUT_DIR:-}" ] && [ -z "\$(ls -A "\$OCI_LAYOUT_DIR")" ] && echo fresh >"\$STUB_LOG.fresh"
	[ -z "\${STUB_BAKE_FAIL:-}" ] || exit 1
	shift 2
	targets=
	for arg in "\$@"; do
		case \$arg in
		-*) ;;
		*) targets="\$targets \$arg" ;;
		esac
	done
	[ -n "\$targets" ] || targets="agent-shell agent-shell-docker"
	for t in \$targets; do
		mkdir -p "\$OCI_LAYOUT_DIR/\$t"
		printf '{"schemaVersion":2,"manifests":[{"mediaType":"application/vnd.oci.image.index.v1+json","digest":"sha256:%064d","size":1609}]}\n' "\${#t}" >"\$OCI_LAYOUT_DIR/\$t/index.json"
	done
	;;
"buildx inspect")
	printf 'builder inspect %s\n' "\$3" >>"\$STUB_LOG"
	case " \${STUB_BUILDERS:-} " in
	*" \$3 "*) exit 0 ;;
	esac
	echo "ERROR: no builder \"\$3\" found" >&2
	exit 1
	;;
"buildx create")
	shift 2
	printf 'builder create %s\n' "\$*" >>"\$STUB_LOG"
	;;
"login "*)
	printf 'login %s| config=%s password=%s\n' "\$*" "\${DOCKER_CONFIG:-}" "\$(cat)" >>"\$STUB_LOG"
	;;
"buildx imagetools")
	if [ "\${3:-}" = inspect ]; then
		printf 'inspect %s| config=%s\n' "\$4" "\${DOCKER_CONFIG:-}" >>"\$STUB_LOG"
		[ -z "\${STUB_INSPECT_FAIL:-}" ] || {
			echo 'ERROR: dial tcp: i/o timeout' >&2
			exit 1
		}
		case " \${STUB_PUBLISHED:-} " in
		*" \$4 "*) echo "Name: \$4" ;;
		*)
			echo "ERROR: \$4: not found" >&2
			exit 1
			;;
		esac
		exit 0
	fi
	printf 'imagetools %s| config=%s builder=%s\n' "\$*" "\${DOCKER_CONFIG:-}" "\${BUILDX_BUILDER:-}" >>"\$STUB_LOG"
	[ -z "\${STUB_PUSH_FAIL:-}" ] || exit 1
	;;
*)
	printf 'docker %s\n' "\$*" >>"\$STUB_LOG"
	;;
esac
EOF

cat >"$work/stubs/publish-base" <<'EOF'
#!/bin/sh
printf 'publish-base %s\n' "$*" >>"$STUB_LOG"
printf '%s\n' "$STUB_BASE"
EOF

cat >"$work/stubs/changeset" <<'EOF'
#!/bin/sh
printf 'changeset %s\n' "$*" >>"$STUB_LOG"
if [ -n "${STUB_BACKSTOP_FAIL:-}" ]; then
	printf '%s\n' "$STUB_BACKSTOP_FAIL" >&2
	exit 1
fi
EOF

cat >"$work/stubs/publish-set" <<'EOF'
#!/bin/sh
printf 'publish-set %s\n' "$*" >>"$STUB_LOG"
[ -z "${STUB_SET:-}" ] || printf '%s\n' $STUB_SET
EOF

cat >"$work/stubs/upstream-changed" <<'EOF'
#!/bin/sh
printf 'upstream-changed %s | layouts=%s\n' "$*" "$(ls "$2" | tr '\n' ' ')" >>"$STUB_LOG"
[ -z "${STUB_CHANGED:-}" ] || printf '%s\n' $STUB_CHANGED
EOF

cat >"$work/stubs/smoke-test" <<'EOF'
#!/bin/sh
printf 'smoke-test %s | index=%s\n' "$*" "$(jq -c '.manifests[0].digest' "$2/index.json")" >>"$STUB_LOG"
for arg in "$@"; do
	[ "$arg" != "${STUB_SMOKE_FAIL:-}" ] || exit 1
done
EOF
chmod +x "$work/stubs/"*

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

scratch() {
	repo="$work/$1"
	mkdir -p "$repo/bin" "$repo/agent-shell" "$repo/agent-shell-docker"
	cd "$repo" || exit 1
	git init -q -b main
	git config user.email test@example.com
	git config user.name test
	cp "$root/docker-bake.hcl" .
	cp "$root/bin/publish" bin/
	cp -R "$root/bin/lib" bin/
	for stub in publish-base changeset publish-set upstream-changed smoke-test; do
		cp "$work/stubs/$stub" bin/
	done
	echo 'FROM scratch' >agent-shell/Dockerfile
	echo 0.3.1 >agent-shell/VERSION
	echo 'FROM dunearchitect/pi-box:agent-shell' >agent-shell-docker/Dockerfile
	echo 1.2.0 >agent-shell-docker/VERSION
	git add -A
	git commit -q -m init
	sha=$(git rev-parse HEAD)
	STUB_LOG="$work/$1.log"
	: >"$STUB_LOG"
}

publish() {
	PATH="$work/stubs:$PATH" STUB_LOG="$STUB_LOG" "$repo/bin/publish" "$@" >"$STUB_LOG.out" 2>"$STUB_LOG.err"
	status=$?
	err=$(cat "$STUB_LOG.err")
	out=$(cat "$STUB_LOG.out" "$STUB_LOG.err")
	log=$(cat "$STUB_LOG")
}

calls() {
	printf '%s\n' "$log" | grep "^$1 " | sed 's/ *|.*//' || true
}

digest() {
	printf 'sha256:%064d' "${#1}"
}

unset BUILDX_BUILDER STUB_BUILDERS DOCKERHUB_TOKEN DOCKERHUB_USERNAME STUB_BASE STUB_BACKSTOP_FAIL STUB_SET STUB_CHANGED STUB_SMOKE_FAIL STUB_BAKE_FAIL STUB_PUSH_FAIL STUB_PUBLISHED STUB_INSPECT_FAIL

scratch targets
publish agent-shell-docker
check "named targets build, pass their smoke tests, and exit 0" "0" "$status"
check "the targets are baked once, pulling upstream images, with the cache" \
	"bake buildx bake --pull agent-shell-docker" \
	"$(calls bake)"
check "bake gets each image's VERSION, today's Snapshot date, and HEAD" \
	"AGENT_SHELL_VERSION=0.3.1 AGENT_SHELL_DOCKER_VERSION=1.2.0 SNAPSHOT_DATE=$(date -u +%Y%m%d) GIT_SHA=$sha" \
	"$(printf '%s\n' "$log" | sed -n 's/^bake .*| //p')"
check "bake writes into a fresh OCI layout directory" "fresh" "$(cat "$STUB_LOG.fresh" 2>/dev/null)"
check "the smoke test runs on the image in the OCI layout bake wrote" \
	"smoke-test --oci-layout $(cat "$STUB_LOG.layouts")/agent-shell-docker agent-shell-docker | index=\"$(digest agent-shell-docker)\"" \
	"$(printf '%s\n' "$log" | grep '^smoke-test ')"
check "without --push nothing is pushed and nobody logs in" "" "$(calls login)$(calls imagetools)"
check "the OCI layouts are removed afterwards" "no" "$([ -e "$(cat "$STUB_LOG.layouts")" ] && echo yes || echo no)"

scratch push
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push agent-shell agent-shell-docker
unset DOCKERHUB_TOKEN
check "--push publishes after the smoke tests pass" "0" "$status"
check "--push logs in to Docker Hub as dunearchitect with the token on stdin" \
	"login login --username dunearchitect --password-stdin password=s3cret" \
	"$(printf '%s\n' "$log" | grep '^login ' | sed 's/| config=[^ ]* / /')"
config=$(printf '%s\n' "$log" | sed -n 's/^login .*config=\([^ ]*\) .*/\1/p')
check "the login goes to a throwaway docker config, not the agent's" \
	"yes" \
	"$(case $config in ("$work"/* | "${TMPDIR:-/tmp}"/*) [ "$config" != "${DOCKER_CONFIG:-$HOME/.docker}" ] && echo yes ;; esac)"
check "the throwaway docker config is removed afterwards" "no" "$([ -e "$config" ] && echo yes || echo no)"
layouts=$(cat "$STUB_LOG.layouts")
check "each smoke-tested OCI layout is pushed by digest under every tag bake gives it" \
	"imagetools buildx imagetools create --tag dunearchitect/pi-box:agent-shell --tag dunearchitect/pi-box:agent-shell_0.3.1 --tag dunearchitect/pi-box:agent-shell_0.3.1_$(date -u +%Y%m%d) oci-layout://$layouts/agent-shell@$(digest agent-shell)
imagetools buildx imagetools create --tag dunearchitect/pi-box:agent-shell-docker --tag dunearchitect/pi-box:agent-shell-docker_1.2.0 --tag dunearchitect/pi-box:agent-shell-docker_1.2.0_$(date -u +%Y%m%d) oci-layout://$layouts/agent-shell-docker@$(digest agent-shell-docker)" \
	"$(calls imagetools)"
check "pushes use the logged-in config" \
	"$config $config" \
	"$(printf '%s\n' "$log" | sed -n 's/^imagetools .*config=\([^ ]*\).*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
check "pushes use the logged-in config's default builder, not the build's" \
	"builder= builder=" \
	"$(printf '%s\n' "$log" | grep -o '^imagetools .*builder=.*' | sed 's/.* builder=/builder=/' | tr '\n' ' ' | sed 's/ $//')"
check "the build never sees the push token" "" "$(cat "$STUB_LOG.token" 2>/dev/null)"
check "every smoke test runs before the first push" \
	"smoke-test smoke-test imagetools imagetools" \
	"$(printf '%s\n' "$log" | awk '/^(smoke-test|imagetools) / { print $1 }' | tr '\n' ' ' | sed 's/ $//')"

scratch smoke_fails
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
STUB_SMOKE_FAIL=agent-shell-docker
export STUB_SMOKE_FAIL
publish --push agent-shell agent-shell-docker
unset DOCKERHUB_TOKEN STUB_SMOKE_FAIL
check "a failed smoke test exits non-zero and pushes nothing" "1::" "$status:$(calls login):$(calls imagetools)"
check "the other targets are still smoke tested" "2" "$(calls smoke-test | grep -c .)"

scratch bake_fails
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
STUB_BAKE_FAIL=1
export STUB_BAKE_FAIL
publish --push agent-shell
unset DOCKERHUB_TOKEN STUB_BAKE_FAIL
check "a failed build exits non-zero, smoke tests and pushes nothing" "1:::" "$status:$(calls smoke-test):$(calls login):$(calls imagetools)"

scratch push_fails
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
STUB_PUSH_FAIL=1
export STUB_PUSH_FAIL
publish --push agent-shell
unset DOCKERHUB_TOKEN STUB_PUSH_FAIL
check "a failed push exits non-zero" "1" "$status"

scratch no_token
publish --push agent-shell
check "--push without DOCKERHUB_TOKEN exits non-zero before building" "1:" "$status:$(calls bake)"
check "the missing token is named" "yes" "$(printf '%s' "$out" | grep -q DOCKERHUB_TOKEN && echo yes)"

scratch dirty
echo 'RUN true' >>agent-shell/Dockerfile
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push agent-shell
unset DOCKERHUB_TOKEN
check "--push from a dirty working tree exits non-zero before building" "1:" "$status:$(calls bake)"
publish agent-shell
check "a dirty working tree may still be built and smoke tested without --push" "0:1" "$status:$(calls smoke-test | grep -c .)"

scratch released
STUB_BASE=abc123
STUB_SET='agent-shell agent-shell-docker'
export STUB_BASE STUB_SET
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push --released
unset DOCKERHUB_TOKEN STUB_SET
check "--released runs the backstop, then publishes the publish set since the base" \
	"0:changeset check abc123|publish-set abc123|bake buildx bake --pull agent-shell agent-shell-docker|smoke-test --oci-layout|smoke-test --oci-layout|imagetools buildx imagetools create|imagetools buildx imagetools create" \
	"$status:$(printf '%s\n' "$log" | grep -v -e '^login ' -e '^inspect ' -e '^builder ' | sed 's/ *|.*//' | grep -v '^publish-base' | awk '$1 == "smoke-test" { print $1, $2; next } $1 == "imagetools" { print $1, $2, $3, $4; next } { print }' | sed 's/ *$//' | paste -sd '|' -)"
check "--released asks bin/publish-base for the base" "1" "$(calls publish-base | grep -c .)"

scratch backstop_fails
STUB_BASE=abc123
STUB_BACKSTOP_FAIL='changeset: agent-shell changed since abc123 but its VERSION 0.3.1 is not above the base'\''s 0.3.1; if its Release is not cut yet, add a changeset in agent-shell/.changeset/ and run bin/changeset release; if it is, drop the release commit, rebase onto main, and re-run bin/changeset release'
STUB_SET=agent-shell
export STUB_BASE STUB_BACKSTOP_FAIL STUB_SET
publish --released
unset STUB_BACKSTOP_FAIL STUB_SET
check "a failed backstop exits non-zero and builds nothing" "1::" "$status:$(calls publish-set):$(calls bake)"
check "a failed backstop shows the backstop's message" \
	"yes" \
	"$(printf '%s\n' "$out" | grep -qxF 'changeset: agent-shell changed since abc123 but its VERSION 0.3.1 is not above the base'\''s 0.3.1; if its Release is not cut yet, add a changeset in agent-shell/.changeset/ and run bin/changeset release; if it is, drop the release commit, rebase onto main, and re-run bin/changeset release' && echo yes)"

scratch nothing_released
STUB_BASE=abc123
export STUB_BASE
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push --released
unset DOCKERHUB_TOKEN
check "an empty publish set exits 0 without building" "0::" "$status:$(calls bake):$(calls login)"

scratch nightly
STUB_BASE=def456
STUB_CHANGED=agent-shell-docker
export STUB_BASE STUB_CHANGED
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push --nightly
unset DOCKERHUB_TOKEN STUB_CHANGED
layouts=$(cat "$STUB_LOG.layouts")
check "--nightly runs the backstop against bin/publish-base before building" \
	"publish-base|changeset check def456|bake buildx bake --pull --no-cache" \
	"$(printf '%s\n' "$log" | grep -e '^publish-base' -e '^changeset ' -e '^bake ' | sed 's/ *|.*//; s/ *$//' | paste -sd '|' -)"
check "--nightly bakes every target once, pulling and without the cache" \
	"0:bake buildx bake --pull --no-cache" \
	"$status:$(calls bake)"
check "--nightly compares the OCI layouts it built" \
	"upstream-changed --candidate $layouts | layouts=agent-shell agent-shell-docker " \
	"$(printf '%s\n' "$log" | grep '^upstream-changed ')"
check "--nightly smoke tests and pushes only the changed targets, from the compared layouts" \
	"smoke-test --oci-layout $layouts/agent-shell-docker agent-shell-docker
imagetools buildx imagetools create --tag dunearchitect/pi-box:agent-shell-docker --tag dunearchitect/pi-box:agent-shell-docker_1.2.0 --tag dunearchitect/pi-box:agent-shell-docker_1.2.0_$(date -u +%Y%m%d) oci-layout://$layouts/agent-shell-docker@$(digest agent-shell-docker)" \
	"$(printf '%s\n' "$log" | grep -e '^smoke-test ' -e '^imagetools ' | sed 's/ *|.*//')"

scratch nightly_backstop_fails
STUB_BASE=def456
STUB_BACKSTOP_FAIL='changeset: agent-shell has pending changesets; run bin/changeset release before merging'
STUB_CHANGED=agent-shell
export STUB_BASE STUB_BACKSTOP_FAIL STUB_CHANGED
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push --nightly
unset DOCKERHUB_TOKEN STUB_BACKSTOP_FAIL STUB_CHANGED
check "a Nightly rebuild whose backstop fails exits non-zero and builds and pushes nothing" \
	"1::::" \
	"$status:$(calls bake):$(calls smoke-test):$(calls login):$(calls imagetools)"
check "a Nightly rebuild whose backstop fails shows the backstop's message" \
	"yes" \
	"$(printf '%s\n' "$err" | grep -qxF 'changeset: agent-shell has pending changesets; run bin/changeset release before merging' && echo yes)"

scratch snapshot_exists
today=$(date -u +%Y%m%d)
STUB_PUBLISHED="dunearchitect/pi-box:agent-shell_0.3.1_$today"
export STUB_PUBLISHED
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push agent-shell agent-shell-docker
unset DOCKERHUB_TOKEN STUB_PUBLISHED
layouts=$(cat "$STUB_LOG.layouts")
check "an existing Snapshot tag is never overwritten, the mutable tags are still pushed" \
	"0:imagetools buildx imagetools create --tag dunearchitect/pi-box:agent-shell --tag dunearchitect/pi-box:agent-shell_0.3.1 oci-layout://$layouts/agent-shell@$(digest agent-shell)
imagetools buildx imagetools create --tag dunearchitect/pi-box:agent-shell-docker --tag dunearchitect/pi-box:agent-shell-docker_1.2.0 --tag dunearchitect/pi-box:agent-shell-docker_1.2.0_$today oci-layout://$layouts/agent-shell-docker@$(digest agent-shell-docker)" \
	"$status:$(calls imagetools)"
check "the skipped Snapshot tag is reported on stderr" \
	"publish: Snapshot tag dunearchitect/pi-box:agent-shell_0.3.1_$today already exists; not overwriting it" \
	"$(printf '%s\n' "$err" | grep 'Snapshot tag')"
check "the Snapshot tag is looked up with the logged-in config" \
	"yes" \
	"$(printf '%s\n' "$log" | grep '^inspect ' | grep -qv 'config=$' && echo yes)"

scratch snapshot_lookup_fails
STUB_INSPECT_FAIL=1
export STUB_INSPECT_FAIL
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push agent-shell
unset DOCKERHUB_TOKEN STUB_INSPECT_FAIL
check "a failed Snapshot tag lookup exits non-zero and pushes nothing" "1:" "$status:$(calls imagetools)"

scratch nightly_unchanged
DOCKERHUB_TOKEN=s3cret
export DOCKERHUB_TOKEN
publish --push --nightly
unset DOCKERHUB_TOKEN
check "a night without upstream changes exits 0 and smoke tests and pushes nothing" "0:::" "$status:$(calls smoke-test):$(calls login):$(calls imagetools)"

scratch builder_missing
publish agent-shell
check "without BUILDX_BUILDER a docker-container builder named pi-box is created for the OCI layout export" \
	"0:builder inspect pi-box|builder create --name pi-box --driver docker-container" \
	"$status:$(calls builder | paste -sd '|' -)"
check "bake runs on the pi-box builder" "pi-box" "$(cat "$STUB_LOG.builder")"

scratch builder_exists
STUB_BUILDERS=pi-box
export STUB_BUILDERS
publish agent-shell
unset STUB_BUILDERS
check "an existing pi-box builder is reused, not created again" \
	"0:builder inspect pi-box:pi-box" \
	"$status:$(calls builder):$(cat "$STUB_LOG.builder")"

scratch builder_given
BUILDX_BUILDER=mine
export BUILDX_BUILDER
publish agent-shell
unset BUILDX_BUILDER
check "a builder the caller chose with BUILDX_BUILDER is used as is" \
	"0::mine" \
	"$status:$(calls builder):$(cat "$STUB_LOG.builder")"

scratch usage
publish
check "no targets and no mode is a usage error" "2:" "$status:$log"
publish --nightly agent-shell
check "targets with --nightly are a usage error" "2:" "$status:$log"
publish --released --nightly
check "--released with --nightly is a usage error" "2:" "$status:$log"

[ "$failures" -eq 0 ]
