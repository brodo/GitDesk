#!/bin/sh
# What .claude/hooks/guard-bash.sh refuses and what it lets through, a command each. Run it after
# a change to the hook: it prints the commands the hook decided wrongly, and fails if there is one.
set -eu

hook=$(dirname "$0")/guard-bash.sh
wrong=0
# The machine's power as the hook reads it: on the charger, but where a case says otherwise.
export GITDESK_POWER="Now drawing from 'AC Power'"

decided() {
    jq -n --arg command "$1" '{tool_input: {command: $command}}' | "$hook" | grep -q '"deny"' && echo refused ||
        echo passed
}

expect() {
    got=$(decided "$2")
    [ "$got" = "$1" ] && return 0
    printf '%s, not %s: %s\n' "$got" "$1" "$2"
    wrong=$((wrong + 1))
}

# A suite or the smoke test outside a slot.
expect refused 'zig build test'
expect refused 'cd ~/repos/uim && zig build test'
expect refused 'zig build --summary all test'
expect refused 'zig build -Doptimize=ReleaseSafe smoke'
expect refused 'zig build test-sim'
expect refused 'zig build test-git -Dtest-filter=stash'
expect refused 'zig build test-sim-daily'
expect refused 'zig build smoke -- split'
expect refused 'FOO=1 zig build test'
expect refused 'nice -n 10 zig build test'
expect refused 'env A=b caffeinate -i zig build smoke'
expect refused 'time zig build test 2>&1 | tail -3'
expect refused 'if true; then zig build test; fi'
expect refused 'bash -c "zig build test"'
expect refused "sh -c 'cd ~/repos/uim; zig build test'"
expect refused 'eval "zig build smoke"'
expect refused 'shells/macos/smoke.sh'
expect refused 'bash shells/macos/smoke.sh split'
expect refused 'cd shells/macos; ./smoke.sh'
expect refused 'printf "%s\n" "it doesn'"'"'t"; zig build test; echo '"'"'done'"'"''
expect refused 'echo one
zig build test'

expect refused '/opt/zig/zig build test'
expect refused './zig build smoke'
expect refused 'zig build probe -Dprobe-messages=40'
expect refused 'tools/mutants-run.sh a 40 1 2'
expect refused 'sh tools/mutants-run.sh a 40 1'

# A slot of the other kind.
expect refused 'tools/slot.sh test zig build smoke'
expect refused 'tools/slot.sh test zig build smoke -- split'
expect refused 'tools/slot.sh test shells/macos/smoke.sh'
expect refused 'tools/slot.sh smoke zig build test'
expect refused 'cd ~/repos/uim; /Users/brodo/repos/GitDesk/tools/slot.sh smoke zig build --summary all test'
expect refused 'tools/slot.sh smoke zig build test-git -Dtest-filter=stash'
expect refused 'tools/slot.sh smoke zig build probe'
expect refused 'tools/slot.sh smoke tools/mutants-run.sh a 40 1'

expect passed 'tools/slot.sh test zig build probe -Dprobe-messages=40'
expect passed 'tools/slot.sh test tools/mutants-run.sh a 40 1 2'
expect passed 'tools/slot.sh smoke zig build smoke -- test'
expect refused 'FOO=1 shells/macos/smoke.sh'
expect refused 'S=shells/macos/smoke.sh; "$S"; shells/macos/smoke.sh split'
expect passed 'S=shells/macos/smoke.sh; grep -c part "$S"'
expect passed 'wc -l tools/mutants-run.sh'
expect passed 'tools/slot.sh test zig build test'
expect passed 'cd ~/repos/uim; /Users/brodo/repos/GitDesk/tools/slot.sh test zig build test --summary all'
expect passed '/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test'
expect refused 'zig build test-fast --fork=/Users/brodo/repos/uim'
expect passed 'tools/slot.sh test zig build test-fast --fork=/Users/brodo/repos/uim'
expect passed 'tools/cloud-run.sh -k dev -t ccx53 -m 60 -o /tmp/c zig build test-fast --summary all'
expect refused 'zig build test --fork=/Users/brodo/repos/uim'
expect passed 'tools/slot.sh test zig build test-sim'
expect passed 'tools/slot.sh smoke zig build smoke -- split'
expect passed 'tools/slot.sh smoke shells/macos/smoke.sh'
expect refused 'zig build smoke -Dsmoke-display -- split'
expect refused 'tools/slot.sh test zig build smoke -Dsmoke-display'
expect passed 'tools/slot.sh smoke zig build smoke -Dsmoke-display -- split'
expect passed 'zig build smoke-runner'
expect passed 'zig build smoke-runner -Dsmoke-user=tester'
expect refused 'zig build test-fast'
expect refused 'zig build test-fast --summary all 2>&1 | grep test'
expect passed 'tools/slot.sh test zig build test-fast --summary all 2>&1 | grep test'
expect refused 'tools/slot.sh smoke zig build test-fast'
expect passed 'zig build'
expect passed 'zig build shell'
expect passed 'zig build -Dfilter=test header'
expect passed 'shells/macos/smoke.sh --list'
expect passed 'bash -n shells/macos/smoke.sh'
expect passed 'wc -l shells/macos/smoke.sh'
expect passed 'git diff shells/macos/smoke.sh'
expect passed 'grep -n "zig build test" CLAUDE.md'
expect passed 'git commit -m "The suite runs as zig build test in a slot"'
expect passed 'git commit -m "It doesn'"'"'t run; zig build test does"'

# An edit of a file by sed, perl, awk or python.
expect refused 'sed -i s/a/b/ file'
expect refused "sed -i '' -e 's/a/b/' file"
expect refused "sed -E -i.bak 's/a/b/' file"
expect refused "sed -e 's/a/b/' -i file"
expect refused "sed --in-place 's/a/b/' file"
expect refused "sed -e 's/a/b/' --in-place=.bak file"
expect refused "gsed -i 's/a/b/' file"
expect refused "perl -pi -e 's/a/b/' file"
expect refused "perl -e 's/a/b/' -p -i file"
expect refused "awk -i inplace '{ print }' file"
expect refused 'python3 -c "open('"'"'f'"'"', '"'"'w'"'"').write('"'"'x'"'"')"'
expect refused 'python3 -c "import pathlib; pathlib.Path('"'"'f'"'"').write_bytes(b'"'"'x'"'"')"'
expect refused "ruby -pi -e 'gsub(/a/, \"b\")' file"
expect refused "ruby -i.bak -pe 'gsub(/a/, \"b\")' file"

expect passed "sed -n '1,5p' file"
expect passed "sed -E 's/a/b/' file | grep -i b"
expect passed "sed -n 1p file; ls -i"
expect passed "perl -MList::Util -e 'print 1'"
expect passed "perl -ne 'print if /i/' file"
expect passed "awk '{ print \$1 }' file"
expect passed 'grep -n "sed -i" CLAUDE.md'
expect passed 'python3 -c "print(1)"'
expect passed "ruby -ropen-uri -e 'puts 1'"
expect passed "ruby -ne 'print if /i/' file"

# A shell loop that waits.
expect refused 'until grep -q done log; do sleep 5; done'
expect refused 'while pgrep -f zig; do :; done'
expect refused 'while ! test -f out
do
    sleep 1
done'
expect refused 'bash -c "until test -f out; do sleep 1; done"'

expect refused 'for i in 1 2 3 4 5; do test -f out && break; sleep 2; done'
expect refused 'for i in $(seq 60); do pgrep -f zig || break; done'
expect refused 'if true; then while pgrep zig; do :; done; fi'
expect refused 'ls && until test -f out; do sleep 1; done'

expect passed 'echo while sleep'
expect passed 'git log --grep until -- sleep.zig'
expect passed 'for f in a b; do echo "$f"; done'
expect passed 'grep -n "until .* sleep" .claude/hooks/guard-bash.sh'
expect passed 'git commit -m "No loop waits: until a line comes, no sleep"'
expect passed 'while read -r line; do echo "$line"; done < file'

# A run that holds a simulation, on battery.
GITDESK_POWER="Now drawing from 'Battery Power'"
expect refused 'tools/slot.sh test zig build test'
expect refused 'tools/slot.sh test zig build test-sim'
expect refused 'tools/slot.sh test zig build test-sim -Doptimize=ReleaseSafe > sim.log 2>&1; echo "exit $?"'
expect refused 'cd ~/repos/uim && /Users/brodo/repos/GitDesk/tools/slot.sh test zig build test --summary all'
expect refused 'tools/slot.sh test zig build test-sim-daily -Dseeds=7,12'
expect refused 'tools/slot.sh test zig build probe -Dprobe-messages=40'
expect passed 'tools/slot.sh test zig build test-fast'
expect passed 'tools/slot.sh test zig build test-git -Dtest-filter=stash'
expect passed 'tools/slot.sh smoke zig build smoke -- test'
expect passed 'git commit -m "The suite: tools/slot.sh test zig build test"'
expect passed 'zig build'

[ "$wrong" -eq 0 ] || exit 1
echo "the hook decides every command as expected"
