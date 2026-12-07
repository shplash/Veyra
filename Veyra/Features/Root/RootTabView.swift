import SwiftUI

struct RootTabView: View {
    @AppStorage("appearanceMode") private var appearanceModeRawValue = AppearanceMode.system.rawValue
    @State private var selection: AppSection = .home

    private var appearanceMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRawValue) ?? .system
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView(selection: $selection)
                .tabItem { Label(AppSection.home.title, systemImage: AppSection.home.systemImage) }
                .tag(AppSection.home)

            ConversationsView()
                .tabItem { Label(AppSection.chat.title, systemImage: AppSection.chat.systemImage) }
                .tag(AppSection.chat)

            ProjectsView()
                .tabItem { Label(AppSection.projects.title, systemImage: AppSection.projects.systemImage) }
                .tag(AppSection.projects)

            ActivityView()
                .tabItem { Label(AppSection.activity.title, systemImage: AppSection.activity.systemImage) }
                .tag(AppSection.activity)

            SettingsView()
                .tabItem { Label(AppSection.settings.title, systemImage: AppSection.settings.systemImage) }
                .tag(AppSection.settings)
        }
        .tint(VeyraTheme.tint)
        .preferredColorScheme(appearanceMode.colorScheme)
    }
}

#Preview {
    RootTabView()
        .modelContainer(for: [VeyraProject.self, Conversation.self, AgentTask.self], inMemory: true)
}
