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
    let credentialReference: String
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
    case persistenceFailed

    var errorDescription: String? {
        switch self {
        case .notFound: "The requested record does not exist."
        case .invalidRelationship: "A related record does not exist."
        case .invalidURL: "The stored URL is invalid."
        case .persistenceFailed: "The local record could not be saved."
        }
    }
}

@MainActor
protocol ProjectRepository {
    func create(name: String, description: String) throws -> ProjectRecord
    func fetch(id: UUID) throws -> ProjectRecord?
    func fetchAll() throws -> [ProjectRecord]
    func update(id: UUID, name: String, description: String) throws -> ProjectRecord
    func delete(id: UUID) throws
}

@MainActor
protocol ConversationRepository {
    func create(title: String, projectID: UUID?) throws -> ConversationRecord
    func fetch(id: UUID) throws -> ConversationRecord?
    func fetchAll(projectID: UUID?) throws -> [ConversationRecord]
    func rename(id: UUID, title: String) throws -> ConversationRecord
    func delete(id: UUID) throws
}

@MainActor
protocol MessageRepository {
    func append(
        conversationID: UUID,
        role: MessageRole,
        kind: MessageKind,
        body: String
    ) throws -> MessageRecord
    func fetchAll(conversationID: UUID) throws -> [MessageRecord]
    func delete(id: UUID) throws
}

@MainActor
protocol ProviderAccountRepository {
    func create(configuration: ProviderAccountConfiguration, credentialReference: String) throws -> ProviderAccountRecord
    func fetch(id: UUID) throws -> ProviderAccountRecord?
    func fetchAll() throws -> [ProviderAccountRecord]
    func replaceCredentialReference(accountID: UUID, credentialReference: String) throws -> ProviderAccountRecord
    func delete(id: UUID) throws
}

@MainActor
protocol AgentRunRepository {
    func create(conversationID: UUID?) throws -> AgentRunRecord
    func transition(id: UUID, to state: AgentRunState, errorCode: String?) throws -> AgentRunRecord
    func fetch(id: UUID) throws -> AgentRunRecord?
    func delete(id: UUID) throws
}

@MainActor
final class SwiftDataRepository: ProjectRepository, ConversationRepository, MessageRepository, ProviderAccountRepository, AgentRunRepository {
    private let context: ModelContext
    private let now: @Sendable () -> Date

    init(container: ModelContainer, now: @escaping @Sendable () -> Date = { .now }) {
        context = ModelContext(container)
        self.now = now
    }

    func create(name: String, description: String) throws -> ProjectRecord {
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

    func fetch(id: UUID) throws -> ProjectRecord? {
        try fetchProject(id: id).map(projectRecord)
    }

    func fetchAll() throws -> [ProjectRecord] {
        var descriptor = FetchDescriptor<VeyraProject>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 500
        return try context.fetch(descriptor).map(projectRecord)
    }

    func update(id: UUID, name: String, description: String) throws -> ProjectRecord {
        guard let model = try fetchProject(id: id) else { throw RepositoryError.notFound }
        model.name = name
        model.projectDescription = description
        model.touch(at: now())
        try save()
        return projectRecord(model)
    }

    func delete(id: UUID) throws {
        guard let model = try fetchProject(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func create(title: String, projectID: UUID?) throws -> ConversationRecord {
        let project: VeyraProject?
        if let projectID {
            guard let found = try fetchProject(id: projectID) else {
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

    func fetch(id: UUID) throws -> ConversationRecord? {
        try fetchConversation(id: id).map(conversationRecord)
    }

    func fetchAll(projectID: UUID?) throws -> [ConversationRecord] {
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
        return try context.fetch(descriptor).map(conversationRecord)
    }

    func rename(id: UUID, title: String) throws -> ConversationRecord {
        guard let model = try fetchConversation(id: id) else { throw RepositoryError.notFound }
        model.rename(to: title, at: now())
        try save()
        return conversationRecord(model)
    }

    func deleteConversation(id: UUID) throws {
        guard let model = try fetchConversation(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func append(
        conversationID: UUID,
        role: MessageRole,
        kind: MessageKind,
        body: String
    ) throws -> MessageRecord {
        guard let conversation = try fetchConversation(id: conversationID) else {
            throw RepositoryError.invalidRelationship
        }
        let existing = try fetchMessages(conversationID: conversationID)
        let model = Message(
            role: role,
            kind: kind,
            body: body,
            sequence: (existing.last?.sequence ?? -1) + 1,
            createdAt: now(),
            conversation: conversation
        )
        context.insert(model)
        conversation.updatedAt = now()
        try save()
        return messageRecord(model)
    }

    func fetchAll(conversationID: UUID) throws -> [MessageRecord] {
        try fetchMessages(conversationID: conversationID).map(messageRecord)
    }

    func deleteMessage(id: UUID) throws {
        guard let model = try fetchMessage(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func create(
        configuration: ProviderAccountConfiguration,
        credentialReference: String
    ) throws -> ProviderAccountRecord {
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

    func fetchProviderAccount(id: UUID) throws -> ProviderAccountRecord? {
        try fetchProvider(id: id).map { try providerRecord($0) }
    }

    func fetchAllProviderAccounts() throws -> [ProviderAccountRecord] {
        try context.fetch(FetchDescriptor<ProviderAccount>(sortBy: [SortDescriptor(\.displayName)]))
            .map(providerRecord)
    }

    func replaceCredentialReference(
        accountID: UUID,
        credentialReference: String
    ) throws -> ProviderAccountRecord {
        guard let model = try fetchProvider(id: accountID) else { throw RepositoryError.notFound }
        model.credentialReference = credentialReference
        model.updatedAt = now()
        try save()
        return try providerRecord(model)
    }

    func deleteProviderAccount(id: UUID) throws {
        guard let model = try fetchProvider(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    func create(conversationID: UUID?) throws -> AgentRunRecord {
        let conversation: Conversation?
        if let conversationID {
            guard let found = try fetchConversation(id: conversationID) else {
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

    func transition(id: UUID, to state: AgentRunState, errorCode: String?) throws -> AgentRunRecord {
        guard let model = try fetchRun(id: id) else { throw RepositoryError.notFound }
        model.stateRawValue = state.rawValue
        model.updatedAt = now()
        model.errorCode = errorCode
        if [.completed, .failed, .cancelled].contains(state) {
            model.completedAt = model.updatedAt
        }
        try save()
        return agentRunRecord(model)
    }

    func fetchAgentRun(id: UUID) throws -> AgentRunRecord? {
        try fetchRun(id: id).map(agentRunRecord)
    }

    func deleteAgentRun(id: UUID) throws {
        guard let model = try fetchRun(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }

    private func fetchProject(id: UUID) throws -> VeyraProject? {
        var descriptor = FetchDescriptor<VeyraProject>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchConversation(id: UUID) throws -> Conversation? {
        var descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchMessages(conversationID: UUID) throws -> [Message] {
        try context.fetch(FetchDescriptor<Message>(
            predicate: #Predicate { $0.conversation?.id == conversationID },
            sortBy: [SortDescriptor(\.sequence)]
        ))
    }

    private func fetchMessage(id: UUID) throws -> Message? {
        var descriptor = FetchDescriptor<Message>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchProvider(id: UUID) throws -> ProviderAccount? {
        var descriptor = FetchDescriptor<ProviderAccount>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchRun(id: UUID) throws -> AgentRun? {
        var descriptor = FetchDescriptor<AgentRun>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func save() throws {
        do {
            try context.save()
        } catch {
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

// Protocol disambiguation helpers keep the public repository contracts concise.
extension SwiftDataRepository {
    func delete(id: UUID) throws { try deleteProject(id: id) }
    func fetch(id: UUID) throws -> ConversationRecord? { try fetchConversation(id: id).map(conversationRecord) }
    func deleteProject(id: UUID) throws {
        guard let model = try fetchProject(id: id) else { throw RepositoryError.notFound }
        context.delete(model)
        try save()
    }
    func delete(id: UUID) throws -> Void { try deleteConversation(id: id) }
    func delete(id: UUID, recordType: MessageRecord.Type) throws { try deleteMessage(id: id) }
    func fetch(id: UUID) throws -> ProviderAccountRecord? { try fetchProviderAccount(id: id) }
    func fetchAll() throws -> [ProviderAccountRecord] { try fetchAllProviderAccounts() }
    func delete(id: UUID) throws { try deleteProviderAccount(id: id) }
    func fetch(id: UUID) throws -> AgentRunRecord? { try fetchAgentRun(id: id) }
    func delete(id: UUID) throws { try deleteAgentRun(id: id) }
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
    private let rootURL: URL
    private let fileManager: FileManager

    init(rootURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        if let rootURL {
            self.rootURL = rootURL.standardizedFileURL
        } else {
            let support = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            self.rootURL = support
                .appendingPathComponent("VEYRA", isDirectory: true)
                .appendingPathComponent("Attachments", isDirectory: true)
                .standardizedFileURL
        }
        try fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
    }

    func write(data: Data, id: UUID = UUID()) throws -> StoredAttachment {
        let destination = try fileURL(for: id)
        do {
            try data.write(to: destination, options: [.atomic, .completeFileProtection])
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return StoredAttachment(
                id: id,
                fileURL: destination,
                byteCount: Int64(data.count),
                sha256: digest
            )
        } catch {
            throw AttachmentStoreError.writeFailed
        }
    }

    func read(id: UUID) throws -> Data {
        let source = try fileURL(for: id)
        guard fileManager.fileExists(atPath: source.path) else {
            throw AttachmentStoreError.missingFile
        }
        do {
            return try Data(contentsOf: source, options: .mappedIfSafe)
        } catch {
            throw AttachmentStoreError.readFailed
        }
    }

    func delete(id: UUID) throws {
        let source = try fileURL(for: id)
        guard fileManager.fileExists(atPath: source.path) else { return }
        do {
            try fileManager.removeItem(at: source)
        } catch {
            throw AttachmentStoreError.deleteFailed
        }
    }

    func removeOrphans(retaining identifiers: Set<UUID>) throws -> [UUID] {
        let contents = try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        var removed: [UUID] = []
        for url in contents where url.pathExtension == "attachment" {
            guard let identifier = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
                continue
            }
            if !identifiers.contains(identifier) {
                try fileManager.removeItem(at: url)
                removed.append(identifier)
            }
        }
        return removed
    }

    func fileExists(id: UUID) throws -> Bool {
        fileManager.fileExists(atPath: try fileURL(for: id).path)
    }

    private func fileURL(for id: UUID) throws -> URL {
        let candidate = rootURL
            .appendingPathComponent(id.uuidString.lowercased(), isDirectory: false)
            .appendingPathExtension("attachment")
            .standardizedFileURL
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard candidate.path.hasPrefix(rootPath) else {
            throw AttachmentStoreError.invalidIdentifier
        }
        return candidate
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
    case unexpectedStatus(OSStatus)

    var errorDescription: String? { description }

    var description: String {
        switch self {
        case .duplicateItem: "A credential already exists for this reference."
        case .itemNotFound: "The credential does not exist."
        case .invalidData: "The credential data is invalid."
        case .interactionNotAllowed: "The credential is unavailable while the device is locked."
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

    func update(secret: Data, for reference: CredentialReference) throws {
        let status = SecItemUpdate(
            baseQuery(reference: reference) as CFDictionary,
            [kSecValueData as String: secret] as CFDictionary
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
            kSecUseDataProtectionKeychain as String: true
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess:
            return
        case errSecDuplicateItem:
            throw KeychainCredentialError.duplicateItem
        case errSecItemNotFound:
            throw KeychainCredentialError.itemNotFound
        case errSecInteractionNotAllowed, errSecNotAvailable:
            throw KeychainCredentialError.interactionNotAllowed
        case errSecDecode:
            throw KeychainCredentialError.invalidData
        default:
            throw KeychainCredentialError.unexpectedStatus(status)
        }
    }
}
