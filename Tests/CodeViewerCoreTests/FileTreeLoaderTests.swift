import Foundation
import XCTest
@testable import CodeViewerCore

final class FileTreeLoaderTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerTreeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testHidesDefaultIgnoredDirectoriesAndFiles() throws {
        for dir in [".git", "target", "build", "node_modules", ".settings", "src"] {
            try FileManager.default.createDirectory(
                at: tempRoot.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".classpath", ".project", ".factorypath", "pom.xml", "README.md"] {
            FileManager.default.createFile(atPath: tempRoot.appendingPathComponent(file).path, contents: Data())
        }

        let entries = try FileTreeLoader().loadChildren(of: tempRoot)
        XCTAssertEqual(entries.map(\.name), ["src", "pom.xml", "README.md"])
        XCTAssertEqual(entries.map(\.isDirectory), [true, false, false])

        // Enabling "Show hidden" reveals build & JDT LS metadata while keeping .DS_Store hidden.
        let unhiddenFilter = FileTreeFilter(ignoredDirectoryNames: [], ignoredFileNames: [".DS_Store"])
        let revealedEntries = try FileTreeLoader(filter: unhiddenFilter).loadChildren(of: tempRoot)
        let revealedNames = Set(revealedEntries.map(\.name))
        XCTAssertTrue(revealedNames.contains(".settings"))
        XCTAssertTrue(revealedNames.contains(".classpath"))
        XCTAssertTrue(revealedNames.contains(".project"))
        XCTAssertTrue(revealedNames.contains(".factorypath"))
        XCTAssertFalse(revealedNames.contains(".DS_Store"))
    }

    @MainActor
    func testLazyLoadingDoesNotReadUnexpandedSubdirectories() throws {
        let srcDir = tempRoot.appendingPathComponent("src/main/java/com/example", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: srcDir.appendingPathComponent("Main.java").path,
            contents: Data("public class Main {}".utf8)
        )

        let root = FileTreeNode(rootURL: tempRoot)
        XCTAssertFalse(root.isLoaded)
        XCTAssertTrue(root.children.isEmpty)

        // Expanding root only loads immediate children (`src`), not deeper folders.
        root.expand()
        XCTAssertTrue(root.isLoaded)
        XCTAssertTrue(root.isExpanded)
        XCTAssertEqual(root.children.map(\.name), ["src"])

        let srcNode = try XCTUnwrap(root.children.first)
        XCTAssertFalse(srcNode.isLoaded)
        XCTAssertFalse(srcNode.isExpanded)
        XCTAssertTrue(srcNode.children.isEmpty)

        // Expanding `src` loads `main`, still lazily leaving `java` unloaded.
        srcNode.expand()
        XCTAssertTrue(srcNode.isLoaded)
        XCTAssertEqual(srcNode.children.map(\.name), ["main"])
        XCTAssertFalse(try XCTUnwrap(srcNode.children.first).isLoaded)
    }

    @MainActor
    func testRevealNodeLazilyExpandsOnlyTargetPath() throws {
        let javaDir = tempRoot.appendingPathComponent("src/main/java", isDirectory: true)
        let testDir = tempRoot.appendingPathComponent("src/test/java", isDirectory: true)
        try FileManager.default.createDirectory(at: javaDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)

        let appFile = javaDir.appendingPathComponent("App.java")
        FileManager.default.createFile(atPath: appFile.path, contents: Data("class App {}".utf8))
        FileManager.default.createFile(
            atPath: testDir.appendingPathComponent("AppTest.java").path,
            contents: Data("class AppTest {}".utf8)
        )

        let root = FileTreeNode(rootURL: tempRoot)
        let revealed = root.revealNode(for: appFile)
        XCTAssertEqual(revealed?.name, "App.java")

        let srcNode = try XCTUnwrap(root.children.first(where: { $0.name == "src" }))
        let testNode = try XCTUnwrap(srcNode.children.first(where: { $0.name == "test" }))
        let mainNode = try XCTUnwrap(srcNode.children.first(where: { $0.name == "main" }))
        XCTAssertTrue(mainNode.isExpanded)
        XCTAssertFalse(testNode.isLoaded)
        XCTAssertFalse(testNode.isExpanded)
    }
}
