load ../helpers/common

@test "each Kit context file is named after its Kit" {
  images=$("$PROJECT_ROOT/bin/release" images)
  wrong=
  while read -r image dir; do
    descriptor=$PROJECT_ROOT/$dir/$image.yaml
    kind=$(yq '.kind' "$descriptor")
    case $kind in
      workload) expected=workload/$image.md ;;
      mixin) expected=mixins/$image.md ;;
      *) continue ;;
    esac
    paths=$(yq '.capabilities[].config.files[].path | select(. == "*/pi-kit-context/*")' "$descriptor")
    for path in $paths; do
      [[ $path == */pi-kit-context/"$expected" ]] || wrong+="$descriptor: $path, expected $expected"$'\n'
    done
  done <<< "$images"
  [[ -z $wrong ]] || fail "$wrong"
}
