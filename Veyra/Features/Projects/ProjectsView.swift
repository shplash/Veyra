import SwiftData
import SwiftUI

struct ProjectsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \VeyraProject.updatedAt, order: .reverse) private var projects: [VeyraProject]
    @State private var isCreatingProject = false

    var body: some View {
        NavigationStack {
            Group {
                if projects.isEmpty {
                    ContentUnavailableView {
                        Label("No projects", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Projects keep conversations and future tools within an explicit workspace boundary.")
                    } actions: {
                        Button("Create project") {
                            isCreatingProject = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(projects) { project in
                            NavigationLink {
                                ProjectDetailView(project: project)
                            } label: {
                                VStack(alignment: .leading, spacing: VeyraTheme.Spacing.xSmall) {
                                    Text(project.name)
                                        .font(.body.weight(.medium))
                                    if !project.projectDescription.isEmpty {
                                        Text(project.projectDescription)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.vertical, VeyraTheme.Spacing.xSmall)
                            }
                        }
                        .onDelete(perform: deleteProjects)
                    }
                }
            }
            .navigationTitle("Projects")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New project", systemImage: "folder.badge.plus") {
                        isCreatingProject = true
                    }
                }
            }
            .sheet(isPresented: $isCreatingProject) {
                CreateProjectView()
            }
        }
    }

    private func deleteProjects(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(projects[index])
        }
    }
}

private struct ProjectDetailView: View {
    let project: VeyraProject

    var body: some View {
        List {
            if !project.projectDescription.isEmpty {
                Section("About") {
                    Text(project.projectDescription)
                }
            }

            Section("Workspace status") {
                LabeledContent("Created", value: project.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Environment", value: "Not configured")
                LabeledContent("Permissions", value: "Restricted")
            }

            Section {
                Text("Project files, memory, skills and execution environments are not enabled in the foundation milestone.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CreateProjectView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name = ""
    @State private var projectDescription = ""

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project") {
                    TextField("Name", text: $name)
                    TextField("Description", text: $projectDescription, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle("New project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        modelContext.insert(
                            VeyraProject(
                                name: trimmedName,
                                projectDescription: projectDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                        )
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
