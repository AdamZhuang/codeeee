import Foundation
import XCTest
@testable import CodeViewerCore

final class MultiLanguageSupportTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerMultiLangTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testMultiLanguageProjectDetectionAndBadges() throws {
        // 1. Go project
        let goDir = tempRoot.appendingPathComponent("go-svc", isDirectory: true)
        try FileManager.default.createDirectory(at: goDir, withIntermediateDirectories: true)
        try "module example.com/svc\n\ngo 1.22\n".write(to: goDir.appendingPathComponent("go.mod"), atomically: true, encoding: .utf8)
        let goInfo = try JavaProjectDetector().detect(at: goDir)
        XCTAssertEqual(goInfo.buildSystem, .go)
        XCTAssertEqual(goInfo.buildSystem.displayTitle, "Go")
        XCTAssertEqual(goInfo.primaryLanguages, [.go])

        // 2. Python project with pyproject.toml
        let pyDir = tempRoot.appendingPathComponent("py-app", isDirectory: true)
        try FileManager.default.createDirectory(at: pyDir, withIntermediateDirectories: true)
        try "[project]\nname = \"py-app\"\n".write(to: pyDir.appendingPathComponent("pyproject.toml"), atomically: true, encoding: .utf8)
        let pyInfo = try JavaProjectDetector().detect(at: pyDir)
        XCTAssertEqual(pyInfo.buildSystem, .python)
        XCTAssertEqual(pyInfo.buildSystem.displayTitle, "Python")
        XCTAssertEqual(pyInfo.primaryLanguages, [.python])

        // 3. Python folder without marker files (only .py source)
        let pyBareDir = tempRoot.appendingPathComponent("py-bare", isDirectory: true)
        try FileManager.default.createDirectory(at: pyBareDir, withIntermediateDirectories: true)
        try "def run():\n    return 1\n".write(to: pyBareDir.appendingPathComponent("main.py"), atomically: true, encoding: .utf8)
        let pyBareInfo = try JavaProjectDetector().detect(at: pyBareDir)
        XCTAssertEqual(pyBareInfo.buildSystem, .python)
        XCTAssertEqual(pyBareInfo.buildSystem.displayTitle, "Python")
        XCTAssertEqual(pyBareInfo.primaryLanguages, [.python])

        // 4. Node.js / TS project
        let nodeDir = tempRoot.appendingPathComponent("node-web", isDirectory: true)
        try FileManager.default.createDirectory(at: nodeDir, withIntermediateDirectories: true)
        try "{\"name\":\"node-web\"}".write(to: nodeDir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        let nodeInfo = try JavaProjectDetector().detect(at: nodeDir)
        XCTAssertEqual(nodeInfo.buildSystem, .node)
        XCTAssertEqual(nodeInfo.buildSystem.displayTitle, "Node.js")
        XCTAssertEqual(nodeInfo.primaryLanguages, [.node])

        // 5. Mixed project (Java + Node.js)
        let mixedDir = tempRoot.appendingPathComponent("fullstack", isDirectory: true)
        try FileManager.default.createDirectory(at: mixedDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: mixedDir.appendingPathComponent("pom.xml").path, contents: Data())
        FileManager.default.createFile(atPath: mixedDir.appendingPathComponent("package.json").path, contents: Data())
        let mixedInfo = try JavaProjectDetector().detect(at: mixedDir)
        XCTAssertEqual(mixedInfo.buildSystem, .mixed)
        XCTAssertEqual(mixedInfo.buildSystem.displayTitle, "Multi-Lang")
        XCTAssertEqual(Set(mixedInfo.primaryLanguages), Set([.java, .node]))
    }

    func testLanguageDetectorMonacoAndLSPMappings() {
        let cases: [(path: String, monaco: String, lsp: String, server: SupportedLanguageID?)] = [
            ("/repo/main.go", "go", "go", .go),
            ("/repo/app.py", "python", "python", .python),
            ("/repo/stubs.pyi", "python", "python", .python),
            ("/repo/index.js", "javascript", "javascript", .node),
            ("/repo/app.mjs", "javascript", "javascript", .node),
            ("/repo/cfg.cjs", "javascript", "javascript", .node),
            ("/repo/Button.jsx", "javascript", "javascriptreact", .node),
            ("/repo/service.ts", "typescript", "typescript", .node),
            ("/repo/util.mts", "typescript", "typescript", .node),
            ("/repo/App.tsx", "typescript", "typescriptreact", .node),
            ("/repo/Main.java", "java", "java", .java),
            ("/repo/README.md", "markdown", "markdown", nil)
        ]

        for entry in cases {
            let url = URL(fileURLWithPath: entry.path)
            XCTAssertEqual(LanguageDetector.monacoLanguage(for: url), entry.monaco, "Monaco mismatch for \(entry.path)")
            XCTAssertEqual(LanguageDetector.lspLanguageID(for: url), entry.lsp, "LSP mismatch for \(entry.path)")
            XCTAssertEqual(LanguageDetector.languageServerKind(for: url), entry.server, "Server mismatch for \(entry.path)")
        }
    }

    func testRangeContainmentAndURIEquivalenceForDeclarationUsages() {
        // Single-line declaration identifier: line 5 (0-based 4), cols 14...24 (0-based 13...24)
        let singleLineRange = LSPRange(
            start: LSPPosition(line: 4, character: 13),
            end: LSPPosition(line: 4, character: 24)
        )
        XCTAssertTrue(singleLineRange.contains(oneBasedLine: 5, column: 14))
        XCTAssertTrue(singleLineRange.contains(oneBasedLine: 5, column: 18))
        XCTAssertTrue(singleLineRange.contains(oneBasedLine: 5, column: 25)) // inclusive end
        XCTAssertFalse(singleLineRange.contains(oneBasedLine: 5, column: 13))
        XCTAssertFalse(singleLineRange.contains(oneBasedLine: 5, column: 26))
        XCTAssertFalse(singleLineRange.contains(oneBasedLine: 4, column: 18))

        // Multi-line declaration block (e.g. TS arrow function or export declaration)
        let multiLineRange = LSPRange(
            start: LSPPosition(line: 4, character: 0),
            end: LSPPosition(line: 6, character: 2)
        )
        XCTAssertTrue(multiLineRange.contains(oneBasedLine: 5, column: 15))
        XCTAssertTrue(multiLineRange.contains(oneBasedLine: 6, column: 10))
        XCTAssertTrue(multiLineRange.contains(oneBasedLine: 7, column: 1))
        XCTAssertFalse(multiLineRange.contains(oneBasedLine: 7, column: 4))
        XCTAssertFalse(multiLineRange.contains(oneBasedLine: 4, column: 10))

        // URI equivalence resolves macOS /tmp -> /private/tmp symlink differences
        let tmpLoc = LSPLocation(
            uri: "file:///private/tmp/demo/lib.ts",
            range: singleLineRange
        )
        XCTAssertTrue(tmpLoc.matchesClick(uri: "file:///tmp/demo/lib.ts", oneBasedLine: 5, column: 18))
        XCTAssertFalse(tmpLoc.matchesClick(uri: "file:///tmp/demo/other.ts", oneBasedLine: 5, column: 18))

        // Python import classification
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "from pkg.sub import helper", oneBasedColumn: 21),
            .importOrPackage
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "    result = helper(42)", oneBasedColumn: 14),
            .methodCall
        )
    }

    func testPythonTreeFilterHidesCachesAndVenvWhileKeepingSourcesAndDotfiles() throws {
        let pyDir = tempRoot.appendingPathComponent("py-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: pyDir, withIntermediateDirectories: true)
        for dir in [".git", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".venv", "venv", ".vscode", "src"] {
            try FileManager.default.createDirectory(
                at: pyDir.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".gitignore", "pyproject.toml", "app.py", "mod.pyc", "opt.pyo"] {
            FileManager.default.createFile(atPath: pyDir.appendingPathComponent(file).path, contents: Data())
        }

        let projectFilter = ProjectTreeFilterPolicy.filter(for: .project, at: pyDir)
        let projectEntries = try FileTreeLoader(filter: projectFilter).loadChildren(of: pyDir)
        XCTAssertEqual(
            Set(projectEntries.map(\.name)),
            Set([".vscode", ".gitignore", "src", "pyproject.toml", "app.py"])
        )

        let filesFilter = ProjectTreeFilterPolicy.filter(for: .files, at: pyDir)
        let diskEntries = try FileTreeLoader(filter: filesFilter).loadChildren(of: pyDir)
        let diskNames = Set(diskEntries.map(\.name))
        XCTAssertTrue(diskNames.contains("__pycache__"))
        XCTAssertTrue(diskNames.contains(".venv"))
        XCTAssertTrue(diskNames.contains("mod.pyc"))
        XCTAssertFalse(diskNames.contains(".DS_Store"))
    }

    func testExternalDependencyOriginClassificationForNodeGoAndPython() {
        let projRoot = URL(fileURLWithPath: "/Users/dev/workspace/demo", isDirectory: true)

        let workspaceFile = DocumentSourceOrigin.classifyFileURL(
            URL(fileURLWithPath: "/Users/dev/workspace/demo/src/index.ts"),
            projectRootURL: projRoot
        )
        XCTAssertEqual(workspaceFile, .workspaceFile)
        XCTAssertFalse(workspaceFile.isDependency)

        let nodeDep = DocumentSourceOrigin.classifyFileURL(
            URL(fileURLWithPath: "/Users/dev/workspace/demo/node_modules/@types/node/fs.d.ts"),
            projectRootURL: projRoot
        )
        XCTAssertEqual(nodeDep, .externalDependency(ecosystem: "Node Dependency", libraryLabel: "@types/node"))
        XCTAssertTrue(nodeDep.isDependency)
        XCTAssertFalse(nodeDep.supportsAttachSourcesJar)

        let goModDep = DocumentSourceOrigin.classifyFileURL(
            URL(fileURLWithPath: "/Users/dev/go/pkg/mod/github.com/pkg/errors@v0.9.1/errors.go"),
            projectRootURL: projRoot
        )
        XCTAssertEqual(goModDep, .externalDependency(ecosystem: "Go Module", libraryLabel: "github.com/pkg/errors@v0.9.1"))
        XCTAssertTrue(goModDep.isDependency)

        let pyPkgDep = DocumentSourceOrigin.classifyFileURL(
            URL(fileURLWithPath: "/Users/dev/workspace/demo/.venv/lib/python3.12/site-packages/httpx/client.py"),
            projectRootURL: projRoot
        )
        XCTAssertEqual(pyPkgDep, .externalDependency(ecosystem: "Python Package", libraryLabel: "httpx"))
        XCTAssertTrue(pyPkgDep.isDependency)
    }

    func testLSPRuntimeLocatorResolvesWithMinimalGuiAppPATH() throws {
        let locator = LSPRuntimeLocator()
        let guiEnv = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": NSHomeDirectory()
        ]

        // If gopls / vendored caches exist on this machine, verify locator finds them even with stripped GUI PATH.
        if let goplsConfig = try? locator.locate(for: .go, environment: guiEnv) {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: goplsConfig.executableURL.path))
            let injectedPATH = goplsConfig.environment["PATH"] ?? ""
            XCTAssertTrue(injectedPATH.contains("go/bin") || injectedPATH.contains("homebrew"))
        }
        if let nodeConfig = try? locator.locate(for: .node, environment: guiEnv) {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: nodeConfig.executableURL.path))
            XCTAssertTrue(nodeConfig.arguments.contains("--stdio"))
        }
        if let pyConfig = try? locator.locate(for: .python, environment: guiEnv) {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: pyConfig.executableURL.path))
            XCTAssertTrue(pyConfig.arguments.contains("--stdio"))
        }
    }

    func testSymbolUsageTargetKindAndCallsFilterVisibility() {
        // Class / interface / struct / type / non-function const -> hide Calls filter
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "export class Readable extends EventEmitter {", symbolName: "Readable"),
            .typeOrNonCallable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "public interface Payment {", symbolName: "Payment"),
            .typeOrNonCallable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "type Greeter interface {", symbolName: "Greeter"),
            .typeOrNonCallable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "const MAX_RETRIES = 3;", symbolName: "MAX_RETRIES"),
            .typeOrNonCallable
        )

        // Methods, functions, arrow functions, constructors -> show Calls filter
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "export function greet(name: string): string {", symbolName: "greet"),
            .callable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "export const arrowHelper = (x: number) => {", symbolName: "arrowHelper"),
            .callable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "def helper(x: int) -> int:", symbolName: "helper"),
            .callable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "func (Friendly) SayHi(name string) string {", symbolName: "SayHi"),
            .callable
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.inferTargetKind(declarationLine: "    constructor(opts) {", symbolName: "constructor"),
            .callable
        )

        let usageOnlyItem = NavigationCandidateItem(
            location: LSPLocation(uri: "file:///a.ts", range: LSPRange(start: LSPPosition(line: 1, character: 0), end: LSPPosition(line: 1, character: 8))),
            fileName: "a.ts",
            displayPath: "a.ts",
            codeSnippet: "class Foo extends Readable {}",
            usageKind: .usage
        )
        let callItem = NavigationCandidateItem(
            location: LSPLocation(uri: "file:///b.ts", range: LSPRange(start: LSPPosition(line: 2, character: 0), end: LSPPosition(line: 2, character: 5))),
            fileName: "b.ts",
            displayPath: "b.ts",
            codeSnippet: "greet('hi');",
            usageKind: .methodCall
        )

        XCTAssertFalse(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .typeOrNonCallable, items: [usageOnlyItem]))
        XCTAssertFalse(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .typeOrNonCallable, items: [callItem]))
        XCTAssertTrue(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .callable, items: [usageOnlyItem]))
        XCTAssertTrue(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .callable, items: [callItem]))
        XCTAssertFalse(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .unknown, items: [usageOnlyItem]))
        XCTAssertTrue(ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: .unknown, items: [usageOnlyItem, callItem]))
    }

    func testCandidatePrioritizationPlacesWorkspaceBeforeDependenciesAndCallsFirst() {
        func makeItem(file: String, isDep: Bool, kind: UsageKind?) -> NavigationCandidateItem {
            NavigationCandidateItem(
                location: LSPLocation(uri: "file:///\(file)", range: LSPRange(start: LSPPosition(line: 0, character: 0), end: LSPPosition(line: 0, character: 3))),
                fileName: file,
                displayPath: file,
                codeSnippet: "x",
                usageKind: kind,
                isDependency: isDep,
                dependencyLabel: isDep ? "Node Dependency" : nil
            )
        }

        let input = [
            makeItem(file: "dep_call.ts", isDep: true, kind: .methodCall),
            makeItem(file: "ws_import.ts", isDep: false, kind: .importOrPackage),
            makeItem(file: "dep_usage.ts", isDep: true, kind: .usage),
            makeItem(file: "ws_call_1.ts", isDep: false, kind: .methodCall),
            makeItem(file: "ws_usage.ts", isDep: false, kind: .usage),
            makeItem(file: "ws_call_2.ts", isDep: false, kind: .methodCall)
        ]

        let sortedCallsFirst = ReferenceUsageClassifier.prioritizeCandidates(input, preferCallsFirst: true)
        XCTAssertEqual(
            sortedCallsFirst.map(\.fileName),
            ["ws_call_1.ts", "ws_call_2.ts", "ws_usage.ts", "ws_import.ts", "dep_call.ts", "dep_usage.ts"]
        )

        let sortedWorkspaceFirstOnly = ReferenceUsageClassifier.prioritizeCandidates(input, preferCallsFirst: false)
        XCTAssertEqual(
            sortedWorkspaceFirstOnly.map(\.fileName),
            ["ws_import.ts", "ws_call_1.ts", "ws_usage.ts", "ws_call_2.ts", "dep_call.ts", "dep_usage.ts"]
        )
    }

    func testMonacoIndexHtmlDisablesBuiltInSemanticPeekAndProviders() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // CodeViewerCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let indexHTMLURL = repoRoot.appendingPathComponent("Sources/CodeViewerApp/Resources/Monaco/index.html")
        let html = try String(contentsOf: indexHTMLURL, encoding: .utf8)

        XCTAssertTrue(html.contains("typescriptDefaults.setModeConfiguration(disabledModeConfig)"))
        XCTAssertTrue(html.contains("javascriptDefaults.setModeConfiguration(disabledModeConfig)"))
        XCTAssertTrue(html.contains("definitions: false"))
        XCTAssertTrue(html.contains("references: false"))
        XCTAssertTrue(html.contains("noSemanticValidation: true"))
        XCTAssertTrue(html.contains("definitionLinkOpensInPeek: false"))
        XCTAssertTrue(html.contains("multipleReferences: \"goto\""))
        XCTAssertTrue(html.contains("mouseDownMeta || mouseDownAlt"))
        XCTAssertTrue(html.contains("monaco.KeyCode.F12"))
    }
}
