import AppKit
import CodeViewerCore
import Foundation
import Observation

@Observable
@MainActor
public final class WorkspaceViewModel {
    public private(set) var project: JavaProjectInfo?
    public private(set) var rootNode: FileTreeNode?
    public var selectedTreeURL: URL?

    public private(set) var tabs: [DocumentTab] = []
    public private(set) var activeTabID: String?
    public private(set) var navigationHistory = NavigationHistory()

    public private(set) var lastCursorAnchor: EditorAnchorRect?
    public private(set) var lastClickEvent: EditorClickEvent?
    public private(set) var statusBannerMessage: String?
    public var isGoToLineSheetPresented: Bool = false
    public var showIgnoredDirectories: Bool = false {
        didSet {
            if let project {
                reloadProjectTree(rootURL: project.rootURL)
            }
        }
    }

    public let editorController = MonacoEditorController()
    private var bannerClearTask: Task<Void, Never>?
    private let mouseMonitorToken = MouseMonitorToken()

    public var activeTab: DocumentTab? {
        guard let activeTabID else { return nil }
        return tabs.first { $0.uri == activeTabID }
    }

    public init() {
        editorController.onEvent = { [weak self] event in
            self?.handleBridgeEvent(event)
        }
        installMouseBackForwardMonitor()
    }

    public func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Java Project"
        panel.message = "Select a local Java / Maven / Gradle project folder"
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
            self.project = detected
            self.tabs.removeAll()
            self.activeTabID = nil
            self.selectedTreeURL = nil
            self.navigationHistory.reset()
            self.lastCursorAnchor = nil
            self.lastClickEvent = nil
            self.editorController.clearDocument()

            reloadProjectTree(rootURL: detected.rootURL)
            showBanner("Opened \(detected.name) (\(detected.buildSystem.displayTitle))")
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    public func reloadProjectTree(rootURL: URL? = nil) {
        let targetURL = rootURL ?? project?.rootURL
        guard let targetURL else { return }

        let filter = showIgnoredDirectories
            ? FileTreeFilter(ignoredDirectoryNames: [], ignoredFileNames: [".DS_Store"])
            : FileTreeFilter()

        let root = FileTreeNode(rootURL: targetURL, filter: filter)
        root.expand()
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
            if recordHistory {
                navigationHistory.navigate(to: destination)
            }
            tabs[existingIndex].cursorLine = destination.line
            tabs[existingIndex].cursorColumn = destination.column
            if let scrollTop {
                tabs[existingIndex].scrollTop = scrollTop
            }
            activateTab(tabs[existingIndex], line: destination.line, column: destination.column, scrollTop: scrollTop)
            return
        }

        do {
            let content = try DocumentFileReader.readText(at: standardized)
            let language = LanguageDetector.monacoLanguage(for: standardized)
            let subtitle = relativePath(of: standardized)
            let newTab = DocumentTab(
                uri: uri,
                fileURL: standardized,
                title: standardized.lastPathComponent,
                subtitle: subtitle,
                language: language,
                content: content,
                cursorLine: destination.line,
                cursorColumn: destination.column,
                scrollTop: destination.scrollTop
            )

            if recordHistory {
                navigationHistory.navigate(to: destination)
            }

            tabs.append(newTab)
            activateTab(newTab, line: destination.line, column: destination.column, scrollTop: scrollTop)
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
        navigationHistory.navigate(to: destination)
        if let url = tab.fileURL {
            selectedTreeURL = url
            rootNode?.revealNode(for: url)
        }
        activateTab(tab, line: tab.cursorLine, column: tab.cursorColumn, scrollTop: tab.scrollTop)
    }

    public func closeActiveTab() {
        guard let activeTabID else { return }
        closeTab(id: activeTabID)
    }

    public func closeTab(id tabID: String) {
        guard let index = tabs.firstIndex(where: { $0.uri == tabID }) else { return }
        let wasActive = (activeTabID == tabID)
        tabs.remove(at: index)

        guard wasActive else { return }
        if tabs.isEmpty {
            activeTabID = nil
            editorController.clearDocument()
        } else {
            let nextIndex = min(index, tabs.count - 1)
            let nextTab = tabs[nextIndex]
            selectTab(nextTab)
        }
    }

    public func goBack() {
        guard let target = navigationHistory.goBack() else { return }
        navigateWithoutRecording(to: target)
    }

    public func goForward() {
        guard let target = navigationHistory.goForward() else { return }
        navigateWithoutRecording(to: target)
    }

    public func triggerFindInFile() {
        guard activeTab != nil else { return }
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

    public func handleReservedShortcut(_ shortcut: IDEAShortcut) {
        showBanner("\(shortcut.title) (\(shortcut.displayKeyCombo)) — ready for next phase")
    }

    private func navigateWithoutRecording(to location: SourceLocation) {
        if let filePath = location.filePath {
            openFile(
                URL(fileURLWithPath: filePath),
                line: location.line,
                column: location.column,
                scrollTop: location.scrollTop,
                recordHistory: false
            )
        } else if let tab = tabs.first(where: { $0.uri == location.uri }) {
            activateTab(tab, line: location.line, column: location.column, scrollTop: location.scrollTop)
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
            if click.metaKey {
                let symbol = click.wordAtPosition ?? "symbol"
                showBanner("⌘Click on '\(symbol)' at \(click.line):\(click.column) — JDT LS navigation hooks in Phase 2")
            }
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
            case "goToDeclaration": handleReservedShortcut(.goToDeclaration)
            case "goToImplementation": handleReservedShortcut(.goToImplementation)
            case "findUsages": handleReservedShortcut(.findUsages)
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
        guard let rootPath = project?.rootURL.standardizedFileURL.path else {
            return fileURL.path
        }
        let filePath = fileURL.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if filePath.hasPrefix(prefix) {
            return String(filePath.dropFirst(prefix.count))
        }
        return fileURL.lastPathComponent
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
}

private final class MouseMonitorToken: @unchecked Sendable {
    var token: Any?

    deinit {
        if let token {
            NSEvent.removeMonitor(token)
        }
    }
}
