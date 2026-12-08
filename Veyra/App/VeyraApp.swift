import SwiftData
import SwiftUI

@main
@MainActor
struct VeyraApp: App {
    private let modelContainer: ModelContainer
    private let providerCredentialCoordinator: ProviderCredentialCoordinator
    private let providerAccountsModel: ProviderAccountsModel

    init() {
        do {
            let container = try VeyraPersistence.makeContainer()
            modelContainer = container
            let coordinator = ProviderCredentialCoordinator(
                metadata: SwiftDataRepository(container: container),
                keychain: KeychainCredentialStore()
            )
            providerCredentialCoordinator = coordinator
            providerAccountsModel = ProviderAccountsModel(service: coordinator)
        } catch {
            fatalError("Unable to initialise VEYRA persistence.")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .task {
                    await providerCredentialCoordinator.recoverOnStartup()
                }
        }
        .environment(providerCredentialCoordinator)
        .environment(providerAccountsModel)
        .modelContainer(modelContainer)
    }
}
