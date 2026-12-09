import SwiftData
import SwiftUI

struct ConversationsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ChatServices.self) private var services
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var isCreatingConversation = false
    @State private var searchText = ""
    @State private var renaming: Conversation?
    @State private var renameText = ""

    private var filteredConversations: [Conversation] {
        ConversationFilter.apply(searchText, to: conversations)
    }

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
                        ForEach(filteredConversations) { conversation in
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
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    renameText = conversation.title
                                    renaming = conversation
                                }
                            }
                        }
                        .onDelete(perform: deleteConversations)

                    }
                }
            }
            .navigationTitle("Chat")
            .searchable(text: $searchText, prompt: "Search conversations")
            .alert("Rename conversation", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("Title", text: $renameText)
                Button("Save") {
                    if let target = renaming, let title = ConversationFilter.cleanTitle(renameText) {
                        target.rename(to: title)
                    }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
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
        let visible = filteredConversations
        for index in offsets {
            services.discardSession(for: visible[index].id)
            modelContext.delete(visible[index])
        }
    }
}

private struct ConversationDetailView: View {
    let conversationID: UUID
    @Query private var matchingConversations: [Conversation]
    @Environment(ChatServices.self) private var services
    @State private var model: ChatSessionModel?

    init(conversationID: UUID) {
        self.conversationID = conversationID
        _matchingConversations = Query(filter: #Predicate<Conversation> { $0.id == conversationID })
    }

    var body: some View {
        Group {
            if let conversation = matchingConversations.first {
                if let model {
                    ChatTranscriptView(model: model)
                        .navigationTitle(conversation.title)
                        .navigationBarTitleDisplayMode(.inline)
                } else {
                    ProgressView()
                }
            } else {
                ContentUnavailableView("Conversation unavailable", systemImage: "exclamationmark.bubble")
            }
        }
        .task(id: conversationID) {
            model = services.session(for: conversationID)
        }
    }
}

private struct ChatTranscriptView: View {
    @Bindable var model: ChatSessionModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: VeyraTheme.Spacing.small) {
                        ForEach(model.messages, id: \.id) { message in
                            ChatBubble(role: message.role, text: message.body)
                        }
                        if model.isStreaming {
                            ChatBubble(role: .assistant, text: model.streamingText.isEmpty ? "…" : model.streamingText)
                                .id("streaming")
                        }
                    }
                    .padding()
                }
                .onChange(of: model.streamingText) {
                    proxy.scrollTo("streaming", anchor: .bottom)
                }
            }

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let notice = model.noticeMessage {
                Label(notice, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            ChatComposer(model: model)
        }
    }
}

private struct ChatBubble: View {
    let role: MessageRole
    let text: String

    var body: some View {
        Text(text)
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: role == .user ? .trailing : .leading)
            .background(role == .user ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct ChatComposer: View {
    @Bindable var model: ChatSessionModel

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Account", selection: $model.selectedAccountID) {
                    Text("Choose account").tag(UUID?.none)
                    ForEach(model.accountChoices) { choice in
                        Text(choice.isReady ? choice.displayName : choice.displayName + " (setup needed)")
                            .tag(UUID?.some(choice.id))
                    }
                }
                .pickerStyle(.menu)
                TextField("Model identifier", text: $model.modelIdentifier)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                Menu {
                    Button("Refresh model list", systemImage: "arrow.clockwise") {
                        Task { await model.refreshModels() }
                    }
                    Button("Test connection", systemImage: "network") {
                        Task { await model.testConnection() }
                    }
                    if !model.availableModels.isEmpty {
                        Divider()
                        ForEach(model.availableModels, id: \.self) { name in
                            Button(name) { model.modelIdentifier = name }
                        }
                    }
                } label: {
                    if model.isDiscoveringModels {
                        ProgressView()
                    } else {
                        Image(systemName: "list.bullet")
                    }
                }
                .disabled(!model.canDiscoverModels)
                .accessibilityLabel("Models and connection")
            }
            .disabled(model.isStreaming)
            if let message = model.discoveryMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .bottom) {
                TextField("Message", text: $model.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .disabled(model.isStreaming)
                if model.isStreaming {
                    Button("Stop", systemImage: "stop.circle.fill") { model.stop() }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                } else {
                    if model.canRetry {
                        Button("Retry", systemImage: "arrow.clockwise") { model.retry() }
                            .labelStyle(.iconOnly)
                            .font(.title2)
                    }
                    if model.canRegenerate {
                        Button("Regenerate", systemImage: "arrow.triangle.2.circlepath") { model.regenerate() }
                            .labelStyle(.iconOnly)
                            .font(.title2)
                    }
                    Button("Send", systemImage: "arrow.up.circle.fill") { model.send() }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .disabled(!model.canSend)
                }
            }
        }
        .padding()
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
