# bats file_tags=mixin-kits
load ../helpers/fast

setup() {
  hook=$PROJECT_ROOT/mixins/github/resolve-args
  [[ -x $hook ]] || fail "expected an executable resolve-args hook at mixins/github/resolve-args"
  amd64_sha=a476449fa9625413c54a3734eded62e9e480e49f421ff08e7f3b3879c059a033
  arm64_sha=5e8a0c51e1a8345f36bd0b8bb88604b6a5388df16f3ab3e3b9b6d794fa223a67
  stub_curl
  write_release v2.107.0
}

stub_curl() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  curl_log=$BATS_TEST_TMPDIR/curl.log
  response_body=$BATS_TEST_TMPDIR/response.json
  response_status=$BATS_TEST_TMPDIR/response.status
  unreachable=$BATS_TEST_TMPDIR/unreachable
  mkdir -p "$stub_dir"
  : > "$curl_log"
  printf '200\n' > "$response_status"
  cat > "$stub_dir/curl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> '$curl_log'
if [ -e '$unreachable' ]; then
  printf 'curl: (6) Could not resolve host: api.github.com\n' >&2
  exit 6
fi
status=\$(cat '$response_status')
fail=false
with_body=false
for arg; do
  case \$arg in
    --fail) fail=true ;;
    --fail-with-body) fail=true; with_body=true ;;
    --*) ;;
    -*f*) fail=true ;;
  esac
done
if [ "\$status" -ge 400 ] && \$fail; then
  \$with_body && cat '$response_body'
  printf 'curl: (22) The requested URL returned error: %s\n' "\$status" >&2
  exit 22
fi
cat '$response_body'
EOF
  chmod +x "$stub_dir/curl"
  PATH=$stub_dir:$PATH
}

write_release() {
  jq -n --arg tag "$1" --arg amd64 "$amd64_sha" --arg arm64 "$arm64_sha" '
    def decoy($n): "sha256:" + ("\($n)" * 64);
    ($tag | ltrimstr("v")) as $version
    | {
        tag_name: $tag,
        name: "GitHub CLI \($version)",
        assets: [
          {name: "gh_\($version)_checksums.txt", digest: decoy(1)},
          {name: "gh_\($version)_linux_386.tar.gz", digest: decoy(2)},
          {name: "gh_\($version)_linux_amd64.deb", digest: decoy(3)},
          {name: "gh_\($version)_linux_amd64.rpm", digest: decoy(4)},
          {name: "gh_\($version)_linux_amd64.tar.gz", digest: "sha256:\($amd64)"},
          {name: "gh_\($version)_linux_arm64.deb", digest: decoy(5)},
          {name: "gh_\($version)_linux_arm64.tar.gz", digest: "sha256:\($arm64)"},
          {name: "gh_\($version)_linux_armv6.tar.gz", digest: decoy(6)},
          {name: "gh_\($version)_macOS_arm64.zip", digest: decoy(7)}
        ]
      }
    | .assets |= map(. + {browser_download_url: "https://github.com/cli/cli/releases/download/\($tag)/\(.name)"})
  ' > "$response_body"
}

edit_release() {
  jq "$1" "$response_body" > "$response_body.new"
  mv "$response_body.new" "$response_body"
}

assert_prints_no_build_args() {
  run --separate-stderr "$hook"

  assert_failure
  refute_output
}

@test "resolve-args: reads the gh version and both archive digests from one releases API response" {
  run -0 --separate-stderr "$hook"

  assert_output "GH_VERSION=2.107.0
GH_SHA256_AMD64=$amd64_sha
GH_SHA256_ARM64=$arm64_sha"
  assert_equal "$(wc -l < "$curl_log" | tr -d ' ')" 1
  assert_equal "$(grep -c 'api\.github\.com/repos/cli/cli/releases' "$curl_log")" 1
}

@test "resolve-args: prints no build args when the GitHub releases API is unreachable" {
  touch "$unreachable"

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the GitHub releases API rate limit is exceeded" {
  for status in 403 429; do
    printf '%s\n' "$status" > "$response_status"

    assert_prints_no_build_args
    assert_stderr_contains "rate limit"
  done
}

@test "resolve-args: prints no build args when the GitHub releases API response is empty" {
  : > "$response_body"

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the GitHub releases API response is not JSON" {
  printf '<html>Service Unavailable</html>\n' > "$response_body"

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the latest release tag is not vX.Y.Z" {
  for tag in nightly 2.107.0 v2.107 v2.107.0-rc.1; do
    write_release "$tag"

    assert_prints_no_build_args
  done
}

@test "resolve-args: prints no build args when the linux amd64 archive is missing" {
  edit_release 'del(.assets[] | select(.name | endswith("_linux_amd64.tar.gz")))'

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the linux arm64 archive is missing" {
  edit_release 'del(.assets[] | select(.name | endswith("_linux_arm64.tar.gz")))'

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the linux amd64 archive has no SHA-256 digest" {
  edit_release '(.assets[] | select(.name | endswith("_linux_amd64.tar.gz")) | .digest) = null'

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when the linux arm64 archive has no SHA-256 digest" {
  edit_release '(.assets[] | select(.name | endswith("_linux_arm64.tar.gz")) | .digest) = null'

  assert_prints_no_build_args
}

@test "resolve-args: prints no build args when two linux amd64 archives share a name" {
  for copy_digest in '"sha256:\("2" * 64)"' null; do
    write_release v2.107.0
    edit_release "(.assets[] | select(.name | endswith(\"_linux_amd64.tar.gz\"))) as \$archive
      | .assets += [\$archive | .digest = $copy_digest]"

    assert_prints_no_build_args
    assert_stderr_contains "2 linux amd64 archives named gh_2.107.0_linux_amd64.tar.gz in gh 2.107.0; expected one"
  done
}

@test "resolve-args: prints no build args when the linux amd64 archive has a malformed digest" {
  for digest in "sha256:${amd64_sha^^}" "sha256:${amd64_sha:0:63}" "sha512:$amd64_sha$amd64_sha"; do
    write_release v2.107.0
    edit_release "(.assets[] | select(.name | endswith(\"_linux_amd64.tar.gz\")) | .digest) = \"$digest\""

    assert_prints_no_build_args
    assert_stderr_contains "no SHA-256 digest for the linux amd64 archive of gh 2.107.0"
  done
}

@test "resolve-args: names the missing linux arm64 archive" {
  edit_release 'del(.assets[] | select(.name | endswith("_linux_arm64.tar.gz")))'

  assert_prints_no_build_args
  assert_stderr_contains "no linux arm64 archive in gh 2.107.0"
}
