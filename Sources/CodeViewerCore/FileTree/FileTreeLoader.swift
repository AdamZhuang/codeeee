import Foundation

public struct FileEntry: Equatable, Hashable, Sendable, Identifiable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool

    public init(url: URL, name: String, isDirectory: Bool) {
        self.url = url.standardizedFileURL
        self.name = name
        self.isDirectory = isDirectory
    }
}

public struct FileTreeLoader: Sendable {
    public let filter: FileTreeFilter

    public init(filter: FileTreeFilter = FileTreeFilter()) {
        self.filter = filter
    }

    /// Reads only the immediate children of `directoryURL` (single-level lazy loading).
    public func loadChildren(of directoryURL: URL) throws -> [FileEntry] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .nameKey]
        let contents = try FileManager.default.contentsOfDirectory(
            at: directoryURL.standardizedFileURL,
            includingPropertiesForKeys: keys,
            options: []
        )

        var entries: [FileEntry] = []
        entries.reserveCapacity(contents.count)

        for itemURL in contents {
            let values = try itemURL.resourceValues(forKeys: Set(keys))
            let name = values.name ?? itemURL.lastPathComponent
            let isDirectory = values.isDirectory ?? false

            guard filter.shouldInclude(name: name, isDirectory: isDirectory) else {
                continue
            }

            entries.append(FileEntry(url: itemURL, name: name, isDirectory: isDirectory))
        }

        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
