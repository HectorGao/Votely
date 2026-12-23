#!/usr/bin/env bash
# Build the drag-to-install disk image from the very same bundle as the updater.
# Packaging only: python3 -m pip install ds-store==1.3.3 mac-alias==2.2.2
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="$(cd "${1:-$PWD/dist}" && pwd)"
APP="$DIR/Votely.app"
PLIST="$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$PLIST")"
[[ "$VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ && "$(lipo -archs "$APP/Contents/MacOS/Votely")" == arm64 ]]
DMG="Votely-$VERSION-macOS-arm64.dmg"
[[ ! -e "$DIR/$DMG" ]] || { echo "Use a fresh staging directory." >&2; exit 1; }
codesign --verify --deep --strict "$APP"
python3 -c "import ds_store, mac_alias"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/VotelyDisk.XXXXXXXX")"
MOUNT="$WORK/Volume"
mkdir "$MOUNT"
hdiutil create -size 48m -volname Votely -fs HFS+ "$WORK/build.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$MOUNT" "$WORK/build.dmg"
trap 'hdiutil detach "$MOUNT"' EXIT

ditto "$APP" "$MOUNT/Votely.app"
ln -s /Applications "$MOUNT/Applications"
mkdir "$MOUNT/.background"
swift script/DiskBackground.swift "$MOUNT/.background/Install.tiff"
python3 - "$MOUNT" <<'PY'
import os
import sys
from ds_store import DSStore
from mac_alias import Alias

root = sys.argv[1]
background = Alias.for_file(os.path.join(root, ".background", "Install.tiff"))
with DSStore.open(os.path.join(root, ".DS_Store"), "w+") as ds:
    ds["."]["vSrn"] = ("long", 1)
    ds["."]["icvl"] = ("type", b"icnv")
    ds["."]["bwsp"] = {
        "ShowStatusBar": False, "ShowTabView": False, "ShowToolbar": False,
        "ShowPathbar": False, "ShowSidebar": False, "ContainerShowSidebar": False,
        "WindowBounds": "{{265, 183}, {540, 304}}",
    }
    ds["."]["icvp"] = {
        "viewOptionsVersion": 1, "backgroundType": 2, "arrangeBy": "none",
        "backgroundImageAlias": background.to_bytes(), "iconSize": 114.0,
        "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
        "scrollPositionX": 0.0, "scrollPositionY": 0.0, "textSize": 14.0,
        "labelOnBottom": True, "showIconPreview": True, "showItemInfo": False,
    }
    ds["Votely.app"]["Iloc"] = (126, 136)
    ds["Applications"]["Iloc"] = (414, 136)
PY

hdiutil detach "$MOUNT"
trap - EXIT
hdiutil convert "$WORK/build.dmg" -format UDZO -o "$DIR/$DMG"
hdiutil verify "$DIR/$DMG"
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$MOUNT" "$DIR/$DMG"
trap 'hdiutil detach "$MOUNT"' EXIT
[[ "$(readlink "$MOUNT/Applications")" == /Applications ]]
codesign --verify --deep --strict "$MOUNT/Votely.app"
cmp "$APP/Contents/MacOS/Votely" "$MOUNT/Votely.app/Contents/MacOS/Votely"
(cd "$DIR" && shasum -a 256 "$DMG" > "$DMG.sha256" && shasum -a 256 -c "$DMG.sha256")
