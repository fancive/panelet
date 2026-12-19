#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0

if (( $# > 1 )) || [[ $# == 1 && ${1:-} != --compile-only ]]; then
    echo "Usage: $0 [--compile-only]" >&2
    exit 2
fi

output=$(mktemp -d "${TMPDIR:-/tmp}/panelet-live-ax.XXXXXX")
trap 'rm -rf "$output"' EXIT
cp -R Resources/*.lproj "$output/"
swiftc -swift-version 5 -warnings-as-errors -parse-as-library \
    Sources/Contracts.swift Sources/Localization.swift Sources/{Accessibility,Core}/*.swift \
    Tests/LiveAXTests.swift -o "$output/LiveAXTests"
if (( $# == 0 )); then
    "$output/LiveAXTests"
fi
