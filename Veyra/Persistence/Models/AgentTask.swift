import Foundation
import SwiftData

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
