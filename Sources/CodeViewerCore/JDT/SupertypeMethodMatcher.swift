import Foundation

public struct MethodSignatureDescriptor: Equatable, Sendable {
    public let baseName: String
    public let parameterTypes: [String]
    public let parameterCount: Int?

    public init(baseName: String, parameterTypes: [String], parameterCount: Int?) {
        self.baseName = baseName
        self.parameterTypes = parameterTypes
        self.parameterCount = parameterCount
    }
}

public enum SupertypeMethodMatcher {
    private static let methodKinds: Set<Int> = [6, 9] // LSP Method, Constructor

    public static func enclosingMethod(
        in symbols: [LSPDocumentSymbol],
        atOneBasedLine line: Int,
        column: Int
    ) -> MethodSignatureDescriptor? {
        let zeroBased = LSPPosition.fromOneBased(line: line, column: column)
        let matches = collectMethodsContaining(position: zeroBased, in: symbols)
        // Prefer the innermost (smallest range) method symbol if nested (e.g. anonymous class)
        guard let best = matches.min(by: { spanScore($0.range) < spanScore($1.range) }) else {
            return nil
        }
        return parseSignature(name: best.name, detail: best.detail)
    }

    public static func parseSignature(name: String, detail: String?) -> MethodSignatureDescriptor {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)

        // JDT LS frequently formats DocumentSymbol.name as `pay(int)` or `compute(String, int)`
        if let openParen = trimmedName.firstIndex(of: "("),
           let closeParen = trimmedName.lastIndex(of: ")"),
           openParen < closeParen {
            let base = String(trimmedName[..<openParen]).trimmingCharacters(in: .whitespaces)
            let paramBody = String(trimmedName[trimmedName.index(after: openParen)..<closeParen])
            let params = splitTopLevelParameters(paramBody)
            return MethodSignatureDescriptor(
                baseName: base,
                parameterTypes: params.map(normalizeParameterType),
                parameterCount: params.count
            )
        }

        if let detail,
           let openParen = detail.firstIndex(of: "("),
           let closeParen = detail.lastIndex(of: ")"),
           openParen < closeParen {
            let paramBody = String(detail[detail.index(after: openParen)..<closeParen])
            let params = splitTopLevelParameters(paramBody)
            return MethodSignatureDescriptor(
                baseName: trimmedName,
                parameterTypes: params.map(normalizeParameterType),
                parameterCount: params.count
            )
        }

        return MethodSignatureDescriptor(
            baseName: trimmedName,
            parameterTypes: [],
            parameterCount: nil
        )
    }

    public static func findMatchingMethod(
        for target: MethodSignatureDescriptor,
        in symbols: [LSPDocumentSymbol]
    ) -> LSPDocumentSymbol? {
        let allMethods = flattenMethods(in: symbols)
        var exactTypeMatches: [LSPDocumentSymbol] = []
        var arityMatches: [LSPDocumentSymbol] = []
        var nameOnlyMatches: [LSPDocumentSymbol] = []

        for symbol in allMethods {
            let candidate = parseSignature(name: symbol.name, detail: symbol.detail)
            guard candidate.baseName == target.baseName else { continue }

            if let targetCount = target.parameterCount,
               let candCount = candidate.parameterCount {
                if targetCount == candCount {
                    if !target.parameterTypes.isEmpty && target.parameterTypes == candidate.parameterTypes {
                        exactTypeMatches.append(symbol)
                    } else {
                        arityMatches.append(symbol)
                    }
                }
            } else {
                nameOnlyMatches.append(symbol)
            }
        }

        return exactTypeMatches.first ?? arityMatches.first ?? nameOnlyMatches.first
    }

    public static func isObjectType(_ item: LSPTypeHierarchyItem) -> Bool {
        item.name == "Object" || item.name == "java.lang.Object"
    }

    private static func collectMethodsContaining(
        position: LSPPosition,
        in symbols: [LSPDocumentSymbol]
    ) -> [LSPDocumentSymbol] {
        var found: [LSPDocumentSymbol] = []
        for symbol in symbols {
            if methodKinds.contains(symbol.kind), contains(position: position, in: symbol.range) {
                found.append(symbol)
            }
            if let children = symbol.children, !children.isEmpty {
                found.append(contentsOf: collectMethodsContaining(position: position, in: children))
            }
        }
        return found
    }

    private static func flattenMethods(in symbols: [LSPDocumentSymbol]) -> [LSPDocumentSymbol] {
        var result: [LSPDocumentSymbol] = []
        for symbol in symbols {
            if methodKinds.contains(symbol.kind) {
                result.append(symbol)
            }
            if let children = symbol.children, !children.isEmpty {
                result.append(contentsOf: flattenMethods(in: children))
            }
        }
        return result
    }

    private static func contains(position: LSPPosition, in range: LSPRange) -> Bool {
        if position.line < range.start.line || position.line > range.end.line {
            return false
        }
        if position.line == range.start.line && position.character < range.start.character {
            return false
        }
        if position.line == range.end.line && position.character > range.end.character {
            return false
        }
        return true
    }

    private static func spanScore(_ range: LSPRange) -> Int {
        let lines = max(0, range.end.line - range.start.line)
        let chars = max(0, range.end.character - range.start.character)
        return lines * 10_000 + chars
    }

    private static func splitTopLevelParameters(_ body: String) -> [String] {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var params: [String] = []
        var current = ""
        var angleDepth = 0
        var parenDepth = 0

        for ch in trimmed {
            switch ch {
            case "<":
                angleDepth += 1
                current.append(ch)
            case ">":
                angleDepth = max(0, angleDepth - 1)
                current.append(ch)
            case "(":
                parenDepth += 1
                current.append(ch)
            case ")":
                parenDepth = max(0, parenDepth - 1)
                current.append(ch)
            case "," where angleDepth == 0 && parenDepth == 0:
                let token = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !token.isEmpty { params.append(token) }
                current = ""
            default:
                current.append(ch)
            }
        }

        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { params.append(tail) }
        return params
    }

    private static func normalizeParameterType(_ raw: String) -> String {
        // Strip parameter name if present (`int amount` -> `int`), keep simple type name (`java.lang.String` -> `String`)
        let noFinal = raw.replacingOccurrences(of: "\\bfinal\\s+", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = noFinal.split(separator: " ").map(String.init)
        let typePart = parts.first ?? noFinal
        // Strip generic arguments for resilient matching across type arguments
        let baseType: String
        if let angleIdx = typePart.firstIndex(of: "<") {
            let suffix = typePart.hasSuffix("[]") ? "[]" : ""
            baseType = String(typePart[..<angleIdx]) + suffix
        } else {
            baseType = typePart
        }
        return baseType.split(separator: ".").last.map(String.init) ?? baseType
    }
}
