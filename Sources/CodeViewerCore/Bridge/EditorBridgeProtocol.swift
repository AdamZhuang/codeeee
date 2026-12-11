import Foundation

public struct EditorOpenDocumentPayload: Codable, Equatable, Sendable {
    public let uri: String
    public let content: String
    public let language: String
    public let line: Int
    public let column: Int
    public let scrollTop: Double?
    public let readOnly: Bool

    public init(
        uri: String,
        content: String,
        language: String,
        line: Int = 1,
        column: Int = 1,
        scrollTop: Double? = nil,
        readOnly: Bool = true
    ) {
        self.uri = uri
        self.content = content
        self.language = language
        self.line = max(1, line)
        self.column = max(1, column)
        self.scrollTop = scrollTop
        self.readOnly = readOnly
    }
}

public struct EditorRevealLocationPayload: Codable, Equatable, Sendable {
    public let line: Int
    public let column: Int
    public let endLine: Int?
    public let endColumn: Int?
    public let highlight: Bool

    public init(
        line: Int,
        column: Int = 1,
        endLine: Int? = nil,
        endColumn: Int? = nil,
        highlight: Bool = true
    ) {
        self.line = max(1, line)
        self.column = max(1, column)
        self.endLine = endLine.map { max(1, $0) }
        self.endColumn = endColumn.map { max(1, $0) }
        self.highlight = highlight
    }
}

public enum EditorBridgeCommand: Equatable, Sendable {
    case openDocument(EditorOpenDocumentPayload)
    case revealLocation(EditorRevealLocationPayload)
    case triggerFind
    case findNext
    case findPrevious
    case setTheme(MonacoThemeDefinition)
    case pulseClick(line: Int, column: Int)
    case clearDocument
    case focus

    private struct Envelope<Payload: Encodable>: Encodable {
        let command: String
        let payload: Payload
    }

    private struct EmptyPayload: Encodable {}
    private struct PulsePayload: Encodable {
        let line: Int
        let column: Int
    }

    public func javaScriptInvocation() throws -> String {
        let encoder = JSONEncoder()
        let data: Data

        switch self {
        case .openDocument(let payload):
            data = try encoder.encode(Envelope(command: "openDocument", payload: payload))
        case .revealLocation(let payload):
            data = try encoder.encode(Envelope(command: "revealLocation", payload: payload))
        case .triggerFind:
            data = try encoder.encode(Envelope(command: "triggerFind", payload: EmptyPayload()))
        case .findNext:
            data = try encoder.encode(Envelope(command: "findNext", payload: EmptyPayload()))
        case .findPrevious:
            data = try encoder.encode(Envelope(command: "findPrevious", payload: EmptyPayload()))
        case .setTheme(let definition):
            data = try encoder.encode(Envelope(command: "setTheme", payload: definition))
        case .pulseClick(let line, let column):
            data = try encoder.encode(Envelope(command: "pulseClick", payload: PulsePayload(line: line, column: column)))
        case .clearDocument:
            data = try encoder.encode(Envelope(command: "clearDocument", payload: EmptyPayload()))
        case .focus:
            data = try encoder.encode(Envelope(command: "focus", payload: EmptyPayload()))
        }

        let json = String(decoding: data, as: UTF8.self)
        return "window.codeViewerBridge && window.codeViewerBridge.dispatch(\(json));"
    }
}

public struct EditorCursorEvent: Codable, Equatable, Sendable {
    public let uri: String
    public let line: Int
    public let column: Int
    public let pixelX: Double
    public let pixelY: Double
    public let lineHeight: Double

    public init(
        uri: String,
        line: Int,
        column: Int,
        pixelX: Double,
        pixelY: Double,
        lineHeight: Double
    ) {
        self.uri = uri
        self.line = line
        self.column = column
        self.pixelX = pixelX
        self.pixelY = pixelY
        self.lineHeight = lineHeight
    }
}

public struct EditorClickEvent: Codable, Equatable, Sendable {
    public let uri: String
    public let line: Int
    public let column: Int
    public let pixelX: Double
    public let pixelY: Double
    public let lineHeight: Double
    public let metaKey: Bool
    public let altKey: Bool
    public let shiftKey: Bool
    public let ctrlKey: Bool
    public let wordAtPosition: String?

    public init(
        uri: String,
        line: Int,
        column: Int,
        pixelX: Double,
        pixelY: Double,
        lineHeight: Double,
        metaKey: Bool = false,
        altKey: Bool = false,
        shiftKey: Bool = false,
        ctrlKey: Bool = false,
        wordAtPosition: String? = nil
    ) {
        self.uri = uri
        self.line = line
        self.column = column
        self.pixelX = pixelX
        self.pixelY = pixelY
        self.lineHeight = lineHeight
        self.metaKey = metaKey
        self.altKey = altKey
        self.shiftKey = shiftKey
        self.ctrlKey = ctrlKey
        self.wordAtPosition = wordAtPosition
    }
}

public struct EditorScrollEvent: Codable, Equatable, Sendable {
    public let uri: String
    public let scrollTop: Double
    public let scrollLeft: Double

    public init(uri: String, scrollTop: Double, scrollLeft: Double) {
        self.uri = uri
        self.scrollTop = scrollTop
        self.scrollLeft = scrollLeft
    }
}

public struct EditorShortcutActionEvent: Codable, Equatable, Sendable {
    public let action: String
    public let uri: String?
    public let line: Int?
    public let column: Int?
    public let pixelX: Double?
    public let pixelY: Double?
    public let lineHeight: Double?
    public let wordAtPosition: String?

    public init(
        action: String,
        uri: String? = nil,
        line: Int? = nil,
        column: Int? = nil,
        pixelX: Double? = nil,
        pixelY: Double? = nil,
        lineHeight: Double? = nil,
        wordAtPosition: String? = nil
    ) {
        self.action = action
        self.uri = uri
        self.line = line
        self.column = column
        self.pixelX = pixelX
        self.pixelY = pixelY
        self.lineHeight = lineHeight
        self.wordAtPosition = wordAtPosition
    }
}

public struct EditorHoverEvent: Codable, Equatable, Sendable {
    public let uri: String
    public let active: Bool
    public let line: Int?
    public let column: Int?
    public let wordAtPosition: String?

    public init(
        uri: String,
        active: Bool,
        line: Int? = nil,
        column: Int? = nil,
        wordAtPosition: String? = nil
    ) {
        self.uri = uri
        self.active = active
        self.line = line
        self.column = column
        self.wordAtPosition = wordAtPosition
    }
}

public enum EditorBridgeEvent: Equatable, Sendable {
    case ready
    case cursorChanged(EditorCursorEvent)
    case clicked(EditorClickEvent)
    case cmdHoverChanged(EditorHoverEvent)
    case scrollChanged(EditorScrollEvent)
    case shortcutAction(EditorShortcutActionEvent)
    case error(String)
}

public enum EditorBridgeParseError: Error, Equatable {
    case invalidMessageFormat
    case unknownEventType(String)
}

public enum EditorBridgeEventParser {
    private struct RawEventHeader: Decodable {
        let type: String
    }

    private struct RawEnvelope<Payload: Decodable>: Decodable {
        let type: String
        let payload: Payload
    }

    private struct ErrorPayload: Decodable {
        let message: String
    }

    public static func parse(messageBody: Any) throws -> EditorBridgeEvent {
        let jsonData: Data
        if let jsonString = messageBody as? String {
            guard let data = jsonString.data(using: .utf8) else {
                throw EditorBridgeParseError.invalidMessageFormat
            }
            jsonData = data
        } else if let data = messageBody as? Data {
            jsonData = data
        } else if JSONSerialization.isValidJSONObject(messageBody) {
            jsonData = try JSONSerialization.data(withJSONObject: messageBody)
        } else {
            throw EditorBridgeParseError.invalidMessageFormat
        }

        let decoder = JSONDecoder()
        let header = try decoder.decode(RawEventHeader.self, from: jsonData)

        switch header.type {
        case "ready":
            return .ready
        case "cursorChanged":
            let envelope = try decoder.decode(RawEnvelope<EditorCursorEvent>.self, from: jsonData)
            return .cursorChanged(envelope.payload)
        case "clicked":
            let envelope = try decoder.decode(RawEnvelope<EditorClickEvent>.self, from: jsonData)
            return .clicked(envelope.payload)
        case "cmdHoverChanged":
            let envelope = try decoder.decode(RawEnvelope<EditorHoverEvent>.self, from: jsonData)
            return .cmdHoverChanged(envelope.payload)
        case "scrollChanged":
            let envelope = try decoder.decode(RawEnvelope<EditorScrollEvent>.self, from: jsonData)
            return .scrollChanged(envelope.payload)
        case "shortcutAction":
            let envelope = try decoder.decode(RawEnvelope<EditorShortcutActionEvent>.self, from: jsonData)
            return .shortcutAction(envelope.payload)
        case "error":
            let envelope = try decoder.decode(RawEnvelope<ErrorPayload>.self, from: jsonData)
            return .error(envelope.payload.message)
        default:
            throw EditorBridgeParseError.unknownEventType(header.type)
        }
    }
}
