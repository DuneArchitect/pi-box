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
  git -C "$repo" config maintenance.auto false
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
  rm -rf "$repo"/images/*/.changeset "$repo"/extensions/*/.changeset "$repo"/mixins/*/.changeset "$repo"/mixins/credentials/*/.changeset
  init_fixture_repo
  add_fixture_origin
  export repo
  cd "$repo"
}

# ..:: Fixture Files ::..
# Write an image's Kit descriptor YAML file, creating its images/<image> directory if needed
# usage: write_version <image> <X.Y.Z>
write_version() {
  mkdir -p "$repo/images/$1"
  printf 'version: "%s"\n' "$2" > "$repo/images/$1/$1.yaml"
}

# Write a changeset file for an image
# usage: write_changeset <image> <filename> <body>
write_changeset() {
  mkdir -p "$repo/images/$1/.changeset"
  printf '%s\n' "$3" > "$repo/images/$1/.changeset/$2"
}

# Set the top-level version in a Kit descriptor, preserving the rest
# usage: set_kit_yaml_version <file> <X.Y.Z>
set_kit_yaml_version() {
  awk -v version="$2" '
    /^version:[[:space:]]/ && !replaced { printf "version: \"%s\"\n", version; replaced = 1; next }
    { print }
  ' "$1" > "$1.new"
  mv "$1.new" "$1"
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
  images_under "$1" ''
}

# List the Base images, Workload Kits, and extension images, which publish to dunearchitect/pi-box
# usage: pibox_images_in <repo-dir>
# prints: image names, one per line
pibox_images_in() {
  images_under "$1" images/ extensions/
}

# List the Mixin Kits: mixins/<name> is <name>-mixin, mixins/credentials/<name> is creds-<name>
# usage: mixin_kits_in <repo-dir>
# prints: Mixin Kit image names in image-name order, one per line
mixin_kits_in() {
  images_under "$1" mixins/
}

# List the images whose directory starts with any of the given prefixes, or every image for ''
# usage: images_under <repo-dir> <prefix>...
# prints: image names, in bin/release's order, one per line; fails if bin/release cannot list them
images_under() (
  set -o pipefail
  local dir=$1
  shift
  "$dir/bin/release" images | awk -v prefixes="$*" '
    BEGIN { count = split(prefixes, wanted, " ") }
    !count { print $1; next }
    { for (i = 1; i <= count; i++) if (index($2, wanted[i]) == 1) { print $1; next } }'
)

# Guard tests that loop over images or refute errors, so they cannot pass with no Mixin Kits
# usage: assert_mixin_kits_in <repo-dir>
# fails: unless creds-opencode, github-mixin, and vim-mixin are Mixin Kits in the repo
assert_mixin_kits_in() {
  local kits image
  kits=$(mixin_kits_in "$1")
  for image in creds-openai creds-openai-account creds-opencode crystal-mixin github-mixin network-policy-mixin python3-mixin vim-mixin; do
    [[ $'\n'$kits$'\n' == *$'\n'$image$'\n'* ]] \
      || fail "expected $image among the Mixin Kits in $1; found: ${kits:-none}"
  done
}

# usage: version_in <repo-dir> <image>
# prints: the image's version from its Kit descriptor
version_in() {
  local listing dir
  listing=$("$1/bin/release" images) || return
  dir=$(awk -v image="$2" '$1 == image { print $2 }' <<< "$listing")
  [[ -n $dir ]] || { fail "expected $2 to be an image in $1"; return; }
  awk -F'"' '/^version:/ { print $2; exit }' "$1/$dir/$2.yaml"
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
