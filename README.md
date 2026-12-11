# Java Code Viewer (CodeViewer)

A lightweight native macOS Java code viewer built with **SwiftUI + WKWebView + offline Monaco Editor + Eclipse JDT Language Server**, following IntelliJ IDEA (macOS default) shortcuts and interaction patterns.

## Implemented Capabilities (Phases 1 & 2)

- **Non-sandboxed macOS Swift Package (`Package.swift`)**: Builds via `swift build`, `swift test`, and `xcodebuild`, with no App Sandbox so Eclipse JDT LS and future `ripgrep` subprocesses run unrestricted across arbitrary local project directories.
- **Project Opening & Build Marker Detection (`JavaProjectDetector`)**:
  - Opens any local Java project folder via native `NSOpenPanel` (`⌘O`) or CLI argument.
  - Detects `pom.xml` (Maven) and `build.gradle` / `build.gradle.kts` / `settings.gradle` / `settings.gradle.kts` (Gradle).
- **Lazy File Tree (`FileTreeLoader`, `FileTreeNode`)**:
  - Reads only the expanded directory's immediate children on demand.
  - Hides `.git`, `target`, `build`, `node_modules`, and `.DS_Store` by default.
- **Read-Only Offline Monaco Code Area (`MonacoSchemeHandler`, `MonacoWebView`)**:
  - Serves vendored `monaco-editor@0.58.0` static assets from `Sources/CodeViewerApp/Resources/Monaco` via custom `codeviewer://monaco/` `WKURLSchemeHandler` (zero CDN/network dependencies).
  - Read-only Java syntax highlighting, line numbers, multi-tab header & status bar, and `⌘F` find widget (`Enter` next, `⇧Enter` previous, match highlighting).
- **Eclipse JDT Language Server & Navigation (`JDTLSService`, `LSPClient`)**:
  - Starts JDT LS asynchronously in the background with project-isolated workspace index caching (`~/Library/Caches/CodeViewer/jdtls/workspaces/<project-hash>`).
  - Displays JDT LS indexing/status progress (`$/progress` and `language/status`) in the status bar without blocking browsing.
  - Supports stdio `Content-Length` JSON-RPC 2.0 framing, `$/cancelRequest` automatic cancellation when rapid clicks/jumps occur, `textDocument/didOpen` / `didClose`, `textDocument/definition` (`⌘+Click` and `⌘B`), and `⌘[` / `⌘]` + mouse side-button navigation history.
  - Supports `jdt://` dependency URIs via `java/classFileContents` (showing source or FernFlower decompiled code with `Dependency Source` / `Decompiled` badge, nested `⌘+Click` / `⌘B` inside dependency code, and **Attach Sources…** for local `*-sources.jar` persisted per project).

## Setup JDT LS Runtime (Local Cache, Not Committed to Git)

```bash
# Downloads Eclipse JDT LS 1.64.0 (+ OpenJDK 25 runtime required by JDT LS 1.64+) into ~/Library/Caches/CodeViewer/
./Scripts/vendor-jdtls.sh --with-jdk
```

## Build, Test, and Run

```bash
# Build
swift build

# Run unit & live JDT LS integration tests
swift test

# Run directly from CLI (optionally passing a Java project path)
swift run CodeViewerApp
swift run CodeViewerApp /path/to/your-java-project

# Package standalone .app bundle (without App Sandbox)
./Scripts/build-app.sh debug
open .build/CodeViewer.app
```
