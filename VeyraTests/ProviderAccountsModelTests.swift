import XCTest
@testable import Veyra

@MainActor
final class ProviderAccountsModelTests: XCTestCase {
    func testEmptyLoadCompletesWithNoAccounts() async {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)

        await model.load()

        XCTAssertTrue(model.hasLoaded)
        XCTAssertTrue(model.accounts.isEmpty)
        XCTAssertNil(model.errorMessage)
    }

    func testLoadedSummariesExposeNoCredentialMaterial() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        let syntheticSecret = "synthetic-provider-secret-\(UUID().uuidString)"
        model.secretEntry = syntheticSecret

        await model.load()

        XCTAssertEqual(model.accounts, [account])
        XCTAssertFalse(String(reflecting: model.accounts).contains(syntheticSecret))
        XCTAssertFalse(model.description.contains(syntheticSecret))
        XCTAssertFalse(model.debugDescription.contains(syntheticSecret))
        let summaryFields = Mirror(reflecting: account).children.compactMap(\.label)
        XCTAssertFalse(summaryFields.contains { $0.localizedCaseInsensitiveContains("credentialReference") })
        XCTAssertFalse(summaryFields.contains { $0.localizedCaseInsensitiveContains("secret") })
        XCTAssertEqual(account.credentialState, .configured)
    }

    func testLockedAndUnavailableStatesDoNotClaimCredentialAbsent() {
        XCTAssertEqual(
            ProviderAccountsModel.credentialStatusText(for: .locked),
            "Credential status unknown while locked"
        )
        XCTAssertEqual(
            ProviderAccountsModel.credentialStatusText(for: .unavailable),
            "Credential status unknown"
        )
        XCTAssertEqual(ProviderAccountsModel.credentialStatusText(for: .missing), "Credential missing")
        XCTAssertEqual(ProviderAccountsModel.credentialStatusText(for: .notConfigured), "No credential configured")
    }

    func testLoadErrorsNeverEchoUntrustedDiagnosticText() async {
        let service = ProviderAccountManagingFake()
        let syntheticSecret = "synthetic-error-secret-\(UUID().uuidString)"
        service.accountsError = FakeServiceError(message: syntheticSecret)
        let model = ProviderAccountsModel(service: service)

        await model.load()

        XCTAssertTrue(model.hasLoaded)
        XCTAssertTrue(model.accounts.isEmpty)
        XCTAssertEqual(model.errorMessage, "Provider accounts could not be loaded. Refresh to try again.")
        XCTAssertFalse(model.errorMessage?.contains(syntheticSecret) ?? true)
    }

    func testLockedStartupCleanupShowsRetryAndStillLoadsAccounts() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .locked)
        service.accountSummaries = [account]
        service.recoveryError = CredentialLifecycleError.locked
        let model = ProviderAccountsModel(service: service)

        await model.load()

        XCTAssertTrue(model.hasLoaded)
        XCTAssertEqual(model.accounts, [account])
        XCTAssertNotNil(model.cleanupWarningMessage)
        XCTAssertEqual(model.errorMessage, CredentialLifecycleError.locked.localizedDescription)
        XCTAssertFalse(model.isBusy)
    }

    func testAddUsesFreeFormProviderIdentifierAndClearsSecretOnSuccess() async throws {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Personal"
        model.providerIdentifier = "  My-Compatible-Provider  "
        model.baseURLText = "https://api.example.test/v1"
        let syntheticSecret = "synthetic-add-secret-\(UUID().uuidString)"
        model.secretEntry = syntheticSecret

        await model.saveEditor()

        XCTAssertEqual(service.addCallCount, 1)
        XCTAssertEqual(service.addedConfiguration?.provider.rawValue, "my-compatible-provider")
        XCTAssertEqual(service.addedConfiguration?.displayName, "Personal")
        XCTAssertEqual(service.addedConfiguration?.baseURL?.absoluteString, "https://api.example.test/v1")
        XCTAssertEqual(service.addedSecret, Data(syntheticSecret.utf8))
        XCTAssertEqual(model.secretEntry, "")
        XCTAssertFalse(model.isEditorPresented)
        XCTAssertEqual(model.successMessage, "Provider account added.")
        XCTAssertNil(model.errorMessage)
    }

    func testSecretIsClearedBeforeAddServiceIsInvoked() async {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.providerIdentifier = "openai"
        model.secretEntry = "synthetic-before-await-\(UUID().uuidString)"
        service.onAddCalled = {
            XCTAssertEqual(model.secretEntry, "")
        }

        await model.saveEditor()

        XCTAssertEqual(service.addCallCount, 1)
        XCTAssertEqual(model.secretEntry, "")
    }

    func testAddFailureClearsSecretAndUsesLifecycleErrorMessage() async {
        let service = ProviderAccountManagingFake()
        service.addError = CredentialLifecycleError.secureStorageFailed
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.providerIdentifier = "openai"
        let syntheticSecret = "synthetic-failed-add-\(UUID().uuidString)"
        model.secretEntry = syntheticSecret

        await model.saveEditor()

        XCTAssertEqual(model.secretEntry, "")
        XCTAssertTrue(model.isEditorPresented)
        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.secureStorageFailed.localizedDescription)
        XCTAssertFalse(model.editorErrorMessage?.contains(syntheticSecret) ?? true)
        XCTAssertEqual(service.addCallCount, 1)
    }

    func testEmptyCredentialIsClearedAndNotSubmitted() async {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.providerIdentifier = "openai"

        await model.saveEditor()

        XCTAssertEqual(model.secretEntry, "")
        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.emptyCredential.localizedDescription)
        XCTAssertEqual(service.addCallCount, 0)
    }

    func testCancelAndEditorDisappearanceClearSecretAndDraft() {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.secretEntry = "synthetic-cancel-secret-\(UUID().uuidString)"

        model.cancelEditor()

        XCTAssertEqual(model.secretEntry, "")
        XCTAssertEqual(model.accountName, "")
        XCTAssertFalse(model.isEditorPresented)

        model.beginAddingAccount()
        model.secretEntry = "synthetic-disappear-secret-\(UUID().uuidString)"
        model.editorDisappeared()

        XCTAssertEqual(model.secretEntry, "")
        XCTAssertEqual(model.accountName, "")
        XCTAssertFalse(model.isEditorPresented)
    }

    func testReplacementDispatchesOnlyCredentialReplacement() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .missing)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()
        model.beginReplacingCredential(accountID: account.id)
        let syntheticSecret = "synthetic-replacement-secret-\(UUID().uuidString)"
        model.secretEntry = syntheticSecret

        await model.saveEditor()

        XCTAssertEqual(service.replaceCallCount, 1)
        XCTAssertEqual(service.replacedAccountID, account.id)
        XCTAssertEqual(service.replacementSecret, Data(syntheticSecret.utf8))
        XCTAssertEqual(service.addCallCount, 0)
        XCTAssertEqual(model.secretEntry, "")
        XCTAssertFalse(model.isEditorPresented)
        XCTAssertEqual(model.successMessage, "Credential replaced.")
    }

    func testRemoveCredentialAndDeleteAccountUseDistinctOperations() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()

        await model.removeCredential(accountID: account.id)

        XCTAssertEqual(service.removeCallCount, 1)
        XCTAssertEqual(service.removedAccountID, account.id)
        XCTAssertEqual(service.deleteCallCount, 0)
        XCTAssertEqual(model.accounts, [account])
        XCTAssertEqual(model.successMessage, "Credential removed. The provider account remains.")

        await model.deleteAccount(accountID: account.id)

        XCTAssertEqual(service.deleteCallCount, 1)
        XCTAssertEqual(service.deletedAccountID, account.id)
        XCTAssertEqual(service.removeCallCount, 1)
        XCTAssertEqual(model.successMessage, "Provider account deleted.")
    }

    func testBusyStateRejectsAdditionalMutationsAndCleanupRetry() async {
        let service = ProviderAccountManagingFake()
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.providerIdentifier = "openai"
        model.secretEntry = "synthetic-busy-secret-\(UUID().uuidString)"
        service.suspendAdd = true

        let saveTask = Task { await model.saveEditor() }
        await service.waitForAddStart()

        XCTAssertTrue(model.isBusy)
        XCTAssertEqual(service.addCallCount, 1)
        await model.saveEditor()
        await model.removeCredential(accountID: UUID())
        await model.retryPendingCleanup()

        XCTAssertEqual(service.addCallCount, 1)
        XCTAssertEqual(service.removeCallCount, 0)
        XCTAssertEqual(service.recoveryCallCount, 0)
        XCTAssertTrue(model.isBusy)

        service.finishAdd(with: CredentialMutationResult(cleanupPending: false))
        await saveTask.value

        XCTAssertFalse(model.isBusy)
        XCTAssertEqual(service.addCallCount, 1)
    }

    func testCleanupPendingMutationShowsSuccessSeparatelyAndCanRecover() async {
        let service = ProviderAccountManagingFake()
        service.addResult = CredentialMutationResult(cleanupPending: true)
        service.cleanupReport = CredentialCleanupReport(remainingCount: 0)
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Work"
        model.providerIdentifier = "openai"
        model.secretEntry = "synthetic-cleanup-secret-\(UUID().uuidString)"

        await model.saveEditor()

        XCTAssertEqual(model.successMessage, "Provider account added.")
        XCTAssertEqual(model.cleanupWarningMessage, "The change succeeded, but secure-storage cleanup is still pending.")
        XCTAssertNil(model.errorMessage)

        await model.retryPendingCleanup()

        XCTAssertEqual(service.recoveryCallCount, 1)
        XCTAssertNil(model.cleanupWarningMessage)
        XCTAssertEqual(model.successMessage, "Pending secure-storage cleanup is complete.")
    }

    func testCleanupRetryReportsRemainingItems() async {
        let service = ProviderAccountManagingFake()
        service.cleanupReport = CredentialCleanupReport(remainingCount: 2)
        let model = ProviderAccountsModel(service: service)

        await model.retryPendingCleanup()

        XCTAssertEqual(model.cleanupWarningMessage, "Secure-storage cleanup is still pending for 2 item(s).")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(service.recoveryCallCount, 1)
    }

    func testReplacementFailureClearsSecretAndDoesNotCloseEditor() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        service.replaceError = CredentialLifecycleError.locked
        let model = ProviderAccountsModel(service: service)
        await model.load()
        model.beginReplacingCredential(accountID: account.id)
        model.secretEntry = "synthetic-replace-failure-\(UUID().uuidString)"

        await model.saveEditor()

        XCTAssertEqual(model.secretEntry, "")
        XCTAssertTrue(model.isEditorPresented)
        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.locked.localizedDescription)
        XCTAssertEqual(service.replaceCallCount, 1)
    }

    func testFailedMutationKeepsCleanupRetryVisibleAfterEditorDismissal() async {
        let service = ProviderAccountManagingFake()
        service.addError = CredentialLifecycleError.persistenceFailed
        service.cleanupReport = CredentialCleanupReport(remainingCount: 1)
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Pending cleanup"
        model.providerIdentifier = "custom"
        model.secretEntry = "synthetic-pending-failure"

        await model.saveEditor()

        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.persistenceFailed.localizedDescription)
        XCTAssertEqual(model.secretEntry, "")
        XCTAssertNotNil(model.cleanupWarningMessage)
        XCTAssertEqual(service.recoveryCallCount, 1)
        model.editorDisappeared()
        XCTAssertNotNil(model.cleanupWarningMessage)
        service.cleanupReport = CredentialCleanupReport(remainingCount: 0)
        await model.retryPendingCleanup()
        XCTAssertNil(model.cleanupWarningMessage)
    }

    func testFailedMutationPreservesPrimaryErrorWhenCleanupIsLocked() async {
        let service = ProviderAccountManagingFake()
        service.addError = CredentialLifecycleError.persistenceFailed
        service.recoveryError = CredentialLifecycleError.locked
        let model = ProviderAccountsModel(service: service)
        model.beginAddingAccount()
        model.accountName = "Pending cleanup"
        model.providerIdentifier = "custom"
        model.secretEntry = "synthetic-locked-failure"

        await model.saveEditor()

        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.persistenceFailed.localizedDescription)
        XCTAssertNotNil(model.cleanupWarningMessage)
        XCTAssertEqual(model.secretEntry, "")
    }

    func testEditingDetailsPrefillsFieldsAndNeverRequestsACredential() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()

        model.beginEditingDetails(accountID: account.id)

        XCTAssertTrue(model.isEditorPresented)
        XCTAssertTrue(model.isEditingDetails)
        XCTAssertFalse(model.isReplacingCredential)
        XCTAssertEqual(model.accountName, "Test account")
        XCTAssertEqual(model.providerIdentifier, "openai-compatible")
        XCTAssertEqual(model.baseURLText, "https://api.example.test/v1")
        XCTAssertTrue(model.secretEntry.isEmpty)
    }

    func testSavingDetailsSendsOnlyConfigurationAndNoSecret() async throws {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()
        model.beginEditingDetails(accountID: account.id)
        model.accountName = "  Renamed  "
        model.baseURLText = " https://api.example.test/v2 "
        model.secretEntry = "synthetic-should-not-be-used"

        await model.saveEditor()

        XCTAssertEqual(service.updateCallCount, 1)
        XCTAssertEqual(service.updatedAccountID, account.id)
        XCTAssertEqual(service.updatedConfiguration?.displayName, "Renamed")
        XCTAssertEqual(service.updatedConfiguration?.baseURL?.absoluteString, "https://api.example.test/v2")
        XCTAssertEqual(service.addCallCount, 0)
        XCTAssertEqual(service.replaceCallCount, 0)
        XCTAssertFalse(model.isEditorPresented)
        XCTAssertEqual(model.successMessage, "Account details updated.")
    }

    func testInvalidDetailsAreRejectedBeforeReachingTheService() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()

        for (name, url, expected) in [
            ("   ", "https://api.example.test/v1", "The provider account name cannot be empty."),
            ("Name", "http://api.example.test/v1", "The provider URL must use HTTPS."),
            ("Name", "https://user:pw@api.example.test/v1", "The provider URL cannot contain credentials."),
            ("Name", "https://api.example.test/v1?x=1", "The provider URL must include a valid host.")
        ] {
            model.beginEditingDetails(accountID: account.id)
            model.accountName = name
            model.baseURLText = url

            await model.saveEditor()

            XCTAssertEqual(model.editorErrorMessage, expected, url)
            XCTAssertTrue(model.isEditorPresented)
        }
        XCTAssertEqual(service.updateCallCount, 0)
    }

    func testHostChangeRefusalIsShownInTheEditorAndKeepsItOpen() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        service.updateError = CredentialLifecycleError.hostChangeRequiresCredentialRemoval
        let model = ProviderAccountsModel(service: service)
        await model.load()
        model.beginEditingDetails(accountID: account.id)
        model.baseURLText = "https://other.example.test/v1"

        await model.saveEditor()

        XCTAssertEqual(model.editorErrorMessage, CredentialLifecycleError.hostChangeRequiresCredentialRemoval.localizedDescription)
        XCTAssertTrue(model.isEditorPresented)
        XCTAssertNil(model.errorMessage)
    }

    func testDetailsModeDoesNotLeakIntoALaterAddOrReplace() async {
        let service = ProviderAccountManagingFake()
        let account = summary(state: .configured)
        service.accountSummaries = [account]
        let model = ProviderAccountsModel(service: service)
        await model.load()
        model.beginEditingDetails(accountID: account.id)
        model.cancelEditor()

        model.beginAddingAccount()
        XCTAssertFalse(model.isEditingDetails)
        model.cancelEditor()
        model.beginEditingDetails(accountID: account.id)
        model.beginReplacingCredential(accountID: account.id)

        XCTAssertFalse(model.isEditingDetails)
        XCTAssertTrue(model.isReplacingCredential)
    }

    private func summary(state: ProviderCredentialState) -> ProviderAccountSummary {
        ProviderAccountSummary(
            id: UUID(),
            providerIdentifier: "openai-compatible",
            displayName: "Test account",
            baseURL: URL(string: "https://api.example.test/v1"),
            credentialState: state
        )
    }
}

private struct FakeServiceError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

@MainActor
private final class ProviderAccountManagingFake: ProviderAccountManaging {
    var accountSummaries: [ProviderAccountSummary] = []
    var accountsError: Error?
    var addError: Error?
    var replaceError: Error?
    var removeError: Error?
    var deleteError: Error?
    var updateError: Error?
    var recoveryError: Error?
    var addResult = CredentialMutationResult(cleanupPending: false)
    var replaceResult = CredentialMutationResult(cleanupPending: false)
    var removeResult = CredentialMutationResult(cleanupPending: false)
    var deleteResult = CredentialMutationResult(cleanupPending: false)
    var updateResult = CredentialMutationResult(cleanupPending: false)
    var updateCallCount = 0
    var updatedAccountID: UUID?
    var updatedConfiguration: ProviderAccountConfiguration?
    var cleanupReport = CredentialCleanupReport(remainingCount: 0)
    var addCallCount = 0
    var replaceCallCount = 0
    var removeCallCount = 0
    var deleteCallCount = 0
    var recoveryCallCount = 0
    var addedConfiguration: ProviderAccountConfiguration?
    var addedSecret: Data?
    var replacedAccountID: UUID?
    var replacementSecret: Data?
    var removedAccountID: UUID?
    var deletedAccountID: UUID?
    var onAddCalled: (() -> Void)?
    var suspendAdd = false
    private var addContinuation: CheckedContinuation<CredentialMutationResult, Error>?
    private var addStartedContinuation: CheckedContinuation<Void, Never>?

    func waitForAddStart() async {
        if addCallCount > 0 { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            addStartedContinuation = continuation
        }
    }

    func accounts() async throws -> [ProviderAccountSummary] {
        if let accountsError { throw accountsError }
        return accountSummaries
    }

    func addAccount(configuration: ProviderAccountConfiguration, secret: Data) async throws -> CredentialMutationResult {
        addCallCount += 1
        addStartedContinuation?.resume()
        addStartedContinuation = nil
        addedConfiguration = configuration
        addedSecret = secret
        onAddCalled?()
        if let addError { throw addError }
        if suspendAdd {
            return try await withCheckedThrowingContinuation { continuation in
                addContinuation = continuation
            }
        }
        return addResult
    }

    func replaceCredential(accountID: UUID, secret: Data) async throws -> CredentialMutationResult {
        replaceCallCount += 1
        replacedAccountID = accountID
        replacementSecret = secret
        if let replaceError { throw replaceError }
        return replaceResult
    }

    func removeCredential(accountID: UUID) async throws -> CredentialMutationResult {
        removeCallCount += 1
        removedAccountID = accountID
        if let removeError { throw removeError }
        return removeResult
    }

    func updateAccountDetails(accountID: UUID, configuration: ProviderAccountConfiguration) async throws -> CredentialMutationResult {
        updateCallCount += 1
        updatedAccountID = accountID
        updatedConfiguration = configuration
        if let updateError { throw updateError }
        return updateResult
    }

    func deleteAccount(accountID: UUID) async throws -> CredentialMutationResult {
        deleteCallCount += 1
        deletedAccountID = accountID
        if let deleteError { throw deleteError }
        return deleteResult
    }

    func recoverPendingCleanup() async throws -> CredentialCleanupReport {
        recoveryCallCount += 1
        if let recoveryError { throw recoveryError }
        return cleanupReport
    }

    func finishAdd(with result: CredentialMutationResult) {
        addContinuation?.resume(returning: result)
        addContinuation = nil
    }
}
