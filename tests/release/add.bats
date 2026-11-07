load ../helpers/fast

setup() {
  make_synthetic_repo
}

assert_changeset_path() {
  [[ $1 =~ ^$2/\.changeset/[^/]+\.$3\.md$ ]] \
    || fail "expected a $3 changeset path under $2/.changeset/, got: $1"
}

assert_valid_slug() {
  local name=${1##*/}
  local slug=${name%.*.md}
  [[ $slug =~ ^[a-z0-9-]{1,40}$ ]] \
    || fail "expected the changeset name before .<size>.md to be 1-40 of [a-z0-9-], got: $slug"
}

@test "add: writes a changeset with the description and prints its path" {
  run -0 --separate-stderr release add pibox-test-alpha --patch --description "Refresh CA bundle"

  assert_changeset_path "$output" pibox-test-alpha patch
  assert_equal "$(<"$repo/$output")" "Refresh CA bundle"
  assert_no_stderr
}

@test "add: the Release size names the changeset's size" {
  for size in patch minor major; do
    run -0 release add pibox-test-alpha "--$size" --description "Change at $size"
    assert_changeset_path "$output" pibox-test-alpha "$size"
  done
}

@test "add: accepts its arguments in any order" {
  run -0 release add --description "Refresh CA bundle" --minor pibox-test-beta-tools

  assert_changeset_path "$output" pibox-test-beta-tools minor
}

@test "add: creates the image's .changeset directory when it is missing" {
  run -0 release add pibox-test-alpha --patch --description "Refresh CA bundle"

  [[ -f $repo/$output ]]
}

@test "add: a missing Release size is a usage error" {
  run -2 --separate-stderr release add pibox-test-alpha --description "Refresh CA bundle"

  assert_stderr_contains "give one of --patch, --minor, or --major"
  assert_no_changesets pibox-test-alpha
}

@test "add: more than one Release size is a usage error" {
  for sizes in "--patch --minor" "--major --major"; do
    run -2 release add pibox-test-alpha $sizes --description "Refresh CA bundle"
  done

  assert_no_changesets pibox-test-alpha
}

@test "add: a name that is not an image is a usage error" {
  mkdir "$repo/docs"
  write_version .hidden 0.1.0

  for name in nope docs .hidden pibox-test-alpha/../pibox-test-beta-tools; do
    run -2 --separate-stderr release add "$name" --patch --description "Refresh CA bundle"
    assert_stderr_contains "unknown image: $name"
  done
}

@test "add: more than one image is a usage error" {
  run -2 --separate-stderr release add pibox-test-alpha pibox-test-beta-tools --patch --description "Refresh CA bundle"

  assert_stderr_contains "add takes at most one image"
  assert_no_changesets pibox-test-alpha
  assert_no_changesets pibox-test-beta-tools
}

@test "add: an unknown option is a usage error" {
  run -2 --separate-stderr release add pibox-test-alpha --patch --bogus

  assert_stderr_contains "unknown option: --bogus"
}

@test "add: --description without a message is a usage error" {
  run -2 --separate-stderr release add pibox-test-alpha --patch --description
  assert_stderr_contains "--description requires a message"

  run -2 --separate-stderr release add pibox-test-alpha --patch --description ""
  assert_stderr_contains "--description requires a message"

  assert_no_changesets pibox-test-alpha
}

@test "add: a whitespace-only --description is a usage error" {
  run -2 release add pibox-test-alpha --patch --description "   "

  assert_no_changesets pibox-test-alpha
}

@test "add: without an image, uses the image whose top directory it runs from" {
  cd "$repo/pibox-test-beta-tools"

  run -0 release add --patch --description "Refresh CA bundle"

  assert_changeset_path "$output" pibox-test-beta-tools patch
}

@test "add: without an image, outside an image's top directory is a usage error that lists the images" {
  mkdir "$repo/pibox-test-alpha/scout"

  for dir in "$repo" "$repo/pibox-test-alpha/scout" "$BATS_TEST_TMPDIR"; do
    cd "$dir"
    run -2 --separate-stderr release add --patch --description "Refresh CA bundle"
    assert_stderr_contains "images: pibox-test-alpha pibox-test-beta-tools"
  done

  assert_no_changesets pibox-test-alpha
}

@test "add: without --description, prompts on stderr and uses the trimmed answer" {
  run -0 --separate-stderr release add pibox-test-alpha --patch < <(printf '  Refresh CA bundle  \n')

  assert_changeset_path "$output" pibox-test-alpha patch
  assert_equal "$(<"$repo/$output")" "Refresh CA bundle"
  assert_stderr_contains "One-line changelog description"
}

@test "add: an empty answer to the prompt aborts without writing a changeset" {
  run -1 release add pibox-test-alpha --patch < /dev/null
  run -1 release add pibox-test-alpha --patch < <(printf '\n')
  run -1 release add pibox-test-alpha --patch < <(printf '   \n')

  assert_no_changesets pibox-test-alpha
}

@test "add: names the changeset with a valid filename of at most 40 characters" {
  for description in \
    "Refresh CA bundle" \
    "Fix: CVE-2026-1234 (openssl) & curl!!" \
    "Mise à jour du paquet ünïcode" \
    "Update every single tool in the image to the latest available release" \
    "!!!"; do
    run -0 release add pibox-test-alpha --patch --description "$description"
    assert_valid_slug "$output"
    assert_equal "$(<"$repo/$output")" "$description"
  done
}

@test "add: never overwrites an existing changeset" {
  run -0 release add pibox-test-alpha --patch --description "Refresh CA bundle"
  first=$output
  run -0 release add pibox-test-alpha --patch --description "Refresh CA bundle"
  second=$output

  assert_not_equal "$first" "$second"
  assert_equal "$(<"$repo/$first")" "Refresh CA bundle"
  assert_equal "$(<"$repo/$second")" "Refresh CA bundle"
}

@test "add: does not stage or commit the changeset" {
  before=$(head_commit)

  run -0 release add pibox-test-alpha --patch --description "Refresh CA bundle"
  changeset=$output

  assert_equal "$(head_commit)" "$before"
  git -C "$repo" diff --cached --quiet
  run -0 git -C "$repo" ls-files --others
  assert_line "$changeset"
}
