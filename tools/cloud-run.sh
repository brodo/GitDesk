#!/bin/bash
# Runs a command on a server rented at Hetzner Cloud:
#
#   tools/cloud-run.sh [-t type] [-l location] [-d dir] [-o out] [-m minutes] [-k name] command ...
#   tools/cloud-run.sh -x name
#
#   -t  the server type (cx23: 2 shared cores; ccx63: 48 dedicated ones). `hcloud server-type list`
#   -l  the location (fsn1)
#   -d  the folder that is copied to the server, without .git, .zig-cache and zig-out (.)
#   -o  the local folder that gets what the command left in `out/` on the server (cloud-out)
#   -m  the most minutes the command may run before it is ended (180)
#   -k  keep the server under this name, and use the one kept under it where there is one
#   -x  delete the server kept under this name
#
# It needs hcloud(1) with an active context (`hcloud context create`), rsync and ssh. A server is
# billed from its creation to its deletion, whether it runs or not.
#
# Without -k the server is made for the one command and deleted on every way out. With -k it
# stays, with its build cache, for the next command of the same name, which starts at once and
# compiles only what changed: `-k suite -t ccx33` for the suites of a day of work, and `-x suite`
# at its end. Each way the script lists the servers there are as it ends. Each is named
# gitdesk-sim-<name or time> and labelled purpose=gitdesk-sim, in the project of the context, and
# can be deleted in Hetzner's console as well.
#
# On the server the folder is a git repository of its own with Zig of the version of this machine
# on the PATH: /root/work, or for a kept server one folder for each local folder, so that two
# worktrees keep their caches apart. Two commands at once for the same folder would write the
# same files: run one after the other. The command runs there through `bash -lc`, and its
# output is shown and kept in <out>/run.log. The script ends with the command's status.
set -u

type=cx23
location=fsn1
dir=.
out=cloud-out
minutes=180
keep=
drop=
while getopts "t:l:d:o:m:k:x:" flag; do
    case $flag in
    t) type=$OPTARG ;;
    l) location=$OPTARG ;;
    d) dir=$OPTARG ;;
    o) out=$OPTARG ;;
    m) minutes=$OPTARG ;;
    k) keep=$OPTARG ;;
    x) drop=$OPTARG ;;
    *) exit 64 ;;
    esac
done
shift $((OPTIND - 1))
if [ -z "$drop" ] && [ $# -eq 0 ]; then
    echo "usage: tools/cloud-run.sh [-t type] [-l location] [-d dir] [-o out] [-m minutes] [-k name] command ..." >&2
    echo "       tools/cloud-run.sh -x name" >&2
    exit 64
fi

for tool in hcloud rsync ssh ssh-keygen zig; do
    command -v "$tool" >/dev/null || { echo "cloud-run: $tool is not installed" >&2; exit 69; }
done

state=${GITDESK_CLOUD:-$HOME/Library/Caches/GitDesk/cloud}
mkdir -p "$state"

# The servers there are, each with its age: what is billed.
left() {
    servers=$(hcloud server list -l purpose=gitdesk-sim -o noheader -o columns=name,type,age)
    if [ -n "$servers" ]; then
        echo "cloud-run: servers there are, billed until deleted (tools/cloud-run.sh -x name):" >&2
        echo "$servers" >&2
    else
        echo "cloud-run: no server left" >&2
    fi
}

if [ -n "$drop" ]; then
    echo "cloud-run: deleting gitdesk-sim-$drop" >&2
    hcloud server delete "gitdesk-sim-$drop" >&2
    rm -f "$state/known_hosts-gitdesk-sim-$drop"
    left
    exit 0
fi

zig_version=$(zig version)
mkdir -p "$out"
key=$state/id_ed25519
[ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C gitdesk-sim -f "$key"
if ! hcloud ssh-key describe gitdesk-sim >/dev/null 2>&1; then
    hcloud ssh-key create --name gitdesk-sim --public-key-from-file "$key.pub" >/dev/null || exit 1
fi

if [ -n "$keep" ]; then
    name=gitdesk-sim-$keep
    # One folder for each local folder, named by its last part, with what a shell would split
    # it at as `_`, and a sum of its path.
    whole=$(cd "$dir" && pwd)
    part=$(basename "$whole" | tr -c 'A-Za-z0-9._\n-' '_')
    work=/root/work-$part-$(printf '%s' "$whole" | cksum | cut -d' ' -f1)
else
    name=gitdesk-sim-$(date +%s)
    work=/root/work
fi
known=$state/known_hosts-$name
# The file of known hosts in double quotes, which ssh's options take a path with a space in.
ssh_options=(-i "$key" -o "UserKnownHostsFile=\"$known\"" -o StrictHostKeyChecking=accept-new
    -o ServerAliveInterval=30 -o LogLevel=ERROR)
# The same ssh as rsync's -e takes it, one string with each word in single quotes, which keep a
# space and take no backslash: a path with a single quote in it is not passed.
rsh=ssh
for option in "${ssh_options[@]}"; do
    rsh="$rsh '$option'"
done

# Labels the server with the time of its use and the time until which its command may run, by
# which `tools/cloud-watch.sh` deletes one that nothing has used for two hours.
stamp() {
    now=$(date +%s)
    hcloud server add-label --overwrite "$name" "used=$now" "until=$((now + $1 * 60))" >/dev/null 2>&1
}

cleanup() {
    trap - EXIT INT TERM HUP
    if [ -n "$keep" ]; then
        stamp 0
    else
        echo "cloud-run: deleting $name" >&2
        hcloud server delete "$name" >/dev/null 2>&1 || hcloud server delete "$name" >&2
        rm -f "$known"
    fi
    left
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

if [ -n "$keep" ] && hcloud server describe "$name" >/dev/null 2>&1; then
    echo "cloud-run: using $name" >&2
    made=no
else
    echo "cloud-run: creating $name, a $type in $location" >&2
    made=yes
    if ! hcloud server create --name "$name" --type "$type" --location "$location" --image ubuntu-24.04 \
        --ssh-key gitdesk-sim --label purpose=gitdesk-sim >/dev/null; then
        # Another command of the same name may have made it in between: then it is used.
        [ -n "$keep" ] && hcloud server describe "$name" >/dev/null 2>&1 || exit 1
        made=no
    fi
fi
ip=$(hcloud server ip "$name") || exit 1
stamp "$minutes"

reached=no
for _ in $(seq 1 40); do
    if ssh "${ssh_options[@]}" -o ConnectTimeout=5 "root@$ip" true 2>/dev/null; then
        reached=yes
        break
    fi
    sleep 3
done
[ "$reached" = yes ] || { echo "cloud-run: $name at $ip does not answer" >&2; exit 1; }

if [ "$made" = yes ]; then
    # Zig of this machine's version, from the list ziglang.org publishes, and what the copy needs.
    ssh "${ssh_options[@]}" "root@$ip" bash -s "$zig_version" <<'REMOTE' || exit 1
set -eu
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1
cloud-init status --wait >/dev/null 2>&1 || true
apt-get update -qq >/dev/null
apt-get install -y -qq xz-utils rsync git curl python3 >/dev/null
arch=$(uname -m)
url=$(curl -fsSL https://ziglang.org/download/index.json | python3 -I -c "
import json, sys
print(json.load(sys.stdin)['$1']['$arch-linux']['tarball'])")
mkdir -p /opt/zig
curl -fsSL "$url" | tar -xJ -C /opt/zig --strip-components=1
echo 'export PATH=/opt/zig:$PATH' >/root/.bash_profile
/opt/zig/zig version
touch /root/.ready
REMOTE
else
    # A server another command is still setting up is waited for.
    ready=no
    for _ in $(seq 1 60); do
        if ssh "${ssh_options[@]}" "root@$ip" test -f /root/.ready; then
            ready=yes
            break
        fi
        sleep 5
    done
    [ "$ready" = yes ] || { echo "cloud-run: $name was never set up" >&2; exit 1; }
fi

echo "cloud-run: copying $dir to $work" >&2
ssh "${ssh_options[@]}" "root@$ip" mkdir -p "$work" || exit 1
rsync -rlptz --delete --exclude .git --exclude .zig-cache --exclude zig-out --exclude "$out" \
    -e "$rsh" "$dir/" "root@$ip:$work/" || exit 1
ssh "${ssh_options[@]}" "root@$ip" "cd $work && chown -R root:root . && git init -q && git add -A &&
    git -c user.name=cloud -c user.email=cloud@localhost commit -q --allow-empty -m copied" || exit 1

echo "cloud-run: running on $(ssh "${ssh_options[@]}" "root@$ip" nproc) cores: $*" >&2
command=$(printf '%q ' "$@")
remote="cd $work && mkdir -p out && timeout ${minutes}m bash -lc $(printf '%q' "$command")"
ssh "${ssh_options[@]}" "root@$ip" "$remote" 2>&1 | tee "$out/run.log"
status=${PIPESTATUS[0]}

rsync -az -e "$rsh" "root@$ip:$work/out/" "$out/" || echo "cloud-run: nothing fetched" >&2
exit "$status"
