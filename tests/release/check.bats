load ../helpers/fast

# Three synthetic images: beta-tools builds on alpha through a `target:`
# context, and gamma builds on beta-tools through a baseImage arg. Each has a
# Dockerfile, and the fixture is pushed to origin/main before switching to a
# feature branch
setup() {
  make_synthetic_repo
  write_version pibox-test-gamma 0.1.0
  for image in pibox-test-alpha pibox-test-beta-tools pibox-test-gamma; do
    printf 'FROM scratch\n' > "$repo/$image/Dockerfile"
  done
  write_bake '{"target": {
    "pibox-test-alpha": {"context": "pibox-test-alpha"},
    "pibox-test-beta-tools": {"context": "pibox-test-beta-tools", "contexts": {"dunearchitect/pi-box:pibox-test-alpha": "target:pibox-test-alpha"}},
    "pibox-test-gamma": {"context": "pibox-test-gamma", "args": {"baseImage": "dunearchitect/pi-box:pibox-test-beta-tools"}}
  }}'
  commit_and_push "Fixture images"
  git -C "$repo" switch -q -c feature
  stub_docker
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

# Make a Material change to an image
# usage: change_image <image>
change_image() {
  printf 'RUN true\n' >> "$repo/$1/Dockerfile"
}

fail_git_diff() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  cat > "$stub_dir/git" <<EOF
#!/bin/sh
case " \$* " in
  *" diff --name-only "*$1*) printf 'fatal: stub git diff failure\n' >&2; exit 128 ;;
esac
exec $(command -v git) "\$@"
EOF
  chmod +x "$stub_dir/git"
}

fail_git_ls_tree() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  cat > "$stub_dir/git" <<EOF
#!/bin/sh
case " \$* " in
  *" ls-tree -r --name-only $1 "*) printf 'fatal: stub git ls-tree failure\n' >&2; exit 128 ;;
esac
exec $(command -v git) "\$@"
EOF
  chmod +x "$stub_dir/git"
}

fail_docker() {
  cat > "$BATS_TEST_TMPDIR/stub-bin/docker" <<'EOF'
#!/bin/sh
printf 'stub docker failure\n' >&2
exit 1
EOF
}

@test "check: passes with no commits since origin/main" {
  run -0 --separate-stderr release check

  assert_output "Every Material change has a changeset"
}

@test "check: fails when an image has a Material change but no changeset" {
  change_image pibox-test-gamma
  commit_all "Change gamma"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change but no changeset; add one with: bin/release add pibox-test-gamma --patch"
}

@test "check: passes when an image with a Material change has a changeset" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma run-true.patch.md "Run true"
  commit_all "Change gamma"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: changes only to *.md, scout/, and examples/ are not Material changes" {
  printf 'notes\n' > "$repo/pibox-test-gamma/README.md"
  mkdir -p "$repo/pibox-test-gamma/scout" "$repo/examples"
  printf 'scan\n' > "$repo/pibox-test-gamma/scout/scan.txt"
  printf 'FROM scratch\n' > "$repo/examples/demo.dockerfile"
  commit_all "Docs"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a new file in an image's directory is a Material change" {
  printf 'echo hi\n' > "$repo/pibox-test-gamma/entrypoint.sh"
  commit_all "Add entrypoint"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change"
}

@test "check: a deleted file in an image's directory is a Material change" {
  rm "$repo/pibox-test-gamma/Dockerfile"
  commit_all "Remove gamma's Dockerfile"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change but no changeset"
}

@test "check: a file with a non-ASCII name is a Material change" {
  printf 'echo hi\n' > "$repo/pibox-test-gamma/café.sh"
  commit_all "Add café"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change but no changeset"
}

@test "check: refuses a file name git must quote" {
  printf 'echo hi\n' > "$repo/pibox-test-gamma/tab"$'\t'"name.sh"
  write_changeset pibox-test-gamma add-file.patch.md "Add a file"
  commit_all "Add a file with a tab in its name"

  run -1 --separate-stderr release check

  assert_stderr_contains 'Cannot check "pibox-test-gamma/tab\tname.sh"'
}

@test "check: a changeset already pending on origin/main does not count" {
  git -C "$repo" switch -q main
  write_changeset pibox-test-gamma earlier.patch.md "Earlier change"
  commit_and_push "Earlier changeset"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-gamma
  commit_all "Change gamma"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change but no changeset"
}

@test "check: an edited changeset counts" {
  git -C "$repo" switch -q main
  write_changeset pibox-test-gamma earlier.patch.md "Earlier change"
  commit_and_push "Earlier changeset"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma earlier.patch.md "Earlier change, and another"
  commit_all "Change gamma"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: compares against where the branch left origin/main, not origin/main's tip" {
  git -C "$repo" switch -q main
  change_image pibox-test-gamma
  commit_and_push "Change gamma on main"
  git -C "$repo" switch -q feature

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: Downstream images need a changeset at least as large as the changed image's" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-beta-tools builds on pibox-test-alpha, so it needs a minor or larger changeset; add one with: bin/release add pibox-test-beta-tools --minor"
  assert_stderr_contains "pibox-test-gamma builds on pibox-test-beta-tools, so it needs a minor or larger changeset; add one with: bin/release add pibox-test-gamma --minor"
}

@test "check: a Downstream image's changeset smaller than required fails, naming its size" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.patch.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-beta-tools builds on pibox-test-alpha, so it needs a minor or larger changeset; its largest is patch"
  [[ $stderr != *"pibox-test-gamma builds"* ]]
}

@test "check: a larger changeset on an image raises what its Downstream images need" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.patch.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.major.md "Remove a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma builds on pibox-test-beta-tools, so it needs a major or larger changeset; its largest is minor"
}

@test "check: passes when every Downstream image has a large enough changeset" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.minor.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.major.md "Add a tool"
  commit_all "Change alpha"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: an image with two upstreams needs the larger of their requirements" {
  git -C "$repo" switch -q main
  write_version pibox-test-delta 0.1.0
  printf 'FROM scratch\n' > "$repo/pibox-test-delta/Dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "pibox-test-delta", "contexts": {"dunearchitect/pi-box:pibox-test-alpha": "target:pibox-test-alpha"}, "args": {"baseImage": "dunearchitect/pi-box:pibox-test-gamma"}}'
  commit_and_push "Add delta"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.patch.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.patch.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.major.md "Remove a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-delta builds on pibox-test-gamma, so it needs a major or larger changeset; add one with: bin/release add pibox-test-delta --major"
}

@test "check: a change to an image's target in docker-bake.hcl is a Material change to that image" {
  edit_bake '.target["pibox-test-gamma"].platforms = ["linux/arm64"]'
  commit_all "Change gamma's target"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma has a Material change but no changeset"
  [[ $stderr != *pibox-test-alpha* ]]
}

@test "check: a change to docker-bake.hcl that resolves the same is not a Material change" {
  edit_bake '.group = {}'
  commit_all "Reformat docker-bake.hcl"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a new image needs a changeset, and may add its own VERSION" {
  write_version pibox-test-delta 0.0.0
  printf 'FROM scratch\n' > "$repo/pibox-test-delta/Dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "pibox-test-delta"}'
  commit_all "Add delta"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-delta has a Material change but no changeset"
  [[ $stderr != *VERSION* ]]

  write_changeset pibox-test-delta add-delta.minor.md "Add delta"
  commit_all "Add delta changeset"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: refuses edits to an existing VERSION or CHANGELOG.md" {
  git -C "$repo" switch -q main
  printf '## 0.1.0\n' > "$repo/pibox-test-alpha/CHANGELOG.md"
  commit_and_push "Add a changelog"
  git -C "$repo" switch -q -C feature
  write_version pibox-test-gamma 0.2.0
  printf '## 0.2.0\n' > "$repo/pibox-test-alpha/CHANGELOG.md"
  commit_all "Bump by hand"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma/VERSION is written only by 'bin/release cut' on main"
  assert_stderr_contains "pibox-test-alpha/CHANGELOG.md is written only by 'bin/release cut' on main"
}

@test "check: refuses a changeset name without a valid size" {
  write_changeset pibox-test-gamma oops.huge.md "Oops"
  commit_all "Bad changeset"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma/.changeset/oops.huge.md: changeset name must end in .patch.md, .minor.md, or .major.md"
}

@test "check: refuses a changeset name starting with a dot, which cut would skip" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma .hidden.patch.md "Hidden"
  commit_all "Hidden changeset"

  run -1 --separate-stderr release check

  assert_stderr_contains "must not start with a dot"
}

@test "check: refuses a changeset with an empty body" {
  write_changeset pibox-test-gamma empty.patch.md ""
  commit_all "Empty changeset"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma/.changeset/empty.patch.md: body is empty"
}

@test "check: refuses a README.md in .changeset/" {
  mkdir -p "$repo/pibox-test-gamma/.changeset"
  printf 'notes\n' > "$repo/pibox-test-gamma/.changeset/README.md"
  commit_all "Changeset notes"

  run -1 --separate-stderr release check

  assert_stderr_contains "pibox-test-gamma/.changeset/README.md: changeset name must end in .patch.md, .minor.md, or .major.md"
}

@test "check: a changeset without a Material change passes" {
  write_changeset pibox-test-gamma pick-up-upstream.patch.md "Pick up upstream fixes"
  commit_all "Changeset only"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: ignores uncommitted changes" {
  change_image pibox-test-gamma

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: under GitHub Actions, annotates the changed file and writes a job summary" {
  change_image pibox-test-alpha
  commit_all "Change alpha"
  summary=$BATS_TEST_TMPDIR/summary.md

  GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY=$summary run -1 --separate-stderr release check

  assert_line "::error file=pibox-test-alpha/Dockerfile::pibox-test-alpha has a Material change but no changeset; add one with: bin/release add pibox-test-alpha --patch"
  assert_line --partial "::error::pibox-test-beta-tools builds on pibox-test-alpha"
  run grep -F '| pibox-test-gamma | patch or larger | `bin/release add pibox-test-gamma --patch --description "…"` |' "$summary"
  assert_success
}

@test "check: under GitHub Actions, a passing check writes a job summary" {
  summary=$BATS_TEST_TMPDIR/summary.md

  GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY=$summary run -0 --separate-stderr release check

  run grep -F 'Every Material change has a changeset.' "$summary"
  assert_success
}

@test "check: refuses when origin/main is missing" {
  git -C "$repo" remote remove origin

  run -1 --separate-stderr release check

  assert_stderr_contains "run 'git fetch origin main' first"
}

@test "check: fails when git cannot list the changed files" {
  change_image pibox-test-gamma
  commit_all "Change gamma"
  fail_git_diff ""

  run -1 --separate-stderr release check

  assert_stderr_contains "Cannot list the files changed since"
}

@test "check: fails when git cannot list the added or edited changesets" {
  write_changeset pibox-test-gamma oops.huge.md "Oops"
  commit_all "Bad changeset"
  fail_git_diff "--diff-filter=AM"

  run -1 --separate-stderr release check

  assert_stderr_contains "Cannot list the changesets added or edited since"
}

@test "check: fails when git cannot list the images at HEAD" {
  change_image pibox-test-gamma
  commit_all "Change gamma"
  fail_git_ls_tree HEAD

  run -1 --separate-stderr release check

  assert_stderr_contains "Cannot list the images at HEAD"
}

@test "check: fails when git cannot list the images where the branch left origin/main" {
  printf 'notes\n' > "$repo/pibox-test-gamma/README.md"
  commit_all "Docs"
  base=$(git -C "$repo" rev-parse origin/main)
  fail_git_ls_tree "$base"

  run -1 --separate-stderr release check

  assert_stderr_contains "Cannot list the images at $base"
}

@test "check: fails when docker buildx bake cannot read docker-bake.hcl" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma run-true.patch.md "Run true"
  commit_all "Change gamma"
  fail_docker

  run -1 --separate-stderr release check

  assert_stderr_contains "Cannot read docker-bake.hcl at HEAD"
}

@test "check: any argument is a usage error" {
  run -2 --separate-stderr release check pibox-test-alpha

  assert_stderr_contains "check takes no arguments: pibox-test-alpha"
}
