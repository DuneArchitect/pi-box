#!/bin/sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/lint-test.XXXXXX")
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

mkdir -p "$work/stubs"
cat >"$work/stubs/shellcheck" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" >"$STUB_LOG"
[ -z "${STUB_SHELLCHECK_FAIL:-}" ]
EOF
chmod +x "$work/stubs/shellcheck"

repo=$work/repo
mkdir -p "$repo/bin" "$repo/test/lib" "$repo/docs" "$repo/untracked"
cd "$repo" || exit 1
git init -q -b main
printf '#!/bin/sh\necho\n' >bin/tool
printf '#!/usr/bin/env bash\necho\n' >bin/bash-tool
printf '#!/bin/dash -e\necho\n' >bin/dash-tool
printf '#!/usr/bin/env python3\nprint()\n' >bin/python-tool
printf '#!/bin/shell-like\n' >bin/not-sh
printf 'echo\n' >test/lib/helpers.sh
printf '# notes\n' >docs/notes.md
printf 'name with space\n' >'docs/a file'
printf '#!/bin/sh\n' >untracked/script
git add bin test docs
git commit -q -m init
STUB_LOG=$work/shellcheck.log
export STUB_LOG

PATH="$work/stubs:$PATH" "$root/bin/lint" >/dev/null 2>&1
check "shellcheck gets every tracked *.sh file and sh, bash, dash, or ksh script, and nothing else" \
	"0:--|bin/bash-tool|bin/dash-tool|bin/tool|test/lib/helpers.sh" \
	"$?:$(paste -sd '|' - <"$STUB_LOG")"

out=$(cd docs && PATH="$work/stubs:$PATH" "$root/bin/lint" 2>&1)
check "runs from a subdirectory" "0:" "$?:$out"

STUB_SHELLCHECK_FAIL=1 PATH="$work/stubs:$PATH" "$root/bin/lint" >/dev/null 2>&1
check "a shellcheck finding exits non-zero" "1" "$?"

"$root/bin/lint" extra >/dev/null 2>&1
check "arguments are a usage error" "2" "$?"

[ "$failures" -eq 0 ]
