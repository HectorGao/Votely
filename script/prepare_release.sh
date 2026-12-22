#!/usr/bin/env bash
# Run after testing the release build. Publish the ZIP, checksum and signed
# appcast together as a single, non-prerelease GitHub Release.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
DIR="${1:-$PWD/dist}"
APP="$DIR/Votely.app"
PLIST="$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$PLIST")"
[[ "$VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]
ZIP="Votely-$VERSION-macOS-arm64.zip"
TOOL="$PWD/.build/release-tools/ReleaseFeed"
[[ ! -e "$DIR/$ZIP" ]] || { echo "Archive already exists. Use a fresh staging directory." >&2; exit 1; }
[[ "$(lipo -archs "$APP/Contents/MacOS/Votely")" == "arm64" ]]
codesign --verify --deep --strict "$APP"
if [[ ! -x "$TOOL" || script/ReleaseFeed.swift -nt "$TOOL" ]]; then
    mkdir -p .build/release-tools
    swiftc -O script/ReleaseFeed.swift -o "$TOOL"
fi
ditto -c -k --keepParent --norsrc --noextattr --noacl "$APP" "$DIR/$ZIP"
(cd "$DIR" && shasum -a 256 "$ZIP" > "$ZIP.sha256" && shasum -a 256 -c "$ZIP.sha256")
"$TOOL" --sign "$DIR"
plutil -lint "$PLIST"
/usr/bin/xmllint --noout "$DIR/appcast.xml"
echo "Release files: $DIR/$ZIP, $ZIP.sha256, appcast.xml"
