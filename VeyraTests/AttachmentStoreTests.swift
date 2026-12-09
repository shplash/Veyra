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
        if let rootURL {
            do {
                try FileManager.default.removeItem(at: rootURL)
            } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            }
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
        XCTAssertTrue(stored.fileURL.path.hasPrefix(rootURL.resolvingSymlinksInPath().standardizedFileURL.path))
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

    func testOverwriteReplacesCompletePayloadAndDigest() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let id = UUID()
        _ = try await store.write(data: Data(repeating: 1, count: 4096), id: id)
        let replacement = Data("replacement".utf8)

        let stored = try await store.write(data: replacement, id: id)
        let loaded = try await store.read(id: id)
        let contents = try FileManager.default.contentsOfDirectory(atPath: rootURL.path)

        XCTAssertEqual(loaded, replacement)
        XCTAssertEqual(stored.byteCount, Int64(replacement.count))
        XCTAssertEqual(contents, [stored.fileURL.lastPathComponent])
    }

    func testEmptyAttachmentHasKnownSHA256Digest() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)

        let stored = try await store.write(data: Data())
        let loaded = try await store.read(id: stored.id)

        XCTAssertTrue(loaded.isEmpty)
        XCTAssertEqual(stored.byteCount, 0)
        XCTAssertEqual(stored.sha256, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testCompleteFileProtectionPolicyIsRequested() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL, fileManager: ProtectionCheckingFileManager())
        let stored = try await store.write(data: Data("protected".utf8))
        let loaded = try await store.read(id: stored.id)

        XCTAssertEqual(loaded, Data("protected".utf8))
        XCTAssertEqual(AttachmentFileStore.writeOptions, [.atomic, .completeFileProtection])
    }

    func testFileProtectionMetadataReflectsPlatformSupport() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let stored = try await store.write(data: Data("protected".utf8))

        for url in [rootURL!, stored.fileURL] {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let protection = attributes[.protectionKey]
            let rawProtection = (protection as? FileProtectionType)?.rawValue ?? (protection as? String)
#if targetEnvironment(simulator)
            XCTAssertTrue(rawProtection == nil || rawProtection == FileProtectionType.complete.rawValue)
#else
            XCTAssertEqual(rawProtection, FileProtectionType.complete.rawValue)
#endif
        }
    }

    func testDefaultRootUsesApplicationSupport() async throws {
        let store = try AttachmentFileStore()
        let stored = try await store.write(data: Data("default-root".utf8))
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        ).resolvingSymlinksInPath().standardizedFileURL
        let expected = support.appendingPathComponent("VEYRA/Attachments").standardizedFileURL
        XCTAssertEqual(stored.fileURL.deletingLastPathComponent().path, expected.path)
        try await store.delete(id: stored.id)
    }

    func testNonFileRootIsRejected() throws {
        let remote = try XCTUnwrap(URL(string: "https://example.com/attachments"))

        XCTAssertThrowsError(try AttachmentFileStore(rootURL: remote)) { error in
            XCTAssertEqual(error as? AttachmentStoreError, .invalidIdentifier)
        }
    }

    func testRegularFileCannotBeUsedAsRoot() throws {
        try Data("not a directory".utf8).write(to: rootURL)

        XCTAssertThrowsError(try AttachmentFileStore(rootURL: rootURL)) { error in
            XCTAssertEqual(error as? AttachmentStoreError, .invalidIdentifier)
        }
        XCTAssertEqual(try Data(contentsOf: rootURL), Data("not a directory".utf8))
    }

    func testSymbolicLinkCannotBeUsedAsRoot() throws {
        let destination = rootURL.appendingPathExtension("target")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: destination) }
        try FileManager.default.createSymbolicLink(at: rootURL, withDestinationURL: destination)

        XCTAssertThrowsError(try AttachmentFileStore(rootURL: rootURL)) { error in
            XCTAssertEqual(error as? AttachmentStoreError, .invalidIdentifier)
        }
    }

    func testSymbolicLinkAttachmentsAreRejectedWithoutChangingTarget() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let id = UUID()
        let target = rootURL.appendingPathExtension("private")
        let payload = Data("private target".utf8)
        try payload.write(to: target)
        defer { try? FileManager.default.removeItem(at: target) }
        let link = rootURL.appendingPathComponent("\(id.uuidString.lowercased()).attachment")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        await assertInvalidIdentifier { _ = try await store.read(id: id) }
        await assertInvalidIdentifier { _ = try await store.write(data: Data("overwrite".utf8), id: id) }
        await assertInvalidIdentifier { try await store.delete(id: id) }
        await assertInvalidIdentifier { _ = try await store.fileExists(id: id) }
        await assertInvalidIdentifier { _ = try await store.removeOrphans(retaining: []) }

        XCTAssertEqual(try Data(contentsOf: target), payload)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path)
    }

    func testDanglingSymbolicLinkIsRejectedRatherThanTreatedAsMissing() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let id = UUID()
        let link = rootURL.appendingPathComponent("\(id.uuidString.lowercased()).attachment")
        try FileManager.default.createSymbolicLink(
            at: link,
            withDestinationURL: rootURL.appendingPathComponent("missing-target")
        )

        await assertInvalidIdentifier { _ = try await store.read(id: id) }
        await assertInvalidIdentifier { _ = try await store.write(data: Data(), id: id) }
        await assertInvalidIdentifier { try await store.delete(id: id) }
    }

    func testUUIDNamedDirectoryIsNeverRecursivelyDeleted() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let id = UUID()
        let directory = rootURL.appendingPathComponent("\(id.uuidString.lowercased()).attachment")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let child = directory.appendingPathComponent("preserve.txt")
        try Data("preserve".utf8).write(to: child)

        await assertInvalidIdentifier { _ = try await store.read(id: id) }
        await assertInvalidIdentifier { _ = try await store.write(data: Data(), id: id) }
        await assertInvalidIdentifier { try await store.delete(id: id) }
        await assertInvalidIdentifier { _ = try await store.fileExists(id: id) }
        await assertInvalidIdentifier { _ = try await store.removeOrphans(retaining: []) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: child.path))
    }

    func testHardLinkedAttachmentIsRejected() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let stored = try await store.write(data: Data("original".utf8))
        let secondLink = rootURL.appendingPathComponent("unrelated.txt")
        try FileManager.default.linkItem(at: stored.fileURL, to: secondLink)

        await assertInvalidIdentifier { _ = try await store.read(id: stored.id) }
        await assertInvalidIdentifier { _ = try await store.write(data: Data(), id: stored.id) }
        await assertInvalidIdentifier { try await store.delete(id: stored.id) }
        await assertInvalidIdentifier { _ = try await store.removeOrphans(retaining: []) }

        XCTAssertEqual(try Data(contentsOf: secondLink), Data("original".utf8))
    }

    func testReplacingRootWithSymbolicLinkIsRejected() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let id = UUID()
        let target = rootURL.appendingPathExtension("target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: target) }
        let targetFile = target.appendingPathComponent("\(id.uuidString.lowercased()).attachment")
        try Data("outside".utf8).write(to: targetFile)
        try FileManager.default.removeItem(at: rootURL)
        try FileManager.default.createSymbolicLink(at: rootURL, withDestinationURL: target)

        await assertInvalidIdentifier { _ = try await store.read(id: id) }
        await assertInvalidIdentifier { _ = try await store.write(data: Data(), id: id) }
        await assertInvalidIdentifier { try await store.delete(id: id) }
        await assertInvalidIdentifier { _ = try await store.fileExists(id: id) }
        await assertInvalidIdentifier { _ = try await store.removeOrphans(retaining: []) }

        XCTAssertEqual(try Data(contentsOf: targetFile), Data("outside".utf8))
    }

    func testOrphanCleanupPreservesNoncanonicalAndMalformedNames() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL)
        let names = ["not-a-uuid.attachment", "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA.attachment", ".hidden.attachment"]
        for name in names {
            try Data("unrelated".utf8).write(to: rootURL.appendingPathComponent(name))
        }

        let removed = try await store.removeOrphans(retaining: [])

        XCTAssertTrue(removed.isEmpty)
        for name in names {
            XCTAssertTrue(FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(name).path))
        }
    }

    private func assertInvalidIdentifier(
        _ operation: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await operation()
            XCTFail("Expected an unsafe attachment path to be rejected", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AttachmentStoreError, .invalidIdentifier, file: file, line: line)
        }
    }

    func testInjectedDirectoryListingFailureIsRedacted() async throws {
        let store = try AttachmentFileStore(rootURL: rootURL, fileManager: ListingFailureFileManager())

        do {
            _ = try await store.removeOrphans(retaining: [])
            XCTFail("Expected a storage failure")
        } catch {
            XCTAssertEqual(error as? AttachmentStoreError, .deleteFailed)
            XCTAssertFalse(error.localizedDescription.contains(rootURL.path))
            XCTAssertFalse(String(reflecting: error).contains("private-storage-sentinel"))
        }
    }

    func testInjectedDirectoryCreationFailureIsRedacted() {
        XCTAssertThrowsError(
            try AttachmentFileStore(rootURL: rootURL, fileManager: CreationFailureFileManager())
        ) { error in
            XCTAssertEqual(error as? AttachmentStoreError, .writeFailed)
            XCTAssertFalse(error.localizedDescription.contains(rootURL.path))
            XCTAssertFalse(String(reflecting: error).contains("private-storage-sentinel"))
        }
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

private final class ProtectionCheckingFileManager: FileManager, @unchecked Sendable {
    override func createDirectory(
        at url: URL,
        withIntermediateDirectories createIntermediates: Bool,
        attributes: [FileAttributeKey: Any]? = nil
    ) throws {
        guard attributes?[.protectionKey] as? FileProtectionType == .complete else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
    }

    override func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        guard attributes[.protectionKey] as? FileProtectionType == .complete else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try super.setAttributes(attributes, ofItemAtPath: path)
    }
}

private final class ListingFailureFileManager: FileManager, @unchecked Sendable {
    override func contentsOfDirectory(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: FileManager.DirectoryEnumerationOptions = []
    ) throws -> [URL] {
        throw CocoaError(.fileReadNoPermission, userInfo: [
            NSFilePathErrorKey: url.path,
            NSLocalizedDescriptionKey: "private-storage-sentinel"
        ])
    }
}

private final class CreationFailureFileManager: FileManager, @unchecked Sendable {
    override func createDirectory(
        at url: URL,
        withIntermediateDirectories createIntermediates: Bool,
        attributes: [FileAttributeKey: Any]? = nil
    ) throws {
        throw CocoaError(.fileWriteNoPermission, userInfo: [
            NSFilePathErrorKey: url.path,
            NSLocalizedDescriptionKey: "private-storage-sentinel"
        ])
    }
}
