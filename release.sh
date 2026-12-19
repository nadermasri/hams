#!/bin/bash
# Makes a release: build/release/Hams-<version>.zip, build/release/appcast.xml and the Homebrew cask.
# Upload the zip and appcast to a GitHub release on nadermasri/hams; installed copies
# find updates at releases/latest/download/appcast.xml.
#
# Before running, bump CFBundleShortVersionString and CFBundleVersion in Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")"

KEY="${SPARKLE_KEY:-$HOME/.hams/sparkle_private_key}"
[ -f "$KEY" ] || { echo "Missing update key at $KEY"; exit 1; }

./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Resources/Info.plist)
OUT="build/release"
ZIP="Hams-$VERSION.zip"
mkdir -p "$OUT"
rm -f "$OUT/$ZIP"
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
