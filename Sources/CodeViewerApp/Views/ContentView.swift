import AppKit
import CodeViewerCore
import SwiftUI

public struct ContentView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @Environment(\.colorScheme) private var colorScheme

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        VStack(spacing: 0) {
            HSplitView {
                FileTreeSidebarView(viewModel: viewModel)
                    .frame(minWidth: 220, idealWidth: 270, maxWidth: 420)

                VStack(spacing: 0) {
                    EditorTabBarView(viewModel: viewModel)
                    palette.border.frame(height: 1)

                    GeometryReader { geometry in
                        ZStack(alignment: .topLeading) {
                            MonacoWebView(
                                controller: viewModel.editorController,
                                themeDefinition: palette.monacoDefinition
                            )
                            .opacity(viewModel.activeTab == nil ? 0 : 1)
                            .allowsHitTesting(viewModel.activeTab != nil)

                            if viewModel.activeTab == nil {
                                EmptyProjectView(
                                    hasProject: viewModel.project != nil,
                                    projectName: viewModel.project?.name,
                                    palette: palette,
                                    onOpenProject: { viewModel.openProjectPanel() }
                                )
                            }

                            if let notice = viewModel.indexingNotice {
                                IndexingNoticeBubble(
                                    notice: notice,
                                    containerSize: geometry.size,
                                    palette: palette
                                )
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }

                            if let popupBinding = popupStateBinding {
                                SymbolPopupView(
                                    state: popupBinding,
                                    containerSize: geometry.size,
                                    palette: palette,
                                    onSelect: { item in
                                        viewModel.selectPopupCandidate(item)
                                    },
                                    onDismiss: {
                                        viewModel.dismissSymbolPopup()
                                    }
                                )
                                .transition(.opacity.combined(with: .offset(y: -6)))
                            }
                        }
                        .background(palette.editorBackground)
                        .animation(.easeOut(duration: 0.16), value: viewModel.symbolPopupState != nil)
                        .animation(.easeOut(duration: 0.16), value: viewModel.indexingNotice != nil)
                    }
                }
                .frame(minWidth: 480)
            }

            palette.border.frame(height: 1)
            StatusBarView(viewModel: viewModel)
        }
        .background(palette.windowBackground)
        .background(
            WindowAppearanceBridge(
                appearance: viewModel.resolvedWindowAppearance,
                backgroundColor: palette.chromeNSColor
            )
            .frame(width: 0, height: 0)
        )
        .overlay {
            if viewModel.globalSearch.isPresented {
                GlobalSearchModalView(viewModel: viewModel)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: viewModel.globalSearch.isPresented)
        .onAppear {
            viewModel.updateSystemColorScheme(colorScheme)
        }
        .onChange(of: colorScheme) { _, newValue in
            viewModel.updateSystemColorScheme(newValue)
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

private struct IndexingNoticeBubble: View {
    let notice: IndexingNoticeState
    let containerSize: CGSize
    let palette: ThemePalette

    var body: some View {
        let anchor = notice.anchorRect?.webViewRect ?? CGRect(x: 40, y: 40, width: 1, height: 20)
        let maxW: CGFloat = min(420, max(240, containerSize.width - 24))
        let x = min(max(12, anchor.origin.x), max(12, containerSize.width - maxW - 12))
        let belowY = anchor.origin.y + anchor.height + 6
        let y = (belowY + 40 <= containerSize.height - 8) ? belowY : max(12, anchor.origin.y - 42)

        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
            Text(notice.message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: maxW, alignment: .leading)
        .background(palette.elevatedBackground.opacity(0.96), in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(palette.accent.opacity(0.55), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }
}

private struct WindowAppearanceBridge: NSViewRepresentable {
    let appearance: NSAppearance?
    let backgroundColor: NSColor

    func makeNSView(context: Context) -> AppearanceTrackingNSView {
        let view = AppearanceTrackingNSView()
        view.desiredAppearance = appearance
        view.desiredBackgroundColor = backgroundColor
        return view
    }

    func updateNSView(_ nsView: AppearanceTrackingNSView, context: Context) {
        nsView.desiredAppearance = appearance
        nsView.desiredBackgroundColor = backgroundColor
        nsView.applyToWindow()
    }
}

private final class AppearanceTrackingNSView: NSView {
    var desiredAppearance: NSAppearance?
    var desiredBackgroundColor: NSColor?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyToWindow()
    }

    func applyToWindow() {
        NSApp?.appearance = desiredAppearance
        guard let window else { return }
        window.appearance = desiredAppearance
        if let desiredBackgroundColor {
            window.backgroundColor = desiredBackgroundColor
        }
        window.isOpaque = true
    }
}
