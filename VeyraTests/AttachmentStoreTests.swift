import XCTest
@testable import Veyra

final class AttachmentStoreTests: XCTestCase {
    private var rootURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("veyra-attachments-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        if let rootURL, FileManager.default.fileExists(atPath: rootURL.path) {
            try FileManager.default.removeItem(at: rootURL)
        }
        rootURL = nil
        try super.tearDownWithError()
    }

    func testWriteThenReadReturnsIdenticalBytes() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let payload = Data("VEYRA attachment payload".utf8)

        let stored = try await store.write(data: payload)
        let loaded = try await store.read(id: stored.id)

        XCTAssertEqual(loaded, payload)
        XCTAssertEqual(stored.byteCount, Int64(payload.count))
    }

    func testStoredFileNameIsDerivedFromIdentifierNotUserInput() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let identifier = UUID()

        let stored = try await store.write(data: Data("x".utf8), id: identifier)

        XCTAssertEqual(
            stored.fileURL.lastPathComponent,
            "\(identifier.uuidString.lowercased()).attachment"
        )
        XCTAssertTrue(stored.fileURL.path.hasPrefix(rootURL.standardizedFileURL.path))
    }

    func testDigestMatchesSHA256OfContent() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)

        let first = try await store.write(data: Data("same".utf8))
        let second = try await store.write(data: Data("same".utf8))
        let different = try await store.write(data: Data("other".utf8))

        XCTAssertEqual(first.sha256, second.sha256)
        XCTAssertNotEqual(first.sha256, different.sha256)
        XCTAssertEqual(first.sha256.count, 64)
    }

    func testReadingMissingAttachmentThrowsMissingFile() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)

        do {
            _ = try await store.read(id: UUID())
            XCTFail("Expected a missing-file error")
        } catch {
            XCTAssertEqual(error as? AttachmentStoreError, .missingFile)
        }
    }

    func testDeletingMissingAttachmentIsNotAnError() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)

        try await store.delete(id: UUID())
    }

    func testDeleteRemovesTheStoredFile() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let stored = try await store.write(data: Data("payload".utf8))

        try await store.delete(id: stored.id)

        let exists = try await store.fileExists(id: stored.id)
        XCTAssertFalse(exists)
    }

    func testOrphanCleanupRemovesOnlyUnreferencedAttachments() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let retained = try await store.write(data: Data("keep".utf8))
        let orphan = try await store.write(data: Data("drop".utf8))

        let removed = try await store.removeOrphans(retaining: [retained.id])

        XCTAssertEqual(removed, [orphan.id])
        let retainedExists = try await store.fileExists(id: retained.id)
        let orphanExists = try await store.fileExists(id: orphan.id)
        XCTAssertTrue(retainedExists)
        XCTAssertFalse(orphanExists)
    }

    func testUnrelatedFilesInRootAreLeftAlone() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let unrelated = rootURL.appendingPathComponent("notes.txt")
        try Data("unrelated".utf8).write(to: unrelated)

        _ = try await store.removeOrphans(retaining: [])

        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testErrorDescriptionsDoNotContainFilePaths() {
        let descriptions = [
            AttachmentStoreError.invalidIdentifier,
            .missingFile,
            .writeFailed,
            .readFailed,
            .deleteFailed
        ].compactMap(\.errorDescription)

        XCTAssertEqual(descriptions.count, 5)
        for description in descriptions {
            XCTAssertFalse(description.contains("/"))
        }
    }
}
