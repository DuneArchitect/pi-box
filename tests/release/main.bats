load ../helpers/fast

setup() {
  make_synthetic_repo
}

@test "main: with no command, prints the usage and succeeds" {
  run -0 --separate-stderr release
  assert_output --partial "usage: bin/release <command>"
  assert_no_stderr
}

@test "main: help, -h, and --help print the usage and succeed" {
  for arg in help -h --help; do
    run -0 --separate-stderr release "$arg"
    assert_output --partial "usage: bin/release <command>"
    assert_no_stderr
  done
}

@test "main: an unknown command is a usage error that names the command" {
  run -2 --separate-stderr release frobnicate
  refute_output
  assert_stderr_contains "unknown command: frobnicate"
  assert_stderr_contains "usage: bin/release <command>"
}

@test "main: -h or --help anywhere in a command's arguments prints that command's help and succeeds" {
  for command in build add cut check; do
    for arg in -h --help; do
      run -0 --separate-stderr release "$command" --bogus "$arg"
      assert_output --partial "usage: bin/release $command"
      assert_no_stderr
    done
  done
}

@test "main: --help overrides any actual execution; nothing changes" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_all "Add a changeset"
  before=$(repo_state)

  run -0 release add pibox-test-beta-tools --patch --description "Refresh CA bundle" --help
  run -0 release cut --help

  assert_equal "$(repo_state)" "$before"
}

@test "main: a usage error exits 2 and shows that command's help on stderr" {
  for command in build add cut check; do
    run -2 --separate-stderr release "$command" --bogus
    assert_stderr_contains "unknown option: --bogus"
    assert_stderr_contains "usage: bin/release $command"
  done
}

@test "main: operates on the repo that contains it, from any directory" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  cd /

  run -0 release cut --dry-run
  assert_output "pibox-test-alpha=0.1.1"
}
