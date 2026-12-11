import CodeViewerCore
import SwiftUI

public struct EditorTabBarView: View {
    @Bindable var viewModel: WorkspaceViewModel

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

                    themePickerMenu(palette: palette)
                }
                .padding(.trailing, 10)
            }
            .frame(height: 32)
            .background(palette.chromeBackground)

            if let tab = viewModel.activeTab, tab.sourceOrigin.isDependency {
                palette.border.frame(height: 1)
                dependencyBanner(for: tab, palette: palette)
            }
        }
    }

    private func themePickerMenu(palette: ThemePalette) -> some View {
        Menu {
            Button {
                viewModel.setThemePreference(.followSystem)
            } label: {
                if viewModel.themePreference == .followSystem {
                    Label("Follow System", systemImage: "checkmark")
                } else {
                    Text("Follow System")
                }
            }

            Divider()

            Section("Dark Themes") {
                ForEach(AppThemeID.darkThemes) { themeID in
                    Button {
                        viewModel.setThemePreference(.fixed(themeID))
                    } label: {
                        if viewModel.themePreference == .fixed(themeID) {
                            Label(themeID.displayName, systemImage: "checkmark")
                        } else {
                            Text(themeID.displayName)
                        }
                    }
                }
            }

            Section("Light Themes") {
                ForEach(AppThemeID.lightThemes) { themeID in
                    Button {
                        viewModel.setThemePreference(.fixed(themeID))
                    } label: {
                        if viewModel.themePreference == .fixed(themeID) {
                            Label(themeID.displayName, systemImage: "checkmark")
                        } else {
                            Text(themeID.displayName)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "paintpalette")
                    .font(.system(size: 11))
                Text(viewModel.resolvedThemeID.displayName)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.primaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(palette.elevatedBackground, in: RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(palette.border, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Switch Editor & App Theme")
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
