import Foundation
import XCTest
@testable import CodeViewerCore

final class MultiLanguageLSPLiveTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerMultiLSP-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testRealGoplsDefinitionDeclarationUsagesImplementationsAndSymbols() async throws {
        let locator = LSPRuntimeLocator()
        do {
            _ = try locator.locate(for: .go)
        } catch {
            throw XCTSkip("Skipping live gopls test: \(error.localizedDescription)")
        }

        let goDir = tempRoot.appendingPathComponent("go-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: goDir, withIntermediateDirectories: true)
        try "module example.com/demo\n\ngo 1.22\n".write(
            to: goDir.appendingPathComponent("go.mod"),
            atomically: true,
            encoding: .utf8
        )

        let libSource = """
        package main

        type Greeter interface {
        \tSayHi(name string) string
        }

        type Friendly struct{}

        func (Friendly) SayHi(name string) string {
        \treturn "Hi " + name
        }

        func Helper(x int) int {
        \treturn x * 2
        }
        """
        let libURL = goDir.appendingPathComponent("lib.go")
        try libSource.write(to: libURL, atomically: true, encoding: .utf8)

        let mainSource = """
        package main

        func main() {
        \tvar g Greeter = Friendly{}
        \t_ = g.SayHi("go")
        \t_ = Helper(21)
        }
        """
        let mainURL = goDir.appendingPathComponent("main.go")
        try mainSource.write(to: mainURL, atomically: true, encoding: .utf8)

        let recorder = MultiLSPStatusRecorder()
        let service = GenericLSPService(language: .go, runtimeLocator: locator) { status in
            recorder.record(status)
        }

        let libURI = libURL.standardizedFileURL.absoluteString
        let mainURI = mainURL.standardizedFileURL.absoluteString

        // Test early didOpen before start() completes (race protection)
        await service.didOpenDocument(uri: libURI, languageID: "go", text: libSource)
        await service.didOpenDocument(uri: mainURI, languageID: "go", text: mainSource)

        await service.start(projectRootURL: goDir)
        try await waitUntilReady(recorder, label: "gopls")

        // 1. Call site `Helper(21)` in main.go line 6 col 8 -> lib.go line 13
        let callDefs = try await service.definition(uri: mainURI, line: 6, column: 8)
        let firstDef = try XCTUnwrap(callDefs.first, "Expected definition for Helper(21)")
        XCTAssertEqual(URL(string: firstDef.uri)?.lastPathComponent, "lib.go")
        XCTAssertEqual(firstDef.range.start.oneBasedLine, 13)
        XCTAssertFalse(firstDef.matchesClick(uri: mainURI, oneBasedLine: 6, column: 8))

        // 2. Declaration site `func Helper` in lib.go line 13 col 7 -> matchesClick -> triggers references
        let declDefs = try await service.definition(uri: libURI, line: 13, column: 7)
        XCTAssertTrue(declDefs.contains(where: { $0.matchesClick(uri: libURI, oneBasedLine: 13, column: 7) }))
        let helperRefs = try await service.references(uri: libURI, line: 13, column: 7, includeDeclaration: false)
        print("LIVE_GOPLS_HELPER_REFS:", helperRefs)
        XCTAssertTrue(helperRefs.contains(where: { URL(string: $0.uri)?.lastPathComponent == "main.go" && $0.range.start.oneBasedLine == 6 }))

        // 3. Implementations on Greeter.SayHi (line 4 col 4) -> Friendly.SayHi (line 9)
        let impls = try await service.implementations(uri: libURI, line: 4, column: 4)
        print("LIVE_GOPLS_IMPLS:", impls)
        XCTAssertTrue(impls.contains(where: { URL(string: $0.uri)?.lastPathComponent == "lib.go" && $0.range.start.oneBasedLine == 9 }))

        // 4. Workspace symbol query
        let symbols = try await service.workspaceSymbols(query: "Helper")
        print("LIVE_GOPLS_SYMBOLS:", symbols.map(\.name))
        XCTAssertTrue(symbols.contains(where: { $0.name.contains("Helper") }))

        await service.shutdown()
    }

    func testRealTypeScriptLanguageServerJSAndTSDefinitionDeclarationUsagesAndSymbols() async throws {
        let locator = LSPRuntimeLocator()
        do {
            _ = try locator.locate(for: .node)
        } catch {
            throw XCTSkip("Skipping live typescript-language-server test: \(error.localizedDescription)")
        }

        let nodeDir = tempRoot.appendingPathComponent("node-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: nodeDir, withIntermediateDirectories: true)
        try "{\"name\":\"node-demo\",\"version\":\"1.0.0\"}".write(
            to: nodeDir.appendingPathComponent("package.json"),
            atomically: true,
            encoding: .utf8
        )
        try "{\"compilerOptions\":{\"target\":\"ES2020\",\"module\":\"commonjs\",\"allowJs\":true}}".write(
            to: nodeDir.appendingPathComponent("tsconfig.json"),
            atomically: true,
            encoding: .utf8
        )

        let libTSSource = """
        export function greet(name: string): string {
            return "Hello " + name;
        }

        export const arrowHelper = (x: number): number => {
            return x * 2;
        };

        export interface Greeter {
            sayHi(who: string): string;
        }

        export class FriendlyGreeter implements Greeter {
            sayHi(who: string): string {
                return greet(who);
            }
        }
        """
        let libTSURL = nodeDir.appendingPathComponent("lib.ts")
        try libTSSource.write(to: libTSURL, atomically: true, encoding: .utf8)

        let appTSSource = """
        import { greet, arrowHelper, FriendlyGreeter } from "./lib";

        export function main() {
            const g = new FriendlyGreeter();
            return greet("ts") + arrowHelper(21) + g.sayHi("world");
        }
        """
        let appTSURL = nodeDir.appendingPathComponent("app.ts")
        try appTSSource.write(to: appTSURL, atomically: true, encoding: .utf8)

        let utilJSSource = """
        function formatTag(name) {
            return "[" + name + "]";
        }

        module.exports = { formatTag };
        """
        let utilJSURL = nodeDir.appendingPathComponent("util.js")
        try utilJSSource.write(to: utilJSURL, atomically: true, encoding: .utf8)

        let indexJSSource = """
        const { formatTag } = require("./util");

        function run() {
            return formatTag("node");
        }
        run();
        """
        let indexJSURL = nodeDir.appendingPathComponent("index.js")
        try indexJSSource.write(to: indexJSURL, atomically: true, encoding: .utf8)

        let recorder = MultiLSPStatusRecorder()
        let service = GenericLSPService(language: .node, runtimeLocator: locator) { status in
            recorder.record(status)
        }

        let libTSURI = libTSURL.standardizedFileURL.absoluteString
        let appTSURI = appTSURL.standardizedFileURL.absoluteString
        let utilJSURI = utilJSURL.standardizedFileURL.absoluteString
        let indexJSURI = indexJSURL.standardizedFileURL.absoluteString

        await service.start(projectRootURL: nodeDir)
        try await waitUntilReady(recorder, label: "typescript-language-server")

        await service.didOpenDocument(uri: libTSURI, languageID: "typescript", text: libTSSource)
        await service.didOpenDocument(uri: appTSURI, languageID: "typescript", text: appTSSource)
        await service.didOpenDocument(uri: utilJSURI, languageID: "javascript", text: utilJSSource)
        await service.didOpenDocument(uri: indexJSURI, languageID: "javascript", text: indexJSSource)
        try await Task.sleep(for: .milliseconds(350))

        // 1. TS call site `greet("ts")` in app.ts line 5 col 14 -> lib.ts line 1
        let tsCallDefs = try await service.definition(uri: appTSURI, line: 5, column: 14)
        let firstTSDef = try XCTUnwrap(tsCallDefs.first, "Expected definition for TS greet(\"ts\")")
        XCTAssertEqual(URL(string: firstTSDef.uri)?.lastPathComponent, "lib.ts")
        XCTAssertEqual(firstTSDef.range.start.oneBasedLine, 1)

        // 2. TS function declaration `greet` (line 1 col 18) & arrow function `arrowHelper` (line 5 col 16)
        let greetDeclDefs = try await service.definition(uri: libTSURI, line: 1, column: 18)
        XCTAssertTrue(greetDeclDefs.contains(where: { $0.matchesClick(uri: libTSURI, oneBasedLine: 1, column: 18) }))

        let arrowDeclDefs = try await service.definition(uri: libTSURI, line: 5, column: 16)
        XCTAssertTrue(arrowDeclDefs.contains(where: { $0.matchesClick(uri: libTSURI, oneBasedLine: 5, column: 16) }))

        let greetRefs = try await service.references(uri: libTSURI, line: 1, column: 18, includeDeclaration: false)
        print("LIVE_TSLS_GREET_REFS:", greetRefs)
        XCTAssertTrue(greetRefs.contains(where: { URL(string: $0.uri)?.lastPathComponent == "app.ts" && $0.range.start.oneBasedLine == 5 }))

        let arrowRefs = try await service.references(uri: libTSURI, line: 5, column: 16, includeDeclaration: false)
        print("LIVE_TSLS_ARROW_REFS:", arrowRefs)
        XCTAssertTrue(arrowRefs.contains(where: { URL(string: $0.uri)?.lastPathComponent == "app.ts" && $0.range.start.oneBasedLine == 5 }))

        // 3. TS implementations on Greeter.sayHi (line 10 col 7) -> FriendlyGreeter.sayHi (line 14)
        let tsImpls = try await service.implementations(uri: libTSURI, line: 10, column: 7)
        print("LIVE_TSLS_IMPLS:", tsImpls)
        XCTAssertTrue(tsImpls.contains(where: { URL(string: $0.uri)?.lastPathComponent == "lib.ts" && $0.range.start.oneBasedLine == 14 }))

        // 4. Plain JS call site `formatTag("node")` in index.js line 4 col 14 -> util.js line 1
        let jsCallDefs = try await service.definition(uri: indexJSURI, line: 4, column: 14)
        let firstJSDef = try XCTUnwrap(jsCallDefs.first, "Expected definition for JS formatTag")
        XCTAssertEqual(URL(string: firstJSDef.uri)?.lastPathComponent, "util.js")
        XCTAssertEqual(firstJSDef.range.start.oneBasedLine, 1)

        let jsDeclDefs = try await service.definition(uri: utilJSURI, line: 1, column: 12)
        XCTAssertTrue(jsDeclDefs.contains(where: { $0.matchesClick(uri: utilJSURI, oneBasedLine: 1, column: 12) }))

        // 5. Workspace symbols & graceful unsupported capability on superTargets
        let tsSymbols = try await service.workspaceSymbols(query: "greet")
        print("LIVE_TSLS_SYMBOLS:", tsSymbols.map(\.name))
        XCTAssertTrue(tsSymbols.contains(where: { $0.name.lowercased().contains("greet") }))

        do {
            _ = try await service.superTargets(uri: libTSURI, line: 14, column: 7)
            XCTFail("Expected LanguageServerCapabilityError.unsupported for TS typeHierarchy")
        } catch let capError as LanguageServerCapabilityError {
            XCTAssertEqual(capError, .unsupported(feature: "Go to Super Declaration", serverName: "TypeScript LS"))
        }

        await service.shutdown()
    }

    func testRealPyrightDefinitionDeclarationUsagesAndWorkspaceSymbol() async throws {
        let locator = LSPRuntimeLocator()
        do {
            _ = try locator.locate(for: .python)
        } catch {
            throw XCTSkip("Skipping live pyright test: \(error.localizedDescription)")
        }

        let pyDir = tempRoot.appendingPathComponent("py-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: pyDir, withIntermediateDirectories: true)

        let libPySource = """
        class BaseGreeter:
            def greet(self, name: str) -> str:
                return name


        class FormalGreeter(BaseGreeter):
            def greet(self, name: str) -> str:
                return f"Hello, {name}"


        def helper(x: int) -> int:
            return x + 1
        """
        let libPyURL = pyDir.appendingPathComponent("lib.py")
        try libPySource.write(to: libPyURL, atomically: true, encoding: .utf8)

        let appPySource = """
        from lib import FormalGreeter, helper


        def main():
            g = FormalGreeter()
            print(g.greet("py"), helper(41))
        """
        let appPyURL = pyDir.appendingPathComponent("app.py")
        try appPySource.write(to: appPyURL, atomically: true, encoding: .utf8)

        let recorder = MultiLSPStatusRecorder()
        let service = GenericLSPService(language: .python, runtimeLocator: locator) { status in
            recorder.record(status)
        }

        let libPyURI = libPyURL.standardizedFileURL.absoluteString
        let appPyURI = appPyURL.standardizedFileURL.absoluteString

        await service.start(projectRootURL: pyDir)
        try await waitUntilReady(recorder, label: "pyright-langserver")

        await service.didOpenDocument(uri: libPyURI, languageID: "python", text: libPySource)
        await service.didOpenDocument(uri: appPyURI, languageID: "python", text: appPySource)
        try await Task.sleep(for: .milliseconds(350))

        // 1. Call site `helper(41)` in app.py line 6 col 28 -> lib.py line 11
        let pyCallDefs = try await service.definition(uri: appPyURI, line: 6, column: 28)
        let firstPyDef = try XCTUnwrap(pyCallDefs.first, "Expected definition for Python helper(41)")
        XCTAssertEqual(URL(string: firstPyDef.uri)?.lastPathComponent, "lib.py")
        XCTAssertEqual(firstPyDef.range.start.oneBasedLine, 11)

        // 2. Declaration site `def helper` in lib.py line 11 col 6 -> matchesClick -> references in app.py
        let pyDeclDefs = try await service.definition(uri: libPyURI, line: 11, column: 6)
        XCTAssertTrue(pyDeclDefs.contains(where: { $0.matchesClick(uri: libPyURI, oneBasedLine: 11, column: 6) }))
        let pyRefs = try await service.references(uri: libPyURI, line: 11, column: 6, includeDeclaration: false)
        print("LIVE_PYRIGHT_HELPER_REFS:", pyRefs)
        XCTAssertTrue(pyRefs.contains(where: { URL(string: $0.uri)?.lastPathComponent == "app.py" && $0.range.start.oneBasedLine == 6 }))

        // 3. Workspace symbols
        let pySymbols = try await service.workspaceSymbols(query: "helper")
        print("LIVE_PYRIGHT_SYMBOLS:", pySymbols.map(\.name))
        XCTAssertTrue(pySymbols.contains(where: { $0.name == "helper" }))

        // 4. Graceful fallback on unsupported capabilities
        do {
            _ = try await service.implementations(uri: libPyURI, line: 2, column: 10)
            XCTFail("Expected LanguageServerCapabilityError.unsupported for Pyright implementations")
        } catch let capError as LanguageServerCapabilityError {
            XCTAssertEqual(capError, .unsupported(feature: "Go to Implementation(s)", serverName: "Pyright"))
        }

        await service.shutdown()
    }

    private func waitUntilReady(_ recorder: MultiLSPStatusRecorder, label: String) async throws {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if recorder.isReady { return }
            if let failure = recorder.failureMessage {
                XCTFail("\(label) failed before ready: \(failure)")
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("\(label) timed out waiting for Ready. History: \(recorder.history)")
    }
}

private final class MultiLSPStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    var history: [JDTLSServiceStatus] = []

    var isReady: Bool {
        lock.withLock { history.contains(where: \.isReady) }
    }

    var failureMessage: String? {
        lock.withLock {
            for status in history {
                switch status {
                case .unavailable(let msg), .failed(let msg):
                    return msg
                default:
                    continue
                }
            }
            return nil
        }
    }

    func record(_ status: JDTLSServiceStatus) {
        lock.withLock {
            history.append(status)
        }
    }
}
