#!/bin/sh
# PreToolUse hook for Bash: refuses the commands CLAUDE.md rules out, with the rule as the reason.
#
#   a suite or the smoke test outside tools/slot.sh
#   an edit of a file by sed, perl, awk or python
#   a shell loop that waits for a command
#
# .claude/hooks/guard-bash.test.sh holds what it refuses and what it lets through.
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

# The command as one line, a `;` where a line ended.
flat=$(printf '%s' "$command" | tr '\n' ';')

# What is quoted is no command: a pattern of grep or a commit's message may name a suite. It is
# read from the left, so that an apostrophe within double quotes opens nothing; each quoted text
# leaves a `_`, which is an argument still. What a shell is handed with -c, and eval, is a command:
# there the quotes are where a command starts.
handed='(^|[^[:alnum:]_.-])((ba|z|da)?sh +(-[[:alnum:]]+ +)*-[[:alnum:]]*c|eval)([[:space:]]|$)'
if printf '%s' "$flat" | grep -Eq -e "$handed"; then
    bare=$(printf '%s' "$flat" | tr "\"'" ';;')
else
    bare=$(printf '%s' "$flat" | awk '{
        out = ""; quote = ""
        for (i = 1; i <= length($0); i++) {
            c = substr($0, i, 1)
            if (quote == "") {
                if (c == "\\") { i++; out = out "_" }
                else if (c == "\"" || c == "\047") quote = c
                else out = out c
            } else if (quote == "\"" && c == "\\") i++
            else if (c == quote) { quote = ""; out = out "_" }
        }
        print out
    }')
fi

in_bare() {
    printf '%s' "$bare" | grep -Eq -e "$1"
}

# Where a command starts: at the start, or after `;`, `&`, `|`, `(` or `{`, with what runs another
# command before it or not: a word of the shell, a variable set for the command, a command that
# takes one with its options and numbers.
runs='(then|do|else|!|time|nice|nohup|command|exec|env|caffeinate|timeout|sudo)( +(-[^[:space:]]+|[0-9]+[smhd]?))*'
sets='[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*'
start="(^|[;&|({])[[:space:]]*((${runs}|${sets}) +)*"
ends='([[:space:];&|)]|$)'
# A step that takes a slot, wherever it stands among the arguments of `zig build`: an option may
# come before it. `test-fast` is none.
suite="${start}zig +build( +[^;&|]*)? +(test|test-sim|test-git|test-sim-daily|smoke)${ends}"
smoke="${start}((ba|z|da)?sh +(-[^[:space:]]+ +)*)?([^[:space:]]*/)?smoke\\.sh"
# `smoke.sh --list` prints the names of the parts and runs none, and `sh -n` reads the script.
asked=$(printf '%s' "$bare" | sed -E \
    -e 's/smoke\.sh +--list([[:space:];&|)]|$)/\1/g' \
    -e 's/(ba|z|da)?sh +-n +[^[:space:]]*smoke\.sh//g')
if printf '%s' "$asked" | grep -Eq -e "$suite|$smoke"; then
    deny "Run a suite and the smoke test in a slot: tools/slot.sh test zig build test, in uim/ \
../tools/slot.sh test zig build test, tools/slot.sh test zig build test-sim or test-git, \
tools/slot.sh smoke zig build smoke. In the background, and wait for the notification. \
zig build test-fast needs no slot."
fi

# An option that edits in place, wherever it stands among the arguments: `-i`, `-Ei`, `-i.bak`,
# `--in-place`. Perl's -I and -M take a value, which may hold an `i`.
in_place='( +[^;&|]*)? +(-[[:alnum:]]*i[^[:space:]]*|--in-place[^[:space:]]*)([[:space:];&|)]|$)'
perl_in_place='( +[^;&|]*)? +-[0-9a-zA-HJ-LN-Z]*i[^[:space:]]*([[:space:];&|)]|$)'
if in_bare "(^|[^[:alnum:]_.-])g?sed${in_place}|(^|[^[:alnum:]_.-])perl${perl_in_place}"; then
    deny "Edit files with the Edit and Write tools, not with sed or perl in the shell."
fi
if in_bare '(^|[^[:alnum:]_.-])g?awk( +[^;&|]*)? +-i +inplace'; then
    deny "Edit files with the Edit and Write tools, not with awk in the shell."
fi

if matches 'python3? .*(open\(.*["'"'"'][wa]|write_text|\.write\()'; then
    deny "Edit files with the Edit and Write tools, not with python in the shell."
fi

if in_bare '(^|[;&|({[:space:]])(until|while) .*(sleep|pgrep)'; then
    deny "Never wait for a command in a shell loop. Run it in the background and wait for its \
notification, or in the foreground with a timeout."
fi

exit 0
