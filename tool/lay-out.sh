#!/bin/bash
# lay-out.sh <folder> <folder of forge> <folder of the services>: puts the
# binaries and the packages that come with Forge into a folder as they are
# installed. What an earlier one left there is replaced.
#
#   bin/forge                 finds the packages by its own place
#   bin/forge-<service>       a daemon finds it by name, and so does a person
#   lib/forge/package/<name>  one of `resource/package`, with its program in `bin`
#
# The program of a package is in the package, and `bin` has a link to it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ $# -eq 3 ] || { echo "usage: tool/lay-out.sh <folder> <folder of forge> <folder of the services>" >&2; exit 2; }
folder="$1" forge="$2" services="$3"

for product in "$forge/forge" "$services"/forge-{job,inbox,mailbox}; do
    [ -f "$product" ] || { echo "no product at $product" >&2; exit 1; }
done

rm -rf "$folder/bin" "$folder/lib/forge"
mkdir -p "$folder/bin" "$folder/lib/forge"
cp -R "$root/resource/package" "$folder/lib/forge/package"
install -m 0755 "$forge/forge" "$folder/bin/forge"

for service in job inbox mailbox; do
    package="lib/forge/package/$service"
    
    if [ -d "$folder/$package" ]; then
        mkdir -p "$folder/$package/bin"
        install -m 0755 "$services/forge-$service" "$folder/$package/bin/forge-$service"
        ln -s "../$package/bin/forge-$service" "$folder/bin/forge-$service"
    else
        install -m 0755 "$services/forge-$service" "$folder/bin/forge-$service"
    fi
done
