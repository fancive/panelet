#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0

output=$(mktemp -d "${TMPDIR:-/tmp}/panelet-live-ax.XXXXXX")
trap 'rm -rf "$output"' EXIT
swiftc -swift-version 5 -warnings-as-errors -parse-as-library \
    Sources/Contracts.swift Sources/Localization.swift Sources/{Accessibility,Core}/*.swift \
    Tests/LiveAXTests.swift -o "$output/LiveAXTests"
"$output/LiveAXTests"
