#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$(mktemp -d "${TMPDIR:-/tmp}/Stillroom-release.XXXXXX")"
release="$base/Stillroom for Mac"
app="${STILLROOM_OUTPUT:-Stillroom.app}"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 0.7.7
mkdir -p "$release/Stillroom"
cp README.md .gitignore "$release/"
cp Stillroom/*.swift Stillroom/*.sh Stillroom/*.plist Stillroom/Sources.md "$release/Stillroom/"
ditto --norsrc Stillroom/Artwork "$release/Stillroom/Artwork"
ditto --norsrc "$app" "$release/Stillroom.app"
ditto -c -k --norsrc --keepParent "$release" "$base/Stillroom-Mac.zip"
cp "$base/Stillroom-Mac.zip" Stillroom-Mac.zip
ditto -x -k Stillroom-Mac.zip "$base/check"
codesign --verify --deep --strict "$base/check/Stillroom for Mac/Stillroom.app"
cmp "$base/check/Stillroom for Mac/Stillroom.app/Contents/MacOS/Stillroom" "$app/Contents/MacOS/Stillroom"
unzip -tq Stillroom-Mac.zip
