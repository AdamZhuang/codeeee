import Foundation

public enum BuildSystemMarker: String, CaseIterable, Codable, Sendable, Equatable {
    case pomXML = "pom.xml"
    case buildGradle = "build.gradle"
    case buildGradleKts = "build.gradle.kts"
    case settingsGradle = "settings.gradle"
    case settingsGradleKts = "settings.gradle.kts"
    case goMod = "go.mod"
    case goWork = "go.work"
    case packageJSON = "package.json"
    case tsConfig = "tsconfig.json"
    case pyprojectToml = "pyproject.toml"
    case requirementsTxt = "requirements.txt"
    case setupPy = "setup.py"
    case pyrightConfig = "pyrightconfig.json"

    public var isMaven: Bool {
        self == .pomXML
    }

    public var isGradle: Bool {
        switch self {
        case .buildGradle, .buildGradleKts, .settingsGradle, .settingsGradleKts:
            return true
        default:
            return false
        }
    }

    public var ecosystem: ProjectEcosystems {
        switch self {
        case .pomXML, .buildGradle, .buildGradleKts, .settingsGradle, .settingsGradleKts:
            return .java
        case .goMod, .goWork:
            return .go
        case .packageJSON, .tsConfig:
            return .node
        case .pyprojectToml, .requirementsTxt, .setupPy, .pyrightConfig:
            return .python
        }
    }
}

public enum BuildSystemKind: String, Codable, Sendable, Equatable {
    case maven
    case gradle
    case mavenAndGradle
    case go
    case python
    case node
    case mixed
    case plainFolder

    public var displayTitle: String {
        switch self {
        case .maven:
            return "Maven"
        case .gradle:
            return "Gradle"
        case .mavenAndGradle:
            return "Maven + Gradle"
        case .go:
            return "Go"
        case .python:
            return "Python"
        case .node:
            return "Node.js"
        case .mixed:
            return "Multi-Lang"
        case .plainFolder:
            return "Folder"
        }
    }
}

public struct JavaProjectInfo: Equatable, Sendable {
    public let rootURL: URL
    public let name: String
    public let detectedMarkers: [BuildSystemMarker]
    public let buildSystem: BuildSystemKind
    public let ecosystems: ProjectEcosystems

    public var hasMaven: Bool {
        detectedMarkers.contains(where: \.isMaven)
    }

    public var hasGradle: Bool {
        detectedMarkers.contains(where: \.isGradle)
    }

    public var primaryLanguages: [SupportedLanguageID] {
        var langs = ecosystems.supportedLanguages
        if langs.isEmpty {
            switch buildSystem {
            case .maven, .gradle, .mavenAndGradle:
                langs = [.java]
            case .go:
                langs = [.go]
            case .python:
                langs = [.python]
            case .node:
                langs = [.node]
            case .mixed, .plainFolder:
                break
            }
        }
        return langs
    }

    public init(
        rootURL: URL,
        name: String,
        detectedMarkers: [BuildSystemMarker],
        buildSystem: BuildSystemKind,
        ecosystems: ProjectEcosystems = []
    ) {
        self.rootURL = rootURL
        self.name = name
        self.detectedMarkers = detectedMarkers
        self.buildSystem = buildSystem
        self.ecosystems = ecosystems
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

        let markerEcosystems = detectedMarkers.reduce(into: ProjectEcosystems()) { result, marker in
            result.formUnion(marker.ecosystem)
        }
        let detectedEcosystems = ProjectTreeFilterPolicy.detectEcosystems(at: standardizedURL, fileManager: fileManager)
        let effectiveEcosystems = markerEcosystems.isEmpty ? detectedEcosystems : markerEcosystems

        let hasMaven = detectedMarkers.contains(where: \.isMaven)
        let hasGradle = detectedMarkers.contains(where: \.isGradle)

        let buildSystem: BuildSystemKind
        let distinctMarkerFamilies: [ProjectEcosystems] = [.java, .go, .python, .node].filter {
            markerEcosystems.contains($0)
        }

        if distinctMarkerFamilies.count > 1 {
            buildSystem = .mixed
        } else if markerEcosystems.contains(.java) {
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
        } else if markerEcosystems.contains(.go) {
            buildSystem = .go
        } else if markerEcosystems.contains(.python) {
            buildSystem = .python
        } else if markerEcosystems.contains(.node) {
            buildSystem = .node
        } else {
            // No marker files at root; infer from probed source files if unambiguous.
            let probedFamilies: [ProjectEcosystems] = [.java, .go, .python, .node].filter {
                effectiveEcosystems.contains($0)
            }
            if probedFamilies.count > 1 {
                buildSystem = .mixed
            } else if effectiveEcosystems.contains(.go) {
                buildSystem = .go
            } else if effectiveEcosystems.contains(.python) {
                buildSystem = .python
            } else if effectiveEcosystems.contains(.node) {
                buildSystem = .node
            } else {
                buildSystem = .plainFolder
            }
        }

        let projectName = standardizedURL.lastPathComponent.isEmpty
            ? standardizedURL.path
            : standardizedURL.lastPathComponent

        return JavaProjectInfo(
            rootURL: standardizedURL,
            name: projectName,
            detectedMarkers: detectedMarkers,
            buildSystem: buildSystem,
            ecosystems: detectedEcosystems
        )
    }
}
