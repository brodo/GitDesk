#!/bin/sh
# PreToolUse hook for Bash: refuses the commands CLAUDE.md rules out, with the rule as the reason.
#
#   the tests, a suite or the smoke test outside tools/slot.sh
#   a suite in a smoke slot, the smoke test in a test slot
#   a run that holds a simulation while the machine is on battery
#   an edit of a file by sed, perl, ruby, awk or python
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
# come before it, and zig may be named by its path. `test-fast` is one: the agents that work side
# by side each run it, and the slots keep them to two at a time.
tests='(test|test-fast|test-sim|test-git|test-sim-daily|probe)'
zig='([^[:space:]]*/)?zig +build( +[^;&|]*)? +'
# A script by its path, or handed to a shell. `S=tools/x.sh` sets a variable and runs nothing.
script='((ba|z|da)?sh +(-[^[:space:]]+ +)*)?([^[:space:]=]*/)?'
suite="${start}${zig}(${tests}|smoke)${ends}"
smoke="${start}${script}(smoke|mutants-run)\\.sh"
# `smoke.sh --list` prints the names of the parts and runs none, and `sh -n` reads the script.
asked=$(printf '%s' "$bare" | sed -E \
    -e 's/smoke\.sh +--list([[:space:];&|)]|$)/\1/g' \
    -e 's/(ba|z|da)?sh +-n +[^[:space:]]*smoke\.sh//g')
if printf '%s' "$asked" | grep -Eq -e "$suite|$smoke"; then
    deny "Run the tests and the smoke test in a slot: tools/slot.sh test zig build test-fast, \
tools/slot.sh test zig build test, in ~/repos/uim \
/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test, \
tools/slot.sh test zig build test-sim or test-git, tools/slot.sh smoke zig build smoke. In the \
background, and wait for the notification."
fi

# A slot of the kind of its step: what drives the app on the display takes a smoke slot, a suite a
# test slot. What follows `--` are the step's own arguments, the smoke test's parts among them.
slotted=$(printf '%s' "$asked" | sed -E -e 's/ -- [^;&|]*//g')
in_test="slot\\.sh +test +[^;&|]*(${zig}smoke${ends}|smoke\\.sh)"
in_smoke="slot\\.sh +smoke +[^;&|]*(${zig}${tests}${ends}|mutants-run\\.sh)"
if printf '%s' "$slotted" | grep -Eq -e "$in_test|$in_smoke"; then
    deny "A suite takes a test slot and the smoke test a smoke slot: tools/slot.sh test zig build \
test, tools/slot.sh smoke zig build smoke."
fi

# A run that holds a simulation takes four cores for minutes, and twice as long on battery: the
# suites, the simulation, the run of the day and the probe. `test-fast` and `test-git` are none.
# GITDESK_POWER stands in for the first line of `pmset -g batt`, for the hook's test.
simulates="(${start}|slot\\.sh +test +)${zig}(test|test-sim|test-sim-daily|probe)${ends}"
if printf '%s' "$slotted" | grep -Eq -e "$simulates"; then
    power=${GITDESK_POWER-$(pmset -g batt 2>/dev/null | head -1 || true)}
    case $power in
    *"Battery Power"*)
        deny "The machine is on battery, and a run that holds a simulation (zig build test, \
test-sim, test-sim-daily, probe) is not started there. Don't work around it: tell the user that \
the run waits for the charger, go on with what needs no such run, and stop there if nothing is \
left. zig build test-fast runs on battery."
        ;;
    esac
fi

# An option that edits in place, wherever it stands among the arguments: `-i`, `-Ei`, `-i.bak`,
# `--in-place`. Perl's -I and -M take a value, which may hold an `i`.
in_place='( +[^;&|]*)? +(-[[:alnum:]]*i[^[:space:]]*|--in-place[^[:space:]]*)([[:space:];&|)]|$)'
perl_in_place='( +[^;&|]*)? +-[0-9a-zA-HJ-LN-Z]*i[^[:space:]]*([[:space:];&|)]|$)'
# Ruby's -I and -r take a value too.
ruby_in_place='( +[^;&|]*)? +-[0-9a-qs-zA-HJ-Z]*i[^[:space:]]*([[:space:];&|)]|$)'
word='(^|[^[:alnum:]_.-])'
if in_bare "${word}g?sed${in_place}|${word}perl${perl_in_place}|${word}ruby${ruby_in_place}"; then
    deny "Edit files with the Edit and Write tools, not with sed, perl or ruby in the shell."
fi
if in_bare '(^|[^[:alnum:]_.-])g?awk( +[^;&|]*)? +-i +inplace'; then
    deny "Edit files with the Edit and Write tools, not with awk in the shell."
fi

if matches 'python3? .*(open\(.*["'"'"'][wa]|write_text|write_bytes|\.write\()'; then
    deny "Edit files with the Edit and Write tools, not with python in the shell."
fi

# A loop is one where a command starts: `echo while sleep` prints three words.
if in_bare "${start}(until|while|for) .*(sleep|pgrep)"; then
    deny "Never wait for a command in a shell loop. Run it in the background and wait for its \
notification, or in the foreground with a timeout."
fi

exit 0
