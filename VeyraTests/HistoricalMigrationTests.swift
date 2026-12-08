import Foundation
import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class HistoricalMigrationTests: XCTestCase {
    private let projectID = UUID()
    private let conversationID = UUID()
    private let taskID = UUID()
    private let standaloneID = UUID()
    private let orphanID = UUID()
    private let missingProjectID = UUID()
    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
    private let updatedAt = Date(timeIntervalSince1970: 1_700_000_500)

    func testReleasedUnversionedStoreMigratesOnDisk() throws {
        try verifyMigration(seed: createReleasedStore)
    }

    func testVersionedV1StoreMigratesOnDisk() throws {
        try verifyMigration(seed: createVersionedStore)
    }

    private func verifyMigration(seed: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("released.store")

        try seed(storeURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.path))
        let size = try FileManager.default.attributesOfItem(atPath: storeURL.path)[.size] as? NSNumber
        XCTAssertGreaterThan(size?.intValue ?? 0, 0)

        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
            let context = ModelContext(container)
            let project = try XCTUnwrap(context.fetch(FetchDescriptor<VeyraProject>()).first)
            XCTAssertEqual(project.id, projectID)
            XCTAssertEqual(project.name, "Released project")
            XCTAssertEqual(project.projectDescription, "Original description")
            XCTAssertEqual(project.createdAt, createdAt)
            XCTAssertEqual(project.updatedAt, updatedAt)
            XCTAssertEqual(project.conversations.map(\.id), [conversationID])
            XCTAssertEqual(project.tasks.map(\.id), [taskID])

            let conversations = try context.fetch(FetchDescriptor<Conversation>())
            XCTAssertEqual(conversations.count, 2)
            let conversation = try XCTUnwrap(conversations.first { $0.id == conversationID })
            XCTAssertEqual(conversation.title, "Released conversation")
            XCTAssertEqual(conversation.projectID, projectID)
            XCTAssertEqual(conversation.project?.id, projectID)
            XCTAssertEqual(conversation.createdAt, createdAt)
            XCTAssertEqual(conversation.updatedAt, updatedAt)
            let standalone = try XCTUnwrap(conversations.first { $0.id == standaloneID })
            XCTAssertNil(standalone.project)
            XCTAssertNil(standalone.projectID)

            let tasks = try context.fetch(FetchDescriptor<AgentTask>())
            XCTAssertEqual(tasks.count, 2)
            let task = try XCTUnwrap(tasks.first { $0.id == taskID })
            XCTAssertEqual(task.title, "Released task")
            XCTAssertEqual(task.status, .waitingForApproval)
            XCTAssertEqual(task.statusRawValue, "waitingForApproval")
            XCTAssertEqual(task.errorMessage, "Retained diagnostic")
            XCTAssertEqual(task.createdAt, createdAt)
            XCTAssertEqual(task.updatedAt, updatedAt)
            XCTAssertEqual(task.projectID, projectID)
            XCTAssertEqual(task.project?.id, projectID)
            let orphan = try XCTUnwrap(tasks.first { $0.id == orphanID })
            XCTAssertNil(orphan.project)
            XCTAssertEqual(orphan.projectID, missingProjectID)
            XCTAssertEqual(orphan.statusRawValue, "future-status")

            let repository = SwiftDataRepository(container: container)
            XCTAssertEqual(try repository.allProjects().map(\.id), [projectID])
            XCTAssertEqual(try repository.conversations(projectID: projectID).map(\.id), [conversationID])
            let renamed = try repository.renameConversation(id: conversationID, title: "After migration")
            XCTAssertEqual(renamed.title, "After migration")
            let message = try repository.appendMessage(
                conversationID: conversationID, role: .user, kind: .text, body: "Persist after migration"
            )
            XCTAssertEqual(message.sequence, 0)
            let projectRecord = try repository.updateProject(id: projectID, name: "Updated project", description: "Updated")
            XCTAssertEqual(projectRecord.createdAt, createdAt)
        }

        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
            let repository = SwiftDataRepository(container: container)
            XCTAssertEqual(try repository.conversation(id: conversationID)?.title, "After migration")
            XCTAssertEqual(try repository.messages(conversationID: conversationID).map(\.body), ["Persist after migration"])
            XCTAssertEqual(try repository.project(id: projectID)?.name, "Updated project")
            try repository.deleteProject(id: projectID)
        }

        try autoreleasepool {
            let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
            let context = ModelContext(container)
            XCTAssertTrue(try context.fetch(FetchDescriptor<VeyraProject>()).isEmpty)
            XCTAssertTrue(try context.fetch(FetchDescriptor<Message>()).isEmpty)
            XCTAssertEqual(try context.fetch(FetchDescriptor<Conversation>()).map(\.id), [standaloneID])
            XCTAssertEqual(try context.fetch(FetchDescriptor<AgentTask>()).map(\.id), [orphanID])
            let repository = SwiftDataRepository(container: container)
            let fresh = try repository.createProject(name: "Fresh project", description: "")
            XCTAssertNotNil(try repository.project(id: fresh.id))
        }
    }

    private func createReleasedStore(at url: URL) throws {
        try autoreleasepool {
            let schema = Schema([
                ReleasedPhaseZero.VeyraProject.self,
                ReleasedPhaseZero.Conversation.self,
                ReleasedPhaseZero.AgentTask.self
            ])
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]
            )
            let context = ModelContext(container)
            context.insert(ReleasedPhaseZero.VeyraProject(
                id: projectID, name: "Released project", projectDescription: "Original description",
                createdAt: createdAt, updatedAt: updatedAt
            ))
            context.insert(ReleasedPhaseZero.Conversation(
                id: conversationID, title: "Released conversation", projectID: projectID,
                createdAt: createdAt, updatedAt: updatedAt
            ))
            context.insert(ReleasedPhaseZero.Conversation(id: standaloneID, title: "Standalone"))
            context.insert(ReleasedPhaseZero.AgentTask(
                id: taskID, title: "Released task", status: .waitingForApproval, projectID: projectID,
                createdAt: createdAt, updatedAt: updatedAt, errorMessage: "Retained diagnostic"
            ))
            let orphan = ReleasedPhaseZero.AgentTask(id: orphanID, title: "Orphan", projectID: missingProjectID)
            orphan.statusRawValue = "future-status"
            context.insert(orphan)
            try context.save()
        }
    }

    private func createVersionedStore(at url: URL) throws {
        try autoreleasepool {
            let schema = Schema(versionedSchema: VeyraSchemaV1.self)
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]
            )
            let context = ModelContext(container)
            context.insert(VeyraSchemaV1.VeyraProject(
                id: projectID, name: "Released project", projectDescription: "Original description",
                createdAt: createdAt, updatedAt: updatedAt
            ))
            context.insert(VeyraSchemaV1.Conversation(
                id: conversationID, title: "Released conversation", projectID: projectID,
                createdAt: createdAt, updatedAt: updatedAt
            ))
            context.insert(VeyraSchemaV1.Conversation(id: standaloneID, title: "Standalone"))
            context.insert(VeyraSchemaV1.AgentTask(
                id: taskID, title: "Released task", statusRawValue: "waitingForApproval", projectID: projectID,
                createdAt: createdAt, updatedAt: updatedAt, errorMessage: "Retained diagnostic"
            ))
            context.insert(VeyraSchemaV1.AgentTask(
                id: orphanID, title: "Orphan", statusRawValue: "future-status", projectID: missingProjectID
            ))
            try context.save()
        }
    }
}
