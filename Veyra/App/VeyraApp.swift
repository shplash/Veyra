import SwiftData
import SwiftUI

@main
struct VeyraApp: App {
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try ModelContainer(
                for: VeyraProject.self,
                Conversation.self,
                AgentTask.self
            )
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
