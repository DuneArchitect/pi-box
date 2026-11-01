#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
pipeline="$root/.buildkite/pipeline.yml"
work=$(mktemp -d "${TMPDIR:-/tmp}/pipeline-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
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

json=$(ruby -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(File.read(ARGV[0])))' "$pipeline") || {
	echo "FAIL .buildkite/pipeline.yml is not valid YAML"
	exit 1
}

steps() {
	printf '%s' "$json" | jq -r "$@"
}

check "the pipeline has a publish step and a prune step" \
	"publish prune" \
	"$(steps '[.steps[].key] | join(" ")')"

check "every step runs only for pushes to main and the schedule, never for PRs" \
	"publish:true prune:true" \
	"$(steps '[.steps[] | "\(.key):\(.if | test("build\\.branch == \"main\"") and test("build\\.pull_request\\.id == null") and (test("build\\.source == \"(webhook|schedule)\"")) and (test("build\\.source == \"(ui|api|trigger_job)\"") | not))"] | join(" ")')"

check "prune runs only on the schedule" \
	"yes" \
	"$(steps '.steps[] | select(.key == "prune") | .if' | grep -q 'build.source == "schedule"' &&
		! steps '.steps[] | select(.key == "prune") | .if' | grep -q webhook && echo yes)"

check "each secret is referenced in exactly one step" \
	"DOCKERHUB_DELETE_TOKEN:1 DOCKERHUB_PUSH_TOKEN:1" \
	"$(steps '[.steps[] | .secrets // {} | .[]] | group_by(.) | map("\(.[0]):\(length)") | join(" ")')"

for secret in DOCKERHUB_PUSH_TOKEN DOCKERHUB_DELETE_TOKEN; do
	check "$secret appears nowhere else in the pipeline" "1" "$(grep -c "$secret" "$pipeline")"
done

check "the push token goes only to the publish step and the delete token only to prune, as DOCKERHUB_TOKEN" \
	"publish:DOCKERHUB_TOKEN=DOCKERHUB_PUSH_TOKEN prune:DOCKERHUB_TOKEN=DOCKERHUB_DELETE_TOKEN" \
	"$(steps '[.steps[] | "\(.key):\(.secrets | to_entries | map("\(.key)=\(.value)") | join(","))"] | join(" ")')"

check "there are no pipeline-level env or secrets" "null null" "$(steps '"\(.env) \(.secrets)"')"

check "no step sets env" "" "$(steps '[.steps[] | select(has("env")) | .key] | join(" ")')"

mkdir -p "$work/bin"
cat >"$work/bin/publish" <<'EOF'
#!/bin/sh
echo "bin/publish $*"
EOF
cat >"$work/bin/prune-snapshots" <<'EOF'
#!/bin/sh
echo "bin/prune-snapshots $*"
EOF
chmod +x "$work/bin/"*

run_step() {
	steps --arg key "$1" '.steps[] | select(.key == $key) | .command' | sed 's/\$\$/$/g' >"$work/$1.sh"
	(cd "$work" && BUILDKITE_SOURCE=$2 sh "$work/$1.sh")
}

check "a push to main runs the backstop and publishes the released images" \
	"bin/publish --push --released" \
	"$(run_step publish webhook)"
check "the schedule runs the Nightly rebuild" \
	"bin/publish --push --nightly" \
	"$(run_step publish schedule)"
check "prune deletes old Snapshot tags" \
	"bin/prune-snapshots " \
	"$(run_step prune schedule)"

check "prune waits for publish and runs even when publish failed or published nothing" \
	"publish:true" \
	"$(steps '.steps[] | select(.key == "prune") | "\(.depends_on):\(.allow_dependency_failure)"')"

check "every step that touches Docker Hub runs one at a time" \
	"publish:1:pi-box/docker-hub prune:1:pi-box/docker-hub" \
	"$(steps '[.steps[] | "\(.key):\(.concurrency):\(.concurrency_group)"] | join(" ")')"

check "every step has a timeout" "true" "$(steps '[.steps[] | .timeout_in_minutes | type == "number"] | all')"

check "email goes out on failure only" \
	'${PI_BOX_FAILURE_EMAIL?}:build.state == "failed"' \
	"$(steps '[.notify[] | "\(.email):\(.if)"] | join(" ")')"

if command -v buildkite-agent >/dev/null 2>&1; then
	out=$(cd "$root" && PI_BOX_FAILURE_EMAIL=ci@example.com buildkite-agent pipeline upload --dry-run --reject-parse-warnings .buildkite/pipeline.yml 2>&1)
	check "buildkite-agent pipeline upload --dry-run accepts the pipeline" "0" "$?"
	[ "$failures" -eq 0 ] || printf '%s\n' "$out"
else
	echo "skip buildkite-agent pipeline upload --dry-run: buildkite-agent is not installed"
fi

[ "$failures" -eq 0 ]
