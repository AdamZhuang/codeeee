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
    public static let defaultKey = "Codeeee.SidebarViewMode"
    public static let legacyKey = "CodeViewer.SidebarViewMode"
    private let key: String
    private let legacyKey: String?

    public init(
        key: String = SidebarViewModeStore.defaultKey,
        legacyKey: String? = SidebarViewModeStore.legacyKey
    ) {
        self.key = key
        self.legacyKey = (key == SidebarViewModeStore.defaultKey) ? legacyKey : nil
    }

    public func load(from defaults: UserDefaults = .standard) -> SidebarViewMode {
        if let legacyKey {
            LegacyCompatibility.migrateUserDefaultsIfNeeded(newKey: key, legacyKey: legacyKey, in: defaults)
        }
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
    public static let python = ProjectEcosystems(rawValue: 1 << 3)

    public var supportedLanguages: [SupportedLanguageID] {
        var result: [SupportedLanguageID] = []
        if contains(.java) { result.append(.java) }
        if contains(.go) { result.append(.go) }
        if contains(.python) { result.append(.python) }
        if contains(.node) { result.append(.node) }
        return result
    }
}

public enum ProjectTreeFilterPolicy {
    private static let javaMarkerFiles: [String] = [
        "pom.xml",
        "build.gradle",
        "build.gradle.kts",
        "settings.gradle",
        "settings.gradle.kts"
    ]

    private static let nodeMarkerFiles: [String] = [
        "package.json",
        "tsconfig.json",
        "jsconfig.json"
    ]

    private static let goMarkerFiles: [String] = [
        "go.mod",
        "go.work"
    ]

    private static let pythonMarkerFiles: [String] = [
        "pyproject.toml",
        "requirements.txt",
        "setup.py",
        "setup.cfg",
        "Pipfile",
        "pyrightconfig.json"
    ]

    private static let probeIgnoredDirectories: Set<String> = [
        ".git",
        "node_modules",
        "target",
        "build",
        "vendor",
        ".gradle",
        ".settings",
        "dist",
        ".next",
        ".nuxt",
        "__pycache__",
        ".pytest_cache",
        ".mypy_cache",
        ".ruff_cache",
        ".venv",
        "venv",
        ".tox"
    ]

    public static func detectEcosystems(
        at rootURL: URL,
        fileManager: FileManager = .default
    ) -> ProjectEcosystems {
        let standardizedRoot = rootURL.standardizedFileURL
        var ecosystems: ProjectEcosystems = []

        if hasAnyMarker(javaMarkerFiles, under: standardizedRoot, fileManager: fileManager) {
            ecosystems.insert(.java)
        }
        if hasAnyMarker(nodeMarkerFiles, under: standardizedRoot, fileManager: fileManager) {
            ecosystems.insert(.node)
        }
        if hasAnyMarker(goMarkerFiles, under: standardizedRoot, fileManager: fileManager) {
            ecosystems.insert(.go)
        }
        if hasAnyMarker(pythonMarkerFiles, under: standardizedRoot, fileManager: fileManager) {
            ecosystems.insert(.python)
        }

        let probed = probeSourceEcosystems(under: standardizedRoot, maxDepth: 4, fileManager: fileManager)
        ecosystems.formUnion(probed)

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

        if ecosystems.contains(.python) {
            ignoredDirs.formUnion([
                "__pycache__",
                ".pytest_cache",
                ".mypy_cache",
                ".ruff_cache",
                ".venv",
                "venv",
                ".tox",
                "htmlcov"
            ])
            ignoredExtensions.formUnion(["pyc", "pyo"])
        }

        return FileTreeFilter(
            ignoredDirectoryNames: ignoredDirs,
            ignoredFileNames: ignoredFiles,
            ignoredFileExtensions: ignoredExtensions,
            hideDotfiles: false
        )
    }

    private static func hasAnyMarker(
        _ markers: [String],
        under rootURL: URL,
        fileManager: FileManager
    ) -> Bool {
        markers.contains { marker in
            fileManager.fileExists(atPath: rootURL.appendingPathComponent(marker).path)
        }
    }

    private static func probeSourceEcosystems(
        under directoryURL: URL,
        maxDepth: Int,
        fileManager: FileManager
    ) -> ProjectEcosystems {
        var found: ProjectEcosystems = []
        var queue: [(url: URL, depth: Int)] = [(directoryURL, 0)]
        var index = 0
        var visitedDirs = 0

        while index < queue.count && visitedDirs < 120 {
            let (currentURL, depth) = queue[index]
            index += 1
            visitedDirs += 1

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
                    if depth < maxDepth, !probeIgnoredDirectories.contains(name) {
                        queue.append((itemURL, depth + 1))
                    }
                    continue
                }

                let ext = (name as NSString).pathExtension.lowercased()
                switch ext {
                case "java":
                    found.insert(.java)
                case "go":
                    found.insert(.go)
                case "py", "pyi":
                    found.insert(.python)
                case "ts", "tsx", "mts", "cts", "js", "jsx", "mjs", "cjs":
                    found.insert(.node)
                default:
                    break
                }
            }
        }

        return found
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
        ".settings",
        "__pycache__",
        ".pytest_cache",
        ".mypy_cache",
        ".ruff_cache",
        ".venv",
        "venv"
    ]

    public static let defaultIgnoredFileNames: Set<String> = [
        ".DS_Store",
        ".classpath",
        ".project",
        ".factorypath"
    ]

    public static let defaultIgnoredFileExtensions: Set<String> = [
        "class",
        "pyc",
        "pyo"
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
