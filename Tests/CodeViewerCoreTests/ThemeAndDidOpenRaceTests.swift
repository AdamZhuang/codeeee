import Foundation
import XCTest
@testable import CodeViewerCore

final class ThemeAndDidOpenRaceTests: XCTestCase {
    func testAllFiveThemesHaveConsistentPalettesAndMonacoDefinitions() {
        XCTAssertEqual(AppThemeID.allCases.count, 5)
        XCTAssertEqual(AppThemeID.darkThemes, [.darcula, .oneDarkPro, .githubDark])
        XCTAssertEqual(AppThemeID.lightThemes, [.intellijLight, .githubLight])

        for id in AppThemeID.allCases {
            let palette = AppThemeRegistry.palette(for: id)
            let monaco = palette.monacoDefinition
            XCTAssertEqual(monaco.id, id.rawValue)
            XCTAssertEqual(monaco.base, id.isDark ? "vs-dark" : "vs")
            XCTAssertEqual(monaco.colors["editor.background"], palette.editorBackgroundHex)
            XCTAssertEqual(monaco.colors["editor.foreground"], palette.primaryTextHex)
            XCTAssertTrue(palette.hoverFillHex.hasPrefix("#"))
            XCTAssertEqual(palette.hoverFillHex.count, 7)
            XCTAssertNotEqual(palette.hoverFillHex, palette.elevatedBackgroundHex)
            XCTAssertNotEqual(palette.hoverFillHex, palette.selectionFillHex)
            XCTAssertFalse(monaco.rules.isEmpty)
            XCTAssertTrue(monaco.rules.contains { $0.token == "function" && $0.foreground == palette.functionHex })
            XCTAssertTrue(monaco.rules.contains { $0.token == "constant" && $0.foreground == palette.constantHex })
        }

        let darcula = AppThemeRegistry.palette(for: .darcula)
        XCTAssertEqual(darcula.editorBackgroundHex, "#1E1F22")
        XCTAssertEqual(darcula.sidebarBackgroundHex, "#2B2D30")
        XCTAssertEqual(darcula.chromeBackgroundHex, "#2B2D30")
        XCTAssertEqual(darcula.borderHex, "#393B40")
        XCTAssertEqual(darcula.keywordHex, "CF8E6D")
        XCTAssertEqual(darcula.functionHex, "56A8F5")
        XCTAssertEqual(darcula.constantHex, "C77DBB")
        XCTAssertEqual(darcula.annotationHex, "B3AE60")
        XCTAssertEqual(darcula.commentHex, "7A7E85")
    }

    func testThemePreferenceDefaultsToDarculaTogglesAndPersistsToUserDefaults() throws {
        XCTAssertEqual(ThemePreference.followSystem.resolvedThemeID(systemIsDark: true), .darcula)
        XCTAssertEqual(ThemePreference.followSystem.resolvedThemeID(systemIsDark: false), .intellijLight)
        XCTAssertEqual(ThemePreference.fixed(.darcula).resolvedThemeID(systemIsDark: false), .darcula)
        XCTAssertEqual(ThemePreference.fixed(.oneDarkPro).resolvedThemeID(systemIsDark: false), .oneDarkPro)
        XCTAssertEqual(ThemePreference.fixed(.githubLight).resolvedThemeID(systemIsDark: true), .githubLight)

        XCTAssertEqual(
            ThemePreference.fixed(.darcula).toggledDarkLight(systemIsDark: false),
            .fixed(.intellijLight)
        )
        XCTAssertEqual(
            ThemePreference.fixed(.intellijLight).toggledDarkLight(systemIsDark: false, lastDark: .oneDarkPro),
            .fixed(.oneDarkPro)
        )

        let suiteName = "ThemeTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ThemePreferenceStore(key: "test.theme")
        XCTAssertEqual(store.load(from: defaults), .fixed(.darcula))

        store.save(.fixed(.githubDark), to: defaults)
        XCTAssertEqual(store.load(from: defaults), .fixed(.githubDark))

        store.save(.followSystem, to: defaults)
        XCTAssertEqual(store.load(from: defaults), .followSystem)
    }

    func testJDTLSServiceQueuesDidOpenBeforeInitAndResyncsWhenReady() async throws {
        let transport = RaceMockLSPTransport()
        let statusRecorder = RaceStatusRecorder()
        let service = JDTLSService(onStatusChange: { statusRecorder.record($0) })

        let earlyURI = "file:///tmp/demo/App.java"
        let earlyText = "public class App {}"

        // 1. User clicks a file BEFORE JDT LS finishes initialize
        await service.didOpenDocument(uri: earlyURI, languageID: "java", text: earlyText)
        let pendingBeforeInit = await service.pendingOpenCount()
        let sentBeforeInit = await transport.sentMethods()
        XCTAssertEqual(pendingBeforeInit, 1)
        XCTAssertTrue(sentBeforeInit.isEmpty)

        // 2. Initialize handshake completes -> pending didOpen must flush immediately
        let initTask = Task {
            try await service.attachAndInitializeForTesting(
                transport: transport,
                rootURL: URL(fileURLWithPath: "/tmp/demo", isDirectory: true)
            )
        }

        try await waitUntil { await transport.sentMethods().contains("initialize") }
        let rawInitID = await transport.firstID(forMethod: "initialize")
        let initID = try XCTUnwrap(rawInitID)
        transport.yieldIncoming(Data("{\"jsonrpc\":\"2.0\",\"id\":\(initID),\"result\":{\"capabilities\":{}}}".utf8))
        try await initTask.value

        try await waitUntil { await transport.sentMethods().contains("textDocument/didOpen") }
        let pendingAfterInit = await service.pendingOpenCount()
        let openedAfterInit = await service.openedDocumentCount()
        XCTAssertEqual(pendingAfterInit, 0)
        XCTAssertEqual(openedAfterInit, 1)

        // 3. Server finishes Maven/Gradle import (`language/status` Started) -> resyncs early docs
        transport.yieldIncoming(
            Data("{\"jsonrpc\":\"2.0\",\"method\":\"language/status\",\"params\":{\"type\":\"Started\",\"message\":\"ServiceReady\"}}".utf8)
        )
        try await waitUntil { statusRecorder.isReady }
        try await waitUntil {
            let methods = await transport.sentMethods()
            return methods.filter { $0 == "textDocument/didOpen" }.count == 2
        }

        let finalMethods = await transport.sentMethods()
        XCTAssertTrue(finalMethods.contains("textDocument/didClose"))
        XCTAssertEqual(finalMethods.filter { $0 == "textDocument/didOpen" }.count, 2)

        await service.shutdown()
    }

    private func waitUntil(
        timeoutSeconds: TimeInterval = 2.0,
        condition: @escaping () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for async condition")
    }
}

private actor RaceTransportStorage {
    var payloads: [Data] = []
    func append(_ data: Data) { payloads.append(data) }
    func all() -> [Data] { payloads }
}

private final class RaceMockLSPTransport: LSPTransport, @unchecked Sendable {
    let incomingMessages: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let storage = RaceTransportStorage()

    init() {
        var cont: AsyncStream<Data>.Continuation!
        self.incomingMessages = AsyncStream<Data> { cont = $0 }
        self.continuation = cont
    }

    func send(_ messageData: Data) async throws {
        await storage.append(messageData)
    }

    func close() async {
        continuation.finish()
    }

    func yieldIncoming(_ data: Data) {
        continuation.yield(data)
    }

    func sentMethods() async -> [String] {
        let decoder = JSONDecoder()
        return await storage.all().compactMap {
            (try? decoder.decode(JSONValue.self, from: $0))?["method"]?.stringValue
        }
    }

    func firstID(forMethod method: String) async -> Int? {
        let decoder = JSONDecoder()
        for data in await storage.all() {
            if let json = try? decoder.decode(JSONValue.self, from: data),
               json["method"]?.stringValue == method {
                return json["id"]?.intValue
            }
        }
        return nil
    }
}

private final class RaceStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [JDTLSServiceStatus] = []
    var isReady: Bool { lock.withLock { statuses.contains(where: \.isReady) } }
    func record(_ status: JDTLSServiceStatus) { lock.withLock { statuses.append(status) } }
}
