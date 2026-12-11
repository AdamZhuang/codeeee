import CodeViewerCore
import SwiftUI

public struct EditorTabBarView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @State private var isThemePopoverPresented = false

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

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(viewModel.tabs) { tab in
                            tabChip(for: tab, palette: palette)
                        }
                    }
                    .padding(.horizontal, 6)
                }

                Spacer(minLength: 8)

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

    private func tabChip(for tab: DocumentTab, palette: ThemePalette) -> some View {
        let isActive = (tab.uri == viewModel.activeTabID)
        return HStack(spacing: 6) {
            if tab.sourceOrigin.isDependency {
                Image(systemName: tab.sourceOrigin.isDecompiled ? "gearshape" : "shippingbox")
                    .font(.system(size: 10))
                    .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : palette.accent)
            }

            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? palette.primaryText : palette.secondaryText)
                .lineLimit(1)

            Button {
                viewModel.closeTab(id: tab.uri)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Close Tab (\(IDEAShortcut.closeTab.displayKeyCombo))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isActive ? palette.editorBackground : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(isActive ? palette.accent.opacity(0.6) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectTab(tab)
        }
        .help(tab.subtitle)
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
