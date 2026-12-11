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
            return "Search workspace & dependency symbols (JDT LS)…"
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

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.dismissGlobalSearch()
                }

            VStack(spacing: 0) {
                tabHeader
                Divider()
                searchInputBar
                Divider()
                resultsArea
                Divider()
                footerBar
            }
            .frame(width: 720, height: 480)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.32), radius: 22, y: 10)
            .padding(.top, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onAppear {
            isSearchFieldFocused = true
        }
    }

    private var tabHeader: some View {
        HStack(spacing: 6) {
            ForEach(GlobalSearchTab.allCases, id: \.self) { tab in
                let isSelected = viewModel.globalSearch.activeTab == tab
                Button {
                    viewModel.switchGlobalSearchTab(tab)
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        Text(tab.shortcutHint)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if viewModel.globalSearch.isSearching {
                ProgressView()
                    .controlSize(.small)
            }

            Button {
                viewModel.dismissGlobalSearch()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var searchInputBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            TextField(
                viewModel.globalSearch.activeTab.placeholder,
                text: Binding(
                    get: { viewModel.globalSearch.query },
                    set: { viewModel.updateGlobalSearchQuery($0) }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14))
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
                .help("Match Case")

                Toggle(".*", isOn: Binding(
                    get: { viewModel.globalSearch.isRegex },
                    set: { viewModel.setGlobalSearchRegex($0) }
                ))
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Regular Expression")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
    }

    @ViewBuilder
    private var resultsArea: some View {
        switch viewModel.globalSearch.activeTab {
        case .findInFiles:
            findInFilesList
        case .files:
            fileMatchesList
        case .symbols:
            symbolMatchesList
        }
    }

    private var findInFilesList: some View {
        let flat = viewModel.globalSearch.flatTextMatches
        return Group {
            if viewModel.globalSearch.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyPrompt("Type a keyword to search across workspace source files.")
            } else if flat.isEmpty && !viewModel.globalSearch.isSearching {
                emptyPrompt(viewModel.globalSearch.statusNote ?? "No matches found.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            let indexMap = Dictionary(uniqueKeysWithValues: flat.enumerated().map { ($0.element.id, $0.offset) })
                            ForEach(viewModel.globalSearch.textGroups) { group in
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text(group.fileName)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(group.relativePath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                    Spacer()
                                    Text("\(group.matches.count)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .background(.quaternary, in: Capsule())
                                }
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)

                                ForEach(group.matches) { match in
                                    let idx = indexMap[match.id] ?? -1
                                    let isSelected = idx == viewModel.globalSearch.selectedIndex
                                    HStack(spacing: 8) {
                                        Text(":\(match.lineNumber)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 48, alignment: .trailing)

                                        Text(match.lineSnippet)
                                            .font(.system(size: 12, design: .monospaced))
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                                    .id(idx)
                                    .onTapGesture {
                                        viewModel.openTextSearchMatch(match)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 8)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var fileMatchesList: some View {
        let matches = viewModel.globalSearch.fileMatches
        return Group {
            if matches.isEmpty {
                emptyPrompt(viewModel.project == nil
                    ? "Open a Java project first."
                    : "No matching files found.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                                let isSelected = index == viewModel.globalSearch.selectedIndex
                                HStack(spacing: 8) {
                                    Image(systemName: match.entry.fileName.hasSuffix(".java") ? "cup.and.saucer.fill" : "doc.text")
                                        .font(.system(size: 12))
                                        .foregroundStyle(match.entry.fileName.hasSuffix(".java") ? .orange : .secondary)
                                        .frame(width: 16)

                                    Text(match.entry.fileName)
                                        .font(.system(size: 12.5, weight: .medium))

                                    Text(match.entry.relativePath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)

                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                                )
                                .contentShape(Rectangle())
                                .id(index)
                                .onTapGesture {
                                    viewModel.openFileSearchMatch(match)
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var symbolMatchesList: some View {
        let symbols = viewModel.globalSearch.symbolMatches
        return Group {
            if viewModel.globalSearch.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyPrompt("Type a class or method name to search workspace & dependency JAR symbols.")
            } else if symbols.isEmpty && !viewModel.globalSearch.isSearching {
                emptyPrompt(viewModel.globalSearch.statusNote ?? "No matching symbols found.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(symbols.enumerated()), id: \.element.id) { index, symbol in
                                let isSelected = index == viewModel.globalSearch.selectedIndex
                                HStack(spacing: 8) {
                                    Text(symbol.kindLabel)
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            (symbol.isDependency ? Color.orange : Color.accentColor).opacity(0.16),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(symbol.isDependency ? .orange : Color.accentColor)

                                    Text(symbol.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)

                                    if let container = symbol.containerName, !container.isEmpty {
                                        Text(container)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    Text(symbol.displayPath)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                                )
                                .contentShape(Rectangle())
                                .id(index)
                                .onTapGesture {
                                    viewModel.openWorkspaceSymbol(symbol)
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: viewModel.globalSearch.selectedIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func emptyPrompt(_ text: String) -> some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Text("↑↓ Navigate   ⏎ Open   Esc Close")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()

            if viewModel.globalSearch.activeTab == .findInFiles && viewModel.globalSearch.textTotalCount > 0 {
                let engine = viewModel.globalSearch.usedRipgrep ? "ripgrep" : "Swift fallback"
                let suffix = viewModel.globalSearch.textTruncated ? "+" : ""
                Text("\(viewModel.globalSearch.textTotalCount)\(suffix) matches (\(engine))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if viewModel.globalSearch.activeTab == .files {
                Text("\(viewModel.indexedFileCount) indexed files")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if let note = viewModel.globalSearch.statusNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
