#!/bin/bash

set -e

input=$(cat)

file_path=$(jq -r '.tool_input.file_path // empty' <<<"$input" 2>/dev/null)

if [ -z "$file_path" ]; then
  exit 0
fi

case "$file_path" in
  */xcuserdata/*|*.xcuserstate|*/xcschememanagement.plist|*/DerivedData/*|*/.build/*)
    jq -n --arg p "$file_path" '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: ("Xcode per-user state and build output are not source: " + $p + ". These belong in .gitignore, not in a commit.")
      }
    }'
    exit 0
    ;;
esac

exit 0
