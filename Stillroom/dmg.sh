#!/bin/bash
# Assemble and check a Finder drag-to-install disk image. Offline by default.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${STILLROOM_OUTPUT:-Stillroom.app}"
dmg="${STILLROOM_DMG:-Stillroom-0.7.1.dmg}"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 0.7.1
codesign --verify --strict --deep "$app"
stage="$(mktemp -d "${TMPDIR:-/tmp}/Stillroom-DMG.XXXXXX")"
root="$stage/Stillroom"
mount="$stage/mounted"
mkdir -p "$root" "$mount"
ditto --norsrc "$app" "$root/Stillroom.app"
ln -s /Applications "$root/Applications"
if [[ -n "${BONUS_STILLS:-}" ]]; then
    mkdir "$root/Bonus Stills"
    cp -X "$BONUS_STILLS/31.png" "$root/Bonus Stills/Naruto 1.png"
    cp -X "$BONUS_STILLS/32.png" "$root/Bonus Stills/Naruto 2.png"
fi
hdiutil create -volname Stillroom -srcfolder "$root" -fs HFS+ -format UDZO "$stage/build.dmg"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --verify -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$root/Stillroom.app"
    codesign --timestamp --sign "$SIGN_IDENTITY" "$stage/build.dmg"
    codesign --verify --strict "$stage/build.dmg"
fi
hdiutil verify "$stage/build.dmg" >/dev/null
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$stage/build.dmg" >/dev/null
trap 'hdiutil detach "$mount" >/dev/null' EXIT
codesign --verify --strict --deep "$mount/Stillroom.app"
test "$(readlink "$mount/Applications")" = /Applications
cmp "$mount/Stillroom.app/Contents/MacOS/Stillroom" "$app/Contents/MacOS/Stillroom"
diff -qr Stillroom/Artwork "$mount/Stillroom.app/Contents/Resources/Artwork"
if [[ -n "${BONUS_STILLS:-}" ]]; then
    cmp "$BONUS_STILLS/31.png" "$mount/Bonus Stills/Naruto 1.png"
    cmp "$BONUS_STILLS/32.png" "$mount/Bonus Stills/Naruto 2.png"
fi
hdiutil detach "$mount" >/dev/null
trap - EXIT
mv "$stage/build.dmg" "$dmg"
echo "Verified $dmg"
