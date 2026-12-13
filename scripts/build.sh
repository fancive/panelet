#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p dist .build
staging=$(mktemp -d .build/package.XXXXXX)
trap 'rm -rf "$staging"' EXIT
app="$staging/Panelet.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$staging/Panelet.iconset"
plutil -lint Info.plist
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
swiftc -swift-version 5 -warnings-as-errors -O -whole-module-optimization -parse-as-library \
    Sources/Contracts.swift Sources/Localization.swift Sources/*/*.swift -o "$app/Contents/MacOS/Panelet"
swift scripts/Icon.swift "$staging/Panelet.iconset"
iconutil -c icns "$staging/Panelet.iconset" -o "$app/Contents/Resources/Panelet.icns"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ -e dist/Panelet.app ]]; then
    mv dist/Panelet.app "$staging/previous.app"
fi
mv "$app" dist/Panelet.app
printf 'Built %s/dist/Panelet.app\n' "$PWD"
