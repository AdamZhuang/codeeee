import Foundation

public enum UsageKind: String, Codable, Equatable, Sendable {
    case methodCall
    case methodReference
    case importOrPackage
    case usage

    public var badgeTitle: String {
        switch self {
        case .methodCall:
            return "Call"
        case .methodReference:
            return ":: Ref"
        case .importOrPackage:
            return "Import"
        case .usage:
            return "Usage"
        }
    }
}

public enum UsageFilterMode: String, CaseIterable, Sendable {
    case all = "All"
    case callsOnly = "Calls Only"
}

public struct NavigationCandidateItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let location: LSPLocation
    public let fileName: String
    public let displayPath: String
    public let lineNumber: Int
    public let columnNumber: Int
    public let codeSnippet: String
    public let usageKind: UsageKind?
    public let isDependency: Bool
    public let subtitleHint: String?

    public init(
        location: LSPLocation,
        fileName: String,
        displayPath: String,
        codeSnippet: String,
        usageKind: UsageKind? = nil,
        isDependency: Bool = false,
        subtitleHint: String? = nil
    ) {
        let line = location.range.start.oneBasedLine
        let col = location.range.start.oneBasedColumn
        self.id = "\(location.uri)#\(line):\(col)"
        self.location = location
        self.fileName = fileName
        self.displayPath = displayPath
        self.lineNumber = line
        self.columnNumber = col
        self.codeSnippet = ReferenceUsageClassifier.truncateSnippet(codeSnippet)
        self.usageKind = usageKind
        self.isDependency = isDependency
        self.subtitleHint = subtitleHint
    }
}

public enum ReferenceUsageClassifier {
    public static func classify(lineText: String, oneBasedColumn: Int) -> UsageKind {
        let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("import ") || trimmed.hasPrefix("package ") || (trimmed.hasPrefix("from ") && trimmed.contains(" import ")) {
            return .importOrPackage
        }

        let utf16 = Array(lineText.utf16)
        guard !utf16.isEmpty else { return .usage }
        let startIdx = min(max(0, oneBasedColumn - 1), utf16.count - 1)

        // Inspect token prefix around column to detect `::method`
        var tokenStart = startIdx
        while tokenStart > 0 && isIdentifierUnit(utf16[tokenStart - 1]) {
            tokenStart -= 1
        }
        var beforeIdx = tokenStart - 1
        while beforeIdx >= 0 && isWhitespaceUnit(utf16[beforeIdx]) {
            beforeIdx -= 1
        }
        if beforeIdx >= 1 && utf16[beforeIdx] == 58 /* ':' */ && utf16[beforeIdx - 1] == 58 /* ':' */ {
            return .methodReference
        }

        // Advance past identifier at column and check if `(` follows
        var cursor = startIdx
        while cursor < utf16.count && isIdentifierUnit(utf16[cursor]) {
            cursor += 1
        }
        while cursor < utf16.count && isWhitespaceUnit(utf16[cursor]) {
            cursor += 1
        }
        if cursor < utf16.count && utf16[cursor] == 40 /* '(' */ {
            return .methodCall
        }

        return .usage
    }

    public static func truncateSnippet(_ rawLine: String, maxLength: Int = 140) -> String {
        let collapsed = rawLine
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > maxLength else {
            return collapsed
        }
        let prefix = collapsed.prefix(max(1, maxLength - 1))
        return "\(prefix)…"
    }

    public static func filter(
        _ items: [NavigationCandidateItem],
        mode: UsageFilterMode
    ) -> [NavigationCandidateItem] {
        switch mode {
        case .all:
            return items
        case .callsOnly:
            return items.filter { $0.usageKind == .methodCall }
        }
    }

    private static func isIdentifierUnit(_ unit: UTF16.CodeUnit) -> Bool {
        (unit >= 48 && unit <= 57) // 0-9
            || (unit >= 65 && unit <= 90) // A-Z
            || (unit >= 97 && unit <= 122) // a-z
            || unit == 95 // _
            || unit == 36 // $
    }

    private static func isWhitespaceUnit(_ unit: UTF16.CodeUnit) -> Bool {
        unit == 32 || unit == 9
    }
}
