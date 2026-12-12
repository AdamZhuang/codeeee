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
        displayText(serverName: "JDT LS")
    }

    public func displayText(serverName: String) -> String {
        switch self {
        case .stopped:
            return "\(serverName): Off"
        case .starting:
            return "\(serverName): Starting…"
        case .indexing(let message, let percentage):
            if let percentage {
                return "\(serverName): \(message) (\(percentage)%)"
            }
            return "\(serverName): \(message)"
        case .ready:
            return "\(serverName): Ready"
        case .unavailable(let reason):
            return "\(serverName): Unavailable (\(reason))"
        case .failed(let reason):
            return "\(serverName): Error (\(reason))"
        }
    }

    public func displayText(for language: SupportedLanguageID, isSlowStartup: Bool) -> String {
        let serverName = language.serverDisplayName
        guard isSlowStartup && isIndexingOrStarting else {
            return displayText(serverName: serverName)
        }
        switch self {
        case .starting:
            return "\(serverName): \(language.slowStartupHint)"
        case .indexing(let message, let percentage):
            let pct = percentage.map { " (\($0)%)" } ?? ""
            return "\(serverName): \(language.slowStartupHint) · \(message)\(pct)"
        default:
            return displayText(serverName: serverName)
        }
    }

    public func indexingNoticeMessage(for language: SupportedLanguageID, isSlowStartup: Bool) -> String {
        if isSlowStartup && isIndexingOrStarting {
            return "正在启动/索引 \(language.serverDisplayName)：\(language.slowStartupHint)（\(progressDetail)），完成后可跳转"
        }
        return "正在启动/索引 \(language.serverDisplayName)（\(progressDetail)），完成后可跳转"
    }

    public var progressDetail: String {
        switch self {
        case .starting:
            return "正在启动 Java 语言服务器"
        case .indexing(let message, let percentage):
            if let percentage {
                return "\(message) \(percentage)%"
            }
            return message
        case .ready:
            return "索引完成"
        case .stopped:
            return "未启动"
        case .unavailable(let reason), .failed(let reason):
            return reason
        }
    }
}

public struct SupertypeTarget: Equatable, Sendable {
    public let location: LSPLocation
    public let typeName: String
    public let symbolName: String

    public init(location: LSPLocation, typeName: String, symbolName: String) {
        self.location = location
        self.typeName = typeName
        self.symbolName = symbolName
    }
}

public protocol JDTLSClientProtocol: Sendable {
    func start(projectRootURL: URL) async
    func shutdown() async
    func didOpenDocument(uri: String, languageID: String, text: String) async
    func didCloseDocument(uri: String) async
    func definition(uri: String, line: Int, column: Int) async throws -> [LSPLocation]
    func implementations(uri: String, line: Int, column: Int) async throws -> [LSPLocation]
    func superTargets(uri: String, line: Int, column: Int) async throws -> [SupertypeTarget]
    func references(uri: String, line: Int, column: Int, includeDeclaration: Bool) async throws -> [LSPLocation]
    func workspaceSymbols(query: String) async throws -> [WorkspaceSymbolItem]
    func isCursorOnDeclarationIdentifier(uri: String, line: Int, column: Int) async -> Bool
    func classFileContents(uri: String) async throws -> String?
    func cancelActiveNavigationRequest() async
}

public actor JDTLSService: LanguageServerProtocol {
    public nonisolated let language: SupportedLanguageID = .java
    private let workspaceCache: JDTLSWorkspaceCache
    private let runtimeLocator: JDTLSRuntimeLocator
    private let onStatusChange: @Sendable (JDTLSServiceStatus) -> Void
    private let onLogLine: (@Sendable (String) -> Void)?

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
    private var activeProgressTitles: [String: String] = [:]

    private struct PendingDocument: Sendable {
        let languageID: String
        let text: String
    }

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
        if client != nil || transport != nil || isInitialized {
            await shutdown()
        }
        hasReachedReady = false
        isInitialized = false
        activeProgressTitles.removeAll()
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

        self.transport = transport
        let lspClient = LSPClient(transport: transport) { [weak self] notification in
            Task {
                await self?.handleNotification(notification)
            }
        }
        self.client = lspClient
        await lspClient.start()

        do {
            try await performInitializeHandshake(on: lspClient, rootURL: projectRootURL)
        } catch is CancellationError {
            await shutdown()
        } catch {
            onStatusChange(.failed(error.localizedDescription))
            await shutdownKeepFailedStatus()
        }
    }

    /// Starts initialization on an injected `LSPTransport` (used for deterministic unit testing of `didOpen` races).
    public func attachAndInitializeForTesting(transport: LSPTransport, rootURL: URL) async throws {
        let lspClient = LSPClient(transport: transport) { [weak self] notification in
            Task {
                await self?.handleNotification(notification)
            }
        }
        self.client = lspClient
        await lspClient.start()
        try await performInitializeHandshake(on: lspClient, rootURL: rootURL)
    }

    private func performInitializeHandshake(on lspClient: LSPClient, rootURL: URL) async throws {
        let initParams = JDTLSInitializeParams(
            processId: Int(ProcessInfo.processInfo.processIdentifier),
            rootURL: rootURL
        )
        let _: JSONValue = try await lspClient.sendRequest(
            method: "initialize",
            params: initParams,
            responseType: JSONValue.self
        )
        try await lspClient.sendNotification(method: "initialized", params: LSPEmptyParams())
        isInitialized = true
        onStatusChange(.indexing(message: "Importing project…", percentage: nil))
        await flushPendingOpenDocuments()
    }

    private func shutdownKeepFailedStatus() async {
        cancelActiveNavigationRequest()
        isInitialized = false
        hasReachedReady = false
        openedURIs.removeAll()
        pendingOpenDocuments.removeAll()
        openedDocumentsSnapshot.removeAll()
        openedBeforeReadyURIs.removeAll()
        activeProgressTitles.removeAll()

        if let client {
            await client.stop()
            self.client = nil
        } else if let transport {
            await transport.close()
        }
        self.transport = nil
    }

    public func shutdown() async {
        cancelActiveNavigationRequest()
        isInitialized = false
        hasReachedReady = false
        openedURIs.removeAll()
        pendingOpenDocuments.removeAll()
        openedDocumentsSnapshot.removeAll()
        openedBeforeReadyURIs.removeAll()
        activeProgressTitles.removeAll()

        if let client {
            let shutdownTask = Task {
                _ = try? await client.sendRequest(
                    method: "shutdown",
                    params: LSPEmptyParams(),
                    responseType: JSONValue.self
                )
            }
            let timeoutTask = Task {
                try? await Task.sleep(for: .milliseconds(800))
                shutdownTask.cancel()
            }
            _ = await shutdownTask.result
            timeoutTask.cancel()
            try? await client.sendNotification(method: "exit", params: LSPEmptyParams())
            await client.stop()
            self.client = nil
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

    /// Runs `textDocument/definition` at 1-based `(line, column)`, automatically cancelling
    /// any previously in-flight navigation request via `$/cancelRequest` and discarding stale results.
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

    /// Runs `textDocument/implementation` at 1-based `(line, column)`.
    public func implementations(uri: String, line: Int, column: Int) async throws -> [LSPLocation] {
        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column)
        )
        return try await runCancellableNavigation { client in
            let result: LSPDefinitionResult = try await client.sendRequest(
                method: "textDocument/implementation",
                params: params,
                responseType: LSPDefinitionResult.self
            )
            return result.locations
        }
    }

    /// Runs `textDocument/references` at 1-based `(line, column)` with `includeDeclaration` (default `false`).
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

    public func prepareTypeHierarchy(uri: String, line: Int, column: Int) async throws -> [LSPTypeHierarchyItem] {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }
        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: uri),
            position: LSPPosition.fromOneBased(line: line, column: column)
        )
        let result: [LSPTypeHierarchyItem]? = try await client.sendRequest(
            method: "textDocument/prepareTypeHierarchy",
            params: params,
            responseType: [LSPTypeHierarchyItem]?.self
        )
        return result ?? []
    }

    public func supertypes(item: LSPTypeHierarchyItem) async throws -> [LSPTypeHierarchyItem] {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }
        let result: [LSPTypeHierarchyItem]? = try await client.sendRequest(
            method: "typeHierarchy/supertypes",
            params: LSPTypeHierarchySupertypesParams(item: item),
            responseType: [LSPTypeHierarchyItem]?.self
        )
        return result ?? []
    }

    public func documentSymbols(uri: String) async throws -> [LSPDocumentSymbol] {
        guard isInitialized, let client else {
            throw LSPClientError.notStarted
        }
        let result: LSPDocumentSymbolResult = try await client.sendRequest(
            method: "textDocument/documentSymbol",
            params: LSPDocumentSymbolParams(textDocument: LSPTextDocumentIdentifier(uri: uri)),
            responseType: LSPDocumentSymbolResult.self
        )
        return result.symbols
    }

    /// Resolves supertype method declarations (or supertype classes/interfaces when cursor is on a type)
    /// using `textDocument/prepareTypeHierarchy` + `typeHierarchy/supertypes` + `textDocument/documentSymbol`.
    public func superTargets(uri: String, line: Int, column: Int) async throws -> [SupertypeTarget] {
        return try await runCancellableNavigation { [self] client in
            let sourceSymbolResult: LSPDocumentSymbolResult = (try? await client.sendRequest(
                method: "textDocument/documentSymbol",
                params: LSPDocumentSymbolParams(textDocument: LSPTextDocumentIdentifier(uri: uri)),
                responseType: LSPDocumentSymbolResult.self
            )) ?? LSPDocumentSymbolResult(symbols: [])

            let targetMethod = SupertypeMethodMatcher.enclosingMethod(
                in: sourceSymbolResult.symbols,
                atOneBasedLine: line,
                column: column
            )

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

            // BFS through supertypes (up to depth 5 / 24 types) to support multi-level inheritance
            var queue: [(item: LSPTypeHierarchyItem, depth: Int)] = []
            var visited: Set<String> = []
            for item in rootItems {
                visited.insert("\(item.uri)#\(item.name)")
                let directSupers: [LSPTypeHierarchyItem]? = try await client.sendRequest(
                    method: "typeHierarchy/supertypes",
                    params: LSPTypeHierarchySupertypesParams(item: item),
                    responseType: [LSPTypeHierarchyItem]?.self
                )
                for sup in directSupers ?? [] {
                    let key = "\(sup.uri)#\(sup.name)"
                    if visited.insert(key).inserted {
                        queue.append((sup, 1))
                    }
                }
            }

            if targetMethod == nil {
                // Cursor is on the class/interface itself: return direct non-Object supertypes first
                let nonObject = queue.filter { $0.depth == 1 && !SupertypeMethodMatcher.isObjectType($0.item) }
                let chosen = nonObject.isEmpty ? queue.filter { $0.depth == 1 } : nonObject
                return chosen.map { entry in
                    SupertypeTarget(
                        location: LSPLocation(uri: entry.item.uri, range: entry.item.selectionRange),
                        typeName: entry.item.name,
                        symbolName: entry.item.name
                    )
                }
            }

            guard let methodDescriptor = targetMethod else { return [] }
            var matchedTargets: [SupertypeTarget] = []
            var objectFallbackTargets: [SupertypeTarget] = []
            var cursorIndex = 0

            while cursorIndex < queue.count && cursorIndex < 24 {
                try Task.checkCancellation()
                let entry = queue[cursorIndex]
                cursorIndex += 1

                let superSymbols = await self.fetchSymbolsEnsuringOpenedIfJDT(uri: entry.item.uri, client: client)
                if let matchedSymbol = SupertypeMethodMatcher.findMatchingMethod(for: methodDescriptor, in: superSymbols) {
                    let target = SupertypeTarget(
                        location: LSPLocation(uri: entry.item.uri, range: matchedSymbol.selectionRange),
                        typeName: entry.item.name,
                        symbolName: matchedSymbol.name
                    )
                    if SupertypeMethodMatcher.isObjectType(entry.item) {
                        objectFallbackTargets.append(target)
                    } else {
                        matchedTargets.append(target)
                    }
                }

                if entry.depth < 5 && !SupertypeMethodMatcher.isObjectType(entry.item) {
                    let parents: [LSPTypeHierarchyItem]? = try? await client.sendRequest(
                        method: "typeHierarchy/supertypes",
                        params: LSPTypeHierarchySupertypesParams(item: entry.item),
                        responseType: [LSPTypeHierarchyItem]?.self
                    )
                    for parent in parents ?? [] {
                        let key = "\(parent.uri)#\(parent.name)"
                        if visited.insert(key).inserted {
                            queue.append((parent, entry.depth + 1))
                        }
                    }
                }
            }

            return matchedTargets.isEmpty ? objectFallbackTargets : matchedTargets
        }
    }

    /// Runs `workspace/symbol` to search classes and methods across workspace sources and dependency JARs.
    public func workspaceSymbols(query: String) async throws -> [WorkspaceSymbolItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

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
                let isDep = JDTURIParser.isJDTURI(entry.location.uri)
                let displayPath: String
                if let parsed = JDTURIParser.parse(entry.location.uri) {
                    displayPath = parsed.virtualDisplayPath
                } else if let url = URL(string: entry.location.uri), url.isFileURL {
                    displayPath = url.lastPathComponent
                } else {
                    displayPath = entry.location.uri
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
        let pos = LSPPosition.fromOneBased(line: line, column: column)
        return Self.containsSelectionRange(position: pos, in: symbols)
    }

    private static func containsSelectionRange(position: LSPPosition, in symbols: [LSPDocumentSymbol]) -> Bool {
        let oneBasedLine = position.oneBasedLine
        let oneBasedColumn = position.oneBasedColumn
        for symbol in symbols {
            if symbol.selectionRange.contains(oneBasedLine: oneBasedLine, column: oneBasedColumn) {
                return true
            }
            if let children = symbol.children, containsSelectionRange(position: position, in: children) {
                return true
            }
        }
        return false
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

    private func fetchSymbolsEnsuringOpenedIfJDT(
        uri: String,
        client: LSPClient
    ) async -> [LSPDocumentSymbol] {
        let initial: LSPDocumentSymbolResult? = try? await client.sendRequest(
            method: "textDocument/documentSymbol",
            params: LSPDocumentSymbolParams(textDocument: LSPTextDocumentIdentifier(uri: uri)),
            responseType: LSPDocumentSymbolResult.self
        )
        if let symbols = initial?.symbols, !symbols.isEmpty {
            return symbols
        }
        if JDTURIParser.isJDTURI(uri),
           !openedURIs.contains(uri),
           let contents = try? await client.sendRequest(
               method: "java/classFileContents",
               params: JDTLSClassFileContentsParams(uri: uri),
               responseType: String?.self
           ),
           !contents.isEmpty {
            await didOpenDocument(uri: uri, languageID: "java", text: contents)
            let retry: LSPDocumentSymbolResult? = try? await client.sendRequest(
                method: "textDocument/documentSymbol",
                params: LSPDocumentSymbolParams(textDocument: LSPTextDocumentIdentifier(uri: uri)),
                responseType: LSPDocumentSymbolResult.self
            )
            return retry?.symbols ?? []
        }
        return []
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
        case .languageStatus(let type, let message):
            switch type {
            case "Started":
                hasReachedReady = true
                await resyncDocumentsOpenedBeforeReady()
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
            if activeProgressTitles.isEmpty && hasReachedReady {
                onStatusChange(.ready)
            }
        }
    }
}
