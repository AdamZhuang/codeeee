import Foundation

public enum BuildSystemMarker: String, CaseIterable, Codable, Sendable, Equatable {
    case pomXML = "pom.xml"
    case buildGradle = "build.gradle"
    case buildGradleKts = "build.gradle.kts"
    case settingsGradle = "settings.gradle"
    case settingsGradleKts = "settings.gradle.kts"

    public var isMaven: Bool {
        self == .pomXML
    }

    public var isGradle: Bool {
        switch self {
        case .buildGradle, .buildGradleKts, .settingsGradle, .settingsGradleKts:
            return true
        case .pomXML:
            return false
        }
    }
}

public enum BuildSystemKind: String, Codable, Sendable, Equatable {
    case maven
    case gradle
    case mavenAndGradle
    case plainFolder

    public var displayTitle: String {
        switch self {
        case .maven:
            return "Maven"
        case .gradle:
            return "Gradle"
        case .mavenAndGradle:
            return "Maven + Gradle"
        case .plainFolder:
            return "Java / Folder"
        }
    }
}

public struct JavaProjectInfo: Equatable, Sendable {
    public let rootURL: URL
    public let name: String
    public let detectedMarkers: [BuildSystemMarker]
    public let buildSystem: BuildSystemKind

    public var hasMaven: Bool {
        detectedMarkers.contains(where: \.isMaven)
    }

    public var hasGradle: Bool {
        detectedMarkers.contains(where: \.isGradle)
    }

    public init(
        rootURL: URL,
        name: String,
        detectedMarkers: [BuildSystemMarker],
        buildSystem: BuildSystemKind
    ) {
        self.rootURL = rootURL
        self.name = name
        self.detectedMarkers = detectedMarkers
        self.buildSystem = buildSystem
    }
}

public enum JavaProjectError: Error, Equatable, LocalizedError {
    case directoryNotFound(String)
    case notADirectory(String)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path):
            return "Project directory does not exist: \(path)"
        case .notADirectory(let path):
            return "Selected path is not a directory: \(path)"
        }
    }
}

public struct JavaProjectDetector: Sendable {
    public init() {}

    public func detect(at rootURL: URL, fileManager: FileManager = .default) throws -> JavaProjectInfo {
        let standardizedURL = rootURL.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: standardizedURL.path, isDirectory: &isDirectory) else {
            throw JavaProjectError.directoryNotFound(standardizedURL.path)
        }
        guard isDirectory.boolValue else {
            throw JavaProjectError.notADirectory(standardizedURL.path)
        }

        let detectedMarkers = BuildSystemMarker.allCases.filter { marker in
            let markerURL = standardizedURL.appendingPathComponent(marker.rawValue, isDirectory: false)
            return fileManager.fileExists(atPath: markerURL.path)
        }

        let hasMaven = detectedMarkers.contains(where: \.isMaven)
        let hasGradle = detectedMarkers.contains(where: \.isGradle)

        let buildSystem: BuildSystemKind
        switch (hasMaven, hasGradle) {
        case (true, true):
            buildSystem = .mavenAndGradle
        case (true, false):
            buildSystem = .maven
        case (false, true):
            buildSystem = .gradle
        case (false, false):
            buildSystem = .plainFolder
        }

        let projectName = standardizedURL.lastPathComponent.isEmpty
            ? standardizedURL.path
            : standardizedURL.lastPathComponent

        return JavaProjectInfo(
            rootURL: standardizedURL,
            name: projectName,
            detectedMarkers: detectedMarkers,
            buildSystem: buildSystem
        )
    }
}
