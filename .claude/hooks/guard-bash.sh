#!/bin/sh
# PreToolUse hook for Bash: refuses the commands CLAUDE.md rules out, with the rule as the reason.
#
#   a suite or the smoke test outside tools/slot.sh
#   an edit of a file by sed, perl or python
#   a shell loop that waits for a command
set -eu

command=$(jq -r '.tool_input.command // empty')

deny() {
    jq -n --arg reason "$1" '{hookSpecificOutput: {
        hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
    exit 0
}

matches() {
    printf '%s' "$command" | grep -Eq -e "$1"
}

# Where a command starts: at the start, or after `;`, `&`, `|` or `(`, with `time` before it or not.
start='(^|[;&|(])[[:space:]]*(time +)?'
suite="${start}zig build (test|smoke)([^-[:alnum:]]|\$)"
smoke="${start}([^[:space:]]*/)?smoke\\.sh"
# What is quoted is no command: a pattern of grep or a commit's message may name a suite.
bare=$(printf '%s' "$command" | sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g")
# `smoke.sh --list` prints the names of the parts and runs none.
bare=$(printf '%s' "$bare" | sed -E 's/smoke\.sh +--list([[:space:];&|)]|$)/\1/g')
if printf '%s' "$bare" | grep -Eq -e "$suite|$smoke"; then
    deny "Run a suite and the smoke test in a slot: tools/slot.sh test zig build test, in uim/ \
../tools/slot.sh test zig build test, tools/slot.sh smoke zig build smoke. In the background, and \
wait for the notification. zig build test-fast needs no slot."
fi

if matches '(^|[^[:alnum:]_])sed +(-[[:alnum:]]+ +)*-[[:alnum:]]*i|perl +(-[[:alnum:]]+ +)*-[[:alnum:]]*i'; then
    deny "Edit files with the Edit and Write tools, not with sed or perl in the shell."
fi

if matches 'python3? .*(open\(.*["'"'"'][wa]|write_text|\.write\()'; then
    deny "Edit files with the Edit and Write tools, not with python in the shell."
fi

if matches '(^|[;&|[:space:]])(until|while) .*(sleep|pgrep)'; then
    deny "Never wait for a command in a shell loop. Run it in the background and wait for its \
notification, or in the foreground with a timeout."
fi

exit 0
