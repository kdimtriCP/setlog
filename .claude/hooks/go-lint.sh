#!/bin/bash

set -e

resolve_dir() { [ -n "$1" ] && cd "$1" 2>/dev/null && pwd -P; }

input=$(cat)

file_path=$(jq -r '.tool_input.file_path // empty' <<<"$input" 2>/dev/null)

if [ -z "$file_path" ]; then
  exit 0
fi

if [[ ! "$file_path" =~ \.go$ ]]; then
  exit 0
fi

if [ ! -f "$file_path" ]; then
  exit 0
fi

dir=$(resolve_dir "$(dirname "$file_path")") || exit 0
filename=$(basename "$file_path")
project_dir=$(resolve_dir "$CLAUDE_PROJECT_DIR") || project_dir=""

module_dir=$dir
while [ "$module_dir" != "/" ] && [ ! -f "$module_dir/go.mod" ]; do
  module_dir=$(dirname "$module_dir")
done
[ -f "$module_dir/go.mod" ] && project_dir=$module_dir

cd "$dir" || exit 0

goimports -w "$filename" 2>/dev/null || true

golangci-lint run --config="$project_dir/.golangci.yml" --fix "$filename" >/dev/null 2>&1 || true

if [[ "$file_path" =~ _test\.go$ ]]; then
  exit 0
fi

[ -n "$project_dir" ] || exit 0
cd "$project_dir" || exit 0

case "$dir" in
  "$project_dir") rel_dir="" ;;
  "${project_dir%/}"/*) rel_dir="${dir#"${project_dir%/}"/}" ;;
  *) exit 0 ;;
esac
if [ -n "$rel_dir" ]; then
  target="./$rel_dir/..."
else
  target="./..."
fi

build_output=$(GOFLAGS=-mod=readonly go build "$target" 2>&1) || {
  echo "BUILD ERROR in $target:" >&2
  echo "$build_output" | head -20 >&2
  exit 2
}

exit 0
