# Java Code Viewer (CodeViewer)

A lightweight native macOS Java code viewer built with **SwiftUI + WKWebView + offline Monaco Editor + Eclipse JDT Language Server + ripgrep**, aligned with **IntelliJ IDEA (macOS default)** shortcuts and interaction patterns.

## Features

- **Non-Sandboxed macOS Swift Package (`Package.swift`)**: Builds with `swift build`, `swift test`, and `xcodebuild` without App Sandbox restrictions, allowing unrestricted local directory access and subprocess execution (`jdtls`, `rg`).
- **Project Opening & Lazy File Tree**:
  - Opens local Java projects via native `NSOpenPanel` (`⌘O`) or CLI argument; detects `pom.xml` (Maven) and `build.gradle` / `build.gradle.kts` / `settings.gradle` / `settings.gradle.kts` (Gradle).
  - Lazily loads one directory level on expand; hides `.git`, `target`, `build`, `node_modules`, and `.DS_Store` by default (toggleable via sidebar eye button).
- **Read-Only Offline Monaco Code Area**:
  - Serves vendored `monaco-editor@0.58.0` static assets via `codeviewer://monaco/` `WKURLSchemeHandler` (zero external network calls).
  - Java syntax highlighting, line numbers, multi-tab header, status bar, `⌘F` in-file search (`Enter` next, `⇧Enter` previous, match highlights), and `⌘L` Go to Line/Column.
- **Eclipse JDT LS Navigation & Dependency Viewing**:
  - Background JDT LS lifecycle with per-project index cache (`~/Library/Caches/CodeViewer/jdtls/workspaces/<project-hash>`) and status bar progress (`$/progress`, `language/status`).
  - Automatic `$/cancelRequest` cancellation on rapid clicks/typing.
  - **Go to Declaration**: `⌘B` / `⌘+Click` (`textDocument/definition`). Triggering `⌘+Click` / `⌘B` on a symbol's own declaration opens **Show Usages** just like IntelliJ IDEA.
  - **Interface <-> Implementation Navigation**:
    - `⌥⌘B` / `⌥⌘+Click`: Go to Implementation(s) (`textDocument/implementation`); direct jump for 1 match, cursor-anchored IDEA popup for multiple matches.
    - `⌘U`: Go to Super Method / Class (`textDocument/prepareTypeHierarchy` + `typeHierarchy/supertypes` + `textDocument/documentSymbol`).
  - **Show Usages / Callers Popup**: `⌥⌘F7` (or `⌥+Click`, or `⌘+Click` on declaration) via `textDocument/references` (`includeDeclaration: false`), with file/line/truncated snippet rows, `Call` / `:: Ref` / `Import` classification, `All / Calls` filter, and `↑↓` / `⏎` / `Esc` navigation.
  - **Dependency Code & Attach Sources**: `jdt://` URIs via `java/classFileContents` (showing `Dependency Source` or `Decompiled` badge, nested navigation inside dependency views, and persistent **Attach Sources…** for `*-sources.jar`).
- **Global Search & Search Everywhere**:
  - **Find in Files (`⌘⇧F`)**: Powered by `ripgrep` (`rg`, respecting `.gitignore` including `--no-require-git`), grouped by file with line numbers and truncated snippets (with a pure-Swift `.gitignore`-aware fallback if `rg` is absent).
  - **Search Files (`⌘⇧O` / `Double ⇧`)**: Async background file index with IDEA-style camelCase/substring fuzzy matching.
  - **Search Symbols (`⌥⌘O`)**: `workspace/symbol` across workspace and dependency JARs (including `jdt://` targets).
- **Back & Forward Navigation (`⌘[`, `⌘]`, Mouse Side Buttons)**:
  - Unified history stack tracking URI (local files and `jdt://` documents), cursor line/column, and Monaco `scrollTop`.

## IntelliJ IDEA (macOS Default) Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘O` | Open Java Project |
| `⌘W` | Close Active Tab |
| `⌘[` / `⌘]` / Mouse Side Buttons | Navigate Back / Forward |
| `⌘F` (`Enter` / `⇧Enter`, `⌘G` / `⇧⌘G`) | Find in Current File |
| `⌘⇧F` | Find in Files (ripgrep) |
| `⌘⇧O` / `Double ⇧` | Search Files (Fuzzy / CamelCase) |
| `⌥⌘O` | Search Workspace & Dependency Symbols |
| `⌘L` | Go to Line / Column |
| `⌘B` / `⌘+Click` | Go to Declaration (or Usages if on declaration) |
| `⌥⌘B` / `⌥⌘+Click` | Go to Implementation(s) |
| `⌘U` | Go to Super Method / Class |
| `⌥⌘F7` / `⌥+Click` | Show Usages / Callers |

## Offline Runtime Setup (Not Committed to Git)

```bash
# Optional: refresh vendored Monaco Editor assets (already included under Sources/CodeViewerApp/Resources/Monaco/vs)
./Scripts/vendor-monaco.sh 0.58.0

# Download Eclipse JDT LS 1.64.0 + OpenJDK 25 runtime into ~/Library/Caches/CodeViewer/
./Scripts/vendor-jdtls.sh --with-jdk

# Download standalone macOS arm64 ripgrep into ~/Library/Caches/CodeViewer/bin/rg
./Scripts/vendor-ripgrep.sh
```

## Build, Test, and Run

```bash
# Build
swift build

# Run unit & live JDT LS tests
swift test

# Run the 1,560+ file multi-module benchmark
CODEVIEWER_RUN_LARGE_BENCH=1 swift test --filter LargeProjectBenchmarkTests

# Run directly from CLI
swift run CodeViewerApp
swift run CodeViewerApp /path/to/java-project

# Package standalone .app bundle (bundles Monaco + rg if cached, without App Sandbox)
./Scripts/build-app.sh debug
./Scripts/build-app.sh release
open .build/CodeViewer.app
```
