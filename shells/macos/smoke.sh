#!/bin/sh
# Runs GitDesk through its first session without a person: the onboarding, adding a
# repository, including all files and none, the diff of a changed file with a line wider than
# the view, and a commit with a description of two lines; then a second session that shows a
# diff side by side, as the saved state says; then a third in the history: its pages, a
# selected commit, and the way back to the changes. It runs in a temporary folder with a state and a
# home of its own: git, the app's and that of this script, finds its global config there. It
# drives the app with its UI script (Sources/GitDesk/UIScript.swift) and leaves PNGs of each
# step in the folder it prints, and the log of the first session, which it records, as
# session.log (`zig build replay -- <folder>/session.log` replays it).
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
# A line longer than the diff is wide.
sed -i '' "s/^200\$/$(printf 'two hundred %.0s' $(seq 1 40))/" numbers.txt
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
state changes.includeAll on
click changes.includeAll
state changes.includeAll off
expect commit.submit Commit to main
click changes.includeAll
state changes.includeAll on
snapshot $tmp/3-changes.png
click file:numbers.txt
rows diff.lines 9
wider diff.lines
snapshot $tmp/3-diff.png
click expand.down:0
rows diff.lines 29
click file:new.txt
rows diff.lines 401
scroll diff.lines 400
sleep 300
snapshot $tmp/4-long-diff.png
click include:new.txt
state changes.includeAll mixed
type commit.summary Spell a number
type commit.description Two hundred is words now.\nIt was a number.
expect commit.description It was a number.
expect commit.submit Commit 1 file to main
click commit.submit
expect commit.last Committed: Spell a number
rows changes.files 1
snapshot $tmp/5-committed.png
quit
SCRIPT
GITDESK_UI_SCRIPT="$tmp/script" GITDESK_RECORD="$tmp/session.log" "$app"

# The session was recorded, and the app wrote its log when it quit.
test -s "$tmp/session.log"
grep -q '^{"start":{}}' "$tmp/session.log"
test "$(git log -1 --format='%an <%ae> %s')" = "Ada Lovelace <ada@example.com> Spell a number"
test "$(git log -1 --format=%b)" = "$(printf 'Two hundred is words now.\nIt was a number.')"
test "$(git status --porcelain)" = "?? new.txt"
# The onboarding wrote the identity into the global config in the home of the test.
grep -q "name = Ada Lovelace" "$tmp/home/.gitconfig"

# A second session, with the diffs side by side as the saved state says.
sed -i '' 's/"unified"/"split"/' "$tmp/state/state.json"
grep -q '"split"' "$tmp/state/state.json"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click file:new.txt
rows diff.lines 401
wait diff.right
snapshot $tmp/6-split.png
quit
SCRIPT
GITDESK_UI_SCRIPT="$tmp/script" "$app"

# ---- the history ----
# A session on more commits than a page holds: switch to the history, load the next page, select
# a commit, and switch back to the changes.
for i in $(seq 1 60); do git commit -q --allow-empty -m "Commit $i"; done
total="$(git rev-list --count HEAD)"
cat > "$tmp/script" <<SCRIPT
wait tab.history
click tab.history
rows history.commits 50
expect commit:$(git rev-parse HEAD) Commit 60
scroll history.commits 49
rows history.commits $total
scroll history.commits $((total - 1))
expect commit:$(git rev-list --max-parents=0 HEAD) Add numbers
scroll history.commits 0
click commit:$(git rev-parse HEAD~1)
selected history.commits 1
sleep 300
selected history.commits 1
snapshot $tmp/7-history.png
wait tab.changes
click tab.changes
wait changes.branch
wait tab.history
snapshot $tmp/8-changes-again.png
quit
SCRIPT
GITDESK_UI_SCRIPT="$tmp/script" "$app"
echo "ok: $tmp"
