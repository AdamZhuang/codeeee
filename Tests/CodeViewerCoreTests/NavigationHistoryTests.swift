import Foundation
import XCTest
@testable import CodeViewerCore

final class NavigationHistoryTests: XCTestCase {
    func testNavigateBackAndForwardPreservesStacksAndScrollPositions() {
        var history = NavigationHistory()
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        let loc1 = SourceLocation.file(URL(fileURLWithPath: "/repo/A.java"), line: 10, column: 4, scrollTop: 120)
        let loc2 = SourceLocation.file(URL(fileURLWithPath: "/repo/B.java"), line: 25, column: 8, scrollTop: 300)
        let loc3 = SourceLocation.file(URL(fileURLWithPath: "/repo/C.java"), line: 42, column: 1, scrollTop: 540)

        history.navigate(to: loc1)
        XCTAssertEqual(history.current, loc1)
        XCTAssertFalse(history.canGoBack)

        history.navigate(to: loc2)
        history.navigate(to: loc3)
        XCTAssertEqual(history.backStack, [loc1, loc2])
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        let backTo2 = history.goBack()
        XCTAssertEqual(backTo2, loc2)
        XCTAssertEqual(history.current, loc2)
        XCTAssertTrue(history.canGoForward)

        let backTo1 = history.goBack()
        XCTAssertEqual(backTo1, loc1)
        XCTAssertFalse(history.canGoBack)
        XCTAssertEqual(history.forwardStack, [loc3, loc2])

        let forwardTo2 = history.goForward()
        XCTAssertEqual(forwardTo2, loc2)

        // Navigating to a new destination clears forward stack.
        let loc4 = SourceLocation.file(URL(fileURLWithPath: "/repo/D.java"), line: 1, column: 1)
        history.navigate(to: loc4)
        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.backStack, [loc1, loc2])
    }

    func testPassivePositionUpdatesDoNotPushExtraHistoryEntries() {
        var history = NavigationHistory()
        let fileA = URL(fileURLWithPath: "/repo/A.java")
        let fileB = URL(fileURLWithPath: "/repo/B.java")

        history.navigate(to: .file(fileA, line: 1, column: 1))
        history.updateCurrentPosition(uri: fileA.standardizedFileURL.absoluteString, line: 88, column: 15, scrollTop: 920)
        history.navigate(to: .file(fileB, line: 5, column: 2))

        XCTAssertEqual(history.backStack.count, 1)
        let previous = history.goBack()
        XCTAssertEqual(previous?.line, 88)
        XCTAssertEqual(previous?.column, 15)
        XCTAssertEqual(previous?.scrollTop, 920)
    }

    func testMaxEntriesBoundsBackStack() {
        var history = NavigationHistory(maxEntries: 3)
        for line in 1...6 {
            history.navigate(to: .file(URL(fileURLWithPath: "/repo/Main.java"), line: line, column: 1))
        }
        XCTAssertEqual(history.backStack.map(\.line), [3, 4, 5])
        XCTAssertEqual(history.current?.line, 6)
    }
}
