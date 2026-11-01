#!/bin/sh

layout_digest() {
	jq -er '[.manifests[].digest] | unique | if length == 1 then .[0] else error("expected one image, found \(length)") end' "$1/index.json"
}

bake_targets() {
	printf '%s\n' "$1" | jq -r '.target | keys[]'
}

bake_context() {
	printf '%s\n' "$1" | jq -er --arg t "$2" '.target[$t].context'
}

floating_tag() {
	printf '%s\n' "$1" | jq -er --arg t "$2" '.target[$t].tags // [] | map(select(endswith(":" + $t))) | first'
}

with_targets_built_on() {
	printf '%s\n' "$1" | jq -r --arg targets "$2" '
		.target as $t
		| def bases($n): [$t[$n].contexts // {} | .[] | select(startswith("target:")) | ltrimstr("target:")];
		def with_built_on:
			. as $s
			| [$t | keys[] | select((IN($s[]) | not) and any(bases(.)[]; IN($s[])))]
			| if length == 0 then $s else $s + . | with_built_on end;
		[$targets | splits("\\s+") | select(. != "")] | with_built_on | sort[]
	'
}

inspect_image() {
	if (
		stderr=$1
		shift
		docker buildx imagetools inspect "$@" 2>"$stderr"
	); then
		return 0
	fi
	if grep -q 'not found' "$1"; then
		return 1
	fi
	return 2
}
