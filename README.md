# Java Code Viewer (CodeViewer) — Phase 1

A lightweight native macOS Java code viewer built with **SwiftUI + WKWebView + offline Monaco Editor**, following IntelliJ IDEA (macOS default) shortcuts and interaction patterns.

## Phase 1 Scope

- **Non-sandboxed macOS Swift Package (`Package.swift`)**: Builds via `swift build`, `swift test`, and `xcodebuild`, with no App Sandbox so subsequent phases can launch Eclipse JDT LS and `ripgrep` subprocesses and read arbitrary local project directories.
- **Project Opening & Build Marker Detection (`JavaProjectDetector`)**:
  - Opens any local Java project folder via native `NSOpenPanel` (`⌘O`) or CLI argument.
  - Detects `pom.xml` (Maven) and `build.gradle` / `build.gradle.kts` / `settings.gradle` / `settings.gradle.kts` (Gradle).
- **Lazy File Tree (`FileTreeLoader`, `FileTreeNode`)**:
  - Reads only the expanded directory's immediate children on demand (does not eagerly walk the entire tree).
  - Hides `.git`, `target`, `build`, `node_modules`, and `.DS_Store` by default (with an optional sidebar eye toggle).
- **Read-Only Offline Monaco Code Area (`MonacoSchemeHandler`, `MonacoWebView`)**:
  - Serves vendored `monaco-editor@0.58.0` static assets from `Sources/CodeViewerApp/Resources/Monaco` via custom `codeviewer://monaco/` `WKURLSchemeHandler` (zero CDN/network dependencies).
  - Read-only Java syntax highlighting, line numbers, multi-tab header & status bar, and `⌘F` find widget (`Enter` next, `⇧Enter` previous, match highlighting).
  - Bidirectional Swift <-> Monaco JS bridge (`EditorBridgeProtocol`) exposing cursor/click events, modifier keys (`⌘+Click`), and viewport/window/screen coordinates (`EditorCoordinateConverter`) ready for Phase 2/3 navigation and caller popups.
- **Navigation History & IntelliJ IDEA Shortcuts**:
  - Position stack (`NavigationHistory`) supporting `⌘[` (Back), `⌘]` (Forward), and mouse side buttons (buttons 3 & 4).
  - Reserved IDEA shortcut bindings (`⌘⇧F` Global Search, `⌘B` Go to Declaration, `⌥⌘B` Go to Implementation(s), `⌥F7` Find Usages, `⌘L` Go to Line/Column).

## Build, Test, and Run

```bash
# Build
swift build

# Run unit tests
swift test

# Run directly from CLI (optionally passing a Java project path)
swift run CodeViewerApp
swift run CodeViewerApp /path/to/your-java-project

# Package standalone .app bundle (without App Sandbox)
./Scripts/build-app.sh debug
open .build/CodeViewer.app
```

## Updating Offline Monaco Assets

```bash
./Scripts/vendor-monaco.sh 0.58.0
```
