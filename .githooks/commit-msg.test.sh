#!/bin/sh
# What .githooks/commit-msg refuses and what it lets through, a message each. Run it after a
# change to the hook: it prints the messages the hook decided wrongly, and fails if there is one.
set -eu

hook=$(dirname "$0")/commit-msg
wrong=0
file=$(mktemp)
trap 'rm -f "$file"' EXIT

# Two issues the repository has, open or closed.
one=$(git issue ls -a | awk 'NR == 1 { print $1 }')
two=$(git issue ls -a | awk 'NR == 2 { print $1 }')

expect() {
    printf '%b\n' "$2" >"$file"
    "$hook" "$file" 2>/dev/null && got=passed || got=refused
    [ "$got" = "$1" ] && return 0
    printf '%s, not %s: %s\n' "$got" "$1" "$2"
    wrong=$((wrong + 1))
}

# A message that names its issues.
expect passed "A subject\n\nIssue: $one"
expect passed "A subject\n\nA body.\n\nIssue: $one"
expect passed "A subject\n\nIssue: $one, $two"
expect passed "A subject\n\nIssue: $one\nIssue: $two"
expect passed "A subject\n\nissue: $one"

# A commit that builds no issue says so.
expect passed 'A subject\n\nIssue: none'
expect refused "A subject\n\nIssue: none, $one"

# A message without the trailer, or with one that is no trailer.
expect refused 'A subject'
expect refused 'A subject\n\nA body.'
expect refused "A subject\n\nIt builds the issue $one."
expect refused "Issue: $one"
expect refused 'A subject\n\nIssue:'

# An id no issue has, and what is no id.
expect refused 'A subject\n\nIssue: 0000000'
expect refused 'A subject\n\nIssue: #12'
expect refused "A subject\n\nIssue: $one, 0000000"
expect refused 'A subject\n\nIssue: abc'

# What git writes by itself.
expect passed 'fixup! A subject'
expect passed 'squash! A subject'
expect passed "Merge branch 'step' into main"

# The comments git puts under a message in an editor.
expect passed "A subject\n\nIssue: $one\n\n# Please enter the commit message for your changes."

[ "$wrong" -eq 0 ] || exit 1
