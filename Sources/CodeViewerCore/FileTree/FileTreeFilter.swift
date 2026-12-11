import Foundation

public enum SidebarViewMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case project = "project"
    case files = "files"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .project: return "Project"
        case .files: return "Files"
        }
    }
}

public struct SidebarViewModeStore: Sendable {
    public static let defaultKey = "CodeViewer.SidebarViewMode"
    private let key: String

    public init(key: String = SidebarViewModeStore.defaultKey) {
        self.key = key
    }

    public func load(from defaults: UserDefaults = .standard) -> SidebarViewMode {
        guard let raw = defaults.string(forKey: key),
              let mode = SidebarViewMode(rawValue: raw)
        else {
            return .project
        }
        return mode
    }

    public func save(_ mode: SidebarViewMode, to defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: key)
    }
}

public struct ProjectEcosystems: OptionSet, Sendable, Equatable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let java = ProjectEcosystems(rawValue: 1 << 0)
    public static let node = ProjectEcosystems(rawValue: 1 << 1)
    public static let go = ProjectEcosystems(rawValue: 1 << 2)
}

public enum ProjectTreeFilterPolicy {
    private static let javaMarkerFiles: [String] = [
        "pom.xml",
        "build.gradle",
        "build.gradle.kts",
        "settings.gradle",
        "settings.gradle.kts"
    ]

    private static let javaProbeIgnoredDirectories: Set<String> = [
        ".git",
        "node_modules",
        "target",
        "build",
        "vendor",
        ".gradle",
        ".settings",
        "dist",
        ".next",
        ".nuxt"
    ]

    public static func detectEcosystems(
        at rootURL: URL,
        fileManager: FileManager = .default
    ) -> ProjectEcosystems {
        let standardizedRoot = rootURL.standardizedFileURL
        var ecosystems: ProjectEcosystems = []

        if javaMarkerFiles.contains(where: { marker in
            fileManager.fileExists(atPath: standardizedRoot.appendingPathComponent(marker).path)
        }) {
            ecosystems.insert(.java)
        }

        if fileManager.fileExists(atPath: standardizedRoot.appendingPathComponent("package.json").path) {
            ecosystems.insert(.node)
        }

        if fileManager.fileExists(atPath: standardizedRoot.appendingPathComponent("go.mod").path) {
            ecosystems.insert(.go)
        }

        if !ecosystems.contains(.java), containsJavaSourceFile(under: standardizedRoot, maxDepth: 4, fileManager: fileManager) {
            ecosystems.insert(.java)
        }

        return ecosystems
    }

    public static func filter(
        for mode: SidebarViewMode,
        at rootURL: URL,
        fileManager: FileManager = .default
    ) -> FileTreeFilter {
        switch mode {
        case .files:
            return FileTreeFilter(
                ignoredDirectoryNames: [],
                ignoredFileNames: [".DS_Store"],
                ignoredFileExtensions: [],
                hideDotfiles: false
            )
        case .project:
            let ecosystems = detectEcosystems(at: rootURL, fileManager: fileManager)
            return filter(forProjectEcosystems: ecosystems)
        }
    }

    public static func filter(forProjectEcosystems ecosystems: ProjectEcosystems) -> FileTreeFilter {
        var ignoredDirs: Set<String> = [".git"]
        var ignoredFiles: Set<String> = [".DS_Store"]
        var ignoredExtensions: Set<String> = []

        if ecosystems.contains(.java) {
            ignoredDirs.formUnion(["target", "build", ".gradle", ".settings"])
            ignoredFiles.formUnion([".classpath", ".project", ".factorypath"])
            ignoredExtensions.insert("class")
        }

        if ecosystems.contains(.node) {
            ignoredDirs.formUnion(["node_modules", "dist", ".next", ".nuxt"])
        }

        if ecosystems.contains(.go) {
            ignoredDirs.insert("vendor")
        }

        return FileTreeFilter(
            ignoredDirectoryNames: ignoredDirs,
            ignoredFileNames: ignoredFiles,
            ignoredFileExtensions: ignoredExtensions,
            hideDotfiles: false
        )
    }

    private static func containsJavaSourceFile(
        under directoryURL: URL,
        maxDepth: Int,
        fileManager: FileManager
    ) -> Bool {
        var queue: [(url: URL, depth: Int)] = [(directoryURL, 0)]
        var index = 0

        while index < queue.count {
            let (currentURL, depth) = queue[index]
            index += 1

            guard let contents = try? fileManager.contentsOfDirectory(
                at: currentURL,
                includingPropertiesForKeys: [.isDirectoryKey, .nameKey],
                options: []
            ) else {
                continue
            }

            for itemURL in contents {
                let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .nameKey])
                let name = values?.name ?? itemURL.lastPathComponent
                let isDir = values?.isDirectory ?? false

                if isDir {
                    if depth < maxDepth, !javaProbeIgnoredDirectories.contains(name) {
                        queue.append((itemURL, depth + 1))
                    }
                } else if (name as NSString).pathExtension.lowercased() == "java" {
                    return true
                }
            }
        }

        return false
    }
}

public struct FileTreeFilter: Equatable, Sendable {
    public static let defaultIgnoredDirectoryNames: Set<String> = [
        ".git",
        "target",
        "build",
        ".gradle",
        "node_modules",
        "dist",
        ".next",
        ".nuxt",
        "vendor",
        ".settings"
    ]

    public static let defaultIgnoredFileNames: Set<String> = [
        ".DS_Store",
        ".classpath",
        ".project",
        ".factorypath"
    ]

    public static let defaultIgnoredFileExtensions: Set<String> = [
        "class"
    ]

    public var ignoredDirectoryNames: Set<String>
    public var ignoredFileNames: Set<String>
    public var ignoredFileExtensions: Set<String>
    public var hideDotfiles: Bool

    public init(
        ignoredDirectoryNames: Set<String> = FileTreeFilter.defaultIgnoredDirectoryNames,
        ignoredFileNames: Set<String> = FileTreeFilter.defaultIgnoredFileNames,
        ignoredFileExtensions: Set<String> = FileTreeFilter.defaultIgnoredFileExtensions,
        hideDotfiles: Bool = false
    ) {
        self.ignoredDirectoryNames = ignoredDirectoryNames
        self.ignoredFileNames = ignoredFileNames
        self.ignoredFileExtensions = Set(ignoredFileExtensions.map { $0.lowercased() })
        self.hideDotfiles = hideDotfiles
    }

    public func shouldInclude(name: String, isDirectory: Bool) -> Bool {
        if hideDotfiles && name.hasPrefix(".") {
            return false
        }
        if isDirectory {
            return !ignoredDirectoryNames.contains(name)
        }
        if !ignoredFileExtensions.isEmpty {
            let ext = (name as NSString).pathExtension.lowercased()
            if ignoredFileExtensions.contains(ext) {
                return false
            }
        }
        return !ignoredFileNames.contains(name)
    }
}
