import Foundation
import Observation

struct PendingCredentialCleanup: Equatable, Identifiable, Sendable {
    let id: UUID
    let credentialReference: String
    let createdAt: Date
}

enum CredentialLifecycleStoreError: Error, Equatable, Sendable {
    case invalidAccount
    case persistenceFailed
}

@MainActor
protocol CredentialLifecycleMetadataStore: AnyObject {
    func credentialAccounts() throws -> [ProviderAccountRecord]
    func credentialAccount(id: UUID) throws -> ProviderAccountRecord?
    func enqueueCredentialCleanup(reference: String) throws -> PendingCredentialCleanup
    func commitNewCredentialAccount(
        configuration: ProviderAccountConfiguration,
        credentialReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord
    func commitCredentialReplacement(
        accountID: UUID,
        oldReference: String?,
        newReference: String,
        orphanCleanupID: UUID
    ) throws -> ProviderAccountRecord
    func commitCredentialRemoval(accountID: UUID, oldReference: String) throws -> ProviderAccountRecord
    func commitAccountDetailsUpdate(accountID: UUID, displayName: String, baseURL: URL?) throws -> ProviderAccountRecord
    func commitCredentialAccountDeletion(accountID: UUID, oldReference: String?) throws
    func pendingCredentialCleanups() throws -> [PendingCredentialCleanup]
    func isCredentialReferenceInUse(_ reference: String) throws -> Bool
    func removeCredentialCleanup(id: UUID) throws
}

enum KeychainCredentialStatus: Equatable, Sendable {
    case configured
    case missing
    case locked
    case unavailable
}

protocol KeychainCredentialStoreProtocol: Sendable {
    func create(secret: Data, for reference: CredentialReference) async throws
    func status(reference: CredentialReference) async throws -> KeychainCredentialStatus
    func deleteIfPresent(reference: CredentialReference) async throws
}

enum ProviderCredentialState: String, Equatable, Sendable {
    case configured
    case notConfigured
    case missing
    case locked
    case unavailable
}

struct ProviderAccountSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let providerIdentifier: String
    let displayName: String
    let baseURL: URL?
    let credentialState: ProviderCredentialState
}

struct CredentialMutationResult: Equatable, Sendable {
    let cleanupPending: Bool
}

struct CredentialCleanupReport: Equatable, Sendable {
    let remainingCount: Int
}

enum CredentialLifecycleError: Error, LocalizedError, Equatable, Sendable {
    case busy
    case invalidAccount
    case hostChangeRequiresCredentialRemoval
    case emptyCredential
    case persistenceFailed
    case locked
    case unavailable
    case secureStorageFailed

    var errorDescription: String? {
        switch self {
        case .busy:
            "Another credential operation is already in progress."
        case .invalidAccount:
            "The provider account is no longer available."
        case .hostChangeRequiresCredentialRemoval:
            "Changing the provider host requires removing its credential first, so the credential is never sent to a new host."
        case .emptyCredential:
            "Enter a credential before saving."
        case .persistenceFailed:
            "The account could not be saved. Your existing credential was preserved."
        case .locked:
            "Secure credential storage is locked. Unlock the device and try again."
        case .unavailable:
            "Secure credential storage is currently unavailable. Try again later."
        case .secureStorageFailed:
            "Secure credential storage rejected the operation. No credential value was exposed."
        }
    }
}

@MainActor
protocol ProviderAccountManaging: AnyObject {
    func accounts() async throws -> [ProviderAccountSummary]
    func addAccount(configuration: ProviderAccountConfiguration, secret: Data) async throws -> CredentialMutationResult
    func replaceCredential(accountID: UUID, secret: Data) async throws -> CredentialMutationResult
    func removeCredential(accountID: UUID) async throws -> CredentialMutationResult
    func updateAccountDetails(accountID: UUID, configuration: ProviderAccountConfiguration) async throws -> CredentialMutationResult
    func deleteAccount(accountID: UUID) async throws -> CredentialMutationResult
    func recoverPendingCleanup() async throws -> CredentialCleanupReport
}

@Observable
@MainActor
final class ProviderCredentialCoordinator: ProviderAccountManaging {
    @ObservationIgnored private let metadata: any CredentialLifecycleMetadataStore
    @ObservationIgnored private let keychain: any KeychainCredentialStoreProtocol
    @ObservationIgnored private var operationInProgress = false
    @ObservationIgnored private var hasAttemptedStartupRecovery = false
    private(set) var lastCleanupError: CredentialLifecycleError?

    init(
        metadata: any CredentialLifecycleMetadataStore,
        keychain: any KeychainCredentialStoreProtocol
    ) {
        self.metadata = metadata
        self.keychain = keychain
    }

    func accounts() async throws -> [ProviderAccountSummary] {
        let records: [ProviderAccountRecord]
        do {
            records = try metadata.credentialAccounts()
        } catch {
            throw mapMetadataError(error)
        }

        var summaries: [ProviderAccountSummary] = []
        summaries.reserveCapacity(records.count)
        for record in records {
            let state: ProviderCredentialState
            guard let rawReference = record.credentialReference,
                  UUID(uuidString: rawReference) != nil else {
                state = record.credentialReference == nil ? .notConfigured : .missing
                summaries.append(ProviderAccountSummary(
                    id: record.id,
                    providerIdentifier: record.providerIdentifier,
                    displayName: record.displayName,
                    baseURL: record.baseURL,
                    credentialState: state
                ))
                continue
            }

            do {
                state = mapStatus(try await keychain.status(reference: CredentialReference(rawValue: rawReference)))
            } catch {
                throw mapKeychainError(error)
            }
            summaries.append(ProviderAccountSummary(
                id: record.id,
                providerIdentifier: record.providerIdentifier,
                displayName: record.displayName,
                baseURL: record.baseURL,
                credentialState: state
            ))
        }
        return summaries
    }

    func addAccount(
        configuration: ProviderAccountConfiguration,
        secret: Data
    ) async throws -> CredentialMutationResult {
        try beginOperation()
        defer { operationInProgress = false }
        guard !secret.isEmpty else { throw CredentialLifecycleError.emptyCredential }
        _ = await finishMutation()
        let reference = CredentialReference.generated()
        let orphan: PendingCredentialCleanup
        do {
            orphan = try metadata.enqueueCredentialCleanup(reference: reference.rawValue)
        } catch {
            throw mapMetadataError(error)
        }

        do {
            try await keychain.create(secret: secret, for: reference)
        } catch {
            throw mapKeychainError(error)
        }

        do {
            _ = try metadata.commitNewCredentialAccount(
                configuration: configuration,
                credentialReference: reference.rawValue,
                orphanCleanupID: orphan.id
            )
        } catch {
            throw mapMetadataError(error)
        }
        return await finishMutation()
    }

    func replaceCredential(accountID: UUID, secret: Data) async throws -> CredentialMutationResult {
        try beginOperation()
        defer { operationInProgress = false }
        guard !secret.isEmpty else { throw CredentialLifecycleError.emptyCredential }
        _ = await finishMutation()
        let account: ProviderAccountRecord
        do {
            guard let stored = try metadata.credentialAccount(id: accountID) else {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            if let reference = stored.credentialReference, UUID(uuidString: reference) == nil {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            account = stored
        } catch {
            throw mapMetadataError(error)
        }

        let oldReference = account.credentialReference
        let newReference = CredentialReference.generated()
        let orphan: PendingCredentialCleanup
        do {
            orphan = try metadata.enqueueCredentialCleanup(reference: newReference.rawValue)
        } catch {
            throw mapMetadataError(error)
        }

        do {
            try await keychain.create(secret: secret, for: CredentialReference(rawValue: newReference.rawValue))
        } catch {
            throw mapKeychainError(error)
        }

        do {
            _ = try metadata.commitCredentialReplacement(
                accountID: accountID,
                oldReference: oldReference,
                newReference: newReference.rawValue,
                orphanCleanupID: orphan.id
            )
        } catch {
            throw mapMetadataError(error)
        }
        return await finishMutation()
    }

    func removeCredential(accountID: UUID) async throws -> CredentialMutationResult {
        try beginOperation()
        defer { operationInProgress = false }
        _ = await finishMutation()
        let account: ProviderAccountRecord
        do {
            guard let stored = try metadata.credentialAccount(id: accountID) else {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            account = stored
        } catch {
            throw mapMetadataError(error)
        }

        guard let oldReference = account.credentialReference else {
            return await finishMutation()
        }
        guard UUID(uuidString: oldReference) != nil else {
            throw CredentialLifecycleError.invalidAccount
        }
        do {
            _ = try metadata.commitCredentialRemoval(accountID: accountID, oldReference: oldReference)
        } catch {
            throw mapMetadataError(error)
        }
        return await finishMutation()
    }

    func updateAccountDetails(
        accountID: UUID,
        configuration: ProviderAccountConfiguration
    ) async throws -> CredentialMutationResult {
        try beginOperation()
        defer { operationInProgress = false }
        let account: ProviderAccountRecord
        do {
            guard let stored = try metadata.credentialAccount(id: accountID),
                  stored.providerIdentifier == configuration.provider.rawValue else {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            account = stored
        } catch {
            throw mapMetadataError(error)
        }
        if account.credentialReference != nil,
           !CustomProviderURL.sameOrigin(account.baseURL, configuration.baseURL) {
            throw CredentialLifecycleError.hostChangeRequiresCredentialRemoval
        }
        do {
            _ = try metadata.commitAccountDetailsUpdate(
                accountID: accountID,
                displayName: configuration.displayName,
                baseURL: configuration.baseURL
            )
        } catch {
            throw mapMetadataError(error)
        }
        return await finishMutation()
    }

    func deleteAccount(accountID: UUID) async throws -> CredentialMutationResult {
        try beginOperation()
        defer { operationInProgress = false }
        _ = await finishMutation()
        let oldReference: String?
        do {
            guard let account = try metadata.credentialAccount(id: accountID) else {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            oldReference = account.credentialReference
            if let oldReference, UUID(uuidString: oldReference) == nil {
                throw CredentialLifecycleStoreError.invalidAccount
            }
            try metadata.commitCredentialAccountDeletion(accountID: accountID, oldReference: oldReference)
        } catch {
            throw mapMetadataError(error)
        }
        return await finishMutation()
    }

    func recoverOnStartup() async {
        guard !hasAttemptedStartupRecovery, !operationInProgress else { return }
        hasAttemptedStartupRecovery = true
        do {
            _ = try await recoverPendingCleanup()
        } catch {
            lastCleanupError = mapLifecycleError(error)
        }
    }

    func recoverPendingCleanup() async throws -> CredentialCleanupReport {
        try beginOperation()
        defer { operationInProgress = false }
        return try await drainPendingCleanup()
    }

    private func beginOperation() throws {
        guard !operationInProgress else { throw CredentialLifecycleError.busy }
        operationInProgress = true
    }

    private func drainPendingCleanup() async throws -> CredentialCleanupReport {
        lastCleanupError = nil
        let pending: [PendingCredentialCleanup]
        do {
            pending = try metadata.pendingCredentialCleanups()
        } catch {
            let mapped = mapMetadataError(error)
            lastCleanupError = mapped
            throw mapped
        }

        var firstError: CredentialLifecycleError?
        for item in pending {
            do {
                guard UUID(uuidString: item.credentialReference) != nil else {
                    throw CredentialLifecycleStoreError.invalidAccount
                }
                if try metadata.isCredentialReferenceInUse(item.credentialReference) {
                    try metadata.removeCredentialCleanup(id: item.id)
                    continue
                }
                try await keychain.deleteIfPresent(
                    reference: CredentialReference(rawValue: item.credentialReference)
                )
                try metadata.removeCredentialCleanup(id: item.id)
            } catch {
                firstError = firstError ?? mapLifecycleError(error)
            }
        }

        let remaining: Int
        do {
            remaining = try metadata.pendingCredentialCleanups().count
        } catch {
            let mapped = mapMetadataError(error)
            lastCleanupError = mapped
            throw mapped
        }
        if let firstError {
            lastCleanupError = firstError
            throw firstError
        }
        return CredentialCleanupReport(remainingCount: remaining)
    }

    private func finishMutation() async -> CredentialMutationResult {
        do {
            let report = try await drainPendingCleanup()
            return CredentialMutationResult(cleanupPending: report.remainingCount > 0)
        } catch {
            return CredentialMutationResult(cleanupPending: true)
        }
    }

    private func mapStatus(_ status: KeychainCredentialStatus) -> ProviderCredentialState {
        switch status {
        case .configured: .configured
        case .missing: .missing
        case .locked: .locked
        case .unavailable: .unavailable
        }
    }

    private func mapLifecycleError(_ error: Error) -> CredentialLifecycleError {
        if let lifecycle = error as? CredentialLifecycleError { return lifecycle }
        if let metadataError = error as? CredentialLifecycleStoreError { return mapMetadataError(metadataError) }
        return mapKeychainError(error)
    }

    private func mapMetadataError(_ error: Error) -> CredentialLifecycleError {
        guard let metadataError = error as? CredentialLifecycleStoreError else {
            return .persistenceFailed
        }
        return mapMetadataError(metadataError)
    }

    private func mapMetadataError(_ error: CredentialLifecycleStoreError) -> CredentialLifecycleError {
        switch error {
        case .invalidAccount: .invalidAccount
        case .persistenceFailed: .persistenceFailed
        }
    }

    private func mapKeychainError(_ error: Error) -> CredentialLifecycleError {
        guard let keychainError = error as? KeychainCredentialError else {
            return .secureStorageFailed
        }
        return switch keychainError {
        case .interactionNotAllowed: .locked
        case .unavailable: .unavailable
        case .itemNotFound, .duplicateItem, .invalidData, .missingEntitlement, .unexpectedStatus(_):
            .secureStorageFailed
        }
    }
}

extension KeychainCredentialStore: KeychainCredentialStoreProtocol {}
