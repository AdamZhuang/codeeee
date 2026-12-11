import CodeViewerCore
import SwiftUI

public struct EditorTabBarView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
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

            if viewModel.activeTab != nil {
                HStack(spacing: 8) {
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
    }

    private func tabChip(for tab: DocumentTab) -> some View {
        let isActive = (tab.uri == viewModel.activeTabID)
        return HStack(spacing: 6) {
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
