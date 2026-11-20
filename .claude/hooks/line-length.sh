#!/bin/sh
# PostToolUse hook for Edit and Write: names the lines over 120 characters of the file that was
# written, where it is a file of the project's own. A line that holds a link is left alone.
set -eu

file=$(jq -r '.tool_input.file_path // empty')

case $file in
*/third_party/* | */.zig-cache/* | */zig-out/*) exit 0 ;;
*.zig | *.swift | *.sh | *.md) ;;
*) exit 0 ;;
esac
[ -f "$file" ] || exit 0

long=$(awk 'length > 120 && !/\]\(/ && !/:\/\// { printf "%s%d", (n++ ? ", " : ""), FNR }' "$file")
[ -n "$long" ] || exit 0

jq -n --arg reason "Lines over 120 characters in $file: $long. Keep lines within 120." \
    '{decision: "block", reason: $reason}'
