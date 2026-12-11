import CodeViewerCore
import SwiftUI

public struct ContentView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @Environment(\.colorScheme) private var colorScheme

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                FileTreeSidebarView(viewModel: viewModel)
                    .frame(minWidth: 220, idealWidth: 270, maxWidth: 420)

                VStack(spacing: 0) {
                    EditorTabBarView(viewModel: viewModel)
                    Divider()

                    GeometryReader { geometry in
                        ZStack(alignment: .topLeading) {
                            MonacoWebView(
                                controller: viewModel.editorController,
                                isDarkMode: colorScheme == .dark
                            )
                            .opacity(viewModel.activeTab == nil ? 0 : 1)
                            .allowsHitTesting(viewModel.activeTab != nil)

                            if viewModel.activeTab == nil {
                                EmptyProjectView(
                                    hasProject: viewModel.project != nil,
                                    projectName: viewModel.project?.name,
                                    onOpenProject: { viewModel.openProjectPanel() }
                                )
                            }

                            if let popupBinding = popupStateBinding {
                                SymbolPopupView(
                                    state: popupBinding,
                                    containerSize: geometry.size,
                                    onSelect: { item in
                                        viewModel.selectPopupCandidate(item)
                                    },
                                    onDismiss: {
                                        viewModel.dismissSymbolPopup()
                                    }
                                )
                            }
                        }
                    }
                }
                .frame(minWidth: 480)
            }

            Divider()
            StatusBarView(viewModel: viewModel)
        }
        .overlay {
            if viewModel.globalSearch.isPresented {
                GlobalSearchModalView(viewModel: viewModel)
            }
        }
        .navigationTitle(windowTitle)
        .sheet(isPresented: $viewModel.isGoToLineSheetPresented) {
            GoToLineSheet(
                isPresented: $viewModel.isGoToLineSheetPresented,
                currentLine: viewModel.activeTab?.cursorLine ?? 1,
                onJump: { line, column in
                    viewModel.jumpToLine(line, column: column)
                }
            )
        }
    }

    private var popupStateBinding: Binding<SymbolPopupState>? {
        guard viewModel.symbolPopupState != nil else { return nil }
        return Binding(
            get: {
                viewModel.symbolPopupState ?? SymbolPopupState(
                    kind: .usages,
                    symbolTitle: "",
                    allItems: [],
                    anchorRect: nil
                )
            },
            set: { newValue in
                viewModel.symbolPopupState = newValue
            }
        )
    }

    private var windowTitle: String {
        switch (viewModel.project?.name, viewModel.activeTab?.title) {
        case (let project?, let file?):
            return "\(file) — \(project)"
        case (let project?, nil):
            return "\(project) — Java Code Viewer"
        case (nil, let file?):
            return file
        case (nil, nil):
            return "Java Code Viewer"
        }
    }
}
