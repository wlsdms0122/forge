#!/bin/bash
# instance.sh <folder of the binaries> [command ...]: runs a command, or a shell
# where none is given, in an empty home, with the `forge` of that folder first of
# its `PATH`. An instance it starts there is apart from every other of the
# machine, and nothing of what the caller has in its variables reaches it.
#
# No daemon is started for the command. What it leaves running there, a daemon
# among it, is ended with it, and the home is removed. It exits as the command
# does.
set -uo pipefail

[ $# -ge 1 ] || { echo "usage: tool/instance.sh <folder of the binaries> [command ...]" >&2; exit 2; }
folder="$(cd "$1" && pwd)" || exit 2
shift
[ -x "$folder/forge" ] || { echo "no forge in $folder" >&2; exit 2; }

# A path short enough for the sockets under it, and spelled as a daemon spells it.
home="$(mktemp -d /private/tmp/forge-home-XXXXXX)" || exit 1
clean=(
    env -i
    HOME="$home" XDG_CONFIG_HOME="$home/.config" TMPDIR="$home/tmp"
    PATH="$folder:/usr/bin:/bin:/usr/sbin:/sbin"
    LANG=en_US.UTF-8 TERM="${TERM:-dumb}"
)

leave() {
    local pid left
    
    # Whatever the command started has `held` open from its first moment, and a
    # daemon started without what its parent had open has at least its lock.
    left="$(/usr/sbin/lsof -t "$home/held" "$home"/.config/forge/*/forged.lock 2>/dev/null)"
    [ -z "$left" ] || kill $left 2>/dev/null
    
    for pid in $left; do
        for _ in {1..200}; do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
        kill -KILL "$pid" 2>/dev/null
    done
    
    # The folder a daemon gives an agy process lets nothing in it be removed.
    chmod -R u+w "$home" 2>/dev/null
    rm -rf "$home"
}
trap leave EXIT

mkdir "$home/.config" "$home/tmp"

# 5 is what `forge status` exits with where no daemon answers, and none can in a
# home that is empty.
said="$("${clean[@]}" forge status 2>&1)"
if [ $? -ne 5 ]; then
    printf 'a home of its own has no daemon, and forge status said:\n%s\n' "$said" >&2
    exit 1
fi

[ $# -gt 0 ] || set -- /bin/sh
"${clean[@]}" "$@" 9> "$home/held"
