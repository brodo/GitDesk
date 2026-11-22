#!/bin/bash
# Runs a command on a server rented for it at Hetzner Cloud, and deletes the server afterwards:
#
#   tools/cloud-run.sh [-t type] [-l location] [-d dir] [-o out] [-m minutes] command [argument ...]
#
#   -t  the server type (cx23: 2 shared cores; ccx63: 48 dedicated ones). `hcloud server-type list`
#   -l  the location (fsn1)
#   -d  the folder that is copied to the server, without .git, .zig-cache and zig-out (.)
#   -o  the local folder that gets what the command left in `out/` on the server (cloud-out)
#   -m  the most minutes the command may run before it is ended (180)
#
# It needs hcloud(1) with an active context (`hcloud context create`), rsync and ssh. The server
# is billed from its creation to its deletion, whether it runs or not, so the script deletes it
# on every way out and then lists the servers it has left: there should be none. Each is named
# gitdesk-sim-<time> and labelled purpose=gitdesk-sim, in the project of the context, and can be
# deleted in Hetzner's console as well.
#
# On the server the folder is /root/work, a git repository of one commit, with Zig of the version
# of this machine on the PATH. The command runs there through `bash -lc`, and its output is shown
# and kept in <out>/run.log. The script ends with the command's status.
set -u

type=cx23
location=fsn1
dir=.
out=cloud-out
minutes=180
while getopts "t:l:d:o:m:" flag; do
    case $flag in
    t) type=$OPTARG ;;
    l) location=$OPTARG ;;
    d) dir=$OPTARG ;;
    o) out=$OPTARG ;;
    m) minutes=$OPTARG ;;
    *) exit 64 ;;
    esac
done
shift $((OPTIND - 1))
if [ $# -eq 0 ]; then
    echo "usage: tools/cloud-run.sh [-t type] [-l location] [-d dir] [-o out] [-m minutes] command ..." >&2
    exit 64
fi

for tool in hcloud rsync ssh ssh-keygen zig; do
    command -v "$tool" >/dev/null || { echo "cloud-run: $tool is not installed" >&2; exit 69; }
done
zig_version=$(zig version)

state=${GITDESK_CLOUD:-$HOME/Library/Caches/GitDesk/cloud}
mkdir -p "$state" "$out"
key=$state/id_ed25519
[ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C gitdesk-sim -f "$key"
if ! hcloud ssh-key describe gitdesk-sim >/dev/null 2>&1; then
    hcloud ssh-key create --name gitdesk-sim --public-key-from-file "$key.pub" >/dev/null || exit 1
fi

name=gitdesk-sim-$(date +%s)
known=$state/known_hosts-$name
ssh_options=(-i "$key" -o UserKnownHostsFile="$known" -o StrictHostKeyChecking=accept-new
    -o ServerAliveInterval=30 -o LogLevel=ERROR)

cleanup() {
    trap - EXIT INT TERM HUP
    echo "cloud-run: deleting $name" >&2
    hcloud server delete "$name" >/dev/null 2>&1 || hcloud server delete "$name" >&2
    rm -f "$known"
    left=$(hcloud server list -l purpose=gitdesk-sim -o noheader -o columns=name,age)
    if [ -n "$left" ]; then
        echo "cloud-run: SERVERS LEFT, still billed:" >&2
        echo "$left" >&2
    else
        echo "cloud-run: no server left" >&2
    fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

echo "cloud-run: creating $name, a $type in $location" >&2
hcloud server create --name "$name" --type "$type" --location "$location" --image ubuntu-24.04 \
    --ssh-key gitdesk-sim --label purpose=gitdesk-sim >/dev/null || exit 1
ip=$(hcloud server ip "$name") || exit 1

reached=no
for _ in $(seq 1 40); do
    if ssh "${ssh_options[@]}" -o ConnectTimeout=5 "root@$ip" true 2>/dev/null; then
        reached=yes
        break
    fi
    sleep 3
done
[ "$reached" = yes ] || { echo "cloud-run: $name at $ip does not answer" >&2; exit 1; }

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
mkdir -p /opt/zig /root/work
curl -fsSL "$url" | tar -xJ -C /opt/zig --strip-components=1
echo 'export PATH=/opt/zig:$PATH' >/root/.bash_profile
/opt/zig/zig version
REMOTE

echo "cloud-run: copying $dir" >&2
rsync -rlptz --delete --exclude .git --exclude .zig-cache --exclude zig-out --exclude "$out" \
    -e "ssh ${ssh_options[*]}" "$dir/" "root@$ip:/root/work/" || exit 1
ssh "${ssh_options[@]}" "root@$ip" 'cd /root/work && chown -R root:root . && git init -q && git add -A &&
    git -c user.name=cloud -c user.email=cloud@localhost commit -q -m base' || exit 1

echo "cloud-run: running on $(ssh "${ssh_options[@]}" "root@$ip" nproc) cores: $*" >&2
command=$(printf '%q ' "$@")
remote="cd /root/work && mkdir -p out && timeout ${minutes}m bash -lc $(printf '%q' "$command")"
ssh "${ssh_options[@]}" "root@$ip" "$remote" 2>&1 | tee "$out/run.log"
status=${PIPESTATUS[0]}

rsync -az -e "ssh ${ssh_options[*]}" "root@$ip:/root/work/out/" "$out/" || echo "cloud-run: nothing fetched" >&2
exit "$status"
