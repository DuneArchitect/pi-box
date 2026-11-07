bats_require_minimum_version 1.5.0
bats_load_library bats-support
bats_load_library bats-assert

PROJECT_ROOT=$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME="bin/release tests"
export GIT_AUTHOR_EMAIL=tests@pi-box.invalid
export GIT_COMMITTER_NAME="bin/release tests"
export GIT_COMMITTER_EMAIL=tests@pi-box.invalid

release() {
  "$repo/bin/release" "$@"
}

init_fixture_repo() {
  GIT_CEILING_DIRECTORIES=$(cd "$repo/.." && pwd -P)
  export GIT_CEILING_DIRECTORIES
  git -C "$repo" init -q -b main --template=
  commit_all "Fixture"
}

make_synthetic_repo() {
  repo=$(cd "$BATS_TEST_TMPDIR" && pwd -P)/repo
  mkdir -p "$repo/bin"
  cp "$PROJECT_ROOT/bin/release" "$repo/bin/release"
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  init_fixture_repo
  git -C "$repo" switch -q -c feature
  cd "$repo"
}

make_head_repo() {
  repo=$(cd "$1" && pwd -P)/repo
  mkdir -p "$repo"
  local files=() path
  while IFS= read -r -d '' path; do
    [[ -e $PROJECT_ROOT/$path || -L $PROJECT_ROOT/$path ]] && files+=("$path")
  done < <(git -C "$PROJECT_ROOT" ls-files -z --cached --others --exclude-standard)
  tar -C "$PROJECT_ROOT" --no-recursion -cf - "${files[@]}" | tar -x -C "$repo"
  rm -rf "$repo"/*/.changeset
  init_fixture_repo
  export repo
  cd "$repo"
}

write_version() {
  mkdir -p "$repo/$1"
  printf '%s\n' "$2" > "$repo/$1/VERSION"
}

write_changeset() {
  mkdir -p "$repo/$1/.changeset"
  printf '%s\n' "$3" > "$repo/$1/.changeset/$2"
}

commit_all() {
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "$1"
}

head_commit() {
  git -C "$repo" rev-parse HEAD
}

repo_state() {
  git -C "$repo" rev-parse HEAD
  git -C "$repo" status --porcelain --untracked-files=all
  git -C "$repo" diff HEAD
}

images_in() {
  local version_file image
  for version_file in "$1"/*/VERSION; do
    image=${version_file%/VERSION}
    printf '%s\n' "${image##*/}"
  done
}

assert_stderr_contains() {
  [[ $stderr == *"$1"* ]] || fail "expected stderr to contain: $1
stderr: $stderr"
}

assert_no_stderr() {
  [[ -z $stderr ]] || fail "expected no stderr
stderr: $stderr"
}

assert_no_changesets() {
  local files=("$repo/$1"/.changeset/*)
  [[ ! -e ${files[0]} ]] || fail "expected no changesets in $1, found: ${files[*]}"
}
