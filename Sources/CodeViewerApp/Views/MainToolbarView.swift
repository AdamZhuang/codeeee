import CodeViewerCore
import SwiftUI

public struct MainToolbarView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @State private var isProjectSwitcherPresented = false
    @State private var isSwitcherHovered = false
    @State private var isSearchHovered = false

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        HStack(spacing: 10) {
            if let session = viewModel.activeSession {
                projectWidgetButton(session: session, palette: palette)
            }

            historyButtons(palette: palette)

            Spacer(minLength: 8)

            searchEverywhereButton(palette: palette)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if let activeTab = viewModel.activeTab {
                    codeNavButtons(tab: activeTab, palette: palette)
                    palette.border.frame(width: 1, height: 18)
                }

                ThemeControlsView(viewModel: viewModel, palette: palette)
            }
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(palette.chromeBackground)
    }

    private func projectWidgetButton(session: ProjectWorkspaceSession, palette: ThemePalette) -> some View {
        Button {
            isProjectSwitcherPresented.toggle()
        } label: {
            HStack(spacing: 7) {
                ProjectBadgeAvatar(
                    initials: session.badgeInitials,
                    colorHex: session.badgeColorHex,
                    size: 20
                )

                Text(session.project.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                Text(session.project.buildSystem.displayTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(palette.windowBackground, in: Capsule())
                    .overlay(Capsule().stroke(palette.border.opacity(0.8), lineWidth: 0.75))

                Circle()
                    .fill(statusDotColor(session.primaryBadgeStatus, palette: palette))
                    .frame(width: 6, height: 6)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isProjectSwitcherPresented || isSwitcherHovered ? palette.elevatedBackground : palette.windowBackground.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isProjectSwitcherPresented ? palette.accent : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isSwitcherHovered = $0 }
        .help("Switch or Open Projects (\(viewModel.sessions.count) open)")
        .popover(isPresented: $isProjectSwitcherPresented, arrowEdge: .bottom) {
            ProjectSwitcherPopoverView(
                viewModel: viewModel,
                palette: palette,
                onClose: { isProjectSwitcherPresented = false }
            )
        }
    }

    private func historyButtons(palette: ThemePalette) -> some View {
        HStack(spacing: 2) {
            ToolbarIconButton(
                systemImage: "chevron.left",
                isEnabled: viewModel.navigationHistory.canGoBack,
                palette: palette,
                helpText: "Back (\(IDEAShortcut.navigateBack.displayKeyCombo))"
            ) {
                viewModel.goBack()
            }

            ToolbarIconButton(
                systemImage: "chevron.right",
                isEnabled: viewModel.navigationHistory.canGoForward,
                palette: palette,
                helpText: "Forward (\(IDEAShortcut.navigateForward.displayKeyCombo))"
            ) {
                viewModel.goForward()
            }
        }
    }

    private func searchEverywhereButton(palette: ThemePalette) -> some View {
        Button {
            viewModel.openGlobalSearch(tab: .findInFiles)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondaryText)

                Text("Search Everywhere / Find in Files")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 10)

                Text(IDEAShortcut.globalSearch.displayKeyCombo)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(palette.chromeBackground, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.border, lineWidth: 0.75))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minWidth: 230, idealWidth: 300, maxWidth: 360)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSearchHovered ? palette.elevatedBackground : palette.windowBackground.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSearchHovered ? palette.accent.opacity(0.6) : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isSearchHovered = $0 }
        .help("Find in Files (\(IDEAShortcut.globalSearch.displayKeyCombo)) · Files (\(IDEAShortcut.searchFiles.displayKeyCombo)) · Double ⇧")
    }

    private func codeNavButtons(tab: DocumentTab, palette: ThemePalette) -> some View {
        HStack(spacing: 3) {
            ToolbarIconButton(
                systemImage: "arrow.right.doc.on.clipboard",
                isEnabled: true,
                palette: palette,
                helpText: "Go to Declaration (\(IDEAShortcut.goToDeclaration.displayKeyCombo))"
            ) {
                viewModel.goToDefinitionAtCursor()
            }

            ToolbarIconButton(
                systemImage: "arrow.down.right.circle",
                isEnabled: true,
                palette: palette,
                helpText: "Go to Implementation(s) (\(IDEAShortcut.goToImplementation.displayKeyCombo))"
            ) {
                viewModel.goToImplementationsAtCursor()
            }

            ToolbarIconButton(
                systemImage: "arrow.up.right.circle",
                isEnabled: true,
                palette: palette,
                helpText: "Go to Super Method / Class (\(IDEAShortcut.goToSuperMethod.displayKeyCombo))"
            ) {
                viewModel.goToSuperMethodAtCursor()
            }

            ToolbarIconButton(
                systemImage: "list.bullet.rectangle",
                isEnabled: true,
                palette: palette,
                helpText: "Show Usages / Callers (\(IDEAShortcut.findUsages.displayKeyCombo))"
            ) {
                viewModel.showUsagesAtCursor()
            }

            ToolbarIconButton(
                systemImage: "magnifyingglass",
                isEnabled: true,
                palette: palette,
                helpText: "Find in File (\(IDEAShortcut.findInFile.displayKeyCombo))"
            ) {
                viewModel.triggerFindInFile()
            }

            ToolbarIconButton(
                systemImage: "arrow.up.and.down.text.horizontal",
                isEnabled: true,
                palette: palette,
                helpText: "Go to Line/Column (\(IDEAShortcut.goToLine.displayKeyCombo))"
            ) {
                viewModel.isGoToLineSheetPresented = true
            }
        }
    }

    private func statusDotColor(_ status: JDTLSServiceStatus, palette: ThemePalette) -> Color {
        switch status {
        case .ready:
            return .green
        case .starting, .indexing:
            return palette.accent
        case .unavailable, .failed:
            return .orange
        case .stopped:
            return palette.secondaryText.opacity(0.45)
        }
    }
}

public struct ProjectBadgeAvatar: View {
    let initials: String
    let colorHex: String
    let size: CGFloat

    public init(initials: String, colorHex: String, size: CGFloat) {
        self.initials = initials
        self.colorHex = colorHex
        self.size = size
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: max(4, size * 0.24))
            .fill(Color(hex: colorHex))
            .frame(width: size, height: size)
            .overlay {
                Text(initials)
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
            }
    }
}

private struct ToolbarIconButton: View {
    let systemImage: String
    let isEnabled: Bool
    let palette: ThemePalette
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(
                    isEnabled
                        ? (isHovered ? palette.primaryText : palette.secondaryText)
                        : palette.secondaryText.opacity(0.35)
                )
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isEnabled && isHovered ? palette.elevatedBackground : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(isEnabled && isHovered ? palette.border : Color.clear, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct ProjectSwitcherPopoverView: View {
    @Bindable var viewModel: WorkspaceViewModel
    let palette: ThemePalette
    let onClose: () -> Void

    @State private var filterText = ""
    @State private var hoveredID: String?

    private var filteredSessions: [ProjectWorkspaceSession] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return viewModel.sessions }
        return viewModel.sessions.filter {
            $0.project.name.localizedCaseInsensitiveContains(q)
                || $0.id.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredRecent: [RecentProjectEntry] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return viewModel.recentUnopenedProjects }
        return viewModel.recentUnopenedProjects.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.rootPath.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if viewModel.sessions.count + viewModel.recentUnopenedProjects.count > 3 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                    TextField("Filter projects…", text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(palette.chromeBackground)

                palette.border.frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    sectionTitle("Opened Projects (\(filteredSessions.count))")
                    ForEach(filteredSessions) { session in
                        openedSessionRow(session)
                    }

                    if !filteredRecent.isEmpty {
                        palette.border.frame(height: 1)
                            .padding(.vertical, 4)

                        sectionTitle("Recent Projects")
                        ForEach(filteredRecent) { entry in
                            recentEntryRow(entry)
                        }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 340)

            palette.border.frame(height: 1)

            HStack {
                Button {
                    onClose()
                    viewModel.openProjectPanel()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11))
                        Text("Open Project…")
                            .font(.system(size: 11.5, weight: .medium))
                        KeycapBadgeView("⌘O", palette: palette)
                    }
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)

                Spacer()

                if viewModel.sessions.count > 1 {
                    Text("⌥⌘[ / ⌥⌘]")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(palette.secondaryText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.chromeBackground)
        }
        .frame(width: 350)
        .background(palette.elevatedBackground)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(palette.secondaryText)
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }

    private func openedSessionRow(_ session: ProjectWorkspaceSession) -> some View {
        let isActive = (session.id == viewModel.activeSessionID)
        let isHovered = (hoveredID == "open:\(session.id)")

        return HStack(spacing: 9) {
            ProjectBadgeAvatar(
                initials: session.badgeInitials,
                colorHex: session.badgeColorHex,
                size: 26
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(session.project.name)
                        .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)

                    Text(session.project.buildSystem.displayTitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(palette.windowBackground, in: Capsule())
                }

                let activeServer = session.activeServerStatus(for: session.activeTab)
                let serverStatus = activeServer?.status ?? .stopped
                let serverLabel = activeServer.map { $0.status.displayText(serverName: $0.language.serverDisplayName) } ?? "No LSP Active"
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor(serverStatus))
                        .frame(width: 6, height: 6)
                    Text("\(session.tabs.count) \(session.tabs.count == 1 ? "tab" : "tabs") · \(serverLabel)")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.accent)
            }

            Button {
                viewModel.closeProjectSession(id: session.id)
                if viewModel.sessions.isEmpty {
                    onClose()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 18, height: 18)
                    .background(
                        Circle()
                            .fill(isHovered ? palette.windowBackground : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .opacity(isHovered || !isActive ? 1 : 0.6)
            .help("Close Project")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isActive ? palette.selectionFill : (isHovered ? palette.windowBackground : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            let key = "open:\(session.id)"
            hoveredID = hovering ? key : (hoveredID == key ? nil : hoveredID)
        }
        .onTapGesture {
            viewModel.switchToSession(id: session.id)
            onClose()
        }
    }

    private func recentEntryRow(_ entry: RecentProjectEntry) -> some View {
        let isHovered = (hoveredID == "recent:\(entry.rootPath)")

        return HStack(spacing: 9) {
            ProjectBadgeAvatar(
                initials: entry.badgeInitials,
                colorHex: entry.badgeColorHex,
                size: 26
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text(entry.buildSystem.displayTitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(palette.windowBackground, in: Capsule())
                }

                Text(entry.abbreviatedPath())
                    .font(.system(size: 10))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer(minLength: 4)

            if isHovered {
                Button {
                    viewModel.removeRecentProject(path: entry.rootPath)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("Remove from Recent Projects")
            } else {
                Text(entry.relativeTimeText())
                    .font(.system(size: 10))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isHovered ? palette.windowBackground : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            let key = "recent:\(entry.rootPath)"
            hoveredID = hovering ? key : (hoveredID == key ? nil : hoveredID)
        }
        .onTapGesture {
            viewModel.openRecentProject(entry)
            onClose()
        }
    }

    private func statusDotColor(_ status: JDTLSServiceStatus) -> Color {
        switch status {
        case .ready:
            return .green
        case .starting, .indexing:
            return palette.accent
        case .unavailable, .failed:
            return .orange
        case .stopped:
            return palette.secondaryText.opacity(0.45)
        }
    }
}
