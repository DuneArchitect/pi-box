#!/bin/sh
set -u

cd "$(dirname "$0")/.." || exit 1
. test/lib/helpers.sh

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
'{{json .Image}}') cat "\$dir/image.json" ;;
*) printf 'fake docker: unsupported --format %s\n' "\$format" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/docker"

setup() {
	scratch "$1"
	script="$repo/bin/publish-base"
	first=$(git rev-parse HEAD)
	registry="$work/$1.registry"
	mkdir -p "$registry"
}

change() {
	echo "$1" >>agent-shell/Dockerfile
	commit "$1"
	git rev-parse HEAD
}

image_dir() {
	printf '%s/%s' "$registry" "$(printf 'dunearchitect/pi-box:%s' "$1" | tr -c 'A-Za-z0-9._-' '_')"
}

published() {
	mkdir -p "$(image_dir "$1")"
	jq -n --arg revision "$2" '
		def config($arch): {architecture: $arch, os: "linux", config: {User: "agent", Labels: (if $revision == "" then {} else {"org.opencontainers.image.revision": $revision} end)}};
		{"linux/amd64": config("amd64"), "linux/arm64": config("arm64")}
	' >"$(image_dir "$1")/image.json"
}

published_single_platform() {
	mkdir -p "$(image_dir "$1")"
	jq -n --arg revision "$2" '{architecture: "amd64", os: "linux", config: {Labels: {"org.opencontainers.image.revision": $revision}}}' \
		>"$(image_dir "$1")/image.json"
}

base() {
	PATH="$work/bin:$PATH" FAKE_REGISTRY="$registry" "$script" 2>"$registry/stderr"
}

setup newest
older=$(change older)
newer=$(change newer)
change head >/dev/null
published agent-shell "$older"
published agent-shell-docker "$newer"
out=$(base)
check "the base is the newest commit a published image was built from" "0:$newer" "$?:$out"

setup single_platform
c1=$(change c1)
change head >/dev/null
published_single_platform agent-shell "$c1"
out=$(base)
check "a single-platform published image gives its revision too" "0:$c1" "$?:$out"

setup unpublished
c1=$(change c1)
change head >/dev/null
published agent-shell "$c1"
out=$(base)
check "an image that is not published yet is ignored" "0:$c1" "$?:$out"

setup unlabelled
c1=$(change c1)
change head >/dev/null
published agent-shell "$c1"
published agent-shell-docker ""
out=$(base)
check "a published image without a revision label is ignored" "0:$c1" "$?:$out"

setup head_published
head=$(change head)
published agent-shell "$head"
published agent-shell-docker "$head"
out=$(base)
check "a build of HEAD itself makes HEAD the base" "0:$head" "$?:$out"

setup nothing_published
change c1 >/dev/null
change head >/dev/null
out=$(base)
check "with nothing published the base is the root commit" "0:$first" "$?:$out"

setup outside_history
c1=$(change c1)
git checkout -q -b feature
branch=$(change 'hand build on a branch')
git checkout -q main
change head >/dev/null
published agent-shell "$c1"
published agent-shell-docker "$branch"
out=$(base)
check "a revision outside HEAD's history is ignored" "0:$c1" "$?:$out"
check "an ignored revision is reported on stderr" \
	"yes" \
	"$(grep -q "agent-shell-docker.*$branch" "$registry/stderr" && echo yes)"

setup unknown_revision
c1=$(change c1)
change head >/dev/null
published agent-shell "$c1"
published agent-shell-docker 0123456789abcdef0123456789abcdef01234567
out=$(base)
check "a revision that is not a known commit is ignored" "0:$c1" "$?:$out"

setup registry_unavailable
c1=$(change c1)
published agent-shell "$c1"
published agent-shell-docker "$c1"
printf 'ERROR: failed to do request: Head "https://registry-1.docker.io/v2/dunearchitect/pi-box/manifests/agent-shell-docker": dial tcp: i/o timeout\n' \
	>"$(image_dir agent-shell-docker)/error"
out=$(base)
check "a registry failure exits non-zero instead of guessing" "1:" "$?:$out"

setup subdir
c1=$(change c1)
change head >/dev/null
published agent-shell "$c1"
out=$(cd agent-shell && PATH="$work/bin:$PATH" FAKE_REGISTRY="$registry" "$script" 2>/dev/null)
check "runs from a subdirectory" "0:$c1" "$?:$out"

"$script" extra >/dev/null 2>&1
check "arguments are a usage error" "2" "$?"

[ "$failures" -eq 0 ]
