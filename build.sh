#!/bin/bash
# Builds Hams.app into ./build. Pass --run to launch it afterwards.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/Hams.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp .build/release/Hams "$APP/Contents/MacOS/Hams"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The logo-green accent colour (used for selection, buttons and switches).
xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 26.0 --output-partial-info-plist build/assets-info.plist >/dev/null
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/ThirdPartyNotices.txt"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework \
      "$APP/Contents/Frameworks/Sparkle.framework"

# Sign with a stable identity so macOS permissions survive rebuilds.
# release.sh sets SIGN_IDENTITY to the Developer ID certificate for public releases.
IDENTITY="${SIGN_IDENTITY:-Hams Local Signing}"
if ! security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
    echo "warning: signing identity '$IDENTITY' not found, using ad-hoc signing (permissions reset on every build)"
    IDENTITY="-"
fi
ENTITLEMENTS="Resources/Hams.entitlements"
STAMP="--timestamp=none"
if [[ "$IDENTITY" == "Developer ID Application"* ]]; then
    STAMP="--timestamp"   # Apple only notarizes signatures with a secure timestamp
    # Hams and Sparkle share a Team ID here, so the local-build exception isn't needed.
    ENTITLEMENTS="build/release.entitlements"
    cp Resources/Hams.entitlements "$ENTITLEMENTS"
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.cs.disable-library-validation" "$ENTITLEMENTS"
fi
OPTS=(--force --sign "$IDENTITY" --options runtime "$STAMP")
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$FW/XPCServices/Installer.xpc" "$FW/XPCServices/Downloader.xpc" "$FW/Autoupdate" "$FW/Updater.app"; do
    [ -e "$item" ] && codesign "${OPTS[@]}" "$item" >/dev/null
done
codesign "${OPTS[@]}" "$APP/Contents/Frameworks/Sparkle.framework" >/dev/null
codesign "${OPTS[@]}" --entitlements "$ENTITLEMENTS" "$APP" >/dev/null

echo "Built $APP (signed with: $IDENTITY)"

if [[ "${1:-}" == "--run" ]]; then
    pkill -x Hams 2>/dev/null || true
    sleep 0.3
    open "$APP"
fi
