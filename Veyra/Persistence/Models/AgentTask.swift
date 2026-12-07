import Foundation

enum AgentTaskStatus: String, CaseIterable, Codable, Sendable {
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

typealias AgentTask = VeyraSchemaV2.AgentTask
typealias Message = VeyraSchemaV2.Message
typealias Attachment = VeyraSchemaV2.Attachment
typealias ProviderAccount = VeyraSchemaV2.ProviderAccount
typealias ModelSelection = VeyraSchemaV2.ModelSelection
typealias AgentRun = VeyraSchemaV2.AgentRun
typealias AgentEvent = VeyraSchemaV2.AgentEvent
typealias ToolInvocation = VeyraSchemaV2.ToolInvocation
typealias ApprovalRecord = VeyraSchemaV2.ApprovalRecord
