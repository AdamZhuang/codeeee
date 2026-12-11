import CodeViewerCore
import SwiftUI

public enum SymbolPopupKind: Equatable, Sendable {
    case implementations
    case superMethods
    case usages

    public var titlePrefix: String {
        switch self {
        case .implementations:
            return "Implementations"
        case .superMethods:
            return "Super Declarations"
        case .usages:
            return "Usages"
        }
    }

    public var iconName: String {
        switch self {
        case .implementations:
            return "arrow.down.right.circle"
        case .superMethods:
            return "arrow.up.right.circle"
        case .usages:
            return "list.bullet.rectangle"
        }
    }
}

public struct SymbolPopupState: Equatable, Sendable {
    public let kind: SymbolPopupKind
    public let symbolTitle: String
    public let allItems: [NavigationCandidateItem]
    public var filterMode: UsageFilterMode
    public var selectedIndex: Int
    public let anchorRect: EditorAnchorRect?

    public init(
        kind: SymbolPopupKind,
        symbolTitle: String,
        allItems: [NavigationCandidateItem],
        filterMode: UsageFilterMode = .all,
        selectedIndex: Int = 0,
        anchorRect: EditorAnchorRect?
    ) {
        self.kind = kind
        self.symbolTitle = symbolTitle
        self.allItems = allItems
        self.filterMode = filterMode
        self.selectedIndex = selectedIndex
        self.anchorRect = anchorRect
    }

    public var visibleItems: [NavigationCandidateItem] {
        guard kind == .usages else { return allItems }
        return ReferenceUsageClassifier.filter(allItems, mode: filterMode)
    }

    public var callCount: Int {
        allItems.filter { $0.usageKind == .methodCall }.count
    }
}

public struct SymbolPopupView: View {
    @Binding var state: SymbolPopupState
    let containerSize: CGSize
    let onSelect: (NavigationCandidateItem) -> Void
    let onDismiss: () -> Void

    private let popupWidth: CGFloat = 580
    private let maxPopupHeight: CGFloat = 310

    public init(
        state: Binding<SymbolPopupState>,
        containerSize: CGSize,
        onSelect: @escaping (NavigationCandidateItem) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self._state = state
        self.containerSize = containerSize
        self.onSelect = onSelect
        self.onDismiss = onDismiss
    }

    public var body: some View {
        let items = state.visibleItems
        let estimatedHeight = min(maxPopupHeight, CGFloat(items.count) * 32 + 72)
        let origin = clampedOrigin(popupHeight: estimatedHeight)

        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .frame(width: containerSize.width, height: containerSize.height)
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }

            VStack(spacing: 0) {
                headerBar(itemsCount: items.count)
                Divider()

                if items.isEmpty {
                    VStack(spacing: 6) {
                        Text("No matching results for current filter")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    rowView(item: item, isSelected: index == state.selectedIndex)
                                        .id(index)
                                        .onTapGesture {
                                            state.selectedIndex = index
                                            onSelect(item)
                                        }
                                }
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 4)
                        }
                        .frame(maxHeight: maxPopupHeight - 64)
                        .onChange(of: state.selectedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                    }
                }

                Divider()
                footerBar
            }
            .frame(width: min(popupWidth, max(320, containerSize.width - 16)))
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
            .offset(x: origin.x, y: origin.y)
        }
    }

    private func headerBar(itemsCount: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: state.kind.iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            Text("\(state.kind.titlePrefix) of \(state.symbolTitle)")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)

            Text("\(itemsCount)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())

            Spacer()

            if state.kind == .usages {
                Picker("", selection: $state.filterMode) {
                    Text("All (\(state.allItems.count))").tag(UsageFilterMode.all)
                    Text("Calls (\(state.callCount))").tag(UsageFilterMode.callsOnly)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 150)
                .onChange(of: state.filterMode) { _, _ in
                    state.selectedIndex = 0
                }
            }

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func rowView(item: NavigationCandidateItem, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isDependency ? "shippingbox" : "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(item.isDependency ? .orange : .secondary)
                .frame(width: 14)

            Text(item.fileName)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Text(":\(item.lineNumber)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 34, alignment: .leading)

            if let hint = item.subtitleHint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .lineLimit(1)
            }

            if let kind = item.usageKind, kind != .usage {
                Text(kind.badgeTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(kind == .methodCall ? Color.accentColor : .orange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        (kind == .methodCall ? Color.accentColor : Color.orange).opacity(0.14),
                        in: Capsule()
                    )
            }

            Text(item.codeSnippet)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isSelected ? Color.accentColor.opacity(0.20) : Color.clear)
        )
        .contentShape(Rectangle())
        .help(item.displayPath)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Text("↑↓ Select   ⏎ Open   Esc Close")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    private func clampedOrigin(popupHeight: CGFloat) -> CGPoint {
        let effectiveWidth = min(popupWidth, max(320, containerSize.width - 16))
        let webRect = state.anchorRect?.webViewRect ?? CGRect(x: 40, y: 40, width: 1, height: 20)

        let rawX = webRect.origin.x
        let clampedX = min(
            max(8, rawX),
            max(8, containerSize.width - effectiveWidth - 8)
        )

        let belowY = webRect.origin.y + webRect.height + 6
        let clampedY: CGFloat
        if belowY + popupHeight <= containerSize.height - 8 {
            clampedY = belowY
        } else {
            let aboveY = webRect.origin.y - popupHeight - 6
            clampedY = max(8, aboveY)
        }

        return CGPoint(x: clampedX, y: clampedY)
    }
}
