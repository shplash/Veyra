import Foundation
import SwiftData

struct AppServices {
    let modelContainer: ModelContainer
    let credentialCoordinator: ProviderCredentialCoordinator
    let accountsModel: ProviderAccountsModel
    let chatServices: ChatServices
}

struct StartupFailure: Equatable {
    let summary: String
    let detail: String
}

extension VeyraPersistence {
    static func ensureDirectory(_ url: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    static func makeLaunchContainer(fileManager: FileManager = .default) throws -> ModelContainer {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        try ensureDirectory(support, fileManager: fileManager)
        return try makeContainer()
    }
}

@MainActor
enum AppBootstrap {
    enum Outcome {
        case ready(AppServices)
        case failed(StartupFailure)
    }

    static func start(
        containerFactory: () throws -> ModelContainer = { try VeyraPersistence.makeLaunchContainer() }
    ) -> Outcome {
        let container: ModelContainer
        do {
            container = try containerFactory()
        } catch {
            return .failed(StartupFailure(
                summary: "VEYRA could not open its local database.",
                detail: describe(error)
            ))
        }
        do {
            let keychain = KeychainCredentialStore()
            let coordinator = ProviderCredentialCoordinator(
                metadata: SwiftDataRepository(container: container),
                keychain: keychain
            )
            let source = try OpenAIChatStreamSource(
                makeRepository: { SwiftDataRepository(container: container) },
                credentials: keychain
            )
            return .ready(AppServices(
                modelContainer: container,
                credentialCoordinator: coordinator,
                accountsModel: ProviderAccountsModel(service: coordinator),
                chatServices: ChatServices(
                    messageStore: SwiftDataRepository(container: container),
                    streamSource: source
                )
            ))
        } catch {
            return .failed(StartupFailure(
                summary: "VEYRA could not finish starting.",
                detail: describe(error)
            ))
        }
    }

    static func describe(_ error: Error) -> String {
        var lines: [String] = []
        var current: NSError? = error as NSError
        var depth = 0
        while let item = current, depth < 4 {
            lines.append("\(depth == 0 ? "error" : "underlying"): \(item.domain) code \(item.code) - \(item.localizedDescription)")
            current = item.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        lines.append("detail: \(String(reflecting: error))")
        return lines.joined(separator: "\n")
    }
}
