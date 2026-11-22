#!/bin/bash
# Runs `tools/mutants.sh` on several copies of this folder at once, for a machine of many cores:
#
#     tools/mutants-parallel.sh <rounds> <jobs> <n>...
#
# The places <n> are dealt out to <jobs> copies of the folder beside it, each a git repository of
# its own, and what each finds is written to out/mutants-<job>.txt and joined in out/mutants.txt.
# A probe runs three seeds, each on a thread, twice, so a third of the cores is a good <jobs>.
set -u
rounds=$1
jobs=$2
shift 2
cd "$(dirname "$0")/.."
here=$(pwd)
mkdir -p out
# The first build fills the cache every copy shares.
# shellcheck disable=SC2086
zig build probe -Dprobe-rounds=1 ${MUTANTS_FLAGS:-} >/dev/null 2>&1
pids=()
for job in $(seq 0 $((jobs - 1))); do
    mine=()
    i=0
    for n in "$@"; do
        if [ $((i % jobs)) -eq "$job" ]; then mine+=("$n"); fi
        i=$((i + 1))
    done
    [ ${#mine[@]} -eq 0 ] && continue
    copy=$here-job-$job
    rm -rf "$copy"
    cp -R "$here" "$copy"
    "$copy/tools/mutants.sh" "$here/out/mutants-$job.txt" "$rounds" "${mine[@]}" &
    pids+=($!)
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
cat out/mutants-*.txt >out/mutants.txt
exit $status
