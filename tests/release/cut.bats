load ../helpers/fast

setup() {
  make_synthetic_repo
  git -C "$repo" switch -q -c release/test
  today=$(date -u +%Y-%m-%d)
}

@test "cut: with no pending changesets, there is nothing to release" {
  before=$(head_commit)

  run -0 --separate-stderr release cut

  assert_output "nothing to release"
  assert_equal "$(head_commit)" "$before"
}

@test "cut --dry-run: prints image=version for each image with changesets, in image-name order" {
  write_changeset pibox-test-beta-tools refresh.patch.md "Refresh CA bundle"
  write_changeset pibox-test-alpha add-tool.minor.md "Add a tool"
  commit_and_push_to_main "Add changesets"
  before=$(repo_state)

  run -0 --separate-stderr release cut --dry-run

  assert_output "pibox-test-alpha=0.2.0
pibox-test-beta-tools=1.2.4"
  assert_equal "$(repo_state)" "$before"
}

@test "cut --dry-run: works with uncommitted changes, and leaves them alone" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  printf 'scratch\n' > "$repo/notes.txt"
  before=$(repo_state)

  run -0 release cut --dry-run

  assert_output "pibox-test-alpha=0.1.1"
  assert_equal "$(repo_state)" "$before"
}

@test "cut: patch, minor, and major bump the matching part of the version" {
  for bump in "patch 1.2.4" "minor 1.3.0" "major 2.0.0"; do
    size=${bump% *}
    rm -rf "$repo/images/pibox-test-beta-tools/.changeset"
    write_changeset pibox-test-beta-tools "change.$size.md" "Change"

    run -0 release cut --dry-run
    assert_output "pibox-test-beta-tools=${bump#* }"
  done
}

@test "cut: a release takes the largest pending changeset size per image" {
  write_changeset pibox-test-alpha fix.patch.md "Fix"
  write_changeset pibox-test-alpha tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools fix.patch.md "Fix"
  write_changeset pibox-test-beta-tools removal.major.md "Remove a tool"
  write_changeset pibox-test-beta-tools tool.minor.md "Add a tool"

  run -0 release cut --dry-run

  assert_output "pibox-test-alpha=0.2.0
pibox-test-beta-tools=2.0.0"
}

@test "cut: images without changesets are untouched" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_equal "$(version_in "$repo" pibox-test-beta-tools)" "1.2.3"
  [[ ! -e $repo/images/pibox-test-beta-tools/CHANGELOG.md ]]
  run -0 git -C "$repo" show --name-only --format= HEAD
  refute_output --partial pibox-test-beta-tools
}

@test "cut: writes the new version to image release metadata" {
  write_changeset pibox-test-alpha tool.minor.md "Add a tool"
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_equal "$(version_in "$repo" pibox-test-alpha)" "0.2.0"
}

@test "cut: creates CHANGELOG.md with a dated section for the release" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_equal "$(<"$repo/images/pibox-test-alpha/CHANGELOG.md")" "## 0.1.1 — $today
- Refresh CA bundle"
}

@test "cut: prepends the release to an existing CHANGELOG.md, keeping earlier releases verbatim" {
  printf '## 0.1.0 — 2026-01-01\n- Initial release\n' > "$repo/images/pibox-test-alpha/CHANGELOG.md"
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_equal "$(<"$repo/images/pibox-test-alpha/CHANGELOG.md")" "## 0.1.1 — $today
- Refresh CA bundle

## 0.1.0 — 2026-01-01
- Initial release"
}

@test "cut: a multi-line changeset becomes one bullet with its further lines indented" {
  write_changeset pibox-test-alpha refresh.patch.md "
Refresh CA bundle
Pulls the latest Mozilla roots.

Drops expired intermediates."
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_equal "$(<"$repo/images/pibox-test-alpha/CHANGELOG.md")" "## 0.1.1 — $today
- Refresh CA bundle
  Pulls the latest Mozilla roots.

  Drops expired intermediates."
}

@test "cut: several changesets become separate bullets, ordered by changeset name" {
  write_changeset pibox-test-alpha b-second.patch.md "Second change"
  write_changeset pibox-test-alpha a-first.patch.md "First change"
  commit_and_push_to_main "Add changesets"

  run -0 release cut

  assert_equal "$(<"$repo/images/pibox-test-alpha/CHANGELOG.md")" "## 0.1.1 — $today
- First change

- Second change"
}

@test "cut: consumes the changesets it releases" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"

  run -0 release cut

  assert_no_changesets pibox-test-alpha
  run -0 git -C "$repo" ls-files images/pibox-test-alpha/.changeset
  refute_output
}

@test "cut: makes one release commit naming every released image and version" {
  write_changeset pibox-test-alpha tool.minor.md "Add a tool"
  write_changeset pibox-test-beta-tools refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add changesets"
  before=$(head_commit)

  run -0 --separate-stderr release cut

  assert_output "Release pibox-test-alpha 0.2.0, pibox-test-beta-tools 1.2.4"
  assert_equal "$(git -C "$repo" rev-list --count "$before..HEAD")" 1
  assert_equal "$(git -C "$repo" log -1 --format=%s)" "Release pibox-test-alpha 0.2.0, pibox-test-beta-tools 1.2.4"
  assert_equal "$(git -C "$repo" status --porcelain)" ""
}

@test "cut: refuses on main" {
  git -C "$repo" switch -q main
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"
  before=$(repo_state)

  run -1 --separate-stderr release cut

  assert_error not-on-release-branch "bin/release cut"
  assert_equal "$(repo_state)" "$before"
}

@test "cut: refuses on a branch not named release/*" {
  git -C "$repo" switch -q -c feature
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"
  before=$(repo_state)

  run -1 --separate-stderr release cut

  assert_error not-on-release-branch "bin/release cut"
  assert_equal "$(repo_state)" "$before"
}

@test "cut: refuses when the release branch has commits origin/main does not" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_all "Add a changeset"
  before=$(repo_state)

  run -1 --separate-stderr release cut

  assert_error release-branch-out-of-sync release/test
  assert_equal "$(repo_state)" "$before"
}

@test "cut: fetches origin, so a stale origin/main cannot hide newer commits" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"
  write_changeset pibox-test-beta-tools refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add another changeset"
  git -C "$repo" reset -q --hard HEAD~1
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  before=$(repo_state)

  run -1 --separate-stderr release cut

  assert_error release-branch-out-of-sync release/test
  assert_equal "$(repo_state)" "$before"
}

@test "cut: refuses when origin cannot be fetched" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"
  git -C "$repo" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
  before=$(repo_state)

  run -1 --separate-stderr release cut

  assert_error fetch-failed origin
  assert_equal "$(repo_state)" "$before"
}

@test "cut: commits the release without pushing it" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  commit_and_push_to_main "Add a changeset"
  pushed=$(git -C "$repo" rev-parse origin/main)

  run -0 release cut

  assert_equal "$(git --git-dir="$origin" rev-parse main)" "$pushed"
  assert_not_equal "$(head_commit)" "$pushed"
  run -1 git --git-dir="$origin" rev-parse --verify -q refs/heads/release/test
}

@test "cut --dry-run: works off main without an origin" {
  git -C "$repo" switch -q -c feature
  git -C "$repo" remote remove origin
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"

  run -0 release cut --dry-run

  assert_output "pibox-test-alpha=0.1.1"
}

@test "cut: refuses with uncommitted changes, including untracked files" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  printf 'first\n' > "$repo/notes.md"
  commit_and_push_to_main "Add a changeset and notes"

  printf 'second\n' > "$repo/notes.md"
  run -1 --separate-stderr release cut
  assert_error dirty-tree

  git -C "$repo" checkout -q -- notes.md
  printf 'scratch\n' > "$repo/untracked.txt"
  run -1 --separate-stderr release cut
  assert_error dirty-tree

  assert_equal "$(version_in "$repo" pibox-test-alpha)" "0.1.0"
}

@test "cut: a changeset name without a valid size changes nothing in any image" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  for name in notes.md big.huge.md; do
    rm -rf "$repo/images/pibox-test-beta-tools/.changeset"
    write_changeset pibox-test-beta-tools "$name" "A change"
    commit_and_push_to_main "Add $name"
    before=$(repo_state)

    run -1 --separate-stderr release cut
    assert_error invalid-changeset-name "images/pibox-test-beta-tools/.changeset/$name"
    assert_equal "$(repo_state)" "$before"

    run -1 --separate-stderr release cut --dry-run
    refute_output
  done
}

@test "cut: an empty changeset body changes nothing in any image" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  for body in "" "   "; do
    rm -rf "$repo/images/pibox-test-beta-tools/.changeset"
    write_changeset pibox-test-beta-tools empty.patch.md "$body"
    commit_and_push_to_main "Add an empty changeset"
    before=$(repo_state)

    run -1 --separate-stderr release cut
    assert_error empty-changeset images/pibox-test-beta-tools/.changeset/empty.patch.md
    assert_equal "$(repo_state)" "$before"
  done
}

@test "cut --dry-run: accepts a single-quoted release-metadata version" {
  printf "version: '1.2.3'\n" > "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"

  run -0 --separate-stderr release cut --dry-run

  assert_output "pibox-test-alpha=1.2.4"
  assert_no_stderr
}

@test "cut --dry-run: reads an unquoted YAML version with a comment" {
  printf 'version: 1.2.3 # current release\n' > "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"

  run -0 --separate-stderr release cut --dry-run

  assert_output "pibox-test-alpha=1.2.4"
  assert_no_stderr
}

@test "cut: refuses release metadata with duplicate top-level versions" {
  printf 'version: "1.2.3"\nversion: "1.2.4"\n' > "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"

  run -1 --separate-stderr release cut --dry-run

  assert_error invalid-version images/pibox-test-alpha/pibox-test-alpha.yaml
}

@test "cut: refuses to release an image whose release-metadata version is not a single X.Y.Z line" {
  write_changeset pibox-test-alpha refresh.patch.md "Refresh CA bundle"
  for version in "1.2" "01.2.3" "1.2.3
1.2.4" "v1.2.3"; do
    write_version pibox-test-alpha "$version"
    commit_and_push_to_main "Set version"
    before=$(repo_state)

    run -1 --separate-stderr release cut
    assert_error invalid-version images/pibox-test-alpha/pibox-test-alpha.yaml
    assert_equal "$(repo_state)" "$before"
  done

  : > "$repo/images/pibox-test-alpha/pibox-test-alpha.yaml"
  commit_and_push_to_main "Empty release metadata"
  run -1 --separate-stderr release cut
  assert_error invalid-version images/pibox-test-alpha/pibox-test-alpha.yaml
}

@test "cut: an unknown option or any image argument is a usage error" {
  run -2 --separate-stderr release cut --bogus
  assert_error unknown-option --bogus

  run -2 --separate-stderr release cut pibox-test-alpha
  assert_error unexpected-argument pibox-test-alpha
}

@test "cut: ignores files in .changeset that are not .md" {
  write_changeset pibox-test-alpha notes.txt "Not a changeset"
  commit_and_push_to_main "Add notes"

  run -0 release cut

  assert_output "nothing to release"
}
