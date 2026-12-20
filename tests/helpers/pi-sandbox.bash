source "${BASH_SOURCE[0]%/*}/integration.bash"

PI_AGENT_DIR_IN_SANDBOX=/home/agent/.pi/agent
WORKSPACE_IN_SANDBOX=/home/agent/workspace

kit_descriptor() {
  local cached=$BATS_FILE_TMPDIR/$1.descriptor.json
  [[ -s $cached ]] || image_annotation "$1" vnd.docker.sandbox.kit.descriptor > "$cached"
  cat "$cached"
}

kit_descriptors() {
  local kit descriptor
  for kit in "$@"; do
    descriptor=$(kit_descriptor "$kit")
    [[ -n $descriptor ]] || fail "expected $kit to carry a Kit descriptor"
    printf '%s\n' "$descriptor"
  done
}

tmpfs_volume_paths() {
  jq -r '.capabilities[] | select(.type == "com.docker.sandbox/volume@1" and .config.tmpfs == true) | .config.path' <<< "$1"
}

lifecycle_entries() {
  jq -c --arg field "$2" '.capabilities[] | select(.type == "com.docker.sandbox/lifecycle@1") | .config[$field][]?' <<< "$1"
}

expand_kit_env() {
  jq --arg env "$2" '
    ($env | split("\n") | map(capture("^(?<key>[^=]+)=(?<value>.*)$")) | from_entries) as $vars
    | .capabilities[] |= if has("config") then
        .config |= walk(
          if type == "string" then
            gsub("\\$\\{\\{\\s*kit\\.env\\.(?<name>[A-Za-z_][A-Za-z0-9_]*)\\s*\\}\\}"; $vars[.name] // error("kit.env.\(.name) is not set"))
          else . end
        )
      else . end
  ' <<< "$1"
}

start_pi_sandbox() {
  local pi_agent_dir=$1 workspace=$2 descriptors container_env path
  shift 2
  local env_args=(${sandbox_pi_agent_dir:+--env "PI_CODING_AGENT_DIR=$sandbox_pi_agent_dir"})
  container_env=$(docker run --rm "${env_args[@]}" --entrypoint env "$1") \
    || fail "cannot read the container environment of $1"
  descriptors=$(kit_descriptors "$@") || return 1
  descriptors=$(expand_kit_env "$descriptors" "$container_env") \
    || fail "cannot expand kit.env references in the Kit descriptors of $*"
  local run_args=(
    --detach
    "${env_args[@]}"
    --mount "type=bind,source=$pi_agent_dir,target=${sandbox_pi_agent_dir:-$PI_AGENT_DIR_IN_SANDBOX}"
    --mount "type=bind,source=$workspace,target=$WORKSPACE_IN_SANDBOX"
  )
  while IFS= read -r path; do
    run_args+=(--tmpfs "$path")
  done < <(tmpfs_volume_paths "$descriptors")
  sandbox=$(docker run "${run_args[@]}" --entrypoint sleep "$1" infinity) \
    || fail "cannot start a sandbox from $1"
  write_lifecycle_files "$descriptors"
  run_startup_hooks "$descriptors"
}

stop_pi_sandbox() {
  [[ -z ${sandbox-} ]] || docker rm --force "$sandbox" > /dev/null
}

write_lifecycle_files() {
  local file path
  while IFS= read -r file; do
    path=$(jq -r .path <<< "$file")
    jq -j '.content // ""' <<< "$file" \
      | docker exec --interactive --user agent "$sandbox" sh -c 'mkdir -p "$(dirname "$1")" && cat > "$1"' sh "$path" \
      || fail "cannot write lifecycle file $path"
  done < <(lifecycle_entries "$1" files)
}

run_startup_hooks() {
  local hook command
  while IFS= read -r hook; do
    command=$(jq -er '.command | strings' <<< "$hook") \
      || fail "only string startup commands are supported: $hook"
    docker exec --user "$(jq -r '.user // "agent"' <<< "$hook")" "$sandbox" sh -c "$command" \
      || fail "startup hook failed: $(jq -r '.description // .command' <<< "$hook")"
  done < <(lifecycle_entries "$1" startup)
}

pi_in_sandbox() {
  docker exec --user agent --workdir "$WORKSPACE_IN_SANDBOX" "$sandbox" pi "$@"
}
