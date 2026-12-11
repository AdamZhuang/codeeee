import Foundation
import XCTest
@testable import CodeViewerCore

final class EditorBridgeProtocolTests: XCTestCase {
    func testCommandJavaScriptInvocationEncodesOpenDocumentAndReveal() throws {
        let openJS = try EditorBridgeCommand.openDocument(
            EditorOpenDocumentPayload(
                uri: "file:///tmp/App.java",
                content: "public class App {\n    // \"hello\"\n}",
                language: "java",
                line: 2,
                column: 5,
                scrollTop: 40,
                readOnly: true
            )
        ).javaScriptInvocation()

        XCTAssertTrue(openJS.contains("window.codeViewerBridge.dispatch("))
        XCTAssertTrue(openJS.contains("\"command\":\"openDocument\""))
        XCTAssertTrue(openJS.contains("\"language\":\"java\""))
        XCTAssertTrue(openJS.contains("\"readOnly\":true"))

        let revealJS = try EditorBridgeCommand.revealLocation(
            EditorRevealLocationPayload(line: 18, column: 9, endLine: 18, endColumn: 22, highlight: true)
        ).javaScriptInvocation()
        XCTAssertTrue(revealJS.contains("\"command\":\"revealLocation\""))
        XCTAssertTrue(revealJS.contains("\"endColumn\":22"))

        let darcula = AppThemeRegistry.palette(for: .darcula).monacoDefinition
        let themeJS = try EditorBridgeCommand.setTheme(darcula).javaScriptInvocation()
        XCTAssertTrue(themeJS.contains("\"command\":\"setTheme\""))
        XCTAssertTrue(themeJS.contains("\"id\":\"darcula\""))

        let pulseJS = try EditorBridgeCommand.pulseClick(line: 12, column: 8).javaScriptInvocation()
        XCTAssertTrue(pulseJS.contains("\"command\":\"pulseClick\""))
        XCTAssertTrue(pulseJS.contains("\"line\":12"))
    }

    func testParsesReadyCursorClickAndScrollEvents() throws {
        XCTAssertEqual(
            try EditorBridgeEventParser.parse(messageBody: ["type": "ready"]),
            .ready
        )

        let cursorEvent = try EditorBridgeEventParser.parse(messageBody: [
            "type": "cursorChanged",
            "payload": [
                "uri": "file:///repo/Foo.java",
                "line": 14,
                "column": 22,
                "pixelX": 180.5,
                "pixelY": 240.0,
                "lineHeight": 20.0
            ]
        ])
        XCTAssertEqual(
            cursorEvent,
            .cursorChanged(EditorCursorEvent(
                uri: "file:///repo/Foo.java",
                line: 14,
                column: 22,
                pixelX: 180.5,
                pixelY: 240.0,
                lineHeight: 20.0
            ))
        )

        let clickEvent = try EditorBridgeEventParser.parse(messageBody: [
            "type": "clicked",
            "payload": [
                "uri": "file:///repo/Foo.java",
                "line": 30,
                "column": 12,
                "pixelX": 96.0,
                "pixelY": 310.0,
                "lineHeight": 20.0,
                "metaKey": true,
                "altKey": false,
                "shiftKey": false,
                "ctrlKey": false,
                "wordAtPosition": "executeQuery"
            ]
        ])
        XCTAssertEqual(
            clickEvent,
            .clicked(EditorClickEvent(
                uri: "file:///repo/Foo.java",
                line: 30,
                column: 12,
                pixelX: 96.0,
                pixelY: 310.0,
                lineHeight: 20.0,
                metaKey: true,
                altKey: false,
                shiftKey: false,
                ctrlKey: false,
                wordAtPosition: "executeQuery"
            ))
        )

        let hoverEvent = try EditorBridgeEventParser.parse(messageBody: [
            "type": "cmdHoverChanged",
            "payload": [
                "uri": "file:///repo/Foo.java",
                "active": true,
                "line": 18,
                "column": 29,
                "wordAtPosition": "withApiKey"
            ]
        ])
        XCTAssertEqual(
            hoverEvent,
            .cmdHoverChanged(EditorHoverEvent(
                uri: "file:///repo/Foo.java",
                active: true,
                line: 18,
                column: 29,
                wordAtPosition: "withApiKey"
            ))
        )
    }
}
