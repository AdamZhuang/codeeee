import Foundation
import XCTest
@testable import CodeeeeCore

final class PerfAndRebrandTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeeeePerfRebrandTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    // MARK: - 1. JDTLSService false-ready fix + SIGKILL fallback

    func testJDTLSServiceDoesNotEmitFalseReadyBeforeLanguageStatusStarted() async throws {
        let transport = MockSlowJDTTransport()
        let statusRecorder = PerfStatusRecorder()
        let service = JDTLSService(onStatusChange: { statusRecorder.record($0) })

        let rootURL = try XCTUnwrap(tempRoot)
        let initTask = Task {
            try await service.attachAndInitializeForTesting(
                transport: transport,
                rootURL: rootURL
            )
        }

        try await waitUntil { await transport.sentMethods().contains("initialize") }
        let rawInitID = await transport.firstID(forMethod: "initialize")
        let initID = try XCTUnwrap(rawInitID)
        transport.yieldIncoming(Data("{\"jsonrpc\":\"2.0\",\"id\":\(initID),\"result\":{\"capabilities\":{}}}".utf8))
        try await initTask.value

        // Simulate Maven cold import $/progress begin -> end BEFORE language/status Started arrives.
        transport.yieldIncoming(Data("{\"jsonrpc\":\"2.0\",\"method\":\"$/progress\",\"params\":{\"token\":\"maven-import\",\"value\":{\"kind\":\"begin\",\"title\":\"Importing Maven projects\",\"percentage\":10}}}".utf8))
        transport.yieldIncoming(Data("{\"jsonrpc\":\"2.0\",\"method\":\"$/progress\",\"params\":{\"token\":\"maven-import\",\"value\":{\"kind\":\"end\"}}}".utf8))

        try await Task.sleep(for: .milliseconds(80))
        XCTAssertFalse(statusRecorder.hasReachedReady, "workDoneEnd before language/status Started must NOT emit false .ready")

        // Now language/status Started arrives -> must transition to .ready.
        transport.yieldIncoming(Data("{\"jsonrpc\":\"2.0\",\"method\":\"language/status\",\"params\":{\"type\":\"Started\",\"message\":\"ServiceReady\"}}".utf8))
        try await waitUntil { statusRecorder.hasReachedReady }
        XCTAssertTrue(statusRecorder.hasReachedReady)

        await service.shutdown()
    }

    func testStdioTransportCloseKillsStubbornProcessWithSIGKILL() async throws {
        let transport = try StdioProcessLSPTransport(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "trap '' TERM; while true; do sleep 1; done"]
        )
        let pid = transport.processIdentifier
        XCTAssertGreaterThan(pid, 0)
        XCTAssertEqual(kill(pid, 0), 0, "Stubborn child process should initially be alive")

        let start = ContinuousClock.now
        await transport.close()
        let elapsed = start.duration(to: .now)

        // SIGTERM wait (300ms) + SIGKILL escalation should terminate within < 2s.
        XCTAssertLessThan(elapsed, .seconds(2))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotEqual(kill(pid, 0), 0, "Stubborn child process must be killed by SIGKILL fallback")
    }

    // MARK: - 2. GlobalTextSearchService early stop

    func testGlobalTextSearchStopsEarlyAtMaxTotalMatches() async throws {
        let srcDir = tempRoot.appendingPathComponent("bulk", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        // Generate 40 files * 30 lines = 1,200 matches
        let fileLines = (1...30).map { "public void method\($0)() { /* earlyStopNeedle */ }" }.joined(separator: "\n")
        for idx in 1...40 {
            try fileLines.write(
                to: srcDir.appendingPathComponent("Sample\(idx).java"),
                atomically: true,
                encoding: .utf8
            )
        }

        let service = GlobalTextSearchService()
        let result = try await service.search(
            query: "earlyStopNeedle",
            in: tempRoot,
            options: GlobalTextSearchOptions(maxTotalMatches: 25)
        )
        XCTAssertEqual(result.totalMatchCount, 25)
        XCTAssertTrue(result.truncated)
    }

    // MARK: - 3. FuzzyFileMatcher precomputed ASCII + Unicode fallback

    func testFuzzyFileMatcherPrecomputedASCIIAndUnicodeAndLimit() {
        var entries: [IndexedFileEntry] = []
        for idx in 1...500 {
            let name = "WorkerService\(idx).swift"
            entries.append(
                IndexedFileEntry(
                    url: tempRoot.appendingPathComponent("src/\(name)"),
                    fileName: name,
                    relativePath: "src/\(name)"
                )
            )
        }
        entries.append(
            IndexedFileEntry(
                url: tempRoot.appendingPathComponent("src/中文ConfigReader.swift"),
                fileName: "中文ConfigReader.swift",
                relativePath: "src/中文ConfigReader.swift"
            )
        )

        let asciiHits = FuzzyFileMatcher.search(query: "WS12", in: entries, limit: 10)
        XCTAssertEqual(asciiHits.count, 10)
        XCTAssertTrue(asciiHits.contains { $0.entry.fileName == "WorkerService12.swift" })

        let unicodeHits = FuzzyFileMatcher.search(query: "中文Config", in: entries, limit: 10)
        XCTAssertEqual(unicodeHits.first?.entry.fileName, "中文ConfigReader.swift")
    }

    // MARK: - 4. LSP LRU eviction, idle sweep & 15s slow-startup hint

    @MainActor
    func testLSPLifecycleCoordinatorLRUEvictionIdleSweepAndSlowStartupHint() async throws {
        let projA = tempRoot.appendingPathComponent("proj-a", isDirectory: true)
        let projB = tempRoot.appendingPathComponent("proj-b", isDirectory: true)
        let projC = tempRoot.appendingPathComponent("proj-c", isDirectory: true)
        for (dir, marker) in [(projA, "pom.xml"), (projB, "go.mod"), (projC, "pyproject.toml")] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: dir.appendingPathComponent(marker).path, contents: Data())
        }

        let detector = JavaProjectDetector()
        let infoA = try detector.detect(at: projA)
        let infoB = try detector.detect(at: projB)
        let infoC = try detector.detect(at: projC)

        let policy = LSPLifecyclePolicy(
            maxResidentLSPs: 2,
            backgroundIdleTimeout: .milliseconds(80),
            slowStartupThreshold: .milliseconds(40)
        )
        let coordinator = MultiProjectSessionCoordinator(lspPolicy: policy)
        let tracker = StubServiceTracker()

        let lifecycle = LSPLifecycleCoordinator(sessionCoordinator: coordinator) { language, onStatus in
            let stub = StubManagedLSPService(language: language, tracker: tracker, onStatus: onStatus)
            return stub
        }

        // Open A -> 1 resident LSP; wait slightly > slowStartupThreshold (40ms) so slow hint triggers
        let resA = coordinator.openOrActivate(project: infoA)
        let sesA = try XCTUnwrap(coordinator.session(for: resA.sessionID))
        _ = lifecycle.ensureStarted(for: .java, in: sesA)
        XCTAssertEqual(coordinator.activeResidentLSPCount, 1)

        try await Task.sleep(for: .milliseconds(70))
        XCTAssertTrue(sesA.isSlowStarting(language: .java))
        let slowBarText = sesA.status(for: .java).displayText(for: .java, isSlowStartup: true)
        XCTAssertTrue(slowBarText.contains("Maven/Gradle"))

        // Open B -> 2 resident LSPs
        let resB = coordinator.openOrActivate(project: infoB)
        let sesB = try XCTUnwrap(coordinator.session(for: resB.sessionID))
        _ = lifecycle.ensureStarted(for: .go, in: sesB)
        XCTAssertEqual(coordinator.activeResidentLSPCount, 2)

        // Open C -> exceeds maxResidentLSPs (2), so oldest inactive A (.java) must be evicted & shut down
        let resC = coordinator.openOrActivate(project: infoC)
        let sesC = try XCTUnwrap(coordinator.session(for: resC.sessionID))
        _ = lifecycle.ensureStarted(for: .python, in: sesC)
        await lifecycle.waitForPendingEvictions()

        XCTAssertEqual(coordinator.activeResidentLSPCount, 2)
        XCTAssertNil(sesA.languageServices[.java])
        XCTAssertEqual(sesA.status(for: .java), .stopped)
        XCTAssertNotNil(sesB.languageServices[.go])
        XCTAssertNotNil(sesC.languageServices[.python])
        let shutdownsAfterLRU = await tracker.shutdownCount(for: .java)
        XCTAssertEqual(shutdownsAfterLRU, 1)

        // Switch back to A -> seamlessly restarts A (.java) and evicts LRU background B (.go)
        _ = coordinator.switchToSession(id: sesA.id)
        lifecycle.restoreSessionLSPsIfNeeded(for: sesA)
        await lifecycle.waitForPendingEvictions()

        XCTAssertNotNil(sesA.languageServices[.java])
        XCTAssertNil(sesB.languageServices[.go])
        XCTAssertNotNil(sesC.languageServices[.python])

        // Wait past backgroundIdleTimeout (80ms) and trigger idle sweep -> C (.python) evicted, active A (.java) kept
        try await Task.sleep(for: .milliseconds(110))
        await lifecycle.runIdleSweepOnce()
        XCTAssertNotNil(sesA.languageServices[.java])
        XCTAssertNil(sesC.languageServices[.python])

        await lifecycle.shutdownAll()
        XCTAssertEqual(coordinator.activeResidentLSPCount, 0)
    }

    // MARK: - 5. Pyright exclusion policy

    func testPyrightConfigurationPolicyExcludesNoiseAndLargeTestDirectory() throws {
        let pyRoot = tempRoot.appendingPathComponent("django-like", isDirectory: true)
        let docsDir = pyRoot.appendingPathComponent("docs", isDirectory: true)
        let testsDir = pyRoot.appendingPathComponent("tests", isDirectory: true)
        let pkgDir = pyRoot.appendingPathComponent("myapp", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: testsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)

        FileManager.default.createFile(atPath: docsDir.appendingPathComponent("conf.py").path, contents: Data())
        FileManager.default.createFile(atPath: pkgDir.appendingPathComponent("__init__.py").path, contents: Data())

        for i in 1...12 {
            FileManager.default.createFile(atPath: testsDir.appendingPathComponent("test_\(i).py").path, contents: Data())
        }

        let excludes = PyrightConfigurationPolicy.excludePatterns(
            for: pyRoot,
            environment: [:],
            largeTestDirectoryFileThreshold: 10
        )
        XCTAssertTrue(excludes.contains("**/__pycache__"))
        XCTAssertTrue(excludes.contains("**/node_modules"))
        XCTAssertTrue(excludes.contains("**/.*"))
        XCTAssertTrue(excludes.contains("docs"))
        XCTAssertTrue(excludes.contains("tests"))

        // Small tests dir (< threshold) should NOT be excluded
        let smallExcludes = PyrightConfigurationPolicy.excludePatterns(
            for: pyRoot,
            environment: [:],
            largeTestDirectoryFileThreshold: 500
        )
        XCTAssertTrue(smallExcludes.contains("docs"))
        XCTAssertFalse(smallExcludes.contains("tests"))
    }

    // MARK: - 6. Legacy CodeViewer -> Codeeee migration & cache fallback

    func testLegacyCompatibilityMigratesPreferencesAndFallsBackToCodeViewerCaches() throws {
        let suiteName = "CodeeeeMigration-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Seed legacy CodeViewer.* keys in UserDefaults
        defaults.set(AppThemeID.oneDarkPro.rawValue, forKey: ThemePreferenceStore.legacyKey)
        defaults.set(false, forKey: CompactMiddlePackagesStore.legacyKey)
        defaults.set(SidebarViewMode.files.rawValue, forKey: SidebarViewModeStore.legacyKey)

        let legacyProject = [RecentProjectEntry(rootPath: "/tmp/demo", name: "demo", buildSystem: .maven)]
        defaults.set(try JSONEncoder().encode(legacyProject), forKey: RecentProjectsStore.legacyKey)

        XCTAssertEqual(ThemePreferenceStore().load(from: defaults), .fixed(.oneDarkPro))
        XCTAssertEqual(CompactMiddlePackagesStore().load(from: defaults), false)
        XCTAssertEqual(SidebarViewModeStore().load(from: defaults), .files)
        XCTAssertEqual(RecentProjectsStore().load(from: defaults).map(\.name), ["demo"])

        // Verify values were written to new Codeeee.* keys
        XCTAssertEqual(defaults.string(forKey: ThemePreferenceStore.defaultKey), AppThemeID.oneDarkPro.rawValue)
        XCTAssertNotNil(defaults.data(forKey: RecentProjectsStore.defaultKey))

        // Verify cache fallback from ~/Library/Caches/CodeViewer/ when Codeeee cache is absent
        let fakeHome = tempRoot.appendingPathComponent("home", isDirectory: true)
        let legacyRG = fakeHome.appendingPathComponent("Library/Caches/CodeViewer/bin/rg")
        try FileManager.default.createDirectory(at: legacyRG.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: legacyRG.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])

        let locatedRG = RipgrepLocator().locate(environment: [:], bundleResourceURL: nil, currentWorkingDirectoryURL: tempRoot, homeDirectoryURL: fakeHome)
        XCTAssertEqual(locatedRG?.standardizedFileURL, legacyRG.standardizedFileURL)

        // Verify JDTLSWorkspaceCache reuses existing legacy workspace cache directory
        let newCacheBase = fakeHome.appendingPathComponent("Library/Caches/Codeeee/jdtls", isDirectory: true)
        let legacyCacheBase = fakeHome.appendingPathComponent("Library/Caches/CodeViewer/jdtls", isDirectory: true)
        let sampleProj = tempRoot.appendingPathComponent("legacy-java", isDirectory: true)
        let cache = JDTLSWorkspaceCache(baseDirectory: newCacheBase, legacyBaseDirectory: legacyCacheBase)
        let legacyWS = legacyCacheBase
            .appendingPathComponent("workspaces", isDirectory: true)
            .appendingPathComponent(JDTLSWorkspaceCache.projectHash(for: sampleProj), isDirectory: true)
        try FileManager.default.createDirectory(at: legacyWS, withIntermediateDirectories: true)
        XCTAssertEqual(cache.workspaceDirectory(for: sampleProj).standardizedFileURL, legacyWS.standardizedFileURL)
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

private actor MockTransportStorage {
    var payloads: [Data] = []
    func append(_ data: Data) { payloads.append(data) }
    func all() -> [Data] { payloads }
}

private final class MockSlowJDTTransport: LSPTransport, @unchecked Sendable {
    let incomingMessages: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let storage = MockTransportStorage()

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

private final class PerfStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [JDTLSServiceStatus] = []
    var hasReachedReady: Bool { lock.withLock { statuses.contains(where: \.isReady) } }
    func record(_ status: JDTLSServiceStatus) { lock.withLock { statuses.append(status) } }
}

private actor StubServiceTracker {
    private var shutdowns: [SupportedLanguageID: Int] = [:]
    func recordShutdown(for language: SupportedLanguageID) {
        shutdowns[language, default: 0] += 1
    }
    func shutdownCount(for language: SupportedLanguageID) -> Int {
        shutdowns[language, default: 0]
    }
}

private actor StubManagedLSPService: LanguageServerProtocol {
    nonisolated let language: SupportedLanguageID
    private let tracker: StubServiceTracker
    private let onStatus: @Sendable (JDTLSServiceStatus) -> Void

    init(
        language: SupportedLanguageID,
        tracker: StubServiceTracker,
        onStatus: @escaping @Sendable (JDTLSServiceStatus) -> Void
    ) {
        self.language = language
        self.tracker = tracker
        self.onStatus = onStatus
    }

    func start(projectRootURL: URL) async {
        onStatus(.indexing(message: "Stub indexing", percentage: nil))
    }

    func shutdown() async {
        await tracker.recordShutdown(for: language)
        onStatus(.stopped)
    }

    func didOpenDocument(uri: String, languageID: String, text: String) async {}
    func didCloseDocument(uri: String) async {}
    func definition(uri: String, line: Int, column: Int) async throws -> [LSPLocation] { [] }
    func implementations(uri: String, line: Int, column: Int) async throws -> [LSPLocation] { [] }
    func superTargets(uri: String, line: Int, column: Int) async throws -> [SupertypeTarget] { [] }
    func references(uri: String, line: Int, column: Int, includeDeclaration: Bool) async throws -> [LSPLocation] { [] }
    func workspaceSymbols(query: String) async throws -> [WorkspaceSymbolItem] { [] }
    func isCursorOnDeclarationIdentifier(uri: String, line: Int, column: Int) async -> Bool { false }
    func classFileContents(uri: String) async throws -> String? { nil }
    func cancelActiveNavigationRequest() async {}
}
