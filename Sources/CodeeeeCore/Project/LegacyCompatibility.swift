import Foundation

public enum LegacyCompatibility {
    public static let legacyBundleIdentifier = "dev.codeeee.CodeViewer"
    public static let currentCacheDirectoryName = "Codeeee"
    public static let legacyCacheDirectoryName = "CodeViewer"

    /// Migrates a persisted preference value from legacy `CodeViewer.*` keys (and the old
    /// `dev.codeeee.CodeViewer` defaults domain when using `UserDefaults.standard`) to `Codeeee.*`.
    public static func migrateUserDefaultsIfNeeded(
        newKey: String,
        legacyKey: String,
        in defaults: UserDefaults,
        legacySuiteName: String? = legacyBundleIdentifier
    ) {
        guard defaults.object(forKey: newKey) == nil else {
            return
        }

        if let valueInSameDomain = defaults.object(forKey: legacyKey) {
            defaults.set(valueInSameDomain, forKey: newKey)
            return
        }

        guard defaults === UserDefaults.standard,
              let legacySuiteName,
              Bundle.main.bundleIdentifier != legacySuiteName,
              let legacyDefaults = UserDefaults(suiteName: legacySuiteName)
        else {
            return
        }

        if let migrated = legacyDefaults.object(forKey: newKey) ?? legacyDefaults.object(forKey: legacyKey) {
            defaults.set(migrated, forKey: newKey)
        }
    }

    /// Returns ordered cache candidates prioritizing `~/Library/Caches/Codeeee/<subpath>`
    /// and falling back to `~/Library/Caches/CodeViewer/<subpath>`.
    public static func cacheCandidateURLs(
        subpath: String,
        homeDirectoryURL: URL,
        isDirectory: Bool = false
    ) -> [URL] {
        [
            homeDirectoryURL
                .appendingPathComponent("Library/Caches/\(currentCacheDirectoryName)/\(subpath)", isDirectory: isDirectory),
            homeDirectoryURL
                .appendingPathComponent("Library/Caches/\(legacyCacheDirectoryName)/\(subpath)", isDirectory: isDirectory)
        ]
    }

    public static func firstEnvironmentValue(
        _ keys: [String],
        in environment: [String: String]
    ) -> String? {
        for key in keys {
            if let value = environment[key], !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
