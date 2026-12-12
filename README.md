# Codeeee

A lightweight native macOS multi-language code explorer built with **SwiftUI + WKWebView + offline Monaco Editor + Language Server Protocol (JDT LS, gopls, Pyright, TypeScript LS) + ripgrep**, aligned with **IntelliJ IDEA (macOS default)** shortcuts, visual themes, and interaction patterns.

## Features

- **Multi-Language LSP Navigation (Java, Go, Python, Node.js)**:
  - **Java**: Eclipse JDT LS (`pom.xml` Maven, `build.gradle` / `build.gradle.kts` / `settings.gradle` Gradle, or plain Java), including `jdt://` dependency JAR browsing (`java/classFileContents`, `Dependency Source` / `Decompiled` badge, nested navigation, and persistent **Attach Sources…** for `*-sources.jar`).
  - **Go**: `gopls` (`go.mod`, `go.work`, `.go`).
  - **Python**: `pyright-langserver` (`pyproject.toml`, `requirements.txt`, `Pipfile`, `.venv`, `.py`), with workspace exclusion & `openFilesOnly` configuration to keep large-repo memory bounded.
  - **Node.js (JS/TS)**: `typescript-language-server` (`package.json`, `tsconfig.json`, `jsconfig.json`, `.js`/`.jsx`/`.ts`/`.tsx`).
  - Queues `textDocument/didOpen` before LSP initialization completes and resyncs early tabs once ready, with cursor-near indexing toast feedback, 15s cold-start dependency wait hints, LRU idle LSP eviction across multi-project sessions, and automatic `$/cancelRequest` cancellation on rapid clicks/typing.
  - **Go to Declaration** (`⌘B` / `⌘+Click`, opening **Show Usages** when invoked on a declaration), **Go to Implementation** (`⌥⌘B` / `⌥⌘+Click`), **Go to Super Method** (`⌘U`), and **Show Usages / Callers** (`⌥⌘F7` / `⌥+Click`) with `Call` / `:: Ref` / `Import` badges and `All / Calls` filtering.
- **5 Classic Themes + Darcula Default + Follow System**:
  - Defaults to **Darcula** with synchronized `NSWindow.appearance`, Monaco syntax/editor colors, and native SwiftUI chrome (welcome screen, toolbar, sidebar, tabs, popups, search modal, and status bar).
  - Switch via the toolbar theme pill / palette menu or **View -> Theme** (`Follow System` persisted via `UserDefaults`):
    - Dark: **Darcula** (IntelliJ IDEA Classic Dark), **One Dark Pro**, **GitHub Dark**
    - Light: **IntelliJ Light** (IntelliJ IDEA Classic Light), **GitHub Light**
- **IDEA-Style Welcome Screen & Same-Window Multi-Project Switching**:
  - Launch into an IDEA-style **Welcome** screen with recent projects, quick actions (`Open…`, `⌘O`), and ecosystem/shortcut reference.
  - Switch among multiple open projects in the same window via the main toolbar project widget (`ProjectWorkspaceSession`), preserving each project's tabs, sidebar tree, navigation history, and LRU-managed LSP sessions.
- **Project / Files Dual Sidebar Views & Package Folding**:
  - Toggle between **Project** (ecosystem-aware filtering hiding `target/`, `build/`, `node_modules/`, `.venv/`, `*.class`, etc.) and **Files** (full directory view excluding `.git` / `.DS_Store`) views.
  - **Compact Middle Packages** folds single-child package chains (e.g., `com.example.app`) in Project view.
  - **Select Opened File** (`⌥⌘L` / sidebar scope button) reveals and highlights the active file in the sidebar tree.
- **Browser & IDEA-Style Tab Management**:
  - Tab pinning (with pinned divider), middle-click close, right-click context menu (`Close`, `Close Other Tabs`, `Close Tabs to the Right`, `Close Unpinned Tabs`, `Close All Tabs`, `Pin/Unpin Tab`, `Reveal in Sidebar`, `Copy Path`, `Copy Relative Path`), and an overflow **Open Tabs** switcher popover.
- **Read-Only Offline Monaco Code Area & IDEA Hover/Click Feedback**:
  - Serves vendored `monaco-editor@0.58.0` static assets via `codeeee://monaco/` `WKURLSchemeHandler`.
  - IDEA-style `⌘+Hover` shows pointing-hand cursor + underlined/tinted token highlight; `⌘+Click` triggers soft pulse feedback; landing on target lines/symbols shows a smooth fade-out flash highlight.
  - `⌘F` in-file search (`Enter` next, `⇧Enter` previous) and `⌘L` Go to Line/Column.
- **Global Search & Navigation History**:
  - **Find in Files (`⌘⇧F`)**: Streaming `ripgrep` (`rg` with `--no-require-git` and early termination at match cap, plus pure-Swift `.gitignore` fallback).
  - **Search Files (`⌘⇧O` / `Double ⇧`)**: Async debounced file index with precomputed camelCase/substring fuzzy matching.
  - **Search Symbols (`⌥⌘O`)**: `workspace/symbol` across workspace symbols and dependency JARs.
  - **Back / Forward (`⌘[`, `⌘]`, Mouse Side Buttons)**: Tracks URI (local & `jdt://`), cursor line/column, and Monaco `scrollTop`.
- **Non-Sandboxed macOS Swift Package (`Package.swift`)**: Builds with `swift build`, `swift test`, and `xcodebuild` without App Sandbox restrictions for unrestricted local project access and language server execution.

## Offline Runtime Setup

```bash
./Scripts/vendor-monaco.sh 0.58.0      # Already vendored in Sources/CodeeeeApp/Resources/Monaco/vs
./Scripts/vendor-jdtls.sh --with-jdk   # Downloads JDT LS 1.64.0 + OpenJDK 25 into ~/Library/Caches/Codeeee/
./Scripts/vendor-lsp-servers.sh        # Installs typescript-language-server, typescript, and pyright into ~/Library/Caches/Codeeee/lsp-runtimes
./Scripts/vendor-ripgrep.sh            # Downloads standalone macOS arm64 rg into ~/Library/Caches/Codeeee/bin/rg
```

> Note: Go projects use `gopls` from `PATH` or `~/go/bin/gopls` (or `CODEEEE_GOPLS_BIN`). Passing `--local` to the `vendor-*.sh` scripts places runtimes in `.local-runtime/` instead of `~/Library/Caches/Codeeee/`. Existing runtimes and preferences under `~/Library/Caches/CodeViewer/` and `CodeViewer.*` `UserDefaults` are automatically reused/migrated.

## Build, Test, Package, and Install

```bash
# Build & run all unit + live LSP tests
swift build
swift test

# Run the 1,560+ file multi-module benchmark
CODEEEE_RUN_LARGE_BENCH=1 swift test --filter LargeProjectBenchmarkTests

# Package Release .app (with AppIcon.icns and bundled rg)
./Scripts/build-app.sh release

# Build Release and atomically install/overwrite /Applications/Codeeee.app
./Scripts/build-app.sh release --install
# or:
./Scripts/install-app.sh

open /Applications/Codeeee.app
```
