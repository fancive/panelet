#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0

if (( $# > 1 )) || [[ $# == 1 && ${1:-} != --ci ]]; then
    echo "Usage: $0 [--ci]" >&2
    exit 2
fi
mode=${1:-full}
mkdir -p .build
output=.build
if [[ $mode == --ci ]]; then
    # Keep Bundle.main independent of resources left by earlier local runs.
    output=$(mktemp -d .build/tests.XXXXXX)
    trap 'rm -rf "$output"' EXIT
fi

plutil -lint Resources/{en,zh-Hans}.lproj/Localizable.strings
swift -swift-version 5 -warnings-as-errors - <<'SWIFT'
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

func strings(_ language: String) throws -> [String: String] {
    let url = URL(fileURLWithPath: "Resources/\(language).lproj/Localizable.strings")
    let data = try Data(contentsOf: url)
    guard let table = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String],
          !table.isEmpty else { fail("Expected a nonempty string table at \(url.path)") }
    for (key, value) in table where value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        fail("Empty \(language) translation for \(key)")
    }
    return table
}

let en = try strings("en")
let zh = try strings("zh-Hans")
let missing = Set(en.keys).symmetricDifference(zh.keys)
guard missing.isEmpty else { fail("Unmatched localization keys: \(missing.sorted())") }
print("PASS en and zh-Hans share \(en.count) localization keys")
SWIFT

cp -R Resources/*.lproj "$output/"
run_test() {
    local kind="$1" name="$2"
    shift 2
    local binary="$output/${name}Tests"
    swiftc -swift-version 5 -warnings-as-errors -parse-as-library Sources/Contracts.swift Sources/Localization.swift "$@" \
        "Tests/${name}Tests.swift" -o "$binary"
    if [[ $mode == --ci && $kind != headless ]]; then
        echo "SKIP ${name}Tests execution (compiled only, requires a GUI session)"
        return
    fi
    "$binary" -AppleLanguages '(zh-Hans)'
    case "$name" in
        Localization|Settings) "$binary" -AppleLanguages '(en)' ;;
        Panel) PANELET_PANEL_SNAPSHOT="${PANELET_PANEL_SNAPSHOT_EN:-}" "$binary" -AppleLanguages '(en)' ;;
    esac
}

run_test headless Localization Sources/Preferences/Preferences.swift
run_test headless Core Sources/Core/*.swift
run_test headless Accessibility Sources/Accessibility/*.swift
run_test headless Preferences Sources/Preferences/*.swift
run_test headless Workflow Sources/Core/*.swift Sources/Preferences/Preferences.swift
run_test gui App Sources/App/GlobalShortcut.swift Sources/Preferences/Preferences.swift
run_test gui Settings Sources/App/GlobalShortcut.swift Sources/Preferences/*.swift
run_test gui Panel Sources/{Accessibility,Core}/*.swift Sources/App/Controller.swift Sources/Preferences/Preferences.swift
