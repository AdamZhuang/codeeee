import Foundation

public struct TextSearchMatch: Identifiable, Equatable, Sendable {
    public let id: String
    public let fileURL: URL
    public let relativePath: String
    public let lineNumber: Int
    public let columnNumber: Int
    public let lineSnippet: String

    public init(
        fileURL: URL,
        relativePath: String,
        lineNumber: Int,
        columnNumber: Int,
        lineSnippet: String
    ) {
        self.id = "\(fileURL.path)#\(lineNumber):\(columnNumber)"
        self.fileURL = fileURL.standardizedFileURL
        self.relativePath = relativePath
        self.lineNumber = max(1, lineNumber)
        self.columnNumber = max(1, columnNumber)
        self.lineSnippet = ReferenceUsageClassifier.truncateSnippet(lineSnippet, maxLength: 160)
    }
}

public struct FileSearchGroup: Identifiable, Equatable, Sendable {
    public var id: String { relativePath }
    public let fileURL: URL
    public let fileName: String
    public let relativePath: String
    public let matches: [TextSearchMatch]

    public init(
        fileURL: URL,
        fileName: String,
        relativePath: String,
        matches: [TextSearchMatch]
    ) {
        self.fileURL = fileURL.standardizedFileURL
        self.fileName = fileName
        self.relativePath = relativePath
        self.matches = matches
    }
}

public struct GlobalTextSearchResult: Equatable, Sendable {
    public let groups: [FileSearchGroup]
    public let totalMatchCount: Int
    public let usedRipgrep: Bool
    public let truncated: Bool

    public init(
        groups: [FileSearchGroup],
        totalMatchCount: Int,
        usedRipgrep: Bool,
        truncated: Bool
    ) {
        self.groups = groups
        self.totalMatchCount = totalMatchCount
        self.usedRipgrep = usedRipgrep
        self.truncated = truncated
    }
}

public struct GlobalTextSearchOptions: Equatable, Sendable {
    public var isCaseSensitive: Bool
    public var isRegex: Bool
    public var maxTotalMatches: Int

    public init(
        isCaseSensitive: Bool = false,
        isRegex: Bool = false,
        maxTotalMatches: Int = 500
    ) {
        self.isCaseSensitive = isCaseSensitive
        self.isRegex = isRegex
        self.maxTotalMatches = max(1, maxTotalMatches)
    }
}

public struct GlobalTextSearchService: Sendable {
    private let ripgrepLocator: RipgrepLocator

    public init(ripgrepLocator: RipgrepLocator = RipgrepLocator()) {
        self.ripgrepLocator = ripgrepLocator
    }

    public func search(
        query: String,
        in rootURL: URL,
        options: GlobalTextSearchOptions = GlobalTextSearchOptions(),
        forceSwiftFallback: Bool = false
    ) async throws -> GlobalTextSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return GlobalTextSearchResult(groups: [], totalMatchCount: 0, usedRipgrep: false, truncated: false)
        }

        let standardizedRoot = rootURL.standardizedFileURL
        if !forceSwiftFallback, let rgURL = ripgrepLocator.locate() {
            return try await searchWithRipgrep(
                rgURL: rgURL,
                query: query,
                rootURL: standardizedRoot,
                options: options
            )
        }

        return try await searchWithSwiftFallback(
            query: query,
            rootURL: standardizedRoot,
            options: options
        )
    }

    private func searchWithRipgrep(
        rgURL: URL,
        query: String,
        rootURL: URL,
        options: GlobalTextSearchOptions
    ) async throws -> GlobalTextSearchResult {
        var args = [
            "--json",
            "--no-require-git",
            "--line-number",
            "--column",
            "--max-filesize", "2M",
            "--max-count", "100",
            "--glob", "!.git/",
            "--glob", "!target/",
            "--glob", "!build/",
            "--glob", "!.gradle/",
            "--glob", "!.settings/",
            "--glob", "!node_modules/",
            "--glob", "!dist/",
            "--glob", "!.next/",
            "--glob", "!.nuxt/",
            "--glob", "!vendor/",
            "--glob", "!__pycache__/",
            "--glob", "!.pytest_cache/",
            "--glob", "!.mypy_cache/",
            "--glob", "!.ruff_cache/",
            "--glob", "!.venv/",
            "--glob", "!venv/",
            "--glob", "!*.class",
            "--glob", "!*.pyc",
            "--glob", "!*.pyo"
        ]
        args.append(options.isCaseSensitive ? "--case-sensitive" : "--smart-case")
        if !options.isRegex {
            args.append("--fixed-strings")
        }
        args.append("--")
        args.append(query)
        args.append(".")

        let process = Process()
        process.executableURL = rgURL
        process.arguments = args
        process.currentDirectoryURL = rootURL

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                try process.run()
                let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                _ = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                try Task.checkCancellation()

                // rg exit code: 0 = matches found, 1 = no matches, 2 = error
                return Self.parseRipgrepJSONLines(
                    data,
                    rootURL: rootURL,
                    maxTotalMatches: options.maxTotalMatches
                )
            }.value
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    public static func parseRipgrepJSONLines(
        _ data: Data,
        rootURL: URL,
        maxTotalMatches: Int
    ) -> GlobalTextSearchResult {
        let decoder = JSONDecoder()
        let text = String(decoding: data, as: UTF8.self)
        var groupedMatches: [String: [TextSearchMatch]] = [:]
        var orderedPaths: [String] = []
        var totalMatches = 0
        var truncated = false

        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let lineData = line.data(using: .utf8),
                  let event = try? decoder.decode(RipgrepJSONEvent.self, from: lineData),
                  event.type == "match",
                  let payload = event.data,
                  let relRaw = payload.path?.text,
                  let lineNum = payload.line_number
            else {
                continue
            }

            let relPath = relRaw.hasPrefix("./") ? String(relRaw.dropFirst(2)) : relRaw
            let fileURL = rootURL.appendingPathComponent(relPath, isDirectory: false).standardizedFileURL
            let lineText = payload.lines?.text ?? ""
            let firstCol = (payload.submatches?.first?.start ?? 0) + 1

            let match = TextSearchMatch(
                fileURL: fileURL,
                relativePath: relPath,
                lineNumber: lineNum,
                columnNumber: firstCol,
                lineSnippet: lineText
            )

            if groupedMatches[relPath] == nil {
                orderedPaths.append(relPath)
                groupedMatches[relPath] = []
            }
            groupedMatches[relPath]?.append(match)
            totalMatches += 1

            if totalMatches >= maxTotalMatches {
                truncated = true
                break
            }
        }

        let groups = orderedPaths.compactMap { relPath -> FileSearchGroup? in
            guard let matches = groupedMatches[relPath], let first = matches.first else { return nil }
            return FileSearchGroup(
                fileURL: first.fileURL,
                fileName: first.fileURL.lastPathComponent,
                relativePath: relPath,
                matches: matches
            )
        }

        return GlobalTextSearchResult(
            groups: groups,
            totalMatchCount: totalMatches,
            usedRipgrep: true,
            truncated: truncated
        )
    }

    private func searchWithSwiftFallback(
        query: String,
        rootURL: URL,
        options: GlobalTextSearchOptions
    ) async throws -> GlobalTextSearchResult {
        try await Task.detached(priority: .userInitiated) {
            let entries = ProjectFileIndexBuilder.enumerateFilesWithSwift(rootURL: rootURL)
            var groups: [FileSearchGroup] = []
            var totalMatches = 0
            var truncated = false

            let regex: NSRegularExpression?
            if options.isRegex {
                let regexOpts: NSRegularExpression.Options = options.isCaseSensitive ? [] : [.caseInsensitive]
                regex = try? NSRegularExpression(pattern: query, options: regexOpts)
            } else {
                regex = nil
            }

            let smartCaseSensitive = options.isCaseSensitive || query.contains(where: \.isUppercase)
            let compareOptions: String.CompareOptions = smartCaseSensitive ? [] : [.caseInsensitive]

            for entry in entries {
                try Task.checkCancellation()
                guard let content = try? DocumentFileReader.readText(at: entry.url, maxBytes: 2 * 1024 * 1024) else {
                    continue
                }

                var fileMatches: [TextSearchMatch] = []
                let lines = content.components(separatedBy: .newlines)
                for (index, lineText) in lines.enumerated() {
                    let foundRange: Range<String.Index>?
                    if let regex {
                        let nsRange = NSRange(lineText.startIndex..<lineText.endIndex, in: lineText)
                        if let match = regex.firstMatch(in: lineText, options: [], range: nsRange),
                           let swiftRange = Range(match.range, in: lineText) {
                            foundRange = swiftRange
                        } else {
                            foundRange = nil
                        }
                    } else {
                        foundRange = lineText.range(of: query, options: compareOptions)
                    }

                    guard let range = foundRange else { continue }
                    let col = lineText.distance(from: lineText.startIndex, to: range.lowerBound) + 1
                    fileMatches.append(
                        TextSearchMatch(
                            fileURL: entry.url,
                            relativePath: entry.relativePath,
                            lineNumber: index + 1,
                            columnNumber: col,
                            lineSnippet: lineText
                        )
                    )
                    totalMatches += 1
                    if fileMatches.count >= 100 || totalMatches >= options.maxTotalMatches {
                        if totalMatches >= options.maxTotalMatches {
                            truncated = true
                        }
                        break
                    }
                }

                if !fileMatches.isEmpty {
                    groups.append(
                        FileSearchGroup(
                            fileURL: entry.url,
                            fileName: entry.fileName,
                            relativePath: entry.relativePath,
                            matches: fileMatches
                        )
                    )
                }

                if truncated { break }
            }

            return GlobalTextSearchResult(
                groups: groups,
                totalMatchCount: totalMatches,
                usedRipgrep: false,
                truncated: truncated
            )
        }.value
    }
}

private struct RipgrepJSONEvent: Decodable {
    let type: String
    let data: RipgrepMatchData?
}

private struct RipgrepMatchData: Decodable {
    let path: RipgrepTextField?
    let lines: RipgrepTextField?
    let line_number: Int?
    let submatches: [RipgrepSubmatch]?
}

private struct RipgrepTextField: Decodable {
    let text: String?
}

private struct RipgrepSubmatch: Decodable {
    let start: Int?
    let end: Int?
}
