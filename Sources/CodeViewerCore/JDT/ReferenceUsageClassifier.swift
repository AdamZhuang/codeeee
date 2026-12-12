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

public enum SymbolUsageTargetKind: Equatable, Sendable {
    case callable
    case typeOrNonCallable
    case unknown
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
    public let dependencyLabel: String?
    public let subtitleHint: String?

    public init(
        location: LSPLocation,
        fileName: String,
        displayPath: String,
        codeSnippet: String,
        usageKind: UsageKind? = nil,
        isDependency: Bool = false,
        dependencyLabel: String? = nil,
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
        self.dependencyLabel = dependencyLabel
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

    public static func inferTargetKind(
        declarationLine: String?,
        symbolName: String
    ) -> SymbolUsageTargetKind {
        guard let declarationLine else { return .unknown }
        let trimmed = declarationLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unknown }

        let escapedSymbol = NSRegularExpression.escapedPattern(for: symbolName)

        // Type / interface / enum / struct / type-alias declarations have no "calls" filter.
        if !symbolName.isEmpty {
            let typeDeclPattern = "\\b(?:class|interface|enum|struct|type|protocol|trait|record|namespace|module)\\s+\(escapedSymbol)\\b"
            if trimmed.range(of: typeDeclPattern, options: .regularExpression) != nil {
                return .typeOrNonCallable
            }
        } else if trimmed.range(of: "^(?:export\\s+(?:default\\s+)?)?(?:abstract\\s+)?(?:class|interface|enum|struct|type)\\b", options: .regularExpression) != nil {
            return .typeOrNonCallable
        }

        // Arrow functions / function expressions assigned to const/let/var
        if !symbolName.isEmpty {
            let arrowOrFnExprPattern = "\\b\(escapedSymbol)\\s*(?::[^=]+)?=\\s*(?:async\\s+)?(?:function\\b|\\([^)]*\\)\\s*=>|[A-Za-z_$][\\w$]*\\s*=>)"
            if trimmed.range(of: arrowOrFnExprPattern, options: .regularExpression) != nil {
                return .callable
            }
            let callSignaturePattern = "\\b\(escapedSymbol)\\s*(?:<[^>]+>)?\\s*\\("
            if trimmed.range(of: callSignaturePattern, options: .regularExpression) != nil {
                return .callable
            }
        }

        // Explicit function/method keywords when symbol name is generic or omitted
        if trimmed.range(of: "\\b(?:def|func|function|constructor)\\b", options: .regularExpression) != nil {
            return .callable
        }

        // Non-callable variable/field declaration (e.g. `const FOO = 123;` or `private String name;`)
        if !symbolName.isEmpty {
            let varPattern = "\\b(?:const|let|var)\\s+\(escapedSymbol)\\b"
            if trimmed.range(of: varPattern, options: .regularExpression) != nil {
                return .typeOrNonCallable
            }
        }

        return .unknown
    }

    public static func shouldShowCallsFilter(
        targetKind: SymbolUsageTargetKind,
        items: [NavigationCandidateItem]
    ) -> Bool {
        switch targetKind {
        case .callable:
            return true
        case .typeOrNonCallable:
            return false
        case .unknown:
            return items.contains(where: { $0.usageKind == .methodCall })
        }
    }

    public static func prioritizeCandidates(
        _ items: [NavigationCandidateItem],
        preferCallsFirst: Bool = false
    ) -> [NavigationCandidateItem] {
        items
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.isDependency != rhs.element.isDependency {
                    return !lhs.element.isDependency
                }
                if preferCallsFirst {
                    let lhsRank = usageSortRank(lhs.element.usageKind)
                    let rhsRank = usageSortRank(rhs.element.usageKind)
                    if lhsRank != rhsRank {
                        return lhsRank < rhsRank
                    }
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func usageSortRank(_ kind: UsageKind?) -> Int {
        switch kind {
        case .methodCall: return 0
        case .methodReference: return 1
        case .usage: return 2
        case .importOrPackage: return 3
        case nil: return 4
        }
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
