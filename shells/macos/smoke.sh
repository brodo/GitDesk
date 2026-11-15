#!/bin/sh
# Runs GitDesk through its first session without a person: the onboarding, adding a
# repository, the diff of a changed file and a commit, in a temporary folder with a state and
# a home of its own: git, the app's and that of this script, finds its global config there. It drives the app with its UI script (Sources/GitDesk/
# UIScript.swift) and leaves PNGs of each step in the folder it prints.
# Build first: `zig build shell`.
set -e
app="$(cd "$(dirname "$0")" && pwd)/.build/GitDesk.app/Contents/MacOS/GitDesk"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
mkdir "$tmp/state" "$tmp/repo" "$tmp/home"
export GITDESK_STATE_DIR="$tmp/state" HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config"

cd "$tmp/repo"
git init -q -b main .
seq 1 400 > numbers.txt
git add .
git -c user.name=Test -c user.email=test@example.com commit -q -m "Add numbers"
sed -i '' 's/^200$/two hundred/' numbers.txt
seq 1 400 > new.txt

cat > "$tmp/script" <<SCRIPT
wait welcome.name
type welcome.name Ada Lovelace
type welcome.email ada@example.com
wait welcome.finish
snapshot $tmp/1-welcome.png
click welcome.finish
wait blank.addLocal
click blank.addLocal
wait addLocal.path
type addLocal.path $tmp/repo
wait addLocal.submit
snapshot $tmp/2-add
click addLocal.submit
rows changes.files 2
expect changes.branch Branch: main
expect diff.placeholder Select a file to see its changes
snapshot $tmp/3-changes.png
click file:numbers.txt
rows diff.lines 9
snapshot $tmp/3-diff.png
click expand.down:0
rows diff.lines 29
click file:new.txt
rows diff.lines 401
scroll diff.lines 400
sleep 300
snapshot $tmp/4-long-diff.png
click include:new.txt
type commit.summary Spell a number
expect commit.submit Commit 1 file to main
click commit.submit
expect commit.last Committed: Spell a number
rows changes.files 1
snapshot $tmp/5-committed.png
quit
SCRIPT
GITDESK_UI_SCRIPT="$tmp/script" "$app"

test "$(git log -1 --format='%an <%ae> %s')" = "Ada Lovelace <ada@example.com> Spell a number"
test "$(git status --porcelain)" = "?? new.txt"
# The onboarding wrote the identity into the global config in the home of the test.
grep -q "name = Ada Lovelace" "$tmp/home/.gitconfig"
echo "ok: $tmp"
