import Foundation
import Observation

@Observable
@MainActor
public final class FileTreeNode: Identifiable {
    public nonisolated var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool

    public private(set) var children: [FileTreeNode] = []
    public private(set) var isLoaded: Bool = false
    public private(set) var loadError: String?
    public var isExpanded: Bool = false

    private let loader: FileTreeLoader

    public init(entry: FileEntry, loader: FileTreeLoader) {
        self.url = entry.url
        self.name = entry.name
        self.isDirectory = entry.isDirectory
        self.loader = loader
    }

    public convenience init(rootURL: URL, filter: FileTreeFilter = FileTreeFilter()) {
        let standardized = rootURL.standardizedFileURL
        let entry = FileEntry(
            url: standardized,
            name: standardized.lastPathComponent,
            isDirectory: true
        )
        self.init(entry: entry, loader: FileTreeLoader(filter: filter))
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
        let targetPath = targetURL.standardizedFileURL.path
        let selfPath = url.standardizedFileURL.path
        if targetPath == selfPath {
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
            if let found = child.revealNode(for: targetURL) {
                return found
            }
        }
        return nil
    }
}
