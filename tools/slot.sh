#!/bin/sh
# Runs a command in a slot shared by every worktree of this machine, so that the sessions and
# agents that work side by side don't run more of them at once than the machine carries:
#
#   tools/slot.sh test zig build test --summary all     two at a time
#   tools/slot.sh smoke zig build smoke                 one at a time, the screen woken first;
#                                                       fails with 69 behind a locked screen
#
# A slot is a lock on a file, held by lockf(1) for as long as the command runs and released
# when it ends or dies. A command that finds no slot free waits for one, about
# GITDESK_SLOT_WAIT seconds at most (an hour), and then fails with 75. The command's own
# status is passed on.
set -eu

usage() {
    echo "usage: tools/slot.sh test|smoke command [argument ...]" >&2
    exit 64
}

[ $# -ge 2 ] || usage
kind=$1
shift

slots=${GITDESK_SLOTS:-$HOME/Library/Caches/GitDesk/slots}
wait=${GITDESK_SLOT_WAIT:-3600}
busy=75 # what lockf answers where the lock is not its within the time
mkdir -p "$slots"

case $kind in
test)
    # The first of the two that is free; with none, each is waited for in turn, a while at a
    # time, so the one that is free first is taken soon after. A command that ends with 75
    # itself is taken for a slot that was not free, and is run again.
    patience=0
    deadline=$(($(date +%s) + wait))
    while :; do
        for slot in 1 2; do
            status=0
            lockf -k -s -t "$patience" "$slots/test-$slot" "$@" || status=$?
            [ "$status" -eq "$busy" ] || exit "$status"
        done
        [ "$(date +%s)" -lt "$deadline" ] || exit "$busy"
        [ "$patience" -ne 0 ] || echo "slot.sh: both test slots are taken, waiting for one" >&2
        patience=5
    done
    ;;
smoke)
    # The display is woken once the slot is this command's, and kept awake for the run, with no
    # screen saver. Behind a locked screen, or a screen saver, no app comes to the front and the
    # smoke test fails at its first item of the menu bar that the window answers. So the screen
    # is woken again, ten times a second apart, while the login window is in front, and the
    # command is not run where it stays there: 69. The display is kept awake for as long as the
    # command runs, by a caffeinate that holds none of its output: one that kept a pipe open
    # would keep whatever reads the command's output waiting after the command has ended.
    exec lockf -k -s -t "$wait" "$slots/smoke" sh -c '
        caffeinate -d -u -w $$ >/dev/null 2>&1 &
        awake=$!
        tries=0
        while :; do
            sleep 1
            case $(lsappinfo info -only name "$(lsappinfo front)") in
            *loginwindow*) ;;
            *) exec "$@" ;;
            esac
            tries=$((tries + 1))
            [ "$tries" -lt 10 ] || break
            caffeinate -u -t 1
        done
        kill "$awake"
        echo "slot.sh: the screen is locked; unlocking it is the user'"'"'s" >&2
        exit 69' sh "$@"
    ;;
*)
    usage
    ;;
esac
