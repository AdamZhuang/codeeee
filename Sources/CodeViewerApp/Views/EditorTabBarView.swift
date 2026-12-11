import CodeViewerCore
import SwiftUI

public struct EditorTabBarView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Button {
                        viewModel.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.navigationHistory.canGoBack)
                    .help("Back (\(IDEAShortcut.navigateBack.displayKeyCombo))")

                    Button {
                        viewModel.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.navigationHistory.canGoForward)
                    .help("Forward (\(IDEAShortcut.navigateForward.displayKeyCombo))")
                }
                .padding(.horizontal, 8)

                Divider()
                    .frame(height: 18)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(viewModel.tabs) { tab in
                            tabChip(for: tab)
                        }
                    }
                    .padding(.horizontal, 6)
                }

                Spacer(minLength: 8)

                if viewModel.project != nil {
                    Button {
                        viewModel.openGlobalSearch(tab: .findInFiles)
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .padding(.trailing, viewModel.activeTab == nil ? 10 : 6)
                    .help("Find in Files (\(IDEAShortcut.globalSearch.displayKeyCombo)) / Files (\(IDEAShortcut.searchFiles.displayKeyCombo))")
                }

                if let activeTab = viewModel.activeTab {
                    HStack(spacing: 8) {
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
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Declaration (\(IDEAShortcut.goToDeclaration.displayKeyCombo))")

                        Button {
                            viewModel.goToImplementationsAtCursor()
                        } label: {
                            Image(systemName: "arrow.down.right.circle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Implementation(s) (\(IDEAShortcut.goToImplementation.displayKeyCombo))")

                        Button {
                            viewModel.goToSuperMethodAtCursor()
                        } label: {
                            Image(systemName: "arrow.up.right.circle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Super Method / Class (\(IDEAShortcut.goToSuperMethod.displayKeyCombo))")

                        Button {
                            viewModel.showUsagesAtCursor()
                        } label: {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("Show Usages / Callers (\(IDEAShortcut.findUsages.displayKeyCombo))")

                        Button {
                            viewModel.triggerFindInFile()
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("Find in File (\(IDEAShortcut.findInFile.displayKeyCombo))")

                        Button {
                            viewModel.isGoToLineSheetPresented = true
                        } label: {
                            Image(systemName: "arrow.up.and.down.text.horizontal")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("Go to Line/Column (\(IDEAShortcut.goToLine.displayKeyCombo))")
                    }
                    .padding(.trailing, 10)
                }
            }
            .frame(height: 32)
            .background(Color(nsColor: .windowBackgroundColor))

            if let tab = viewModel.activeTab, tab.sourceOrigin.isDependency {
                dependencyBanner(for: tab)
            }
        }
    }

    private func dependencyBanner(for tab: DocumentTab) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.sourceOrigin.isDecompiled ? "doc.badge.gearshape" : "shippingbox")
                .font(.system(size: 11))
                .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : .blue)

            Text(tab.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            if let badge = tab.sourceOrigin.badgeLabel {
                Text(badge)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        (tab.sourceOrigin.isDecompiled ? Color.orange : Color.blue).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : .blue)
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
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func tabChip(for tab: DocumentTab) -> some View {
        let isActive = (tab.uri == viewModel.activeTabID)
        return HStack(spacing: 6) {
            if tab.sourceOrigin.isDependency {
                Image(systemName: tab.sourceOrigin.isDecompiled ? "gearshape" : "shippingbox")
                    .font(.system(size: 10))
                    .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : .blue)
            }

            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .lineLimit(1)

            Button {
                viewModel.closeTab(id: tab.uri)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close Tab (\(IDEAShortcut.closeTab.displayKeyCombo))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isActive ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(isActive ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectTab(tab)
        }
        .help(tab.subtitle)
    }
}
