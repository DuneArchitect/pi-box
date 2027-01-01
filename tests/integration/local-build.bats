load ../helpers/integration

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
  write_distinct_mixin_kit_versions
}

setup() {
  cd "$repo"
}

teardown() {
  if owns_tags; then
    local tags
    tags=$(local_build_tags && published_tags)
    remove_tags $tags
  fi
  docker image rm vim-mixin-runtime-agent-shell vim-mixin-runtime-agent-shell-docker \
    crystal-mixin-runtime-pi crystal-mixin-runtime-pi-docker \
    python3-mixin-runtime-pi python3-mixin-runtime-pi-docker > /dev/null 2>&1 || true
}

# bats test_tags=mixin-kits
@test "build: builds every image under its bare name, without tags in any published repository" {
  assert_mixin_kits_in "$repo"
  build_showing_steps "$BATS_TEST_TMPDIR" build

  images=$(images_in "$repo")
  for image in $images; do
    assert_image_exists "$image"
  done
  assert_equal "$(published_tags)" ""
}

@test "build <image>: builds only the named image" {
  build_showing_steps "$BATS_TEST_TMPDIR" build agent-shell

  assert_image_exists agent-shell
  refute_image_exists agent-shell-docker
  assert_equal "$(pibox_tags)" ""
}

@test "build pi: the kit image carries its descriptor annotation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi

  assert_image_exists pi
  run -0 image_annotation_keys pi
  assert_line vnd.docker.sandbox.kit.descriptor
}

@test "build pi: the kit image carries its own OCI labels, not agent-shell's" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi

  assert_equal "$(image_label pi org.opencontainers.image.title)" "pi"
  assert_equal "$(image_label pi org.opencontainers.image.description)" "sbx Workload Kit running the Pi coding agent on agent-shell"
  assert_equal "$(image_label pi org.opencontainers.image.base.name)" "dunearchitect/pi-box:agent-shell"
}

@test "build pi: the kit image builds on the agent-shell just built, not the published one" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi

  assert_builds_on pi agent-shell
}

@test "build pi-docker: the kit image carries its descriptor annotation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  assert_image_exists pi-docker
  run -0 image_annotation_keys pi-docker
  assert_line vnd.docker.sandbox.kit.descriptor
}

@test "build pi-docker: the Kit descriptor requests the in-sandbox Docker Engine" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  run -0 jq -r '.capabilities[].type' <<< "$(image_annotation pi-docker vnd.docker.sandbox.kit.descriptor)"
  assert_line com.docker.sandbox/dockerd@1
}

@test "build pi-docker: the Kit descriptor marks dockerd@1 optional and requests privileged@1" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  run -0 jq -r '.capabilities[] | select(.type == "com.docker.sandbox/dockerd@1") | .optional' <<< "$(image_annotation pi-docker vnd.docker.sandbox.kit.descriptor)"
  assert_output true

  run -0 jq -r '.capabilities[].type' <<< "$(image_annotation pi-docker vnd.docker.sandbox.kit.descriptor)"
  assert_line com.docker.sandbox/privileged@1
}

@test "build pi-docker: the kit image asks runtimes without dockerd@1 to start the engine" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  assert_equal "$(image_label pi-docker com.docker.sandboxes.start-docker)" "true"
}

@test "build pi-docker: the Kit descriptor allows image pulls from Docker registries, but not pushes" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  run -0 jq -r '
    [.capabilities[] | select(.type == "com.docker.sandbox/network-policy@2")
      | .config.runtime.allow[] | if type == "string" then {hosts: [.]} else . end
      | (.methods // ["any"] | join(",")) as $methods
      | .hosts[] | select(test("(^|[.])docker[.](io|com):|^dhi[.]io:"))
      | "\(.) \($methods)"]
    | sort[]
  ' <<< "$(image_annotation pi-docker vnd.docker.sandbox.kit.descriptor)"
  assert_output "auth.docker.io:443 GET,HEAD
dhi.io:443 GET,HEAD
production.cloudfront.docker.com:443 GET,HEAD
registry-1.docker.io:443 GET,HEAD"
}

@test "build pi-docker: the kit image carries its own OCI labels, not agent-shell-docker's" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  assert_equal "$(image_label pi-docker org.opencontainers.image.title)" "pi-docker"
  assert_equal "$(image_label pi-docker org.opencontainers.image.description)" "sbx Workload Kit running the Pi coding agent on agent-shell-docker"
  assert_equal "$(image_label pi-docker org.opencontainers.image.base.name)" "dunearchitect/pi-box:agent-shell-docker"
}

@test "build pi-docker: the kit image builds on the agent-shell-docker just built, not the published one" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-docker

  assert_builds_on pi-docker agent-shell-docker
}

@test "build pi-kit-context: the image holds only the extension source, at /opt/pi-kit-context/index.ts" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi-kit-context

  assert_equal "$(image_files pi-kit-context)" opt/pi-kit-context/index.ts
}

@test "build pi pi-docker: each kit image carries the pi-kit-context just built, and agent-owned Kit context directories" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker

  local kit
  for kit in pi pi-docker; do
    assert_equal "$(docker run --rm --entrypoint cat "$kit" /opt/pi-kit-context/index.ts)" "$(<"$repo/extensions/pi-kit-context/index.ts")"
    run -0 docker run --rm --entrypoint stat "$kit" -c '%U %n' \
      /home/agent/.local/share/pi-kit-context \
      /home/agent/.local/share/pi-kit-context/workload \
      /home/agent/.local/share/pi-kit-context/mixins
    assert_output "agent /home/agent/.local/share/pi-kit-context
agent /home/agent/.local/share/pi-kit-context/workload
agent /home/agent/.local/share/pi-kit-context/mixins"
  done
}

@test "build pi pi-docker: each Kit descriptor mounts pi-kit-context on tmpfs, copies it in on startup, and writes its Kit context" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker

  local kit descriptor
  for kit in pi pi-docker; do
    descriptor=$(image_annotation "$kit" vnd.docker.sandbox.kit.descriptor)
    jq -e '
      [.capabilities[] | select(.type == "com.docker.sandbox/volume@1" and .config.path == "${{ kit.env.PI_CODING_AGENT_DIR }}/extensions/pi-kit-context")]
      | length == 1 and .[0].config.tmpfs == true
    ' <<< "$descriptor" > /dev/null || fail "expected $kit to mount a tmpfs volume at extensions/pi-kit-context in the Pi agent directory"
    jq -e '
      [.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.startup[]?
        | select(.user == "0" and .env == ["PI_CODING_AGENT_DIR"] and ((.command | if type == "array" then join(" ") else . end) | contains("cp -R /opt/pi-kit-context/. \"$PI_CODING_AGENT_DIR/extensions/pi-kit-context/\"")) and ((.command | if type == "array" then join(" ") else . end) | contains("chown -R agent:agent \"$PI_CODING_AGENT_DIR/extensions/pi-kit-context\"")))]
      | length == 1
    ' <<< "$descriptor" > /dev/null || fail "expected $kit to copy pi-kit-context into its tmpfs volume on startup, as root, then hand it to agent"
    run -0 jq -r '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.files[].path' <<< "$descriptor"
    assert_output "/home/agent/.local/share/pi-kit-context/workload/$kit.md"
  done
}

@test "build pi pi-docker: each kit image sets up the Pi agent directory, PATH, and a persistent sessions volume" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker

  local kit
  for kit in pi pi-docker; do
    run -0 docker run --rm --entrypoint printenv "$kit" PI_CODING_AGENT_DIR
    assert_output /home/agent/.pi/agent
    run -0 docker run --rm --entrypoint sh "$kit" -c 'printf "%s\n" "${PATH##*:}"; command -v pi'
    assert_output "/home/agent/.pi/agent/bin
/home/agent/.local/bin/pi"
    jq -e '
      [.capabilities[] | select(.type == "com.docker.sandbox/volume@1" and .config.path == "${{ kit.env.PI_CODING_AGENT_DIR }}/sessions")]
      | length == 1 and .[0].config.tmpfs != true
    ' <<< "$(image_annotation "$kit" vnd.docker.sandbox.kit.descriptor)" > /dev/null \
      || fail "expected $kit to keep Pi sessions on a persistent volume in the Pi agent directory"
  done
}

@test "build pi-docker: its Kit context repeats pi's Kit context and adds the Docker Engine" {
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker

  local pi_context pi_docker_context
  pi_context=$(jq -r '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.files[0].content' <<< "$(image_annotation pi vnd.docker.sandbox.kit.descriptor)")
  pi_docker_context=$(jq -r '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.files[0].content' <<< "$(image_annotation pi-docker vnd.docker.sandbox.kit.descriptor)")
  [[ -n $pi_context && $pi_docker_context == "$pi_context"* ]] || fail "expected pi-docker's Kit context to start with pi's"
  [[ $pi_docker_context == *"Docker Engine"* ]] || fail "expected pi-docker's Kit context to describe the Docker Engine"
}

# Wrap the GitHub Mixin Kit's resolve-args hook, once per file, so tests can read
# the gh release each build resolved
# usage: capture_github_mixin_args
# sets: github_resolved (the capture file), filled by a first run of the hook if empty
capture_github_mixin_args() {
  github_resolved=$BATS_FILE_TMPDIR/github-mixin.resolved
  [[ -e $repo/mixins/github/resolve-args.real ]] \
    || capture_resolve_args mixins/github "$github_resolved"
  [[ -s $github_resolved ]] || "$repo/mixins/github/resolve-args" > /dev/null
}

capture_vim_mixin_args() {
  vim_resolved=$BATS_FILE_TMPDIR/vim-mixin.resolved
  [[ -e $repo/mixins/vim/resolve-args.real ]] \
    || capture_resolve_args mixins/vim "$vim_resolved"
}

# usage: assert_mixin_kit_descriptor <image>
# fails: if the kit image has no descriptor annotation, or it is not a Mixin Kit at the image's version
assert_mixin_kit_descriptor() {
  run -0 image_annotation_keys "$1"
  assert_line vnd.docker.sandbox.kit.descriptor
  local descriptor
  descriptor=$(image_annotation "$1" vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r .kind <<< "$descriptor")" mixin
  assert_equal "$(jq -r .version <<< "$descriptor")" "$(version_in "$repo" "$1")"
}

# bats test_tags=mixin-kits
@test "build github-mixin: the kit image is a Mixin Kit at github-mixin's version" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  assert_image_exists github-mixin
  assert_mixin_kit_descriptor github-mixin
}

# bats test_tags=mixin-kits
@test "build github-mixin: provides its Kit context to pi-kit-context, and declares no agent-context" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  local descriptor
  descriptor=$(image_annotation github-mixin vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r '[.capabilities[].type | select(startswith("com.docker.sandbox/agent-context@"))] | length' <<< "$descriptor")" 0
  run -0 jq -r '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.files[] | select(.path == "/home/agent/.local/share/pi-kit-context/mixins/github-mixin.md") | .content' <<< "$descriptor"
  assert_line "## GitHub"
}


# bats test_tags=mixin-kits
@test "build creds-openai: the kit image is a Mixin Kit at creds-openai's version" {
  build_showing_steps "$BATS_TEST_TMPDIR" build creds-openai

  assert_image_exists creds-openai
  assert_mixin_kit_descriptor creds-openai
}

# bats test_tags=mixin-kits
@test "build creds-openai: OPENAI_API_KEY is a fixed sk- placeholder, and the key is only injected by the proxy" {
  build_showing_steps "$BATS_TEST_TMPDIR" build creds-openai

  local descriptor placeholder api_key
  descriptor=$(image_annotation creds-openai vnd.docker.sandbox.kit.descriptor)
  placeholder=$(jq -c '.args[]? | select(.env == "OPENAI_API_KEY")' <<< "$descriptor")
  assert_equal "$(jq -r .default <<< "$placeholder")" sk-proxy-managed
  assert_equal "$(jq -c .enum <<< "$placeholder")" '["sk-proxy-managed"]'

  api_key=$(jq -c '.capabilities[] | select(.type == "com.docker.sandbox/credential@1") | .config.apiKey' <<< "$descriptor")
  assert_equal "$(jq -r 'has("name")' <<< "$api_key")" false
  assert_equal "$(jq -r .proxyManaged <<< "$api_key")" true
  assert_equal "$(jq -r '.inject | map(.domain) | join(",")' <<< "$api_key")" api.openai.com
}

# bats test_tags=mixin-kits
@test "build creds-openai-account: the kit image is a Mixin Kit that keeps account tokens on the host" {
  build_showing_steps "$BATS_TEST_TMPDIR" build creds-openai-account

  assert_image_exists creds-openai-account
  assert_mixin_kit_descriptor creds-openai-account

  local descriptor credential
  descriptor=$(image_annotation creds-openai-account vnd.docker.sandbox.kit.descriptor)
  credential=$(jq -c '.capabilities[] | select(.type == "com.docker.sandbox/credential@1") | .config' <<< "$descriptor")
  assert_equal "$(jq -r .service <<< "$credential")" openai-account
  assert_equal "$(jq -r 'has("apiKey")' <<< "$credential")" false
  assert_equal "$(jq -r '.oauth.tokenEndpoint | .host + .path' <<< "$credential")" auth.openai.com/api/accounts/oauth/token
  assert_equal "$(jq -r '.oauth.resourceHosts | join(",")' <<< "$credential")" api.openai.com
  assert_equal "$(jq -r '.oauth.passthrough // false' <<< "$credential")" false
  assert_equal "$(jq -r '.oauth.sentinels | (.accessToken | length > 0) and (.refreshToken | length > 0)' <<< "$credential")" true
}

# bats test_tags=mixin-kits
@test "build creds-opencode: the kit image is a Mixin Kit at creds-opencode's version" {
  build_showing_steps "$BATS_TEST_TMPDIR" build creds-opencode

  assert_image_exists creds-opencode
  assert_mixin_kit_descriptor creds-opencode
}

# bats test_tags=mixin-kits
@test "build network-policy-mixin: contributes only the five runtime GET allowances" {
  build_showing_steps "$BATS_TEST_TMPDIR" build network-policy-mixin

  assert_image_exists network-policy-mixin
  assert_mixin_kit_descriptor network-policy-mixin

  local descriptor
  descriptor=$(image_annotation network-policy-mixin vnd.docker.sandbox.kit.descriptor)
  run -0 jq -e '.capabilities | length == 1 and (.[0] | .type == "com.docker.sandbox/network-policy@2" and
    .config == {runtime: {allow: [{hosts: [
      "docs.docker.com:443",
      "codeload.github.com:443",
      "deb.debian.org:443",
      "dhi.io:443",
      "release-assets.githubusercontent.com:443"
    ], methods: ["GET"]}]}})' <<< "$descriptor"
}

# bats test_tags=mixin-kits
@test "build vim-mixin: includes resolved Vim and fzf, OSC 52 support, and no host settings or plugins" {
  capture_vim_mixin_args
  build_showing_steps "$BATS_TEST_TMPDIR" build vim-mixin

  local vim_version fzf_version
  vim_version=$(resolved_arg "$vim_resolved" VIM_VERSION)
  fzf_version=$(resolved_arg "$vim_resolved" FZF_VERSION)
  assert_image_exists vim-mixin
  assert_mixin_kit_descriptor vim-mixin

  local files descriptor wrapper path
  files=$(image_files vim-mixin | grep -v '^usr/share/sandbox/kit/')
  for path in \
    opt/vim/bin/vim \
    usr/local/bin/vim \
    usr/local/bin/vi \
    usr/local/bin/view \
    usr/local/bin/vimdiff \
    usr/local/bin/ex \
    usr/local/bin/rview \
    usr/local/bin/rvim \
    usr/local/bin/xxd \
    usr/local/bin/fzf; do
    grep -qxF "$path" <<< "$files" || fail "expected $path in vim-mixin"
  done
  grep -Eq '^opt/vim/share/vim/[^/]+/pack/dist/opt/osc52/plugin/osc52\.vim$' <<< "$files" \
    || fail "expected Vim's OSC 52 provider in the bundled runtime"
  ! grep -Eq '^(home/agent/\.vim(/|$)|home/agent/\.vimrc$)' <<< "$files" \
    || fail "the Mixin image must not contain host Vim files"

  descriptor=$(image_annotation vim-mixin vnd.docker.sandbox.kit.descriptor)
  wrapper=$(jq -r '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config.files[] | select(.path == "/home/agent/.vimrc") | .content' <<< "$descriptor")
  [[ $wrapper == *"/home/agent/.vim/vimrc"* ]] || fail "expected the generic wrapper to load the host vimrc"
  [[ $wrapper != *"/home/agent/.vim/.vimrc"* ]] || fail "the wrapper must load ~/.vim/vimrc, the path Vim itself reads, not ~/.vim/.vimrc"
  [[ $wrapper == *"let &undodir = l:state . '/undo//'"* ]] || fail "expected the wrapper to keep undo files outside the read-only mount"
  [[ $wrapper == *"g:osc52_force_avail = 1"* ]] || fail "expected the wrapper to enable the OSC 52 provider"
  [[ $wrapper != *"FocusGained"* ]] || fail "the wrapper must not request the host clipboard on focus"
  [[ $wrapper != *"OceanicNext"* ]] || fail "personal settings must not be in the Mixin descriptor"
  assert_equal "$(jq -r '[.capabilities[].type] | any(. == "com.docker.sandbox/host-mount@1" or . == "com.docker.sandbox/clipboard@1")' <<< "$descriptor")" false
  run -0 jq -r '.provides[]' <<< "$descriptor"
  assert_output "vim@$vim_version
fzf@$fzf_version"
}

# bats test_tags=mixin-kits
@test "build vim-mixin: Vim and fzf run on both Base images with their runtime libraries" {
  capture_vim_mixin_args
  build_showing_steps "$BATS_TEST_TMPDIR" build agent-shell agent-shell-docker vim-mixin

  local dockerfile base tag vim_version fzf_version
  vim_version=$(resolved_arg "$vim_resolved" VIM_VERSION)
  fzf_version=$(resolved_arg "$vim_resolved" FZF_VERSION)
  dockerfile=$BATS_TEST_TMPDIR/vim-runtime.Dockerfile
  cat > "$dockerfile" <<'EOF'
ARG BASE_IMAGE
ARG VIM_VERSION
ARG FZF_VERSION
FROM ${BASE_IMAGE}
ARG VIM_VERSION
ARG FZF_VERSION
COPY --from=vim-mixin /opt/vim /opt/vim
COPY --from=vim-mixin /usr/local/bin /usr/local/bin
RUN set -eu \
    && vim --version | grep -q '+clipboard_provider' \
    && actual_vim_version=$(vim -Nu NONE -n -i NONE -es \
         -c 'call writefile([printf("%d.%d.%04d", v:versionlong / 1000000, (v:versionlong / 10000) % 100, v:versionlong % 10000)], "/tmp/vim-version")' \
         -c 'qa!' \
         && cat /tmp/vim-version) \
    && test "$actual_vim_version" = "$VIM_VERSION" \
    && test "$(fzf --version | awk '{print $1}')" = "$FZF_VERSION" \
    && ldd /opt/vim/bin/vim | tee /tmp/vim-ldd \
    && ! grep -q 'not found' /tmp/vim-ldd
EOF

  for base in agent-shell agent-shell-docker; do
    tag=vim-mixin-runtime-$base
    run -0 --separate-stderr docker buildx build --load \
      --tag "$tag" \
      --build-arg "BASE_IMAGE=$base" \
      --build-arg "VIM_VERSION=$vim_version" \
      --build-arg "FZF_VERSION=$fzf_version" \
      --file "$dockerfile" "$BATS_TEST_TMPDIR"
    docker image rm "$tag" > /dev/null
  done
}

@test "build crystal-mixin: the agent can compile and run Crystal offline on both Workload Kits" {
  local resolved=$BATS_FILE_TMPDIR/crystal-mixin.resolved
  if [[ ! -e $repo/mixins/crystal/resolve-args.real ]]; then
    capture_resolve_args mixins/crystal "$resolved"
  fi
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker crystal-mixin

  local version descriptor workload tag
  version=$(resolved_arg "$resolved" CRYSTAL_VERSION)
  assert_mixin_kit_descriptor crystal-mixin
  descriptor=$(image_annotation crystal-mixin vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r '.provides[]' <<< "$descriptor")" "crystal@$version"

  cat > "$BATS_TEST_TMPDIR/Dockerfile" <<'EOF'
ARG WORKLOAD
FROM ${WORKLOAD}
COPY --from=crystal-mixin /opt/crystal /opt/crystal
COPY --from=crystal-mixin /usr/local/bin /usr/local/bin
EOF

  for workload in pi pi-docker; do
    tag=crystal-mixin-runtime-$workload
    run -0 --separate-stderr docker buildx build --load --tag "$tag" \
      --build-arg "WORKLOAD=$workload" "$BATS_TEST_TMPDIR"
    run -0 --separate-stderr docker run --rm --network=none --entrypoint sh "$tag" -ec '
      test "$(id -un)" = agent
      reported=$(crystal --version)
      test "$(printf "%s\n" "$reported" | awk "NR == 1 {print \$2}")" = "$1"
      shards --version
      cd "$(mktemp -d)"
      printf "%s\n" '\''puts "Hello from Crystal"'\'' > hello.cr
      crystal build hello.cr -o hello
      ./hello
    ' sh "$version"
    assert_line 'Hello from Crystal'
    docker image rm "$tag" > /dev/null
  done
}

@test "build python3-mixin: the agent can run CPython, pip, and venv offline on both Workload Kits" {
  local resolved=$BATS_FILE_TMPDIR/python3-mixin.resolved
  if [[ ! -e $repo/mixins/python3/resolve-args.real ]]; then
    capture_resolve_args mixins/python3 "$resolved"
  fi
  build_showing_steps "$BATS_TEST_TMPDIR" build pi pi-docker python3-mixin

  local version descriptor workload tag
  version=$(resolved_arg "$resolved" PYTHON3_VERSION)
  assert_mixin_kit_descriptor python3-mixin
  descriptor=$(image_annotation python3-mixin vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r '.provides[]' <<< "$descriptor")" "python3@$version"

  cat > "$BATS_TEST_TMPDIR/Dockerfile" <<'EOF'
ARG WORKLOAD
FROM ${WORKLOAD}
COPY --from=python3-mixin /opt/python3 /opt/python3
COPY --from=python3-mixin /usr/local/bin /usr/local/bin
EOF

  for workload in pi pi-docker; do
    tag=python3-mixin-runtime-$workload
    run -0 --separate-stderr docker buildx build --load --tag "$tag" \
      --build-arg "WORKLOAD=$workload" "$BATS_TEST_TMPDIR"
    run -0 --separate-stderr docker run --rm --network=none --entrypoint sh "$tag" -ec '
      test "$(id -un)" = agent
      test "$(python3 --version)" = "Python $1"
      cd "$(mktemp -d)"
      touch pip.py
      pip3 --version | grep -q "^pip .* from /opt/python3/"
      python3 -m venv .venv
      .venv/bin/pip3 --version
      .venv/bin/python -c "import sqlite3, ssl, sys; assert sys.prefix != sys.base_prefix"
    ' sh "$version"
    docker image rm "$tag" > /dev/null
  done
}

# bats test_tags=mixin-kits
@test "build github-mixin: the repository stays a kit arg chosen at sandbox creation" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  run -0 --separate-stderr docker buildx bake --print github-mixin
  assert_equal "$(jq -r '.target["github-mixin"].args // {} | has("repo")' <<< "$output")" false

  local descriptor
  descriptor=$(image_annotation github-mixin vnd.docker.sandbox.kit.descriptor)
  assert_equal "$(jq -r '.args.repo.required' <<< "$descriptor")" true
  assert_equal "$(jq -r '.capabilities[] | select(.type == "com.docker.sandbox/credential@1") | .config.service' <<< "$descriptor")" 'github-${{ kit.args.repo }}'
  # Every other arg is resolved at build time, so only repo is still referenced
  assert_equal "$(jq -r '[.. | strings | scan("\\$\\{\\{ *kit\\.args\\.([A-Za-z0-9_]+)") | .[0]] | unique | .[]' <<< "$descriptor")" repo
}

# bats test_tags=mixin-kits
@test "build github-mixin: /usr/local/bin/gh is the only file added outside the kit's descriptor directory" {
  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  assert_equal "$(image_files github-mixin | grep -v '^usr/share/sandbox/kit/')" usr/local/bin/gh
}

# bats test_tags=mixin-kits
@test "build github-mixin: installs the gh release resolve-args printed, which no source file names" {
  capture_github_mixin_args

  build_showing_steps "$BATS_TEST_TMPDIR" build github-mixin

  local gh_version amd64 arm64 value
  gh_version=$(resolved_arg "$github_resolved" GH_VERSION)
  amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)
  arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)
  [[ -n $gh_version && -n $amd64 && -n $arm64 ]] || fail "expected resolve-args to print GH_VERSION, GH_SHA256_AMD64, and GH_SHA256_ARM64
printed: $(<"$github_resolved")"
  for value in "$gh_version" "$amd64" "$arm64"; do
    run -1 grep -rnF --exclude='*.md' -e "$value" "$repo/mixins/github" "$repo/docker-bake.hcl"
  done
  assert_equal "$(image_gh_version github-mixin)" "$gh_version"
  run -0 jq -r '.provides[]' <<< "$(image_annotation github-mixin vnd.docker.sandbox.kit.descriptor)"
  assert_line "gh@$gh_version"
}

# bats test_tags=mixin-kits
@test "build github-mixin: an archive that does not match its digest fails the build, on each platform" {
  capture_github_mixin_args
  local gh_version amd64 arm64 variable platform
  gh_version=$(resolved_arg "$github_resolved" GH_VERSION)
  amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)
  arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)

  for row in "GH_SHA256_AMD64 linux/amd64" "GH_SHA256_ARM64 linux/arm64"; do
    read -r variable platform <<< "$row"

    # env applies assignments in order, so the wrong digest replaces the resolved one
    run --separate-stderr env \
      "GITHUB_MIXIN_VERSION=$(version_in "$repo" github-mixin)" \
      "GH_VERSION=$gh_version" "GH_SHA256_AMD64=$amd64" "GH_SHA256_ARM64=$arm64" \
      "$variable=$(printf '%064d' 0)" \
      docker buildx bake --progress=plain --load --set "github-mixin.platform=$platform" github-mixin
    assert_failure
    assert_stderr_contains "digest mismatch"
    refute_image_exists github-mixin
  done
}

# bats test_tags=mixin-kits
@test "github-mixin.yaml: has no fallback for ghVersion, ghSha256Amd64, or ghSha256Arm64" {
  capture_github_mixin_args
  local args=(
    "ghVersion=$(resolved_arg "$github_resolved" GH_VERSION)"
    "ghSha256Amd64=$(resolved_arg "$github_resolved" GH_SHA256_AMD64)"
    "ghSha256Arm64=$(resolved_arg "$github_resolved" GH_SHA256_ARM64)"
  )
  local build=(docker buildx build --progress=plain --load -t github-mixin -f "$repo/mixins/github/github-mixin.yaml")

  # With every arg, the descriptor builds, so each failure below is the missing arg
  run -0 --separate-stderr "${build[@]}" "${args[@]/#/--build-arg=}" "$repo/mixins/github"
  remove_tags github-mixin

  local missing arg build_args
  for missing in ghVersion ghSha256Amd64 ghSha256Arm64; do
    build_args=()
    for arg in "${args[@]}"; do
      [[ ${arg%%=*} == "$missing" ]] || build_args+=("--build-arg=$arg")
    done

    run --separate-stderr "${build[@]}" "${build_args[@]}" "$repo/mixins/github"
    assert_failure
    grep -E 'ERROR' <<< "$stderr" | grep -qF -- "$missing" \
      || fail "expected an ERROR line naming $missing
stderr: $stderr"
    refute_image_exists github-mixin
  done
}
