import SwiftData
import SwiftUI

struct HomeView: View {
    @Binding var selection: AppSection
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @Query(sort: \VeyraProject.updatedAt, order: .reverse) private var projects: [VeyraProject]
    @Query(sort: \AgentTask.updatedAt, order: .reverse) private var tasks: [AgentTask]

    private var activeTaskCount: Int {
        tasks.filter { [.queued, .running, .waitingForApproval].contains($0.status) }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VeyraTheme.Spacing.xLarge) {
                    welcome
                    statusGrid
                    quickActions
                    recentWork
                }
                .padding(VeyraTheme.Spacing.large)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("VEYRA")
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: VeyraTheme.Spacing.small) {
            Text("Your work, clearly organised")
                .font(.title2.weight(.semibold))
            Text("Create a project or conversation. Agent execution will become available only after a provider and permission flow are configured.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var statusGrid: some View {
        HStack(spacing: VeyraTheme.Spacing.medium) {
            statusCard(title: "Projects", value: projects.count, systemImage: "square.stack.3d.up")
            statusCard(title: "Active", value: activeTaskCount, systemImage: "waveform.path.ecg")
        }
    }

    private func statusCard(title: String, value: Int, systemImage: String) -> some View {
        VeyraCard {
            VStack(alignment: .leading, spacing: VeyraTheme.Spacing.small) {
                Image(systemName: systemImage)
                    .foregroundStyle(VeyraTheme.tint)
                    .accessibilityHidden(true)
                Text(value, format: .number)
                    .font(.title2.monospacedDigit().weight(.semibold))
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: VeyraTheme.Spacing.medium) {
            Text("Quick actions")
                .font(.headline)
            HStack(spacing: VeyraTheme.Spacing.medium) {
                Button {
                    selection = .chat
                } label: {
                    Label("New chat", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    selection = .projects
                } label: {
                    Label("New project", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var recentWork: some View {
        VStack(alignment: .leading, spacing: VeyraTheme.Spacing.medium) {
            Text("Recent conversations")
                .font(.headline)

            if conversations.isEmpty {
                VeyraCard {
                    Text("No conversations yet")
                        .font(.subheadline.weight(.medium))
                    Text("Conversation records are stored locally on this device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(conversations.prefix(3)) { conversation in
                    VeyraCard {
                        Text(conversation.title)
                            .font(.subheadline.weight(.medium))
                        Text(conversation.updatedAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
