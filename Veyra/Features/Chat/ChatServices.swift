import Foundation
import Observation

@Observable
@MainActor
final class ChatServices {
    @ObservationIgnored let messageStore: any MessageRepository
    @ObservationIgnored let streamSource: any ChatStreamSource
    @ObservationIgnored let selectionStore: (any ConversationModelSelectionRepository)?
    @ObservationIgnored private let stallTimeout: Duration
    @ObservationIgnored private var sessions: [UUID: ChatSessionModel] = [:]

    init(
        messageStore: any MessageRepository,
        streamSource: any ChatStreamSource,
        selectionStore: (any ConversationModelSelectionRepository)? = nil,
        stallTimeout: Duration = .seconds(120)
    ) {
        self.messageStore = messageStore
        self.streamSource = streamSource
        self.selectionStore = selectionStore
        self.stallTimeout = stallTimeout
    }

    /// Sessions outlive their screen so a stream keeps running (and is saved) when the user leaves the conversation.
    func session(for conversationID: UUID) -> ChatSessionModel {
        sessions = sessions.filter { $0.key == conversationID || $0.value.isStreaming }
        if let existing = sessions[conversationID] {
            existing.load()
            return existing
        }
        let created = ChatSessionModel(
            conversationID: conversationID,
            store: messageStore,
            source: streamSource,
            selectionStore: selectionStore,
            stallTimeout: stallTimeout
        )
        created.load()
        sessions[conversationID] = created
        return created
    }

    var activeSessionCount: Int { sessions.count }

    /// Stops any stream (keeping partial text) and forgets the session. Call before deleting a conversation.
    func discardSession(for conversationID: UUID) {
        sessions[conversationID]?.stop()
        sessions[conversationID] = nil
    }
}
