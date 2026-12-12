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
    public static let defaultKey = "Codeeee.RecentProjects"
    public static let legacyKey = "CodeViewer.RecentProjects"
    public static let defaultMaxEntries = 20

    private let key: String
    private let legacyKey: String?
    private let maxEntries: Int

    public init(
        key: String = RecentProjectsStore.defaultKey,
        legacyKey: String? = RecentProjectsStore.legacyKey,
        maxEntries: Int = RecentProjectsStore.defaultMaxEntries
    ) {
        self.key = key
        self.legacyKey = (key == RecentProjectsStore.defaultKey) ? legacyKey : nil
        self.maxEntries = max(1, maxEntries)
    }

    public func load(from defaults: UserDefaults = .standard) -> [RecentProjectEntry] {
        if let legacyKey {
            LegacyCompatibility.migrateUserDefaultsIfNeeded(newKey: key, legacyKey: legacyKey, in: defaults)
        }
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
    public var languageServiceTokens: [SupportedLanguageID: UUID] = [:]
    public var languageStatuses: [SupportedLanguageID: JDTLSServiceStatus] = [:]
    public var languageLifecycleTasks: [SupportedLanguageID: Task<Void, Never>] = [:]
    public var languageLastUsedAt: [SupportedLanguageID: ContinuousClock.Instant] = [:]
    public var slowStartupLanguages: Set<SupportedLanguageID> = []
    public var languageSlowStartTasks: [SupportedLanguageID: Task<Void, Never>] = [:]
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

    public func isSlowStarting(language: SupportedLanguageID) -> Bool {
        slowStartupLanguages.contains(language) && status(for: language).isIndexingOrStarting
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

public struct LSPInstanceKey: Hashable, Sendable {
    public let sessionID: String
    public let language: SupportedLanguageID

    public init(sessionID: String, language: SupportedLanguageID) {
        self.sessionID = sessionID
        self.language = language
    }
}

public struct LSPLifecyclePolicy: Equatable, Sendable {
    public var maxResidentLSPs: Int
    public var backgroundIdleTimeout: Duration
    public var slowStartupThreshold: Duration

    public init(
        maxResidentLSPs: Int = 2,
        backgroundIdleTimeout: Duration = .seconds(180),
        slowStartupThreshold: Duration = .seconds(15)
    ) {
        self.maxResidentLSPs = max(1, maxResidentLSPs)
        self.backgroundIdleTimeout = backgroundIdleTimeout
        self.slowStartupThreshold = slowStartupThreshold
    }
}

@Observable
@MainActor
public final class MultiProjectSessionCoordinator {
    public private(set) var sessions: [ProjectWorkspaceSession] = []
    public private(set) var activeSessionID: String?
    public let lspPolicy: LSPLifecyclePolicy

    public init(lspPolicy: LSPLifecyclePolicy = LSPLifecyclePolicy()) {
        self.lspPolicy = lspPolicy
    }

    public var activeResidentLSPCount: Int {
        sessions.reduce(0) { $0 + $1.languageServices.count }
    }

    public func touchLSP(
        sessionID: String,
        language: SupportedLanguageID,
        at instant: ContinuousClock.Instant = .now
    ) {
        guard let session = session(for: sessionID),
              session.languageServices[language] != nil
        else {
            return
        }
        session.languageLastUsedAt[language] = instant
    }

    /// Selects least-recently-used LSP instances to evict when resident count exceeds `lspPolicy.maxResidentLSPs`.
    /// Never evicts `protectingKey` or the active session's active tab language; prefers evicting
    /// inactive-session LSPs before secondary languages in the active session.
    public func lruEvictionCandidates(
        protectingKey: LSPInstanceKey? = nil,
        activeTabLanguage: SupportedLanguageID? = nil
    ) -> [LSPInstanceKey] {
        var totalResident = 0
        var candidates: [(key: LSPInstanceKey, isActiveSession: Bool, lastUsed: ContinuousClock.Instant)] = []

        for session in sessions {
            let isActive = (session.id == activeSessionID)
            for language in session.languageServices.keys {
                totalResident += 1
                let key = LSPInstanceKey(sessionID: session.id, language: language)
                if key == protectingKey { continue }
                if isActive, let activeTabLanguage, language == activeTabLanguage { continue }
                let lastUsed = session.languageLastUsedAt[language] ?? .now
                candidates.append((key: key, isActiveSession: isActive, lastUsed: lastUsed))
            }
        }

        let excess = totalResident - lspPolicy.maxResidentLSPs
        guard excess > 0 else { return [] }

        candidates.sort { lhs, rhs in
            if lhs.isActiveSession != rhs.isActiveSession {
                return !lhs.isActiveSession // Inactive sessions are evicted before active session languages
            }
            return lhs.lastUsed < rhs.lastUsed
        }

        return Array(candidates.prefix(excess).map(\.key))
    }

    /// Selects inactive-session LSP instances that have been idle longer than `lspPolicy.backgroundIdleTimeout`.
    public func idleEvictionCandidates(now: ContinuousClock.Instant = .now) -> [LSPInstanceKey] {
        guard lspPolicy.backgroundIdleTimeout > .zero else { return [] }
        var expired: [LSPInstanceKey] = []
        for session in sessions where session.id != activeSessionID {
            for language in session.languageServices.keys {
                let lastUsed = session.languageLastUsedAt[language] ?? now
                if lastUsed.duration(to: now) >= lspPolicy.backgroundIdleTimeout {
                    expired.append(LSPInstanceKey(sessionID: session.id, language: language))
                }
            }
        }
        return expired
    }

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

@MainActor
public final class LSPLifecycleCoordinator {
    public typealias ServiceFactory = @MainActor (SupportedLanguageID, @escaping @Sendable (JDTLSServiceStatus) -> Void) -> any LanguageServerProtocol

    private weak var sessionCoordinator: MultiProjectSessionCoordinator?
    private let serviceFactory: ServiceFactory
    private var idleSweepTask: Task<Void, Never>?
    private var pendingEvictionTasks: [UUID: Task<Void, Never>] = [:]

    public var onStatusUpdated: (@MainActor (ProjectWorkspaceSession, SupportedLanguageID, JDTLSServiceStatus) -> Void)?
    public var onServerReady: (@MainActor (ProjectWorkspaceSession, SupportedLanguageID, any LanguageServerProtocol) async -> Void)?

    public init(
        sessionCoordinator: MultiProjectSessionCoordinator,
        serviceFactory: @escaping ServiceFactory = LSPLifecycleCoordinator.defaultServiceFactory
    ) {
        self.sessionCoordinator = sessionCoordinator
        self.serviceFactory = serviceFactory
    }

    public static func defaultServiceFactory(
        language: SupportedLanguageID,
        onStatus: @escaping @Sendable (JDTLSServiceStatus) -> Void
    ) -> any LanguageServerProtocol {
        switch language {
        case .java:
            return JDTLSService(onStatusChange: onStatus)
        case .go, .python, .node:
            return GenericLSPService(language: language, onStatusChange: onStatus)
        }
    }

    public func stopIdleMonitor() {
        idleSweepTask?.cancel()
        idleSweepTask = nil
    }

    @discardableResult
    public func ensureStarted(
        for language: SupportedLanguageID,
        in session: ProjectWorkspaceSession,
        activeTabLanguage: SupportedLanguageID? = nil
    ) -> any LanguageServerProtocol {
        session.languageLastUsedAt[language] = .now

        if let existing = session.languageServices[language] {
            evictOverflowLSPs(
                protectingKey: LSPInstanceKey(sessionID: session.id, language: language),
                activeTabLanguage: activeTabLanguage
            )
            return existing
        }

        session.languageLifecycleTasks[language]?.cancel()
        session.languageSlowStartTasks[language]?.cancel()
        session.slowStartupLanguages.remove(language)

        let rootURL = session.project.rootURL
        let serviceToken = UUID()
        let onStatus: @Sendable (JDTLSServiceStatus) -> Void = { [weak self, weak session] status in
            Task { @MainActor [weak self, weak session] in
                guard let self, let session else { return }
                guard session.languageServiceTokens[language] == serviceToken else {
                    return
                }
                self.handleStatusChange(status, language: language, for: session)
            }
        }

        let service = serviceFactory(language, onStatus)

        session.languageServices[language] = service
        session.languageServiceTokens[language] = serviceToken
        session.languageStatuses[language] = .starting
        session.languageLastUsedAt[language] = .now

        scheduleSlowStartupTimer(for: language, serviceToken: serviceToken, in: session)

        session.languageLifecycleTasks[language] = Task { @MainActor [weak self, weak session] in
            await service.start(projectRootURL: rootURL)
            guard !Task.isCancelled,
                  let self,
                  let session,
                  session.languageServiceTokens[language] == serviceToken
            else {
                return
            }
            await self.onServerReady?(session, language, service)
        }

        evictOverflowLSPs(
            protectingKey: LSPInstanceKey(sessionID: session.id, language: language),
            activeTabLanguage: activeTabLanguage
        )
        ensureIdleSweepMonitorRunning()
        return service
    }

    public func restoreSessionLSPsIfNeeded(for session: ProjectWorkspaceSession) {
        let activeTabLang = session.activeTab.flatMap {
            LanguageDetector.languageServerKind(forMonacoLanguage: $0.language, uri: $0.uri)
        }
        if let activeTabLang {
            _ = ensureStarted(for: activeTabLang, in: session, activeTabLanguage: activeTabLang)
        } else if let primary = session.project.primaryLanguages.first {
            _ = ensureStarted(for: primary, in: session, activeTabLanguage: primary)
        } else {
            for lang in session.languageServices.keys {
                session.languageLastUsedAt[lang] = .now
            }
        }
    }

    public func touch(session: ProjectWorkspaceSession, language: SupportedLanguageID) {
        guard session.languageServices[language] != nil else { return }
        session.languageLastUsedAt[language] = .now
    }

    public func evictOverflowLSPs(
        protectingKey: LSPInstanceKey? = nil,
        activeTabLanguage: SupportedLanguageID? = nil
    ) {
        guard let coordinator = sessionCoordinator else { return }
        let keys = coordinator.lruEvictionCandidates(
            protectingKey: protectingKey,
            activeTabLanguage: activeTabLanguage
        )
        for key in keys {
            guard let targetSession = coordinator.session(for: key.sessionID) else { continue }
            detachAndScheduleShutdown(language: key.language, in: targetSession)
        }
    }

    public func runIdleSweepOnce(now: ContinuousClock.Instant = .now) async {
        guard let coordinator = sessionCoordinator else { return }
        let expiredKeys = coordinator.idleEvictionCandidates(now: now)
        var servicesToShutdown: [any LanguageServerProtocol] = []
        for key in expiredKeys {
            guard let session = coordinator.session(for: key.sessionID),
                  let service = detachService(language: key.language, in: session)
            else {
                continue
            }
            servicesToShutdown.append(service)
        }
        await shutdownServices(servicesToShutdown)
    }

    public func evictAll(in session: ProjectWorkspaceSession) async {
        session.fileIndexTask?.cancel()
        let languages = Array(session.languageServices.keys)
        var services: [any LanguageServerProtocol] = []
        for lang in languages {
            if let service = detachService(language: lang, in: session) {
                services.append(service)
            }
        }
        for task in session.languageLifecycleTasks.values {
            task.cancel()
        }
        session.languageLifecycleTasks.removeAll()
        for task in session.languageSlowStartTasks.values {
            task.cancel()
        }
        session.languageSlowStartTasks.removeAll()
        session.slowStartupLanguages.removeAll()
        await shutdownServices(services)
    }

    public func shutdownAll() async {
        stopIdleMonitor()
        guard let coordinator = sessionCoordinator else { return }
        var allServices: [any LanguageServerProtocol] = []
        for session in coordinator.sessions {
            session.fileIndexTask?.cancel()
            for task in session.languageLifecycleTasks.values {
                task.cancel()
            }
            session.languageLifecycleTasks.removeAll()
            for task in session.languageSlowStartTasks.values {
                task.cancel()
            }
            session.languageSlowStartTasks.removeAll()
            session.slowStartupLanguages.removeAll()
            allServices.append(contentsOf: session.languageServices.values)
            session.languageServices.removeAll()
            session.languageServiceTokens.removeAll()
            session.languageLastUsedAt.removeAll()
            for lang in Array(session.languageStatuses.keys) {
                session.languageStatuses[lang] = .stopped
            }
        }
        await waitForPendingEvictions()
        await shutdownServices(allServices)
    }

    public func waitForPendingEvictions() async {
        let tasks = Array(pendingEvictionTasks.values)
        for task in tasks {
            await task.value
        }
    }

    private func handleStatusChange(
        _ status: JDTLSServiceStatus,
        language: SupportedLanguageID,
        for session: ProjectWorkspaceSession
    ) {
        session.languageStatuses[language] = status
        if !status.isIndexingOrStarting {
            session.languageSlowStartTasks[language]?.cancel()
            session.languageSlowStartTasks.removeValue(forKey: language)
            session.slowStartupLanguages.remove(language)
        }
        onStatusUpdated?(session, language, status)
        if status.isReady, let service = session.languageServices[language] {
            Task { @MainActor [weak self, weak session] in
                guard let self, let session else { return }
                await self.onServerReady?(session, language, service)
            }
        }
    }

    private func scheduleSlowStartupTimer(
        for language: SupportedLanguageID,
        serviceToken: UUID,
        in session: ProjectWorkspaceSession
    ) {
        let threshold = sessionCoordinator?.lspPolicy.slowStartupThreshold ?? .seconds(15)
        guard threshold > .zero else { return }

        session.languageSlowStartTasks[language] = Task { @MainActor [weak session] in
            try? await Task.sleep(for: threshold)
            guard !Task.isCancelled,
                  let session,
                  session.languageServiceTokens[language] == serviceToken,
                  session.status(for: language).isIndexingOrStarting
            else {
                return
            }
            session.slowStartupLanguages.insert(language)
        }
    }

    private func detachService(
        language: SupportedLanguageID,
        in session: ProjectWorkspaceSession
    ) -> (any LanguageServerProtocol)? {
        session.languageLifecycleTasks[language]?.cancel()
        session.languageLifecycleTasks.removeValue(forKey: language)
        session.languageSlowStartTasks[language]?.cancel()
        session.languageSlowStartTasks.removeValue(forKey: language)
        session.slowStartupLanguages.remove(language)
        session.languageLastUsedAt.removeValue(forKey: language)
        session.languageServiceTokens.removeValue(forKey: language)

        let service = session.languageServices.removeValue(forKey: language)
        if service != nil {
            session.languageStatuses[language] = .stopped
        }
        return service
    }

    private func detachAndScheduleShutdown(
        language: SupportedLanguageID,
        in session: ProjectWorkspaceSession
    ) {
        guard let service = detachService(language: language, in: session) else { return }
        let taskID = UUID()
        let task = Task { @MainActor [weak self] in
            await service.shutdown()
            self?.pendingEvictionTasks.removeValue(forKey: taskID)
        }
        pendingEvictionTasks[taskID] = task
    }

    private func ensureIdleSweepMonitorRunning() {
        guard idleSweepTask == nil,
              let policy = sessionCoordinator?.lspPolicy,
              policy.backgroundIdleTimeout > .zero
        else {
            return
        }
        let interval = max(.seconds(5), policy.backgroundIdleTimeout / 3)
        idleSweepTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { break }
                await self.runIdleSweepOnce()
            }
        }
    }

    private func shutdownServices(_ services: [any LanguageServerProtocol]) async {
        guard !services.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for service in services {
                group.addTask {
                    await service.shutdown()
                }
            }
        }
    }
}
