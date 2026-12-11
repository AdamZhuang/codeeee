import Foundation
import XCTest
@testable import CodeViewerCore

final class LSPFramingAndClientTests: XCTestCase {
    func testFramingHandlesPartialChunksMultipleMessagesAndUTF8ByteLength() throws {
        let payload1 = Data("{\"id\":1,\"text\":\"你好世界\"}".utf8)
        let payload2 = Data("{\"id\":2,\"ok\":true}".utf8)

        let combined = LSPMessageEncoder.encode(payload1) + LSPMessageEncoder.encode(payload2)
        var buffer = LSPMessageBuffer()

        // Split right in the middle of the header and body
        let split1 = combined.prefix(12)
        let split2 = combined.dropFirst(12).prefix(25)
        let split3 = combined.dropFirst(37)

        XCTAssertTrue(try buffer.append(Data(split1)).isEmpty)
        XCTAssertTrue(try buffer.append(Data(split2)).isEmpty)
        let decoded = try buffer.append(Data(split3))
        XCTAssertEqual(decoded, [payload1, payload2])
    }

    func testFramingRejectsMissingContentLengthHeader() {
        var buffer = LSPMessageBuffer()
        let bad = Data("X-Custom: 123\r\n\r\n{}".utf8)
        XCTAssertThrowsError(try buffer.append(bad)) { error in
            XCTAssertEqual(error as? LSPFramingError, .missingContentLength)
        }
    }

    func testDefinitionResultDecodesLocationArrayLocationLinkAndNull() throws {
        let decoder = JSONDecoder()

        let nullResult = try decoder.decode(LSPDefinitionResult.self, from: Data("null".utf8))
        XCTAssertTrue(nullResult.locations.isEmpty)

        let singleJSON = """
        {"uri":"file:///A.java","range":{"start":{"line":4,"character":2},"end":{"line":4,"character":9}}}
        """
        let single = try decoder.decode(LSPDefinitionResult.self, from: Data(singleJSON.utf8))
        XCTAssertEqual(single.locations.count, 1)
        XCTAssertEqual(single.locations[0].range.start.oneBasedLine, 5)
        XCTAssertEqual(single.locations[0].range.start.oneBasedColumn, 3)

        let linkJSON = """
        [{"targetUri":"jdt://contents/java.base/java.util/List.class","targetRange":{"start":{"line":10,"character":0},"end":{"line":20,"character":1}},"targetSelectionRange":{"start":{"line":12,"character":17},"end":{"line":12,"character":21}}}]
        """
        let linkResult = try decoder.decode(LSPDefinitionResult.self, from: Data(linkJSON.utf8))
        XCTAssertEqual(linkResult.locations.count, 1)
        XCTAssertEqual(linkResult.locations[0].uri, "jdt://contents/java.base/java.util/List.class")
        XCTAssertEqual(linkResult.locations[0].range.start.oneBasedLine, 13)
        XCTAssertEqual(linkResult.locations[0].range.start.oneBasedColumn, 18)
    }

    func testLSPClientCancelsInFlightRequestSendsCancelNotificationAndDiscardsLateReply() async throws {
        let transport = MockLSPTransport()
        let client = LSPClient(transport: transport)
        await client.start()

        let requestTask = Task<LSPDefinitionResult, Error> {
            try await client.sendRequest(
                method: "textDocument/definition",
                params: LSPTextDocumentPositionParams(
                    textDocument: LSPTextDocumentIdentifier(uri: "file:///App.java"),
                    position: LSPPosition(line: 1, character: 2)
                ),
                responseType: LSPDefinitionResult.self
            )
        }

        // Wait for the request message to be written to transport
        try await waitUntil { await transport.sentCount() >= 1 }

        // Cancel the Swift task; LSPClient must emit $/cancelRequest and throw CancellationError
        requestTask.cancel()
        do {
            _ = try await requestTask.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        }

        try await waitUntil { await transport.sentCount() >= 2 }
        let sentMessages = await transport.decodedSentJSON()
        XCTAssertEqual(sentMessages[0]["method"]?.stringValue, "textDocument/definition")
        let reqID = sentMessages[0]["id"]?.intValue
        XCTAssertEqual(sentMessages[1]["method"]?.stringValue, "$/cancelRequest")
        XCTAssertEqual(sentMessages[1]["params"]?["id"]?.intValue, reqID)

        // Late reply from server for cancelled ID must be ignored safely
        if let reqID {
            let lateReply = """
            {"jsonrpc":"2.0","id":\(reqID),"result":[{"uri":"file:///Late.java","range":{"start":{"line":0,"character":0},"end":{"line":0,"character":1}}}]}
            """
            transport.yieldIncoming(Data(lateReply.utf8))
        }

        // Subsequent request still succeeds normally
        let nextTask = Task<LSPDefinitionResult, Error> {
            try await client.sendRequest(
                method: "textDocument/definition",
                params: LSPTextDocumentPositionParams(
                    textDocument: LSPTextDocumentIdentifier(uri: "file:///App.java"),
                    position: LSPPosition(line: 2, character: 3)
                ),
                responseType: LSPDefinitionResult.self
            )
        }

        try await waitUntil { await transport.sentCount() >= 3 }
        let allSent = await transport.decodedSentJSON()
        let nextID = try XCTUnwrap(allSent.last?["id"]?.intValue)
        let okReply = """
        {"jsonrpc":"2.0","id":\(nextID),"result":[{"uri":"file:///Target.java","range":{"start":{"line":9,"character":4},"end":{"line":9,"character":8}}}]}
        """
        transport.yieldIncoming(Data(okReply.utf8))

        let result = try await nextTask.value
        XCTAssertEqual(result.locations.first?.uri, "file:///Target.java")
        XCTAssertEqual(result.locations.first?.range.start.oneBasedLine, 10)

        await client.stop()
    }

    func testLSPClientRespondsToServerRequests() async throws {
        let transport = MockLSPTransport()
        let client = LSPClient(transport: transport)
        await client.start()

        let serverReq = """
        {"jsonrpc":"2.0","id":42,"method":"window/workDoneProgress/create","params":{"token":"idx-1"}}
        """
        transport.yieldIncoming(Data(serverReq.utf8))

        try await waitUntil { await transport.sentCount() >= 1 }
        let sent = await transport.decodedSentJSON()
        XCTAssertEqual(sent[0]["id"]?.intValue, 42)
        XCTAssertEqual(sent[0]["result"], .null)

        await client.stop()
    }

    private func waitUntil(
        timeoutSeconds: TimeInterval = 2.0,
        condition: @escaping () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for async condition")
    }
}

private actor MockLSPTransportStorage {
    var sentPayloads: [Data] = []

    func append(_ data: Data) {
        sentPayloads.append(data)
    }

    func count() -> Int {
        sentPayloads.count
    }

    func all() -> [Data] {
        sentPayloads
    }
}

private final class MockLSPTransport: LSPTransport, @unchecked Sendable {
    let incomingMessages: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let storage = MockLSPTransportStorage()

    init() {
        var cont: AsyncStream<Data>.Continuation!
        self.incomingMessages = AsyncStream<Data> { c in
            cont = c
        }
        self.continuation = cont
    }

    func send(_ messageData: Data) async throws {
        await storage.append(messageData)
    }

    func close() async {
        continuation.finish()
    }

    func yieldIncoming(_ data: Data) {
        continuation.yield(data)
    }

    func sentCount() async -> Int {
        await storage.count()
    }

    func decodedSentJSON() async -> [JSONValue] {
        let decoder = JSONDecoder()
        let payloads = await storage.all()
        return payloads.compactMap { try? decoder.decode(JSONValue.self, from: $0) }
    }
}
