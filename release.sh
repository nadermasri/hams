#!/bin/bash
# Makes a release, signed with the Developer ID certificate and notarized by Apple: build/release/Hams-<version>.zip, build/release/appcast.xml and the Homebrew cask.
# Upload the zip and appcast to a GitHub release on nadermasri/hams; installed copies
# find updates at releases/latest/download/appcast.xml.
#
# Needs the notary login saved once as "hams": xcrun notarytool store-credentials hams
#
# Before running, bump CFBundleShortVersionString and CFBundleVersion in Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")"

KEY="${SPARKLE_KEY:-$HOME/.hams/sparkle_private_key}"
[ -f "$KEY" ] || { echo "Missing update key at $KEY"; exit 1; }

PROFILE="${NOTARY_PROFILE:-hams}"
export SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: Nader Al Masri (82DU2A3FX8)}"
security find-identity -v -p codesigning | grep -qF "\"$SIGN_IDENTITY\"" || { echo "Missing certificate: $SIGN_IDENTITY"; exit 1; }
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null || exit 1

./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Resources/Info.plist)
OUT="build/release"
ZIP="Hams-$VERSION.zip"
mkdir -p "$OUT"
rm -f "$OUT/$ZIP"

# Apple checks the app, then the ticket is attached to it so it also opens offline.
ditto -c -k --sequesterRsrc --keepParent build/Hams.app build/notarize.zip
xcrun notarytool submit build/notarize.zip --keychain-profile "$PROFILE" --wait
rm build/notarize.zip
xcrun stapler staple build/Hams.app   # fails, and stops the release, if Apple didn't accept it
spctl --assess --type execute --verbose build/Hams.app

ditto -c -k --sequesterRsrc --keepParent build/Hams.app "$OUT/$ZIP"

SIG_ATTRS=$(.build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file "$KEY" "$OUT/$ZIP")
URL="https://github.com/nadermasri/hams/releases/download/v$VERSION/$ZIP"

cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Hams</title>
    <item>
      <title>Hams $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <enclosure url="$URL" type="application/octet-stream" $SIG_ATTRS />
    </item>
  </channel>
</rss>
XML

# Homebrew cask with this version's checksum (copy into nadermasri/homebrew-hams/Casks/).
SHA=$(shasum -a 256 "$OUT/$ZIP" | cut -d' ' -f1)
sed -e "s/__VERSION__/$VERSION/" -e "s/__SHA256__/$SHA/" packaging/homebrew/hams.rb.template > "$OUT/hams.rb"

echo
echo "Release files are in $OUT:"
ls -1 "$OUT"
echo
echo "To publish:"
echo "  1. gh release create v$VERSION $OUT/$ZIP $OUT/appcast.xml --repo nadermasri/hams --title \"Hams $VERSION\""
echo "  2. Copy $OUT/hams.rb to Casks/hams.rb in your homebrew-hams repo, then commit and push it."
