#!/bin/bash
# lay-out.sh <folder> <folder of forge> <folder of the services>: puts the
# binaries and the packages that come with Forge into a folder as they are
# installed. What an earlier one left there is replaced.
#
#   bin/forge                 finds the packages by its own place
#   lib/forge/package/<name>  one of `resource/package`, a service's with its
#                             program in `bin`
#   bin/forge-<service>       a link to that program, by which a person and a run
#                             find it
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ $# -eq 3 ] || { echo "usage: tool/lay-out.sh <folder> <folder of forge> <folder of the services>" >&2; exit 2; }
folder="$1" forge="$2" services="$3"
names=(job inbox mailbox)

for product in "$forge/forge" "${names[@]/#/$services/forge-}"; do
    [ -f "$product" ] || { echo "no product at $product" >&2; exit 1; }
done

rm -rf "$folder/bin" "$folder/lib/forge"
mkdir -p "$folder/bin" "$folder/lib/forge"
cp -R "$root/resource/package" "$folder/lib/forge/package"
install -m 0755 "$forge/forge" "$folder/bin/forge"

for service in "${names[@]}"; do
    program="lib/forge/package/$service/bin/forge-$service"
    
    mkdir -p "$(dirname "$folder/$program")"
    install -m 0755 "$services/forge-$service" "$folder/$program"
    ln -s "../$program" "$folder/bin/forge-$service"
done
