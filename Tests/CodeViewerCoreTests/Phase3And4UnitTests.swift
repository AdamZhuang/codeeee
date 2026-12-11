import Foundation
import XCTest
@testable import CodeViewerCore

final class Phase3And4UnitTests: XCTestCase {
    func testSupertypeMethodMatcherMatchesOverloadAndGenericParameters() {
        let overload1 = LSPDocumentSymbol(
            name: "process(Map<String, List<Integer>>, int)",
            kind: 6,
            range: LSPRange(
                start: LSPPosition(line: 4, character: 4),
                end: LSPPosition(line: 8, character: 5)
            ),
            selectionRange: LSPRange(
                start: LSPPosition(line: 4, character: 16),
                end: LSPPosition(line: 4, character: 23)
            )
        )
        let overload2 = LSPDocumentSymbol(
            name: "process(String)",
            kind: 6,
            range: LSPRange(
                start: LSPPosition(line: 10, character: 4),
                end: LSPPosition(line: 12, character: 5)
            ),
            selectionRange: LSPRange(
                start: LSPPosition(line: 10, character: 16),
                end: LSPPosition(line: 10, character: 23)
            )
        )

        let enclosing = SupertypeMethodMatcher.enclosingMethod(
            in: [overload1, overload2],
            atOneBasedLine: 6,
            column: 10
        )
        XCTAssertEqual(enclosing?.baseName, "process")
        XCTAssertEqual(enclosing?.parameterCount, 2)
        XCTAssertEqual(enclosing?.parameterTypes, ["Map", "int"])

        let superOverloadWrong = LSPDocumentSymbol(
            name: "process(String)",
            kind: 6,
            range: LSPRange(start: LSPPosition(line: 2, character: 4), end: LSPPosition(line: 2, character: 30)),
            selectionRange: LSPRange(start: LSPPosition(line: 2, character: 9), end: LSPPosition(line: 2, character: 16))
        )
        let superOverloadRight = LSPDocumentSymbol(
            name: "process(java.util.Map<String, List<Integer>> entries, int flags)",
            kind: 6,
            range: LSPRange(start: LSPPosition(line: 3, character: 4), end: LSPPosition(line: 3, character: 60)),
            selectionRange: LSPRange(start: LSPPosition(line: 3, character: 9), end: LSPPosition(line: 3, character: 16))
        )

        let matched = SupertypeMethodMatcher.findMatchingMethod(
            for: enclosing!,
            in: [superOverloadWrong, superOverloadRight]
        )
        XCTAssertEqual(matched, superOverloadRight)
    }

    func testDocumentSymbolResultDecodesHierarchicalAndFlatSymbols() throws {
        let flatJSON = """
        [{"name":"run()","kind":6,"containerName":"Worker","location":{"uri":"file:///Worker.java","range":{"start":{"line":3,"character":16},"end":{"line":3,"character":19}}}}]
        """
        let decoded = try JSONDecoder().decode(LSPDocumentSymbolResult.self, from: Data(flatJSON.utf8))
        XCTAssertEqual(decoded.symbols.count, 1)
        XCTAssertEqual(decoded.symbols[0].name, "run()")
        XCTAssertEqual(decoded.symbols[0].selectionRange.start.oneBasedLine, 4)
    }

    func testReferenceUsageClassifierLabelsCallsMethodRefsImportsAndTruncates() {
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "        payment.pay(42);", oneBasedColumn: 17),
            .methodCall
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "        Consumer<Integer> fn = service::pay;", oneBasedColumn: 41),
            .methodReference
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "import com.example.Payment;", oneBasedColumn: 20),
            .importOrPackage
        )
        XCTAssertEqual(
            ReferenceUsageClassifier.classify(lineText: "    private Payment activePayment;", oneBasedColumn: 13),
            .usage
        )

        let longLine = "    " + String(repeating: "a", count: 160)
        let truncated = ReferenceUsageClassifier.truncateSnippet(longLine, maxLength: 40)
        XCTAssertEqual(truncated.count, 40)
        XCTAssertTrue(truncated.hasSuffix("…"))

        let items = [
            NavigationCandidateItem(
                location: LSPLocation(uri: "file:///A.java", range: LSPRange(start: LSPPosition(line: 1, character: 0), end: LSPPosition(line: 1, character: 3))),
                fileName: "A.java",
                displayPath: "A.java",
                codeSnippet: "svc.pay(1);",
                usageKind: .methodCall
            ),
            NavigationCandidateItem(
                location: LSPLocation(uri: "file:///B.java", range: LSPRange(start: LSPPosition(line: 2, character: 0), end: LSPPosition(line: 2, character: 3))),
                fileName: "B.java",
                displayPath: "B.java",
                codeSnippet: "Function<Integer, Void> f = svc::pay;",
                usageKind: .methodReference
            )
        ]
        XCTAssertEqual(ReferenceUsageClassifier.filter(items, mode: .all).count, 2)
        XCTAssertEqual(ReferenceUsageClassifier.filter(items, mode: .callsOnly).map(\.fileName), ["A.java"])
    }

    func testNavigationHistorySupportsJDTURIsScrollTopDeduplicationAndBranchCut() {
        var history = NavigationHistory()
        let workspaceStart = SourceLocation.file(
            URL(fileURLWithPath: "/repo/Checkout.java"),
            line: 14,
            column: 9,
            scrollTop: 210.5
        )
        let jdtLocation = SourceLocation(
            uri: "jdt://contents/java.base/java.util/List.class",
            filePath: nil,
            displayName: "List.class",
            line: 112,
            column: 17,
            scrollTop: 1480.0
        )
        let implLocation = SourceLocation.file(
            URL(fileURLWithPath: "/repo/CardPayment.java"),
            line: 7,
            column: 17,
            scrollTop: 64.0
        )

        history.navigate(to: workspaceStart)
        history.navigate(to: jdtLocation)
        // Update scroll position while reading List.class before jumping again
        history.updateCurrentScrollTop(uri: jdtLocation.uri, scrollTop: 1620.0)
        history.navigate(to: implLocation)

        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        let backToJDT = history.goBack()
        XCTAssertEqual(backToJDT?.uri, jdtLocation.uri)
        XCTAssertEqual(backToJDT?.line, 112)
        XCTAssertEqual(backToJDT?.scrollTop, 1620.0)

        let backToCheckout = history.goBack()
        XCTAssertEqual(backToCheckout, workspaceStart)
        XCTAssertFalse(history.canGoBack)

        let forwardToJDT = history.goForward()
        XCTAssertEqual(forwardToJDT?.uri, jdtLocation.uri)
        XCTAssertEqual(forwardToJDT?.scrollTop, 1620.0)

        // New jump from middle of stack discards previous forward branch
        let altLocation = SourceLocation.file(URL(fileURLWithPath: "/repo/CashPayment.java"), line: 5, column: 1)
        history.navigate(to: altLocation)
        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.backStack.count, 2)
    }
}
