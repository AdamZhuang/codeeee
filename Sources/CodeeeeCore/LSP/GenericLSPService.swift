import Foundation

public protocol LanguageServerProtocol: JDTLSClientProtocol {
    nonisolated var language: SupportedLanguageID { get }
}

public enum LanguageServerCapabilityError: Error, LocalizedError, Equatable {
    case unsupported(feature: String, serverName: String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let feature, let serverName):
            return "\(feature) is not supported by \(serverName)"
        }
    }
}

public actor GenericLSPService: LanguageServerProtocol {
    public nonisolated let language: SupportedLanguageID
    private let runtimeLocator: LSPRuntimeLocator
    private let onStatusChange: @Sendable (JDTLSServiceStatus) -> Void
    private let onLogLine: (@Sendable (String) -> Void)?

    private var projectRootURL: URL?
    private var client: LSPClient?
    private var transport: StdioProcessLSPTransport?
    private var openedURIs: Set<String> = []
    private var pendingOpenDocuments: [String: PendingDocument] = [:]
    private var openedDocumentsSnapshot: [String: PendingDocument] = [:]
    private var openedBeforeReadyURIs: Set<String> = []
    private var activeNavigationTask: Task<Void, Never>?
    private var navigationGeneration: Int = 0
    private var isInitialized = false
    private var hasReachedReady = false
    private var isShuttingDown = false
    private var activeProgressTitles: [String: String] = [:]

    private var supportsImplementation: Bool?
    private var supportsTypeHierarchy: Bool?

    private struct PendingDocument: Sendable {
        let languageID: String
        let text: String
    }

    public init(
        language: SupportedLanguageID,
        runtimeLocator: LSPRuntimeLocator = LSPRuntimeLocator(),
        onStatusChange: @escaping @Sendable (JDTLSServiceStatus) -> Void,
        onLogLine: (@Sendable (String) -> Void)? = nil
    ) {
        self.language = language
        self.runtimeLocator = runtimeLocator
        self.onStatusChange = onStatusChange
        self.onLogLine = onLogLine
    }

    public func start(projectRootURL: URL) async {
        if client != nil || isInitialized {
            await shutdown()
        }
        isShuttingDown = false
        self.projectRootURL = projectRootURL.standardizedFileURL
        onStatusChange(.starting)

        let config: LSPLaunchConfiguration
        do {
            config = try runtimeLocator.locate(for: language, projectRootURL: projectRootURL)
        } catch {
            onStatusChange(.unavailable(error.localizedDescription))
            return
        }

        let transport: StdioProcessLSPTransport
        do {
            transport = try StdioProcessLSPTransport(
                executableURL: config.executableURL,
                arguments: config.arguments,
                workingDirectoryURL: projectRootURL.standardizedFileURL,
                environment: config.environment,
                onStderrLine: { [onLogLine] line in
                    onLogLine?(line)
                },
                onExit: { [weak self] code in
                    Task {
                        await self?.handleUnexpectedProcessExit(code: code)
                    }
                }
            )
        } catch {
            onStatusChange(.failed(error.localizedDescription))
            return
        }

        do {
            try await attachAndInitialize(
                transport: transport,
                rootURL: projectRootURL,
                initializationOptions: config.initializationOptions,
                workspaceConfiguration: config.workspaceConfiguration
            )
        } catch is CancellationError {
            await shutdown()
        } catch {
            onStatusChange(.failed(error.localizedDescription))
            await shutdownKeepFailedStatus()
        }
    }

    public func attachAndInitializeForTesting(
        transport: StdioProcessLSPTransport,
        rootURL: URL,
        initializationOptions: JSONValue? = nil,
        workspaceConfiguration: [String: JSONValue]? = nil
    ) async throws {
        isShuttingDown = false
        self.projectRootURL = rootURL.standardizedFileURL
        try await attachAndInitialize(
            transport: transport,
            rootURL: rootURL,
            initializationOptions: initializationOptions,
            workspaceConfiguration: workspaceConfiguration
        )
    }

    private func attachAndInitialize(
        transport: StdioProcessLSPTransport,
        rootURL: URL,
        initializationOptions: JSONValue?,
        workspaceConfiguration: [String: JSONValue]?
    ) async throws {
        let configProvider: (@Sendable (JSONValue?) -> JSONValue)?
        if let workspaceConfiguration {
            configProvider = { params in
                guard let items = params?["items"]?.arrayValue else {
                    return .array([])
                }
                return .array(items.map { item in
                    if let section = item["section"]?.stringValue,
                       let value = workspaceConfiguration[section] {
                        return value
                    }
                    return .null
                })
            }
        } else {
            configProvider = nil
        }

        let lspClient = LSPClient(
            transport: transport,
            onNotification: { [weak self] notification in
                Task {
                    await self?.handleNotification(notification)
                }
            },
            workspaceConfigurationProvider: configProvider
        )
        self.transport = transport
        self.client = lspClient
        await lspClient.start()

        let initParams = GenericLSPInitializeParams(
            processId: Int(ProcessInfo.processInfo.processIdentifier),
            rootURL: rootURL,
            initializationOptions: initializationOptions
        )
        let initResult: JSONValue = try await lspClient.sendRequest(
            method: "initialize",
            params: initParams,
            responseType: JSONValue.self
        )
        parseServerCapabilities(from: initResult)

        try await lspClient.sendNotification(method: "initialized", params: LSPEmptyParams())
        if let workspaceConfiguration, !workspaceConfiguration.isEmpty {
            try? await lspClient.sendNotification(
                method: "workspace/didChangeConfiguration",
                params: LSPDidChangeConfigurationParams(settings: .object(workspaceConfiguration))
            )
        }
        isInitialized = true
        await flushPendingOpenDocuments()

        hasReachedReady = true
        await resyncDocumentsOpenedBeforeReady()
        if activeProgressTitles.isEmpty {
            onStatusChange(.ready)
        }
    }

    private func parseServerCapabilities(from initResult: JSONValue) {
        guard let caps = initResult["capabilities"] else {
            supportsImplementation = nil
            supportsTypeHierarchy = nil
            return
        }
        if let implCap = caps["implementationProvider"] {
            if case .bool(let flag) = implCap {
                supportsImplementation = flag
            } else {
                supportsImplementation = true
            }
        } else {
            supportsImplementation = false
        }

        if let thCap = caps["typeHierarchyProvider"] {
            if case .bool(let flag) = thCap {
                supportsTypeHierarchy = flag
            } else {
                supportsTypeHierarchy = true
            }
        } else {
            supportsTypeHierarchy = false
        }
    }

    private func handleUnexpectedProcessExit(code: Int32) {
        guard !isShuttingDown, client != nil else { return }
        if code != 0 {
            onStatusChange(.failed("\(language.serverDisplayName) exited with code \(code)"))
        }
    }

    private func shutdownKeepFailedStatus() async {
        isShuttingDown = true
        cancelActiveNavigationRequest()
        isInitialized = false
        hasReachedReady = false
        openedURIs.removeAll()
        pendingOpenDocuments.removeAll()
        openedDocumentsSnapshot.removeAll()
        openedBeforeReadyURIs.removeAll()
        activeProgressTitles.removeAll()
        let activeClient = client
        self.client = nil
        if let activeClient {
            await activeClient.stop()
        } else if let transport {
            await transport.close()
        }
        self.transport = nil
    }

    public func shutdown() async {
        isShuttingDown = true
        cancelActiveNavigationRequest()
        isInitialized = false
        hasReachedReady = false
        openedURIs.removeAll()
        pendingOpenDocuments.removeAll()
        openedDocumentsSnapshot.removeAll()
        openedBeforeReadyURIs.removeAll()
        activeProgressTitles.removeAll()

        let activeClient = client
        self.client = nil
        if let activeClient {
            let shutdownTask = Task {
                _ = try? await activeClient.sendRequest(
                    method: "shutdown",
                    params: LSPEmptyParams(),
                    responseType: JSONValue.self
                )
            }
            let timeoutTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                shutdownTask.cancel()
            }
            _ = await shutdownTask.result
            timeoutTask.cancel()
            try? await activeClient.sendNotification(method: "exit", params: LSPEmptyParams())
            await activeClient.stop()
        } else if let transport {
            await transport.close()
        }
        self.transport = nil
        onStatusChange(.stopped)
    }

    public func serverProcessIdentifier() -> Int32? {
        transport?.processIdentifier
    }

    public func didOpenDocument(uri: String, languageID: String, text: String) async {
        let doc = PendingDocument(languageID: languageID, text: text)
        openedDocumentsSnapshot[uri] = doc

        guard isInitialized, let client else {
            pendingOpenDocuments[uri] = doc
            return
        }

        if !hasReachedReady {
            openedBeforeReadyURIs.insert(uri)
        }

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
        pendingOpenDocuments.removeValue(forKey: uri)
        openedDocumentsSnapshot.removeValue(forKey: uri)
        openedBeforeReadyURIs.remove(uri)

        guard isInitialized, let client else { return }
        guard openedURIs.remove(uri) != nil else { return }

        let params = LSPDidCloseTextDocumentParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri)
        )
        try? await client.sendNotification(method: "textDocument/didClose", params: params)
    }

    public func pendingOpenCount() -> Int {
        pendingOpenDocuments.count
    }

    public func openedDocumentCount() -> Int {
        openedURIs.count
    }

    private func flushPendingOpenDocuments() async {
        guard isInitialized, !pendingOpenDocuments.isEmpty else { return }
        let queued = pendingOpenDocuments
        pendingOpenDocuments.removeAll()
        for (uri, doc) in queued {
            await didOpenDocument(uri: uri, languageID: doc.languageID, text: doc.text)
        }
    }

    private func resyncDocumentsOpenedBeforeReady() async {
        guard isInitialized, let client, !openedBeforeReadyURIs.isEmpty else { return }
        let urisToResync = openedBeforeReadyURIs
        openedBeforeReadyURIs.removeAll()

        for uri in urisToResync {
            guard let doc = openedDocumentsSnapshot[uri] else { continue }
            if openedURIs.contains(uri) {
                let closeParams = LSPDidCloseTextDocumentParams(
                    textDocument: LSPTextDocumentIdentifier(uri: uri)
                )
                try? await client.sendNotification(method: "textDocument/didClose", params: closeParams)
                openedURIs.remove(uri)
            }
            await didOpenDocument(uri: uri, languageID: doc.languageID, text: doc.text)
        }
    }

    public func cancelActiveNavigationRequest() {
        navigationGeneration += 1
        activeNavigationTask?.cancel()
        activeNavigationTask = nil
    }

    public func definition(uri: String, line: Int, column: Int) async throws -> [LSPLocation] {
        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column)
        )
        return try await runCancellableNavigation { client in
            let result: LSPDefinitionResult = try await client.sendRequest(
                method: "textDocument/definition",
                params: params,
                responseType: LSPDefinitionResult.self
            )
            return result.locations
        }
    }

    public func implementations(uri: String, line: Int, column: Int) async throws -> [LSPLocation] {
        if supportsImplementation == false {
            throw LanguageServerCapabilityError.unsupported(
                feature: "Go to Implementation(s)",
                serverName: language.serverDisplayName
            )
        }
        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column)
        )
        do {
            return try await runCancellableNavigation { client in
                let result: LSPDefinitionResult = try await client.sendRequest(
                    method: "textDocument/implementation",
                    params: params,
                    responseType: LSPDefinitionResult.self
                )
                return result.locations
            }
        } catch let error as LSPClientError where error.isUnsupportedMethodError {
            throw LanguageServerCapabilityError.unsupported(
                feature: "Go to Implementation(s)",
                serverName: language.serverDisplayName
            )
        }
    }

    public func references(
        uri: String,
        line: Int,
        column: Int,
        includeDeclaration: Bool = false
    ) async throws -> [LSPLocation] {
        let params = LSPReferenceParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column),
            context: LSPReferenceContext(includeDeclaration: includeDeclaration)
        )
        return try await runCancellableNavigation { client in
            let result: [LSPLocation]? = try await client.sendRequest(
                method: "textDocument/references",
                params: params,
                responseType: [LSPLocation]?.self
            )
            return result ?? []
        }
    }

    public func superTargets(uri: String, line: Int, column: Int) async throws -> [SupertypeTarget] {
        if supportsTypeHierarchy == false {
            throw LanguageServerCapabilityError.unsupported(
                feature: "Go to Super Declaration",
                serverName: language.serverDisplayName
            )
        }
        do {
            return try await runCancellableNavigation { client in
                let prepared: [LSPTypeHierarchyItem]? = try await client.sendRequest(
                    method: "textDocument/prepareTypeHierarchy",
                    params: LSPTextDocumentPositionParams(
                        textDocument: LSPTextDocumentIdentifier(uri: uri),
                        position: LSPPosition.fromOneBased(line: line, column: column)
                    ),
                    responseType: [LSPTypeHierarchyItem]?.self
                )
                guard let rootItems = prepared, !rootItems.isEmpty else {
                    return []
                }
                var targets: [SupertypeTarget] = []
                for item in rootItems {
                    let supers: [LSPTypeHierarchyItem]? = try await client.sendRequest(
                        method: "typeHierarchy/supertypes",
                        params: LSPTypeHierarchySupertypesParams(item: item),
                        responseType: [LSPTypeHierarchyItem]?.self
                    )
                    for sup in supers ?? [] {
                        targets.append(
                            SupertypeTarget(
                                location: LSPLocation(uri: sup.uri, range: sup.selectionRange),
                                typeName: sup.name,
                                symbolName: sup.name
                            )
                        )
                    }
                }
                return targets
            }
        } catch let error as LSPClientError where error.isUnsupportedMethodError {
            throw LanguageServerCapabilityError.unsupported(
                feature: "Go to Super Declaration",
                serverName: language.serverDisplayName
            )
        }
    }

    public func workspaceSymbols(query: String) async throws -> [WorkspaceSymbolItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let rootURL = projectRootURL

        do {
            return try await runCancellableNavigation { client in
                let entries: [LSPWorkspaceSymbolEntry]? = try await client.sendRequest(
                    method: "workspace/symbol",
                    params: LSPWorkspaceSymbolParams(query: trimmed),
                    responseType: [LSPWorkspaceSymbolEntry]?.self
                )
                return (entries ?? []).map { entry in
                    let fallbackRange = LSPRange(
                        start: LSPPosition(line: 0, character: 0),
                        end: LSPPosition(line: 0, character: 0)
                    )
                    let loc = LSPLocation(
                        uri: entry.location.uri,
                        range: entry.location.range ?? fallbackRange
                    )
                    var isDep = JDTURIParser.isJDTURI(entry.location.uri)
                    var displayPath = entry.location.uri
                    if let url = URL(string: entry.location.uri), url.isFileURL {
                        let origin = DocumentSourceOrigin.classifyFileURL(url, projectRootURL: rootURL)
                        isDep = origin.isDependency
                        displayPath = Self.displayPath(for: url, projectRootURL: rootURL)
                    }
                    return WorkspaceSymbolItem(
                        name: entry.name,
                        kind: entry.kind,
                        containerName: entry.containerName,
                        location: loc,
                        isDependency: isDep,
                        displayPath: displayPath
                    )
                }
            }
        } catch let error as LSPClientError where error.isUnsupportedMethodError {
            return []
        }
    }

    public func isCursorOnDeclarationIdentifier(uri: String, line: Int, column: Int) async -> Bool {
        guard isInitialized, let client else { return false }
        let result: LSPDocumentSymbolResult? = try? await client.sendRequest(
            method: "textDocument/documentSymbol",
            params: LSPDocumentSymbolParams(textDocument: LSPTextDocumentIdentifier(uri: uri)),
            responseType: LSPDocumentSymbolResult.self
        )
        guard let symbols = result?.symbols, !symbols.isEmpty else {
            return false
        }
        return Self.containsDeclarationSelection(oneBasedLine: line, column: column, in: symbols)
    }

    public func classFileContents(uri: String) async throws -> String? {
        nil
    }

    private static func containsDeclarationSelection(
        oneBasedLine line: Int,
        column: Int,
        in symbols: [LSPDocumentSymbol]
    ) -> Bool {
        for symbol in symbols {
            let sel = symbol.selectionRange
            // Guard against flat SymbolInformation where selectionRange equals full multi-line body range.
            if sel.start.line == sel.end.line {
                if sel.contains(oneBasedLine: line, column: column) {
                    return true
                }
            } else if sel.start.oneBasedLine == line && column >= sel.start.oneBasedColumn {
                return true
            }
            if let children = symbol.children,
               containsDeclarationSelection(oneBasedLine: line, column: column, in: children) {
                return true
            }
        }
        return false
    }

    private static func displayPath(for url: URL, projectRootURL: URL?) -> String {
        let stdPath = url.standardizedFileURL.resolvingSymlinksInPath().path
        if let projectRootURL {
            let rootPath = projectRootURL.standardizedFileURL.resolvingSymlinksInPath().path
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if stdPath.hasPrefix(prefix) {
                return String(stdPath.dropFirst(prefix.count))
            }
        }
        return url.lastPathComponent
    }

    private func runCancellableNavigation<T: Sendable>(
        _ operation: @escaping @Sendable (LSPClient) async throws -> T
    ) async throws -> T {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }

        cancelActiveNavigationRequest()
        let generation = navigationGeneration

        let innerTask = Task<T, Error> {
            try await operation(client)
        }
        activeNavigationTask = Task<Void, Never> {
            _ = await innerTask.result
        }

        return try await withTaskCancellationHandler {
            do {
                let value = try await innerTask.value
                if generation != navigationGeneration {
                    throw CancellationError()
                }
                activeNavigationTask = nil
                return value
            } catch {
                if generation == navigationGeneration {
                    activeNavigationTask = nil
                }
                throw error
            }
        } onCancel: {
            innerTask.cancel()
        }
    }

    private func handleNotification(_ notification: LSPNotificationMessage) async {
        guard let update = JDTLSProgressUpdate.parse(method: notification.method, params: notification.params) else {
            return
        }
        switch update {
        case .languageStatus:
            break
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
            if activeProgressTitles.isEmpty && hasReachedReady {
                onStatusChange(.ready)
            }
        }
    }
}
