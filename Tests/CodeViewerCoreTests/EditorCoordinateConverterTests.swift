import CoreGraphics
import XCTest
@testable import CodeViewerCore

final class EditorCoordinateConverterTests: XCTestCase {
    func testConvertsWebViewViewportPixelsToWindowAndScreenCoordinates() {
        let anchor = EditorCoordinateConverter.convertToAnchorRect(
            pixelX: 120,
            pixelY: 100,
            lineHeight: 20,
            webViewBoundsSize: CGSize(width: 800, height: 600),
            webViewIsFlipped: true,
            webViewOriginInWindow: CGPoint(x: 270, y: 24),
            windowFrameOnScreen: CGRect(x: 100, y: 50, width: 1100, height: 700)
        )

        XCTAssertEqual(anchor.webViewRect, CGRect(x: 120, y: 100, width: 1, height: 20))
        XCTAssertEqual(anchor.appKitViewRect, CGRect(x: 120, y: 100, width: 1, height: 20))
        // Window Y = 24 + (600 - 100 - 20) = 504
        XCTAssertEqual(anchor.windowRect, CGRect(x: 390, y: 504, width: 1, height: 20))
        // Screen = (100 + 390, 50 + 504)
        XCTAssertEqual(anchor.screenRect, CGRect(x: 490, y: 554, width: 1, height: 20))
    }

    func testHandlesNonFlippedViewCoordinates() {
        let anchor = EditorCoordinateConverter.convertToAnchorRect(
            pixelX: 40,
            pixelY: 50,
            lineHeight: 18,
            webViewBoundsSize: CGSize(width: 500, height: 400),
            webViewIsFlipped: false,
            webViewOriginInWindow: .zero,
            windowFrameOnScreen: .zero
        )

        XCTAssertEqual(anchor.appKitViewRect.origin.y, 332)
        XCTAssertEqual(anchor.windowRect.origin.y, 332)
    }
}
