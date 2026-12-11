#!/usr/bin/env bash
set -euo pipefail

# Reproducible script to vendor offline Monaco Editor assets into the app bundle.
# Usage: ./Scripts/vendor-monaco.sh [monaco-version]

VERSION="${1:-0.58.0}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="$ROOT_DIR/Sources/CodeViewerApp/Resources/Monaco/vs"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "Installing monaco-editor@${VERSION} into temporary directory..."
pushd "$TMP_DIR" >/dev/null
npm init -y >/dev/null 2>&1
npm install "monaco-editor@${VERSION}" --no-audit --no-fund
popd >/dev/null

rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR"
cp -R "$TMP_DIR/node_modules/monaco-editor/min/vs/" "$TARGET_DIR/"

echo "Vendored monaco-editor@${VERSION} into $TARGET_DIR"
