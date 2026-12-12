import Foundation
import Observation

public enum FileTreeRevealOutcome: Equatable, Sendable {
    case revealed(targetNodeURL: URL, selectedFileURL: URL, switchedToFilesMode: Bool)
    case virtualDocument(uri: String)
    case externalFile(fileURL: URL)
    case notFound(fileURL: URL)
}

@Observable
@MainActor
public final class FileTreeNode: Identifiable {
    public nonisolated var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackageCompacted: Bool
    public let representedURLs: [URL]

    public var isCompacted: Bool {
        representedURLs.count > 1
    }

    public private(set) var children: [FileTreeNode] = []
    public private(set) var isLoaded: Bool = false
    public private(set) var loadError: String?
    public var isExpanded: Bool = false

    private let loader: FileTreeLoader

    public init(entry: FileEntry, loader: FileTreeLoader) {
        self.url = entry.url
        self.name = entry.name
        self.isDirectory = entry.isDirectory
        self.isPackageCompacted = entry.isPackageCompacted
        self.representedURLs = entry.representedURLs
        self.loader = loader
    }

    public convenience init(
        rootURL: URL,
        filter: FileTreeFilter = FileTreeFilter(),
        compactMiddlePackages: Bool = false
    ) {
        let standardized = rootURL.standardizedFileURL
        let entry = FileEntry(
            url: standardized,
            name: standardized.lastPathComponent,
            isDirectory: true
        )
        self.init(
            entry: entry,
            loader: FileTreeLoader(filter: filter, compactMiddlePackages: compactMiddlePackages)
        )
    }

    /// Lazily loads only immediate children when expanding or requesting this node's contents.
    @discardableResult
    public func loadChildrenIfNeeded() -> Bool {
        guard isDirectory, !isLoaded else {
            return false
        }
        reload()
        return true
    }

    public func reload() {
        guard isDirectory else { return }
        do {
            let entries = try loader.loadChildren(of: url)
            self.children = entries.map { FileTreeNode(entry: $0, loader: loader) }
            self.isLoaded = true
            self.loadError = nil
        } catch {
            self.loadError = error.localizedDescription
            self.isLoaded = true
        }
    }

    public func expand() {
        guard isDirectory else { return }
        loadChildrenIfNeeded()
        isExpanded = true
    }

    public func collapse() {
        guard isDirectory else { return }
        isExpanded = false
    }

    public func toggleExpanded() {
        guard isDirectory else { return }
        if isExpanded {
            collapse()
        } else {
            expand()
        }
    }

    /// Expands intermediate directories along the path to `targetURL` lazily and returns the matching node.
    @discardableResult
    public func revealNode(for targetURL: URL) -> FileTreeNode? {
        let standardizedTarget = targetURL.standardizedFileURL
        let targetPath = standardizedTarget.path
        let selfPath = url.standardizedFileURL.path
        if targetPath == selfPath || representedURLs.contains(standardizedTarget) {
            return self
        }
        guard isDirectory else {
            return nil
        }
        let prefix = selfPath.hasSuffix("/") ? selfPath : selfPath + "/"
        guard targetPath.hasPrefix(prefix) else {
            return nil
        }

        expand()
        for child in children {
            if let found = child.revealNode(for: standardizedTarget) {
                return found
            }
        }
        return nil
    }

    /// Collects all expanded directory URLs, including intermediate directories represented by compacted nodes.
    public func collectExpandedURLs() -> Set<URL> {
        var result: Set<URL> = []
        guard isDirectory, isExpanded else {
            return result
        }
        for representedURL in representedURLs {
            result.insert(representedURL.standardizedFileURL)
        }
        for child in children where child.isDirectory {
            result.formUnion(child.collectExpandedURLs())
        }
        return result
    }

    /// Re-expands directory nodes whose terminal directory was previously expanded.
    public func restoreExpandedURLs(_ expandedURLs: Set<URL>) {
        guard isDirectory else { return }
        if expandedURLs.contains(url.standardizedFileURL) {
            expand()
            for child in children where child.isDirectory {
                child.restoreExpandedURLs(expandedURLs)
            }
        }
    }

    public static func revealOpenedFile(
        tabURI: String,
        tabFileURL: URL?,
        projectRootURL: URL,
        currentMode: SidebarViewMode,
        currentRootNode: FileTreeNode?
    ) -> (outcome: FileTreeRevealOutcome, updatedRootNode: FileTreeNode?) {
        guard let tabFileURL else {
            return (.virtualDocument(uri: tabURI), nil)
        }
        guard let mappedTarget = mapURLIntoProjectRoot(tabFileURL, projectRootURL: projectRootURL) else {
            return (.externalFile(fileURL: tabFileURL.standardizedFileURL), nil)
        }

        if let existingNode = currentRootNode?.revealNode(for: mappedTarget) {
            return (
                .revealed(
                    targetNodeURL: existingNode.url.standardizedFileURL,
                    selectedFileURL: mappedTarget,
                    switchedToFilesMode: false
                ),
                nil
            )
        }

        if currentMode == .project {
            let filesRoot = FileTreeNode(
                rootURL: projectRootURL,
                filter: ProjectTreeFilterPolicy.filter(for: .files, at: projectRootURL),
                compactMiddlePackages: false
            )
            filesRoot.expand()
            if let previouslyExpanded = currentRootNode?.collectExpandedURLs(), !previouslyExpanded.isEmpty {
                filesRoot.restoreExpandedURLs(previouslyExpanded)
            }
            if let revealedNode = filesRoot.revealNode(for: mappedTarget) {
                return (
                    .revealed(
                        targetNodeURL: revealedNode.url.standardizedFileURL,
                        selectedFileURL: mappedTarget,
                        switchedToFilesMode: true
                    ),
                    filesRoot
                )
            }
        }

        return (.notFound(fileURL: mappedTarget), nil)
    }

    private static func mapURLIntoProjectRoot(_ targetURL: URL, projectRootURL: URL) -> URL? {
        let stdTarget = targetURL.standardizedFileURL
        let stdRoot = projectRootURL.standardizedFileURL
        let rootPath = stdRoot.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if stdTarget.path == rootPath {
            return stdRoot
        }
        if stdTarget.path.hasPrefix(rootPrefix) {
            return stdTarget
        }

        let canonicalTarget = canonicalFilePath(stdTarget)
        let canonicalRoot = canonicalFilePath(stdRoot)
        let canonicalPrefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        if canonicalTarget == canonicalRoot {
            return stdRoot
        }
        if canonicalTarget.hasPrefix(canonicalPrefix) {
            let relativeSuffix = String(canonicalTarget.dropFirst(canonicalPrefix.count))
            return stdRoot.appendingPathComponent(relativeSuffix, isDirectory: false).standardizedFileURL
        }
        return nil
    }

    private static func canonicalFilePath(_ url: URL) -> String {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
        #if os(macOS)
        if resolved == "/private/tmp" || resolved.hasPrefix("/private/tmp/") {
            return String(resolved.dropFirst("/private".count))
        }
        if resolved == "/private/var" || resolved.hasPrefix("/private/var/") {
            return String(resolved.dropFirst("/private".count))
        }
        #endif
        return resolved
    }
}
