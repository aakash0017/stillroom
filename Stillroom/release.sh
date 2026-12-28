#!/bin/bash
# Build a separate distribution copy. Only the --notarize option uploads the disk image.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    --notarize) : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool Keychain profile name.}" ;;
    --sign) ;;
    *) echo "Usage: ./Stillroom/release.sh --sign | --notarize" >&2; exit 2 ;;
esac
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    ids="$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/{print $2}')"
    if [[ "$(printf '%s\n' "$ids" | grep -c '^[[:xdigit:]]\{40\}$')" != 1 ]]; then
        echo "Set SIGN_IDENTITY to a valid Developer ID Application identity in your Keychain." >&2
        exit 1
    fi
    export SIGN_IDENTITY="$ids"
fi
export STILLROOM_OUTPUT="$PWD/Stillroom-Distribution.app"
export STILLROOM_DMG="$PWD/Stillroom-0.7.6-Distribution.dmg"
./Stillroom/test.sh
./Stillroom/build.sh
./Stillroom/dmg.sh
if [[ "$1" == --notarize ]]; then
    xcrun notarytool submit "$STILLROOM_DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$STILLROOM_DMG"
    xcrun stapler validate "$STILLROOM_DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$STILLROOM_DMG"
fi
