import CryptoKit
import Foundation

public struct JDTLSWorkspaceCache: Sendable {
    public let baseDirectory: URL
    public let legacyBaseDirectory: URL?

    public init(baseDirectory: URL? = nil, legacyBaseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory.standardizedFileURL
            self.legacyBaseDirectory = legacyBaseDirectory?.standardizedFileURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = caches
                .appendingPathComponent(LegacyCompatibility.currentCacheDirectoryName, isDirectory: true)
                .appendingPathComponent("jdtls", isDirectory: true)
            self.legacyBaseDirectory = caches
                .appendingPathComponent(LegacyCompatibility.legacyCacheDirectoryName, isDirectory: true)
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
        let hash = Self.projectHash(for: projectRootURL)
        let preferred = baseDirectory
            .appendingPathComponent("workspaces", isDirectory: true)
            .appendingPathComponent(hash, isDirectory: true)
        if !FileManager.default.fileExists(atPath: preferred.path),
           let legacyBase = legacyBaseDirectory {
            let legacy = legacyBase
                .appendingPathComponent("workspaces", isDirectory: true)
                .appendingPathComponent(hash, isDirectory: true)
            if FileManager.default.fileExists(atPath: legacy.path) {
                return legacy
            }
        }
        return preferred
    }

    public func attachedSourcesFileURL(for projectRootURL: URL) -> URL {
        let hash = Self.projectHash(for: projectRootURL)
        let preferred = baseDirectory
            .appendingPathComponent("sources", isDirectory: true)
            .appendingPathComponent("\(hash).json", isDirectory: false)
        if !FileManager.default.fileExists(atPath: preferred.path),
           let legacyBase = legacyBaseDirectory {
            let legacy = legacyBase
                .appendingPathComponent("sources", isDirectory: true)
                .appendingPathComponent("\(hash).json", isDirectory: false)
            if FileManager.default.fileExists(atPath: legacy.path) {
                return legacy
            }
        }
        return preferred
    }

    public func ensureWorkspaceDirectory(for projectRootURL: URL) throws -> URL {
        let dir = workspaceDirectory(for: projectRootURL)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
