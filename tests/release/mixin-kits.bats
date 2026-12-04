# bats file_tags=mixin-kits
load ../helpers/fast

setup() {
  make_synthetic_repo
  write_kit_yaml mixins/github github-mixin 0.1.0
  write_kit_yaml mixins/credentials/opencode creds-opencode-mixin 0.1.0
  printf 'FROM scratch\n' > "$repo/mixins/github/github.dockerfile"
  write_bake '{"target": {
    "github-mixin": {"context": "mixins/github", "dockerfile": "github-mixin.yaml"},
    "creds-opencode-mixin": {"context": "mixins/credentials/opencode", "dockerfile": "creds-opencode-mixin.yaml"}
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

write_kit_yaml() {
  mkdir -p "$repo/$1"
  printf 'kind: mixin\nversion: "%s"\n' "$3" > "$repo/$1/$2.yaml"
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

@test "build: a directory in mixins/ without a canonical YAML is not an image" {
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
    write_kit_yaml "$other_directory" "$image" 0.1.0

    run -1 --separate-stderr release cut --dry-run
    assert_error duplicate-image "$image"
    assert_stderr_contains "$other_directory"
    assert_stderr_contains "$directory"

    rm -rf "${repo:?}/$other_directory"
  done
}

@test "build: an invalid Mixin Kit version is refused before anything builds" {
  write_kit_yaml mixins/github github-mixin bogus

  run -1 --separate-stderr release build

  assert_error invalid-version mixins/github/github-mixin.yaml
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

@test "images: prints each image's name and directory, images/ then mixins/ then mixins/credentials/" {
  run -0 --separate-stderr release images

  assert_output "pibox-test-alpha images/pibox-test-alpha
pibox-test-beta-tools images/pibox-test-beta-tools
github-mixin mixins/github
creds-opencode-mixin mixins/credentials/opencode"
  assert_no_stderr
}

@test "images: any argument is a usage error" {
  run -2 --separate-stderr release images github-mixin

  assert_error unexpected-argument github-mixin
}

@test "cut --dry-run: lists the images in images/, then Mixin Kits in mixins/, then in mixins/credentials/" {
  write_version pi-sbx 0.2.0
  write_changeset pi-sbx refresh.patch.md "Refresh CA bundle"
  write_kit_changeset mixins/github add-a-tool.minor.md "Add a tool"
  write_kit_changeset mixins/credentials/opencode fix-a-rule.patch.md "Fix a rule"
  before=$(repo_state)

  run -0 --separate-stderr release cut --dry-run

  assert_output "pi-sbx=0.2.1
github-mixin=0.2.0
creds-opencode-mixin=0.1.1"
  assert_equal "$(repo_state)" "$before"
}

@test "cut: releases a Mixin Kit" {
  git -C "$repo" switch -q -c release/test
  write_kit_changeset mixins/github add-a-tool.minor.md "Add a tool"
  commit_and_push_to_main "Add a changeset"
  before=$(head_commit)

  run -0 --separate-stderr release cut

  assert_equal "$(version_in "$repo" github-mixin)" "0.2.0"
  assert_equal "$(<"$repo/mixins/github/CHANGELOG.md")" "## 0.2.0 — $today
- Add a tool"
  assert_no_changesets_in mixins/github
  run -0 git -C "$repo" ls-files mixins/github/.changeset
  refute_output
  assert_equal "$(version_in "$repo" creds-opencode-mixin)" "0.1.0"
  [[ ! -e $repo/mixins/credentials/opencode/CHANGELOG.md ]]
  run -0 git -C "$repo" show --name-only --format= HEAD
  refute_output --partial mixins/credentials
  assert_equal "$(git -C "$repo" rev-list --count "$before..HEAD")" 1
  assert_equal "$(git -C "$repo" log -1 --format=%s)" "Release github-mixin 0.2.0"
  assert_equal "$(git -C "$repo" status --porcelain)" ""
}

@test "cut: a Mixin Kit's first release starts from 0.0.0" {
  git -C "$repo" switch -q -c release/test
  write_kit_yaml mixins/credentials/opencode creds-opencode-mixin 0.0.0
  write_kit_changeset mixins/credentials/opencode first-release.minor.md "First release"
  commit_and_push_to_main "Add a changeset"

  run -0 --separate-stderr release cut

  assert_equal "$(version_in "$repo" creds-opencode-mixin)" "0.1.0"
}

@test "check: removing kind from a Mixin Kit descriptor is material" {
  start_feature_branch
  awk '$0 !~ /^kind:/' "$repo/mixins/github/github-mixin.yaml" > "$repo/mixins/github/github-mixin.yaml.new"
  mv "$repo/mixins/github/github-mixin.yaml.new" "$repo/mixins/github/github-mixin.yaml"
  commit_all "Remove Mixin Kit kind"

  run -1 --separate-stderr release check

  assert_error missing-changeset github-mixin
}

@test "check: a material change to a Mixin Kit's directory needs a changeset" {
  for row in \
    "mixins/github/github-mixin.yaml github-mixin" \
    "mixins/github/github.dockerfile github-mixin" \
    "mixins/github/resolve-args github-mixin" \
    "mixins/github/.dockerignore github-mixin" \
    "mixins/credentials/opencode/creds-opencode-mixin.yaml creds-opencode-mixin" \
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
  printf 'changed\n' >> "$repo/mixins/github/github-mixin.yaml"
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

@test "check: refuses edits to a Mixin Kit's canonical YAML version or CHANGELOG.md" {
  printf '## 0.1.0\n' > "$repo/mixins/github/CHANGELOG.md"
  printf '## 0.1.0\n' > "$repo/mixins/credentials/opencode/CHANGELOG.md"
  commit_and_push "Add changelogs"

  for file in \
    mixins/github/github-mixin.yaml \
    mixins/github/CHANGELOG.md \
    mixins/credentials/opencode/creds-opencode-mixin.yaml \
    mixins/credentials/opencode/CHANGELOG.md; do
    start_feature_branch
    case $file in
      *.yaml) set_kit_yaml_version "$repo/$file" 0.2.0 ;;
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
  rm "$repo/mixins/credentials/opencode/creds-opencode-mixin.yaml"
  edit_bake 'del(.target["creds-opencode-mixin"])'
  commit_and_push "creds-opencode-mixin before the release flow"
  start_feature_branch
  write_kit_yaml mixins/credentials/opencode creds-opencode-mixin 0.0.0
  edit_bake '.target["creds-opencode-mixin"] = {"context": "mixins/credentials/opencode", "dockerfile": "creds-opencode-mixin.yaml"}'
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
