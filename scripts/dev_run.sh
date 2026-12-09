#!/usr/bin/env bash
set -euo pipefail

# Fast Dev Preview runner: builds Debug (~2-3s incremental), wraps into a dev .app bundle
# with Info.plist, Lottie.framework, and Resources/Themes, then launches immediately.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NotchIsland"
CERT_NAME="NotchIsland Dev Cert"
DEV_APP="$ROOT_DIR/build/${APP_NAME}-Dev.app"
CONTENTS_DIR="$DEV_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "⚡ Building $APP_NAME (Debug)..."
cd "$ROOT_DIR"
swift build

BIN_DIR="$(swift build --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

rm -rf "$DEV_APP"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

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
    codesign --force --deep --sign "$CERT_NAME" "$DEV_APP" >/dev/null 2>&1
else
    codesign --force --deep --sign - "$DEV_APP" >/dev/null 2>&1
fi

echo "🚀 Launching Dev Preview: $DEV_APP"
pkill -x "$APP_NAME" >/dev/null 2>&1 || true
sleep 0.3
open "$DEV_APP"
