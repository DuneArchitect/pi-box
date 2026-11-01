#!/bin/sh
set -u

cd "$(dirname "$0")/.." || exit 1
. test/lib/helpers.sh
script="$root/bin/prune-snapshots"

fake_hub() {
	dir="$work/$1"
	shift
	mkdir -p "$dir/v2/namespaces/dunearchitect/repositories/pi-box"
	printf '%s\n' "$@" | jq -R . | jq -s '{count: length, next: null, previous: null, results: map({name: .})}' \
		>"$dir/v2/namespaces/dunearchitect/repositories/pi-box/tags"
	printf 'file://%s' "$dir"
}

api=$(fake_hub boundary agent-shell_0.1.0_20261018 agent-shell_0.1.0_20261017)
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20261101)
check "15 days old is pruned, 14 days old is kept" "agent-shell_0.1.0_20261017" "$out"

api=$(fake_hub non_snapshot \
	agent-shell agent-shell_0.1.0 agent-shell-docker_1.2.3 latest \
	agent-shell_0.1.0_20200101-rc agent-shell_0.1.0_2020010 agent-shell_0.1.0_202001011 \
	agent-shell_0.1_20200101 agent-shell_01.0.0_20200101 Agent-Shell_0.1.0_20200101 \
	_0.1.0_20200101 agent-shell_0.1.0_20200101_extra agent-shell-docker_10.20.30_20200101)
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20261101)
check "mutable and non-snapshot tags are never selected" "agent-shell-docker_10.20.30_20200101" "$out"

api=$(fake_hub malformed \
	agent-shell_0.1.0_20251301 agent-shell_0.1.0_20251000 agent-shell_0.1.0_20250230 \
	agent-shell_0.1.0_20250229 agent-shell_0.1.0_20250431 agent-shell_0.1.0_20250100 \
	agent-shell_0.1.0_20240229)
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20261101)
check "malformed dates are ignored, a real leap day is not" "agent-shell_0.1.0_20240229" "$out"

api=$(fake_hub year_boundary agent-shell_0.1.0_20251231 agent-shell_0.1.0_20260101 agent-shell_0.1.0_20260201)
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20260115)
check "age is counted in calendar days across a year boundary, future dates are kept" "agent-shell_0.1.0_20251231" "$out"

api=$(fake_hub leap_boundary agent-shell_0.1.0_20240214 agent-shell_0.1.0_20240215)
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20240229)
check "age is counted across a leap day" "agent-shell_0.1.0_20240214" "$out"

api=$(fake_hub paged agent-shell_0.1.0_20200101)
tags_file="${api#file://}/v2/namespaces/dunearchitect/repositories/pi-box/tags"
jq -n '{next: null, results: [{name: "agent-shell_0.1.0_20200102"}, {name: "agent-shell_0.1.0_20261101"}]}' >"$tags_file.2"
jq --arg next "$api/v2/namespaces/dunearchitect/repositories/pi-box/tags.2?page=2" '.next = $next' "$tags_file" >"$tags_file.1"
mv "$tags_file.1" "$tags_file"
out=$(DOCKERHUB_API=$api "$script" --dry-run --today 20261101)
check "every page of tags is considered" "agent-shell_0.1.0_20200101
agent-shell_0.1.0_20200102" "$out"

DOCKERHUB_API="file://$work/missing" "$script" --dry-run --today 20261101 >/dev/null 2>&1
check "an unreachable API exits non-zero" "1" "$?"

api=$(fake_hub not_json agent-shell_0.1.0_20200101)
printf '<html>Bad Gateway</html>\n' >"${api#file://}/v2/namespaces/dunearchitect/repositories/pi-box/tags"
DOCKERHUB_API=$api "$script" --dry-run --today 20261101 >/dev/null 2>&1
check "a non-JSON API response exits non-zero" "1" "$?"

api=$(fake_hub no_token agent-shell_0.1.0_20200101)
out=$(DOCKERHUB_TOKEN='' DOCKERHUB_API=$api "$script" --today 20261101 2>/dev/null)
check "deleting without DOCKERHUB_TOKEN exits non-zero and deletes nothing" "1:" "$?:$out"

DOCKERHUB_API=$api "$script" --dry-run --today 20261131 >/dev/null 2>&1
check "an invalid --today exits non-zero" "2" "$?"

[ "$failures" -eq 0 ]
