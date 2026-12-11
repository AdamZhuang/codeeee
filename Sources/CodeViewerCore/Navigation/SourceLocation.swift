import Foundation

public struct SourceLocation: Codable, Equatable, Hashable, Sendable {
    public let uri: String
    public let filePath: String?
    public let displayName: String
    public var line: Int
    public var column: Int
    public var scrollTop: Double

    public init(
        uri: String,
        filePath: String? = nil,
        displayName: String,
        line: Int = 1,
        column: Int = 1,
        scrollTop: Double = 0
    ) {
        self.uri = uri
        self.filePath = filePath
        self.displayName = displayName
        self.line = max(1, line)
        self.column = max(1, column)
        self.scrollTop = max(0, scrollTop)
    }

    public static func file(
        _ url: URL,
        line: Int = 1,
        column: Int = 1,
        scrollTop: Double = 0
    ) -> SourceLocation {
        let standardized = url.standardizedFileURL
        return SourceLocation(
            uri: standardized.absoluteString,
            filePath: standardized.path,
            displayName: standardized.lastPathComponent,
            line: line,
            column: column,
            scrollTop: scrollTop
        )
    }

    public func isSameSpot(as other: SourceLocation) -> Bool {
        uri == other.uri && line == other.line && column == other.column
    }
}
