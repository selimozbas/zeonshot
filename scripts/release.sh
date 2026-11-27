#!/bin/bash
# Builds a Developer ID signed, notarized and stapled ZeonShot, then packages
# release/ZeonShot-<version>.dmg and .zip for distribution outside the App Store.
#
# One-time setup (stores the app-specific password in the login keychain):
#   xcrun notarytool store-credentials DodoShotNotary --apple-id <apple-id-email> --team-id 8SRW3TAJYW
set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-DodoShotNotary}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
RELEASE="$ROOT/release"
ARCHIVE="$BUILD/ZeonShot.xcarchive"
EXPORT="$BUILD/export"
APP="$EXPORT/ZeonShot.app"

cd "$ROOT"

echo "==> Archiving"
rm -rf "$ARCHIVE" "$EXPORT"
xcodebuild -project ZeonShot.xcodeproj -scheme ZeonShot -configuration Release \
    archive -archivePath "$ARCHIVE" -allowProvisioningUpdates -quiet

echo "==> Exporting with Developer ID"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist exportOptions.plist -allowProvisioningUpdates -quiet

VERSION="$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)"
echo "==> Version $VERSION"

echo "==> Notarizing (this usually takes a few minutes)"
NOTARIZE_ZIP="$BUILD/ZeonShot-notarize.zip"
ditto -c -k --keepParent "$APP" "$NOTARIZE_ZIP"
xcrun notarytool submit "$NOTARIZE_ZIP" --keychain-profile "$NOTARY_PROFILE" --no-s3-acceleration --wait
rm -f "$NOTARIZE_ZIP"

echo "==> Stapling"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

echo "==> Packaging"
rm -rf "$RELEASE"
mkdir -p "$RELEASE"
ditto "$APP" "$RELEASE/ZeonShot.app"
ditto -c -k --keepParent "$RELEASE/ZeonShot.app" "$RELEASE/ZeonShot-$VERSION.zip"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/ZeonShot.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "ZeonShot $VERSION" -srcfolder "$STAGE" -ov -format UDZO \
    "$RELEASE/ZeonShot-$VERSION.dmg" >/dev/null
hdiutil verify "$RELEASE/ZeonShot-$VERSION.dmg" >/dev/null

echo "==> Done"
ls -lh "$RELEASE"
