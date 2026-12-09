import Foundation
import Observation

@Observable
@MainActor
final class ProviderAccountsModel: CustomStringConvertible, CustomDebugStringConvertible {
    @ObservationIgnored private let service: any ProviderAccountManaging
    private var editingAccountID: UUID?
    private var editingDetailsAccountID: UUID?

    private(set) var accounts: [ProviderAccountSummary] = []
    private(set) var isBusy = false
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var isEditorPresented = false
    var accountName = ""
    var providerIdentifier = ""
    var baseURLText = ""
    var secretEntry = ""
    var editorErrorMessage: String?
    private(set) var errorMessage: String?
    private(set) var successMessage: String?
    private(set) var cleanupWarningMessage: String?

    init(service: any ProviderAccountManaging) {
        self.service = service
    }

    var isReplacingCredential: Bool {
        editingAccountID != nil
    }

    var isEditingDetails: Bool {
        editingDetailsAccountID != nil
    }

    nonisolated var description: String {
        "ProviderAccountsModel(redacted)"
    }

    nonisolated var debugDescription: String {
        "ProviderAccountsModel(redacted)"
    }

    static func credentialStatusText(for state: ProviderCredentialState) -> String {
        switch state {
        case .configured:
            "Credential configured"
        case .notConfigured:
            "No credential configured"
        case .missing:
            "Credential missing"
        case .locked:
            "Credential status unknown while locked"
        case .unavailable:
            "Credential status unknown"
        }
    }

    static func credentialStatusSymbol(for state: ProviderCredentialState) -> String {
        switch state {
        case .configured:
            "key.fill"
        case .notConfigured:
            "key"
        case .missing:
            "exclamationmark.key"
        case .locked:
            "lock"
        case .unavailable:
            "questionmark.circle"
        }
    }

    func load() async {
        guard !isBusy else { return }
        isBusy = true
        isLoading = true
        errorMessage = nil
        successMessage = nil
        defer {
            isLoading = false
            isBusy = false
        }

        do {
            let report = try await service.recoverPendingCleanup()
            if report.remainingCount == 0 {
                cleanupWarningMessage = nil
            } else {
                cleanupWarningMessage = "Secure-storage cleanup is still pending for \(report.remainingCount) item(s)."
            }
        } catch {
            errorMessage = safeMessage(for: error, fallback: "Secure-storage cleanup could not be completed. Try again later.")
            cleanupWarningMessage = "Secure-storage cleanup could not be completed. Retry cleanup when storage is available."
        }

        do {
            accounts = try await service.accounts()
            hasLoaded = true
        } catch {
            hasLoaded = true
            errorMessage = safeMessage(for: error, fallback: "Provider accounts could not be loaded. Refresh to try again.")
        }
    }

    func beginAddingAccount() {
        guard !isBusy else { return }
        clearEditorFields()
        editingAccountID = nil
        editingDetailsAccountID = nil
        isEditorPresented = true
    }

    func beginReplacingCredential(accountID: UUID) {
        guard !isBusy else { return }
        guard let account = accounts.first(where: { $0.id == accountID }) else {
            errorMessage = CredentialLifecycleError.invalidAccount.localizedDescription
            return
        }
        clearEditorFields()
        accountName = account.displayName
        providerIdentifier = account.providerIdentifier
        baseURLText = account.baseURL?.absoluteString ?? ""
        editingAccountID = account.id
        editingDetailsAccountID = nil
        isEditorPresented = true
    }

    func beginEditingDetails(accountID: UUID) {
        guard !isBusy else { return }
        guard let account = accounts.first(where: { $0.id == accountID }) else {
            errorMessage = CredentialLifecycleError.invalidAccount.localizedDescription
            return
        }
        clearEditorFields()
        accountName = account.displayName
        providerIdentifier = account.providerIdentifier
        baseURLText = account.baseURL?.absoluteString ?? ""
        editingAccountID = nil
        editingDetailsAccountID = account.id
        isEditorPresented = true
    }

    func cancelEditor() {
        clearEditorFields()
        editingAccountID = nil
        editingDetailsAccountID = nil
        isEditorPresented = false
    }

    func editorDisappeared() {
        cancelEditor()
    }

    func saveEditor() async {
        guard !isBusy else { return }
        editorErrorMessage = nil

        if let detailsAccountID = editingDetailsAccountID {
            await saveDetails(accountID: detailsAccountID)
            return
        }

        let secret = Data(secretEntry.utf8)
        secretEntry = ""

        guard !secret.isEmpty else {
            editorErrorMessage = CredentialLifecycleError.emptyCredential.localizedDescription
            return
        }

        if let editingAccountID {
            let succeeded = await performMutation(successMessage: "Credential replaced.") {
                try await service.replaceCredential(accountID: editingAccountID, secret: secret)
            }
            if succeeded {
                isEditorPresented = false
            } else {
                editorErrorMessage = errorMessage ?? "The credential change could not be completed. Try again."
                errorMessage = nil
            }
            return
        }

        guard !providerIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            editorErrorMessage = "Enter a provider identifier."
            return
        }

        let trimmedBaseURL = baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL: URL?
        if trimmedBaseURL.isEmpty {
            baseURL = nil
        } else if let parsedURL = URL(string: trimmedBaseURL) {
            baseURL = parsedURL
        } else {
            editorErrorMessage = ProviderConfigurationError.invalidBaseURL.localizedDescription
            return
        }

        let configuration: ProviderAccountConfiguration
        do {
            configuration = try ProviderAccountConfiguration(
                provider: ProviderID(rawValue: providerIdentifier),
                displayName: accountName,
                baseURL: baseURL
            )
        } catch let error as ProviderConfigurationError {
            editorErrorMessage = error.localizedDescription
            return
        } catch {
            editorErrorMessage = "The account details could not be validated. Check the name and URL."
            return
        }

        let succeeded = await performMutation(successMessage: "Provider account added.") {
            try await service.addAccount(configuration: configuration, secret: secret)
        }
        if succeeded {
            isEditorPresented = false
        } else {
            editorErrorMessage = errorMessage ?? "The credential change could not be completed. Try again."
            errorMessage = nil
        }
    }

    private func saveDetails(accountID: UUID) async {
        let trimmedBaseURL = baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL: URL?
        if trimmedBaseURL.isEmpty {
            baseURL = nil
        } else if let parsedURL = URL(string: trimmedBaseURL) {
            baseURL = parsedURL
        } else {
            editorErrorMessage = ProviderConfigurationError.invalidBaseURL.localizedDescription
            return
        }

        let configuration: ProviderAccountConfiguration
        do {
            configuration = try ProviderAccountConfiguration(
                provider: ProviderID(rawValue: providerIdentifier),
                displayName: accountName,
                baseURL: baseURL
            )
        } catch let error as ProviderConfigurationError {
            editorErrorMessage = error.localizedDescription
            return
        } catch {
            editorErrorMessage = "The account details could not be validated. Check the name and URL."
            return
        }

        let succeeded = await performMutation(successMessage: "Account details updated.") {
            try await service.updateAccountDetails(accountID: accountID, configuration: configuration)
        }
        if succeeded {
            isEditorPresented = false
        } else {
            editorErrorMessage = errorMessage ?? "The account details could not be saved. Try again."
            errorMessage = nil
        }
    }

    func removeCredential(accountID: UUID) async {
        await performMutation(successMessage: "Credential removed. The provider account remains.") {
            try await service.removeCredential(accountID: accountID)
        }
    }

    func deleteAccount(accountID: UUID) async {
        await performMutation(successMessage: "Provider account deleted.") {
            try await service.deleteAccount(accountID: accountID)
        }
    }

    func retryPendingCleanup() async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        successMessage = nil
        defer { isBusy = false }

        do {
            let report = try await service.recoverPendingCleanup()
            let remainingCount = max(0, report.remainingCount)
            if remainingCount == 0 {
                cleanupWarningMessage = nil
                successMessage = "Pending secure-storage cleanup is complete."
            } else {
                cleanupWarningMessage = "Secure-storage cleanup is still pending for \(remainingCount) item(s)."
            }
        } catch {
            errorMessage = safeMessage(for: error, fallback: "Secure-storage cleanup could not be retried. Try again later.")
        }
    }

    @discardableResult
    private func performMutation(
        successMessage: String,
        operation: @MainActor () async throws -> CredentialMutationResult
    ) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        errorMessage = nil
        self.successMessage = nil
        defer { isBusy = false }

        do {
            let result = try await operation()
            self.successMessage = successMessage
            cleanupWarningMessage = result.cleanupPending
                ? "The change succeeded, but secure-storage cleanup is still pending."
                : nil
            do {
                accounts = try await service.accounts()
            } catch {
                hasLoaded = true
                errorMessage = "The change succeeded, but the account list could not be refreshed. Refresh to see the latest status."
            }
            hasLoaded = true
            return true
        } catch {
            errorMessage = safeMessage(for: error, fallback: "The provider account change could not be completed. Try again.")
            do {
                let report = try await service.recoverPendingCleanup()
                cleanupWarningMessage = report.remainingCount > 0
                    ? "The change failed, and secure-storage cleanup is still pending. Retry cleanup."
                    : nil
            } catch {
                cleanupWarningMessage = "Secure-storage cleanup could not be completed. Retry cleanup when storage is available."
            }
            return false
        }
    }

    private func safeMessage(for error: Error, fallback: String) -> String {
        if let lifecycleError = error as? CredentialLifecycleError {
            return lifecycleError.localizedDescription
        }
        if let configurationError = error as? ProviderConfigurationError {
            return configurationError.localizedDescription
        }
        return fallback
    }

    private func clearEditorFields() {
        accountName = ""
        providerIdentifier = ""
        baseURLText = ""
        secretEntry = ""
        editorErrorMessage = nil
    }
}
