#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(cat VERSION)
swift build -c release
app=TilePad.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" dist
cp .build/release/TilePad "$app/MacOS/"
cp Packaging/Info.plist "$app/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$app/Info.plist"
cp AppIcon.icns "$app/Resources/"
codesign --force --sign - TilePad.app
codesign --verify --strict --deep TilePad.app
ditto -c -k --keepParent TilePad.app "dist/TilePad-macOS-$(uname -m).zip"
