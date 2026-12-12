import Foundation
import XCTest
@testable import CodeeeeCore

final class LargeProjectBenchmarkTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeeeeLargeBench-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    @MainActor
    func testLargeMultiModuleJavaProjectBenchmark() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["CODEEEE_RUN_LARGE_BENCH"] == "1" || env["CODEVIEWER_RUN_LARGE_BENCH"] == "1" else {
            throw XCTSkip("Set CODEEEE_RUN_LARGE_BENCH=1 to execute the 1,560+ file multi-module benchmark")
        }

        let locator = JDTLSRuntimeLocator()
        let _ = try locator.locate()
        let rgURL = RipgrepLocator().locate()
        XCTAssertNotNil(rgURL, "Expected vendored ripgrep binary for benchmark")

        let projectDir = tempRoot.appendingPathComponent("mega-enterprise-app", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)

        // Generate 12 modules * 130 classes = 1,560 .java files + cross-module interface/implementations/callers
        let moduleCount = 12
        let classesPerModule = 130
        var classpathEntries: [String] = [
            "    <classpathentry kind=\"con\" path=\"org.eclipse.jdt.launching.JRE_CONTAINER\"/>"
        ]

        let genStart = ContinuousClock.now
        try "target/\nbuild/\n.git/\n".write(
            to: projectDir.appendingPathComponent(".gitignore"),
            atomically: true,
            encoding: .utf8
        )

        var apiContractURL: URL!
        var implURL: URL!
        var callerURL: URL!

        for m in 1...moduleCount {
            let modName = String(format: "module-%02d", m)
            let srcRel = "modules/\(modName)/src"
            let srcDir = projectDir.appendingPathComponent(srcRel, isDirectory: true)
            let pkgDir = srcDir.appendingPathComponent("com/enterprise/mod\(m)", isDirectory: true)
            let targetDir = projectDir.appendingPathComponent("modules/\(modName)/target/classes", isDirectory: true)
            try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            classpathEntries.append("    <classpathentry kind=\"src\" path=\"\(srcRel)\"/>")

            // Put ignored build artifact in target/ to verify filtering
            try "ignored benchmarkToken".write(
                to: targetDir.appendingPathComponent("Ignored.class"),
                atomically: true,
                encoding: .utf8
            )

            for c in 1...classesPerModule {
                let className = String(format: "Module%02dService%03d", m, c)
                let fileURL = pkgDir.appendingPathComponent("\(className).java")
                var code: String

                if m == 1 && c == 1 {
                    let sharedCode = """
                    package com.enterprise.mod1;

                    public interface SharedDispatcher {
                        String dispatchOrder(String orderId, int priority);
                    }
                    """
                    apiContractURL = pkgDir.appendingPathComponent("SharedDispatcher.java")
                    try sharedCode.write(to: apiContractURL, atomically: true, encoding: .utf8)
                    code = """
                    package com.enterprise.mod1;
                    public class \(className) {
                        public int id() { return \(m * 1000 + c); }
                    }
                    """
                } else if (m == 2 || m == 7) && c == 1 {
                    let implName = m == 2 ? "FastDispatcherImpl" : "AuditDispatcherImpl"
                    let actualURL = pkgDir.appendingPathComponent("\(implName).java")
                    code = """
                    package com.enterprise.mod\(m);

                    import com.enterprise.mod1.SharedDispatcher;

                    public class \(implName) implements SharedDispatcher {
                        @Override
                        public String dispatchOrder(String orderId, int priority) {
                            return "\(implName):" + orderId + ":" + priority;
                        }
                    }
                    """
                    try code.write(to: actualURL, atomically: true, encoding: .utf8)
                    if m == 2 { implURL = actualURL }
                    // Also write class c file so total file count stays exact
                    code = """
                    package com.enterprise.mod\(m);
                    public class \(className) {
                        public int id() { return \(m * 1000 + c); }
                    }
                    """
                } else if m == 12 && c == 1 {
                    let gatewayCode = """
                    package com.enterprise.mod12;

                    import com.enterprise.mod1.SharedDispatcher;
                    import com.enterprise.mod2.FastDispatcherImpl;

                    public class CrossModuleGateway {
                        public String handle(String id) {
                            SharedDispatcher dispatcher = new FastDispatcherImpl();
                            return dispatcher.dispatchOrder(id, 1);
                        }
                    }
                    """
                    callerURL = pkgDir.appendingPathComponent("CrossModuleGateway.java")
                    try gatewayCode.write(to: callerURL, atomically: true, encoding: .utf8)
                    code = """
                    package com.enterprise.mod12;
                    public class \(className) {
                        public int id() { return \(m * 1000 + c); }
                    }
                    """
                } else {
                    code = """
                    package com.enterprise.mod\(m);

                    public class \(className) {
                        private final int code = \(m * 1000 + c);
                        public int computeValue(int delta) {
                            // benchmarkToken_\(m)_\(c)
                            return code + delta;
                        }
                    }
                    """
                }
                try code.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }

        let dotProject = """
        <?xml version="1.0" encoding="UTF-8"?>
        <projectDescription>
            <name>mega-enterprise-app</name>
            <natures>
                <nature>org.eclipse.jdt.core.javanature</nature>
            </natures>
        </projectDescription>
        """
        try dotProject.write(to: projectDir.appendingPathComponent(".project"), atomically: true, encoding: .utf8)

        let dotClasspath = """
        <?xml version="1.0" encoding="UTF-8"?>
        <classpath>
        \(classpathEntries.joined(separator: "\n"))
            <classpathentry kind="output" path="bin"/>
        </classpath>
        """
        try dotClasspath.write(to: projectDir.appendingPathComponent(".classpath"), atomically: true, encoding: .utf8)

        let genDuration = genStart.duration(to: .now)

        // 1. Lazy File Tree Expansion Benchmark
        let treeStart = ContinuousClock.now
        let rootNode = FileTreeNode(rootURL: projectDir)
        rootNode.expand()
        let modulesNode = try XCTUnwrap(rootNode.children.first(where: { $0.name == "modules" }))
        modulesNode.expand()
        let mod01Node = try XCTUnwrap(modulesNode.children.first(where: { $0.name == "module-01" }))
        let mod02Node = try XCTUnwrap(modulesNode.children.first(where: { $0.name == "module-02" }))
        mod01Node.expand()
        let treeDuration = treeStart.duration(to: .now)
        XCTAssertTrue(mod01Node.isExpanded)
        XCTAssertFalse(mod02Node.isLoaded, "Unexpanded sibling module must stay lazily unloaded")
        XCTAssertFalse(mod01Node.children.contains(where: { $0.name == "target" }))

        // 2. Background Filename Index + Fuzzy Match Benchmark
        let indexRGStart = ContinuousClock.now
        let indexedEntries = await ProjectFileIndexBuilder.buildIndex(rootURL: projectDir)
        let indexRGDuration = indexRGStart.duration(to: .now)
        XCTAssertGreaterThanOrEqual(indexedEntries.count, 1560)

        let indexSwiftStart = ContinuousClock.now
        let swiftEntries = await ProjectFileIndexBuilder.buildIndex(rootURL: projectDir, forceSwiftFallback: true)
        let indexSwiftDuration = indexSwiftStart.duration(to: .now)
        XCTAssertEqual(swiftEntries.count, indexedEntries.count)

        let fuzzyStart = ContinuousClock.now
        let fuzzyHits = FuzzyFileMatcher.search(query: "FastDisp", in: indexedEntries)
        let fuzzyDuration = fuzzyStart.duration(to: .now)
        XCTAssertEqual(fuzzyHits.first?.entry.fileName, "FastDispatcherImpl.java")

        // 3. ripgrep Global Text Search Benchmark
        let searchService = GlobalTextSearchService()
        let rgSearchStart = ContinuousClock.now
        let rgResult = try await searchService.search(
            query: "benchmarkToken_",
            in: projectDir,
            options: GlobalTextSearchOptions(maxTotalMatches: 2000)
        )
        let rgSearchDuration = rgSearchStart.duration(to: .now)
        XCTAssertTrue(rgResult.usedRipgrep)
        XCTAssertGreaterThan(rgResult.totalMatchCount, 1500)
        XCTAssertFalse(
            rgResult.groups.contains(where: { $0.relativePath.contains("/target/") }),
            "ripgrep must ignore target/ directory"
        )

        // 4. JDT LS Cold Import vs Warm Cache Restart + Cross-module Navigation + Cancellation + RSS
        let cache = JDTLSWorkspaceCache(baseDirectory: tempRoot.appendingPathComponent("jdt-bench-cache", isDirectory: true))
        let coldStatus = BenchStatusRecorder()
        let coldService = JDTLSService(
            workspaceCache: cache,
            runtimeLocator: locator,
            onStatusChange: { coldStatus.record($0) }
        )

        let coldStart = ContinuousClock.now
        await coldService.start(projectRootURL: projectDir)
        try await waitUntilReady(coldStatus, timeoutSeconds: 60)
        let coldDuration = coldStart.duration(to: .now)

        let coldRSSMB = sampleRSSMegabytes(pid: await coldService.serverProcessIdentifier())

        // Cross-module queries
        let apiURI = apiContractURL.standardizedFileURL.absoluteString
        let implURI = implURL.standardizedFileURL.absoluteString
        let callerURI = callerURL.standardizedFileURL.absoluteString
        try await coldService.didOpenDocument(uri: apiURI, languageID: "java", text: String(contentsOf: apiContractURL, encoding: .utf8))
        try await coldService.didOpenDocument(uri: implURI, languageID: "java", text: String(contentsOf: implURL, encoding: .utf8))
        try await coldService.didOpenDocument(uri: callerURI, languageID: "java", text: String(contentsOf: callerURL, encoding: .utf8))

        let implStart = ContinuousClock.now
        let impls = try await coldService.implementations(uri: apiURI, line: 4, column: 15)
        let implDuration = implStart.duration(to: .now)
        XCTAssertEqual(Set(impls.compactMap { URL(string: $0.uri)?.lastPathComponent }), ["FastDispatcherImpl.java", "AuditDispatcherImpl.java"])

        let superStart = ContinuousClock.now
        let supers = try await coldService.superTargets(uri: implURI, line: 7, column: 20)
        let superDuration = superStart.duration(to: .now)
        XCTAssertEqual(URL(string: supers.first?.location.uri ?? "")?.lastPathComponent, "SharedDispatcher.java")

        let refStart = ContinuousClock.now
        let refs = try await coldService.references(uri: apiURI, line: 4, column: 15, includeDeclaration: false)
        let refDuration = refStart.duration(to: .now)
        XCTAssertTrue(refs.contains(where: { URL(string: $0.uri)?.lastPathComponent == "CrossModuleGateway.java" }))

        let symStart = ContinuousClock.now
        let syms = try await coldService.workspaceSymbols(query: "SharedDispatcher")
        let symDuration = symStart.duration(to: .now)
        print("BENCH_WORKSPACE_SYMBOLS:", syms.map { "\($0.name)@\($0.displayPath)" })
        XCTAssertTrue(
            syms.contains(where: { $0.name.contains("SharedDispatcher") }),
            "Expected SharedDispatcher in workspace symbols: \(syms)"
        )

        // Rapid cancellation test: launch 5 concurrent definition requests; only the last should win
        var cancelledCount = 0
        var rapidTasks: [Task<[LSPLocation], Error>] = []
        for idx in 1...5 {
            rapidTasks.append(Task {
                try await coldService.definition(uri: callerURI, line: 9, column: 27 + (idx % 2))
            })
            try await Task.sleep(for: .milliseconds(2))
        }
        for (idx, task) in rapidTasks.enumerated() {
            do {
                let locs = try await task.value
                if idx == rapidTasks.count - 1 {
                    XCTAssertFalse(locs.isEmpty)
                }
            } catch is CancellationError {
                cancelledCount += 1
            }
        }
        XCTAssertGreaterThanOrEqual(cancelledCount, 1)

        await coldService.shutdown()

        // Warm restart reusing the exact same project cache folder
        let warmStatus = BenchStatusRecorder()
        let warmService = JDTLSService(
            workspaceCache: cache,
            runtimeLocator: locator,
            onStatusChange: { warmStatus.record($0) }
        )
        let warmStart = ContinuousClock.now
        await warmService.start(projectRootURL: projectDir)
        try await waitUntilReady(warmStatus, timeoutSeconds: 60)
        let warmDuration = warmStart.duration(to: .now)
        try await warmService.didOpenDocument(uri: apiURI, languageID: "java", text: String(contentsOf: apiContractURL, encoding: .utf8))
        let warmImplStart = ContinuousClock.now
        let warmImpls = try await warmService.implementations(uri: apiURI, line: 4, column: 15)
        let warmImplDuration = warmImplStart.duration(to: .now)
        XCTAssertEqual(warmImpls.count, 2)
        let warmRSSMB = sampleRSSMegabytes(pid: await warmService.serverProcessIdentifier())
        await warmService.shutdown()

        print("""
        === LARGE PROJECT BENCHMARK REPORT ===
        Modules: \(moduleCount), Indexed Files: \(indexedEntries.count), Fixture Gen: \(format(genDuration))
        Lazy Tree Expand (root+modules+1 mod): \(format(treeDuration))
        File Index (ripgrep --files): \(format(indexRGDuration)) | (Swift fallback): \(format(indexSwiftDuration))
        Fuzzy File Search ("FastDisp"): \(format(fuzzyDuration))
        ripgrep Global Text Search (\(rgResult.totalMatchCount) matches): \(format(rgSearchDuration))
        JDT LS Cold Import & Index: \(format(coldDuration)) + First Impl Query: \(format(implDuration)) (RSS: \(String(format: "%.1f", coldRSSMB)) MB)
        JDT LS Warm Restart (cached): \(format(warmDuration)) + Cached Impl Query: \(format(warmImplDuration)) (RSS: \(String(format: "%.1f", warmRSSMB)) MB)
        Cross-Module Supertype Query: \(format(superDuration))
        Cross-Module References Query: \(format(refDuration))
        Workspace Symbol Query: \(format(symDuration))
        Rapid Cancellation Count (of 4 superseded): \(cancelledCount)
        ======================================
        """)
    }

    @MainActor
    private func waitUntilReady(_ recorder: BenchStatusRecorder, timeoutSeconds: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if recorder.isReady { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Timed out waiting for JDT LS ready. History: \(recorder.history)")
    }

    private func sampleRSSMegabytes(pid: Int32?) -> Double {
        guard let pid else { return 0 }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-o", "rss=", "-p", "\(pid)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try? proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let kb = Double(raw) ?? 0
        return kb / 1024.0
    }

    private func format(_ duration: Duration) -> String {
        let ms = Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        return String(format: "%.1f ms", ms)
    }
}

private final class BenchStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    var history: [JDTLSServiceStatus] = []
    var isReady: Bool {
        lock.withLock { history.contains(where: \.isReady) }
    }
    func record(_ status: JDTLSServiceStatus) {
        lock.withLock { history.append(status) }
    }
}
