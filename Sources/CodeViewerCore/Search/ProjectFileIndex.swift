import Foundation

public struct IndexedFileEntry: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { relativePath }
    public let url: URL
    public let fileName: String
    public let relativePath: String

    public init(url: URL, fileName: String, relativePath: String) {
        self.url = url.standardizedFileURL
        self.fileName = fileName
        self.relativePath = relativePath
    }
}

public struct FileIndexMatch: Identifiable, Equatable, Sendable {
    public var id: String { entry.id }
    public let entry: IndexedFileEntry
    public let score: Int

    public init(entry: IndexedFileEntry, score: Int) {
        self.entry = entry
        self.score = score
    }
}

public enum FuzzyFileMatcher {
    /// Scores files against an IntelliJ IDEA-style query (camelCase initials, word boundaries,
    /// substring, and subsequence matching) and returns top matches sorted by relevance.
    public static func search(
        query: String,
        in entries: [IndexedFileEntry],
        limit: Int = 100
    ) -> [FileIndexMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Array(entries.prefix(limit)).map { FileIndexMatch(entry: $0, score: 0) }
        }

        let queryChars = Array(trimmed)
        let queryLower = Array(trimmed.lowercased())

        var matches: [FileIndexMatch] = []
        matches.reserveCapacity(min(entries.count, limit))

        for entry in entries {
            if let fileScore = scoreCandidate(
                queryOriginal: queryChars,
                queryLower: queryLower,
                target: entry.fileName
            ) {
                // Prioritize filename hits strongly over path-only hits
                let adjusted = fileScore + 500 - min(entry.relativePath.count, 120)
                matches.append(FileIndexMatch(entry: entry, score: adjusted))
            } else if let pathScore = scoreCandidate(
                queryOriginal: queryChars,
                queryLower: queryLower,
                target: entry.relativePath
            ) {
                matches.append(FileIndexMatch(entry: entry, score: pathScore - min(entry.relativePath.count, 120)))
            }
        }

        matches.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.entry.fileName.localizedStandardCompare(rhs.entry.fileName) == .orderedAscending
        }

        if matches.count > limit {
            return Array(matches.prefix(limit))
        }
        return matches
    }

    private static func scoreCandidate(
        queryOriginal: [Character],
        queryLower: [Character],
        target: String
    ) -> Int? {
        let targetOriginal = Array(target)
        let targetLower = Array(target.lowercased())
        guard !queryLower.isEmpty, targetLower.count >= queryLower.count else {
            return nil
        }

        // Fast subsequence pre-check
        var qi = 0
        var ti = 0
        var totalScore = 0
        var lastMatchIdx: Int?

        while qi < queryLower.count && ti < targetLower.count {
            if queryLower[qi] == targetLower[ti] {
                var charScore = 10

                // Contiguous run bonus
                if let prev = lastMatchIdx, prev + 1 == ti {
                    charScore += 28
                }

                // Boundary bonus (start of string, after '/', '.', '_', '-', or camelCase uppercase)
                let isStart = (ti == 0)
                let isSeparatorBoundary = ti > 0 && isBoundarySeparator(targetOriginal[ti - 1])
                let isCamelBoundary = targetOriginal[ti].isUppercase && (ti == 0 || !targetOriginal[ti - 1].isUppercase)
                if isStart {
                    charScore += 45
                } else if isCamelBoundary || isSeparatorBoundary {
                    charScore += 36
                }

                // Exact case match bonus
                if queryOriginal[qi] == targetOriginal[ti] {
                    charScore += 6
                }

                totalScore += charScore
                lastMatchIdx = ti
                qi += 1
            }
            ti += 1
        }

        guard qi == queryLower.count else {
            return nil
        }

        // Exact prefix or contiguous substring boost
        let queryStringLower = String(queryLower)
        let targetStringLower = String(targetLower)
        if targetStringLower == queryStringLower {
            totalScore += 300
        } else if targetStringLower.hasPrefix(queryStringLower) {
            totalScore += 180
        } else if targetStringLower.contains(queryStringLower) {
            totalScore += 90
        }

        return totalScore
    }

    private static func isBoundarySeparator(_ ch: Character) -> Bool {
        ch == "/" || ch == "." || ch == "_" || ch == "-" || ch == "$"
    }
}

public enum ProjectFileIndexBuilder {
    public static func buildIndex(
        rootURL: URL,
        ripgrepLocator: RipgrepLocator = RipgrepLocator(),
        forceSwiftFallback: Bool = false
    ) async -> [IndexedFileEntry] {
        let standardizedRoot = rootURL.standardizedFileURL
        return await Task.detached(priority: .utility) {
            if !forceSwiftFallback, let rgURL = ripgrepLocator.locate() {
                if let rgEntries = enumerateFilesWithRipgrep(rgURL: rgURL, rootURL: standardizedRoot) {
                    return rgEntries
                }
            }
            return enumerateFilesWithSwift(rootURL: standardizedRoot)
        }.value
    }

    public static func enumerateFilesWithRipgrep(rgURL: URL, rootURL: URL) -> [IndexedFileEntry]? {
        let process = Process()
        process.executableURL = rgURL
        process.arguments = [
            "--files",
            "--hidden",
            "--no-require-git",
            "--glob", "!.git/",
            "--glob", "!target/",
            "--glob", "!build/",
            "--glob", "!.gradle/",
            "--glob", "!node_modules/",
            "--glob", "!dist/",
            "--glob", "!.next/",
            "--glob", "!.nuxt/",
            "--glob", "!vendor/",
            "--glob", "!.settings/",
            "--glob", "!__pycache__/",
            "--glob", "!.pytest_cache/",
            "--glob", "!.mypy_cache/",
            "--glob", "!.ruff_cache/",
            "--glob", "!.venv/",
            "--glob", "!venv/",
            "--glob", "!.classpath",
            "--glob", "!.project",
            "--glob", "!.factorypath",
            "--glob", "!*.class",
            "--glob", "!*.pyc",
            "--glob", "!*.pyo"
        ]
        process.currentDirectoryURL = rootURL

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 || process.terminationStatus == 1 else {
            return nil
        }

        let output = String(decoding: data, as: UTF8.self)
        var entries: [IndexedFileEntry] = []
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let relPath = rawLine.hasPrefix("./") ? String(rawLine.dropFirst(2)) : String(rawLine)
            let url = rootURL.appendingPathComponent(relPath, isDirectory: false).standardizedFileURL
            entries.append(
                IndexedFileEntry(
                    url: url,
                    fileName: url.lastPathComponent,
                    relativePath: relPath
                )
            )
        }
        return entries.sorted { $0.relativePath < $1.relativePath }
    }

    public static func enumerateFilesWithSwift(
        rootURL: URL,
        filter: FileTreeFilter = FileTreeFilter()
    ) -> [IndexedFileEntry] {
        let standardizedRoot = rootURL.standardizedFileURL
        let rootMatcher = GitIgnoreMatcher.load(from: standardizedRoot)
        let fm = FileManager.default
        var results: [IndexedFileEntry] = []

        func walk(directory: URL, relativePrefix: String, inheritedMatchers: [GitIgnoreMatcher]) {
            var matchers = inheritedMatchers
            if directory != standardizedRoot, let localMatcher = GitIgnoreMatcher.load(from: directory) {
                matchers.append(localMatcher)
            }

            let keys: [URLResourceKey] = [.isDirectoryKey, .nameKey]
            guard let contents = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: keys,
                options: []
            ) else {
                return
            }

            for itemURL in contents {
                let values = try? itemURL.resourceValues(forKeys: Set(keys))
                let name = values?.name ?? itemURL.lastPathComponent
                let isDir = values?.isDirectory ?? false
                guard filter.shouldInclude(name: name, isDirectory: isDir) else { continue }

                let relPath = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"
                if matchers.contains(where: { $0.isIgnored(relativePath: relPath, name: name, isDirectory: isDir) }) {
                    continue
                }

                if isDir {
                    walk(directory: itemURL, relativePrefix: relPath, inheritedMatchers: matchers)
                } else {
                    results.append(IndexedFileEntry(url: itemURL, fileName: name, relativePath: relPath))
                }
            }
        }

        let initialMatchers = rootMatcher.map { [$0] } ?? []
        walk(directory: standardizedRoot, relativePrefix: "", inheritedMatchers: initialMatchers)
        return results.sorted { $0.relativePath < $1.relativePath }
    }
}
