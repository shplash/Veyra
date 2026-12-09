import Foundation
import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class AppBootstrapTests: XCTestCase {
    private struct SyntheticStoreError: Error, CustomStringConvertible {
        let description = "synthetic store failure SENTINEL"
    }

    func testSuccessfulContainerProducesAllServices() throws {
        let outcome = AppBootstrap.start { try VeyraPersistence.makeContainer(inMemory: true) }

        guard case let .ready(services) = outcome else {
            return XCTFail("Expected ready")
        }
        XCTAssertNotNil(services.credentialCoordinator)
        XCTAssertNotNil(services.accountsModel)
        XCTAssertNotNil(services.chatServices)
    }

    func testContainerFailureReturnsAFailureInsteadOfCrashing() {
        let outcome = AppBootstrap.start { throw SyntheticStoreError() }

        guard case let .failed(failure) = outcome else {
            return XCTFail("Expected failed")
        }
        XCTAssertEqual(failure.summary, "VEYRA could not open its local database.")
        XCTAssertTrue(failure.detail.contains("SENTINEL"), "the real error text must reach the diagnostic screen")
        XCTAssertTrue(failure.detail.hasPrefix("error: "))
    }

    func testFailureSummaryIsFixedAndNeverEchoesTheError() {
        let outcome = AppBootstrap.start { throw SyntheticStoreError() }

        guard case let .failed(failure) = outcome else {
            return XCTFail("Expected failed")
        }
        XCTAssertFalse(failure.summary.contains("SENTINEL"))
    }

    func testDescribeIncludesDomainCodeAndUnderlyingError() {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: 13, userInfo: [NSLocalizedDescriptionKey: "Permission denied"])
        let outer = NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [
            NSLocalizedDescriptionKey: "The file couldn't be saved",
            NSUnderlyingErrorKey: underlying
        ])

        let text = AppBootstrap.describe(outer)

        XCTAssertTrue(text.contains("NSCocoaErrorDomain code 512"))
        XCTAssertTrue(text.contains("underlying: NSPOSIXErrorDomain code 13 - Permission denied"))
    }

    func testRetryAfterAFailureCanSucceed() {
        var attempts = 0
        let factory: () throws -> ModelContainer = {
            attempts += 1
            if attempts == 1 { throw SyntheticStoreError() }
            return try VeyraPersistence.makeContainer(inMemory: true)
        }

        guard case .failed = AppBootstrap.start(containerFactory: factory) else {
            return XCTFail("First attempt should fail")
        }
        guard case .ready = AppBootstrap.start(containerFactory: factory) else {
            return XCTFail("Second attempt should succeed")
        }
        XCTAssertEqual(attempts, 2)
    }

    func testEnsureDirectoryCreatesMissingIntermediateDirectoriesAndIsIdempotent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("Library/Application Support", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: nested.path))

        try VeyraPersistence.ensureDirectory(nested)
        try VeyraPersistence.ensureDirectory(nested)

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    func testEnsureDirectoryThrowsWhenAFileOccupiesThePath() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let blocker = root.appendingPathComponent("Application Support")
        try Data("not a directory".utf8).write(to: blocker)

        XCTAssertThrowsError(try VeyraPersistence.ensureDirectory(blocker))
    }

    func testLaunchContainerOpensOnADeviceStyleSandboxAndPersists() throws {
        let container = try VeyraPersistence.makeLaunchContainer()
        let repository = SwiftDataRepository(container: container)
        let conversation = try repository.createConversation(title: "launch-\(UUID().uuidString)", projectID: nil)

        XCTAssertNotNil(try repository.conversation(id: conversation.id))
        try repository.deleteConversation(id: conversation.id)
    }

    func testFailureOffersStoreResetAndIncludesDiagnostics() {
        let outcome = AppBootstrap.start(
            containerFactory: { throw SyntheticStoreError() },
            diagnose: { "DIAG-SENTINEL" }
        )
        guard case let .failed(failure) = outcome else { return XCTFail("Expected failed") }
        XCTAssertTrue(failure.canResetStore)
        XCTAssertTrue(failure.detail.contains("DIAG-SENTINEL"))
        XCTAssertTrue(failure.detail.contains("SENTINEL"))
    }

    func testMoveStoreAsideMovesAllStoreFilesAndKeepsThem() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("veyra-move-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try VeyraPersistence.ensureDirectory(dir)
        let store = dir.appendingPathComponent("default.store")
        for suffix in ["", "-shm", "-wal"] {
            try Data("x".utf8).write(to: URL(fileURLWithPath: store.path + suffix))
        }
        let moved = try XCTUnwrap(try VeyraPersistence.moveStoreAside(storeURL: store))
        XCTAssertTrue(VeyraPersistence.storeFiles(at: store).isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(atPath: moved.path).sorted()
        XCTAssertEqual(kept, ["default.store", "default.store-shm", "default.store-wal"])
    }

    func testMoveStoreAsideWithNoStoreIsANoOp() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("veyra-none-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try VeyraPersistence.ensureDirectory(dir)
        XCTAssertNil(try VeyraPersistence.moveStoreAside(storeURL: dir.appendingPathComponent("default.store")))
    }

    func testFreshOnDiskStoreWithTheMigrationPlanOpensAfterAReset() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("veyra-fresh-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try VeyraPersistence.ensureDirectory(dir)
        let store = dir.appendingPathComponent("default.store")
        try Data("not a database".utf8).write(to: store)
        XCTAssertThrowsError(try VeyraPersistence.makeContainer(storeURL: store))
        try VeyraPersistence.moveStoreAside(storeURL: store)
        XCTAssertNoThrow(try VeyraPersistence.makeContainer(storeURL: store))
    }

    func testDiagnosticsProbesReportOutcomes() {
        let text = VeyraPersistence.diagnostics()
        XCTAssertTrue(text.contains("probe in-memory store with migration plan: ok"), text)
        XCTAssertTrue(text.contains("probe fresh on-disk store with migration plan: ok"), text)
    }
}
