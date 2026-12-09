import Observation

@Observable
@MainActor
final class ChatServices {
    @ObservationIgnored let messageStore: any MessageRepository
    @ObservationIgnored let streamSource: any ChatStreamSource

    init(messageStore: any MessageRepository, streamSource: any ChatStreamSource) {
        self.messageStore = messageStore
        self.streamSource = streamSource
    }
}
