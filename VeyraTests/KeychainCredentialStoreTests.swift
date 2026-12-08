import Security
import XCTest
@testable import Veyra

final class KeychainCredentialStoreTests: XCTestCase {
    private var store: KeychainCredentialStore!
    private var reference: CredentialReference!
    private var service: String!
    private let syntheticSecret = Data("veyra-test-secret-\(UUID().uuidString)".utf8)

    override func setUp() {
        super.setUp()
        service = "com.shplash.veyra.tests.\(UUID().uuidString)"
        store = KeychainCredentialStore(service: service)
        reference = CredentialReference.generated()
    }

    override func tearDown() async throws {
        defer {
            store = nil
            reference = nil
            service = nil
        }
        try await store.deleteIfPresent(reference: reference)
        try await super.tearDown()
    }

    func testCreateThenReadReturnsSameSecret() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        let loaded = try await store.read(reference: reference)

        XCTAssertEqual(loaded, syntheticSecret)
    }

    func testStatusDistinguishesConfiguredAndMissing() async throws {
        let initial = try await store.status(reference: reference)
        XCTAssertEqual(initial, .missing)
        try await store.create(secret: syntheticSecret, for: reference)
        let configured = try await store.status(reference: reference)
        XCTAssertEqual(configured, .configured)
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

    func testCreatedCredentialUsesWhenUnlockedThisDeviceOnly() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        let attributes = try storedAttributes()

        XCTAssertEqual(
            attributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, service)
        XCTAssertEqual(attributes[kSecAttrAccount as String] as? String, reference.rawValue)
        XCTAssertFalse(attributes[kSecAttrSynchronizable as String] as? Bool ?? false)
    }

    func testUpdateRestoresRequiredAccessibilityForExistingCredential() async throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service!,
            kSecAttrAccount as String: reference.rawValue,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
            kSecValueData as String: syntheticSecret
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        XCTAssertEqual(status, errSecSuccess)
        if let error = KeychainCredentialError(status: status) { throw error }
        let replacement = Data("rotated synthetic secret".utf8)

        try await store.update(secret: replacement, for: reference)
        let attributes = try storedAttributes()
        let loaded = try await store.read(reference: reference)

        XCTAssertEqual(loaded, replacement)
        XCTAssertEqual(
            attributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
    }

    func testCredentialSurvivesNewStoreInstanceWithSameService() async throws {
        try await store.create(secret: syntheticSecret, for: reference)
        let reopenedStore = KeychainCredentialStore(service: service)

        let loaded = try await reopenedStore.read(reference: reference)

        XCTAssertEqual(loaded, syntheticSecret)
    }

    func testSameReferenceInAnotherServiceCannotReadOrDeleteCredential() async throws {
        try await store.create(secret: syntheticSecret, for: reference)
        let otherStore = KeychainCredentialStore(service: "com.shplash.veyra.tests.\(UUID().uuidString)")

        do {
            _ = try await otherStore.read(reference: reference)
            XCTFail("Expected service isolation")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
        try await otherStore.deleteIfPresent(reference: reference)
        let loaded = try await store.read(reference: reference)
        XCTAssertEqual(loaded, syntheticSecret)
    }

    func testDuplicateCreateDoesNotOverwriteExistingCredential() async throws {
        try await store.create(secret: syntheticSecret, for: reference)
        do {
            try await store.create(secret: Data("different".utf8), for: reference)
            XCTFail("Expected a duplicate-item error")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .duplicateItem)
        }

        let loaded = try await store.read(reference: reference)

        XCTAssertEqual(loaded, syntheticSecret)
    }

    func testDeleteIfPresentIsIdempotentAfterExistingCredential() async throws {
        try await store.create(secret: syntheticSecret, for: reference)

        try await store.deleteIfPresent(reference: reference)
        try await store.deleteIfPresent(reference: reference)

        do {
            _ = try await store.read(reference: reference)
            XCTFail("Expected the credential to be gone")
        } catch {
            XCTAssertEqual(error as? KeychainCredentialError, .itemNotFound)
        }
    }

    private func storedAttributes() throws -> [String: Any] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service!,
            kSecAttrAccount as String: reference.rawValue,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if let error = KeychainCredentialError(status: status) { throw error }
        return try XCTUnwrap(result as? [String: Any])
    }

    func testCredentialReferencesAreOpaqueIdentifiers() {
        let first = CredentialReference.generated()
        let second = CredentialReference.generated()

        XCTAssertNotEqual(first, second)
        XCTAssertNotNil(UUID(uuidString: first.rawValue))
    }
}

final class KeychainCredentialStatusMappingTests: XCTestCase {
    func testStatusMappingWithoutCallingSecurityFramework() {
        XCTAssertNil(KeychainCredentialError(status: errSecSuccess))
        let expectations: [(OSStatus, KeychainCredentialError)] = [
            (errSecDuplicateItem, .duplicateItem),
            (errSecItemNotFound, .itemNotFound),
            (errSecDecode, .invalidData),
            (errSecInteractionNotAllowed, .interactionNotAllowed),
            (errSecNotAvailable, .unavailable),
            (errSecMissingEntitlement, .missingEntitlement),
            (errSecAuthFailed, .unexpectedStatus(errSecAuthFailed)),
            (errSecParam, .unexpectedStatus(errSecParam))
        ]

        for (status, expected) in expectations {
            XCTAssertEqual(KeychainCredentialError(status: status), expected)
        }
    }

    func testStatusDiagnosticsContainNoCredentialOrQueryMaterial() {
        let errors: [KeychainCredentialError] = [
            .duplicateItem, .itemNotFound, .invalidData, .interactionNotAllowed,
            .unavailable, .missingEntitlement, .unexpectedStatus(-50)
        ]

        for error in errors {
            XCTAssertEqual(error.errorDescription, error.description)
            XCTAssertFalse(error.description.contains("kSec"))
            XCTAssertFalse(error.description.contains("com.shplash"))
            XCTAssertFalse(error.description.contains("/"))
        }
        XCTAssertNotEqual(
            KeychainCredentialError.unavailable.description,
            KeychainCredentialError.interactionNotAllowed.description
        )
    }
}
