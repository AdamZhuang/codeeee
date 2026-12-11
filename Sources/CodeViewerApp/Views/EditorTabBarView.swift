import AppKit
import CodeViewerCore
import SwiftUI

public struct EditorTabBarView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @State private var isThemePopoverPresented = false
    @State private var isTabSwitcherPresented = false

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Button {
                        viewModel.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(viewModel.navigationHistory.canGoBack ? palette.primaryText : palette.secondaryText.opacity(0.45))
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.navigationHistory.canGoBack)
                    .help("Back (\(IDEAShortcut.navigateBack.displayKeyCombo))")

                    Button {
                        viewModel.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(viewModel.navigationHistory.canGoForward ? palette.primaryText : palette.secondaryText.opacity(0.45))
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.navigationHistory.canGoForward)
                    .help("Forward (\(IDEAShortcut.navigateForward.displayKeyCombo))")
                }
                .padding(.horizontal, 8)

                palette.border
                    .frame(width: 1, height: 18)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(Array(viewModel.tabs.enumerated()), id: \.element.id) { index, tab in
                                if index > 0 && viewModel.tabs[index - 1].isPinned && !tab.isPinned {
                                    palette.border
                                        .frame(width: 1, height: 16)
                                        .padding(.horizontal, 2)
                                }
                                TabChipView(
                                    tab: tab,
                                    isActive: tab.uri == viewModel.activeTabID,
                                    palette: palette,
                                    viewModel: viewModel
                                )
                                .id(tab.uri)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    .onAppear {
                        if let activeID = viewModel.activeTabID {
                            proxy.scrollTo(activeID, anchor: .center)
                        }
                    }
                    .onChange(of: viewModel.activeTabID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !viewModel.tabs.isEmpty {
                    tabSwitcherButton(palette: palette)
                        .padding(.horizontal, 4)

                    palette.border
                        .frame(width: 1, height: 18)
                }

                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    if viewModel.project != nil {
                        Button {
                            viewModel.openGlobalSearch(tab: .findInFiles)
                        } label: {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Find in Files (\(IDEAShortcut.globalSearch.displayKeyCombo)) / Files (\(IDEAShortcut.searchFiles.displayKeyCombo))")
                    }

                    if let activeTab = viewModel.activeTab {
                        if activeTab.sourceOrigin.isDependency {
                            Button("Attach Sources…") {
                                viewModel.attachSourcesForActiveTab()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("Attach a local *-sources.jar for \(activeTab.sourceOrigin.archiveName ?? "this dependency")")
                        }

                        Button {
                            viewModel.goToDefinitionAtCursor()
                        } label: {
                            Image(systemName: "arrow.right.doc.on.clipboard")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Declaration (\(IDEAShortcut.goToDeclaration.displayKeyCombo))")

                        Button {
                            viewModel.goToImplementationsAtCursor()
                        } label: {
                            Image(systemName: "arrow.down.right.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Implementation(s) (\(IDEAShortcut.goToImplementation.displayKeyCombo))")

                        Button {
                            viewModel.goToSuperMethodAtCursor()
                        } label: {
                            Image(systemName: "arrow.up.right.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Super Method / Class (\(IDEAShortcut.goToSuperMethod.displayKeyCombo))")

                        Button {
                            viewModel.showUsagesAtCursor()
                        } label: {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Show Usages / Callers (\(IDEAShortcut.findUsages.displayKeyCombo))")

                        Button {
                            viewModel.triggerFindInFile()
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Find in File (\(IDEAShortcut.findInFile.displayKeyCombo))")

                        Button {
                            viewModel.isGoToLineSheetPresented = true
                        } label: {
                            Image(systemName: "arrow.up.and.down.text.horizontal")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.primaryText)
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Line/Column (\(IDEAShortcut.goToLine.displayKeyCombo))")
                    }

                    themeControls(palette: palette)
                }
                .fixedSize()
                .padding(.leading, 6)
                .padding(.trailing, 10)
            }
            .frame(height: 36)
            .background(palette.chromeBackground)

            if let tab = viewModel.activeTab, tab.sourceOrigin.isDependency {
                palette.border.frame(height: 1)
                dependencyBanner(for: tab, palette: palette)
            }
        }
    }

    private func themeControls(palette: ThemePalette) -> some View {
        HStack(spacing: 5) {
            Button {
                isThemePopoverPresented.toggle()
            } label: {
                HStack(spacing: 6) {
                    DualThemeSwatchView(palette: palette, size: 10)

                    Text(viewModel.resolvedThemeID.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)

                    if viewModel.themePreference == .followSystem {
                        Text("Auto")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(palette.windowBackground, in: Capsule())
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(palette.elevatedBackground, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(isThemePopoverPresented ? palette.accent : palette.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Choose Editor & UI Theme")
            .popover(isPresented: $isThemePopoverPresented, arrowEdge: .bottom) {
                ThemePickerPopoverView(
                    viewModel: viewModel,
                    activePalette: palette,
                    onClose: { isThemePopoverPresented = false }
                )
            }

            Button {
                viewModel.toggleDarkLightTheme()
            } label: {
                Image(systemName: palette.isDark ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.isDark ? Color(hex: "#E8B349") : Color(hex: "#3574F0"))
                    .frame(width: 24, height: 22)
                    .background(palette.elevatedBackground, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(
                palette.isDark
                    ? "Switch to Light Theme (\(viewModel.lastLightThemeID.displayName))"
                    : "Switch to Dark Theme (\(viewModel.lastDarkThemeID.displayName))"
            )
        }
    }

    private func dependencyBanner(for tab: DocumentTab, palette: ThemePalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.sourceOrigin.isDecompiled ? "doc.badge.gearshape" : "shippingbox")
                .font(.system(size: 11))
                .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : palette.accent)

            Text(tab.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            if let badge = tab.sourceOrigin.badgeLabel {
                Text(badge)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        (tab.sourceOrigin.isDecompiled ? Color.orange : palette.accent).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : palette.accent)
            }

            Spacer()

            Button(tab.sourceOrigin.isDecompiled ? "Attach Sources…" : "Change Sources JAR…") {
                viewModel.attachSourcesForActiveTab()
            }
            .buttonStyle(.link)
            .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(palette.sidebarBackground)
    }

    private func tabSwitcherButton(palette: ThemePalette) -> some View {
        Button {
            isTabSwitcherPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 10))
                Text("\(viewModel.tabs.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(isTabSwitcherPresented ? palette.primaryText : palette.secondaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isTabSwitcherPresented ? palette.accent.opacity(0.18) : palette.elevatedBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isTabSwitcherPresented ? palette.accent : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Manage Open Tabs (\(viewModel.tabs.count))")
        .popover(isPresented: $isTabSwitcherPresented, arrowEdge: .bottom) {
            TabSwitcherPopoverView(
                viewModel: viewModel,
                palette: palette,
                onClose: { isTabSwitcherPresented = false }
            )
        }
    }
}

private struct TabChipView: View {
    let tab: DocumentTab
    let isActive: Bool
    let palette: ThemePalette
    @Bindable var viewModel: WorkspaceViewModel

    @State private var isHovered = false
    @State private var isCloseHovered = false

    var body: some View {
        let avail = viewModel.tabActionAvailability(for: tab.uri)
        HStack(spacing: 5) {
            if tab.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9.5))
                    .foregroundStyle(palette.accent)
            }

            if tab.sourceOrigin.isDependency {
                Image(systemName: tab.sourceOrigin.isDecompiled ? "gearshape" : "shippingbox")
                    .font(.system(size: 10))
                    .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : palette.accent)
            }

            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? palette.primaryText : (isHovered ? palette.primaryText.opacity(0.9) : palette.secondaryText))
                .lineLimit(1)

            Button {
                viewModel.closeTab(id: tab.uri)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isCloseHovered ? palette.primaryText : palette.secondaryText)
                    .frame(width: 14, height: 14)
                    .background(
                        Circle()
                            .fill(isCloseHovered ? palette.border.opacity(0.6) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .opacity(showCloseAffordance ? 1 : 0)
            .onHover { hovering in
                isCloseHovered = hovering
            }
            .help("Close Tab (\(IDEAShortcut.closeTab.displayKeyCombo))")
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(chipBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(chipBorder, lineWidth: 1)
        )
        .overlay(
            MiddleClickHandlerView {
                viewModel.closeTab(id: tab.uri)
            }
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onTapGesture {
            viewModel.selectTab(tab)
        }
        .contextMenu {
            Button("Close") {
                viewModel.closeTab(id: tab.uri)
            }

            Button("Close Other Tabs") {
                viewModel.closeOtherTabs(keeping: tab.uri)
            }
            .disabled(!avail.canCloseOthers)

            Button("Close Tabs to the Left") {
                viewModel.closeTabsToLeft(of: tab.uri)
            }
            .disabled(!avail.canCloseToLeft)

            Button("Close Tabs to the Right") {
                viewModel.closeTabsToRight(of: tab.uri)
            }
            .disabled(!avail.canCloseToRight)

            if avail.hasPinnedTabs {
                Button("Close Unpinned Tabs") {
                    viewModel.closeAllTabs(includingPinned: false)
                }
                .disabled(!avail.canCloseUnpinned)

                Button("Close All Tabs (Including Pinned)") {
                    viewModel.closeAllTabs(includingPinned: true)
                }
            } else {
                Button("Close All Tabs") {
                    viewModel.closeAllTabs(includingPinned: true)
                }
                .disabled(!avail.canCloseAll)
            }

            Divider()

            Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") {
                viewModel.togglePinTab(id: tab.uri)
            }

            Divider()

            Button("Reveal in Sidebar") {
                viewModel.revealTabInSidebar(id: tab.uri)
            }
            .disabled(!avail.canRevealInSidebar)

            Button("Copy Path") {
                viewModel.copyTabPath(id: tab.uri, relative: false)
            }

            Button("Copy Relative Path") {
                viewModel.copyTabPath(id: tab.uri, relative: true)
            }
        }
        .help(tab.subtitle)
    }

    private var showCloseAffordance: Bool {
        if tab.isPinned {
            return isHovered
        }
        return isActive || isHovered
    }

    private var chipBackground: Color {
        if isActive {
            return palette.editorBackground
        }
        if isHovered {
            return palette.elevatedBackground.opacity(0.85)
        }
        return Color.clear
    }

    private var chipBorder: Color {
        if isActive {
            return palette.accent.opacity(0.65)
        }
        if isHovered {
            return palette.border
        }
        return Color.clear
    }
}

private struct MiddleClickHandlerView: NSViewRepresentable {
    let onMiddleClick: () -> Void

    func makeNSView(context: Context) -> MiddleClickNSView {
        let view = MiddleClickNSView()
        view.onMiddleClick = onMiddleClick
        return view
    }

    func updateNSView(_ nsView: MiddleClickNSView, context: Context) {
        nsView.onMiddleClick = onMiddleClick
    }
}

private final class MiddleClickNSView: NSView {
    var onMiddleClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent,
              (event.type == .otherMouseDown || event.type == .otherMouseUp),
              event.buttonNumber == 2
        else {
            return nil
        }
        let localPoint = convert(point, from: superview)
        return bounds.contains(localPoint) ? self : nil
    }

    override func otherMouseDown(with event: NSEvent) {
        // Accept press so AppKit delivers the matching otherMouseUp to this view.
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseUp(with: event)
            return
        }
        let localPoint = convert(event.locationInWindow, from: nil)
        if bounds.contains(localPoint) {
            onMiddleClick?()
        }
    }
}

private struct TabSwitcherPopoverView: View {
    @Bindable var viewModel: WorkspaceViewModel
    let palette: ThemePalette
    let onClose: () -> Void

    @State private var hoveredURI: String?

    var body: some View {
        let activeAvail = viewModel.tabActionAvailability()
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Open Tabs")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("\(viewModel.tabs.count)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(palette.windowBackground, in: Capsule())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.chromeBackground)

            palette.border.frame(height: 1)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(viewModel.tabs) { tab in
                        tabRow(for: tab)
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 300)

            palette.border.frame(height: 1)

            HStack(spacing: 8) {
                Button("Close Others") {
                    if let activeID = viewModel.activeTabID {
                        viewModel.closeOtherTabs(keeping: activeID)
                    }
                    if viewModel.tabs.count <= 1 {
                        onClose()
                    }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(activeAvail.canCloseOthers ? palette.accent : palette.secondaryText.opacity(0.45))
                .disabled(!activeAvail.canCloseOthers)

                Spacer()

                if activeAvail.hasPinnedTabs {
                    Button("Close Unpinned") {
                        viewModel.closeAllTabs(includingPinned: false)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                    .foregroundStyle(activeAvail.canCloseUnpinned ? palette.primaryText : palette.secondaryText.opacity(0.45))
                    .disabled(!activeAvail.canCloseUnpinned)
                }

                Button("Close All") {
                    viewModel.closeAllTabs(includingPinned: true)
                    onClose()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(viewModel.tabs.isEmpty ? palette.secondaryText.opacity(0.45) : .red.opacity(0.9))
                .disabled(viewModel.tabs.isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.chromeBackground)
        }
        .frame(width: 320)
        .background(palette.elevatedBackground)
    }

    private func tabRow(for tab: DocumentTab) -> some View {
        let isActive = (tab.uri == viewModel.activeTabID)
        let isHovered = (hoveredURI == tab.uri)

        return HStack(spacing: 8) {
            Image(systemName: tab.sourceOrigin.isDependency ? (tab.sourceOrigin.isDecompiled ? "gearshape" : "shippingbox") : "cup.and.saucer.fill")
                .font(.system(size: 11))
                .foregroundStyle(tab.sourceOrigin.isDependency ? (tab.sourceOrigin.isDecompiled ? .orange : palette.accent) : .orange)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Text(tab.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer(minLength: 4)

            Button {
                viewModel.togglePinTab(id: tab.uri)
            } label: {
                Image(systemName: tab.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(tab.isPinned ? palette.accent : palette.secondaryText.opacity(isHovered ? 0.9 : 0))
            }
            .buttonStyle(.plain)
            .help(tab.isPinned ? "Unpin Tab" : "Pin Tab")

            Button {
                viewModel.closeTab(id: tab.uri)
                if viewModel.tabs.isEmpty {
                    onClose()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .opacity(isHovered || isActive ? 1 : 0.45)
            .help("Close Tab")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? palette.selectionFill : (isHovered ? palette.windowBackground : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredURI = hovering ? tab.uri : (hoveredURI == tab.uri ? nil : hoveredURI)
        }
        .onTapGesture {
            viewModel.selectTab(tab)
            onClose()
        }
    }
}

private struct DualThemeSwatchView: View {
    let palette: ThemePalette
    let size: CGFloat

    var body: some View {
        HStack(spacing: -size * 0.28) {
            Circle()
                .fill(palette.editorBackground)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(palette.primaryText.opacity(0.32), lineWidth: 0.9)
                )

            Circle()
                .fill(palette.keywordColor)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(palette.elevatedBackground, lineWidth: 0.9)
                )
        }
    }
}

private struct ThemePickerPopoverView: View {
    @Bindable var viewModel: WorkspaceViewModel
    let activePalette: ThemePalette
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Theme")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(activePalette.primaryText)
                Spacer()
                Text(activePalette.isDark ? "Dark" : "Light")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(activePalette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(activePalette.windowBackground, in: Capsule())
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)

            sectionHeader("Dark")
            ForEach(AppThemeID.darkThemes) { themeID in
                themeRow(for: themeID)
            }

            activePalette.border.frame(height: 1)
                .padding(.vertical, 2)

            sectionHeader("Light")
            ForEach(AppThemeID.lightThemes) { themeID in
                themeRow(for: themeID)
            }

            activePalette.border.frame(height: 1)
                .padding(.vertical, 2)

            followSystemRow
        }
        .padding(8)
        .frame(width: 264)
        .background(activePalette.elevatedBackground)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(activePalette.secondaryText)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    private func themeRow(for themeID: AppThemeID) -> some View {
        let swatchPalette = AppThemeRegistry.palette(for: themeID)
        let isSelected = viewModel.themePreference == .fixed(themeID)

        return Button {
            viewModel.setThemePreference(.fixed(themeID))
            onClose()
        } label: {
            HStack(spacing: 9) {
                DualThemeSwatchView(palette: swatchPalette, size: 12)

                VStack(alignment: .leading, spacing: 1) {
                    Text(themeID.displayName)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(activePalette.primaryText)
                    Text(themeID.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(activePalette.secondaryText)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(activePalette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? activePalette.selectionFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var followSystemRow: some View {
        let isSelected = viewModel.themePreference == .followSystem
        let sysTargetName = viewModel.systemIsDark ? AppThemeID.darcula.displayName : AppThemeID.intellijLight.displayName

        return Button {
            viewModel.setThemePreference(.followSystem)
            onClose()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 13))
                    .foregroundStyle(activePalette.secondaryText)
                    .frame(width: 21)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Follow System")
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(activePalette.primaryText)
                    Text("Uses \(sysTargetName)")
                        .font(.system(size: 10))
                        .foregroundStyle(activePalette.secondaryText)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(activePalette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? activePalette.selectionFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
