import SwiftData
import SwiftUI

@main
struct VeyraApp: App {
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try VeyraPersistence.makeContainer()
        } catch {
            fatalError("Unable to initialise VEYRA persistence: \(error.localizedDescription)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(modelContainer)
    }
}
