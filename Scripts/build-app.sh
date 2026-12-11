#!/usr/bin/env bash
set -euo pipefail

# Packages CodeViewerApp into a standalone macOS .app bundle without App Sandbox,
# so future phases can invoke external JDT LS and ripgrep subprocesses freely.

CONFIGURATION="${1:-debug}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "Building CodeViewerApp (${CONFIGURATION})..."
swift build -c "$CONFIGURATION" --package-path "$ROOT_DIR" --product CodeViewerApp

BIN_DIR="$(swift build -c "$CONFIGURATION" --package-path "$ROOT_DIR" --show-bin-path)"
EXECUTABLE_PATH="$BIN_DIR/CodeViewerApp"
RESOURCE_BUNDLE_PATH="$BIN_DIR/CodeViewer_CodeViewerApp.bundle"

APP_DIR="$ROOT_DIR/.build/CodeViewer.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$EXECUTABLE_PATH" "$MACOS_DIR/CodeViewerApp"
if [[ -d "$RESOURCE_BUNDLE_PATH" ]]; then
  # Place SwiftPM resource bundle at bundle root & Resources for Bundle.module lookup compatibility
  cp -R "$RESOURCE_BUNDLE_PATH" "$APP_DIR/CodeViewer_CodeViewerApp.bundle"
  cp -R "$RESOURCE_BUNDLE_PATH" "$RESOURCES_DIR/CodeViewer_CodeViewerApp.bundle"
fi

# Bundle ripgrep if cached locally so CodeViewer.app works standalone
for RG_CANDIDATE in \
  "$ROOT_DIR/.local-runtime/bin/rg" \
  "$HOME/Library/Caches/CodeViewer/bin/rg"; do
  if [[ -x "$RG_CANDIDATE" ]]; then
    mkdir -p "$RESOURCES_DIR/bin"
    cp "$RG_CANDIDATE" "$RESOURCES_DIR/bin/rg"
    chmod +x "$RESOURCES_DIR/bin/rg"
    break
  fi
done

cat > "$CONTENTS_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>CodeViewerApp</string>
  <key>CFBundleIdentifier</key>
  <string>dev.codeeee.CodeViewer</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>CodeViewer</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

echo "Packaged: $APP_DIR"
echo "Launch with: open \"$APP_DIR\""
