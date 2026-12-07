import Foundation
import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class PersistenceMigrationTests: XCTestCase {
    private var storeDirectory: URL!
    private var storeURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storeDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("veyra-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        storeURL = storeDirectory.appendingPathComponent("default.store")
    }

    override func tearDownWithError() throws {
        if let storeDirectory, FileManager.default.fileExists(atPath: storeDirectory.path) {
            try FileManager.default.removeItem(at: storeDirectory)
        }
        storeURL = nil
        storeDirectory = nil
        try super.tearDownWithError()
    }

    func testHistoricalStoreMigratesRecordsRelationshipsAndDeletionRules() throws {
        let projectID = UUID()
        let conversationID = UUID()
        let taskID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_700_003_600)

        try createHistoricalStore(
            projectID: projectID,
            conversationID: conversationID,
            taskID: taskID,
            createdAt: createdAt,
            updatedAt: updatedAt
        )

        let migratedContainer = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let context = ModelContext(migratedContainer)

        let projects = try context.fetch(FetchDescriptor<VeyraProject>())
        let conversations = try context.fetch(FetchDescriptor<Conversation>())
        let tasks = try context.fetch(FetchDescriptor<AgentTask>())

        let project = try XCTUnwrap(projects.first(where: { $0.id == projectID }))
        let conversation = try XCTUnwrap(conversations.first(where: { $0.id == conversationID }))
        let task = try XCTUnwrap(tasks.first(where: { $0.id == taskID }))

        XCTAssertEqual(project.name, "Historical project")
        XCTAssertEqual(project.projectDescription, "Created by the production v1 schema")
        XCTAssertEqual(project.createdAt, createdAt)
        XCTAssertEqual(project.updatedAt, updatedAt)
        XCTAssertEqual(conversation.title, "Historical conversation")
        XCTAssertEqual(conversation.projectID, projectID)
        XCTAssertEqual(task.title, "Historical task")
        XCTAssertEqual(task.projectID, projectID)
        XCTAssertEqual(task.statusRawValue, AgentTaskStatus.running.rawValue)
        XCTAssertEqual(task.errorMessage, "Historical error")

        // V1 represented ownership with projectID values. The V2 repository
        // reconnects those preserved identifiers to the new relationships.
        let repository = SwiftDataRepository(container: migratedContainer)
        try repository.reconcileLegacyRelationships()

        XCTAssertEqual(conversation.project?.id, projectID)
        XCTAssertEqual(task.project?.id, projectID)
        XCTAssertTrue(project.conversations.contains(where: { $0.id == conversationID }))
        XCTAssertTrue(project.tasks.contains(where: { $0.id == taskID }))

        try repository.deleteProject(id: projectID)

        XCTAssertTrue(try context.fetch(FetchDescriptor<VeyraProject>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Conversation>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<AgentTask>()).isEmpty)
    }

    private func createHistoricalStore(
        projectID: UUID,
        conversationID: UUID,
        taskID: UUID,
        createdAt: Date,
        updatedAt: Date
    ) throws {
        let schema = Schema(versionedSchema: VeyraSchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
        let context = ModelContext(container)

        context.insert(
            VeyraSchemaV1.VeyraProject(
                id: projectID,
                name: "Historical project",
                projectDescription: "Created by the production v1 schema",
                createdAt: createdAt,
                updatedAt: updatedAt
            )
        )
        context.insert(
            VeyraSchemaV1.Conversation(
                id: conversationID,
                title: "Historical conversation",
                projectID: projectID,
                createdAt: createdAt,
                updatedAt: updatedAt
            )
        )
        context.insert(
            VeyraSchemaV1.AgentTask(
                id: taskID,
                title: "Historical task",
                statusRawValue: AgentTaskStatus.running.rawValue,
                projectID: projectID,
                createdAt: createdAt,
                updatedAt: updatedAt,
                errorMessage: "Historical error"
            )
        )
        try context.save()
    }
}
