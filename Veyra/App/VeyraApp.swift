import SwiftData
import SwiftUI
import UIKit

@main
@MainActor
struct VeyraApp: App {
    @State private var outcome = AppBootstrap.start()

    var body: some Scene {
        WindowGroup {
            switch outcome {
            case let .ready(services):
                RootTabView()
                    .task {
                        await services.credentialCoordinator.recoverOnStartup()
                    }
                    .environment(services.credentialCoordinator)
                    .environment(services.accountsModel)
                    .environment(services.chatServices)
                    .modelContainer(services.modelContainer)
            case let .failed(failure):
                StartupFailureView(failure: failure, retry: {
                    outcome = AppBootstrap.start()
                }, resetStore: {
                    if let url = try? VeyraPersistence.defaultStoreURL() {
                        try? VeyraPersistence.moveStoreAside(storeURL: url)
                    }
                    outcome = AppBootstrap.start()
                })
            }
        }
    }
}

struct StartupFailureView: View {
    let failure: StartupFailure
    let retry: () -> Void
    var resetStore: (() -> Void)?
    @State private var confirmingReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("VEYRA could not start", systemImage: "exclamationmark.triangle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(.red)
                Text(failure.summary)
                    .font(.body)
                Text("Details for diagnosis. They contain no credentials.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(failure.detail)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button("Try again", action: retry)
                        .buttonStyle(.borderedProminent)
                    Button("Copy details") {
                        UIPasteboard.general.string = failure.detail
                    }
                    .buttonStyle(.bordered)
                }
                if failure.canResetStore, resetStore != nil {
                    Button("Move local data aside and retry", role: .destructive) {
                        confirmingReset = true
                    }
                    .buttonStyle(.bordered)
                    .confirmationDialog(
                        "Move local VEYRA data aside?",
                        isPresented: $confirmingReset,
                        titleVisibility: .visible
                    ) {
                        Button("Move aside and retry", role: .destructive) { resetStore?() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Conversations and settings stored in the local database will no longer appear. The files are moved, not deleted. Keychain credentials are not touched.")
                    }
                }
            }
            .padding()
        }
    }
}
