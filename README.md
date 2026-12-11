# Java Code Viewer (CodeViewer)

A lightweight native macOS Java code viewer built with **SwiftUI + WKWebView + offline Monaco Editor + Eclipse JDT Language Server + ripgrep**, aligned with **IntelliJ IDEA (macOS default)** shortcuts, visual themes, and interaction patterns.

## Features

- **5 Classic Themes + Follow System**:
  - Switch via the toolbar palette menu or **View -> Theme** (`Follow System` persisted via `UserDefaults`):
  - Dark: **Darcula** (IntelliJ IDEA Classic Dark), **One Dark Pro**, **GitHub Dark**
  - Light: **IntelliJ Light** (IntelliJ IDEA Classic Light), **GitHub Light**
  - Synchronizes both Monaco syntax/editor colors and the native SwiftUI chrome (sidebar, tabs, dividers, status bar, symbol popups, and search modal).
- **Non-Sandboxed macOS Swift Package (`Package.swift`)**: Builds with `swift build`, `swift test`, and `xcodebuild` without App Sandbox restrictions, allowing unrestricted local directory access and subprocess execution (`jdtls`, `rg`).
- **Project Opening & Lazy File Tree**:
  - Opens local Java projects via `NSOpenPanel` (`⌘O`) or CLI argument; detects `pom.xml` (Maven) and `build.gradle` / `build.gradle.kts` / `settings.gradle` / `settings.gradle.kts` (Gradle).
  - Lazily loads one directory level on expand; hides `.git`, `target`, `build`, `node_modules`, and `.DS_Store` by default.
- **Read-Only Offline Monaco Code Area & IDEA Hover/Click Feedback**:
  - Serves vendored `monaco-editor@0.58.0` static assets via `codeviewer://monaco/` `WKURLSchemeHandler`.
  - IDEA-style `⌘+Hover` shows pointer cursor + underlined/tinted token highlight; `⌘+Click` triggers a soft pulse feedback; landing on target lines/symbols shows a smooth fade-out flash highlight.
  - `⌘F` in-file search (`Enter` next, `⇧Enter` previous) and `⌘L` Go to Line/Column.
- **Eclipse JDT LS Navigation & Dependency Viewing**:
  - Queues `textDocument/didOpen` before initialization completes and resyncs early tabs once Maven/Gradle import reaches `Ready`, with cursor-near indexing toast feedback when clicking during indexing.
  - Automatic `$/cancelRequest` cancellation on rapid clicks/typing.
  - **Go to Declaration**: `⌘B` / `⌘+Click` (`textDocument/definition`). Clicking/pressing `⌘B` on a symbol's own declaration opens **Show Usages**.
  - **Interface <-> Implementation Navigation**: `⌥⌘B` / `⌥⌘+Click` (`textDocument/implementation`) and `⌘U` (`textDocument/prepareTypeHierarchy` + `typeHierarchy/supertypes` + `textDocument/documentSymbol`).
  - **Show Usages / Callers Popup**: `⌥⌘F7` (or `⌥+Click`, or `⌘+Click` on declaration) via `textDocument/references` (`includeDeclaration: false`), with `Call` / `:: Ref` / `Import` badges and `All / Calls` filter.
  - **Dependency Code & Attach Sources**: `jdt://` URIs via `java/classFileContents` (`Dependency Source` / `Decompiled` badge, nested navigation, and persistent **Attach Sources…** for `*-sources.jar`).
- **Global Search & Navigation History**:
  - **Find in Files (`⌘⇧F`)**: Powered by `ripgrep` (`rg` with `--no-require-git`, plus pure-Swift `.gitignore` fallback).
  - **Search Files (`⌘⇧O` / `Double ⇧`)**: Async file index with camelCase/substring fuzzy matching.
  - **Search Symbols (`⌥⌘O`)**: `workspace/symbol` across workspace and dependency JARs.
  - **Back / Forward (`⌘[`, `⌘]`, Mouse Side Buttons)**: Tracks URI (local & `jdt://`), cursor line/column, and Monaco `scrollTop`.

## Offline Runtime Setup

```bash
./Scripts/vendor-monaco.sh 0.58.0      # Already vendored in Sources/CodeViewerApp/Resources/Monaco/vs
./Scripts/vendor-jdtls.sh --with-jdk   # Downloads JDT LS 1.64.0 + OpenJDK 25 into ~/Library/Caches/CodeViewer/
./Scripts/vendor-ripgrep.sh            # Downloads standalone macOS arm64 rg into ~/Library/Caches/CodeViewer/bin/rg
```

## Build, Test, Package, and Install

```bash
# Build & run all unit + live JDT LS tests
swift build
swift test

# Run the 1,560+ file multi-module benchmark
CODEVIEWER_RUN_LARGE_BENCH=1 swift test --filter LargeProjectBenchmarkTests

# Package Release .app (with AppIcon.icns and bundled rg)
./Scripts/build-app.sh release

# Build Release and atomically install/overwrite /Applications/CodeViewer.app
./Scripts/install-app.sh
# or:
./Scripts/build-app.sh release --install

open /Applications/CodeViewer.app
```
