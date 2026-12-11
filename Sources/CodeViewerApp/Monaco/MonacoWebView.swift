import AppKit
import CodeViewerCore
import Observation
import SwiftUI
import WebKit

@Observable
@MainActor
public final class MonacoEditorController {
    public private(set) var isReady: Bool = false
    public private(set) var lastError: String?

    fileprivate weak var webView: WKWebView?
    private var pendingCommands: [EditorBridgeCommand] = []
    private var lastAppliedThemeID: String?
    public var onEvent: ((EditorBridgeEvent) -> Void)?

    public init() {}

    public func openDocument(_ payload: EditorOpenDocumentPayload) {
        send(.openDocument(payload))
    }

    public func revealLocation(_ payload: EditorRevealLocationPayload) {
        send(.revealLocation(payload))
    }

    public func triggerFind() {
        send(.triggerFind)
    }

    public func findNext() {
        send(.findNext)
    }

    public func findPrevious() {
        send(.findPrevious)
    }

    public func setTheme(_ definition: MonacoThemeDefinition) {
        guard lastAppliedThemeID != definition.id else { return }
        lastAppliedThemeID = definition.id
        send(.setTheme(definition))
    }

    public func pulseClick(line: Int, column: Int) {
        send(.pulseClick(line: line, column: column))
    }

    public func clearDocument() {
        send(.clearDocument)
    }

    public func focus() {
        send(.focus)
    }

    /// Converts Monaco viewport CSS pixels (top-left origin) into macOS window/screen coordinates
    /// for anchoring IntelliJ-style caller/implementation popups.
    public func anchorRect(pixelX: Double, pixelY: Double, lineHeight: Double) -> EditorAnchorRect? {
        guard let webView else { return nil }
        let webViewOriginInWindow = webView.convert(NSPoint.zero, to: nil)
        let windowFrame = webView.window?.frame ?? .zero

        // If webView is non-flipped, convert(zero, to: nil) is bottom-left; if flipped, top-left.
        let bottomLeftInWindow: CGPoint
        if webView.isFlipped {
            bottomLeftInWindow = CGPoint(
                x: webViewOriginInWindow.x,
                y: webViewOriginInWindow.y - webView.bounds.height
            )
        } else {
            bottomLeftInWindow = webViewOriginInWindow
        }

        return EditorCoordinateConverter.convertToAnchorRect(
            pixelX: pixelX,
            pixelY: pixelY,
            lineHeight: lineHeight,
            webViewBoundsSize: webView.bounds.size,
            webViewIsFlipped: webView.isFlipped,
            webViewOriginInWindow: bottomLeftInWindow,
            windowFrameOnScreen: windowFrame
        )
    }

    private func send(_ command: EditorBridgeCommand) {
        guard isReady, let webView else {
            // Keep only the latest openDocument / clearDocument / setTheme cleanly if still booting.
            if case .openDocument = command {
                pendingCommands.removeAll {
                    if case .openDocument = $0 { return true }
                    if case .clearDocument = $0 { return true }
                    return false
                }
            } else if case .setTheme = command {
                pendingCommands.removeAll {
                    if case .setTheme = $0 { return true }
                    return false
                }
            }
            pendingCommands.append(command)
            return
        }
        evaluate(command, on: webView)
    }

    fileprivate func markReady() {
        isReady = true
        guard let webView else { return }
        let queued = pendingCommands
        pendingCommands.removeAll()
        for command in queued {
            evaluate(command, on: webView)
        }
    }

    fileprivate func receive(_ event: EditorBridgeEvent) {
        switch event {
        case .ready:
            markReady()
        case .error(let message):
            lastError = message
        default:
            break
        }
        onEvent?(event)
    }

    private func evaluate(_ command: EditorBridgeCommand, on webView: WKWebView) {
        do {
            let js = try command.javaScriptInvocation()
            webView.evaluateJavaScript(js) { [weak self] _, error in
                if let error {
                    Task { @MainActor in
                        self?.lastError = error.localizedDescription
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

public struct MonacoWebView: NSViewRepresentable {
    public let controller: MonacoEditorController
    public let themeDefinition: MonacoThemeDefinition

    public init(controller: MonacoEditorController, themeDefinition: MonacoThemeDefinition) {
        self.controller = controller
        self.themeDefinition = themeDefinition
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: "codeViewer"
        )
        config.setURLSchemeHandler(
            MonacoSchemeHandler(),
            forURLScheme: MonacoSchemeHandler.scheme
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator

        controller.webView = webView
        webView.load(URLRequest(url: MonacoSchemeHandler.entryURL))
        return webView
    }

    public func updateNSView(_ nsView: WKWebView, context: Context) {
        controller.webView = nsView
        controller.setTheme(themeDefinition)
    }

    public static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "codeViewer")
    }

    @MainActor
    public final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let controller: MonacoEditorController

        init(controller: MonacoEditorController) {
            self.controller = controller
        }

        public func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            if let event = try? EditorBridgeEventParser.parse(messageBody: message.body) {
                controller.receive(event)
            }
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            controller.receive(.error("Monaco load failed: \(error.localizedDescription)"))
        }

        public func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            controller.receive(.error("Monaco provisional load failed: \(error.localizedDescription)"))
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
