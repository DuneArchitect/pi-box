load ../helpers/fast

setup() {
  hook=$PROJECT_ROOT/mixins/crystal/resolve-args
  export CRYSTAL_RELEASE_FIXTURE=$BATS_TEST_TMPDIR/release.json
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/curl" <<'EOF'
#!/bin/sh
for arg; do :; done
[ "$arg" = https://api.github.com/repos/crystal-lang/crystal/releases/latest ] || exit 1
cat "$CRYSTAL_RELEASE_FIXTURE"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
  export PATH=$BATS_TEST_TMPDIR/bin:$PATH
  amd64_sha=$(printf '%064d' 1)
  arm64_sha=$(printf '%064d' 2)
  jq -n --arg amd64 "$amd64_sha" --arg arm64 "$arm64_sha" '
    {tag_name: "1.23.0", assets: [
      {name: "crystal-1.23.0-2-linux-x86_64-bundled.tar.gz", digest: "sha256:\($amd64)"},
      {name: "crystal-1.23.0-2-linux-aarch64-bundled.tar.gz", digest: "sha256:\($arm64)"},
      {name: "crystal-1.23.0-2-linux-aarch64.tar.gz"},
      {name: "crystal-1.23.0-2-darwin-universal.tar.gz"}
    ]}
  ' > "$CRYSTAL_RELEASE_FIXTURE"
}

@test "resolve-args: selects the bundled Crystal archive and its digest for each platform" {
  run -0 --separate-stderr "$hook"

  assert_output "CRYSTAL_VERSION=1.23.0
CRYSTAL_PACKAGE_ITERATION=2
CRYSTAL_SHA256_AMD64=$amd64_sha
CRYSTAL_SHA256_ARM64=$arm64_sha"
}

@test "resolve-args: rejects an unavailable Crystal release without printing build args" {
  rm "$CRYSTAL_RELEASE_FIXTURE"
  run -1 --separate-stderr "$hook"

  refute_output
  assert_stderr_contains "cannot read the latest Crystal release"
}

@test "resolve-args: rejects incomplete or ambiguous Crystal archives without printing build args" {
  cp "$CRYSTAL_RELEASE_FIXTURE" "$BATS_TEST_TMPDIR/original.json"
  for filter in \
    '.tag_name += "-rc.1"' \
    'del(.assets[1])' \
    '.assets += [.assets[1]]' \
    '.assets[1].digest = "sha256:abc123"' \
    '.assets[1].name |= sub("-2-linux"; "-3-linux")'; do
    jq "$filter" "$BATS_TEST_TMPDIR/original.json" > "$CRYSTAL_RELEASE_FIXTURE"
    run --separate-stderr "$hook"

    assert_failure
    refute_output
  done
}
