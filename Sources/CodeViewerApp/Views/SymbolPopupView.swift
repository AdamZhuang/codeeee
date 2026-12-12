import CodeViewerCore
import SwiftUI

public enum SymbolPopupKind: Equatable, Sendable {
    case definitions
    case implementations
    case superMethods
    case usages

    public var titlePrefix: String {
        switch self {
        case .definitions:
            return "Definitions"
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
        case .definitions:
            return "arrow.right.circle"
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
    public let targetKind: SymbolUsageTargetKind
    public var filterMode: UsageFilterMode
    public var selectedIndex: Int
    public let anchorRect: EditorAnchorRect?

    public init(
        kind: SymbolPopupKind,
        symbolTitle: String,
        allItems: [NavigationCandidateItem],
        targetKind: SymbolUsageTargetKind = .unknown,
        filterMode: UsageFilterMode = .all,
        selectedIndex: Int = 0,
        anchorRect: EditorAnchorRect?
    ) {
        self.kind = kind
        self.symbolTitle = symbolTitle
        self.allItems = allItems
        self.targetKind = targetKind
        self.filterMode = filterMode
        self.selectedIndex = selectedIndex
        self.anchorRect = anchorRect
    }

    public var shouldShowCallsFilter: Bool {
        kind == .usages && ReferenceUsageClassifier.shouldShowCallsFilter(targetKind: targetKind, items: allItems)
    }

    public var visibleItems: [NavigationCandidateItem] {
        guard shouldShowCallsFilter else { return allItems }
        return ReferenceUsageClassifier.filter(allItems, mode: filterMode)
    }

    public var callCount: Int {
        allItems.filter { $0.usageKind == .methodCall }.count
    }
}

public struct SymbolPopupView: View {
    @Binding var state: SymbolPopupState
    let containerSize: CGSize
    let palette: ThemePalette
    let onSelect: (NavigationCandidateItem) -> Void
    let onDismiss: () -> Void

    private let popupWidth: CGFloat = 580
    private let maxPopupHeight: CGFloat = 310

    public init(
        state: Binding<SymbolPopupState>,
        containerSize: CGSize,
        palette: ThemePalette = AppThemeRegistry.palette(for: .darcula),
        onSelect: @escaping (NavigationCandidateItem) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self._state = state
        self.containerSize = containerSize
        self.palette = palette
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
                palette.border.frame(height: 1)

                if items.isEmpty {
                    VStack(spacing: 6) {
                        Text("No matching results for current filter")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    SymbolPopupRowView(
                                        item: item,
                                        isSelected: index == state.selectedIndex,
                                        palette: palette
                                    ) {
                                        state.selectedIndex = index
                                        onSelect(item)
                                    }
                                    .id(index)
                                }
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 4)
                            .animation(.easeOut(duration: 0.1), value: state.selectedIndex)
                        }
                        .frame(maxHeight: maxPopupHeight - 64)
                        .onChange(of: state.selectedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                    }
                }

                palette.border.frame(height: 1)
                footerBar
            }
            .frame(width: min(popupWidth, max(320, containerSize.width - 16)))
            .background(palette.elevatedBackground.opacity(0.98), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
            .offset(x: origin.x, y: origin.y)
        }
    }

    private func headerBar(itemsCount: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: state.kind.iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accent)

            Text("\(state.kind.titlePrefix) of \(state.symbolTitle)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Text("\(itemsCount)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(palette.windowBackground, in: Capsule())

            Spacer()

            if state.shouldShowCallsFilter {
                UsageFilterSegmentedControl(
                    filterMode: $state.filterMode,
                    allCount: state.allItems.count,
                    callCount: state.callCount,
                    palette: palette
                ) {
                    state.selectedIndex = 0
                }
            }

            CompactHoverIconButton(
                systemName: "xmark",
                palette: palette,
                helpText: "Close (Esc)",
                action: onDismiss
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.chromeBackground)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Text("↑↓ Select   ⏎ Open   Esc Close")
                .font(.system(size: 10))
                .foregroundStyle(palette.secondaryText)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(palette.chromeBackground)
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

private struct UsageFilterSegmentedControl: View {
    @Binding var filterMode: UsageFilterMode
    let allCount: Int
    let callCount: Int
    let palette: ThemePalette
    let onChanged: () -> Void

    @State private var hoveredMode: UsageFilterMode?

    var body: some View {
        HStack(spacing: 2) {
            filterButton(title: "All (\(allCount))", mode: .all)
            filterButton(title: "Calls (\(callCount))", mode: .callsOnly)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.windowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    private func filterButton(title: String, mode: UsageFilterMode) -> some View {
        let isActive = filterMode == mode
        let isHovered = hoveredMode == mode
        return Button {
            filterMode = mode
            onChanged()
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                .foregroundStyle(
                    isActive || isHovered ? palette.primaryText : palette.secondaryText
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            isActive
                                ? palette.selectionFill
                                : (isHovered ? palette.hoverFill : Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredMode = hovering ? mode : (hoveredMode == mode ? nil : hoveredMode)
        }
        .pointingHandCursor()
        .animation(.easeOut(duration: 0.1), value: hoveredMode)
    }
}

private struct SymbolPopupRowView: View {
    let item: NavigationCandidateItem
    let isSelected: Bool
    let palette: ThemePalette
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isEmphasized = isSelected || isHovered
        HStack(spacing: 8) {
            Image(systemName: item.isDependency ? "shippingbox" : "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(item.isDependency ? .orange : (isEmphasized ? palette.primaryText : palette.secondaryText))
                .frame(width: 14)

            Text(item.fileName)
                .font(.system(size: 12, weight: isEmphasized ? .semibold : .medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Text(":\(item.lineNumber)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.85) : palette.secondaryText)
                .frame(minWidth: 34, alignment: .leading)

            if item.isDependency {
                Text(item.dependencyLabel ?? "External")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                    .lineLimit(1)
            }

            if let hint = item.subtitleHint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isEmphasized ? palette.primaryText.opacity(0.85) : palette.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(palette.windowBackground, in: Capsule())
                    .lineLimit(1)
            }

            if let kind = item.usageKind, kind != .usage {
                Text(kind.badgeTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(kind == .methodCall ? palette.accent : .orange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        (kind == .methodCall ? palette.accent : Color.orange).opacity(0.16),
                        in: Capsule()
                    )
            }

            Text(item.codeSnippet)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(isEmphasized ? palette.primaryText : palette.primaryText.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .interactiveRowContainer(palette: palette, isSelected: isSelected, isHovered: isHovered, cornerRadius: 5)
        .onHover { hovering in
            isHovered = hovering
        }
        .pointingHandCursor()
        .onTapGesture {
            onTap()
        }
        .help(item.displayPath)
    }
}
