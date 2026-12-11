import CryptoKit
import Foundation

public struct JDTLSWorkspaceCache: Sendable {
    public let baseDirectory: URL

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory.standardizedFileURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = caches
                .appendingPathComponent("CodeViewer", isDirectory: true)
                .appendingPathComponent("jdtls", isDirectory: true)
        }
    }

    public static func projectHash(for projectRootURL: URL) -> String {
        let path = projectRootURL.standardizedFileURL.path
        let digest = SHA256.hash(data: Data(path.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        let rawName = projectRootURL.standardizedFileURL.lastPathComponent
        let sanitizedName = rawName
            .replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        let prefix = sanitizedName.isEmpty ? "project" : String(sanitizedName.prefix(24))
        return "\(prefix)-\(String(hex.prefix(16)))"
    }

    public func workspaceDirectory(for projectRootURL: URL) -> URL {
        baseDirectory
            .appendingPathComponent("workspaces", isDirectory: true)
            .appendingPathComponent(Self.projectHash(for: projectRootURL), isDirectory: true)
    }

    public func attachedSourcesFileURL(for projectRootURL: URL) -> URL {
        baseDirectory
            .appendingPathComponent("sources", isDirectory: true)
            .appendingPathComponent("\(Self.projectHash(for: projectRootURL)).json", isDirectory: false)
    }

    public func ensureWorkspaceDirectory(for projectRootURL: URL) throws -> URL {
        let dir = workspaceDirectory(for: projectRootURL)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
