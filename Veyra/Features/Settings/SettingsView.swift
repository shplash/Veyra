import SwiftUI

struct SettingsView: View {
    @AppStorage("appearanceMode") private var appearanceModeRawValue = AppearanceMode.system.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearanceModeRawValue) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode.rawValue)
                        }
                    }
                }

                Section("AI providers") {
                    NavigationLink {
                        ProviderAccountsView()
                    } label: {
                        Label("Provider accounts", systemImage: "key.horizontal")
                    }
                }

                Section("Security") {
                    LabeledContent("Permission preset", value: "Restricted")
                    LabeledContent("External actions", value: "Unavailable")
                }

                Section("About") {
                    LabeledContent("Product", value: "VEYRA")
                    LabeledContent("Milestone", value: "Foundation")
                    Text("VEYRA is independently engineered. The product name remains subject to trademark and App Store availability checks.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}
