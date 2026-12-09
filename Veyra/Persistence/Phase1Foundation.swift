import CryptoKit
import Foundation
import Security
import SwiftData

// MARK: - Repository contracts

struct ProjectRecord: Equatable, Sendable {
    let id: UUID
    let name: String
    let description: String
    let createdAt: Date
    let updatedAt: Date
}

struct ConversationRecord: Equatable, Sendable {
    let id: UUID
    let title: String
    let projectID: UUID?
    let createdAt: Date
    let updatedAt: Date
}

struct MessageRecord: Equatable, Sendable {
    let id: UUID
    let conversationID: UUID?
    let role: MessageRole
    let kind: MessageKind
    let body: String
    let sequence: Int
    let createdAt: Date
}

struct ProviderAccountRecord: Equatable, Sendable {
    let id: UUID
    let providerIdentifier: String
    let displayName: String
    let baseURL: URL?
    let credentialReference: String?
    let createdAt: Date
    let updatedAt: Date
}

struct AgentRunRecord: Equatable, Sendable {
    let id: UUID
    let conversationID: UUID?
    let state: AgentRunState
    let createdAt: Date
    let updatedAt: Date
    let completedAt: Date?
    let errorCode: String?
}

enum RepositoryError: Error, Equatable, LocalizedError, Sendable {
    case notFound
    case invalidRelationship
    case invalidURL
    case invalidCredentialReference
    case persistenceFailed

    var errorDescription: String? {
        switch self {
        case .notFound: "The requested record does not exist."
        case .invalidRelationship: "A related record does not exist."
        case .invalidURL: "The stored URL is invalid."
        case .invalidCredentialReference: "A generated credential reference is required."
        case .persistenceFailed: "The local record could not be saved."
        }
    }
}

@MainActor
protocol ProjectRepository {
    func createProject(name: String, description: String) throws -> ProjectRecord
    func project(id: UUID) throws -> ProjectRecord?
    func allProjects() throws -> [ProjectRecord]
    func updateProject(id: UUID, name: String, description: String) throws -> ProjectRecord
    func deleteProject(id: UUID) throws
}

@MainActor
protocol ConversationRepository {
    func createConversation(title: String, projectID: UUID?) throws -> ConversationRecord
    func conversation(id: UUID) throws -> ConversationRecord?
    func conversations(projectID: UUID?) throws -> [ConversationRecord]
    func renameConversation(id: UUID, title: String) throws -> ConversationRecord
    func deleteConversation(id: UUID) throws
}

@MainActor
protocol MessageRepository {
    func appendMessage(
        conversationID: UUID,
        role: MessageRole,
        kind: MessageKind,
        body: String
    ) throws -> MessageRecord
    func messages(conversationID: UUID) throws -> [MessageRecord]
    func deleteMessage(id: UUID) throws
}

struct ConversationModelChoice: Equatable, Sendable {
    let accountID: UUID
    let modelIdentifier: String
}

@MainActor
protocol ConversationModelSelectionRepository {
    func conversationModelChoice(conversationID: UUID) throws -> ConversationModelChoice?
    func setConversationModelChoice(conversationID: UUID, accountID: UUID, modelIdentifier: String) throws
}

@MainActor
protocol ProviderAccountRepository {
    func createProviderAccount(
        configuration: ProviderAccountConfiguration,
        credentialReference: String
    ) throws -> ProviderAccountRecord
    func providerAccount(id: UUID) throws -> ProviderAccountRecord?
    func allProviderAccounts() throws -> [ProviderAccountRecord]
    func replaceCredentialReference(accountID: UUID, credentialReference: String) throws -> ProviderAccountRecord
    func deleteProviderAccount(id: UUID) throws
}

@MainActor
protocol AgentRunRepository {
    func createAgentRun(conversationID: UUID?) throws -> AgentRunRecord
    func transitionAgentRun(id: UUID, to state: AgentRunState, errorCode: String?) throws -> AgentRunRecord
    func agentRun(id: UUID) throws -> AgentRunRecord?
    func deleteAgentRun(id: UUID) throws
}

@MainActor
final class SwiftDataRepository: ProjectRepository, ConversationRepository, MessageRepository, ConversationModelSelectionRepository, ProviderAccountRepository, AgentRunRepository, CredentialLifecycleMetadataStore {
    private var context: ModelContext
    private let now: @Sendable () -> Date

    var containerForTesting: ModelContainer { context.container }

    init(container: ModelContainer, now: @escaping @Sendable () -> Date = { .now }) {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.now = now
    }

    func createProject(name: String, description: String) throws -> ProjectRecord {
        let timestamp = now()
        let model = VeyraProject(
            name: name,
            projectDescription: description,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        context.insert(model)
        try save()
        return projectRecord(model)
    }

    func project(id: UUID) throws -> ProjectRecord? {
        try projectModel(id: id).map(projectRecord)
    }

    func allProjects() throws -> [ProjectRecord] {
        let descriptor = FetchDescriptor<VeyraProject>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return try fetch(descriptor).map(projectRecord)
    }

    func updateProject(id: UUID, name: String, description: String) throws -> ProjectRecord {
        guard let model = try projectModel(id: id) else { throw RepositoryError.notFound }
        model.name = name
        model.projectDescription = description
        model.touch(at: now())
        try save()
        return projectRecord(model)
    }

    func deleteProject(id: UUID) throws {
        guard let model = try projectModel(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func createConversation(title: String, projectID: UUID?) throws -> ConversationRecord {
        let project: VeyraProject?
        if let projectID {
            guard let found = try projectModel(id: projectID) else {
                throw RepositoryError.invalidRelationship
            }
            project = found
        } else {
            project = nil
        }
        let timestamp = now()
        let model = Conversation(
            title: title,
            projectID: projectID,
            project: project,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        context.insert(model)
        try save()
        return conversationRecord(model)
    }

    func conversation(id: UUID) throws -> ConversationRecord? {
        try conversationModel(id: id).map(conversationRecord)
    }

    func conversations(projectID: UUID?) throws -> [ConversationRecord] {
        let descriptor: FetchDescriptor<Conversation>
        if let projectID {
            descriptor = FetchDescriptor(
                predicate: #Predicate { $0.projectID == projectID },
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
        } else {
            descriptor = FetchDescriptor(
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
        }
        return try fetch(descriptor).map(conversationRecord)
    }

    func renameConversation(id: UUID, title: String) throws -> ConversationRecord {
        guard let model = try conversationModel(id: id) else { throw RepositoryError.notFound }
        model.rename(to: title, at: now())
        try save()
        return conversationRecord(model)
    }

    func deleteConversation(id: UUID) throws {
        guard let model = try conversationModel(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func appendMessage(
        conversationID: UUID,
        role: MessageRole,
        kind: MessageKind,
        body: String
    ) throws -> MessageRecord {
        guard let conversation = try conversationModel(id: conversationID) else {
            throw RepositoryError.invalidRelationship
        }
        let existing = try messageModels(conversationID: conversationID)
        let timestamp = now()
        let model = Message(
            role: role,
            kind: kind,
            body: body,
            sequence: (existing.last?.sequence ?? -1) + 1,
            createdAt: timestamp,
            conversation: conversation
        )
        context.insert(model)
        conversation.updatedAt = timestamp
        try save()
        return messageRecord(model)
    }

    func messages(conversationID: UUID) throws -> [MessageRecord] {
        try messageModels(conversationID: conversationID).map(messageRecord)
    }

    func deleteMessage(id: UUID) throws {
        guard let model = try messageModel(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func createProviderAccount(
        configuration: ProviderAccountConfiguration,
        credentialReference: String
    ) throws -> ProviderAccountRecord {
        guard UUID(uuidString: credentialReference) != nil else {
            throw RepositoryError.invalidCredentialReference
        }
        let timestamp = now()
        let model = ProviderAccount(
            providerIdentifier: configuration.provider.rawValue,
            displayName: configuration.displayName,
            baseURLString: configuration.baseURL?.absoluteString,
            credentialReference: credentialReference,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        context.insert(model)
        try save()
        return try providerRecord(model)
    }

    func providerAccount(id: UUID) throws -> ProviderAccountRecord? {
        try providerModel(id: id).map { try providerRecord($0) }
    }

    func allProviderAccounts() throws -> [ProviderAccountRecord] {
        try fetch(FetchDescriptor<ProviderAccount>(sortBy: [SortDescriptor(\.displayName)]))
            .map(providerRecord)
    }

    func replaceCredentialReference(
        accountID: UUID,
        credentialReference: String
    ) throws -> ProviderAccountRecord {
        guard let model = try providerModel(id: accountID) else { throw RepositoryError.notFound }
        guard UUID(uuidString: credentialReference) != nil else {
            throw RepositoryError.invalidCredentialReference
        }
        _ = try providerRecord(model)
        model.credentialReference = credentialReference
        model.updatedAt = now()
        try save()
        return try providerRecord(model)
    }

    func deleteProviderAccount(id: UUID) throws {
        guard let model = try providerModel(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func createAgentRun(conversationID: UUID?) throws -> AgentRunRecord {
        let conversation: Conversation?
        if let conversationID {
            guard let found = try conversationModel(id: conversationID) else {
                throw RepositoryError.invalidRelationship
            }
            conversation = found
        } else {
            conversation = nil
        }
        let timestamp = now()
        let model = AgentRun(
            createdAt: timestamp,
            updatedAt: timestamp,
            conversation: conversation
        )
        context.insert(model)
        try save()
        return agentRunRecord(model)
    }

    func transitionAgentRun(id: UUID, to state: AgentRunState, errorCode: String?) throws -> AgentRunRecord {
        guard let model = try runModel(id: id) else { throw RepositoryError.notFound }
        model.stateRawValue = state.rawValue
        model.updatedAt = now()
        model.errorCode = errorCode
        model.completedAt = [.completed, .failed, .cancelled].contains(state) ? model.updatedAt : nil
        try save()
        return agentRunRecord(model)
    }

    func agentRun(id: UUID) throws -> AgentRunRecord? {
        try runModel(id: id).map(agentRunRecord)
    }

    func deleteAgentRun(id: UUID) throws {
        guard let model = try runModel(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func credentialAccounts() throws -> [ProviderAccountRecord] {
        try allProviderAccounts()
    }

    func credentialAccount(id: UUID) throws -> ProviderAccountRecord? {
        try providerAccount(id: id)
    }

    func enqueueCredentialCleanup(reference: String) throws -> PendingCredentialCleanup {
        guard UUID(uuidString: reference) != nil else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        var descriptor = FetchDescriptor<VeyraSchemaV3.CredentialCleanup>(
            predicate: #Predicate { $0.credentialReference == reference },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        descriptor.fetchLimit = 1
        if let existing = try fetch(descriptor).first {
            return PendingCredentialCleanup(
                id: existing.id,
                credentialReference: existing.credentialReference,
                createdAt: existing.createdAt
            )
        }
        let record = VeyraSchemaV3.CredentialCleanup(credentialReference: reference, createdAt: now())
        context.insert(record)
        try saveCredentialLifecycle()
        return PendingCredentialCleanup(id: record.id, credentialReference: reference, createdAt: record.createdAt)
    }

    func commitNewCredentialAccount(
        configuration: ProviderAccountConfiguration,
        credentialReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord {
        guard UUID(uuidString: credentialReference) != nil,
              let orphan = try cleanupModel(id: orphanCleanupID),
              orphan.credentialReference == credentialReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        let timestamp = now()
        let model = ProviderAccount(
            providerIdentifier: configuration.provider.rawValue,
            displayName: configuration.displayName,
            baseURLString: configuration.baseURL?.absoluteString,
            credentialReference: credentialReference,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        context.insert(model)
        context.delete(orphan)
        do {
            try saveCredentialLifecycle()
            return try providerRecord(model)
        } catch let error as CredentialLifecycleStoreError {
            throw error
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    func commitCredentialReplacement(
        accountID: UUID,
        oldReference: String?,
        newReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord {
        guard oldReference.map({ UUID(uuidString: $0) != nil }) ?? true,
              UUID(uuidString: newReference) != nil,
              oldReference != newReference,
              let model = try providerModel(id: accountID),
              model.credentialReference == oldReference,
              let orphan = try cleanupModel(id: orphanCleanupID),
              orphan.credentialReference == newReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        _ = try providerRecord(model)
        model.credentialReference = newReference
        model.updatedAt = now()
        if let oldReference {
            context.insert(VeyraSchemaV3.CredentialCleanup(credentialReference: oldReference, createdAt: now()))
        }
        context.delete(orphan)
        do {
            try saveCredentialLifecycle()
            return try providerRecord(model)
        } catch let error as CredentialLifecycleStoreError {
            throw error
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    func commitCredentialRemoval(accountID: UUID, oldReference: String) throws -> ProviderAccountRecord {
        guard UUID(uuidString: oldReference) != nil,
              let model = try providerModel(id: accountID),
              model.credentialReference == oldReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        _ = try providerRecord(model)
        model.credentialReference = nil
        model.updatedAt = now()
        context.insert(VeyraSchemaV3.CredentialCleanup(credentialReference: oldReference, createdAt: now()))
        do {
            try saveCredentialLifecycle()
            return try providerRecord(model)
        } catch let error as CredentialLifecycleStoreError {
            throw error
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    func commitAccountDetailsUpdate(accountID: UUID, displayName: String, baseURL: URL?) throws -> ProviderAccountRecord {
        guard let model = try providerModel(id: accountID) else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        _ = try providerRecord(model)
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        if let baseURL {
            do {
                try CustomProviderURL.validate(baseURL)
            } catch {
                throw CredentialLifecycleStoreError.invalidAccount
            }
        }
        model.displayName = trimmedName
        model.baseURLString = baseURL?.absoluteString
        model.updatedAt = now()
        do {
            try saveCredentialLifecycle()
            return try providerRecord(model)
        } catch let error as CredentialLifecycleStoreError {
            throw error
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    func commitCredentialAccountDeletion(accountID: UUID, oldReference: String?) throws {
        guard let model = try providerModel(id: accountID) else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        _ = try providerRecord(model)
        if let oldReference {
            guard UUID(uuidString: oldReference) != nil, model.credentialReference == oldReference else {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            context.insert(VeyraSchemaV3.CredentialCleanup(credentialReference: oldReference, createdAt: now()))
        } else if model.credentialReference != nil {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        context.delete(model)
        do {
            try saveCredentialLifecycle()
        } catch let error as CredentialLifecycleStoreError {
            throw error
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    func pendingCredentialCleanups() throws -> [PendingCredentialCleanup] {
        try fetch(FetchDescriptor<VeyraSchemaV3.CredentialCleanup>(
            sortBy: [SortDescriptor(\.createdAt)]
        )).map {
            PendingCredentialCleanup(id: $0.id, credentialReference: $0.credentialReference, createdAt: $0.createdAt)
        }
    }

    func isCredentialReferenceInUse(_ reference: String) throws -> Bool {
        let expectedReference: String? = reference
        var descriptor = FetchDescriptor<ProviderAccount>(
            predicate: #Predicate { $0.credentialReference == expectedReference }
        )
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first != nil
    }

    func removeCredentialCleanup(id: UUID) throws {
        guard let model = try cleanupModel(id: id) else { return }
        context.delete(model)
        try saveCredentialLifecycle()
    }

    private func saveCredentialLifecycle() throws {
        do {
            try save()
        } catch {
            throw CredentialLifecycleStoreError.persistenceFailed
        }
    }

    private func cleanupModel(id: UUID) throws -> VeyraSchemaV3.CredentialCleanup? {
        var descriptor = FetchDescriptor<VeyraSchemaV3.CredentialCleanup>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    func conversationModelChoice(conversationID: UUID) throws -> ConversationModelChoice? {
        guard let selection = try conversationSelectionModel(conversationID: conversationID),
              let accountID = selection.account?.id else { return nil }
        return ConversationModelChoice(accountID: accountID, modelIdentifier: selection.modelIdentifier)
    }

    func setConversationModelChoice(conversationID: UUID, accountID: UUID, modelIdentifier: String) throws {
        let trimmed = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.invalidRelationship }
        guard let conversation = try conversationModel(id: conversationID),
              let account = try providerModel(id: accountID) else {
            throw RepositoryError.invalidRelationship
        }
        if let existing = try conversationSelectionModel(conversationID: conversationID) {
            existing.modelIdentifier = trimmed
            existing.account = account
            existing.selectedAt = now()
        } else {
            context.insert(ModelSelection(
                modelIdentifier: trimmed,
                scope: .conversation,
                selectedAt: now(),
                account: account,
                conversation: conversation
            ))
        }
        try save()
    }

    private func conversationSelectionModel(conversationID: UUID) throws -> ModelSelection? {
        let scope = ModelSelectionScope.conversation.rawValue
        var descriptor = FetchDescriptor<ModelSelection>(
            predicate: #Predicate { $0.conversation?.id == conversationID && $0.scopeRawValue == scope }
        )
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func projectModel(id: UUID) throws -> VeyraProject? {
        var descriptor = FetchDescriptor<VeyraProject>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func conversationModel(id: UUID) throws -> Conversation? {
        var descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func messageModels(conversationID: UUID) throws -> [Message] {
        try fetch(FetchDescriptor<Message>(
            predicate: #Predicate { $0.conversation?.id == conversationID },
            sortBy: [SortDescriptor(\.sequence)]
        ))
    }

    private func messageModel(id: UUID) throws -> Message? {
        var descriptor = FetchDescriptor<Message>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func providerModel(id: UUID) throws -> ProviderAccount? {
        var descriptor = FetchDescriptor<ProviderAccount>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func runModel(id: UUID) throws -> AgentRun? {
        var descriptor = FetchDescriptor<AgentRun>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    private func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) throws -> [Model] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw RepositoryError.persistenceFailed
        }
    }

    private func save() throws {
        do {
            try context.save()
        } catch {
            let container = context.container
            context.rollback()
            context = ModelContext(container)
            context.autosaveEnabled = false
            throw RepositoryError.persistenceFailed
        }
    }

    private func projectRecord(_ model: VeyraProject) -> ProjectRecord {
        ProjectRecord(
            id: model.id,
            name: model.name,
            description: model.projectDescription,
            createdAt: model.createdAt,
            updatedAt: model.updatedAt
        )
    }

    private func conversationRecord(_ model: Conversation) -> ConversationRecord {
        ConversationRecord(
            id: model.id,
            title: model.title,
            projectID: model.project?.id ?? model.projectID,
            createdAt: model.createdAt,
            updatedAt: model.updatedAt
        )
    }

    private func messageRecord(_ model: Message) -> MessageRecord {
        MessageRecord(
            id: model.id,
            conversationID: model.conversation?.id,
            role: model.role,
            kind: model.kind,
            body: model.body,
            sequence: model.sequence,
            createdAt: model.createdAt
        )
    }

    private func providerRecord(_ model: ProviderAccount) throws -> ProviderAccountRecord {
        let baseURL: URL?
        if let string = model.baseURLString {
            guard let parsed = URL(string: string) else { throw RepositoryError.invalidURL }
            do {
                try CustomProviderURL.validate(parsed)
            } catch {
                throw RepositoryError.invalidURL
            }
            baseURL = parsed
        } else {
            baseURL = nil
        }
        return ProviderAccountRecord(
            id: model.id,
            providerIdentifier: model.providerIdentifier,
            displayName: model.displayName,
            baseURL: baseURL,
            credentialReference: model.credentialReference,
            createdAt: model.createdAt,
            updatedAt: model.updatedAt
        )
    }

    private func agentRunRecord(_ model: AgentRun) -> AgentRunRecord {
        AgentRunRecord(
            id: model.id,
            conversationID: model.conversation?.id,
            state: AgentRunState(rawValue: model.stateRawValue) ?? .failed,
            createdAt: model.createdAt,
            updatedAt: model.updatedAt,
            completedAt: model.completedAt,
            errorCode: model.errorCode
        )
    }
}

// MARK: - Attachment files

struct StoredAttachment: Equatable, Sendable {
    let id: UUID
    let fileURL: URL
    let byteCount: Int64
    let sha256: String
}

enum AttachmentStoreError: Error, Equatable, LocalizedError, Sendable {
    case invalidIdentifier
    case missingFile
    case writeFailed
    case readFailed
    case deleteFailed

    var errorDescription: String? {
        switch self {
        case .invalidIdentifier: "The attachment identifier is invalid."
        case .missingFile: "The attachment file is missing."
        case .writeFailed: "The attachment could not be written."
        case .readFailed: "The attachment could not be read."
        case .deleteFailed: "The attachment could not be deleted."
        }
    }
}

actor AttachmentFileStore {
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtection]

    private let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        do {
            let directory: URL
            if let rootURL {
                guard rootURL.isFileURL,
                      rootURL.host == nil || rootURL.host == "" || rootURL.host == "localhost" else {
                    throw AttachmentStoreError.invalidIdentifier
                }
                directory = rootURL.standardizedFileURL
            } else {
                let support = try fileManager.url(
                    for: .applicationSupportDirectory,
                    in: .userDomainMask,
                    appropriateFor: nil,
                    create: true
                )
                directory = support
                    .appendingPathComponent("VEYRA", isDirectory: true)
                    .appendingPathComponent("Attachments", isDirectory: true)
                    .standardizedFileURL
            }
            if let type = try Self.fileType(at: directory, fileManager: fileManager), type != .typeDirectory {
                throw AttachmentStoreError.invalidIdentifier
            }
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            self.rootURL = directory.resolvingSymlinksInPath().standardizedFileURL
            try fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: self.rootURL.path)
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.writeFailed
        }
    }

    func write(data: Data, id: UUID = UUID()) throws -> StoredAttachment {
        do {
            let destination = try fileURL(for: id)
            try validateRegularFileIfPresent(at: destination)
            try data.write(to: destination, options: Self.writeOptions)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return StoredAttachment(
                id: id,
                fileURL: destination,
                byteCount: Int64(data.count),
                sha256: digest
            )
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.writeFailed
        }
    }

    func read(id: UUID) throws -> Data {
        do {
            let source = try fileURL(for: id)
            guard try validateRegularFileIfPresent(at: source) else {
                throw AttachmentStoreError.missingFile
            }
            return try Data(contentsOf: source)
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.readFailed
        }
    }

    func delete(id: UUID) throws {
        do {
            let source = try fileURL(for: id)
            guard try validateRegularFileIfPresent(at: source) else { return }
            try fileManager.removeItem(at: source)
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.deleteFailed
        }
    }

    func removeOrphans(retaining identifiers: Set<UUID>) throws -> [UUID] {
        do {
            try validateRoot()
            let contents = try fileManager.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            var orphans: [UUID] = []
            for url in contents where url.pathExtension == "attachment" {
                guard let identifier = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                      url.lastPathComponent == "\(identifier.uuidString.lowercased()).attachment" else {
                    continue
                }
                _ = try validateRegularFileIfPresent(at: url)
                if !identifiers.contains(identifier) {
                    orphans.append(identifier)
                }
            }
            for identifier in orphans {
                try delete(id: identifier)
            }
            return orphans.sorted { $0.uuidString < $1.uuidString }
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.deleteFailed
        }
    }

    func fileExists(id: UUID) throws -> Bool {
        do {
            return try validateRegularFileIfPresent(at: fileURL(for: id))
        } catch let error as AttachmentStoreError {
            throw error
        } catch {
            throw AttachmentStoreError.readFailed
        }
    }

    private func fileURL(for id: UUID) throws -> URL {
        try validateRoot()
        let candidate = rootURL
            .appendingPathComponent(id.uuidString.lowercased(), isDirectory: false)
            .appendingPathExtension("attachment")
            .standardizedFileURL
        guard candidate.deletingLastPathComponent().path == rootURL.path else {
            throw AttachmentStoreError.invalidIdentifier
        }
        return candidate
    }

    private func validateRoot() throws {
        guard rootURL.resolvingSymlinksInPath().standardizedFileURL.path == rootURL.path,
              try Self.fileType(at: rootURL, fileManager: fileManager) == .typeDirectory else {
            throw AttachmentStoreError.invalidIdentifier
        }
    }

    @discardableResult
    private func validateRegularFileIfPresent(at url: URL) throws -> Bool {
        guard let type = try Self.fileType(at: url, fileManager: fileManager) else { return false }
        guard type == .typeRegular else { throw AttachmentStoreError.invalidIdentifier }
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        guard (attributes[.referenceCount] as? NSNumber)?.intValue == 1 else {
            throw AttachmentStoreError.invalidIdentifier
        }
        return true
    }

    private static func fileType(at url: URL, fileManager: FileManager) throws -> FileAttributeType? {
        do {
            return try fileManager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }
}

// MARK: - Keychain credentials

struct CredentialReference: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static func generated() -> CredentialReference {
        CredentialReference(rawValue: UUID().uuidString.lowercased())
    }
}

enum KeychainCredentialError: Error, Equatable, LocalizedError, CustomStringConvertible, Sendable {
    case duplicateItem
    case itemNotFound
    case invalidData
    case interactionNotAllowed
    case unavailable
    case missingEntitlement
    case unexpectedStatus(OSStatus)

    init?(status: OSStatus) {
        switch status {
        case errSecSuccess: return nil
        case errSecDuplicateItem: self = .duplicateItem
        case errSecItemNotFound: self = .itemNotFound
        case errSecInteractionNotAllowed: self = .interactionNotAllowed
        case errSecNotAvailable: self = .unavailable
        case errSecMissingEntitlement: self = .missingEntitlement
        case errSecDecode: self = .invalidData
        default: self = .unexpectedStatus(status)
        }
    }

    var errorDescription: String? { description }

    var description: String {
        switch self {
        case .duplicateItem: "A credential already exists for this reference."
        case .itemNotFound: "The credential does not exist."
        case .invalidData: "The credential data is invalid."
        case .interactionNotAllowed: "The credential cannot be accessed without user interaction."
        case .unavailable: "Secure credential storage is currently unavailable."
        case .missingEntitlement: "The application is not entitled to access secure credential storage."
        case let .unexpectedStatus(status): "Keychain operation failed with status \(status)."
        }
    }
}

actor KeychainCredentialStore {
    private let service: String
    private let accessGroup: String?

    init(service: String = "com.shplash.veyra.provider-credentials", accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    func create(secret: Data, for reference: CredentialReference) throws {
        var query = baseQuery(reference: reference)
        query[kSecValueData as String] = secret
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        try check(status)
    }

    func read(reference: CredentialReference) throws -> Data {
        var query = baseQuery(reference: reference)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        try check(status)
        guard let data = result as? Data else { throw KeychainCredentialError.invalidData }
        return data
    }

    func status(reference: CredentialReference) throws -> KeychainCredentialStatus {
        var query = baseQuery(reference: reference)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        switch status {
        case errSecSuccess:
            return .configured
        case errSecItemNotFound:
            return .missing
        case errSecInteractionNotAllowed:
            return .locked
        case errSecNotAvailable:
            return .unavailable
        default:
            try check(status)
            return .missing
        }
    }

    func update(secret: Data, for reference: CredentialReference) throws {
        let status = SecItemUpdate(
            baseQuery(reference: reference) as CFDictionary,
            [
                kSecValueData as String: secret,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ] as CFDictionary
        )
        try check(status)
    }

    func replace(secret: Data, for reference: CredentialReference) throws {
        do {
            try update(secret: secret, for: reference)
        } catch KeychainCredentialError.itemNotFound {
            try create(secret: secret, for: reference)
        }
    }

    func delete(reference: CredentialReference) throws {
        let status = SecItemDelete(baseQuery(reference: reference) as CFDictionary)
        try check(status)
    }

    func deleteIfPresent(reference: CredentialReference) throws {
        do {
            try delete(reference: reference)
        } catch KeychainCredentialError.itemNotFound {
            return
        }
    }

    private func baseQuery(reference: CredentialReference) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference.rawValue,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func check(_ status: OSStatus) throws {
        if let error = KeychainCredentialError(status: status) {
            throw error
        }
    }
}
