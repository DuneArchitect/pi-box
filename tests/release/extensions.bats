load ../helpers/fast

# The synthetic images plus one extension image, pibox-test-ext, and one Mixin Kit, so
# listings show extensions/ between images/ and mixins/. Pushed to origin/main on main
setup() {
  make_synthetic_repo
  write_extension_yaml pibox-test-ext 0.1.0
  printf 'FROM scratch\n' > "$repo/extensions/pibox-test-ext/Dockerfile"
  mkdir -p "$repo/mixins/github"
  printf 'kind: mixin\nversion: "0.1.0"\n' > "$repo/mixins/github/github-mixin.yaml"
  write_bake '{"target": {
    "pibox-test-ext": {"context": "extensions/pibox-test-ext"},
    "github-mixin": {"context": "mixins/github", "dockerfile": "github-mixin.yaml"}
  }}'
  commit_and_push "Extension image"
  stub_docker
  today=$(date -u +%Y-%m-%d)
}

# Put a docker stub first on PATH: `buildx bake -f - ... --print` prints the
# docker-bake.hcl it reads from stdin, which fixtures write as bake's JSON
# usage: stub_docker
# sets: PATH
stub_docker() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  mkdir -p "$stub_dir"
  cat > "$stub_dir/docker" <<'EOF'
#!/bin/sh
case $* in
  'buildx bake -f - --progress=quiet --print') exec cat ;;
esac
printf 'unexpected: docker %s\n' "$*" >&2
exit 1
EOF
  chmod +x "$stub_dir/docker"
  PATH=$stub_dir:$PATH
}

write_extension_yaml() {
  mkdir -p "$repo/extensions/$1"
  printf 'version: "%s"\n' "$2" > "$repo/extensions/$1/$1.yaml"
}

write_extension_changeset() {
  mkdir -p "$repo/extensions/$1/.changeset"
  printf '%s\n' "$3" > "$repo/extensions/$1/.changeset/$2"
}

@test "images: an image in extensions/ is named by its directory, listed after images/ and before mixins/" {
  run -0 --separate-stderr release images

  assert_output "pibox-test-alpha images/pibox-test-alpha
pibox-test-beta-tools images/pibox-test-beta-tools
pibox-test-ext extensions/pibox-test-ext
github-mixin mixins/github"
  assert_no_stderr
}

@test "images: a directory in extensions/ without its version YAML is not an image" {
  mkdir -p "$repo/extensions/pibox-test-other"
  printf 'FROM scratch\n' > "$repo/extensions/pibox-test-other/Dockerfile"

  run -0 --separate-stderr release images

  refute_output --partial pibox-test-other
}

@test "images: the real repo has pi-kit-context in extensions/pi-kit-context" {
  mkdir -p "$BATS_TEST_TMPDIR/head"
  make_head_repo "$BATS_TEST_TMPDIR/head"

  run -0 --separate-stderr release images

  assert_line "pi-kit-context extensions/pi-kit-context"
}

@test "add: writes an extensions/ image's changeset in its own directory" {
  run -0 --separate-stderr release add pibox-test-ext --minor --description "Add a hook"

  assert_output "extensions/pibox-test-ext/.changeset/add-a-hook.minor.md"
  assert_equal "$(<"$repo/extensions/pibox-test-ext/.changeset/add-a-hook.minor.md")" "Add a hook"
}

@test "cut: releases an image in extensions/" {
  git -C "$repo" switch -q -c release/test
  write_extension_changeset pibox-test-ext add-a-hook.minor.md "Add a hook"
  commit_and_push_to_main "Add a changeset"

  run -0 --separate-stderr release cut

  assert_equal "$(version_in "$repo" pibox-test-ext)" "0.2.0"
  assert_equal "$(<"$repo/extensions/pibox-test-ext/CHANGELOG.md")" "## 0.2.0 — $today
- Add a hook"
  run -0 git -C "$repo" ls-files extensions/pibox-test-ext/.changeset
  refute_output
}

@test "check: a material change to an extensions/ image needs a changeset" {
  git -C "$repo" switch -q -c feature
  printf 'COPY index.ts /\n' >> "$repo/extensions/pibox-test-ext/Dockerfile"
  commit_all "Change the extension"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-ext
  assert_stderr_contains "bin/release add pibox-test-ext --patch"
}

@test "check: changes only to an extensions/ image's *.md files are not material changes" {
  git -C "$repo" switch -q -c feature
  printf 'notes\n' > "$repo/extensions/pibox-test-ext/README.md"
  commit_all "Docs"

  run -0 --separate-stderr release check

  assert_no_stderr
}
