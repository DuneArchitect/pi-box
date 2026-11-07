load ../helpers/fast

setup() {
  make_head_repo "$BATS_TEST_TMPDIR"
}

@test "build: an unknown option is a usage error" {
  run -2 --separate-stderr release build --bogus

  assert_stderr_contains "unknown option: --bogus"
}

@test "build: a name that is not an image is a usage error" {
  run -2 --separate-stderr release build nope

  assert_stderr_contains "unknown image: nope"
}

@test "build --release: naming an image as well is a usage error" {
  run -2 --separate-stderr release build --release agent-shell

  assert_stderr_contains "--release flag builds every image"
}

@test "build --release: refuses with uncommitted changes, including untracked files" {
  printf 'scratch\n' > "$repo/untracked.txt"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "uncommitted changes"
}

@test "build --release: refuses while changesets are pending, and lists them" {
  write_changeset agent-shell refresh.patch.md "Refresh CA bundle"
  commit_all "Add a changeset"

  run -1 --separate-stderr release build --release

  assert_stderr_contains "Pending changesets must cut a Release"
  assert_stderr_contains "agent-shell/.changeset/refresh.patch.md"
}

@test "build --release: refuses when Docker is not reachable" {
  run -1 --separate-stderr release build --release

  assert_stderr_contains "is Docker running?"
}

@test "build: refuses an invalid VERSION before building anything" {
  write_version agent-shell bogus

  run -1 --separate-stderr release build

  assert_stderr_contains "agent-shell/VERSION must be a single line X.Y.Z"
}
