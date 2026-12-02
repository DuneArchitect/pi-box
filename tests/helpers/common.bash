bats_require_minimum_version 1.5.0
bats_load_library bats-support
bats_load_library bats-assert

# subshell navigate to repo root (two levels above this helper) and print path
PROJECT_ROOT=$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)

# Isolate git from the user's and system's config, so fixture commits behave
# the same on every machine
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1
# Fixed identity so `git commit` works without a configured user
export GIT_AUTHOR_NAME="bin/release tests"
export GIT_AUTHOR_EMAIL=tests@pi-box.invalid
export GIT_COMMITTER_NAME="bin/release tests"
export GIT_COMMITTER_EMAIL=tests@pi-box.invalid

# ..:: Run bin/release ::..
# Runs the fixture repo's copy of bin/release, so its $root is the fixture repo
# usage: release <command> [args...]
release() {
  "$repo/bin/release" "$@"
}

# ..:: Fixture Repos ::..
# Make $repo a git repo on main with all its files in one commit
# usage: init_fixture_repo
# reads: repo
init_fixture_repo() {
  # Stop git from searching above $repo, so it never finds the pi-box repo
  GIT_CEILING_DIRECTORIES=$(cd "$repo/.." && pwd -P)
  export GIT_CEILING_DIRECTORIES
  # --template= skips the default hooks and sample files
  git -C "$repo" init -q -b main --template=
  commit_all "Fixture"
}

# Build a small fixture repo with bin/release and two synthetic images,
# checked out on a feature branch
# usage: make_synthetic_repo
# sets: repo; changes the current directory to $repo
make_synthetic_repo() {
  repo=$(cd "$BATS_TEST_TMPDIR" && pwd -P)/repo
  mkdir -p "$repo/bin"
  cp "$PROJECT_ROOT/bin/release" "$repo/bin/release"
  write_version pibox-test-alpha 0.1.0
  write_version pibox-test-beta-tools 1.2.3
  init_fixture_repo
  add_fixture_origin
  cd "$repo"
}

# Clone $repo into a bare origin.git beside it and add that clone as $repo's origin remote
# usage: add_fixture_origin
# reads: repo
# sets: origin
add_fixture_origin() {
  origin=$(cd "$repo/.." && pwd -P)/origin.git
  git clone -q --bare "$repo" "$origin"
  git -C "$repo" remote add origin "$origin"
  git -C "$repo" fetch -q origin
}

# Copy the pi-box working tree (tracked and untracked changes,
# though not ignored files) into a fresh fixture repo with no
# pending changesets.
# usage: make_head_repo <parent-dir>
# sets: repo (exported); changes the current directory to $repo
make_head_repo() {
  repo=$(cd "$1" && pwd -P)/repo
  mkdir -p "$repo"
  local files=() path
  # Read NUL-separated paths, keeping only ones that still exist on disk
  # (ls-files --cached also lists deleted files that are not staged yet)
  while IFS= read -r -d '' path; do
    [[ -e $PROJECT_ROOT/$path || -L $PROJECT_ROOT/$path ]] && files+=("$path")
  done < <(git -C "$PROJECT_ROOT" ls-files -z --cached --others --exclude-standard)
  # Pipe through tar to copy only the listed files, keeping their paths and modes
  tar -C "$PROJECT_ROOT" --no-recursion -cf - "${files[@]}" | tar -x -C "$repo"
  # Remove copied changesets so the fixture starts with none pending
  rm -rf "$repo"/images/*/.changeset "$repo"/mixins/*/.changeset "$repo"/mixins/credentials/*/.changeset
  init_fixture_repo
  add_fixture_origin
  export repo
  cd "$repo"
}

# ..:: Fixture Files ::..
# Write an image's VERSION file, creating its images/<image> directory if needed
# usage: write_version <image> <X.Y.Z>
write_version() {
  mkdir -p "$repo/images/$1"
  printf '%s\n' "$2" > "$repo/images/$1/VERSION"
}

# Write a changeset file for an image
# usage: write_changeset <image> <filename> <body>
write_changeset() {
  mkdir -p "$repo/images/$1/.changeset"
  printf '%s\n' "$3" > "$repo/images/$1/.changeset/$2"
}

# Write docker-bake.hcl as the JSON the docker stub prints for it
# usage: write_bake <bake-json>
write_bake() {
  printf '%s\n' "$1" > "$repo/docker-bake.hcl"
}

# Edit the fixture's docker-bake.hcl JSON with a jq filter
# usage: edit_bake <jq-filter>
edit_bake() {
  jq "$1" "$repo/docker-bake.hcl" > "$repo/docker-bake.hcl.new"
  mv "$repo/docker-bake.hcl.new" "$repo/docker-bake.hcl"
}

# Stage every change in $repo and commit it
# usage: commit_all <message>
commit_all() {
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "$1"
}

# Stage every change in $repo, commit it, and push main to origin
# usage: commit_and_push <message>
commit_and_push() {
  commit_all "$1"
  git -C "$repo" push -q origin main
}

# Stage every change in $repo, commit it, and push HEAD to origin's main,
# so the release branch stays at origin/main as if each commit merged there
# usage: commit_and_push_to_main <message>
commit_and_push_to_main() {
  commit_all "$1"
  git -C "$repo" push -q origin HEAD:main
}

# ..:: Repo Inspection ::..
# usage: head_commit
# prints: $repo's HEAD commit SHA
head_commit() {
  git -C "$repo" rev-parse HEAD
}

# Snapshot of $repo; compare two snapshots to assert a command changed nothing
# usage: repo_state
# prints: HEAD SHA, porcelain status (including untracked files), and diff against HEAD
repo_state() {
  git -C "$repo" rev-parse HEAD
  git -C "$repo" status --porcelain --untracked-files=all
  git -C "$repo" diff HEAD
}

# list images, mirroring bin/release's images()
# usage: images_in <repo-dir>
# prints: image names, one per line
images_in() {
  pibox_images_in "$1"
  mixin_kits_in "$1"
}

# List the Base images and Workload Kits, which publish to dunearchitect/pi-box
# usage: pibox_images_in <repo-dir>
# prints: image names, one per line
pibox_images_in() {
  local version_file image
  for version_file in "$1"/images/*/VERSION; do
    [[ -e $version_file ]] || continue
    image=${version_file%/VERSION} # strip `/VERSION`, leaving the image dir
    printf '%s\n' "${image##*/}" # strip everything before the last slash, leaving the image name
  done
}

# List the Mixin Kits: mixins/<name> is <name>-mixin, mixins/credentials/<name> is creds-<name>-mixin
# usage: mixin_kits_in <repo-dir>
# prints: Mixin Kit image names in image-name order, one per line
mixin_kits_in() {
  local version_file name
  {
    for version_file in "$1"/mixins/*/VERSION; do
      [[ -e $version_file ]] || continue
      name=${version_file%/VERSION}
      printf '%s-mixin\n' "${name##*/}"
    done
    for version_file in "$1"/mixins/credentials/*/VERSION; do
      [[ -e $version_file ]] || continue
      name=${version_file%/VERSION}
      printf 'creds-%s-mixin\n' "${name##*/}"
    done
  } | LC_ALL=C sort
}

# Guard tests that loop over images or refute errors, so they cannot pass with no Mixin Kits
# usage: assert_mixin_kits_in <repo-dir>
# fails: unless creds-opencode-mixin and github-mixin are both Mixin Kits in the repo
assert_mixin_kits_in() {
  local kits image
  kits=$(mixin_kits_in "$1")
  for image in creds-opencode-mixin github-mixin; do
    [[ $'\n'$kits$'\n' == *$'\n'$image$'\n'* ]] \
      || fail "expected $image among the Mixin Kits in $1; found: ${kits:-none}"
  done
}

# usage: image_dir <image>
# prints: the image's directory relative to the repo root, e.g. mixins/credentials/opencode
image_dir() {
  local name
  case $1 in
    creds-*-mixin) name=${1#creds-}; printf 'mixins/credentials/%s\n' "${name%-mixin}" ;;
    *-mixin) printf 'mixins/%s\n' "${1%-mixin}" ;;
    *) printf 'images/%s\n' "$1" ;;
  esac
}

# usage: version_in <repo-dir> <image>
# prints: the image's VERSION
version_in() {
  printf '%s\n' "$(<"$1/$(image_dir "$2")/VERSION")"
}

# ..:: Assertions ::..
# These read $stderr, which bats sets only after `run --separate-stderr`
# usage: assert_stderr_contains <text>
# fails: if $stderr does not contain text
assert_stderr_contains() {
  [[ $stderr == *"$1"* ]] || fail "expected stderr to contain: $1
stderr: $stderr"
}

# usage: assert_error <code> [subject]
# fails: if $stderr has no "[<code>]" error from bin/release, or none for <subject> when given
assert_error() {
  local expected="[$1]${2:+ $2:}"
  [[ $stderr == *"$expected"* ]] || fail "expected error: $expected
stderr: $stderr"
}

# usage: refute_error <subject>
# fails: if $stderr has an error of any code for <subject> from bin/release
refute_error() {
  [[ $stderr != *"] $1:"* ]] || fail "expected no error for: $1
stderr: $stderr"
}

# usage: assert_no_stderr
# fails: if $stderr is not empty
assert_no_stderr() {
  [[ -z $stderr ]] || fail "expected no stderr
stderr: $stderr"
}

# usage: assert_no_changesets <image>
# fails: if images/<image>/.changeset has any files
assert_no_changesets() {
  assert_no_changesets_in "images/$1"
}

assert_no_changesets_in() {
  # With no matches, the glob stays a literal pattern, so files[0] won't exist
  local files=("$repo/$1"/.changeset/*)
  [[ ! -e ${files[0]} ]] || fail "expected no changesets in $1, found: ${files[*]}"
}
