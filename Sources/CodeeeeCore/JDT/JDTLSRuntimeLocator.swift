import Foundation

public struct JDTLSRuntimeConfiguration: Equatable, Sendable {
    public let javaExecutableURL: URL
    public let jdtlsRootURL: URL
    public let launcherJarURL: URL
    public let configDirectoryURL: URL

    public init(
        javaExecutableURL: URL,
        jdtlsRootURL: URL,
        launcherJarURL: URL,
        configDirectoryURL: URL
    ) {
        self.javaExecutableURL = javaExecutableURL
        self.jdtlsRootURL = jdtlsRootURL
        self.launcherJarURL = launcherJarURL
        self.configDirectoryURL = configDirectoryURL
    }

    public func launchArguments(workspaceDataURL: URL) -> [String] {
        [
            "-Declipse.application=org.eclipse.jdt.ls.core.id1",
            "-Dosgi.bundles.defaultStartLevel=4",
            "-Declipse.product=org.eclipse.jdt.ls.core.product",
            "-Dosgi.checkConfiguration=true",
            "-Dosgi.sharedConfiguration.area=\(configDirectoryURL.path)",
            "-Dosgi.sharedConfiguration.area.readOnly=true",
            "-Dosgi.configuration.cascaded=true",
            "-Djdk.xml.maxGeneralEntitySizeLimit=0",
            "-Djdk.xml.totalEntitySizeLimit=0",
            "-Dlog.level=WARN",
            "-Xmx2G",
            "--add-modules=ALL-SYSTEM",
            "--add-opens", "java.base/java.util=ALL-UNNAMED",
            "--add-opens", "java.base/java.lang=ALL-UNNAMED",
            "-jar", launcherJarURL.path,
            "-data", workspaceDataURL.path
        ]
    }
}

public enum JDTLSRuntimeError: Error, Equatable, LocalizedError {
    case javaNotFound
    case jdtlsNotFound(searchedPaths: [String])
    case missingConfigDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .javaNotFound:
            return "JDK (java) executable not found. Install JDK 21+ or bundle a JDK runtime."
        case .jdtlsNotFound(let searchedPaths):
            return "Eclipse JDT LS not found. Run ./Scripts/vendor-jdtls.sh. Searched: \(searchedPaths.joined(separator: ", "))"
        case .missingConfigDirectory(let path):
            return "JDT LS macOS configuration folder not found under \(path)"
        }
    }
}

public struct JDTLSRuntimeLocator: Sendable {
    public init() {}

    public func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        currentWorkingDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> JDTLSRuntimeConfiguration {
        let javaURL = try locateJavaExecutable(
            environment: environment,
            bundleResourceURL: bundleResourceURL,
            currentWorkingDirectoryURL: currentWorkingDirectoryURL,
            homeDirectoryURL: homeDirectoryURL
        )
        let (jdtlsRoot, launcherJar, configDir) = try locateJDTLS(
            environment: environment,
            bundleResourceURL: bundleResourceURL,
            currentWorkingDirectoryURL: currentWorkingDirectoryURL,
            homeDirectoryURL: homeDirectoryURL
        )
        return JDTLSRuntimeConfiguration(
            javaExecutableURL: javaURL,
            jdtlsRootURL: jdtlsRoot,
            launcherJarURL: launcherJar,
            configDirectoryURL: configDir
        )
    }

    public func locateJavaExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        currentWorkingDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let customJavaHome = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_JAVA_HOME", "CODEVIEWER_JAVA_HOME"],
            in: environment
        ) {
            candidates.append(URL(fileURLWithPath: customJavaHome).appendingPathComponent("bin/java"))
        }
        if let bundleResourceURL {
            candidates.append(bundleResourceURL.appendingPathComponent("JDK/Contents/Home/bin/java"))
            candidates.append(bundleResourceURL.appendingPathComponent("jdk/Contents/Home/bin/java"))
        }

        // Cached / local vendored JDK runtime (prefer ~/Library/Caches/Codeeee, fallback to CodeViewer)
        candidates.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "jdk-runtime/bin/java",
            homeDirectoryURL: homeDirectoryURL
        ))
        candidates.append(
            currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/jdk/bin/java")
        )

        if let javaHome = environment["JAVA_HOME"], !javaHome.isEmpty {
            candidates.append(URL(fileURLWithPath: javaHome).appendingPathComponent("bin/java"))
        }

        // Standard macOS Adoptium / Temurin / Homebrew / system JDK locations
        let jvmRoot = URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines", isDirectory: true)
        if let jdks = try? fm.contentsOfDirectory(at: jvmRoot, includingPropertiesForKeys: nil) {
            for jdk in jdks.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
                candidates.append(jdk.appendingPathComponent("Contents/Home/bin/java"))
            }
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/opt/openjdk@21/bin/java"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/opt/openjdk/bin/java"))
        candidates.append(URL(fileURLWithPath: "/usr/bin/java"))

        for candidate in candidates {
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw JDTLSRuntimeError.javaNotFound
    }

    public func locateJDTLS(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        currentWorkingDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> (root: URL, launcherJar: URL, configDir: URL) {
        let fm = FileManager.default
        var searchRoots: [URL] = []

        if let custom = LegacyCompatibility.firstEnvironmentValue(
            ["CODEEEE_JDTLS_HOME", "CODEVIEWER_JDTLS_HOME"],
            in: environment
        ) {
            searchRoots.append(URL(fileURLWithPath: custom, isDirectory: true))
        }
        if let bundleResourceURL {
            searchRoots.append(bundleResourceURL.appendingPathComponent("JDTLS", isDirectory: true))
            searchRoots.append(bundleResourceURL.appendingPathComponent("jdtls", isDirectory: true))
        }

        searchRoots.append(contentsOf: LegacyCompatibility.cacheCandidateURLs(
            subpath: "jdtls-runtime",
            homeDirectoryURL: homeDirectoryURL,
            isDirectory: true
        ))

        searchRoots.append(
            currentWorkingDirectoryURL.appendingPathComponent(".local-runtime/jdtls", isDirectory: true)
        )

        // Check VS Code Java extension if installed
        let vscodeExtDir = homeDirectoryURL.appendingPathComponent(".vscode/extensions", isDirectory: true)
        if let exts = try? fm.contentsOfDirectory(at: vscodeExtDir, includingPropertiesForKeys: nil) {
            for ext in exts where ext.lastPathComponent.hasPrefix("redhat.java-") {
                searchRoots.append(ext.appendingPathComponent("server", isDirectory: true))
            }
        }

        searchRoots.append(URL(fileURLWithPath: "/opt/homebrew/opt/jdtls/libexec", isDirectory: true))

        for root in searchRoots {
            if let resolved = resolveJDTLSInstallation(at: root) {
                return resolved
            }
        }

        throw JDTLSRuntimeError.jdtlsNotFound(searchedPaths: searchRoots.map(\.path))
    }

    private func resolveJDTLSInstallation(at root: URL) -> (root: URL, launcherJar: URL, configDir: URL)? {
        let fm = FileManager.default
        let pluginsDir = root.appendingPathComponent("plugins", isDirectory: true)
        guard let pluginFiles = try? fm.contentsOfDirectory(at: pluginsDir, includingPropertiesForKeys: nil) else {
            return nil
        }

        guard let launcherJar = pluginFiles.first(where: {
            $0.lastPathComponent.hasPrefix("org.eclipse.equinox.launcher_") && $0.pathExtension == "jar"
        }) else {
            return nil
        }

        #if arch(arm64)
        let configCandidates = ["config_mac_arm", "config_mac"]
        #else
        let configCandidates = ["config_mac", "config_mac_arm"]
        #endif

        for configName in configCandidates {
            let candidate = root.appendingPathComponent(configName, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                return (root, launcherJar, candidate)
            }
        }
        return nil
    }
}
