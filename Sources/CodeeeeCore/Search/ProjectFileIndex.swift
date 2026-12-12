import Foundation

internal struct PrecomputedMatchTarget: Sendable {
    let isASCII: Bool
    let asciiOriginal: [UInt8]
    let asciiLower: [UInt8]
    let lowerString: String
    let unicodeOriginal: [Character]
    let unicodeLower: [Character]

    init(_ text: String) {
        let utf8 = Array(text.utf8)
        var allASCII = true
        for b in utf8 where b >= 128 {
            allASCII = false
            break
        }
        if allASCII {
            self.isASCII = true
            self.asciiOriginal = utf8
            var lower = [UInt8](repeating: 0, count: utf8.count)
            for i in 0..<utf8.count {
                let b = utf8[i]
                lower[i] = (b >= 65 && b <= 90) ? (b &+ 32) : b
            }
            self.asciiLower = lower
            self.lowerString = String(decoding: lower, as: UTF8.self)
            self.unicodeOriginal = []
            self.unicodeLower = []
        } else {
            let lower = text.lowercased()
            self.isASCII = false
            self.asciiOriginal = []
            self.asciiLower = []
            self.lowerString = lower
            self.unicodeOriginal = Array(text)
            self.unicodeLower = Array(lower)
        }
    }
}

public struct IndexedFileEntry: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { relativePath }
    public let url: URL
    public let fileName: String
    public let relativePath: String

    internal let fileNameCache: PrecomputedMatchTarget
    internal let relativePathCache: PrecomputedMatchTarget

    public init(url: URL, fileName: String, relativePath: String) {
        self.url = url.standardizedFileURL
        self.fileName = fileName
        self.relativePath = relativePath
        self.fileNameCache = PrecomputedMatchTarget(fileName)
        self.relativePathCache = PrecomputedMatchTarget(relativePath)
    }

    public static func == (lhs: IndexedFileEntry, rhs: IndexedFileEntry) -> Bool {
        lhs.url == rhs.url && lhs.fileName == rhs.fileName && lhs.relativePath == rhs.relativePath
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(url)
        hasher.combine(fileName)
        hasher.combine(relativePath)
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
        guard limit > 0 else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Array(entries.prefix(limit)).map { FileIndexMatch(entry: $0, score: 0) }
        }

        let queryCache = PrecomputedMatchTarget(trimmed)
        let queryStringLower = queryCache.lowerString
        let queryUnicodeOrig: [Character]
        let queryUnicodeLower: [Character]
        if queryCache.isASCII {
            queryUnicodeOrig = []
            queryUnicodeLower = []
        } else {
            queryUnicodeOrig = queryCache.unicodeOriginal
            queryUnicodeLower = queryCache.unicodeLower
        }

        // Maintain a bounded min-heap of at most `limit` top matches so large repos
        // (10K-50K+ files) avoid sorting tens of thousands of low-scoring candidates.
        var heap: [FileIndexMatch] = []
        heap.reserveCapacity(min(entries.count, limit))

        func isHigherPriority(_ lhs: FileIndexMatch, than rhs: FileIndexMatch) -> Bool {
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.entry.fileName.localizedStandardCompare(rhs.entry.fileName) == .orderedAscending
        }

        @inline(__always)
        func insertBounded(_ candidate: FileIndexMatch) {
            if heap.count < limit {
                heap.append(candidate)
                var child = heap.count - 1
                while child > 0 {
                    let parent = (child - 1) >> 1
                    // Min-heap root is the lowest priority among kept matches.
                    if isHigherPriority(heap[parent], than: heap[child]) {
                        heap.swapAt(parent, child)
                        child = parent
                    } else {
                        break
                    }
                }
                return
            }

            let worst = heap[0]
            if candidate.score < worst.score {
                return
            }
            if candidate.score == worst.score && !isHigherPriority(candidate, than: worst) {
                return
            }

            heap[0] = candidate
            var parent = 0
            let count = heap.count
            while true {
                let left = (parent << 1) + 1
                if left >= count { break }
                let right = left + 1
                var minIdx = left
                if right < count && isHigherPriority(heap[left], than: heap[right]) {
                    minIdx = right
                }
                if isHigherPriority(heap[parent], than: heap[minIdx]) {
                    heap.swapAt(parent, minIdx)
                    parent = minIdx
                } else {
                    break
                }
            }
        }

        for entry in entries {
            let pathPenalty = min(entry.relativePath.count, 120)
            if let fileScore = scoreCandidate(
                queryCache: queryCache,
                queryUnicodeOrig: queryUnicodeOrig,
                queryUnicodeLower: queryUnicodeLower,
                queryLowerString: queryStringLower,
                targetCache: entry.fileNameCache
            ) {
                // Prioritize filename hits strongly over path-only hits
                let adjusted = fileScore + 500 - pathPenalty
                insertBounded(FileIndexMatch(entry: entry, score: adjusted))
            } else if let pathScore = scoreCandidate(
                queryCache: queryCache,
                queryUnicodeOrig: queryUnicodeOrig,
                queryUnicodeLower: queryUnicodeLower,
                queryLowerString: queryStringLower,
                targetCache: entry.relativePathCache
            ) {
                insertBounded(FileIndexMatch(entry: entry, score: pathScore - pathPenalty))
            }
        }

        heap.sort { isHigherPriority($0, than: $1) }
        return heap
    }

    private static func scoreCandidate(
        queryCache: PrecomputedMatchTarget,
        queryUnicodeOrig: [Character],
        queryUnicodeLower: [Character],
        queryLowerString: String,
        targetCache: PrecomputedMatchTarget
    ) -> Int? {
        if queryCache.isASCII && targetCache.isASCII {
            return scoreASCIICandidate(
                queryOriginal: queryCache.asciiOriginal,
                queryLower: queryCache.asciiLower,
                queryLowerString: queryLowerString,
                targetOriginal: targetCache.asciiOriginal,
                targetLower: targetCache.asciiLower,
                targetLowerString: targetCache.lowerString
            )
        }

        let qOrig = queryUnicodeOrig.isEmpty ? Array(queryCache.lowerString) : queryUnicodeOrig
        let qLower = queryUnicodeLower.isEmpty ? Array(queryCache.lowerString) : queryUnicodeLower
        let tOrig = targetCache.unicodeOriginal.isEmpty ? Array(targetCache.lowerString) : targetCache.unicodeOriginal
        let tLower = targetCache.unicodeLower.isEmpty ? Array(targetCache.lowerString) : targetCache.unicodeLower
        return scoreUnicodeCandidate(
            queryOriginal: qOrig,
            queryLower: qLower,
            queryLowerString: queryLowerString,
            targetOriginal: tOrig,
            targetLower: tLower,
            targetLowerString: targetCache.lowerString
        )
    }

    private static func scoreASCIICandidate(
        queryOriginal: [UInt8],
        queryLower: [UInt8],
        queryLowerString: String,
        targetOriginal: [UInt8],
        targetLower: [UInt8],
        targetLowerString: String
    ) -> Int? {
        let qCount = queryLower.count
        let tCount = targetLower.count
        guard qCount > 0, tCount >= qCount else {
            return nil
        }

        var qi = 0
        var ti = 0
        var totalScore = 0
        var lastMatchIdx = -2

        while qi < qCount && ti < tCount {
            if queryLower[qi] == targetLower[ti] {
                var charScore = 10

                if lastMatchIdx + 1 == ti {
                    charScore += 28
                }

                if ti == 0 {
                    charScore += 45
                } else {
                    let prev = targetOriginal[ti - 1]
                    let curr = targetOriginal[ti]
                    let isSeparator = (prev == 47 || prev == 46 || prev == 95 || prev == 45 || prev == 36)
                    let isCamel = (curr >= 65 && curr <= 90) && !(prev >= 65 && prev <= 90)
                    if isCamel || isSeparator {
                        charScore += 36
                    }
                }

                if queryOriginal[qi] == targetOriginal[ti] {
                    charScore += 6
                }

                totalScore += charScore
                lastMatchIdx = ti
                qi += 1
            }
            ti += 1
        }

        guard qi == qCount else {
            return nil
        }

        if targetLowerString == queryLowerString {
            totalScore += 300
        } else if targetLowerString.hasPrefix(queryLowerString) {
            totalScore += 180
        } else if targetLowerString.contains(queryLowerString) {
            totalScore += 90
        }

        return totalScore
    }

    private static func scoreUnicodeCandidate(
        queryOriginal: [Character],
        queryLower: [Character],
        queryLowerString: String,
        targetOriginal: [Character],
        targetLower: [Character],
        targetLowerString: String
    ) -> Int? {
        guard !queryLower.isEmpty, targetLower.count >= queryLower.count else {
            return nil
        }

        var qi = 0
        var ti = 0
        var totalScore = 0
        var lastMatchIdx: Int?

        while qi < queryLower.count && ti < targetLower.count {
            if queryLower[qi] == targetLower[ti] {
                var charScore = 10

                if let prev = lastMatchIdx, prev + 1 == ti {
                    charScore += 28
                }

                let isStart = (ti == 0)
                let isSeparatorBoundary = ti > 0 && isBoundarySeparator(targetOriginal[ti - 1])
                let isCamelBoundary = targetOriginal[ti].isUppercase && (ti == 0 || !targetOriginal[ti - 1].isUppercase)
                if isStart {
                    charScore += 45
                } else if isCamelBoundary || isSeparatorBoundary {
                    charScore += 36
                }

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

        if targetLowerString == queryLowerString {
            totalScore += 300
        } else if targetLowerString.hasPrefix(queryLowerString) {
            totalScore += 180
        } else if targetLowerString.contains(queryLowerString) {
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
