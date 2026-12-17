#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p .build
cp -R Resources/*.lproj .build/
run_test() {
    local name="$1"
    shift
    swiftc -swift-version 5 -warnings-as-errors -parse-as-library Sources/Contracts.swift Sources/Localization.swift "$@" \
        "Tests/${name}Tests.swift" -o ".build/${name}Tests"
    ".build/${name}Tests" -AppleLanguages '(zh-Hans)'
}
run_test Localization Sources/Preferences/Preferences.swift
.build/LocalizationTests -AppleLanguages '(en)'
run_test Core Sources/Core/*.swift
run_test Accessibility Sources/Accessibility/*.swift
run_test Preferences Sources/Preferences/*.swift
run_test Workflow Sources/Core/*.swift Sources/Preferences/Preferences.swift
run_test App Sources/App/GlobalShortcut.swift Sources/Preferences/Preferences.swift
run_test Settings Sources/App/GlobalShortcut.swift Sources/Preferences/*.swift
run_test Panel Sources/{Accessibility,Core}/*.swift Sources/App/Controller.swift Sources/Preferences/Preferences.swift

PANELET_PANEL_SNAPSHOT="${PANELET_PANEL_SNAPSHOT_EN:-}" .build/PanelTests -AppleLanguages '(en)'
