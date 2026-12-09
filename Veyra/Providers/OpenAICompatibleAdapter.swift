import Foundation

protocol ProviderCredentialReading: Sendable {
    func read(reference: CredentialReference) async throws -> Data
}

extension KeychainCredentialStore: ProviderCredentialReading {}

struct ProviderChatMessage: Equatable, Sendable {
    enum Role: String, Equatable, Sendable {
        case system
        case user
        case assistant
    }

    let role: Role
    let text: String
}

struct ChatCompletionRequest: Equatable, Sendable {
    let model: String
    let messages: [ProviderChatMessage]
}

struct OpenAICompatibleAdapter: Sendable {
    private let baseURL: URL
    private let credentialReference: CredentialReference
    private let credentials: any ProviderCredentialReading
    private let session: URLSession
    private let timeout: ProviderRequestTimeout

    init(
        baseURL: URL,
        credentialReference: CredentialReference,
        credentials: any ProviderCredentialReading,
        session: URLSession,
        timeout: ProviderRequestTimeout
    ) throws {
        try CustomProviderURL.validate(baseURL)
        self.baseURL = baseURL
        self.credentialReference = credentialReference
        self.credentials = credentials
        self.session = session
        self.timeout = timeout
    }

    func streamChat(_ request: ChatCompletionRequest) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(request, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.providerError(from: error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Lists model identifiers from `GET {base}/models`. Bounded in size, never follows redirects.
    func listModels() async throws -> [String] {
        do {
            let apiKey = try await loadAPIKey()
            var request = URLRequest(url: baseURL.appendingPathComponent("models"))
            request.httpMethod = "GET"
            request.timeoutInterval = TimeInterval(timeout.duration.components.seconds)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (bytes, response) = try await session.bytes(for: request, delegate: RefuseRedirects())
            guard let http = response as? HTTPURLResponse else {
                throw ProviderError(kind: .malformedResponse, retryability: .unknown)
            }
            guard (200...299).contains(http.statusCode) else {
                throw Self.error(forStatus: http.statusCode)
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > Self.maxModelListBytes {
                    throw ProviderError(kind: .malformedResponse, retryability: .notRetryable)
                }
            }
            return try Self.decodeModelIdentifiers(data)
        } catch {
            throw Self.providerError(from: error)
        }
    }

    func testConnection() async -> ConnectionTestResult {
        let started = ContinuousClock.now
        do {
            _ = try await listModels()
            let elapsed = ContinuousClock.now - started
            let milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            return .reachable(latencyMilliseconds: milliseconds, authenticated: true)
        } catch {
            return .rejected(kind: Self.providerError(from: error).kind)
        }
    }

    static let maxModelListBytes = 2_000_000
    static let maxModelCount = 2_000
    static let maxModelIdentifierLength = 200

    static func decodeModelIdentifiers(_ data: Data) throws -> [String] {
        struct Entry: Decodable { let id: String? }
        struct List: Decodable { let data: [Entry]? }
        guard let list = try? JSONDecoder().decode(List.self, from: data), let entries = list.data else {
            throw ProviderError(kind: .malformedResponse, retryability: .notRetryable)
        }
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            guard let id = entry.id?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty, id.count <= maxModelIdentifierLength,
                  !id.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  seen.insert(id).inserted else { continue }
            result.append(id)
            if result.count >= maxModelCount { break }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func urlRequest(for request: ChatCompletionRequest, apiKey: String) throws -> URLRequest {
        try validate(request)
        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("chat").appendingPathComponent("completions"))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = TimeInterval(timeout.duration.components.seconds)
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        urlRequest.httpBody = try JSONEncoder().encode(WireRequest(request))
        return urlRequest
    }

    private func validate(_ request: ChatCompletionRequest) throws {
        guard !request.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !request.messages.isEmpty else {
            throw ProviderError(kind: .invalidRequest, retryability: .notRetryable)
        }
    }

    private func run(
        _ request: ChatCompletionRequest,
        continuation: AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation
    ) async throws {
        try validate(request)
        let apiKey = try await loadAPIKey()
        let httpRequest = try urlRequest(for: request, apiKey: apiKey)
        let (bytes, response) = try await session.bytes(for: httpRequest, delegate: RefuseRedirects())
        guard let http = response as? HTTPURLResponse else {
            throw ProviderError(kind: .malformedResponse, retryability: .unknown)
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.error(forStatus: http.statusCode)
        }
        if http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("json") == true {
            throw ProviderError(kind: .malformedResponse, retryability: .notRetryable, statusCode: http.statusCode)
        }

        var parser = SSEParser()
        var state = StreamState()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard let event = try parser.consume(byte) else { continue }
            if try handle(event, state: &state, continuation: continuation) {
                return
            }
        }
        try Task.checkCancellation()
        guard state.finishReason != nil else {
            throw ProviderError(kind: .malformedResponse, retryability: .retryable)
        }
        try complete(state: &state, continuation: continuation)
    }

    private func loadAPIKey() async throws -> String {
        let data: Data
        do {
            data = try await credentials.read(reference: credentialReference)
        } catch let error as KeychainCredentialError {
            switch error {
            case .interactionNotAllowed, .unavailable:
                throw ProviderError(kind: .credentialUnavailable, retryability: .retryable)
            default:
                throw ProviderError(kind: .credentialUnavailable, retryability: .notRetryable)
            }
        } catch {
            throw ProviderError(kind: .credentialUnavailable, retryability: .notRetryable)
        }
        guard let key = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty,
              key.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else {
            throw ProviderError(kind: .credentialUnavailable, retryability: .notRetryable)
        }
        return key
    }

    private func handle(
        _ event: SSEEvent,
        state: inout StreamState,
        continuation: AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation
    ) throws -> Bool {
        let payload = event.data.trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            try complete(state: &state, continuation: continuation)
            return true
        }
        let chunk: WireChunk
        do {
            chunk = try JSONDecoder().decode(WireChunk.self, from: Data(payload.utf8))
        } catch {
            throw ProviderError(kind: .malformedResponse, retryability: .notRetryable)
        }
        if chunk.error != nil {
            throw ProviderError(kind: .server, retryability: .unknown)
        }
        if let choice = chunk.choices?.first {
            if let content = choice.delta?.content, !content.isEmpty {
                continuation.yield(.textDelta(content))
            }
            for call in choice.delta?.toolCalls ?? [] {
                let index = call.index ?? 0
                state.accumulate(call, index: index)
                continuation.yield(.toolCallDelta(ToolCallDelta(
                    index: index,
                    callIDFragment: call.id,
                    toolNameFragment: call.function?.name,
                    argumentsFragment: call.function?.arguments
                )))
            }
            if let reason = choice.finishReason {
                state.finishReason = Self.finishReason(reason)
            }
        }
        if let usage = chunk.usage {
            continuation.yield(.usage(TokenUsage(
                inputTokens: usage.promptTokens,
                outputTokens: usage.completionTokens,
                cachedInputTokens: usage.promptTokensDetails?.cachedTokens,
                totalTokens: usage.totalTokens
            )))
        }
        return false
    }

    private func complete(
        state: inout StreamState,
        continuation: AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation
    ) throws {
        for call in try state.completedToolCalls() {
            continuation.yield(.toolCallCompleted(call))
        }
        continuation.yield(.completed(state.finishReason ?? .completed))
    }

    static func finishReason(_ raw: String) -> ProviderFinishReason {
        switch raw {
        case "stop": .completed
        case "length": .length
        case "tool_calls", "function_call": .toolCalls
        case "content_filter": .contentFiltered
        default: .provider(raw)
        }
    }

    static func error(forStatus status: Int) -> ProviderError {
        switch status {
        case 401: ProviderError(kind: .authentication, retryability: .notRetryable, statusCode: status)
        case 403: ProviderError(kind: .authorisation, retryability: .notRetryable, statusCode: status)
        case 404: ProviderError(kind: .modelUnavailable, retryability: .notRetryable, statusCode: status)
        case 408: ProviderError(kind: .timeout, retryability: .retryable, statusCode: status)
        case 429: ProviderError(kind: .rateLimited, retryability: .retryable, statusCode: status)
        case 400, 405, 409, 413, 415, 422:
            ProviderError(kind: .invalidRequest, retryability: .notRetryable, statusCode: status)
        case 500...599: ProviderError(kind: .server, retryability: .retryable, statusCode: status)
        default: ProviderError(kind: .unknown, retryability: .notRetryable, statusCode: status)
        }
    }

    static func providerError(from error: Error) -> ProviderError {
        if let error = error as? ProviderError { return error }
        if error is CancellationError { return ProviderError(kind: .cancelled, retryability: .notRetryable) }
        if error is SSEParserError { return ProviderError(kind: .malformedResponse, retryability: .notRetryable) }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: return ProviderError(kind: .cancelled, retryability: .notRetryable)
            case .timedOut: return ProviderError(kind: .timeout, retryability: .retryable)
            default: return ProviderError(kind: .transport, retryability: .retryable)
            }
        }
        return ProviderError(kind: .unknown, retryability: .unknown)
    }
}

private final class RefuseRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct StreamState {
    var finishReason: ProviderFinishReason?
    private var calls: [Int: (id: String, name: String, arguments: String)] = [:]

    mutating func accumulate(_ chunk: WireToolCall, index: Int) {
        var current = calls[index] ?? (id: "", name: "", arguments: "")
        current.id += chunk.id ?? ""
        current.name += chunk.function?.name ?? ""
        current.arguments += chunk.function?.arguments ?? ""
        calls[index] = current
    }

    func completedToolCalls() throws -> [CompletedToolCall] {
        try calls.keys.sorted().map { index in
            guard let call = calls[index], !call.id.isEmpty, !call.name.isEmpty else {
                throw ProviderError(kind: .malformedResponse, retryability: .notRetryable)
            }
            return CompletedToolCall(id: call.id, name: call.name, argumentsJSON: call.arguments)
        }
    }
}

private struct WireRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct StreamOptions: Encodable {
        let includeUsage = true

        enum CodingKeys: String, CodingKey {
            case includeUsage = "include_usage"
        }
    }

    let model: String
    let messages: [Message]
    let stream = true
    let streamOptions = StreamOptions()

    init(_ request: ChatCompletionRequest) {
        model = request.model
        messages = request.messages.map { Message(role: $0.role.rawValue, content: $0.text) }
    }

    enum CodingKeys: String, CodingKey {
        case model, messages, stream
        case streamOptions = "stream_options"
    }
}

private struct WireChunk: Decodable {
    struct Choice: Decodable {
        let delta: Delta?
        let finishReason: String?

        enum CodingKeys: String, CodingKey {
            case delta
            case finishReason = "finish_reason"
        }
    }

    struct Delta: Decodable {
        let content: String?
        let toolCalls: [WireToolCall]?

        enum CodingKeys: String, CodingKey {
            case content
            case toolCalls = "tool_calls"
        }
    }

    struct Usage: Decodable {
        struct Details: Decodable {
            let cachedTokens: Int?

            enum CodingKeys: String, CodingKey {
                case cachedTokens = "cached_tokens"
            }
        }

        let promptTokens: Int?
        let completionTokens: Int?
        let totalTokens: Int?
        let promptTokensDetails: Details?

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
            case totalTokens = "total_tokens"
            case promptTokensDetails = "prompt_tokens_details"
        }
    }

    struct ErrorBody: Decodable {}

    let choices: [Choice]?
    let usage: Usage?
    let error: ErrorBody?
}

private struct WireToolCall: Decodable {
    struct Function: Decodable {
        let name: String?
        let arguments: String?
    }

    let index: Int?
    let id: String?
    let function: Function?
}
