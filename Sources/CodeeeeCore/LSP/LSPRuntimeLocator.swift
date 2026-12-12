import Foundation

public struct LSPLaunchConfiguration: Equatable, Sendable {
    public let language: SupportedLanguageID
    public let executableURL: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let initializationOptions: JSONValue?
    public let workspaceConfiguration: [String: JSONValue]?

    public init(
        language: SupportedLanguageID,
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        initializationOptions: JSONValue? = nil,
        workspaceConfiguration: [String: JSONValue]? = nil
    ) {
        self.language = language
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
        self.initializationOptions = initializationOptions
        self.workspaceConfiguration = workspaceConfiguration
    }
}

public enum PyrightConfigurationPolicy {
    public static let defaultExcludes: [String] = [
        "**/__pycache__",
        "**/node_modules",
        "**/.*",
        "**/.venv",
        "**/venv",
        "**/.tox",
        "**/.pytest_cache",
        "**/.mypy_cache",
        "**/.ruff_cache",
        "**/dist",
        "**/build",
        "**/htmlcov",
        "**/js_tests"
    ]

    public static func excludePatterns(
        for projectRootURL: URL?,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        largeTestDirectoryFileThreshold: Int = 500
    ) -> [String] {
        var excludes = defaultExcludes
        var seen = Set(excludes)

        func appendUnique(_ pattern: String) {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            excludes.append(trimmed)
        }

        if let root = projectRootURL?.standardizedFileURL {
            let fm = FileManager.default
            let hasExplicitPyrightConfig = fm.fileExists(atPath: root.appendingPathComponent("pyrightconfig.json").path)
            if !hasExplicitPyrightConfig {
                for docDir in ["docs", "doc"] {
                    let docURL = root.appendingPathComponent(docDir, isDirectory: true)
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: docURL.path, isDirectory: &isDir),
                       isDir.boolValue,
                       !fm.fileExists(atPath: docURL.appendingPathComponent("__init__.py").path) {
                        appendUnique(docDir)
                    }
                }

                let includeLargeTests = (environment["CODEEEE_PYRIGHT_INCLUDE_TESTS"] == "1")
                    || (environment["CODEVIEWER_PYRIGHT_INCLUDE_TESTS"] == "1")
                if !includeLargeTests {
                    for testDir in ["tests", "test"] {
                        let testURL = root.appendingPathComponent(testDir, isDirectory: true)
                        var isDir: ObjCBool = false
                        if fm.fileExists(atPath: testURL.path, isDirectory: &isDir),
                           isDir.boolValue,
                           exceedsFileCountThreshold(testURL, threshold: largeTestDirectoryFileThreshold, fileManager: fm) {
                            appendUnique(testDir)
                        }
                    }
                }
            }
        }

        let extraRaw = environment["CODEEEE_PYRIGHT_EXCLUDE"] ?? environment["CODEVIEWER_PYRIGHT_EXCLUDE"]
        if let extraRaw {
            for item in extraRaw.split(separator: ",") {
                appendUnique(String(item))
            }
        }

        return excludes
    }

    public static func workspaceConfiguration(
        for projectRootURL: URL?,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: JSONValue] {
        let excludes = excludePatterns(for: projectRootURL, environment: environment)
        return [
            "python": .object([
                "analysis": .object([
                    "exclude": .array(excludes.map { .string($0) }),
                    "diagnosticMode": .string("openFilesOnly"),
                    "typeCheckingMode": .string("off"),
                    "autoSearchPaths": .bool(true),
                    "autoImportCompletions": .bool(false)
                ])
            ]),
            "pyright": .object([
                "openFilesOnly": .bool(true),
                "typeCheckingMode": .string("off"),
                "disableOrganizeImports": .bool(true)
            ])
        ]
    }

    private static func exceedsFileCountThreshold(
        _ directoryURL: URL,
        threshold: Int,
        fileManager: FileManager
    ) -> Bool {
        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }
        var count = 0
        for case let fileURL as URL in enumerator {
            if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                count += 1
                if count > threshold {
                    return true
                }
            }
        }
        return false
    }
}

public enum LSPRuntimeError: Error, Equatable, LocalizedError {
    case unsupportedLanguage(SupportedLanguageID)
    case serverNotFound(language: SupportedLanguageID, hint: String)
    case nodeRuntimeNotFound(language: SupportedLanguageID)

    public var errorDescription: String? {
        switch self {
        case .unsupportedLanguage(let language):
            return "\(language.displayName) should use its dedicated language server."
        case .serverNotFound(let language, let hint):
            return "\(language.serverDisplayName) not found. \(hint)"
        case .nodeRuntimeNotFound(let language):
            return "Node.js runtime not found for \(language.serverDisplayName). Install Node.js (Homebrew, fnm, or nvm)."
        }
    }
}

public struct LSPRuntimeLocator: Sendable {
    public init() {}

    public func locate(
        for language: SupportedLanguageID,
        projectRootURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        currentWorkingDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> LSPLaunchConfiguration {
        switch language {
        case .java:
            throw LSPRuntimeError.unsupportedLanguage(.java)
        case .go:
            return try locateGopls(
                environment: environment,
                bundleResourceURL: bundleResourceURL,
                currentWorkingDirectoryURL: currentWorkingDirectoryURL,
                homeDirectoryURL: homeDirectoryURL
            )
        case .node:
            return try locateTypeScriptServer(
                projectRootURL: projectRootURL,
                environment: environment,
                bundleResourceURL: bundleResourceURL,
                currentWorkingDirectoryURL: currentWorkingDirectoryURL,
                homeDirectoryURL: homeDirectoryURL
            )
        case .python:
            return try locatePyright(
                projectRootURL: projectRootURL,
                environment: environment,
                bundleResourceURL: bundleResourceURL,
                currentWorkingDirectoryURL: currentWorkingDirectoryURL,
                homeDirectoryURL: homeDirectoryURL
            )
        }
    }

    public func locateNodeExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_NODE_BIN", "CODEVIEWER_NODE_BIN"],
            in: environment
        ), fm.isExecutableFile(atPath: custom) {
            return URL(fileURLWithPath: custom).standardizedFileURL
        }

        if let fromPath = findExecutableInPATH("node", environment: environment) {
            return fromPath
        }

        var candidates: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin/node"),
            URL(fileURLWithPath: "/usr/local/bin/node")
        ]

        candidates.append(contentsOf: versionedBinaries(
            in: URL(fileURLWithPath: "/opt/homebrew/opt", isDirectory: true),
            matchingPrefix: "node",
            subpath: "bin/node",
            fileManager: fm
        ))
        candidates.append(contentsOf: versionedBinaries(
            in: homeDirectoryURL.appendingPathComponent(".local/share/fnm/node-versions", isDirectory: true),
            matchingPrefix: nil,
            subpath: "installation/bin/node",
            fileManager: fm
        ))
        candidates.append(contentsOf: versionedBinaries(
            in: homeDirectoryURL.appendingPathComponent("Library/Application Support/fnm/node-versions", isDirectory: true),
            matchingPrefix: nil,
            subpath: "installation/bin/node",
            fileManager: fm
        ))
        candidates.append(contentsOf: versionedBinaries(
            in: homeDirectoryURL.appendingPathComponent(".nvm/versions/node", isDirectory: true),
            matchingPrefix: nil,
            subpath: "bin/node",
            fileManager: fm
        ))
        candidates.append(homeDirectoryURL.appendingPathComponent(".volta/bin/node"))

        for candidate in candidates {
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate.standardizedFileURL
            }
        }

        // Last resort: check a bounded slice of fnm_multishells if no standard location matched.
        let multishellsDir = homeDirectoryURL.appendingPathComponent(".local/state/fnm_multishells", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(at: multishellsDir, includingPropertiesForKeys: nil) {
            for entry in entries.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).prefix(16) {
                let candidate = entry.appendingPathComponent("bin/node")
                if fm.isExecutableFile(atPath: candidate.path) {
                    return candidate.standardizedFileURL
                }
            }
        }

        return nil
    }

    public func locateGoExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_GO_BIN", "CODEVIEWER_GO_BIN"],
            in: environment
        ), fm.isExecutableFile(atPath: custom) {
            return URL(fileURLWithPath: custom).standardizedFileURL
        }
        if let fromPath = findExecutableInPATH("go", environment: environment) {
            return fromPath
        }
        let candidates: [URL] = [
            homeDirectoryURL.appendingPathComponent(".local/go/bin/go"),
            URL(fileURLWithPath: "/usr/local/go/bin/go"),
            URL(fileURLWithPath: "/opt/homebrew/bin/go"),
            URL(fileURLWithPath: "/usr/local/bin/go"),
            homeDirectoryURL.appendingPathComponent("go/bin/go")
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }?.standardizedFileURL
    }

    public func locatePythonExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_PYTHON_BIN", "CODEVIEWER_PYTHON_BIN"],
            in: environment
        ), fm.isExecutableFile(atPath: custom) {
            return URL(fileURLWithPath: custom).standardizedFileURL
        }
        if let fromPath = findExecutableInPATH("python3", environment: environment) {
            return fromPath
        }
        let candidates: [URL] = [
            homeDirectoryURL.appendingPathComponent(".local/bin/python3"),
            URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            URL(fileURLWithPath: "/usr/local/bin/python3"),
            URL(fileURLWithPath: "/usr/bin/python3")
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }?.standardizedFileURL
    }

    private func locateGopls(
        environment: [String: String],
        bundleResourceURL: URL?,
        currentWorkingDirectoryURL: URL,
        homeDirectoryURL: URL
    ) throws -> LSPLaunchConfiguration {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_GOPLS_BIN", "CODEVIEWER_GOPLS_BIN"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: custom))
        }
        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("bin/gopls"))
            candidates.append(bundleResourceURL.appendingPathComponent("lsp-runtimes/bin/gopls"))
        }
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "lsp-runtimes/bin/gopls",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/lsp-runtimes/bin/gopls"))
        if let fromPath = findExecutableInPATH("gopls", environment: environment) {
            candidates.append(fromPath)
        }
        candidates.append(homeDirectoryURL.appendingPathComponent("go/bin/gopls"))
        candidates.append(homeDirectoryURL.appendingPathComponent(".local/go/bin/gopls"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/gopls"))
        candidates.append(URL(fileURLWithPath: "/usr/local/go/bin/gopls"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/gopls"))

        guard let goplsURL = candidates.first(where: { fm.isExecutableFile(atPath: $0.path) })?.standardizedFileURL else {
            throw LSPRuntimeError.serverNotFound(
                language: .go,
                hint: "Install with: go install golang.org/x/tools/gopls@latest"
            )
        }

        var extraDirs: [String] = []
        if let goURL = locateGoExecutable(environment: environment, homeDirectoryURL: homeDirectoryURL) {
            extraDirs.append(goURL.deletingLastPathComponent().path)
        }
        extraDirs.append(goplsURL.deletingLastPathComponent().path)
        extraDirs.append(contentsOf: [
            homeDirectoryURL.appendingPathComponent(".local/go/bin").path,
            homeDirectoryURL.appendingPathComponent("go/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/go/bin",
            "/usr/local/bin"
        ])

        let mergedEnv = enrichedEnvironment(base: environment, prependingPathDirs: extraDirs)
        return LSPLaunchConfiguration(
            language: .go,
            executableURL: goplsURL,
            arguments: [],
            environment: mergedEnv
        )
    }

    private func locateTypeScriptServer(
        projectRootURL: URL?,
        environment: [String: String],
        bundleResourceURL: URL?,
        currentWorkingDirectoryURL: URL,
        homeDirectoryURL: URL
    ) throws -> LSPLaunchConfiguration {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_TSLS_BIN", "CODEVIEWER_TSLS_BIN"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: custom))
        }
        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("lsp-runtimes/node_modules/.bin/typescript-language-server"))
        }
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "lsp-runtimes/node_modules/.bin/typescript-language-server",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(
            currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/lsp-runtimes/node_modules/.bin/typescript-language-server")
        )
        if let projectRootURL {
            candidates.append(
                projectRootURL.appendingPathComponent("node_modules/.bin/typescript-language-server")
            )
        }
        if let fromPath = findExecutableInPATH("typescript-language-server", environment: environment) {
            candidates.append(fromPath)
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/typescript-language-server"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/typescript-language-server"))
        candidates.append(contentsOf: versionedBinaries(
            in: homeDirectoryURL.appendingPathComponent(".local/share/fnm/node-versions", isDirectory: true),
            matchingPrefix: nil,
            subpath: "installation/bin/typescript-language-server",
            fileManager: fm
        ))

        guard let serverEntry = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else {
            throw LSPRuntimeError.serverNotFound(
                language: .node,
                hint: "Run ./Scripts/vendor-lsp-servers.sh to install typescript-language-server."
            )
        }

        let resolvedEntry = serverEntry.standardizedFileURL.resolvingSymlinksInPath()
        let nodeURL = locateNodeExecutable(environment: environment, homeDirectoryURL: homeDirectoryURL)

        var extraDirs: [String] = []
        if let nodeURL {
            extraDirs.append(nodeURL.deletingLastPathComponent().path)
        }
        extraDirs.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin"])
        let mergedEnv = enrichedEnvironment(base: environment, prependingPathDirs: extraDirs)

        let tsserverPath = locateTSServerJS(
            serverEntryURL: resolvedEntry,
            projectRootURL: projectRootURL,
            environment: environment,
            bundleResourceURL: bundleResourceURL,
            currentWorkingDirectoryURL: currentWorkingDirectoryURL,
            homeDirectoryURL: homeDirectoryURL
        )

        var initOpts: JSONValue? = nil
        if let tsserverPath {
            initOpts = .object([
                "tsserver": .object([
                    "path": .string(tsserverPath)
                ])
            ])
        }

        if isNodeScript(resolvedEntry) {
            guard let nodeURL else {
                throw LSPRuntimeError.nodeRuntimeNotFound(language: .node)
            }
            return LSPLaunchConfiguration(
                language: .node,
                executableURL: nodeURL,
                arguments: [resolvedEntry.path, "--stdio"],
                environment: mergedEnv,
                initializationOptions: initOpts
            )
        }

        return LSPLaunchConfiguration(
            language: .node,
            executableURL: resolvedEntry,
            arguments: ["--stdio"],
            environment: mergedEnv,
            initializationOptions: initOpts
        )
    }

    private func locateTSServerJS(
        serverEntryURL: URL,
        projectRootURL: URL?,
        environment: [String: String],
        bundleResourceURL: URL?,
        currentWorkingDirectoryURL: URL,
        homeDirectoryURL: URL
    ) -> String? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_TSSERVER_JS", "CODEVIEWER_TSSERVER_JS"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: custom))
        }
        if let projectRootURL {
            candidates.append(projectRootURL.appendingPathComponent("node_modules/typescript/lib/tsserver.js"))
        }

        // Sibling node_modules/typescript relative to cached typescript-language-server
        let cacheNodeModules = serverEntryURL
            .deletingLastPathComponent() // lib
            .deletingLastPathComponent() // typescript-language-server
            .deletingLastPathComponent() // node_modules
        candidates.append(cacheNodeModules.appendingPathComponent("typescript/lib/tsserver.js"))

        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("lsp-runtimes/node_modules/typescript/lib/tsserver.js"))
        }
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "lsp-runtimes/node_modules/typescript/lib/tsserver.js",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(
            currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/lsp-runtimes/node_modules/typescript/lib/tsserver.js")
        )

        return candidates.first { fm.fileExists(atPath: $0.path) }?.standardizedFileURL.path
    }

    private func locatePyright(
        projectRootURL: URL?,
        environment: [String: String],
        bundleResourceURL: URL?,
        currentWorkingDirectoryURL: URL,
        homeDirectoryURL: URL
    ) throws -> LSPLaunchConfiguration {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_PYRIGHT_BIN", "CODEVIEWER_PYRIGHT_BIN"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: custom))
        }
        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("lsp-runtimes/node_modules/.bin/pyright-langserver"))
        }
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "lsp-runtimes/node_modules/.bin/pyright-langserver",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(
            currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/lsp-runtimes/node_modules/.bin/pyright-langserver")
        )
        if let projectRootURL {
            candidates.append(projectRootURL.appendingPathComponent(".venv/bin/pyright-langserver"))
            candidates.append(projectRootURL.appendingPathComponent("venv/bin/pyright-langserver"))
            candidates.append(projectRootURL.appendingPathComponent("node_modules/.bin/pyright-langserver"))
        }
        if let fromPath = findExecutableInPATH("pyright-langserver", environment: environment) {
            candidates.append(fromPath)
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/pyright-langserver"))
        candidates.append(homeDirectoryURL.appendingPathComponent(".local/bin/pyright-langserver"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/pyright-langserver"))

        guard let serverEntry = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else {
            throw LSPRuntimeError.serverNotFound(
                language: .python,
                hint: "Run ./Scripts/vendor-lsp-servers.sh to install pyright."
            )
        }

        let resolvedEntry = serverEntry.standardizedFileURL.resolvingSymlinksInPath()
        let nodeURL = locateNodeExecutable(environment: environment, homeDirectoryURL: homeDirectoryURL)

        var extraDirs: [String] = []
        if let nodeURL {
            extraDirs.append(nodeURL.deletingLastPathComponent().path)
        }
        if let pythonURL = locatePythonExecutable(environment: environment, homeDirectoryURL: homeDirectoryURL) {
            extraDirs.append(pythonURL.deletingLastPathComponent().path)
        }
        if let projectRootURL {
            let venvBin = projectRootURL.appendingPathComponent(".venv/bin").path
            if fm.fileExists(atPath: venvBin) {
                extraDirs.append(venvBin)
            }
        }
        extraDirs.append(contentsOf: [
            homeDirectoryURL.appendingPathComponent(".local/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ])

        let mergedEnv = enrichedEnvironment(base: environment, prependingPathDirs: extraDirs)
        let workspaceConfig = PyrightConfigurationPolicy.workspaceConfiguration(
            for: projectRootURL,
            environment: environment
        )

        if isNodeScript(resolvedEntry) {
            guard let nodeURL else {
                throw LSPRuntimeError.nodeRuntimeNotFound(language: .python)
            }
            return LSPLaunchConfiguration(
                language: .python,
                executableURL: nodeURL,
                arguments: [resolvedEntry.path, "--stdio"],
                environment: mergedEnv,
                workspaceConfiguration: workspaceConfig
            )
        }

        return LSPLaunchConfiguration(
            language: .python,
            executableURL: resolvedEntry,
            arguments: ["--stdio"],
            environment: mergedEnv,
            workspaceConfiguration: workspaceConfig
        )
    }

    private func isNodeScript(_ fileURL: URL) -> Bool {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "js" || ext == "mjs" || ext == "cjs" {
            return true
        }
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return false
        }
        defer { try? handle.close() }
        let prefixData = handle.readData(ofLength: 128)
        let prefix = String(decoding: prefixData, as: UTF8.self)
        return prefix.hasPrefix("#!") && prefix.contains("node")
    }

    private func findExecutableInPATH(_ name: String, environment: [String: String]) -> URL? {
        guard let rawPath = environment["PATH"], !rawPath.isEmpty else { return nil }
        let fm = FileManager.default
        for dir in rawPath.split(separator: ":", omittingEmptySubsequences: true) {
            let candidate = URL(fileURLWithPath: String(dir), isDirectory: true).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate.standardizedFileURL
            }
        }
        return nil
    }

    private func versionedBinaries(
        in directory: URL,
        matchingPrefix prefix: String?,
        subpath: String,
        fileManager: FileManager
    ) -> [URL] {
        guard let entries = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return entries
            .filter { entry in
                guard let prefix else { return true }
                return entry.lastPathComponent.hasPrefix(prefix)
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
            .map { $0.appendingPathComponent(subpath) }
    }

    private func enrichedEnvironment(
        base: [String: String],
        prependingPathDirs: [String]
    ) -> [String: String] {
        var env = base
        var orderedDirs: [String] = []
        var seen: Set<String> = []

        func appendIfValid(_ dir: String) {
            let trimmed = dir.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            orderedDirs.append(trimmed)
        }

        for dir in prependingPathDirs {
            appendIfValid(dir)
        }
        if let existing = base["PATH"] {
            for dir in existing.split(separator: ":", omittingEmptySubsequences: true) {
                appendIfValid(String(dir))
            }
        }
        appendIfValid("/usr/bin")
        appendIfValid("/bin")
        appendIfValid("/usr/sbin")
        appendIfValid("/sbin")

        env["PATH"] = orderedDirs.joined(separator: ":")
        return env
    }
}
