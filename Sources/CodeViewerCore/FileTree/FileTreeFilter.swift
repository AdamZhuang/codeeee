import Foundation

public struct FileTreeFilter: Equatable, Sendable {
    public static let defaultIgnoredDirectoryNames: Set<String> = [
        ".git",
        "target",
        "build",
        "node_modules",
        ".settings"
    ]

    public static let defaultIgnoredFileNames: Set<String> = [
        ".DS_Store",
        ".classpath",
        ".project",
        ".factorypath"
    ]

    public var ignoredDirectoryNames: Set<String>
    public var ignoredFileNames: Set<String>
    public var hideDotfiles: Bool

    public init(
        ignoredDirectoryNames: Set<String> = FileTreeFilter.defaultIgnoredDirectoryNames,
        ignoredFileNames: Set<String> = FileTreeFilter.defaultIgnoredFileNames,
        hideDotfiles: Bool = false
    ) {
        self.ignoredDirectoryNames = ignoredDirectoryNames
        self.ignoredFileNames = ignoredFileNames
        self.hideDotfiles = hideDotfiles
    }

    public func shouldInclude(name: String, isDirectory: Bool) -> Bool {
        if hideDotfiles && name.hasPrefix(".") {
            return false
        }
        if isDirectory {
            return !ignoredDirectoryNames.contains(name)
        }
        return !ignoredFileNames.contains(name)
    }
}
