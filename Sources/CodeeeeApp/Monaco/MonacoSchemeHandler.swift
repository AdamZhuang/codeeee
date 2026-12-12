import Foundation
import UniformTypeIdentifiers
import WebKit

public enum MonacoBundleLocator {
    /// Resolves the bundled offline `Monaco` directory across SwiftPM (`swift run`),
    /// `xcodebuild`, and packaged `.app` bundles.
    public static func monacoRootDirectory() -> URL? {
        if let mainResources = Bundle.main.resourceURL {
            let directInResources = mainResources.appendingPathComponent("Monaco", isDirectory: true)
            if FileManager.default.fileExists(atPath: directInResources.path) {
                return directInResources
            }
            let bundledInResources = mainResources
                .appendingPathComponent("Codeeee_CodeeeeApp.bundle", isDirectory: true)
                .appendingPathComponent("Monaco", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundledInResources.path) {
                return bundledInResources
            }
            let legacyBundled = mainResources
                .appendingPathComponent("CodeViewer_CodeViewerApp.bundle", isDirectory: true)
                .appendingPathComponent("Monaco", isDirectory: true)
            if FileManager.default.fileExists(atPath: legacyBundled.path) {
                return legacyBundled
            }
        }
        if let url = Bundle.module.url(forResource: "Monaco", withExtension: nil) {
            return url
        }
        if let resourceURL = Bundle.module.resourceURL {
            let direct = resourceURL.appendingPathComponent("Monaco", isDirectory: true)
            if FileManager.default.fileExists(atPath: direct.path) {
                return direct
            }
        }
        return nil
    }
}

/// Serves offline Monaco Editor assets via `codeeee://monaco/...` inside WKWebView
/// so there are zero external CDN requests and proper same-origin CORS/worker behavior.
public final class MonacoSchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "codeeee"
    public static let host = "monaco"
    public static let entryURL = URL(string: "\(scheme)://\(host)/index.html")!

    private let monacoRootURL: URL

    public init(monacoRootURL: URL? = MonacoBundleLocator.monacoRootDirectory()) {
        self.monacoRootURL = (monacoRootURL ?? URL(fileURLWithPath: "/nonexistent")).standardizedFileURL
        super.init()
    }

    public func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        let relativePath = Self.sanitizedRelativePath(from: requestURL)
        let targetURL = monacoRootURL.appendingPathComponent(relativePath, isDirectory: false).standardizedFileURL

        // Prevent path traversal outside the bundled Monaco directory.
        let rootPrefix = monacoRootURL.path.hasSuffix("/") ? monacoRootURL.path : monacoRootURL.path + "/"
        guard targetURL.path == monacoRootURL.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL)
        else {
            let notFound = HTTPURLResponse(
                url: requestURL,
                statusCode: 404,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/plain; charset=utf-8"]
            )!
            urlSchemeTask.didReceive(notFound)
            urlSchemeTask.didFinish()
            return
        }

        let mimeType = Self.mimeType(for: targetURL)
        let headers: [String: String] = [
            "Content-Type": mimeType,
            "Content-Length": "\(data.count)",
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache"
        ]

        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!

        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        // Synchronous local bundle reads finish immediately.
    }

    private static func sanitizedRelativePath(from url: URL) -> String {
        var path = url.path
        while path.hasPrefix("/") {
            path.removeFirst()
        }
        return path.isEmpty ? "index.html" : path
    }

    private static func mimeType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "html", "htm":
            return "text/html; charset=utf-8"
        case "js", "mjs":
            return "application/javascript; charset=utf-8"
        case "css":
            return "text/css; charset=utf-8"
        case "json", "map":
            return "application/json; charset=utf-8"
        case "svg":
            return "image/svg+xml"
        case "ttf":
            return "font/ttf"
        case "woff":
            return "font/woff"
        case "woff2":
            return "font/woff2"
        case "png":
            return "image/png"
        case "ts":
            return "text/plain; charset=utf-8"
        default:
            if let type = UTType(filenameExtension: fileURL.pathExtension),
               let mime = type.preferredMIMEType {
                return mime
            }
            return "application/octet-stream"
        }
    }
}
