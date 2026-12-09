import Foundation
import Observation

enum ChatError: Error, Equatable, LocalizedError, Sendable {
    case accountNotSelected
    case accountUnavailable
    case missingCredential
    case missingBaseURL
    case missingModel
    case saveFailed
    case loadFailed
    case emptyResponse
    case toolCallsUnsupported

    var errorDescription: String? {
        switch self {
        case .accountNotSelected: "Choose a provider account first."
        case .accountUnavailable: "The selected provider account is no longer available."
        case .missingCredential: "Add a credential to this provider account in Settings."
        case .missingBaseURL: "Add a base URL to this provider account in Settings."
        case .missingModel: "Enter a model identifier."
        case .saveFailed: "The message could not be saved."
        case .loadFailed: "The conversation could not be loaded."
        case .emptyResponse: "The provider returned an empty response."
        case .toolCallsUnsupported: "The model asked to use a tool, which is not available yet."
        }
    }
}

struct ChatAccountChoice: Identifiable, Equatable, Sendable {
    let id: UUID
    let displayName: String
    let problem: ChatError?

    var isReady: Bool { problem == nil }
}

@MainActor
protocol ChatStreamSource: AnyObject {
    func accounts() throws -> [ChatAccountChoice]
    func stream(
        accountID: UUID,
        request: ChatCompletionRequest
    ) throws -> AsyncThrowingStream<ProviderStreamEvent, Error>
}

@Observable
@MainActor
final class ChatSessionModel {
    enum Phase: Equatable {
        case idle
        case streaming
    }

    let conversationID: UUID

    @ObservationIgnored private let store: any MessageRepository
    @ObservationIgnored private let source: any ChatStreamSource
    @ObservationIgnored private var activeToken: UUID?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var finishReason: ProviderFinishReason?
    @ObservationIgnored private var sawToolCall = false

    private(set) var messages: [MessageRecord] = []
    private(set) var accountChoices: [ChatAccountChoice] = []
    private(set) var streamingText = ""
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    private(set) var noticeMessage: String?
    var selectedAccountID: UUID?
    var modelIdentifier = ""
    var draft = ""

    init(conversationID: UUID, store: any MessageRepository, source: any ChatStreamSource) {
        self.conversationID = conversationID
        self.store = store
        self.source = source
    }

    var isStreaming: Bool { phase == .streaming }

    var canSend: Bool {
        !isStreaming && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canRetry: Bool {
        !isStreaming && messages.last?.role == .user
    }

    func load() {
        refreshMessages()
        do {
            accountChoices = try source.accounts()
        } catch {
            accountChoices = []
            errorMessage = Self.message(for: error)
            return
        }
        if let selectedAccountID, accountChoices.contains(where: { $0.id == selectedAccountID }) {
            return
        }
        let ready = accountChoices.filter(\.isReady)
        selectedAccountID = ready.count == 1 ? ready[0].id : nil
    }

    func send() {
        guard !isStreaming else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let selection = validatedSelection() else { return }
        do {
            _ = try store.appendMessage(conversationID: conversationID, role: .user, kind: .text, body: text)
        } catch {
            errorMessage = ChatError.saveFailed.errorDescription
            return
        }
        draft = ""
        refreshMessages()
        beginStream(accountID: selection.accountID, model: selection.model)
    }

    func retry() {
        guard canRetry, let selection = validatedSelection() else { return }
        beginStream(accountID: selection.accountID, model: selection.model)
    }

    func stop() {
        guard activeToken != nil else { return }
        let text = streamingText
        let task = streamTask
        endStream()
        task?.cancel()
        guard !text.isEmpty else { return }
        if persistAssistant(text) {
            noticeMessage = "Stopped. The partial response was kept."
        }
    }

    func dismissMessages() {
        errorMessage = nil
        noticeMessage = nil
    }

    private func validatedSelection() -> (accountID: UUID, model: String)? {
        errorMessage = nil
        noticeMessage = nil
        guard let accountID = selectedAccountID else {
            errorMessage = ChatError.accountNotSelected.errorDescription
            return nil
        }
        guard let choice = accountChoices.first(where: { $0.id == accountID }) else {
            errorMessage = ChatError.accountUnavailable.errorDescription
            return nil
        }
        if let problem = choice.problem {
            errorMessage = problem.errorDescription
            return nil
        }
        let model = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            errorMessage = ChatError.missingModel.errorDescription
            return nil
        }
        return (accountID, model)
    }

    private func beginStream(accountID: UUID, model: String) {
        let history = messages.compactMap { record -> ProviderChatMessage? in
            guard record.kind == .text else { return nil }
            switch record.role {
            case .system: return ProviderChatMessage(role: .system, text: record.body)
            case .user: return ProviderChatMessage(role: .user, text: record.body)
            case .assistant: return ProviderChatMessage(role: .assistant, text: record.body)
            case .tool: return nil
            }
        }
        let stream: AsyncThrowingStream<ProviderStreamEvent, Error>
        do {
            stream = try source.stream(
                accountID: accountID,
                request: ChatCompletionRequest(model: model, messages: history)
            )
        } catch {
            errorMessage = Self.message(for: error)
            return
        }

        let token = UUID()
        activeToken = token
        phase = .streaming
        streamingText = ""
        finishReason = nil
        sawToolCall = false
        streamTask = Task { [weak self] in
            do {
                for try await event in stream {
                    guard let self else { return }
                    self.receive(event, token: token)
                }
                self?.finish(token: token, failure: nil)
            } catch {
                self?.finish(token: token, failure: error)
            }
        }
    }

    private func receive(_ event: ProviderStreamEvent, token: UUID) {
        guard token == activeToken else { return }
        switch event {
        case let .textDelta(text):
            streamingText += text
        case let .completed(reason):
            finishReason = reason
        case .toolCallDelta, .toolCallCompleted:
            sawToolCall = true
        case .usage:
            break
        }
    }

    private func finish(token: UUID, failure: Error?) {
        guard token == activeToken else { return }
        let text = streamingText
        let reason = finishReason
        let toolCall = sawToolCall
        endStream()

        if let failure {
            if !text.isEmpty, !persistAssistant(text) { return }
            if (failure as? ProviderError)?.kind == .cancelled {
                if !text.isEmpty { noticeMessage = "The response was interrupted. The partial response was kept." }
                return
            }
            let base = Self.message(for: failure)
            errorMessage = text.isEmpty ? base : base + " The partial response was kept."
            return
        }

        guard !text.isEmpty else {
            let error: ChatError = (toolCall || reason == .toolCalls) ? .toolCallsUnsupported : .emptyResponse
            errorMessage = error.errorDescription
            return
        }
        guard persistAssistant(text) else { return }
        switch reason {
        case .length:
            noticeMessage = "The response was cut off by the model's length limit."
        case .contentFiltered:
            noticeMessage = "The provider filtered part of this response."
        default:
            break
        }
    }

    private func endStream() {
        activeToken = nil
        streamTask = nil
        phase = .idle
        streamingText = ""
        finishReason = nil
        sawToolCall = false
    }

    private func persistAssistant(_ text: String) -> Bool {
        do {
            _ = try store.appendMessage(conversationID: conversationID, role: .assistant, kind: .text, body: text)
            refreshMessages()
            return true
        } catch {
            errorMessage = ChatError.saveFailed.errorDescription
            return false
        }
    }

    private func refreshMessages() {
        do {
            messages = try store.messages(conversationID: conversationID)
        } catch {
            errorMessage = ChatError.loadFailed.errorDescription
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? ChatError { return error.errorDescription ?? ProviderErrorKind.unknown.safeMessage }
        if let error = error as? ProviderError { return error.safeMessage }
        if let error = error as? ProviderConfigurationError { return error.errorDescription ?? ProviderErrorKind.unknown.safeMessage }
        return ProviderErrorKind.unknown.safeMessage
    }
}
