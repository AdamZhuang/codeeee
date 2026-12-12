import Foundation

public enum LSPFramingError: Error, Equatable, LocalizedError {
    case missingContentLength
    case invalidContentLength(String)

    public var errorDescription: String? {
        switch self {
        case .missingContentLength:
            return "LSP header missing Content-Length"
        case .invalidContentLength(let raw):
            return "Invalid LSP Content-Length header: \(raw)"
        }
    }
}

public enum LSPMessageEncoder {
    public static func encode(_ body: Data) -> Data {
        let header = "Content-Length: \(body.count)\r\n\r\n"
        var framed = Data(header.utf8)
        framed.append(body)
        return framed
    }
}

/// Incremental stdio `Content-Length` frame decoder for LSP JSON-RPC 2.0 streams.
public struct LSPMessageBuffer: Sendable {
    private var buffer = Data()
    private static let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n

    public init() {}

    public mutating func append(_ chunk: Data) throws -> [Data] {
        if !chunk.isEmpty {
            buffer.append(chunk)
        }

        var messages: [Data] = []
        while let delimiterRange = buffer.range(of: Self.headerDelimiter) {
            let headerData = buffer.subdata(in: buffer.startIndex..<delimiterRange.lowerBound)
            let headerString = String(decoding: headerData, as: UTF8.self)
            let contentLength = try parseContentLength(from: headerString)

            let bodyStart = delimiterRange.upperBound
            let availableBytes = buffer.distance(from: bodyStart, to: buffer.endIndex)
            guard availableBytes >= contentLength else {
                break
            }

            let bodyEnd = buffer.index(bodyStart, offsetBy: contentLength)
            let payload = buffer.subdata(in: bodyStart..<bodyEnd)
            messages.append(payload)

            buffer.removeSubrange(buffer.startIndex..<bodyEnd)
        }
        return messages
    }

    private func parseContentLength(from header: String) throws -> Int {
        let lines = header.components(separatedBy: "\r\n")
        for line in lines {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            if name == "content-length" {
                let rawValue = parts[1].trimmingCharacters(in: .whitespaces)
                guard let length = Int(rawValue), length >= 0 else {
                    throw LSPFramingError.invalidContentLength(rawValue)
                }
                return length
            }
        }
        throw LSPFramingError.missingContentLength
    }
}
