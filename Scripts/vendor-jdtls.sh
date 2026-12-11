#!/usr/bin/env bash
set -euo pipefail

# Downloads Eclipse JDT Language Server into the local cache directory
# (~/Library/Caches/CodeViewer/jdtls-runtime by default, or .local-runtime/jdtls with --local).
# Uses the fast Homebrew bottle mirror by default; pass --eclipse for upstream eclipse.org.
# Large JDT LS JARs are never committed to git.

DEFAULT_VERSION="1.64.0"
BOTTLE_URL="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles/jdtls-${DEFAULT_VERSION}.all.bottle.tar.gz"
JDK25_VERSION="25.0.5.1"
JDK25_BOTTLE_URL="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles/openjdk@25-${JDK25_VERSION}.arm64_sequoia.bottle.tar.gz"
ECLIPSE_ARCHIVE="jdt-language-server-${DEFAULT_VERSION}-202612071418.tar.gz"
ECLIPSE_URL="https://download.eclipse.org/jdtls/milestones/${DEFAULT_VERSION}/${ECLIPSE_ARCHIVE}"

TARGET_DIR="$HOME/Library/Caches/CodeViewer/jdtls-runtime"
JDK_TARGET_DIR="$HOME/Library/Caches/CodeViewer/jdk-runtime"
MODE="bottle"
WITH_JDK="false"
CUSTOM_URL=""

for arg in "$@"; do
  case "$arg" in
    --local)
      ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
      TARGET_DIR="$ROOT_DIR/.local-runtime/jdtls"
      JDK_TARGET_DIR="$ROOT_DIR/.local-runtime/jdk"
      ;;
    --with-jdk)
      WITH_JDK="true"
      ;;
    --eclipse)
      MODE="eclipse"
      ;;
    --latest)
      MODE="eclipse"
      LATEST_NAME="$(curl -fsSL https://download.eclipse.org/jdtls/snapshots/latest.txt | tr -d '[:space:]')"
      CUSTOM_URL="https://download.eclipse.org/jdtls/snapshots/${LATEST_NAME}"
      ;;
    http://*|https://*)
      MODE="eclipse"
      CUSTOM_URL="$arg"
      ;;
  esac
done

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

ARCHIVE_PATH="$TMP_DIR/jdtls.tar.gz"

rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR"

if [[ "$MODE" == "bottle" ]]; then
  echo "Downloading Eclipse JDT LS ${DEFAULT_VERSION} from bottle mirror:"
  echo "  $BOTTLE_URL"
  curl -fL --progress-bar "$BOTTLE_URL" -o "$ARCHIVE_PATH"
  tar -xzf "$ARCHIVE_PATH" -C "$TMP_DIR"
  LIBEXEC_DIR="$(find "$TMP_DIR/jdtls" -maxdepth 3 -type d -name libexec | head -n 1 || true)"
  if [[ -z "$LIBEXEC_DIR" ]]; then
    echo "Error: libexec directory not found in bottle archive" >&2
    exit 1
  fi
  cp -R "$LIBEXEC_DIR/"* "$TARGET_DIR/"
else
  URL="${CUSTOM_URL:-$ECLIPSE_URL}"
  echo "Downloading Eclipse JDT LS from:"
  echo "  $URL"
  curl -fL --progress-bar "$URL" -o "$ARCHIVE_PATH"
  tar -xzf "$ARCHIVE_PATH" -C "$TARGET_DIR"
fi

LAUNCHER_JAR="$(find "$TARGET_DIR/plugins" -maxdepth 1 -name 'org.eclipse.equinox.launcher_*.jar' | head -n 1 || true)"
if [[ -z "$LAUNCHER_JAR" ]]; then
  echo "Error: org.eclipse.equinox.launcher_*.jar not found after extraction in $TARGET_DIR" >&2
  exit 1
fi

echo "Eclipse JDT LS ready at: $TARGET_DIR"
echo "Launcher: $LAUNCHER_JAR"

if [[ "$WITH_JDK" == "true" ]]; then
  JDK_ARCHIVE="$TMP_DIR/jdk25.tar.gz"
  JDK_UNPACK="$TMP_DIR/jdk-unpack"
  mkdir -p "$JDK_UNPACK"
  echo "Downloading OpenJDK ${JDK25_VERSION} runtime for JDT LS..."
  curl -fL --progress-bar "$JDK25_BOTTLE_URL" -o "$JDK_ARCHIVE"
  tar -xzf "$JDK_ARCHIVE" -C "$JDK_UNPACK"
  JDK_HOME_DIR="$(find "$JDK_UNPACK" -type d -name Home | head -n 1 || true)"
  if [[ -z "$JDK_HOME_DIR" ]]; then
    echo "Error: OpenJDK Home directory not found in archive" >&2
    exit 1
  fi
  rm -rf "$JDK_TARGET_DIR"
  mkdir -p "$JDK_TARGET_DIR"
  cp -R "$JDK_HOME_DIR/"* "$JDK_TARGET_DIR/"
  echo "OpenJDK ready at: $JDK_TARGET_DIR"
fi
