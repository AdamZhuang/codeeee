import Foundation
#if canImport(Darwin)
import Darwin
#endif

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
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        let maxMatches = options.maxTotalMatches

        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                try process.run()

                let readHandle = stdoutPipe.fileHandleForReading
                let readFD = readHandle.fileDescriptor
                var readBuffer = [UInt8](repeating: 0, count: 65_536)
                var pendingLineBytes: [UInt8] = []
                pendingLineBytes.reserveCapacity(4096)

                var accumulator = RipgrepMatchAccumulator(
                    rootURL: rootURL,
                    maxTotalMatches: maxMatches
                )

                while !Task.isCancelled && !accumulator.shouldStop {
                    let bytesRead = readBuffer.withUnsafeMutableBytes { rawPtr -> Int in
                        #if canImport(Darwin)
                        return Darwin.read(readFD, rawPtr.baseAddress!, rawPtr.count)
                        #else
                        return read(readFD, rawPtr.baseAddress!, rawPtr.count)
                        #endif
                    }

                    if bytesRead < 0 {
                        if errno == EINTR { continue }
                        break
                    }
                    if bytesRead == 0 {
                        if !pendingLineBytes.isEmpty {
                            pendingLineBytes.withUnsafeBufferPointer { buf in
                                accumulator.consumeLine(buf)
                            }
                            pendingLineBytes.removeAll(keepingCapacity: true)
                        }
                        break
                    }

                    readBuffer.withUnsafeBufferPointer { chunkBuf in
                        var lineStart = 0
                        for idx in 0..<bytesRead {
                            if chunkBuf[idx] == 0x0A {
                                let sliceCount = idx - lineStart
                                if pendingLineBytes.isEmpty {
                                    if sliceCount > 0 {
                                        let slicePtr = UnsafeBufferPointer(
                                            start: chunkBuf.baseAddress!.advanced(by: lineStart),
                                            count: sliceCount
                                        )
                                        accumulator.consumeLine(slicePtr)
                                    }
                                } else {
                                    if sliceCount > 0 {
                                        pendingLineBytes.append(
                                            contentsOf: UnsafeBufferPointer(
                                                start: chunkBuf.baseAddress!.advanced(by: lineStart),
                                                count: sliceCount
                                            )
                                        )
                                    }
                                    if !pendingLineBytes.isEmpty {
                                        pendingLineBytes.withUnsafeBufferPointer { buf in
                                            accumulator.consumeLine(buf)
                                        }
                                        pendingLineBytes.removeAll(keepingCapacity: true)
                                    }
                                }
                                lineStart = idx + 1
                                if accumulator.shouldStop {
                                    break
                                }
                            }
                        }
                        if !accumulator.shouldStop && lineStart < bytesRead {
                            pendingLineBytes.append(
                                contentsOf: UnsafeBufferPointer(
                                    start: chunkBuf.baseAddress!.advanced(by: lineStart),
                                    count: bytesRead - lineStart
                                )
                            )
                        }
                    }
                }

                // Stop ripgrep immediately once maxTotalMatches is reached or task was cancelled.
                try? readHandle.close()
                if process.isRunning {
                    process.terminate()
                }
                process.waitUntilExit()
                try Task.checkCancellation()

                return accumulator.buildResult()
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
        var accumulator = RipgrepMatchAccumulator(
            rootURL: rootURL,
            maxTotalMatches: maxTotalMatches
        )
        data.withUnsafeBytes { rawBuffer in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress else { return }
            let total = bytes.count
            var lineStart = 0
            for idx in 0..<total {
                if bytes[idx] == 0x0A {
                    let count = idx - lineStart
                    if count > 0 {
                        accumulator.consumeLine(UnsafeBufferPointer(start: base.advanced(by: lineStart), count: count))
                        if accumulator.shouldStop {
                            return
                        }
                    }
                    lineStart = idx + 1
                }
            }
            if !accumulator.shouldStop && lineStart < total {
                accumulator.consumeLine(UnsafeBufferPointer(start: base.advanced(by: lineStart), count: total - lineStart))
            }
        }
        return accumulator.buildResult()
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

private struct RipgrepMatchAccumulator {
    private static let beginPrefix = Array("{\"type\":\"begin\"".utf8)
    private static let endPrefix = Array("{\"type\":\"end\"".utf8)
    private static let summaryPrefix = Array("{\"type\":\"summary\"".utf8)

    private let rootURL: URL
    private let maxTotalMatches: Int
    private var groupedMatches: [String: [TextSearchMatch]] = [:]
    private var orderedPaths: [String] = []
    private var totalMatches = 0
    private var truncated = false

    var shouldStop: Bool {
        truncated
    }

    init(rootURL: URL, maxTotalMatches: Int) {
        self.rootURL = rootURL
        self.maxTotalMatches = max(1, maxTotalMatches)
    }

    mutating func consumeLine(_ bytes: UnsafeBufferPointer<UInt8>) {
        guard !truncated, let baseAddress = bytes.baseAddress, bytes.count > 2 else { return }

        // Trim optional trailing '\r'
        var count = bytes.count
        if bytes[count - 1] == 0x0D {
            count -= 1
            guard count > 2 else { return }
        }

        // Fast skip for non-match ripgrep JSON events without allocating Foundation objects.
        if Self.hasPrefix(bytes, count: count, prefix: Self.beginPrefix)
            || Self.hasPrefix(bytes, count: count, prefix: Self.endPrefix)
            || Self.hasPrefix(bytes, count: count, prefix: Self.summaryPrefix) {
            return
        }

        let lineData = Data(
            bytesNoCopy: UnsafeMutableRawPointer(mutating: baseAddress),
            count: count,
            deallocator: .none
        )

        guard let raw = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
              (raw["type"] as? String) == "match",
              let payload = raw["data"] as? [String: Any],
              let pathDict = payload["path"] as? [String: Any],
              let relRaw = pathDict["text"] as? String,
              let lineNum = payload["line_number"] as? Int
        else {
            return
        }

        let relPath = relRaw.hasPrefix("./") ? String(relRaw.dropFirst(2)) : relRaw
        let existingMatches = groupedMatches[relPath]
        let fileURL: URL
        if let firstExisting = existingMatches?.first {
            fileURL = firstExisting.fileURL
        } else {
            fileURL = rootURL.appendingPathComponent(relPath, isDirectory: false).standardizedFileURL
        }

        let linesDict = payload["lines"] as? [String: Any]
        let lineText = (linesDict?["text"] as? String) ?? ""
        let submatches = payload["submatches"] as? [[String: Any]]
        let firstCol = ((submatches?.first?["start"] as? Int) ?? 0) + 1

        let match = TextSearchMatch(
            fileURL: fileURL,
            relativePath: relPath,
            lineNumber: lineNum,
            columnNumber: firstCol,
            lineSnippet: lineText
        )

        if existingMatches == nil {
            orderedPaths.append(relPath)
            groupedMatches[relPath] = [match]
        } else {
            groupedMatches[relPath]?.append(match)
        }
        totalMatches += 1

        if totalMatches >= maxTotalMatches {
            truncated = true
        }
    }

    func buildResult() -> GlobalTextSearchResult {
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

    private static func hasPrefix(_ bytes: UnsafeBufferPointer<UInt8>, count: Int, prefix: [UInt8]) -> Bool {
        guard count >= prefix.count else { return false }
        for i in 0..<prefix.count {
            if bytes[i] != prefix[i] { return false }
        }
        return true
    }
}
