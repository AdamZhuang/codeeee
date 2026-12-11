import Foundation

/// Lightweight `.gitignore` matcher used by the pure-Swift fallback search & file indexer
/// when `rg` is not present on the machine.
public struct GitIgnoreMatcher: Sendable {
    private struct Rule: Sendable {
        let pattern: String
        let isNegated: Bool
        let isDirectoryOnly: Bool
        let hasSlash: Bool
    }

    private let rules: [Rule]

    public init(gitIgnoreContents: String) {
        var parsed: [Rule] = []
        for rawLine in gitIgnoreContents.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            var pattern = trimmed
            var isNegated = false
            if pattern.hasPrefix("!") {
                isNegated = true
                pattern.removeFirst()
            }
            var isDirectoryOnly = false
            if pattern.hasSuffix("/") {
                isDirectoryOnly = true
                pattern.removeLast()
            }
            while pattern.hasPrefix("/") {
                pattern.removeFirst()
            }
            guard !pattern.isEmpty else { continue }
            parsed.append(
                Rule(
                    pattern: pattern,
                    isNegated: isNegated,
                    isDirectoryOnly: isDirectoryOnly,
                    hasSlash: pattern.contains("/")
                )
            )
        }
        self.rules = parsed
    }

    public static func load(from directoryURL: URL) -> GitIgnoreMatcher? {
        let ignoreURL = directoryURL.appendingPathComponent(".gitignore", isDirectory: false)
        guard let text = try? String(contentsOf: ignoreURL, encoding: .utf8) else {
            return nil
        }
        return GitIgnoreMatcher(gitIgnoreContents: text)
    }

    public func isIgnored(relativePath: String, name: String, isDirectory: Bool) -> Bool {
        var ignored = false
        for rule in rules {
            if rule.isDirectoryOnly && !isDirectory {
                continue
            }
            let matched: Bool
            if rule.hasSlash {
                matched = wildcardMatch(pattern: rule.pattern, text: relativePath)
            } else {
                matched = wildcardMatch(pattern: rule.pattern, text: name)
            }
            if matched {
                ignored = !rule.isNegated
            }
        }
        return ignored
    }

    private func wildcardMatch(pattern: String, text: String) -> Bool {
        let pChars = Array(pattern)
        let tChars = Array(text)
        var pIdx = 0
        var tIdx = 0
        var starIdx: Int?
        var matchIdx = 0

        while tIdx < tChars.count {
            if pIdx < pChars.count && (pChars[pIdx] == tChars[tIdx] || pChars[pIdx] == "?") {
                pIdx += 1
                tIdx += 1
            } else if pIdx < pChars.count && pChars[pIdx] == "*" {
                starIdx = pIdx
                matchIdx = tIdx
                pIdx += 1
            } else if let star = starIdx {
                pIdx = star + 1
                matchIdx += 1
                tIdx = matchIdx
            } else {
                return false
            }
        }

        while pIdx < pChars.count && pChars[pIdx] == "*" {
            pIdx += 1
        }
        return pIdx == pChars.count
    }
}
