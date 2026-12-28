#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$(pwd)/.build/cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
app="${STILLROOM_OUTPUT:-../Stillroom.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
mkdir -p "$app/Contents/Resources/Artwork"
for index in {1..30}; do
    i="$(printf '%02d' "$index")"
    test -s "Artwork/$i.png" || { echo "Missing Artwork/$i.png" >&2; exit 1; }
    cp -X "Artwork/$i.png" "$app/Contents/Resources/Artwork/"
done
cp -X Artwork/Daily.json "$app/Contents/Resources/Artwork/"
cp Info.plist "$app/Contents/"
target="$(uname -m)-apple-macosx14.0"
xcrun swiftc -target "$target" -swift-version 5 -O Colors.swift Hardware.swift HardwareControl.swift Limits.swift Model.swift LimitsView.swift Daily.swift LivingWallpaper.swift Desk.swift Desktop.swift Views.swift Home.swift HomePins.swift Search.swift DesktopImage.swift IslandLayout.swift Island.swift Reader.swift Settings.swift -o "$app/Contents/MacOS/Stillroom"
xcrun swiftc -target "$target" -O Colors.swift Hardware.swift Restore.swift -o "$app/Contents/MacOS/StillroomRestore"
sign=(--force --sign "${SIGN_IDENTITY:--}" --options runtime)
if [[ -n "${SIGN_IDENTITY:-}" ]]; then sign+=(--timestamp); fi
codesign "${sign[@]}" --entitlements Restore.plist "$app/Contents/MacOS/StillroomRestore"
xcrun swift Icon.swift
iconutil -c icns .build/Stillroom.iconset -o "$app/Contents/Resources/Stillroom.icns"
codesign "${sign[@]}" --entitlements Entitlements.plist "$app"
codesign --verify --deep --strict "$app"
codesign -d --entitlements - --xml "$app" 2>/dev/null > .build/grants.plist
python3 - <<'PY'
import plistlib
with open('.build/grants.plist','rb') as f:
    assert plistlib.load(f)=={'com.apple.security.app-sandbox':True,'com.apple.security.files.user-selected.read-only':True,'com.apple.security.temporary-exception.mach-lookup.global-name':['com.apple.backlightd'],'com.apple.security.temporary-exception.shared-preference.read-write':['com.apple.coregraphics','com.apple.dock']}
PY
