#!/bin/bash
# Plants faults in the app core, one at a time, and runs the tests that need no simulation:
#
#     tools/mutants-fast.sh <out> <n>...
#
# For each place <n> of `tools/mutate.zig`: plants the fault, runs `zig build test-fast`, and
# appends a line to <out>: `FAST <n> passed`, `FAST <n> failed` with the first line that says
# so, `FAST <n> compile-error` with the compiler's, or `FAST <n> timeout`. Run it in a worktree
# of its own: it changes src/.
set -u
out=$1
shift
cd "$(dirname "$0")/.."
for n in "$@"; do
    git checkout -q -- src
    # Each fault builds anew, and the cache keeps every build: past 8 GB it is emptied.
    [ "$(du -sk .zig-cache 2>/dev/null | cut -f1)" -gt 8000000 ] 2>/dev/null && rm -rf .zig-cache
    zig run tools/mutate.zig -- apply "$n" 2>>"$out" || { echo "FAST $n none" >>"$out"; continue; }
    log=$(timeout 900 zig build test-fast 2>&1)
    status=$?
    if [ "$status" -eq 0 ]; then
        echo "FAST $n passed" >>"$out"
    elif [ "$status" -eq 124 ]; then
        echo "FAST $n timeout" >>"$out"
    elif echo "$log" | grep -q "^[^ ]*\.zig:[0-9]*:[0-9]*: error: "; then
        # The compiler refused the fault: no test ran on it.
        echo "FAST $n compile-error $(echo "$log" | grep -m1 "\.zig:[0-9]*:[0-9]*: error: " | cut -c1-200)" >>"$out"
    else
        echo "FAST $n failed $(echo "$log" | grep -m1 "error: \|FAIL\|panic: " | cut -c1-200)" >>"$out"
    fi
done
git checkout -q -- src
