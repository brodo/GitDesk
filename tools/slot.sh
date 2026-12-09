#!/bin/sh
# Runs a command in a slot shared by every worktree of this machine, so that the sessions and
# agents that work side by side don't run more of them at once than the machine carries:
#
#   tools/slot.sh test zig build test --summary all     two at a time
#   tools/slot.sh smoke zig build smoke                 one at a time, in the session of the
#                                                       second user, the Mac kept awake
#   tools/slot.sh smoke zig build smoke -Dsmoke-display  one at a time too, on this display, the
#                                                       screen woken first; fails with 69 behind
#                                                       a locked screen
#
# A slot is a lock on a file, held by lockf(1) for as long as the command runs and released
# when it ends or dies. A command that finds no slot free waits for one, about
# GITDESK_SLOT_WAIT seconds at most (an hour), and then fails with 75. The command's own
# status is passed on, 75 among them.
#
# An interrupt, a TERM or a hangup ends the command and lockf at once, and so frees the slot:
# the script waits for lockf in the background, where a signal reaches its trap while the
# command runs. It then ends with 130, 143 or 129.
#
# Each run appends a line to GITDESK_SLOT_LOG (slots.tsv beside the slots), with tabs between:
# when it was asked for (UTC), the kind, the seconds it waited for a slot, the seconds it ran
# ("-" where it got none), its status, the directory it ran in, and the command.
set -eu

usage() {
    echo "usage: tools/slot.sh test|smoke command [argument ...]" >&2
    exit 64
}

[ $# -ge 2 ] || usage
kind=$1
shift
case $kind in test | smoke) ;; *) usage ;; esac

slots=${GITDESK_SLOTS:-$HOME/Library/Caches/GitDesk/slots}
wait=${GITDESK_SLOT_WAIT:-3600}
busy=75 # what lockf answers where the lock is not its within the time
log=${GITDESK_SLOT_LOG:-$(dirname "$slots")/slots.tsv}
mkdir -p "$slots" "$(dirname "$log")"

# The command writes the time it got its slot here, and its process, first thing: what is in
# it when the command ends parts the wait from the run, tells the command's own 75 from a slot
# that was not free, and names the process a signal ends.
asked=$(date +%s)
command="$*"
taken=$(mktemp "${TMPDIR:-/tmp}/slot.XXXXXX")
export GITDESK_SLOT_TAKEN="$taken"
locker= # the lockf that waits for a slot or holds one

finish() {
    ended=$(date +%s)
    got=$(cut -d ' ' -f 1 "$taken" 2>/dev/null || true)
    rm -f "$taken"
    if [ -n "$got" ]; then
        waited=$((got - asked))
        ran=$((ended - got))
    else
        waited=$((ended - asked))
        ran=-
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u -r "$asked" +%Y-%m-%dT%H:%M:%SZ)" "$kind" \
        "$waited" "$ran" "$1" "$PWD" "$command" >>"$log" || true
    exit "$1"
}

# Ends the command, then lockf, whose end frees the slot, and logs the status `$1`.
stop() {
    trap '' INT TERM HUP
    process=$(cut -s -d ' ' -f 2 "$taken" 2>/dev/null || true)
    [ -z "$process" ] || kill -TERM "$process" 2>/dev/null || true
    if [ -n "$locker" ]; then
        kill -TERM "$locker" 2>/dev/null || true
        wait "$locker" 2>/dev/null || true
    fi
    finish "$1"
}
trap 'stop 130' INT
trap 'stop 143' TERM
trap 'stop 129' HUP

# Runs the script `$3` with the command's arguments under the lock of the file `$2`, waiting
# `$1` seconds at most for it, and sets `status` to how it ended.
locked() {
    limit=$1 file=$2 script=$3
    shift 3
    lockf -k -s -t "$limit" "$file" sh -c "echo \"\$(date +%s) \$\$\" >\"\$GITDESK_SLOT_TAKEN\"; $script" sh "$@" &
    locker=$!
    status=0
    wait "$locker" || status=$?
    locker=
}

case $kind in
test)
    # The first of the two that is free; with none, each is waited for in turn, a while at a
    # time, so the one that is free first is taken soon after.
    patience=0
    deadline=$(($(date +%s) + wait))
    while :; do
        for slot in 1 2; do
            locked "$patience" "$slots/test-$slot" 'exec "$@"' "$@"
            [ "$status" -eq "$busy" ] && [ ! -s "$taken" ] || finish "$status"
        done
        [ "$(date +%s)" -lt "$deadline" ] || finish "$busy"
        [ "$patience" -ne 0 ] || echo "slot.sh: both test slots are taken, waiting for one" >&2
        patience=5
    done
    ;;
smoke)
    # The Mac is kept from sleeping for as long as the command runs, and its display awake, by a
    # caffeinate that holds none of the command's output: one that kept a pipe open would keep
    # whatever reads the output waiting after the command has ended. A run in the session of the
    # second user (shells/macos/smoke.sh) needs no more: that the display is kept awake for it
    # is untried, and kept until it is.
    case " $* " in
    *" -Dsmoke-display "* | *" -Dsmoke-display=true "*) ;;
    *)
        locked "$wait" "$slots/smoke" 'caffeinate -d -i -w $$ >/dev/null 2>&1 & exec "$@"' "$@"
        finish "$status"
        ;;
    esac
    # A run on this display, `-Dsmoke-display`: the display is woken once the slot is this
    # command's, with no screen saver. Behind a locked screen, or a screen saver, no app comes to
    # the front and the smoke test fails at its first item of the menu bar that the window
    # answers. So the screen is woken again, ten times a second apart, while the login window is
    # in front, and the command is not run where it stays there: 69. A screen saver that runs
    # does not end when the screen is woken, and does when the display wakes from being off: so
    # the display is turned off first where one runs.
    locked "$wait" "$slots/smoke" '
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
            if pgrep -qx ScreenSaverEngine; then
                pmset displaysleepnow
                sleep 2
            fi
            caffeinate -u -t 1
        done
        kill "$awake"
        echo "slot.sh: the screen is locked; unlocking it is the user'"'"'s" >&2
        exit 69' "$@"
    finish "$status"
    ;;
esac
