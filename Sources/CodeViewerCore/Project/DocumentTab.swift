import Foundation

public enum DocumentSourceOrigin: Equatable, Sendable {
    case workspaceFile
    case dependencySource(archiveName: String, dependencyKey: String, attachedSourcesJarPath: String?)
    case dependencyDecompiled(archiveName: String, dependencyKey: String)
    case externalDependency(ecosystem: String, libraryLabel: String)

    public var isDependency: Bool {
        switch self {
        case .workspaceFile:
            return false
        case .dependencySource, .dependencyDecompiled, .externalDependency:
            return true
        }
    }

    public var isDecompiled: Bool {
        if case .dependencyDecompiled = self {
            return true
        }
        return false
    }

    public var supportsAttachSourcesJar: Bool {
        switch self {
        case .dependencySource, .dependencyDecompiled:
            return true
        case .workspaceFile, .externalDependency:
            return false
        }
    }

    public var badgeLabel: String? {
        switch self {
        case .workspaceFile:
            return nil
        case .dependencySource(_, _, let attachedJarPath):
            return attachedJarPath == nil ? "Dependency Source" : "Attached Source"
        case .dependencyDecompiled:
            return "Decompiled"
        case .externalDependency(let ecosystem, _):
            return ecosystem
        }
    }

    public var dependencyKey: String? {
        switch self {
        case .workspaceFile, .externalDependency:
            return nil
        case .dependencySource(_, let key, _), .dependencyDecompiled(_, let key):
            return key
        }
    }

    public var archiveName: String? {
        switch self {
        case .workspaceFile:
            return nil
        case .dependencySource(let name, _, _), .dependencyDecompiled(let name, _):
            return name
        case .externalDependency(_, let libraryLabel):
            return libraryLabel
        }
    }

    public static func classifyFileURL(_ fileURL: URL, projectRootURL: URL?) -> DocumentSourceOrigin {
        let standardizedFile = fileURL.standardizedFileURL.resolvingSymlinksInPath()
        let path = standardizedFile.path

        if let nodePkg = extractNodeModulePackage(from: path) {
            return .externalDependency(ecosystem: "Node Dependency", libraryLabel: nodePkg)
        }
        if let goMod = extractGoModule(from: path) {
            return .externalDependency(ecosystem: "Go Module", libraryLabel: goMod)
        }
        if path.contains("/go/src/") || path.contains("/libexec/src/") {
            return .externalDependency(ecosystem: "Go Stdlib", libraryLabel: standardizedFile.lastPathComponent)
        }
        if let pyPkg = extractPythonSitePackage(from: path) {
            return .externalDependency(ecosystem: "Python Package", libraryLabel: pyPkg)
        }
        if path.contains("/typeshed-fallback/") {
            return .externalDependency(ecosystem: "Python Stubs", libraryLabel: standardizedFile.lastPathComponent)
        }
        if path.contains("/.venv/") || path.contains("/venv/") {
            return .externalDependency(ecosystem: "Python Virtualenv", libraryLabel: standardizedFile.lastPathComponent)
        }
        if path.contains("/cpython-") || path.contains("/Python.framework/") || path.contains("/lib/python") {
            return .externalDependency(ecosystem: "Python Stdlib", libraryLabel: standardizedFile.lastPathComponent)
        }

        if let projectRootURL {
            let rootPath = projectRootURL.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if path == rootPath || path.hasPrefix(rootPrefix) {
                if path.contains("/vendor/") {
                    return .externalDependency(ecosystem: "Go Vendor", libraryLabel: standardizedFile.lastPathComponent)
                }
                return .workspaceFile
            }
            return .externalDependency(ecosystem: "External Dependency", libraryLabel: standardizedFile.lastPathComponent)
        }

        return .workspaceFile
    }

    private static func extractNodeModulePackage(from path: String) -> String? {
        guard let range = path.range(of: "/node_modules/", options: .backwards) else {
            return nil
        }
        let remainder = path[range.upperBound...]
        let components = remainder.split(separator: "/", omittingEmptySubsequences: true)
        guard let first = components.first else { return nil }
        if first.hasPrefix("@"), components.count >= 2 {
            return "\(first)/\(components[1])"
        }
        return String(first)
    }

    private static func extractGoModule(from path: String) -> String? {
        guard let range = path.range(of: "/pkg/mod/") else {
            return nil
        }
        let remainder = path[range.upperBound...]
        let components = remainder.split(separator: "/", omittingEmptySubsequences: true)
        if let versionIdx = components.firstIndex(where: { $0.contains("@") }) {
            return components[...versionIdx].joined(separator: "/")
        }
        return components.first.map(String.init)
    }

    private static func extractPythonSitePackage(from path: String) -> String? {
        for marker in ["/site-packages/", "/dist-packages/"] {
            if let range = path.range(of: marker) {
                let remainder = path[range.upperBound...]
                if let pkg = remainder.split(separator: "/", omittingEmptySubsequences: true).first {
                    return String(pkg)
                }
            }
        }
        return nil
    }
}

public struct DocumentTab: Identifiable, Equatable, Sendable {
    public var id: String { uri }
    public let uri: String
    public let fileURL: URL?
    public let title: String
    public let subtitle: String
    public let language: String
    public var content: String
    public var sourceOrigin: DocumentSourceOrigin
    public var isPinned: Bool
    public var cursorLine: Int
    public var cursorColumn: Int
    public var scrollTop: Double

    public init(
        uri: String,
        fileURL: URL?,
        title: String,
        subtitle: String,
        language: String,
        content: String,
        sourceOrigin: DocumentSourceOrigin = .workspaceFile,
        isPinned: Bool = false,
        cursorLine: Int = 1,
        cursorColumn: Int = 1,
        scrollTop: Double = 0
    ) {
        self.uri = uri
        self.fileURL = fileURL
        self.title = title
        self.subtitle = subtitle
        self.language = language
        self.content = content
        self.sourceOrigin = sourceOrigin
        self.isPinned = isPinned
        self.cursorLine = max(1, cursorLine)
        self.cursorColumn = max(1, cursorColumn)
        self.scrollTop = max(0, scrollTop)
    }
}

public enum DocumentReadError: Error, Equatable, LocalizedError {
    case fileTooLarge(bytes: Int, limitBytes: Int)
    case binaryFileNotSupported(String)
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .fileTooLarge(let bytes, let limitBytes):
            let mb = Double(bytes) / (1024 * 1024)
            let limitMB = Double(limitBytes) / (1024 * 1024)
            return String(format: "File is %.1f MB (exceeds %.1f MB viewer limit).", mb, limitMB)
        case .binaryFileNotSupported(let name):
            return "Binary file cannot be displayed as source code: \(name)"
        case .unreadableFile(let message):
            return "Failed to read file: \(message)"
        }
    }
}

public enum DocumentFileReader {
    public static let defaultMaxBytes = 10 * 1024 * 1024 // 10 MB

    public static func readText(
        at url: URL,
        maxBytes: Int = defaultMaxBytes
    ) throws -> String {
        let standardized = url.standardizedFileURL
        let resourceValues = try? standardized.resourceValues(forKeys: [.fileSizeKey])
        if let fileSize = resourceValues?.fileSize, fileSize > maxBytes {
            throw DocumentReadError.fileTooLarge(bytes: fileSize, limitBytes: maxBytes)
        }

        let data: Data
        do {
            data = try Data(contentsOf: standardized, options: [.mappedIfSafe])
        } catch {
            throw DocumentReadError.unreadableFile(error.localizedDescription)
        }

        if data.count > maxBytes {
            throw DocumentReadError.fileTooLarge(bytes: data.count, limitBytes: maxBytes)
        }

        // Quick NUL-byte check on prefix to avoid loading binary artifacts like .class/.jar/.png
        let probeLength = min(data.count, 8192)
        if data.prefix(probeLength).contains(0) {
            throw DocumentReadError.binaryFileNotSupported(standardized.lastPathComponent)
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        throw DocumentReadError.binaryFileNotSupported(standardized.lastPathComponent)
    }
}
