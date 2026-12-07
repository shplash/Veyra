import XCTest
@testable import Veyra

final class KeychainCredentialStoreTests: XCTestCase {
    private var store: KeychainCredentialStore!
    private var reference: CredentialReference!
    private let syntheticSecret = Data("veyra-test-secret-\(UUID().uuidString)".utf8)

    override func setUp() {
        super.setUp()
        store = KeychainCredentialStore(service: "com.shplash.veyra.tests.\(UUID().uuidString)")
        reference = CredentialReference.generated()
    }

    override func tearDown() async throws {
        try? await store.deleteIfPresent(reference: reference)
        store = nil
        reference = nil
        try await super.tearDown()
    }

    func testCreateThenReadReturnsSameSecret() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        let loaded = try await store.read(reference: reference)

        XCTAssertEqual(loaded, syntheticSecret)
    }

    func testCreatingDuplicateReferenceThrowsDuplicateItem() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        do {
            try await store.create(secret: Data("other".utf8), for: reference)
            XCTFail("Expected a duplicate-item error")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .duplicateItem)
        }
    }

    func testReadingMissingReferenceThrowsItemNotFound() async {
        do {
            _ = try await store.read(reference: reference)
            XCTFail("Expected an item-not-found error")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
    }

    func testUpdateChangesStoredSecret() async throws {
        try await store.create(secret: syntheticSecret, for: reference)
        let replacement = Data("veyra-rotated-\(UUID().uuidString)".utf8)

        try await store.update(secret: replacement, for: reference)

        let loaded = try await store.read(reference: reference)
        XCTAssertEqual(loaded, replacement)
    }

    func testUpdatingMissingReferenceThrowsItemNotFound() async {
        do {
            try await store.update(secret: syntheticSecret, for: reference)
            XCTFail("Expected an item-not-found error")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
    }

    func testReplaceCreatesWhenMissingAndUpdatesWhenPresent() async throws {
        try await store.replace(secret: syntheticSecret, for: reference)
        var loaded = try await store.read(reference: reference)
        XCTAssertEqual(loaded, syntheticSecret)

        let rotated = Data("rotated".utf8)
        try await store.replace(secret: rotated, for: reference)
        loaded = try await store.read(reference: reference)
        XCTAssertEqual(loaded, rotated)
    }

    func testDeleteRemovesSecret() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        try await store.delete(reference: reference)

        do {
            _ = try await store.read(reference: reference)
            XCTFail("Expected the credential to be gone")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
    }

    func testDeletingMissingReferenceThrowsItemNotFound() async {
        do {
            try await store.delete(reference: reference)
            XCTFail("Expected an item-not-found error")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
    }

    func testDeleteIfPresentIgnoresMissingReference() async throws {
        try await store.deleteIfPresent(reference: reference)
    }

    func testErrorDescriptionsNeverContainSecretMaterial() async throws {
        let secretString = String(decoding: syntheticSecret, as: UTF8.self)
        try await store.create(secret: syntheticSecret, for: reference)

        var descriptions: [String] = []
        do {
            try await store.create(secret: syntheticSecret, for: reference)
        } catch {
            descriptions.append(String(describing: error))
            descriptions.append(error.localizedDescription)
        }
        descriptions.append(KeychainCredentialError.itemNotFound.description)
        descriptions.append(KeychainCredentialError.unexpectedStatus(-50).description)

        XCTAssertFalse(descriptions.isEmpty)
        for description in descriptions {
            XCTAssertFalse(description.contains(secretString))
            XCTAssertFalse(description.contains(reference.rawValue))
        }
    }

    func testCredentialReferencesAreOpaqueIdentifiers() {
        let first = CredentialReference.generated()
        let second = CredentialReference.generated()

        XCTAssertNotEqual(first, second)
        XCTAssertNotNil(UUID(uuidString: first.rawValue))
    }
}
