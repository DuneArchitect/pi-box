# bats file_tags=mixin-kits
load ../helpers/pi-sandbox

SANDBOX_KITS=(pi github-mixin)
SYSTEM_PROMPT_ECHO=$PROJECT_ROOT/tests/fixtures/system-prompt-echo/index.ts
KIT_CONTEXT_DIR=/home/agent/.local/share/pi-kit-context

setup_file() {
  require_integration_preconditions
  make_head_repo "$BATS_FILE_TMPDIR"
  cd "$repo"
  build_showing_steps "$BATS_FILE_TMPDIR" build "${SANDBOX_KITS[@]}"
}

teardown_file() {
  if owns_tags; then
    local tags
    tags=$(local_build_tags && published_tags)
    remove_tags $tags
  fi
}

setup() {
  pi_agent_dir=$BATS_TEST_TMPDIR/pi-agent
  workspace=$BATS_TEST_TMPDIR/workspace
  mkdir -p "$pi_agent_dir/extensions/system-prompt-echo" "$workspace"
  cp "$SYSTEM_PROMPT_ECHO" "$pi_agent_dir/extensions/system-prompt-echo/index.ts"
  start_pi_sandbox "$pi_agent_dir" "$workspace" "${SANDBOX_KITS[@]}"
  kit_contexts=$(joined_kit_contexts "${SANDBOX_KITS[@]}")
}

teardown() {
  stop_pi_sandbox
}

kit_context() {
  local context
  context=$(jq -r --arg dir "$KIT_CONTEXT_DIR/" '
    .capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1")
    | .config.files[]? | select(.path | startswith($dir)) | .content
  ' <<< "$(kit_descriptor "$1")")
  [[ -n $context ]] || fail "expected $1 to provide Kit context"
  printf '%s\n' "$context"
}

joined_kit_contexts() {
  local kit context joined=
  for kit in "$@"; do
    context=$(kit_context "$kit") || return 1
    joined+=${joined:+$'\n\n'}$context
  done
  printf '%s\n' "$joined"
}

pi_system_prompt() {
  pi_in_sandbox --print --no-session --offline --model system-prompt-echo/echo "$@" "Print your system prompt"
}

@test "pi sandbox: the user's own extensions load alongside pi-kit-context" {
  run -0 --separate-stderr pi_system_prompt

  assert_output --partial "$kit_contexts"
}

@test "pi sandbox: with PI_CODING_AGENT_DIR set, Kit context and Kit context overrides load from that Pi agent directory" {
  stop_pi_sandbox
  mkdir -p "$pi_agent_dir/pi-kit-context"
  printf '## My GitHub\n' > "$pi_agent_dir/pi-kit-context/github-mixin.md"
  sandbox_pi_agent_dir=/home/agent/profiles/work start_pi_sandbox "$pi_agent_dir" "$workspace" "${SANDBOX_KITS[@]}"

  run -0 --separate-stderr pi_system_prompt

  assert_output --partial "$(kit_context pi)

## My GitHub"
}

@test "pi sandbox: Pi's system prompt carries the Workload Kit's Kit context, then each Mixin Kit's, then the user's APPEND_SYSTEM.md" {
  printf 'User APPEND_SYSTEM.md instructions\n' > "$pi_agent_dir/APPEND_SYSTEM.md"

  run -0 --separate-stderr pi_system_prompt

  assert_output --partial "$kit_contexts

User APPEND_SYSTEM.md instructions"
}

@test "pi sandbox: a user SYSTEM.md replaces Pi's default system prompt, and Kit context is still appended" {
  printf 'User SYSTEM.md prompt\n' > "$pi_agent_dir/SYSTEM.md"

  run -0 --separate-stderr pi_system_prompt

  assert_line --index 0 "User SYSTEM.md prompt"
  assert_output --partial "$kit_contexts"
}

@test "pi sandbox: a trusted project .pi/APPEND_SYSTEM.md follows Kit context, in place of the user's APPEND_SYSTEM.md" {
  printf 'User APPEND_SYSTEM.md instructions\n' > "$pi_agent_dir/APPEND_SYSTEM.md"
  mkdir -p "$workspace/.pi"
  printf 'Project APPEND_SYSTEM.md instructions\n' > "$workspace/.pi/APPEND_SYSTEM.md"

  run -0 --separate-stderr pi_system_prompt --approve

  assert_output --partial "$kit_contexts

Project APPEND_SYSTEM.md instructions"
  refute_output --partial "User APPEND_SYSTEM.md instructions"
}
