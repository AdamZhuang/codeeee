#!/usr/bin/env bash
set -euo pipefail

# Installs a standalone macOS arm64 ripgrep (rg) binary into ~/Library/Caches/CodeViewer/bin/rg
# (or .local-runtime/bin/rg with --local) using @vscode/ripgrep. Never commits binaries to git.

TARGET_BIN="$HOME/Library/Caches/CodeViewer/bin/rg"

for arg in "$@"; do
  case "$arg" in
    --local)
      ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
      TARGET_BIN="$ROOT_DIR/.local-runtime/bin/rg"
      ;;
  esac
done

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "Installing standalone ripgrep via @vscode/ripgrep..."
pushd "$TMP_DIR" >/dev/null
npm init -y >/dev/null 2>&1
npm install @vscode/ripgrep --no-audit --no-fund >/dev/null
RG_SOURCE="$(node -e "console.log(require('@vscode/ripgrep').rgPath)")"
popd >/dev/null

if [[ ! -x "$RG_SOURCE" ]]; then
  echo "Error: ripgrep binary not found at $RG_SOURCE" >&2
  exit 1
fi

mkdir -p "$(dirname "$TARGET_BIN")"
rm -f "$TARGET_BIN"
cp "$RG_SOURCE" "$TARGET_BIN"
chmod 755 "$TARGET_BIN"

echo "ripgrep ready at: $TARGET_BIN"
"$TARGET_BIN" --version
