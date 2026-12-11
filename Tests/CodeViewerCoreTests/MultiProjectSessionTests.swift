import Foundation
import XCTest
@testable import CodeViewerCore

final class MultiProjectSessionTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeViewerMultiProjTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func makeProject(named name: String, marker: String = "pom.xml") throws -> JavaProjectInfo {
        let dir = tempRoot.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("src"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dir.appendingPathComponent(marker).path, contents: Data())
        return try JavaProjectDetector().detect(at: dir)
    }

    func testRecentProjectsStorePersistsDeduplicatesCapsAndPrunesMissing() throws {
        let suiteName = "RecentProjects-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RecentProjectsStore(key: "test.recent", maxEntries: 3)
        XCTAssertTrue(store.load(from: defaults).isEmpty)

        let p1 = try makeProject(named: "alpha-service", marker: "pom.xml")
        let p2 = try makeProject(named: "beta-gateway", marker: "build.gradle")
        let p3 = try makeProject(named: "gamma-worker", marker: "pom.xml")
        let p4 = try makeProject(named: "delta-sdk", marker: "pom.xml")

        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        store.record(p1, openedAt: baseDate, in: defaults)
        store.record(p2, openedAt: baseDate.addingTimeInterval(10), in: defaults)
        store.record(p3, openedAt: baseDate.addingTimeInterval(20), in: defaults)

        // Re-opening p1 moves it to index 0 without duplicating
        let afterReopen = store.record(p1, openedAt: baseDate.addingTimeInterval(30), in: defaults)
        XCTAssertEqual(afterReopen.map(\.name), ["alpha-service", "gamma-worker", "beta-gateway"])

        // Adding p4 trims the oldest entry (beta-gateway) due to maxEntries == 3
        let afterCap = store.record(p4, openedAt: baseDate.addingTimeInterval(40), in: defaults)
        XCTAssertEqual(afterCap.map(\.name), ["delta-sdk", "alpha-service", "gamma-worker"])

        // Badge & path helpers
        XCTAssertEqual(afterCap[0].badgeInitials, "DS")
        XCTAssertEqual(RecentProjectEntry.initials(for: "CodeViewer"), "CO")
        let home = NSHomeDirectory()
        let homeEntry = RecentProjectEntry(rootPath: "\(home)/work/demo", name: "demo", buildSystem: .maven)
        XCTAssertEqual(homeEntry.abbreviatedPath(homeDirectory: home), "~/work/demo")

        // Remove single entry
        let afterRemove = store.remove(path: p3.rootURL.path, from: defaults)
        XCTAssertEqual(afterRemove.map(\.name), ["delta-sdk", "alpha-service"])

        // Delete alpha-service folder on disk -> pruneMissing removes only missing directory
        try FileManager.default.removeItem(at: p1.rootURL)
        let afterPrune = store.pruneMissing(from: defaults)
        XCTAssertEqual(afterPrune.map(\.name), ["delta-sdk"])
    }

    @MainActor
    func testMultiProjectCoordinatorIsolatesStateDeduplicatesAndReturnsToWelcomeOnCloseAll() throws {
        let projA = try makeProject(named: "service-a", marker: "pom.xml")
        let projB = try makeProject(named: "service-b", marker: "build.gradle")
        let projC = try makeProject(named: "service-c", marker: "pom.xml")

        let coordinator = MultiProjectSessionCoordinator()
        XCTAssertTrue(coordinator.sessions.isEmpty)
        XCTAssertNil(coordinator.activeSession)

        // 1. Open Project A and populate its isolated state
        let openA = coordinator.openOrActivate(project: projA)
        XCTAssertTrue(openA.didCreateNewSession)
        XCTAssertEqual(coordinator.activeSessionID, openA.sessionID)

        let sessionA = try XCTUnwrap(coordinator.activeSession)
        let tabA = DocumentTab(
            uri: projA.rootURL.appendingPathComponent("src/A.java").absoluteString,
            fileURL: projA.rootURL.appendingPathComponent("src/A.java"),
            title: "A.java",
            subtitle: "src/A.java",
            language: "java",
            content: "class A {}",
            cursorLine: 12,
            cursorColumn: 4,
            scrollTop: 180
        )
        sessionA.tabs = [tabA]
        sessionA.activeTabID = tabA.uri
        sessionA.selectedTreeURL = tabA.fileURL
        sessionA.jdtlsStatus = .ready
        sessionA.navigationHistory.navigate(to: SourceLocation.file(try XCTUnwrap(tabA.fileURL), line: 12, column: 4, scrollTop: 180))

        // 2. Open Project B in the same window -> isolates B state while preserving A
        let openB = coordinator.openOrActivate(project: projB)
        XCTAssertTrue(openB.didCreateNewSession)
        XCTAssertEqual(coordinator.sessions.count, 2)
        XCTAssertEqual(coordinator.activeSessionID, openB.sessionID)

        let sessionB = try XCTUnwrap(coordinator.activeSession)
        XCTAssertTrue(sessionB.tabs.isEmpty)
        XCTAssertEqual(sessionB.jdtlsStatus, .stopped)

        let tabB = DocumentTab(
            uri: projB.rootURL.appendingPathComponent("src/B.java").absoluteString,
            fileURL: projB.rootURL.appendingPathComponent("src/B.java"),
            title: "B.java",
            subtitle: "src/B.java",
            language: "java",
            content: "class B {}"
        )
        sessionB.tabs = [tabB]
        sessionB.activeTabID = tabB.uri

        // 3. Re-opening already-open Project A activates existing session without recreating or wiping tabs
        let reopenA = coordinator.openOrActivate(project: projA)
        XCTAssertFalse(reopenA.didCreateNewSession)
        XCTAssertEqual(coordinator.sessions.count, 2)
        XCTAssertEqual(coordinator.activeSessionID, sessionA.id)
        XCTAssertEqual(coordinator.activeSession?.tabs.map(\.title), ["A.java"])
        XCTAssertEqual(coordinator.activeSession?.activeTab?.scrollTop, 180)
        XCTAssertEqual(coordinator.activeSession?.jdtlsStatus, .ready)

        // 4. Open Project C and verify cycling & neighbor selection on close
        let openC = coordinator.openOrActivate(project: projC)
        XCTAssertTrue(openC.didCreateNewSession)
        XCTAssertEqual(coordinator.sessions.count, 3)

        XCTAssertEqual(coordinator.nextSessionID(delta: 1), sessionA.id)
        XCTAssertEqual(coordinator.nextSessionID(delta: -1), sessionB.id)

        // Close active Project C -> neighbor B becomes active
        let closedC = try XCTUnwrap(coordinator.closeSession(id: projC.rootURL.path))
        XCTAssertEqual(closedC.result.nextActiveSessionID, sessionB.id)
        XCTAssertEqual(closedC.result.remainingCount, 2)

        // Close Project A & B -> activeSession becomes nil (back to Welcome Screen)
        _ = coordinator.closeSession(id: sessionA.id)
        let closedB = try XCTUnwrap(coordinator.closeSession(id: sessionB.id))
        XCTAssertNil(closedB.result.nextActiveSessionID)
        XCTAssertEqual(closedB.result.remainingCount, 0)
        XCTAssertTrue(coordinator.sessions.isEmpty)
    }
}
