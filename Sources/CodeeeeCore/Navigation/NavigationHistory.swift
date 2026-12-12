import Foundation

public struct NavigationHistory: Sendable, Equatable {
    public private(set) var backStack: [SourceLocation] = []
    public private(set) var forwardStack: [SourceLocation] = []
    public private(set) var current: SourceLocation?
    public let maxEntries: Int

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    public init(maxEntries: Int = 200) {
        self.maxEntries = max(1, maxEntries)
    }

    public mutating func navigate(to destination: SourceLocation) {
        guard let existing = current else {
            current = destination
            return
        }

        if existing.isSameSpot(as: destination) {
            current = destination
            return
        }

        backStack.append(existing)
        if backStack.count > maxEntries {
            backStack.removeFirst(backStack.count - maxEntries)
        }
        forwardStack.removeAll()
        current = destination
    }

    /// Updates the active location's line/column/scroll position without pushing a history jump.
    public mutating func updateCurrentPosition(
        uri: String? = nil,
        line: Int,
        column: Int,
        scrollTop: Double? = nil
    ) {
        guard var existing = current else { return }
        if let uri, existing.uri != uri { return }
        existing.line = max(1, line)
        existing.column = max(1, column)
        if let scrollTop {
            existing.scrollTop = max(0, scrollTop)
        }
        current = existing
    }

    public mutating func updateCurrentScrollTop(uri: String? = nil, scrollTop: Double) {
        guard var existing = current else { return }
        if let uri, existing.uri != uri { return }
        existing.scrollTop = max(0, scrollTop)
        current = existing
    }

    @discardableResult
    public mutating func goBack() -> SourceLocation? {
        guard let previous = backStack.popLast() else {
            return nil
        }
        if let current {
            forwardStack.append(current)
            if forwardStack.count > maxEntries {
                forwardStack.removeFirst(forwardStack.count - maxEntries)
            }
        }
        current = previous
        return previous
    }

    @discardableResult
    public mutating func goForward() -> SourceLocation? {
        guard let next = forwardStack.popLast() else {
            return nil
        }
        if let current {
            backStack.append(current)
            if backStack.count > maxEntries {
                backStack.removeFirst(backStack.count - maxEntries)
            }
        }
        current = next
        return next
    }

    public mutating func reset() {
        backStack.removeAll()
        forwardStack.removeAll()
        current = nil
    }
}
