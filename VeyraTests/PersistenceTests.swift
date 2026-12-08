import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class PersistenceTests: XCTestCase {
    func testDeletingProjectCascadesThroughAllOwnedRecordsOnly() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let unrelated = try insertGraph(in: container)

        try repository.deleteProject(id: graph.projectID)

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.union(unrelated.allIDs).subtracting(graph.projectCascade))
        XCTAssertNil(try SwiftDataRepository(container: container).project(id: graph.projectID))
        let context = ModelContext(container)
        let account = try XCTUnwrap(context.fetch(FetchDescriptor<ProviderAccount>()).first { $0.id == graph.accountID })
        XCTAssertEqual(account.modelSelections.map(\.id), [graph.globalSelectionID])
    }

    func testDeletingConversationCascadesWithoutDeletingProjectOrItsOtherChildren() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let unrelated = try insertGraph(in: container)

        try repository.deleteConversation(id: graph.conversationID)

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.union(unrelated.allIDs).subtracting(graph.conversationCascade))
        let context = ModelContext(container)
        let project = try XCTUnwrap(context.fetch(FetchDescriptor<VeyraProject>()).first { $0.id == graph.projectID })
        XCTAssertTrue(project.conversations.isEmpty)
        XCTAssertEqual(project.tasks.count, 1)
        XCTAssertEqual(project.attachments.count, 1)
        XCTAssertEqual(project.modelSelections.count, 1)
    }

    func testDeletingRunCascadesToEventsToolsAndBothApprovalPathsOnly() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let unrelated = try insertGraph(in: container)

        try repository.deleteAgentRun(id: graph.runID)

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.union(unrelated.allIDs).subtracting(graph.runCascade))
        let context = ModelContext(container)
        let conversation = try XCTUnwrap(context.fetch(FetchDescriptor<Conversation>()).first { $0.id == graph.conversationID })
        XCTAssertTrue(conversation.agentRuns.isEmpty)
        XCTAssertEqual(conversation.messages.count, 1)
    }

    func testDeletingToolCascadesToItsApprovalsButPreservesRunAndRunOnlyApproval() throws {
        let (container, _) = try makeStore()
        let graph = try insertGraph(in: container)
        let unrelated = try insertGraph(in: container)
        let context = ModelContext(container)
        let tool = try XCTUnwrap(context.fetch(FetchDescriptor<ToolInvocation>()).first { $0.id == graph.toolID })

        context.delete(tool)
        try context.save()

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.union(unrelated.allIDs).subtracting(graph.toolCascade))
        let reader = ModelContext(container)
        let run = try XCTUnwrap(reader.fetch(FetchDescriptor<AgentRun>()).first { $0.id == graph.runID })
        XCTAssertTrue(run.toolInvocations.isEmpty)
        XCTAssertEqual(run.events.count, 1)
        XCTAssertEqual(run.approvals.count, 1)
    }

    func testDeletingProviderCascadesToSelectionsWithoutDeletingScopeOwners() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let unrelated = try insertGraph(in: container)

        try repository.deleteProviderAccount(id: graph.accountID)

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.union(unrelated.allIDs).subtracting(graph.selectionIDs.union([graph.accountID])))
        let context = ModelContext(container)
        let project = try XCTUnwrap(context.fetch(FetchDescriptor<VeyraProject>()).first { $0.id == graph.projectID })
        let conversation = try XCTUnwrap(context.fetch(FetchDescriptor<Conversation>()).first { $0.id == graph.conversationID })
        XCTAssertTrue(project.modelSelections.isEmpty)
        XCTAssertTrue(conversation.modelSelections.isEmpty)
    }

    func testDeletingLeafRecordsNullifiesInversesWithoutDeletingOwners() throws {
        let (container, _) = try makeStore()
        let graph = try insertGraph(in: container)
        let context = ModelContext(container)
        for model in try context.fetch(FetchDescriptor<AgentTask>()) { context.delete(model) }
        for model in try context.fetch(FetchDescriptor<Message>()) { context.delete(model) }
        for model in try context.fetch(FetchDescriptor<Attachment>()) { context.delete(model) }
        for model in try context.fetch(FetchDescriptor<ModelSelection>()) { context.delete(model) }
        for model in try context.fetch(FetchDescriptor<AgentEvent>()) { context.delete(model) }
        for model in try context.fetch(FetchDescriptor<ApprovalRecord>()) { context.delete(model) }
        try context.save()

        XCTAssertEqual(try storedIDs(in: container), graph.allIDs.subtracting(graph.leafIDs))
        let reader = ModelContext(container)
        let project = try XCTUnwrap(reader.fetch(FetchDescriptor<VeyraProject>()).first)
        let conversation = try XCTUnwrap(reader.fetch(FetchDescriptor<Conversation>()).first)
        let account = try XCTUnwrap(reader.fetch(FetchDescriptor<ProviderAccount>()).first)
        let run = try XCTUnwrap(reader.fetch(FetchDescriptor<AgentRun>()).first)
        let tool = try XCTUnwrap(reader.fetch(FetchDescriptor<ToolInvocation>()).first)
        XCTAssertTrue(project.tasks.isEmpty && project.attachments.isEmpty && project.modelSelections.isEmpty)
        XCTAssertTrue(conversation.messages.isEmpty && conversation.attachments.isEmpty && conversation.modelSelections.isEmpty)
        XCTAssertTrue(account.modelSelections.isEmpty)
        XCTAssertTrue(run.events.isEmpty && run.approvals.isEmpty)
        XCTAssertTrue(tool.approvals.isEmpty)
        XCTAssertEqual(conversation.project?.id, project.id)
        XCTAssertEqual(run.conversation?.id, conversation.id)
        XCTAssertEqual(tool.run?.id, run.id)
    }

    private struct Graph {
        let projectID: UUID
        let conversationID: UUID
        let accountID: UUID
        let globalSelectionID: UUID
        let runID: UUID
        let toolID: UUID
        let projectCascade: Set<UUID>
        let conversationCascade: Set<UUID>
        let runCascade: Set<UUID>
        let toolCascade: Set<UUID>
        let selectionIDs: Set<UUID>
        let leafIDs: Set<UUID>

        var allIDs: Set<UUID> {
            projectCascade.union([accountID, globalSelectionID])
        }
    }

    private func insertGraph(in container: ModelContainer) throws -> Graph {
        let context = ModelContext(container)
        let project = VeyraProject(name: "Project", projectDescription: "Description")
        let conversation = Conversation(title: "Thread", project: project)
        let task = AgentTask(title: "Task", status: .waitingForApproval, project: project)
        let message = Message(role: .assistant, kind: .text, body: "Reply", sequence: 0, conversation: conversation)
        let projectAttachment = Attachment(displayName: "Project file", mediaType: "text/plain", byteCount: 1, sha256: "digest", project: project)
        let conversationAttachment = Attachment(displayName: "Conversation file", mediaType: "text/plain", byteCount: 2, sha256: "digest", conversation: conversation)
        let account = ProviderAccount(providerIdentifier: "custom", displayName: "Account", credentialReference: CredentialReference.generated().rawValue)
        let globalSelection = ModelSelection(modelIdentifier: "global-model", scope: .global, account: account)
        let projectSelection = ModelSelection(modelIdentifier: "project-model", scope: .project, account: account, project: project)
        let conversationSelection = ModelSelection(modelIdentifier: "conversation-model", scope: .conversation, account: account, conversation: conversation)
        let run = AgentRun(state: .awaitingApproval, conversation: conversation)
        let event = AgentEvent(sequence: 0, kind: "state", summary: "Awaiting approval", run: run)
        let tool = ToolInvocation(toolIdentifier: "local.read", argumentsDigest: "digest", run: run)
        let runApproval = ApprovalRecord(decision: .approved, argumentsDigest: "digest", resource: "project", run: run)
        let toolApproval = ApprovalRecord(decision: .denied, argumentsDigest: "digest", resource: "project", toolInvocation: tool)
        let sharedApproval = ApprovalRecord(decision: .revoked, argumentsDigest: "digest", resource: "project", run: run, toolInvocation: tool)
        context.insert(project)
        context.insert(conversation)
        context.insert(task)
        context.insert(message)
        context.insert(projectAttachment)
        context.insert(conversationAttachment)
        context.insert(account)
        context.insert(globalSelection)
        context.insert(projectSelection)
        context.insert(conversationSelection)
        context.insert(run)
        context.insert(event)
        context.insert(tool)
        context.insert(runApproval)
        context.insert(toolApproval)
        context.insert(sharedApproval)
        try context.save()

        let toolCascade: Set<UUID> = [tool.id, toolApproval.id, sharedApproval.id]
        let runCascade = toolCascade.union([run.id, event.id, runApproval.id])
        let conversationCascade = runCascade.union([conversation.id, message.id, conversationAttachment.id, conversationSelection.id])
        let projectCascade = conversationCascade.union([project.id, task.id, projectAttachment.id, projectSelection.id])
        let selections: Set<UUID> = [globalSelection.id, projectSelection.id, conversationSelection.id]
        let leaves = selections.union([task.id, message.id, projectAttachment.id, conversationAttachment.id, event.id, runApproval.id, toolApproval.id, sharedApproval.id])
        return Graph(
            projectID: project.id, conversationID: conversation.id, accountID: account.id,
            globalSelectionID: globalSelection.id, runID: run.id, toolID: tool.id,
            projectCascade: projectCascade, conversationCascade: conversationCascade,
            runCascade: runCascade, toolCascade: toolCascade, selectionIDs: selections, leafIDs: leaves
        )
    }

    private func storedIDs(in container: ModelContainer) throws -> Set<UUID> {
        let context = ModelContext(container)
        var ids = Set(try context.fetch(FetchDescriptor<VeyraProject>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<Conversation>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<AgentTask>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<Message>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<Attachment>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<ProviderAccount>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<ModelSelection>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<AgentRun>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<AgentEvent>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<ToolInvocation>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<ApprovalRecord>()).map(\.id))
        return ids
    }

    private func assertRepositoryError(
        _ expected: RepositoryError, _ operation: () throws -> Void,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? RepositoryError, expected, file: file, line: line)
        }
    }

    private func makeStore(at date: Date = Date(timeIntervalSince1970: 100)) throws -> (ModelContainer, SwiftDataRepository) {
        let container = try VeyraPersistence.makeContainer(inMemory: true)
        return (container, SwiftDataRepository(container: container, now: { date }))
    }

    func testSchemaDeclaresAllPhaseOneModels() {
        XCTAssertEqual(VeyraSchemaV1.models.count, 3)
        XCTAssertEqual(VeyraSchemaV2.models.count, 11)
        XCTAssertEqual(VeyraSchemaV3.models.count, 12)
    }

    func testMigrationPlanAdvancesFromVersionOneThroughThree() {
        let versions = VeyraMigrationPlan.schemas.map { $0.versionIdentifier }

        XCTAssertEqual(versions, [Schema.Version(1, 0, 0), Schema.Version(2, 0, 0), Schema.Version(3, 0, 0)])
        XCTAssertEqual(VeyraMigrationPlan.stages.count, 2)
    }

    private struct CredentialMigrationFixture {
        let accountIDs = [UUID(), UUID()]
        let selectionIDs = [UUID(), UUID(), UUID()]
        let projectID = UUID()
        let conversationID = UUID()
        let uncredentialedAccountID = UUID()
        let cleanupID = UUID()
        let references = [CredentialReference.generated().rawValue, "legacy-opaque-reference"]
        let cleanupReference = CredentialReference.generated().rawValue
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_500)
    }

    private func createVersionTwoCredentialStore(at url: URL, fixture: CredentialMigrationFixture) throws {
        try autoreleasepool {
            let schema = Schema(versionedSchema: VeyraSchemaV2.self)
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]
            )
            let context = ModelContext(container)
            let project = VeyraSchemaV2.VeyraProject(
                id: fixture.projectID, name: "Migration project", projectDescription: "Retained description",
                createdAt: fixture.createdAt, updatedAt: fixture.updatedAt
            )
            let conversation = VeyraSchemaV2.Conversation(
                id: fixture.conversationID, title: "Migration thread", project: project,
                createdAt: fixture.createdAt, updatedAt: fixture.updatedAt
            )
            context.insert(project)
            context.insert(conversation)
            var accounts: [VeyraSchemaV2.ProviderAccount] = []
            for index in fixture.accountIDs.indices {
                let account = VeyraSchemaV2.ProviderAccount(
                    id: fixture.accountIDs[index], providerIdentifier: "custom", displayName: "Account \(index)",
                    baseURLString: index == 0 ? "https://api.example.com/v1" : nil,
                    credentialReference: fixture.references[index],
                    createdAt: fixture.createdAt.addingTimeInterval(Double(index)),
                    updatedAt: fixture.updatedAt.addingTimeInterval(Double(index))
                )
                context.insert(account)
                accounts.append(account)
            }
            for (index, scope) in ModelSelectionScope.allCases.enumerated() {
                context.insert(VeyraSchemaV2.ModelSelection(
                    id: fixture.selectionIDs[index], modelIdentifier: "model-\(index)", scope: scope,
                    isDefault: index != 1, isFavourite: index != 0,
                    selectedAt: fixture.createdAt.addingTimeInterval(Double(index + 60)),
                    account: accounts[index % accounts.count],
                    project: scope == .project ? project : nil,
                    conversation: scope == .conversation ? conversation : nil
                ))
            }
            try context.save()
        }
    }

    func testVersionTwoCredentialStoreMigratesAndReopensWithValuesAndSelectionsIntact() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("version-two.store")
        let fixture = CredentialMigrationFixture()
        try createVersionTwoCredentialStore(at: url, fixture: fixture)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        for reopen in 0...1 {
            try autoreleasepool {
                let container = try VeyraPersistence.makeContainer(storeURL: url)
                try assertMigratedCredentialValues(in: container, fixture: fixture, accountCount: 2 + reopen)
                let context = ModelContext(container)
                let repository = SwiftDataRepository(container: container)
                if reopen == 0 {
                    XCTAssertTrue(try repository.pendingCredentialCleanups().isEmpty)
                    context.insert(ProviderAccount(
                        id: fixture.uncredentialedAccountID, providerIdentifier: "custom", displayName: "Without credential",
                        credentialReference: nil, createdAt: fixture.createdAt, updatedAt: fixture.updatedAt
                    ))
                    context.insert(VeyraSchemaV3.CredentialCleanup(
                        id: fixture.cleanupID, credentialReference: fixture.cleanupReference, createdAt: fixture.createdAt
                    ))
                    try context.save()
                } else {
                    let account = try XCTUnwrap(repository.providerAccount(id: fixture.uncredentialedAccountID))
                    XCTAssertEqual(account.providerIdentifier, "custom")
                    XCTAssertEqual(account.displayName, "Without credential")
                    XCTAssertNil(account.baseURL)
                    XCTAssertNil(account.credentialReference)
                    XCTAssertEqual(account.createdAt, fixture.createdAt)
                    XCTAssertEqual(account.updatedAt, fixture.updatedAt)
                    XCTAssertEqual(try repository.pendingCredentialCleanups(), [PendingCredentialCleanup(
                        id: fixture.cleanupID, credentialReference: fixture.cleanupReference, createdAt: fixture.createdAt
                    )])
                }
            }
        }
    }

    private func assertMigratedCredentialValues(
        in container: ModelContainer, fixture: CredentialMigrationFixture, accountCount: Int
    ) throws {
        let context = ModelContext(container)
        let accounts = try context.fetch(FetchDescriptor<ProviderAccount>())
        XCTAssertEqual(accounts.count, accountCount)
        for index in fixture.accountIDs.indices {
            let account = try XCTUnwrap(accounts.first { $0.id == fixture.accountIDs[index] })
            XCTAssertEqual(account.providerIdentifier, "custom")
            XCTAssertEqual(account.displayName, "Account \(index)")
            XCTAssertEqual(account.baseURLString, index == 0 ? "https://api.example.com/v1" : nil)
            XCTAssertEqual(account.credentialReference, Optional(fixture.references[index]))
            XCTAssertEqual(account.createdAt, fixture.createdAt.addingTimeInterval(Double(index)))
            XCTAssertEqual(account.updatedAt, fixture.updatedAt.addingTimeInterval(Double(index)))
            let expectedSelections = fixture.selectionIDs.enumerated().compactMap { offset, id in
                offset % fixture.accountIDs.count == index ? id : nil
            }
            XCTAssertEqual(Set(account.modelSelections.map(\.id)), Set(expectedSelections))
        }
        let selections = try context.fetch(FetchDescriptor<ModelSelection>())
        XCTAssertEqual(Set(selections.map(\.id)), Set(fixture.selectionIDs))
        for (index, scope) in ModelSelectionScope.allCases.enumerated() {
            let selection = try XCTUnwrap(selections.first { $0.id == fixture.selectionIDs[index] })
            XCTAssertEqual(selection.modelIdentifier, "model-\(index)")
            XCTAssertEqual(selection.scopeRawValue, scope.rawValue)
            XCTAssertEqual(selection.isDefault, index != 1)
            XCTAssertEqual(selection.isFavourite, index != 0)
            XCTAssertEqual(selection.selectedAt, fixture.createdAt.addingTimeInterval(Double(index + 60)))
            XCTAssertEqual(selection.account?.id, fixture.accountIDs[index % fixture.accountIDs.count])
            XCTAssertEqual(selection.project?.id, scope == .project ? fixture.projectID : nil)
            XCTAssertEqual(selection.conversation?.id, scope == .conversation ? fixture.conversationID : nil)
        }
        let projects = try context.fetch(FetchDescriptor<VeyraProject>())
        XCTAssertEqual(projects.count, 1)
        let project = try XCTUnwrap(projects.first)
        XCTAssertEqual(project.id, fixture.projectID)
        XCTAssertEqual(project.name, "Migration project")
        XCTAssertEqual(project.projectDescription, "Retained description")
        XCTAssertEqual(project.createdAt, fixture.createdAt)
        XCTAssertEqual(project.updatedAt, fixture.updatedAt)
        XCTAssertEqual(project.conversations.map(\.id), [fixture.conversationID])
        XCTAssertEqual(project.modelSelections.map(\.id), [fixture.selectionIDs[1]])
        let conversations = try context.fetch(FetchDescriptor<Conversation>())
        XCTAssertEqual(conversations.count, 1)
        let conversation = try XCTUnwrap(conversations.first)
        XCTAssertEqual(conversation.id, fixture.conversationID)
        XCTAssertEqual(conversation.title, "Migration thread")
        XCTAssertEqual(conversation.projectID, fixture.projectID)
        XCTAssertEqual(conversation.project?.id, fixture.projectID)
        XCTAssertEqual(conversation.createdAt, fixture.createdAt)
        XCTAssertEqual(conversation.updatedAt, fixture.updatedAt)
        XCTAssertEqual(conversation.modelSelections.map(\.id), [fixture.selectionIDs[2]])
    }

    func testPendingCredentialCleanupPersistsAcrossRepositoryAndStoreReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("pending-cleanup.store")
        let reference = CredentialReference.generated().rawValue
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let pending = try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: url)
            let repository = SwiftDataRepository(container: container, now: { createdAt })
            let pending = try repository.enqueueCredentialCleanup(reference: reference)
            XCTAssertEqual(pending.credentialReference, reference)
            XCTAssertEqual(pending.createdAt, createdAt)
            XCTAssertEqual(try SwiftDataRepository(container: container).pendingCredentialCleanups(), [pending])
            return pending
        }
        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: url)
            let repository = SwiftDataRepository(container: container)
            XCTAssertEqual(try repository.pendingCredentialCleanups(), [pending])
            XCTAssertEqual(try repository.enqueueCredentialCleanup(reference: reference), pending)
            XCTAssertEqual(try SwiftDataRepository(container: container).pendingCredentialCleanups(), [pending])
            try repository.removeCredentialCleanup(id: pending.id)
        }
        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: url)
            XCTAssertTrue(try SwiftDataRepository(container: container).pendingCredentialCleanups().isEmpty)
        }
    }

    func testProjectCreateReadUpdateDelete() throws {
        let (container, repository) = try makeStore()
        let created = try repository.createProject(name: "Research", description: "Initial")
        XCTAssertEqual(try repository.project(id: created.id), created)
        XCTAssertEqual(created.createdAt, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(created.updatedAt, created.createdAt)

        let updatedAt = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { updatedAt })
        let updated = try writer.updateProject(id: created.id, name: "Research v2", description: "Revised")
        let reader = SwiftDataRepository(container: container)
        XCTAssertEqual(try reader.project(id: created.id), updated)
        XCTAssertEqual(updated.id, created.id)
        XCTAssertEqual(updated.name, "Research v2")
        XCTAssertEqual(updated.description, "Revised")
        XCTAssertEqual(updated.createdAt, created.createdAt)
        XCTAssertEqual(updated.updatedAt, updatedAt)
        XCTAssertEqual(created.name, "Research")
        XCTAssertEqual(try reader.allProjects(), [updated])

        try writer.deleteProject(id: created.id)
        XCTAssertNil(try SwiftDataRepository(container: container).project(id: created.id))
    }

    func testConversationCreateReadRenameDeleteAndProjectFiltering() throws {
        let (container, repository) = try makeStore()
        let project = try repository.createProject(name: "Project", description: "")
        let otherProject = try repository.createProject(name: "Other", description: "")
        let created = try repository.createConversation(title: "Draft", projectID: project.id)
        let other = try repository.createConversation(title: "Other", projectID: otherProject.id)
        let standalone = try repository.createConversation(title: "Standalone", projectID: nil)
        XCTAssertEqual(try repository.conversation(id: created.id), created)
        XCTAssertEqual(created.projectID, project.id)
        XCTAssertNil(standalone.projectID)
        XCTAssertEqual(created.createdAt, created.updatedAt)
        XCTAssertEqual(try repository.conversations(projectID: project.id), [created])
        XCTAssertEqual(try repository.conversations(projectID: otherProject.id), [other])
        XCTAssertEqual(Set(try repository.conversations(projectID: nil).map(\.id)), [created.id, other.id, standalone.id])

        let updatedAt = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { updatedAt })
        let renamed = try writer.renameConversation(id: created.id, title: "Planning")
        XCTAssertEqual(renamed.id, created.id)
        XCTAssertEqual(renamed.title, "Planning")
        XCTAssertEqual(renamed.projectID, project.id)
        XCTAssertEqual(renamed.createdAt, created.createdAt)
        XCTAssertEqual(renamed.updatedAt, updatedAt)
        XCTAssertEqual(created.title, "Draft")
        XCTAssertEqual(try SwiftDataRepository(container: container).conversation(id: created.id), renamed)

        try writer.deleteConversation(id: created.id)
        let reader = SwiftDataRepository(container: container)
        XCTAssertNil(try reader.conversation(id: created.id))
        XCTAssertEqual(try reader.project(id: project.id), project)
        XCTAssertEqual(Set(try reader.conversations(projectID: nil).map(\.id)), [other.id, standalone.id])
    }

    func testMessageAppendReadDeletePreservesConversationAndOtherMessages() throws {
        let (container, repository) = try makeStore()
        let conversation = try repository.createConversation(title: "Thread", projectID: nil)
        let other = try repository.createConversation(title: "Other", projectID: nil)
        let timestamp = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { timestamp })
        let first = try writer.appendMessage(conversationID: conversation.id, role: .user, kind: .image, body: "Image")
        let second = try writer.appendMessage(conversationID: conversation.id, role: .assistant, kind: .text, body: "Reply")
        let unrelated = try writer.appendMessage(conversationID: other.id, role: .tool, kind: .tool, body: "Result")
        XCTAssertEqual(first.conversationID, conversation.id)
        XCTAssertEqual(first.role, .user)
        XCTAssertEqual(first.kind, .image)
        XCTAssertEqual(first.body, "Image")
        XCTAssertEqual(first.createdAt, timestamp)
        XCTAssertEqual(first.sequence, 0)
        XCTAssertEqual(second.sequence, 1)
        XCTAssertEqual(unrelated.sequence, 0)
        XCTAssertEqual(try writer.conversation(id: conversation.id)?.updatedAt, timestamp)
        XCTAssertEqual(try SwiftDataRepository(container: container).messages(conversationID: conversation.id), [first, second])

        try writer.deleteMessage(id: first.id)
        let reader = SwiftDataRepository(container: container)
        XCTAssertEqual(try reader.messages(conversationID: conversation.id), [second])
        XCTAssertEqual(try reader.messages(conversationID: other.id), [unrelated])
        XCTAssertNotNil(try reader.conversation(id: conversation.id))
        let appended = try writer.appendMessage(conversationID: conversation.id, role: .user, kind: .file, body: "File")
        XCTAssertEqual(appended.sequence, 2)
    }

    func testUnknownRelationshipsAreRejectedWithoutInsertingRecords() throws {
        let (container, repository) = try makeStore()
        let missing = UUID()
        assertRepositoryError(.invalidRelationship) {
            _ = try repository.createConversation(title: "Orphan", projectID: missing)
        }
        assertRepositoryError(.invalidRelationship) {
            _ = try repository.appendMessage(conversationID: missing, role: .user, kind: .text, body: "Orphan")
        }
        assertRepositoryError(.invalidRelationship) {
            _ = try repository.createAgentRun(conversationID: missing)
        }
        XCTAssertTrue(try storedIDs(in: container).isEmpty)
    }

    func testMessagesKeepMonotonicSequencePerConversation() throws {
        let (_, repository) = try makeStore()
        let conversation = try repository.createConversation(title: "Thread", projectID: nil)
        let other = try repository.createConversation(title: "Other", projectID: nil)
        for body in ["One", "Two", "Three"] {
            _ = try repository.appendMessage(conversationID: conversation.id, role: .user, kind: .text, body: body)
            _ = try repository.appendMessage(conversationID: other.id, role: .user, kind: .text, body: body)
        }
        XCTAssertEqual(try repository.messages(conversationID: conversation.id).map(\.sequence), [0, 1, 2])
        XCTAssertEqual(try repository.messages(conversationID: other.id).map(\.sequence), [0, 1, 2])
    }

    func testAgentRunCreateReadTransitionDelete() throws {
        let (container, repository) = try makeStore()
        let conversation = try repository.createConversation(title: "Thread", projectID: nil)
        let created = try repository.createAgentRun(conversationID: conversation.id)
        let standalone = try repository.createAgentRun(conversationID: nil)
        XCTAssertEqual(try repository.agentRun(id: created.id), created)
        XCTAssertEqual(created.state, .created)
        XCTAssertEqual(created.conversationID, conversation.id)
        XCTAssertEqual(created.createdAt, created.updatedAt)
        XCTAssertNil(created.completedAt)
        XCTAssertNil(created.errorCode)
        XCTAssertNil(standalone.conversationID)

        let timestamp = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { timestamp })
        let updated = try writer.transitionAgentRun(id: created.id, to: .requestingModel, errorCode: nil)
        XCTAssertEqual(updated.id, created.id)
        XCTAssertEqual(updated.conversationID, conversation.id)
        XCTAssertEqual(updated.createdAt, created.createdAt)
        XCTAssertEqual(updated.updatedAt, timestamp)
        XCTAssertEqual(updated.state, .requestingModel)
        XCTAssertNil(updated.completedAt)
        XCTAssertEqual(created.state, .created)
        XCTAssertEqual(try SwiftDataRepository(container: container).agentRun(id: created.id), updated)

        try writer.deleteAgentRun(id: created.id)
        let reader = SwiftDataRepository(container: container)
        XCTAssertNil(try reader.agentRun(id: created.id))
        XCTAssertEqual(try reader.agentRun(id: standalone.id), standalone)
        XCTAssertEqual(try reader.conversation(id: conversation.id), conversation)
    }

    func testAllAgentRunStatesRoundTripAndOnlyTerminalStatesComplete() throws {
        let (container, repository) = try makeStore()
        let timestamp = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { timestamp })
        for state in AgentRunState.allCases {
            let run = try repository.createAgentRun(conversationID: nil)
            let errorCode: String? = state == .failed ? "timeout" : nil
            let updated = try writer.transitionAgentRun(id: run.id, to: state, errorCode: errorCode)
            XCTAssertEqual(updated.state, state)
            XCTAssertEqual(updated.errorCode, errorCode)
            XCTAssertEqual(updated.updatedAt, timestamp)
            XCTAssertEqual(updated.completedAt, [.completed, .failed, .cancelled].contains(state) ? timestamp : nil)
            XCTAssertEqual(try SwiftDataRepository(container: container).agentRun(id: run.id), updated)
        }
    }

    func testMissingReadsReturnNilOrEmpty() throws {
        let (_, repository) = try makeStore()
        let missing = UUID()
        XCTAssertNil(try repository.project(id: missing))
        XCTAssertNil(try repository.conversation(id: missing))
        XCTAssertNil(try repository.providerAccount(id: missing))
        XCTAssertNil(try repository.agentRun(id: missing))
        XCTAssertTrue(try repository.messages(conversationID: missing).isEmpty)
        XCTAssertTrue(try repository.conversations(projectID: missing).isEmpty)
    }

    func testMissingMutationsThrowNotFoundWithoutChangingStoredRecords() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let missing = UUID()
        let operations: [() throws -> Void] = [
            { _ = try repository.updateProject(id: missing, name: "x", description: "x") },
            { try repository.deleteProject(id: missing) },
            { _ = try repository.renameConversation(id: missing, title: "x") },
            { try repository.deleteConversation(id: missing) },
            { try repository.deleteMessage(id: missing) },
            { _ = try repository.replaceCredentialReference(accountID: missing, credentialReference: "reference") },
            { try repository.deleteProviderAccount(id: missing) },
            { _ = try repository.transitionAgentRun(id: missing, to: .failed, errorCode: "timeout") },
            { try repository.deleteAgentRun(id: missing) }
        ]
        for operation in operations {
            assertRepositoryError(.notFound, operation)
        }
        XCTAssertEqual(try storedIDs(in: container), graph.allIDs)
    }

    func testInMemoryStoresStayIsolatedForAllV2Records() throws {
        let (container, repository) = try makeStore()
        let graph = try insertGraph(in: container)
        let (otherContainer, otherRepository) = try makeStore()
        XCTAssertEqual(try storedIDs(in: container), graph.allIDs)
        XCTAssertTrue(try storedIDs(in: otherContainer).isEmpty)
        XCTAssertNil(try otherRepository.project(id: graph.projectID))
        XCTAssertNil(try otherRepository.conversation(id: graph.conversationID))
        XCTAssertNil(try otherRepository.providerAccount(id: graph.accountID))
        XCTAssertNil(try otherRepository.agentRun(id: graph.runID))
        XCTAssertEqual(try repository.allProjects().map(\.id), [graph.projectID])
    }

    func testProviderAccountStoresReferenceAndNeverASecret() throws {
        let (_, repository) = try makeStore()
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

        XCTAssertEqual(account.credentialReference, Optional(reference.rawValue))
        XCTAssertEqual(account.baseURL?.absoluteString, "https://api.example.com/v1")

        let mirror = Mirror(reflecting: account)
        let fieldNames = mirror.children.compactMap(\.label)
        XCTAssertFalse(fieldNames.contains(where: { $0.lowercased().contains("key") }))
        XCTAssertFalse(fieldNames.contains(where: { $0.lowercased().contains("secret") }))
    }

    func testProviderAccountCreateReadReplaceDelete() throws {
        let (container, repository) = try makeStore()
        let configuration = try ProviderAccountConfiguration(provider: .anthropic, displayName: "Work")
        let account = try repository.createProviderAccount(
            configuration: configuration,
            credentialReference: CredentialReference.generated().rawValue
        )
        XCTAssertEqual(try repository.providerAccount(id: account.id), account)
        XCTAssertEqual(account.providerIdentifier, "anthropic")
        XCTAssertEqual(account.displayName, "Work")
        XCTAssertNil(account.baseURL)
        XCTAssertEqual(account.createdAt, account.updatedAt)
        let replacement = CredentialReference.generated()
        let timestamp = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { timestamp })
        let updated = try writer.replaceCredentialReference(accountID: account.id, credentialReference: replacement.rawValue)
        XCTAssertEqual(updated.id, account.id)
        XCTAssertEqual(updated.providerIdentifier, account.providerIdentifier)
        XCTAssertEqual(updated.displayName, account.displayName)
        XCTAssertEqual(updated.baseURL, account.baseURL)
        XCTAssertEqual(updated.createdAt, account.createdAt)
        XCTAssertEqual(updated.updatedAt, timestamp)
        XCTAssertEqual(updated.credentialReference, Optional(replacement.rawValue))
        XCTAssertNotEqual(updated.credentialReference, account.credentialReference)
        XCTAssertEqual(try SwiftDataRepository(container: container).providerAccount(id: account.id), updated)

        try writer.deleteProviderAccount(id: account.id)
        let reader = SwiftDataRepository(container: container)
        XCTAssertNil(try reader.providerAccount(id: account.id))
        XCTAssertTrue(try reader.allProviderAccounts().isEmpty)
    }

    func testListsUseDocumentedTimestampAndDisplayNameOrdering() throws {
        let (container, repository) = try makeStore()
        let older = try repository.createProject(name: "Older", description: "")
        let first = try repository.createConversation(title: "First", projectID: older.id)
        let timestamp = Date(timeIntervalSince1970: 200)
        let writer = SwiftDataRepository(container: container, now: { timestamp })
        let newer = try writer.createProject(name: "Newer", description: "")
        let second = try writer.createConversation(title: "Second", projectID: older.id)
        let zulu = try repository.createProviderAccount(
            configuration: ProviderAccountConfiguration(provider: .custom, displayName: "Zulu"),
            credentialReference: CredentialReference.generated().rawValue
        )
        let alpha = try writer.createProviderAccount(
            configuration: ProviderAccountConfiguration(provider: .custom, displayName: "Alpha"),
            credentialReference: CredentialReference.generated().rawValue
        )
        let reader = SwiftDataRepository(container: container)
        XCTAssertEqual(try reader.allProjects().map(\.id), [newer.id, older.id])
        XCTAssertEqual(try reader.conversations(projectID: older.id).map(\.id), [second.id, first.id])
        XCTAssertEqual(try reader.conversations(projectID: nil).map(\.id), [second.id, first.id])
        XCTAssertEqual(try reader.allProviderAccounts(), [alpha, zulu])
    }

    func testInvalidCredentialReferencesAreRejectedWithoutChangingAccounts() throws {
        let (container, repository) = try makeStore()
        let configuration = try ProviderAccountConfiguration(provider: .custom, displayName: "Account")
        let account = try repository.createProviderAccount(
            configuration: configuration, credentialReference: CredentialReference.generated().rawValue
        )
        for invalid in ["", "not-a-reference"] {
            assertRepositoryError(.invalidCredentialReference) {
                _ = try repository.createProviderAccount(configuration: configuration, credentialReference: invalid)
            }
            assertRepositoryError(.invalidCredentialReference) {
                _ = try repository.replaceCredentialReference(accountID: account.id, credentialReference: invalid)
            }
        }
        XCTAssertEqual(try repository.allProviderAccounts(), [account])
        XCTAssertEqual(try SwiftDataRepository(container: container).providerAccount(id: account.id), account)
    }

    func testResumingStoredRunClearsCompletionMetadata() throws {
        let (_, repository) = try makeStore()
        let run = try repository.createAgentRun(conversationID: nil)
        _ = try repository.transitionAgentRun(id: run.id, to: .failed, errorCode: "timeout")
        let resumed = try repository.transitionAgentRun(id: run.id, to: .preparing, errorCode: nil)
        XCTAssertNil(resumed.completedAt)
        XCTAssertNil(resumed.errorCode)
        XCTAssertEqual(resumed.state, .preparing)
    }

    func testFailedSaveRollsBackPendingRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("read-only.store")
        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: url)
            _ = try SwiftDataRepository(container: container).createProject(name: "Existing", description: "")
        }
        let schema = Schema(versionedSchema: VeyraSchemaV3.self)
        let container = try ModelContainer(
            for: schema, migrationPlan: VeyraMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, url: url, allowsSave: false)]
        )
        let repository = SwiftDataRepository(container: container)
        let sentinel = "synthetic-private-record-\(UUID().uuidString)"
        XCTAssertThrowsError(try repository.createProject(name: sentinel, description: sentinel)) { error in
            XCTAssertEqual(error as? RepositoryError, .persistenceFailed)
            XCTAssertFalse(String(reflecting: error).contains(sentinel))
            XCTAssertFalse(error.localizedDescription.contains(sentinel))
        }
        XCTAssertEqual(try repository.allProjects().map(\.name), ["Existing"])
        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<VeyraProject>()).map(\.name), ["Existing"])
        let reopened = try VeyraPersistence.makeContainer(storeURL: url)
        XCTAssertEqual(try SwiftDataRepository(container: reopened).allProjects().map(\.name), ["Existing"])
    }

    func testAllProjectsReturnsEveryRecordBeyondFiveHundred() throws {
        let (container, repository) = try makeStore()
        let context = ModelContext(container)
        let projects = (0...500).map { VeyraProject(name: "Project \($0)") }
        for project in projects { context.insert(project) }
        try context.save()

        let records = try repository.allProjects()

        XCTAssertEqual(records.count, 501)
        XCTAssertEqual(Set(records.map(\.id)), Set(projects.map(\.id)))
    }

    func testRejectedCredentialReplacementDoesNotMutateMalformedAccount() throws {
        let (container, repository) = try makeStore()
        let context = ModelContext(container)
        let reference = CredentialReference.generated().rawValue
        let timestamp = Date(timeIntervalSince1970: 25)
        let account = ProviderAccount(
            providerIdentifier: "custom", displayName: "Malformed",
            baseURLString: "https://[", credentialReference: reference,
            createdAt: timestamp, updatedAt: timestamp
        )
        context.insert(account)
        try context.save()

        assertRepositoryError(.invalidURL) {
            _ = try repository.replaceCredentialReference(
                accountID: account.id, credentialReference: CredentialReference.generated().rawValue
            )
        }

        let reader = ModelContext(container)
        let stored = try XCTUnwrap(reader.fetch(FetchDescriptor<ProviderAccount>()).first)
        XCTAssertEqual(stored.credentialReference, Optional(reference))
        XCTAssertEqual(stored.updatedAt, timestamp)
    }

    func testMalformedStoredProviderURLThrowsInvalidURL() throws {
        let (container, repository) = try makeStore()
        let context = ModelContext(container)
        let account = ProviderAccount(
            providerIdentifier: "custom", displayName: "Malformed",
            baseURLString: "https://[", credentialReference: CredentialReference.generated().rawValue
        )
        let id = account.id
        context.insert(account)
        try context.save()
        assertRepositoryError(.invalidURL) { _ = try repository.providerAccount(id: id) }
        assertRepositoryError(.invalidURL) { _ = try repository.allProviderAccounts() }
    }
}
