load ../helpers/fast

setup() {
  hook=$PROJECT_ROOT/mixins/python3/resolve-args
  export PYTHON3_RELEASE_FIXTURE=$BATS_TEST_TMPDIR/release.json
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/curl" <<'EOF'
#!/bin/sh
for arg; do :; done
[ "$arg" = https://api.github.com/repos/astral-sh/python-build-standalone/releases/latest ] || exit 1
cat "$PYTHON3_RELEASE_FIXTURE"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
  export PATH=$BATS_TEST_TMPDIR/bin:$PATH
  amd64_sha=$(printf '%064d' 1)
  arm64_sha=$(printf '%064d' 2)
  jq -n --arg amd64 "$amd64_sha" --arg arm64 "$arm64_sha" '
    def asset($version; $arch; $sha):
      {name: "cpython-\($version)+20261215-\($arch)-unknown-linux-gnu-install_only_stripped.tar.gz",
       digest: "sha256:\($sha)"};
    {tag_name: "20261215", assets: [
      asset("3.15.10"; "x86_64"; $amd64),
      asset("3.15.10"; "aarch64"; $arm64),
      asset("3.15.9"; "x86_64"; $arm64),
      asset("3.15.9"; "aarch64"; $amd64),
      asset("3.16.0a1"; "x86_64"; $amd64),
      asset("3.16.0a1"; "aarch64"; $arm64),
      asset("3.16.0t"; "x86_64"; $amd64),
      asset("3.16.0t"; "aarch64"; $arm64),
      asset("3.16.0"; "x86_64_v3"; $amd64),
      (asset("3.16.0"; "x86_64"; $amd64) | .name |= sub("-gnu-"; "-musl-"))
    ]}
  ' > "$PYTHON3_RELEASE_FIXTURE"
}

@test "resolve-args: selects the newest stable CPython 3 version and both archive digests" {
  run -0 --separate-stderr "$hook"

  assert_output "PYTHON3_VERSION=3.15.10
PYTHON3_BUILD_TAG=20261215
PYTHON3_SHA256_AMD64=$amd64_sha
PYTHON3_SHA256_ARM64=$arm64_sha"
}

@test "resolve-args: rejects an unavailable python-build-standalone release" {
  rm "$PYTHON3_RELEASE_FIXTURE"
  run -1 --separate-stderr "$hook"

  refute_output
  assert_stderr_contains "cannot read the latest python-build-standalone release"
}

@test "resolve-args: rejects invalid or incomplete CPython releases without printing build args" {
  cp "$PYTHON3_RELEASE_FIXTURE" "$BATS_TEST_TMPDIR/original.json"
  for filter in \
    '.tag_name += "-rc.1"' \
    '.assets |= .[4:]' \
    'del(.assets[1])' \
    '.assets += [.assets[1]]' \
    'del(.assets[0].digest)' \
    '.assets[1].digest = "sha256:abc123"' \
    '.assets[1].name |= sub("20261215"; "20261214")'; do
    jq "$filter" "$BATS_TEST_TMPDIR/original.json" > "$PYTHON3_RELEASE_FIXTURE"
    run --separate-stderr "$hook"

    assert_failure
    refute_output
  done
}
