#!/bin/bash
# Runs a command on a server rented at Hetzner Cloud:
#
#   tools/cloud-run.sh [-t type] [-l location] [-d dir] [-o out] [-m minutes] [-k name] command ...
#   tools/cloud-run.sh -x name
#
#   -t  the server type (cx23: 2 shared cores; ccx63: 48 dedicated ones). `hcloud server-type list`
#   -l  the location (fsn1)
#   -d  the folder that is copied to the server, without .git, .zig-cache and zig-out (.)
#   -o  the local folder that gets what the command left in `out/` on the server, and in
#       `histories/` what it left in `zig-out/histories/` (cloud-out)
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
# The server runs Debian 13, set up as the tests against git need it: git of the version pinned
# below, git-lfs and an ssh server. The command runs as the user `gitdesk`, not as root, whom
# the disk refuses nothing. In the user's home the folder is a git repository of its own with
# Zig of the version of this machine on the PATH: ~/work, or for a kept server one folder for
# each local folder, so that two worktrees keep their caches apart. Two commands at once for the
# same folder would write the same files: run one after the other. The command runs there
# through `bash -lc`, and its output is shown and kept in <out>/run.log. The script ends with
# the command's status.
set -u

# git of the version on this Mac, which the tests against git pass with, built from the
# release's tarball, whose SHA-256 kernel.org lists in sha256sums.asc.
git_version=2.54.0
git_sha256=f689162364c10de79ef89aa8dbf48731eb057e34edbbd20aca510ce0154681a3
# The version of the setup below: a kept server set up by another one is not used.
setup=2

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
    work=/home/gitdesk/work-$part-$(printf '%s' "$whole" | cksum | cut -d' ' -f1)
else
    name=gitdesk-sim-$(date +%s)
    work=/home/gitdesk/work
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
    if ! hcloud server create --name "$name" --type "$type" --location "$location" --image debian-13 \
        --ssh-key gitdesk-sim --label purpose=gitdesk-sim >/dev/null; then
        # Another command of the same name may have made it in between: then it is used.
        [ -n "$keep" ] && hcloud server describe "$name" >/dev/null 2>&1 || exit 1
        made=no
    fi
    # A server of that name deleted elsewhere, as tools/cloud-watch.sh deletes one, left its key:
    # the new one has its own.
    [ "$made" = yes ] && rm -f "$known"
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
    # Zig of this machine's version, from the list ziglang.org publishes; git of the version
    # pinned above, built from git's own release, as git's tests need one as new as this Mac's
    # (Debian's is older); git-lfs and the ssh server of Debian, which the tests of LFS and of
    # ssh run; and the user `gitdesk`, who takes the key of root's login.
    ssh "${ssh_options[@]}" "root@$ip" bash -s "$zig_version" "$git_version" "$git_sha256" "$setup" <<'REMOTE' || exit 1
set -eu
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1
cloud-init status --wait >/dev/null 2>&1 || true
apt-get update -qq >/dev/null
apt-get install -y -qq xz-utils rsync curl python3 git-lfs openssh-server make gcc libc6-dev \
    libcurl4-openssl-dev libexpat1-dev libssl-dev zlib1g-dev >/dev/null
arch=$(uname -m)
url=$(curl -fsSL https://ziglang.org/download/index.json | python3 -I -c "
import json, sys
print(json.load(sys.stdin)['$1']['$arch-linux']['tarball'])")
mkdir -p /opt/zig
curl -fsSL "$url" | tar -xJ -C /opt/zig --strip-components=1
/opt/zig/zig version
build=$(mktemp -d)
curl -fsSL -o "$build/git.tar.xz" "https://mirrors.edge.kernel.org/pub/software/scm/git/git-$2.tar.xz"
echo "$3  $build/git.tar.xz" | sha256sum --check --quiet
tar -xJ -C "$build" --strip-components=1 -f "$build/git.tar.xz"
make -C "$build" -j"$(nproc)" prefix=/usr/local NO_GETTEXT=YesPlease NO_TCLTK=YesPlease install >/dev/null
rm -rf "$build"
/usr/local/bin/git --version
id gitdesk >/dev/null 2>&1 || useradd --create-home --shell /bin/bash gitdesk
install -d -o gitdesk -g gitdesk -m 700 /home/gitdesk/.ssh
install -o gitdesk -g gitdesk -m 600 /root/.ssh/authorized_keys /home/gitdesk/.ssh/authorized_keys
echo 'export PATH=/opt/zig:$PATH' >/home/gitdesk/.bash_profile
chown gitdesk:gitdesk /home/gitdesk/.bash_profile
touch "/root/.ready-$4"
REMOTE
else
    # A server another command is still setting up is waited for; one set up otherwise, by
    # another version of this script, is not used.
    ready=no
    for _ in $(seq 1 60); do
        marks=$(ssh "${ssh_options[@]}" "root@$ip" 'ls /root/.ready* 2>/dev/null')
        case $marks in
        *"/root/.ready-$setup"*) ready=yes ;;
        ?*) ready=other ;;
        esac
        [ "$ready" = no ] || break
        sleep 5
    done
    case $ready in
    yes) ;;
    other)
        echo "cloud-run: $name was set up by another version of this script: delete it with -x $keep" >&2
        exit 1
        ;;
    *)
        echo "cloud-run: $name was never set up" >&2
        exit 1
        ;;
    esac
fi

echo "cloud-run: copying $dir to $work" >&2
ssh "${ssh_options[@]}" "gitdesk@$ip" mkdir -p "$work" || exit 1
rsync -rlptz --delete --exclude .git --exclude .zig-cache --exclude zig-out --exclude "$out" \
    -e "$rsh" "$dir/" "gitdesk@$ip:$work/" || exit 1
ssh "${ssh_options[@]}" "gitdesk@$ip" "cd $work && git init -q && git add -A &&
    git -c user.name=cloud -c user.email=cloud@localhost commit -q --allow-empty -m copied" || exit 1

echo "cloud-run: running on $(ssh "${ssh_options[@]}" "gitdesk@$ip" nproc) cores: $*" >&2
command=$(printf '%q ' "$@")
remote="cd $work && mkdir -p out && timeout ${minutes}m bash -lc $(printf '%q' "$command")"
ssh "${ssh_options[@]}" "gitdesk@$ip" "$remote" 2>&1 | tee "$out/run.log"
status=${PIPESTATUS[0]}

rsync -az -e "$rsh" "gitdesk@$ip:$work/out/" "$out/" || echo "cloud-run: nothing fetched" >&2
# The histories of the rounds of a simulation that failed, where the command kept any.
if ssh "${ssh_options[@]}" "gitdesk@$ip" test -d "$work/zig-out/histories"; then
    rsync -az -e "$rsh" "gitdesk@$ip:$work/zig-out/histories/" "$out/histories/" ||
        echo "cloud-run: no histories fetched" >&2
fi
exit "$status"
