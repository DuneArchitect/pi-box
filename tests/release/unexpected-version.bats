# bats file_tags=mixin-kits
load ../helpers/fast

setup() {
  make_synthetic_repo
  write_version pi-sbx 0.2.0
  write_kit_version mixins/github 0.1.0
  write_kit_version mixins/credentials/opencode 0.1.0
  printf 'kind: mixin\n' > "$repo/mixins/github/github.yaml"
  printf 'FROM scratch\n' > "$repo/mixins/github/github.dockerfile"
  printf 'kind: mixin\n' > "$repo/mixins/credentials/opencode/opencode.yaml"
  write_bake '{"target": {
    "github-mixin": {"context": "mixins/github", "dockerfile": "github.yaml"},
    "creds-opencode-mixin": {"context": "mixins/credentials/opencode", "dockerfile": "opencode.yaml"}
  }}'
  commit_and_push "Mixin Kits"
  stub_docker
}

stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  docker_log=$BATS_TEST_TMPDIR/docker.log
  mkdir -p "$stub_dir"
  : > "$docker_log"
  cat > "$stub_dir/docker" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> '$docker_log'
case \$* in
  'buildx bake -f - --progress=quiet --print') exec cat ;;
  'buildx bake --print base-images') printf '{"target":{"pibox-test-alpha":{},"pibox-test-beta-tools":{},"pi-sbx":{}}}\n' ;;
  'buildx bake --print mixin-kits') printf '{"target":{"github-mixin":{},"creds-opencode-mixin":{}}}\n' ;;
  'buildx bake --print '*) printf '{"target":{}}\n' ;;
  *) printf 'docker %s\n' "\$*" ;;
esac
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

write_kit_version() {
  mkdir -p "$repo/$1"
  printf '%s\n' "$2" > "$repo/$1/VERSION"
}

write_stray_version() {
  mkdir -p "$repo/${1%/VERSION}"
  printf '0.1.0\n' > "$repo/$1"
}

assert_nothing_built() {
  local bakes
  bakes=$(awk '/buildx bake/ && !/--print/' "$docker_log")
  [[ -z $bakes ]] || fail "expected nothing built, but docker ran:
$bakes"
}

refute_error_code() {
  [[ $stderr != *"[$1]"* ]] || fail "expected no [$1] error
stderr: $stderr"
}

assert_lists_known_layouts() {
  assert_stderr_contains "images/<name>/VERSION"
  assert_stderr_contains "mixins/<name>/VERSION"
  assert_stderr_contains "mixins/credentials/<name>/VERSION"
}

@test "cut --dry-run: refuses a VERSION outside the known layouts, and lists them" {
  for path in \
    mixins/tools/something/VERSION \
    mixins/credentials/VERSION \
    images/pi-sbx/scout/VERSION \
    images/pi-sbx/scout/deep/VERSION \
    mixins/github/scout/VERSION \
    mixins/credentials/opencode/scout/VERSION \
    images/VERSION \
    mixins/VERSION; do
    write_stray_version "$path"
    before=$(repo_state)

    run -1 --separate-stderr release cut --dry-run
    assert_error unexpected-version "$path"
    assert_lists_known_layouts
    assert_equal "$(repo_state)" "$before"

    rm "$repo/$path"
  done
}

@test "cut --dry-run: ignores a VERSION outside images/ and mixins/" {
  write_stray_version docs/VERSION

  run -0 --separate-stderr release cut --dry-run

  refute_error_code unexpected-version
}

@test "every command refuses a VERSION outside the known layouts before it acts" {
  write_stray_version mixins/tools/something/VERSION
  commit_and_push "A VERSION outside the known layouts"

  for command in build "build github-mixin" "add github-mixin --patch --description 'A change'" cut check; do
    case $command in
      cut) git -C "$repo" switch -q -C release/test main ;;
      check) git -C "$repo" switch -q -C feature main ;;
      *) git -C "$repo" switch -q main ;;
    esac
    before=$(repo_state)

    eval "run -1 --separate-stderr release $command"
    assert_error unexpected-version mixins/tools/something/VERSION
    assert_nothing_built
    assert_equal "$(repo_state)" "$before"
  done
}

@test "cut --dry-run: a directory without a VERSION is not refused" {
  for directory in mixins/tools/something mixins/github/scout images/pi-sbx/scout; do
    mkdir -p "$repo/$directory"
    printf 'notes\n' > "$repo/$directory/README.md"

    run -0 --separate-stderr release cut --dry-run
    refute_error_code unexpected-version
  done
}
