import Foundation
import XCTest
@testable import CodeViewerCore

final class Phase5SearchTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerSearchTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testFuzzyFileMatcherScoresCamelCaseAndSubstringMatches() {
        let entries = [
            IndexedFileEntry(
                url: tempRoot.appendingPathComponent("src/JDTLSService.java"),
                fileName: "JDTLSService.java",
                relativePath: "src/JDTLSService.java"
            ),
            IndexedFileEntry(
                url: tempRoot.appendingPathComponent("src/CardPayment.java"),
                fileName: "CardPayment.java",
                relativePath: "src/CardPayment.java"
            ),
            IndexedFileEntry(
                url: tempRoot.appendingPathComponent("src/JsonLoader.java"),
                fileName: "JsonLoader.java",
                relativePath: "src/JsonLoader.java"
            )
        ]

        let jls = FuzzyFileMatcher.search(query: "JLS", in: entries)
        XCTAssertEqual(jls.first?.entry.fileName, "JDTLSService.java")

        let card = FuzzyFileMatcher.search(query: "CardPay", in: entries)
        XCTAssertEqual(card.first?.entry.fileName, "CardPayment.java")
    }

    func testGitIgnoreMatcherFiltersIgnoredFilesAndDirectories() {
        let matcher = GitIgnoreMatcher(gitIgnoreContents: """
        # comment
        *.log
        out/
        secrets/*.txt
        """)

        XCTAssertTrue(matcher.isIgnored(relativePath: "app.log", name: "app.log", isDirectory: false))
        XCTAssertTrue(matcher.isIgnored(relativePath: "out", name: "out", isDirectory: true))
        XCTAssertFalse(matcher.isIgnored(relativePath: "out", name: "out", isDirectory: false))
        XCTAssertTrue(matcher.isIgnored(relativePath: "secrets/key.txt", name: "key.txt", isDirectory: false))
        XCTAssertFalse(matcher.isIgnored(relativePath: "src/App.java", name: "App.java", isDirectory: false))
    }

    func testRipgrepAndSwiftFallbackRespectGitIgnoreAndGroupMatches() async throws {
        let srcDir = tempRoot.appendingPathComponent("src", isDirectory: true)
        let ignoredDir = tempRoot.appendingPathComponent("ignored-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: ignoredDir, withIntermediateDirectories: true)

        try "ignored-dir/\n*.generated.java\n".write(
            to: tempRoot.appendingPathComponent(".gitignore"),
            atomically: true,
            encoding: .utf8
        )
        try "public class OrderRepo {\n    String needleToken = \"findMe\";\n}\n".write(
            to: srcDir.appendingPathComponent("OrderRepo.java"),
            atomically: true,
            encoding: .utf8
        )
        try "public class Ignored {\n    String needleToken = \"findMe\";\n}\n".write(
            to: ignoredDir.appendingPathComponent("Ignored.java"),
            atomically: true,
            encoding: .utf8
        )
        try "public class Gen {\n    String needleToken = \"findMe\";\n}\n".write(
            to: srcDir.appendingPathComponent("Gen.generated.java"),
            atomically: true,
            encoding: .utf8
        )
        try "compiled needleToken class".write(
            to: srcDir.appendingPathComponent("OrderRepo.class"),
            atomically: true,
            encoding: .utf8
        )

        let indexedSwift = ProjectFileIndexBuilder.enumerateFilesWithSwift(rootURL: tempRoot)
        XCTAssertFalse(indexedSwift.contains { $0.fileName == "OrderRepo.class" })
        if let rgURL = RipgrepLocator().locate(),
           let indexedRG = ProjectFileIndexBuilder.enumerateFilesWithRipgrep(rgURL: rgURL, rootURL: tempRoot) {
            XCTAssertFalse(indexedRG.contains { $0.fileName == "OrderRepo.class" })
        }

        let service = GlobalTextSearchService()

        // Test Swift fallback
        let swiftResult = try await service.search(query: "needleToken", in: tempRoot, forceSwiftFallback: true)
        XCTAssertFalse(swiftResult.usedRipgrep)
        XCTAssertEqual(swiftResult.groups.count, 1)
        XCTAssertEqual(swiftResult.groups[0].fileName, "OrderRepo.java")
        XCTAssertEqual(swiftResult.groups[0].matches[0].lineNumber, 2)

        // Test real ripgrep if located on machine
        if RipgrepLocator().locate() != nil {
            let rgResult = try await service.search(query: "needleToken", in: tempRoot, forceSwiftFallback: false)
            XCTAssertTrue(rgResult.usedRipgrep)
            XCTAssertEqual(rgResult.groups.count, 1)
            XCTAssertEqual(rgResult.groups[0].fileName, "OrderRepo.java")
            XCTAssertEqual(rgResult.groups[0].matches[0].lineNumber, 2)
        }
    }

    func testRipgrepLocatorFindsCustomOverridePath() throws {
        let binDir = tempRoot.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let fakeRG = binDir.appendingPathComponent("rg")
        FileManager.default.createFile(
            atPath: fakeRG.path,
            contents: Data("#!/bin/sh\n".utf8),
            attributes: [.posixPermissions: 0o755]
        )

        let located = RipgrepLocator().locate(
            environment: ["CODEVIEWER_RG_PATH": fakeRG.path],
            bundleResourceURL: nil
        )
        XCTAssertEqual(located?.standardizedFileURL, fakeRG.standardizedFileURL)
    }

    func testWorkspaceSymbolDecodesJDTLSEntries() throws {
        let json = """
        [
          {
            "name": "ArrayList",
            "kind": 5,
            "containerName": "java.util",
            "location": {
              "uri": "jdt://contents/java.base/java.util/ArrayList.class",
              "range": {
                "start": { "line": 100, "character": 13 },
                "end": { "line": 100, "character": 22 }
              }
            }
          }
        ]
        """
        let decoded = try JSONDecoder().decode([LSPWorkspaceSymbolEntry].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].name, "ArrayList")
        XCTAssertTrue(JDTURIParser.isJDTURI(decoded[0].location.uri))
    }
}
