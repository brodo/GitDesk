#!/bin/sh
# The runner of the smoke test in the session of a second user (shells/macos/smoke.sh, at its top),
# which `zig build smoke-runner` stages beside its LaunchAgent, runner.plist:
#
#   smoke-runner.sh install    installs and loads the LaunchAgent: run once in that user's Terminal
#   smoke-runner.sh            what launchd starts while the folder queue/ beside it holds a ticket
#
# For each ticket it takes the job of jobs/ by the same name: marks it taken, runs the job's
# smoke.sh with the run in the job's run/ and its output into the job's pipe `output`, and leaves
# the run's status in the job's `status` before it closes the pipe. Where the host closes the job's
# pipe `cancel`, whether it ended or was ended, the run is ended. What it makes is of the group
# staff, writable by the group, so that the host's user moves and removes it.
here=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" = install ]; then
    label=$(plutil -extract Label raw "$here/runner.plist") || exit
    agent=$HOME/Library/LaunchAgents/$label.plist
    mkdir -p "$HOME/Library/LaunchAgents"
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
    cp "$here/runner.plist" "$agent" && launchctl bootstrap "gui/$(id -u)" "$agent" &&
        cp "$here/runner.plist" "$here/installed.plist" || exit
    echo "The runner is installed: switch back to your own user, and stay logged in."
    exit 0
fi
umask 002
PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
export PATH
# The run and the watch of its cancel each in a process group of their own, which ends whole.
set -m
for ticket in "$here"/queue/*; do
    [ -f "$ticket" ] || continue
    job=$here/jobs/$(basename "$ticket")
    rm -f "$ticket"
    # A job the host gave up is gone.
    [ -p "$job/output" ] || continue
    : >"$job/taken"
    mkdir "$job/run"
    {
        trace=
        [ ! -e "$job/trace" ] || trace=1
        # shellcheck disable=SC2046 # the parts, one word each
        GITDESK_UI_TRACE=$trace "$job/tree/shells/macos/smoke.sh" --in "$job/run" "$job/tree/http-remote" \
            $(cat "$job/parts") </dev/null &
        smoke=$!
        { cat "$job/cancel" >/dev/null; kill -TERM -- "-$smoke"; } 2>/dev/null &
        watch=$!
        wait "$smoke"
        status=$?
        { kill -- "-$watch"; wait "$watch"; } 2>/dev/null
        chmod -R g+rwX "$job/run"
        echo "$status" >"$job/status"
    } >"$job/output" 2>&1
done
