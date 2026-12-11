import Foundation
import XCTest
@testable import CodeViewerCore

final class JDTIntegrationLiveTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerLiveJDT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testRealJDTLSDefinitionAndDependencyClassFileContents() async throws {
        let locator = JDTLSRuntimeLocator()
        let runtime: JDTLSRuntimeConfiguration
        do {
            runtime = try locator.locate()
        } catch {
            throw XCTSkip("Skipping live JDT LS test: \(error.localizedDescription)")
        }

        // 1. Build an external dependency JAR (class-only) + separate -sources.jar
        let extSrcDir = tempRoot.appendingPathComponent("ext-src", isDirectory: true)
        let extClassesDir = tempRoot.appendingPathComponent("ext-classes", isDirectory: true)
        let extPkgDir = extSrcDir.appendingPathComponent("com/example/ext", isDirectory: true)
        try FileManager.default.createDirectory(at: extPkgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: extClassesDir, withIntermediateDirectories: true)

        let greeterSource = """
        package com.example.ext;

        public class Greeter {
            public static String hello(String target) {
                return "Hello, " + target;
            }
        }
        """
        let greeterJavaURL = extPkgDir.appendingPathComponent("Greeter.java")
        try greeterSource.write(to: greeterJavaURL, atomically: true, encoding: .utf8)

        let jdkBinDir = runtime.javaExecutableURL.deletingLastPathComponent()
        let javacURL = jdkBinDir.appendingPathComponent("javac")
        let jarURL = jdkBinDir.appendingPathComponent("jar")

        try runTool(javacURL, args: ["-d", extClassesDir.path, greeterJavaURL.path])

        let projectDir = tempRoot.appendingPathComponent("sample-project", isDirectory: true)
        let libDir = projectDir.appendingPathComponent("lib", isDirectory: true)
        let srcPkgDir = projectDir.appendingPathComponent("src/com/example/app", isDirectory: true)
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: srcPkgDir, withIntermediateDirectories: true)

        let extJarURL = libDir.appendingPathComponent("ext-lib.jar")
        try runTool(jarURL, args: ["cf", extJarURL.path, "-C", extClassesDir.path, "."])

        let extSourcesJarURL = tempRoot.appendingPathComponent("ext-lib-sources.jar")
        try runTool(jarURL, args: ["cf", extSourcesJarURL.path, "-C", extSrcDir.path, "."])

        // 2. Create a minimal Java project with .project and .classpath referencing src + lib/ext-lib.jar
        let dotProject = """
        <?xml version="1.0" encoding="UTF-8"?>
        <projectDescription>
            <name>sample-project</name>
            <natures>
                <nature>org.eclipse.jdt.core.javanature</nature>
            </natures>
        </projectDescription>
        """
        try dotProject.write(to: projectDir.appendingPathComponent(".project"), atomically: true, encoding: .utf8)

        let dotClasspath = """
        <?xml version="1.0" encoding="UTF-8"?>
        <classpath>
            <classpathentry kind="src" path="src"/>
            <classpathentry kind="con" path="org.eclipse.jdt.launching.JRE_CONTAINER"/>
            <classpathentry kind="lib" path="lib/ext-lib.jar"/>
            <classpathentry kind="output" path="bin"/>
        </classpath>
        """
        try dotClasspath.write(to: projectDir.appendingPathComponent(".classpath"), atomically: true, encoding: .utf8)

        let serviceSource = """
        package com.example.app;

        public class LocalService {
            public String compute() {
                return "ok";
            }
        }
        """
        let serviceURL = srcPkgDir.appendingPathComponent("LocalService.java")
        try serviceSource.write(to: serviceURL, atomically: true, encoding: .utf8)

        let appSource = """
        package com.example.app;

        import java.util.List;
        import com.example.ext.Greeter;

        public class App {
            public void run() {
                LocalService svc = new LocalService();
                String a = svc.compute();
                String b = Greeter.hello(a);
                List<String> items = List.of(b);
                System.out.println(items.size());
            }
        }
        """
        let appURL = srcPkgDir.appendingPathComponent("App.java")
        try appSource.write(to: appURL, atomically: true, encoding: .utf8)

        // 3. Start JDTLSService with an isolated temp cache
        let cache = JDTLSWorkspaceCache(baseDirectory: tempRoot.appendingPathComponent("jdt-cache", isDirectory: true))
        let statusBox = StatusRecorder()
        let service = JDTLSService(
            workspaceCache: cache,
            runtimeLocator: locator,
            onStatusChange: { status in
                statusBox.record(status)
            }
        )

        await service.start(projectRootURL: projectDir)

        // Wait up to 30s for JDT LS Ready status
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if statusBox.isReady { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertTrue(statusBox.isReady, "JDT LS did not reach ready state. Status history: \(statusBox.history)")

        let appURI = appURL.standardizedFileURL.absoluteString
        await service.didOpenDocument(uri: appURI, languageID: "java", text: appSource)

        // 4. Local file definition: `compute()` on line 9, col 25 -> LocalService.java line 4
        let localLocations = try await service.definition(uri: appURI, line: 9, column: 25)
        XCTAssertFalse(localLocations.isEmpty, "Expected local definition for svc.compute()")
        XCTAssertEqual(
            URL(string: localLocations[0].uri)?.standardizedFileURL.path,
            serviceURL.standardizedFileURL.path
        )
        XCTAssertEqual(localLocations[0].range.start.oneBasedLine, 4)

        // 5. JDK dependency definition: `List` on line 11, col 10 -> jdt:// java.util.List
        let jdkLocations = try await service.definition(uri: appURI, line: 11, column: 10)
        XCTAssertFalse(jdkLocations.isEmpty, "Expected JDK jdt:// definition for List")
        let jdkURI = jdkLocations[0].uri
        XCTAssertTrue(JDTURIParser.isJDTURI(jdkURI), "Expected jdt:// URI, got: \(jdkURI)")
        let jdkContents = try await service.classFileContents(uri: jdkURI)
        XCTAssertNotNil(jdkContents)
        XCTAssertTrue(jdkContents?.contains("interface List") == true)

        // 6. External JAR without sources: `hello` on line 10, col 29 -> jdt:// ext-lib.jar Greeter
        let extLocations = try await service.definition(uri: appURI, line: 10, column: 29)
        XCTAssertFalse(extLocations.isEmpty, "Expected jdt:// definition for Greeter.hello")
        let extURI = extLocations[0].uri
        XCTAssertTrue(JDTURIParser.isJDTURI(extURI), "Expected jdt:// URI, got: \(extURI)")

        let extContents = try await service.classFileContents(uri: extURI)
        XCTAssertNotNil(extContents)
        let extText = try XCTUnwrap(extContents)
        print("LIVE_JDT_EXT_URI:", extURI)
        print("LIVE_JDT_EXT_CONTENTS_HEADER:", String(extText.prefix(240)))
        XCTAssertTrue(extText.contains("Greeter"))
        XCTAssertTrue(DecompiledContentDetector.isDecompiled(extText), "Expected decompiled marker in: \(extText.prefix(240))")

        // Verify Attach Sources extraction for that exact jdt:// URI
        let parsedExt = try XCTUnwrap(JDTURIParser.parse(extURI))
        let attachedSource = try SourcesJarReader.extractSource(from: extSourcesJarURL, for: parsedExt)
        XCTAssertEqual(attachedSource, greeterSource)

        // 7. Navigate from inside the jdt:// dependency document (`String` on Greeter)
        await service.didOpenDocument(uri: extURI, languageID: "java", text: extText)
        if let lineIdx = extText.components(separatedBy: .newlines).firstIndex(where: { $0.contains("String") }),
           let colRange = extText.components(separatedBy: .newlines)[lineIdx].range(of: "String") {
            let lineNum = lineIdx + 1
            let colNum = extText.components(separatedBy: .newlines)[lineIdx].distance(
                from: extText.components(separatedBy: .newlines)[lineIdx].startIndex,
                to: colRange.lowerBound
            ) + 1
            let nestedDefs = try await service.definition(uri: extURI, line: lineNum, column: colNum)
            XCTAssertFalse(nestedDefs.isEmpty, "Expected nested definition inside jdt:// dependency tab")
            XCTAssertTrue(JDTURIParser.isJDTURI(nestedDefs[0].uri))
        }

        await service.shutdown()
    }

    private func runTool(_ executable: URL, args: [String]) throws {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let err = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            XCTFail("\(executable.lastPathComponent) failed: \(err)")
        }
    }
}

private final class StatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    var history: [JDTLSServiceStatus] = []
    var isReady: Bool {
        lock.withLock {
            history.contains(where: \.isReady)
        }
    }

    func record(_ status: JDTLSServiceStatus) {
        lock.withLock {
            history.append(status)
        }
    }
}
