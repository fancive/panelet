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
compile() {
    swiftc -swift-version 5 -warnings-as-errors -O -whole-module-optimization -parse-as-library \
        Sources/Contracts.swift Sources/Localization.swift Sources/*/*.swift "$@"
}
binary="$app/Contents/MacOS/Panelet"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    for arch in arm64 x86_64; do
        compile -target "$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -o "$staging/$arch"
    done
    lipo -create "$staging/arm64" "$staging/x86_64" -output "$binary"
else
    compile -o "$binary"
fi
swift scripts/Icon.swift "$staging/Panelet.iconset"
iconutil -c icns "$staging/Panelet.iconset" -o "$app/Contents/Resources/Panelet.icns"
if [[ "${CODE_SIGN_IDENTITY:--}" == "-" ]]; then
    codesign --force --sign - --timestamp=none "$app"
else
    codesign --force --sign "$CODE_SIGN_IDENTITY" --options runtime --timestamp "$app"
fi
codesign --verify --all-architectures --strict "$app"
if [[ -e dist/Panelet.app ]]; then
    mv dist/Panelet.app "$staging/previous.app"
fi
mv "$app" dist/Panelet.app
printf 'Built %s/dist/Panelet.app\n' "$PWD"
