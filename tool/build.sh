#!/bin/bash
# Builds the release binaries and leaves them side by side in `.build`: `forge`
# and the services that come with it. Those are addresses that do not move when
# Swift rearranges its own build directory, and a daemon finds the services by
# name because they stand beside it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

build() {
    swift build --package-path "$root/package/$1" -c release "${@:2}"
}

# leave <package> <name>...
leave() {
    local products name

    # Asked for rather than spelled out: the bin path is named after the
    # toolchain's layout.
    products="$(build "$1" --show-bin-path)"

    for name in "${@:2}"; do
        [ -f "$products/$name" ] || { echo "built, but no product at $products/$name" >&2; exit 1; }
        install -m 0755 "$products/$name" "$root/.build/$name"
        echo ".build/$name $("$root/.build/$name" --version)"
    done
}

# Both are built before either is left, so a build that fails leaves the four
# as they were.
build forge
build forge-service

mkdir -p "$root/.build"
leave forge forge
leave forge-service forge-job forge-inbox forge-mailbox
