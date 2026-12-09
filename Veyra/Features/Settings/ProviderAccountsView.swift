import SwiftUI

struct ProviderAccountsView: View {
    @Environment(ProviderAccountsModel.self) private var model
    @State private var showingDestructiveConfirmation = false
    @State private var pendingDestructiveAction: DestructiveAction?

    var body: some View {
        @Bindable var model = model

        List {
            if let errorMessage = model.errorMessage {
                Section("Action needed") {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Refresh account list") {
                        Task { await model.load() }
                    }
                    .disabled(model.isBusy)
                }
            }

            if let successMessage = model.successMessage {
                Section("Status") {
                    Label(successMessage, systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            }

            if let warning = model.cleanupWarningMessage {
                Section("Secure-storage cleanup") {
                    Label(warning, systemImage: "exclamationmark.shield")
                    Button("Retry cleanup") {
                        Task { await model.retryPendingCleanup() }
                    }
                    .disabled(model.isBusy)
                }
            }

            if model.accounts.isEmpty {
                if model.isLoading || !model.hasLoaded {
                    Section {
                        ProgressView("Loading provider accounts")
                    }
                } else if model.errorMessage != nil {
                    ContentUnavailableView {
                        Label("Accounts unavailable", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("Refresh the account list before making changes.")
                    }
                    .listRowSeparator(.hidden)
                } else {
                    ContentUnavailableView {
                        Label("No provider accounts", systemImage: "key.horizontal")
                    } description: {
                        Text("Add an account to manage its credential. This screen does not send provider requests or discover models.")
                    } actions: {
                        Button("Add account") {
                            model.beginAddingAccount()
                        }
                        .disabled(model.isBusy)
                    }
                    .listRowSeparator(.hidden)
                }
            } else {
                Section("Accounts") {
                    ForEach(model.accounts) { account in
                        ProviderAccountRow(
                            account: account,
                            onEdit: { model.beginEditingDetails(accountID: account.id) },
                            onReplace: { model.beginReplacingCredential(accountID: account.id) },
                            onRemove: {
                                pendingDestructiveAction = .removeCredential(accountID: account.id, accountName: account.displayName)
                                showingDestructiveConfirmation = true
                            },
                            onDelete: {
                                pendingDestructiveAction = .deleteAccount(accountID: account.id, accountName: account.displayName)
                                showingDestructiveConfirmation = true
                            }
                        )
                        .disabled(model.isBusy)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Provider Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.beginAddingAccount()
                } label: {
                    Label("Add account", systemImage: "plus")
                }
                .disabled(model.isBusy || (model.accounts.isEmpty && model.errorMessage != nil))
            }
        }
        .task {
            if !model.hasLoaded {
                await model.load()
            }
        }
        .refreshable {
            await model.load()
        }
        .sheet(isPresented: $model.isEditorPresented, onDismiss: model.cancelEditor) {
            ProviderAccountEditorView()
                .environment(model)
                .interactiveDismissDisabled(model.isBusy)
        }
        .confirmationDialog(
            pendingDestructiveAction?.title ?? "Confirm account change",
            isPresented: $showingDestructiveConfirmation,
            titleVisibility: .visible,
            presenting: pendingDestructiveAction
        ) { action in
            Button(action.buttonTitle, role: .destructive) {
                Task { await perform(action) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
    }

    @MainActor
    private func perform(_ action: DestructiveAction) async {
        switch action {
        case let .removeCredential(accountID, _):
            await model.removeCredential(accountID: accountID)
        case let .deleteAccount(accountID, _):
            await model.deleteAccount(accountID: accountID)
        }
        pendingDestructiveAction = nil
    }
}

private struct ProviderAccountRow: View {
    let account: ProviderAccountSummary
    let onEdit: () -> Void
    let onReplace: () -> Void
    let onRemove: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(account.displayName)
                    .font(.headline)
                Text(account.providerIdentifier)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label(
                    ProviderAccountsModel.credentialStatusText(for: account.credentialState),
                    systemImage: ProviderAccountsModel.credentialStatusSymbol(for: account.credentialState)
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let baseURL = account.baseURL {
                    let endpoint = [baseURL.host, baseURL.path.isEmpty ? nil : baseURL.path]
                        .compactMap { $0 }
                        .joined()
                    if !endpoint.isEmpty {
                        Text(endpoint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            Spacer(minLength: 8)
            Menu {
                Button("Edit details", systemImage: "pencil", action: onEdit)
                Button("Replace credential", systemImage: "key.horizontal", action: onReplace)
                Button(role: .destructive, action: onRemove) {
                    Label("Remove credential", systemImage: "key.slash")
                }
                Button(role: .destructive, action: onDelete) {
                    Label("Delete account", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(account.displayName)")
        }
        .padding(.vertical, 4)
    }
}

private struct ProviderAccountEditorView: View {
    @Environment(ProviderAccountsModel.self) private var model

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            Form {
                if model.isReplacingCredential {
                    Section("Account") {
                        LabeledContent("Name", value: model.accountName)
                        LabeledContent("Provider", value: model.providerIdentifier)
                    }
                } else if model.isEditingDetails {
                    Section("Account details") {
                        TextField("Account name", text: $model.accountName)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                        LabeledContent("Provider", value: model.providerIdentifier)
                        TextField("Base URL (optional)", text: $model.baseURLText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(nil)
                        Text("Use an HTTPS URL without credentials, a query, or a fragment. To point an account at a different host, remove its credential first.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Account details") {
                        TextField("Account name", text: $model.accountName)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                        TextField("Provider identifier", text: $model.providerIdentifier)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(nil)
                        TextField("Base URL (optional)", text: $model.baseURLText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(nil)
                        Text("Use an HTTPS URL without credentials, a query, or a fragment.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if !model.isEditingDetails {
                    Section(model.isReplacingCredential ? "New credential" : "Credential") {
                        SecureField("Credential", text: $model.secretEntry)
                            .textContentType(nil)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                        Text("The credential is never shown after submission. Provider requests are not made here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage = model.editorErrorMessage {
                    Section("Unable to save") {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(
                model.isReplacingCredential ? "Replace credential" : (model.isEditingDetails ? "Edit details" : "Add account")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        model.cancelEditor()
                    }
                    .disabled(model.isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await model.saveEditor() }
                    } label: {
                        if model.isBusy {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(model.isBusy)
                }
            }
            .interactiveDismissDisabled(model.isBusy)
            .onDisappear {
                model.editorDisappeared()
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private enum DestructiveAction: Identifiable, Sendable {
    case removeCredential(accountID: UUID, accountName: String)
    case deleteAccount(accountID: UUID, accountName: String)

    var id: UUID {
        switch self {
        case let .removeCredential(accountID, _), let .deleteAccount(accountID, _):
            accountID
        }
    }

    var title: String {
        switch self {
        case .removeCredential:
            "Remove credential?"
        case .deleteAccount:
            "Delete provider account?"
        }
    }

    var buttonTitle: String {
        switch self {
        case .removeCredential:
            "Remove credential"
        case .deleteAccount:
            "Delete account"
        }
    }

    var message: String {
        switch self {
        case let .removeCredential(_, accountName):
            "The credential for \(accountName) will be removed. The provider account will remain."
        case let .deleteAccount(_, accountName):
            "The provider account \(accountName) will be deleted. Its credential will be removed from secure storage; cleanup may be deferred and shown for retry."
        }
    }
}
