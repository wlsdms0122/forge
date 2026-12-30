#!/bin/bash
# Builds the release binaries and lays them out in `.build` as they are
# installed, the binary at `.build/bin/forge`. Those are addresses that do not
# move when Swift rearranges its own build directory.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

build() {
    swift build --package-path "$root/package/$1" -c release "${@:2}"
}

# Both are built before either is laid out, so a build that fails leaves what
# was there as it was.
build forge
build forge-service

# Asked for rather than spelled out: the bin path is named after the
# toolchain's layout.
"$root/tool/lay-out.sh" "$root/.build" "$(build forge --show-bin-path)" "$(build forge-service --show-bin-path)"

for name in forge forge-job forge-inbox forge-mailbox; do
    echo ".build/bin/$name $("$root/.build/bin/$name" --version)"
done
