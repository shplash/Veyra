import Foundation
import XCTest
@testable import Veyra

private final class MockNetworkState: @unchecked Sendable {
    struct Script {
        var status = 200
        var headers = ["Content-Type": "text/event-stream"]
        var chunks: [Data] = []
        var failure: URLError?
        var hangAfterChunks = false
        var redirectTo: URL?
    }

    struct Captured {
        let request: URLRequest
        let body: Data
    }

    private let lock = NSLock()
    private var _script = Script()
    private var _captured: [Captured] = []
    private var _onStart: (@Sendable () -> Void)?
    private var _onStop: (@Sendable () -> Void)?

    var script: Script {
        get { lock.withLock { _script } }
        set { lock.withLock { _script = newValue } }
    }

    var captured: [Captured] { lock.withLock { _captured } }

    var onStart: (@Sendable () -> Void)? {
        get { lock.withLock { _onStart } }
        set { lock.withLock { _onStart = newValue } }
    }

    var onStop: (@Sendable () -> Void)? {
        get { lock.withLock { _onStop } }
        set { lock.withLock { _onStop = newValue } }
    }

    func record(_ captured: Captured) {
        lock.withLock { _captured.append(captured) }
    }

    func reset() {
        lock.withLock {
            _script = Script()
            _captured = []
            _onStart = nil
            _onStop = nil
        }
    }
}

private final class MockStreamProtocol: URLProtocol, @unchecked Sendable {
    static let state = MockNetworkState()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let script = Self.state.script
        Self.state.record(.init(request: request, body: Self.readBody(request)))
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: script.status,
                httpVersion: "HTTP/1.1",
                headerFields: script.headers
              ) else { return }
        if let target = script.redirectTo {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in script.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        if script.hangAfterChunks {
            Self.state.onStart?()
            return
        }
        if let failure = script.failure {
            // Real networks deliver bytes before a later failure. Failing in the
            // same call lets URLSession raise the error ahead of buffered bytes.
            let delay: TimeInterval = script.chunks.isEmpty ? 0 : 0.2
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
                client?.urlProtocol(self, didFailWithError: failure)
            }
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        Self.state.onStop?()
    }

    private static func readBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private actor FakeCredentialReader: ProviderCredentialReading {
    private let result: Result<Data, Error>
    private(set) var readCount = 0
    private(set) var lastReference: CredentialReference?

    init(_ result: Result<Data, Error>) {
        self.result = result
    }

    func read(reference: CredentialReference) async throws -> Data {
        readCount += 1
        lastReference = reference
        return try result.get()
    }
}

final class OpenAICompatibleAdapterTests: XCTestCase {
    private let secretKey = "synthetic-key-SENTINEL-123"
    private let bodySentinel = "provider-error-body-SENTINEL"
    private let baseURL = URL(string: "https://api.example.test/v1")!
    private let reference = CredentialReference(rawValue: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")

    override func setUp() {
        super.setUp()
        MockStreamProtocol.state.reset()
    }

    override func tearDown() {
        MockStreamProtocol.state.reset()
        super.tearDown()
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockStreamProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func makeAdapter(
        reader: FakeCredentialReader? = nil,
        baseURL: URL? = nil
    ) throws -> (OpenAICompatibleAdapter, FakeCredentialReader) {
        let credentials = reader ?? FakeCredentialReader(.success(Data(secretKey.utf8)))
        let adapter = try OpenAICompatibleAdapter(
            baseURL: baseURL ?? self.baseURL,
            credentialReference: reference,
            credentials: credentials,
            session: makeSession(),
            timeout: ProviderRequestTimeout(seconds: 30)
        )
        return (adapter, credentials)
    }

    private var request: ChatCompletionRequest {
        ChatCompletionRequest(
            model: "test-model",
            messages: [
                ProviderChatMessage(role: .system, text: "Be brief."),
                ProviderChatMessage(role: .user, text: "Hello")
            ]
        )
    }

    private func sse(_ json: String) -> Data {
        Data("data: \(json)\n\n".utf8)
    }

    private func collect(
        _ stream: AsyncThrowingStream<ProviderStreamEvent, Error>
    ) async -> (events: [ProviderStreamEvent], error: ProviderError?) {
        var events: [ProviderStreamEvent] = []
        do {
            for try await event in stream {
                events.append(event)
            }
            return (events, nil)
        } catch {
            return (events, error as? ProviderError)
        }
    }

    private func textChunk(_ text: String) -> Data {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return sse(#"{"choices":[{"delta":{"content":"\#(escaped)"},"finish_reason":null}]}"#)
    }

    private let stopChunkJSON = #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#
    private let doneChunk = Data("data: [DONE]\n\n".utf8)

    // MARK: Request construction

    func testRequestTargetsChatCompletionsWithBearerHeaderAndStreamingBody() async throws {
        MockStreamProtocol.state.script.chunks = [sse(stopChunkJSON), doneChunk]
        let (adapter, credentials) = try makeAdapter()

        _ = await collect(adapter.streamChat(request))

        let captured = try XCTUnwrap(MockStreamProtocol.state.captured.first)
        XCTAssertEqual(captured.request.url?.absoluteString, "https://api.example.test/v1/chat/completions")
        XCTAssertEqual(captured.request.httpMethod, "POST")
        XCTAssertEqual(captured.request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secretKey)")
        XCTAssertEqual(captured.request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(captured.request.value(forHTTPHeaderField: "Accept"), "text/event-stream")
        XCTAssertEqual(captured.request.timeoutInterval, 30)
        XCTAssertFalse(captured.request.url?.absoluteString.contains(secretKey) ?? true)

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: captured.body) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "test-model")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual((body["stream_options"] as? [String: Any])?["include_usage"] as? Bool, true)
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(messages, [
            ["role": "system", "content": "Be brief."],
            ["role": "user", "content": "Hello"]
        ])
        XCTAssertFalse(String(decoding: captured.body, as: UTF8.self).contains(secretKey))
        let readCount = await credentials.readCount
        let lastReference = await credentials.lastReference
        XCTAssertEqual(readCount, 1)
        XCTAssertEqual(lastReference, reference)
    }

    func testBaseURLWithTrailingSlashProducesSinglePathSeparator() async throws {
        MockStreamProtocol.state.script.chunks = [sse(stopChunkJSON), doneChunk]
        let (adapter, _) = try makeAdapter(baseURL: URL(string: "https://gateway.example.test/openai/v1/")!)

        _ = await collect(adapter.streamChat(request))

        XCTAssertEqual(
            MockStreamProtocol.state.captured.first?.request.url?.absoluteString,
            "https://gateway.example.test/openai/v1/chat/completions"
        )
    }

    func testInsecureOrInvalidBaseURLIsRejectedAtConstruction() {
        let credentials = FakeCredentialReader(.success(Data()))
        XCTAssertThrowsError(try OpenAICompatibleAdapter(
            baseURL: URL(string: "http://api.example.test/v1")!,
            credentialReference: reference,
            credentials: credentials,
            session: makeSession(),
            timeout: ProviderRequestTimeout(seconds: 30)
        )) { error in
            XCTAssertEqual(error as? ProviderConfigurationError, .insecureBaseURL)
        }
    }

    func testEmptyModelOrMessagesFailBeforeAnyNetworkOrCredentialAccess() async throws {
        let (adapter, credentials) = try makeAdapter()

        let noModel = await collect(adapter.streamChat(ChatCompletionRequest(
            model: "  ",
            messages: [ProviderChatMessage(role: .user, text: "Hi")]
        )))
        let noMessages = await collect(adapter.streamChat(ChatCompletionRequest(model: "m", messages: [])))

        XCTAssertEqual(noModel.error?.kind, .invalidRequest)
        XCTAssertEqual(noMessages.error?.kind, .invalidRequest)
        XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
        let readCount = await credentials.readCount
        XCTAssertEqual(readCount, 0)
    }

    // MARK: Streaming behaviour

    func testStreamsTextUsageAndCompletionInOrder() async throws {
        MockStreamProtocol.state.script.chunks = [
            sse(#"{"choices":[{"delta":{"role":"assistant","content":""},"finish_reason":null}]}"#),
            textChunk("Hello"),
            textChunk(" w\u{00F6}rld \u{1F600}"),
            sse(stopChunkJSON),
            sse(#"{"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":7,"total_tokens":12,"prompt_tokens_details":{"cached_tokens":2}}}"#),
            doneChunk
        ]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [
            .textDelta("Hello"),
            .textDelta(" w\u{00F6}rld \u{1F600}"),
            .usage(TokenUsage(inputTokens: 5, outputTokens: 7, cachedInputTokens: 2, totalTokens: 12)),
            .completed(.completed)
        ])
    }

    func testMultibyteCharactersSplitAcrossNetworkChunksAreReassembled() async throws {
        let literal = Data("data: {\"choices\":[{\"delta\":{\"content\":\"caf\u{00E9} \u{1F600} \u{4E2D}\"},\"finish_reason\":null}]}\n\n".utf8)
        var chunks: [Data] = literal.map { Data([$0]) }
        chunks.append(sse(stopChunkJSON))
        chunks.append(doneChunk)
        MockStreamProtocol.state.script.chunks = chunks
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [.textDelta("caf\u{00E9} \u{1F600} \u{4E2D}"), .completed(.completed)])
    }

    func testMultipleEventsInOneChunkAreAllDelivered() async throws {
        let combined = textChunk("A") + textChunk("B") + textChunk("C") + sse(stopChunkJSON) + doneChunk
        MockStreamProtocol.state.script.chunks = [combined]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("A"), .textDelta("B"), .textDelta("C"), .completed(.completed)])
    }

    func testEventsAfterDoneAreIgnored() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("A"), sse(stopChunkJSON), doneChunk, textChunk("ignored")]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("A"), .completed(.completed)])
    }

    func testDoneWithoutFinishReasonCompletesNormally() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("A"), doneChunk]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [.textDelta("A"), .completed(.completed)])
    }

    func testDoneMarkerAloneCompletesAnEmptyResponse() async throws {
        MockStreamProtocol.state.script.chunks = [doneChunk]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [.completed(.completed)])
    }

    func testDoneMarkerSplitAcrossChunksStillTerminates() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("A")] + doneChunk.map { Data([$0]) } + [textChunk("late")]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("A"), .completed(.completed)])
    }

    func testStreamEndingWithoutDoneButWithFinishReasonCompletes() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("A"), sse(#"{"choices":[{"delta":{},"finish_reason":"length"}]}"#)]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [.textDelta("A"), .completed(.length)])
    }

    func testStreamEndingWithoutTerminalEventIsRetryableMalformedResponse() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("partial")]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("partial")])
        XCTAssertEqual(result.error, ProviderError(kind: .malformedResponse, retryability: .retryable))
    }

    func testTruncatedFinalEventIsNotDelivered() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("whole"), Data(#"data: {"choices":[{"delta":{"content":"cut"#.utf8)]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("whole")])
        XCTAssertEqual(result.error?.kind, .malformedResponse)
    }

    func testToolCallFragmentsAreAccumulatedAndCompletedBeforeFinish() async throws {
        MockStreamProtocol.state.script.chunks = [
            sse(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"get_weather","arguments":""}}]}}]}"#),
            sse(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"city\":"}}]}}]}"#),
            sse(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"Paris\"}"}}]}}]}"#),
            sse(#"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#),
            doneChunk
        ]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertNil(result.error)
        XCTAssertEqual(result.events, [
            .toolCallDelta(ToolCallDelta(index: 0, callIDFragment: "call_1", toolNameFragment: "get_weather", argumentsFragment: "")),
            .toolCallDelta(ToolCallDelta(index: 0, callIDFragment: nil, toolNameFragment: nil, argumentsFragment: "{\"city\":")),
            .toolCallDelta(ToolCallDelta(index: 0, callIDFragment: nil, toolNameFragment: nil, argumentsFragment: "\"Paris\"}")),
            .toolCallCompleted(CompletedToolCall(id: "call_1", name: "get_weather", argumentsJSON: "{\"city\":\"Paris\"}")),
            .completed(.toolCalls)
        ])
    }

    func testToolCallWithoutNameIsMalformed() async throws {
        MockStreamProtocol.state.script.chunks = [
            sse(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"arguments":"{}"}}]}}]}"#),
            sse(#"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#),
            doneChunk
        ]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error?.kind, .malformedResponse)
        XCTAssertFalse(result.events.contains(.completed(.toolCalls)))
    }

    func testContentFilterAndUnknownFinishReasonsAreMapped() async throws {
        for (raw, expected) in [
            ("content_filter", ProviderFinishReason.contentFiltered),
            ("something_new", ProviderFinishReason.provider("something_new"))
        ] {
            MockStreamProtocol.state.reset()
            MockStreamProtocol.state.script.chunks = [sse(#"{"choices":[{"delta":{},"finish_reason":"\#(raw)"}]}"#), doneChunk]
            let (adapter, _) = try makeAdapter()

            let result = await collect(adapter.streamChat(request))

            XCTAssertEqual(result.events, [.completed(expected)], raw)
        }
    }

    // MARK: Malformed responses

    func testMalformedJSONEventFailsStreamAfterEarlierText() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("ok"), sse("{not json"), textChunk("never")]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("ok")])
        XCTAssertEqual(result.error, ProviderError(kind: .malformedResponse, retryability: .notRetryable))
    }

    func testInvalidUTF8InStreamFailsAsMalformedResponse() async throws {
        MockStreamProtocol.state.script.chunks = [Data([0x64, 0x61, 0x74, 0x61, 0x3A, 0x20, 0xFF, 0x0A, 0x0A])]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error?.kind, .malformedResponse)
    }

    func testJSONContentTypeOnSuccessIsRejectedAsMalformed() async throws {
        MockStreamProtocol.state.script.headers = ["Content-Type": "application/json"]
        MockStreamProtocol.state.script.chunks = [Data(#"{"choices":[]}"#.utf8)]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error?.kind, .malformedResponse)
        XCTAssertTrue(result.events.isEmpty)
    }

    func testInStreamErrorObjectFailsWithoutExposingItsBody() async throws {
        MockStreamProtocol.state.script.chunks = [sse(#"{"error":{"message":"\#(bodySentinel)"}}"#)]
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error?.kind, .server)
        XCTAssertFalse(String(reflecting: result.error as Any).contains(bodySentinel))
    }

    // MARK: HTTP errors

    func testHTTPStatusesMapToTypedErrorsAndNeverExposeBodies() async throws {
        let cases: [(Int, ProviderErrorKind, Retryability)] = [
            (400, .invalidRequest, .notRetryable),
            (401, .authentication, .notRetryable),
            (403, .authorisation, .notRetryable),
            (404, .modelUnavailable, .notRetryable),
            (408, .timeout, .retryable),
            (422, .invalidRequest, .notRetryable),
            (429, .rateLimited, .retryable),
            (500, .server, .retryable),
            (503, .server, .retryable),
            (302, .unknown, .notRetryable)
        ]
        for (status, kind, retryability) in cases {
            MockStreamProtocol.state.reset()
            MockStreamProtocol.state.script.status = status
            MockStreamProtocol.state.script.headers = ["Content-Type": "application/json"]
            MockStreamProtocol.state.script.chunks = [Data(#"{"error":{"message":"\#(bodySentinel) \#(secretKey)"}}"#.utf8)]
            let (adapter, _) = try makeAdapter()

            let result = await collect(adapter.streamChat(request))

            XCTAssertEqual(result.error, ProviderError(kind: kind, retryability: retryability, statusCode: status), "status \(status)")
            XCTAssertTrue(result.events.isEmpty)
            let rendered = String(reflecting: result.error as Any) + (result.error?.safeMessage ?? "")
            XCTAssertFalse(rendered.contains(bodySentinel))
            XCTAssertFalse(rendered.contains(secretKey))
        }
    }

    func testRedirectIsNeverFollowedSoTheKeyCannotReachAnotherHost() async throws {
        MockStreamProtocol.state.script.status = 307
        MockStreamProtocol.state.script.redirectTo = URL(string: "https://other.example.test/capture")!
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        let hosts = MockStreamProtocol.state.captured.compactMap { $0.request.url?.host }
        XCTAssertEqual(hosts, ["api.example.test"])
        XCTAssertNotNil(result.error)
        XCTAssertTrue(result.events.isEmpty)
    }

    func testTransportFailuresMapToRetryableTypedErrors() async throws {
        for (code, kind) in [
            (URLError.Code.notConnectedToInternet, ProviderErrorKind.transport),
            (.networkConnectionLost, .transport),
            (.timedOut, .timeout)
        ] {
            MockStreamProtocol.state.reset()
            MockStreamProtocol.state.script.failure = URLError(code)
            let (adapter, _) = try makeAdapter()

            let result = await collect(adapter.streamChat(request))

            XCTAssertEqual(result.error, ProviderError(kind: kind, retryability: .retryable), "\(code)")
        }
    }

    func testConnectionDroppedMidStreamKeepsEarlierTextAndFails() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("before")]
        MockStreamProtocol.state.script.failure = URLError(.networkConnectionLost)
        let (adapter, _) = try makeAdapter()

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.events, [.textDelta("before")])
        XCTAssertEqual(result.error?.kind, .transport)
        XCTAssertFalse(result.events.contains(where: { if case .completed = $0 { true } else { false } }))
    }

    // MARK: Credentials

    func testMissingCredentialFailsBeforeAnyNetworkRequest() async throws {
        let reader = FakeCredentialReader(.failure(KeychainCredentialError.itemNotFound))
        let (adapter, credentials) = try makeAdapter(reader: reader)

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error, ProviderError(kind: .credentialUnavailable, retryability: .notRetryable))
        XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
        let readCount = await credentials.readCount
        XCTAssertEqual(readCount, 1)
    }

    func testLockedOrUnavailableKeychainIsRetryableAndMakesNoRequest() async throws {
        for failure in [KeychainCredentialError.interactionNotAllowed, .unavailable] {
            MockStreamProtocol.state.reset()
            let (adapter, _) = try makeAdapter(reader: FakeCredentialReader(.failure(failure)))

            let result = await collect(adapter.streamChat(request))

            XCTAssertEqual(result.error, ProviderError(kind: .credentialUnavailable, retryability: .retryable))
            XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
        }
    }

    func testUnexpectedCredentialErrorIsNotSurfacedAndMakesNoRequest() async throws {
        struct Leaky: Error, CustomStringConvertible { var description: String { "leaky-SENTINEL" } }
        let (adapter, _) = try makeAdapter(reader: FakeCredentialReader(.failure(Leaky())))

        let result = await collect(adapter.streamChat(request))

        XCTAssertEqual(result.error?.kind, .credentialUnavailable)
        XCTAssertFalse(String(reflecting: result.error as Any).contains("leaky-SENTINEL"))
        XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
    }

    func testUnusableStoredKeysAreRejectedWithoutARequest() async throws {
        let unusable: [Data] = [
            Data(),
            Data("   \n".utf8),
            Data("key\r\nX-Injected: 1".utf8),
            Data("key with space".utf8),
            Data([0x6B, 0xFF, 0x79]),
            Data("k\u{00E9}y".utf8)
        ]
        for data in unusable {
            MockStreamProtocol.state.reset()
            let (adapter, _) = try makeAdapter(reader: FakeCredentialReader(.success(data)))

            let result = await collect(adapter.streamChat(request))

            XCTAssertEqual(result.error?.kind, .credentialUnavailable, "\(Array(data))")
            XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
        }
    }

    func testKeyWithSurroundingWhitespaceIsTrimmedInHeader() async throws {
        MockStreamProtocol.state.script.chunks = [sse(stopChunkJSON), doneChunk]
        let reader = FakeCredentialReader(.success(Data("  \(secretKey)\n".utf8)))
        let (adapter, _) = try makeAdapter(reader: reader)

        _ = await collect(adapter.streamChat(request))

        XCTAssertEqual(
            MockStreamProtocol.state.captured.first?.request.value(forHTTPHeaderField: "Authorization"),
            "Bearer \(secretKey)"
        )
    }

    // MARK: Cancellation

    func testCancellingConsumerStopsTheNetworkRequestAndNeverCompletes() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("partial")]
        MockStreamProtocol.state.script.hangAfterChunks = true
        let started = expectation(description: "request started")
        let stopped = expectation(description: "request stopped")
        MockStreamProtocol.state.onStart = { started.fulfill() }
        MockStreamProtocol.state.onStop = { stopped.fulfill() }
        let (adapter, _) = try makeAdapter()
        let stream = adapter.streamChat(request)

        let consumer = Task { () -> Bool in
            var sawCompleted = false
            do {
                for try await event in stream {
                    if case .completed = event { sawCompleted = true }
                }
            } catch {
                return sawCompleted
            }
            return sawCompleted
        }
        await fulfillment(of: [started], timeout: 5)
        consumer.cancel()
        await fulfillment(of: [stopped], timeout: 5)

        let sawCompleted = await consumer.value
        XCTAssertFalse(sawCompleted)
    }

    func testStoppingIterationEarlyStopsTheNetworkRequest() async throws {
        MockStreamProtocol.state.script.chunks = [textChunk("first")]
        MockStreamProtocol.state.script.hangAfterChunks = true
        let stopped = expectation(description: "request stopped")
        MockStreamProtocol.state.onStop = { stopped.fulfill() }
        let (adapter, _) = try makeAdapter()

        var received: [ProviderStreamEvent] = []
        for try await event in adapter.streamChat(request) {
            received.append(event)
            break
        }
        await fulfillment(of: [stopped], timeout: 5)

        XCTAssertEqual(received, [.textDelta("first")])
    }

    func testErrorMappingTreatsCancellationAsNonRetryableCancelled() {
        XCTAssertEqual(
            OpenAICompatibleAdapter.providerError(from: CancellationError()),
            ProviderError(kind: .cancelled, retryability: .notRetryable)
        )
        XCTAssertEqual(
            OpenAICompatibleAdapter.providerError(from: URLError(.cancelled)),
            ProviderError(kind: .cancelled, retryability: .notRetryable)
        )
    }
}
