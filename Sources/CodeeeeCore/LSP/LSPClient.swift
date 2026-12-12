import Foundation

public struct LSPNotificationMessage: Equatable, Sendable {
    public let method: String
    public let params: JSONValue?

    public init(method: String, params: JSONValue?) {
        self.method = method
        self.params = params
    }
}

public enum LSPClientError: Error, LocalizedError, Equatable {
    case notStarted
    case disconnected
    case invalidResponse(String)
    case serverError(LSPErrorPayload)

    public var errorDescription: String? {
        switch self {
        case .notStarted:
            return "LSP client has not started"
        case .disconnected:
            return "LSP connection closed"
        case .invalidResponse(let details):
            return "Invalid LSP response: \(details)"
        case .serverError(let payload):
            return "LSP error (\(payload.code)): \(payload.message)"
        }
    }

    public var isUnsupportedMethodError: Bool {
        guard case .serverError(let payload) = self else {
            return false
        }
        if payload.code == -32601 {
            return true
        }
        let lower = payload.message.lowercased()
        return lower.contains("unhandled method")
            || lower.contains("method not found")
            || lower.contains("not supported")
    }
}

public actor LSPClient {
    private let transport: LSPTransport
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var nextID: Int = 1
    private var pendingRequests: [Int: CheckedContinuation<Data, Error>] = [:]
    private var cancelledRequestIDs: Set<Int> = []
    private var readLoopTask: Task<Void, Never>?
    private var isStopped = false

    private let onNotification: (@Sendable (LSPNotificationMessage) -> Void)?
    private let workspaceConfigurationProvider: (@Sendable (JSONValue?) -> JSONValue)?

    public init(
        transport: LSPTransport,
        onNotification: (@Sendable (LSPNotificationMessage) -> Void)? = nil,
        workspaceConfigurationProvider: (@Sendable (JSONValue?) -> JSONValue)? = nil
    ) {
        self.transport = transport
        self.onNotification = onNotification
        self.workspaceConfigurationProvider = workspaceConfigurationProvider
    }

    public func start() {
        guard readLoopTask == nil else { return }
        isStopped = false
        let stream = transport.incomingMessages
        readLoopTask = Task { [weak self] in
            for await payload in stream {
                guard let self else { break }
                await self.handleIncomingPayload(payload)
            }
            await self?.handleStreamEnded()
        }
    }

    public func stop() async {
        isStopped = true
        readLoopTask?.cancel()
        readLoopTask = nil
        failAllPending(with: LSPClientError.disconnected)
        await transport.close()
    }

    public func sendNotification<Params: Encodable>(
        method: String,
        params: Params
    ) async throws {
        guard !isStopped else { throw LSPClientError.disconnected }
        let body = try encoder.encode(LSPNotificationEnvelope(method: method, params: params))
        try await transport.send(body)
    }

    /// Sends an LSP request and automatically issues `$/cancelRequest` if the caller's Swift Task is cancelled.
    public func sendRequest<Params: Encodable, Response: Decodable & Sendable>(
        method: String,
        params: Params,
        responseType: Response.Type = Response.self
    ) async throws -> Response {
        let requestID = allocateRequestID()

        let resultData: Data = try await withTaskCancellationHandler {
            try await performRequest(id: requestID, method: method, params: params)
        } onCancel: {
            Task {
                await self.cancelRequest(id: requestID)
            }
        }

        if Response.self == JSONValue.self {
            let value = (try? decoder.decode(JSONValue.self, from: resultData)) ?? .null
            return value as! Response
        }
        if Response.self == Optional<String>.self {
            if let str = try? decoder.decode(Optional<String>.self, from: resultData) {
                return str as! Response
            }
        }
        return try decoder.decode(Response.self, from: resultData)
    }

    /// Explicitly cancels an in-flight request by ID, sending `$/cancelRequest` and discarding late replies.
    public func cancelRequest(id: Int) async {
        cancelledRequestIDs.insert(id)
        if let continuation = pendingRequests.removeValue(forKey: id) {
            continuation.resume(throwing: CancellationError())
        }
        try? await sendNotification(method: "$/cancelRequest", params: LSPCancelParams(id: id))
    }

    public func pendingRequestCount() -> Int {
        pendingRequests.count
    }

    private func allocateRequestID() -> Int {
        let id = nextID
        nextID += 1
        return id
    }

    private func performRequest<Params: Encodable>(
        id: Int,
        method: String,
        params: Params
    ) async throws -> Data {
        guard !isStopped else { throw LSPClientError.disconnected }
        if Task.isCancelled || cancelledRequestIDs.contains(id) {
            cancelledRequestIDs.remove(id)
            throw CancellationError()
        }

        let body = try encoder.encode(LSPRequestEnvelope(id: id, method: method, params: params))

        return try await withCheckedThrowingContinuation { continuation in
            if Task.isCancelled || cancelledRequestIDs.contains(id) || isStopped {
                cancelledRequestIDs.remove(id)
                continuation.resume(throwing: isStopped ? LSPClientError.disconnected : CancellationError())
                return
            }

            pendingRequests[id] = continuation
            Task {
                do {
                    try await self.transport.send(body)
                } catch {
                    self.failPendingRequest(id: id, error: error)
                }
            }
        }
    }

    private func failPendingRequest(id: Int, error: Error) {
        if let continuation = pendingRequests.removeValue(forKey: id) {
            continuation.resume(throwing: error)
        }
    }

    private func handleIncomingPayload(_ payload: Data) async {
        guard let envelope = try? decoder.decode(IncomingMessage.self, from: payload) else {
            return
        }

        // 1. Response to a client request
        if let id = envelope.id, envelope.method == nil {
            guard case .int(let intID) = id else { return }

            if cancelledRequestIDs.remove(intID) != nil {
                // Request was cancelled earlier; drop stale result.
                pendingRequests.removeValue(forKey: intID)
                return
            }

            guard let continuation = pendingRequests.removeValue(forKey: intID) else {
                return
            }

            if let errorPayload = envelope.error {
                continuation.resume(throwing: LSPClientError.serverError(errorPayload))
                return
            }

            let resultValue = envelope.result ?? .null
            if let encodedResult = try? encoder.encode(resultValue) {
                continuation.resume(returning: encodedResult)
            } else {
                continuation.resume(throwing: LSPClientError.invalidResponse("Failed to re-encode result"))
            }
            return
        }

        // 2. Server-to-client request (must respond so JDT LS does not block)
        if let id = envelope.id, let method = envelope.method {
            await handleServerRequest(id: id, method: method, params: envelope.params)
            return
        }

        // 3. Notification from server
        if let method = envelope.method {
            onNotification?(LSPNotificationMessage(method: method, params: envelope.params))
        }
    }

    private func handleServerRequest(id: LSPRequestID, method: String, params: JSONValue?) async {
        let result: JSONValue
        switch method {
        case "workspace/configuration":
            if let workspaceConfigurationProvider {
                result = workspaceConfigurationProvider(params)
            } else {
                let count = params?["items"]?.arrayValue?.count ?? 0
                result = .array(Array(repeating: .null, count: count))
            }
        case "window/workDoneProgress/create", "client/registerCapability", "client/unregisterCapability":
            result = .null
        default:
            result = .null
        }

        struct ResponseEnvelope: Encodable {
            let jsonrpc = "2.0"
            let id: LSPRequestID
            let result: JSONValue
        }
        if let data = try? encoder.encode(ResponseEnvelope(id: id, result: result)) {
            try? await transport.send(data)
        }
    }

    private func handleStreamEnded() {
        isStopped = true
        failAllPending(with: LSPClientError.disconnected)
    }

    private func failAllPending(with error: Error) {
        let pending = pendingRequests
        pendingRequests.removeAll()
        cancelledRequestIDs.removeAll()
        for (_, continuation) in pending {
            continuation.resume(throwing: error)
        }
    }
}

private struct IncomingMessage: Decodable {
    let id: LSPRequestID?
    let method: String?
    let params: JSONValue?
    let result: JSONValue?
    let error: LSPErrorPayload?
}

private struct LSPNotificationEnvelope<P: Encodable>: Encodable {
    let jsonrpc = "2.0"
    let method: String
    let params: P
}

private struct LSPRequestEnvelope<P: Encodable>: Encodable {
    let jsonrpc = "2.0"
    let id: Int
    let method: String
    let params: P
}
