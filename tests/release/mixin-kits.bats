# bats file_tags=mixin-kits
load ../helpers/fast

setup() {
  make_synthetic_repo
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
  today=$(date -u +%Y-%m-%d)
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
  'buildx bake --print base-images') printf '{"target":{"pibox-test-alpha":{},"pibox-test-beta-tools":{}}}\n' ;;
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

write_kit_changeset() {
  mkdir -p "$repo/$1/.changeset"
  printf '%s\n' "$3" > "$repo/$1/.changeset/$2"
}

write_kit_resolve_args() {
  printf '#!/bin/sh\n%s\n' "$2" > "$repo/$1/resolve-args"
  chmod +x "$repo/$1/resolve-args"
}

start_feature_branch() {
  git -C "$repo" switch -q -C feature main
}

refute_error_code() {
  [[ $stderr != *"[$1]"* ]] || fail "expected no [$1] error
stderr: $stderr"
}

assert_nothing_built() {
  local bakes
  bakes=$(awk '/buildx bake/ && !/--print/' "$docker_log")
  [[ -z $bakes ]] || fail "expected nothing built, but docker ran:
$bakes"
}

@test "build, add: a Mixin Kit is accepted wherever an image name is" {
  run -0 --separate-stderr release build github-mixin
  refute_error_code unknown-image
  refute_error github-mixin

  run -0 --separate-stderr release add github-mixin --patch --description "A change"
  refute_error_code unknown-image
  refute_error github-mixin
}

@test "build: a Mixin Kit is named by its image name, not its directory or path" {
  for argument in github mixins/github ../mixins/github credentials opencode opencode-mixin \
    credentials/opencode mixins/credentials/opencode ../mixins/credentials/opencode; do
    run -2 --separate-stderr release build "$argument"
    assert_error unknown-image "$argument"
  done

  assert_nothing_built
}

@test "build: a Mixin Kit name that does not exist is a usage error" {
  run -2 --separate-stderr release build nope-mixin

  assert_error unknown-image nope-mixin
}

@test "build: a directory in mixins/ without a VERSION is not an image" {
  for row in "mixins/draft draft-mixin" "mixins/credentials/draft creds-draft-mixin"; do
    directory=${row% *}
    image=${row#* }
    mkdir -p "$repo/$directory"
    printf 'kind: mixin\n' > "$repo/$directory/draft.yaml"

    run -2 --separate-stderr release build "$image"
    assert_error unknown-image "$image"
  done
}

@test "cut --dry-run: two directories cannot share an image name" {
  for row in "images/github-mixin github-mixin mixins/github" \
    "mixins/creds-opencode creds-opencode-mixin mixins/credentials/opencode"; do
    read -r other_directory image directory <<< "$row"
    write_kit_version "$other_directory" 0.1.0

    run -1 --separate-stderr release cut --dry-run
    assert_error duplicate-image "$image"
    assert_stderr_contains "$other_directory"
    assert_stderr_contains "$directory"

    rm -rf "${repo:?}/$other_directory"
  done
}

@test "build: an invalid Mixin Kit VERSION is refused before anything builds" {
  write_kit_version mixins/github bogus

  run -1 --separate-stderr release build

  assert_error invalid-version mixins/github/VERSION
  assert_nothing_built
}

@test "add: writes a Mixin Kit's changeset in its own directory, by image name" {
  for row in "github-mixin mixins/github" "creds-opencode-mixin mixins/credentials/opencode"; do
    image=${row% *}
    directory=${row#* }

    run -0 --separate-stderr release add "$image" --minor --description 'Add a tool'
    assert_output "$directory/.changeset/add-a-tool.minor.md"
    assert_equal "$(<"$repo/$output")" "Add a tool"
  done
}

@test "add: other directories in mixins/ do not name an image" {
  mkdir -p "$repo/mixins/github/docs"

  for directory in mixins mixins/credentials mixins/github/docs; do
    cd "$repo/$directory"

    run -2 --separate-stderr release add --patch --description 'Fix a rule'
    assert_error no-image
    assert_stderr_contains "github-mixin"
    assert_stderr_contains "creds-opencode-mixin"
  done

  assert_no_changesets_in mixins/github
  assert_no_changesets_in mixins/credentials/opencode
}

@test "cut --dry-run: lists the images in images/, then Mixin Kits, each in image-name order" {
  write_version pi-sbx 0.2.0
  write_changeset pi-sbx refresh.patch.md "Refresh CA bundle"
  write_kit_changeset mixins/github add-a-tool.minor.md "Add a tool"
  write_kit_changeset mixins/credentials/opencode fix-a-rule.patch.md "Fix a rule"
  before=$(repo_state)

  run -0 --separate-stderr release cut --dry-run

  assert_output "pi-sbx=0.2.1
creds-opencode-mixin=0.1.1
github-mixin=0.2.0"
  assert_equal "$(repo_state)" "$before"
}

@test "cut: releases a Mixin Kit" {
  git -C "$repo" switch -q -c release/test
  write_kit_changeset mixins/github add-a-tool.minor.md "Add a tool"
  commit_and_push_to_main "Add a changeset"
  before=$(head_commit)

  run -0 --separate-stderr release cut

  assert_equal "$(<"$repo/mixins/github/VERSION")" "0.2.0"
  assert_equal "$(<"$repo/mixins/github/CHANGELOG.md")" "## 0.2.0 — $today
- Add a tool"
  assert_no_changesets_in mixins/github
  run -0 git -C "$repo" ls-files mixins/github/.changeset
  refute_output
  assert_equal "$(<"$repo/mixins/credentials/opencode/VERSION")" "0.1.0"
  [[ ! -e $repo/mixins/credentials/opencode/CHANGELOG.md ]]
  run -0 git -C "$repo" show --name-only --format= HEAD
  refute_output --partial mixins/credentials
  assert_equal "$(git -C "$repo" rev-list --count "$before..HEAD")" 1
  assert_equal "$(git -C "$repo" log -1 --format=%s)" "Release github-mixin 0.2.0"
  assert_equal "$(git -C "$repo" status --porcelain)" ""
}

@test "cut: a Mixin Kit's first release starts from 0.0.0" {
  git -C "$repo" switch -q -c release/test
  write_kit_version mixins/credentials/opencode 0.0.0
  write_kit_changeset mixins/credentials/opencode first-release.minor.md "First release"
  commit_and_push_to_main "Add a changeset"

  run -0 --separate-stderr release cut

  assert_equal "$(<"$repo/mixins/credentials/opencode/VERSION")" "0.1.0"
}

@test "check: a material change to a Mixin Kit's directory needs a changeset" {
  for row in \
    "mixins/github/github.yaml github-mixin" \
    "mixins/github/github.dockerfile github-mixin" \
    "mixins/github/resolve-args github-mixin" \
    "mixins/github/.dockerignore github-mixin" \
    "mixins/credentials/opencode/opencode.yaml creds-opencode-mixin" \
    "mixins/credentials/opencode/.dockerignore creds-opencode-mixin"; do
    path=${row% *}
    image=${row#* }
    start_feature_branch
    printf 'changed\n' >> "$repo/$path"
    commit_all "Change $path"

    run -1 --separate-stderr release check
    assert_error missing-changeset "$image"
  done
}

@test "check: changes only to a Mixin Kit's *.md and scout/ files are not material changes" {
  for path in \
    mixins/github/README.md \
    mixins/github/scout/scan.md \
    mixins/credentials/opencode/README.md \
    mixins/credentials/opencode/scout/scan.md; do
    start_feature_branch
    mkdir -p "$repo/${path%/*}"
    printf 'notes\n' >> "$repo/$path"
    commit_all "Change $path"

    run -0 --separate-stderr release check
    assert_no_stderr
  done
}

@test "check: a changeset satisfies the check for a Mixin Kit" {
  start_feature_branch
  printf 'changed\n' >> "$repo/mixins/github/github.yaml"
  commit_all "Change github-mixin"

  run -1 --separate-stderr release check

  assert_error missing-changeset github-mixin

  write_kit_changeset mixins/github change-a-rule.patch.md "Change a rule"
  commit_all "Add a changeset"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a file outside any Mixin Kit's directory is not a material change" {
  start_feature_branch
  printf 'notes\n' > "$repo/mixins/credentials/notes.txt"
  commit_all "Add notes"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: refuses edits to a Mixin Kit's VERSION or CHANGELOG.md" {
  printf '## 0.1.0\n' > "$repo/mixins/github/CHANGELOG.md"
  printf '## 0.1.0\n' > "$repo/mixins/credentials/opencode/CHANGELOG.md"
  commit_and_push "Add changelogs"

  for file in \
    mixins/github/VERSION \
    mixins/github/CHANGELOG.md \
    mixins/credentials/opencode/VERSION \
    mixins/credentials/opencode/CHANGELOG.md; do
    start_feature_branch
    case $file in
      */VERSION) printf '0.2.0\n' > "$repo/$file" ;;
      *) printf '## 0.2.0\n' >> "$repo/$file" ;;
    esac
    commit_all "Edit $file"

    run -1 --separate-stderr release check
    assert_error edited-release-file "$file"
  done
}

@test "check: refuses invalid Mixin Kit changesets" {
  for row in "oops.huge.md|a body|invalid-changeset-name" \
    ".hidden.patch.md|a body|hidden-changeset" \
    "empty.patch.md||empty-changeset"; do
    IFS='|' read -r name body code <<< "$row"
    start_feature_branch
    write_kit_changeset mixins/github "$name" "$body"
    commit_all "Add $name"

    run -1 --separate-stderr release check
    assert_error "$code" "mixins/github/.changeset/$name"
  done
}

@test "check: bringing an existing Mixin Kit into the release flow" {
  rm "$repo/mixins/credentials/opencode/VERSION"
  edit_bake 'del(.target["creds-opencode-mixin"])'
  commit_and_push "creds-opencode-mixin before the release flow"
  start_feature_branch
  write_kit_version mixins/credentials/opencode 0.0.0
  edit_bake '.target["creds-opencode-mixin"] = {"context": "mixins/credentials/opencode", "dockerfile": "opencode.yaml"}'
  commit_all "Bring creds-opencode-mixin into the release flow"

  run -1 --separate-stderr release check

  assert_error missing-changeset creds-opencode-mixin
  refute_error_code edited-release-file

  write_kit_changeset mixins/credentials/opencode first-release.minor.md "First release"
  commit_all "Add a changeset"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "build: a failing Mixin Kit resolve-args hook stops the build before any bake" {
  write_kit_resolve_args mixins/github "exit 1"

  run -1 --separate-stderr release build github-mixin

  assert_error resolve-args-failed mixins/github/resolve-args
  assert_nothing_built
}

@test "build --release: pending Mixin Kit changesets block a release build" {
  for row in "github-mixin mixins/github" "creds-opencode-mixin mixins/credentials/opencode"; do
    image=${row% *}
    directory=${row#* }
    write_kit_changeset "$directory" "pending-$image.patch.md" "A pending change"
    commit_and_push "Add a changeset for $image"

    run -1 --separate-stderr release build --release
    assert_error pending-changesets
    assert_stderr_contains "$directory/.changeset/pending-$image.patch.md"
  done

  assert_nothing_built
}

@test "cut --dry-run: a VERSION in images/ or mixins/ outside the known layouts is refused" {
  write_version pi-sbx 0.2.0
  for path in \
    mixins/tools/something/VERSION \
    mixins/credentials/VERSION \
    images/pi-sbx/scout/VERSION \
    images/pi-sbx/scout/deep/VERSION \
    mixins/github/scout/VERSION \
    mixins/credentials/opencode/scout/VERSION \
    images/VERSION \
    mixins/VERSION; do
    write_kit_version "${path%/VERSION}" 0.1.0
    before=$(repo_state)

    run -1 --separate-stderr release cut --dry-run
    assert_error unexpected-version "$path"
    assert_stderr_contains "images/"
    assert_stderr_contains "mixins/"
    assert_stderr_contains "mixins/credentials/"
    assert_equal "$(repo_state)" "$before"

    rm -f "${repo:?}/$path"
  done
}

@test "cut --dry-run: a VERSION outside images/ and mixins/ is ignored" {
  write_kit_version docs 0.1.0

  run -0 --separate-stderr release cut --dry-run

  assert_no_stderr
}

@test "build, add, cut, check: a VERSION outside the known layouts is refused before the command acts" {
  git -C "$repo" switch -q -c release/test
  write_kit_version mixins/tools/something 0.1.0
  write_kit_changeset mixins/github a-change.patch.md "A change"
  commit_and_push_to_main "VERSION outside the known layouts"
  before=$(repo_state)

  assert_refused_before_acting build
  assert_refused_before_acting build github-mixin
  assert_refused_before_acting add github-mixin --patch --description "A change"
  assert_refused_before_acting cut
  assert_refused_before_acting check
}

assert_refused_before_acting() {
  run -1 --separate-stderr release "$@"
  assert_error unexpected-version mixins/tools/something/VERSION
  assert_nothing_built
  assert_equal "$(repo_state)" "$before"
}

@test "cut --dry-run: a directory without a VERSION is not refused" {
  write_version pi-sbx 0.2.0
  for directory in mixins/tools/something mixins/github/scout images/pi-sbx/scout; do
    mkdir -p "$repo/$directory"
    printf 'notes\n' > "$repo/$directory/README.md"
  done

  run -0 --separate-stderr release cut --dry-run

  assert_no_stderr
}
