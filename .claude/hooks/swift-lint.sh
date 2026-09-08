#!/bin/bash

set -e

resolve_dir() { [ -n "$1" ] && cd "$1" 2>/dev/null && pwd -P; }

input=$(cat)

file_path=$(jq -r '.tool_input.file_path // empty' <<<"$input" 2>/dev/null)

if [ -z "$file_path" ]; then
  exit 0
fi

if [[ ! "$file_path" =~ \.swift$ ]]; then
  exit 0
fi

if [ ! -f "$file_path" ]; then
  exit 0
fi

# Vendored checkouts and buf-generated sources are not ours to reformat.
case "$file_path" in
  */.build/*) exit 0 ;;
  */Sources/Generated/*) exit 0 ;;
esac

dir=$(resolve_dir "$(dirname "$file_path")") || exit 0
filename=$(basename "$file_path")

cd "$dir" || exit 0

if command -v swiftformat >/dev/null 2>&1; then
  swiftformat --quiet "$filename" >/dev/null 2>&1 || true
fi

package_dir=$dir
while [ "$package_dir" != "/" ] && [ ! -f "$package_dir/Package.swift" ]; do
  package_dir=$(dirname "$package_dir")
done

# Only the SwiftPM package builds headlessly; the app targets need xcodebuild.
[ -f "$package_dir/Package.swift" ] || exit 0

cd "$package_dir" || exit 0

build_output=$(swift build 2>&1) || {
  echo "SWIFT BUILD ERROR in $package_dir:" >&2
  echo "$build_output" | grep -E "error:" | head -20 >&2
  exit 2
}

exit 0
