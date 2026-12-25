#!/bin/zsh
# Builds Sony Connect+ in Release, signs it, installs it to /Applications and opens it.
#
# Signing: with a stable identity in the login keychain, macOS keeps the app's Bluetooth permission across
# reinstalls; with Xcode's ad-hoc signature every build counts as a new app and asks again. The first of these
# that exists is used: $SIGN_IDENTITY, "SonyConnectPlus Local Signing", "Notchy Pro Local Signing". A self-signed
# certificate is fine (codesign accepts it even though macOS marks it untrusted).
set -euo pipefail

cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUNDLE_ID="com.sonybridge.mac"
# Build outside the repo: keeps it out of git, and some sandboxes can't lock the build database in place.
BUILD_DIR="${BUILD_DIR:-${TMPDIR:-/tmp}/SonyConnectPlus-build}"
APP="$BUILD_DIR/Build/Products/Release/Sony Connect+.app"
TARGET="/Applications/Sony Connect+.app"
# Before the rename to Sony Connect+ the app was installed as SonyBridge.app.
OLD_TARGET="/Applications/SonyBridge.app"

echo "Building…"
xcodebuild -project SonyConnectPlus.xcodeproj -scheme SonyConnectPlus -configuration Release -derivedDataPath "$BUILD_DIR" \
  -destination "platform=macOS,arch=$(uname -m)" -quiet build

identity=""
for candidate in "${SIGN_IDENTITY:-}" "SonyConnectPlus Local Signing" "Notchy Pro Local Signing"; do
  if [[ -n "$candidate" ]] && security find-identity -p codesigning | grep -q "\"$candidate\""; then
    identity="$candidate"
    break
  fi
done
if [[ -n "$identity" ]]; then
  echo "Signing with \"$identity\"…"
  codesign --force --deep --preserve-metadata=entitlements,flags --sign "$identity" "$APP"
else
  echo "warning: no local signing identity found; keeping the ad-hoc signature (Bluetooth permission is asked again after each install)" >&2
fi
codesign --verify --deep --strict "$APP"

# Quit the running copy, then replace it. Never remove a different app that happens to sit at that path.
running() { pgrep -x 'Sony Connect\+' >/dev/null || pgrep -x SonyBridge >/dev/null; }
if running; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in {1..50}; do running || break; sleep 0.1; done
fi
# Remove the copy installed under the old name, but only if it is this app.
if [[ -e "$OLD_TARGET" ]] && [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$OLD_TARGET/Contents/Info.plist" 2>/dev/null)" == "$BUNDLE_ID" ]]; then
  rm -rf "$OLD_TARGET"
fi
if [[ -e "$TARGET" ]]; then
  existing=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$TARGET/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$existing" != "$BUNDLE_ID" ]]; then
    echo "error: $TARGET is another app ($existing); move it away first" >&2
    exit 1
  fi
  rm -rf "$TARGET"
fi
ditto "$APP" "$TARGET"
echo "Installed $TARGET"
open "$TARGET"
