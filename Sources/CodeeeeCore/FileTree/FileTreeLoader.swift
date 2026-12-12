import Foundation

public struct CompactMiddlePackagesStore: Sendable {
    public static let defaultKey = "Codeeee.CompactMiddlePackages"
    public static let legacyKey = "CodeViewer.CompactMiddlePackages"
    private let key: String
    private let legacyKey: String?

    public init(
        key: String = CompactMiddlePackagesStore.defaultKey,
        legacyKey: String? = CompactMiddlePackagesStore.legacyKey
    ) {
        self.key = key
        self.legacyKey = (key == CompactMiddlePackagesStore.defaultKey) ? legacyKey : nil
    }

    public func load(from defaults: UserDefaults = .standard) -> Bool {
        if let legacyKey {
            LegacyCompatibility.migrateUserDefaultsIfNeeded(newKey: key, legacyKey: legacyKey, in: defaults)
        }
        if defaults.object(forKey: key) == nil {
            return true
        }
        return defaults.bool(forKey: key)
    }

    public func save(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: key)
    }
}

public struct FileEntry: Equatable, Hashable, Sendable, Identifiable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackageCompacted: Bool
    public let representedURLs: [URL]

    public var isCompacted: Bool {
        representedURLs.count > 1
    }

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackageCompacted: Bool = false,
        representedURLs: [URL]? = nil
    ) {
        let standardized = url.standardizedFileURL
        self.url = standardized
        self.name = name
        self.isDirectory = isDirectory
        self.isPackageCompacted = isPackageCompacted
        let chain = (representedURLs ?? [standardized]).map(\.standardizedFileURL)
        self.representedURLs = chain.isEmpty ? [standardized] : chain
    }
}

public struct FileTreeLoader: Sendable {
    public static let maxCompactionDepth = 32

    private static let threeSegmentSourceRoots: Set<[String]> = [
        ["src", "main", "java"],
        ["src", "test", "java"],
        ["src", "main", "resources"],
        ["src", "test", "resources"],
        ["src", "main", "kotlin"],
        ["src", "test", "kotlin"]
    ]

    private static let twoSegmentSourceRoots: Set<[String]> = [
        ["main", "java"],
        ["test", "java"],
        ["main", "resources"],
        ["test", "resources"],
        ["main", "kotlin"],
        ["test", "kotlin"]
    ]

    public let filter: FileTreeFilter
    public let compactMiddlePackages: Bool

    public init(
        filter: FileTreeFilter = FileTreeFilter(),
        compactMiddlePackages: Bool = false
    ) {
        self.filter = filter
        self.compactMiddlePackages = compactMiddlePackages
    }

    /// Reads only the immediate children of `directoryURL` (single-level lazy loading),
    /// optionally folding single-child directory chains when `compactMiddlePackages` is enabled.
    public func loadChildren(of directoryURL: URL) throws -> [FileEntry] {
        let standardizedParent = directoryURL.standardizedFileURL
        let rawEntries = try loadImmediateFilteredEntries(of: standardizedParent)

        let processedEntries: [FileEntry]
        if compactMiddlePackages {
            processedEntries = rawEntries.map { entry in
                guard entry.isDirectory else { return entry }
                return compactDirectoryChain(startingAt: entry, parentURL: standardizedParent)
            }
        } else {
            processedEntries = rawEntries
        }

        return processedEntries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func loadImmediateFilteredEntries(of directoryURL: URL) throws -> [FileEntry] {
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

        return entries
    }

    private func compactDirectoryChain(startingAt firstEntry: FileEntry, parentURL: URL) -> FileEntry {
        var segments = [firstEntry.name]
        var representedURLs = [firstEntry.url]
        var currentURL = firstEntry.url
        var visitedCanonicalPaths: Set<String> = [
            parentURL.resolvingSymlinksInPath().standardizedFileURL.path,
            firstEntry.url.resolvingSymlinksInPath().standardizedFileURL.path
        ]

        while segments.count < Self.maxCompactionDepth {
            if isAtSourceRootBoundary(segments: segments, parentURL: parentURL) {
                break
            }

            guard let children = try? loadImmediateFilteredEntries(of: currentURL),
                  children.count == 1,
                  let onlyChild = children.first,
                  onlyChild.isDirectory
            else {
                break
            }

            // Keep standalone `src/` distinct from direct package trees like `src/com/example`,
            // while still collapsing standard `src/main/java` and `src/test/java` boundaries.
            if segments == ["src"], onlyChild.name != "main", onlyChild.name != "test" {
                break
            }

            let nextCanonicalPath = onlyChild.url.resolvingSymlinksInPath().standardizedFileURL.path
            guard !visitedCanonicalPaths.contains(nextCanonicalPath) else {
                break
            }

            visitedCanonicalPaths.insert(nextCanonicalPath)
            segments.append(onlyChild.name)
            representedURLs.append(onlyChild.url)
            currentURL = onlyChild.url
        }

        guard segments.count > 1 else {
            return firstEntry
        }

        let isSourceRoot = isAtSourceRootBoundary(segments: segments, parentURL: parentURL)
        let displayName = isSourceRoot ? segments.joined(separator: "/") : segments.joined(separator: ".")
        return FileEntry(
            url: currentURL,
            name: displayName,
            isDirectory: true,
            isPackageCompacted: !isSourceRoot,
            representedURLs: representedURLs
        )
    }

    private func isAtSourceRootBoundary(segments: [String], parentURL: URL) -> Bool {
        if segments.count >= 3 {
            let tail3 = Array(segments.suffix(3))
            if Self.threeSegmentSourceRoots.contains(tail3) {
                return true
            }
        }
        if segments.count == 2, parentURL.lastPathComponent == "src" {
            return Self.twoSegmentSourceRoots.contains(segments)
        }
        return false
    }
}
