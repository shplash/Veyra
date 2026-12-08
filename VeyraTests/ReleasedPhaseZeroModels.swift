import Foundation
import SwiftData

enum ReleasedPhaseZero {
    @Model
    final class VeyraProject {
        @Attribute(.unique) var id: UUID
        var name: String
        var projectDescription: String
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            name: String,
            projectDescription: String = "",
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.projectDescription = projectDescription
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func touch(at date: Date = .now) {
            updatedAt = date
        }
    }

    @Model
    final class Conversation {
        @Attribute(.unique) var id: UUID
        var title: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            title: String,
            projectID: UUID? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.title = title
            self.projectID = projectID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        func rename(to newTitle: String, at date: Date = .now) {
            title = newTitle
            updatedAt = date
        }
    }

    enum AgentTaskStatus: String, CaseIterable, Codable {
        case queued
        case running
        case waitingForApproval
        case succeeded
        case failed
        case cancelled

        var label: String {
            switch self {
            case .queued: "Queued"
            case .running: "Running"
            case .waitingForApproval: "Needs approval"
            case .succeeded: "Completed"
            case .failed: "Failed"
            case .cancelled: "Cancelled"
            }
        }
    }

    @Model
    final class AgentTask {
        @Attribute(.unique) var id: UUID
        var title: String
        var statusRawValue: String
        var projectID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var errorMessage: String?

        var status: AgentTaskStatus {
            get { AgentTaskStatus(rawValue: statusRawValue) ?? .failed }
            set {
                statusRawValue = newValue.rawValue
                updatedAt = .now
            }
        }

        init(
            id: UUID = UUID(),
            title: String,
            status: AgentTaskStatus = .queued,
            projectID: UUID? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            errorMessage: String? = nil
        ) {
            self.id = id
            self.title = title
            self.statusRawValue = status.rawValue
            self.projectID = projectID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.errorMessage = errorMessage
        }
    }
}
