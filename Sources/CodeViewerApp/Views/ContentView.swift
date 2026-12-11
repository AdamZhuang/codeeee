import AppKit
import CodeViewerCore
import SwiftUI
import UniformTypeIdentifiers

public struct ContentView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDropTargeted = false

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        ZStack {
            if viewModel.sessions.isEmpty {
                WelcomeView(viewModel: viewModel)
                    .transition(.opacity)
            } else {
                workspaceBody(palette: palette)
                    .transition(.opacity)
            }

            if isDropTargeted {
                dropOverlay(palette: palette)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: viewModel.sessions.isEmpty)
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
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFolderDrop(providers: providers)
        }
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

    private func workspaceBody(palette: ThemePalette) -> some View {
        VStack(spacing: 0) {
            MainToolbarView(viewModel: viewModel)
            palette.border.frame(height: 1)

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
    }

    private func dropOverlay(palette: ThemePalette) -> some View {
        ZStack {
            palette.windowBackground.opacity(0.65)
            VStack(spacing: 10) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(palette.accent)
                Text("Drop Folder to Open in Window")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
            }
            .padding(28)
            .background(palette.elevatedBackground.opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
        }
        .allowsHitTesting(false)
    }

    private func handleFolderDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let droppedURL: URL?
                if let data = item as? Data {
                    droppedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    droppedURL = url
                } else {
                    droppedURL = nil
                }
                guard let droppedURL else { return }
                Task { @MainActor in
                    _ = viewModel.handleDroppedFolderURLs([droppedURL])
                }
            }
        }
        return accepted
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
            return "\(project) — CodeViewer"
        case (nil, let file?):
            return file
        case (nil, nil):
            return "CodeViewer"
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
