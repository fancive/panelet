#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p dist .build
staging=$(mktemp -d .build/package.XXXXXX)
trap 'rm -rf "$staging"' EXIT
app="$staging/Panelet.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$staging/Panelet.iconset"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
info="$app/Contents/Info.plist"
plutil -lint "$info"
check_info() {
    local actual
    actual=$(plutil -extract "$1" raw -expect "${3:-string}" "$info")
    if [[ -z $actual || ($# -ge 2 && $actual != "$2") ]]; then
        echo "Invalid Info.plist value for $1: '$actual'" >&2
        exit 1
    fi
}
check_info CFBundleIdentifier local.panelet.windowmanager
check_info CFBundleExecutable Panelet
check_info CFBundlePackageType APPL
check_info CFBundleIconFile Panelet
check_info CFBundleDevelopmentRegion en
check_info CFBundleShortVersionString
check_info CFBundleVersion
check_info LSMinimumSystemVersion "$MACOSX_DEPLOYMENT_TARGET"
check_info LSUIElement true bool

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
    lipo "$binary" -verify_arch arm64 x86_64
    lipo -archs "$binary"
else
    compile -o "$binary"
fi
swift -swift-version 5 -warnings-as-errors scripts/Icon.swift "$staging/Panelet.iconset"
iconutil -c icns "$staging/Panelet.iconset" -o "$app/Contents/Resources/Panelet.icns"
test -s "$app/Contents/Resources/Panelet.icns"
for table in Resources/{en,zh-Hans}.lproj/Localizable.strings; do
    cmp "$table" "$app/Contents/$table"
done
if [[ "${CODE_SIGN_IDENTITY:--}" == "-" ]]; then
    codesign --force --sign - --timestamp=none "$app"
else
    codesign --force --sign "$CODE_SIGN_IDENTITY" --options runtime --timestamp "$app"
fi
codesign --verify --all-architectures --strict --verbose "$app"
if [[ -e dist/Panelet.app ]]; then
    mv dist/Panelet.app "$staging/previous.app"
fi
mv "$app" dist/Panelet.app
printf 'Built %s/dist/Panelet.app\n' "$PWD"
