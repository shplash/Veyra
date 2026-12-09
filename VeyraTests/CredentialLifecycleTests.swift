import Foundation
import SwiftData
import XCTest
@testable import Veyra

@MainActor
final class CredentialLifecycleTests: XCTestCase {
    func testSuccessfulAccountAndCredentialCreation() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)
        let configuration = try makeConfiguration()
        let secret = Data("synthetic-create-secret".utf8)

        let result = try await coordinator.addAccount(configuration: configuration, secret: secret)

        XCTAssertFalse(result.cleanupPending)
        XCTAssertEqual(metadata.accounts.count, 1)
        let account = try XCTUnwrap(metadata.accounts.values.first)
        let reference = try XCTUnwrap(account.credentialReference)
        let storedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(storedSecret, secret)
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testKeychainWriteFailureLeavesRecoverableOrphanRecord() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        await keychain.setCreateError(.interactionNotAllowed)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.addAccount(configuration: try makeConfiguration(), secret: Data("synthetic-write-failure".utf8))
            XCTFail("Expected Keychain failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .locked)
        }

        XCTAssertTrue(metadata.accounts.isEmpty)
        XCTAssertEqual(metadata.pending.count, 1)
        await keychain.clearCreateError()
        _ = try await coordinator.recoverPendingCleanup()
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testMetadataFailureAfterKeychainWriteLeavesRecoverableOrphan() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        metadata.failNewCommit = true
        let keychain = FakeCredentialStore()
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)
        let secret = Data("synthetic-metadata-failure".utf8)

        do {
            _ = try await coordinator.addAccount(configuration: try makeConfiguration(), secret: secret)
            XCTFail("Expected metadata failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertTrue(metadata.accounts.isEmpty)
        let pending = try XCTUnwrap(metadata.pending.values.first)
        let storedSecret = await keychain.secret(for: pending.credentialReference)
        XCTAssertEqual(storedSecret, secret)
        metadata.failNewCommit = false
        let report = try await coordinator.recoverPendingCleanup()
        XCTAssertEqual(report.remainingCount, 0)
        let cleanedSecret = await keychain.secret(for: pending.credentialReference)
        XCTAssertNil(cleanedSecret)
    }

    func testEnqueueFailureNeverWritesCredentialToKeychain() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        metadata.failEnqueue = true
        let keychain = FakeCredentialStore()
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.addAccount(
                configuration: try makeConfiguration(),
                secret: Data("synthetic-enqueue-failure".utf8)
            )
            XCTFail("Expected outbox persistence failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertTrue(metadata.accounts.isEmpty)
        XCTAssertTrue(metadata.pending.isEmpty)
        let createCount = await keychain.createCallCount()
        XCTAssertEqual(createCount, 0)
    }

    func testFailedCredentialRemovalPreservesReferenceAndSecret() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let reference = "11111111-1111-4111-8111-111111111111"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        let keychain = FakeCredentialStore()
        await keychain.seed(Data("synthetic-remove-commit-failure".utf8), reference: reference)
        metadata.failRemovalCommit = true
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.removeCredential(accountID: account.id)
            XCTFail("Expected metadata failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, reference)
        XCTAssertTrue(metadata.pending.isEmpty)
        let storedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(storedSecret, Data("synthetic-remove-commit-failure".utf8))
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(deleteCount, 0)
    }

    func testCleanupRetryIsIdempotentAfterOutboxRemovalFailure() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "22222222-2222-4222-8222-222222222222"
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        await keychain.seed(Data("synthetic-cleanup-removal-failure".utf8), reference: reference)
        metadata.failCleanupRemoval = true
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.recoverPendingCleanup()
            XCTFail("Expected cleanup record persistence failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertEqual(metadata.pending.count, 1)
        let deletedSecret = await keychain.secret(for: reference)
        XCTAssertNil(deletedSecret)
        metadata.failCleanupRemoval = false

        let retry = try await coordinator.recoverPendingCleanup()

        XCTAssertEqual(retry.remainingCount, 0)
        XCTAssertTrue(metadata.pending.isEmpty)
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(deleteCount, 2)
    }

    func testCleanupRecordForLiveReferenceDoesNotDeleteCredential() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let reference = "33333333-3333-4333-8333-333333333333"
        _ = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        let keychain = FakeCredentialStore()
        await keychain.seed(Data("synthetic-live-reference".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let report = try await coordinator.recoverPendingCleanup()

        XCTAssertEqual(report.remainingCount, 0)
        XCTAssertTrue(metadata.pending.isEmpty)
        let preservedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(preservedSecret, Data("synthetic-live-reference".utf8))
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(deleteCount, 0)
    }

    func testDrainContinuesPastOneFailingDeleteAndResumes() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let first = "77777777-7777-4777-8777-777777777771"
        let failing = "77777777-7777-4777-8777-777777777772"
        let third = "77777777-7777-4777-8777-777777777773"
        for reference in [first, failing, third] {
            _ = try metadata.enqueueCredentialCleanup(reference: reference)
            await keychain.seed(Data("synthetic-multi-\(reference)".utf8), reference: reference)
        }
        await keychain.setDeleteError(.interactionNotAllowed, onlyFor: [failing])
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.recoverPendingCleanup()
            XCTFail("Expected locked cleanup failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .locked)
        }

        let firstSecret = await keychain.secret(for: first)
        let failingSecret = await keychain.secret(for: failing)
        let thirdSecret = await keychain.secret(for: third)
        XCTAssertNil(firstSecret)
        XCTAssertNotNil(failingSecret)
        XCTAssertNil(thirdSecret)
        XCTAssertEqual(metadata.pending.values.map(\.credentialReference), [failing])

        await keychain.clearDeleteError()
        let report = try await coordinator.recoverPendingCleanup()

        XCTAssertEqual(report.remainingCount, 0)
        XCTAssertTrue(metadata.pending.isEmpty)
        let resumedSecret = await keychain.secret(for: failing)
        XCTAssertNil(resumedSecret)
    }

    func testDiskBackedLiveReferenceWithPendingCleanupSurvivesReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("veyra.store")
        let keychain = FakeCredentialStore()
        let (accountID, reference) = try await createDiskBackedAccount(storeURL: storeURL, keychain: keychain)
        try persistCleanupRecord(storeURL: storeURL, reference: reference)

        let reopenedContainer = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let reopenedRepository = SwiftDataRepository(container: reopenedContainer)
        XCTAssertEqual(try reopenedRepository.pendingCredentialCleanups().map(\.credentialReference), [reference])
        let coordinator = ProviderCredentialCoordinator(metadata: reopenedRepository, keychain: keychain)

        let report = try await coordinator.recoverPendingCleanup()

        XCTAssertEqual(report.remainingCount, 0)
        XCTAssertTrue(try reopenedRepository.pendingCredentialCleanups().isEmpty)
        XCTAssertEqual(try reopenedRepository.credentialAccount(id: accountID)?.credentialReference, reference)
        let preservedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(preservedSecret, Data("synthetic-disk-account".utf8))
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(deleteCount, 0)
    }

    private func configuration(name: String, url: String?, provider: ProviderID = .custom) throws -> ProviderAccountConfiguration {
        try ProviderAccountConfiguration(provider: provider, displayName: name, baseURL: url.flatMap(URL.init(string:)))
    }

    func testRenamingAndSameOriginPathChangeKeepsTheCredentialUntouched() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "88888888-8888-4888-8888-888888888881"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        await keychain.seed(Data("synthetic-details".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.updateAccountDetails(
            accountID: account.id,
            configuration: configuration(name: "Renamed", url: "https://API.example.test:443/v2")
        )

        XCTAssertFalse(result.cleanupPending)
        XCTAssertEqual(metadata.accounts[account.id]?.displayName, "Renamed")
        XCTAssertEqual(metadata.accounts[account.id]?.baseURL?.absoluteString, "https://API.example.test:443/v2")
        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, reference)
        let secret = await keychain.secret(for: reference)
        XCTAssertEqual(secret, Data("synthetic-details".utf8))
        let createCount = await keychain.createCallCount()
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(createCount, 0)
        XCTAssertEqual(deleteCount, 0)
    }

    func testChangingHostWithACredentialIsRefusedAndChangesNothing() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "88888888-8888-4888-8888-888888888882"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        for target in [
            "https://other.example.test/v1",
            "https://api.example.test:8443/v1",
            nil
        ] as [String?] {
            do {
                _ = try await coordinator.updateAccountDetails(
                    accountID: account.id,
                    configuration: configuration(name: "Changed", url: target)
                )
                XCTFail("Expected host change refusal for \(target ?? "nil")")
            } catch {
                XCTAssertEqual(error as? CredentialLifecycleError, .hostChangeRequiresCredentialRemoval)
            }
        }

        XCTAssertEqual(metadata.accounts[account.id]?.displayName, "Synthetic account")
        XCTAssertEqual(metadata.accounts[account.id]?.baseURL?.absoluteString, "https://api.example.test/v1")
        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, reference)
    }

    func testHostCanChangeAfterTheCredentialIsRemovedAndNeverReachesTheNewHostWithTheOldKey() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "88888888-8888-4888-8888-888888888883"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        await keychain.seed(Data("synthetic-old-host-key".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        _ = try await coordinator.removeCredential(accountID: account.id)
        let result = try await coordinator.updateAccountDetails(
            accountID: account.id,
            configuration: configuration(name: "Moved", url: "https://other.example.test/v1")
        )

        XCTAssertFalse(result.cleanupPending)
        XCTAssertEqual(metadata.accounts[account.id]?.baseURL?.host, "other.example.test")
        XCTAssertNil(metadata.accounts[account.id]?.credentialReference ?? nil)
        let leftover = await keychain.secret(for: reference)
        XCTAssertNil(leftover)
    }

    func testAccountWithoutCredentialMayChangeHostFreely() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: nil)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: FakeCredentialStore())

        _ = try await coordinator.updateAccountDetails(
            accountID: account.id,
            configuration: configuration(name: "Free", url: "https://elsewhere.example.test")
        )

        XCTAssertEqual(metadata.accounts[account.id]?.baseURL?.host, "elsewhere.example.test")
    }

    func testDetailsUpdateRejectsUnknownAccountAndProviderMismatch() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: nil)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: FakeCredentialStore())

        do {
            _ = try await coordinator.updateAccountDetails(accountID: UUID(), configuration: configuration(name: "X", url: nil))
            XCTFail("Expected invalid account")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .invalidAccount)
        }
        do {
            _ = try await coordinator.updateAccountDetails(
                accountID: account.id,
                configuration: configuration(name: "X", url: nil, provider: .openAI)
            )
            XCTFail("Expected provider mismatch")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .invalidAccount)
        }
        XCTAssertEqual(metadata.accounts[account.id]?.providerIdentifier, ProviderID.custom.rawValue)
    }

    func testDetailsCommitFailureLeavesAccountAndCredentialUnchanged() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let reference = "88888888-8888-4888-8888-888888888884"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        metadata.failDetailsCommit = true
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: FakeCredentialStore())

        do {
            _ = try await coordinator.updateAccountDetails(
                accountID: account.id,
                configuration: configuration(name: "Nope", url: "https://api.example.test/v1")
            )
            XCTFail("Expected persistence failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }
        XCTAssertEqual(metadata.accounts[account.id]?.displayName, "Synthetic account")
        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, reference)
    }

    func testDetailsUpdateIsRejectedWhileAnotherOperationIsInProgress() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: nil)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)
        await keychain.suspendNextCreate()
        let suspended = Task { try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic".utf8)) }
        await keychain.waitForCreateStart()

        do {
            _ = try await coordinator.updateAccountDetails(accountID: account.id, configuration: configuration(name: "Busy", url: nil))
            XCTFail("Expected busy")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .busy)
        }
        await keychain.resumeCreate()
        _ = try await suspended.value
    }

    func testDiskBackedDetailsUpdatePersistsAcrossReopenAndKeepsTheCredentialReference() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("veyra.store")
        let keychain = FakeCredentialStore()
        let (accountID, reference) = try await createDiskBackedAccount(storeURL: storeURL, keychain: keychain)

        do {
            let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
            let coordinator = ProviderCredentialCoordinator(metadata: SwiftDataRepository(container: container), keychain: keychain)
            _ = try await coordinator.updateAccountDetails(
                accountID: accountID,
                configuration: configuration(name: "  Persisted  ", url: "https://api.example.test/v9")
            )
            do {
                _ = try await coordinator.updateAccountDetails(
                    accountID: accountID,
                    configuration: configuration(name: "Rejected", url: "https://moved.example.test")
                )
                XCTFail("Expected host change refusal")
            } catch {
                XCTAssertEqual(error as? CredentialLifecycleError, .hostChangeRequiresCredentialRemoval)
            }
        }

        let reopened = SwiftDataRepository(container: try VeyraPersistence.makeContainer(storeURL: storeURL))
        let stored = try XCTUnwrap(try reopened.credentialAccount(id: accountID))
        XCTAssertEqual(stored.displayName, "Persisted")
        XCTAssertEqual(stored.baseURL?.absoluteString, "https://api.example.test/v9")
        XCTAssertEqual(stored.credentialReference, reference)
        let secret = await keychain.secret(for: reference)
        XCTAssertEqual(secret, Data("synthetic-disk-account".utf8))
    }

    func testRemovingAccountWithSharedLegacyReferencePreservesOtherAccountCredential() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let reference = "44444444-4444-4444-8444-444444444444"
        let configuration = try makeConfiguration()
        let removedAccount = try metadata.insertAccount(configuration: configuration, reference: reference)
        let retainedAccount = try metadata.insertAccount(configuration: configuration, reference: reference)
        let keychain = FakeCredentialStore()
        await keychain.seed(Data("synthetic-shared-legacy".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.removeCredential(accountID: removedAccount.id)

        XCTAssertFalse(result.cleanupPending)
        XCTAssertNil(metadata.accounts[removedAccount.id]?.credentialReference ?? nil)
        XCTAssertEqual(metadata.accounts[retainedAccount.id]?.credentialReference, reference)
        XCTAssertTrue(metadata.pending.isEmpty)
        let preservedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(preservedSecret, Data("synthetic-shared-legacy".utf8))
        let deleteCount = await keychain.deleteCallCount()
        XCTAssertEqual(deleteCount, 0)
    }

    func testRemovedCredentialCanBeRestoredByReplacement() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let reference = "55555555-5555-4555-8555-555555555555"
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: reference)
        let keychain = FakeCredentialStore()
        await keychain.seed(Data("synthetic-before-remove".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        _ = try await coordinator.removeCredential(accountID: account.id)
        XCTAssertNil(metadata.accounts[account.id]?.credentialReference ?? nil)

        let replacement = Data("synthetic-restored-credential".utf8)
        let result = try await coordinator.replaceCredential(accountID: account.id, secret: replacement)

        XCTAssertFalse(result.cleanupPending)
        let restoredReference = try XCTUnwrap(metadata.accounts[account.id]?.credentialReference)
        XCTAssertNotEqual(restoredReference, reference)
        let restoredSecret = await keychain.secret(for: restoredReference)
        XCTAssertEqual(restoredSecret, replacement)
        let removedSecret = await keychain.secret(for: reference)
        XCTAssertNil(removedSecret)
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testCoordinatorRejectsOverlappingRecoveryAndMutationDuringKeychainWrite() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        await keychain.suspendNextCreate()
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)
        let configuration = try makeConfiguration()
        let inFlight = Task {
            try await coordinator.addAccount(configuration: configuration, secret: Data("synthetic-in-flight".utf8))
        }
        await keychain.waitForCreateStart()

        do {
            _ = try await coordinator.recoverPendingCleanup()
            XCTFail("Expected coordinator busy error")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .busy)
        }

        do {
            _ = try await coordinator.addAccount(configuration: configuration, secret: Data("synthetic-overlap".utf8))
            XCTFail("Expected coordinator busy error")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .busy)
        }

        XCTAssertEqual(metadata.pending.count, 1)
        let createCountBeforeResume = await keychain.createCallCount()
        XCTAssertEqual(createCountBeforeResume, 1)
        await keychain.resumeCreate()
        let result = try await inFlight.value

        XCTAssertFalse(result.cleanupPending)
        XCTAssertEqual(metadata.accounts.count, 1)
        XCTAssertTrue(metadata.pending.isEmpty)
        let createCount = await keychain.createCallCount()
        XCTAssertEqual(createCount, 1)
    }

    func testSuccessfulReplacementDeletesOldCredentialAfterNewReferenceCommit() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "11111111-1111-4111-8111-111111111111")
        let oldReference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-old".utf8), reference: oldReference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic-new".utf8))

        XCTAssertFalse(result.cleanupPending)
        let updated = try XCTUnwrap(metadata.accounts[account.id])
        let newReference = try XCTUnwrap(updated.credentialReference)
        XCTAssertNotEqual(newReference, oldReference)
        let oldSecret = await keychain.secret(for: oldReference)
        let newSecret = await keychain.secret(for: newReference)
        XCTAssertNil(oldSecret)
        XCTAssertEqual(newSecret, Data("synthetic-new".utf8))
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testFailedNewCredentialWritePreservesOldCredential() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "22222222-2222-4222-8222-222222222222")
        let oldReference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-old".utf8), reference: oldReference)
        await keychain.setCreateError(.interactionNotAllowed)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic-new-failure".utf8))
            XCTFail("Expected Keychain failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .locked)
        }

        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, oldReference)
        let oldSecret = await keychain.secret(for: oldReference)
        XCTAssertEqual(oldSecret, Data("synthetic-old".utf8))
        XCTAssertEqual(metadata.pending.count, 1)
    }

    func testFailedMetadataReplacementPreservesOldAndCleansNewOrphan() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "33333333-3333-4333-8333-333333333333")
        let oldReference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-old".utf8), reference: oldReference)
        metadata.failReplacementCommit = true
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic-new".utf8))
            XCTFail("Expected metadata failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertEqual(metadata.accounts[account.id]?.credentialReference, oldReference)
        let oldSecret = await keychain.secret(for: oldReference)
        XCTAssertEqual(oldSecret, Data("synthetic-old".utf8))
        let newReference = try XCTUnwrap(metadata.pending.values.first?.credentialReference)
        let newSecret = await keychain.secret(for: newReference)
        XCTAssertEqual(newSecret, Data("synthetic-new".utf8))
        metadata.failReplacementCommit = false
        _ = try await coordinator.recoverPendingCleanup()
        let cleanedSecret = await keychain.secret(for: newReference)
        XCTAssertNil(cleanedSecret)
    }

    func testOldCredentialDeletionFailureLeavesPendingWorkAfterSuccessfulReplacement() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "44444444-4444-4444-8444-444444444444")
        let oldReference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-old".utf8), reference: oldReference)
        await keychain.setDeleteError(.interactionNotAllowed)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic-new".utf8))

        XCTAssertTrue(result.cleanupPending)
        let updated = try XCTUnwrap(metadata.accounts[account.id])
        let newReference = try XCTUnwrap(updated.credentialReference)
        let oldSecret = await keychain.secret(for: oldReference)
        XCTAssertEqual(oldSecret, Data("synthetic-old".utf8))
        let newSecret = await keychain.secret(for: newReference)
        XCTAssertEqual(newSecret, Data("synthetic-new".utf8))
        XCTAssertEqual(metadata.pending.count, 1)
        await keychain.clearDeleteError()
        let report = try await coordinator.recoverPendingCleanup()
        XCTAssertEqual(report.remainingCount, 0)
        let cleanedSecret = await keychain.secret(for: oldReference)
        XCTAssertNil(cleanedSecret)
    }

    func testPendingCleanupSurvivesCoordinatorRecreation() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "55555555-5555-4555-8555-555555555555")
        let oldReference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-old".utf8), reference: oldReference)
        await keychain.setDeleteError(.interactionNotAllowed)
        let first = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await first.removeCredential(accountID: account.id)

        XCTAssertTrue(result.cleanupPending)
        XCTAssertEqual(metadata.pending.count, 1)
        await keychain.clearDeleteError()
        let second = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)
        let report = try await second.recoverPendingCleanup()

        XCTAssertEqual(report.remainingCount, 0)
        let cleanedSecret = await keychain.secret(for: oldReference)
        XCTAssertNil(cleanedSecret)
    }

    func testRepeatedCleanupIsIdempotent() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "66666666-6666-4666-8666-666666666666"
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let firstReport = try await coordinator.recoverPendingCleanup()
        let secondReport = try await coordinator.recoverPendingCleanup()
        XCTAssertEqual(firstReport.remainingCount, 0)
        XCTAssertEqual(secondReport.remainingCount, 0)
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testMissingKeychainItemIsIdempotentDuringCleanup() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "77777777-7777-4777-8777-777777777777"
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let report = try await coordinator.recoverPendingCleanup()

        XCTAssertEqual(report.remainingCount, 0)
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testLockedCleanupIsNotTreatedAsSuccessfulDeletion() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "88888888-8888-4888-8888-888888888888"
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        await keychain.setDeleteError(.interactionNotAllowed)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.recoverPendingCleanup()
            XCTFail("Expected locked Keychain error")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .locked)
        }
        XCTAssertEqual(metadata.pending.count, 1)
    }

    func testUnavailableCleanupIsNotTreatedAsSuccessfulDeletion() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let reference = "99999999-9999-4999-8999-999999999999"
        _ = try metadata.enqueueCredentialCleanup(reference: reference)
        await keychain.setDeleteError(.unavailable)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.recoverPendingCleanup()
            XCTFail("Expected unavailable Keychain error")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .unavailable)
        }
        XCTAssertEqual(metadata.pending.count, 1)
    }

    func testCredentialRemovalLeavesAccountWithoutReferenceAndDeletesSecret() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")
        let reference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-remove".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.removeCredential(accountID: account.id)

        XCTAssertFalse(result.cleanupPending)
        XCTAssertNil(metadata.accounts[account.id]?.credentialReference ?? nil)
        let removedSecret = await keychain.secret(for: reference)
        XCTAssertNil(removedSecret)
    }

    func testAccountDeletionRemovesMetadataAndCredential() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")
        let reference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-delete".utf8), reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let result = try await coordinator.deleteAccount(accountID: account.id)

        XCTAssertFalse(result.cleanupPending)
        XCTAssertNil(metadata.accounts[account.id])
        let removedSecret = await keychain.secret(for: reference)
        XCTAssertNil(removedSecret)
    }

    func testMetadataDeletionFailureDoesNotDestroyCredential() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "cccccccc-cccc-4ccc-8ccc-cccccccccccc")
        let reference = try XCTUnwrap(account.credentialReference)
        await keychain.seed(Data("synthetic-delete-failure".utf8), reference: reference)
        metadata.failDeletionCommit = true
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        do {
            _ = try await coordinator.deleteAccount(accountID: account.id)
            XCTFail("Expected metadata failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        XCTAssertNotNil(metadata.accounts[account.id])
        let retainedSecret = await keychain.secret(for: reference)
        XCTAssertEqual(retainedSecret, Data("synthetic-delete-failure".utf8))
        XCTAssertTrue(metadata.pending.isEmpty)
    }

    func testReferenceAndSecretAreAbsentFromUserFacingSummariesAndErrors() async throws {
        let metadata = CredentialLifecycleMetadataFake()
        let keychain = FakeCredentialStore()
        let account = try metadata.insertAccount(configuration: makeConfiguration(), reference: "dddddddd-dddd-4ddd-8ddd-dddddddddddd")
        let reference = try XCTUnwrap(account.credentialReference)
        let secret = Data("synthetic-private-value".utf8)
        await keychain.seed(secret, reference: reference)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: keychain)

        let summaries = try await coordinator.accounts()
        let rendered = String(reflecting: summaries)

        XCTAssertFalse(rendered.contains(reference))
        XCTAssertFalse(rendered.contains(String(decoding: secret, as: UTF8.self)))

        await keychain.setCreateError(.interactionNotAllowed)
        do {
            _ = try await coordinator.replaceCredential(accountID: account.id, secret: secret)
            XCTFail("Expected locked failure")
        } catch {
            let message = String(describing: error) + String(reflecting: error) + error.localizedDescription
            XCTAssertFalse(message.contains(reference))
            XCTAssertFalse(message.contains(String(decoding: secret, as: UTF8.self)))
        }
    }

    func testMalformedExistingAccountDoesNotMutatePersistedState() async throws {
        let container = try VeyraPersistence.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let reference = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"
        let account = ProviderAccount(
            providerIdentifier: "custom",
            displayName: "Malformed",
            baseURLString: "https://[",
            credentialReference: reference
        )
        context.insert(account)
        try context.save()
        let metadata = SwiftDataRepository(container: container)
        let coordinator = ProviderCredentialCoordinator(metadata: metadata, keychain: FakeCredentialStore())

        do {
            _ = try await coordinator.replaceCredential(accountID: account.id, secret: Data("synthetic".utf8))
            XCTFail("Expected malformed metadata failure")
        } catch {
            XCTAssertEqual(error as? CredentialLifecycleError, .persistenceFailed)
        }

        let reader = ModelContext(container)
        let stored = try XCTUnwrap(reader.fetch(FetchDescriptor<ProviderAccount>()).first)
        XCTAssertEqual(stored.credentialReference, reference)
        XCTAssertTrue(try reader.fetch(FetchDescriptor<VeyraSchemaV3.CredentialCleanup>()).isEmpty)
    }

    func testDiskBackedOutboxRecoversAfterRepositoryReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("veyra.store")
        let reference = "66666666-6666-4666-8666-666666666666"
        let secret = Data("synthetic-durable-orphan".utf8)
        let keychain = FakeCredentialStore()
        await keychain.seed(secret, reference: reference)
        try persistCleanupRecord(storeURL: storeURL, reference: reference)

        let recovered = try await reopenAndRecoverDiskBackedOutbox(
            storeURL: storeURL,
            reference: reference,
            keychain: keychain
        )

        XCTAssertEqual(recovered.pendingBefore, [reference])
        XCTAssertEqual(recovered.remainingCount, 0)
        XCTAssertTrue(recovered.pendingAfter.isEmpty)
        let cleanedSecret = await keychain.secret(for: reference)
        XCTAssertNil(cleanedSecret)
    }

    func testDiskBackedReplacementAndDeletionCleanupSurviveRepositoryReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("veyra.store")
        let keychain = FakeCredentialStore()
        let (accountID, oldReference) = try await createDiskBackedAccount(storeURL: storeURL, keychain: keychain)
        await keychain.setDeleteError(.interactionNotAllowed)

        let (newReference, pendingAtReplacement, pendingAfterDeletion) = try await replaceAndDeleteDiskBackedAccount(
            storeURL: storeURL,
            accountID: accountID,
            oldReference: oldReference,
            keychain: keychain
        )

        XCTAssertEqual(pendingAtReplacement, [oldReference])
        XCTAssertEqual(Set(pendingAfterDeletion), Set([oldReference, newReference]))
        let oldSecretBeforeRecovery = await keychain.secret(for: oldReference)
        let newSecretBeforeRecovery = await keychain.secret(for: newReference)
        XCTAssertNotNil(oldSecretBeforeRecovery)
        XCTAssertNotNil(newSecretBeforeRecovery)
        await keychain.clearDeleteError()

        let recovered = try await reopenAndRecoverDiskBackedDeletion(
            storeURL: storeURL,
            accountID: accountID,
            expectedReferences: [oldReference, newReference],
            keychain: keychain
        )

        XCTAssertFalse(recovered.accountStillExists)
        XCTAssertEqual(recovered.pendingBefore, Set([oldReference, newReference]))
        XCTAssertEqual(recovered.remainingCount, 0)
        XCTAssertTrue(recovered.pendingAfter.isEmpty)
        let oldSecretAfterRecovery = await keychain.secret(for: oldReference)
        let newSecretAfterRecovery = await keychain.secret(for: newReference)
        XCTAssertNil(oldSecretAfterRecovery)
        XCTAssertNil(newSecretAfterRecovery)
    }

    private func reopenAndRecoverDiskBackedOutbox(
        storeURL: URL,
        reference: String,
        keychain: FakeCredentialStore
    ) async throws -> (pendingBefore: [String], remainingCount: Int, pendingAfter: [String]) {
        let reopenedContainer = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let reopenedRepository = SwiftDataRepository(container: reopenedContainer)
        let pendingBefore = try reopenedRepository.pendingCredentialCleanups().map(\.credentialReference)
        XCTAssertEqual(pendingBefore, [reference])
        let coordinator = ProviderCredentialCoordinator(metadata: reopenedRepository, keychain: keychain)
        let report = try await coordinator.recoverPendingCleanup()
        let pendingAfter = try reopenedRepository.pendingCredentialCleanups().map(\.credentialReference)
        return (pendingBefore, report.remainingCount, pendingAfter)
    }

    private func reopenAndRecoverDiskBackedDeletion(
        storeURL: URL,
        accountID: UUID,
        expectedReferences: Set<String>,
        keychain: FakeCredentialStore
    ) async throws -> (
        accountStillExists: Bool,
        pendingBefore: Set<String>,
        remainingCount: Int,
        pendingAfter: Set<String>
    ) {
        let reopenedContainer = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let reopenedRepository = SwiftDataRepository(container: reopenedContainer)
        let accountStillExists = try reopenedRepository.credentialAccount(id: accountID) != nil
        let pendingBefore = Set(try reopenedRepository.pendingCredentialCleanups().map(\.credentialReference))
        XCTAssertEqual(pendingBefore, expectedReferences)
        let coordinator = ProviderCredentialCoordinator(metadata: reopenedRepository, keychain: keychain)
        let report = try await coordinator.recoverPendingCleanup()
        let pendingAfter = Set(try reopenedRepository.pendingCredentialCleanups().map(\.credentialReference))
        return (accountStillExists, pendingBefore, report.remainingCount, pendingAfter)
    }

    func testSwiftDataLifecycleUsesIsolatedRealKeychainService() async throws {
        let keychain = KeychainCredentialStore(service: "com.shplash.veyra.lifecycle-tests.\(UUID().uuidString)")
        let repository = SwiftDataRepository(container: try VeyraPersistence.makeContainer(inMemory: true))
        let coordinator = ProviderCredentialCoordinator(metadata: repository, keychain: keychain)
        var ownedReferences = Set<String>()

        do {
            let firstSecret = Data("synthetic-integration-first".utf8)
            let addResult = try await coordinator.addAccount(configuration: makeConfiguration(), secret: firstSecret)
            XCTAssertFalse(addResult.cleanupPending)
            let addedAccounts = try repository.credentialAccounts()
            let account = try XCTUnwrap(addedAccounts.first)
            let firstReference = try XCTUnwrap(account.credentialReference)
            ownedReferences.insert(firstReference)
            let firstStoredSecret = try await keychain.read(reference: CredentialReference(rawValue: firstReference))
            XCTAssertEqual(firstStoredSecret, firstSecret)

            let secondSecret = Data("synthetic-integration-replacement".utf8)
            let replaceResult = try await coordinator.replaceCredential(accountID: account.id, secret: secondSecret)
            XCTAssertFalse(replaceResult.cleanupPending)
            let replacedAccount = try XCTUnwrap(try repository.credentialAccount(id: account.id))
            let secondReference = try XCTUnwrap(replacedAccount.credentialReference)
            ownedReferences.insert(secondReference)
            let firstReferenceStatus = try await keychain.status(reference: CredentialReference(rawValue: firstReference))
            XCTAssertEqual(firstReferenceStatus, .missing)
            let secondStoredSecret = try await keychain.read(reference: CredentialReference(rawValue: secondReference))
            XCTAssertEqual(secondStoredSecret, secondSecret)

            let removeResult = try await coordinator.removeCredential(accountID: account.id)
            XCTAssertFalse(removeResult.cleanupPending)
            let removedAccount = try XCTUnwrap(try repository.credentialAccount(id: account.id))
            XCTAssertNil(removedAccount.credentialReference)
            let secondReferenceStatus = try await keychain.status(reference: CredentialReference(rawValue: secondReference))
            XCTAssertEqual(secondReferenceStatus, .missing)

            let restoredSecret = Data("synthetic-integration-restored".utf8)
            let restoreResult = try await coordinator.replaceCredential(accountID: account.id, secret: restoredSecret)
            XCTAssertFalse(restoreResult.cleanupPending)
            let restoredAccount = try XCTUnwrap(try repository.credentialAccount(id: account.id))
            let restoredReference = try XCTUnwrap(restoredAccount.credentialReference)
            ownedReferences.insert(restoredReference)
            let restoredStoredSecret = try await keychain.read(reference: CredentialReference(rawValue: restoredReference))
            XCTAssertEqual(restoredStoredSecret, restoredSecret)

            let deleteResult = try await coordinator.deleteAccount(accountID: account.id)
            XCTAssertFalse(deleteResult.cleanupPending)
            let deletedAccount = try repository.credentialAccount(id: account.id)
            XCTAssertNil(deletedAccount)
            let pendingCleanup = try repository.pendingCredentialCleanups()
            XCTAssertTrue(pendingCleanup.isEmpty)
            for reference in ownedReferences {
                let status = try await keychain.status(reference: CredentialReference(rawValue: reference))
                XCTAssertEqual(status, .missing)
            }
        } catch {
            await cleanupIntegrationReferences(ownedReferences, repository: repository, keychain: keychain)
            throw error
        }

        await cleanupIntegrationReferences(ownedReferences, repository: repository, keychain: keychain)
    }

    private func cleanupIntegrationReferences(
        _ ownedReferences: Set<String>,
        repository: SwiftDataRepository,
        keychain: KeychainCredentialStore
    ) async {
        var references = ownedReferences
        references.formUnion((try? repository.credentialAccounts().compactMap(\.credentialReference)) ?? [])
        references.formUnion((try? repository.pendingCredentialCleanups().map(\.credentialReference)) ?? [])
        for reference in references {
            try? await keychain.deleteIfPresent(reference: CredentialReference(rawValue: reference))
        }
    }

    private func persistCleanupRecord(storeURL: URL, reference: String) throws {
        let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let repository = SwiftDataRepository(container: container)
        _ = try repository.enqueueCredentialCleanup(reference: reference)
    }

    private func createDiskBackedAccount(
        storeURL: URL,
        keychain: FakeCredentialStore
    ) async throws -> (accountID: UUID, credentialReference: String) {
        let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let repository = SwiftDataRepository(container: container)
        let coordinator = ProviderCredentialCoordinator(metadata: repository, keychain: keychain)
        _ = try await coordinator.addAccount(
            configuration: makeConfiguration(),
            secret: Data("synthetic-disk-account".utf8)
        )
        let accounts = try repository.credentialAccounts()
        let account = try XCTUnwrap(accounts.first)
        let reference = try XCTUnwrap(account.credentialReference)
        return (account.id, reference)
    }

    private func replaceAndDeleteDiskBackedAccount(
        storeURL: URL,
        accountID: UUID,
        oldReference: String,
        keychain: FakeCredentialStore
    ) async throws -> (newReference: String, pendingAtReplacement: [String], pendingAfterDeletion: [String]) {
        let container = try VeyraPersistence.makeContainer(storeURL: storeURL)
        let repository = SwiftDataRepository(container: container)
        let coordinator = ProviderCredentialCoordinator(metadata: repository, keychain: keychain)
        let replacement = try await coordinator.replaceCredential(
            accountID: accountID,
            secret: Data("synthetic-disk-replacement".utf8)
        )
        XCTAssertTrue(replacement.cleanupPending)
        let updatedAccount = try repository.credentialAccount(id: accountID)
        let newReference = try XCTUnwrap(updatedAccount?.credentialReference)
        let pendingAtReplacement = try repository.pendingCredentialCleanups().map(\.credentialReference)
        XCTAssertEqual(pendingAtReplacement, [oldReference])

        let deletion = try await coordinator.deleteAccount(accountID: accountID)
        XCTAssertTrue(deletion.cleanupPending)
        let pendingAfterDeletion = try repository.pendingCredentialCleanups().map(\.credentialReference)
        return (newReference, pendingAtReplacement, pendingAfterDeletion)
    }

    private func makeConfiguration() throws -> ProviderAccountConfiguration {
        try ProviderAccountConfiguration(
            provider: .custom,
            displayName: "Synthetic account",
            baseURL: URL(string: "https://api.example.test/v1")
        )
    }
}

@MainActor
private final class CredentialLifecycleMetadataFake: CredentialLifecycleMetadataStore {
    var accounts: [UUID: ProviderAccountRecord] = [:]
    var pending: [UUID: PendingCredentialCleanup] = [:]
    var failEnqueue = false
    var failNewCommit = false
    var failReplacementCommit = false
    var failRemovalCommit = false
    var failDeletionCommit = false
    var failCleanupRemoval = false
    var failDetailsCommit = false

    func credentialAccounts() throws -> [ProviderAccountRecord] {
        accounts.values.sorted { $0.displayName < $1.displayName }
    }

    func credentialAccount(id: UUID) throws -> ProviderAccountRecord? {
        accounts[id]
    }

    func enqueueCredentialCleanup(reference: String) throws -> PendingCredentialCleanup {
        if failEnqueue { throw CredentialLifecycleStoreError.persistenceFailed }
        if let existing = pending.values.first(where: { $0.credentialReference == reference }) {
            return existing
        }
        let record = PendingCredentialCleanup(id: UUID(), credentialReference: reference, createdAt: .now)
        pending[record.id] = record
        return record
    }

    func commitNewCredentialAccount(
        configuration: ProviderAccountConfiguration,
        credentialReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord {
        if failNewCommit { throw CredentialLifecycleStoreError.persistenceFailed }
        guard pending.removeValue(forKey: orphanCleanupID) != nil else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        let record = ProviderAccountRecord(
            id: UUID(),
            providerIdentifier: configuration.provider.rawValue,
            displayName: configuration.displayName,
            baseURL: configuration.baseURL,
            credentialReference: credentialReference,
            createdAt: .now,
            updatedAt: .now
        )
        accounts[record.id] = record
        return record
    }

    func commitCredentialReplacement(
        accountID: UUID,
        oldReference: String?,
        newReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord {
        if failReplacementCommit { throw CredentialLifecycleStoreError.persistenceFailed }
        guard let current = accounts[accountID], current.credentialReference == oldReference,
              pending[orphanCleanupID]?.credentialReference == newReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        pending.removeValue(forKey: orphanCleanupID)
        let updated = ProviderAccountRecord(
            id: current.id,
            providerIdentifier: current.providerIdentifier,
            displayName: current.displayName,
            baseURL: current.baseURL,
            credentialReference: newReference,
            createdAt: current.createdAt,
            updatedAt: .now
        )
        accounts[accountID] = updated
        if let oldReference {
            let cleanup = PendingCredentialCleanup(id: UUID(), credentialReference: oldReference, createdAt: .now)
            pending[cleanup.id] = cleanup
        }
        return updated
    }

    func commitCredentialRemoval(accountID: UUID, oldReference: String) throws -> ProviderAccountRecord {
        if failRemovalCommit { throw CredentialLifecycleStoreError.persistenceFailed }
        guard let current = accounts[accountID], current.credentialReference == oldReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        let updated = ProviderAccountRecord(
            id: current.id,
            providerIdentifier: current.providerIdentifier,
            displayName: current.displayName,
            baseURL: current.baseURL,
            credentialReference: nil,
            createdAt: current.createdAt,
            updatedAt: .now
        )
        accounts[accountID] = updated
        let cleanup = PendingCredentialCleanup(id: UUID(), credentialReference: oldReference, createdAt: .now)
        pending[cleanup.id] = cleanup
        return updated
    }

    func commitAccountDetailsUpdate(accountID: UUID, displayName: String, baseURL: URL?) throws -> ProviderAccountRecord {
        if failDetailsCommit { throw CredentialLifecycleStoreError.persistenceFailed }
        guard let current = accounts[accountID] else { throw CredentialLifecycleStoreError.invalidAccount }
        let updated = ProviderAccountRecord(
            id: current.id,
            providerIdentifier: current.providerIdentifier,
            displayName: displayName,
            baseURL: baseURL,
            credentialReference: current.credentialReference,
            createdAt: current.createdAt,
            updatedAt: .now
        )
        accounts[accountID] = updated
        return updated
    }

    func commitCredentialAccountDeletion(accountID: UUID, oldReference: String?) throws {
        if failDeletionCommit { throw CredentialLifecycleStoreError.persistenceFailed }
        guard let current = accounts[accountID], current.credentialReference == oldReference else {
            throw CredentialLifecycleStoreError.invalidAccount
        }
        accounts.removeValue(forKey: accountID)
        if let oldReference {
            let cleanup = PendingCredentialCleanup(id: UUID(), credentialReference: oldReference, createdAt: .now)
            pending[cleanup.id] = cleanup
        }
    }

    func pendingCredentialCleanups() throws -> [PendingCredentialCleanup] {
        pending.values.sorted { $0.createdAt < $1.createdAt }
    }

    func isCredentialReferenceInUse(_ reference: String) throws -> Bool {
        accounts.values.contains { $0.credentialReference == reference }
    }

    func removeCredentialCleanup(id: UUID) throws {
        if failCleanupRemoval { throw CredentialLifecycleStoreError.persistenceFailed }
        pending.removeValue(forKey: id)
    }

    @discardableResult
    func insertAccount(configuration: ProviderAccountConfiguration, reference: String?) throws -> ProviderAccountRecord {
        let record = ProviderAccountRecord(
            id: UUID(),
            providerIdentifier: configuration.provider.rawValue,
            displayName: configuration.displayName,
            baseURL: configuration.baseURL,
            credentialReference: reference,
            createdAt: .now,
            updatedAt: .now
        )
        accounts[record.id] = record
        return record
    }
}

private actor FakeCredentialStore: KeychainCredentialStoreProtocol {
    private var items: [String: Data] = [:]
    private var createError: KeychainCredentialError?
    private var deleteError: KeychainCredentialError?
    private var deleteErrorReferences: Set<String> = []
    private var createCount = 0
    private var deleteCount = 0
    private var suspendCreate = false
    private var createIsSuspended = false
    private var createStartContinuation: CheckedContinuation<Void, Never>?
    private var createResumeContinuation: CheckedContinuation<Void, Never>?

    func create(secret: Data, for reference: CredentialReference) async throws {
        createCount += 1
        if suspendCreate {
            suspendCreate = false
            createIsSuspended = true
            createStartContinuation?.resume()
            createStartContinuation = nil
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                createResumeContinuation = continuation
            }
            createIsSuspended = false
        }
        if let createError { throw createError }
        items[reference.rawValue] = secret
    }

    func status(reference: CredentialReference) throws -> KeychainCredentialStatus {
        if items[reference.rawValue] != nil { return .configured }
        return .missing
    }

    func deleteIfPresent(reference: CredentialReference) throws {
        deleteCount += 1
        if let deleteError, deleteErrorReferences.isEmpty || deleteErrorReferences.contains(reference.rawValue) {
            throw deleteError
        }
        items.removeValue(forKey: reference.rawValue)
    }

    func suspendNextCreate() {
        suspendCreate = true
    }

    func waitForCreateStart() async {
        if createIsSuspended { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            createStartContinuation = continuation
        }
    }

    func resumeCreate() {
        createResumeContinuation?.resume()
        createResumeContinuation = nil
    }

    func createCallCount() -> Int {
        createCount
    }

    func deleteCallCount() -> Int {
        deleteCount
    }

    func seed(_ secret: Data, reference: String) {
        items[reference] = secret
    }

    func secret(for reference: String) -> Data? {
        items[reference]
    }

    func setCreateError(_ error: KeychainCredentialError) {
        createError = error
    }

    func clearCreateError() {
        createError = nil
    }

    func setDeleteError(_ error: KeychainCredentialError, onlyFor references: Set<String> = []) {
        deleteError = error
        deleteErrorReferences = references
    }

    func clearDeleteError() {
        deleteError = nil
        deleteErrorReferences = []
    }
}
