import Foundation
import Observation

public struct RecentProjectEntry: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { rootPath }
    public let rootPath: String
    public let name: String
    public let buildSystem: BuildSystemKind
    public let lastOpenedAt: Date

    public var rootURL: URL {
        URL(fileURLWithPath: rootPath, isDirectory: true).standardizedFileURL
    }

    public init(
        rootPath: String,
        name: String,
        buildSystem: BuildSystemKind,
        lastOpenedAt: Date = Date()
    ) {
        self.rootPath = URL(fileURLWithPath: rootPath, isDirectory: true).standardizedFileURL.path
        self.name = name
        self.buildSystem = buildSystem
        self.lastOpenedAt = lastOpenedAt
    }

    public init(project: JavaProjectInfo, lastOpenedAt: Date = Date()) {
        self.init(
            rootPath: project.rootURL.standardizedFileURL.path,
            name: project.name,
            buildSystem: project.buildSystem,
            lastOpenedAt: lastOpenedAt
        )
    }

    public func abbreviatedPath(homeDirectory: String = NSHomeDirectory()) -> String {
        guard !homeDirectory.isEmpty else { return rootPath }
        if rootPath == homeDirectory {
            return "~"
        }
        let prefix = homeDirectory.hasSuffix("/") ? homeDirectory : homeDirectory + "/"
        if rootPath.hasPrefix(prefix) {
            return "~/" + rootPath.dropFirst(prefix.count)
        }
        return rootPath
    }

    public var badgeInitials: String {
        Self.initials(for: name)
    }

    public var badgeColorHex: String {
        Self.badgeColorHex(for: rootPath)
    }

    public func relativeTimeText(referenceDate: Date = Date()) -> String {
        let elapsed = max(0, referenceDate.timeIntervalSince(lastOpenedAt))
        if elapsed < 60 { return "Just now" }
        let minutes = Int(elapsed / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        if days < 30 { return "\(days)d ago" }
        let months = days / 30
        return "\(months)mo ago"
    }

    public static func initials(for name: String) -> String {
        let parts = name
            .split { !$0.isLetter && !$0.isNumber }
            .filter { !$0.isEmpty }
        if parts.count >= 2,
           let first = parts[0].first,
           let second = parts[1].first {
            return String([first, second]).uppercased()
        }
        let alphanumeric = name.filter { $0.isLetter || $0.isNumber }
        if alphanumeric.count >= 2 {
            return String(alphanumeric.prefix(2)).uppercased()
        }
        if let first = alphanumeric.first ?? name.first {
            return String(first).uppercased()
        }
        return "JP"
    }

    private static let badgePaletteHexes: [String] = [
        "#3574F0",
        "#56A8F5",
        "#57965C",
        "#C77D55",
        "#A368B8",
        "#2E8B8B"
    ]

    public static func badgeColorHex(for seed: String) -> String {
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return badgePaletteHexes[Int(hash % UInt64(badgePaletteHexes.count))]
    }
}

public struct RecentProjectsStore: Sendable {
    public static let defaultKey = "CodeViewer.RecentProjects"
    public static let defaultMaxEntries = 20

    private let key: String
    private let maxEntries: Int

    public init(
        key: String = RecentProjectsStore.defaultKey,
        maxEntries: Int = RecentProjectsStore.defaultMaxEntries
    ) {
        self.key = key
        self.maxEntries = max(1, maxEntries)
    }

    public func load(from defaults: UserDefaults = .standard) -> [RecentProjectEntry] {
        guard let data = defaults.data(forKey: key) else {
            return []
        }
        guard let decoded = try? JSONDecoder().decode([RecentProjectEntry].self, from: data) else {
            return []
        }
        return deduplicatedAndSorted(decoded)
    }

    @discardableResult
    public func record(
        _ project: JavaProjectInfo,
        openedAt: Date = Date(),
        in defaults: UserDefaults = .standard
    ) -> [RecentProjectEntry] {
        var existing = load(from: defaults)
        let entry = RecentProjectEntry(project: project, lastOpenedAt: openedAt)
        existing.removeAll { $0.rootPath == entry.rootPath }
        existing.insert(entry, at: 0)
        let trimmed = Array(existing.prefix(maxEntries))
        save(trimmed, to: defaults)
        return trimmed
    }

    @discardableResult
    public func remove(path: String, from defaults: UserDefaults = .standard) -> [RecentProjectEntry] {
        let standardizedPath = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        var existing = load(from: defaults)
        existing.removeAll { $0.rootPath == standardizedPath || $0.rootPath == path }
        save(existing, to: defaults)
        return existing
    }

    @discardableResult
    public func pruneMissing(
        fileManager: FileManager = .default,
        from defaults: UserDefaults = .standard
    ) -> [RecentProjectEntry] {
        let existing = load(from: defaults)
        let filtered = existing.filter { entry in
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: entry.rootPath, isDirectory: &isDir) && isDir.boolValue
        }
        save(filtered, to: defaults)
        return filtered
    }

    public func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    private func save(_ entries: [RecentProjectEntry], to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: key)
        }
    }

    private func deduplicatedAndSorted(_ entries: [RecentProjectEntry]) -> [RecentProjectEntry] {
        var seen: Set<String> = []
        var unique: [RecentProjectEntry] = []
        for entry in entries.sorted(by: { $0.lastOpenedAt > $1.lastOpenedAt }) {
            if seen.insert(entry.rootPath).inserted {
                unique.append(entry)
            }
            if unique.count >= maxEntries {
                break
            }
        }
        return unique
    }
}

@Observable
@MainActor
public final class ProjectWorkspaceSession: Identifiable {
    public nonisolated var id: String { project.rootURL.standardizedFileURL.path }

    public let project: JavaProjectInfo
    public var rootNode: FileTreeNode?
    public var selectedTreeURL: URL?

    public var tabs: [DocumentTab] = []
    public var activeTabID: String?
    public var navigationHistory = NavigationHistory()

    public var indexedFiles: [IndexedFileEntry] = []
    public var languageServices: [SupportedLanguageID: any LanguageServerProtocol] = [:]
    public var languageStatuses: [SupportedLanguageID: JDTLSServiceStatus] = [:]
    public var languageLifecycleTasks: [SupportedLanguageID: Task<Void, Never>] = [:]
    public var fileIndexTask: Task<Void, Never>?
    public let attachedSourcesStore: AttachedSourcesStore

    public var jdtlsStatus: JDTLSServiceStatus {
        get { languageStatuses[.java] ?? .stopped }
        set { languageStatuses[.java] = newValue }
    }

    public var jdtlsService: JDTLSService? {
        get { languageServices[.java] as? JDTLSService }
        set {
            if let newValue {
                languageServices[.java] = newValue
            } else {
                languageServices.removeValue(forKey: .java)
            }
        }
    }

    public var jdtlsLifecycleTask: Task<Void, Never>? {
        get { languageLifecycleTasks[.java] }
        set {
            if let newValue {
                languageLifecycleTasks[.java] = newValue
            } else {
                languageLifecycleTasks.removeValue(forKey: .java)
            }
        }
    }

    public func status(for language: SupportedLanguageID) -> JDTLSServiceStatus {
        languageStatuses[language] ?? .stopped
    }

    public func activeServerStatus(for tab: DocumentTab?) -> (language: SupportedLanguageID, status: JDTLSServiceStatus)? {
        if let tab,
           let lang = LanguageDetector.languageServerKind(forMonacoLanguage: tab.language, uri: tab.uri) {
            return (lang, languageStatuses[lang] ?? .stopped)
        }
        for lang in project.primaryLanguages {
            if let status = languageStatuses[lang] {
                return (lang, status)
            }
        }
        if let firstActive = SupportedLanguageID.allCases.first(where: { languageStatuses[$0] != nil }),
           let status = languageStatuses[firstActive] {
            return (firstActive, status)
        }
        if let firstPrimary = project.primaryLanguages.first {
            return (firstPrimary, .stopped)
        }
        return nil
    }

    public var primaryBadgeStatus: JDTLSServiceStatus {
        activeServerStatus(for: activeTab)?.status ?? .stopped
    }

    public var activeTab: DocumentTab? {
        guard let activeTabID else { return nil }
        return tabs.first { $0.uri == activeTabID }
    }

    public var badgeInitials: String {
        RecentProjectEntry.initials(for: project.name)
    }

    public var badgeColorHex: String {
        RecentProjectEntry.badgeColorHex(for: id)
    }

    public init(project: JavaProjectInfo) {
        self.project = project
        self.attachedSourcesStore = AttachedSourcesStore(projectRootURL: project.rootURL)
    }
}

public struct ProjectOpenResult: Equatable, Sendable {
    public let sessionID: String
    public let didCreateNewSession: Bool
    public let activeSessionID: String
}

public struct ProjectCloseResult: Equatable, Sendable {
    public let closedSessionID: String
    public let nextActiveSessionID: String?
    public let remainingCount: Int
}

@Observable
@MainActor
public final class MultiProjectSessionCoordinator {
    public private(set) var sessions: [ProjectWorkspaceSession] = []
    public private(set) var activeSessionID: String?

    public init() {}

    public var activeSession: ProjectWorkspaceSession? {
        guard let activeSessionID else { return nil }
        return sessions.first { $0.id == activeSessionID }
    }

    public func session(for id: String) -> ProjectWorkspaceSession? {
        sessions.first { $0.id == id }
    }

    @discardableResult
    public func openOrActivate(project: JavaProjectInfo) -> ProjectOpenResult {
        let key = project.rootURL.standardizedFileURL.path
        if let existing = sessions.first(where: { $0.id == key }) {
            activeSessionID = existing.id
            return ProjectOpenResult(
                sessionID: existing.id,
                didCreateNewSession: false,
                activeSessionID: existing.id
            )
        }

        let created = ProjectWorkspaceSession(project: project)
        sessions.append(created)
        activeSessionID = created.id
        return ProjectOpenResult(
            sessionID: created.id,
            didCreateNewSession: true,
            activeSessionID: created.id
        )
    }

    @discardableResult
    public func switchToSession(id: String) -> ProjectWorkspaceSession? {
        guard let target = sessions.first(where: { $0.id == id }) else {
            return nil
        }
        activeSessionID = target.id
        return target
    }

    public func nextSessionID(delta: Int) -> String? {
        guard sessions.count > 1,
              let activeSessionID,
              let currentIndex = sessions.firstIndex(where: { $0.id == activeSessionID })
        else {
            return nil
        }
        let count = sessions.count
        let nextIndex = ((currentIndex + delta) % count + count) % count
        return sessions[nextIndex].id
    }

    @discardableResult
    public func closeSession(id: String) -> (session: ProjectWorkspaceSession, result: ProjectCloseResult)? {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        let removed = sessions.remove(at: index)
        if activeSessionID == removed.id {
            if sessions.isEmpty {
                activeSessionID = nil
            } else {
                let nextIndex = min(index, sessions.count - 1)
                activeSessionID = sessions[nextIndex].id
            }
        }
        return (
            removed,
            ProjectCloseResult(
                closedSessionID: removed.id,
                nextActiveSessionID: activeSessionID,
                remainingCount: sessions.count
            )
        )
    }
}
