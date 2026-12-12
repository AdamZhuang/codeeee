#!/usr/bin/env bash
set -euo pipefail

# Builds Release Codeeee.app, installs it atomically to /Applications/Codeeee.app,
# and removes any legacy /Applications/CodeViewer.app bundle.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT_DIR/Scripts/build-app.sh" release --install
