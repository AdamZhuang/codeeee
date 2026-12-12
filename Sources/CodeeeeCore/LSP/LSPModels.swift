import Foundation

public enum LSPRequestID: Hashable, Sendable, Codable {
    case int(Int)
    case string(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self = .int(intVal)
        } else if let strVal = try? container.decode(String.self) {
            self = .string(strVal)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "LSP request id must be Int or String"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        }
    }
}

public struct LSPErrorPayload: Codable, Equatable, Sendable, Error {
    public let code: Int
    public let message: String
    public let data: JSONValue?

    public init(code: Int, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}

public struct LSPPosition: Codable, Equatable, Hashable, Sendable {
    /// 0-based line index per LSP specification.
    public let line: Int
    /// 0-based UTF-16 character offset per LSP specification.
    public let character: Int

    public init(line: Int, character: Int) {
        self.line = max(0, line)
        self.character = max(0, character)
    }

    public static func fromOneBased(line: Int, column: Int) -> LSPPosition {
        LSPPosition(line: max(0, line - 1), character: max(0, column - 1))
    }

    public var oneBasedLine: Int { line + 1 }
    public var oneBasedColumn: Int { character + 1 }
}

public struct LSPRange: Codable, Equatable, Hashable, Sendable {
    public let start: LSPPosition
    public let end: LSPPosition

    public init(start: LSPPosition, end: LSPPosition) {
        self.start = start
        self.end = end
    }

    public func contains(oneBasedLine line: Int, column: Int, inclusiveEnd: Bool = true) -> Bool {
        let pos = LSPPosition.fromOneBased(line: line, column: column)
        if pos.line < start.line || pos.line > end.line {
            return false
        }
        if pos.line == start.line && pos.character < start.character {
            return false
        }
        if pos.line == end.line {
            return inclusiveEnd ? pos.character <= end.character : pos.character < end.character
        }
        return true
    }
}

public struct LSPLocation: Codable, Equatable, Hashable, Sendable {
    public let uri: String
    public let range: LSPRange

    public init(uri: String, range: LSPRange) {
        self.uri = uri
        self.range = range
    }

    public static func isEquivalentURI(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs {
            return true
        }
        guard let lhsURL = URL(string: lhs),
              let rhsURL = URL(string: rhs),
              lhsURL.isFileURL,
              rhsURL.isFileURL
        else {
            return false
        }
        return canonicalFilePath(lhsURL) == canonicalFilePath(rhsURL)
    }

    private static func canonicalFilePath(_ url: URL) -> String {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
        #if os(macOS)
        if resolved == "/private/tmp" || resolved.hasPrefix("/private/tmp/") {
            return String(resolved.dropFirst("/private".count))
        }
        if resolved == "/private/var" || resolved.hasPrefix("/private/var/") {
            return String(resolved.dropFirst("/private".count))
        }
        #endif
        return resolved
    }

    public func matchesClick(uri clickedURI: String, oneBasedLine line: Int, column: Int) -> Bool {
        Self.isEquivalentURI(uri, clickedURI) && range.contains(oneBasedLine: line, column: column)
    }
}

public struct LSPLocationLink: Codable, Equatable, Hashable, Sendable {
    public let originSelectionRange: LSPRange?
    public let targetUri: String
    public let targetRange: LSPRange
    public let targetSelectionRange: LSPRange?

    public init(
        originSelectionRange: LSPRange? = nil,
        targetUri: String,
        targetRange: LSPRange,
        targetSelectionRange: LSPRange? = nil
    ) {
        self.originSelectionRange = originSelectionRange
        self.targetUri = targetUri
        self.targetRange = targetRange
        self.targetSelectionRange = targetSelectionRange
    }

    public func asLocation() -> LSPLocation {
        LSPLocation(uri: targetUri, range: targetSelectionRange ?? targetRange)
    }
}

/// Normalizes `Location | Location[] | LocationLink[] | null` returned by `textDocument/definition`.
public struct LSPDefinitionResult: Equatable, Sendable, Decodable {
    public let locations: [LSPLocation]

    public init(locations: [LSPLocation]) {
        self.locations = locations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self.locations = []
            return
        }
        if let single = try? container.decode(LSPLocation.self) {
            self.locations = [single]
            return
        }
        if let links = try? container.decode([LSPLocationLink].self) {
            self.locations = links.map { $0.asLocation() }
            return
        }
        if let array = try? container.decode([LSPLocation].self) {
            self.locations = array
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected Location, [Location], [LocationLink], or null"
        )
    }
}

public struct LSPTextDocumentIdentifier: Codable, Equatable, Sendable {
    public let uri: String
    public init(uri: String) { self.uri = uri }
}

public struct LSPTextDocumentItem: Codable, Equatable, Sendable {
    public let uri: String
    public let languageId: String
    public let version: Int
    public let text: String

    public init(uri: String, languageId: String, version: Int, text: String) {
        self.uri = uri
        self.languageId = languageId
        self.version = version
        self.text = text
    }
}

public struct LSPDidOpenTextDocumentParams: Codable, Equatable, Sendable {
    public let textDocument: LSPTextDocumentItem
    public init(textDocument: LSPTextDocumentItem) { self.textDocument = textDocument }
}

public struct LSPDidCloseTextDocumentParams: Codable, Equatable, Sendable {
    public let textDocument: LSPTextDocumentIdentifier
    public init(textDocument: LSPTextDocumentIdentifier) { self.textDocument = textDocument }
}

public struct LSPTextDocumentPositionParams: Codable, Equatable, Sendable {
    public let textDocument: LSPTextDocumentIdentifier
    public let position: LSPPosition

    public init(textDocument: LSPTextDocumentIdentifier, position: LSPPosition) {
        self.textDocument = textDocument
        self.position = position
    }
}

public struct LSPCancelParams: Codable, Equatable, Sendable {
    public let id: LSPRequestID
    public init(id: Int) { self.id = .int(id) }
    public init(id: LSPRequestID) { self.id = id }
}

public struct LSPEmptyParams: Codable, Equatable, Sendable {
    public init() {}
}

public struct LSPDidChangeConfigurationParams: Codable, Equatable, Sendable {
    public let settings: JSONValue

    public init(settings: JSONValue) {
        self.settings = settings
    }
}

public struct JDTLSClassFileContentsParams: Codable, Equatable, Sendable {
    public let uri: String
    public init(uri: String) { self.uri = uri }
}

public struct LSPWorkspaceFolder: Codable, Equatable, Sendable {
    public let uri: String
    public let name: String

    public init(uri: String, name: String) {
        self.uri = uri
        self.name = name
    }
}

public struct JDTLSInitializeParams: Encodable, Sendable {
    public let processId: Int
    public let rootUri: String
    public let workspaceFolders: [LSPWorkspaceFolder]
    public let capabilities: JSONValue
    public let initializationOptions: JSONValue

    public init(processId: Int, rootURL: URL) {
        let standardized = rootURL.standardizedFileURL
        let rootURI = standardized.absoluteString
        let name = standardized.lastPathComponent.isEmpty ? "project" : standardized.lastPathComponent

        self.processId = processId
        self.rootUri = rootURI
        self.workspaceFolders = [LSPWorkspaceFolder(uri: rootURI, name: name)]
        self.capabilities = .object([
            "workspace": .object([
                "workspaceFolders": .bool(true),
                "configuration": .bool(true),
                "symbol": .object([
                    "dynamicRegistration": .bool(false)
                ])
            ]),
            "window": .object([
                "workDoneProgress": .bool(true)
            ]),
            "textDocument": .object([
                "synchronization": .object([
                    "dynamicRegistration": .bool(false),
                    "didSave": .bool(false)
                ]),
                "definition": .object([
                    "linkSupport": .bool(true)
                ]),
                "implementation": .object([
                    "linkSupport": .bool(true)
                ]),
                "typeHierarchy": .object([
                    "dynamicRegistration": .bool(false)
                ]),
                "references": .object([
                    "dynamicRegistration": .bool(false)
                ]),
                "documentSymbol": .object([
                    "hierarchicalDocumentSymbolSupport": .bool(true)
                ])
            ])
        ])
        self.initializationOptions = .object([
            "extendedClientCapabilities": .object([
                "classFileContentsSupport": .bool(true),
                "overrideMethodsPromptSupport": .bool(false),
                "hashCodeEqualsPromptSupport": .bool(false),
                "advancedOrganizeImportsSupport": .bool(false),
                "generateToStringPromptSupport": .bool(false),
                "advancedGenerateAccessorsSupport": .bool(false)
            ]),
            "settings": .object([
                "java": .object([
                    "autobuild": .object(["enabled": .bool(false)]),
                    "import": .object([
                        "gradle": .object(["enabled": .bool(true)]),
                        "maven": .object(["enabled": .bool(true)])
                    ]),
                    "contentProvider": .object([
                        "preferred": .string("fernflower")
                    ])
                ])
            ])
        ])
    }
}

public enum JDTLSProgressUpdate: Equatable, Sendable {
    case languageStatus(type: String, message: String)
    case workDoneBegin(token: String, title: String, message: String?, percentage: Int?)
    case workDoneReport(token: String, message: String?, percentage: Int?)
    case workDoneEnd(token: String, message: String?)

    public static func parse(method: String, params: JSONValue?) -> JDTLSProgressUpdate? {
        guard let params else { return nil }
        switch method {
        case "language/status":
            let type = params["type"]?.stringValue ?? "Message"
            let message = params["message"]?.stringValue ?? ""
            return .languageStatus(type: type, message: message)
        case "$/progress":
            let token: String
            if let str = params["token"]?.stringValue {
                token = str
            } else if let num = params["token"]?.intValue {
                token = "\(num)"
            } else {
                token = "default"
            }
            guard let value = params["value"],
                  let kind = value["kind"]?.stringValue
            else {
                return nil
            }
            switch kind {
            case "begin":
                return .workDoneBegin(
                    token: token,
                    title: value["title"]?.stringValue ?? "Indexing",
                    message: value["message"]?.stringValue,
                    percentage: value["percentage"]?.intValue
                )
            case "report":
                return .workDoneReport(
                    token: token,
                    message: value["message"]?.stringValue,
                    percentage: value["percentage"]?.intValue
                )
            case "end":
                return .workDoneEnd(
                    token: token,
                    message: value["message"]?.stringValue
                )
            default:
                return nil
            }
        default:
            return nil
        }
    }
}

public struct LSPReferenceContext: Codable, Equatable, Sendable {
    public let includeDeclaration: Bool

    public init(includeDeclaration: Bool = false) {
        self.includeDeclaration = includeDeclaration
    }
}

public struct LSPReferenceParams: Codable, Equatable, Sendable {
    public let textDocument: LSPTextDocumentIdentifier
    public let position: LSPPosition
    public let context: LSPReferenceContext

    public init(
        textDocument: LSPTextDocumentIdentifier,
        position: LSPPosition,
        context: LSPReferenceContext = LSPReferenceContext(includeDeclaration: false)
    ) {
        self.textDocument = textDocument
        self.position = position
        self.context = context
    }
}

public struct LSPTypeHierarchyItem: Codable, Equatable, Hashable, Sendable {
    public let name: String
    public let kind: Int
    public let detail: String?
    public let uri: String
    public let range: LSPRange
    public let selectionRange: LSPRange
    public let data: JSONValue?

    public init(
        name: String,
        kind: Int,
        detail: String? = nil,
        uri: String,
        range: LSPRange,
        selectionRange: LSPRange,
        data: JSONValue? = nil
    ) {
        self.name = name
        self.kind = kind
        self.detail = detail
        self.uri = uri
        self.range = range
        self.selectionRange = selectionRange
        self.data = data
    }
}

public struct LSPTypeHierarchySupertypesParams: Codable, Equatable, Sendable {
    public let item: LSPTypeHierarchyItem

    public init(item: LSPTypeHierarchyItem) {
        self.item = item
    }
}

public struct LSPDocumentSymbolParams: Codable, Equatable, Sendable {
    public let textDocument: LSPTextDocumentIdentifier

    public init(textDocument: LSPTextDocumentIdentifier) {
        self.textDocument = textDocument
    }
}

public struct LSPDocumentSymbol: Codable, Equatable, Sendable {
    public let name: String
    public let detail: String?
    public let kind: Int
    public let range: LSPRange
    public let selectionRange: LSPRange
    public let children: [LSPDocumentSymbol]?

    public init(
        name: String,
        detail: String? = nil,
        kind: Int,
        range: LSPRange,
        selectionRange: LSPRange,
        children: [LSPDocumentSymbol]? = nil
    ) {
        self.name = name
        self.detail = detail
        self.kind = kind
        self.range = range
        self.selectionRange = selectionRange
        self.children = children
    }
}

public struct LSPSymbolInformation: Codable, Equatable, Sendable {
    public let name: String
    public let kind: Int
    public let containerName: String?
    public let location: LSPLocation

    public init(
        name: String,
        kind: Int,
        containerName: String? = nil,
        location: LSPLocation
    ) {
        self.name = name
        self.kind = kind
        self.containerName = containerName
        self.location = location
    }

    public func asDocumentSymbol() -> LSPDocumentSymbol {
        LSPDocumentSymbol(
            name: name,
            detail: containerName,
            kind: kind,
            range: location.range,
            selectionRange: location.range,
            children: nil
        )
    }
}

public struct LSPDocumentSymbolResult: Equatable, Sendable, Decodable {
    public let symbols: [LSPDocumentSymbol]

    public init(symbols: [LSPDocumentSymbol]) {
        self.symbols = symbols
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self.symbols = []
            return
        }
        if let hierarchical = try? container.decode([LSPDocumentSymbol].self) {
            self.symbols = hierarchical
            return
        }
        if let flat = try? container.decode([LSPSymbolInformation].self) {
            self.symbols = flat.map { $0.asDocumentSymbol() }
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected [DocumentSymbol], [SymbolInformation], or null"
        )
    }
}

public struct LSPWorkspaceSymbolParams: Codable, Equatable, Sendable {
    public let query: String

    public init(query: String) {
        self.query = query
    }
}

public struct LSPWorkspaceSymbolLocation: Decodable, Equatable, Sendable {
    public let uri: String
    public let range: LSPRange?
}

public struct LSPWorkspaceSymbolEntry: Decodable, Equatable, Sendable {
    public let name: String
    public let kind: Int
    public let containerName: String?
    public let location: LSPWorkspaceSymbolLocation
}

public struct WorkspaceSymbolItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: Int
    public let containerName: String?
    public let location: LSPLocation
    public let isDependency: Bool
    public let displayPath: String

    public init(
        name: String,
        kind: Int,
        containerName: String?,
        location: LSPLocation,
        isDependency: Bool,
        displayPath: String
    ) {
        self.id = "\(location.uri)#\(name)#\(location.range.start.line):\(location.range.start.character)"
        self.name = name
        self.kind = kind
        self.containerName = containerName
        self.location = location
        self.isDependency = isDependency
        self.displayPath = displayPath
    }

    public var kindLabel: String {
        switch kind {
        case 2: return "Module"
        case 3: return "Namespace"
        case 4: return "Package"
        case 5: return "Class"
        case 6: return "Method"
        case 7: return "Property"
        case 8: return "Field"
        case 9: return "Constructor"
        case 10: return "Enum"
        case 11: return "Interface"
        case 12: return "Function"
        case 13: return "Variable"
        case 14: return "Constant"
        case 22: return "EnumMember"
        case 23: return "Struct"
        case 26: return "TypeParam"
        default: return "Symbol"
        }
    }
}

public struct GenericLSPInitializeParams: Encodable, Sendable {
    public let processId: Int
    public let rootUri: String
    public let workspaceFolders: [LSPWorkspaceFolder]
    public let capabilities: JSONValue
    public let initializationOptions: JSONValue?

    public init(
        processId: Int,
        rootURL: URL,
        initializationOptions: JSONValue? = nil
    ) {
        let standardized = rootURL.standardizedFileURL
        let rootURI = standardized.absoluteString
        let name = standardized.lastPathComponent.isEmpty ? "project" : standardized.lastPathComponent

        self.processId = processId
        self.rootUri = rootURI
        self.workspaceFolders = [LSPWorkspaceFolder(uri: rootURI, name: name)]
        self.capabilities = .object([
            "workspace": .object([
                "workspaceFolders": .bool(true),
                "configuration": .bool(true),
                "symbol": .object([
                    "dynamicRegistration": .bool(false)
                ])
            ]),
            "window": .object([
                "workDoneProgress": .bool(true)
            ]),
            "textDocument": .object([
                "synchronization": .object([
                    "dynamicRegistration": .bool(false),
                    "didSave": .bool(false)
                ]),
                "definition": .object([
                    "linkSupport": .bool(true)
                ]),
                "implementation": .object([
                    "linkSupport": .bool(true)
                ]),
                "typeHierarchy": .object([
                    "dynamicRegistration": .bool(false)
                ]),
                "references": .object([
                    "dynamicRegistration": .bool(false)
                ]),
                "documentSymbol": .object([
                    "hierarchicalDocumentSymbolSupport": .bool(true)
                ])
            ])
        ])
        self.initializationOptions = initializationOptions
    }
}
