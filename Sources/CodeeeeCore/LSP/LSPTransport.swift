import Foundation
#if canImport(Darwin)
import Darwin
#endif

public protocol LSPTransport: Sendable {
    var incomingMessages: AsyncStream<Data> { get }
    func send(_ messageData: Data) async throws
    func close() async
}

public enum LSPTransportError: Error, LocalizedError {
    case processNotRunning
    case pipeClosed
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .processNotRunning:
            return "Language server process is not running"
        case .pipeClosed:
            return "Language server stdin pipe is closed"
        case .launchFailed(let message):
            return "Failed to launch language server: \(message)"
        }
    }
}

public final class StdioProcessLSPTransport: LSPTransport, @unchecked Sendable {
    public let incomingMessages: AsyncStream<Data>

    private let process: Process
    private let stdinPipe: Pipe
    private let stdoutPipe: Pipe
    private let stderrPipe: Pipe
    private let writeLock = NSLock()
    private let continuation: AsyncStream<Data>.Continuation
    private let onStderrLine: (@Sendable (String) -> Void)?
    private let onExit: (@Sendable (Int32) -> Void)?
    private var isClosed = false

    public var processIdentifier: Int32 {
        process.processIdentifier
    }

    public init(
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL? = nil,
        environment: [String: String]? = nil,
        onStderrLine: (@Sendable (String) -> Void)? = nil,
        onExit: (@Sendable (Int32) -> Void)? = nil
    ) throws {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        if let workingDirectoryURL {
            process.currentDirectoryURL = workingDirectoryURL
        }
        if let environment {
            process.environment = environment
        }

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        self.process = process
        self.stdinPipe = stdinPipe
        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
        self.onStderrLine = onStderrLine
        self.onExit = onExit

        var capturedContinuation: AsyncStream<Data>.Continuation!
        self.incomingMessages = AsyncStream<Data> { continuation in
            capturedContinuation = continuation
        }
        self.continuation = capturedContinuation

        setupIOHandlers()

        do {
            try process.run()
        } catch {
            cleanupHandlers()
            continuation.finish()
            throw LSPTransportError.launchFailed(error.localizedDescription)
        }
    }

    public func send(_ messageData: Data) async throws {
        let framed = LSPMessageEncoder.encode(messageData)
        try writeLock.withLock {
            guard !isClosed, process.isRunning else {
                throw LSPTransportError.processNotRunning
            }
            try stdinPipe.fileHandleForWriting.write(contentsOf: framed)
        }
    }

    public func close() async {
        writeLock.withLock {
            guard !isClosed else { return }
            isClosed = true
            try? stdinPipe.fileHandleForWriting.close()
        }

        cleanupHandlers()
        if process.isRunning {
            let pid = process.processIdentifier
            process.terminate()
            let deadline = ContinuousClock.now + .milliseconds(300)
            while process.isRunning && ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            if process.isRunning && pid > 0 {
                #if canImport(Darwin)
                Darwin.kill(pid, SIGKILL)
                #endif
            }
        }
        continuation.finish()
    }

    private func setupIOHandlers() {
        let state = FrameReaderState(continuation: continuation)
        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                state.finish()
                return
            }
            state.consume(chunk)
        }

        let stderrCallback = onStderrLine
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let stderrCallback,
               let text = String(data: chunk, encoding: .utf8),
               !text.isEmpty {
                stderrCallback(text)
            }
        }

        let exitCallback = onExit
        process.terminationHandler = { [weak self] proc in
            self?.cleanupHandlers()
            state.finish()
            exitCallback?(proc.terminationStatus)
        }
    }

    private func cleanupHandlers() {
        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
    }
}

private final class FrameReaderState: @unchecked Sendable {
    private let lock = NSLock()
    private var messageBuffer = LSPMessageBuffer()
    private let continuation: AsyncStream<Data>.Continuation
    private var finished = false

    init(continuation: AsyncStream<Data>.Continuation) {
        self.continuation = continuation
    }

    func consume(_ chunk: Data) {
        let payloads: [Data]
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        do {
            payloads = try messageBuffer.append(chunk)
        } catch {
            // Reset buffer on framing corruption so stream does not wedge.
            messageBuffer = LSPMessageBuffer()
            return
        }
        for payload in payloads {
            continuation.yield(payload)
        }
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.finish()
    }
}
