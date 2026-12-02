# bats file_tags=mixin-kits
load ../helpers/integration

# Point Docker at a socket that does not exist, so any call the stub misses fails
unset DOCKER_CONTEXT
export DOCKER_HOST="unix://$BATS_RUN_TMPDIR/no-docker.sock"

# Copy bin/tests into a scratch tree with the real images' VERSION files and both
# Mixin Kits, with a bats stub that only records it ran, so bin/tests --int never
# starts the real integration tier
# usage: make_suite
# sets: suite, bats_ran (the file the bats stub creates)
make_suite() {
  suite=$BATS_TEST_TMPDIR/suite
  bats_ran=$BATS_TEST_TMPDIR/bats-ran
  mkdir -p "$suite/bin" "$suite/tests/integration" "$suite/tests/libs/bats-core/bin"
  cp "$PROJECT_ROOT/bin/tests" "$suite/bin/tests"
  local version_file relative
  for version_file in "$PROJECT_ROOT"/images/*/VERSION; do
    relative=${version_file#"$PROJECT_ROOT"/}
    mkdir -p "$suite/${relative%/VERSION}"
    cp "$version_file" "$suite/$relative"
  done
  mkdir -p "$suite/mixins/github" "$suite/mixins/credentials/opencode"
  printf '0.1.0\n' > "$suite/mixins/github/VERSION"
  printf '0.1.0\n' > "$suite/mixins/credentials/opencode/VERSION"
  printf '#!/bin/sh\ntouch %s\n' "$bats_ran" > "$suite/tests/libs/bats-core/bin/bats"
  chmod +x "$suite/tests/libs/bats-core/bin/bats"
}

# Put a docker stub first on PATH: `image ls <repository>` lists $PIBOX_STUB_LOCAL_TAG
# when it is in that repository, and lists nothing otherwise
# usage: stub_docker
# sets: PATH
stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
case $* in
  'image ls '*)
    [ -n "${PIBOX_STUB_LOCAL_TAG-}" ] || exit 0
    repository=${PIBOX_STUB_LOCAL_TAG%:*}
    # Any argument may name the tag's repository, bare or as a reference filter
    for arg; do
      case $arg in
        "$repository" | "reference=$repository" | "--filter=reference=$repository")
          printf '%s\n' "$PIBOX_STUB_LOCAL_TAG"
          break
          ;;
      esac
    done
    ;;
esac
exit 0
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

@test "bin/tests --int: runs the integration tier when no image has local tags" {
  make_suite
  stub_docker

  run -0 --separate-stderr "$suite/bin/tests" --int

  [[ -e $bats_ran ]] || fail "expected bin/tests --int to run bats"
}

@test "bin/tests --int: refuses while Mixin Kit tags exist locally, before running any test" {
  make_suite
  stub_docker

  for tag in github-mixin:latest dunearchitect/github-mixin:0.1.0; do
    export PIBOX_STUB_LOCAL_TAG=$tag

    run -1 --separate-stderr "$suite/bin/tests" --int
    assert_stderr_contains "docker image rm $tag"
    [[ ! -e $bats_ran ]] || fail "expected bin/tests --int to refuse before running bats, with $tag"
  done
}

@test "bin/tests --int: refuses while a VERSION is outside the known layouts, before running any test" {
  make_suite
  stub_docker
  mkdir -p "$suite/mixins/tools/something"
  printf '0.1.0\n' > "$suite/mixins/tools/something/VERSION"

  run -1 --separate-stderr "$suite/bin/tests" --int

  assert_stderr_contains "mixins/tools/something/VERSION"
  [[ ! -e $bats_ran ]] || fail "expected bin/tests --int to refuse before running bats"
}

@test "make_head_repo: the fixture repo has no pending Mixin Kit changesets" {
  # A stand-in working tree, so the test never writes changesets into pi-box's own
  local source=$BATS_TEST_TMPDIR/source
  mkdir -p "$source/images/agent-shell/.changeset" \
    "$source/mixins/github/.changeset" \
    "$source/mixins/credentials/opencode/.changeset"
  printf '0.1.0\n' > "$source/images/agent-shell/VERSION"
  printf '0.1.0\n' > "$source/mixins/github/VERSION"
  printf 'kind: mixin\n' > "$source/mixins/github/github.yaml"
  printf '0.1.0\n' > "$source/mixins/credentials/opencode/VERSION"
  printf 'A pending change\n' > "$source/images/agent-shell/.changeset/pending.patch.md"
  printf 'A pending change\n' > "$source/mixins/github/.changeset/pending.patch.md"
  printf 'A pending change\n' > "$source/mixins/credentials/opencode/.changeset/pending.minor.md"
  git -C "$source" init -q --template=
  mkdir -p "$BATS_TEST_TMPDIR/fixture"

  PROJECT_ROOT=$source make_head_repo "$BATS_TEST_TMPDIR/fixture"

  [[ -f $repo/mixins/github/github.yaml ]] || fail "expected the fixture repo to have the working tree's files"
  assert_no_changesets_in images/agent-shell
  assert_no_changesets_in mixins/github
  assert_no_changesets_in mixins/credentials/opencode
}
