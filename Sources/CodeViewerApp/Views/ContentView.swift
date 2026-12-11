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

                    ZStack {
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
                    }
                }
                .frame(minWidth: 480)
            }

            Divider()
            StatusBarView(viewModel: viewModel)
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
