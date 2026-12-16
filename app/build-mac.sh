#!/bin/zsh
# Builds CueTiles for the Mac (Mac Catalyst) without an Apple developer account.
# The app is signed "ad hoc", which is enough to run it on the Mac that built it.
#   ./build-mac.sh            -> build/mac/Build/Products/Release-maccatalyst/CueTiles.app
#   BUILD_DIR=/some/folder ./build-mac.sh
set -e
cd "$(dirname "$0")"
OUT=${BUILD_DIR:-build/mac}
xcodebuild -project CueTiles.xcodeproj -scheme CueTiles -configuration Release \
  -destination 'generic/platform=macOS,variant=Mac Catalyst' -derivedDataPath "$OUT" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  build | grep -E "error:|warning: unre|BUILD" || true
APP="$OUT/Build/Products/Release-maccatalyst/CueTiles.app"
[ -d "$APP" ] || { echo "BUILD FAILED"; exit 1; }
# The generated Info.plist takes the bundle name from the target; make sure the menu says CueTiles.
/usr/libexec/PlistBuddy -c "Set :CFBundleName CueTiles" "$APP/Contents/Info.plist"
# SIGN_ID is only set by release-mac.sh: a Developer ID with the hardened runtime, as notarization wants.
if [ -n "$SIGN_ID" ]; then SIGN=(--sign "$SIGN_ID" --options runtime --timestamp); else SIGN=(--sign -); fi
codesign --force --deep $SIGN --entitlements CueTiles.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"
