import CodeViewerCore
import SwiftUI

public enum GlobalSearchTab: String, CaseIterable, Sendable {
    case findInFiles = "Find in Files"
    case files = "Files"
    case symbols = "Symbols"

    public var placeholder: String {
        switch self {
        case .findInFiles:
            return "Search project code (ripgrep, respects .gitignore)…"
        case .files:
            return "Search files by name or camelCase (e.g. JLS, CardPay)…"
        case .symbols:
            return "Search workspace & dependency symbols…"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .findInFiles: return "⌘⇧F"
        case .files: return "⌘⇧O / ⇧⇧"
        case .symbols: return "⌥⌘O"
        }
    }
}

public struct GlobalSearchState: Equatable, Sendable {
    public var isPresented: Bool = false
    public var activeTab: GlobalSearchTab = .findInFiles
    public var query: String = ""
    public var isCaseSensitive: Bool = false
    public var isRegex: Bool = false
    public var isSearching: Bool = false

    public var textGroups: [FileSearchGroup] = []
    public var textTotalCount: Int = 0
    public var usedRipgrep: Bool = true
    public var textTruncated: Bool = false

    public var fileMatches: [FileIndexMatch] = []
    public var symbolMatches: [WorkspaceSymbolItem] = []

    public var selectedIndex: Int = 0
    public var statusNote: String?

    public init() {}

    public var flatTextMatches: [TextSearchMatch] {
        textGroups.flatMap(\.matches)
    }

    public var currentResultCount: Int {
        switch activeTab {
        case .findInFiles:
            return flatTextMatches.count
        case .files:
            return fileMatches.count
        case .symbols:
            return symbolMatches.count
        }
    }
}

public struct GlobalSearchModalView: View {
    @Bindable var viewModel: WorkspaceViewModel
    @FocusState private var isSearchFieldFocused: Bool
    @State private var hoveredTab: GlobalSearchTab?
    @State private var hoveredRowID: String?

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.dismissGlobalSearch()
                }

            VStack(spacing: 0) {
                tabHeader(palette: palette)
                palette.border.frame(height: 1)
                searchInputBar(palette: palette)
                palette.border.frame(height: 1)
                resultsArea(palette: palette)
                palette.border.frame(height: 1)
                footerBar(palette: palette)
            }
            .frame(width: 720, height: 480)
            .background(palette.elevatedBackground.opacity(0.98), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.36), radius: 22, y: 10)
            .padding(.top, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onAppear {
            isSearchFieldFocused = true
        }
    }

    private func tabHeader(palette: ThemePalette) -> some View {
        HStack(spacing: 6) {
            ForEach(GlobalSearchTab.allCases, id: \.self) { tab in
                let isSelected = viewModel.globalSearch.activeTab == tab
                let isHovered = hoveredTab == tab
                Button {
                    hoveredRowID = nil
                    viewModel.switchGlobalSearchTab(tab)
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: (isSelected || isHovered) ? .semibold : .regular))
                            .foregroundStyle((isSelected || isHovered) ? palette.primaryText : palette.secondaryText)
                        Text(tab.shortcutHint)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle((isSelected || isHovered) ? palette.primaryText.opacity(0.75) : palette.secondaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? palette.accent.opacity(0.22) : (isHovered ? palette.hoverFill : Color.clear))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                isSelected
                                    ? palette.accent.opacity(0.45)
                                    : (isHovered ? palette.border.opacity(0.8) : Color.clear),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                }
                .pointingHandCursor()
                .animation(.easeOut(duration: 0.1), value: hoveredTab)
            }

            Spacer()

            if viewModel.globalSearch.isSearching {
                ProgressView()
                    .controlSize(.small)
            }

            CompactHoverIconButton(
                systemName: "xmark",
                palette: palette,
                helpText: "Close (Esc)"
            ) {
                viewModel.dismissGlobalSearch()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.chromeBackground)
    }

    private func searchInputBar(palette: ThemePalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(palette.secondaryText)

            TextField(
                viewModel.globalSearch.activeTab.placeholder,
                text: Binding(
                    get: { viewModel.globalSearch.query },
                    set: { viewModel.updateGlobalSearchQuery($0) }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(palette.primaryText)
            .focused($isSearchFieldFocused)
            .onSubmit {
                viewModel.activateSelectedGlobalSearchResult()
            }

            if viewModel.globalSearch.activeTab == .findInFiles {
                Toggle("Cc", isOn: Binding(
                    get: { viewModel.globalSearch.isCaseSensitive },
                    set: { viewModel.setGlobalSearchCaseSensitive($0) }
                ))
                .toggleStyle(.button)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Match Case")

                Toggle(".*", isOn: Binding(
                    get: { viewModel.globalSearch.isRegex },
                    set: { viewModel.setGlobalSearchRegex($0) }
                ))
                .toggleStyle(.button)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Regular Expression")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.editorBackground)
    }

    @ViewBuilder
    private func resultsArea(palette: ThemePalette) -> some View {
        switch viewModel.globalSearch.activeTab {
        case .findInFiles:
            findInFilesList(palette: palette)
        case .files:
            fileMatchesList(palette: palette)
        case .symbols:
            symbolMatchesList(palette: palette)
        }
    }

    private func findInFilesList(palette: ThemePalette) -> some View {
        let flat = viewModel.globalSearch.flatTextMatches
        return Group {
            if viewModel.globalSearch.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyPrompt("Type a keyword to search across workspace source files.", palette: palette)
            } else if flat.isEmpty && !viewModel.globalSearch.isSearching {
                emptyPrompt(viewModel.globalSearch.statusNote ?? "No matches found.", palette: palette)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            let indexMap = Dictionary(uniqueKeysWithValues: flat.enumerated().map { ($0.element.id, $0.offset) })
                            ForEach(viewModel.globalSearch.textGroups) { group in
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                    Text(group.fileName)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.primaryText)
                                    Text(group.relativePath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                    Spacer()
                                    Text("\(group.matches.count)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(palette.primaryText)
                                        .padding(.horizontal, 5)
                                        .background(palette.windowBackground, in: Capsule())
                                }
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)

                                ForEach(group.matches) { match in
                                    let idx = indexMap[match.id] ?? -1
                                    let isSelected = idx == viewModel.globalSearch.selectedIndex
                                    let rowKey = "text:\(match.id)"
                                    let isHovered = hoveredRowID == rowKey
                                    let isEmphasized = isSelected || isHovered
                                    HStack(spacing: 8) {
                                        Text(":\(match.lineNumber)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.85) : palette.secondaryText)
                                            .frame(width: 48, alignment: .trailing)

                                        Text(match.lineSnippet)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(isEmphasized ? palette.primaryText : palette.primaryText.opacity(0.88))
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .interactiveRowContainer(
                                        palette: palette,
                                        isSelected: isSelected,
                                        isHovered: isHovered,
                                        cornerRadius: 5
                                    )
                                    .id(idx)
                                    .onHover { hovering in
                                        hoveredRowID = hovering ? rowKey : (hoveredRowID == rowKey ? nil : hoveredRowID)
                                    }
                                    .pointingHandCursor()
                                    .onTapGesture {
                                        viewModel.openTextSearchMatch(match)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 8)
                        .animation(.easeOut(duration: 0.1), value: viewModel.globalSearch.selectedIndex)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
        .background(palette.elevatedBackground)
    }

    private func fileMatchesList(palette: ThemePalette) -> some View {
        let matches = viewModel.globalSearch.fileMatches
        return Group {
            if matches.isEmpty {
                emptyPrompt(
                    viewModel.project == nil ? "Open a project first." : "No matching files found.",
                    palette: palette
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                                let isSelected = index == viewModel.globalSearch.selectedIndex
                                let rowKey = "file:\(match.id)"
                                let isHovered = hoveredRowID == rowKey
                                let isEmphasized = isSelected || isHovered
                                HStack(spacing: 8) {
                                    Image(systemName: match.entry.fileName.hasSuffix(".java") ? "cup.and.saucer.fill" : "doc.text")
                                        .font(.system(size: 12))
                                        .foregroundStyle(match.entry.fileName.hasSuffix(".java") ? .orange : (isEmphasized ? palette.primaryText : palette.secondaryText))
                                        .frame(width: 16)

                                    Text(match.entry.fileName)
                                        .font(.system(size: 12.5, weight: isEmphasized ? .semibold : .medium))
                                        .foregroundStyle(palette.primaryText)

                                    Text(match.entry.relativePath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.8) : palette.secondaryText)
                                        .lineLimit(1)
                                        .truncationMode(.head)

                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .interactiveRowContainer(
                                    palette: palette,
                                    isSelected: isSelected,
                                    isHovered: isHovered,
                                    cornerRadius: 5
                                )
                                .id(index)
                                .onHover { hovering in
                                    hoveredRowID = hovering ? rowKey : (hoveredRowID == rowKey ? nil : hoveredRowID)
                                }
                                .pointingHandCursor()
                                .onTapGesture {
                                    viewModel.openFileSearchMatch(match)
                                }
                            }
                        }
                        .padding(6)
                        .animation(.easeOut(duration: 0.1), value: viewModel.globalSearch.selectedIndex)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
        .background(palette.elevatedBackground)
    }

    private func symbolMatchesList(palette: ThemePalette) -> some View {
        let symbols = viewModel.globalSearch.symbolMatches
        return Group {
            if viewModel.globalSearch.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyPrompt("Type a class, function, or method name to search workspace & dependency symbols.", palette: palette)
            } else if symbols.isEmpty && !viewModel.globalSearch.isSearching {
                emptyPrompt(viewModel.globalSearch.statusNote ?? "No matching symbols found.", palette: palette)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(symbols.enumerated()), id: \.element.id) { index, symbol in
                                let isSelected = index == viewModel.globalSearch.selectedIndex
                                let rowKey = "symbol:\(symbol.id)"
                                let isHovered = hoveredRowID == rowKey
                                let isEmphasized = isSelected || isHovered
                                HStack(spacing: 8) {
                                    Text(symbol.kindLabel)
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            (symbol.isDependency ? Color.orange : palette.accent).opacity(0.18),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(symbol.isDependency ? .orange : palette.accent)

                                    Text(symbol.name)
                                        .font(.system(size: 12.5, weight: isEmphasized ? .semibold : .medium))
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)

                                    if let container = symbol.containerName, !container.isEmpty {
                                        Text(container)
                                            .font(.system(size: 11))
                                            .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.8) : palette.secondaryText)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    Text(symbol.displayPath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.8) : palette.secondaryText)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .interactiveRowContainer(
                                    palette: palette,
                                    isSelected: isSelected,
                                    isHovered: isHovered,
                                    cornerRadius: 5
                                )
                                .id(index)
                                .onHover { hovering in
                                    hoveredRowID = hovering ? rowKey : (hoveredRowID == rowKey ? nil : hoveredRowID)
                                }
                                .pointingHandCursor()
                                .onTapGesture {
                                    viewModel.openWorkspaceSymbol(symbol)
                                }
                            }
                        }
                        .padding(6)
                        .animation(.easeOut(duration: 0.1), value: viewModel.globalSearch.selectedIndex)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
        .background(palette.elevatedBackground)
    }

    private func emptyPrompt(_ text: String, palette: ThemePalette) -> some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .background(palette.elevatedBackground)
    }

    private func footerBar(palette: ThemePalette) -> some View {
        HStack(spacing: 12) {
            Text("↑↓ Navigate   ⏎ Open   Esc Close")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondaryText)

            Spacer()

            if viewModel.globalSearch.activeTab == .findInFiles && viewModel.globalSearch.textTotalCount > 0 {
                let engine = viewModel.globalSearch.usedRipgrep ? "ripgrep" : "Swift fallback"
                let suffix = viewModel.globalSearch.textTruncated ? "+" : ""
                Text("\(viewModel.globalSearch.textTotalCount)\(suffix) matches (\(engine))")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            } else if viewModel.globalSearch.activeTab == .files {
                Text("\(viewModel.indexedFileCount) indexed files")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            } else if let note = viewModel.globalSearch.statusNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.chromeBackground)
    }
}
