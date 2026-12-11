import Foundation
import XCTest
@testable import CodeViewerCore

final class TabManagerTests: XCTestCase {
    private func makeFileTab(name: String, subdir: String = "src/com/example", isPinned: Bool = false) -> DocumentTab {
        let url = URL(fileURLWithPath: "/tmp/proj/\(subdir)/\(name)")
        return DocumentTab(
            uri: url.absoluteString,
            fileURL: url,
            title: name,
            subtitle: "\(subdir)/\(name)",
            language: "java",
            content: "class \(name) {}",
            sourceOrigin: .workspaceFile,
            isPinned: isPinned
        )
    }

    private func makeJDTTab(className: String, isPinned: Bool = false) -> DocumentTab {
        DocumentTab(
            uri: "jdt://contents/rt.jar/java.util/\(className).class",
            fileURL: nil,
            title: "\(className).java",
            subtitle: "java.util/\(className).java (rt.jar)",
            language: "java",
            content: "public interface \(className) {}",
            sourceOrigin: .dependencySource(archiveName: "rt.jar", dependencyKey: "rt:\(className)", attachedSourcesJarPath: nil),
            isPinned: isPinned
        )
    }

    func testCloseActiveAndInactiveTabsSelectsNeighborOrClearsEmpty() {
        let a = makeFileTab(name: "A.java")
        let b = makeFileTab(name: "B.java")
        let c = makeFileTab(name: "C.java")

        // Closing middle active tab B focuses C
        let closeMiddle = TabManager.closeTab(id: b.uri, tabs: [a, b, c], activeTabID: b.uri)
        XCTAssertEqual(closeMiddle.tabs.map(\.title), ["A.java", "C.java"])
        XCTAssertEqual(closeMiddle.activeTabID, c.uri)
        XCTAssertEqual(closeMiddle.activatedTab?.uri, c.uri)
        XCTAssertEqual(closeMiddle.closedURIs, [b.uri])

        // Closing last active tab C focuses A
        let closeLast = TabManager.closeTab(id: c.uri, tabs: closeMiddle.tabs, activeTabID: c.uri)
        XCTAssertEqual(closeLast.tabs.map(\.title), ["A.java"])
        XCTAssertEqual(closeLast.activeTabID, a.uri)

        // Closing final tab A empties strip
        let closeOnly = TabManager.closeTab(id: a.uri, tabs: closeLast.tabs, activeTabID: a.uri)
        XCTAssertTrue(closeOnly.tabs.isEmpty)
        XCTAssertNil(closeOnly.activeTabID)
        XCTAssertNil(closeOnly.activatedTab)
        XCTAssertEqual(closeOnly.closedURIs, [a.uri])

        // Closing inactive tab does not shift active tab
        let closeInactive = TabManager.closeTab(id: a.uri, tabs: [a, b, c], activeTabID: c.uri)
        XCTAssertEqual(closeInactive.tabs.map(\.title), ["B.java", "C.java"])
        XCTAssertEqual(closeInactive.activeTabID, c.uri)
        XCTAssertNil(closeInactive.activatedTab)
    }

    func testPinAndUnpinReordersLeftmostAndExplicitCloseStillClosesPinned() {
        let a = makeFileTab(name: "A.java")
        let b = makeFileTab(name: "B.java")
        let c = makeFileTab(name: "C.java")

        // Pin C -> moves to leftmost pinned prefix
        let pinC = TabManager.setPinned(true, id: c.uri, tabs: [a, b, c], activeTabID: a.uri)
        XCTAssertEqual(pinC.tabs.map(\.title), ["C.java", "A.java", "B.java"])
        XCTAssertEqual(pinC.tabs.map(\.isPinned), [true, false, false])

        // Pin B -> placed after C in pinned section
        let pinB = TabManager.setPinned(true, id: b.uri, tabs: pinC.tabs, activeTabID: a.uri)
        XCTAssertEqual(pinB.tabs.map(\.title), ["C.java", "B.java", "A.java"])
        XCTAssertEqual(pinB.tabs.map(\.isPinned), [true, true, false])

        // Unpin C -> moves to first unpinned position after B
        let unpinC = TabManager.setPinned(false, id: c.uri, tabs: pinB.tabs, activeTabID: a.uri)
        XCTAssertEqual(unpinC.tabs.map(\.title), ["B.java", "C.java", "A.java"])
        XCTAssertEqual(unpinC.tabs.map(\.isPinned), [true, false, false])

        // Explicit single close on pinned B closes it cleanly
        let closePinnedB = TabManager.closeTab(id: b.uri, tabs: unpinC.tabs, activeTabID: b.uri)
        XCTAssertEqual(closePinnedB.tabs.map(\.title), ["C.java", "A.java"])
        XCTAssertEqual(closePinnedB.activeTabID, c.uri)
    }

    func testCloseOthersLeftRightAndAllRespectPinnedProtection() {
        let p = makeFileTab(name: "Pinned.java", isPinned: true)
        let a = makeFileTab(name: "A.java")
        let b = makeFileTab(name: "B.java")
        let c = makeFileTab(name: "C.java")
        let d = makeJDTTab(className: "List")
        let tabs = [p, a, b, c, d]

        // Availability for A: Pinned on left does NOT count as closable left tab
        let availA = TabManager.availability(for: a.uri, in: tabs)
        XCTAssertFalse(availA.canCloseToLeft)
        XCTAssertTrue(availA.canCloseToRight)
        XCTAssertTrue(availA.canCloseOthers)
        XCTAssertTrue(availA.hasPinnedTabs)
        XCTAssertTrue(availA.canCloseUnpinned)
        XCTAssertTrue(availA.canRevealInSidebar)

        // Availability for B: A on left is unpinned -> canCloseToLeft is true
        let availB = TabManager.availability(for: b.uri, in: tabs)
        XCTAssertTrue(availB.canCloseToLeft)
        XCTAssertTrue(availB.canCloseToRight)

        // Availability for List (jdt://): right has nothing, reveal in sidebar is false
        let availD = TabManager.availability(for: d.uri, in: tabs)
        XCTAssertTrue(availD.canCloseToLeft)
        XCTAssertFalse(availD.canCloseToRight)
        XCTAssertFalse(availD.canRevealInSidebar)
        XCTAssertTrue(availD.canCopyPath)

        // Close Left of B: removes only A (protects Pinned), activates B because active tab A was closed
        let closeLeftB = TabManager.closeTabsToLeft(of: b.uri, tabs: tabs, activeTabID: a.uri)
        XCTAssertEqual(closeLeftB.tabs.map(\.title), ["Pinned.java", "B.java", "C.java", "List.java"])
        XCTAssertEqual(closeLeftB.closedURIs, [a.uri])
        XCTAssertEqual(closeLeftB.activeTabID, b.uri)

        // Close Right of B: removes C and List.java, activates B since active tab List.java was closed
        let closeRightB = TabManager.closeTabsToRight(of: b.uri, tabs: tabs, activeTabID: d.uri)
        XCTAssertEqual(closeRightB.tabs.map(\.title), ["Pinned.java", "A.java", "B.java"])
        XCTAssertEqual(closeRightB.closedURIs, [c.uri, d.uri])
        XCTAssertEqual(closeRightB.activeTabID, b.uri)

        // Close Others keeping C: protects Pinned, removes A, B, List.java
        let closeOthersC = TabManager.closeOtherTabs(keeping: c.uri, tabs: tabs, activeTabID: d.uri)
        XCTAssertEqual(closeOthersC.tabs.map(\.title), ["Pinned.java", "C.java"])
        XCTAssertEqual(Set(closeOthersC.closedURIs), Set([a.uri, b.uri, d.uri]))
        XCTAssertEqual(closeOthersC.activeTabID, c.uri)

        // Close Unpinned keeps Pinned and sets active to Pinned
        let closeUnpinned = TabManager.closeAllTabs(includingPinned: false, tabs: tabs, activeTabID: c.uri)
        XCTAssertEqual(closeUnpinned.tabs.map(\.title), ["Pinned.java"])
        XCTAssertEqual(closeUnpinned.activeTabID, p.uri)
        XCTAssertEqual(Set(closeUnpinned.closedURIs), Set([a.uri, b.uri, c.uri, d.uri]))

        // Close All including pinned clears everything
        let closeEverything = TabManager.closeAllTabs(includingPinned: true, tabs: tabs, activeTabID: p.uri)
        XCTAssertTrue(closeEverything.tabs.isEmpty)
        XCTAssertNil(closeEverything.activeTabID)
        XCTAssertEqual(closeEverything.closedURIs.count, 5)
    }

    func testResolvedPathForWorkspaceAndVirtualJDTTabs() {
        let projectRoot = URL(fileURLWithPath: "/tmp/proj", isDirectory: true)
        let localTab = makeFileTab(name: "Main.java", subdir: "src/main/java")
        XCTAssertEqual(
            TabManager.resolvedPath(for: localTab, projectRootURL: projectRoot, relative: false),
            "/tmp/proj/src/main/java/Main.java"
        )
        XCTAssertEqual(
            TabManager.resolvedPath(for: localTab, projectRootURL: projectRoot, relative: true),
            "src/main/java/Main.java"
        )

        let jdtTab = makeJDTTab(className: "ArrayList")
        XCTAssertEqual(
            TabManager.resolvedPath(for: jdtTab, projectRootURL: projectRoot, relative: false),
            "jdt://contents/rt.jar/java.util/ArrayList.class"
        )
        XCTAssertEqual(
            TabManager.resolvedPath(for: jdtTab, projectRootURL: projectRoot, relative: true),
            "ArrayList.java"
        )
    }
}
