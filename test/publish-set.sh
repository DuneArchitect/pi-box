#!/bin/sh
set -u

cd "$(dirname "$0")/.." || exit 1
. test/lib/helpers.sh

setup() {
	scratch "$1"
	script="$repo/bin/publish-set"
	base=$(git rev-parse HEAD)
}

setup base_released
echo 'RUN true' >>agent-shell/Dockerfile
echo 0.2.0 >agent-shell/VERSION
commit 'Release agent-shell 0.2.0'
check "a released Base image publishes with its descendants" \
	"agent-shell
agent-shell-docker" \
	"$("$script" "$base")"

setup leaf_released
echo 'RUN true' >>agent-shell-docker/Dockerfile
echo 0.1.1 >agent-shell-docker/VERSION
commit 'Release agent-shell-docker 0.1.1'
check "a released leaf image publishes alone" "agent-shell-docker" "$("$script" "$base")"

setup doc_only
echo '## 0.1.1' >agent-shell-docker/CHANGELOG.md
echo 0.1.1 >agent-shell-docker/VERSION
commit 'Release agent-shell-docker 0.1.1'
check "a doc-only Release still publishes that image" "agent-shell-docker" "$("$script" "$base")"

setup nothing
echo 'RUN true' >>agent-shell/Dockerfile
echo '# notes' >agent-shell/NOTES.md
commit 'edit without Release'
out=$("$script" "$base")
check "no VERSION change publishes nothing" "0:" "$?:$out"

setup range
echo 0.1.1 >agent-shell-docker/VERSION
commit 'Release agent-shell-docker 0.1.1'
echo 'RUN true' >>agent-shell/Dockerfile
commit 'edit'
echo 0.2.0 >agent-shell/VERSION
commit 'Release agent-shell 0.2.0'
check "every Release in the pushed range is published once" \
	"agent-shell
agent-shell-docker" \
	"$("$script" "$base")"

setup outside_range
echo 0.2.0 >agent-shell/VERSION
commit 'Release agent-shell 0.2.0'
prev=$(git rev-parse HEAD)
echo 0.1.1 >agent-shell-docker/VERSION
commit 'Release agent-shell-docker 0.1.1'
check "Releases before the base are not republished" "agent-shell-docker" "$("$script" "$prev")"

setup untargeted
mkdir -p pi-sbx
echo 0.1.0 >pi-sbx/VERSION
commit 'version pi-sbx'
out=$("$script" "$base" 2>&1)
check "a VERSION change with no bake target fails loudly" \
	"1:publish-set: pi-sbx/VERSION changed but no bake target builds pi-sbx" "$?:$out"

setup removed
git rm -q -r agent-shell-docker
commit 'remove agent-shell-docker'
out=$("$script" "$base")
check "a removed image publishes nothing" "0:" "$?:$out"

setup subdir
echo 0.2.0 >agent-shell/VERSION
commit 'Release agent-shell 0.2.0'
check "runs from a subdirectory" \
	"agent-shell
agent-shell-docker" \
	"$(cd agent-shell && "$script" "$base")"

setup grandchild
mkdir -p agent-shell-extra
echo 'FROM dunearchitect/pi-box:agent-shell-docker' >agent-shell-extra/Dockerfile
cat >>docker-bake.hcl <<'EOF'

target "agent-shell-extra" {
  context = "agent-shell-extra"
  contexts = {
    "dunearchitect/pi-box:agent-shell-docker" = "target:agent-shell-docker"
  }
}

group "default" {
  targets = ["agent-shell", "agent-shell-docker", "agent-shell-extra"]
}
EOF
commit 'add grandchild'
base=$(git rev-parse HEAD)
echo 0.2.0 >agent-shell/VERSION
commit 'Release agent-shell 0.2.0'
check "descendants come from the bake graph, transitively" \
	"agent-shell
agent-shell-docker
agent-shell-extra" \
	"$("$script" "$base")"

setup bad_base
out=$("$script" nope 2>&1)
check "an unknown base fails" "1:publish-set: unknown base: nope" "$?:$out"
"$script" >/dev/null 2>&1
check "a missing base is a usage error" "2" "$?"

[ "$failures" -eq 0 ]
