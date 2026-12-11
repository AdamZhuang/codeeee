import Foundation

public enum JDTLSServiceStatus: Equatable, Sendable {
    case stopped
    case starting
    case indexing(message: String, percentage: Int?)
    case ready
    case unavailable(String)
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isIndexingOrStarting: Bool {
        switch self {
        case .starting, .indexing:
            return true
        default:
            return false
        }
    }

    public var displayText: String {
        switch self {
        case .stopped:
            return "JDT LS: Off"
        case .starting:
            return "JDT LS: Starting…"
        case .indexing(let message, let percentage):
            if let percentage {
                return "JDT LS: \(message) (\(percentage)%)"
            }
            return "JDT LS: \(message)"
        case .ready:
            return "JDT LS: Ready"
        case .unavailable(let reason):
            return "JDT LS: Unavailable (\(reason))"
        case .failed(let reason):
            return "JDT LS: Error (\(reason))"
        }
    }
}

public protocol JDTLSClientProtocol: Sendable {
    func start(projectRootURL: URL) async
    func shutdown() async
    func didOpenDocument(uri: String, languageID: String, text: String) async
    func didCloseDocument(uri: String) async
    func definition(uri: String, line: Int, column: Int) async throws -> [LSPLocation]
    func classFileContents(uri: String) async throws -> String?
    func cancelActiveDefinitionRequest() async
}

public actor JDTLSService: JDTLSClientProtocol {
    private let workspaceCache: JDTLSWorkspaceCache
    private let runtimeLocator: JDTLSRuntimeLocator
    private let onStatusChange: @Sendable (JDTLSServiceStatus) -> Void
    private let onLogLine: (@Sendable (String) -> Void)?

    private var client: LSPClient?
    private var openedURIs: Set<String> = []
    private var activeDefinitionTask: Task<[LSPLocation], Error>?
    private var definitionGeneration: Int = 0
    private var isInitialized = false
    private var activeProgressTitles: [String: String] = [:]

    public init(
        workspaceCache: JDTLSWorkspaceCache = JDTLSWorkspaceCache(),
        runtimeLocator: JDTLSRuntimeLocator = JDTLSRuntimeLocator(),
        onStatusChange: @escaping @Sendable (JDTLSServiceStatus) -> Void,
        onLogLine: (@Sendable (String) -> Void)? = nil
    ) {
        self.workspaceCache = workspaceCache
        self.runtimeLocator = runtimeLocator
        self.onStatusChange = onStatusChange
        self.onLogLine = onLogLine
    }

    public func start(projectRootURL: URL) async {
        await shutdown()
        onStatusChange(.starting)

        let runtime: JDTLSRuntimeConfiguration
        do {
            runtime = try runtimeLocator.locate()
        } catch {
            onStatusChange(.unavailable(error.localizedDescription))
            return
        }

        let workspaceDataURL: URL
        do {
            workspaceDataURL = try workspaceCache.ensureWorkspaceDirectory(for: projectRootURL)
        } catch {
            onStatusChange(.failed(error.localizedDescription))
            return
        }

        let transport: StdioProcessLSPTransport
        do {
            transport = try StdioProcessLSPTransport(
                executableURL: runtime.javaExecutableURL,
                arguments: runtime.launchArguments(workspaceDataURL: workspaceDataURL),
                workingDirectoryURL: projectRootURL,
                onStderrLine: onLogLine
            )
        } catch {
            onStatusChange(.failed(error.localizedDescription))
            return
        }

        let lspClient = LSPClient(transport: transport) { [weak self] notification in
            Task {
                await self?.handleNotification(notification)
            }
        }
        self.client = lspClient
        await lspClient.start()

        do {
            let initParams = JDTLSInitializeParams(
                processId: Int(ProcessInfo.processInfo.processIdentifier),
                rootURL: projectRootURL
            )
            let _: JSONValue = try await lspClient.sendRequest(
                method: "initialize",
                params: initParams,
                responseType: JSONValue.self
            )
            try await lspClient.sendNotification(method: "initialized", params: LSPEmptyParams())
            isInitialized = true
            onStatusChange(.indexing(message: "Importing project…", percentage: nil))
        } catch {
            onStatusChange(.failed(error.localizedDescription))
        }
    }

    public func shutdown() async {
        cancelActiveDefinitionRequest()
        isInitialized = false
        openedURIs.removeAll()
        activeProgressTitles.removeAll()

        if let client {
            _ = try? await client.sendRequest(
                method: "shutdown",
                params: LSPEmptyParams(),
                responseType: JSONValue.self
            )
            try? await client.sendNotification(method: "exit", params: LSPEmptyParams())
            await client.stop()
            self.client = nil
        }
        onStatusChange(.stopped)
    }

    public func didOpenDocument(uri: String, languageID: String, text: String) async {
        guard isInitialized, let client else { return }
        guard !openedURIs.contains(uri) else { return }
        openedURIs.insert(uri)

        let params = LSPDidOpenTextDocumentParams(
            textDocument: LSPTextDocumentItem(
                uri: uri,
                languageId: languageID,
                version: 1,
                text: text
            )
        )
        try? await client.sendNotification(method: "textDocument/didOpen", params: params)
    }

    public func didCloseDocument(uri: String) async {
        guard isInitialized, let client else { return }
        guard openedURIs.remove(uri) != nil else { return }

        let params = LSPDidCloseTextDocumentParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri)
        )
        try? await client.sendNotification(method: "textDocument/didClose", params: params)
    }

    public func cancelActiveDefinitionRequest() {
        definitionGeneration += 1
        activeDefinitionTask?.cancel()
        activeDefinitionTask = nil
    }

    /// Runs `textDocument/definition` at 1-based `(line, column)`, automatically cancelling
    /// any previously in-flight definition request via `$/cancelRequest` and discarding stale results.
    public func definition(uri: String, line: Int, column: Int) async throws -> [LSPLocation] {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }

        cancelActiveDefinitionRequest()
        let generation = definitionGeneration
        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column)
        )

        let task = Task<[LSPLocation], Error> {
            let result: LSPDefinitionResult = try await client.sendRequest(
                method: "textDocument/definition",
                params: params,
                responseType: LSPDefinitionResult.self
            )
            return result.locations
        }
        activeDefinitionTask = task

        do {
            let locations = try await task.value
            if generation != definitionGeneration {
                throw CancellationError()
            }
            activeDefinitionTask = nil
            return locations
        } catch {
            if generation == definitionGeneration {
                activeDefinitionTask = nil
            }
            throw error
        }
    }

    public func classFileContents(uri: String) async throws -> String? {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }
        return try await client.sendRequest(
            method: "java/classFileContents",
            params: JDTLSClassFileContentsParams(uri: uri),
            responseType: String?.self
        )
    }

    private func handleNotification(_ notification: LSPNotificationMessage) {
        guard let update = JDTLSProgressUpdate.parse(method: notification.method, params: notification.params) else {
            return
        }
        switch update {
        case .languageStatus(let type, let message):
            switch type {
            case "Started":
                onStatusChange(.ready)
            case "Error":
                onStatusChange(.failed(message.isEmpty ? "Initialization error" : message))
            case "Starting":
                onStatusChange(.indexing(message: message.isEmpty ? "Starting…" : message, percentage: nil))
            default:
                if !message.isEmpty {
                    onStatusChange(.indexing(message: message, percentage: nil))
                }
            }
        case .workDoneBegin(let token, let title, let message, let percentage):
            activeProgressTitles[token] = title
            let text = [title, message].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
            onStatusChange(.indexing(message: text.isEmpty ? "Indexing…" : text, percentage: percentage))
        case .workDoneReport(let token, let message, let percentage):
            let title = activeProgressTitles[token] ?? "Indexing"
            let text = [title, message].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
            onStatusChange(.indexing(message: text, percentage: percentage))
        case .workDoneEnd(let token, _):
            activeProgressTitles.removeValue(forKey: token)
            if activeProgressTitles.isEmpty {
                onStatusChange(.ready)
            }
        }
    }
}
