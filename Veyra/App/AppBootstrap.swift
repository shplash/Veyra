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
    var canResetStore: Bool = false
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
        return try makeContainer(storeURL: defaultStoreURL(fileManager: fileManager))
    }

    static func defaultStoreURL(fileManager: FileManager = .default) throws -> URL {
        try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("default.store")
    }

    static func storeFiles(at storeURL: URL, fileManager: FileManager = .default) -> [URL] {
        ["", "-shm", "-wal"]
            .map { URL(fileURLWithPath: storeURL.path + $0) }
            .filter { fileManager.fileExists(atPath: $0.path) }
    }

    /// Moves the store files into a timestamped folder instead of deleting them.
    @discardableResult
    static func moveStoreAside(
        storeURL: URL,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) throws -> URL? {
        let files = storeFiles(at: storeURL, fileManager: fileManager)
        guard !files.isEmpty else { return nil }
        let stamp = String(Int(now.timeIntervalSince1970))
        let folder = storeURL.deletingLastPathComponent()
            .appendingPathComponent("Quarantined-Store-\(stamp)", isDirectory: true)
        try ensureDirectory(folder, fileManager: fileManager)
        for file in files {
            try fileManager.moveItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        }
        return folder
    }

    /// Read-only facts about the store plus two probes that separate "bad store" from "migration plan fails everywhere".
    static func diagnostics(fileManager: FileManager = .default) -> String {
        var lines: [String] = []
        if let url = try? defaultStoreURL(fileManager: fileManager) {
            let files = storeFiles(at: url, fileManager: fileManager)
            lines.append("store: \(url.lastPathComponent) files present: \(files.count)")
            for file in files {
                let size = (try? fileManager.attributesOfItem(atPath: file.path)[.size] as? Int) ?? -1
                lines.append("  \(file.lastPathComponent) \(size) bytes")
            }
        } else {
            lines.append("store: location unavailable")
        }
        do {
            _ = try makeContainer(inMemory: true)
            lines.append("probe in-memory store with migration plan: ok")
        } catch {
            lines.append("probe in-memory store with migration plan: failed - \((error as NSError).code)")
        }
        let temp = fileManager.temporaryDirectory.appendingPathComponent("veyra-probe-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: temp) }
        do {
            try ensureDirectory(temp, fileManager: fileManager)
            _ = try makeContainer(storeURL: temp.appendingPathComponent("probe.store"))
            lines.append("probe fresh on-disk store with migration plan: ok")
        } catch {
            lines.append("probe fresh on-disk store with migration plan: failed - \((error as NSError).code)")
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
enum AppBootstrap {
    enum Outcome {
        case ready(AppServices)
        case failed(StartupFailure)
    }

    static func start(
        containerFactory: () throws -> ModelContainer = { try VeyraPersistence.makeLaunchContainer() },
        diagnose: () -> String = { VeyraPersistence.diagnostics() }
    ) -> Outcome {
        let container: ModelContainer
        do {
            container = try containerFactory()
        } catch {
            return .failed(StartupFailure(
                summary: "VEYRA could not open its local database.",
                detail: describe(error) + "\n" + diagnose(),
                canResetStore: true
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
                    streamSource: source,
                    selectionStore: SwiftDataRepository(container: container)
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
