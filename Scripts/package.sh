#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
Scripts/build-updater.sh
swift Scripts/Icon.swift .build/AkkoControl.iconset
iconutil -c icns .build/AkkoControl.iconset -o .build/AkkoControl.icns
mkdir -p dist
base=$(mktemp -d .build/bundle.XXXXXX)
trap 'rm -rf "$base"' EXIT
app="$base/Akko Control.app"
mkdir -p "$app/Contents"/{MacOS,Resources,Frameworks}
cp Resources/Info.plist "$app/Contents"
cp "$bin/AkkoControl" .build/wb32/wb32 "$app/Contents/MacOS/"
cp .build/wb32/libusb-1.0.0.dylib "$app/Contents/Frameworks/"
cp .build/AkkoControl.icns .build/wb32/*-LICENSE "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/AkkoControl-LICENSE"
cp THIRD_PARTY.md "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
"$app/Contents/MacOS/wb32" -V
if [[ -d "dist/Akko Control.app" ]]; then
    mv "dist/Akko Control.app" "$base/previous.app"
fi
mv "$app" dist/
echo "Built $PWD/dist/Akko Control.app"
