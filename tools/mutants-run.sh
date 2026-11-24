#!/bin/bash
# Runs the planted faults in two stages: `tools/mutants-fast.sh` on each, then the probe
# (`tools/mutants.sh`) on those `zig build test-fast` let through.
#
#     tools/mutants-run.sh <prefix> <messages> <n>...
#
# Writes <prefix>-test-fast.txt and <prefix>-probe.txt. Run it through `tools/slot.sh test`.
set -u
prefix=$1
messages=$2
shift 2
cd "$(dirname "$0")/.."
fast=$prefix-test-fast.txt
probe=$prefix-probe.txt
: >"$fast"
: >"$probe"
tools/mutants-fast.sh "$fast" "$@"
survivors=$(grep -E '^FAST [0-9]+ passed' "$fast" | awk '{print $2}')
# shellcheck disable=SC2086
[ -n "$survivors" ] && tools/mutants.sh "$probe" "$messages" $survivors
echo "done" >>"$probe"
