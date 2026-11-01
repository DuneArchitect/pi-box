#!/bin/sh

root=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/$(basename "$0" .sh)-test.XXXXXX")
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

scratch() {
	repo="$work/$1"
	mkdir -p "$repo/agent-shell" "$repo/agent-shell-docker"
	cd "$repo" || exit 1
	git init -q -b main
	git config user.email test@example.com
	git config user.name test
	cp "$root/docker-bake.hcl" .
	cp -R "$root/bin" .
	echo 'FROM scratch' >agent-shell/Dockerfile
	echo "${2:-0.1.0}" >agent-shell/VERSION
	echo 'FROM dunearchitect/pi-box:agent-shell' >agent-shell-docker/Dockerfile
	echo "${3:-0.1.0}" >agent-shell-docker/VERSION
	commit init
}

commit() {
	git add -A
	git commit -q -m "$1"
}
