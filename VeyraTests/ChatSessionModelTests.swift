import Foundation
import SwiftData
import XCTest
@testable import Veyra

private final class TerminationLog: @unchecked Sendable {
    private let lock = NSLock()
    private var terminated: Set<Int> = []

    func mark(_ index: Int) {
        lock.withLock { _ = terminated.insert(index) }
    }

    func contains(_ index: Int) -> Bool {
        lock.withLock { terminated.contains(index) }
    }
}

@MainActor
private final class FakeStreamSource: ChatStreamSource {
    var choices: [ChatAccountChoice] = []
    var accountsError: Error?
    var streamError: Error?
    private(set) var requests: [ChatCompletionRequest] = []
    private(set) var continuations: [AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation] = []
    let termination = TerminationLog()

    func accounts() throws -> [ChatAccountChoice] {
        if let accountsError { throw accountsError }
        return choices
    }

    func stream(accountID: UUID, request: ChatCompletionRequest) throws -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        if let streamError { throw streamError }
        requests.append(request)
        let index = continuations.count
        let log = termination
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in log.mark(index) }
            self.continuations.append(continuation)
        }
    }
}

@MainActor
private final class FailingMessageStore: MessageRepository {
    let base: SwiftDataRepository
    var failAppendForRole: MessageRole?
    var failLoad = false

    init(base: SwiftDataRepository) {
        self.base = base
    }

    func appendMessage(conversationID: UUID, role: MessageRole, kind: MessageKind, body: String) throws -> MessageRecord {
        if failAppendForRole == role { throw RepositoryError.persistenceFailed }
        return try base.appendMessage(conversationID: conversationID, role: role, kind: kind, body: body)
    }

    func messages(conversationID: UUID) throws -> [MessageRecord] {
        if failLoad { throw RepositoryError.persistenceFailed }
        return try base.messages(conversationID: conversationID)
    }

    func deleteMessage(id: UUID) throws {
        try base.deleteMessage(id: id)
    }
}

@MainActor
final class ChatSessionModelTests: XCTestCase {
    private let accountID = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!

    private func makeRepository() throws -> (SwiftDataRepository, UUID) {
        let container = try VeyraPersistence.makeContainer(inMemory: true)
        let repository = SwiftDataRepository(container: container)
        let conversation = try repository.createConversation(title: "Test", projectID: nil)
        return (repository, conversation.id)
    }

    private func makeModel(
        store: (any MessageRepository)? = nil,
        repository: SwiftDataRepository,
        conversationID: UUID,
        source: FakeStreamSource
    ) -> ChatSessionModel {
        ChatSessionModel(conversationID: conversationID, store: store ?? repository, source: source)
    }

    private func readySource() -> FakeStreamSource {
        let source = FakeStreamSource()
        source.choices = [ChatAccountChoice(id: accountID, displayName: "Account", problem: nil)]
        return source
    }

    private func started(_ model: ChatSessionModel, draft: String = "Hello") {
        model.load()
        model.modelIdentifier = "test-model"
        model.draft = draft
        model.send()
    }

    private func until(_ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            if ContinuousClock.now > deadline { return false }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(1))
        }
        return true
    }

    private func bodies(_ repository: SwiftDataRepository, _ id: UUID) throws -> [String] {
        try repository.messages(conversationID: id).map(\.body)
    }

    // MARK: Success and incremental updates

    func testStreamedResponseUpdatesIncrementallyThenPersistsOnce() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)

        started(model)
        XCTAssertTrue(model.isStreaming)
        XCTAssertEqual(model.messages.map(\.body), ["Hello"])
        XCTAssertEqual(model.messages.map(\.role), [.user])

        source.continuations[0].yield(.textDelta("Hel"))
        let sawFirst = await until { model.streamingText == "Hel" }
        XCTAssertTrue(sawFirst)
        XCTAssertEqual(try bodies(repository, id), ["Hello"], "nothing is persisted until the stream ends")

        source.continuations[0].yield(.textDelta("lo there"))
        let sawSecond = await until { model.streamingText == "Hello there" }
        XCTAssertTrue(sawSecond)

        source.continuations[0].yield(.completed(.completed))
        source.continuations[0].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello", "Hello there"])
        XCTAssertEqual(model.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(model.streamingText, "")
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.noticeMessage)
        XCTAssertEqual(model.draft, "")
    }

    func testRequestCarriesTheModelAndTheFullOrderedHistory() async throws {
        let (repository, id) = try makeRepository()
        _ = try repository.appendMessage(conversationID: id, role: .user, kind: .text, body: "first")
        _ = try repository.appendMessage(conversationID: id, role: .assistant, kind: .text, body: "reply")
        _ = try repository.appendMessage(conversationID: id, role: .tool, kind: .tool, body: "tool output")
        _ = try repository.appendMessage(conversationID: id, role: .user, kind: .image, body: "image placeholder")
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)

        started(model, draft: "  second  ")

        let request = try XCTUnwrap(source.requests.first)
        XCTAssertEqual(request.model, "test-model")
        XCTAssertEqual(request.messages, [
            ProviderChatMessage(role: .user, text: "first"),
            ProviderChatMessage(role: .assistant, text: "reply"),
            ProviderChatMessage(role: .user, text: "second")
        ])
        source.continuations[0].finish()
    }

    func testFinishReasonLengthKeepsTheTextAndExplainsTheCutOff() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].yield(.textDelta("cut"))
        source.continuations[0].yield(.completed(.length))
        source.continuations[0].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello", "cut"])
        XCTAssertEqual(model.noticeMessage, "The response was cut off by the model's length limit.")
        XCTAssertNil(model.errorMessage)
    }

    // MARK: Empty, incomplete, failed

    func testEmptyStreamPersistsNoAssistantMessageAndReportsIt() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].yield(.completed(.completed))
        source.continuations[0].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertEqual(model.errorMessage, ChatError.emptyResponse.errorDescription)
        XCTAssertTrue(model.canRetry)
    }

    func testToolCallOnlyResponseIsReportedAsUnsupportedNotEmpty() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].yield(.toolCallDelta(ToolCallDelta(index: 0, callIDFragment: "c", toolNameFragment: "t", argumentsFragment: "{}")))
        source.continuations[0].yield(.completed(.toolCalls))
        source.continuations[0].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertEqual(model.errorMessage, ChatError.toolCallsUnsupported.errorDescription)
    }

    func testProviderErrorBeforeAnyTextKeepsOnlyTheUserMessageAndShowsASafeMessage() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].finish(throwing: ProviderError(kind: .authentication, retryability: .notRetryable, statusCode: 401))
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertEqual(model.errorMessage, ProviderErrorKind.authentication.safeMessage)
        XCTAssertTrue(model.canRetry)
        XCTAssertEqual(model.streamingText, "")
    }

    func testFailureAfterPartialTextKeepsThePartialResponseAndTheError() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].yield(.textDelta("partial answer"))
        let sawText = await until { model.streamingText == "partial answer" }
        XCTAssertTrue(sawText)
        source.continuations[0].finish(throwing: ProviderError(kind: .transport, retryability: .retryable))
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["Hello", "partial answer"])
        XCTAssertEqual(model.errorMessage, ProviderErrorKind.transport.safeMessage + " The partial response was kept.")
        XCTAssertFalse(model.canRetry, "the last message is now the partial assistant reply")
    }

    func testUnknownErrorsNeverEchoTheirDescription() async throws {
        struct Leaky: Error, CustomStringConvertible { var description: String { "leaky-SENTINEL-key" } }
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        source.continuations[0].finish(throwing: Leaky())
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(model.errorMessage, ProviderErrorKind.unknown.safeMessage)
        XCTAssertFalse((model.errorMessage ?? "").contains("SENTINEL"))
    }

    // MARK: Cancellation and stale streams

    func testStopKeepsThePartialTextAndTerminatesTheUnderlyingStream() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)
        source.continuations[0].yield(.textDelta("so far"))
        let sawText = await until { model.streamingText == "so far" }
        XCTAssertTrue(sawText)

        model.stop()

        XCTAssertFalse(model.isStreaming)
        XCTAssertEqual(model.streamingText, "")
        XCTAssertEqual(try bodies(repository, id), ["Hello", "so far"])
        XCTAssertEqual(model.noticeMessage, "Stopped. The partial response was kept.")
        XCTAssertNil(model.errorMessage)
        let terminated = await until { source.termination.contains(0) }
        XCTAssertTrue(terminated, "cancelling the consumer must terminate the producing stream")
    }

    func testStopBeforeAnyTextPersistsNothingAndAllowsRetry() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)

        model.stop()

        XCTAssertFalse(model.isStreaming)
        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.noticeMessage)
        XCTAssertTrue(model.canRetry)
        let terminated = await until { source.termination.contains(0) }
        XCTAssertTrue(terminated)
    }

    func testEventsFromAStoppedStreamNeverReachALaterStream() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model, draft: "one")
        source.continuations[0].yield(.textDelta("A1"))
        let sawFirst = await until { model.streamingText == "A1" }
        XCTAssertTrue(sawFirst)
        model.stop()

        model.draft = "two"
        model.send()
        XCTAssertEqual(source.continuations.count, 2)
        source.continuations[0].yield(.textDelta("STALE"))
        source.continuations[0].finish(throwing: ProviderError(kind: .server, retryability: .retryable))
        source.continuations[1].yield(.textDelta("B1"))
        let sawSecond = await until { model.streamingText == "B1" }
        XCTAssertTrue(sawSecond)
        source.continuations[1].yield(.completed(.completed))
        source.continuations[1].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["one", "A1", "two", "B1"])
        XCTAssertNil(model.errorMessage, "a late failure of the stopped stream must not surface")
    }

    func testSecondSendWhileStreamingIsIgnored() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model, draft: "one")

        model.draft = "two"
        model.send()
        model.retry()

        XCTAssertEqual(source.requests.count, 1)
        XCTAssertEqual(try bodies(repository, id), ["one"])
        XCTAssertEqual(model.draft, "two")
        source.continuations[0].finish()
    }

    func testRetryResendsTheSameHistoryWithoutDuplicatingTheUserMessage() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model, draft: "question")
        source.continuations[0].finish(throwing: ProviderError(kind: .server, retryability: .retryable, statusCode: 503))
        let failed = await until { !model.isStreaming }
        XCTAssertTrue(failed)
        XCTAssertNotNil(model.errorMessage)

        model.retry()
        XCTAssertNil(model.errorMessage)
        source.continuations[1].yield(.textDelta("answer"))
        source.continuations[1].yield(.completed(.completed))
        source.continuations[1].finish()
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(try bodies(repository, id), ["question", "answer"])
        XCTAssertEqual(source.requests.map(\.messages), [
            [ProviderChatMessage(role: .user, text: "question")],
            [ProviderChatMessage(role: .user, text: "question")]
        ])
    }

    func testLeavingTheScreenStopsTheStreamAndKeepsPartialText() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        started(model)
        source.continuations[0].yield(.textDelta("half"))
        let sawText = await until { model.streamingText == "half" }
        XCTAssertTrue(sawText)

        model.stop()
        model.stop()

        XCTAssertEqual(try bodies(repository, id), ["Hello", "half"], "stopping twice must not duplicate the message")
    }

    // MARK: Validation, selection and storage failures

    func testNothingIsSentOrSavedWithoutAReadyAccountAndModel() async throws {
        let (repository, id) = try makeRepository()
        let source = FakeStreamSource()
        source.choices = [
            ChatAccountChoice(id: accountID, displayName: "A", problem: .missingCredential),
            ChatAccountChoice(id: UUID(), displayName: "B", problem: nil)
        ]
        let model = makeModel(repository: repository, conversationID: id, source: source)
        model.load()
        XCTAssertEqual(model.selectedAccountID, source.choices[1].id, "the only ready account is chosen automatically")
        model.selectedAccountID = nil
        model.draft = "Hello"
        model.modelIdentifier = "m"

        model.send()
        XCTAssertEqual(model.errorMessage, ChatError.accountNotSelected.errorDescription)

        model.selectedAccountID = accountID
        model.send()
        XCTAssertEqual(model.errorMessage, ChatError.missingCredential.errorDescription)

        model.selectedAccountID = source.choices[1].id
        model.modelIdentifier = "   "
        model.send()
        XCTAssertEqual(model.errorMessage, ChatError.missingModel.errorDescription)

        model.selectedAccountID = UUID()
        model.modelIdentifier = "m"
        model.send()
        XCTAssertEqual(model.errorMessage, ChatError.accountUnavailable.errorDescription)

        XCTAssertTrue(source.requests.isEmpty)
        XCTAssertEqual(try bodies(repository, id), [])
        XCTAssertEqual(model.draft, "Hello")
    }

    func testBlankDraftIsNotSent() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: source)
        model.load()
        model.modelIdentifier = "m"
        model.draft = "  \n "

        XCTAssertFalse(model.canSend)
        model.send()

        XCTAssertTrue(source.requests.isEmpty)
        XCTAssertEqual(try bodies(repository, id), [])
    }

    func testASingleReadyAccountIsSelectedAutomaticallyButTwoAreNot() async throws {
        let (repository, id) = try makeRepository()
        let single = readySource()
        let model = makeModel(repository: repository, conversationID: id, source: single)
        model.load()
        XCTAssertEqual(model.selectedAccountID, accountID)

        let two = FakeStreamSource()
        two.choices = [
            ChatAccountChoice(id: UUID(), displayName: "A", problem: nil),
            ChatAccountChoice(id: UUID(), displayName: "B", problem: nil)
        ]
        let other = makeModel(repository: repository, conversationID: id, source: two)
        other.load()
        XCTAssertNil(other.selectedAccountID)
    }

    func testStreamCreationFailureIsReportedWithoutLeavingTheModelBusy() async throws {
        let (repository, id) = try makeRepository()
        let source = readySource()
        source.streamError = ChatError.accountUnavailable
        let model = makeModel(repository: repository, conversationID: id, source: source)

        started(model)

        XCTAssertFalse(model.isStreaming)
        XCTAssertEqual(model.errorMessage, ChatError.accountUnavailable.errorDescription)
        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertTrue(model.canRetry)
    }

    func testUserMessageSaveFailureStopsBeforeAnyRequestAndKeepsTheDraft() async throws {
        let (repository, id) = try makeRepository()
        let store = FailingMessageStore(base: repository)
        store.failAppendForRole = .user
        let source = readySource()
        let model = makeModel(store: store, repository: repository, conversationID: id, source: source)

        started(model, draft: "keep me")

        XCTAssertEqual(model.errorMessage, ChatError.saveFailed.errorDescription)
        XCTAssertEqual(model.draft, "keep me")
        XCTAssertTrue(source.requests.isEmpty)
        XCTAssertFalse(model.isStreaming)
    }

    func testAssistantSaveFailureIsReportedAndLeavesTheModelUsable() async throws {
        let (repository, id) = try makeRepository()
        let store = FailingMessageStore(base: repository)
        let source = readySource()
        let model = makeModel(store: store, repository: repository, conversationID: id, source: source)
        started(model)
        store.failAppendForRole = .assistant
        source.continuations[0].yield(.textDelta("will not save"))
        source.continuations[0].yield(.completed(.completed))
        source.continuations[0].finish()

        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        XCTAssertEqual(model.errorMessage, ChatError.saveFailed.errorDescription)
        XCTAssertEqual(try bodies(repository, id), ["Hello"])
        XCTAssertEqual(model.streamingText, "")
    }

    func testLoadFailureIsReportedAndAccountsStillLoad() async throws {
        let (repository, id) = try makeRepository()
        let store = FailingMessageStore(base: repository)
        store.failLoad = true
        let source = readySource()
        let model = makeModel(store: store, repository: repository, conversationID: id, source: source)

        model.load()

        XCTAssertEqual(model.errorMessage, ChatError.loadFailed.errorDescription)
        XCTAssertEqual(model.accountChoices.map(\.id), [accountID])
    }

    // MARK: Persistence

    func testConversationSurvivesReopeningTheStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("veyra.store")
        let conversationID: UUID
        do {
            let repository = SwiftDataRepository(container: try VeyraPersistence.makeContainer(storeURL: storeURL))
            conversationID = try repository.createConversation(title: "Persisted", projectID: nil).id
            let source = readySource()
            let model = makeModel(repository: repository, conversationID: conversationID, source: source)
            started(model, draft: "remember this")
            source.continuations[0].yield(.textDelta("remembered"))
            source.continuations[0].yield(.completed(.completed))
            source.continuations[0].finish()
            let finished = await until { !model.isStreaming }
            XCTAssertTrue(finished)
        }

        let reopened = SwiftDataRepository(container: try VeyraPersistence.makeContainer(storeURL: storeURL))
        let records = try reopened.messages(conversationID: conversationID)
        XCTAssertEqual(records.map(\.body), ["remember this", "remembered"])
        XCTAssertEqual(records.map(\.role), [.user, .assistant])
        XCTAssertEqual(records.map(\.sequence), [0, 1])
    }
}
