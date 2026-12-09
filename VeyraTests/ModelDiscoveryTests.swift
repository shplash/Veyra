import Foundation
import SwiftData
import XCTest
@testable import Veyra

final class ModelDiscoveryAdapterTests: XCTestCase {
    private let secretKey = "synthetic-key-SENTINEL-123"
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

    private func makeAdapter(reader: FakeCredentialReader? = nil) throws -> OpenAICompatibleAdapter {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockStreamProtocol.self]
        return try OpenAICompatibleAdapter(
            baseURL: baseURL,
            credentialReference: reference,
            credentials: reader ?? FakeCredentialReader(.success(Data(secretKey.utf8))),
            session: URLSession(configuration: configuration),
            timeout: ProviderRequestTimeout(seconds: 30)
        )
    }

    private func script(_ json: String, status: Int = 200) {
        var s = MockStreamProtocol.state.script
        s.status = status
        s.headers = ["Content-Type": "application/json"]
        s.chunks = [Data(json.utf8)]
        MockStreamProtocol.state.script = s
    }

    func testListModelsSendsAuthenticatedGetAndSortsNaturally() async throws {
        script(#"{"data":[{"id":"model-10"},{"id":"model-2"},{"id":"alpha"}]}"#)
        let models = try await makeAdapter().listModels()
        XCTAssertEqual(models, ["alpha", "model-2", "model-10"])
        let captured = try XCTUnwrap(MockStreamProtocol.state.captured.first)
        XCTAssertEqual(captured.request.httpMethod, "GET")
        XCTAssertEqual(captured.request.url?.absoluteString, "https://api.example.test/v1/models")
        XCTAssertEqual(captured.request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secretKey)")
        XCTAssertTrue(captured.body.isEmpty)
    }

    func testListModelsDropsDuplicatesBlanksControlCharactersAndOverlongIdentifiers() async throws {
        let long = String(repeating: "x", count: 201)
        script("{\"data\":[{\"id\":\"ok\"},{\"id\":\"ok\"},{\"id\":\"  \"},{\"id\":\"bad\\u0007id\"},{\"id\":\"\(long)\"},{\"id\":null},{}]}")
        let models = try await makeAdapter().listModels()
        XCTAssertEqual(models, ["ok"])
    }

    func testListModelsCapsTheNumberOfModels() async throws {
        let entries = (0..<2_500).map { "{\"id\":\"m\($0)\"}" }.joined(separator: ",")
        script("{\"data\":[\(entries)]}")
        let models = try await makeAdapter().listModels()
        XCTAssertEqual(models.count, OpenAICompatibleAdapter.maxModelCount)
    }

    func testListModelsRejectsAnOversizedBody() async throws {
        let padding = String(repeating: "a", count: OpenAICompatibleAdapter.maxModelListBytes + 10)
        script("{\"data\":[],\"pad\":\"\(padding)\"}")
        do {
            _ = try await makeAdapter().listModels()
            XCTFail("expected malformedResponse")
        } catch {
            XCTAssertEqual((error as? ProviderError)?.kind, .malformedResponse)
        }
    }

    func testListModelsMapsHTTPErrorsAndNeverEchoesTheBodyOrKey() async throws {
        for (status, kind) in [(401, ProviderErrorKind.authentication), (403, .authorisation), (404, .modelUnavailable), (429, .rateLimited), (500, .server)] {
            script("{\"error\":\"body-SENTINEL \(secretKey)\"}", status: status)
            do {
                _ = try await makeAdapter().listModels()
                XCTFail("expected failure for \(status)")
            } catch {
                let provider = try XCTUnwrap(error as? ProviderError)
                XCTAssertEqual(provider.kind, kind)
                XCTAssertFalse(provider.safeMessage.contains("SENTINEL"))
                XCTAssertFalse(String(describing: provider).contains(secretKey))
            }
        }
    }

    func testListModelsRejectsNonModelListJSON() async throws {
        for body in ["[]", "{}", #"{"data":"x"}"#, "not json"] {
            script(body)
            do {
                _ = try await makeAdapter().listModels()
                XCTFail("expected malformedResponse for \(body)")
            } catch {
                XCTAssertEqual((error as? ProviderError)?.kind, .malformedResponse, body)
            }
        }
    }

    func testListModelsRefusesRedirectsAndSendsNoSecondRequest() async throws {
        var s = MockStreamProtocol.state.script
        s.status = 307
        s.redirectTo = URL(string: "https://evil.example.test/models")
        MockStreamProtocol.state.script = s
        do {
            _ = try await makeAdapter().listModels()
            XCTFail("expected failure")
        } catch {
            XCTAssertNotNil(error as? ProviderError)
        }
        XCTAssertEqual(MockStreamProtocol.state.captured.count, 1)
        XCTAssertFalse(MockStreamProtocol.state.captured.contains { $0.request.url?.host == "evil.example.test" })
    }

    func testListModelsWithoutACredentialNeverReachesTheNetwork() async throws {
        let reader = FakeCredentialReader(.failure(KeychainCredentialError.itemNotFound))
        do {
            _ = try await makeAdapter(reader: reader).listModels()
            XCTFail("expected failure")
        } catch {
            XCTAssertEqual((error as? ProviderError)?.kind, .credentialUnavailable)
        }
        XCTAssertTrue(MockStreamProtocol.state.captured.isEmpty)
    }

    func testListModelsTransportFailureIsRetryable() async throws {
        var s = MockStreamProtocol.state.script
        s.failure = URLError(.notConnectedToInternet)
        MockStreamProtocol.state.script = s
        do {
            _ = try await makeAdapter().listModels()
            XCTFail("expected failure")
        } catch {
            let provider = try XCTUnwrap(error as? ProviderError)
            XCTAssertEqual(provider.kind, .transport)
            XCTAssertEqual(provider.retryability, .retryable)
        }
    }

    func testListModelsPropagatesCancellation() async throws {
        var s = MockStreamProtocol.state.script
        s.headers = ["Content-Type": "application/json"]
        s.hangAfterChunks = true
        MockStreamProtocol.state.script = s
        let adapter = try makeAdapter()
        let task = Task { try await adapter.listModels() }
        try await Task.sleep(for: .milliseconds(150))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertEqual((error as? ProviderError)?.kind, .cancelled)
        }
    }

    func testConnectionTestReportsReachableOrTheErrorKind() async throws {
        script(#"{"data":[]}"#)
        let okAdapter = try makeAdapter()
        let ok = await okAdapter.testConnection()
        guard case let .reachable(latency, authenticated) = ok else { return XCTFail("expected reachable") }
        XCTAssertGreaterThanOrEqual(latency, 0)
        XCTAssertTrue(authenticated)

        script("{}", status: 401)
        let badAdapter = try makeAdapter()
        let bad = await badAdapter.testConnection()
        XCTAssertEqual(bad, .rejected(kind: .authentication))
    }
}

@MainActor
final class ModelDiscoveryChatModelTests: XCTestCase {
    private final class DiscoverySource: ChatStreamSource, ProviderModelDiscovering {
        let ids: [UUID]
        var models: [UUID: [String]] = [:]
        var failure: Error?
        var gate: CheckedContinuation<Void, Never>?
        var holdNext = false
        var connection: ConnectionTestResult = .reachable(latencyMilliseconds: 42, authenticated: true)

        init(ids: [UUID]) { self.ids = ids }

        func accounts() throws -> [ChatAccountChoice] {
            ids.enumerated().map { ChatAccountChoice(id: $1, displayName: "A\($0)", problem: nil) }
        }

        func stream(accountID: UUID, request: ChatCompletionRequest) throws -> AsyncThrowingStream<ProviderStreamEvent, Error> {
            AsyncThrowingStream { _ in }
        }

        func discoverModels(accountID: UUID) async throws -> [String] {
            if holdNext {
                holdNext = false
                await withCheckedContinuation { gate = $0 }
            }
            if let failure { throw failure }
            return models[accountID] ?? []
        }

        func testConnection(accountID: UUID) async throws -> ConnectionTestResult {
            if let failure { throw failure }
            return connection
        }
    }

    private func makeModel(_ source: DiscoverySource) throws -> ChatSessionModel {
        let repository = SwiftDataRepository(container: try VeyraPersistence.makeContainer(inMemory: true))
        let conversation = try repository.createConversation(title: "T", projectID: nil)
        let model = ChatSessionModel(conversationID: conversation.id, store: repository, source: source)
        model.load()
        return model
    }

    func testRefreshModelsPopulatesTheListAndSummary() async throws {
        let id = UUID()
        let source = DiscoverySource(ids: [id])
        source.models[id] = ["a", "b"]
        let model = try makeModel(source)
        XCTAssertEqual(model.selectedAccountID, id)

        await model.refreshModels()

        XCTAssertEqual(model.availableModels, ["a", "b"])
        XCTAssertEqual(model.discoveryMessage, "2 models available.")
        XCTAssertFalse(model.isDiscoveringModels)
    }

    func testRefreshModelsFailureShowsASafeMessageAndClearsTheList() async throws {
        let id = UUID()
        let source = DiscoverySource(ids: [id])
        source.models[id] = ["a"]
        let model = try makeModel(source)
        await model.refreshModels()
        source.failure = ProviderError(kind: .authentication, retryability: .notRetryable, statusCode: 401)

        await model.refreshModels()

        XCTAssertTrue(model.availableModels.isEmpty)
        XCTAssertEqual(model.discoveryMessage, ProviderErrorKind.authentication.safeMessage)
    }

    func testEmptyListTellsTheUserToTypeAnIdentifier() async throws {
        let id = UUID()
        let model = try makeModel(DiscoverySource(ids: [id]))
        await model.refreshModels()
        XCTAssertEqual(model.discoveryMessage, "The provider returned no models. Enter an identifier by hand.")
    }

    func testChangingAccountWhileLoadingDiscardsTheLateResult() async throws {
        let first = UUID(), second = UUID()
        let source = DiscoverySource(ids: [first, second])
        source.models[first] = ["from-first"]
        source.models[second] = ["from-second"]
        let model = try makeModel(source)
        model.selectedAccountID = first
        source.holdNext = true
        let pending = Task { await model.refreshModels() }
        while source.gate == nil { await Task.yield() }

        model.selectedAccountID = second
        source.gate?.resume()
        await pending.value

        XCTAssertTrue(model.availableModels.isEmpty, "a result for the previous account must never appear under the new one")
        XCTAssertFalse(model.isDiscoveringModels)
        await model.refreshModels()
        XCTAssertEqual(model.availableModels, ["from-second"])
    }

    func testSwitchingAccountClearsTheOldModelList() async throws {
        let first = UUID(), second = UUID()
        let source = DiscoverySource(ids: [first, second])
        source.models[first] = ["x"]
        let model = try makeModel(source)
        model.selectedAccountID = first
        await model.refreshModels()
        XCTAssertEqual(model.availableModels, ["x"])
        model.selectedAccountID = second
        XCTAssertTrue(model.availableModels.isEmpty)
        XCTAssertNil(model.discoveryMessage)
    }

    func testRefreshWithoutAReadyAccountExplainsWhy() async throws {
        let source = DiscoverySource(ids: [UUID(), UUID()])
        let model = try makeModel(source)
        XCTAssertNil(model.selectedAccountID)
        await model.refreshModels()
        XCTAssertEqual(model.discoveryMessage, "Choose an account that is ready to use first.")
    }

    func testConnectionTestMessages() async throws {
        let id = UUID()
        let source = DiscoverySource(ids: [id])
        let model = try makeModel(source)
        await model.testConnection()
        XCTAssertEqual(model.discoveryMessage, "Connection works (42 ms).")
        source.connection = .rejected(kind: .rateLimited)
        await model.testConnection()
        XCTAssertEqual(model.discoveryMessage, ProviderErrorKind.rateLimited.safeMessage)
    }
}

final class ConversationFilterTests: XCTestCase {
    func testCleanTitleCollapsesWhitespaceTrimsAndRejectsBlank() {
        XCTAssertEqual(ConversationFilter.cleanTitle("  hello \n  world  "), "hello world")
        XCTAssertNil(ConversationFilter.cleanTitle("  \n\t "))
    }

    func testCleanTitleIsBoundedWithoutBreakingCharacters() {
        let long = String(repeating: "é", count: 500)
        let cleaned = ConversationFilter.cleanTitle(long)
        XCTAssertEqual(cleaned?.count, ConversationFilter.maxTitleLength)
    }

    func testMatchingIsCaseAndDiacriticInsensitive() {
        XCTAssertTrue(ConversationFilter.matches("Café Plans", "cafe"))
        XCTAssertTrue(ConversationFilter.matches("Café Plans", "PLANS"))
        XCTAssertFalse(ConversationFilter.matches("Café Plans", "tea"))
    }

    @MainActor
    func testApplyKeepsOrderAndTreatsBlankQueryAsNoFilter() throws {
        let repository = SwiftDataRepository(container: try VeyraPersistence.makeContainer(inMemory: true))
        _ = try repository.createConversation(title: "Alpha", projectID: nil)
        _ = try repository.createConversation(title: "Beta", projectID: nil)
        let context = ModelContext(repository.containerForTesting)
        let all = try context.fetch(FetchDescriptor<Conversation>(sortBy: [SortDescriptor(\.createdAt)]))
        XCTAssertEqual(ConversationFilter.apply("   ", to: all).map(\.title), ["Alpha", "Beta"])
        XCTAssertEqual(ConversationFilter.apply("bet", to: all).map(\.title), ["Beta"])
        XCTAssertTrue(ConversationFilter.apply("zzz", to: all).isEmpty)
    }
}
