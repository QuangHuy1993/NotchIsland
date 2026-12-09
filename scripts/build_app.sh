#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NotchIsland"
CERT_NAME="NotchIsland Dev Cert"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
INFO_PLIST_SRC="$ROOT_DIR/Resources/Info.plist"

if [[ ! -f "$INFO_PLIST_SRC" ]]; then
    echo "❌ Missing Info.plist at $INFO_PLIST_SRC"
    exit 1
fi

echo "🔨 Building $APP_NAME (Release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "❌ Binary not found at $BIN_PATH"
    exit 1
fi

echo "📦 Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$INFO_PLIST_SRC" "$CONTENTS_DIR/Info.plist"

if [[ -d "$BIN_DIR/Lottie.framework" ]]; then
    cp -R "$BIN_DIR/Lottie.framework" "$FRAMEWORKS_DIR/Lottie.framework"
fi
install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/$APP_NAME" 2>/dev/null || true

if [[ -d "$ROOT_DIR/Resources/Themes" ]]; then
    cp -R "$ROOT_DIR/Resources/Themes" "$RESOURCES_DIR/Themes"
fi
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

if security find-identity -v -p codesigning | grep -q "$CERT_NAME"; then
    echo "🔏 Signing with persistent certificate '$CERT_NAME'..."
    codesign --force --deep --sign "$CERT_NAME" "$APP_BUNDLE"
else
    echo "⚠️  '$CERT_NAME' not found in Keychain. Falling back to ad-hoc signing."
    echo "   Run ./scripts/setup_signing_cert.sh once so macOS preserves Accessibility/Automation permissions."
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "✅ Verifying signature..."
codesign --verify --deep --strict "$APP_BUNDLE"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$CONTENTS_DIR/Info.plist")
ZIP_PATH="$BUILD_DIR/${APP_NAME}-v${VERSION}-arm64.zip"
echo "🗜️  Creating GitHub Release archive: $ZIP_PATH"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "✅ Done! App bundle & GitHub Release zip created at:"
echo "   $APP_BUNDLE"
echo "   $ZIP_PATH"
echo "👉 Open with: open \"$APP_BUNDLE\""
