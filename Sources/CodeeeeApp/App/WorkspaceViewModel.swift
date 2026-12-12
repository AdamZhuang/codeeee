import AppKit
import CodeeeeCore
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

public struct SidebarRevealRequest: Equatable, Sendable {
    public let id: UUID
    public let nodeURL: URL

    public init(id: UUID = UUID(), nodeURL: URL) {
        self.id = id
        self.nodeURL = nodeURL.standardizedFileURL
    }
}

public struct IndexingNoticeState: Equatable, Sendable {
    public let message: String
    public let anchorRect: EditorAnchorRect?

    public init(message: String, anchorRect: EditorAnchorRect?) {
        self.message = message
        self.anchorRect = anchorRect
    }
}

@Observable
@MainActor
public final class WorkspaceViewModel {
    public let sessionCoordinator: MultiProjectSessionCoordinator
    public let lspCoordinator: LSPLifecycleCoordinator
    public let recentProjectsStore = RecentProjectsStore()

    public var sessions: [ProjectWorkspaceSession] { sessionCoordinator.sessions }
    public var activeSessionID: String? { sessionCoordinator.activeSessionID }
    public var activeSession: ProjectWorkspaceSession? { sessionCoordinator.activeSession }

    public private(set) var recentProjects: [RecentProjectEntry] = []
    public var recentUnopenedProjects: [RecentProjectEntry] {
        let openPaths = Set(sessions.map(\.id))
        return recentProjects.filter { !openPaths.contains($0.rootPath) }
    }

    public var project: JavaProjectInfo? {
        sessionCoordinator.activeSession?.project
    }

    public var rootNode: FileTreeNode? {
        get { sessionCoordinator.activeSession?.rootNode }
        set { sessionCoordinator.activeSession?.rootNode = newValue }
    }

    public var selectedTreeURL: URL? {
        get { sessionCoordinator.activeSession?.selectedTreeURL }
        set { sessionCoordinator.activeSession?.selectedTreeURL = newValue }
    }

    public var tabs: [DocumentTab] {
        get { sessionCoordinator.activeSession?.tabs ?? [] }
        set { sessionCoordinator.activeSession?.tabs = newValue }
    }

    public var activeTabID: String? {
        get { sessionCoordinator.activeSession?.activeTabID }
        set { sessionCoordinator.activeSession?.activeTabID = newValue }
    }

    public var navigationHistory: NavigationHistory {
        get { sessionCoordinator.activeSession?.navigationHistory ?? NavigationHistory() }
        set { sessionCoordinator.activeSession?.navigationHistory = newValue }
    }

    public private(set) var lastCursorAnchor: EditorAnchorRect?
    public private(set) var lastClickEvent: EditorClickEvent?
    public private(set) var statusBannerMessage: String?

    public var activeServerStatus: (language: SupportedLanguageID, status: JDTLSServiceStatus)? {
        sessionCoordinator.activeSession?.activeServerStatus(for: activeTab)
    }

    public var activeServerName: String {
        activeServerStatus?.language.serverDisplayName ?? "LSP"
    }

    public var isActiveServerSlowStarting: Bool {
        guard let server = activeServerStatus, let session = activeSession else { return false }
        return session.isSlowStarting(language: server.language)
    }

    public var jdtlsStatus: JDTLSServiceStatus {
        get { activeServerStatus?.status ?? .stopped }
        set { sessionCoordinator.activeSession?.jdtlsStatus = newValue }
    }

    public private(set) var isNavigatingDefinition: Bool = false
    public var symbolPopupState: SymbolPopupState?
    public var indexingNotice: IndexingNoticeState?
    public var globalSearch = GlobalSearchState()

    public var indexedFiles: [IndexedFileEntry] {
        get { sessionCoordinator.activeSession?.indexedFiles ?? [] }
        set { sessionCoordinator.activeSession?.indexedFiles = newValue }
    }
    public var indexedFileCount: Int { indexedFiles.count }

    public private(set) var themePreference: ThemePreference
    public private(set) var lastDarkThemeID: AppThemeID = .darcula
    public private(set) var lastLightThemeID: AppThemeID = .intellijLight
    public var systemIsDark: Bool = true
    private let themeStore = ThemePreferenceStore()
    private let compactPackagesStore = CompactMiddlePackagesStore()
    private let sidebarViewModeStore = SidebarViewModeStore()
    private static let lastDarkThemeDefaultsKey = "Codeeee.LastDarkTheme"
    private static let legacyLastDarkThemeDefaultsKey = "CodeViewer.LastDarkTheme"
    private static let lastLightThemeDefaultsKey = "Codeeee.LastLightTheme"
    private static let legacyLastLightThemeDefaultsKey = "CodeViewer.LastLightTheme"

    public var resolvedThemeID: AppThemeID {
        themePreference.resolvedThemeID(systemIsDark: systemIsDark)
    }

    public var activePalette: ThemePalette {
        AppThemeRegistry.palette(for: resolvedThemeID)
    }

    public var preferredColorScheme: ColorScheme? {
        switch themePreference {
        case .followSystem:
            return nil
        case .fixed(let id):
            return id.isDark ? .dark : .light
        }
    }

    public var resolvedWindowAppearance: NSAppearance? {
        switch themePreference {
        case .followSystem:
            return nil
        case .fixed(let id):
            return NSAppearance(named: id.isDark ? .darkAqua : .aqua)
        }
    }

    public var isGoToLineSheetPresented: Bool = false
    public var sidebarRevealRequest: SidebarRevealRequest?
    private var skipNextTreeReloadForSidebarModeChange = false
    public var sidebarViewMode: SidebarViewMode {
        didSet {
            sidebarViewModeStore.save(sidebarViewMode)
            if skipNextTreeReloadForSidebarModeChange {
                skipNextTreeReloadForSidebarModeChange = false
                return
            }
            if project != nil {
                reloadProjectTree(preserveExpandedState: true)
            }
        }
    }

    public var compactMiddlePackages: Bool {
        didSet {
            compactPackagesStore.save(compactMiddlePackages)
            if project != nil {
                reloadProjectTree(preserveExpandedState: true)
            }
        }
    }

    public let editorController = MonacoEditorController()
    private var bannerClearTask: Task<Void, Never>?
    private var indexingNoticeClearTask: Task<Void, Never>?
    private let mouseMonitorToken = EventMonitorToken()
    private let keyMonitorToken = EventMonitorToken()
    private let flagsMonitorToken = EventMonitorToken()

    private var activeNavigationTask: Task<Void, Never>?
    private var globalSearchTask: Task<Void, Never>?
    private var attachedSourcesStore: AttachedSourcesStore? { sessionCoordinator.activeSession?.attachedSourcesStore }
    private let textSearchService = GlobalTextSearchService()

    private var lastShiftReleaseTime: TimeInterval?
    private var sawNonShiftKeySinceShiftDown = false
    private var wasShiftPressed = false

    public var activeTab: DocumentTab? {
        guard let activeTabID else { return nil }
        return tabs.first { $0.uri == activeTabID }
    }

    public init(lspPolicy: LSPLifecyclePolicy = LSPLifecyclePolicy()) {
        let coordinator = MultiProjectSessionCoordinator(lspPolicy: lspPolicy)
        self.sessionCoordinator = coordinator
        self.lspCoordinator = LSPLifecycleCoordinator(sessionCoordinator: coordinator)
        let loadedPreference = themeStore.load()
        self.themePreference = loadedPreference
        self.sidebarViewMode = sidebarViewModeStore.load()
        self.compactMiddlePackages = compactPackagesStore.load()
        self.recentProjects = recentProjectsStore.load()
        LegacyCompatibility.migrateUserDefaultsIfNeeded(
            newKey: Self.lastDarkThemeDefaultsKey,
            legacyKey: Self.legacyLastDarkThemeDefaultsKey,
            in: .standard
        )
        LegacyCompatibility.migrateUserDefaultsIfNeeded(
            newKey: Self.lastLightThemeDefaultsKey,
            legacyKey: Self.legacyLastLightThemeDefaultsKey,
            in: .standard
        )
        if let rawDark = UserDefaults.standard.string(forKey: Self.lastDarkThemeDefaultsKey),
           let darkID = AppThemeID(rawValue: rawDark), darkID.isDark {
            self.lastDarkThemeID = darkID
        }
        if let rawLight = UserDefaults.standard.string(forKey: Self.lastLightThemeDefaultsKey),
           let lightID = AppThemeID(rawValue: rawLight), !lightID.isDark {
            self.lastLightThemeID = lightID
        }
        if case .fixed(let id) = loadedPreference {
            if id.isDark {
                self.lastDarkThemeID = id
            } else {
                self.lastLightThemeID = id
            }
        }
        self.systemIsDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        editorController.onEvent = { [weak self] event in
            self?.handleBridgeEvent(event)
        }
        lspCoordinator.onStatusUpdated = { [weak self] session, language, status in
            guard let self else { return }
            if status.isReady,
               self.activeSessionID == session.id,
               self.activeServerStatus?.language == language {
                self.indexingNoticeClearTask?.cancel()
                self.indexingNotice = nil
            }
        }
        lspCoordinator.onServerReady = { [weak self] session, _, service in
            guard let self else { return }
            await self.syncOpenedTabsToLanguageServer(service: service, tabs: session.tabs)
        }
        applyWindowAppearance()
        editorController.setTheme(activePalette.monacoDefinition)
        installMouseBackForwardMonitor()
        installKeyboardMonitor()
        installDoubleShiftMonitor()
    }

    public func setThemePreference(_ preference: ThemePreference) {
        themePreference = preference
        if case .fixed(let id) = preference {
            if id.isDark {
                lastDarkThemeID = id
                UserDefaults.standard.set(id.rawValue, forKey: Self.lastDarkThemeDefaultsKey)
            } else {
                lastLightThemeID = id
                UserDefaults.standard.set(id.rawValue, forKey: Self.lastLightThemeDefaultsKey)
            }
        }
        themeStore.save(preference)
        applyWindowAppearance()
        editorController.setTheme(activePalette.monacoDefinition)
    }

    public func toggleDarkLightTheme() {
        let next = themePreference.toggledDarkLight(
            systemIsDark: systemIsDark,
            lastDark: lastDarkThemeID,
            lastLight: lastLightThemeID
        )
        setThemePreference(next)
    }

    public func updateSystemColorScheme(_ colorScheme: ColorScheme) {
        let isDark = (colorScheme == .dark)
        guard systemIsDark != isDark else { return }
        systemIsDark = isDark
        if case .followSystem = themePreference {
            applyWindowAppearance()
            editorController.setTheme(activePalette.monacoDefinition)
        }
    }

    public func applyWindowAppearance() {
        guard let app = NSApp else { return }
        let targetAppearance = resolvedWindowAppearance
        let targetBackground = activePalette.chromeNSColor
        app.appearance = targetAppearance
        for window in app.windows {
            window.appearance = targetAppearance
            window.backgroundColor = targetBackground
        }
    }

    public func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Project"
        panel.message = "Select a local Java, Go, Python, or Node.js project folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            openProject(at: url)
        }
    }

    public func openProject(at url: URL) {
        do {
            let detected = try JavaProjectDetector().detect(at: url)
            let previousSessionID = activeSessionID
            if previousSessionID != detected.rootURL.standardizedFileURL.path {
                syncCurrentTabIntoHistory()
            }

            let openResult = sessionCoordinator.openOrActivate(project: detected)
            recentProjects = recentProjectsStore.record(detected)

            clearTransientOverlays()

            guard let session = sessionCoordinator.session(for: openResult.sessionID) else {
                return
            }

            if !openResult.didCreateNewSession {
                restoreActiveTabIntoEditor(for: session)
                lspCoordinator.restoreSessionLSPsIfNeeded(for: session)
                showBanner("Switched to \(detected.name)")
                return
            }

            editorController.clearDocument()
            reloadProjectTree(rootURL: detected.rootURL)
            rebuildFileIndex(for: session)
            showBanner("Opened \(detected.name) (\(detected.buildSystem.displayTitle))")
            startDetectedLanguageServers(for: session)
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    public func switchToSession(id sessionID: String) {
        guard sessionID != activeSessionID,
              sessionCoordinator.session(for: sessionID) != nil
        else {
            return
        }
        syncCurrentTabIntoHistory()
        clearTransientOverlays()
        guard let target = sessionCoordinator.switchToSession(id: sessionID) else { return }
        restoreActiveTabIntoEditor(for: target)
        lspCoordinator.restoreSessionLSPsIfNeeded(for: target)
    }

    public func switchToNextProject() {
        guard let nextID = sessionCoordinator.nextSessionID(delta: 1) else { return }
        switchToSession(id: nextID)
    }

    public func switchToPreviousProject() {
        guard let prevID = sessionCoordinator.nextSessionID(delta: -1) else { return }
        switchToSession(id: prevID)
    }

    public func closeActiveProject() {
        guard let activeSessionID else { return }
        closeProjectSession(id: activeSessionID)
    }

    public func closeProjectSession(id sessionID: String) {
        let wasActive = (activeSessionID == sessionID)
        if wasActive {
            clearTransientOverlays()
        }

        guard let (closedSession, closeResult) = sessionCoordinator.closeSession(id: sessionID) else {
            return
        }

        Task { [lspCoordinator] in
            await lspCoordinator.evictAll(in: closedSession)
        }

        guard wasActive else {
            showBanner("Closed \(closedSession.project.name)")
            return
        }

        if let nextID = closeResult.nextActiveSessionID,
           let nextSession = sessionCoordinator.session(for: nextID) {
            restoreActiveTabIntoEditor(for: nextSession)
            showBanner("Closed \(closedSession.project.name)")
        } else {
            editorController.clearDocument()
            statusBannerMessage = nil
        }
    }

    public func removeRecentProject(path: String) {
        recentProjects = recentProjectsStore.remove(path: path)
    }

    public func pruneInvalidRecentProjects() {
        recentProjects = recentProjectsStore.pruneMissing()
    }

    public func clearRecentProjects() {
        recentProjectsStore.clear()
        recentProjects = []
    }

    public func openRecentProject(_ entry: RecentProjectEntry) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: entry.rootPath, isDirectory: &isDir), isDir.boolValue else {
            showBanner("Folder not found: \(entry.abbreviatedPath())")
            return
        }
        openProject(at: entry.rootURL)
    }

    public func handleDroppedFolderURLs(_ urls: [URL]) -> Bool {
        let fm = FileManager.default
        for url in urls {
            let standardized = url.standardizedFileURL
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: standardized.path, isDirectory: &isDir) {
                let targetDir = isDir.boolValue ? standardized : standardized.deletingLastPathComponent()
                openProject(at: targetDir)
                return true
            }
        }
        return false
    }

    public func shutdownAllSessions() async {
        await lspCoordinator.shutdownAll()
    }

    private func restoreActiveTabIntoEditor(for session: ProjectWorkspaceSession) {
        if let activeTab = session.activeTab {
            if let url = activeTab.fileURL {
                session.selectedTreeURL = url
                session.rootNode?.revealNode(for: url)
            }
            activateTab(
                activeTab,
                line: activeTab.cursorLine,
                column: activeTab.cursorColumn,
                scrollTop: activeTab.scrollTop
            )
        } else {
            editorController.clearDocument()
        }
    }

    private func clearTransientOverlays() {
        activeNavigationTask?.cancel()
        globalSearchTask?.cancel()
        indexingNoticeClearTask?.cancel()
        isNavigatingDefinition = false
        symbolPopupState = nil
        indexingNotice = nil
        globalSearch.isPresented = false
        globalSearch.isSearching = false
        lastCursorAnchor = nil
        lastClickEvent = nil
    }

    public func reloadProjectTree(rootURL: URL? = nil, preserveExpandedState: Bool = false) {
        let targetURL = rootURL ?? project?.rootURL
        guard let targetURL else { return }

        let previouslyExpanded = preserveExpandedState ? (rootNode?.collectExpandedURLs() ?? []) : []
        let filter = ProjectTreeFilterPolicy.filter(for: sidebarViewMode, at: targetURL)
        let shouldCompact = (sidebarViewMode == .project) && compactMiddlePackages

        let root = FileTreeNode(
            rootURL: targetURL,
            filter: filter,
            compactMiddlePackages: shouldCompact
        )
        root.expand()
        if !previouslyExpanded.isEmpty {
            root.restoreExpandedURLs(previouslyExpanded)
        }
        if let selectedTreeURL {
            root.revealNode(for: selectedTreeURL)
        }
        self.rootNode = root
    }

    public func openFile(
        _ fileURL: URL,
        line: Int = 1,
        column: Int = 1,
        scrollTop: Double? = nil,
        recordHistory: Bool = true
    ) {
        let standardized = fileURL.standardizedFileURL
        selectedTreeURL = standardized
        rootNode?.revealNode(for: standardized)

        let uri = standardized.absoluteString
        let destination = SourceLocation.file(
            standardized,
            line: line,
            column: column,
            scrollTop: scrollTop ?? 0
        )

        if let existingIndex = tabs.firstIndex(where: { $0.uri == uri }) {
            let wasAlreadyActive = (activeTabID == uri)
            if recordHistory {
                syncCurrentTabIntoHistory()
                navigationHistory.navigate(to: destination)
            }
            tabs[existingIndex].cursorLine = destination.line
            tabs[existingIndex].cursorColumn = destination.column
            if let scrollTop {
                tabs[existingIndex].scrollTop = scrollTop
            }

            if wasAlreadyActive && scrollTop == nil {
                editorController.revealLocation(
                    EditorRevealLocationPayload(
                        line: destination.line,
                        column: destination.column,
                        highlight: true
                    )
                )
            } else {
                activateTab(tabs[existingIndex], line: destination.line, column: destination.column, scrollTop: scrollTop)
            }
            return
        }

        do {
            let content = try DocumentFileReader.readText(at: standardized)
            let language = LanguageDetector.monacoLanguage(for: standardized)
            let origin = DocumentSourceOrigin.classifyFileURL(standardized, projectRootURL: project?.rootURL)
            let subtitle = displaySubtitle(of: standardized, origin: origin)
            let newTab = DocumentTab(
                uri: uri,
                fileURL: standardized,
                title: standardized.lastPathComponent,
                subtitle: subtitle,
                language: language,
                content: content,
                sourceOrigin: origin,
                cursorLine: destination.line,
                cursorColumn: destination.column,
                scrollTop: destination.scrollTop
            )

            if recordHistory {
                syncCurrentTabIntoHistory()
                navigationHistory.navigate(to: destination)
            }

            tabs.append(newTab)
            activateTab(newTab, line: destination.line, column: destination.column, scrollTop: scrollTop)
            notifyLanguageServerOpened(tab: newTab)
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    public func selectTab(_ tab: DocumentTab) {
        let destination = SourceLocation(
            uri: tab.uri,
            filePath: tab.fileURL?.path,
            displayName: tab.title,
            line: tab.cursorLine,
            column: tab.cursorColumn,
            scrollTop: tab.scrollTop
        )
        syncCurrentTabIntoHistory()
        navigationHistory.navigate(to: destination)
        if let url = tab.fileURL {
            selectedTreeURL = url
            rootNode?.revealNode(for: url)
        }
        activateTab(tab, line: tab.cursorLine, column: tab.cursorColumn, scrollTop: tab.scrollTop)
    }

    public func tabActionAvailability(for tabID: String? = nil) -> TabActionAvailability {
        TabManager.availability(for: tabID ?? activeTabID, in: tabs)
    }

    public func togglePinTab(id tabID: String) {
        guard let tab = tabs.first(where: { $0.uri == tabID }) else { return }
        setTabPinned(!tab.isPinned, id: tabID)
    }

    public func setTabPinned(_ pinned: Bool, id tabID: String) {
        let result = TabManager.setPinned(pinned, id: tabID, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func closeActiveTab() {
        guard let activeTabID else { return }
        closeTab(id: activeTabID)
    }

    public func closeTab(id tabID: String) {
        let result = TabManager.closeTab(id: tabID, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func closeOtherTabs(keeping tabID: String) {
        let result = TabManager.closeOtherTabs(keeping: tabID, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func closeTabsToLeft(of tabID: String) {
        let result = TabManager.closeTabsToLeft(of: tabID, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func closeTabsToRight(of tabID: String) {
        let result = TabManager.closeTabsToRight(of: tabID, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func closeAllTabs(includingPinned: Bool = false) {
        let result = TabManager.closeAllTabs(includingPinned: includingPinned, tabs: tabs, activeTabID: activeTabID)
        applyTabMutation(result)
    }

    public func selectOpenedFileInSidebar() {
        guard let activeTabID else { return }
        revealTabInSidebar(id: activeTabID, centerInEditor: true)
    }

    public func revealTabInSidebar(id tabID: String, centerInEditor: Bool = false) {
        guard let tab = tabs.first(where: { $0.uri == tabID }),
              let projectRootURL = project?.rootURL
        else {
            return
        }

        let (outcome, updatedRootNode) = FileTreeNode.revealOpenedFile(
            tabURI: tab.uri,
            tabFileURL: tab.fileURL,
            projectRootURL: projectRootURL,
            currentMode: sidebarViewMode,
            currentRootNode: rootNode
        )

        switch outcome {
        case .revealed(let targetNodeURL, let selectedFileURL, let switchedToFilesMode):
            selectedTreeURL = selectedFileURL
            if switchedToFilesMode, let updatedRootNode {
                skipNextTreeReloadForSidebarModeChange = true
                sidebarViewMode = .files
                rootNode = updatedRootNode
                showBanner("Switched to Files view to locate \(selectedFileURL.lastPathComponent)")
            }
            sidebarRevealRequest = SidebarRevealRequest(nodeURL: targetNodeURL)

        case .virtualDocument:
            showBanner("External dependency document (not in local project tree): \(tab.subtitle)")

        case .externalFile(let fileURL):
            showBanner("External file outside project: \(fileURL.path)")

        case .notFound(let fileURL):
            showBanner("File not found in project tree: \(fileURL.lastPathComponent)")
        }

        if centerInEditor, tab.uri == activeTabID {
            editorController.revealLocation(
                EditorRevealLocationPayload(
                    line: tab.cursorLine,
                    column: tab.cursorColumn,
                    highlight: true
                )
            )
        }
    }

    public func copyTabPath(id tabID: String, relative: Bool) {
        guard let tab = tabs.first(where: { $0.uri == tabID }) else { return }
        let pathValue = TabManager.resolvedPath(for: tab, projectRootURL: project?.rootURL, relative: relative)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pathValue, forType: .string)
        showBanner("Copied: \(pathValue)")
    }

    private func applyTabMutation(_ result: TabMutationResult) {
        tabs = result.tabs

        if !result.closedURIs.isEmpty, let session = activeSession {
            let urisToClose = result.closedURIs
            let servicesSnapshot = session.languageServices
            Task {
                for uri in urisToClose {
                    if let lang = LanguageDetector.languageServerKind(forMonacoLanguage: "", uri: uri),
                       let service = servicesSnapshot[lang] {
                        await service.didCloseDocument(uri: uri)
                    }
                }
            }
        }

        if result.tabs.isEmpty {
            activeTabID = nil
            selectedTreeURL = nil
            editorController.clearDocument()
            return
        }

        if let nextTab = result.activatedTab {
            selectTab(nextTab)
        } else {
            activeTabID = result.activeTabID
        }
    }

    public func goBack() {
        dismissSymbolPopup()
        guard let target = navigationHistory.goBack() else { return }
        navigateWithoutRecording(to: target)
    }

    public func goForward() {
        dismissSymbolPopup()
        guard let target = navigationHistory.goForward() else { return }
        navigateWithoutRecording(to: target)
    }

    public func triggerFindInFile() {
        guard activeTab != nil else { return }
        dismissSymbolPopup()
        if globalSearch.isPresented {
            dismissGlobalSearch()
        }
        editorController.triggerFind()
    }

    public func findNext() {
        guard activeTab != nil else { return }
        editorController.findNext()
    }

    public func findPrevious() {
        guard activeTab != nil else { return }
        editorController.findPrevious()
    }

    public func jumpToLine(_ line: Int, column: Int = 1) {
        guard let tab = activeTab else { return }
        dismissSymbolPopup()
        let clampedLine = max(1, line)
        let clampedColumn = max(1, column)
        let destination = SourceLocation(
            uri: tab.uri,
            filePath: tab.fileURL?.path,
            displayName: tab.title,
            line: clampedLine,
            column: clampedColumn,
            scrollTop: tab.scrollTop
        )
        syncCurrentTabIntoHistory()
        navigationHistory.navigate(to: destination)
        updateTabPosition(uri: tab.uri, line: clampedLine, column: clampedColumn)
        editorController.revealLocation(
            EditorRevealLocationPayload(
                line: clampedLine,
                column: clampedColumn,
                highlight: true
            )
        )
    }

    // MARK: - Phase 2 & 3 Navigation Actions

    public func goToDefinitionAtCursor() {
        guard let tab = activeTab else { return }
        editorController.pulseClick(line: tab.cursorLine, column: tab.cursorColumn)
        goToDefinition(uri: tab.uri, line: tab.cursorLine, column: tab.cursorColumn)
    }

    public func goToDefinition(uri: String, line: Int, column: Int) {
        guard let (service, lang) = readyLanguageServerOrShowBanner(forURI: uri) else { return }
        dismissSymbolPopup()

        recordCursorAnchorBeforeNavigation(uri: uri, line: line, column: column)
        let serverStatus = activeSession?.status(for: lang) ?? .stopped
        if serverStatus.isIndexingOrStarting {
            showIndexingNoticeNearCursor(for: lang, status: serverStatus)
        }
        let symbolHint = wordAt(uri: uri, line: line, column: column) ?? "symbol"

        runNavigationTask(for: lang) { [weak self] in
            guard let self else { return }
            let locations = try await service.definition(uri: uri, line: line, column: column)
            guard !Task.isCancelled else { return }

            if locations.isEmpty {
                let currentStatus = self.activeSession?.status(for: lang) ?? .stopped
                if !currentStatus.isIndexingOrStarting,
                   await service.isCursorOnDeclarationIdentifier(uri: uri, line: line, column: column) {
                    await self.executeShowUsages(
                        service: service,
                        language: lang,
                        uri: uri,
                        line: line,
                        column: column,
                        symbolTitle: symbolHint
                    )
                    return
                }
                self.showEmptyNavigationResult("Cannot find declaration to go to", for: lang)
                return
            }

            // IDEA behavior: Cmd+Click / Cmd+B on a declaration itself shows its usages.
            if locations.contains(where: { $0.matchesClick(uri: uri, oneBasedLine: line, column: column) }) {
                await self.executeShowUsages(
                    service: service,
                    language: lang,
                    uri: uri,
                    line: line,
                    column: column,
                    symbolTitle: symbolHint
                )
                return
            }

            if locations.count == 1 {
                await self.navigateToLSPLocation(locations[0], recordHistory: true)
                return
            }

            let items = await self.buildCandidateItems(
                from: locations,
                classifyUsages: false,
                subtitleHints: Array(repeating: nil, count: locations.count),
                service: service
            )
            guard !Task.isCancelled else { return }

            self.symbolPopupState = SymbolPopupState(
                kind: .definitions,
                symbolTitle: symbolHint,
                allItems: items,
                anchorRect: self.lastCursorAnchor
            )
        }
    }

    public func goToImplementationsAtCursor() {
        guard let tab = activeTab else { return }
        editorController.pulseClick(line: tab.cursorLine, column: tab.cursorColumn)
        goToImplementations(uri: tab.uri, line: tab.cursorLine, column: tab.cursorColumn)
    }

    public func goToImplementations(uri: String, line: Int, column: Int) {
        guard let (service, lang) = readyLanguageServerOrShowBanner(forURI: uri) else { return }
        dismissSymbolPopup()

        recordCursorAnchorBeforeNavigation(uri: uri, line: line, column: column)
        let serverStatus = activeSession?.status(for: lang) ?? .stopped
        if serverStatus.isIndexingOrStarting {
            showIndexingNoticeNearCursor(for: lang, status: serverStatus)
        }
        let symbolTitle = wordAt(uri: uri, line: line, column: column) ?? "symbol"

        runNavigationTask(for: lang) { [weak self] in
            guard let self else { return }
            let locations = try await service.implementations(uri: uri, line: line, column: column)
            guard !Task.isCancelled else { return }

            if locations.isEmpty {
                self.showEmptyNavigationResult("No implementations found", for: lang)
                return
            }

            if locations.count == 1 {
                await self.navigateToLSPLocation(locations[0], recordHistory: true)
                return
            }

            let items = await self.buildCandidateItems(
                from: locations,
                classifyUsages: false,
                subtitleHints: Array(repeating: nil, count: locations.count),
                service: service
            )
            guard !Task.isCancelled else { return }

            self.symbolPopupState = SymbolPopupState(
                kind: .implementations,
                symbolTitle: symbolTitle,
                allItems: items,
                anchorRect: self.lastCursorAnchor
            )
        }
    }

    public func goToSuperMethodAtCursor() {
        guard let tab = activeTab else { return }
        editorController.pulseClick(line: tab.cursorLine, column: tab.cursorColumn)
        goToSuperMethod(uri: tab.uri, line: tab.cursorLine, column: tab.cursorColumn)
    }

    public func goToSuperMethod(uri: String, line: Int, column: Int) {
        guard let (service, lang) = readyLanguageServerOrShowBanner(forURI: uri) else { return }
        dismissSymbolPopup()

        recordCursorAnchorBeforeNavigation(uri: uri, line: line, column: column)
        let serverStatus = activeSession?.status(for: lang) ?? .stopped
        if serverStatus.isIndexingOrStarting {
            showIndexingNoticeNearCursor(for: lang, status: serverStatus)
        }
        let symbolTitle = wordAt(uri: uri, line: line, column: column) ?? "symbol"

        runNavigationTask(for: lang) { [weak self] in
            guard let self else { return }
            let targets = try await service.superTargets(uri: uri, line: line, column: column)
            guard !Task.isCancelled else { return }

            if targets.isEmpty {
                self.showEmptyNavigationResult("No super method or superclass found", for: lang)
                return
            }

            if targets.count == 1 {
                await self.navigateToLSPLocation(targets[0].location, recordHistory: true)
                return
            }

            let items = await self.buildCandidateItems(
                from: targets.map(\.location),
                classifyUsages: false,
                subtitleHints: targets.map(\.typeName),
                service: service
            )
            guard !Task.isCancelled else { return }

            self.symbolPopupState = SymbolPopupState(
                kind: .superMethods,
                symbolTitle: symbolTitle,
                allItems: items,
                anchorRect: self.lastCursorAnchor
            )
        }
    }

    public func showUsagesAtCursor() {
        guard let tab = activeTab else { return }
        editorController.pulseClick(line: tab.cursorLine, column: tab.cursorColumn)
        let symbolTitle = wordAt(uri: tab.uri, line: tab.cursorLine, column: tab.cursorColumn) ?? "symbol"
        showUsages(uri: tab.uri, line: tab.cursorLine, column: tab.cursorColumn, symbolTitle: symbolTitle)
    }

    public func showUsages(uri: String, line: Int, column: Int, symbolTitle: String? = nil) {
        guard let (service, lang) = readyLanguageServerOrShowBanner(forURI: uri) else { return }
        dismissSymbolPopup()

        recordCursorAnchorBeforeNavigation(uri: uri, line: line, column: column)
        let serverStatus = activeSession?.status(for: lang) ?? .stopped
        if serverStatus.isIndexingOrStarting {
            showIndexingNoticeNearCursor(for: lang, status: serverStatus)
        }
        let resolvedTitle = symbolTitle ?? wordAt(uri: uri, line: line, column: column) ?? "symbol"

        runNavigationTask(for: lang) { [weak self] in
            guard let self else { return }
            await self.executeShowUsages(
                service: service,
                language: lang,
                uri: uri,
                line: line,
                column: column,
                symbolTitle: resolvedTitle
            )
        }
    }

    public func selectPopupCandidate(_ item: NavigationCandidateItem) {
        dismissSymbolPopup()
        Task { @MainActor [weak self] in
            await self?.navigateToLSPLocation(item.location, recordHistory: true)
        }
    }

    public func dismissSymbolPopup() {
        guard symbolPopupState != nil else { return }
        symbolPopupState = nil
        editorController.focus()
    }

    public func attachSourcesForActiveTab() {
        guard let tab = activeTab,
              let parsedURI = JDTURIParser.parse(tab.uri),
              let store = attachedSourcesStore
        else {
            showBanner("Attach Sources is available for dependency class views")
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Attach Sources JAR"
        panel.message = "Select a *-sources.jar containing \(parsedURI.sourceEntryCandidates.first ?? parsedURI.className)"
        panel.allowedContentTypes = [.archive, UTType(filenameExtension: "jar")].compactMap { $0 }
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let jarURL = panel.url else { return }

        do {
            let sourceText = try SourcesJarReader.extractSource(from: jarURL, for: parsedURI)
            try store.attachSourcesJar(jarURL, for: parsedURI.dependencyKey)

            for index in tabs.indices {
                guard let tabParsed = JDTURIParser.parse(tabs[index].uri),
                      tabParsed.dependencyKey == parsedURI.dependencyKey
                else {
                    continue
                }
                if let extracted = try? SourcesJarReader.extractSource(from: jarURL, for: tabParsed) {
                    tabs[index].content = extracted
                    tabs[index].sourceOrigin = .dependencySource(
                        archiveName: tabParsed.archiveName,
                        dependencyKey: tabParsed.dependencyKey,
                        attachedSourcesJarPath: jarURL.path
                    )
                }
            }

            if let updatedActive = activeTab {
                activateTab(
                    updatedActive,
                    line: updatedActive.cursorLine,
                    column: updatedActive.cursorColumn,
                    scrollTop: updatedActive.scrollTop
                )
            } else {
                _ = sourceText
            }
            showBanner("Attached sources from \(jarURL.lastPathComponent)")
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    public func handleReservedShortcut(_ shortcut: IDEAShortcut) {
        switch shortcut {
        case .globalSearch:
            openGlobalSearch(tab: .findInFiles)
        case .searchFiles:
            openGlobalSearch(tab: .files)
        case .searchSymbols:
            openGlobalSearch(tab: .symbols)
        case .goToDeclaration:
            goToDefinitionAtCursor()
        case .goToImplementation:
            goToImplementationsAtCursor()
        case .goToSuperMethod:
            goToSuperMethodAtCursor()
        case .findUsages:
            showUsagesAtCursor()
        default:
            showBanner("\(shortcut.title) (\(shortcut.displayKeyCombo))")
        }
    }

    // MARK: - Phase 5 Global Search & File Index

    public func openGlobalSearch(tab: GlobalSearchTab = .findInFiles) {
        dismissSymbolPopup()
        globalSearch.isPresented = true
        globalSearch.activeTab = tab
        globalSearch.selectedIndex = 0
        runGlobalSearchQuery()
    }

    public func dismissGlobalSearch() {
        guard globalSearch.isPresented else { return }
        globalSearchTask?.cancel()
        globalSearch.isPresented = false
        globalSearch.isSearching = false
        editorController.focus()
    }

    public func switchGlobalSearchTab(_ tab: GlobalSearchTab) {
        globalSearch.activeTab = tab
        globalSearch.selectedIndex = 0
        runGlobalSearchQuery()
    }

    public func updateGlobalSearchQuery(_ query: String) {
        globalSearch.query = query
        globalSearch.selectedIndex = 0
        runGlobalSearchQuery()
    }

    public func setGlobalSearchCaseSensitive(_ value: Bool) {
        globalSearch.isCaseSensitive = value
        globalSearch.selectedIndex = 0
        runGlobalSearchQuery()
    }

    public func setGlobalSearchRegex(_ value: Bool) {
        globalSearch.isRegex = value
        globalSearch.selectedIndex = 0
        runGlobalSearchQuery()
    }

    public func activateSelectedGlobalSearchResult() {
        let idx = globalSearch.selectedIndex
        switch globalSearch.activeTab {
        case .findInFiles:
            let flat = globalSearch.flatTextMatches
            guard idx >= 0, idx < flat.count else { return }
            openTextSearchMatch(flat[idx])
        case .files:
            guard idx >= 0, idx < globalSearch.fileMatches.count else { return }
            openFileSearchMatch(globalSearch.fileMatches[idx])
        case .symbols:
            guard idx >= 0, idx < globalSearch.symbolMatches.count else { return }
            openWorkspaceSymbol(globalSearch.symbolMatches[idx])
        }
    }

    public func openTextSearchMatch(_ match: TextSearchMatch) {
        dismissGlobalSearch()
        openFile(match.fileURL, line: match.lineNumber, column: match.columnNumber, recordHistory: true)
    }

    public func openFileSearchMatch(_ match: FileIndexMatch) {
        dismissGlobalSearch()
        openFile(match.entry.url, line: 1, column: 1, recordHistory: true)
    }

    public func openWorkspaceSymbol(_ symbol: WorkspaceSymbolItem) {
        dismissGlobalSearch()
        Task { @MainActor [weak self] in
            await self?.navigateToLSPLocation(symbol.location, recordHistory: true)
        }
    }

    private func rebuildFileIndex(for session: ProjectWorkspaceSession) {
        session.fileIndexTask?.cancel()
        let rootURL = session.project.rootURL
        let sessionID = session.id
        session.fileIndexTask = Task { @MainActor [weak self, weak session] in
            let entries = await ProjectFileIndexBuilder.buildIndex(rootURL: rootURL)
            guard !Task.isCancelled, let self, let session else { return }
            session.indexedFiles = entries
            if self.activeSessionID == sessionID,
               self.globalSearch.isPresented,
               self.globalSearch.activeTab == .files {
                self.runGlobalSearchQuery()
            }
        }
    }

    private func runGlobalSearchQuery() {
        globalSearchTask?.cancel()
        globalSearch.statusNote = nil

        let query = globalSearch.query
        let tab = globalSearch.activeTab

        switch tab {
        case .files:
            let entries = indexedFiles
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                globalSearch.isSearching = false
                globalSearch.fileMatches = Array(entries.prefix(100)).map { FileIndexMatch(entry: $0, score: 0) }
                return
            }

            globalSearch.isSearching = true
            globalSearchTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(35))
                guard !Task.isCancelled, let self else { return }

                let matches = await Task.detached(priority: .userInitiated) {
                    guard !Task.isCancelled else { return [FileIndexMatch]() }
                    return FuzzyFileMatcher.search(query: query, in: entries, limit: 100)
                }.value

                guard !Task.isCancelled,
                      self.globalSearch.activeTab == .files,
                      self.globalSearch.query == query
                else {
                    return
                }
                self.globalSearch.isSearching = false
                self.globalSearch.fileMatches = matches
                self.globalSearch.selectedIndex = 0
            }
            return

        case .findInFiles:
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let rootURL = project?.rootURL else {
                globalSearch.isSearching = false
                globalSearch.textGroups = []
                globalSearch.textTotalCount = 0
                globalSearch.textTruncated = false
                if project == nil {
                    globalSearch.statusNote = "Open a project first."
                }
                return
            }

            let options = GlobalTextSearchOptions(
                isCaseSensitive: globalSearch.isCaseSensitive,
                isRegex: globalSearch.isRegex,
                maxTotalMatches: 500
            )
            globalSearch.isSearching = true
            globalSearchTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled, let self else { return }
                do {
                    let result = try await self.textSearchService.search(
                        query: query,
                        in: rootURL,
                        options: options
                    )
                    guard !Task.isCancelled else { return }
                    self.globalSearch.isSearching = false
                    self.globalSearch.textGroups = result.groups
                    self.globalSearch.textTotalCount = result.totalMatchCount
                    self.globalSearch.usedRipgrep = result.usedRipgrep
                    self.globalSearch.textTruncated = result.truncated
                    self.globalSearch.selectedIndex = 0
                } catch is CancellationError {
                    // Superseded by newer typing
                } catch {
                    guard !Task.isCancelled else { return }
                    self.globalSearch.isSearching = false
                    self.globalSearch.statusNote = error.localizedDescription
                }
            }

        case .symbols:
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                globalSearch.isSearching = false
                globalSearch.symbolMatches = []
                return
            }
            guard let session = activeSession else {
                globalSearch.isSearching = false
                globalSearch.symbolMatches = []
                globalSearch.statusNote = "Open a project first to query workspace symbols."
                return
            }

            let activeServices = Array(session.languageServices.values)
            if activeServices.isEmpty {
                globalSearch.isSearching = false
                globalSearch.symbolMatches = []
                globalSearch.statusNote = "Open a Java, Go, Python, or Node.js file to activate symbol search."
                return
            }

            let anyIndexing = session.languageStatuses.values.contains(where: \.isIndexingOrStarting)
            globalSearch.isSearching = true
            globalSearchTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled, let self else { return }

                let mergedSymbols = await withTaskGroup(of: [WorkspaceSymbolItem].self) { group in
                    for service in activeServices {
                        group.addTask {
                            (try? await service.workspaceSymbols(query: trimmed)) ?? []
                        }
                    }
                    var collected: [WorkspaceSymbolItem] = []
                    for await batch in group {
                        collected.append(contentsOf: batch)
                    }
                    return collected
                }

                guard !Task.isCancelled else { return }
                let lowerQuery = trimmed.lowercased()
                var seenIDs: Set<String> = []
                let deduplicated = mergedSymbols
                    .filter { seenIDs.insert($0.id).inserted }
                    .sorted { lhs, rhs in
                        let lhsExact = lhs.name.lowercased() == lowerQuery
                        let rhsExact = rhs.name.lowercased() == lowerQuery
                        if lhsExact != rhsExact { return lhsExact }
                        let lhsPrefix = lhs.name.lowercased().hasPrefix(lowerQuery)
                        let rhsPrefix = rhs.name.lowercased().hasPrefix(lowerQuery)
                        if lhsPrefix != rhsPrefix { return lhsPrefix }
                        if lhs.isDependency != rhs.isDependency { return !lhs.isDependency }
                        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    }

                self.globalSearch.isSearching = false
                self.globalSearch.symbolMatches = Array(deduplicated.prefix(120))
                self.globalSearch.selectedIndex = 0
                if deduplicated.isEmpty && anyIndexing {
                    self.globalSearch.statusNote = "Language Server is still indexing…"
                }
            }
        }
    }

    // MARK: - Private Navigation & Multi-Language LSP Helpers

    private func readyLanguageServerOrShowBanner(
        forURI uri: String
    ) -> (service: any LanguageServerProtocol, language: SupportedLanguageID)? {
        guard let session = activeSession else {
            showBanner("Open a project first to use code navigation")
            return nil
        }

        let monacoLang = tabs.first(where: { $0.uri == uri })?.language ?? ""
        guard let language = LanguageDetector.languageServerKind(forMonacoLanguage: monacoLang, uri: uri) else {
            showBanner("Code navigation is supported for Java, Go, Python, and JS/TS files")
            return nil
        }

        let service: any LanguageServerProtocol
        if let existing = session.languageServices[language] {
            lspCoordinator.touch(session: session, language: language)
            service = existing
        } else {
            service = ensureLanguageServerStarted(for: language, in: session)
        }

        let status = session.status(for: language)
        if case .unavailable(let reason) = status {
            showBanner("\(language.serverDisplayName) unavailable: \(reason)")
            return nil
        }
        return (service, language)
    }

    private func recordCursorAnchorBeforeNavigation(uri: String, line: Int, column: Int) {
        navigationHistory.updateCurrentPosition(uri: uri, line: line, column: column)
        updateTabPosition(uri: uri, line: line, column: column)
    }

    private func syncCurrentTabIntoHistory() {
        guard let tab = activeTab else { return }
        navigationHistory.updateCurrentPosition(
            uri: tab.uri,
            line: tab.cursorLine,
            column: tab.cursorColumn,
            scrollTop: tab.scrollTop
        )
    }

    private func runNavigationTask(
        for language: SupportedLanguageID,
        _ operation: @escaping @MainActor () async throws -> Void
    ) {
        activeNavigationTask?.cancel()
        isNavigatingDefinition = true

        activeNavigationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.isNavigatingDefinition = false
                }
            }
            do {
                try await operation()
            } catch is CancellationError {
                // Superseded by a newer navigation request.
            } catch let capError as LanguageServerCapabilityError {
                guard !Task.isCancelled else { return }
                self.showBanner(capError.localizedDescription)
            } catch {
                guard !Task.isCancelled else { return }
                let status = self.activeSession?.status(for: language) ?? .stopped
                if status.isIndexingOrStarting {
                    let isSlow = self.activeSession?.isSlowStarting(language: language) ?? false
                    self.showBanner(status.indexingNoticeMessage(for: language, isSlowStartup: isSlow))
                } else {
                    self.showBanner("Navigation failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func executeShowUsages(
        service: any LanguageServerProtocol,
        language: SupportedLanguageID,
        uri: String,
        line: Int,
        column: Int,
        symbolTitle: String
    ) async {
        do {
            let locations = try await service.references(
                uri: uri,
                line: line,
                column: column,
                includeDeclaration: false
            )
            guard !Task.isCancelled else { return }

            if locations.isEmpty {
                showEmptyNavigationResult("No usages found for \(symbolTitle)", for: language)
                return
            }

            let declLine = lineText(uri: uri, oneBasedLine: line)
            let targetKind = ReferenceUsageClassifier.inferTargetKind(
                declarationLine: declLine,
                symbolName: symbolTitle
            )
            let preferCallsFirst = (targetKind == .callable)

            let items = await buildCandidateItems(
                from: locations,
                classifyUsages: true,
                preferCallsFirst: preferCallsFirst,
                subtitleHints: Array(repeating: nil, count: locations.count),
                service: service
            )
            guard !Task.isCancelled else { return }

            symbolPopupState = SymbolPopupState(
                kind: .usages,
                symbolTitle: symbolTitle,
                allItems: items,
                targetKind: targetKind,
                filterMode: .all,
                selectedIndex: 0,
                anchorRect: lastCursorAnchor
            )
        } catch is CancellationError {
            // Cancelled by newer request.
        } catch {
            guard !Task.isCancelled else { return }
            let status = activeSession?.status(for: language) ?? .stopped
            if status.isIndexingOrStarting {
                let isSlow = activeSession?.isSlowStarting(language: language) ?? false
                showBanner(status.indexingNoticeMessage(for: language, isSlowStartup: isSlow))
            } else {
                showBanner("Show Usages failed: \(error.localizedDescription)")
            }
        }
    }

    private func showEmptyNavigationResult(_ fallbackMessage: String, for language: SupportedLanguageID) {
        let status = activeSession?.status(for: language) ?? .stopped
        if status.isIndexingOrStarting {
            showIndexingNoticeNearCursor(for: language, status: status)
        } else {
            showBanner(fallbackMessage)
        }
    }

    private func showIndexingNoticeNearCursor(for language: SupportedLanguageID, status: JDTLSServiceStatus) {
        let isSlow = activeSession?.isSlowStarting(language: language) ?? false
        let message = status.indexingNoticeMessage(for: language, isSlowStartup: isSlow)
        indexingNotice = IndexingNoticeState(message: message, anchorRect: lastCursorAnchor)
        showBanner(message)
        indexingNoticeClearTask?.cancel()
        indexingNoticeClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(isSlow ? 4.5 : 3.0))
            guard !Task.isCancelled else { return }
            self?.indexingNotice = nil
        }
    }

    private func lineText(uri: String, oneBasedLine line: Int) -> String? {
        guard line >= 1 else { return nil }
        if let tab = tabs.first(where: { $0.uri == uri }) {
            let lines = tab.content.components(separatedBy: .newlines)
            return line <= lines.count ? lines[line - 1] : nil
        }
        if let fileURL = URL(string: uri), fileURL.isFileURL,
           let text = try? DocumentFileReader.readText(at: fileURL) {
            let lines = text.components(separatedBy: .newlines)
            return line <= lines.count ? lines[line - 1] : nil
        }
        return nil
    }

    private func buildCandidateItems(
        from locations: [LSPLocation],
        classifyUsages: Bool,
        preferCallsFirst: Bool = false,
        subtitleHints: [String?],
        service: any LanguageServerProtocol
    ) async -> [NavigationCandidateItem] {
        var textCache: [String: [String]] = [:]
        for tab in tabs {
            textCache[tab.uri] = tab.content.components(separatedBy: .newlines)
        }

        var items: [NavigationCandidateItem] = []
        items.reserveCapacity(locations.count)

        for (index, location) in locations.enumerated() {
            let uri = location.uri
            let lineNum = location.range.start.oneBasedLine
            let colNum = location.range.start.oneBasedColumn
            let isJDT = JDTURIParser.isJDTURI(uri)

            let lines: [String]
            if let cached = textCache[uri] {
                lines = cached
            } else if isJDT {
                if let parsed = JDTURIParser.parse(uri),
                   let attachedJar = attachedSourcesStore?.sourcesJarURL(for: parsed.dependencyKey),
                   let extracted = try? SourcesJarReader.extractSource(from: attachedJar, for: parsed) {
                    lines = extracted.components(separatedBy: .newlines)
                } else if let contents = try? await service.classFileContents(uri: uri) {
                    lines = contents.components(separatedBy: .newlines)
                } else {
                    lines = []
                }
                textCache[uri] = lines
            } else if let fileURL = URL(string: uri), fileURL.isFileURL,
                      let text = try? DocumentFileReader.readText(at: fileURL) {
                lines = text.components(separatedBy: .newlines)
                textCache[uri] = lines
            } else {
                lines = []
                textCache[uri] = []
            }

            let rawLine = (lineNum >= 1 && lineNum <= lines.count) ? lines[lineNum - 1] : ""
            let usageKind: UsageKind? = classifyUsages
                ? ReferenceUsageClassifier.classify(lineText: rawLine, oneBasedColumn: colNum)
                : nil

            let fileName: String
            let displayPath: String
            let isDep: Bool
            let depLabel: String?
            if let parsed = JDTURIParser.parse(uri) {
                fileName = parsed.className
                displayPath = parsed.virtualDisplayPath
                isDep = true
                depLabel = parsed.archiveName
            } else if let url = URL(string: uri), url.isFileURL {
                let origin = DocumentSourceOrigin.classifyFileURL(url, projectRootURL: project?.rootURL)
                fileName = url.lastPathComponent
                displayPath = displaySubtitle(of: url, origin: origin)
                isDep = origin.isDependency
                depLabel = origin.badgeLabel
            } else {
                fileName = uri
                displayPath = uri
                isDep = false
                depLabel = nil
            }

            let hint = index < subtitleHints.count ? subtitleHints[index] : nil
            items.append(
                NavigationCandidateItem(
                    location: location,
                    fileName: fileName,
                    displayPath: displayPath,
                    codeSnippet: rawLine,
                    usageKind: usageKind,
                    isDependency: isDep,
                    dependencyLabel: depLabel,
                    subtitleHint: hint
                )
            )
        }

        return ReferenceUsageClassifier.prioritizeCandidates(items, preferCallsFirst: preferCallsFirst)
    }

    private func wordAt(uri: String, line: Int, column: Int) -> String? {
        guard let tab = tabs.first(where: { $0.uri == uri }) else { return nil }
        let lines = tab.content.components(separatedBy: .newlines)
        guard line >= 1, line <= lines.count else { return nil }
        let lineText = lines[line - 1]
        let utf16 = Array(lineText.utf16)
        guard !utf16.isEmpty else { return nil }
        let idx = min(max(0, column - 1), utf16.count - 1)

        func isIdent(_ unit: UTF16.CodeUnit) -> Bool {
            (unit >= 48 && unit <= 57)
                || (unit >= 65 && unit <= 90)
                || (unit >= 97 && unit <= 122)
                || unit == 95
                || unit == 36
        }

        var probe = idx
        if !isIdent(utf16[probe]) && probe > 0 && isIdent(utf16[probe - 1]) {
            probe -= 1
        }
        guard isIdent(utf16[probe]) else { return nil }
        var start = probe
        while start > 0 && isIdent(utf16[start - 1]) { start -= 1 }
        var end = probe
        while end + 1 < utf16.count && isIdent(utf16[end + 1]) { end += 1 }
        return String(utf16CodeUnits: Array(utf16[start...end]), count: end - start + 1)
    }

    private func startDetectedLanguageServers(for session: ProjectWorkspaceSession) {
        if let primary = session.project.primaryLanguages.first {
            _ = ensureLanguageServerStarted(for: primary, in: session)
        }
    }

    @discardableResult
    private func ensureLanguageServerStarted(
        for language: SupportedLanguageID,
        in session: ProjectWorkspaceSession
    ) -> any LanguageServerProtocol {
        let activeTabLang = session.activeTab.flatMap {
            LanguageDetector.languageServerKind(forMonacoLanguage: $0.language, uri: $0.uri)
        }
        return lspCoordinator.ensureStarted(
            for: language,
            in: session,
            activeTabLanguage: activeTabLang
        )
    }

    private func syncOpenedTabsToLanguageServer(service: any LanguageServerProtocol, tabs: [DocumentTab]) async {
        let targetLang = service.language
        for tab in tabs {
            guard LanguageDetector.languageServerKind(forMonacoLanguage: tab.language, uri: tab.uri) == targetLang else {
                continue
            }
            let lspLangID: String
            if let fileURL = tab.fileURL {
                lspLangID = LanguageDetector.lspLanguageID(for: fileURL)
            } else {
                lspLangID = tab.language
            }
            await service.didOpenDocument(uri: tab.uri, languageID: lspLangID, text: tab.content)
        }
    }

    private func notifyLanguageServerOpened(tab: DocumentTab) {
        guard let session = activeSession,
              let lang = LanguageDetector.languageServerKind(forMonacoLanguage: tab.language, uri: tab.uri)
        else {
            return
        }
        let service = ensureLanguageServerStarted(for: lang, in: session)
        let lspLangID = tab.fileURL.map { LanguageDetector.lspLanguageID(for: $0) } ?? tab.language
        Task {
            await service.didOpenDocument(uri: tab.uri, languageID: lspLangID, text: tab.content)
        }
    }

    private func navigateToLSPLocation(_ location: LSPLocation, recordHistory: Bool) async {
        let line = location.range.start.oneBasedLine
        let column = location.range.start.oneBasedColumn

        if JDTURIParser.isJDTURI(location.uri) {
            await openJDTLocation(uri: location.uri, line: line, column: column, scrollTop: nil, recordHistory: recordHistory)
            return
        }

        if let url = URL(string: location.uri), url.isFileURL {
            openFile(url, line: line, column: column, recordHistory: recordHistory)
            return
        }

        let fallbackURL = URL(fileURLWithPath: location.uri)
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            openFile(fallbackURL, line: line, column: column, recordHistory: recordHistory)
        } else {
            showBanner("Unsupported target URI: \(location.uri)")
        }
    }

    private func openJDTLocation(
        uri: String,
        line: Int,
        column: Int,
        scrollTop: Double?,
        recordHistory: Bool
    ) async {
        let parsed = JDTURIParser.parse(uri)
        let title = parsed?.className ?? "Dependency.class"
        let subtitle = parsed?.virtualDisplayPath ?? uri

        let destination = SourceLocation(
            uri: uri,
            filePath: nil,
            displayName: title,
            line: line,
            column: column,
            scrollTop: scrollTop ?? 0
        )

        if let existingIndex = tabs.firstIndex(where: { $0.uri == uri }) {
            let wasAlreadyActive = (activeTabID == uri)
            if recordHistory {
                syncCurrentTabIntoHistory()
                navigationHistory.navigate(to: destination)
            }
            tabs[existingIndex].cursorLine = destination.line
            tabs[existingIndex].cursorColumn = destination.column
            if let scrollTop {
                tabs[existingIndex].scrollTop = scrollTop
            }
            if wasAlreadyActive && scrollTop == nil {
                editorController.revealLocation(
                    EditorRevealLocationPayload(
                        line: destination.line,
                        column: destination.column,
                        highlight: true
                    )
                )
            } else {
                activateTab(tabs[existingIndex], line: destination.line, column: destination.column, scrollTop: scrollTop)
            }
            return
        }

        do {
            let (content, origin) = try await resolveJDTContent(uri: uri, parsed: parsed)
            let newTab = DocumentTab(
                uri: uri,
                fileURL: nil,
                title: title,
                subtitle: subtitle,
                language: "java",
                content: content,
                sourceOrigin: origin,
                cursorLine: destination.line,
                cursorColumn: destination.column,
                scrollTop: destination.scrollTop
            )

            if recordHistory {
                syncCurrentTabIntoHistory()
                navigationHistory.navigate(to: destination)
            }

            tabs.append(newTab)
            activateTab(newTab, line: destination.line, column: destination.column, scrollTop: scrollTop)
            notifyLanguageServerOpened(tab: newTab)
        } catch {
            showBanner("Failed to load dependency class: \(error.localizedDescription)")
        }
    }

    private func resolveJDTContent(
        uri: String,
        parsed: JDTClassFileURI?
    ) async throws -> (String, DocumentSourceOrigin) {
        let archiveName = parsed?.archiveName ?? "dependency.jar"
        let dependencyKey = parsed?.dependencyKey ?? archiveName

        if let parsed,
           let attachedJarURL = attachedSourcesStore?.sourcesJarURL(for: dependencyKey),
           let extracted = try? SourcesJarReader.extractSource(from: attachedJarURL, for: parsed) {
            return (
                extracted,
                .dependencySource(
                    archiveName: archiveName,
                    dependencyKey: dependencyKey,
                    attachedSourcesJarPath: attachedJarURL.path
                )
            )
        }

        guard let jdtlsService = activeSession?.jdtlsService else {
            throw LSPClientError.notStarted
        }

        guard let contents = try await jdtlsService.classFileContents(uri: uri),
              !contents.isEmpty
        else {
            throw LSPClientError.invalidResponse("Empty class file contents from JDT LS")
        }

        let origin: DocumentSourceOrigin = DecompiledContentDetector.isDecompiled(contents)
            ? .dependencyDecompiled(archiveName: archiveName, dependencyKey: dependencyKey)
            : .dependencySource(archiveName: archiveName, dependencyKey: dependencyKey, attachedSourcesJarPath: nil)

        return (contents, origin)
    }

    private func navigateWithoutRecording(to location: SourceLocation) {
        let restoredScrollTop: Double? = location.scrollTop > 0
            ? location.scrollTop
            : (location.line == 1 ? 0 : nil)

        if let filePath = location.filePath {
            openFile(
                URL(fileURLWithPath: filePath),
                line: location.line,
                column: location.column,
                scrollTop: restoredScrollTop,
                recordHistory: false
            )
        } else if JDTURIParser.isJDTURI(location.uri) {
            Task { @MainActor [weak self] in
                await self?.openJDTLocation(
                    uri: location.uri,
                    line: location.line,
                    column: location.column,
                    scrollTop: restoredScrollTop,
                    recordHistory: false
                )
            }
        } else if let tab = tabs.first(where: { $0.uri == location.uri }) {
            activateTab(tab, line: location.line, column: location.column, scrollTop: restoredScrollTop)
        }
    }

    private func activateTab(
        _ tab: DocumentTab,
        line: Int,
        column: Int,
        scrollTop: Double?
    ) {
        activeTabID = tab.uri
        editorController.openDocument(
            EditorOpenDocumentPayload(
                uri: tab.uri,
                content: tab.content,
                language: tab.language,
                line: line,
                column: column,
                scrollTop: scrollTop,
                readOnly: true
            )
        )
    }

    private func handleBridgeEvent(_ event: EditorBridgeEvent) {
        switch event {
        case .ready:
            if let tab = activeTab {
                activateTab(tab, line: tab.cursorLine, column: tab.cursorColumn, scrollTop: tab.scrollTop)
            }
        case .cursorChanged(let cursor):
            updateTabPosition(uri: cursor.uri, line: cursor.line, column: cursor.column)
            navigationHistory.updateCurrentPosition(
                uri: cursor.uri,
                line: cursor.line,
                column: cursor.column
            )
            lastCursorAnchor = editorController.anchorRect(
                pixelX: cursor.pixelX,
                pixelY: cursor.pixelY,
                lineHeight: cursor.lineHeight
            )
        case .clicked(let click):
            lastClickEvent = click
            lastCursorAnchor = editorController.anchorRect(
                pixelX: click.pixelX,
                pixelY: click.pixelY,
                lineHeight: click.lineHeight
            )
            if click.metaKey && click.altKey {
                goToImplementations(uri: click.uri, line: click.line, column: click.column)
            } else if click.metaKey {
                goToDefinition(uri: click.uri, line: click.line, column: click.column)
            } else if click.altKey {
                showUsages(
                    uri: click.uri,
                    line: click.line,
                    column: click.column,
                    symbolTitle: click.wordAtPosition
                )
            }
        case .cmdHoverChanged:
            break
        case .scrollChanged(let scroll):
            if let idx = tabs.firstIndex(where: { $0.uri == scroll.uri }) {
                tabs[idx].scrollTop = scroll.scrollTop
            }
            navigationHistory.updateCurrentScrollTop(uri: scroll.uri, scrollTop: scroll.scrollTop)
        case .shortcutAction(let action):
            switch action.action {
            case "find": triggerFindInFile()
            case "back": goBack()
            case "forward": goForward()
            case "globalSearch": handleReservedShortcut(.globalSearch)
            case "goToLine": isGoToLineSheetPresented = true
            case "goToDeclaration": goToDefinitionAtCursor()
            case "goToImplementation": goToImplementationsAtCursor()
            case "goToSuperMethod": goToSuperMethodAtCursor()
            case "findUsages": showUsagesAtCursor()
            default: break
            }
        case .error(let message):
            showBanner(message)
        }
    }

    private func updateTabPosition(uri: String, line: Int, column: Int) {
        if let idx = tabs.firstIndex(where: { $0.uri == uri }) {
            tabs[idx].cursorLine = line
            tabs[idx].cursorColumn = column
        }
    }

    private func relativePath(of fileURL: URL) -> String {
        guard let rootPath = project?.rootURL.standardizedFileURL.resolvingSymlinksInPath().path else {
            return fileURL.path
        }
        let filePath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if filePath.hasPrefix(prefix) {
            return String(filePath.dropFirst(prefix.count))
        }
        return fileURL.lastPathComponent
    }

    private func displaySubtitle(of fileURL: URL, origin: DocumentSourceOrigin) -> String {
        if case .externalDependency(_, let libraryLabel) = origin {
            let path = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
            for marker in ["/node_modules/", "/pkg/mod/", "/site-packages/", "/dist-packages/", "/.venv/", "/venv/", "/vendor/"] {
                if let range = path.range(of: marker, options: .backwards) {
                    return String(path[range.lowerBound...].dropFirst())
                }
            }
            if !libraryLabel.isEmpty && libraryLabel != fileURL.lastPathComponent {
                return "\(libraryLabel)/\(fileURL.lastPathComponent)"
            }
            return fileURL.path
        }
        return relativePath(of: fileURL)
    }

    private func showBanner(_ message: String) {
        statusBannerMessage = message
        bannerClearTask?.cancel()
        bannerClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.statusBannerMessage = nil
        }
    }

    private func installMouseBackForwardMonitor() {
        mouseMonitorToken.token = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            // Standard macOS mouse side buttons: 3 = Back, 4 = Forward
            if event.buttonNumber == 3 {
                Task { @MainActor [weak self] in
                    self?.goBack()
                }
                return nil
            } else if event.buttonNumber == 4 {
                Task { @MainActor [weak self] in
                    self?.goForward()
                }
                return nil
            }
            return event
        }
    }

    private func installKeyboardMonitor() {
        keyMonitorToken.token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let modifiers = event.modifierFlags
            let handled = MainActor.assumeIsolated {
                self?.handleMonitorKeyDown(keyCode: keyCode, modifiers: modifiers) ?? false
            }
            return handled ? nil : event
        }
    }

    private func handleMonitorKeyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        sawNonShiftKeySinceShiftDown = true

        if globalSearch.isPresented {
            let count = globalSearch.currentResultCount
            switch keyCode {
            case 53: // Esc
                dismissGlobalSearch()
                return true
            case 125: // Down Arrow
                if count > 0 {
                    globalSearch.selectedIndex = (globalSearch.selectedIndex + 1) % count
                }
                return true
            case 126: // Up Arrow
                if count > 0 {
                    globalSearch.selectedIndex = (globalSearch.selectedIndex - 1 + count) % count
                }
                return true
            case 36, 76: // Return / Enter
                activateSelectedGlobalSearchResult()
                return true
            default:
                break
            }
        }

        // Handle popup keyboard navigation even when WKWebView currently holds first responder.
        if var popup = symbolPopupState {
            let items = popup.visibleItems
            switch keyCode {
            case 53: // Esc
                dismissSymbolPopup()
                return true
            case 125: // Down Arrow
                if !items.isEmpty {
                    popup.selectedIndex = (popup.selectedIndex + 1) % items.count
                    symbolPopupState = popup
                }
                return true
            case 126: // Up Arrow
                if !items.isEmpty {
                    popup.selectedIndex = (popup.selectedIndex - 1 + items.count) % items.count
                    symbolPopupState = popup
                }
                return true
            case 36, 76: // Return / Enter
                if !items.isEmpty {
                    let safeIndex = min(max(0, popup.selectedIndex), items.count - 1)
                    let chosen = items[safeIndex]
                    selectPopupCandidate(chosen)
                }
                return true
            default:
                break
            }
        }

        // Support IDEA's Option+Cmd+F7 (Show Usages) and Option+F7 reliably across WKWebView.
        if keyCode == 98 && modifiers.contains(.option) {
            showUsagesAtCursor()
            return true
        }

        return false
    }

    private func installDoubleShiftMonitor() {
        flagsMonitorToken.token = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let keyCode = event.keyCode
            let modifiers = event.modifierFlags
            let timestamp = event.timestamp
            MainActor.assumeIsolated {
                self?.handleModifierFlagsChanged(keyCode: keyCode, modifiers: modifiers, timestamp: timestamp)
            }
            return event
        }
    }

    private func handleModifierFlagsChanged(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        timestamp: TimeInterval
    ) {
        let isShiftKey = (keyCode == 56 || keyCode == 60)
        let cleanModifiers = modifiers.intersection(.deviceIndependentFlagsMask)

        if !isShiftKey {
            lastShiftReleaseTime = nil
            wasShiftPressed = false
            return
        }

        let shiftNowDown = cleanModifiers == .shift
        if shiftNowDown && !wasShiftPressed {
            wasShiftPressed = true
            sawNonShiftKeySinceShiftDown = false
        } else if cleanModifiers.isEmpty && wasShiftPressed {
            wasShiftPressed = false
            guard !sawNonShiftKeySinceShiftDown else {
                lastShiftReleaseTime = nil
                return
            }
            if let prev = lastShiftReleaseTime, (timestamp - prev) <= 0.38 {
                lastShiftReleaseTime = nil
                openGlobalSearch(tab: .files)
            } else {
                lastShiftReleaseTime = timestamp
            }
        } else {
            wasShiftPressed = false
            lastShiftReleaseTime = nil
        }
    }
}

private final class EventMonitorToken: @unchecked Sendable {
    var token: Any?

    deinit {
        if let token {
            NSEvent.removeMonitor(token)
        }
    }
}
