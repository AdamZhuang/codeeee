#!/usr/bin/env bash
set -euo pipefail

# Packages CodeeeeApp into a standalone macOS .app bundle without App Sandbox,
# bundles offline Monaco, AppIcon.icns, and ripgrep (if cached), and optionally
# installs atomically to /Applications/Codeeee.app (--install) while removing
# any legacy /Applications/CodeViewer.app bundle.

CONFIGURATION="debug"
INSTALL_TO_APPLICATIONS="false"

for arg in "$@"; do
  case "$arg" in
    debug|release)
      CONFIGURATION="$arg"
      ;;
    --install)
      INSTALL_TO_APPLICATIONS="true"
      ;;
    *)
      echo "Unknown argument: $arg (expected debug|release and/or --install)" >&2
      exit 1
      ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "Building CodeeeeApp (${CONFIGURATION})..."
swift build -c "$CONFIGURATION" --package-path "$ROOT_DIR" --product CodeeeeApp

BIN_DIR="$(swift build -c "$CONFIGURATION" --package-path "$ROOT_DIR" --show-bin-path)"
EXECUTABLE_PATH="$BIN_DIR/CodeeeeApp"
RESOURCE_BUNDLE_PATH="$BIN_DIR/Codeeee_CodeeeeApp.bundle"

APP_DIR="$ROOT_DIR/.build/Codeeee.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$EXECUTABLE_PATH" "$MACOS_DIR/CodeeeeApp"
chmod 755 "$MACOS_DIR/CodeeeeApp"

if [[ -d "$RESOURCE_BUNDLE_PATH" ]]; then
  # Keep resource bundle inside Contents/Resources for valid macOS bundle signing
  cp -R "$RESOURCE_BUNDLE_PATH" "$RESOURCES_DIR/Codeeee_CodeeeeApp.bundle"
fi

# Bundle AppIcon.icns and AppIcon-1024.png if present
ICON_SOURCE="$ROOT_DIR/Assets/AppIcon.icns"
if [[ -f "$ICON_SOURCE" ]]; then
  cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon.icns"
fi
ICON_PNG_SOURCE="$ROOT_DIR/Assets/AppIcon-1024.png"
if [[ -f "$ICON_PNG_SOURCE" ]]; then
  cp "$ICON_PNG_SOURCE" "$RESOURCES_DIR/AppIcon-1024.png"
fi

# Bundle ripgrep if cached locally so Codeeee.app works standalone
for RG_CANDIDATE in \
  "$ROOT_DIR/.local-runtime/bin/rg" \
  "$HOME/Library/Caches/Codeeee/bin/rg" \
  "$HOME/Library/Caches/CodeViewer/bin/rg"; do
  if [[ -x "$RG_CANDIDATE" ]]; then
    mkdir -p "$RESOURCES_DIR/bin"
    cp "$RG_CANDIDATE" "$RESOURCES_DIR/bin/rg"
    chmod 755 "$RESOURCES_DIR/bin/rg"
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
  <key>CFBundleDisplayName</key>
  <string>Codeeee</string>
  <key>CFBundleExecutable</key>
  <string>CodeeeeApp</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>dev.codeeee.Codeeee</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Codeeee</string>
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

codesign --force --deep --sign - "$APP_DIR"

echo "Packaged: $APP_DIR"

if [[ "$INSTALL_TO_APPLICATIONS" == "true" ]]; then
  DEST_APP="/Applications/Codeeee.app"
  LEGACY_APP="/Applications/CodeViewer.app"
  STAGING_APP="/Applications/.Codeeee.app.staging"
  BACKUP_APP="/Applications/.Codeeee.app.backup"

  # Close existing running instance from /Applications/Codeeee.app or legacy /Applications/CodeViewer.app if active
  if pgrep -f "$DEST_APP/Contents/MacOS/CodeeeeApp" >/dev/null 2>&1; then
    echo "Stopping running /Applications/Codeeee.app instance..."
    osascript -e 'tell application id "dev.codeeee.Codeeee" to quit' >/dev/null 2>&1 || true
    sleep 1
    pkill -f "$DEST_APP/Contents/MacOS/CodeeeeApp" >/dev/null 2>&1 || true
  fi
  if pgrep -f "$LEGACY_APP/Contents/MacOS/CodeViewerApp" >/dev/null 2>&1; then
    echo "Stopping legacy /Applications/CodeViewer.app instance..."
    osascript -e 'tell application id "dev.codeeee.CodeViewer" to quit' >/dev/null 2>&1 || true
    sleep 1
    pkill -f "$LEGACY_APP/Contents/MacOS/CodeViewerApp" >/dev/null 2>&1 || true
  fi

  rm -rf "$STAGING_APP" "$BACKUP_APP"
  ditto "$APP_DIR" "$STAGING_APP"

  if [[ -d "$DEST_APP" ]]; then
    mv "$DEST_APP" "$BACKUP_APP"
  fi
  mv "$STAGING_APP" "$DEST_APP"
  rm -rf "$BACKUP_APP"

  if [[ -d "$LEGACY_APP" ]]; then
    echo "Removing legacy bundle: $LEGACY_APP"
    rm -rf "$LEGACY_APP"
  fi

  chmod -R a+rX "$DEST_APP"
  touch "$DEST_APP"

  LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$DEST_APP" >/dev/null 2>&1 || true
  fi

  echo "Installed: $DEST_APP"
  echo "Launch with: open \"$DEST_APP\""
else
  echo "Launch with: open \"$APP_DIR\""
fi
