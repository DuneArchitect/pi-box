# bats file_tags=mixin-kits
load ../helpers/fast

setup() {
  hook=$PROJECT_ROOT/mixins/vim/resolve-args
  [[ -x $hook ]] || fail "expected an executable resolve-args hook at mixins/vim/resolve-args"
  vim_version=9.2.1509
  vim_commit=$(printf '%040d' 1)
  tag_object=$(printf '%040d' 2)
  amd64_sha=$(printf '%064d' 3)
  arm64_sha=$(printf '%064d' 4)
  archive=$BATS_TEST_TMPDIR/vim.tar.gz
  printf 'fake Vim source archive for checksum testing\n' > "$archive"
  archive_sha=$(sha256_file "$archive")
  stub_curl
  write_vim_tags
  write_vim_ref
  write_vim_tag
  write_fzf_release
}

sha256_file() {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

stub_curl() {
  local stub_dir=$BATS_TEST_TMPDIR/stub-bin
  curl_log=$BATS_TEST_TMPDIR/curl.log
  tags_json=$BATS_TEST_TMPDIR/vim-tags.json
  ref_json=$BATS_TEST_TMPDIR/vim-ref.json
  tag_json=$BATS_TEST_TMPDIR/vim-tag.json
  fzf_json=$BATS_TEST_TMPDIR/fzf-release.json
  failed_url=$BATS_TEST_TMPDIR/failed-url
  mkdir -p "$stub_dir"
  : > "$curl_log"
  cat > "$stub_dir/curl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> '$curl_log'
url=
output=
previous=
for arg; do
  case \$arg in
    https://*) url=\$arg ;;
    -o) previous=-o; continue ;;
    *)
      if [ "\$previous" = -o ]; then
        output=\$arg
      fi
      previous=
      continue
      ;;
  esac
  previous=
done
if [ -f '$failed_url' ] && grep -Fxq "\$url" '$failed_url'; then
  printf 'curl: simulated request failure for %s\n' "\$url" >&2
  exit 22
fi
case \$url in
  'https://api.github.com/repos/vim/vim/tags?per_page=100') response='$tags_json' ;;
  'https://api.github.com/repos/vim/vim/git/ref/tags/'*) response='$ref_json' ;;
  'https://api.github.com/repos/vim/vim/git/tags/'*) response='$tag_json' ;;
  'https://api.github.com/repos/junegunn/fzf/releases/latest') response='$fzf_json' ;;
  'https://github.com/vim/vim/archive/'*.tar.gz)
    [ -n "\$output" ] || { echo 'expected an output file for the Vim archive' >&2; exit 2; }
    cp '$archive' "\$output"
    exit 0
    ;;
  *) printf 'unexpected URL: %s\n' "\$url" >&2; exit 2 ;;
esac
cat "\$response"
EOF
  chmod +x "$stub_dir/curl"
  PATH=$stub_dir:$PATH
}

write_vim_tags() {
  jq -n --arg commit "$vim_commit" '
    [
      {name: "v9.2.9", commit: {sha: ("1" * 40)}},
      {name: "v9.2.99", commit: {sha: ("2" * 40)}},
      {name: "v9.2.100", commit: {sha: ("3" * 40)}},
      {name: "v9.2.1509", commit: {sha: $commit}},
      {name: "v10.0.0-rc.1", commit: {sha: ("4" * 40)}}
    ]
  ' > "$tags_json"
}

write_vim_ref() {
  jq -n --arg tag "v$vim_version" --arg object "$tag_object" '
    {ref: ("refs/tags/" + $tag), object: {sha: $object, type: "tag"}}
  ' > "$ref_json"
}

write_vim_tag() {
  jq -n --arg tag "v$vim_version" --arg commit "$vim_commit" '
    {tag: $tag, object: {sha: $commit, type: "commit"}, verification: {verified: true}}
  ' > "$tag_json"
}

write_fzf_release() {
  jq -n --arg amd64 "$amd64_sha" --arg arm64 "$arm64_sha" '
    def digest($n): "sha256:" + ("\($n)" * 64);
    {
      tag_name: "v0.75.0",
      assets: [
        {name: "fzf_0.75.0_checksums.txt", digest: digest("9")},
        {name: "fzf-0.75.0-linux_amd64.tar.gz", digest: "sha256:\($amd64)"},
        {name: "fzf-0.75.0-linux_arm64.tar.gz", digest: "sha256:\($arm64)"},
        {name: "fzf-0.75.0-linux_armv7.tar.gz", digest: digest("8")}
      ]
    }
  ' > "$fzf_json"
}

assert_no_build_args() {
  run --separate-stderr "$hook"

  assert_failure
  refute_output
}

@test "resolve-args: selects the latest stable Vim tag numerically and resolves checksummed fzf archives" {
  run -0 --separate-stderr "$hook"

  assert_output "VIM_VERSION=$vim_version
VIM_SHA256=$archive_sha
FZF_VERSION=0.75.0
FZF_SHA256_AMD64=$amd64_sha
FZF_SHA256_ARM64=$arm64_sha"
  assert_equal "$(grep -c 'api.github.com/repos/vim/vim/tags' "$curl_log")" 1
  assert_equal "$(grep -F -c "api.github.com/repos/vim/vim/git/ref/tags/v$vim_version" "$curl_log")" 1
  assert_equal "$(grep -c 'api.github.com/repos/junegunn/fzf/releases/latest' "$curl_log")" 1
  assert_equal "$(grep -F -c "github.com/vim/vim/archive/refs/tags/v$vim_version.tar.gz" "$curl_log")" 1
}

@test "resolve-args: selects a zero-padded Vim patch tag and keeps its padding in VIM_VERSION" {
  vim_version=9.3.0005
  jq -n --arg commit "$vim_commit" '
    [
      {name: "v9.2.1509", commit: {sha: ("1" * 40)}},
      {name: "v9.3.0000", commit: {sha: ("2" * 40)}},
      {name: "v9.3.0005", commit: {sha: $commit}}
    ]
  ' > "$tags_json"
  write_vim_ref
  write_vim_tag

  run -0 --separate-stderr "$hook"

  assert_line "VIM_VERSION=9.3.0005"
  assert_equal "$(grep -F -c "github.com/vim/vim/archive/refs/tags/v9.3.0005.tar.gz" "$curl_log")" 1
}

@test "resolve-args: fails if the Vim tags response has no stable version tags" {
  jq -n '[{name: "v9.3.0-rc.1", commit: {sha: ("1" * 40)}}]' > "$tags_json"

  assert_no_build_args
  assert_stderr_contains "no stable Vim version tags found"
}

@test "resolve-args: rejects an unverified Vim tag signature" {
  jq '.verification.verified = false' "$tag_json" > "$tag_json.new"
  mv "$tag_json.new" "$tag_json"

  assert_no_build_args
  assert_stderr_contains "is not a verified signature"
}

@test "resolve-args: fails when either fzf Linux release archive is missing" {
  jq 'del(.assets[] | select(.name == "fzf-0.75.0-linux_arm64.tar.gz"))' "$fzf_json" > "$fzf_json.new"
  mv "$fzf_json.new" "$fzf_json"

  assert_no_build_args
  assert_stderr_contains "no unique SHA-256 digest for fzf 0.75.0 linux/arm64"
}

@test "resolve-args: rejects an fzf release archive without a valid digest" {
  jq '(.assets[] | select(.name == "fzf-0.75.0-linux_amd64.tar.gz") | .digest) = null' "$fzf_json" > "$fzf_json.new"
  mv "$fzf_json.new" "$fzf_json"

  assert_no_build_args
  assert_stderr_contains "no unique SHA-256 digest for fzf 0.75.0 linux/amd64"
}

@test "resolve-args: prints no build args when the Vim source archive cannot be downloaded" {
  printf '%s\n' "https://github.com/vim/vim/archive/refs/tags/v$vim_version.tar.gz" > "$failed_url"

  assert_no_build_args
  assert_stderr_contains "cannot download Vim v$vim_version source archive"
}
