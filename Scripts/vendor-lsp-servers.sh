#!/usr/bin/env bash
set -euo pipefail

# Installs typescript-language-server + typescript and pyright into the local
# CodeViewer cache (~/Library/Caches/CodeViewer/lsp-runtimes by default, or
# .local-runtime/lsp-runtimes with --local). Never committed to git.

TARGET_DIR="$HOME/Library/Caches/CodeViewer/lsp-runtimes"

for arg in "$@"; do
  case "$arg" in
    --local)
      ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
      TARGET_DIR="$ROOT_DIR/.local-runtime/lsp-runtimes"
      ;;
    *)
      echo "Unknown argument: $arg (expected optional --local)" >&2
      exit 1
      ;;
  esac
done

locate_node_bin_dir() {
  if command -v npm >/dev/null 2>&1; then
    dirname "$(command -v npm)"
    return 0
  fi

  local candidates=(
    "/opt/homebrew/bin"
    "/usr/local/bin"
  )

  # fnm & nvm installations
  local glob_match
  for pattern in \
    "$HOME/.local/state/fnm_multishells"/*/bin \
    "$HOME/.local/share/fnm/node-versions"/*/installation/bin \
    "$HOME/Library/Application Support/fnm/node-versions"/*/installation/bin \
    "$HOME/.nvm/versions/node"/*/bin \
    "$HOME/.volta/bin"; do
    for glob_match in $pattern; do
      if [[ -x "$glob_match/npm" ]]; then
        candidates+=("$glob_match")
      fi
    done
  done

  local dir
  for dir in "${candidates[@]}"; do
    if [[ -x "$dir/npm" && -x "$dir/node" ]]; then
      echo "$dir"
      return 0
    fi
  done
  return 1
}

NODE_BIN_DIR="$(locate_node_bin_dir || true)"
if [[ -z "$NODE_BIN_DIR" ]]; then
  echo "Error: node / npm not found. Install Node.js (Homebrew, fnm, or nvm) and retry." >&2
  exit 1
fi

export PATH="$NODE_BIN_DIR:$PATH"
echo "Using Node: $(command -v node) ($(node --version))"
echo "Using npm:  $(command -v npm) ($(npm --version))"

mkdir -p "$TARGET_DIR"
if [[ ! -f "$TARGET_DIR/package.json" ]]; then
  cat > "$TARGET_DIR/package.json" << 'JSON'
{
  "name": "codeviewer-lsp-runtimes",
  "private": true
}
JSON
fi

echo "Installing typescript-language-server, typescript@^6, and pyright into $TARGET_DIR..."
npm install --prefix "$TARGET_DIR" --no-audit --no-fund \
  typescript-language-server \
  "typescript@^6.0.3" \
  pyright

TSLS_BIN="$TARGET_DIR/node_modules/.bin/typescript-language-server"
PYRIGHT_BIN="$TARGET_DIR/node_modules/.bin/pyright-langserver"
TSSERVER_JS="$TARGET_DIR/node_modules/typescript/lib/tsserver.js"

if [[ ! -e "$TSLS_BIN" ]]; then
  echo "Error: typescript-language-server binary missing at $TSLS_BIN" >&2
  exit 1
fi
if [[ ! -f "$TSSERVER_JS" ]]; then
  echo "Error: TypeScript tsserver.js missing at $TSSERVER_JS" >&2
  exit 1
fi
if [[ ! -e "$PYRIGHT_BIN" ]]; then
  echo "Error: pyright-langserver binary missing at $PYRIGHT_BIN" >&2
  exit 1
fi

echo "Ready: typescript-language-server ($("$TSLS_BIN" --version 2>/dev/null || echo 'installed'))"
echo "Ready: pyright-langserver ($("$PYRIGHT_BIN" --version 2>/dev/null || echo 'installed'))"

if command -v gopls >/dev/null 2>&1; then
  echo "Detected gopls: $(command -v gopls)"
elif [[ -x "$HOME/go/bin/gopls" ]]; then
  echo "Detected gopls: $HOME/go/bin/gopls"
else
  echo "Note: gopls not detected in PATH or ~/go/bin/gopls."
fi
