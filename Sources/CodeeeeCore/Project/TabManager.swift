import Foundation

public struct TabMutationResult: Equatable, Sendable {
    public let tabs: [DocumentTab]
    public let activeTabID: String?
    public let closedURIs: [String]
    public let activatedTab: DocumentTab?

    public init(
        tabs: [DocumentTab],
        activeTabID: String?,
        closedURIs: [String],
        activatedTab: DocumentTab?
    ) {
        self.tabs = tabs
        self.activeTabID = activeTabID
        self.closedURIs = closedURIs
        self.activatedTab = activatedTab
    }
}

public struct TabActionAvailability: Equatable, Sendable {
    public let canClose: Bool
    public let canCloseOthers: Bool
    public let canCloseToLeft: Bool
    public let canCloseToRight: Bool
    public let canCloseUnpinned: Bool
    public let canCloseAll: Bool
    public let hasPinnedTabs: Bool
    public let canRevealInSidebar: Bool
    public let canCopyPath: Bool

    public static let empty = TabActionAvailability(
        canClose: false,
        canCloseOthers: false,
        canCloseToLeft: false,
        canCloseToRight: false,
        canCloseUnpinned: false,
        canCloseAll: false,
        hasPinnedTabs: false,
        canRevealInSidebar: false,
        canCopyPath: false
    )
}

public enum TabManager {
    public static func availability(for tabID: String?, in tabs: [DocumentTab]) -> TabActionAvailability {
        guard let tabID, let index = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return .empty
        }
        let target = tabs[index]
        let hasOthers = tabs.enumerated().contains { $0.offset != index && !$0.element.isPinned }
        let hasLeft = tabs[..<index].contains { !$0.isPinned }
        let hasRight = tabs[(index + 1)...].contains { !$0.isPinned }
        let hasUnpinned = tabs.contains { !$0.isPinned }
        let hasPinned = tabs.contains { $0.isPinned }

        return TabActionAvailability(
            canClose: true,
            canCloseOthers: hasOthers,
            canCloseToLeft: hasLeft,
            canCloseToRight: hasRight,
            canCloseUnpinned: hasUnpinned,
            canCloseAll: !tabs.isEmpty,
            hasPinnedTabs: hasPinned,
            canRevealInSidebar: target.fileURL != nil,
            canCopyPath: true
        )
    }

    public static func setPinned(
        _ pinned: Bool,
        id tabID: String,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        guard let currentIndex = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }
        var updated = tabs
        var target = updated.remove(at: currentIndex)
        guard target.isPinned != pinned else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }
        target.isPinned = pinned

        let firstUnpinnedIndex = updated.firstIndex(where: { !$0.isPinned }) ?? updated.count
        updated.insert(target, at: firstUnpinnedIndex)

        return TabMutationResult(
            tabs: updated,
            activeTabID: activeTabID,
            closedURIs: [],
            activatedTab: nil
        )
    }

    public static func closeTab(
        id tabID: String,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        guard let index = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        var updated = tabs
        let removed = updated.remove(at: index)
        let wasActive = (activeTabID == tabID)

        guard wasActive else {
            return TabMutationResult(
                tabs: updated,
                activeTabID: activeTabID,
                closedURIs: [removed.uri],
                activatedTab: nil
            )
        }

        if updated.isEmpty {
            return TabMutationResult(
                tabs: [],
                activeTabID: nil,
                closedURIs: [removed.uri],
                activatedTab: nil
            )
        }

        let nextIndex = min(index, updated.count - 1)
        let nextTab = updated[nextIndex]
        return TabMutationResult(
            tabs: updated,
            activeTabID: nextTab.uri,
            closedURIs: [removed.uri],
            activatedTab: nextTab
        )
    }

    public static func closeOtherTabs(
        keeping tabID: String,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        guard let targetIndex = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }
        let targetTab = tabs[targetIndex]

        var remaining: [DocumentTab] = []
        var closed: [String] = []
        for tab in tabs {
            if tab.uri == tabID || tab.isPinned {
                remaining.append(tab)
            } else {
                closed.append(tab.uri)
            }
        }

        guard !closed.isEmpty else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        if let currentActive = activeTabID, let existing = remaining.first(where: { $0.uri == currentActive }) {
            return TabMutationResult(
                tabs: remaining,
                activeTabID: existing.uri,
                closedURIs: closed,
                activatedTab: nil
            )
        }

        return TabMutationResult(
            tabs: remaining,
            activeTabID: targetTab.uri,
            closedURIs: closed,
            activatedTab: targetTab
        )
    }

    public static func closeTabsToLeft(
        of tabID: String,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        guard let index = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        var remaining: [DocumentTab] = []
        var closed: [String] = []
        for (i, tab) in tabs.enumerated() {
            if i < index && !tab.isPinned {
                closed.append(tab.uri)
            } else {
                remaining.append(tab)
            }
        }

        guard !closed.isEmpty else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        if let currentActive = activeTabID, remaining.contains(where: { $0.uri == currentActive }) {
            return TabMutationResult(
                tabs: remaining,
                activeTabID: currentActive,
                closedURIs: closed,
                activatedTab: nil
            )
        }

        let fallback = remaining.first(where: { $0.uri == tabID }) ?? remaining.first
        return TabMutationResult(
            tabs: remaining,
            activeTabID: fallback?.uri,
            closedURIs: closed,
            activatedTab: fallback
        )
    }

    public static func closeTabsToRight(
        of tabID: String,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        guard let index = tabs.firstIndex(where: { $0.uri == tabID }) else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        var remaining: [DocumentTab] = []
        var closed: [String] = []
        for (i, tab) in tabs.enumerated() {
            if i > index && !tab.isPinned {
                closed.append(tab.uri)
            } else {
                remaining.append(tab)
            }
        }

        guard !closed.isEmpty else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        if let currentActive = activeTabID, remaining.contains(where: { $0.uri == currentActive }) {
            return TabMutationResult(
                tabs: remaining,
                activeTabID: currentActive,
                closedURIs: closed,
                activatedTab: nil
            )
        }

        let fallback = remaining.first(where: { $0.uri == tabID }) ?? remaining.last
        return TabMutationResult(
            tabs: remaining,
            activeTabID: fallback?.uri,
            closedURIs: closed,
            activatedTab: fallback
        )
    }

    public static func closeAllTabs(
        includingPinned: Bool,
        tabs: [DocumentTab],
        activeTabID: String?
    ) -> TabMutationResult {
        var remaining: [DocumentTab] = []
        var closed: [String] = []

        for tab in tabs {
            if !includingPinned && tab.isPinned {
                remaining.append(tab)
            } else {
                closed.append(tab.uri)
            }
        }

        guard !closed.isEmpty else {
            return TabMutationResult(tabs: tabs, activeTabID: activeTabID, closedURIs: [], activatedTab: nil)
        }

        if remaining.isEmpty {
            return TabMutationResult(
                tabs: [],
                activeTabID: nil,
                closedURIs: closed,
                activatedTab: nil
            )
        }

        if let currentActive = activeTabID, remaining.contains(where: { $0.uri == currentActive }) {
            return TabMutationResult(
                tabs: remaining,
                activeTabID: currentActive,
                closedURIs: closed,
                activatedTab: nil
            )
        }

        let fallback = remaining.last
        return TabMutationResult(
            tabs: remaining,
            activeTabID: fallback?.uri,
            closedURIs: closed,
            activatedTab: fallback
        )
    }

    public static func resolvedPath(for tab: DocumentTab, projectRootURL: URL?, relative: Bool) -> String {
        if let fileURL = tab.fileURL {
            let standardized = fileURL.standardizedFileURL
            if relative {
                if let root = projectRootURL?.standardizedFileURL {
                    let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
                    if standardized.path.hasPrefix(rootPrefix) {
                        return String(standardized.path.dropFirst(rootPrefix.count))
                    }
                }
                return tab.subtitle.isEmpty ? standardized.lastPathComponent : tab.subtitle
            }
            return standardized.path
        }
        return relative ? tab.title : tab.uri
    }
}
