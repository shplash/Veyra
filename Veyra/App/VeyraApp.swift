import SwiftData
import SwiftUI

@main
@MainActor
struct VeyraApp: App {
    private let modelContainer: ModelContainer
    private let providerCredentialCoordinator: ProviderCredentialCoordinator
    private let providerAccountsModel: ProviderAccountsModel
    private let chatServices: ChatServices

    init() {
        do {
            let container = try VeyraPersistence.makeContainer()
            modelContainer = container
            let keychain = KeychainCredentialStore()
            let coordinator = ProviderCredentialCoordinator(
                metadata: SwiftDataRepository(container: container),
                keychain: keychain
            )
            providerCredentialCoordinator = coordinator
            providerAccountsModel = ProviderAccountsModel(service: coordinator)
            let source = try OpenAIChatStreamSource(
                makeRepository: { SwiftDataRepository(container: container) },
                credentials: keychain
            )
            chatServices = ChatServices(
                messageStore: SwiftDataRepository(container: container),
                streamSource: source
            )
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
        .environment(chatServices)
        .modelContainer(modelContainer)
    }
}
