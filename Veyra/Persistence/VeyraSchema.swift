import Foundation
import SwiftData

enum VeyraSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [VeyraProject.self, Conversation.self, AgentTask.self]
    }

    @Model
    final class VeyraProject {
        @Attribute(.unique) var id: UUID
        var name: String
        var projectDescription: String
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            name: String,
            projectDescription: String = "",
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.projectDescription = projectDescription
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            title: String,
            projectID: UUID? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.title = title
            self.projectID = projectID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class AgentTask {
        @Attribute(.unique) var id: UUID
        var title: String
        var statusRawValue: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var errorMessage: String?

        init(
            id: UUID = UUID(),
            title: String,
            statusRawValue: String = AgentTaskStatus.queued.rawValue,
            projectID: UUID? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            errorMessage: String? = nil
        ) {
            self.id = id
            self.title = title
            self.statusRawValue = statusRawValue
            self.projectID = projectID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.errorMessage = errorMessage
        }
    }
}

enum VeyraSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            VeyraProject.self,
            Conversation.self,
            AgentTask.self,
            Message.self,
            Attachment.self,
            ProviderAccount.self,
            ModelSelection.self,
            AgentRun.self,
            AgentEvent.self,
            ToolInvocation.self,
            ApprovalRecord.self
        ]
    }

    @Model
    final class VeyraProject {
        @Attribute(.unique) var id: UUID
        var name: String
        var projectDescription: String
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \Conversation.project)
        var conversations: [Conversation] = []
        @Relationship(deleteRule: .cascade, inverse: \AgentTask.project)
        var tasks: [AgentTask] = []
        @Relationship(deleteRule: .cascade, inverse: \Attachment.project)
        var attachments: [Attachment] = []
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.project)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            name: String,
            projectDescription: String = "",
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.projectDescription = projectDescription
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func touch(at date: Date = .now) {
            updatedAt = date
        }
    }

    @Model
    final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var project: VeyraProject?
        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []
        @Relationship(deleteRule: .cascade, inverse: \Attachment.conversation)
        var attachments: [Attachment] = []
        @Relationship(deleteRule: .cascade, inverse: \AgentRun.conversation)
        var agentRuns: [AgentRun] = []
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.conversation)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            title: String,
            projectID: UUID? = nil,
            project: VeyraProject? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.title = title
            self.projectID = project?.id ?? projectID
            self.project = project
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func rename(to newTitle: String, at date: Date = .now) {
            title = newTitle
            updatedAt = date
        }
    }

    @Model
    final class AgentTask {
        @Attribute(.unique) var id: UUID
        var title: String
        var statusRawValue: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var errorMessage: String?
        var project: VeyraProject?

        var status: AgentTaskStatus {
            get { AgentTaskStatus(rawValue: statusRawValue) ?? .failed }
            set {
                statusRawValue = newValue.rawValue
                updatedAt = .now
            }
        }

        init(
            id: UUID = UUID(),
            title: String,
            status: AgentTaskStatus = .queued,
            projectID: UUID? = nil,
            project: VeyraProject? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            errorMessage: String? = nil
        ) {
            self.id = id
            self.title = title
            self.statusRawValue = status.rawValue
            self.projectID = project?.id ?? projectID
            self.project = project
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.errorMessage = errorMessage
        }
    }

    @Model
    final class Message {
        @Attribute(.unique) var id: UUID
        var roleRawValue: String
        var kindRawValue: String
        var body: String
        var sequence: Int
        var createdAt: Date
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            role: MessageRole,
            kind: MessageKind = .text,
            body: String,
            sequence: Int,
            createdAt: Date = .now,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.roleRawValue = role.rawValue
            self.kindRawValue = kind.rawValue
            self.body = body
            self.sequence = sequence
            self.createdAt = createdAt
            self.conversation = conversation
        }

        var role: MessageRole {
            get { MessageRole(rawValue: roleRawValue) ?? .system }
            set { roleRawValue = newValue.rawValue }
        }

        var kind: MessageKind {
            get { MessageKind(rawValue: kindRawValue) ?? .text }
            set { kindRawValue = newValue.rawValue }
        }
    }

    @Model
    final class Attachment {
        @Attribute(.unique) var id: UUID
        var displayName: String
        var mediaType: String
        var byteCount: Int64
        var sha256: String
        var createdAt: Date
        var project: VeyraProject?
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            displayName: String,
            mediaType: String,
            byteCount: Int64,
            sha256: String,
            createdAt: Date = .now,
            project: VeyraProject? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.displayName = displayName
            self.mediaType = mediaType
            self.byteCount = byteCount
            self.sha256 = sha256
            self.createdAt = createdAt
            self.project = project
            self.conversation = conversation
        }
    }

    @Model
    final class ProviderAccount {
        @Attribute(.unique) var id: UUID
        var providerIdentifier: String
        var displayName: String
        var baseURLString: String?
        var credentialReference: String
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.account)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            providerIdentifier: String,
            displayName: String,
            baseURLString: String? = nil,
            credentialReference: String,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.providerIdentifier = providerIdentifier
            self.displayName = displayName
            self.baseURLString = baseURLString
            self.credentialReference = credentialReference
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class ModelSelection {
        @Attribute(.unique) var id: UUID
        var modelIdentifier: String
        var scopeRawValue: String
        var isDefault: Bool
        var isFavourite: Bool
        var selectedAt: Date
        var account: ProviderAccount?
        var project: VeyraProject?
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            modelIdentifier: String,
            scope: ModelSelectionScope,
            isDefault: Bool = false,
            isFavourite: Bool = false,
            selectedAt: Date = .now,
            account: ProviderAccount? = nil,
            project: VeyraProject? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.modelIdentifier = modelIdentifier
            self.scopeRawValue = scope.rawValue
            self.isDefault = isDefault
            self.isFavourite = isFavourite
            self.selectedAt = selectedAt
            self.account = account
            self.project = project
            self.conversation = conversation
        }
    }

    @Model
    final class AgentRun {
        @Attribute(.unique) var id: UUID
        var stateRawValue: String
        var createdAt: Date
        var updatedAt: Date
        var completedAt: Date?
        var errorCode: String?
        var conversation: Conversation?
        @Relationship(deleteRule: .cascade, inverse: \AgentEvent.run)
        var events: [AgentEvent] = []
        @Relationship(deleteRule: .cascade, inverse: \ToolInvocation.run)
        var toolInvocations: [ToolInvocation] = []
        @Relationship(deleteRule: .cascade, inverse: \ApprovalRecord.run)
        var approvals: [ApprovalRecord] = []

        init(
            id: UUID = UUID(),
            state: AgentRunState = .created,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            completedAt: Date? = nil,
            errorCode: String? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.stateRawValue = state.rawValue
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.completedAt = completedAt
            self.errorCode = errorCode
            self.conversation = conversation
        }
    }

    @Model
    final class AgentEvent {
        @Attribute(.unique) var id: UUID
        var sequence: Int
        var kind: String
        var summary: String
        var createdAt: Date
        var run: AgentRun?

        init(
            id: UUID = UUID(),
            sequence: Int,
            kind: String,
            summary: String,
            createdAt: Date = .now,
            run: AgentRun? = nil
        ) {
            self.id = id
            self.sequence = sequence
            self.kind = kind
            self.summary = summary
            self.createdAt = createdAt
            self.run = run
        }
    }

    @Model
    final class ToolInvocation {
        @Attribute(.unique) var id: UUID
        var toolIdentifier: String
        var argumentsDigest: String
        var stateRawValue: String
        var resultSummary: String?
        var errorCode: String?
        var createdAt: Date
        var completedAt: Date?
        var run: AgentRun?
        @Relationship(deleteRule: .cascade, inverse: \ApprovalRecord.toolInvocation)
        var approvals: [ApprovalRecord] = []

        init(
            id: UUID = UUID(),
            toolIdentifier: String,
            argumentsDigest: String,
            state: ToolInvocationState = .proposed,
            resultSummary: String? = nil,
            errorCode: String? = nil,
            createdAt: Date = .now,
            completedAt: Date? = nil,
            run: AgentRun? = nil
        ) {
            self.id = id
            self.toolIdentifier = toolIdentifier
            self.argumentsDigest = argumentsDigest
            self.stateRawValue = state.rawValue
            self.resultSummary = resultSummary
            self.errorCode = errorCode
            self.createdAt = createdAt
            self.completedAt = completedAt
            self.run = run
        }
    }

    @Model
    final class ApprovalRecord {
        @Attribute(.unique) var id: UUID
        var decisionRawValue: String
        var argumentsDigest: String
        var resource: String
        var decidedAt: Date
        var expiresAt: Date?
        var run: AgentRun?
        var toolInvocation: ToolInvocation?

        init(
            id: UUID = UUID(),
            decision: ApprovalDecision,
            argumentsDigest: String,
            resource: String,
            decidedAt: Date = .now,
            expiresAt: Date? = nil,
            run: AgentRun? = nil,
            toolInvocation: ToolInvocation? = nil
        ) {
            self.id = id
            self.decisionRawValue = decision.rawValue
            self.argumentsDigest = argumentsDigest
            self.resource = resource
            self.decidedAt = decidedAt
            self.expiresAt = expiresAt
            self.run = run
            self.toolInvocation = toolInvocation
        }
    }
}

enum VeyraSchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            VeyraProject.self,
            Conversation.self,
            AgentTask.self,
            Message.self,
            Attachment.self,
            ProviderAccount.self,
            ModelSelection.self,
            AgentRun.self,
            AgentEvent.self,
            ToolInvocation.self,
            ApprovalRecord.self,
            CredentialCleanup.self
        ]
    }

    @Model
    final class VeyraProject {
        @Attribute(.unique) var id: UUID
        var name: String
        var projectDescription: String
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \Conversation.project)
        var conversations: [Conversation] = []
        @Relationship(deleteRule: .cascade, inverse: \AgentTask.project)
        var tasks: [AgentTask] = []
        @Relationship(deleteRule: .cascade, inverse: \Attachment.project)
        var attachments: [Attachment] = []
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.project)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            name: String,
            projectDescription: String = "",
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.projectDescription = projectDescription
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func touch(at date: Date = .now) {
            updatedAt = date
        }
    }

    @Model
    final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var project: VeyraProject?
        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []
        @Relationship(deleteRule: .cascade, inverse: \Attachment.conversation)
        var attachments: [Attachment] = []
        @Relationship(deleteRule: .cascade, inverse: \AgentRun.conversation)
        var agentRuns: [AgentRun] = []
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.conversation)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            title: String,
            projectID: UUID? = nil,
            project: VeyraProject? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.title = title
            self.projectID = project?.id ?? projectID
            self.project = project
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func rename(to newTitle: String, at date: Date = .now) {
            title = newTitle
            updatedAt = date
        }
    }

    @Model
    final class AgentTask {
        @Attribute(.unique) var id: UUID
        var title: String
        var statusRawValue: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var errorMessage: String?
        var project: VeyraProject?

        var status: AgentTaskStatus {
            get { AgentTaskStatus(rawValue: statusRawValue) ?? .failed }
            set {
                statusRawValue = newValue.rawValue
                updatedAt = .now
            }
        }

        init(
            id: UUID = UUID(),
            title: String,
            status: AgentTaskStatus = .queued,
            projectID: UUID? = nil,
            project: VeyraProject? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            errorMessage: String? = nil
        ) {
            self.id = id
            self.title = title
            self.statusRawValue = status.rawValue
            self.projectID = project?.id ?? projectID
            self.project = project
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.errorMessage = errorMessage
        }
    }

    @Model
    final class Message {
        @Attribute(.unique) var id: UUID
        var roleRawValue: String
        var kindRawValue: String
        var body: String
        var sequence: Int
        var createdAt: Date
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            role: MessageRole,
            kind: MessageKind = .text,
            body: String,
            sequence: Int,
            createdAt: Date = .now,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.roleRawValue = role.rawValue
            self.kindRawValue = kind.rawValue
            self.body = body
            self.sequence = sequence
            self.createdAt = createdAt
            self.conversation = conversation
        }

        var role: MessageRole {
            get { MessageRole(rawValue: roleRawValue) ?? .system }
            set { roleRawValue = newValue.rawValue }
        }

        var kind: MessageKind {
            get { MessageKind(rawValue: kindRawValue) ?? .text }
            set { kindRawValue = newValue.rawValue }
        }
    }

    @Model
    final class Attachment {
        @Attribute(.unique) var id: UUID
        var displayName: String
        var mediaType: String
        var byteCount: Int64
        var sha256: String
        var createdAt: Date
        var project: VeyraProject?
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            displayName: String,
            mediaType: String,
            byteCount: Int64,
            sha256: String,
            createdAt: Date = .now,
            project: VeyraProject? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.displayName = displayName
            self.mediaType = mediaType
            self.byteCount = byteCount
            self.sha256 = sha256
            self.createdAt = createdAt
            self.project = project
            self.conversation = conversation
        }
    }

    @Model
    final class ProviderAccount {
        @Attribute(.unique) var id: UUID
        var providerIdentifier: String
        var displayName: String
        var baseURLString: String?
        var credentialReference: String?
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \ModelSelection.account)
        var modelSelections: [ModelSelection] = []

        init(
            id: UUID = UUID(),
            providerIdentifier: String,
            displayName: String,
            baseURLString: String? = nil,
            credentialReference: String?,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.providerIdentifier = providerIdentifier
            self.displayName = displayName
            self.baseURLString = baseURLString
            self.credentialReference = credentialReference
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class ModelSelection {
        @Attribute(.unique) var id: UUID
        var modelIdentifier: String
        var scopeRawValue: String
        var isDefault: Bool
        var isFavourite: Bool
        var selectedAt: Date
        var account: ProviderAccount?
        var project: VeyraProject?
        var conversation: Conversation?

        init(
            id: UUID = UUID(),
            modelIdentifier: String,
            scope: ModelSelectionScope,
            isDefault: Bool = false,
            isFavourite: Bool = false,
            selectedAt: Date = .now,
            account: ProviderAccount? = nil,
            project: VeyraProject? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.modelIdentifier = modelIdentifier
            self.scopeRawValue = scope.rawValue
            self.isDefault = isDefault
            self.isFavourite = isFavourite
            self.selectedAt = selectedAt
            self.account = account
            self.project = project
            self.conversation = conversation
        }
    }

    @Model
    final class AgentRun {
        @Attribute(.unique) var id: UUID
        var stateRawValue: String
        var createdAt: Date
        var updatedAt: Date
        var completedAt: Date?
        var errorCode: String?
        var conversation: Conversation?
        @Relationship(deleteRule: .cascade, inverse: \AgentEvent.run)
        var events: [AgentEvent] = []
        @Relationship(deleteRule: .cascade, inverse: \ToolInvocation.run)
        var toolInvocations: [ToolInvocation] = []
        @Relationship(deleteRule: .cascade, inverse: \ApprovalRecord.run)
        var approvals: [ApprovalRecord] = []

        init(
            id: UUID = UUID(),
            state: AgentRunState = .created,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            completedAt: Date? = nil,
            errorCode: String? = nil,
            conversation: Conversation? = nil
        ) {
            self.id = id
            self.stateRawValue = state.rawValue
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.completedAt = completedAt
            self.errorCode = errorCode
            self.conversation = conversation
        }
    }

    @Model
    final class AgentEvent {
        @Attribute(.unique) var id: UUID
        var sequence: Int
        var kind: String
        var summary: String
        var createdAt: Date
        var run: AgentRun?

        init(
            id: UUID = UUID(),
            sequence: Int,
            kind: String,
            summary: String,
            createdAt: Date = .now,
            run: AgentRun? = nil
        ) {
            self.id = id
            self.sequence = sequence
            self.kind = kind
            self.summary = summary
            self.createdAt = createdAt
            self.run = run
        }
    }

    @Model
    final class ToolInvocation {
        @Attribute(.unique) var id: UUID
        var toolIdentifier: String
        var argumentsDigest: String
        var stateRawValue: String
        var resultSummary: String?
        var errorCode: String?
        var createdAt: Date
        var completedAt: Date?
        var run: AgentRun?
        @Relationship(deleteRule: .cascade, inverse: \ApprovalRecord.toolInvocation)
        var approvals: [ApprovalRecord] = []

        init(
            id: UUID = UUID(),
            toolIdentifier: String,
            argumentsDigest: String,
            state: ToolInvocationState = .proposed,
            resultSummary: String? = nil,
            errorCode: String? = nil,
            createdAt: Date = .now,
            completedAt: Date? = nil,
            run: AgentRun? = nil
        ) {
            self.id = id
            self.toolIdentifier = toolIdentifier
            self.argumentsDigest = argumentsDigest
            self.stateRawValue = state.rawValue
            self.resultSummary = resultSummary
            self.errorCode = errorCode
            self.createdAt = createdAt
            self.completedAt = completedAt
            self.run = run
        }
    }

    @Model
    final class ApprovalRecord {
        @Attribute(.unique) var id: UUID
        var decisionRawValue: String
        var argumentsDigest: String
        var resource: String
        var decidedAt: Date
        var expiresAt: Date?
        var run: AgentRun?
        var toolInvocation: ToolInvocation?

        init(
            id: UUID = UUID(),
            decision: ApprovalDecision,
            argumentsDigest: String,
            resource: String,
            decidedAt: Date = .now,
            expiresAt: Date? = nil,
            run: AgentRun? = nil,
            toolInvocation: ToolInvocation? = nil
        ) {
            self.id = id
            self.decisionRawValue = decision.rawValue
            self.argumentsDigest = argumentsDigest
            self.resource = resource
            self.decidedAt = decidedAt
            self.expiresAt = expiresAt
            self.run = run
            self.toolInvocation = toolInvocation
        }
    }

    @Model
    final class CredentialCleanup {
        @Attribute(.unique) var id: UUID
        var credentialReference: String
        var createdAt: Date

        init(
            id: UUID = UUID(),
            credentialReference: String,
            createdAt: Date = .now
        ) {
            self.id = id
            self.credentialReference = credentialReference
            self.createdAt = createdAt
        }
    }
}

enum VeyraMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [VeyraSchemaV1.self, VeyraSchemaV2.self, VeyraSchemaV3.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2, migrateV2toV3]
    }

    static var migrateV1toV2: MigrationStage {
        MigrationStage.custom(
            fromVersion: VeyraSchemaV1.self,
            toVersion: VeyraSchemaV2.self,
            willMigrate: nil,
            didMigrate: { context in
                let projects = try context.fetch(FetchDescriptor<VeyraSchemaV2.VeyraProject>())
                let projectsByID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
                for conversation in try context.fetch(FetchDescriptor<VeyraSchemaV2.Conversation>()) {
                    if let projectID = conversation.projectID {
                        conversation.project = projectsByID[projectID]
                    }
                }
                for task in try context.fetch(FetchDescriptor<VeyraSchemaV2.AgentTask>()) {
                    if let projectID = task.projectID {
                        task.project = projectsByID[projectID]
                    }
                }
                try context.save()
            }
        )
    }

    static var migrateV2toV3: MigrationStage {
        MigrationStage.lightweight(
            fromVersion: VeyraSchemaV2.self,
            toVersion: VeyraSchemaV3.self
        )
    }
}

enum MessageRole: String, Codable, CaseIterable, Sendable {
    case system
    case user
    case assistant
    case tool
}

enum MessageKind: String, Codable, CaseIterable, Sendable {
    case text
    case image
    case file
    case tool
}

enum ModelSelectionScope: String, Codable, CaseIterable, Sendable {
    case global
    case project
    case conversation
}

enum AgentRunState: String, Codable, CaseIterable, Sendable {
    case created
    case preparing
    case requestingModel
    case evaluatingResponse
    case awaitingApproval
    case executingTools
    case compacting
    case completed
    case failed
    case cancelled
    case suspended
}

enum ToolInvocationState: String, Codable, CaseIterable, Sendable {
    case proposed
    case awaitingApproval
    case running
    case completed
    case failed
    case cancelled
    case denied
}

enum ApprovalDecision: String, Codable, CaseIterable, Sendable {
    case approved
    case denied
    case revoked
}

enum VeyraPersistence {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: VeyraSchemaV3.self)
        return try makeContainer(
            schema: schema,
            configuration: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        )
    }

    static func makeContainer(storeURL: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: VeyraSchemaV3.self)
        return try makeContainer(
            schema: schema,
            configuration: ModelConfiguration(schema: schema, url: storeURL)
        )
    }

    private static func makeContainer(schema: Schema, configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            migrationPlan: VeyraMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
