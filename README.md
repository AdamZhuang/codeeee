# Java Code Viewer (CodeViewer)

A lightweight native macOS Java code viewer built with **SwiftUI + WKWebView + offline Monaco Editor + Eclipse JDT Language Server**, following IntelliJ IDEA (macOS default) shortcuts and interaction patterns.

## Implemented Capabilities (Phases 1–4)

- **Non-sandboxed macOS Swift Package (`Package.swift`)**: Builds via `swift build`, `swift test`, and `xcodebuild`, with no App Sandbox so Eclipse JDT LS and future `ripgrep` subprocesses run unrestricted across arbitrary local project directories.
- **Project Opening & Lazy File Tree**:
  - Opens any local Java project folder via `NSOpenPanel` (`⌘O`) or CLI argument; detects `pom.xml`, `build.gradle`, `build.gradle.kts`, `settings.gradle`, `settings.gradle.kts`.
  - Lazy single-level directory loading; hides `.git`, `target`, `build`, `node_modules`, `.DS_Store` by default.
- **Read-Only Offline Monaco Code Area**:
  - Serves vendored `monaco-editor@0.58.0` static assets via `codeviewer://monaco/` `WKURLSchemeHandler` (zero CDN dependencies).
  - Read-only Java syntax highlighting, line numbers, multi-tab header & status bar, `⌘F` find widget (`Enter` next, `⇧Enter` previous), and `⌘L` Go to Line/Column.
- **Eclipse JDT LS, Code Navigation & Dependency Viewing**:
  - Background JDT LS lifecycle with per-project isolated cache (`~/Library/Caches/CodeViewer/jdtls/workspaces/<project-hash>`), live indexing status in the status bar, stdio `Content-Length` JSON-RPC 2.0 client, and automatic `$/cancelRequest` cancellation.
  - **Go to Declaration**: `⌘B` or `⌘+Click` (`textDocument/definition`). Clicking/pressing `⌘B` on a symbol's own declaration triggers **Show Usages** just like IntelliJ IDEA.
  - **Interface <-> Implementation Navigation**:
    - `⌥⌘B` or `⌥⌘+Click`: Go to Implementation(s) (`textDocument/implementation`). Jumps directly when 1 result exists; shows cursor-anchored IDEA popup when multiple exist.
    - `⌘U`: Go to Super Method / Class (`textDocument/prepareTypeHierarchy` + `typeHierarchy/supertypes` + `textDocument/documentSymbol` signature matching). Jumps directly on 1 match; shows popup when multiple super declarations exist.
  - **IDEA-Style Show Usages / Callers Popup**:
    - `⌥⌘F7` (or `⌥+Click`, or `⌘+Click` on a method declaration) runs `textDocument/references` (`includeDeclaration: false`).
    - Cursor-anchored popup displays file name, line number, single-line truncated snippet, and lightweight reference kind tags (`Call`, `:: Ref`, `Import`, `Usage`) with an `All / Calls` filter and `↑↓` / `⏎` / `Esc` keyboard navigation.
  - **Dependency Source & Decompiled Viewing**: Supports `jdt://` URIs via `java/classFileContents`, `Dependency Source` / `Decompiled` markers, nested navigation inside dependency views, and persistent **Attach Sources…** (`*-sources.jar`).
- **Back & Forward History (`⌘[`, `⌘]`, Mouse Side Buttons)**:
  - Tracks file URI (including `jdt://` dependency views), cursor line/column, and Monaco `scrollTop` across cross-file, same-file, popup, and Go to Line jumps.

## Setup JDT LS Runtime (Local Cache, Not Committed to Git)

```bash
./Scripts/vendor-jdtls.sh --with-jdk
```

## Build, Test, and Run

```bash
swift build
swift test
./Scripts/build-app.sh debug
open .build/CodeViewer.app
```
