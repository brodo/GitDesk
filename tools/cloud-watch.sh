#!/bin/bash
# Deletes the servers `tools/cloud-run.sh` rented that nothing has used for two hours:
#
#   tools/cloud-watch.sh reap      delete them now, and say which
#   tools/cloud-watch.sh list      say for each server when it was used and when it would go
#   tools/cloud-watch.sh install   have this Mac run `reap` every 15 minutes
#   tools/cloud-watch.sh remove    stop that
#
# A server is billed until it is deleted, so one that is kept (`tools/cloud-run.sh -k`) and
# forgotten costs its price for as long as it stands. `cloud-run.sh` labels a server with the
# time of its last command (`used`) and the time until which that command may run (`until`), in
# seconds since 1970. A server goes when both are past, the first by two hours
# (GITDESK_CLOUD_IDLE seconds); one without the labels, by the time it was made.
#
# `install` writes a launchd agent of the user's, ~/Library/LaunchAgents/gitdesk.cloud-watch.plist,
# that runs this file where it is now with the hcloud context that is active now, and writes
# what it deleted to ~/Library/Logs/GitDesk/cloud-watch.log. It runs while the Mac is awake and
# online: a server outlives its two hours by as long as the Mac sleeps. Run `install` again
# after the repository moved or the context changed.
set -u

idle=${GITDESK_CLOUD_IDLE:-7200}
label=gitdesk.cloud-watch
plist=$HOME/Library/LaunchAgents/$label.plist
log=$HOME/Library/Logs/GitDesk/cloud-watch.log
here=$(cd "$(dirname "$0")" && pwd)

# Each server as a line: its name, `go` or `stay`, and the seconds until it goes.
servers() {
    hcloud server list -l purpose=gitdesk-sim -o json | python3 -I -c '
import datetime, json, sys, time
idle = int(sys.argv[1])
now = time.time()
for server in json.load(sys.stdin) or []:
    labels = server.get("labels") or {}
    made = datetime.datetime.fromisoformat(server["created"].replace("Z", "+00:00")).timestamp()
    used = float(labels.get("used", made))
    until = float(labels.get("until", 0))
    goes = max(used + idle, until)
    print(server["name"], "go" if now > goes else "stay", int(goes - now))
' "$idle"
}

case ${1:-} in
reap)
    command -v hcloud >/dev/null || { echo "cloud-watch: hcloud is not installed" >&2; exit 69; }
    servers | while read -r name what left; do
        [ "$what" = go ] || continue
        echo "$(date '+%Y-%m-%d %H:%M:%S') deleting $name, unused for more than $idle seconds"
        hcloud server delete "$name" >/dev/null || echo "cloud-watch: $name was not deleted" >&2
    done
    ;;
list)
    servers | while read -r name what left; do
        if [ "$what" = go ]; then
            echo "$name: unused for more than $idle seconds, goes at the next reap"
        else
            echo "$name: goes in $((left / 60)) minutes unless it is used"
        fi
    done
    ;;
install)
    context=$(hcloud context active) || exit 1
    [ -n "$context" ] || { echo "cloud-watch: no hcloud context is active" >&2; exit 1; }
    mkdir -p "$(dirname "$plist")" "$(dirname "$log")"
    cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$label</string>
    <key>ProgramArguments</key>
    <array><string>/bin/bash</string><string>$here/cloud-watch.sh</string><string>reap</string></array>
    <key>StartInterval</key><integer>900</integer>
    <key>RunAtLoad</key><true/>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key><string>$(dirname "$(command -v hcloud)"):/usr/bin:/bin</string>
        <key>HCLOUD_CONTEXT</key><string>$context</string>
        <key>GITDESK_CLOUD_IDLE</key><string>$idle</string>
    </dict>
    <key>StandardOutPath</key><string>$log</string>
    <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
PLIST
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$plist" || exit 1
    echo "cloud-watch: every 15 minutes, for the context $context; it writes to $log"
    ;;
remove)
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
    rm -f "$plist"
    echo "cloud-watch: removed"
    ;;
*)
    echo "usage: tools/cloud-watch.sh reap|list|install|remove" >&2
    exit 64
    ;;
esac
