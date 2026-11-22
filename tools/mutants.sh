#!/bin/bash
# Plants faults in the app core, one at a time, and explores each with swarm testing off and on.
#
#     tools/mutants.sh <out> <rounds> <n>...
#
# For each place <n> of `tools/mutate.zig`: plants the fault, runs `zig build probe` with <rounds>
# rounds a seed, appends what the mutator and the probe print to <out>, and takes the fault back.
# A fault that doesn't compile is noted as such. Run it in a worktree of its own: it changes src/.
set -u
out=$1
rounds=$2
shift 2
cd "$(dirname "$0")/.."
for n in "$@"; do
    git checkout -q -- src
    zig run tools/mutate.zig -- apply "$n" 2>>"$out" || { echo "MUTANT $n none" >>"$out"; continue; }
    # MUTANTS_FLAGS: more for `zig build`, as -Doptimize=ReleaseSafe on x86_64 Linux, where a
    # build for debugging goes wrong (docs/gaps.md).
    # shellcheck disable=SC2086
    log=$(timeout 1500 zig build probe -Dprobe-rounds="$rounds" ${MUTANTS_FLAGS:-} 2>&1)
    status=$?
    echo "$log" | grep "^PROBE" >>"$out"
    if [ "$status" -eq 124 ]; then
        echo "PROBE timeout" >>"$out"
    elif echo "$log" | grep -q "panic: \|terminated with signal\|Segmentation fault"; then
        # The fault ends the test: no setup is needed to find it.
        echo "PROBE crashed $(echo "$log" | grep -m1 "panic: \|Segmentation fault" | cut -c1-160)" >>"$out"
    elif ! echo "$log" | grep -q "^PROBE hosted swarm=on\|^PROBE swarm=on killed"; then
        echo "PROBE compile-error $(echo "$log" | grep -m1 "error: " | cut -c1-160)" >>"$out"
    fi
    echo "END $n" >>"$out"
done
git checkout -q -- src
