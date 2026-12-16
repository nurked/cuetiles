#!/bin/zsh
# Maintainer's script: a Developer ID signed, notarized CueTiles for the Mac, zipped for a GitHub release.
# Runs on the maintainer's own Mac; there is no hosted build pipeline.
# Needs a "Developer ID Application" certificate in the keychain and a notarytool keychain profile:
#   xcrun notarytool store-credentials <profile> --apple-id ... --team-id ... --password ...
#   SIGN_ID="Developer ID Application: NAME (TEAMID)" NOTARY=<profile> ./release-mac.sh
set -e
cd "$(dirname "$0")"
: "${SIGN_ID:?set SIGN_ID to your Developer ID Application identity}"
: "${NOTARY:?set NOTARY to your notarytool keychain profile}"
OUT=${BUILD_DIR:-build/mac}
SIGN_ID="$SIGN_ID" BUILD_DIR="$OUT" ./build-mac.sh
APP="$OUT/Build/Products/Release-maccatalyst/CueTiles.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
ZIP="$OUT/CueTiles-$VERSION-mac.zip"
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -t exec -vv "$APP"
ls -l "$ZIP"; shasum -a 256 "$ZIP"
