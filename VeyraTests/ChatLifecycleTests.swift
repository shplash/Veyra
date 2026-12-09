import Foundation
import SwiftData
import XCTest
@testable import Veyra

@MainActor
private final class LifecycleSource: ChatStreamSource {
    let accountID: UUID
    private(set) var requests: [ChatCompletionRequest] = []
    private(set) var continuations: [AsyncThrowingStream<ProviderStreamEvent, Error>.Continuation] = []
    private(set) var terminated: [Int] = []

    init(accountID: UUID) { self.accountID = accountID }

    func accounts() throws -> [ChatAccountChoice] {
        [ChatAccountChoice(id: accountID, displayName: "Account", problem: nil)]
    }

    func stream(accountID: UUID, request: ChatCompletionRequest) throws -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        requests.append(request)
        let index = continuations.count
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in
                Task { @MainActor in self.terminated.append(index) }
            }
            self.continuations.append(continuation)
        }
    }
}

@MainActor
final class ChatLifecycleTests: XCTestCase {
    private struct Fixture {
        let repository: SwiftDataRepository
        let conversationID: UUID
        let accountID: UUID
        let source: LifecycleSource
    }

    private func makeFixture() throws -> Fixture {
        let container = try VeyraPersistence.makeContainer(inMemory: true)
        let repository = SwiftDataRepository(container: container)
        let conversation = try repository.createConversation(title: "Lifecycle", projectID: nil)
        let account = try repository.createProviderAccount(
            configuration: try ProviderAccountConfiguration(
                provider: .openAI,
                displayName: "Primary",
                baseURL: URL(string: "https://api.example.com/v1")
            ),
            credentialReference: CredentialReference.generated().rawValue
        )
        return Fixture(
            repository: repository,
            conversationID: conversation.id,
            accountID: account.id,
            source: LifecycleSource(accountID: account.id)
        )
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

    private func makeModel(_ f: Fixture, stall: Duration = .seconds(120)) -> ChatSessionModel {
        ChatSessionModel(
            conversationID: f.conversationID,
            store: f.repository,
            source: f.source,
            selectionStore: f.repository,
            stallTimeout: stall
        )
    }

    private func send(_ model: ChatSessionModel, _ text: String = "Hello", modelName: String = "m1") {
        model.load()
        model.modelIdentifier = modelName
        model.draft = text
        model.send()
    }

    private func complete(_ f: Fixture, index: Int, text: String) {
        f.source.continuations[index].yield(.textDelta(text))
        f.source.continuations[index].yield(.completed(.completed))
        f.source.continuations[index].finish()
    }

    // MARK: Stalled streams

    func testStalledStreamTimesOutKeepsPartialTextAndCancelsTheProducer() async throws {
        let f = try makeFixture()
        let model = makeModel(f, stall: .milliseconds(150))
        send(model)
        f.source.continuations[0].yield(.textDelta("partial"))
        let sawText = await until { model.streamingText == "partial" }
        XCTAssertTrue(sawText)

        let stopped = await until { !model.isStreaming }

        XCTAssertTrue(stopped, "a stream that goes silent must not keep the UI busy forever")
        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Hello", "partial"])
        XCTAssertEqual(model.errorMessage, ProviderErrorKind.timeout.safeMessage + " The partial response was kept.")
        XCTAssertTrue(model.canRetry == false)
        let cancelled = await until { f.source.terminated.contains(0) }
        XCTAssertTrue(cancelled, "the underlying request must be cancelled")
    }

    func testStallWithNoTextReportsTimeoutAndAllowsRetry() async throws {
        let f = try makeFixture()
        let model = makeModel(f, stall: .milliseconds(100))
        send(model)

        let stopped = await until { !model.isStreaming }

        XCTAssertTrue(stopped)
        XCTAssertEqual(model.errorMessage, ProviderErrorKind.timeout.safeMessage)
        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Hello"])
        XCTAssertTrue(model.canRetry)
        model.retry()
        XCTAssertTrue(model.isStreaming)
        XCTAssertEqual(f.source.requests.count, 2)
    }

    func testActivityKeepsASlowButLiveStreamAlive() async throws {
        let f = try makeFixture()
        let model = makeModel(f, stall: .milliseconds(400))
        send(model)
        for chunk in ["a", "b", "c", "d"] {
            try await Task.sleep(for: .milliseconds(150))
            f.source.continuations[0].yield(.textDelta(chunk))
        }
        let sawAll = await until { model.streamingText == "abcd" }
        XCTAssertTrue(sawAll)
        XCTAssertTrue(model.isStreaming, "total time exceeded the stall limit but the stream was never silent that long")
        complete(f, index: 0, text: "")
        let done = await until { !model.isStreaming }
        XCTAssertTrue(done)
        XCTAssertNil(model.errorMessage)
    }

    func testTimeoutAfterNormalCompletionNeverFiresLater() async throws {
        let f = try makeFixture()
        let model = makeModel(f, stall: .milliseconds(100))
        send(model)
        complete(f, index: 0, text: "done")
        let finished = await until { !model.isStreaming }
        XCTAssertTrue(finished)

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Hello", "done"])
    }

    func testStallOnARetryDoesNotAffectTheFirstStreamsReplacement() async throws {
        let f = try makeFixture()
        let model = makeModel(f, stall: .milliseconds(120))
        send(model)
        let first = await until { !model.isStreaming }
        XCTAssertTrue(first)
        model.retry()
        complete(f, index: 1, text: "answer")
        let done = await until { !model.isStreaming && model.messages.count == 2 }
        XCTAssertTrue(done)
        XCTAssertEqual(model.messages.map(\.body), ["Hello", "answer"])
    }

    // MARK: Regenerate

    func testRegenerateReplacesTheLastReplyAndSendsHistoryWithoutIt() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model, "Question")
        complete(f, index: 0, text: "first answer")
        let done = await until { !model.isStreaming && model.messages.count == 2 }
        XCTAssertTrue(done)
        XCTAssertTrue(model.canRegenerate)

        model.regenerate()
        XCTAssertEqual(f.source.requests[1].messages.map(\.text), ["Question"], "the old reply must not be sent back")
        XCTAssertEqual(model.messages.map(\.body), ["Question", "first answer"], "old reply stays until a new one is saved")
        complete(f, index: 1, text: "second answer")
        let replaced = await until { !model.isStreaming && model.messages.last?.body == "second answer" }
        XCTAssertTrue(replaced)

        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Question", "second answer"])
    }

    func testFailedRegenerateKeepsTheOriginalReply() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model, "Question")
        complete(f, index: 0, text: "keep me")
        let done = await until { !model.isStreaming && model.messages.count == 2 }
        XCTAssertTrue(done)

        model.regenerate()
        f.source.continuations[1].finish(throwing: ProviderError(kind: .server, retryability: .retryable))
        let failed = await until { !model.isStreaming }
        XCTAssertTrue(failed)

        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Question", "keep me"])
        XCTAssertNotNil(model.errorMessage)
    }

    func testStopDuringRegenerateReplacesWithThePartialText() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model, "Question")
        complete(f, index: 0, text: "old")
        let done = await until { !model.isStreaming && model.messages.count == 2 }
        XCTAssertTrue(done)
        model.regenerate()
        f.source.continuations[1].yield(.textDelta("new partial"))
        let sawText = await until { model.streamingText == "new partial" }
        XCTAssertTrue(sawText)

        model.stop()

        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Question", "new partial"])
    }

    func testCannotRegenerateWithoutAnAssistantReplyOrWhileStreaming() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        XCTAssertFalse(model.canRegenerate)
        send(model)
        XCTAssertFalse(model.canRegenerate, "streaming")
        model.regenerate()
        XCTAssertEqual(f.source.requests.count, 1)
    }

    // MARK: Sessions outliving their screen

    func testSessionRegistryReturnsTheSameSessionAndStreamSurvivesLeavingTheScreen() async throws {
        let f = try makeFixture()
        let services = ChatServices(messageStore: f.repository, streamSource: f.source, selectionStore: f.repository)
        let first = services.session(for: f.conversationID)
        first.modelIdentifier = "m1"
        first.draft = "Hi"
        first.send()
        f.source.continuations[0].yield(.textDelta("still going"))
        let sawText = await until { first.streamingText == "still going" }
        XCTAssertTrue(sawText)

        let second = services.session(for: f.conversationID)

        XCTAssertTrue(first === second, "returning to the conversation must reattach to the running stream")
        XCTAssertTrue(second.isStreaming)
        XCTAssertEqual(second.streamingText, "still going")
        complete(f, index: 0, text: " now")
        let done = await until { !second.isStreaming }
        XCTAssertTrue(done)
        XCTAssertEqual(try f.repository.messages(conversationID: f.conversationID).map(\.body), ["Hi", "still going now"])
    }

    func testIdleSessionsForOtherConversationsAreReleased() throws {
        let f = try makeFixture()
        let other = try f.repository.createConversation(title: "Other", projectID: nil)
        let services = ChatServices(messageStore: f.repository, streamSource: f.source, selectionStore: f.repository)
        _ = services.session(for: f.conversationID)
        _ = services.session(for: other.id)
        XCTAssertEqual(services.activeSessionCount, 1)
    }

    func testStreamingSessionsOfOtherConversationsAreKept() async throws {
        let f = try makeFixture()
        let other = try f.repository.createConversation(title: "Other", projectID: nil)
        let services = ChatServices(messageStore: f.repository, streamSource: f.source, selectionStore: f.repository)
        let busy = services.session(for: f.conversationID)
        busy.modelIdentifier = "m1"
        busy.draft = "go"
        busy.send()
        _ = services.session(for: other.id)
        XCTAssertEqual(services.activeSessionCount, 2)
        XCTAssertTrue(busy.isStreaming)
        complete(f, index: 0, text: "x")
        let done = await until { !busy.isStreaming }
        XCTAssertTrue(done)
    }

    func testDiscardingASessionStopsItsStreamAndSavesPartialText() async throws {
        let f = try makeFixture()
        let services = ChatServices(messageStore: f.repository, streamSource: f.source, selectionStore: f.repository)
        let session = services.session(for: f.conversationID)
        session.modelIdentifier = "m1"
        session.draft = "go"
        session.send()
        f.source.continuations[0].yield(.textDelta("half"))
        let sawText = await until { session.streamingText == "half" }
        XCTAssertTrue(sawText)

        services.discardSession(for: f.conversationID)

        XCTAssertFalse(session.isStreaming)
        XCTAssertEqual(services.activeSessionCount, 0)
        let cancelled = await until { f.source.terminated.contains(0) }
        XCTAssertTrue(cancelled)
    }

    func testDeletingTheConversationMidStreamDoesNotCrashOrResurrectIt() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model)
        f.source.continuations[0].yield(.textDelta("late"))
        let sawText = await until { model.streamingText == "late" }
        XCTAssertTrue(sawText)
        try f.repository.deleteConversation(id: f.conversationID)

        complete(f, index: 0, text: " reply")
        let done = await until { !model.isStreaming }
        XCTAssertTrue(done)

        XCTAssertNil(try f.repository.conversation(id: f.conversationID))
        XCTAssertNotNil(model.errorMessage, "the failed save is reported, not hidden")
        XCTAssertTrue(try f.repository.messages(conversationID: f.conversationID).isEmpty)
    }

    // MARK: Model choice per conversation

    func testChosenAccountAndModelAreRememberedAcrossSessions() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model, "Hi", modelName: "special-model")
        complete(f, index: 0, text: "ok")
        let done = await until { !model.isStreaming }
        XCTAssertTrue(done)

        let reopened = makeModel(f)
        reopened.load()

        XCTAssertEqual(reopened.selectedAccountID, f.accountID)
        XCTAssertEqual(reopened.modelIdentifier, "special-model")
    }

    func testChangingTheModelUpdatesTheSavedChoiceInsteadOfAddingAnother() async throws {
        let f = try makeFixture()
        let model = makeModel(f)
        send(model, "One", modelName: "m1")
        complete(f, index: 0, text: "a")
        let first = await until { !model.isStreaming }
        XCTAssertTrue(first)
        model.modelIdentifier = "m2"
        model.draft = "Two"
        model.send()
        complete(f, index: 1, text: "b")
        let second = await until { !model.isStreaming && model.messages.count == 4 }
        XCTAssertTrue(second)

        XCTAssertEqual(try f.repository.conversationModelChoice(conversationID: f.conversationID)?.modelIdentifier, "m2")
        let selections = try ModelContext(f.repository.containerForTesting).fetch(FetchDescriptor<ModelSelection>())
        XCTAssertEqual(selections.count, 1)
    }

    func testSavedChoiceForADeletedAccountIsIgnored() throws {
        let f = try makeFixture()
        try f.repository.setConversationModelChoice(conversationID: f.conversationID, accountID: f.accountID, modelIdentifier: "m1")
        let ghostSource = LifecycleSource(accountID: UUID())
        let model = ChatSessionModel(
            conversationID: f.conversationID,
            store: f.repository,
            source: ghostSource,
            selectionStore: f.repository
        )
        model.load()
        XCTAssertEqual(model.selectedAccountID, ghostSource.accountID, "falls back to the only ready account")
    }

    func testSettingAChoiceRejectsBlankModelsAndUnknownRecords() throws {
        let f = try makeFixture()
        XCTAssertThrowsError(try f.repository.setConversationModelChoice(conversationID: f.conversationID, accountID: f.accountID, modelIdentifier: "   "))
        XCTAssertThrowsError(try f.repository.setConversationModelChoice(conversationID: UUID(), accountID: f.accountID, modelIdentifier: "m"))
        XCTAssertThrowsError(try f.repository.setConversationModelChoice(conversationID: f.conversationID, accountID: UUID(), modelIdentifier: "m"))
        XCTAssertNil(try f.repository.conversationModelChoice(conversationID: f.conversationID))
    }

    func testDeletingTheConversationRemovesItsSavedChoice() throws {
        let f = try makeFixture()
        try f.repository.setConversationModelChoice(conversationID: f.conversationID, accountID: f.accountID, modelIdentifier: "m1")
        try f.repository.deleteConversation(id: f.conversationID)
        XCTAssertNil(try f.repository.conversationModelChoice(conversationID: f.conversationID))
    }
}
