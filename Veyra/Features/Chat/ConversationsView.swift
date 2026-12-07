import SwiftData
import SwiftUI

struct ConversationsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var isCreatingConversation = false

    var body: some View {
        NavigationStack {
            Group {
                if conversations.isEmpty {
                    ContentUnavailableView {
                        Label("No conversations", systemImage: "bubble.left.and.bubble.right")
                    } description: {
                        Text("Create a local conversation record. Provider messaging is planned for the AI infrastructure milestone.")
                    } actions: {
                        Button("Create conversation") {
                            isCreatingConversation = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(conversations) { conversation in
                            NavigationLink(value: conversation.id) {
                                VStack(alignment: .leading, spacing: VeyraTheme.Spacing.xSmall) {
                                    Text(conversation.title)
                                        .font(.body.weight(.medium))
                                    Text(conversation.updatedAt, format: .relative(presentation: .named))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, VeyraTheme.Spacing.xSmall)
                            }
                        }
                        .onDelete(perform: deleteConversations)
                    }
                }
            }
            .navigationTitle("Chat")
            .navigationDestination(for: UUID.self) { id in
                ConversationDetailView(conversationID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New conversation", systemImage: "square.and.pencil") {
                        isCreatingConversation = true
                    }
                }
            }
            .sheet(isPresented: $isCreatingConversation) {
                CreateConversationView()
            }
        }
    }

    private func deleteConversations(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(conversations[index])
        }
    }
}

private struct ConversationDetailView: View {
    let conversationID: UUID
    @Query private var matchingConversations: [Conversation]

    init(conversationID: UUID) {
        self.conversationID = conversationID
        _matchingConversations = Query(filter: #Predicate<Conversation> { $0.id == conversationID })
    }

    var body: some View {
        Group {
            if let conversation = matchingConversations.first {
                ContentUnavailableView {
                    Label(conversation.title, systemImage: "message")
                } description: {
                    Text("This conversation is stored locally. Messaging is unavailable until provider streaming and secure credential storage are implemented.")
                }
                .navigationTitle(conversation.title)
                .navigationBarTitleDisplayMode(.inline)
            } else {
                ContentUnavailableView("Conversation unavailable", systemImage: "exclamationmark.bubble")
            }
        }
    }
}

private struct CreateConversationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var title = ""

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Conversation title", text: $title)
                    .textInputAutocapitalization(.sentences)
            }
            .navigationTitle("New conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        modelContext.insert(Conversation(title: trimmedTitle))
                        dismiss()
                    }
                    .disabled(trimmedTitle.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
