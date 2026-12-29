#!/bin/bash
# Runs the suites of every Swift package that has any, each to its end though
# one before it failed. Arguments go to each `swift test`.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0

for package in forge forge-service conformance; do
    swift test --package-path "$root/package/$package" "$@" || failed=1
done

exit "$failed"
