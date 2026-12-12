import CoreGraphics
import Foundation

public struct EditorAnchorRect: Equatable, Sendable {
    /// CSS pixel rect relative to WKWebView's top-left viewport origin.
    public let webViewRect: CGRect
    /// Point rect in the WKWebView's AppKit coordinate space.
    public let appKitViewRect: CGRect
    /// Point rect in the NSWindow's bottom-left coordinate space.
    public let windowRect: CGRect
    /// Point rect in macOS screen coordinates (bottom-left origin), ready for floating popups.
    public let screenRect: CGRect

    public init(
        webViewRect: CGRect,
        appKitViewRect: CGRect,
        windowRect: CGRect,
        screenRect: CGRect
    ) {
        self.webViewRect = webViewRect
        self.appKitViewRect = appKitViewRect
        self.windowRect = windowRect
        self.screenRect = screenRect
    }
}

public enum EditorCoordinateConverter {
    /// Converts Monaco viewport-relative CSS pixel coordinates (top-left origin) into
    /// AppKit view, window, and screen coordinates for anchoring IntelliJ-style popups.
    public static func convertToAnchorRect(
        pixelX: Double,
        pixelY: Double,
        lineHeight: Double,
        webViewBoundsSize: CGSize,
        webViewIsFlipped: Bool,
        webViewOriginInWindow: CGPoint,
        windowFrameOnScreen: CGRect
    ) -> EditorAnchorRect {
        let clampedHeight = max(1.0, lineHeight)
        let webRect = CGRect(x: pixelX, y: pixelY, width: 1.0, height: clampedHeight)

        let appKitY: Double
        if webViewIsFlipped {
            appKitY = pixelY
        } else {
            // Non-flipped NSView has origin at bottom-left, while DOM/Monaco Y grows downward.
            appKitY = webViewBoundsSize.height - pixelY - clampedHeight
        }
        let appKitRect = CGRect(x: pixelX, y: appKitY, width: 1.0, height: clampedHeight)

        let windowY = webViewOriginInWindow.y + (webViewBoundsSize.height - pixelY - clampedHeight)
        let windowRect = CGRect(
            x: webViewOriginInWindow.x + pixelX,
            y: windowY,
            width: 1.0,
            height: clampedHeight
        )

        let screenRect = CGRect(
            x: windowFrameOnScreen.origin.x + windowRect.origin.x,
            y: windowFrameOnScreen.origin.y + windowRect.origin.y,
            width: windowRect.width,
            height: windowRect.height
        )

        return EditorAnchorRect(
            webViewRect: webRect,
            appKitViewRect: appKitRect,
            windowRect: windowRect,
            screenRect: screenRect
        )
    }
}
