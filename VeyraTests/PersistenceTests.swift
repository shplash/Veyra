import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class PersistenceTests: XCTestCase {
    private var container: ModelContainer!
    private var repository: SwiftDataRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        container = try VeyraPersistence.makeContainer(inMemory: true)
        repository = SwiftDataRepository(container: container)
    }

    override func tearDownWithError() throws {
        repository = nil
        container = nil
        try super.tearDownWithError()
    }

    func testSchemaCreatesEveryPhaseOneModel() throws {
        let names = Set(VeyraSchemaV2.models.map { String(describing: $0) })

        XCTAssertTrue(names.isSuperset(of: [
            "VeyraProject",
            "Conversation",
            "AgentTask",
            "Message",
            "Attachment",
            "ProviderAccount",
            "ModelSelection",
            "AgentRun",
            "AgentEvent",
            "ToolInvocation",
            "ApprovalRecord"
        ]))
    }

    func testMigrationPlanAdvancesFromVersionOneToTwo() {
        let versions = VeyraMigrationPlan.schemas.map(\.versionIdentifier)

        XCTAssertEqual(versions, [Schema.Version(1, 0, 0), Schema.Version(2, 0, 0)])
        XCTAssertEqual(VeyraMigrationPlan.stages.count, 1)
    }

    func testProjectCreateReadUpdateDelete() throws {
        let created = try repository.createProject(name: "Research", description: "Initial")

        let updated = try repository.updateProject(
            id: created.id,
            name: "Research v2",
            description: "Revised"
        )
        XCTAssertEqual(updated.name, "Research v2")
        XCTAssertEqual(try repository.project(id: created.id)?.description, "Revised")

        try repository.deleteProject(id: created.id)
        XCTAssertNil(try repository.project(id: created.id))
    }

    func testDeletingProjectCascadesToConversationsAndMessages() throws {
        let project = try repository.createProject(name: "Launch", description: "")
        let conversation = try repository.createConversation(title: "Kickoff", projectID: project.id)
        _ = try repository.appendMessage(
            conversationID: conversation.id,
            role: .user,
            kind: .text,
            body: "First"
        )

        try repository.deleteProject(id: project.id)

        XCTAssertNil(try repository.conversation(id: conversation.id))
        XCTAssertTrue(try repository.messages(conversationID: conversation.id).isEmpty)
    }

    func testConversationRejectsUnknownProjectRelationship() throws {
        XCTAssertThrowsError(
            try repository.createConversation(title: "Orphan", projectID: UUID())
        ) { error in
            XCTAssertEqual(error as? RepositoryError, .invalidRelationship)
        }
    }

    func testMessagesKeepMonotonicSequencePerConversation() throws {
        let conversation = try repository.createConversation(title: "Thread", projectID: nil)

        _ = try repository.appendMessage(conversationID: conversation.id, role: .user, kind: .text, body: "One")
        _ = try repository.appendMessage(conversationID: conversation.id, role: .assistant, kind: .text, body: "Two")
        _ = try repository.appendMessage(conversationID: conversation.id, role: .user, kind: .text, body: "Three")

        let sequences = try repository.messages(conversationID: conversation.id).map(\.sequence)
        XCTAssertEqual(sequences, [0, 1, 2])
    }

    func testAgentRunTransitionRecordsCompletionTimestamp() throws {
        let run = try repository.createAgentRun(conversationID: nil)
        XCTAssertEqual(run.state, .created)

        let failed = try repository.transitionAgentRun(id: run.id, to: .failed, errorCode: "timeout")

        XCTAssertEqual(failed.state, .failed)
        XCTAssertEqual(failed.errorCode, "timeout")
        XCTAssertNotNil(failed.completedAt)
    }

    func testDeletingAgentRunRemovesItFromStore() throws {
        let run = try repository.createAgentRun(conversationID: nil)

        try repository.deleteAgentRun(id: run.id)

        XCTAssertNil(try repository.agentRun(id: run.id))
    }

    func testMissingRecordsThrowNotFound() throws {
        XCTAssertThrowsError(try repository.deleteProject(id: UUID())) { error in
            XCTAssertEqual(error as? RepositoryError, .notFound)
        }
        XCTAssertThrowsError(try repository.renameConversation(id: UUID(), title: "x")) { error in
            XCTAssertEqual(error as? RepositoryError, .notFound)
        }
    }

    func testInMemoryStoresStayIsolated() throws {
        _ = try repository.createProject(name: "Only in first store", description: "")

        let otherContainer = try VeyraPersistence.makeContainer(inMemory: true)
        let otherRepository = SwiftDataRepository(container: otherContainer)

        XCTAssertEqual(try repository.allProjects().count, 1)
        XCTAssertTrue(try otherRepository.allProjects().isEmpty)
    }

    func testProviderAccountStoresReferenceAndNeverASecret() throws {
        let configuration = try ProviderAccountConfiguration(
            provider: .openAI,
            displayName: "Primary",
            baseURL: URL(string: "https://api.example.com/v1")
        )
        let reference = CredentialReference.generated()

        let account = try repository.createProviderAccount(
            configuration: configuration,
            credentialReference: reference.rawValue
        )

        XCTAssertEqual(account.credentialReference, reference.rawValue)
        XCTAssertEqual(account.baseURL?.absoluteString, "https://api.example.com/v1")

        let mirror = Mirror(reflecting: account)
        let fieldNames = mirror.children.compactMap(\.label)
        XCTAssertFalse(fieldNames.contains(where: { $0.lowercased().contains("key") }))
        XCTAssertFalse(fieldNames.contains(where: { $0.lowercased().contains("secret") }))
    }

    func testReplacingCredentialReferenceKeepsAccountIdentity() throws {
        let configuration = try ProviderAccountConfiguration(provider: .anthropic, displayName: "Work")
        let account = try repository.createProviderAccount(
            configuration: configuration,
            credentialReference: CredentialReference.generated().rawValue
        )
        let replacement = CredentialReference.generated()

        let updated = try repository.replaceCredentialReference(
            accountID: account.id,
            credentialReference: replacement.rawValue
        )

        XCTAssertEqual(updated.id, account.id)
        XCTAssertEqual(updated.credentialReference, replacement.rawValue)
        XCTAssertNotEqual(updated.credentialReference, account.credentialReference)
    }
}
