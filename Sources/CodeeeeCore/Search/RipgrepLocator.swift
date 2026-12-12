import Foundation

public struct RipgrepLocator: Sendable {
    public init() {}

    public func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        currentWorkingDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let overridePath = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_RG_PATH", "CODEVIEWER_RG_PATH"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: overridePath))
        }
        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("bin/rg"))
        }
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "bin/rg",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/bin/rg"))

        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(URL(fileURLWithPath: String(dir)).appendingPathComponent("rg"))
            }
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/rg"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/rg"))

        for candidate in candidates {
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate.standardizedFileURL
            }
        }
        return nil
    }
}
