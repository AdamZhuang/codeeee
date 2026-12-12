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
        for file in [".DS_Store", ".classpath", ".project", ".factorypath", "Tool.class", "Inner.CLASS", "pom.xml", "README.md"] {
            FileManager.default.createFile(atPath: tempRoot.appendingPathComponent(file).path, contents: Data())
        }

        let entries = try FileTreeLoader().loadChildren(of: tempRoot)
        XCTAssertEqual(entries.map(\.name), ["src", "pom.xml", "README.md"])
        XCTAssertEqual(entries.map(\.isDirectory), [true, false, false])

        // Enabling "Show hidden" reveals build metadata, JDT LS files, and *.class while keeping .DS_Store hidden.
        let unhiddenFilter = FileTreeFilter(
            ignoredDirectoryNames: [],
            ignoredFileNames: [".DS_Store"],
            ignoredFileExtensions: []
        )
        let revealedEntries = try FileTreeLoader(filter: unhiddenFilter).loadChildren(of: tempRoot)
        let revealedNames = Set(revealedEntries.map(\.name))
        XCTAssertTrue(revealedNames.contains(".settings"))
        XCTAssertTrue(revealedNames.contains(".classpath"))
        XCTAssertTrue(revealedNames.contains(".project"))
        XCTAssertTrue(revealedNames.contains(".factorypath"))
        XCTAssertTrue(revealedNames.contains("Tool.class"))
        XCTAssertTrue(revealedNames.contains("Inner.CLASS"))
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

    @MainActor
    func testCompactMiddlePackagesFoldsSourceRootAndPackageChains() throws {
        let pkgDir = tempRoot.appendingPathComponent("src/main/java/org/example/agent", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: pkgDir.appendingPathComponent("Config.java").path,
            contents: Data("public class Config {}".utf8)
        )
        // Add a hidden `.class` file inside intermediate `org/example` to ensure filtering happens before compaction.
        let intermediateDir = tempRoot.appendingPathComponent("src/main/java/org/example", isDirectory: true)
        FileManager.default.createFile(
            atPath: intermediateDir.appendingPathComponent("Helper.class").path,
            contents: Data([0xCA, 0xFE, 0xBA, 0xBE])
        )

        let root = FileTreeNode(rootURL: tempRoot, compactMiddlePackages: true)
        root.expand()
        XCTAssertEqual(root.children.map(\.name), ["src/main/java"])
        let sourceRoot = try XCTUnwrap(root.children.first)
        XCTAssertTrue(sourceRoot.isCompacted)
        XCTAssertFalse(sourceRoot.isPackageCompacted)
        XCTAssertEqual(sourceRoot.url, tempRoot.appendingPathComponent("src/main/java").standardizedFileURL)
        XCTAssertFalse(sourceRoot.isLoaded)

        sourceRoot.expand()
        XCTAssertEqual(sourceRoot.children.map(\.name), ["org.example.agent"])
        let pkgNode = try XCTUnwrap(sourceRoot.children.first)
        XCTAssertTrue(pkgNode.isCompacted)
        XCTAssertTrue(pkgNode.isPackageCompacted)
        XCTAssertEqual(pkgNode.url, pkgDir.standardizedFileURL)
        XCTAssertEqual(pkgNode.representedURLs.count, 3)

        pkgNode.expand()
        XCTAssertEqual(pkgNode.children.map(\.name), ["Config.java"])
    }

    @MainActor
    func testCompactMiddlePackagesFoldsGenericChainAndRespectsSiblingFilesAndEmptyDirs() throws {
        // 1. Generic chain a/b/c -> a.b.c
        let abcDir = tempRoot.appendingPathComponent("a/b/c", isDirectory: true)
        try FileManager.default.createDirectory(at: abcDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: abcDir.appendingPathComponent("Hello.java").path, contents: Data())

        // 2. Directory with sibling file: parentWithFile/sub/Leaf.java should NOT fold `parentWithFile` with `sub`
        let subDir = tempRoot.appendingPathComponent("parentWithFile/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("parentWithFile/README.md").path, contents: Data())
        FileManager.default.createFile(atPath: subDir.appendingPathComponent("Leaf.java").path, contents: Data())

        // 3. Empty leaf & single empty dir
        try FileManager.default.createDirectory(at: tempRoot.appendingPathComponent("emptySingle", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempRoot.appendingPathComponent("emptyA/emptyB", isDirectory: true), withIntermediateDirectories: true)

        let root = FileTreeNode(rootURL: tempRoot, compactMiddlePackages: true)
        root.expand()
        let names = root.children.map(\.name)
        XCTAssertEqual(Set(names), Set(["a.b.c", "emptyA.emptyB", "emptySingle", "parentWithFile"]))

        let withFile = try XCTUnwrap(root.children.first(where: { $0.name == "parentWithFile" }))
        XCTAssertFalse(withFile.isCompacted)
        withFile.expand()
        XCTAssertEqual(withFile.children.map(\.name), ["sub", "README.md"])

        let emptySingle = try XCTUnwrap(root.children.first(where: { $0.name == "emptySingle" }))
        XCTAssertFalse(emptySingle.isCompacted)

        // Turning off Compact Middle Packages restores level-by-level traversal.
        let uncompacted = FileTreeNode(rootURL: tempRoot, compactMiddlePackages: false)
        uncompacted.expand()
        XCTAssertTrue(uncompacted.children.contains(where: { $0.name == "a" && !$0.isCompacted }))
    }

    func testCompactMiddlePackagesProtectsDepthAndSymlinkCyclesAndPersistsPreference() throws {
        // 40-level nested chain stops at maxCompactionDepth (32)
        var deepURL = tempRoot!
        for i in 1...40 {
            deepURL = deepURL.appendingPathComponent("d\(i)", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: deepURL, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: deepURL.appendingPathComponent("End.java").path, contents: Data())

        let loader = FileTreeLoader(compactMiddlePackages: true)
        let firstLevel = try loader.loadChildren(of: tempRoot)
        let deepEntry = try XCTUnwrap(firstLevel.first)
        XCTAssertEqual(deepEntry.representedURLs.count, FileTreeLoader.maxCompactionDepth)
        let nextLevel = try loader.loadChildren(of: deepEntry.url)
        XCTAssertEqual(nextLevel.first?.representedURLs.count, 40 - FileTreeLoader.maxCompactionDepth)

        // Symlink loop protection: loopRoot/sub/back -> loopRoot
        let loopRoot = tempRoot.appendingPathComponent("loopCase/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: loopRoot, withIntermediateDirectories: true)
        let loopLink = loopRoot.appendingPathComponent("back")
        try FileManager.default.createSymbolicLink(
            at: loopLink,
            withDestinationURL: tempRoot.appendingPathComponent("loopCase", isDirectory: true)
        )
        let loopChildren = try loader.loadChildren(of: tempRoot.appendingPathComponent("loopCase", isDirectory: true))
        XCTAssertEqual(loopChildren.count, 1)
        XCTAssertEqual(loopChildren[0].representedURLs.count, 1)

        // CompactMiddlePackagesStore defaults to true and persists false/true
        let suiteName = "CompactStore-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CompactMiddlePackagesStore(key: "test.compact")
        XCTAssertTrue(store.load(from: defaults))
        store.save(false, to: defaults)
        XCTAssertFalse(store.load(from: defaults))
    }

    @MainActor
    func testRevealNodePenetratesCompactedPackagesAndPreservesExpandedStateAcrossReloads() throws {
        let pkgDir = tempRoot.appendingPathComponent("src/main/java/org/example/agent/config", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        let targetFile = pkgDir.appendingPathComponent("AgentConfig.java")
        FileManager.default.createFile(atPath: targetFile.path, contents: Data("class AgentConfig {}".utf8))

        let compactedRoot = FileTreeNode(rootURL: tempRoot, compactMiddlePackages: true)
        let revealedFile = compactedRoot.revealNode(for: targetFile)
        XCTAssertEqual(revealedFile?.url, targetFile.standardizedFileURL)

        let srcNode = try XCTUnwrap(compactedRoot.children.first)
        XCTAssertEqual(srcNode.name, "src/main/java")
        XCTAssertTrue(srcNode.isExpanded)

        let pkgNode = try XCTUnwrap(srcNode.children.first)
        XCTAssertEqual(pkgNode.name, "org.example.agent.config")
        XCTAssertTrue(pkgNode.isExpanded)

        // Revealing an intermediate folder URL resolves to the compacted node owning it.
        let intermediateDir = tempRoot.appendingPathComponent("src/main/java/org/example", isDirectory: true)
        XCTAssertEqual(compactedRoot.revealNode(for: intermediateDir)?.url, pkgNode.url)

        // Collect expanded URLs and restore into uncompacted tree.
        let expanded = compactedRoot.collectExpandedURLs()
        let uncompactedRoot = FileTreeNode(rootURL: tempRoot, compactMiddlePackages: false)
        uncompactedRoot.expand()
        uncompactedRoot.restoreExpandedURLs(expanded)
        let restoredFile = uncompactedRoot.revealNode(for: targetFile)
        XCTAssertEqual(restoredFile?.url, targetFile.standardizedFileURL)
    }

    func testSidebarViewModeDefaultsToProjectAndPersists() throws {
        let suiteName = "SidebarViewMode-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SidebarViewModeStore(key: "test.sidebarViewMode")
        XCTAssertEqual(store.load(from: defaults), .project)

        store.save(.files, to: defaults)
        XCTAssertEqual(store.load(from: defaults), .files)

        store.save(.project, to: defaults)
        XCTAssertEqual(store.load(from: defaults), .project)
    }

    func testProjectTreeFilterPolicyAdaptsToJavaNodeGoAndMixedProjectsAndKeepsConfigDotfiles() throws {
        // 1. Java-only project (.java / pom.xml)
        let javaRoot = tempRoot.appendingPathComponent("java-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: javaRoot, withIntermediateDirectories: true)
        for dir in [".git", "target", "build", ".gradle", ".settings", ".idea", ".vscode", ".claude", ".mvn", ".github", "src"] {
            try FileManager.default.createDirectory(
                at: javaRoot.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".classpath", ".project", ".factorypath", ".gitignore", "pom.xml", "App.class"] {
            FileManager.default.createFile(atPath: javaRoot.appendingPathComponent(file).path, contents: Data())
        }

        let javaFilter = ProjectTreeFilterPolicy.filter(for: .project, at: javaRoot)
        let javaEntries = try FileTreeLoader(filter: javaFilter).loadChildren(of: javaRoot)
        let javaNames = Set(javaEntries.map(\.name))
        XCTAssertEqual(javaNames, Set([".idea", ".vscode", ".claude", ".mvn", ".github", ".gitignore", "src", "pom.xml"]))

        // 2. Node-only project (package.json)
        let nodeRoot = tempRoot.appendingPathComponent("node-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: nodeRoot, withIntermediateDirectories: true)
        for dir in [".git", "node_modules", "dist", ".next", ".nuxt", ".vscode", ".github", "src"] {
            try FileManager.default.createDirectory(
                at: nodeRoot.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".gitignore", "package.json"] {
            FileManager.default.createFile(atPath: nodeRoot.appendingPathComponent(file).path, contents: Data())
        }

        let nodeFilter = ProjectTreeFilterPolicy.filter(for: .project, at: nodeRoot)
        let nodeEntries = try FileTreeLoader(filter: nodeFilter).loadChildren(of: nodeRoot)
        XCTAssertEqual(Set(nodeEntries.map(\.name)), Set([".vscode", ".github", ".gitignore", "src", "package.json"]))

        // 3. Go-only project (go.mod)
        let goRoot = tempRoot.appendingPathComponent("go-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: goRoot, withIntermediateDirectories: true)
        for dir in [".git", "vendor", ".vscode", ".claude", "cmd"] {
            try FileManager.default.createDirectory(
                at: goRoot.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".gitignore", "go.mod"] {
            FileManager.default.createFile(atPath: goRoot.appendingPathComponent(file).path, contents: Data())
        }

        let goFilter = ProjectTreeFilterPolicy.filter(for: .project, at: goRoot)
        let goEntries = try FileTreeLoader(filter: goFilter).loadChildren(of: goRoot)
        XCTAssertEqual(Set(goEntries.map(\.name)), Set([".vscode", ".claude", ".gitignore", "cmd", "go.mod"]))

        // 4. Mixed Java + Node + Go project hides union of all ecosystem outputs while keeping dotfiles
        let mixedRoot = tempRoot.appendingPathComponent("mixed-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: mixedRoot, withIntermediateDirectories: true)
        for dir in [".git", "target", "build", ".gradle", ".settings", "node_modules", "dist", ".next", ".nuxt", "vendor", ".idea", ".vscode", ".claude", "src"] {
            try FileManager.default.createDirectory(
                at: mixedRoot.appendingPathComponent(dir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        for file in [".DS_Store", ".classpath", ".project", ".factorypath", ".gitignore", "pom.xml", "package.json", "go.mod", "Main.class"] {
            FileManager.default.createFile(atPath: mixedRoot.appendingPathComponent(file).path, contents: Data())
        }

        let mixedFilter = ProjectTreeFilterPolicy.filter(for: .project, at: mixedRoot)
        let mixedEntries = try FileTreeLoader(filter: mixedFilter).loadChildren(of: mixedRoot)
        XCTAssertEqual(
            Set(mixedEntries.map(\.name)),
            Set([".idea", ".vscode", ".claude", ".gitignore", "src", "pom.xml", "package.json", "go.mod"])
        )

        // 5. Plain Java folder (detected via .java source file without pom.xml/gradle)
        let plainJavaRoot = tempRoot.appendingPathComponent("plain-java", isDirectory: true)
        try FileManager.default.createDirectory(at: plainJavaRoot.appendingPathComponent("src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: plainJavaRoot.appendingPathComponent("build"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: plainJavaRoot.appendingPathComponent(".vscode"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: plainJavaRoot.appendingPathComponent("src/Main.java").path, contents: Data())
        FileManager.default.createFile(atPath: plainJavaRoot.appendingPathComponent("Main.class").path, contents: Data())
        let plainJavaEntries = try FileTreeLoader(
            filter: ProjectTreeFilterPolicy.filter(for: .project, at: plainJavaRoot)
        ).loadChildren(of: plainJavaRoot)
        XCTAssertEqual(Set(plainJavaEntries.map(\.name)), Set([".vscode", "src"]))
    }

    @MainActor
    func testFilesViewShowsAllDiskDirectoriesAndFilesUncompactedExceptDSStore() throws {
        let pkgDir = tempRoot.appendingPathComponent("src/main/java/org/example/app", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempRoot.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempRoot.appendingPathComponent("target"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent(".DS_Store").path, contents: Data())
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("pom.xml").path, contents: Data())
        FileManager.default.createFile(atPath: tempRoot.appendingPathComponent("Boot.class").path, contents: Data())
        FileManager.default.createFile(atPath: pkgDir.appendingPathComponent("Main.java").path, contents: Data())

        // Project view: hides .git / target / *.class and compacts src/main/java -> org.example.app
        let projectRoot = FileTreeNode(
            rootURL: tempRoot,
            filter: ProjectTreeFilterPolicy.filter(for: .project, at: tempRoot),
            compactMiddlePackages: true
        )
        projectRoot.expand()
        XCTAssertEqual(Set(projectRoot.children.map(\.name)), Set(["src/main/java", "pom.xml"]))

        // Files view: reveals .git, target, Boot.class (excluding .DS_Store) and keeps raw directory hierarchy
        let filesRoot = FileTreeNode(
            rootURL: tempRoot,
            filter: ProjectTreeFilterPolicy.filter(for: .files, at: tempRoot),
            compactMiddlePackages: false
        )
        filesRoot.expand()
        let diskNames = Set(filesRoot.children.map(\.name))
        XCTAssertTrue(diskNames.contains(".git"))
        XCTAssertTrue(diskNames.contains("target"))
        XCTAssertTrue(diskNames.contains("Boot.class"))
        XCTAssertTrue(diskNames.contains("src"))
        XCTAssertFalse(diskNames.contains(".DS_Store"))

        let rawSrc = try XCTUnwrap(filesRoot.children.first(where: { $0.name == "src" }))
        XCTAssertFalse(rawSrc.isCompacted)
        rawSrc.expand()
        XCTAssertEqual(rawSrc.children.map(\.name), ["main"])
    }

    @MainActor
    func testRevealOpenedFileLocatesCompactedPackageAndAutoSwitchesToFilesForHiddenNodeModules() throws {
        // 1. Java compacted package file reveals cleanly within Project view
        let javaRootDir = tempRoot.appendingPathComponent("java-app", isDirectory: true)
        let pkgDir = javaRootDir.appendingPathComponent("src/main/java/com/example/core", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: javaRootDir.appendingPathComponent("pom.xml").path, contents: Data())
        let appJavaURL = pkgDir.appendingPathComponent("App.java")
        FileManager.default.createFile(atPath: appJavaURL.path, contents: Data("class App {}".utf8))

        let javaProjectTree = FileTreeNode(
            rootURL: javaRootDir,
            filter: ProjectTreeFilterPolicy.filter(for: .project, at: javaRootDir),
            compactMiddlePackages: true
        )
        let javaResult = FileTreeNode.revealOpenedFile(
            tabURI: appJavaURL.absoluteString,
            tabFileURL: appJavaURL,
            projectRootURL: javaRootDir,
            currentMode: .project,
            currentRootNode: javaProjectTree
        )
        XCTAssertNil(javaResult.updatedRootNode)
        XCTAssertEqual(
            javaResult.outcome,
            .revealed(
                targetNodeURL: appJavaURL.standardizedFileURL,
                selectedFileURL: appJavaURL.standardizedFileURL,
                switchedToFilesMode: false
            )
        )

        // 2. Node.js hidden `node_modules` file auto-switches from Project view to Files view
        let nodeRootDir = tempRoot.appendingPathComponent("node-app", isDirectory: true)
        let depDir = nodeRootDir.appendingPathComponent("node_modules/@acme/sdk", isDirectory: true)
        try FileManager.default.createDirectory(at: depDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: nodeRootDir.appendingPathComponent("package.json").path, contents: Data("{}".utf8))
        let dtsURL = depDir.appendingPathComponent("clinepass.d.ts")
        FileManager.default.createFile(atPath: dtsURL.path, contents: Data("export class Readable {}".utf8))

        let nodeProjectTree = FileTreeNode(
            rootURL: nodeRootDir,
            filter: ProjectTreeFilterPolicy.filter(for: .project, at: nodeRootDir),
            compactMiddlePackages: true
        )
        nodeProjectTree.expand()
        XCTAssertFalse(nodeProjectTree.children.contains(where: { $0.name == "node_modules" }))

        let nodeResult = FileTreeNode.revealOpenedFile(
            tabURI: dtsURL.absoluteString,
            tabFileURL: dtsURL,
            projectRootURL: nodeRootDir,
            currentMode: .project,
            currentRootNode: nodeProjectTree
        )
        XCTAssertEqual(
            nodeResult.outcome,
            .revealed(
                targetNodeURL: dtsURL.standardizedFileURL,
                selectedFileURL: dtsURL.standardizedFileURL,
                switchedToFilesMode: true
            )
        )
        let switchedTree = try XCTUnwrap(nodeResult.updatedRootNode)
        let nodeModulesNode = try XCTUnwrap(switchedTree.children.first(where: { $0.name == "node_modules" }))
        XCTAssertTrue(nodeModulesNode.isExpanded)
        let scopeNode = try XCTUnwrap(nodeModulesNode.children.first(where: { $0.name == "@acme" }))
        XCTAssertTrue(scopeNode.isExpanded)
        let sdkNode = try XCTUnwrap(scopeNode.children.first(where: { $0.name == "sdk" }))
        XCTAssertTrue(sdkNode.isExpanded)
        XCTAssertTrue(sdkNode.children.contains(where: { $0.name == "clinepass.d.ts" }))
    }

    @MainActor
    func testRevealOpenedFileHandlesVirtualExternalAndMissingTabs() throws {
        let projDir = tempRoot.appendingPathComponent("proj", isDirectory: true)
        try FileManager.default.createDirectory(at: projDir, withIntermediateDirectories: true)
        let realFile = projDir.appendingPathComponent("main.py")
        FileManager.default.createFile(atPath: realFile.path, contents: Data("print(1)\n".utf8))
        let rootNode = FileTreeNode(rootURL: projDir)

        // 1. Virtual jdt:// tab (nil fileURL)
        let jdtURI = "jdt://contents/java.base/java.util/List.class"
        let virtualResult = FileTreeNode.revealOpenedFile(
            tabURI: jdtURI,
            tabFileURL: nil,
            projectRootURL: projDir,
            currentMode: .project,
            currentRootNode: rootNode
        )
        XCTAssertEqual(virtualResult.outcome, .virtualDocument(uri: jdtURI))
        XCTAssertNil(virtualResult.updatedRootNode)

        // 2. External file outside project directory
        let externalURL = tempRoot.appendingPathComponent("outside/lib.go")
        let externalResult = FileTreeNode.revealOpenedFile(
            tabURI: externalURL.absoluteString,
            tabFileURL: externalURL,
            projectRootURL: projDir,
            currentMode: .project,
            currentRootNode: rootNode
        )
        XCTAssertEqual(externalResult.outcome, .externalFile(fileURL: externalURL.standardizedFileURL))
        XCTAssertNil(externalResult.updatedRootNode)

        // 3. Missing file inside project directory
        let missingInside = projDir.appendingPathComponent("src/Deleted.java")
        let missingResult = FileTreeNode.revealOpenedFile(
            tabURI: missingInside.absoluteString,
            tabFileURL: missingInside,
            projectRootURL: projDir,
            currentMode: .project,
            currentRootNode: rootNode
        )
        XCTAssertEqual(missingResult.outcome, .notFound(fileURL: missingInside.standardizedFileURL))

        // 4. Symlinked /private/var vs /var path inside project still resolves
        let privatePrefixedURL: URL
        if realFile.path.hasPrefix("/var/") {
            privatePrefixedURL = URL(fileURLWithPath: "/private" + realFile.path)
        } else {
            privatePrefixedURL = realFile
        }
        let canonicalResult = FileTreeNode.revealOpenedFile(
            tabURI: privatePrefixedURL.absoluteString,
            tabFileURL: privatePrefixedURL,
            projectRootURL: projDir,
            currentMode: .project,
            currentRootNode: rootNode
        )
        XCTAssertEqual(
            canonicalResult.outcome,
            .revealed(
                targetNodeURL: realFile.standardizedFileURL,
                selectedFileURL: realFile.standardizedFileURL,
                switchedToFilesMode: false
            )
        )
    }
}
