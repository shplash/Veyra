import SwiftData
import SwiftUI

struct ActivityView: View {
    @Query(sort: \AgentTask.updatedAt, order: .reverse) private var tasks: [AgentTask]

    var body: some View {
        NavigationStack {
            Group {
                if tasks.isEmpty {
                    ContentUnavailableView {
                        Label("No agent activity", systemImage: "waveform.path.ecg")
                    } description: {
                        Text("Verified tool runs, approvals, errors and completed jobs will appear here after the agent engine is implemented.")
                    }
                } else {
                    List(tasks) { task in
                        VStack(alignment: .leading, spacing: VeyraTheme.Spacing.xSmall) {
                            HStack {
                                Text(task.title)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text(task.status.label)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(statusColour(for: task.status))
                            }
                            Text(task.updatedAt, format: .relative(presentation: .named))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let errorMessage = task.errorMessage {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, VeyraTheme.Spacing.xSmall)
                    }
                }
            }
            .navigationTitle("Activity")
        }
    }

    private func statusColour(for status: AgentTaskStatus) -> Color {
        switch status {
        case .queued: .secondary
        case .running: VeyraTheme.tint
        case .waitingForApproval: .orange
        case .succeeded: .green
        case .failed: .red
        case .cancelled: .secondary
        }
    }
}
