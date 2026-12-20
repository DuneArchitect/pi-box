load ../helpers/fast

# Three synthetic images: beta-tools builds on alpha through a `target:`
# context, and gamma builds on beta-tools through a baseImage arg. Each has a
# Dockerfile, and the fixture is pushed to origin/main before switching to a
# feature branch
setup() {
  make_synthetic_repo
  write_version pibox-test-gamma 0.1.0
  for image in pibox-test-alpha pibox-test-beta-tools pibox-test-gamma; do
    printf 'FROM scratch\n' > "$repo/images/$image/$image.dockerfile"
  done
  write_bake '{"target": {
    "pibox-test-alpha": {"context": "images/pibox-test-alpha"},
    "pibox-test-beta-tools": {"context": "images/pibox-test-beta-tools", "contexts": {"dunearchitect/pi-box:pibox-test-alpha": "target:pibox-test-alpha"}},
    "pibox-test-gamma": {"context": "images/pibox-test-gamma", "args": {"baseImage": "dunearchitect/pi-box:pibox-test-beta-tools"}}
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

# Make a material change to an image
# usage: change_image <image>
change_image() {
  printf 'RUN true\n' >> "$repo/images/$1/$1.dockerfile"
}

fail_git_diff() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  cat > "$stub_dir/git" <<EOF
#!/bin/sh
case " \$* " in
  *" diff --name-only "*) printf 'fatal: stub git diff failure\n' >&2; exit 128 ;;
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

  assert_no_stderr
}

@test "check: fails when an image has a material change but no changeset" {
  change_image pibox-test-gamma
  commit_all "Change gamma"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
  assert_stderr_contains "bin/release add pibox-test-gamma --patch"
}

@test "check: passes when an image with a material change has a changeset" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma run-true.patch.md "Run true"
  commit_all "Change gamma"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a changeset outside images/ does not count" {
  change_image pibox-test-gamma
  mkdir -p "$repo/pibox-test-gamma/.changeset"
  printf 'Run true\n' > "$repo/pibox-test-gamma/.changeset/run-true.patch.md"
  commit_all "Change gamma"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
}

@test "check: changes to a directory outside images/ named like an image are not material changes" {
  mkdir -p "$repo/pibox-test-gamma"
  printf 'version: "0.1.0"\n' > "$repo/pibox-test-gamma/pibox-test-gamma.yaml"
  printf 'FROM scratch\n' > "$repo/pibox-test-gamma/pibox-test-gamma.dockerfile"
  commit_all "Add a root-level gamma directory"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: changes only to *.md, scout/, and examples/ are not material changes" {
  printf 'notes\n' > "$repo/images/pibox-test-gamma/README.md"
  mkdir -p "$repo/images/pibox-test-gamma/scout" "$repo/examples"
  printf 'scan\n' > "$repo/images/pibox-test-gamma/scout/scan.txt"
  printf 'FROM scratch\n' > "$repo/examples/demo.dockerfile"
  commit_all "Docs"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a new file in an image's directory is a material change" {
  printf 'echo hi\n' > "$repo/images/pibox-test-gamma/entrypoint.sh"
  commit_all "Add entrypoint"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
}

@test "check: a deleted file in an image's directory is a material change" {
  rm "$repo/images/pibox-test-gamma/pibox-test-gamma.dockerfile"
  commit_all "Remove gamma's Dockerfile"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
}

@test "check: a file with a non-ASCII name is a material change" {
  printf 'echo hi\n' > "$repo/images/pibox-test-gamma/café.sh"
  commit_all "Add café"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
}

@test "check: refuses a file name git must quote" {
  printf 'echo hi\n' > "$repo/images/pibox-test-gamma/tab"$'\t'"name.sh"
  write_changeset pibox-test-gamma add-file.patch.md "Add a file"
  commit_all "Add a file with a tab in its name"

  run -1 --separate-stderr release check

  assert_error unquotable-path '"images/pibox-test-gamma/tab\tname.sh"'
}

@test "check: a changeset already pending on origin/main does not count" {
  git -C "$repo" switch -q main
  write_changeset pibox-test-gamma earlier.patch.md "Earlier change"
  commit_and_push "Earlier changeset"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-gamma
  commit_all "Change gamma"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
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

@test "check: downstream images need a changeset at least as large as the changed image's" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-beta-tools
  assert_stderr_contains "bin/release add pibox-test-beta-tools --minor"
  assert_error downstream-changeset pibox-test-gamma
  assert_stderr_contains "bin/release add pibox-test-gamma --minor"
}

@test "check: a downstream image's changeset smaller than required fails" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.patch.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-beta-tools
  assert_stderr_contains "bin/release add pibox-test-beta-tools --minor"
  refute_error pibox-test-gamma
}

@test "check: a larger changeset on an image raises what its downstream images need" {
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.patch.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.major.md "Remove a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-gamma
  assert_stderr_contains "bin/release add pibox-test-gamma --major"
}

@test "check: passes when every downstream image has a large enough changeset" {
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
  printf 'FROM scratch\n' > "$repo/images/pibox-test-delta/pibox-test-delta.dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "images/pibox-test-delta", "contexts": {"dunearchitect/pi-box:pibox-test-alpha": "target:pibox-test-alpha"}, "args": {"baseImage": "dunearchitect/pi-box:pibox-test-gamma"}}'
  commit_and_push "Add delta"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.patch.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.patch.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.major.md "Remove a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-delta
  assert_stderr_contains "bin/release add pibox-test-delta --major"
}

@test "check: an image linked only through a build arg other than baseImage needs a downstream changeset" {
  git -C "$repo" switch -q main
  write_version pibox-test-delta 0.1.0
  printf 'FROM scratch\n' > "$repo/images/pibox-test-delta/pibox-test-delta.dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "images/pibox-test-delta", "args": {"toolsImage": "dunearchitect/pi-box:pibox-test-alpha@sha256:0000000000000000000000000000000000000000000000000000000000000000"}}'
  commit_and_push "Add delta"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.minor.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-delta
  assert_stderr_contains "bin/release add pibox-test-delta --minor"
}

@test "check: a build arg naming an image in another registry does not link images" {
  git -C "$repo" switch -q main
  write_version pibox-test-delta 0.1.0
  printf 'FROM scratch\n' > "$repo/images/pibox-test-delta/pibox-test-delta.dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "images/pibox-test-delta", "args": {"toolsImage": "example.com/dunearchitect/pi-box:pibox-test-alpha"}}'
  commit_and_push "Add delta"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.minor.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a build arg naming a dunearchitect/pi-box image through docker.io links images" {
  git -C "$repo" switch -q main
  write_version pibox-test-delta 0.1.0
  printf 'FROM scratch\n' > "$repo/images/pibox-test-delta/pibox-test-delta.dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "images/pibox-test-delta", "args": {"toolsImage": "docker.io/dunearchitect/pi-box:pibox-test-alpha"}}'
  commit_and_push "Add delta"
  git -C "$repo" switch -q -C feature
  change_image pibox-test-alpha
  write_changeset pibox-test-alpha new-tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools new-tool.minor.md "Add a tool"
  write_changeset pibox-test-gamma new-tool.minor.md "Add a tool"
  commit_all "Change alpha"

  run -1 --separate-stderr release check

  assert_error downstream-changeset pibox-test-delta
  assert_stderr_contains "bin/release add pibox-test-delta --minor"
}

@test "check: refuses a build arg naming a dunearchitect/pi-box image that is not in this repo" {
  edit_bake '.target["pibox-test-gamma"].args.toolsImage = "dunearchitect/pi-box:pibox-test-alpha_0.1.0"'
  write_changeset pibox-test-gamma pin-tools.patch.md "Pin the tools image"
  commit_all "Pin gamma's tools to a published tag"

  run -1 --separate-stderr release check

  assert_error unknown-image pibox-test-gamma
  assert_stderr_contains "toolsImage names dunearchitect/pi-box:pibox-test-alpha_0.1.0, which is not an image in this repo"
}

@test "check: a change to an image's target in docker-bake.hcl is a material change to that image" {
  edit_bake '.target["pibox-test-gamma"].platforms = ["linux/arm64"]'
  commit_all "Change gamma's target"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-gamma
  refute_error pibox-test-alpha
}

@test "check: a change to docker-bake.hcl that resolves the same is not a material change" {
  edit_bake '.group = {}'
  commit_all "Reformat docker-bake.hcl"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: a new image needs a changeset, and may add its own Kit descriptor" {
  write_version pibox-test-delta 0.0.0
  printf 'FROM scratch\n' > "$repo/images/pibox-test-delta/pibox-test-delta.dockerfile"
  edit_bake '.target["pibox-test-delta"] = {"context": "images/pibox-test-delta"}'
  commit_all "Add delta"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-delta
  refute_error images/pibox-test-delta/pibox-test-delta.yaml

  write_changeset pibox-test-delta add-delta.minor.md "Add delta"
  commit_all "Add delta changeset"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: removing kind from a Workload Kit descriptor is material" {
  git -C "$repo" switch -q main
  printf 'kind: workload\n' >> "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  commit_and_push "Add a Workload Kit descriptor"
  git -C "$repo" switch -q -C feature
  awk '$0 !~ /^kind:/' "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml" > "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml.new"
  mv "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml.new" "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  commit_all "Remove Workload Kit kind"

  run -1 --separate-stderr release check

  assert_error missing-changeset pibox-test-alpha
}

@test "check: a non-build YAML change is not material" {
  printf 'description: Not a build input\n' >> "$repo/images/pibox-test-gamma/pibox-test-gamma.yaml"
  commit_all "Add non-build YAML field"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: refuses edits to an existing image's Kit descriptor version or CHANGELOG.md" {
  git -C "$repo" switch -q main
  printf '## 0.1.0\n' > "$repo/images/pibox-test-alpha/CHANGELOG.md"
  commit_and_push "Add a changelog"
  git -C "$repo" switch -q -C feature
  write_version pibox-test-gamma 0.2.0
  printf '## 0.2.0\n' > "$repo/images/pibox-test-alpha/CHANGELOG.md"
  commit_all "Bump by hand"

  run -1 --separate-stderr release check

  assert_error edited-release-file images/pibox-test-gamma/pibox-test-gamma.yaml
  assert_error edited-release-file images/pibox-test-alpha/CHANGELOG.md
}

@test "check: refuses a changeset name without a valid size" {
  write_changeset pibox-test-gamma oops.huge.md "Oops"
  commit_all "Bad changeset"

  run -1 --separate-stderr release check

  assert_error invalid-changeset-name images/pibox-test-gamma/.changeset/oops.huge.md
}

@test "check: refuses a changeset name starting with a dot, which cut would skip" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma .hidden.patch.md "Hidden"
  commit_all "Hidden changeset"

  run -1 --separate-stderr release check

  assert_error hidden-changeset images/pibox-test-gamma/.changeset/.hidden.patch.md
}

@test "check: refuses a changeset with an empty body" {
  write_changeset pibox-test-gamma empty.patch.md ""
  commit_all "Empty changeset"

  run -1 --separate-stderr release check

  assert_error empty-changeset images/pibox-test-gamma/.changeset/empty.patch.md
}

@test "check: refuses a README.md in .changeset/" {
  mkdir -p "$repo/images/pibox-test-gamma/.changeset"
  printf 'notes\n' > "$repo/images/pibox-test-gamma/.changeset/README.md"
  commit_all "Changeset notes"

  run -1 --separate-stderr release check

  assert_error invalid-changeset-name images/pibox-test-gamma/.changeset/README.md
}

@test "check: a changeset without a material change passes" {
  write_changeset pibox-test-gamma pick-up-upstream.patch.md "Pick up upstream fixes"
  commit_all "Changeset only"

  run -0 --separate-stderr release check

  assert_no_stderr
}

@test "check: refuses with uncommitted changes, including untracked files" {
  write_changeset pibox-test-gamma run-true.patch.md "Run true"

  run -1 --separate-stderr release check

  assert_error dirty-tree
}

@test "check: under GitHub Actions, annotates the changed file and writes a job summary" {
  change_image pibox-test-alpha
  commit_all "Change alpha"
  summary=$BATS_TEST_TMPDIR/summary.md

  GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY=$summary run -1 --separate-stderr release check

  assert_line --partial "::error file=images/pibox-test-alpha/pibox-test-alpha.dockerfile::[missing-changeset] pibox-test-alpha:"
  assert_line --partial "::error::[downstream-changeset] pibox-test-beta-tools:"
  run grep -E '^\| pibox-test-gamma \|.*bin/release add pibox-test-gamma --patch' "$summary"
  assert_success
}

@test "check: under GitHub Actions, a passing check writes a job summary" {
  summary=$BATS_TEST_TMPDIR/summary.md

  GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY=$summary run -0 --separate-stderr release check

  [[ -s $summary ]] || fail "expected a job summary at $summary"
  run grep -F -- '- [' "$summary"
  assert_failure
}

@test "check: refuses when origin/main is missing" {
  git -C "$repo" remote remove origin

  run -1 --separate-stderr release check

  assert_error no-merge-base origin/main
}

@test "check: fails when git cannot list the changed files" {
  change_image pibox-test-gamma
  commit_all "Change gamma"
  fail_git_diff

  run -1 --separate-stderr release check

  assert_error diff-failed
}

@test "check: fails when docker buildx bake cannot read docker-bake.hcl" {
  change_image pibox-test-gamma
  write_changeset pibox-test-gamma run-true.patch.md "Run true"
  commit_all "Change gamma"
  fail_docker

  run -1 --separate-stderr release check

  assert_error bake-read-failed docker-bake.hcl
}

@test "check: any argument is a usage error" {
  run -2 --separate-stderr release check pibox-test-alpha

  assert_error unexpected-argument pibox-test-alpha
}
